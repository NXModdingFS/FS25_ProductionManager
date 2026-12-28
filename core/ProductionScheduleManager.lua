-- ProductionScheduleManager.lua
-- Per-recipe schedules: the months a recipe may run and, optionally, the hours of
-- the day. The server owns the data, keeps it in the savegame and enforces it on
-- every month and hour change; clients receive it on join and send edits as events.
--
-- Entry: { months = { [1..12] = true }, scheduleEnabled = bool,
--          startHour = 0..23, endHour = 1..24 }
--   no months ticked  -> every month allowed
--   startHour 0, endHour 24 -> all day; start > end wraps past midnight (22-6)

ProductionScheduleManager = {}

ProductionScheduleManager.modDir  = g_currentModDirectory
ProductionScheduleManager.modName = g_currentModName

ProductionScheduleManager.SAVE_FILE = "productionSchedules.xml"

-- UI context: written by the schedule editor, read back by commitFromUI()
ProductionScheduleManager.ctxPointKey        = nil
ProductionScheduleManager.ctxProdId          = nil
ProductionScheduleManager.ctxProdName        = nil
ProductionScheduleManager.ctxMonths          = nil
ProductionScheduleManager.ctxScheduleEnabled = nil
ProductionScheduleManager.ctxStartHour       = 0
ProductionScheduleManager.ctxEndHour         = 24

-- data[pointKey][prodId] = entry
ProductionScheduleManager.data = {}
-- runtime[pointKey] = productionPoint
ProductionScheduleManager.runtime = {}
ProductionScheduleManager.lastPeriod = nil

local function resolvePeriod()
    if g_currentMission == nil or g_currentMission.environment == nil then return nil end
    local env = g_currentMission.environment
    return env.currentPeriod or env.currentMonth
end

local function resolveHour()
    local env = g_currentMission ~= nil and g_currentMission.environment or nil
    if env == nil then return nil end
    if env.currentHour ~= nil then return env.currentHour end
    if env.dayTime ~= nil then return math.floor(env.dayTime / 3600000) % 24 end
    return nil
end

local function getPointKey(pp)
    if pp == nil then return nil end
    local op = pp.owningPlaceable
    if op ~= nil then
        if op.uniqueId ~= nil then return tostring(op.uniqueId) end
        if op.id ~= nil then
            local num = tonumber(op.id)
            if num ~= nil then return tostring(num) end
        end
    end
    if pp.uniqueId ~= nil then return tostring(pp.uniqueId) end
    if pp.id ~= nil then
        local num = tonumber(pp.id)
        if num ~= nil then return tostring(num) end
    end
    return tostring(pp)
end

local function clampHour(value, default, low, high)
    value = tonumber(value)
    if value == nil then return default end
    return math.max(low, math.min(high, math.floor(value)))
end

local function normalizeEntry(rawEntry)
    local entry = { months = {}, scheduleEnabled = false, startHour = 0, endHour = 24 }
    if type(rawEntry) ~= "table" then return entry end
    if type(rawEntry.months) == "table" then
        for k, v in pairs(rawEntry.months) do
            local m = tonumber(k)
            if m ~= nil and m >= 1 and m <= 12 and v == true then
                entry.months[m] = true
            end
        end
    end
    entry.scheduleEnabled = rawEntry.scheduleEnabled == true
    entry.startHour = clampHour(rawEntry.startHour, 0, 0, 23)
    entry.endHour = clampHour(rawEntry.endHour, 24, 1, 24)
    return entry
end

local function monthAllowed(months, period)
    if months == nil or period == nil then return true end
    if next(months) == nil then return true end
    return months[period] == true
end

local function hourAllowed(startHour, endHour, hour)
    if hour == nil then return true end
    startHour, endHour = startHour or 0, endHour or 24
    if startHour == 0 and endHour == 24 then return true end
    if startHour == endHour then return true end
    if startHour < endHour then
        return hour >= startHour and hour < endHour
    end
    return hour >= startHour or hour < endHour     -- window past midnight
end

-- True when an entry lets its recipe run right now
function ProductionScheduleManager:isAllowedNow(entry, period, hour)
    entry = normalizeEntry(entry)
    return monthAllowed(entry.months, period or resolvePeriod())
        and hourAllowed(entry.startHour, entry.endHour, hour or resolveHour())
end

function ProductionScheduleManager.formatHours(entry)
    entry = normalizeEntry(entry)
    if entry.startHour == 0 and entry.endHour == 24 then return g_i18n:getText("PS_HOURS_ALLDAY") end
    return string.format("%02d:00-%02d:00", entry.startHour, entry.endHour % 24)
end

-- ------------------------------------------------------------------
-- Persistence (server, savegame folder)
-- ------------------------------------------------------------------

