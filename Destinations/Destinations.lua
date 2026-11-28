-- Wayorder: stop selection, soft limit 8, hard cap 12. Does not auto-fill zone quests.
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

local function Persist()
    EnsureDB()
    WayorderDB.stops = stops
    WayorderDB.nextMapSeq = nextMapSeq
    WayorderDB.focusIndex = focusIndex
    addon.Util.Notify("DISPLAY_UPDATED")
end

local function FindIndex(stopId)
    local i
    for i = 1, #stops do
        if stops[i].stopId == stopId then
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
        -- kept so saved variables from the first slice still load
        stopId = id,
        kind = entry.kind,
        questID = entry.questID,
        title = entry.title,
        uiMapID = entry.uiMapID,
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
        stopId = stopId,
        kind = addon.KIND_MAP_POINT,
        title = label,
        uiMapID = uiMapID,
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

function Destinations.RefreshQuestStops()
    local changed = false
    local i
    for i = 1, #stops do
        local s = stops[i]
        if s.questID then
            local entry = addon.QuestLog.Find(s.questID)
            if entry then
                local prevKind, prevMap, prevX, prevY, prevOfficial, prevSource = s.kind, s.mapId or s.uiMapID, s.x, s.y, s.hasOfficialCoords, s.coordSource
                s.kind = entry.kind
                s.source = SourceFromKind(entry.kind)
                s.title = entry.title
                s.label = entry.title
                s.uiMapID = entry.uiMapID
                s.mapId = entry.uiMapID
                s.x = entry.x
                s.y = entry.y
                s.hasOfficialCoords = not not entry.hasOfficialCoords
                s.missingCoordsReason = entry.missingCoordsReason
                s.coordSource = entry.coordSource
                s.id = s.id or s.stopId
                s.questId = s.questId or s.questID
                if prevKind ~= s.kind or prevMap ~= s.mapId or prevX ~= s.x or prevY ~= s.y
                    or (not not prevOfficial) ~= s.hasOfficialCoords or prevSource ~= s.coordSource then
                    changed = true
                end
            end
        end
    end
    Persist()
    return changed
end

local function NormalizeStored(s)
    s.id = s.id or s.stopId
    s.stopId = s.stopId or s.id
    s.questId = s.questId or s.questID
    s.questID = s.questID or s.questId
    s.mapId = s.mapId or s.uiMapID
    s.uiMapID = s.uiMapID or s.mapId
    s.label = s.label or s.title
    s.title = s.title or s.label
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
    return s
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
