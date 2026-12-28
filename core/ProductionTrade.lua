-- ProductionTrade.lua
-- Buying inputs straight into a production, taking stored output out as a pallet,
-- and spotting pallet spawn areas that are blocked.
--
--   Buy:      quote = (litres to the fill target) x shop price x markup
--                     + delivery (base fee + fee per 1000 L), per the synced settings.
--             The player confirms the quote, the server re-prices it, checks money and
--             permission, fills the storage and charges the farm.
--   Take out: the building's own pallet spawner places a pallet and the server moves
--             up to one pallet's worth from storage into it. Only for products that
--             have a pallet and buildings that have a pallet spawner.
--   Blocked:  every pallet spawn that finds no room marks its building; the This Month
--             list and a notification report it until a pallet spawns again.

ProductionTrade = {}

ProductionTrade.BLOCKED_MEMORY_MS = 5 * 60 * 1000
ProductionTrade.blocked = setmetatable({}, { __mode = "k" })   -- [point] = g_time of last failure

local function setting(name, fallback)
    if ProductionSettings == nil or ProductionSettings[name] == nil then return fallback end
    return ProductionSettings[name]
end

local function reply(connection, textKey, ...)
    local message = ProductionUtil.text(textKey, ...)
    if connection ~= nil then
        connection:sendEvent(ProductionNotificationEvent.new(message, FSBaseMission.INGAME_NOTIFICATION_OK, 0, ""))
    else
        ProductionNotifications.showNotification(message, FSBaseMission.INGAME_NOTIFICATION_OK)
    end
end

local function moneyType()
    if MoneyType == nil then return nil end
    return MoneyType.PRODUCTION_COSTS or MoneyType.OTHER
end

-- ------------------------------------------------------------------
-- Buying inputs
-- ------------------------------------------------------------------

-- Shop price per litre including the markup, or nil when it cannot be bought.
-- Uses the economy directly, not the player's personal valuation settings, so the
-- host and the client price a quote the same way.
function ProductionTrade.getUnitPrice(fillTypeIndex)
    local economy = g_currentMission ~= nil and g_currentMission.economyManager or nil
    local cost = ProductionUtil.call(economy, "getCostPerLiter", fillTypeIndex, true)
    if type(cost) ~= "number" or cost <= 0 then return nil end
    return cost * setting("tradeMarkup", 1.25)
end

-- Inputs of one recipe, or of every enabled recipe of the building
function ProductionTrade.getInputFillTypes(point, production)
    local list, seen = {}, {}
    local function addFrom(recipe)
        for _, input in pairs(recipe.inputs or {}) do
            if input.type ~= nil and not seen[input.type] then
                seen[input.type] = true
                table.insert(list, input.type)
            end
        end
    end
    if production ~= nil then
        addFrom(production)
    else
        for _, recipe in pairs(point ~= nil and point.productions or {}) do
            if ProductionPoint == nil or recipe.status ~= ProductionPoint.PROD_STATUS.INACTIVE then addFrom(recipe) end
        end
    end
    return list
end

-- { items = { {fillTypeIndex, liters, cost} }, liters, goods, fee, total, unbuyable = {fillTypeIndex} }
function ProductionTrade.getQuote(point, fillTypes)
    local quote = { items = {}, liters = 0, goods = 0, fee = 0, total = 0, unbuyable = {} }
    local storage = point ~= nil and point.storage or nil
    if storage == nil then return quote end
    local target = setting("tradeFillTarget", 100) / 100

    for _, fillTypeIndex in ipairs(fillTypes or {}) do
        local capacity = ProductionUtil.call(storage, "getCapacity", fillTypeIndex) or 0
        local level = ProductionUtil.call(storage, "getFillLevel", fillTypeIndex) or 0
        local want = capacity * target - level
        local free = ProductionUtil.call(storage, "getFreeCapacity", fillTypeIndex)
        if free ~= nil then want = math.min(want, free) end
        want = math.floor(want)
        if want >= 1 then
            local unit = ProductionTrade.getUnitPrice(fillTypeIndex)
            if unit == nil then
                table.insert(quote.unbuyable, fillTypeIndex)
            else
                local cost = want * unit
                table.insert(quote.items, { fillTypeIndex = fillTypeIndex, liters = want, cost = cost })
                quote.liters = quote.liters + want
                quote.goods = quote.goods + cost
            end
        end
    end

    if quote.liters > 0 then
        quote.fee = setting("tradeDeliveryBase", 150) + setting("tradeDeliveryPer1000", 12) * quote.liters / 1000
    end
    quote.total = quote.goods + quote.fee
    return quote
