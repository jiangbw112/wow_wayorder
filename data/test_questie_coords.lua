-- Offline tests for optional Questie coordinate fallback (Lua 5.1). No WoW client.
-- Mocks Questie.API / QuestieDB public getters and official C_QuestLog.

local addon = {
    CONTRACT_VERSION = "0.1",
    SOFT_STOP_LIMIT = 8,
    HARD_STOP_LIMIT = 12,
    KIND_QUEST_TURNIN = "quest_turnin",
    KIND_QUEST_PROGRESS = "quest_progress",
    KIND_MAP_POINT = "map_point",
    REASON_NO_OFFICIAL_WAYPOINT = "NO_OFFICIAL_WAYPOINT",
    REASON_MISSING_COORDS = "MISSING_COORDS",
    L = { NO_COORDS = "没有可读坐标，不能设路点，也不会编造坐标。" },
    callbacks = {},
}

_G.WayorderDB = { stops = {} }
_G.DEFAULT_CHAT_FRAME = { AddMessage = function() end }
_G.issecretvalue = nil
_G.canaccessvalue = nil

-- Official quest log stub. Tests mutate these tables.
local official = {}  -- questID -> {mapID, x, y} or nil
local questLog = {}  -- array of info tables

_G.C_QuestLog = {
    GetNextWaypoint = function(questID)
        local w = official[questID]
        if not w then
            return nil, nil, nil
        end
        return w[1], w[2], w[3]
    end,
    GetNumQuestLogEntries = function()
        return #questLog
    end,
    GetInfo = function(i)
        return questLog[i]
    end,
    ReadyForTurnIn = function(questID)
        local i
        for i = 1, #questLog do
            if questLog[i].questID == questID then
                return questLog[i].ready
            end
        end
        return false
    end,
    GetTitleForQuestID = function(questID)
        local i
        for i = 1, #questLog do
            if questLog[i].questID == questID then
                return questLog[i].title
            end
        end
        return nil
    end,
}

-- Questie / QuestieDB stubs (public surfaces only).
local finishedBy = {}
local objectives = {}
local triggerEnd = {}
local extraObjectives = {}
local npcSpawns, npcWaypoints = {}, {}
local objectSpawns, objectWaypoints = {}, {}
local itemNpcDrops, itemObjectDrops = {}, {}
local areaToUi = {
    [1519] = 1453, -- Stormwind AreaID -> UiMapID
    [1637] = 1454, -- Orgrimmar
    [215] = 1412,  -- Mulgore
}
local dungeonLocs = {}
local questieReady = false
local onReadyCbs = {}
local questUpdateCbs = {}

_G.Questie = nil
_G.QuestieLoader = nil
_G.QuestDB = nil
_G.NpcDB = nil
_G.ObjectDB = nil
_G.ItemDB = nil
_G.LibQuestieDB = nil

