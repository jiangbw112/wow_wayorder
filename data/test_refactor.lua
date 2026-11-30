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
    if addon.QuestLog and addon.QuestLog.ResetSessionState then
        addon.QuestLog.ResetSessionState()
    end
    _G.WayorderDB = { stops = {} }
    addon.Destinations.Clear()
end

local function stopIds()
    local out = {}
    local stops = addon.Destinations.GetStops()
    local i
    for i = 1, #stops do
        out[#out + 1] = stops[i].questId or stops[i].questID
    end
    table.sort(out)
    return table.concat(out, ",")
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

-- NoteLogEvent after unready refreshes is NOT enough to drop a quest that
-- has never appeared in a ready snapshot (first ready snapshot after login).
addon.QuestLog.NoteLogEvent()
check("NoteLogEvent with a numeric count sets IsReady", addon.QuestLog.IsReady() == true)
check("first numeric event is not yet stable", addon.QuestLog.IsStable() == false)
persistNotifies = 0
changed = addon.Destinations.RefreshQuestStops()
check("first ready snapshot does not wipe unseen saved stops", addon.Destinations.Count() == 2, stopIds())
check("first ready snapshot does not persist a deletion", changed == false and persistNotifies == 0, tostring(changed) .. " " .. tostring(persistNotifies))

-- ----- Login empty flash must not wipe saved stops -----
resetStops()
questLog = {
    { questID = 10, title = "A", isHeader = false, ready = true },
    { questID = 20, title = "B", isHeader = false, ready = false },
}
official[10] = { 1453, 0.1, 0.2 }
official[20] = { 1454, 0.3, 0.4 }
ok = addon.Destinations.AddQuestID(10)
check("flash setup add 10", ok)
ok = addon.Destinations.AddQuestID(20)
check("flash setup add 20", ok)
questLog = {}
addon.QuestLog.NoteLogEvent()
check("empty flash NoteLogEvent is numeric/ready", addon.QuestLog.IsReady() == true)
check("empty flash is not stable", addon.QuestLog.IsStable() == false)
changed = addon.Destinations.RefreshQuestStops()
check("empty flash keeps saved stops", addon.Destinations.Count() == 2, stopIds())
check("empty flash CanDropMissing is false for unseen", addon.QuestLog.CanDropMissing(10) == false and addon.QuestLog.CanDropMissing(20) == false)

-- First populated/ready snapshot still must not wipe archived quests that
-- have never been seen in this session (log may still be filling).
questLog = { { questID = 10, title = "A", isHeader = false, ready = true } }
addon.QuestLog.NoteLogEvent()
changed = addon.Destinations.RefreshQuestStops()
check("first populated snapshot keeps unseen saved stop", addon.Destinations.Count() == 2 and stopIds() == "10,20", stopIds())
check("quest 10 remembered, 20 not yet", addon.QuestLog.WasSeenThisSession(10) == true and addon.QuestLog.WasSeenThisSession(20) == false)

-- A quest seen in a ready snapshot this session, then gone, is removed
-- immediately (no need to wait for settle).
questLog = {
    { questID = 10, title = "A", isHeader = false, ready = true },
    { questID = 20, title = "B", isHeader = false, ready = false },
}
official[20] = { 1454, 0.3, 0.4 }
addon.QuestLog.NoteLogEvent()
addon.Destinations.RefreshQuestStops()
check("both quests seen this session", addon.QuestLog.WasSeenThisSession(10) and addon.QuestLog.WasSeenThisSession(20))
questLog = { { questID = 10, title = "A", isHeader = false, ready = true } }
official[20] = nil
persistNotifies = 0
changed = addon.Destinations.RefreshQuestStops()
check("seen-then-gone quest stop is removed", changed == true and stopIds() == "10", stopIds())
check("seen-then-gone removal persists", persistNotifies == 1, persistNotifies)

-- Offline completion: a saved stop never seen this session is cleaned
-- only after the log is marked stable.
resetStops()
questLog = {
    { questID = 10, title = "A", isHeader = false, ready = true },
    { questID = 30, title = "C", isHeader = false, ready = true },
}
official[10] = { 1453, 0.1, 0.2 }
official[30] = { 1413, 0.2, 0.3 }
ok = addon.Destinations.AddQuestID(10)
ok = addon.Destinations.AddQuestID(30) and ok
check("offline-cleanup setup", ok and addon.Destinations.Count() == 2, stopIds())
-- Login: empty flash, then only quest 10 is present (30 was completed offline).
questLog = {}
addon.QuestLog.NoteLogEvent()
addon.Destinations.RefreshQuestStops()
questLog = { { questID = 10, title = "A", isHeader = false, ready = true } }
addon.QuestLog.NoteLogEvent()
addon.Destinations.RefreshQuestStops()
check("before settle, offline-completed stop is kept", stopIds() == "10,30", stopIds())
addon.QuestLog.MarkStable()
check("MarkStable flips IsStable", addon.QuestLog.IsStable() == true)
persistNotifies = 0
changed = addon.Destinations.RefreshQuestStops()
check("after settle, never-seen stop is removed", changed == true and stopIds() == "10", stopIds())
check("settle cleanup persists", persistNotifies == 1, persistNotifies)

-- MarkStable before any numeric event must not enable deletion.
resetStops()
questLog = { { questID = 10, title = "A", isHeader = false, ready = true } }
ok = addon.Destinations.AddQuestID(10)
questLog = {}
addon.QuestLog.MarkStable()
check("MarkStable without an event is not stable", addon.QuestLog.IsStable() == false)
changed = addon.Destinations.RefreshQuestStops()
check("no event + MarkStable does not delete", addon.Destinations.Count() == 1, stopIds())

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
-- Fresh result, just outside ARRIVE_EPS (0.04): 0.041^2 > 0.04^2, not arrived.
local fresh = {
    status = "ok",
    visitOrder = { "a", "b" },
    segments = {
        { legs = { { to = { mapId = 1, x = 0.10, y = 0.10 } } } },
        { legs = { { to = { mapId = 1, x = 0.50, y = 0.50 } } } },
    },
}
stops, idx = addon.Planner.DeriveProgress(fresh, { mapId = 1, x = 0.10 + 0.041, y = 0.10 })
check("outside arrive eps on a fresh result is still current first", idx == 1, idx)
-- After arriving at stop 1, leaving the radius must not bounce back.
stops, idx = addon.Planner.DeriveProgress(result, { mapId = 1, x = 0.10 + 0.041, y = 0.10 })
check("leaving first stop does not bounce progress", idx == 2 and stops[1] and stops[1].status == "visited", idx)
-- Just inside on a fresh result: 0.039^2 <= 0.04^2.
stops, idx = addon.Planner.DeriveProgress(fresh, { mapId = 1, x = 0.10 + 0.039, y = 0.10 })
check("inside arrive eps marks first visited", idx == 2, idx)
-- Standing at stop 3 must not mark stops 1 and 2 visited.
local three = {
    status = "ok",
    visitOrder = { "a", "b", "c" },
    segments = {
        { legs = { { to = { mapId = 1, x = 0.10, y = 0.10 } } } },
        { legs = { { to = { mapId = 1, x = 0.50, y = 0.50 } } } },
        { legs = { { to = { mapId = 1, x = 0.80, y = 0.80 } } } },
    },
}
stops, idx = addon.Planner.DeriveProgress(three, { mapId = 1, x = 0.80, y = 0.80 })
check("standing at third stop does not skip the first two", idx == 1 and stops[1] and stops[1].status == "current", idx)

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
