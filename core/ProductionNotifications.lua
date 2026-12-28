-- ProductionNotifications.lua
-- Side notifications for productions. Built on the server (where productions run)
-- and sent to every client together with the owning farm and building, so each
-- player only sees their own farm's alerts and can mute a building locally.

ProductionNotifications = {}

ProductionNotifications.cooldowns = {}
ProductionNotifications.COOLDOWN_TIME_SHORT = 30000
ProductionNotifications.COOLDOWN_TIME_LONG = 600000

-- ------------------------------------------------------------------
-- Network event: message + farm (0 = everyone) + building key ("" = none)
-- ------------------------------------------------------------------

ProductionNotificationEvent = {}
ProductionNotificationEvent_mt = Class(ProductionNotificationEvent, Event)
InitEventClass(ProductionNotificationEvent, "ProductionNotificationEvent")

function ProductionNotificationEvent.emptyNew()
    return Event.new(ProductionNotificationEvent_mt)
end

function ProductionNotificationEvent.new(message, notificationType, farmId, buildingKey)
    local self = ProductionNotificationEvent.emptyNew()
    self.message = message
    self.notificationType = notificationType or FSBaseMission.INGAME_NOTIFICATION_INFO
    self.farmId = farmId or 0
    self.buildingKey = buildingKey or ""
    return self
end

function ProductionNotificationEvent:readStream(streamId, connection)
    self.message = streamReadString(streamId)
    self.notificationType = streamReadUInt8(streamId)
    self.farmId = streamReadUInt8(streamId)
    self.buildingKey = streamReadString(streamId)
    self:run(connection)
end

function ProductionNotificationEvent:writeStream(streamId, connection)
    streamWriteString(streamId, self.message)
    streamWriteUInt8(streamId, self.notificationType)
    streamWriteUInt8(streamId, self.farmId or 0)
    streamWriteString(streamId, self.buildingKey or "")
end

function ProductionNotificationEvent:run(connection)
    -- Only clients display these (the connection is then the server connection)
    if connection:getIsServer() then
        ProductionNotifications.showFiltered(self.message, self.notificationType, self.farmId, self.buildingKey)
    end
end

-- ------------------------------------------------------------------
-- Display
-- ------------------------------------------------------------------

function ProductionNotifications.showNotification(message, notificationType, playSound)
    if not g_currentMission or not g_currentMission.hud then
        return
    end
    notificationType = notificationType or FSBaseMission.INGAME_NOTIFICATION_INFO
    local sound = nil
    if playSound ~= false and GuiSoundPlayer ~= nil then
        sound = GuiSoundPlayer.SOUND_SAMPLES.NOTIFICATION
    end
    local duration = ProductionSettings and ProductionSettings.notificationDuration or 5000
    g_currentMission.hud:addSideNotification(notificationType, message, duration, sound)
end

-- Shows a message if it is for this player's farm and its building is not muted
function ProductionNotifications.showFiltered(message, notificationType, farmId, buildingKey)
    if farmId ~= nil and farmId ~= 0 and farmId ~= ProductionUtil.getFarmId() then return end
    if buildingKey ~= nil and buildingKey ~= "" and ProductionUserData ~= nil
       and ProductionUserData:isBuildingMuted(buildingKey) then
        return
    end
    ProductionNotifications.showNotification(message, notificationType)
end

-- Server: show locally (host) and send to every client; each client filters
function ProductionNotifications.broadcastNotification(message, notificationType, farmId, buildingKey)
    if not g_server then
        return
    end
    if g_dedicatedServer == nil then
        ProductionNotifications.showFiltered(message, notificationType, farmId, buildingKey)
    end
    if g_currentMission.missionDynamicInfo.isMultiplayer then
        g_server:broadcastEvent(ProductionNotificationEvent.new(message, notificationType, farmId, buildingKey))
    end
end

function ProductionNotifications.isOnCooldown(key, currentTime, cooldownTime)
    local last = ProductionNotifications.cooldowns[key]
    return last ~= nil and currentTime - last < cooldownTime
end

function ProductionNotifications.setCooldown(key, currentTime)
    ProductionNotifications.cooldowns[key] = currentTime
end

function ProductionNotifications.getLocationName(productionPoint)
    if not productionPoint then
        return g_i18n:getText("production_notify_unknown_location")
    end
    local placeable = productionPoint.owningPlaceable
    if placeable ~= nil then
        if placeable.getName then return placeable:getName() end
        if placeable.typeName then return placeable.typeName end
    end
    return productionPoint.name or g_i18n:getText("production_notify_production_facility")