local function savegamePath()
    local info = g_currentMission ~= nil and g_currentMission.missionInfo or nil
    if info == nil or info.savegameDirectory == nil then return nil end
    return info.savegameDirectory .. "/" .. ProductionScheduleManager.SAVE_FILE
end

local function legacyPath()
    return Utils.getFilename("modSettings/ProductionSettings.xml", getUserProfileAppPath())
end

-- Reads "<root>.schedules.point(i)" blocks into a fresh table
local function readSchedules(xmlFile, root)
    local data = {}
    local i = 0
    while true do
        local pBase = string.format("%s.schedules.point(%d)", root, i)
        if not hasXMLProperty(xmlFile, pBase) then break end
        local key = getXMLString(xmlFile, pBase .. "#key")
        if key ~= nil then
            data[key] = {}
            local j = 0
            while true do
                local eBase = string.format("%s.production(%d)", pBase, j)
                if not hasXMLProperty(xmlFile, eBase) then break end
                local prodId = getXMLString(xmlFile, eBase .. "#id")
                if prodId ~= nil then
                    local enabled = getXMLBool(xmlFile, eBase .. "#scheduleEnabled")
                    local entry = {
                        months = {},
                        scheduleEnabled = enabled == nil and true or enabled,
                        startHour = getXMLInt(xmlFile, eBase .. "#startHour"),
                        endHour = getXMLInt(xmlFile, eBase .. "#endHour"),
                    }
                    local k = 0
                    while true do
                        local mKey = string.format("%s.month(%d)", eBase, k)
                        if not hasXMLProperty(xmlFile, mKey) then break end
                        local month = getXMLInt(xmlFile, mKey .. "#n")
                        if month ~= nil then entry.months[month] = true end
                        k = k + 1
                    end
                    data[key][prodId] = normalizeEntry(entry)
                end
                j = j + 1
            end
        end
        i = i + 1
    end
    return data
end

function ProductionScheduleManager:saveToSavegame()
    local path = savegamePath()
    if path == nil then return end
    -- A fresh file every save, so removed months and recipes never linger
    local xmlFile = createXMLFile("ProductionSchedules", path, "productionSchedules")
    if xmlFile == nil or xmlFile == 0 then return end

    local i = 0
    for pointKey, prodTable in pairs(self.data) do
        if next(prodTable) ~= nil then
            local pBase = string.format("productionSchedules.schedules.point(%d)", i)
            setXMLString(xmlFile, pBase .. "#key", pointKey)
            local j = 0
            for prodId, rawEntry in pairs(prodTable) do
                local entry = normalizeEntry(rawEntry)
                local eBase = string.format("%s.production(%d)", pBase, j)
                setXMLString(xmlFile, eBase .. "#id", tostring(prodId))
                setXMLBool(xmlFile, eBase .. "#scheduleEnabled", entry.scheduleEnabled)
                setXMLInt(xmlFile, eBase .. "#startHour", entry.startHour)
                setXMLInt(xmlFile, eBase .. "#endHour", entry.endHour)
                local k = 0
                for m = 1, 12 do
                    if entry.months[m] then
                        setXMLInt(xmlFile, string.format("%s.month(%d)#n", eBase, k), m)
                        k = k + 1
                    end
                end
                j = j + 1
            end
            i = i + 1
        end
    end

    saveXMLFile(xmlFile)
    delete(xmlFile)
end

-- Loads the savegame's schedules. A save without its own file falls back once to
-- the schedules older versions kept in modSettings (keyed by building id, so only
-- the buildings of this map pick them up); they are written to the savegame on the
-- next save.
function ProductionScheduleManager:loadFromSavegame()
    self.data = {}
    local path = savegamePath()
    if path ~= nil and fileExists(path) then
        local xmlFile = loadXMLFile("ProductionSchedules", path)
        if xmlFile ~= nil and xmlFile ~= 0 then
            self.data = readSchedules(xmlFile, "productionSchedules")
            delete(xmlFile)
        end
        return
    end

    local legacy = legacyPath()
    if fileExists(legacy) then
        local xmlFile = loadXMLFile("ProductionScheduleLegacy", legacy)
        if xmlFile ~= nil and xmlFile ~= 0 then
            self.data = readSchedules(xmlFile, "production")
            delete(xmlFile)
            self.migrated = true
        end
    end
end

-- ------------------------------------------------------------------
-- Enforcement (server)
-- ------------------------------------------------------------------

function ProductionScheduleManager:rebuildRuntimeMap()
    self.runtime = {}
    if g_currentMission == nil or g_currentMission.productionChainManager == nil then return end
    for _, pp in pairs(g_currentMission.productionChainManager.productionPoints) do
        local key = getPointKey(pp)
        if key ~= nil then
            self.runtime[key] = pp
            -- Legacy aliases so old saves still resolve
            if pp.uniqueId ~= nil and self.runtime[tostring(pp.uniqueId)] == nil then
                self.runtime[tostring(pp.uniqueId)] = pp
            end
            if pp.id ~= nil and self.runtime[tostring(pp.id)] == nil then
                self.runtime[tostring(pp.id)] = pp
            end
        end
    end
