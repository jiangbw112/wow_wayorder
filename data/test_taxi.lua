-- Offline tests for cross-map taxi snapshots and discovery persistence.
local addon = {
    Util = {},
    Planner = {},
}
function addon.Util.IsReadable(v)
    return v ~= nil
end
function addon.Util.VectorXY(pos)
    if type(pos) ~= "table" then
        return nil, nil
    end
    if pos.x ~= nil then
        return pos.x, pos.y
    end
    if pos.GetXY then
        return pos:GetXY()
    end
    return pos[1], pos[2]
end
function addon.Util.Notify()
end
addon.Planner.learned = {}
function addon.Planner.LearnMapName(mapId, name)
    addon.Planner.learned[#addon.Planner.learned + 1] = { mapId, name }
end

_G.WayorderDB = {}

local maps = {
    [1453] = { name = "Stormwind City", parentMapID = 1415, mapID = 1453 },
    [1431] = { name = "Duskwood", parentMapID = 1415, mapID = 1431 },
    [1415] = { name = "Eastern Kingdoms", parentMapID = nil, mapID = 1415 },
}

local children = {
    [1415] = {
        { mapID = 1453, name = "Stormwind City" },
        { mapID = 1431, name = "Duskwood" },
    },
    [1453] = {},
    [1431] = {},
}

local taxiByMap = {
    [1453] = {
        { nodeID = 2, name = "Stormwind", position = { x = 0.716, y = 0.722 }, isUndiscovered = false, faction = 2 },
    },
    [1431] = {
        { nodeID = 15, name = "Darkshire", position = { x = 0.774, y = 0.444 }, isUndiscovered = false, faction = 2 },
    },
}

_G.C_Map = {
    GetMapInfo = function(id)
        return maps[id]
    end,
    GetMapChildrenInfo = function(id)
        return children[id]
    end,
}

_G.C_TaxiMap = {
    GetTaxiNodesForMap = function(id)
        return taxiByMap[id] or {}
    end,
}

local function loadAddon(rel)
    local candidates = { rel, "../" .. rel }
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

loadAddon("Taxi/Taxi.lua")
assert(addon.Taxi and addon.Taxi.Snapshot)

local failed = 0
local function check(name, cond, detail)
    if cond then
        print("OK  " .. name)
    else
        failed = failed + 1
        print("FAIL  " .. name .. "  " .. tostring(detail))
    end
end

-- Snapshot from Stormwind should also query related maps (parent + children)
-- and therefore include Darkshire, then persist both discovered IDs.
local snap = addon.Taxi.Snapshot(1453)
local names, ids = {}, {}
local i
for i = 1, #snap.nodes do
    names[snap.nodes[i].name] = snap.nodes[i]
    if snap.nodes[i].nodeID then
        ids[snap.nodes[i].nodeID] = snap.nodes[i]
    end
end
check("related maps queried", snap.mapsQueried and #snap.mapsQueried >= 2, snap.mapsQueried and table.concat(snap.mapsQueried, ","))
check("current map node present", ids[2] and ids[2].isUndiscovered == false)
check("cross-map node present", ids[15] and ids[15].name == "Darkshire")
check("persisted after snapshot", WayorderDB.discoveredTaxi and WayorderDB.discoveredTaxi[2] and WayorderDB.discoveredTaxi[15])

local discovered = addon.Taxi.DiscoveredNodeIDs(snap.nodes)
local have2, have15 = false, false
for i = 1, #discovered do
    if discovered[i] == 2 then have2 = true end
    if discovered[i] == 15 then have15 = true end
end
check("DiscoveredNodeIDs includes both maps", have2 and have15)

-- Changing zone must not drop previously confirmed nodes even if the live
-- query for the new map does not repeat them (simulate empty current map).
taxiByMap[1453] = {}
taxiByMap[1431] = {}
local snap2 = addon.Taxi.Snapshot(1453)
ids = {}
for i = 1, #snap2.nodes do
    if snap2.nodes[i].nodeID then
        ids[snap2.nodes[i].nodeID] = snap2.nodes[i]
    end
end
check("persistence survives empty live query", ids[2] and ids[15] and ids[2].isUndiscovered == false)

-- Live undiscovered should not be treated as opened, and should clear a stale persist.
taxiByMap[1453] = {
    { nodeID = 2, name = "Stormwind", position = { x = 0.716, y = 0.722 }, isUndiscovered = true, faction = 2 },
}
local snap3 = addon.Taxi.Snapshot(1453)
local storm
for i = 1, #snap3.nodes do
    if snap3.nodes[i].nodeID == 2 then
        storm = snap3.nodes[i]
    end
end
check("live undiscovered wins over persist in snapshot", storm and storm.isUndiscovered == true)
check("live undiscovered removed from persist", WayorderDB.discoveredTaxi[2] == nil)

-- CollectRelatedMaps includes extras even without C_Map children
local only = addon.Taxi.CollectRelatedMaps(1453, { 1431 })
local seen1453, seen1431 = false, false
for i = 1, #only do
    if only[i] == 1453 then seen1453 = true end
    if only[i] == 1431 then seen1431 = true end
end
check("extra map ids collected", seen1453 and seen1431)

-- Unknown discovery must not be treated as opened.
taxiByMap[1453] = {
    { nodeID = 99, name = "Mystery Node", position = { x = 0.5, y = 0.5 }, faction = 2 },
}
taxiByMap[1431] = {}
-- Keep previously persisted Darkshire; Stormwind was cleared earlier.
local snapUnknown = addon.Taxi.Snapshot(1453)
local mystery
for i = 1, #snapUnknown.nodes do
    if snapUnknown.nodes[i].nodeID == 99 then
        mystery = snapUnknown.nodes[i]
    end
end
check("unknown isUndiscovered stays nil", mystery and mystery.isUndiscovered == nil, mystery and tostring(mystery.isUndiscovered))
check("unknown node is not persisted as discovered", WayorderDB.discoveredTaxi[99] == nil)
local discoveredUnknown = addon.Taxi.DiscoveredNodeIDs(snapUnknown.nodes)
local has99 = false
for i = 1, #discoveredUnknown do
    if discoveredUnknown[i] == 99 then has99 = true end
end
check("unknown node excluded from discoveredTaxiNodes", not has99)

-- Opening the taxi map must not wipe confirmed discoveries when GetAllTaxiNodes
-- has only `state` / no isUndiscovered (unknown must not be coerced to true).
_G.Enum = { FlightPathState = { Current = 0, Reachable = 1, Unreachable = 2 } }
taxiByMap[1453] = {}
taxiByMap[1431] = {}
-- Restore Darkshire as persisted confirmed (Stormwind was cleared by live undiscovered).
WayorderDB.discoveredTaxi[15] = { nodeID = 15, name = "Darkshire", uiMapID = 1431, x = 0.774, y = 0.444 }
_G.C_TaxiMap.GetAllTaxiNodes = function(id)
    return {
        { nodeID = 15, name = "Darkshire", position = { x = 0.774, y = 0.444 }, state = Enum.FlightPathState.Unreachable },
        { nodeID = 2, name = "Stormwind", position = { x = 0.716, y = 0.722 }, state = Enum.FlightPathState.Reachable },
        { nodeID = 40, name = "Bare State", position = { x = 0.1, y = 0.1 } },
    }
end
addon.Taxi.OnTaximapOpened()
local snapOpen = addon.Taxi.Snapshot(1453)
local byId = {}
for i = 1, #snapOpen.nodes do
    if snapOpen.nodes[i].nodeID then
        byId[snapOpen.nodes[i].nodeID] = snapOpen.nodes[i]
    end
end
check("taximap reachable state is discovered", byId[2] and byId[2].isUndiscovered == false)
check("taximap reachable persisted", WayorderDB.discoveredTaxi[2] ~= nil)
check("taximap unreachable does not wipe persist", WayorderDB.discoveredTaxi[15] ~= nil)
check("taximap unreachable stays discovered via persist", byId[15] and byId[15].isUndiscovered == false)
check("taximap missing state stays unknown", byId[40] and byId[40].isUndiscovered == nil)
check("taximap unknown is not persisted", WayorderDB.discoveredTaxi[40] == nil)
addon.Taxi.OnTaximapClosed()

-- Without Enum.FlightPathState, a bare numeric state is not assumed discovered.
_G.Enum = nil
_G.C_TaxiMap.GetAllTaxiNodes = function(id)
    return {
        { nodeID = 77, name = "Numeric Only", position = { x = 0.2, y = 0.2 }, state = 1 },
    }
end
addon.Taxi.OnTaximapOpened()
local snapBare = addon.Taxi.Snapshot(1453)
local bare
for i = 1, #snapBare.nodes do
    if snapBare.nodes[i].nodeID == 77 then
        bare = snapBare.nodes[i]
    end
end
check("bare numeric state is unknown without Enum", bare and bare.isUndiscovered == nil, bare and tostring(bare.isUndiscovered))
check("bare numeric state not persisted", WayorderDB.discoveredTaxi[77] == nil)
addon.Taxi.OnTaximapClosed()

print("----")
if failed > 0 then
    print("FAILED " .. failed)
    os.exit(1)
else
    print("ALL PASSED")
end