end

local function fillTypeList(entries)
    local names = {}
    for _, entry in ipairs(entries or {}) do
        local fillType = g_fillTypeManager:getFillTypeByIndex(entry.type)
        if fillType then table.insert(names, fillType.title) end
    end
    return table.concat(names, ", ")
end

-- One notification about a recipe at a production point.
--   kind        - cooldown key prefix
--   settingName - ProductionSettings toggle that must be on
--   textKey     - l10n format: recipe, facility[, extra]
local function notifyRecipe(kind, settingName, textKey, cooldown, notificationType, productionPoint, production, extra)
    if not ProductionSettings or not ProductionSettings[settingName] then return end
    if not productionPoint or not ProductionUtil.isRealFarm(productionPoint.ownerFarmId) then return end

    local currentTime = g_currentMission.time
    local key = string.format("%s_%s_%s", kind, tostring(productionPoint), tostring(production.id))
    if ProductionNotifications.isOnCooldown(key, currentTime, cooldown) then return end

    local message = string.format(g_i18n:getText(textKey), production.name or "Production",
        ProductionNotifications.getLocationName(productionPoint), extra)
    ProductionNotifications.broadcastNotification(message, notificationType, productionPoint.ownerFarmId,
        ProductionUtil.getBuildingKey(productionPoint.owningPlaceable))
    ProductionNotifications.setCooldown(key, currentTime)
end

local SHORT, LONG = ProductionNotifications.COOLDOWN_TIME_SHORT, ProductionNotifications.COOLDOWN_TIME_LONG

function ProductionNotifications.notifyProductionStarted(point, production)
    notifyRecipe("start", "notifySmartControl", "production_notify_started", SHORT,
        FSBaseMission.INGAME_NOTIFICATION_OK, point, production)
end

function ProductionNotifications.notifyProductionResumed(point, production)
    notifyRecipe("resumed", "notifySmartControl", "production_notify_resumed", SHORT,
        FSBaseMission.INGAME_NOTIFICATION_OK, point, production)
end

function ProductionNotifications.notifyProductionStopped(point, production, reason)
    notifyRecipe("stop", "notifySmartControl", "production_notify_stopped", SHORT,
        FSBaseMission.INGAME_NOTIFICATION_INFO, point, production,
        reason or g_i18n:getText("production_notify_reason_unknown"))
end

function ProductionNotifications.notifyInputsRestored(point, production)
    notifyRecipe("inputs_restored", "notifySmartControl", "production_notify_inputs_restored", SHORT,
        FSBaseMission.INGAME_NOTIFICATION_OK, point, production)
end

function ProductionNotifications.notifyOutOfInputs(point, production, emptyInputs)
    notifyRecipe("out_of_input", "notifyLowInputs", "production_notify_out_of_inputs", LONG,
        FSBaseMission.INGAME_NOTIFICATION_CRITICAL, point, production, fillTypeList(emptyInputs))
end

function ProductionNotifications.notifyLowInputs(point, production, lowInputs)
    notifyRecipe("low_input", "notifyLowInputs", "production_notify_low_inputs", LONG,
        FSBaseMission.INGAME_NOTIFICATION_CRITICAL, point, production, fillTypeList(lowInputs))
end

function ProductionNotifications.notifyHighOutputs(point, production, fullOutputs)
    notifyRecipe("high_output", "notifyHighOutputs", "production_notify_high_outputs", LONG,
        FSBaseMission.INGAME_NOTIFICATION_CRITICAL, point, production, fillTypeList(fullOutputs))
end

-- A building's pallet spawn area is blocked (server)
function ProductionNotifications.notifyPalletBlocked(point)
    if not ProductionSettings or not ProductionSettings.notifyHighOutputs then return end
    if point == nil or not ProductionUtil.isRealFarm(point.ownerFarmId) then return end
    local currentTime = g_currentMission.time
    local key = "pallet_blocked_" .. tostring(point)
    if ProductionNotifications.isOnCooldown(key, currentTime, LONG) then return end
    local message = string.format(g_i18n:getText("pm_pallet_blocked"), ProductionNotifications.getLocationName(point))
    ProductionNotifications.broadcastNotification(message, FSBaseMission.INGAME_NOTIFICATION_CRITICAL,
        point.ownerFarmId, ProductionUtil.getBuildingKey(point.owningPlaceable))
    ProductionNotifications.setCooldown(key, currentTime)
end

function ProductionNotifications.clearCooldowns()
    ProductionNotifications.cooldowns = {}
end
