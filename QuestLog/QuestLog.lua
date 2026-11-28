-- Wayorder: read the Forever quest log via C_QuestLog, with optional Questie fallback.
-- ReadyForTurnIn / IsComplete mark turn-ins. Official GetNextWaypoint wins.
-- When that returns nothing, query a loaded and ready Questie for turn-in or
-- objective coordinates. Never invent a point, and never label a Questie point
-- as official.
local addonName, addon = ...
local QuestLog = {}
addon.QuestLog = QuestLog

local lastList = {}

-- Optional snapshot used by RefreshQuestStops so Find/Enumerate do not
-- rescan the whole log once per stop. Capture() builds it; Invalidate()
-- drops it. Without a snapshot, Enumerate/Find always scan fresh so
-- offline tests that mutate the stub log between calls stay correct.
local snapList = nil
local snapById = nil

-- Session state for safe stop cleanup. A numeric GetNumQuestLogEntries()
-- (including 0) is not enough to delete saved stops: login often flashes
-- an empty log first.
-- seenThisSession: quest IDs observed in a snapshot after NoteLogEvent.
-- stable: the log has settled after login (later update or delayed refresh).
local seenThisSession = {}
local numericEventCount = 0
local stable = false

local function TitleFor(questID, info)
    if info and info.title and info.title ~= "" then
        return info.title
    end
    if C_QuestLog.GetTitleForQuestID then
        local title = C_QuestLog.GetTitleForQuestID(questID)
        if title and title ~= "" then
            return title
        end
    end
    return "任务 " .. tostring(questID)
end

local function IsTurnIn(questID)
    local ready
    if C_QuestLog.ReadyForTurnIn then
        ready = C_QuestLog.ReadyForTurnIn(questID)
    end
    if ready == true then
        return true
    end
    if C_QuestLog.IsComplete and C_QuestLog.IsComplete(questID) then
        return true
    end
    return false
end

-- Returns mapID, x, y, or nil plus a reason. Does not invent a fallback coordinate.
function QuestLog.GetOfficialWaypoint(questID)
    if not questID or not C_QuestLog.GetNextWaypoint then
        return nil, nil, nil, addon.REASON_NO_OFFICIAL_WAYPOINT
    end
    local mapID, x, y = C_QuestLog.GetNextWaypoint(questID)
    local Util = addon.Util
    if Util.IsReadable(mapID) and Util.IsReadable(x) and Util.IsReadable(y) then
        return mapID, x, y, nil
    end
    return nil, nil, nil, addon.REASON_NO_OFFICIAL_WAYPOINT
end

local function EnumerateFresh()
    local entries = {}
    if not C_QuestLog or not C_QuestLog.GetNumQuestLogEntries or not C_QuestLog.GetInfo then
        return entries
    end
    local numShown = C_QuestLog.GetNumQuestLogEntries()
    if not numShown then
        return entries
    end
    local i
    for i = 1, numShown do
        local info = C_QuestLog.GetInfo(i)
        if info and not info.isHeader and info.questID and not info.isHidden then
            local questID = info.questID
            local mapID, x, y, missing = QuestLog.GetOfficialWaypoint(questID)
            local turnIn = IsTurnIn(questID)
            local hasOfficial = mapID ~= nil
            local coordSource
            if hasOfficial then
                coordSource = "official"
            elseif addon.QuestieCoords then
                local qMap, qX, qY = addon.QuestieCoords.Lookup(questID, turnIn and addon.KIND_QUEST_TURNIN or addon.KIND_QUEST_PROGRESS)
                if addon.Util.IsReadable(qMap) and addon.Util.IsReadable(qX) and addon.Util.IsReadable(qY) then
                    mapID, x, y = qMap, qX, qY
                    missing = nil
                    coordSource = "questie"
                end
            end
            table.insert(entries, {
                questLogIndex = info.questLogIndex or i,
                questID = questID,
                title = TitleFor(questID, info),
                isTurnIn = turnIn,
                kind = turnIn and addon.KIND_QUEST_TURNIN or addon.KIND_QUEST_PROGRESS,
                uiMapID = mapID,
                x = x,
                y = y,
                hasOfficialCoords = hasOfficial,
                missingCoordsReason = missing,
                coordSource = coordSource,
            })
        end
    end
    return entries
