-- Offline tests for P0–P2 refactor: quest-log snapshot, persist-on-change,
-- stale-quest handling, event batching, Notify isolation, field migration.
local addon = {
    callbacks = {},
}

local function loadAddon(rel)
    local candidates = { rel, "../" .. rel }
    local fn, err
    for i = 1, #candidates do
        fn, err = loadfile(candidates[i])
        if fn then
            fn("Wayorder", addon)
            return
        end
    end
    error("load " .. rel .. ": " .. tostring(err))
end

_G.WayorderDB = { stops = {} }
_G.DEFAULT_CHAT_FRAME = { AddMessage = function() end }

local official = {}
local questLog = {}
local enumerateCalls = 0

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
        for i = 1, #questLog do
            if questLog[i].questID == questID then
                return questLog[i].ready
            end
        end
        return false
    end,
    GetTitleForQuestID = function(questID)
        for i = 1, #questLog do
            if questLog[i].questID == questID then
                return questLog[i].title
            end
        end
        return nil
    end,
}

-- Count fresh enumerations (Capture/EnumerateFresh), not snapshot hits.
local rawGetInfo = _G.C_QuestLog.GetInfo
_G.C_QuestLog.GetInfo = function(i)
    if i == 1 then
        enumerateCalls = enumerateCalls + 1
    end
    return rawGetInfo(i)
end

loadAddon("Core/Constants.lua")
loadAddon("Core/Util.lua")
loadAddon("Core/Locale.lua")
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

