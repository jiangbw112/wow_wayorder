-- Wayorder: read-only flight master / taxi node snapshot for the route adapter.
-- Never starts a flight. This file must stay free of travel-execution APIs.
-- Discovered nodes are persisted in WayorderDB so changing zones does not
-- turn a confirmed flight point back into "unknown".
local addonName, addon = ...
local Taxi = {}
addon.Taxi = Taxi

local atFlightMaster = false
local lastOpenedSystem = nil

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

local function RememberMapName(mapID, name)
    if not Readable(mapID) or type(name) ~= "string" or name == "" then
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

-- Official discovery flag only. nil means unknown, and unknown must be
-- treated as unopened -- never coerce nil to false.
-- Forever has not live-verified TaxiNodeInfo: GetTaxiNodesForMap may omit
-- isUndiscovered, and GetAllTaxiNodes usually exposes `state` instead.
-- Only Enum.FlightPathState Current/Reachable (or the string forms) are
-- accepted as confirmed discovered; bare numeric values are not assumed.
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
        local x, y = VectorXY(n.position)
        table.insert(nodes, {
            nodeID = n.nodeID,
            name = n.name,
            uiMapID = uiMapID,
            x = x,
            y = y,
            faction = n.faction,
            factionName = FactionLabel(n.faction),
            isUndiscovered = Taxi.ExplicitUndiscovered(n),
            atlasName = n.atlasName,
        })
    end
    return nodes
end

function Taxi.GetNodesAtFlightMaster(uiMapID)
    local nodes = {}
    if not atFlightMaster or not C_TaxiMap or not C_TaxiMap.GetAllTaxiNodes or not Readable(uiMapID) then
        return nodes
    end
    local raw = C_TaxiMap.GetAllTaxiNodes(uiMapID)
    if type(raw) ~= "table" then
        return nodes
    end
    local i
    for i = 1, #raw do
        local n = raw[i]
        local x, y = VectorXY(n.position)
        table.insert(nodes, {
            nodeID = n.nodeID,
            name = n.name,
            uiMapID = uiMapID,
            x = x,
            y = y,
            state = n.state,
            slotIndex = n.slotIndex,
            faction = n.faction,
            factionName = FactionLabel(n.faction),
            isUndiscovered = Taxi.ExplicitUndiscovered(n),
        })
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

function Taxi.RememberDiscovered(nodes)
    if type(nodes) ~= "table" then
        return
    end
    local db = EnsureDB()
    local i
    for i = 1, #nodes do
        local n = nodes[i]
        if n and n.nodeID and n.isUndiscovered == false then
            db.discoveredTaxi[n.nodeID] = {
                nodeID = n.nodeID,
                name = n.name,
                uiMapID = n.uiMapID,
                x = n.x,
                y = n.y,
                faction = n.faction,
                factionName = n.factionName,
            }
            RememberMapName(n.uiMapID, n.name)
        elseif n and n.nodeID and n.isUndiscovered == true then
            -- A live observation that the node is still undiscovered wins
            -- over a stale saved record.
            db.discoveredTaxi[n.nodeID] = nil
        end
    end
end

function Taxi.PersistedDiscoveredNodes()
    local db = EnsureDB()
    local out = {}
    local id, n
    for id, n in pairs(db.discoveredTaxi) do
        if type(n) == "table" then
            out[#out + 1] = {
                nodeID = n.nodeID or id,
                name = n.name,
                uiMapID = n.uiMapID,
                x = n.x,
                y = n.y,
                faction = n.faction,
                factionName = n.factionName,
                isUndiscovered = false,
                fromPersistence = true,
            }
        end
    end
    return out
end

function Taxi.DiscoveredNodeIDs(nodes)
    local ids, seen = {}, {}
    local function add(id)
        if id ~= nil and not seen[id] then
            seen[id] = true
            ids[#ids + 1] = id
        end
    end
    local db = EnsureDB()
    local id
    for id, _ in pairs(db.discoveredTaxi) do
        add(id)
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

local function MergeNodes(base, incoming, liveWins)
    local byId, out = {}, {}
    local function put(n, overwrite)
        if not n then
            return
        end
        local key = n.nodeID
        if key == nil then
            key = (n.name or "") .. "@" .. tostring(n.uiMapID)
        end
        if byId[key] and not overwrite then
            return
        end
        if not byId[key] then
            out[#out + 1] = n
            byId[key] = n
        elseif overwrite then
            local slot = byId[key]
            local k, v
            for k, v in pairs(n) do
                slot[k] = v
            end
        end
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
            live[#live + 1] = chunk[j]
        end
    end
    -- At a flight master, GetAllTaxiNodes may include nodes from other maps
    -- of the same taxi system. Merge names, but only treat a node as
    -- discovered when isUndiscovered is explicitly false (or Current /
    -- Reachable state). If the flag is absent, leave it nil: unknown is
    -- unopened, and must not wipe a persisted confirmed discovery.
    if atFlightMaster then
        local reachable = Taxi.GetNodesAtFlightMaster(mapID)
        for i = 1, #reachable do
            live[#live + 1] = reachable[i]
        end
    end
    local persisted = Taxi.PersistedDiscoveredNodes()
    -- Live observations overwrite persistence for the same nodeID, so a
    -- current isUndiscovered=true is trusted over a stale saved record.
    local nodes = MergeNodes(persisted, live, true)
    Taxi.RememberDiscovered(nodes)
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

function Taxi.OnTaximapOpened(system)
    atFlightMaster = true
    lastOpenedSystem = system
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