end

local function IndexEntries(entries)
    local byId = {}
    local i
    for i = 1, #entries do
        local questID = entries[i].questID
        if questID then
            byId[questID] = entries[i]
        end
    end
    return byId
end

function QuestLog.Invalidate()
    snapList = nil
    snapById = nil
end

-- Call when QUEST_LOG_UPDATE / QUEST_WATCH_UPDATE / WAYPOINT_UPDATE fire.
-- A numeric count (including 0) is recorded but does not mark the log
-- stable and does not, by itself, authorize deleting unseen saved stops.
function QuestLog.NoteLogEvent()
    QuestLog.Invalidate()
    if C_QuestLog and C_QuestLog.GetNumQuestLogEntries then
        local num = C_QuestLog.GetNumQuestLogEntries()
        if type(num) == "number" then
            numericEventCount = numericEventCount + 1
        end
    end
end

-- True after at least one numeric log event. Not a deletion gate:
-- an empty login flash is also a numeric event.
function QuestLog.IsReady()
    return numericEventCount > 0
end

function QuestLog.IsStable()
    return stable
end

-- Called after the post-login log has settled (a later update or a
-- delayed refresh). Unseen saved stops may then be cleaned up.
function QuestLog.MarkStable()
    if numericEventCount > 0 then
        stable = true
    end
end

-- Test helper: clear session memory without reloading the module.
function QuestLog.ResetSessionState()
    seenThisSession = {}
    numericEventCount = 0
    stable = false
    snapList = nil
    snapById = nil
end

function QuestLog.WasSeenThisSession(questID)
    return questID ~= nil and seenThisSession[questID] == true
end

-- Deletion rule for a quest stop whose id is missing from the current snapshot:
--   * drop if this quest id appeared in a ready snapshot earlier this session
--     and is now gone (completed/abandoned while playing);
--   * drop never-seen ids only after the log is stable (offline completion);
--   * never drop just because the first numeric reading was 0 or because this
--     is the first ready snapshot after login.
function QuestLog.CanDropMissing(questID)
    if not questID then
        return false
    end
    if seenThisSession[questID] then
        return true
    end
    return stable
end

local function RememberSnapshot(entries)
    -- Only remember ids from snapshots taken after a numeric log event.
    -- Unready enumerations (login, offline tests) must not mark ids as seen.
    if numericEventCount < 1 or not entries then
        return
    end
    local i
    for i = 1, #entries do
        local questID = entries[i].questID
        if questID then
            seenThisSession[questID] = true
        end
    end
end

-- Build a questID-indexed snapshot for a refresh batch. Invalidated by
-- Invalidate() / NoteLogEvent(), or replaced by another Capture().
function QuestLog.Capture()
    snapList = EnumerateFresh()
    snapById = IndexEntries(snapList)
    RememberSnapshot(snapList)
    return snapList, snapById
end

function QuestLog.Enumerate()
    if snapList then
        return snapList
    end
    return EnumerateFresh()
end

function QuestLog.GetTurnIns()
    local all = QuestLog.Enumerate()
    local out = {}
    local i
    for i = 1, #all do
        if all[i].isTurnIn then
            table.insert(out, all[i])
        end
    end
    return out
end

function QuestLog.Find(questID)
    if snapById then
        return snapById[questID]
    end
    local all = QuestLog.Enumerate()
    local i
    for i = 1, #all do
        if all[i].questID == questID then
            return all[i]
        end
    end
    return nil
end

function QuestLog.SetLastList(list)
    lastList = list or {}
end

function QuestLog.GetLastList()
    return lastList
end

function QuestLog.ResolveFromToken(token)
    local n = tonumber(token)
    if not n then
        return nil
    end
    -- Integer list index first if it matches the last printed list.
    if n == math.floor(n) and lastList[n] then
        return lastList[n]
    end
    return QuestLog.Find(n)
end