-- ----- 1. QuestLog snapshot: one enumerate, many Find hits -----
questLog = {
    { questID = 10, title = "A", isHeader = false, ready = true },
    { questID = 20, title = "B", isHeader = false, ready = false },
}
official[10] = { 1453, 0.1, 0.2 }
official[20] = { 1454, 0.3, 0.4 }
enumerateCalls = 0
addon.QuestLog.Invalidate()
local list, index = addon.QuestLog.Capture()
local afterCapture = enumerateCalls
check("Capture enumerates once", afterCapture == 1, afterCapture)
check("Capture index has both quests", index[10] ~= nil and index[20] ~= nil)
check("Find uses snapshot, no extra scan", addon.QuestLog.Find(10) and addon.QuestLog.Find(10).title == "A" and enumerateCalls == afterCapture, enumerateCalls)
check("Enumerate uses snapshot", #addon.QuestLog.Enumerate() == 2 and enumerateCalls == afterCapture, enumerateCalls)

-- Without a snapshot, Find scans fresh (existing tests mutate the stub log).
addon.QuestLog.Invalidate()
enumerateCalls = 0
local e = addon.QuestLog.Find(20)
check("Find without snapshot still works", e and e.questID == 20)
check("Find without snapshot scans", enumerateCalls == 1, enumerateCalls)
enumerateCalls = 0
e = addon.QuestLog.Find(20)
check("second Find without snapshot scans again", enumerateCalls == 1, enumerateCalls)

-- ----- 3. Persist only when data changes; stale quests -----
resetStops()
questLog = {
    { questID = 10, title = "A", isHeader = false, ready = true },
    { questID = 20, title = "B", isHeader = false, ready = false },
}
local ok = addon.Destinations.AddQuestID(10)
check("add quest 10", ok)
ok = addon.Destinations.AddQuestID(20)
check("add quest 20", ok)
check("two stops after add", addon.Destinations.Count() == 2, addon.Destinations.Count())

-- Display notify count as a persist proxy.
local persistNotifies = 0
addon.Util.Register("DISPLAY_UPDATED", function()
    persistNotifies = persistNotifies + 1
end)

-- Log not ready: Refresh with no actual field changes should not Persist.
-- Do not call NoteLogEvent, so IsReady() is false.
persistNotifies = 0
local changed = addon.Destinations.RefreshQuestStops()
check("no-op refresh is unchanged", changed == false)
check("no-op refresh does not Persist", persistNotifies == 0, persistNotifies)

-- Title / coord change should persist even if log is not ready.
questLog[1].title = "A-renamed"
official[10] = { 1453, 0.11, 0.22 }
persistNotifies = 0
changed = addon.Destinations.RefreshQuestStops()
check("coord/title change is changed", changed == true)
check("coord/title change persists", persistNotifies == 1, persistNotifies)
local s10
for i = 1, addon.Destinations.Count() do
    local s = addon.Destinations.GetStops()[i]
    if (s.questId or s.questID) == 10 then
        s10 = s
    end
end
check("updated canonical label/map", s10 and s10.label == "A-renamed" and s10.x == 0.11, s10 and tostring(s10.label) .. " " .. tostring(s10.x))

-- Still not ready: removing a quest from the stub log must not drop the stop.
questLog = { { questID = 10, title = "A-renamed", isHeader = false, ready = true } }
official[20] = nil
persistNotifies = 0
changed = addon.Destinations.RefreshQuestStops()
check("log-not-ready does not delete missing quest", addon.Destinations.Count() == 2, addon.Destinations.Count())
check("log-not-ready missing quest is unchanged/no persist unless fields change", changed == false and persistNotifies == 0, tostring(changed) .. " " .. tostring(persistNotifies))

-- After a confirmed log event, the abandoned quest is removed.
addon.QuestLog.NoteLogEvent()
check("NoteLogEvent marks log ready", addon.QuestLog.IsReady() == true)
persistNotifies = 0
changed = addon.Destinations.RefreshQuestStops()
check("ready log deletes abandoned quest stop", changed == true and addon.Destinations.Count() == 1, tostring(changed) .. " count=" .. tostring(addon.Destinations.Count()))
check("delete persists", persistNotifies == 1, persistNotifies)
local remaining = addon.Destinations.GetStops()[1]
check("remaining stop is quest 10", remaining and (remaining.questId or remaining.questID) == 10)

-- ----- 7. NormalizeStored migration of alias-only saved data -----
_G.WayorderDB = {
    stops = {
        {
            stopId = "quest:77",
            questID = 77,
            uiMapID = 1413,
            title = "旧存档",
            kind = "quest_turnin",
            x = 0.4,
            y = 0.5,
            hasOfficialCoords = true,
        },
    },
    nextMapSeq = 3,
    focusIndex = 1,
}
addon.Destinations.Restore()
local migrated = addon.Destinations.GetStops()[1]
check("migrated id from stopId", migrated and migrated.id == "quest:77")
check("migrated questId from questID", migrated and migrated.questId == 77)
check("migrated mapId from uiMapID", migrated and migrated.mapId == 1413)
check("migrated label from title", migrated and migrated.label == "旧存档")
check("migrated source from kind", migrated and migrated.source == "quest_turnin")
check("compat alias stopId kept", migrated and migrated.stopId == "quest:77")
check("compat alias questID kept", migrated and migrated.questID == 77)
check("compat alias uiMapID kept", migrated and migrated.uiMapID == 1413)
check("compat alias title kept", migrated and migrated.title == "旧存档")

-- Constructors write canonical fields; Persist mirrors aliases.
resetStops()
questLog = { { questID = 10, title = "A", isHeader = false, ready = true } }
official[10] = { 1453, 0.1, 0.2 }
addon.QuestLog.Invalidate()
addon.Destinations.AddQuestID(10)
local fresh = addon.Destinations.GetStops()[1]
local freshDesc = fresh and string.format("id=%s questId=%s mapId=%s label=%s stopId=%s questID=%s uiMapID=%s title=%s", tostring(fresh.id), tostring(fresh.questId), tostring(fresh.mapId), tostring(fresh.label), tostring(fresh.stopId), tostring(fresh.questID), tostring(fresh.uiMapID), tostring(fresh.title)) or "nil"
check("new stop has canonical id", fresh and fresh.id == "quest:10" and fresh.questId == 10 and fresh.mapId == 1453 and fresh.label == "A", freshDesc)
check("Persist wrote compat aliases", fresh and fresh.stopId == "quest:10" and fresh.questID == 10 and fresh.uiMapID == 1453 and fresh.title == "A", freshDesc)

-- ----- 5. Notify isolates a throwing subscriber -----
local seen = {}
addon.callbacks["ISOLATION_TEST"] = nil
addon.Util.Register("ISOLATION_TEST", function()
    seen[#seen + 1] = "first"
    error("boom")
end)
addon.Util.Register("ISOLATION_TEST", function()
    seen[#seen + 1] = "second"
end)
addon.Util.Notify("ISOLATION_TEST")
check("Notify continues after subscriber error", seen[1] == "first" and seen[2] == "second", table.concat(seen, ","))

-- ----- 2. ScheduleOnce batches a burst -----
local runs = 0
local queued = {}
_G.C_Timer = {
    After = function(delay, fn)
        queued[#queued + 1] = { delay = delay, fn = fn }
    end,
}
local token = {}
addon.Util.ScheduleOnce(token, 0, function()
    runs = runs + 1
end)
addon.Util.ScheduleOnce(token, 0, function()
    runs = runs + 1
end)
addon.Util.ScheduleOnce(token, 0, function()
    runs = runs + 1
end)
check("ScheduleOnce queues one timer for a burst", #queued == 1, #queued)
queued[1].fn()
check("batched callback runs once", runs == 1, runs)
-- After flush, a new call can schedule again.
addon.Util.ScheduleOnce(token, 0, function()
    runs = runs + 1
end)
check("after flush can schedule again", #queued == 2, #queued)
queued[2].fn()
check("second wave runs once more", runs == 2, runs)
_G.C_Timer = nil

-- Immediate fallback without C_Timer still runs (tests / missing API).
runs = 0
addon.Util.ScheduleOnce({}, 0, function()
    runs = runs + 1
end)
check("no timer fallback runs immediately", runs == 1, runs)

-- ----- 4 / 6. DeriveProgress uses squared distance and Locale labels -----
loadAddon("RouteData/TransportData.lua")
loadAddon("RouteData/Planner.lua")
local result = {
    status = "ok",
    visitOrder = { "a", "b" },
    segments = {
        { legs = { { to = { mapId = 1, x = 0.10, y = 0.10 } } } },
        { legs = { { to = { mapId = 1, x = 0.50, y = 0.50 } } } },
    },
}
-- Distance from (0.10, 0.10) to (0.10, 0.10) is 0 <= ARRIVE_EPS.
local stops, idx = addon.Planner.DeriveProgress(result, { mapId = 1, x = 0.10, y = 0.10 })
check("arrived at first stop", idx == 2, idx)
check("visited label from Locale", stops[1] and stops[1].status == "visited" and stops[1].statusLabel == addon.L.PROGRESS_VISITED, stops[1] and stops[1].statusLabel)
check("current label from Locale", stops[2] and stops[2].status == "current" and stops[2].statusLabel == addon.L.PROGRESS_CURRENT, stops[2] and stops[2].statusLabel)
-- Just outside ARRIVE_EPS (0.04): 0.041^2 > 0.04^2, should not count as arrived.
stops, idx = addon.Planner.DeriveProgress(result, { mapId = 1, x = 0.10 + 0.041, y = 0.10 })
check("outside arrive eps is still current first", idx == 1, idx)
-- Just inside: 0.039^2 <= 0.04^2.
stops, idx = addon.Planner.DeriveProgress(result, { mapId = 1, x = 0.10 + 0.039, y = 0.10 })
check("inside arrive eps marks first visited", idx == 2, idx)

-- Locale strings match the previous hardcoded wording.
check("QUEST_LIST_ALL wording unchanged", addon.L.QUEST_LIST_ALL == "任务日志（待交优先显示在日志顺序中）：")
check("QUEST_LIST_TURNINS wording unchanged", addon.L.QUEST_LIST_TURNINS == "待交任务：")
check("QUEST_FLAG wording unchanged", addon.L.QUEST_FLAG_TURNIN == "待交" and addon.L.QUEST_FLAG_PROGRESS == "进行中")
check("PROGRESS wording unchanged", addon.L.PROGRESS_VISITED == "已过" and addon.L.PROGRESS_CURRENT == "当前" and addon.L.PROGRESS_PENDING == "未到")

print("----")
if failed > 0 then
    print("FAILED " .. failed)
    os.exit(1)
else
    print("ALL PASSED")
end
