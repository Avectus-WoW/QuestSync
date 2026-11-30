-- Map.lua: find a quest's giver in QuestieDB, pin it, and point the map at it.
--
-- A click does three things, each optional on what's installed:
--   * Questie pins on every spawn of the giver (world map and minimap), when Questie runs
--   * a Blizzard user waypoint on the nearest spawn, super-tracked so it gets the arrow
--   * a TomTom waypoint, when TomTom is loaded
-- and then opens the world map on that spawn's zone.

local _, ns = ...

local PIN_TYPE = "QuestSync"
local PIN_ICON = "Interface\\GossipFrame\\AvailableQuestIcon"

--------------------------------------------------------------------------------------------
-- Questie, when it's there
--------------------------------------------------------------------------------------------

local function QuestieModule(name)
    local questie = rawget(_G, "Questie")
    local loader = rawget(_G, "QuestieLoader")
    if not (questie and questie.started and loader and loader._modules) then return nil end
    return loader._modules[name]
end

--- Is Questie running, so its map pins are available?
function ns.QuestieRunning()
    return QuestieModule("QuestieMap") ~= nil
end

--------------------------------------------------------------------------------------------
-- AreaID -> UiMapID
--------------------------------------------------------------------------------------------

local areaToUiMap

--- QuestieDB ships the mapping as Lua source; Questie decodes the same strings into ZoneDB.
local function LoadAreaTable()
    areaToUiMap = {}
    local db = ns.DB()
    local zoneSupport = db and db.Support and db.Support.Get and db.Support.Get("ZoneDB")
    local private = zoneSupport and zoneSupport.private
    if not private then return end
    for _, key in ipairs({ "areaIdToUiMapId", "areaIdToUiMapIdOverride" }) do
        local source = private[key]
        if type(source) == "string" then
            local chunk = loadstring(source)
            local ok, t = pcall(chunk or error)
            if ok and type(t) == "table" then
                for area, map in pairs(t) do areaToUiMap[area] = map end
            end
        elseif type(source) == "table" then
            for area, map in pairs(source) do areaToUiMap[area] = map end
        end
    end
end

function ns.UiMapForArea(areaId)
    local zoneDB = QuestieModule("ZoneDB")
    if zoneDB and zoneDB.GetUiMapIdByAreaId then
        local ok, map = pcall(zoneDB.GetUiMapIdByAreaId, zoneDB, areaId)
        if ok and map and map > 0 then return map end
    end
    if not areaToUiMap then LoadAreaTable() end
    local map = areaToUiMap[areaId]
    if map and map > 0 then return map end
    return nil
end

--- Where to stand for a spawn inside a dungeon: its entrance, if Questie knows it.
local function DungeonEntrance(areaId)
    local zoneDB = QuestieModule("ZoneDB")
    if not (zoneDB and zoneDB.GetDungeonLocation) then return nil end
    local ok, locations = pcall(zoneDB.GetDungeonLocation, zoneDB, areaId)
    if ok and type(locations) == "table" and locations[1] then
        return locations[1][1], locations[1][2], locations[1][3]
    end
    return nil
end

--------------------------------------------------------------------------------------------
-- Picking a spawn
--------------------------------------------------------------------------------------------

local function PlayerWorldPos()
    local map = C_Map.GetBestMapForUnit("player")
    if not map then return nil end
    local pos = C_Map.GetPlayerMapPosition(map, "player")
    if not pos then return nil end
    local ok, continent, world = pcall(C_Map.GetWorldPosFromMapPos, map, pos)
    if ok and continent and world then return continent, world end
    return nil
end

local function SpawnWorldPos(uiMap, x, y)
    local ok, continent, world = pcall(C_Map.GetWorldPosFromMapPos, uiMap, CreateVector2D(x / 100, y / 100))
    if ok and continent and world then return continent, world end
    return nil
end

