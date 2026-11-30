-- QuestSync: compares your quest log with your group's.
--
-- Core.lua holds the shared state, the QuestieDB lookups, the quest-log scan and the diff
-- model every other file reads. Comm.lua moves quest lists between QuestSync users,
-- Map.lua finds and pins quest givers, Chat.lua writes the diff to party chat, UI.lua is
-- the window, Minimap.lua the addon button and Options.lua the settings page.

local ADDON_NAME, ns = ...
QuestSync = ns

ns.QUESTIEDB_CONTRACT = 5
-- From the TOC, so a version bump only touches QuestSync.toc.
ns.VERSION = (C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata(ADDON_NAME, "Version")) or "?"
ns.VERSION_TEXT = "|cff888888v" .. ns.VERSION .. "|r"
-- The yellow question mark the quest log shows beside a quest in progress.
ns.ICON = "Interface\\GossipFrame\\ActiveQuestIcon"

ns.defaults = {
    autoReply = true,     -- answer "!quests" in party chat (one QuestSync user answers)
    showShared = false,   -- expand the "Everyone has" section
    useTomTom = true,     -- also add a TomTom waypoint when TomTom is loaded
    openMap = true,       -- open the world map on the quest giver
    point = nil,          -- saved window position
    minimap = nil,        -- LibDBIcon position and visibility, { hide, minimapPos }
}

ns.mine = {}       -- [questID] = { title, level, complete }
ns.members = {}    -- [name] = { name, unit, guid, hasAddon, quests = {[id]=true}?, complete = {[id]=true}? }
ns.callbacks = {}

--------------------------------------------------------------------------------------------
-- Helpers
--------------------------------------------------------------------------------------------

--- A value we can read, or nil when the client hands us a secret one (12.x combat rules).
function ns.Plain(v)
    if issecretvalue and issecretvalue(v) then return nil end
    return v
end

-- Tooltip colors shared by every control.
ns.TIP_HINT = { 0, 0.8, 1 }
ns.TIP_WARN = { 1, 0.5, 0.25 }
ns.TIP_TEXT = { 1, 1, 1 }

--- Show a tooltip: a title, then lines. A line is a string, { text, r, g, b }, or
--- { left, right } for a two-column line. A line starting with "!" is a warning.
function ns.Tooltip(owner, title, lines, anchor)
    GameTooltip:SetOwner(owner, anchor or "ANCHOR_RIGHT")
    GameTooltip:SetText(title, 1, 0.82, 0, 1, true)
    for _, line in ipairs(lines or {}) do
        if type(line) == "string" then
            if line:sub(1, 1) == "!" then
                local w = ns.TIP_WARN
                GameTooltip:AddLine(line:sub(2), w[1], w[2], w[3], true)
            elseif line == "" then
                GameTooltip:AddLine(" ")
            else
                GameTooltip:AddLine(line, 0.9, 0.9, 0.9, true)
            end
        elseif line.right then
            GameTooltip:AddDoubleLine(line.left, line.right, 0.8, 0.8, 0.8, 1, 1, 1)
        else
            GameTooltip:AddLine(line[1], line[2] or 1, line[3] or 1, line[4] or 1, true)
        end
    end
    GameTooltip:Show()
end

--- A hint line ("Click: ...") in the shared hint color.
function ns.Hint(text)
    local c = ns.TIP_HINT
    return { text, c[1], c[2], c[3] }
end

function ns.Print(...)
    local msg = strjoin(" ", tostringall(...))
    DEFAULT_CHAT_FRAME:AddMessage("|cff33ccffQuestSync|r: " .. msg)
end

local pending = {}
--- Run fn once, `delay` seconds after the first call for this key.
function ns.Debounce(key, delay, fn)
    if pending[key] then return end
    pending[key] = true
    C_Timer.After(delay, function()
        pending[key] = nil
        fn()
    end)
end

