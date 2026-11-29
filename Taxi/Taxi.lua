-- Wayorder: read-only flight master / taxi node snapshot for the route adapter.
-- Never starts a flight. This file must stay free of travel-execution APIs.
--
-- Confirmed opened flight points are persisted in WayorderDB.discoveredTaxi
-- only when the player opens the flight master's taxi map. Each later
-- TAXIMAP_OPENED refreshes that local record once from GetAllTaxiNodes
-- Current / Reachable. Planning reads the saved record. Changing zones, or a
-- later snapshot that lacks discovery flags, must not turn a confirmed flight
-- point back into "unknown", and must not mark unknown nodes as opened.
--
-- Forever has not live-verified every C_TaxiMap field: GetTaxiNodesForMap may
-- omit isUndiscovered, and GetAllTaxiNodes usually exposes `state` instead.
-- Unknown still equals unopened. The static transport pack has no numeric
-- nodeIDs, so records are also keyed and matched by name, with conservative
-- zh/en fill-in from the pack's own name / nameCN pairs only.
local addonName, addon = ...
local Taxi = {}
addon.Taxi = Taxi

local atFlightMaster = false
local lastOpenedSystem = nil
local packFlightIndex = nil

local function FactionLabel(faction)
    if Enum and Enum.FlightPathFaction then
        if faction == Enum.FlightPathFaction.Neutral then
            return "Neutral"
        end
        if faction == Enum.FlightPathFaction.Horde then
            return "Horde"
        end
        if faction == Enum.FlightPathFaction.Alliance then
            return "Alliance"
        end
    end
    if faction == 0 then
        return "Neutral"
    end
    if faction == 1 then
        return "Horde"
    end
    if faction == 2 then
        return "Alliance"
    end
    return nil
end

local function Readable(v)
    if addon.Util and addon.Util.IsReadable then
        return addon.Util.IsReadable(v)
    end
    return v ~= nil
end

local function VectorXY(pos)
    if addon.Util and addon.Util.VectorXY then
        return addon.Util.VectorXY(pos)
    end
    if type(pos) ~= "table" then
        return nil, nil
    end
    return pos.x, pos.y
end

local function NodeField(n, ...)
    if type(n) ~= "table" then
        return nil
    end
    local i
    for i = 1, select("#", ...) do
        local v = n[select(i, ...)]
        if v ~= nil then
            return v
        end
    end
    return nil
end

local function EnsureDB()
    if not WayorderDB then
        WayorderDB = {}
    end
    if type(WayorderDB.discoveredTaxi) ~= "table" then
        WayorderDB.discoveredTaxi = {}
    end
    if type(WayorderDB.mapIdByZoneName) ~= "table" then
        WayorderDB.mapIdByZoneName = {}
    end
    return WayorderDB
end

-- Forever taxi-map frames have been observed to report Eastern Kingdoms
-- nodes under uiMapID 2548 and Kalimdor nodes under 2652, often with x/y
-- outside C_Map 0-1 or negative. Those IDs have not been pinned with a
-- live /wayorder dumpids. This table is only an unreliable-frame filter
-- so those values are not treated as zone-map coordinates for lining,
-- point selection, or mapIdByZoneName. It is not a product fact and must
-- not be copied into the static transport pack or zone-name bindings
-- (do not treat 2548/2652 as Riverglades or any other named zone).
local UNRELIABLE_TAXI_FRAME_MAP_IDS = {
    [2548] = true,
    [2652] = true,
}

