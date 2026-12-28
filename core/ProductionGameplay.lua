-- ProductionGameplay.lua
-- Optional gameplay adjustments. Every one is OFF by default and lives in the
-- synced settings, so host and clients agree:
--
--   gpWaterNoValue  - selling stations pay nothing for water
--   gpGrapeYield /
--   gpOliveYield    - multiply the litres per m2 of grapes / olives
--   gpHorseValue /
--   gpPigValue /
--   gpBeefValue     - multiply animal sale values (beef = cattle that give no milk)
--   gpProductionSpeed - production speed 50-300%. Cycles and running costs are
--                     scaled together, so a faster building also costs more per
--                     hour (the cost of each cycle stays the same).

ProductionGameplay = {}

ProductionGameplay.originalYield = {}     -- [fruitTypeIndex] = literPerSqm
ProductionGameplay.hooksInstalled = false
-- [production] = { field = original value }; weak keys so removed buildings vanish
ProductionGameplay.speedOriginals = setmetatable({}, { __mode = "k" })

ProductionGameplay.SPEED_FIELDS = {
    "cyclesPerMinute", "cyclesPerHour", "cyclesPerMonth",
    "costsPerActiveMinute", "costsPerActiveHour", "costsPerActiveMonth",
}

local function setting(name, fallback)
    if ProductionSettings == nil or ProductionSettings[name] == nil then return fallback end
    return ProductionSettings[name]
end

-- ------------------------------------------------------------------
-- Animal values
-- ------------------------------------------------------------------

function ProductionGameplay:getAnimalValueFactor(subType)
    if subType == nil then return 1 end
    local typeName = ProductionAnimals ~= nil and ProductionAnimals.getTypeName(subType) or nil
    if typeName == "HORSE" then
        return setting("gpHorseValue", 1)
    elseif typeName == "PIG" then
        return setting("gpPigValue", 1)
    elseif typeName == "COW" and not ProductionAnimals.producesMilk(subType) then
        return setting("gpBeefValue", 1)
    end
    return 1
end

-- Wraps getSellPrice on each animal class. Horse clusters extend the base class and
-- call into it, so a depth counter makes sure the factor is applied exactly once.
local sellPriceDepth = 0
local function wrapSellPrice(class)
    if class == nil or type(class.getSellPrice) ~= "function" or rawget(class, "nxProductionsWrapped") then return end
    local original = class.getSellPrice
    class.getSellPrice = function(self, ...)
        sellPriceDepth = sellPriceDepth + 1
        local ok, price = pcall(original, self, ...)
        sellPriceDepth = sellPriceDepth - 1
        if not ok then error(price, 0) end
        if sellPriceDepth == 0 and type(price) == "number" then
            local subTypeIndex = self.subTypeIndex or ProductionUtil.call(self, "getSubTypeIndex")
            price = price * ProductionGameplay:getAnimalValueFactor(ProductionAnimals.getSubType(subTypeIndex))
        end
        return price
    end
    rawset(class, "nxProductionsWrapped", true)
end

-- ------------------------------------------------------------------
-- Water value
-- ------------------------------------------------------------------

local function wrapStationPrice()
    if SellingStation == nil or SellingStation.getEffectiveFillTypePrice == nil then return end
    SellingStation.getEffectiveFillTypePrice = Utils.overwrittenFunction(SellingStation.getEffectiveFillTypePrice,
        function(self, superFunc, fillTypeIndex, ...)
            if setting("gpWaterNoValue", false) and ProductionUtil.isWater(fillTypeIndex) then
                return 0
            end
            return superFunc(self, fillTypeIndex, ...)
        end)
end

-- ------------------------------------------------------------------
-- Production speed
-- ------------------------------------------------------------------

local function applySpeedToPoint(point, factor)
    for _, production in pairs(point ~= nil and point.productions or {}) do
        local originals = ProductionGameplay.speedOriginals[production]
        if originals == nil then
            originals = {}
            for _, field in ipairs(ProductionGameplay.SPEED_FIELDS) do
                if type(production[field]) == "number" then originals[field] = production[field] end
            end
            ProductionGameplay.speedOriginals[production] = originals
        end
        for field, value in pairs(originals) do
            production[field] = value * factor
        end
    end
end

function ProductionGameplay:applySpeed()
    local chain = g_currentMission ~= nil and g_currentMission.productionChainManager or nil
    if chain == nil then return end
    local factor = setting("gpProductionSpeed", 1)
    for _, point in pairs(chain.productionPoints or {}) do
        applySpeedToPoint(point, factor)
    end
end

local function restoreSpeed()
    for production, originals in pairs(ProductionGameplay.speedOriginals) do
        for field, value in pairs(originals) do production[field] = value end
    end
    ProductionGameplay.speedOriginals = setmetatable({}, { __mode = "k" })
end

-- Buildings placed during the session get the current speed too
local function wrapAddProductionPoint()
    if ProductionChainManager == nil or ProductionChainManager.addProductionPoint == nil then return end
    ProductionChainManager.addProductionPoint = Utils.appendedFunction(ProductionChainManager.addProductionPoint,
        function(manager, point)
            local ok, err = pcall(applySpeedToPoint, point, setting("gpProductionSpeed", 1))
            if not ok then Logging.warning("[ProductionsManager] Production speed not applied (%s)", tostring(err)) end
        end)
end

-- Defined after every local it calls: a local function is only visible to code
-- written below its declaration
function ProductionGameplay:installHooks()
    if self.hooksInstalled then return end
    self.hooksInstalled = true
    wrapStationPrice()
    wrapAddProductionPoint()
    wrapSellPrice(AnimalCluster)
    wrapSellPrice(AnimalClusterHorse)
    wrapSellPrice(Animal)
end

-- ------------------------------------------------------------------
-- Grape / olive yield
-- ------------------------------------------------------------------

local function applyYield(fruitName, factor)
    if g_fruitTypeManager == nil then return end
    local fruitType = g_fruitTypeManager:getFruitTypeByName(fruitName)
    if fruitType == nil or fruitType.literPerSqm == nil then return end
    local original = ProductionGameplay.originalYield[fruitType.index]
    if original == nil then
        original = fruitType.literPerSqm
        ProductionGameplay.originalYield[fruitType.index] = original
    end
    fruitType.literPerSqm = original * (factor or 1)
end

function ProductionGameplay:applySettings()
    applyYield("GRAPE", setting("gpGrapeYield", 1))
    applyYield("OLIVE", setting("gpOliveYield", 1))
    local ok, err = pcall(self.applySpeed, self)
    if not ok then Logging.warning("[ProductionsManager] Production speed not applied (%s)", tostring(err)) end
    if ProductionPrices ~= nil then ProductionPrices:invalidate() end
end

function ProductionGameplay:reset()
    if g_fruitTypeManager ~= nil then
        for index, original in pairs(self.originalYield) do
            local fruitType = g_fruitTypeManager:getFruitTypeByIndex(index)
            if fruitType ~= nil then fruitType.literPerSqm = original end
        end
    end
    self.originalYield = {}
    restoreSpeed()
end
