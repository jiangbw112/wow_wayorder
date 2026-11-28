-- Wayorder: optional Questie / QuestieDB coordinate fallback.
-- Official C_QuestLog.GetNextWaypoint always wins. This module does not
-- vendor Questie or QuestieDB data; it only queries already-loaded public
-- getters when Questie.API.isReady is true.
--
-- Verified against Questie v12.15.0 and QuestieDB v1.1.6 public surfaces:
--   QuestDB.finishedBy / objectives / triggerEnd / extraObjectives
--   NpcDB.spawns / waypoints, ObjectDB.spawns / waypoints
--   ItemDB.npcDrops / objectDrops
--   QuestieLoader:ImportModule("ZoneDB"):GetUiMapIdByAreaId / GetDungeonLocation
--   Questie.API.isReady / RegisterOnReady / RegisterForQuestUpdates
local addonName, addon = ...
local QuestieCoords = {}
addon.QuestieCoords = QuestieCoords

local readyHooked = false
local questUpdateHooked = false
local lifecycle

local function SafeCall(fn, ...)
    if type(fn) ~= "function" then
        return nil
    end
    local ok, result = pcall(fn, ...)
    if ok then
        return result
    end
    return nil
end

local function EntityDB(kind)
    local lib = LibQuestieDB
    if kind == "quest" then
        return QuestDB or (lib and lib.Quest)
    end
    if kind == "npc" then
        return NpcDB or (lib and lib.Npc)
    end
    if kind == "object" then
        return ObjectDB or (lib and lib.Object)
    end
    if kind == "item" then
        return ItemDB or (lib and lib.Item)
    end
    return nil
end

local function EntityGet(db, field, id)
    if type(db) ~= "table" or id == nil then
        return nil
    end
    local named = db[field]
    if type(named) == "function" then
        local result = SafeCall(named, id)
        if result ~= nil then
            return result
        end
    end
    if type(db.Get) == "function" then
        return SafeCall(db.Get, id, field)
    end
    return nil
end

function QuestieCoords.HasDatabase()
    local quest = EntityDB("quest")
    return type(quest) == "table" and (type(quest.finishedBy) == "function" or type(quest.Get) == "function")
end

function QuestieCoords.IsReady()
    return Questie ~= nil
        and type(Questie.API) == "table"
        and Questie.API.isReady == true
        and QuestieCoords.HasDatabase()
end

local function GetZoneDB()
    if not QuestieLoader or type(QuestieLoader.ImportModule) ~= "function" then
        return nil
    end
    return SafeCall(function()
        return QuestieLoader:ImportModule("ZoneDB")
    end)
end

local function AreaToUiMapId(areaId)
    if not addon.Util.IsReadable(areaId) then
        return nil
    end
    local zoneDB = GetZoneDB()
    if zoneDB and type(zoneDB.GetUiMapIdByAreaId) == "function" then
        local uiMapId = SafeCall(zoneDB.GetUiMapIdByAreaId, zoneDB, areaId)
        if addon.Util.IsReadable(uiMapId) then
            return uiMapId
        end
    end
    return nil
end

local function DungeonEntrances(areaId)
    local zoneDB = GetZoneDB()
    if not zoneDB or type(zoneDB.GetDungeonLocation) ~= "function" then
        return nil
    end
    local locs = SafeCall(zoneDB.GetDungeonLocation, zoneDB, areaId)
    if type(locs) == "table" then
        return locs
    end
    return nil
end

-- QuestieDB coordinates are 0-100 percentages (docs/api.md). Wayorder uses C_Map 0-1.
local function ToMapSpace(x, y)
    if not addon.Util.IsReadable(x) or not addon.Util.IsReadable(y) then
        return nil, nil
    end
    if x == -1 or y == -1 then
        return nil, nil
    end
    return x / 100, y / 100
end

