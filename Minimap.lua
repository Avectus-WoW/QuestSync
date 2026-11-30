-- Minimap.lua: the QuestSync addon button.
--
-- A LibDataBroker launcher shown on the minimap through LibDBIcon (both embedded in Libs),
-- so button-collector addons and minimap skins pick it up like any other addon button.

local _, ns = ...

local NAME = "QuestSync"
local LDB = LibStub and LibStub("LibDataBroker-1.1", true)
local DBIcon = LibStub and LibStub("LibDBIcon-1.0", true)

local function Count(t)
    local n = 0
    for _ in pairs(t) do n = n + 1 end
    return n
end

local function OnTooltipShow(tt)
    tt:AddDoubleLine("QuestSync", "v" .. ns.VERSION, 1, 0.82, 0, 0.53, 0.53, 0.53)
    local diff = ns.ComputeDiff()
    if #diff.members == 0 then
        tt:AddLine("Not in a group. " .. Count(ns.mine) .. " quests in your log.", 0.8, 0.8, 0.8)
    else
        local synced = 0
        for _, m in ipairs(diff.members) do
            if m.hasAddon and m.quests then synced = synced + 1 end
        end
        tt:AddDoubleLine("Group members with QuestSync", synced .. "/" .. #diff.members, 0.8, 0.8, 0.8, 1, 1, 1)
        tt:AddDoubleLine("Your group is missing", #diff.partyMissing, 0.8, 0.8, 0.8, 1, 0.4, 0.4)
        tt:AddDoubleLine("You're missing", #diff.youMissing, 0.8, 0.8, 0.8, 0.3, 1, 0.3)
        tt:AddDoubleLine("Everyone has", #diff.shared, 0.8, 0.8, 0.8, 1, 1, 1)
    end
    local warn = ns.TIP_WARN
    if ns.DBWarning() then
        tt:AddLine(" ")
        tt:AddLine(ns.DBWarning(), warn[1], warn[2], warn[3], true)
        tt:AddLine("Quest givers and map pins are off.", warn[1], warn[2], warn[3], true)
    end
    local hint = ns.TIP_HINT
    tt:AddLine(" ")
    tt:AddLine("Click: show or hide the window", hint[1], hint[2], hint[3])
    if IsInGroup() then
        tt:AddLine("Shift-click: post the differences to group chat", hint[1], hint[2], hint[3])
    else
        tt:AddLine("Shift-click: post the differences to group chat", 0.5, 0.5, 0.5)
        tt:AddLine("You're not in a group.", warn[1], warn[2], warn[3])
    end
    tt:AddLine("Right-click: options", hint[1], hint[2], hint[3])
    tt:AddLine("Drag: move this button", hint[1], hint[2], hint[3])
end

local launcher

function ns.SetMinimapShown(show)
    ns.settings.minimap.hide = not show
    if not DBIcon then return end
    if show then DBIcon:Show(NAME) else DBIcon:Hide(NAME) end
end

ns.On("LOADED", function()
    if not (LDB and DBIcon) then return end
    launcher = LDB:NewDataObject(NAME, {
        type = "launcher",
        text = NAME,
        icon = ns.ICON,
        OnClick = function(_, button)
            if button == "RightButton" then
                ns.OpenOptions()
            elseif IsShiftKeyDown() then
                ns.ShareToChat()
            else
                ns.ToggleWindow()
            end
        end,
        OnTooltipShow = OnTooltipShow,
    })
    DBIcon:Register(NAME, launcher, ns.settings.minimap)
end)