end

function ProductionScheduleManager:applyAll()
    if not ProductionUtil.isServer() then return end
    local period, hour = resolvePeriod(), resolveHour()
    for pointKey, prodTable in pairs(self.data) do
        local pp = self.runtime[pointKey]
        if pp ~= nil and prodTable ~= nil then
            for storedProdId, rawEntry in pairs(prodTable) do
                local entry = normalizeEntry(rawEntry)
                -- Stored ids go stale when a building or recipe goes away; check first so
                -- the base game does not log "unknown productionId" forever
                local live = type(pp.productionsIdToObj) == "table" and pp.productionsIdToObj[storedProdId] or nil
                if entry.scheduleEnabled and live ~= nil then
                    local enable = self:isAllowedNow(entry, period, hour)
                    if live.isEnabled ~= enable then
                        -- Lets the base game update its active list and inform clients
                        pp:setProductionState(storedProdId, enable)
                    end
                end
            end
        end
    end
end

function ProductionScheduleManager:onHourChanged()
    self:rebuildRuntimeMap()
    self:applyAll()
end

-- ------------------------------------------------------------------
-- Data access
-- ------------------------------------------------------------------

function ProductionScheduleManager:getPointKey(pp)
    return getPointKey(pp)
end

function ProductionScheduleManager:getCurrentPeriod()
    return resolvePeriod()
end

function ProductionScheduleManager:getEntry(pointKey, prodId)
    if self.data == nil or pointKey == nil or prodId == nil then return nil end
    local byPoint = self.data[tostring(pointKey)]
    if byPoint == nil then return nil end
    return normalizeEntry(byPoint[tostring(prodId)])
end

-- Applies one entry locally (both sides); the server then enforces it
function ProductionScheduleManager:setEntryLocal(pointKey, prodId, entry)
    if pointKey == nil or prodId == nil then return end
    self.data[pointKey] = self.data[pointKey] or {}
    self.data[pointKey][tostring(prodId)] = normalizeEntry(entry)
    if ProductionUtil.isServer() then
        self:rebuildRuntimeMap()
        self:applyAll()
    end
end

function ProductionScheduleManager:getFarmOfPoint(pointKey)
    self:rebuildRuntimeMap()
    local pp = self.runtime[pointKey]
    return pp ~= nil and pp.ownerFarmId or nil
end

-- The schedule editor's OK button
function ProductionScheduleManager:commitFromUI()
    local pointKey = self.ctxPointKey
    local prodId = self.ctxProdId
    if pointKey == nil or prodId == nil then
        print("[ProductionManager] commitFromUI: missing context, aborting")
        return
    end

    if not ProductionUtil.canManageFarm(self:getFarmOfPoint(pointKey)) then
        ProductionUtil.notifyDenied(nil)
        return
    end

    ProductionScheduleEvent.send(pointKey, tostring(prodId), {
        months = self.ctxMonths or {},
        scheduleEnabled = self.ctxScheduleEnabled == true,
        startHour = self.ctxStartHour or 0,
        endHour = self.ctxEndHour or 24,
    })
end

-- ------------------------------------------------------------------
-- Lifecycle
-- ------------------------------------------------------------------

function ProductionScheduleManager:loadMap(name)
    self.data = {}
    self.lastPeriod = nil
end

-- Called by ProductionRuntime once the savegame is available
function ProductionScheduleManager:onMissionLoaded()
    if ProductionUtil.isServer() then
        self:loadFromSavegame()
    end
    self.lastPeriod = resolvePeriod()
    self:rebuildRuntimeMap()
    if self.migrated then
        -- The old file was shared by every save: keep only this map's buildings
        local kept = 0
        for pointKey in pairs(self.data) do
            if self.runtime[pointKey] == nil then
                self.data[pointKey] = nil
            else
                kept = kept + 1
            end
        end
        self.migrated = false
        print(string.format("[ProductionManager] %d building schedule(s) migrated from modSettings into this savegame", kept))
    end
    self:applyAll()
end

function ProductionScheduleManager:update(dt)
    if g_currentMission == nil or not g_currentMission:getIsServer() then return end
    local period = resolvePeriod()
    if period ~= nil and period ~= self.lastPeriod then
        self.lastPeriod = period
        self:rebuildRuntimeMap()
        self:applyAll()
    end
end

function ProductionScheduleManager:deleteMap()
    self.data = {}
    self.runtime = {}
end

addModEventListener(ProductionScheduleManager)

