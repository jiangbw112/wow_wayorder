-- Offline tests for taxi-map discovery persistence and zh/en name matching.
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
    [1427] = { name = "Searing Gorge", parentMapID = 1415, mapID = 1427 },
}

local children = {
    [1415] = {
        { mapID = 1453, name = "Stormwind City" },
        { mapID = 1431, name = "Duskwood" },
        { mapID = 1427, name = "Searing Gorge" },
    },
    [1453] = {},
    [1431] = {},
    [1427] = {},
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
-- Pack names for conservative zh/en matching (same pairs as TransportData).
loadAddon("RouteData/TransportData.lua")
addon.Taxi.ResetPackFlightIndex()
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

local function nodeById(nodes, id)
    local i
    for i = 1, #nodes do
        if nodes[i].nodeID == id then
            return nodes[i]
        end
    end
    return nil
end

local function nodeByName(nodes, name)
    local key = addon.Taxi.NormalizeName(name)
    local i
    for i = 1, #nodes do
        local n = nodes[i]
        if addon.Taxi.NormalizeName(n.name) == key or addon.Taxi.NormalizeName(n.nameCN) == key then
            return n
        end
    end
    return nil
end

local function hasId(list, id)
    local i
    for i = 1, #list do
        if list[i] == id then
            return true
        end
    end
    return false
end

-- Snapshot from Stormwind should also query related maps (parent + children)
-- and therefore include Darkshire. GetTaxiNodesForMap flags are not a
-- confirmation path, so this must not persist opened status.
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
check("current map node present", ids[2] ~= nil)
check("cross-map node present", ids[15] and ids[15].name == "Darkshire")
check("map query does not persist opened nodes", not WayorderDB.discoveredTaxi or (WayorderDB.discoveredTaxi[2] == nil and WayorderDB.discoveredTaxi[15] == nil))
check("map-query isUndiscovered stripped in snapshot", ids[2] and ids[2].isUndiscovered == nil, ids[2] and tostring(ids[2].isUndiscovered))
local discovered = addon.Taxi.DiscoveredNodeIDs(snap.nodes)
check("DiscoveredNodeIDs empty before taximap", #discovered == 0, table.concat(discovered, ","))

-- CollectRelatedMaps includes extras even without C_Map children
local only = addon.Taxi.CollectRelatedMaps(1453, { 1431 })
local seen1453, seen1431 = false, false
for i = 1, #only do
    if only[i] == 1453 then seen1453 = true end
    if only[i] == 1431 then seen1431 = true end
end
check("extra map ids collected", seen1453 and seen1431)

-- Unknown discovery must not be treated as opened, including a flagless map query.
taxiByMap[1453] = {
    { nodeID = 99, name = "Mystery Node", position = { x = 0.5, y = 0.5 }, faction = 2 },
}
taxiByMap[1431] = {}
local snapUnknown = addon.Taxi.Snapshot(1453)
local mystery = nodeById(snapUnknown.nodes, 99)
check("unknown isUndiscovered stays nil", mystery and mystery.isUndiscovered == nil, mystery and tostring(mystery.isUndiscovered))
check("unknown node is not persisted as discovered", WayorderDB.discoveredTaxi[99] == nil)
check("unknown node excluded from discoveredTaxiNodes", not hasId(addon.Taxi.DiscoveredNodeIDs(snapUnknown.nodes), 99))

-- Opening the taxi map records Current/Reachable into WayorderDB once.
_G.Enum = { FlightPathState = { Current = 0, Reachable = 1, Unreachable = 2 } }
taxiByMap[1453] = {}
taxiByMap[1431] = {}
_G.C_TaxiMap.GetAllTaxiNodes = function(id)
    return {
        { nodeID = 15, name = "Darkshire", position = { x = 0.774, y = 0.444 }, state = Enum.FlightPathState.Unreachable },
        { nodeID = 2, name = "Stormwind", position = { x = 0.716, y = 0.722 }, state = Enum.FlightPathState.Reachable },
        { nodeID = 40, name = "Bare State", position = { x = 0.1, y = 0.1 } },
    }
end
addon.Taxi.OnTaximapOpened()
check("taximap reachable persisted", WayorderDB.discoveredTaxi[2] ~= nil)
check("taximap unreachable is not persisted", WayorderDB.discoveredTaxi[15] == nil)
check("taximap unknown is not persisted", WayorderDB.discoveredTaxi[40] == nil)
local snapOpen = addon.Taxi.Snapshot(1453)
local byId = {}
for i = 1, #snapOpen.nodes do
    if snapOpen.nodes[i].nodeID then
        byId[snapOpen.nodes[i].nodeID] = snapOpen.nodes[i]
    end
end
check("taximap reachable state is discovered", byId[2] and byId[2].isUndiscovered == false)
check("taximap unreachable stays unknown", byId[15] == nil or byId[15].isUndiscovered == nil)
check("taximap missing state stays unknown", byId[40] and byId[40].isUndiscovered == nil)
check("taximap reachable in DiscoveredNodeIDs", hasId(addon.Taxi.DiscoveredNodeIDs(snapOpen.nodes), 2))
check("taximap unknown excluded from DiscoveredNodeIDs", not hasId(addon.Taxi.DiscoveredNodeIDs(snapOpen.nodes), 40))
addon.Taxi.OnTaximapClosed()

-- A later flagless / empty map query must not wipe confirmed records, and
-- planning snapshots must still surface them as opened.
taxiByMap[1453] = {
    { nodeID = 2, name = "Stormwind", position = { x = 0.716, y = 0.722 }, faction = 2 },
}
taxiByMap[1431] = {}
local snapFlagless = addon.Taxi.Snapshot(1453)
local storm = nodeById(snapFlagless.nodes, 2)
check("flagless snapshot does not wipe persist", WayorderDB.discoveredTaxi[2] ~= nil)
check("flagless snapshot keeps confirmed opened", storm and storm.isUndiscovered == false, storm and tostring(storm.isUndiscovered))
check("flagless snapshot still lists discovered id", hasId(addon.Taxi.DiscoveredNodeIDs(snapFlagless.nodes), 2))

-- Empty live query also keeps persistence.
taxiByMap[1453] = {}
taxiByMap[1431] = {}
local snapEmpty = addon.Taxi.Snapshot(1453)
storm = nodeById(snapEmpty.nodes, 2)
check("persistence survives empty live query", storm and storm.isUndiscovered == false)

-- Re-opening the taxi map refreshes the local record (adds newly reachable).
_G.C_TaxiMap.GetAllTaxiNodes = function(id)
    return {
        { nodeID = 2, name = "Stormwind", position = { x = 0.716, y = 0.722 }, state = Enum.FlightPathState.Current },
        { nodeID = 15, name = "Darkshire", position = { x = 0.774, y = 0.444 }, state = Enum.FlightPathState.Reachable },
    }
end
addon.Taxi.OnTaximapOpened()
check("later taximap open updates persist with new reachable", WayorderDB.discoveredTaxi[2] ~= nil and WayorderDB.discoveredTaxi[15] ~= nil)
addon.Taxi.OnTaximapClosed()

-- zh/en: a Chinese taxi-map name must match the pack English name, and
-- persist even when the Forever node has no numeric nodeID.
_G.C_TaxiMap.GetAllTaxiNodes = function(id)
    return {
        { name = "瑟银哨塔", position = { x = 0.378, y = 0.306 }, state = "Reachable" },
        { Name = "藏宝海湾", position = { x = 0.274, y = 0.770 }, state = Enum.FlightPathState.Reachable },
    }
end
addon.Taxi.OnTaximapOpened()
local packThorium = addon.Taxi.LookupPackFlightNames("瑟银哨塔")
check("pack lookup zh to Thorium Point", packThorium and packThorium.name == "Thorium Point" and packThorium.nameCN == "瑟银哨塔", packThorium and tostring(packThorium.name))
check("pack lookup en to same pair", (addon.Taxi.LookupPackFlightNames("Thorium Point") or {}).nameCN == "瑟银哨塔")
local snapCN = addon.Taxi.Snapshot(1427)
local thorium = nodeByName(snapCN.nodes, "Thorium Point") or nodeByName(snapCN.nodes, "瑟银哨塔")
local booty = nodeByName(snapCN.nodes, "Booty Bay") or nodeByName(snapCN.nodes, "藏宝海湾")
check("zh taximap name persisted without nodeID", thorium ~= nil and addon.Taxi.CountPersisted() >= 2, tostring(addon.Taxi.CountPersisted()))
check("zh name attached to pack en+cn", thorium and thorium.name == "Thorium Point" and thorium.nameCN == "瑟银哨塔" and thorium.isUndiscovered == false, thorium and tostring(thorium.name) .. "/" .. tostring(thorium.nameCN) .. "/" .. tostring(thorium.isUndiscovered))
check("second zh name also attached", booty and booty.name == "Booty Bay" and booty.nameCN == "藏宝海湾" and booty.isUndiscovered == false, booty and tostring(booty.name))
addon.Taxi.OnTaximapClosed()

-- After closing the map, a flagless snapshot still returns both languages.
local snapAfter = addon.Taxi.Snapshot(1427)
thorium = nodeByName(snapAfter.nodes, "Thorium Point")
check("persisted zh/en used at plan-time snapshot", thorium and thorium.isUndiscovered == false and thorium.nameCN == "瑟银哨塔")

-- GetAllTaxiNodes also works with alternate field casings and no map id.
-- (dumpids already tries with and without a map id).
function addon.Util.GetPlayerMapPosition()
    return { uiMapID = 1453, x = 0.5, y = 0.5 }
end
local calledWithout, calledWith = false, false
_G.C_TaxiMap.GetAllTaxiNodes = function(id)
    if id == nil then
        calledWithout = true
        return {
            { NodeID = 77, Name = "Ironforge", position = { x = 0.556, y = 0.478 }, State = "Current" },
        }
    end
    calledWith = true
    return {}
end
addon.Taxi.OnTaximapOpened()
check("GetAllTaxiNodes falls back when map-id result is empty", calledWith and calledWithout, tostring(calledWith) .. "," .. tostring(calledWithout))
check("NodeID/Name/State casings persisted", WayorderDB.discoveredTaxi[77] ~= nil)
local snapIF = addon.Taxi.Snapshot(1453)
local ironforge = nodeById(snapIF.nodes, 77) or nodeByName(snapIF.nodes, "Ironforge")
check("Ironforge casings discovered", ironforge and ironforge.isUndiscovered == false and ironforge.name == "Ironforge")
addon.Taxi.OnTaximapClosed()

-- Without Enum.FlightPathState, a bare numeric state is not assumed discovered.
_G.Enum = nil
_G.C_TaxiMap.GetAllTaxiNodes = function(id)
    return {
        { nodeID = 88, name = "Numeric Only", position = { x = 0.2, y = 0.2 }, state = 1 },
    }
end
addon.Taxi.OnTaximapOpened()
local snapBare = addon.Taxi.Snapshot(1453)
local bare = nodeById(snapBare.nodes, 88)
check("bare numeric state is unknown without Enum", bare and bare.isUndiscovered == nil, bare and tostring(bare.isUndiscovered))
check("bare numeric state not persisted", WayorderDB.discoveredTaxi[88] == nil)
addon.Taxi.OnTaximapClosed()

-- RememberDiscovered without fromTaxiMap must not write.
addon.Taxi.RememberDiscovered({
    { nodeID = 123, name = "Should Not Persist", isUndiscovered = false },
})
check("RememberDiscovered ignored off taximap", WayorderDB.discoveredTaxi[123] == nil)

-- Source stays free of travel-execution APIs.
local taxiSrc
local fh = io.open("Taxi/Taxi.lua", "r") or io.open("../Taxi/Taxi.lua", "r")
taxiSrc = fh:read("*a")
fh:close()
check("Taxi never calls TakeTaxiNode", not taxiSrc:find("TakeTaxiNode", 1, true))
check("Taxi never calls UseItem", not taxiSrc:find("UseItem(", 1, true))
check("Taxi never calls UseAction", not taxiSrc:find("UseAction(", 1, true))
check("Taxi never calls CastSpell", not taxiSrc:find("CastSpell(", 1, true))

print("----")
if failed > 0 then
    print("FAILED " .. failed)
    os.exit(1)
else
    print("ALL PASSED")
end
