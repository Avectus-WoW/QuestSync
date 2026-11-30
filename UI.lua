-- UI.lua: the QuestSync window.
--
-- Three sections: quests the group is missing (that you have), quests you're missing (that
-- someone has), and quests everyone has. Click a quest to pin its giver and open the map;
-- shift-click links it in chat; the arrow on your own quests shares them with the group.
--
-- Every control has a tooltip, and any control whose action needs QuestieDB (or Questie,
-- or a group) says so in that tooltip when it's missing.

local _, ns = ...

local WIDTH, HEIGHT = 500, 470
local ROW_HEIGHT, HEADER_HEIGHT = 34, 22

local ICON_AVAILABLE = "Interface\\GossipFrame\\AvailableQuestIcon"
local ICON_ACTIVE = "Interface\\GossipFrame\\ActiveQuestIcon"
local ICON_SHARE = "Interface\\ChatFrame\\UI-ChatIcon-Chat-Up"
local ICON_PUSH = "Interface\\Buttons\\UI-SpellbookIcon-NextPage-Up"
local ICON_REFRESH = "Interface\\Buttons\\UI-RefreshButton"
local ICON_CLEAR = "Interface\\Buttons\\UI-GroupLoot-Pass-Up"
local ICON_OPTIONS = "Interface\\Buttons\\UI-OptionsButton"
local ICON_WARNING = "Interface\\DialogFrame\\UI-Dialog-Icon-AlertNew"

local frame, scroll, content, memberText, emptyText, warning
local rows, headers = {}, {}
local collapsed = {}

local function ColorText(text, r, g, b)
    return ("|cff%02x%02x%02x%s|r"):format(r * 255, g * 255, b * 255, text)
end

local function LevelColor(level)
    if level and GetQuestDifficultyColor then
        local c = GetQuestDifficultyColor(level)
        if c then return c.r, c.g, c.b end
    end
    return 1, 0.82, 0
end

--- Attach a tooltip to a frame. `build` returns title, lines; it runs on every hover so the
--- text reflects the current state (in a group? QuestieDB loaded? in combat?).
local function SetTip(f, build, anchor)
    f:SetScript("OnEnter", function(self)
        local title, lines = build(self)
        if title then ns.Tooltip(self, title, lines, anchor) end
    end)
    f:SetScript("OnLeave", GameTooltip_Hide)
end
ns.SetTip = SetTip

local function IconButton(parent, texture, build, onClick, size)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(size or 20, size or 20)
    b:SetNormalTexture(texture)
    b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    b:SetScript("OnClick", onClick)
    SetTip(b, build, "ANCHOR_TOP")
    return b
end