end

-- Server: re-price, check, deliver, charge
function ProductionTrade:executeBuy(placeable, fillTypes, connection)
    local point = ProductionUtil.getPointOfPlaceable(placeable)
    if point == nil or point.storage == nil then return end
    local farmId = point.ownerFarmId
    if not ProductionUtil.canManageFarm(farmId, connection) then
        ProductionUtil.notifyDenied(connection)
        return
    end

    local quote = ProductionTrade.getQuote(point, fillTypes)
    if quote.liters <= 0 then
        reply(connection, "pm_buy_nothing")
        return
    end
    local balance = ProductionUtil.call(g_currentMission, "getMoney", farmId)
    if balance ~= nil and balance < quote.total then
        reply(connection, "pm_buy_noMoney", ProductionUtil.formatMoney(quote.total))
        return
    end

    local delivered, goods = 0, 0
    for _, item in ipairs(quote.items) do
        local level = point.storage:getFillLevel(item.fillTypeIndex) or 0
        point.storage:setFillLevel(level + item.liters, item.fillTypeIndex)
        local added = (point.storage:getFillLevel(item.fillTypeIndex) or 0) - level
        if added > 0 then
            delivered = delivered + added
            goods = goods + item.cost * added / item.liters
        end
    end
    if delivered <= 0 then
        reply(connection, "pm_buy_nothing")
        return
    end

    local fee = setting("tradeDeliveryBase", 150) + setting("tradeDeliveryPer1000", 12) * delivered / 1000
    local total = goods + fee
    g_currentMission:addMoney(-total, farmId, moneyType(), true)
    reply(connection, "pm_buy_done", ProductionUtil.formatLiters(delivered),
        ProductionNotifications.getLocationName(point), ProductionUtil.formatMoney(total))
end

local function confirm(text, title, onYes)
    local target = {}
    local function callback(_, yes)
        if yes then onYes() end
    end
    if YesNoDialog ~= nil and YesNoDialog.show ~= nil then
        local ok = pcall(YesNoDialog.show, callback, target, text, title)
        if ok then return end
    end
    if g_gui ~= nil and g_gui.showYesNoDialog ~= nil then
        local ok = pcall(g_gui.showYesNoDialog, g_gui, { text = text, title = title, callback = callback, target = target })
        if ok then return end
    end
    Logging.warning("[ProductionsManager] No confirmation dialog available; purchase cancelled")
end

-- Client side: quote, confirm, send. production nil = every enabled recipe.
function ProductionTrade:requestBuy(point, production)
    if point == nil then return end
    if not ProductionUtil.canManageFarm(point.ownerFarmId) then
        ProductionUtil.notifyDenied(nil)
        return
    end
    local fillTypes = ProductionTrade.getInputFillTypes(point, production)
    self:requestBuyFillTypes(point, fillTypes)
end

function ProductionTrade:requestBuyFillTypes(point, fillTypes)
    local quote = ProductionTrade.getQuote(point, fillTypes)
    if quote.liters <= 0 then
        ProductionNotifications.showNotification(g_i18n:getText("pm_buy_nothing"), FSBaseMission.INGAME_NOTIFICATION_INFO)
        return
    end

    local lines = { ProductionUtil.text("pm_buy_head", ProductionNotifications.getLocationName(point)), "" }
    for _, item in ipairs(quote.items) do
        table.insert(lines, ProductionUtil.text("pm_buy_line", ProductionUtil.fillTypeTitle(item.fillTypeIndex),
            ProductionUtil.formatLiters(item.liters), ProductionUtil.formatMoney(item.cost)))
    end
    if #quote.unbuyable > 0 then
        local names = {}
        for _, fillTypeIndex in ipairs(quote.unbuyable) do table.insert(names, ProductionUtil.fillTypeTitle(fillTypeIndex)) end
        table.insert(lines, ProductionUtil.text("pm_buy_unbuyable", table.concat(names, ", ")))
    end
    table.insert(lines, "")
    table.insert(lines, ProductionUtil.text("pm_buy_fee", ProductionUtil.formatMoney(quote.fee)))
    table.insert(lines, ProductionUtil.text("pm_buy_total", ProductionUtil.formatMoney(quote.total)))

    local placeable = point.owningPlaceable
    local buyList = {}
    for _, item in ipairs(quote.items) do table.insert(buyList, item.fillTypeIndex) end
    confirm(table.concat(lines, "\n"), g_i18n:getText("pm_buy_title"), function()
        ProductionBuyEvent.send(placeable, buyList)
    end)