function ns.On(event, fn)
    ns.callbacks[event] = ns.callbacks[event] or {}
    tinsert(ns.callbacks[event], fn)
end

function ns.Fire(event, ...)
    local list = ns.callbacks[event]
    if not list then return end
    for _, fn in ipairs(list) do fn(...) end
end

--- Data changed somewhere; let the window and anyone else know, but only once per burst.
function ns.Changed()
    ns.Debounce("changed", 0.2, function() ns.Fire("DATA_CHANGED") end)
end

--------------------------------------------------------------------------------------------
-- QuestieDB
--------------------------------------------------------------------------------------------

-- QuestieDB is optional. Without it QuestSync still compares quest logs and posts to chat,
-- but it can't name quests it has never seen, find quest givers, or place map pins. Every
-- control that needs it says so in its tooltip (ns.DBWarning).

--- The QuestieDB library, or nil when it's missing or speaks an incompatible contract.
function ns.DB()
    if ns.dbChecked then return ns.db end
    ns.dbChecked = true
    local db = rawget(_G, "LibQuestieDB")
    if not db or type(db.RequireContract) ~= "function" then
        ns.dbProblem = "QuestieDB isn't installed or enabled."
        return nil
    end
    local ok, msg = db.RequireContract(ns.QUESTIEDB_CONTRACT)
    if not ok then
        ns.dbProblem = msg
        return nil
    end
    ns.db = db
    return db
end

--- Why QuestieDB features are off, or nil when they're on.
function ns.DBWarning()
    if ns.DB() then return nil end
    return ns.dbProblem or "QuestieDB isn't installed or enabled."
end

--- Read one entity field without letting a data error break the caller.
function ns.Read(entity, field, id)
    local db = ns.DB()
    local e = db and db[entity]
    local getter = e and e[field]
    if not getter then return nil end
    local ok, value = pcall(getter, id)
    if ok then return value end
    return nil
end

local areaNames = {}
function ns.AreaName(areaId)
    if not areaId or areaId <= 0 then return nil end
    if areaNames[areaId] == nil then
        areaNames[areaId] = C_Map.GetAreaInfo(areaId) or false
    end
    return areaNames[areaId] or nil
end

local infoCache = {}
local requested = {} -- quest IDs we already asked the client to load
--- Everything the window and chat need to describe one quest.
function ns.QuestInfo(id)
    local info = infoCache[id]
    if info then return info end
    info = { id = id }

    info.name = ns.Read("Quest", "name", id)
        or (ns.mine[id] and ns.mine[id].title)
        or C_QuestLog.GetTitleForQuestID(id)
        or ("Quest #" .. id)
    info.level = ns.Read("Quest", "questLevel", id) or (ns.mine[id] and ns.mine[id].level)
    info.requiredLevel = ns.Read("Quest", "requiredLevel", id)

    local startedBy = ns.Read("Quest", "startedBy", id)
    local npcs = startedBy and startedBy[1]
    local objects = startedBy and startedBy[2]
    local items = startedBy and startedBy[3]
    if npcs and npcs[1] then
        info.giverKind, info.giverId = "npc", npcs[1]
        info.giverName = ns.Read("Npc", "name", npcs[1])
    elseif objects and objects[1] then
        info.giverKind, info.giverId = "object", objects[1]
        info.giverName = ns.Read("Object", "name", objects[1])
    elseif items and items[1] then
        info.giverKind, info.giverId = "item", items[1]
        info.giverName = ns.Read("Item", "name", items[1])
    end
    info.startedBy = startedBy

    local zone = ns.Read("Quest", "zoneOrSort", id)
    if zone and zone > 0 then
        info.zone = ns.AreaName(zone)
    end
    if not info.zone and info.giverKind == "npc" then
        info.zone = ns.AreaName(ns.Read("Npc", "zoneID", info.giverId))
    elseif not info.zone and info.giverKind == "object" then
        info.zone = ns.AreaName(ns.Read("Object", "zoneID", info.giverId))
    end

    -- The name is the only field worth refetching later: QuestieDB may not know a quest the
    -- server does, and C_QuestLog fills in once the client has loaded the quest.
    if info.name:find("^Quest #") then
        if C_QuestLog.RequestLoadQuestByID and not requested[id] then
            requested[id] = true
            pcall(C_QuestLog.RequestLoadQuestByID, id)
        end
        return info
    end
    infoCache[id] = info
    return info