--- Warning lines for things QuestSync can't do right now; each starts with "!".
local function GroupWarning(lines)
    if not IsInGroup() then lines[#lines + 1] = "!You're not in a group." end
end

local function DBWarningLines(lines, what)
    local problem = ns.DBWarning()
    if problem then
        lines[#lines + 1] = "!" .. problem
        lines[#lines + 1] = "!" .. what
    end
end

--------------------------------------------------------------------------------------------
-- Quest actions
--------------------------------------------------------------------------------------------

--- Why this quest can't be shared right now, or nil if it can.
local function PushProblem(id)
    if InCombatLockdown() then return "You can't share a quest in combat." end
    if not IsInGroup() then return "You're not in a group." end
    if not C_QuestLog.IsPushableQuest(id) then return "This quest can't be shared." end
    return nil
end

local function PushQuest(id)
    local problem = PushProblem(id)
    if problem then
        ns.Print(ns.QuestInfo(id).name .. ": " .. problem)
        return
    end
    local previous = C_QuestLog.GetSelectedQuest()
    C_QuestLog.SetSelectedQuest(id)
    QuestLogPushQuest()
    if previous and previous > 0 then C_QuestLog.SetSelectedQuest(previous) end
end

local function LinkQuest(id)
    local link = C_QuestLog.GetQuestLink and C_QuestLog.GetQuestLink(id)
    if not link and rawget(_G, "GetQuestLink") then link = GetQuestLink(id) end
    ChatEdit_InsertLink(link or ns.QuestInfo(id).name)
end

--------------------------------------------------------------------------------------------
-- Rows
--------------------------------------------------------------------------------------------

local function RowTooltip(row)
    local d = row.data
    if not d then return nil end
    local info = ns.QuestInfo(d.id)
    local lines = {}
    if info.level then lines[#lines + 1] = { left = "Level", right = info.level } end
    if info.requiredLevel then lines[#lines + 1] = { left = "Requires level", right = info.requiredLevel } end
    if info.zone then lines[#lines + 1] = { left = "Zone", right = info.zone } end
    if info.giverName then
        local label = info.giverKind == "item" and "Starts from item" or "Quest giver"
        lines[#lines + 1] = { left = label, right = info.giverName }
    end
    if d.section == "youMissing" then
        local _, text = ns.MyStatus(d.id)
        lines[#lines + 1] = { text, 1, 1, 1 }
    end
    lines[#lines + 1] = ""
    if #d.holders > 0 then lines[#lines + 1] = { "Has it: " .. table.concat(d.holders, ", "), 0.3, 1, 0.3 } end
    if #d.missing > 0 then lines[#lines + 1] = { "Missing: " .. table.concat(d.missing, ", "), 1, 0.4, 0.4 } end
    if #d.unknown > 0 then
        lines[#lines + 1] = { "Unknown: " .. table.concat(d.unknown, ", "), 0.6, 0.6, 0.6 }
        lines[#lines + 1] = { "(they don't run QuestSync and the game can't tell)", 0.6, 0.6, 0.6 }
    end
    lines[#lines + 1] = ""

    if ns.DBWarning() then
        lines[#lines + 1] = "!Click does nothing: finding the quest giver and placing map pins need QuestieDB. " .. ns.DBWarning()
    else
        lines[#lines + 1] = ns.Hint("Click: show the quest giver on the map")
        if not info.giverName then
            lines[#lines + 1] = "!QuestieDB doesn't list who starts this quest."
        end
        if not ns.QuestieRunning() then
            lines[#lines + 1] = "!Questie isn't running, so only a map waypoint is placed (no Questie pins)."
        end
    end
    lines[#lines + 1] = ns.Hint("Shift-click: link it in chat")
    if ns.mine[d.id] then
        lines[#lines + 1] = ns.Hint("Arrow on the right: share it with your group")
    end
    return info.name, lines
end

local function PushTooltip(button)
    local d = button:GetParent().data
    if not d then return nil end
    local lines = { "Offers this quest to everyone in your group, like Share in the quest log." }
    local problem = PushProblem(d.id)
    if problem then lines[#lines + 1] = "!" .. problem end
    return "Share quest", lines
end

local function CreateRow()
    local row = CreateFrame("Button", nil, content)
    row:SetHeight(ROW_HEIGHT)
    row:RegisterForClicks("LeftButtonUp")
    row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")

    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(16, 16)
    row.icon:SetPoint("LEFT", 4, 0)

    row.push = IconButton(row, ICON_PUSH, PushTooltip, function(self)
        PushQuest(self:GetParent().data.id)
    end, 18)
    row.push:SetPoint("RIGHT", -2, 0)

    row.title = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    row.title:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 6, 6)
    row.title:SetJustifyH("LEFT")
    row.title:SetWordWrap(false)

    row.sub = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    row.sub:SetPoint("TOPLEFT", row.title, "BOTTOMLEFT", 0, -2)
    row.sub:SetJustifyH("LEFT")
    row.sub:SetWordWrap(false)

    row.who = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.who:SetPoint("TOPRIGHT", row, "TOPRIGHT", -24, -4)
    row.who:SetJustifyH("RIGHT")
    row.who:SetWordWrap(false)
    row.who:SetWidth(170)

    row.status = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    row.status:SetPoint("TOPRIGHT", row.who, "BOTTOMRIGHT", 0, -2)
    row.status:SetJustifyH("RIGHT")
    row.status:SetWidth(170)

    row.title:SetPoint("RIGHT", row.who, "LEFT", -8, 0)
    row.sub:SetPoint("RIGHT", row.who, "LEFT", -8, 0)

    row:SetScript("OnClick", function(self)
        if not self.data then return end
        if IsShiftKeyDown() then
            LinkQuest(self.data.id)
        else
            ns.Navigate(self.data.id)
        end
    end)
    SetTip(row, RowTooltip)
    return row
end

local function FillRow(row, d)
    row.data = d
    row:EnableMouse(true)
    local info = ns.QuestInfo(d.id)
    local levelTag = info.level and ("[" .. info.level .. "] ") or ""
    row.title:SetText(levelTag .. info.name)
    row.title:SetTextColor(LevelColor(info.level))

    local sub = {}
    if info.zone then sub[#sub + 1] = info.zone end
    if info.giverName then
        sub[#sub + 1] = (info.giverKind == "item" and "Item: " or "") .. info.giverName
    elseif ns.DBWarning() then
        sub[#sub + 1] = "Quest giver unknown (no QuestieDB)"
    else
        sub[#sub + 1] = "Quest giver unknown"
    end
    row.sub:SetText(table.concat(sub, "  -  "))

    row.status:SetText("")
    if d.section == "partyMissing" then
        row.icon:SetTexture(ICON_ACTIVE)
        row.icon:SetDesaturated(false)
        row.who:SetText(ColorText("Missing: ", 1, 0.4, 0.4) .. table.concat(d.missing, ", "))
        if #d.unknown > 0 then row.status:SetText("Unknown: " .. table.concat(d.unknown, ", ")) end
    elseif d.section == "youMissing" then
        local status, text = ns.MyStatus(d.id)
        row.icon:SetTexture(ICON_AVAILABLE)
        row.icon:SetDesaturated(status ~= "available")
        row.who:SetText(ColorText("Has: ", 0.3, 1, 0.3) .. table.concat(d.holders, ", "))
        if status == "available" then
            row.status:SetText(ColorText(text, 0.3, 1, 0.3))
        elseif status == "level" then
            row.status:SetText(ColorText(text, 1, 0.3, 0.3))
        else
            row.status:SetText(text)
        end
    else
        row.icon:SetTexture(ICON_ACTIVE)
        row.icon:SetDesaturated(true)
        row.who:SetText(#d.unknown > 0 and ("Unknown: " .. table.concat(d.unknown, ", ")) or "Everyone")
    end

    local mine = ns.mine[d.id] ~= nil
    row.push:SetShown(mine and IsInGroup() and C_QuestLog.IsPushableQuest(d.id))
end

--- A grey "nothing here" line under an empty section; not clickable.
local function FillPlaceholder(row, text)
    row.data = nil
    row:EnableMouse(false)
    row.icon:SetTexture(nil)
    row.title:SetText(text)
    row.title:SetTextColor(0.6, 0.6, 0.6)
    row.sub:SetText("")
    row.who:SetText("")
    row.status:SetText("")
    row.push:Hide()
end

local SECTIONS = {
    { key = "partyMissing", title = "Your group is missing", empty = "Everyone has your quests.",
      about = "Quests in your log that at least one group member doesn't have." },
    { key = "youMissing", title = "You're missing", empty = "You have every quest the group has.",
      about = "Quests someone in your group has that you don't. Green means you can pick it up." },
    { key = "shared", title = "Everyone has", empty = "No quests in common.",
      about = "Quests in your log that every group member has too." },
}

local function HeaderTooltip(h)
    local section = h.section
    local lines = { section.about, "" }
    lines[#lines + 1] = ns.Hint(collapsed[section.key] and "Click: expand" or "Click: collapse")
    return section.title, lines
end

local function GetHeader(i)
    local h = headers[i]
    if h then return h end
    h = CreateFrame("Button", nil, content)
    h:SetHeight(HEADER_HEIGHT)
    h:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    h.text = h:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    h.text:SetPoint("LEFT", 4, 0)
    h.line = h:CreateTexture(nil, "ARTWORK")
    h.line:SetColorTexture(1, 0.82, 0, 0.25)
    h.line:SetHeight(1)
    h.line:SetPoint("BOTTOMLEFT", 0, 1)
    h.line:SetPoint("BOTTOMRIGHT", 0, 1)
    h:SetScript("OnClick", function(self)
        local key = self.section.key
        collapsed[key] = not collapsed[key]
        if key == "shared" then ns.settings.showShared = not collapsed.shared end
        ns.RefreshWindow()
        if GameTooltip:IsOwned(self) then self:GetScript("OnEnter")(self) end
    end)
    SetTip(h, HeaderTooltip)
    headers[i] = h
    return h
end

--------------------------------------------------------------------------------------------
-- Layout
--------------------------------------------------------------------------------------------

local function MemberLine(diff)
    if #diff.members == 0 then return "Not in a group." end
    local parts = {}
    for _, m in ipairs(diff.members) do
        if m.hasAddon and m.quests then
            parts[#parts + 1] = ColorText(m.name, 0.3, 1, 0.3)
        elseif m.hasAddon then
            parts[#parts + 1] = ColorText(m.name .. " (syncing)", 1, 0.82, 0)
        else
            parts[#parts + 1] = ColorText(m.name .. " (no QuestSync)", 0.6, 0.6, 0.6)
        end
    end
    return "Group: " .. table.concat(parts, ", ")
end

local function MemberTooltip()
    local lines = {}
    local members = ns.SortedMembers()
    if #members == 0 then
        lines[1] = "Join a party or raid to compare quest logs."
        return "Group", lines
    end
    for _, m in ipairs(members) do
        if m.hasAddon and m.quests then
            local n = 0
            for _ in pairs(m.quests) do n = n + 1 end
            lines[#lines + 1] = { m.name .. ": " .. n .. " quests, synced", 0.3, 1, 0.3 }
        elseif m.hasAddon then
            lines[#lines + 1] = { m.name .. ": QuestSync found, waiting for their quest log", 1, 0.82, 0 }
        else
            lines[#lines + 1] = { m.name .. ": no QuestSync", 0.6, 0.6, 0.6 }
        end
    end
    lines[#lines + 1] = ""
    lines[#lines + 1] = "Members without QuestSync are only checked against quests someone with QuestSync has; their other quests are unknown."
    return "Group", lines
end

function ns.RefreshWindow()
    if not (frame and frame:IsShown()) then return end
    local diff = ns.ComputeDiff()
    memberText:SetText(MemberLine(diff))
    warning:SetShown(ns.DBWarning() ~= nil)

    for _, r in ipairs(rows) do r:Hide() end
    for _, h in ipairs(headers) do h:Hide() end

    content:SetWidth(scroll:GetWidth())

    if #diff.members == 0 then
        emptyText:SetText("Join a group to compare quest logs.\n\nYou have " ..
            ns.CountMine() .. " quests in your log.")
        emptyText:Show()
        content:SetHeight(1)
        return
    end
    emptyText:Hide()

    local y, rowIndex = 0, 0
    local function NextRow()
        rowIndex = rowIndex + 1
        local row = rows[rowIndex] or CreateRow()
        rows[rowIndex] = row
        row:SetPoint("TOPLEFT", 0, -y)
        row:SetPoint("TOPRIGHT", 0, -y)
        row:Show()
        y = y + ROW_HEIGHT
        return row
    end

    for i, section in ipairs(SECTIONS) do
        local list = diff[section.key]
        local h = GetHeader(i)
        h.section = section
        h:SetPoint("TOPLEFT", 0, -y)
        h:SetPoint("TOPRIGHT", 0, -y)
        h.text:SetText(("%s %s (%d)"):format(collapsed[section.key] and "+" or "-", section.title, #list))
        h:Show()
        y = y + HEADER_HEIGHT + 2

        if not collapsed[section.key] then
            if #list == 0 then FillPlaceholder(NextRow(), section.empty) end
            for _, d in ipairs(list) do
                d.section = section.key
                FillRow(NextRow(), d)
            end
        end
        y = y + 6
    end
    content:SetHeight(math.max(y, 1))
end

function ns.CountMine()
    local n = 0
    for _ in pairs(ns.mine) do n = n + 1 end
    return n
end

--------------------------------------------------------------------------------------------
-- Header button tooltips
--------------------------------------------------------------------------------------------

local function ShareTooltip()
    local lines = { "Posts the quest differences to group chat:", "" }
    for _, line in ipairs(ns.BuildChatLines()) do
        lines[#lines + 1] = { line, 0.65, 0.65, 1 }
    end
    lines[#lines + 1] = ""
    if not IsInGroup() then
        lines[#lines + 1] = "!You're not in a group, so it's printed to your own chat window instead."
    end
    if ns.DBWarning() then
        lines[#lines + 1] = "!Without QuestieDB, quests your client hasn't loaded may show as \"Quest #id\"."
    end
    lines[#lines + 1] = ns.Hint("Anyone in the group can also type !quests in chat.")
    return "Share differences in chat", lines
end

local function RefreshTooltip()
    local lines = { "Asks everyone in your group with QuestSync to send their quest log again." }
    GroupWarning(lines)
    return "Refresh", lines
end

local function ClearTooltip()
    local lines = {}
    if ns.pinned then
        lines[1] = ("Removes the pins for %s (%s, %s)."):format(ns.pinned.quest, ns.pinned.giver or "?", ns.pinned.where)
    else
        lines[1] = "Removes the quest giver pins and waypoint QuestSync placed. Nothing is pinned right now."
    end
    DBWarningLines(lines, "Pins need QuestieDB, so there's nothing to clear.")
    return "Clear map pins", lines
end

local function OptionsTooltip()
    return "Options", { "Opens the QuestSync settings page (Options > AddOns > QuestSync)." }
end

local function WarningTooltip()
    local lines = { "!" .. (ns.DBWarning() or ""), "", "Still works:" }
    lines[#lines + 1] = "  Comparing quest logs, the three lists, chat sharing, sharing quests"
    lines[#lines + 1] = ""
    lines[#lines + 1] = { "Needs QuestieDB:", ns.TIP_WARN[1], ns.TIP_WARN[2], ns.TIP_WARN[3] }
    lines[#lines + 1] = "  Quest givers, zones and levels, clicking a quest to pin its giver, " ..
        "\"Requires level\" checks, and names of quests your client hasn't seen"
    lines[#lines + 1] = ""
    lines[#lines + 1] = "Install or enable QuestieDB and /reload to turn them on."
    return "QuestieDB not available", lines
end

--------------------------------------------------------------------------------------------
-- Frame
--------------------------------------------------------------------------------------------

local function CreateWindow()
    frame = CreateFrame("Frame", "QuestSyncFrame", UIParent, "BackdropTemplate")
    frame:SetSize(WIDTH, HEIGHT)
    frame:SetFrameStrata("HIGH")
    frame:SetToplevel(true)
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:SetResizable(true)
    if frame.SetResizeBounds then frame:SetResizeBounds(380, 260, 900, 1000) end
    frame:EnableMouse(true)
    frame:SetBackdrop({
        bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = true, tileSize = 16, edgeSize = 16,
        insets = { left = 4, right = 4, top = 4, bottom = 4 },
    })
    frame:SetBackdropBorderColor(0.6, 0.6, 0.6, 1)

    local p = ns.settings.point
    if p then
        frame:SetPoint(p[1], UIParent, p[3], p[4], p[5])
        if p.w and p.h then frame:SetSize(p.w, p.h) end
    else
        frame:SetPoint("CENTER")
    end

    local function SavePosition()
        local point, _, relPoint, x, y = frame:GetPoint()
        ns.settings.point = { point, nil, relPoint, x, y, w = frame:GetWidth(), h = frame:GetHeight() }
    end

    -- Title bar: the drag handle.
    local bar = CreateFrame("Frame", nil, frame)
    bar:SetPoint("TOPLEFT", 4, -4)
    bar:SetPoint("TOPRIGHT", -120, -4)
    bar:SetHeight(26)
    bar:EnableMouse(true)
    bar:RegisterForDrag("LeftButton")
    bar:SetScript("OnDragStart", function() frame:StartMoving() end)
    bar:SetScript("OnDragStop", function()
        frame:StopMovingOrSizing()
        SavePosition()
    end)
    SetTip(bar, function()
        return "QuestSync", { "Compares your quest log with your group's.", "", ns.Hint("Drag: move the window") }
    end, "ANCHOR_TOP")

    local icon = frame:CreateTexture(nil, "OVERLAY")
    icon:SetTexture(ns.ICON)
    icon:SetSize(18, 18)
    icon:SetPoint("TOPLEFT", 10, -10)

    local title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("LEFT", icon, "RIGHT", 4, 0)
    title:SetText("QuestSync  " .. ns.VERSION_TEXT)

    local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -2, -2)
    SetTip(close, function() return "Close", { "Hides the window. Escape works too." } end, "ANCHOR_TOP")

    local share = IconButton(frame, ICON_SHARE, ShareTooltip, ns.ShareToChat, 22)
    share:SetPoint("RIGHT", close, "LEFT", -4, 0)
    local refresh = IconButton(frame, ICON_REFRESH, RefreshTooltip, function()
        ns.RequestAll()
        ns.Changed()
    end, 20)
    refresh:SetPoint("RIGHT", share, "LEFT", -6, 0)
    local clear = IconButton(frame, ICON_CLEAR, ClearTooltip, ns.ClearPins, 20)
    clear:SetPoint("RIGHT", refresh, "LEFT", -6, 0)
    local options = IconButton(frame, ICON_OPTIONS, OptionsTooltip, function() ns.OpenOptions() end, 20)
    options:SetPoint("RIGHT", clear, "LEFT", -6, 0)

    warning = CreateFrame("Frame", nil, frame)
    warning:SetSize(20, 20)
    warning:SetPoint("LEFT", title, "RIGHT", 8, 0)
    warning:EnableMouse(true)
    local wt = warning:CreateTexture(nil, "OVERLAY")
    wt:SetAllPoints()
    wt:SetTexture(ICON_WARNING)
    SetTip(warning, WarningTooltip)

    memberText = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    memberText:SetPoint("TOPLEFT", icon, "BOTTOMLEFT", 2, -6)
    memberText:SetPoint("RIGHT", frame, "RIGHT", -14, 0)
    memberText:SetJustifyH("LEFT")
    memberText:SetWordWrap(false)
    local memberHover = CreateFrame("Frame", nil, frame)
    memberHover:SetAllPoints(memberText)
    memberHover:EnableMouse(true)
    SetTip(memberHover, MemberTooltip)

    scroll = CreateFrame("ScrollFrame", "QuestSyncScroll", frame, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 10, -52)
    scroll:SetPoint("BOTTOMRIGHT", -30, 26)
    content = CreateFrame("Frame", nil, scroll)
    content:SetSize(1, 1)
    scroll:SetScrollChild(content)
    scroll:SetScript("OnSizeChanged", function() ns.RefreshWindow() end)

    emptyText = frame:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    emptyText:SetPoint("CENTER", scroll, "CENTER")
    emptyText:SetJustifyH("CENTER")

    local hint = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    hint:SetPoint("BOTTOMLEFT", 14, 10)
    hint:SetText("Hover anything for help.  Type !quests in group chat for a summary.")

    local grip = CreateFrame("Button", nil, frame)
    grip:SetSize(16, 16)
    grip:SetPoint("BOTTOMRIGHT", -4, 4)
    grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    grip:SetScript("OnMouseDown", function() frame:StartSizing("BOTTOMRIGHT") end)
    grip:SetScript("OnMouseUp", function()
        frame:StopMovingOrSizing()
        SavePosition()
    end)
    SetTip(grip, function() return "Resize", { ns.Hint("Drag: resize the window") } end, "ANCHOR_TOP")

    frame:SetScript("OnShow", ns.RefreshWindow)
    tinsert(UISpecialFrames, "QuestSyncFrame")
    collapsed.shared = not ns.settings.showShared
    frame:Hide()
end

function ns.ToggleWindow()
    if not frame then CreateWindow() end
    if frame:IsShown() then
        frame:Hide()
    else
        frame:Show()
        if IsInGroup() then ns.RequestAll() end
    end
end

function ns.IsWindowShown()
    return frame ~= nil and frame:IsShown()
end

--- Put the window back in the middle of the screen at its default size.
function ns.ResetWindow()
    ns.settings.point = nil
    if frame then
        frame:ClearAllPoints()
        frame:SetPoint("CENTER")
        frame:SetSize(WIDTH, HEIGHT)
    end
end

--- The "Everyone has" section follows the option when it's changed on the settings page.
function ns.SetSharedExpanded(expanded)
    ns.settings.showShared = expanded
    collapsed.shared = not expanded
    ns.RefreshWindow()
end

ns.On("DATA_CHANGED", ns.RefreshWindow)