local function enableQuestie(ready)
    questieReady = not not ready
    _G.Questie = {
        API = {
            isReady = questieReady,
            RegisterOnReady = function(cb)
                if questieReady then
                    cb()
                    return
                end
                onReadyCbs[#onReadyCbs + 1] = cb
            end,
            RegisterForQuestUpdates = function(cb)
                questUpdateCbs[#questUpdateCbs + 1] = cb
            end,
        },
    }
    _G.QuestieLoader = {
        ImportModule = function(_, name)
            if name == "ZoneDB" then
                return {
                    GetUiMapIdByAreaId = function(_, areaId)
                        return areaToUi[areaId]
                    end,
                    GetDungeonLocation = function(_, areaId)
                        return dungeonLocs[areaId]
                    end,
                }
            end
            return nil
        end,
    }
    _G.QuestDB = {
        finishedBy = function(id) return finishedBy[id] end,
        objectives = function(id) return objectives[id] end,
        triggerEnd = function(id) return triggerEnd[id] end,
        extraObjectives = function(id) return extraObjectives[id] end,
    }
    _G.NpcDB = {
        spawns = function(id) return npcSpawns[id] end,
        waypoints = function(id) return npcWaypoints[id] end,
    }
    _G.ObjectDB = {
        spawns = function(id) return objectSpawns[id] end,
        waypoints = function(id) return objectWaypoints[id] end,
    }
    _G.ItemDB = {
        npcDrops = function(id) return itemNpcDrops[id] end,
        objectDrops = function(id) return itemObjectDrops[id] end,
    }
    _G.LibQuestieDB = { Quest = _G.QuestDB, Npc = _G.NpcDB, Object = _G.ObjectDB, Item = _G.ItemDB }
end

local function markQuestieReady()
    if not _G.Questie then
        enableQuestie(true)
        return
    end
    questieReady = true
    _G.Questie.API.isReady = true
    local i
    for i = 1, #onReadyCbs do
        onReadyCbs[i]()
    end
    onReadyCbs = {}
end

local function disableQuestie()
    questieReady = false
    onReadyCbs = {}
    questUpdateCbs = {}
    _G.Questie = nil
    _G.QuestieLoader = nil
    _G.QuestDB = nil
    _G.NpcDB = nil
    _G.ObjectDB = nil
    _G.ItemDB = nil
    _G.LibQuestieDB = nil
end

local function loadAddon(rel)
    local candidates = { rel, "../" .. rel, "/tmp/wow_wayorder/" .. rel }
    local fn, err
    local i
    for i = 1, #candidates do
        fn, err = loadfile(candidates[i])
        if fn then
            fn("Wayorder", addon)
            return
        end
    end
    error("load " .. rel .. ": " .. tostring(err))
end

loadAddon("Core/Constants.lua")
-- Constants.lua already set KIND_* / REASON_*; keep test addon fields.
loadAddon("Core/Util.lua")
loadAddon("QuestLog/QuestieCoords.lua")
loadAddon("QuestLog/QuestLog.lua")
loadAddon("Destinations/Destinations.lua")

local failed = 0
local function check(name, cond, detail)
    if cond then
        print("OK  " .. name)
    else
        failed = failed + 1
        print("FAIL  " .. name .. "  " .. tostring(detail))
    end
end

local function resetStops()
    _G.WayorderDB = { stops = {} }
    addon.Destinations.Clear()
end

-- 1. Official waypoint wins even when Questie has a different point.
disableQuestie()
enableQuestie(true)
official[100] = { 1453, 0.40, 0.50 }
questLog = { { questID = 100, title = "官方优先", isHeader = false, ready = true } }
npcSpawns[999] = { [1519] = { { 10, 20 } } }
finishedBy[100] = { { 999 }, nil }
local e = addon.QuestLog.Find(100)
check("official coords used", e and e.uiMapID == 1453 and e.x == 0.40 and e.y == 0.50, e and (e.x .. "," .. tostring(e.uiMapID)))
check("official source", e and e.coordSource == "official" and e.hasOfficialCoords == true)
check("official not overwritten by Questie 0-100 point", e and e.x ~= 0.10)

-- 2. When official is missing and Questie is ready, use finisher spawns (0-100 -> 0-1, AreaID -> uiMapID).
official[100] = nil
e = addon.QuestLog.Find(100)
check("questie turn-in coords", e and e.uiMapID == 1453 and math.abs(e.x - 0.10) < 1e-9 and math.abs(e.y - 0.20) < 1e-9, e and string.format("map=%s x=%s y=%s", tostring(e.uiMapID), tostring(e.x), tostring(e.y)))
check("questie source not official", e and e.coordSource == "questie" and e.hasOfficialCoords == false)
check("missing reason cleared when Questie fills", e and e.missingCoordsReason == nil)

-- 3. Objective quest: creature objective spawns.
questLog = { { questID = 200, title = "击杀目标", isHeader = false, ready = false } }
official[200] = nil
objectives[200] = { [1] = { { 42 } } }
npcSpawns[42] = { [1637] = { { 60, 70 } } }
e = addon.QuestLog.Find(200)
check("questie objective coords", e and e.uiMapID == 1454 and math.abs(e.x - 0.60) < 1e-9 and math.abs(e.y - 0.70) < 1e-9, e and string.format("map=%s x=%s", tostring(e.uiMapID), tostring(e.x)))
check("objective source questie", e and e.coordSource == "questie" and e.hasOfficialCoords == false)
check("kind is progress", e and e.kind == "quest_progress")

-- 4. Item objective resolves through npcDrops.
questLog = { { questID = 300, title = "收集物品", isHeader = false, ready = false } }
official[300] = nil
objectives[300] = { [3] = { { 55 } } }
itemNpcDrops[55] = { 77 }
npcSpawns[77] = { [1519] = { { 25, 35 } } }
e = addon.QuestLog.Find(300)
check("item objective via npcDrops", e and e.uiMapID == 1453 and math.abs(e.x - 0.25) < 1e-9 and math.abs(e.y - 0.35) < 1e-9, e and tostring(e and e.x))

-- 5. No Questie installed: missing official stays missing, no invented point.
disableQuestie()
questLog = { { questID = 100, title = "官方优先", isHeader = false, ready = true } }
official[100] = nil
e = addon.QuestLog.Find(100)
check("no questie: no coords", e and e.uiMapID == nil and e.x == nil and e.y == nil)
check("no questie: not official", e and e.hasOfficialCoords == false and e.coordSource == nil)
check("no questie: official missing reason", e and e.missingCoordsReason == "NO_OFFICIAL_WAYPOINT")
check("format says 缺坐标 not 无官方坐标", addon.Util.FormatCoords(e) == "缺坐标")

-- 6. Questie present but not ready: same missing behavior.
enableQuestie(false)
e = addon.QuestLog.Find(100)
check("unready questie: no coords", e and e.x == nil and e.hasOfficialCoords == false and e.coordSource == nil)
check("unready isReady false", addon.QuestieCoords.IsReady() == false)

-- 7. Later ready: hook refreshes stops and replans only when a plan already exists.
resetStops()
-- Add the quest while Questie is not ready (missing coords).
questLog = { { questID = 100, title = "稍后就绪", isHeader = false, ready = true } }
official[100] = nil
finishedBy[100] = { { 999 }, nil }
npcSpawns[999] = { [1519] = { { 10, 20 } } }
local ok, reason = addon.Destinations.AddQuestID(100)
check("added while unready", ok, reason)
local stops = addon.Destinations.GetStops()
check("stop missing before ready", stops[1] and not addon.Util.HasReadableCoords(stops[1]))
check("MissingCoords lists unready stop", #addon.Destinations.MissingCoords() == 1)

local refreshCount, replanCount = 0, 0
local hadPlan = false
addon.QuestieCoords.BindLifecycle({
    refreshStops = function()
        refreshCount = refreshCount + 1
        return addon.Destinations.RefreshQuestStops()
    end,
    hasPlan = function()
        return hadPlan
    end,
    replan = function()
        replanCount = replanCount + 1
    end,
})
check("hook while unready", addon.QuestieCoords.TryHookReady() == true)
check("unready hook does not fire immediately", refreshCount == 0 and replanCount == 0)

-- Ready, but no existing plan: refresh only.
markQuestieReady()
check("ready without plan refreshes stops", refreshCount == 1, refreshCount)
check("ready without plan does not replan", replanCount == 0, replanCount)
stops = addon.Destinations.GetStops()
check("stop filled after ready", stops[1] and stops[1].coordSource == "questie" and addon.Util.HasReadableCoords(stops[1]) and stops[1].hasOfficialCoords == false, stops[1] and tostring(stops[1].coordSource))
check("MissingCoords empty after Questie fill", #addon.Destinations.MissingCoords() == 0)
check("format shows Questie tag, not 无官方坐标", addon.Util.FormatCoords(stops[1]) == "地图1453 (0.10, 0.20)〔Questie〕", addon.Util.FormatCoords(stops[1]))

-- 8. Ready again with an existing plan: replan is requested.
-- Reset hook flags by disabling and re-enabling so TryHookReady can run? readyHooked stays true.
-- Use _FireReadyForTest after setting hadPlan.
hadPlan = true
refreshCount, replanCount = 0, 0
addon.QuestieCoords._FireReadyForTest()
check("ready with plan refreshes", refreshCount == 1)
check("ready with plan replans", replanCount == 1)

-- 9. User map points: coordSource=user, hasOfficialCoords false, still readable / not "无官方坐标".
resetStops()
ok = addon.Destinations.AddMapPoint(1453, 0.52, 0.55, "教堂区")
check("user point added", ok)
local u = addon.Destinations.GetStops()[1]
check("user coordSource", u and u.coordSource == "user" and u.hasOfficialCoords == false)
check("user still readable", addon.Util.HasReadableCoords(u))
check("user format has coords, not 无官方坐标", addon.Util.FormatCoords(u) == "地图1453 (0.52, 0.55)", addon.Util.FormatCoords(u))
check("user not in MissingCoords", #addon.Destinations.MissingCoords() == 0)
check("copy keeps coordSource", addon.Util.CopyStops({ u })[1].coordSource == "user")

-- 10. Dungeon finisher uses entrance coordinates, still converted to 0-1.
disableQuestie()
enableQuestie(true)
dungeonLocs[718] = { { 1519, 40, 80 } } -- Wailing Caverns-like: entrance in Stormwind test AreaID
questLog = { { questID = 400, title = "副本交任务", isHeader = false, ready = true } }
official[400] = nil
finishedBy[400] = { { 88 }, nil }
npcSpawns[88] = { [718] = { { 12, 34 } } }
e = addon.QuestLog.Find(400)
check("dungeon entrance used not interior", e and e.uiMapID == 1453 and math.abs(e.x - 0.40) < 1e-9 and math.abs(e.y - 0.80) < 1e-9, e and string.format("map=%s x=%s y=%s", tostring(e and e.uiMapID), tostring(e and e.x), tostring(e and e.y)))

-- 11. Trigger-end spawn list for turn-in with no finishedBy.
questLog = { { questID = 500, title = "事件完成", isHeader = false, ready = true } }
official[500] = nil
finishedBy[500] = { {}, {} }
triggerEnd[500] = { "Reach the spot", { [1519] = { { 88, 12 } } } }
e = addon.QuestLog.Find(500)
check("triggerEnd fallback for turn-in", e and e.coordSource == "questie" and math.abs(e.x - 0.88) < 1e-9 and math.abs(e.y - 0.12) < 1e-9, e and tostring(e and e.x))

-- 12. Object finisher.
questLog = { { questID = 600, title = "交到物体", isHeader = false, ready = true } }
official[600] = nil
finishedBy[600] = { nil, { 1234 } }
objectSpawns[1234] = { [215] = { { 50, 50 } } }
e = addon.QuestLog.Find(600)
check("object finisher", e and e.uiMapID == 1412 and math.abs(e.x - 0.50) < 1e-9, e and tostring(e and e.uiMapID))

-- 13. Planner still plans Questie-filled stops when hasOfficialCoords is false.
-- Load planner only for this check.
loadAddon("RouteData/TransportData.lua")
loadAddon("RouteData/Planner.lua")
addon.Planner.SetTestZoneMaps({
    ["Stormwind City"] = 1453,
    ["暴风城"] = 1453,
})
local r = addon.Planner.Plan({
    player = { faction = "Alliance", uiMapID = 1453, x = 0.20, y = 0.20 },
    stops = {
        {
            stopId = "quest:100",
            kind = "quest_turnin",
            title = "Questie 点",
            uiMapID = 1453,
            x = 0.10,
            y = 0.20,
            hasOfficialCoords = false,
            coordSource = "questie",
        },
    },
})
check("planner accepts questie coords without official flag", r and (r.status == "ok" or r.ok) and r.visitOrder and r.visitOrder[1] == "quest:100", r and (r.status .. " " .. tostring(r.reason)))
check("planner does not treat questie point as missing", r and #(r.missingCoords or {}) == 0)

if failed > 0 then
    print(string.format("%d test(s) failed", failed))
    os.exit(1)
end
print("all questie coord tests passed")