-- Strip a single Forever "place, zone" / "地名，区域" suffix for flight
-- name matching. Only that common form is removed; apostrophes and other
-- punctuation (Light's Hope Chapel, Nijel's Point) are left alone. The
-- suffix is not itself used as a lookup name.
function Taxi.StripFlightZoneSuffix(name)
    if type(name) ~= "string" then
        return nil
    end
    local s = name:gsub("^%s+", ""):gsub("%s+$", "")
    if s == "" then
        return s
    end
    local place, zone = s:match("^(.-)，([^，]+)$")
    if not place then
        place, zone = s:match("^(.-), ([^,]+)$")
    end
    if place and zone then
        place = place:gsub("^%s+", ""):gsub("%s+$", "")
        zone = zone:gsub("^%s+", ""):gsub("%s+$", "")
        if place ~= "" and zone ~= "" then
            return place
        end
    end
    return s
end

function Taxi.IsCompoundPlaceZoneName(name)
    if type(name) ~= "string" then
        return false
    end
    local trimmed = name:gsub("^%s+", ""):gsub("%s+$", "")
    local stripped = Taxi.StripFlightZoneSuffix(name)
    return type(stripped) == "string" and stripped ~= "" and stripped ~= trimmed
end

-- C_Map zone-map coordinates are in 0-1. Values outside that range, or
-- negative, are not used as zone-map coordinates for lining or selection.
function Taxi.IsZoneMapCoordinate(x, y)
    return type(x) == "number" and type(y) == "number"
        and x >= 0 and x <= 1 and y >= 0 and y <= 1
end

function Taxi.IsUnreliableTaxiFrameMapId(mapID)
    return mapID ~= nil and UNRELIABLE_TAXI_FRAME_MAP_IDS[mapID] == true
end

-- Keep uiMapID/x/y only when they can be treated as zone-map fields.
-- Unreliable taxi-map frames and out-of-range coordinates are dropped
-- rather than used to draw lines or pick points.
function Taxi.ApplyZoneMapFields(n)
    if type(n) ~= "table" then
        return n
    end
    local mapID = n.uiMapID
    local x, y = n.x, n.y
    local hasCoords = x ~= nil or y ~= nil
    -- Missing coordinates are not themselves a reason to drop a usable
    -- zone uiMapID. Drop the frame only when it is an unreliable taxi-map
    -- id, or when coordinates are present but not in C_Map 0-1.
    if Taxi.IsUnreliableTaxiFrameMapId(mapID) or (hasCoords and not Taxi.IsZoneMapCoordinate(x, y)) then
        n.uiMapID = nil
        n.x = nil
        n.y = nil
    end
    return n
end

local function RememberMapName(mapID, name)
    if not Readable(mapID) or type(name) ~= "string" or name == "" then
        return
    end
    -- Zone names in mapIdByZoneName may only come from C_Map.GetMapInfo
    -- (and its children). Flight labels such as "鹰巢山，辛特兰" must not
    -- be written here. Already-polluted compound keys are ignored at
    -- read time; correct zone bindings are left in place.
    if Taxi.IsCompoundPlaceZoneName(name) then
        return
    end
    if Taxi.IsUnreliableTaxiFrameMapId(mapID) then
        return
    end
    local db = EnsureDB()
    local key = string.lower(name)
    db.mapIdByZoneName[key] = mapID
    if addon.Planner and addon.Planner.LearnMapName then
        addon.Planner.LearnMapName(mapID, name)
    end
end

local function LearnMapInfo(mapID)
    if not Readable(mapID) or not C_Map or not C_Map.GetMapInfo then
        return nil
    end
    local info = C_Map.GetMapInfo(mapID)
    if type(info) == "table" then
        RememberMapName(mapID, info.name)
        return info
    end
    return nil
end

function Taxi.IsAtFlightMaster()
    return atFlightMaster
end

function Taxi.NormalizeName(name)
    if type(name) ~= "string" then
        return nil
    end
    local s = Taxi.StripFlightZoneSuffix(name)
    if type(s) ~= "string" then
        return nil
    end
    s = s:gsub("^%s+", ""):gsub("%s+$", "")
    if s == "" then
        return nil
    end
    return string.lower(s)
end