end

-- ------------------------------------------------------------------
-- Taking output out as pallets
-- ------------------------------------------------------------------

function ProductionTrade.canTakeOut(point, fillTypeIndex)
    if point == nil or point.palletSpawner == nil or point.storage == nil then return false end
    local fillType = ProductionUtil.getFillType(fillTypeIndex)
    if fillType == nil or fillType.palletFilename == nil or fillType.palletFilename == "" then return false end
    return (ProductionUtil.call(point.storage, "getFillLevel", fillTypeIndex) or 0) >= 1
end

-- Pallet spawner callback (server). context = { point, fillTypeIndex, farmId, connection }
function ProductionTrade.onPalletSpawned(context, pallet, result, ...)
    local point, fillTypeIndex = context.point, context.fillTypeIndex
    if pallet == nil then
        reply(context.connection, "pm_takeOut_failed", ProductionNotifications.getLocationName(point))
        return
    end
    local storage = point.storage
    local level = storage:getFillLevel(fillTypeIndex) or 0
    if PalletSpawner ~= nil and result == PalletSpawner.RESULT_SUCCESS and pallet.emptyAllFillUnits ~= nil then
        pallet:emptyAllFillUnits(true)   -- a new pallet; an existing one found in the area is topped up
    end
    local toolType = ToolType ~= nil and ToolType.UNDEFINED or nil
    local added = ProductionUtil.call(pallet, "addFillUnitFillLevel", context.farmId, 1, level, fillTypeIndex, toolType, nil) or 0
    if added > 0 then
        storage:setFillLevel(level - added, fillTypeIndex)
        reply(context.connection, "pm_takeOut_done", ProductionUtil.fillTypeTitle(fillTypeIndex),
            ProductionUtil.formatLiters(added), ProductionNotifications.getLocationName(point))
    end
end

function ProductionTrade:executeTakeOut(placeable, fillTypeIndex, connection)
    local point = ProductionUtil.getPointOfPlaceable(placeable)
    if point == nil then return end
    if not ProductionUtil.canManageFarm(point.ownerFarmId, connection) then
        ProductionUtil.notifyDenied(connection)
        return
    end
    if not ProductionTrade.canTakeOut(point, fillTypeIndex) then
        reply(connection, "pm_takeOut_failed", ProductionNotifications.getLocationName(point))
        return
    end
    local context = { point = point, fillTypeIndex = fillTypeIndex, farmId = point.ownerFarmId, connection = connection }
    local spawner = point.palletSpawner
    local ok, err = pcall(spawner.spawnPallet, spawner, point.ownerFarmId, fillTypeIndex, ProductionTrade.onPalletSpawned, context)
    if not ok then
        Logging.warning("[ProductionsManager] Pallet spawn failed (%s)", tostring(err))
        reply(connection, "pm_takeOut_failed", ProductionNotifications.getLocationName(point))
    end
end

function ProductionTrade:requestTakeOut(point, fillTypeIndex)
    if point == nil then return end
    if not ProductionUtil.canManageFarm(point.ownerFarmId) then
        ProductionUtil.notifyDenied(nil)
        return
    end
    ProductionTakeOutEvent.send(point.owningPlaceable, fillTypeIndex)
end

-- ------------------------------------------------------------------
-- Blocked pallet areas
-- ------------------------------------------------------------------

local function findPointBySpawner(spawner)
    local chain = g_currentMission ~= nil and g_currentMission.productionChainManager or nil
    for _, point in pairs(chain ~= nil and chain.productionPoints or {}) do
        if point.palletSpawner == spawner then return point end
    end
    return nil
end

function ProductionTrade:onSpawnResult(spawner, pallet, result)
    local point = findPointBySpawner(spawner)
    if point == nil then return end
    if pallet ~= nil then
        self.blocked[point] = nil
        return
    end
    local noSpace = PalletSpawner ~= nil and PalletSpawner.RESULT_NO_SPACE or nil
    if noSpace ~= nil and result ~= noSpace then return end
    self.blocked[point] = g_time or 0
    ProductionNotifications.notifyPalletBlocked(point)
end

-- { { point = <ProductionPoint> } } of the farm, blocked within the last few minutes
function ProductionTrade:getBlockedPoints(farmId)
    local list = {}
    local now = g_time or 0
    for point, time in pairs(self.blocked) do
        if now - time < self.BLOCKED_MEMORY_MS and point.ownerFarmId == farmId then
            table.insert(list, { point = point })
        end
    end
    return list
