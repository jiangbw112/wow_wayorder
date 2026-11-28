-- Wayorder: stop selection, soft limit 8, hard cap 12. Does not auto-fill zone quests.
-- Internal stop fields are the 0.1 contract names: id, questId, mapId, label.
-- SavedVariables and first-slice readers still see stopId, questID, uiMapID, title
-- aliases written at the NormalizeStored / Persist boundary.
local addonName, addon = ...
local Destinations = {}
addon.Destinations = Destinations

local stops = {}
local nextMapSeq = 1
local focusIndex = 1

local function EnsureDB()
    if not WayorderDB then
        WayorderDB = {}
    end
    if type(WayorderDB.stops) ~= "table" then
        WayorderDB.stops = stops
    end
end

-- Compatibility aliases for WayorderDB and older readers. Canonical fields
-- stay authoritative; aliases are mirrored only at this boundary.
local function ApplyCompatAliases(s)
    if type(s) ~= "table" then
        return s
    end
    if s.id ~= nil then
        s.stopId = s.id
    end
    if s.questId ~= nil then
        s.questID = s.questId
    end
    if s.mapId ~= nil then
        s.uiMapID = s.mapId
    end
    if s.label ~= nil then
        s.title = s.label
    end
    return s
end

local function Persist()
    EnsureDB()
    local i
    for i = 1, #stops do
        ApplyCompatAliases(stops[i])
    end
    WayorderDB.stops = stops
    WayorderDB.nextMapSeq = nextMapSeq
    WayorderDB.focusIndex = focusIndex
    addon.Util.Notify("DISPLAY_UPDATED")
end

local function FindIndex(stopId)
    for i = 1, #stops do
        if (stops[i].id or stops[i].stopId) == stopId then
            return i
        end
    end
    return nil
end

function Destinations.GetStops()
    return stops
end

function Destinations.Count()
    return #stops
end