-- ------------------------------------------------------------------
-- Network events
-- ------------------------------------------------------------------

local function writeEntry(streamId, entry)
    entry = normalizeEntry(entry)
    local mask = 0
    for m = 1, 12 do
        if entry.months[m] then mask = mask + 2 ^ (m - 1) end
    end
    streamWriteUInt16(streamId, mask)
    streamWriteBool(streamId, entry.scheduleEnabled)
    streamWriteUInt8(streamId, entry.startHour)
    streamWriteUInt8(streamId, entry.endHour)
end

local function readEntry(streamId)
    local mask = streamReadUInt16(streamId)
    local entry = { months = {} }
    for m = 1, 12 do
        if math.floor(mask / 2 ^ (m - 1)) % 2 == 1 then entry.months[m] = true end
    end
    entry.scheduleEnabled = streamReadBool(streamId)
    entry.startHour = streamReadUInt8(streamId)
    entry.endHour = streamReadUInt8(streamId)
    return normalizeEntry(entry)
end

-- One schedule change: client -> server (checked) -> everyone
ProductionScheduleEvent = {}
ProductionScheduleEvent_mt = Class(ProductionScheduleEvent, Event)
InitEventClass(ProductionScheduleEvent, "ProductionScheduleEvent")

function ProductionScheduleEvent.emptyNew()
    return Event.new(ProductionScheduleEvent_mt)
end

function ProductionScheduleEvent.new(pointKey, prodId, entry)
    local self = ProductionScheduleEvent.emptyNew()
    self.pointKey, self.prodId, self.entry = pointKey, prodId, entry
    return self
end

function ProductionScheduleEvent:writeStream(streamId, connection)
    streamWriteString(streamId, self.pointKey)
    streamWriteString(streamId, self.prodId)
    writeEntry(streamId, self.entry)
end

function ProductionScheduleEvent:readStream(streamId, connection)
    self.pointKey = streamReadString(streamId)
    self.prodId = streamReadString(streamId)
    self.entry = readEntry(streamId)
    self:run(connection)
end

function ProductionScheduleEvent:run(connection)
    if not connection:getIsServer() then
        -- We are the server and a client sent this
        local farmId = ProductionScheduleManager:getFarmOfPoint(self.pointKey)
        if not ProductionUtil.canManageFarm(farmId, connection) then
            ProductionUtil.notifyDenied(connection)
            return
        end
        ProductionScheduleManager:setEntryLocal(self.pointKey, self.prodId, self.entry)
        g_server:broadcastEvent(ProductionScheduleEvent.new(self.pointKey, self.prodId, self.entry), false)
        return
    end
    ProductionScheduleManager:setEntryLocal(self.pointKey, self.prodId, self.entry)
end

function ProductionScheduleEvent.send(pointKey, prodId, entry)
    if g_server ~= nil then
        ProductionScheduleManager:setEntryLocal(pointKey, prodId, entry)
        g_server:broadcastEvent(ProductionScheduleEvent.new(pointKey, prodId, entry), false)
    else
        g_client:getServerConnection():sendEvent(ProductionScheduleEvent.new(pointKey, prodId, entry))
    end
end

-- Every schedule: server -> joining client
ProductionScheduleSyncEvent = {}
ProductionScheduleSyncEvent_mt = Class(ProductionScheduleSyncEvent, Event)
InitEventClass(ProductionScheduleSyncEvent, "ProductionScheduleSyncEvent")

function ProductionScheduleSyncEvent.emptyNew()
    return Event.new(ProductionScheduleSyncEvent_mt)
end

function ProductionScheduleSyncEvent.new()
    return ProductionScheduleSyncEvent.emptyNew()
end

function ProductionScheduleSyncEvent:writeStream(streamId, connection)
    local entries = {}
    for pointKey, byProd in pairs(ProductionScheduleManager.data) do
        for prodId, entry in pairs(byProd) do
            table.insert(entries, { pointKey, prodId, entry })
        end
    end
    streamWriteInt32(streamId, #entries)
    for _, e in ipairs(entries) do
        streamWriteString(streamId, e[1])
        streamWriteString(streamId, tostring(e[2]))
        writeEntry(streamId, e[3])
    end
end

function ProductionScheduleSyncEvent:readStream(streamId, connection)
    ProductionScheduleManager.data = {}
    local count = streamReadInt32(streamId)
    for _ = 1, count do
        local pointKey = streamReadString(streamId)
        local prodId = streamReadString(streamId)
        local entry = readEntry(streamId)
        ProductionScheduleManager.data[pointKey] = ProductionScheduleManager.data[pointKey] or {}
        ProductionScheduleManager.data[pointKey][prodId] = entry
    end
end

function ProductionScheduleSyncEvent:run(connection)
end
