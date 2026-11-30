-- Options.lua: the settings page under Game Menu > Options > AddOns > QuestSync.
--
-- /qsync options, the gear on the window, and right-clicking the minimap button open it.

local _, ns = ...

local page, category
local checks = {}

local function TomTomLoaded()
    return rawget(_G, "TomTom") ~= nil
end

--------------------------------------------------------------------------------------------
-- Controls
--------------------------------------------------------------------------------------------

--- A checkbox bound to one setting. `get`/`set` override plain ns.settings[key] access;
--- `problem` returns a warning when the option can't take effect right now.
local function Check(spec)
    local c = CreateFrame("CheckButton", nil, page, "UICheckButtonTemplate")
    c:SetSize(26, 26)
    c.label = c:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    c.label:SetPoint("LEFT", c, "RIGHT", 4, 1)
    c.label:SetText(spec.label)
    c:SetHitRectInsets(0, -(c.label:GetStringWidth() + 8), 0, 0) -- the label is clickable too
    c.spec = spec

    c:SetScript("OnClick", function(self)
        local on = self:GetChecked() and true or false
        if spec.set then spec.set(on) else ns.settings[spec.key] = on end
        PlaySound(on and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON or SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_OFF)
    end)
    ns.SetTip(c, function()
        local lines = { spec.tip }
        local problem = spec.problem and spec.problem()
        if problem then lines[#lines + 1] = "!" .. problem end
        return spec.label, lines
    end)
    checks[#checks + 1] = c
    return c
end

local function Button(label, width, onClick, build)
    local b = CreateFrame("Button", nil, page, "UIPanelButtonTemplate")
    b:SetSize(width, 24)
    b:SetText(label)
    b:SetScript("OnClick", onClick)
    ns.SetTip(b, build)
    return b
end

--- One "Name: status" line with a hover explanation.
local function StatusLine(anchor, label, build)
    local f = CreateFrame("Frame", nil, page)
    f:SetSize(420, 18)
    f:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -4)
    f:EnableMouse(true)
    f.text = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.text:SetPoint("LEFT")
    f.label = label
    f.Update = function(self)
        local ok, state, _, _ = build()
        self.text:SetText(("%s: %s"):format(self.label,
            ok and ("|cff4dff4d" .. state .. "|r") or ("|cffff8040" .. state .. "|r")))
    end
    ns.SetTip(f, function()
        local _, _, title, lines = build()
        return title, lines
    end)
    return f
end

local function Refresh()
    for _, c in ipairs(checks) do
        local spec = c.spec
        local value
        if spec.get then value = spec.get() else value = ns.settings[spec.key] end
        c:SetChecked(value and true or false)
        local problem = spec.problem and spec.problem()
        c.label:SetTextColor(problem and 0.6 or 1, problem and 0.6 or 1, problem and 0.6 or 1)
    end
    for _, f in ipairs(page.status) do f:Update() end
end

--------------------------------------------------------------------------------------------
-- Page
--------------------------------------------------------------------------------------------

local function CreatePage()
    page = CreateFrame("Frame")
    page.name = "QuestSync"
    page:Hide()

    local icon = page:CreateTexture(nil, "ARTWORK")
    icon:SetTexture(ns.ICON)
    icon:SetSize(24, 24)
    icon:SetPoint("TOPLEFT", 16, -16)

    local title = page:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("LEFT", icon, "RIGHT", 6, 0)
    title:SetText("QuestSync  " .. ns.VERSION_TEXT)

    local desc = page:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    desc:SetPoint("TOPLEFT", icon, "BOTTOMLEFT", 0, -8)
    desc:SetPoint("RIGHT", page, "RIGHT", -16, 0)
    desc:SetJustifyH("LEFT")
    desc:SetText("Compares your quest log with your group's: what they're missing, what you're missing, " ..
        "and where each quest giver stands. Hover any option for details.")

    local y = -76
    local function Place(c)
        c:SetPoint("TOPLEFT", 16, y)
        y = y - 30
    end

    Place(Check({
        label = "Show the minimap button",
        tip = "The question mark on the minimap. Click it to open QuestSync, right-click for this page. " ..
            "It's also in the addon compartment on the minimap either way.",
        get = function() return not ns.settings.minimap.hide end,
        set = function(on) ns.SetMinimapShown(on) end,
    }))
    Place(Check({
        key = "autoReply",
        label = "Answer !quests in group chat",
        tip = "When anyone in your party or raid types !quests (or !qsync), the quest differences are posted " ..
            "to group chat. If several people run QuestSync, only one of them answers.",
    }))
    Place(Check({
        key = "openMap",
        label = "Open the world map when clicking a quest",
        tip = "After pinning a quest giver, open the world map on that zone. In combat the pin is still placed " ..
            "but the map stays closed.",
        problem = function()
            return ns.DBWarning() and ("Clicking a quest needs QuestieDB. " .. ns.DBWarning())
        end,
    }))
    Place(Check({
        key = "useTomTom",
        label = "Add a TomTom waypoint too",
        tip = "Besides the map pin and the game's own waypoint, add a TomTom arrow to the quest giver.",
        problem = function()
            if not TomTomLoaded() then return "TomTom isn't installed or enabled, so this does nothing." end
            return ns.DBWarning() and ("Waypoints need QuestieDB. " .. ns.DBWarning())
        end,
    }))
    Place(Check({
        key = "showShared",
        label = "Expand \"Everyone has\" in the window",
        tip = "Show the quests every group member has, not just the differences. You can also click the " ..
            "section's heading in the window.",
        set = function(on) ns.SetSharedExpanded(on) end,
    }))

    local open = Button("Open QuestSync", 150, function()
        if SettingsPanel and SettingsPanel:IsShown() then HideUIPanel(SettingsPanel) end
        if not ns.IsWindowShown() then ns.ToggleWindow() end
    end, function() return "Open QuestSync", { "Closes this page and opens the QuestSync window." } end)
    open:SetPoint("TOPLEFT", 16, y - 10)

    local share = Button("Post differences", 150, ns.ShareToChat, function()
        local lines = { "Posts the quest differences to group chat now." }
        if not IsInGroup() then lines[#lines + 1] = "!You're not in a group, so it's printed to your own chat window." end
        return "Post differences", lines
    end)
    share:SetPoint("LEFT", open, "RIGHT", 8, 0)

    local clear = Button("Clear map pins", 150, ns.ClearPins, function()
        local lines = { "Removes the quest giver pins and waypoint QuestSync placed." }
        if ns.DBWarning() then lines[#lines + 1] = "!Pins need QuestieDB, so there's nothing to clear. " .. ns.DBWarning() end
        return "Clear map pins", lines
    end)
    clear:SetPoint("TOPLEFT", open, "BOTTOMLEFT", 0, -8)

    local reset = Button("Reset window position", 150, function()
        ns.ResetWindow()
        ns.Print("The window is back in the middle of the screen.")
    end, function()
        return "Reset window position", { "Moves the QuestSync window back to the middle of the screen at its default size." }
    end)
    reset:SetPoint("LEFT", clear, "RIGHT", 8, 0)

    local statusTitle = page:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    statusTitle:SetPoint("TOPLEFT", clear, "BOTTOMLEFT", 0, -20)
    statusTitle:SetText("Optional addons")

    page.status = {}
    local questieDB = StatusLine(statusTitle, "QuestieDB", function()
        local problem = ns.DBWarning()
        if problem then
            return false, "not available", "QuestieDB", {
                "!" .. problem,
                "Without it there are no quest givers, zones, levels or map pins; " ..
                "comparing quest logs and chat sharing still work.",
            }
        end
        return true, "loaded", "QuestieDB", { "Quest givers, zones, levels and map pins come from QuestieDB." }
    end)
    page.status[#page.status + 1] = questieDB

    local questie = StatusLine(questieDB, "Questie", function()
        if ns.QuestieRunning() then
            return true, "running", "Questie", { "Quest givers get Questie pins on the world map and minimap." }
        end
        return false, "not running", "Questie", {
            "!Questie isn't running, so clicking a quest places only the game's own waypoint, no Questie pins.",
        }
    end)
    page.status[#page.status + 1] = questie

    local tomtom = StatusLine(questie, "TomTom", function()
        if TomTomLoaded() then
            return true, "loaded", "TomTom", { "Quest givers also get a TomTom waypoint, if that option is on." }
        end
        return false, "not loaded", "TomTom", { "!TomTom isn't installed or enabled; the TomTom option does nothing." }
    end)
    page.status[#page.status + 1] = tomtom

    local slash = page:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    slash:SetPoint("TOPLEFT", tomtom, "BOTTOMLEFT", 0, -16)
    slash:SetText("/qsync opens the window   -   /qsync help lists every command")

    page:SetScript("OnShow", Refresh)

    if Settings and Settings.RegisterCanvasLayoutCategory then
        category = Settings.RegisterCanvasLayoutCategory(page, page.name)
        Settings.RegisterAddOnCategory(category)
    elseif InterfaceOptions_AddCategory then
        InterfaceOptions_AddCategory(page)
    end
end

function ns.OpenOptions()
    if not page then return end
    if category and Settings and Settings.OpenToCategory then
        local id = category.GetID and category:GetID() or category.ID
        Settings.OpenToCategory(id)
    elseif InterfaceOptionsFrame_OpenToCategory then
        InterfaceOptionsFrame_OpenToCategory(page)
        InterfaceOptionsFrame_OpenToCategory(page) -- the old panel needs two calls the first time
    end
end

ns.On("LOADED", CreatePage)
