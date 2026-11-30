-- Chat.lua: the quest differences, written to group chat.
--
-- Two ways in:
--   * /qsync share, or the share button on the window
--   * anyone typing "!quests" (or "!qsync") in party/raid chat. Every QuestSync user sees
--     the same trigger, so only one answers: the one with the lowest GUID among those
--     known to run QuestSync. Everyone computes that the same way, so exactly one replies.

local _, ns = ...

local MAX_LINES = 8
local LINE_LIMIT = 250
local TRIGGERS = { ["!quests"] = true, ["!qsync"] = true, ["!questsync"] = true }

local function SendChat(text, channel)
    text = text:gsub("|", "")
    local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or rawget(_G, "SendChatMessage")
    send(text, channel)
end

--- The diff as chat lines, packed several quests to a line.
function ns.BuildChatLines()
    local diff = ns.ComputeDiff()
    local lines = {}
    local differing = {}
    for _, row in ipairs(diff.all) do
        if #row.missing > 0 and #row.holders > 0 then differing[#differing + 1] = row end
    end

    local withAddon, without = 0, {}
    for _, m in ipairs(diff.members) do
        if m.hasAddon and m.quests then
            withAddon = withAddon + 1
        else
            without[#without + 1] = m.name
        end
    end

    if #differing == 0 then
        lines[1] = "QuestSync: no quest differences in the group."
    else
        lines[1] = ("QuestSync: %d quest%s not shared by everyone:"):format(#differing, #differing == 1 and "" or "s")
        local current, used = "", 0
        for _, row in ipairs(differing) do
            local entry = ("%s - missing: %s"):format(ns.QuestInfo(row.id).name, table.concat(row.missing, ", "))
            entry = entry:sub(1, LINE_LIMIT)
            if current == "" then
                current = entry
            elseif #current + 2 + #entry <= LINE_LIMIT then
                current = current .. "; " .. entry
            else
                lines[#lines + 1] = current
                current = ""
                if #lines >= MAX_LINES then break end
                current = entry
            end
            used = used + 1
        end
        if current ~= "" then lines[#lines + 1] = current end
        if used < #differing then
            lines[#lines + 1] = ("...and %d more."):format(#differing - used)
        end
    end
    if #without > 0 then
        lines[#lines + 1] = ("No QuestSync, so their other quests are unknown: %s"):format(table.concat(without, ", "))
    end
    return lines
end

function ns.ShareToChat()
    local channel = ns.GroupChannel()
    local lines = ns.BuildChatLines()
    if not channel then
        ns.Print("You're not in a group. Here's what would be posted:")
        for _, line in ipairs(lines) do ns.Print(line) end
        return
    end
    for i, line in ipairs(lines) do
        C_Timer.After((i - 1) * 0.4, function() SendChat(line, channel) end)
    end
end

--------------------------------------------------------------------------------------------
-- "!quests" auto-reply
--------------------------------------------------------------------------------------------

local lastReply = 0

local function IAmResponder()
    local mine = ns.Plain(UnitGUID("player"))
    if not mine then return true end
    for _, m in pairs(ns.members) do
        if m.hasAddon and m.guid and m.guid < mine then return false end
    end
    return true
end

local function OnGroupChat(_, msg)
    msg = ns.Plain(msg)
    if not msg or not ns.settings.autoReply then return end
    if not TRIGGERS[strtrim(msg):lower()] then return end
    if GetTime() - lastReply < 15 then return end
    if not IAmResponder() then return end
    lastReply = GetTime()
    -- Give the trigger message a moment to land before the answer.
    C_Timer.After(0.5, ns.ShareToChat)
end

for _, e in ipairs({ "CHAT_MSG_PARTY", "CHAT_MSG_PARTY_LEADER", "CHAT_MSG_RAID", "CHAT_MSG_RAID_LEADER" }) do
    ns.RegisterEvent(e, OnGroupChat)
end