local function AddCandidate(out, areaId, x, y)
    local mx, my = ToMapSpace(x, y)
    if not mx then
        return
    end
    local uiMapId = AreaToUiMapId(areaId)
    if not uiMapId then
        return
    end
    out[#out + 1] = { mapId = uiMapId, x = mx, y = my }
end

local function CollectSpawnList(spawns, out)
    if type(spawns) ~= "table" then
        return
    end
    local areaId, points
    for areaId, points in pairs(spawns) do
        local entrances = DungeonEntrances(areaId)
        if entrances then
            local i
            for i = 1, #entrances do
                local row = entrances[i]
                if type(row) == "table" then
                    AddCandidate(out, row[1], row[2], row[3])
                end
            end
        elseif type(points) == "table" then
            local i
            for i = 1, #points do
                local coords = points[i]
                if type(coords) == "table" then
                    AddCandidate(out, areaId, coords[1], coords[2])
                end
            end
        end
    end
end

local function CollectWaypoints(waypoints, out)
    if type(waypoints) ~= "table" then
        return
    end
    local areaId, paths
    for areaId, paths in pairs(waypoints) do
        if type(paths) == "table" and paths[1] and type(paths[1]) == "table" and paths[1][1] then
            local pt = paths[1][1]
            if type(pt) == "table" then
                AddCandidate(out, areaId, pt[1], pt[2])
            end
        end
    end
end

local function CollectEntity(kind, id, out)
    local db = EntityDB(kind)
    if not db or not addon.Util.IsReadable(id) then
        return
    end
    CollectSpawnList(EntityGet(db, "spawns", id), out)
    if #out == 0 then
        CollectWaypoints(EntityGet(db, "waypoints", id), out)
    end
end

local function CollectNpcList(ids, out)
    if type(ids) ~= "table" then
        return
    end
    local i
    for i = 1, #ids do
        CollectEntity("npc", ids[i], out)
    end
end

local function CollectObjectList(ids, out)
    if type(ids) ~= "table" then
        return
    end
    local i
    for i = 1, #ids do
        CollectEntity("object", ids[i], out)
    end
end

local function CollectItem(itemId, out)
    local db = EntityDB("item")
    if not db or not addon.Util.IsReadable(itemId) then
        return
    end
    CollectNpcList(EntityGet(db, "npcDrops", itemId), out)
    CollectObjectList(EntityGet(db, "objectDrops", itemId), out)
end

-- finishedBy: { [1]=NpcId[]?, [2]=ObjectId[]? }  (QuestieDB General.t.lua)
local function CollectFinishers(questId, out)
    local finishedBy = EntityGet(EntityDB("quest"), "finishedBy", questId)
    if type(finishedBy) ~= "table" then
        return
    end
    CollectNpcList(finishedBy[1], out)
    CollectObjectList(finishedBy[2], out)
end

-- objectives: {
--   [1] creature { {npcId, text?, icon}, ... }
--   [2] object   { {objectId, text?, icon}, ... }
--   [3] item     { {itemId, text?, icon}, ... }
--   [5] killCredit { {npcIds, creditNpcId, text?, index}, ... }
--   [6] spell    { {spellId, text?, itemId}, ... }
-- }
local function CollectObjectives(questId, out)
    local quest = EntityDB("quest")
    local objectives = EntityGet(quest, "objectives", questId)
    if type(objectives) == "table" then
        local i, row
        if type(objectives[1]) == "table" then
            for i = 1, #objectives[1] do
                row = objectives[1][i]
                if type(row) == "table" then
                    CollectEntity("npc", row[1], out)
                end
            end
        end
        if type(objectives[2]) == "table" then
            for i = 1, #objectives[2] do
                row = objectives[2][i]
                if type(row) == "table" then
                    CollectEntity("object", row[1], out)
                end
            end
        end
        if type(objectives[3]) == "table" then
            for i = 1, #objectives[3] do
                row = objectives[3][i]
                if type(row) == "table" then
                    CollectItem(row[1], out)
                end
            end
        end
        if type(objectives[5]) == "table" then
            for i = 1, #objectives[5] do
                row = objectives[5][i]
                if type(row) == "table" then
                    CollectNpcList(row[1], out)
                    CollectEntity("npc", row[2], out)
                end
            end
        end
        if type(objectives[6]) == "table" then
            for i = 1, #objectives[6] do
                row = objectives[6][i]
                if type(row) == "table" then
                    CollectItem(row[3], out)
                end
            end
        end
    end

    local trigger = EntityGet(quest, "triggerEnd", questId)
    if type(trigger) == "table" then
        CollectSpawnList(trigger[2], out)
    end

    local extras = EntityGet(quest, "extraObjectives", questId)
    if type(extras) == "table" then
        local i
        for i = 1, #extras do
            local row = extras[i]
            if type(row) == "table" then
                CollectSpawnList(row[1], out)
            end
        end
    end
end

local function PickBest(candidates)
    if #candidates == 0 then
        return nil, nil, nil
    end
    local pos = addon.Util.GetPlayerMapPosition and addon.Util.GetPlayerMapPosition() or nil
    local playerMap, px, py
    if pos and addon.Util.IsReadable(pos.uiMapID or pos.mapId) and addon.Util.IsReadable(pos.x) and addon.Util.IsReadable(pos.y) then
        playerMap = pos.uiMapID or pos.mapId
        px, py = pos.x, pos.y
    end
    local best, bestDist, bestSame
    local i
    for i = 1, #candidates do
        local c = candidates[i]
        if playerMap and c.mapId == playerMap and px then
            local dx = c.x - px
            local dy = c.y - py
            local d = dx * dx + dy * dy
            if not bestSame or d < bestDist then
                bestSame = c
                bestDist = d
            end
        elseif not best then
            best = c
        end
    end
    local chosen = bestSame or best or candidates[1]
    return chosen.mapId, chosen.x, chosen.y
end

-- kind: "quest_turnin" / "quest_objective" (or KIND_* constants / isTurnIn boolean).
function QuestieCoords.Lookup(questId, kind)
    if not QuestieCoords.IsReady() then
        return nil, nil, nil
    end
    if not addon.Util.IsReadable(questId) then
        return nil, nil, nil
    end
    local turnIn = (kind == true or kind == addon.KIND_QUEST_TURNIN or kind == "quest_turnin")
    local out = {}
    if turnIn then
        CollectFinishers(questId, out)
    else
        CollectObjectives(questId, out)
    end
    -- A ready-for-turn-in quest with no finisher still may have an end trigger.
    if #out == 0 and turnIn then
        CollectObjectives(questId, out)
    end
    return PickBest(out)
end

function QuestieCoords.BindLifecycle(handlers)
    lifecycle = handlers or {}
end

local function FireReady()
    if not lifecycle then
        return
    end
    if lifecycle.refreshStops then
        lifecycle.refreshStops()
    end
    local hasPlan = false
    if lifecycle.hasPlan then
        hasPlan = not not lifecycle.hasPlan()
    end
    if hasPlan and lifecycle.replan then
        lifecycle.replan()
    end
end

local function HookQuestUpdates()
    if questUpdateHooked then
        return
    end
    if not (Questie and Questie.API and type(Questie.API.RegisterForQuestUpdates) == "function") then
        return
    end
    questUpdateHooked = true
    SafeCall(Questie.API.RegisterForQuestUpdates, function()
        if not lifecycle then
            return
        end
        local changed = true
        if lifecycle.refreshStops then
            changed = lifecycle.refreshStops()
        end
        if changed and lifecycle.hasPlan and lifecycle.hasPlan() and lifecycle.replan then
            lifecycle.replan()
        end
    end)
end

function QuestieCoords.TryHookReady()
    if readyHooked then
        if QuestieCoords.IsReady() then
            HookQuestUpdates()
        end
        return readyHooked
    end
    if not (Questie and Questie.API and type(Questie.API.RegisterOnReady) == "function") then
        return false
    end
    readyHooked = true
    SafeCall(Questie.API.RegisterOnReady, function()
        HookQuestUpdates()
        FireReady()
    end)
    return true
end

-- Exposed for offline tests: simulate Questie becoming ready later.
function QuestieCoords._FireReadyForTest()
    HookQuestUpdates()
    FireReady()
end
