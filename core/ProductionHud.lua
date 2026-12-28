-- ProductionHud.lua
-- A small on-screen list of the farm's current problems (from ProductionTasks), plus
-- the two hotkeys: open the Productions Manager tab, and show / hide this HUD.
--
-- A problem stays on the HUD for as long as its condition holds, because the task
-- list is rebuilt from live data every few seconds. Muted tasks are left out.
-- Position, size, number of lines and the lowest severity shown are personal
-- settings.

ProductionHud = {}

ProductionHud.ACTION_OPEN = "SHOW_PRODUCTION_DLG"
ProductionHud.ACTION_TOGGLE_HUD = "PM_TOGGLE_HUD"

ProductionHud.MARGIN_X = 0.015
-- Top of the list for each position (normalised screen y); bottom positions stay
-- clear of the minimap and the vehicle HUD
ProductionHud.ANCHOR_Y = { 0.80, 0.70, 0.42, 0.42 }
ProductionHud.TEXT_SIZE = 0.013
ProductionHud.MAX_WIDTH = 0.30

ProductionHud.SEVERITY_COLORS = {
    [1] = {0.85, 0.85, 0.85, 1},
    [2] = {1, 0.75, 0.2, 1},
    [3] = {1, 0.35, 0.3, 1},
}

local function setting(name, fallback)
    if ProductionSettings == nil or ProductionSettings[name] == nil then return fallback end
    return ProductionSettings[name]
end

local function isHidden()
    if g_currentMission == nil or g_gui == nil then return true end
    if g_gui:getIsGuiVisible() then return true end
    local hud = g_currentMission.hud
    if hud ~= nil and hud.getIsVisible ~= nil and not hud:getIsVisible() then return true end
    return g_noHudModeEnabled == true
end

-- Shortens a line to fit the HUD width
local function fit(text, size, maxWidth)
    if getTextWidth == nil or getTextWidth(size, text) <= maxWidth then return text end
    local cut = text
    while #cut > 4 and getTextWidth(size, cut .. "...") > maxWidth do
        cut = string.sub(cut, 1, #cut - 1)
    end
    return cut .. "..."
end

function ProductionHud:draw()
    if not setting("hudEnabled", false) or isHidden() or ProductionTasks == nil then return end

    local minSeverity = setting("hudMinSeverity", 2)
    local lines = {}
    for _, task in ipairs(ProductionTasks:getTasks(false)) do
        if task.severity >= minSeverity then table.insert(lines, task) end
    end
    if #lines == 0 then return end

    local scale = setting("hudScale", 1)
    local size = self.TEXT_SIZE * scale
    local lineHeight = size * 1.35
    local maxLines = setting("hudLines", 5)
    local shown = math.min(#lines, maxLines)
    local width = self.MAX_WIDTH * scale
    local position = setting("hudPosition", 1)
    local right = position == 2 or position == 4
    local x = right and (1 - self.MARGIN_X - width) or self.MARGIN_X
    local top = self.ANCHOR_Y[position] or self.ANCHOR_Y[1]
    local rows = shown + 1 + (#lines > shown and 1 or 0)
    local height = rows * lineHeight + size * 0.6

    if drawFilledRect ~= nil then
        drawFilledRect(x - size * 0.4, top - height, width + size * 0.8, height + size * 0.3, 0, 0, 0, 0.55)
    end

    setTextAlignment(RenderText.ALIGN_LEFT)
    setTextBold(true)
    setTextColor(1, 0.85, 0.1, 1)
    local y = top - lineHeight
    renderText(x, y, size, ProductionUtil.text("pi_hud_title", #lines))
    setTextBold(false)

    for i = 1, shown do
        local task = lines[i]
        local color = self.SEVERITY_COLORS[task.severity] or self.SEVERITY_COLORS[1]
        setTextColor(color[1], color[2], color[3], color[4])
        y = y - lineHeight
        renderText(x, y, size, fit(task.text, size, width))
    end
    if #lines > shown then
        setTextColor(0.65, 0.65, 0.65, 1)
        y = y - lineHeight
        renderText(x, y, size, ProductionUtil.text("pi_hud_more", #lines - shown))
    end

    -- Leave the render state as the game expects it
    setTextColor(1, 1, 1, 1)
    setTextBold(false)
    setTextAlignment(RenderText.ALIGN_LEFT)
end

-- ------------------------------------------------------------------
-- Hotkeys
-- ------------------------------------------------------------------

function ProductionHud.onOpenMenu()
    if g_gui == nil or g_gui:getIsGuiVisible() then return end
    local frame = ProductionOverview ~= nil and ProductionOverview.menuFrame or nil
    local menu = g_gui.screenControllers ~= nil and g_gui.screenControllers[InGameMenu] or nil
    g_gui:showGui("InGameMenu")
    if frame ~= nil and menu ~= nil and menu.goToPage ~= nil then
        local ok, err = pcall(menu.goToPage, menu, frame)
        if not ok then Logging.warning("[ProductionsManager] Could not open the Productions Manager tab (%s)", tostring(err)) end
    end
end

function ProductionHud.onToggleHud()
    if ProductionSettings == nil then return end
    ProductionSettings.setValue("hudEnabled", not ProductionSettings.hudEnabled)
    ProductionSettings.saveSettings()
    ProductionSettings.updateUIControls()
end

local function register(actionName, callback)
    local action = InputAction ~= nil and InputAction[actionName] or nil
    if action == nil or g_inputBinding == nil then return end
    local ok, eventId = g_inputBinding:registerActionEvent(action, ProductionHud, callback,
        false, true, false, true, nil, true)
    if ok and eventId ~= nil then
        g_inputBinding:setActionEventTextPriority(eventId, GS_PRIO_VERY_LOW)
        g_inputBinding:setActionEventTextVisibility(eventId, false)
    end
end

if PlayerInputComponent ~= nil and PlayerInputComponent.registerGlobalPlayerActionEvents ~= nil then
    PlayerInputComponent.registerGlobalPlayerActionEvents = Utils.appendedFunction(
        PlayerInputComponent.registerGlobalPlayerActionEvents,
        function(component, controlling)
            register(ProductionHud.ACTION_OPEN, ProductionHud.onOpenMenu)
            register(ProductionHud.ACTION_TOGGLE_HUD, ProductionHud.onToggleHud)
        end)
end
