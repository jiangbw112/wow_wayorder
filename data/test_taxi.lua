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

print("----")
if failed > 0 then
    print("FAILED " .. failed)
    os.exit(1)
else
    print("ALL PASSED")
end