function Destinations.GetFocusIndex()
    if focusIndex < 1 or focusIndex > #stops then
        focusIndex = (#stops > 0) and 1 or 0
    end
    return focusIndex
end

function Destinations.SetFocusIndex(index)
    if index and index >= 1 and index <= #stops then
        focusIndex = index
        Persist()
        return true
    end
    return false
end

function Destinations.GetFocus()
    local i = Destinations.GetFocusIndex()
    if i < 1 then
        return nil
    end
    return stops[i]
end

local function SourceFromKind(kind)
    if kind == addon.KIND_QUEST_PROGRESS then
        return "quest_objective"
    end
    if kind == addon.KIND_MAP_POINT then
        return "user"
    end
    return kind or "quest_turnin"
end

local function MakeQuestStop(entry)
    local id = "quest:" .. tostring(entry.questID)
    return {
        id = id,
        source = SourceFromKind(entry.kind),
        questId = entry.questID,
        mapId = entry.uiMapID,
        label = entry.title,
        x = entry.x,
        y = entry.y,
        hasOfficialCoords = not not entry.hasOfficialCoords,
        missingCoordsReason = entry.missingCoordsReason,
        coordSource = entry.coordSource,
        kind = entry.kind,
    }
end

-- returns ok, reason, stop
function Destinations.AddQuestEntry(entry)
    if not entry or not entry.questID then
        return false, "NOT_FOUND"
    end
    local stopId = "quest:" .. tostring(entry.questID)
    if FindIndex(stopId) then
        return false, "ALREADY"
    end
    if #stops >= addon.HARD_STOP_LIMIT then
        return false, "HARD_LIMIT"
    end
    local warnSoft = (#stops >= addon.SOFT_STOP_LIMIT)
    table.insert(stops, MakeQuestStop(entry))
    if not focusIndex or focusIndex < 1 then
        focusIndex = #stops
    end
    Persist()
    if warnSoft then
        return true, "SOFT_LIMIT", stops[#stops]
    end
    return true, "OK", stops[#stops]
end

function Destinations.AddQuestID(questID)
    local entry = addon.QuestLog.Find(questID)
    if not entry then
        return false, "NOT_FOUND"
    end
    return Destinations.AddQuestEntry(entry)
end

function Destinations.AddMapPoint(uiMapID, x, y, title)
    if not addon.Util.IsReadable(uiMapID) or not addon.Util.IsReadable(x) or not addon.Util.IsReadable(y) then
        return false, "NO_COORDS"
    end
    if #stops >= addon.HARD_STOP_LIMIT then
        return false, "HARD_LIMIT"
    end
    local warnSoft = (#stops >= addon.SOFT_STOP_LIMIT)
    local stopId = "map:" .. tostring(nextMapSeq)
    nextMapSeq = nextMapSeq + 1
    local label = title or ("地图点 " .. stopId)
    table.insert(stops, {
        id = stopId,
        source = "user",
        mapId = uiMapID,
        label = label,
        x = x,
        y = y,
        hasOfficialCoords = false,
        missingCoordsReason = nil,
        coordSource = "user",
        kind = addon.KIND_MAP_POINT,
    })
    if not focusIndex or focusIndex < 1 then
        focusIndex = #stops
    end
    Persist()
    if warnSoft then
        return true, "SOFT_LIMIT", stops[#stops]
    end
    return true, "OK", stops[#stops]
end

function Destinations.Remove(token)
    local index
    local n = tonumber(token)
    if n and n == math.floor(n) and stops[n] then
        index = n
    else
        index = FindIndex(tostring(token or ""))
    end
    if not index then
        return false, "NOT_FOUND"
    end
    table.remove(stops, index)
    if focusIndex > #stops then
        focusIndex = #stops
    end
    Persist()
    return true, "OK"
end

function Destinations.Clear()
    stops = {}
    focusIndex = 0
    Persist()
end

local function AdjustFocusAfterRemove(removedIndex)
    if focusIndex == removedIndex then
        if focusIndex > #stops then
            focusIndex = #stops
        end
    elseif focusIndex > removedIndex then
        focusIndex = focusIndex - 1
    end
end

function Destinations.RefreshQuestStops()
    local changed = false
    local canDrop = addon.QuestLog and addon.QuestLog.CanDropMissing
    local byId = nil
    if addon.QuestLog then
        if addon.QuestLog.Invalidate then
            addon.QuestLog.Invalidate()
        end
        if addon.QuestLog.Capture then
            local _, index = addon.QuestLog.Capture()
            byId = index
        elseif addon.QuestLog.Enumerate then
            byId = {}
            local entries = addon.QuestLog.Enumerate()
            local i
            for i = 1, #entries do
                if entries[i].questID then
                    byId[entries[i].questID] = entries[i]
                end
            end
        end
    end

    local i = 1
    while i <= #stops do
        local s = stops[i]
        local questId = s.questId or s.questID
        if questId then
            local entry = byId and byId[questId]
            if entry then
                local prevKind = s.kind
                local prevMap = s.mapId or s.uiMapID
                local prevX, prevY = s.x, s.y
                local prevOfficial, prevSource = s.hasOfficialCoords, s.coordSource
                local prevLabel = s.label or s.title
                local prevMissing = s.missingCoordsReason
                s.kind = entry.kind
                s.source = SourceFromKind(entry.kind)
                s.label = entry.title
                s.mapId = entry.uiMapID
                s.x = entry.x
                s.y = entry.y
                s.hasOfficialCoords = not not entry.hasOfficialCoords
                s.missingCoordsReason = entry.missingCoordsReason
                s.coordSource = entry.coordSource
                s.id = s.id or s.stopId
                s.questId = s.questId or s.questID
                if prevKind ~= s.kind or prevMap ~= s.mapId or prevX ~= s.x or prevY ~= s.y
                    or (not not prevOfficial) ~= s.hasOfficialCoords or prevSource ~= s.coordSource
                    or prevLabel ~= s.label or prevMissing ~= s.missingCoordsReason then
                    changed = true
                end
                i = i + 1
            elseif canDrop and canDrop(questId) then
                -- Seen this session and now gone, or never seen and the log
                -- has settled after login. An empty login flash must not
                -- reach here for unseen saved stops.
                table.remove(stops, i)
                AdjustFocusAfterRemove(i)
                changed = true
            else
                -- Unready, first ready snapshot, or empty flash: keep it.
                i = i + 1
            end
        else
            i = i + 1
        end
    end
    -- Drop the batch snapshot so later Find/Enumerate scan the live log
    -- (in-game /wayorder list, add, and offline tests that mutate stubs).
    if addon.QuestLog and addon.QuestLog.Invalidate then
        addon.QuestLog.Invalidate()
    end
    if changed then
        Persist()
    end
    return changed
end

local function NormalizeStored(s)
    if type(s) ~= "table" then
        return s
    end
    -- One-time migration of pre-0.1 / first-slice alias fields.
    s.id = s.id or s.stopId
    s.questId = s.questId or s.questID
    s.mapId = s.mapId or s.uiMapID
    s.label = s.label or s.title
    if not s.source then
        if s.kind == addon.KIND_QUEST_PROGRESS then
            s.source = "quest_objective"
        elseif s.kind == addon.KIND_MAP_POINT then
            s.source = "user"
        else
            s.source = s.kind or "quest_turnin"
        end
    end
    if s.source == "user" or s.kind == addon.KIND_MAP_POINT then
        s.coordSource = s.coordSource or "user"
        -- Player-provided points are not official C_QuestLog waypoints.
        if s.hasOfficialCoords == true and s.coordSource == "user" then
            s.hasOfficialCoords = false
        end
    elseif s.hasOfficialCoords and not s.coordSource then
        s.coordSource = "official"
    end
    return ApplyCompatAliases(s)
end

function Destinations.Restore()
    EnsureDB()
    if type(WayorderDB.stops) == "table" then
        stops = WayorderDB.stops
        local i
        for i = 1, #stops do
            NormalizeStored(stops[i])
        end
    end
    nextMapSeq = tonumber(WayorderDB.nextMapSeq) or nextMapSeq
    focusIndex = tonumber(WayorderDB.focusIndex) or focusIndex
end

function Destinations.MissingCoords()
    local missing = {}
    local i
    for i = 1, #stops do
        local s = stops[i]
        if not addon.Util.HasReadableCoords(s) then
            table.insert(missing, s)
        end
    end
    return missing
end