-- Unique pack flight name/nameCN lookup. Only kind=flight nodes, and only
-- when a label maps to a single (name, nameCN) pair. Alliance/Horde copies
-- that share the same names still count as unique. Ambiguous labels are
-- ignored so distinct points are not collapsed. No external name database.
local function PackPairKey(name, nameCN)
    return tostring(name or "") .. "\0" .. tostring(nameCN or "")
end

local function RebuildPackFlightIndex()
    packFlightIndex = {}
    local data = addon.Transport or addon.TransportData
    if not data or type(data.nodes) ~= "table" then
        return packFlightIndex
    end
    local groups = {}
    local i
    for i = 1, #data.nodes do
        local n = data.nodes[i]
        if type(n) == "table" and n.kind == "flight" then
            local pair = { name = n.name, nameCN = n.nameCN }
            local pairKey = PackPairKey(n.name, n.nameCN)
            local labels = { n.name, n.nameCN }
            local li
            for li = 1, #labels do
                local key = Taxi.NormalizeName(labels[li])
                if key then
                    local g = groups[key]
                    if not g then
                        groups[key] = { pair = pair, pairKey = pairKey }
                    elseif g.pairKey ~= pairKey then
                        g.ambiguous = true
                    end
                end
            end
        end
    end
    local key, g
    for key, g in pairs(groups) do
        if not g.ambiguous then
            packFlightIndex[key] = g.pair
        end
    end
    return packFlightIndex
end

function Taxi.ResetPackFlightIndex()
    packFlightIndex = nil
end

function Taxi.LookupPackFlightNames(name)
    if packFlightIndex == nil then
        RebuildPackFlightIndex()
    end
    local key = Taxi.NormalizeName(name)
    if not key then
        return nil
    end
    return packFlightIndex[key]
end

function Taxi.AttachPackNames(n)
    if type(n) ~= "table" then
        return n
    end
    local pack = Taxi.LookupPackFlightNames(n.name) or Taxi.LookupPackFlightNames(n.nameCN)
    if pack then
        if pack.name then
            n.name = pack.name
        end
        if pack.nameCN then
            n.nameCN = pack.nameCN
        end
    end
    return n
end