--- Every place this giver stands, as { uiMap, x, y, areaId, dungeon }.
local function Locations(kind, id)
    local spawns
    if kind == "npc" then
        spawns = ns.Read("Npc", "spawns", id)
        local waypoints = ns.Read("Npc", "waypoints", id)
        -- A pathing NPC with no fixed spawn: use the start of its path.
        if (not spawns or not next(spawns)) and waypoints then
            spawns = {}
            for area, paths in pairs(waypoints) do
                if paths[1] and paths[1][1] then spawns[area] = { paths[1][1] } end
            end
        end
    elseif kind == "object" then
        spawns = ns.Read("Object", "spawns", id)
    end
    local out = {}
    for areaId, coords in pairs(spawns or {}) do
        for _, c in ipairs(coords) do
            local x, y = c[1], c[2]
            if x and y and x >= 0 and y >= 0 then
                local entranceArea, ex, ey = DungeonEntrance(areaId)
                if entranceArea then
                    local map = ns.UiMapForArea(entranceArea)
                    if map then
                        out[#out + 1] = { uiMap = map, x = ex, y = ey, areaId = entranceArea, dungeon = areaId }
                    end
                else
                    local map = ns.UiMapForArea(areaId)
                    if map then
                        out[#out + 1] = { uiMap = map, x = x, y = y, areaId = areaId }
                    end
                end
            end
        end
    end
    return out
end

local function Nearest(locations)
    if #locations == 0 then return nil end
    local continent, here = PlayerWorldPos()
    local best, bestDist
    for _, loc in ipairs(locations) do
        local c, w = SpawnWorldPos(loc.uiMap, loc.x, loc.y)
        if continent and c == continent and w then
            local dx, dy = w.x - here.x, w.y - here.y
            local d = dx * dx + dy * dy
            if not bestDist or d < bestDist then best, bestDist = loc, d end
        end
    end
    -- Nothing on this continent: fall back to the first open-world spawn.
    if not best then
        for _, loc in ipairs(locations) do
            if not loc.dungeon then return loc end
        end
        best = locations[1]
    end
    return best
end

--- The giver to show for a quest: the first NPC/object with a known spawn. Quests started
--- by an item point at whatever drops it (or sells it).
---@return table? giver { kind, id, name, item? }
---@return table? location
local function ResolveGiver(questId)
    local info = ns.QuestInfo(questId)
    local startedBy = info.startedBy
    if not startedBy then return nil end

    local candidates = {}
    for _, npc in ipairs(startedBy[1] or {}) do
        candidates[#candidates + 1] = { kind = "npc", id = npc }
    end
    for _, obj in ipairs(startedBy[2] or {}) do
        candidates[#candidates + 1] = { kind = "object", id = obj }
    end
    for _, item in ipairs(startedBy[3] or {}) do
        local itemName = ns.Read("Item", "name", item)
        for _, npc in ipairs(ns.Read("Item", "npcDrops", item) or {}) do
            candidates[#candidates + 1] = { kind = "npc", id = npc, item = itemName }
        end
        for _, obj in ipairs(ns.Read("Item", "objectDrops", item) or {}) do
            candidates[#candidates + 1] = { kind = "object", id = obj, item = itemName }
        end
        for _, npc in ipairs(ns.Read("Item", "vendors", item) or {}) do
            candidates[#candidates + 1] = { kind = "npc", id = npc, item = itemName, vendor = true }
        end
    end

    -- Pool all locations of the direct givers, so we pick the nearest across all of them;
    -- item sources are a fallback only, there can be hundreds of droppers.
    local all = {}
    for _, cand in ipairs(candidates) do
        if cand.item and #all > 0 then break end
        for _, loc in ipairs(Locations(cand.kind, cand.id)) do
            loc.giver = cand
            all[#all + 1] = loc
        end
    end
    local loc = Nearest(all)
    if not loc then return candidates[1], nil end
    local giver = loc.giver
    giver.name = giver.kind == "npc" and ns.Read("Npc", "name", giver.id) or ns.Read("Object", "name", giver.id)
    return giver, loc
end

--------------------------------------------------------------------------------------------
-- Pins
--------------------------------------------------------------------------------------------

local tomtomUid
local shown -- { kind, id } of the giver currently pinned through Questie

function ns.ClearPins()
    local questieMap = QuestieModule("QuestieMap")
    if questieMap and questieMap.ResetManualFrames then
        pcall(questieMap.ResetManualFrames, questieMap, PIN_TYPE)
    end
    shown = nil
    if C_Map.ClearUserWaypoint then C_Map.ClearUserWaypoint() end
    local tomtom = rawget(_G, "TomTom")
    if tomtom and tomtomUid and tomtom.RemoveWaypoint then
        pcall(tomtom.RemoveWaypoint, tomtom, tomtomUid)
    end
    tomtomUid = nil
    ns.pinned = nil
end

local function QuestiePins(giver, questName)
    local questieMap = QuestieModule("QuestieMap")
    if not questieMap then return false end
    pcall(questieMap.ResetManualFrames, questieMap, PIN_TYPE)
    local title = "|cffffd100" .. questName .. "|r"
    local body = { { "Quest giver: ", giver.name or "?" } }
    if giver.item then
        body[1] = { giver.vendor and "Sells: " or "Drops: ", giver.item }
    end
    local ok
    if giver.kind == "npc" then
        ok = pcall(questieMap.ShowNPC, questieMap, giver.id, PIN_ICON, 1.2, title, body, false, PIN_TYPE)
    else
        ok = pcall(questieMap.ShowObject, questieMap, giver.id, PIN_ICON, 1.2, title, body, false, PIN_TYPE)
    end
    if ok then shown = giver end
    return ok
end

local function BlizzardWaypoint(loc)
    if not (C_Map.SetUserWaypoint and UiMapPoint and UiMapPoint.CreateFromCoordinates) then return false end
    if C_Map.CanSetUserWaypointOnMap and not C_Map.CanSetUserWaypointOnMap(loc.uiMap) then return false end
    local point = UiMapPoint.CreateFromCoordinates(loc.uiMap, loc.x / 100, loc.y / 100)
    local ok = pcall(C_Map.SetUserWaypoint, point)
    if ok and C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then
        pcall(C_SuperTrack.SetSuperTrackedUserWaypoint, true)
    end
    return ok
end

local function TomTomWaypoint(loc, title)
    local tomtom = rawget(_G, "TomTom")
    if not (ns.settings.useTomTom and tomtom and tomtom.AddWaypoint) then return false end
    if tomtomUid and tomtom.RemoveWaypoint then pcall(tomtom.RemoveWaypoint, tomtom, tomtomUid) end
    local ok, uid = pcall(tomtom.AddWaypoint, tomtom, loc.uiMap, loc.x / 100, loc.y / 100,
        { title = title, persistent = false, minimap = true, world = true })
    tomtomUid = ok and uid or nil
    return ok
end

local function OpenMap(uiMap)
    if not ns.settings.openMap or not WorldMapFrame then return end
    if InCombatLockdown() then
        ns.Print("In combat: the pin is set, open the map when you're out.")
        return
    end
    if not WorldMapFrame:IsShown() then
        if ToggleWorldMap then ToggleWorldMap() else ShowUIPanel(WorldMapFrame) end
    end
    WorldMapFrame:SetMapID(uiMap)
end

--- Show this quest's giver: pins, waypoint, map.
function ns.Navigate(questId)
    local info = ns.QuestInfo(questId)
    if not ns.DB() then
        ns.Print(info.name .. ": " .. ns.DBWarning())
        return
    end
    local giver, loc = ResolveGiver(questId)
    if not giver then
        ns.Print(info.name .. ": QuestieDB doesn't list who starts this quest.")
        return
    end
    if not loc then
        ns.Print(info.name .. ": QuestieDB has no location for " ..
            (giver.name or (giver.kind .. " " .. giver.id)) .. ".")
        return
    end

    local where = (ns.AreaName(loc.areaId) or "?") .. (" (%.1f, %.1f)"):format(loc.x, loc.y)
    if loc.dungeon then where = where .. ", inside " .. (ns.AreaName(loc.dungeon) or "a dungeon") end
    local who = giver.name or "?"
    if giver.item then
        who = (giver.vendor and "%s sells %s" or "%s drops %s"):format(who, giver.item)
    end

    local pinned = QuestiePins(giver, info.name)
    local waypoint = BlizzardWaypoint(loc)
    TomTomWaypoint(loc, info.name .. ": " .. (giver.name or ""))
    OpenMap(loc.uiMap)
    ns.pinned = (pinned or waypoint) and { quest = info.name, giver = giver.name, where = where } or nil

    if pinned or waypoint then
        ns.Print(("%s: %s - %s"):format(info.name, who, where))
    else
        ns.Print(("%s: %s - %s (couldn't place a pin on this map)"):format(info.name, who, where))
    end
end

function ns.PinnedGiver() return shown end
