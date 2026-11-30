-- Comm.lua: quest lists between QuestSync users, over hidden addon messages.
--
-- Messages (tab separated, prefix "QuestSync"):
--   R <protocol>                         "send me your list"
--   L <protocol> <serial> <i> <n> <ids>  part i of n of one list; ids is "123,456!,789"
--                                         where "!" marks objectives complete

local _, ns = ...

local PREFIX = "QuestSync"
local PROTOCOL = 1
local CHUNK = 220 -- addon messages cap at 255 bytes; leave room for the header

ns.PREFIX = PREFIX

local serial = 0
local inbox = {} -- [sender] = { serial, n, parts = {} }

local function Channel()
    if IsInRaid() then return "RAID" end
    if IsInGroup() then return "PARTY" end
    return nil
end
ns.GroupChannel = Channel

local function Send(msg)
    local channel = Channel()
    if not channel then return end
    C_ChatInfo.SendAddonMessage(PREFIX, msg, channel)
end

--- Split "a,b,c" into pieces under CHUNK bytes, cutting only at commas.
local function Chunks(list)
    local chunks, current = {}, ""
    for _, item in ipairs(list) do
        if current == "" then
            current = item
        elseif #current + 1 + #item > CHUNK then
            chunks[#chunks + 1] = current
            current = item
        else
            current = current .. "," .. item
        end
    end
    chunks[#chunks + 1] = current
    return chunks
end

function ns.BroadcastList()
    if not Channel() then return end
    local ids = {}
    for id, q in pairs(ns.mine) do
        ids[#ids + 1] = q.complete and (id .. "!") or tostring(id)
    end
    table.sort(ids)
    serial = (serial % 9999) + 1
    local chunks = Chunks(ids)
    for i, chunk in ipairs(chunks) do
        local msg = table.concat({ "L", PROTOCOL, serial, i, #chunks, chunk }, "\t")
        -- Space the parts out so a long quest log doesn't trip the addon message throttle.
        C_Timer.After((i - 1) * 0.2, function() Send(msg) end)
    end
end

local lastRequest = -10
function ns.RequestAll()
    if not Channel() or GetTime() - lastRequest < 3 then return end
    lastRequest = GetTime()
    Send("R\t" .. PROTOCOL)
    ns.Debounce("broadcast", 1, ns.BroadcastList)
end

local function Receive(sender, parts)
    local kind = parts[1]
    local member = ns.members[sender]
    if kind == "R" then
        if member then member.hasAddon = true end
        -- Jitter so a whole party answering a newcomer doesn't send in the same frame.
        ns.Debounce("broadcast", 0.5 + math.random() * 1.5, ns.BroadcastList)
        return
    end
    if kind ~= "L" or not member then return end

    local msgSerial, i, n, payload = tonumber(parts[3]), tonumber(parts[4]), tonumber(parts[5]), parts[6] or ""
    if not (msgSerial and i and n) or i < 1 or i > n then return end

    local box = inbox[sender]
    if not box or box.serial ~= msgSerial then
        box = { serial = msgSerial, n = n, parts = {}, got = 0 }
        inbox[sender] = box
    end
    if not box.parts[i] then
        box.parts[i] = payload
        box.got = box.got + 1
    end
    if box.got < box.n then return end
    inbox[sender] = nil

    local quests, complete = {}, {}
    for _, chunk in ipairs(box.parts) do
        for token in chunk:gmatch("[^,]+") do
            local id, done = token:match("^(%d+)(!?)$")
            id = tonumber(id)
            if id then
                quests[id] = true
                if done == "!" then complete[id] = true end
            end
        end
    end
    member.hasAddon = true
    member.quests = quests
    member.complete = complete
    member.updated = GetTime()
    ns.Changed()
end

ns.RegisterEvent("CHAT_MSG_ADDON", function(_, prefix, msg, _, sender)
    prefix, msg, sender = ns.Plain(prefix), ns.Plain(msg), ns.Plain(sender)
    if prefix ~= PREFIX or not msg or not sender then return end
    sender = Ambiguate(sender, "none")
    if sender == ns.MyName() then return end

    local parts = { strsplit("\t", msg) }
    if tonumber(parts[2]) ~= PROTOCOL then return end
    -- A message can beat GROUP_ROSTER_UPDATE; pick the roster up now so it isn't dropped.
    if not ns.members[sender] then ns.UpdateRoster() end
    Receive(sender, parts)
end)

ns.On("READY", function()
    C_ChatInfo.RegisterAddonMessagePrefix(PREFIX)
    if IsInGroup() then C_Timer.After(3, ns.RequestAll) end
end)

ns.On("MY_QUESTS_CHANGED", function()
    ns.Debounce("broadcast", 1, ns.BroadcastList)
end)

ns.On("MEMBER_JOINED", ns.RequestAll)

ns.RegisterEvent("PLAYER_ENTERING_WORLD", function(_, isLogin, isReload)
    -- Login is covered by READY; zoning into an instance can drop group state, so refresh.
    if not (isLogin or isReload) and IsInGroup() then
        ns.Debounce("request", 3, ns.RequestAll)
    end
end)