local function RecordKeys(n)
    local keys, seen = {}, {}
    local function add(key)
        if key ~= nil and not seen[key] then
            seen[key] = true
            keys[#keys + 1] = key
        end
    end
    if not n then
        return keys
    end
    if n.nodeID ~= nil then
        add(n.nodeID)
    end
    local norm = Taxi.NormalizeName(n.name)
    if norm then
        add("n:" .. norm)
    end
    norm = Taxi.NormalizeName(n.nameCN)
    if norm then
        add("n:" .. norm)
    end
    return keys
end

-- Official discovery flag only. nil means unknown, and unknown must be
-- treated as unopened -- never coerce nil to false.
-- Forever has not live-verified TaxiNodeInfo: GetTaxiNodesForMap may omit
-- isUndiscovered, and GetAllTaxiNodes usually exposes `state` instead.
-- Only Enum.FlightPathState Current/Reachable (or the string forms) are
-- accepted as confirmed discovered; bare numeric values are not assumed.
-- Unreachable is not treated as undiscovered and must not wipe persistence.
function Taxi.ExplicitUndiscovered(n)
    if type(n) ~= "table" then
        return nil
    end
    if n.isUndiscovered == true then
        return true
    end
    if n.isUndiscovered == false then
        return false
    end
    local state = n.state
    if Enum and Enum.FlightPathState then
        if state == Enum.FlightPathState.Current or state == Enum.FlightPathState.Reachable then
            return false
        end
    end
    if type(state) == "string" then
        local s = string.lower(state)
        if s == "current" or s == "reachable" then
            return false
        end
    end
    return nil
end

local function NormalizeApiNode(n, queryMapID, fromTaxiMap)
    local nodeID = NodeField(n, "nodeID", "NodeID", "taxiNodeID")
    local name = NodeField(n, "name", "Name")
    local state = NodeField(n, "state", "State")
    local faction = NodeField(n, "faction", "Faction", "factionGroup")
    local mapID = NodeField(n, "uiMapID", "mapID", "mapId", "uiMapId")
    -- GetTaxiNodesForMap is per-map, so the queried map is the node's map.
    -- GetAllTaxiNodes returns the whole open taxi network; do not stamp the
    -- current zone onto every node (that would pollute mapIdByZoneName).
    if not Readable(mapID) then
        if fromTaxiMap then
            mapID = nil
        else
            mapID = queryMapID
        end
    end
    local x, y = VectorXY(n.position)
    if x == nil then
        x, y = n.x, n.y
        if not Readable(x) or not Readable(y) then
            x, y = nil, nil
        end
    end
    -- GetAllTaxiNodes may report a continent taxi-map frame (observed
    -- as 2548 / 2652, not live-verified) and x/y outside 0-1. Those
    -- values are not zone-map coordinates and must not be used to line
    -- or select points, or to bind zone names.
    local hasCoords = x ~= nil or y ~= nil
    if Taxi.IsUnreliableTaxiFrameMapId(mapID) or (hasCoords and not Taxi.IsZoneMapCoordinate(x, y)) then
        mapID, x, y = nil, nil, nil
    end
    return {
        nodeID = nodeID,
        name = name,
        uiMapID = mapID,
        x = x,
        y = y,
        state = state,
        slotIndex = NodeField(n, "slotIndex", "SlotIndex"),
        faction = faction,
        factionName = FactionLabel(faction),
        atlasName = n.atlasName,
        isUndiscovered = Taxi.ExplicitUndiscovered({
            isUndiscovered = n.isUndiscovered,
            state = state,
        }),
    }
end

function Taxi.GetNodesForMap(uiMapID)
    local nodes = {}
    if not C_TaxiMap or not C_TaxiMap.GetTaxiNodesForMap or not Readable(uiMapID) then
        return nodes
    end
    local raw = C_TaxiMap.GetTaxiNodesForMap(uiMapID)
    if type(raw) ~= "table" then
        return nodes
    end
    local i
    for i = 1, #raw do
        local n = raw[i]
        nodes[#nodes + 1] = NormalizeApiNode(n, uiMapID, false)
    end
    return nodes
end

local function CallGetAllTaxiNodes(uiMapID)
    if not C_TaxiMap or not C_TaxiMap.GetAllTaxiNodes then
        return nil
    end
    local function try(arg, hasArg)
        local ok, value
        if hasArg then
            ok, value = pcall(C_TaxiMap.GetAllTaxiNodes, arg)
        else
            ok, value = pcall(C_TaxiMap.GetAllTaxiNodes)
        end
        if ok and type(value) == "table" then
            return value
        end
        return nil
    end
    local raw
    if Readable(uiMapID) then
        raw = try(uiMapID, true)
    end
    if type(raw) ~= "table" or #raw == 0 then
        raw = try(nil, false)
    end
    return raw
end

function Taxi.GetNodesAtFlightMaster(uiMapID)
    local nodes = {}
    if not atFlightMaster or not C_TaxiMap or not C_TaxiMap.GetAllTaxiNodes then
        return nodes
    end
    local raw = CallGetAllTaxiNodes(uiMapID)
    if type(raw) ~= "table" then
        return nodes
    end
    local i
    for i = 1, #raw do
        local n = raw[i]
        nodes[#nodes + 1] = NormalizeApiNode(n, uiMapID, true)
    end
    return nodes
end

local function AddMap(list, seen, mapID)
    if not Readable(mapID) or seen[mapID] then
        return
    end
    seen[mapID] = true
    list[#list + 1] = mapID
end

-- Collect the current map, requested extras, continent parents, and children
-- so planning is not limited to whichever zone the player is standing in.
function Taxi.CollectRelatedMaps(uiMapID, extraMapIDs)
    local list, seen = {}, {}
    AddMap(list, seen, uiMapID)
    if type(extraMapIDs) == "table" then
        local i, v
        for i, v in ipairs(extraMapIDs) do
            AddMap(list, seen, v)
        end
        for i, v in pairs(extraMapIDs) do
            if type(i) == "number" and type(v) == "number" then
                -- already covered by ipairs when it is an array
            elseif type(i) == "number" and type(v) ~= "number" then
                -- skip
            elseif type(v) == "number" then
                AddMap(list, seen, v)
            elseif type(i) == "number" then
                AddMap(list, seen, i)
            end
        end
    end
    if not C_Map or not C_Map.GetMapInfo then
        return list
    end
    local roots = {}
    local i
    for i = 1, #list do
        roots[#roots + 1] = list[i]
    end
    for i = 1, #roots do
        local pid = roots[i]
        local guard = 0
        while pid and guard < 8 do
            guard = guard + 1
            local info = LearnMapInfo(pid)
            if not info then
                break
            end
            AddMap(list, seen, pid)
            pid = info.parentMapID
        end
    end
    if C_Map.GetMapChildrenInfo then
        local mapsNow = {}
        for i = 1, #list do
            mapsNow[i] = list[i]
        end
        for i = 1, #mapsNow do
            local ok, children = pcall(C_Map.GetMapChildrenInfo, mapsNow[i], nil, true)
            if not ok or type(children) ~= "table" then
                ok, children = pcall(C_Map.GetMapChildrenInfo, mapsNow[i])
                if not ok then
                    children = nil
                end
            end
            if type(children) == "table" then
                local j
                for j = 1, #children do
                    local child = children[j]
                    local cid = child and (child.mapID or child.mapId)
                    if cid then
                        AddMap(list, seen, cid)
                        RememberMapName(cid, child.name)
                    end
                end
            end
        end
    end
    return list
end

local function ClearPersistedRecord(db, rec)
    if type(rec) ~= "table" then
        return
    end
    local key, v
    local toClear = {}
    for key, v in pairs(db.discoveredTaxi) do
        if v == rec then
            toClear[#toClear + 1] = key
        end
    end
    local i
    for i = 1, #toClear do
        db.discoveredTaxi[toClear[i]] = nil
    end
end

-- Write or refresh confirmed records. Only TAXIMAP_OPENED should call this
-- with fromTaxiMap=true. Unknown nodes are never written as opened.
function Taxi.RememberDiscovered(nodes, opts)
    opts = opts or {}
    if type(nodes) ~= "table" or not opts.fromTaxiMap then
        return
    end
    local db = EnsureDB()
    local i
    for i = 1, #nodes do
        local n = nodes[i]
        if n then
            local rawName = n.name
            Taxi.AttachPackNames(n)
            -- Keep a key for the original client label (zh or en) as well.
            local keySource = {
                nodeID = n.nodeID,
                name = n.name,
                nameCN = n.nameCN or rawName,
            }
            if rawName and Taxi.NormalizeName(rawName) then
                if not keySource.name then
                    keySource.name = rawName
                end
            end
            local keys = RecordKeys(keySource)
            if rawName then
                local extra = RecordKeys({ name = rawName })
                local ei
                for ei = 1, #extra do
                    keys[#keys + 1] = extra[ei]
                end
            end
            if n.isUndiscovered == false and #keys > 0 then
                local existing
                local k
                for k = 1, #keys do
                    if type(db.discoveredTaxi[keys[k]]) == "table" then
                        existing = db.discoveredTaxi[keys[k]]
                        break
                    end
                end
                local rec = existing or {}
                rec.nodeID = n.nodeID or rec.nodeID
                rec.name = n.name or rec.name
                rec.nameCN = n.nameCN or rec.nameCN
                if Readable(n.uiMapID) then
                    rec.uiMapID = n.uiMapID
                end
                if n.x ~= nil then
                    rec.x = n.x
                    rec.y = n.y
                end
                rec.faction = n.faction or rec.faction
                rec.factionName = n.factionName or rec.factionName
                Taxi.ApplyZoneMapFields(rec)
                for k = 1, #keys do
                    db.discoveredTaxi[keys[k]] = rec
                end
                -- Do not write flight names (short or "place, zone") into
                -- mapIdByZoneName. Zone names come only from C_Map.GetMapInfo.
            elseif n.isUndiscovered == true then
                local k
                for k = 1, #keys do
                    ClearPersistedRecord(db, db.discoveredTaxi[keys[k]])
                    db.discoveredTaxi[keys[k]] = nil
                end
            end
        end
    end
end

function Taxi.PersistedDiscoveredNodes()
    local db = EnsureDB()
    local out, seen = {}, {}
    local id, n
    for id, n in pairs(db.discoveredTaxi) do
        if type(n) == "table" and not seen[n] then
            seen[n] = true
            local rec = {
                nodeID = n.nodeID or (type(id) == "number" and id or nil),
                name = n.name,
                nameCN = n.nameCN,
                uiMapID = n.uiMapID,
                x = n.x,
                y = n.y,
                faction = n.faction,
                factionName = n.factionName,
                isUndiscovered = false,
                fromPersistence = true,
            }
            Taxi.ApplyZoneMapFields(rec)
            Taxi.AttachPackNames(rec)
            out[#out + 1] = rec
        end
    end
    return out
end

function Taxi.CountPersisted()
    return #Taxi.PersistedDiscoveredNodes()
end

function Taxi.DiscoveredNodeIDs(nodes)
    local ids, seen = {}, {}
    local function add(id)
        -- Contract / planner treat these as C_TaxiMap numeric ids.
        -- Name-keyed persist entries are not added here; names travel on
        -- the snapshot (isUndiscovered=false plus name/nameCN).
        if type(id) == "number" and not seen[id] then
            seen[id] = true
            ids[#ids + 1] = id
        end
    end
    local db = EnsureDB()
    local id, rec
    for id, rec in pairs(db.discoveredTaxi) do
        if type(rec) == "table" and rec.nodeID ~= nil then
            add(rec.nodeID)
        else
            add(id)
        end
    end
    if type(nodes) == "table" then
        local i
        for i = 1, #nodes do
            local n = nodes[i]
            if n and n.nodeID and n.isUndiscovered == false then
                add(n.nodeID)
            end
        end
    end
    return ids
end

local function IndexNode(byId, byName, n)
    if not n then
        return
    end
    if n.nodeID ~= nil then
        byId[n.nodeID] = n
    end
    local names = { n.name, n.nameCN }
    local i
    for i = 1, #names do
        local key = Taxi.NormalizeName(names[i])
        if key then
            byName[key] = n
        end
    end
end

local function FindMerged(byId, byName, n)
    if not n then
        return nil
    end
    if n.nodeID ~= nil and byId[n.nodeID] then
        return byId[n.nodeID]
    end
    local names = { n.name, n.nameCN }
    local i
    for i = 1, #names do
        local key = Taxi.NormalizeName(names[i])
        if key and byName[key] then
            return byName[key]
        end
    end
    return nil
end

local function MergeNodes(base, incoming, liveWins)
    local byId, byName, out = {}, {}, {}
    local function put(n, overwrite)
        if not n then
            return
        end
        local existing = FindMerged(byId, byName, n)
        if existing and not overwrite then
            return
        end
        if not existing then
            out[#out + 1] = n
            IndexNode(byId, byName, n)
            return
        end
        if not overwrite then
            return
        end
        -- A flagless / unknown live observation must not wipe a confirmed
        -- persisted record. Explicit isUndiscovered=true may still win.
        local keepConfirmed = existing.isUndiscovered == false and n.isUndiscovered == nil
        local k, v
        for k, v in pairs(n) do
            if keepConfirmed and k == "isUndiscovered" then
                -- leave existing false
            elseif keepConfirmed and (k == "fromPersistence") then
                -- keep
            elseif v ~= nil then
                existing[k] = v
            end
        end
        if keepConfirmed then
            existing.isUndiscovered = false
            existing.fromPersistence = true
        end
        IndexNode(byId, byName, existing)
    end
    local i
    for i = 1, #base do
        put(base[i], false)
    end
    for i = 1, #incoming do
        put(incoming[i], liveWins)
    end
    return out
end

function Taxi.Snapshot(uiMapID, extraMapIDs)
    local mapID = uiMapID
    if not mapID then
        local pos = addon.Util and addon.Util.GetPlayerMapPosition and addon.Util.GetPlayerMapPosition()
        mapID = pos and pos.uiMapID or nil
    end
    LearnMapInfo(mapID)
    local maps = Taxi.CollectRelatedMaps(mapID, extraMapIDs)
    local live = {}
    local i
    for i = 1, #maps do
        local chunk = Taxi.GetNodesForMap(maps[i])
        local j
        for j = 1, #chunk do
            -- GetTaxiNodesForMap is not a confirmation path. Forever may omit
            -- isUndiscovered; even an explicit flag is only recorded when the
            -- taxi map is open (GetAllTaxiNodes Current/Reachable).
            chunk[j].isUndiscovered = nil
            Taxi.AttachPackNames(chunk[j])
            live[#live + 1] = chunk[j]
        end
    end
    -- At a flight master, GetAllTaxiNodes may include nodes from other maps
    -- of the same taxi system. Only Current / Reachable (or explicit
    -- isUndiscovered=false) count as opened. Missing state stays unknown.
    if atFlightMaster then
        local reachable = Taxi.GetNodesAtFlightMaster(mapID)
        local r
        for r = 1, #reachable do
            Taxi.AttachPackNames(reachable[r])
            live[#live + 1] = reachable[r]
        end
    end
    local persisted = Taxi.PersistedDiscoveredNodes()
    -- Live observations may update coordinates, but a flagless snapshot
    -- must not overwrite a persisted confirmed discovery.
    local nodes = MergeNodes(persisted, live, true)
    return {
        mapID = mapID,
        mapsQueried = maps,
        nodes = nodes,
        atFlightMaster = atFlightMaster,
        reachable = Taxi.GetNodesAtFlightMaster(mapID),
    }
end

function Taxi.RefreshDiscovery(uiMapID, extraMapIDs)
    return Taxi.Snapshot(uiMapID, extraMapIDs)
end

-- Record Current/Reachable nodes from the open taxi map into WayorderDB.
-- Called once per TAXIMAP_OPENED, then again each later time the map opens.
function Taxi.PersistOpenedFromTaxiMap(uiMapID)
    if not atFlightMaster then
        return 0
    end
    if not uiMapID then
        local pos = addon.Util and addon.Util.GetPlayerMapPosition and addon.Util.GetPlayerMapPosition()
        uiMapID = pos and pos.uiMapID or nil
    end
    local nodes = Taxi.GetNodesAtFlightMaster(uiMapID)
    Taxi.RememberDiscovered(nodes, { fromTaxiMap = true })
    return #nodes
end

function Taxi.OnTaximapOpened(system)
    atFlightMaster = true
    lastOpenedSystem = system
    Taxi.PersistOpenedFromTaxiMap()
    Taxi.RefreshDiscovery()
    if addon.Util and addon.Util.Notify then
        addon.Util.Notify("DISPLAY_UPDATED")
    end
end

function Taxi.OnTaximapClosed()
    atFlightMaster = false
    lastOpenedSystem = nil
    if addon.Util and addon.Util.Notify then
        addon.Util.Notify("DISPLAY_UPDATED")
    end
end
