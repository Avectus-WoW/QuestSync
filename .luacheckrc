-- luacheck config for QuestSync (WoW Forever, Interface 16001)
-- Run from this folder:  luacheck .
std = "lua51"
max_line_length = false
exclude_files = { ".luacheckrc", "Libs/" }

-- Globals this addon defines
globals = {
    "QuestSync",
    "QuestSyncDB",
    "SLASH_QUESTSYNC1",
    "SLASH_QUESTSYNC2",
    "SlashCmdList",
    "UISpecialFrames",
    "QuestSync_OnAddonCompartmentClick",
}

-- WoW API and FrameXML globals the addon reads
read_globals = {
    "C_AddOns",
    -- Lua extensions
    "issecretvalue", "strtrim", "strsplit", "strjoin", "tostringall", "tinsert", "wipe",

    -- Namespaces
    "C_ChatInfo", "C_EventUtils", "C_Map", "C_QuestLog", "C_SuperTrack", "C_Timer",
    "UiMapPoint", "CreateVector2D",

    -- Frames and UI
    "CreateFrame", "UIParent", "GameTooltip", "GameTooltip_Hide", "DEFAULT_CHAT_FRAME",
    "WorldMapFrame", "ToggleWorldMap", "ShowUIPanel", "ChatEdit_InsertLink",
    "IsShiftKeyDown", "InCombatLockdown", "GetTime",

    -- Units and group
    "UnitName", "GetUnitName", "UnitGUID", "UnitExists", "UnitIsUnit", "UnitLevel",
    "IsInGroup", "IsInRaid", "GetNumGroupMembers", "GetNumSubgroupMembers", "Ambiguate",
    "UNKNOWNOBJECT",

    -- Quests
    -- Settings and sounds
    "Settings", "SettingsPanel", "HideUIPanel", "InterfaceOptions_AddCategory",
    "InterfaceOptionsFrame_OpenToCategory", "PlaySound", "SOUNDKIT",

    -- Libraries
    "LibStub",

    "QuestLogPushQuest", "GetQuestLink", "GetQuestDifficultyColor",

    -- Other addons (all optional, reached through rawget)
    "LibQuestieDB", "Questie", "QuestieLoader", "TomTom",
}