end

--- How a quest someone else has looks from where I stand.
---@return string status "done"|"level"|"available"
---@return string text
function ns.MyStatus(id)
    if C_QuestLog.IsQuestFlaggedCompleted(id) then
        return "done", "You've done this"
    end
    if not ns.DB() then
        return "available", "Not done yet"
    end
    local info = ns.QuestInfo(id)
    if info.requiredLevel and info.requiredLevel > UnitLevel("player") then
        return "level", "Requires level " .. info.requiredLevel
    end
    return "available", "Available to you"
end

--------------------------------------------------------------------------------------------
-- My quest log
--------------------------------------------------------------------------------------------

function ns.ScanQuestLog()
    local mine = {}
    for i = 1, C_QuestLog.GetNumQuestLogEntries() do
        local entry = C_QuestLog.GetInfo(i)
        if entry and not entry.isHeader and not entry.isHidden and entry.questID and entry.questID > 0 then
            mine[entry.questID] = {
                title = entry.title,
                level = entry.level,
                complete = C_QuestLog.IsComplete(entry.questID) and true or false,
            }
        end
    end
    ns.mine = mine
    return mine
end

--- A stable string for "has my quest log changed?".
function ns.Signature(quests)
    local ids = {}
    for id, q in pairs(quests) do
        ids[#ids + 1] = q.complete and (id .. "!") or tostring(id)
    end
    table.sort(ids)
    return table.concat(ids, ",")
end

--------------------------------------------------------------------------------------------
-- Group roster
--------------------------------------------------------------------------------------------

function ns.MyName()
    return UnitName("player")
end

--- Every other group member as { unit, name, guid }.
function ns.GroupUnits()
    local out = {}
    local prefix, count
    if IsInRaid() then
        prefix, count = "raid", GetNumGroupMembers()
    elseif IsInGroup() then
        prefix, count = "party", GetNumSubgroupMembers()
    else
        return out
    end
    for i = 1, count do
        local unit = prefix .. i
        if UnitExists(unit) and not UnitIsUnit(unit, "player") then
            local name = ns.Plain(GetUnitName(unit, true))
            if name and name ~= UNKNOWNOBJECT then
                out[#out + 1] = { unit = unit, name = name, guid = ns.Plain(UnitGUID(unit)) }
            end
        end
    end
    return out
end

--- Sync ns.members with the roster. Returns true when someone new joined.
function ns.UpdateRoster()
    local seen, joined = {}, false
    for _, u in ipairs(ns.GroupUnits()) do
        seen[u.name] = true
        local m = ns.members[u.name]
        if not m then
            m = { name = u.name, hasAddon = false }
            ns.members[u.name] = m
            joined = true
        end
        m.unit, m.guid = u.unit, u.guid or m.guid
    end
    for name in pairs(ns.members) do
        if not seen[name] then ns.members[name] = nil end
    end
    ns.Changed()
    return joined
end

function ns.SortedMembers()
    local list = {}
    for _, m in pairs(ns.members) do list[#list + 1] = m end
    table.sort(list, function(a, b) return a.name < b.name end)
    return list
end

--------------------------------------------------------------------------------------------
-- Diff model
--------------------------------------------------------------------------------------------

--- Does this member have this quest? true / false, or nil when we can't tell.
function ns.MemberHas(m, id)
    if m.quests then return m.quests[id] == true end
    -- No QuestSync on their side: the client can still answer for party units.
    if m.unit and C_QuestLog.IsUnitOnQuest then
        local ok, on = pcall(C_QuestLog.IsUnitOnQuest, m.unit, id)
        on = ok and ns.Plain(on)
        if on ~= nil then return on and true or false end
    end
    return nil
end

--- Build the comparison.
---@return table diff {
---   members,                       sorted member records
---   partyMissing = { {id, missing = {names}, unknown = {names}} },  my quests someone lacks
---   youMissing   = { {id, holders = {names}, missing = {names}} },   quests I lack
---   shared       = { {id, unknown = {names}} },                      my quests everyone has
---   all          = { {id, holders, missing} }                         every quest, me included, for chat
--- }
function ns.ComputeDiff()
    local members = ns.SortedMembers()
    local me = ns.MyName()
    local diff = { members = members, partyMissing = {}, youMissing = {}, shared = {}, all = {} }

    -- Every quest anyone is known to have.
    local union = {}
    for id in pairs(ns.mine) do union[id] = true end
    for _, m in ipairs(members) do
        if m.quests then
            for id in pairs(m.quests) do union[id] = true end
        end
    end

    for id in pairs(union) do
        local holders, missing, unknown = {}, {}, {}
        local iHave = ns.mine[id] ~= nil
        if iHave then holders[#holders + 1] = me else missing[#missing + 1] = me end
        for _, m in ipairs(members) do
            local has = ns.MemberHas(m, id)
            if has == true then
                holders[#holders + 1] = m.name
            elseif has == false then
                missing[#missing + 1] = m.name
            else
                unknown[#unknown + 1] = m.name
            end
        end
        local row = { id = id, holders = holders, missing = missing, unknown = unknown }
        diff.all[#diff.all + 1] = row
        if iHave then
            if #missing > 0 then
                diff.partyMissing[#diff.partyMissing + 1] = row
            else
                diff.shared[#diff.shared + 1] = row
            end
        else
            diff.youMissing[#diff.youMissing + 1] = row
        end
    end

    local function byName(a, b)
        local na, nb = ns.QuestInfo(a.id).name, ns.QuestInfo(b.id).name
        if na == nb then return a.id < b.id end
        return na < nb
    end
    table.sort(diff.partyMissing, byName)
    table.sort(diff.youMissing, byName)
    table.sort(diff.shared, byName)
    table.sort(diff.all, function(a, b)
        if #a.missing ~= #b.missing then return #a.missing > #b.missing end
        return byName(a, b)
    end)
    return diff
end

--------------------------------------------------------------------------------------------
-- Events
--------------------------------------------------------------------------------------------

local frame = CreateFrame("Frame")
ns.eventFrame = frame
local handlers = {}
ns.handlers = handlers

function ns.RegisterEvent(event, fn)
    if C_EventUtils and C_EventUtils.IsEventValid and not C_EventUtils.IsEventValid(event) then
        return false
    end
    handlers[event] = handlers[event] or {}
    tinsert(handlers[event], fn)
    frame:RegisterEvent(event)
    return true
end

frame:SetScript("OnEvent", function(_, event, ...)
    local list = handlers[event]
    if not list then return end
    for _, fn in ipairs(list) do fn(event, ...) end
end)

local lastSignature

local function QuestLogChanged()
    ns.Debounce("scan", 0.5, function()
        ns.ScanQuestLog()
        local sig = ns.Signature(ns.mine)
        if sig ~= lastSignature then
            lastSignature = sig
            ns.Fire("MY_QUESTS_CHANGED")
        end
        ns.Changed()
    end)
end

ns.RegisterEvent("ADDON_LOADED", function(_, name)
    if name ~= ADDON_NAME then return end
    QuestSyncDB = QuestSyncDB or {}
    for k, v in pairs(ns.defaults) do
        if QuestSyncDB[k] == nil then QuestSyncDB[k] = v end
    end
    if type(QuestSyncDB.minimap) ~= "table" then QuestSyncDB.minimap = { hide = false } end
    ns.settings = QuestSyncDB
    ns.Fire("LOADED")
end)

ns.RegisterEvent("PLAYER_LOGIN", function()
    ns.DB()
    ns.ScanQuestLog()
    lastSignature = ns.Signature(ns.mine)
    ns.UpdateRoster()
    ns.Fire("READY")
end)

for _, e in ipairs({ "QUEST_LOG_UPDATE", "QUEST_ACCEPTED", "QUEST_REMOVED", "QUEST_TURNED_IN" }) do
    ns.RegisterEvent(e, QuestLogChanged)
end

ns.RegisterEvent("GROUP_ROSTER_UPDATE", function()
    ns.Debounce("roster", 1, function()
        if ns.UpdateRoster() then ns.Fire("MEMBER_JOINED") end
    end)
end)

-- A quest we asked the client to load (no QuestieDB name for it) arrived: show its title.
ns.RegisterEvent("QUEST_DATA_LOAD_RESULT", function(_, _, success)
    if success then ns.Changed() end
end)

-- Party members without QuestSync: their quest logs change what IsUnitOnQuest answers.
ns.RegisterEvent("UNIT_QUEST_LOG_CHANGED", function(_, unit)
    if unit and unit ~= "player" then ns.Changed() end
end)

--------------------------------------------------------------------------------------------
-- Slash commands
--------------------------------------------------------------------------------------------

SLASH_QUESTSYNC1 = "/qsync"
SLASH_QUESTSYNC2 = "/questsync"
SlashCmdList.QUESTSYNC = function(msg)
    local cmd, rest = (msg or ""):lower():match("^%s*(%S*)%s*(.-)%s*$")
    if cmd == "" or cmd == "show" or cmd == "toggle" then
        ns.ToggleWindow()
    elseif cmd == "share" or cmd == "chat" then
        ns.ShareToChat()
    elseif cmd == "refresh" or cmd == "sync" then
        ns.RequestAll()
        ns.Print("Asked the group for their quest logs.")
    elseif cmd == "clear" then
        ns.ClearPins()
        ns.Print("Cleared QuestSync map pins.")
    elseif cmd == "autoreply" then
        if rest == "on" then
            ns.settings.autoReply = true
        elseif rest == "off" then
            ns.settings.autoReply = false
        else
            ns.settings.autoReply = not ns.settings.autoReply
        end
        ns.Print("Answering !quests in group chat is " .. (ns.settings.autoReply and "on" or "off") .. ".")
    elseif cmd == "options" or cmd == "config" then
        ns.OpenOptions()
    elseif cmd == "minimap" or cmd == "button" then
        ns.SetMinimapShown(ns.settings.minimap.hide)
        ns.Print("The minimap button is " .. (ns.settings.minimap.hide and "hidden" or "shown") .. ".")
    elseif cmd == "map" then
        ns.settings.openMap = not ns.settings.openMap
        ns.Print("Opening the world map on click is " .. (ns.settings.openMap and "on" or "off") .. ".")
    elseif cmd == "tomtom" then
        ns.settings.useTomTom = not ns.settings.useTomTom
        ns.Print("TomTom waypoints are " .. (ns.settings.useTomTom and "on" or "off") .. ".")
    else
        ns.Print("Commands:")
        ns.Print("  /qsync - show or hide the window")
        ns.Print("  /qsync share - post the quest differences to group chat")
        ns.Print("  /qsync refresh - ask the group for their quest logs again")
        ns.Print("  /qsync clear - remove the quest giver pins")
        ns.Print("  /qsync autoreply [on|off] - answer !quests typed in group chat")
        ns.Print("  /qsync options - open the settings page")
        ns.Print("  /qsync minimap - show or hide the minimap button")
        ns.Print("  /qsync map - toggle opening the world map on click")
        ns.Print("  /qsync tomtom - toggle TomTom waypoints")
    end
end

function QuestSync_OnAddonCompartmentClick()
    ns.ToggleWindow()
end