end

-- Watches every spawn request. Only the callback is wrapped; arguments and results
-- pass through unchanged, and an unexpected signature is left alone.
function ProductionTrade:installHooks()
    if self.hooksInstalled or PalletSpawner == nil or PalletSpawner.spawnPallet == nil then return end
    self.hooksInstalled = true
    PalletSpawner.spawnPallet = Utils.overwrittenFunction(PalletSpawner.spawnPallet,
        function(spawner, superFunc, farmId, fillTypeId, callback, callbackTarget, ...)
            if type(callback) ~= "function" then
                return superFunc(spawner, farmId, fillTypeId, callback, callbackTarget, ...)
            end
            local function watched(target, pallet, result, ...)
                pcall(ProductionTrade.onSpawnResult, ProductionTrade, spawner, pallet, result)
                return callback(target, pallet, result, ...)
            end
            return superFunc(spawner, farmId, fillTypeId, watched, callbackTarget, ...)
        end)
end

function ProductionTrade:reset()
    self.blocked = setmetatable({}, { __mode = "k" })
end

-- ------------------------------------------------------------------
-- Network events (client -> server; the server does the work)
-- ------------------------------------------------------------------

ProductionBuyEvent = {}
ProductionBuyEvent_mt = Class(ProductionBuyEvent, Event)
InitEventClass(ProductionBuyEvent, "ProductionBuyEvent")

function ProductionBuyEvent.emptyNew()
    return Event.new(ProductionBuyEvent_mt)
end

function ProductionBuyEvent.new(placeable, fillTypes)
    local self = ProductionBuyEvent.emptyNew()
    self.placeable, self.fillTypes = placeable, fillTypes or {}
    return self
end

function ProductionBuyEvent:writeStream(streamId, connection)
    NetworkUtil.writeNodeObject(streamId, self.placeable)
    streamWriteUInt8(streamId, #self.fillTypes)
    for _, fillTypeIndex in ipairs(self.fillTypes) do streamWriteUInt16(streamId, fillTypeIndex) end
end

function ProductionBuyEvent:readStream(streamId, connection)
    self.placeable = NetworkUtil.readNodeObject(streamId)
    self.fillTypes = {}
    for _ = 1, streamReadUInt8(streamId) do table.insert(self.fillTypes, streamReadUInt16(streamId)) end
    self:run(connection)
end

function ProductionBuyEvent:run(connection)
    if not connection:getIsServer() then
        ProductionTrade:executeBuy(self.placeable, self.fillTypes, connection)
    end
end

function ProductionBuyEvent.send(placeable, fillTypes)
    if g_server ~= nil then
        ProductionTrade:executeBuy(placeable, fillTypes, nil)
    else
        g_client:getServerConnection():sendEvent(ProductionBuyEvent.new(placeable, fillTypes))
    end
end

ProductionTakeOutEvent = {}
ProductionTakeOutEvent_mt = Class(ProductionTakeOutEvent, Event)
InitEventClass(ProductionTakeOutEvent, "ProductionTakeOutEvent")

function ProductionTakeOutEvent.emptyNew()
    return Event.new(ProductionTakeOutEvent_mt)
end

function ProductionTakeOutEvent.new(placeable, fillTypeIndex)
    local self = ProductionTakeOutEvent.emptyNew()
    self.placeable, self.fillTypeIndex = placeable, fillTypeIndex
    return self
end

function ProductionTakeOutEvent:writeStream(streamId, connection)
    NetworkUtil.writeNodeObject(streamId, self.placeable)
    streamWriteUInt16(streamId, self.fillTypeIndex)
end

function ProductionTakeOutEvent:readStream(streamId, connection)
    self.placeable = NetworkUtil.readNodeObject(streamId)
    self.fillTypeIndex = streamReadUInt16(streamId)
    self:run(connection)
end

function ProductionTakeOutEvent:run(connection)
    if not connection:getIsServer() then
        ProductionTrade:executeTakeOut(self.placeable, self.fillTypeIndex, connection)
    end
end

function ProductionTakeOutEvent.send(placeable, fillTypeIndex)
    if g_server ~= nil then
        ProductionTrade:executeTakeOut(placeable, fillTypeIndex, nil)
    else
        g_client:getServerConnection():sendEvent(ProductionTakeOutEvent.new(placeable, fillTypeIndex))
    end
end
