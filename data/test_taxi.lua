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

-- Compound Forever taxi names match short pack names.
local chillCN = addon.Taxi.LookupPackFlightNames("冰风岗，西瘟疫之地")
check("compound zh matches Chillwind Camp", chillCN and chillCN.name == "Chillwind Camp" and chillCN.nameCN == "冰风岗", chillCN and tostring(chillCN.name))
local chillEN = addon.Taxi.LookupPackFlightNames("Chillwind Camp, Western Plaguelands")
check("compound en , Zone matches Chillwind Camp", chillEN and chillEN.name == "Chillwind Camp" and chillEN.nameCN == "冰风岗", chillEN and tostring(chillEN.name))
local aerieCN = addon.Taxi.LookupPackFlightNames("鹰巢山，辛特兰")
check("compound zh matches Aerie Peak", aerieCN and aerieCN.name == "Aerie Peak" and aerieCN.nameCN == "鹰巢山", aerieCN and tostring(aerieCN.name))
local aerieEN = addon.Taxi.LookupPackFlightNames("Aerie Peak, The Hinterlands")
check("compound en matches Aerie Peak", aerieEN and aerieEN.name == "Aerie Peak")
local lights = addon.Taxi.LookupPackFlightNames("Light's Hope Chapel")
check("apostrophe name Light's Hope Chapel is not stripped", lights and lights.name == "Light's Hope Chapel")
local nijel = addon.Taxi.LookupPackFlightNames("Nijel's Point")
check("apostrophe name Nijel's Point is not stripped", nijel and nijel.name == "Nijel's Point")
local attached = addon.Taxi.AttachPackNames({ name = "冰风岗，西瘟疫之地" })
check("AttachPackNames fills pack names from compound zh", attached.name == "Chillwind Camp" and attached.nameCN == "冰风岗")

-- Compound names whose zone suffix contains UTF-8 bytes that overlap
-- U+FF0C (EF BC 8C). Lua 5.1 [^，] is byte-wise and used to miss these.
check("Strip 瑟银哨塔，灼热峡谷", addon.Taxi.StripFlightZoneSuffix("瑟银哨塔，灼热峡谷") == "瑟银哨塔")
check("Strip 南海镇，希尔斯布莱德", addon.Taxi.StripFlightZoneSuffix("南海镇，希尔斯布莱德") == "南海镇")
check("Strip 塞拉摩，尘泥沼泽", addon.Taxi.StripFlightZoneSuffix("塞拉摩，尘泥沼泽") == "塞拉摩")
check("Strip 冰风岗，西瘟疫之地 still works", addon.Taxi.StripFlightZoneSuffix("冰风岗，西瘟疫之地") == "冰风岗")
check("Strip English , Zone still works", addon.Taxi.StripFlightZoneSuffix("Chillwind Camp, Western Plaguelands") == "Chillwind Camp")
check("Strip 法霍德要塞，河林", addon.Taxi.StripFlightZoneSuffix("法霍德要塞，河林") == "法霍德要塞")
check("apostrophe Light's Hope Chapel is not stripped", addon.Taxi.StripFlightZoneSuffix("Light's Hope Chapel") == "Light's Hope Chapel")
check("apostrophe Nijel's Point is not stripped", addon.Taxi.StripFlightZoneSuffix("Nijel's Point") == "Nijel's Point")

local thoriumCompound = addon.Taxi.LookupPackFlightNames("瑟银哨塔，灼热峡谷")
check("compound zh 瑟银哨塔，灼热峡谷 matches Thorium Point", thoriumCompound and thoriumCompound.name == "Thorium Point" and thoriumCompound.nameCN == "瑟银哨塔", thoriumCompound and tostring(thoriumCompound.name))
local southshoreCompound = addon.Taxi.LookupPackFlightNames("南海镇，希尔斯布莱德")
check("compound zh 南海镇，希尔斯布莱德 matches Southshore", southshoreCompound and southshoreCompound.name == "Southshore" and southshoreCompound.nameCN == "南海镇", southshoreCompound and tostring(southshoreCompound.name))
local theramoreCompound = addon.Taxi.LookupPackFlightNames("塞拉摩，尘泥沼泽")
check("compound zh 塞拉摩，尘泥沼泽 matches Theramore", theramoreCompound and theramoreCompound.name == "Theramore" and theramoreCompound.nameCN == "塞拉摩", theramoreCompound and tostring(theramoreCompound.name))
local farholdeCompound = addon.Taxi.LookupPackFlightNames("法霍德要塞，河林")
check("compound zh 法霍德要塞，河林 matches Farholde Keep", farholdeCompound and farholdeCompound.name == "Farholde Keep" and farholdeCompound.nameCN == "法霍德要塞", farholdeCompound and tostring(farholdeCompound.name) .. "/" .. tostring(farholdeCompound.nameCN))
local farholdeShort = addon.Taxi.LookupPackFlightNames("法霍德要塞")
check("short zh 法霍德要塞 matches Farholde Keep", farholdeShort and farholdeShort.name == "Farholde Keep" and farholdeShort.nameCN == "法霍德要塞", farholdeShort and tostring(farholdeShort.name) .. "/" .. tostring(farholdeShort.nameCN))

local attachedThorium = addon.Taxi.AttachPackNames({ name = "瑟银哨塔，灼热峡谷" })
check("AttachPackNames fills pack names from 瑟银哨塔，灼热峡谷", attachedThorium.name == "Thorium Point" and attachedThorium.nameCN == "瑟银哨塔", tostring(attachedThorium.name) .. "/" .. tostring(attachedThorium.nameCN))
local attachedSouthshore = addon.Taxi.AttachPackNames({ name = "南海镇，希尔斯布莱德" })
check("AttachPackNames fills pack names from 南海镇，希尔斯布莱德", attachedSouthshore.name == "Southshore" and attachedSouthshore.nameCN == "南海镇", tostring(attachedSouthshore.name) .. "/" .. tostring(attachedSouthshore.nameCN))
local attachedTheramore = addon.Taxi.AttachPackNames({ name = "塞拉摩，尘泥沼泽" })
check("AttachPackNames fills pack names from 塞拉摩，尘泥沼泽", attachedTheramore.name == "Theramore" and attachedTheramore.nameCN == "塞拉摩", tostring(attachedTheramore.name) .. "/" .. tostring(attachedTheramore.nameCN))
local attachedFarholde = addon.Taxi.AttachPackNames({ name = "法霍德要塞，河林" })
check("AttachPackNames fills pack names from 法霍德要塞，河林", attachedFarholde.name == "Farholde Keep" and attachedFarholde.nameCN == "法霍德要塞", tostring(attachedFarholde.name) .. "/" .. tostring(attachedFarholde.nameCN))

-- Already-persisted compound names are discovered without reopening the taxi map.
local keepDiscovered = WayorderDB.discoveredTaxi
WayorderDB.discoveredTaxi = {}
WayorderDB.discoveredTaxi["n:冰风岗，西瘟疫之地"] = {
    name = "冰风岗，西瘟疫之地",
    isUndiscovered = false,
}
local snapPersisted = addon.Taxi.Snapshot(1453)
local persistedChill = nodeByName(snapPersisted.nodes, "Chillwind Camp") or nodeByName(snapPersisted.nodes, "冰风岗")
check("persisted compound name is discovered without reopening taximap", persistedChill and persistedChill.isUndiscovered == false and persistedChill.name == "Chillwind Camp" and persistedChill.nameCN == "冰风岗", persistedChill and tostring(persistedChill.name) .. "/" .. tostring(persistedChill.nameCN) .. "/" .. tostring(persistedChill.isUndiscovered))

WayorderDB.discoveredTaxi = {
    ["n:瑟银哨塔，灼热峡谷"] = { name = "瑟银哨塔，灼热峡谷", isUndiscovered = false },
    ["n:南海镇，希尔斯布莱德"] = { name = "南海镇，希尔斯布莱德", isUndiscovered = false },
    ["n:塞拉摩，尘泥沼泽"] = { name = "塞拉摩，尘泥沼泽", isUndiscovered = false },
    ["n:法霍德要塞，河林"] = { name = "法霍德要塞，河林", isUndiscovered = false },
}
local snapPersistedCN = addon.Taxi.Snapshot(1453)
local persistedThorium = nodeByName(snapPersistedCN.nodes, "Thorium Point") or nodeByName(snapPersistedCN.nodes, "瑟银哨塔")
local persistedSouthshore = nodeByName(snapPersistedCN.nodes, "Southshore") or nodeByName(snapPersistedCN.nodes, "南海镇")
local persistedTheramore = nodeByName(snapPersistedCN.nodes, "Theramore") or nodeByName(snapPersistedCN.nodes, "塞拉摩")
local persistedFarholde = nodeByName(snapPersistedCN.nodes, "Farholde Keep") or nodeByName(snapPersistedCN.nodes, "法霍德要塞") or nodeByName(snapPersistedCN.nodes, "法霍德要塞，河林")
check("persisted 瑟银哨塔，灼热峡谷 is discovered as Thorium Point", persistedThorium and persistedThorium.isUndiscovered == false and persistedThorium.name == "Thorium Point" and persistedThorium.nameCN == "瑟银哨塔", persistedThorium and tostring(persistedThorium.name) .. "/" .. tostring(persistedThorium.nameCN) .. "/" .. tostring(persistedThorium.isUndiscovered))
check("persisted 南海镇，希尔斯布莱德 is discovered as Southshore", persistedSouthshore and persistedSouthshore.isUndiscovered == false and persistedSouthshore.name == "Southshore" and persistedSouthshore.nameCN == "南海镇", persistedSouthshore and tostring(persistedSouthshore.name) .. "/" .. tostring(persistedSouthshore.nameCN) .. "/" .. tostring(persistedSouthshore.isUndiscovered))
check("persisted 塞拉摩，尘泥沼泽 is discovered as Theramore", persistedTheramore and persistedTheramore.isUndiscovered == false and persistedTheramore.name == "Theramore" and persistedTheramore.nameCN == "塞拉摩", persistedTheramore and tostring(persistedTheramore.name) .. "/" .. tostring(persistedTheramore.nameCN) .. "/" .. tostring(persistedTheramore.isUndiscovered))
check("persisted 法霍德要塞，河林 is discovered as Farholde Keep", persistedFarholde and persistedFarholde.isUndiscovered == false and persistedFarholde.name == "Farholde Keep" and persistedFarholde.nameCN == "法霍德要塞", persistedFarholde and tostring(persistedFarholde.name) .. "/" .. tostring(persistedFarholde.nameCN) .. "/" .. tostring(persistedFarholde.isUndiscovered))

-- RememberDiscovered must not write flight "place, zone" into mapIdByZoneName,
-- and must not clear correct zone bindings. 2548 is only an unreliable frame
-- in this test, not a Forever fact.
WayorderDB.mapIdByZoneName = {
    ["辛特兰"] = 1425,
    ["西瘟疫之地"] = 1422,
    ["暴风城"] = 1453,
    ["鹰巢山，辛特兰"] = 2548,
}
WayorderDB.discoveredTaxi = {}
_G.Enum = { FlightPathState = { Current = 0, Reachable = 1, Unreachable = 2 } }
_G.C_TaxiMap.GetAllTaxiNodes = function(id)
    return {
        { name = "鹰巢山，辛特兰", uiMapID = 2548, position = { x = -0.12, y = 1.85 }, state = Enum.FlightPathState.Reachable },
        { name = "冰风岗，西瘟疫之地", uiMapID = 2548, position = { x = 2.40, y = 0.10 }, state = Enum.FlightPathState.Reachable },
    }
end
addon.Taxi.OnTaximapOpened()
check("polluted compound key is left in place", WayorderDB.mapIdByZoneName["鹰巢山，辛特兰"] == 2548)
-- The pre-seeded polluted key may remain, but RememberDiscovered must not
-- add short flight names or overwrite correct zone names.
check("Aerie Peak short name not bound to 2548", WayorderDB.mapIdByZoneName["鹰巢山"] ~= 2548 and WayorderDB.mapIdByZoneName["aerie peak"] ~= 2548)
check("Hinterlands binding kept", WayorderDB.mapIdByZoneName["辛特兰"] == 1425)
check("Western Plaguelands binding kept", WayorderDB.mapIdByZoneName["西瘟疫之地"] == 1422)
check("Stormwind binding kept", WayorderDB.mapIdByZoneName["暴风城"] == 1453)
local snapBad = addon.Taxi.Snapshot(1453)
local badAerie = nodeByName(snapBad.nodes, "鹰巢山") or nodeByName(snapBad.nodes, "Aerie Peak")
check("compound taximap name still marks Aerie Peak opened", badAerie and badAerie.isUndiscovered == false and badAerie.name == "Aerie Peak", badAerie and tostring(badAerie.name) .. "/" .. tostring(badAerie.isUndiscovered))
check("non-zone-map coords are not kept", badAerie and badAerie.x == nil and badAerie.y == nil and badAerie.uiMapID == nil, badAerie and tostring(badAerie.x) .. "," .. tostring(badAerie.y) .. "," .. tostring(badAerie.uiMapID))
-- C_Map zone names can still be learned.
maps[1425] = { name = "The Hinterlands", parentMapID = 1415, mapID = 1425 }
maps[1422] = { name = "Western Plaguelands", parentMapID = 1415, mapID = 1422 }
children[1415][#children[1415] + 1] = { mapID = 1425, name = "The Hinterlands" }
children[1415][#children[1415] + 1] = { mapID = 1422, name = "Western Plaguelands" }
addon.Taxi.CollectRelatedMaps(1453)
check("C_Map zone name The Hinterlands still binds 1425", WayorderDB.mapIdByZoneName["the hinterlands"] == 1425)
check("correct 辛特兰 binding still 1425 after collect", WayorderDB.mapIdByZoneName["辛特兰"] == 1425)
addon.Taxi.OnTaximapClosed()
WayorderDB.discoveredTaxi = keepDiscovered

-- isUndiscovered=false is not confirmation unless state is Current/Reachable.
-- This is the mis-record path in issue #22: a visible-but-unlearned node
-- must not be written as opened.
_G.Enum = { FlightPathState = { Current = 0, Reachable = 1, Unreachable = 2 } }
WayorderDB.discoveredTaxi = {}
_G.C_TaxiMap.GetAllTaxiNodes = function()
    return {
        { nodeID = 2, name = "Stormwind", position = { x = 0.716, y = 0.722 }, isUndiscovered = false, state = Enum.FlightPathState.Reachable },
        { nodeID = 201, name = "Moonglade", nameCN = "月光林地", position = { x = 0.480, y = 0.672 }, isUndiscovered = false, state = Enum.FlightPathState.Unreachable },
        { nodeID = 202, name = "Nighthaven", isUndiscovered = false },
        { nodeID = 203, name = "Conflict Node", isUndiscovered = false, state = "Unreachable" },
    }
end
addon.Taxi.OnTaximapOpened()
check("isUndiscovered=false + Reachable is still persisted", WayorderDB.discoveredTaxi[2] ~= nil)
check("isUndiscovered=false + Unreachable is not persisted", WayorderDB.discoveredTaxi[201] == nil and WayorderDB.discoveredTaxi["n:moonglade"] == nil and WayorderDB.discoveredTaxi["n:月光林地"] == nil)
check("isUndiscovered=false + missing state is not persisted", WayorderDB.discoveredTaxi[202] == nil)
check("isUndiscovered=false + Unreachable string is not persisted", WayorderDB.discoveredTaxi[203] == nil)
local snapStrict = addon.Taxi.Snapshot(1453)
local moonBad = nodeByName(snapStrict.nodes, "Moonglade") or nodeByName(snapStrict.nodes, "月光林地") or nodeById(snapStrict.nodes, 201)
local nightBad = nodeByName(snapStrict.nodes, "Nighthaven") or nodeById(snapStrict.nodes, 202)
local conflictBad = nodeById(snapStrict.nodes, 203)
local swOk = nodeById(snapStrict.nodes, 2)
check("Unreachable Moonglade is not opened in snapshot", moonBad == nil or moonBad.isUndiscovered ~= false, moonBad and tostring(moonBad.isUndiscovered))
check("missing-state node is not opened in snapshot", nightBad == nil or nightBad.isUndiscovered ~= false, nightBad and tostring(nightBad.isUndiscovered))
check("conflicting state is not opened in snapshot", conflictBad == nil or conflictBad.isUndiscovered ~= false, conflictBad and tostring(conflictBad.isUndiscovered))
check("Reachable Stormwind remains opened", swOk and swOk.isUndiscovered == false)
check("Unreachable Moonglade is not in DiscoveredNodeIDs", not hasId(addon.Taxi.DiscoveredNodeIDs(snapStrict.nodes), 201))
addon.Taxi.OnTaximapClosed()

-- Already-confirmed records are not wiped just because the same node later
-- appears as Unreachable (or isUndiscovered=false + Unreachable).
WayorderDB.discoveredTaxi = {}
_G.C_TaxiMap.GetAllTaxiNodes = function()
    return {
        { nodeID = 2, name = "Stormwind", position = { x = 0.716, y = 0.722 }, state = Enum.FlightPathState.Reachable },
    }
end
addon.Taxi.OnTaximapOpened()
addon.Taxi.OnTaximapClosed()
_G.C_TaxiMap.GetAllTaxiNodes = function()
    return {
        { nodeID = 2, name = "Stormwind", position = { x = 0.716, y = 0.722 }, isUndiscovered = false, state = Enum.FlightPathState.Unreachable },
    }
end
addon.Taxi.OnTaximapOpened()
check("later Unreachable does not wipe a confirmed record", WayorderDB.discoveredTaxi[2] ~= nil)
local snapKeep = addon.Taxi.Snapshot(1453)
local swKeep = nodeById(snapKeep.nodes, 2)
check("confirmed Stormwind stays opened after Unreachable sighting", swKeep and swKeep.isUndiscovered == false)
addon.Taxi.OnTaximapClosed()

-- Duplicate objects for one flight (split zh/en and leftover compound keys)
-- are counted once on read; old keys are kept.
WayorderDB.discoveredTaxi = {
    ["n:moonglade"] = { name = "Moonglade" },
    ["n:月光林地"] = { name = "月光林地" },
    ["n:月光林地，月光林地"] = { name = "月光林地，月光林地" },
}
local moonKeysBefore = 0
for k, v in pairs(WayorderDB.discoveredTaxi) do
    if type(v) == "table" then
        moonKeysBefore = moonKeysBefore + 1
    end
end
local mergedMoon = addon.Taxi.PersistedDiscoveredNodes()
local moonCount = 0
local mi
for mi = 1, #mergedMoon do
    local n = mergedMoon[mi]
    if addon.Taxi.NormalizeName(n.name) == "moonglade" or addon.Taxi.NormalizeName(n.name) == "月光林地" or addon.Taxi.NormalizeName(n.nameCN) == "月光林地" or addon.Taxi.NormalizeName(n.nameCN) == "moonglade" then
        moonCount = moonCount + 1
    end
end
check("split zh/en/compound Moonglade counts as one persisted node", moonCount == 1 and addon.Taxi.CountPersisted() == 1, "moonCount=" .. tostring(moonCount) .. " total=" .. tostring(addon.Taxi.CountPersisted()))
check("legacy Moonglade keys are kept", WayorderDB.discoveredTaxi["n:moonglade"] ~= nil and WayorderDB.discoveredTaxi["n:月光林地"] ~= nil and WayorderDB.discoveredTaxi["n:月光林地，月光林地"] ~= nil)
check("legacy Moonglade keys point at the same record", WayorderDB.discoveredTaxi["n:moonglade"] == WayorderDB.discoveredTaxi["n:月光林地"] and WayorderDB.discoveredTaxi["n:moonglade"] == WayorderDB.discoveredTaxi["n:月光林地，月光林地"])
local moonKeysAfter = 0
for k, v in pairs(WayorderDB.discoveredTaxi) do
    if type(v) == "table" then
        moonKeysAfter = moonKeysAfter + 1
    end
end
check("unifying Moonglade does not drop old keys", moonKeysAfter >= moonKeysBefore, tostring(moonKeysBefore) .. " -> " .. tostring(moonKeysAfter))

-- A later taximap write of the short pack name should reuse that record,
-- not add a second object.
_G.C_TaxiMap.GetAllTaxiNodes = function()
    return {
        { name = "月光林地", position = { x = 0.480, y = 0.672 }, state = Enum.FlightPathState.Reachable },
    }
end
addon.Taxi.OnTaximapOpened()
check("rewriting Moonglade still counts as one node", addon.Taxi.CountPersisted() == 1, tostring(addon.Taxi.CountPersisted()))
addon.Taxi.OnTaximapClosed()

-- Per-character buckets: do not import the account-level table, and do
-- not let a Horde character's opened records leak to an Alliance character.
addon.Taxi.ClearTestStorageKey()
WayorderDB = {
    discoveredTaxi = {
        [1] = { nodeID = 1, name = "Orgrimmar", nameCN = "奥格瑞玛" },
        ["n:orgrimmar"] = nil, -- set below to the same object
    },
    mapIdByZoneName = {},
}
WayorderDB.discoveredTaxi["n:orgrimmar"] = WayorderDB.discoveredTaxi[1]
WayorderDB.discoveredTaxi["n:奥格瑞玛"] = WayorderDB.discoveredTaxi[1]
addon.Taxi.SetTestStorageKey("Allychar-Testrealm")
local allyNodes = addon.Taxi.PersistedDiscoveredNodes()
check("Alliance character does not inherit account-level Horde records", #allyNodes == 0, tostring(#allyNodes))
check("account-level records are preserved as legacy", WayorderDB.discoveredTaxiLegacy and WayorderDB.discoveredTaxiLegacy[1] and WayorderDB.discoveredTaxiLegacy[1].name == "Orgrimmar")
_G.C_TaxiMap.GetAllTaxiNodes = function()
    return {
        { name = "Ironforge", position = { x = 0.558, y = 0.480 }, state = Enum.FlightPathState.Reachable },
    }
end
addon.Taxi.OnTaximapOpened()
addon.Taxi.OnTaximapClosed()
check("Alliance character persisted Ironforge in its own bucket", addon.Taxi.CountPersisted() == 1, tostring(addon.Taxi.CountPersisted()))
local allyStore = addon.Taxi.ActiveDiscoveredTaxi()
check("Alliance writes go to the character bucket, not the legacy table", allyStore ~= WayorderDB.discoveredTaxiLegacy and allyStore == WayorderDB.discoveredTaxiByCharacter["Allychar-Testrealm"])
check("legacy Orgrimmar is still present after Alliance persist", WayorderDB.discoveredTaxiLegacy[1] and WayorderDB.discoveredTaxiLegacy[1].name == "Orgrimmar")

addon.Taxi.SetTestStorageKey("Hordechar-Testrealm")
local hordeNodes = addon.Taxi.PersistedDiscoveredNodes()
check("Horde character does not see Alliance Ironforge", #hordeNodes == 0, tostring(#hordeNodes))
_G.C_TaxiMap.GetAllTaxiNodes = function()
    return {
        { name = "Orgrimmar", state = Enum.FlightPathState.Reachable },
    }
end
addon.Taxi.OnTaximapOpened()
addon.Taxi.OnTaximapClosed()
check("Horde character persisted Orgrimmar in its own bucket", addon.Taxi.CountPersisted() == 1, tostring(addon.Taxi.CountPersisted()))
local hordeHasOrg = nodeByName(addon.Taxi.PersistedDiscoveredNodes(), "Orgrimmar") or nodeByName(addon.Taxi.PersistedDiscoveredNodes(), "奥格瑞玛")
check("Horde Orgrimmar is opened for that character only", hordeHasOrg and hordeHasOrg.isUndiscovered == false)

addon.Taxi.SetTestStorageKey("Allychar-Testrealm")
local allyAgain = addon.Taxi.PersistedDiscoveredNodes()
local allyHasOrg = nodeByName(allyAgain, "Orgrimmar") or nodeByName(allyAgain, "奥格瑞玛")
local allyHasIF = nodeByName(allyAgain, "Ironforge") or nodeByName(allyAgain, "铁炉堡")
check("Alliance character still does not see Horde Orgrimmar", allyHasOrg == nil, allyHasOrg and allyHasOrg.name)
check("Alliance character still has its own Ironforge", allyHasIF and allyHasIF.isUndiscovered == false)
addon.Taxi.ClearTestStorageKey()
WayorderDB.discoveredTaxi = {}

-- Source stays free of travel-execution APIs.
local taxiSrc
local fh = io.open("Taxi/Taxi.lua", "r") or io.open("../Taxi/Taxi.lua", "r")
taxiSrc = fh:read("*a")
fh:close()
check("Taxi never calls TakeTaxiNode", not taxiSrc:find("TakeTaxiNode", 1, true))
check("Taxi never calls UseItem", not taxiSrc:find("UseItem(", 1, true))
check("Taxi never calls UseAction", not taxiSrc:find("UseAction(", 1, true))
check("Taxi never calls CastSpell", not taxiSrc:find("CastSpell(", 1, true))

-- Issue #47: the Hyjal flight points had no nameCN, so a zhCN snapshot that
-- recorded "污染山麓，海加尔山" never matched Tainted Foothills and the opened
-- flight was dropped (unknown counts as not opened). nameCN now comes from
-- the client flight lists: "污染山麓，海加尔山" (Issue #47 report) and
-- "永恒之巅，海加尔山" (Issue #22 opened list, 2026-11-29).
;(function()
if addon.Taxi.ResetPackFlightIndex then
    addon.Taxi.ResetPackFlightIndex()
end
local taintedCompound = addon.Taxi.LookupPackFlightNames("污染山麓，海加尔山")
check("issue47 compound zh 污染山麓，海加尔山 matches Tainted Foothills", taintedCompound and taintedCompound.name == "Tainted Foothills" and taintedCompound.nameCN == "污染山麓", taintedCompound and tostring(taintedCompound.name) .. "/" .. tostring(taintedCompound.nameCN))
local taintedShort = addon.Taxi.LookupPackFlightNames("污染山麓")
check("issue47 short zh 污染山麓 matches Tainted Foothills", taintedShort and taintedShort.name == "Tainted Foothills" and taintedShort.nameCN == "污染山麓", taintedShort and tostring(taintedShort.name) .. "/" .. tostring(taintedShort.nameCN))
local taintedEN = addon.Taxi.LookupPackFlightNames("Tainted Foothills")
check("issue47 English Tainted Foothills still matches", taintedEN and taintedEN.name == "Tainted Foothills", taintedEN and tostring(taintedEN.name))
local summitCompound = addon.Taxi.LookupPackFlightNames("永恒之巅，海加尔山")
check("issue47 compound zh 永恒之巅，海加尔山 matches Summit of Eternity", summitCompound and summitCompound.name == "Summit of Eternity" and summitCompound.nameCN == "永恒之巅", summitCompound and tostring(summitCompound.name) .. "/" .. tostring(summitCompound.nameCN))
local attachedTainted = addon.Taxi.AttachPackNames({ name = "污染山麓，海加尔山" })
check("issue47 AttachPackNames fills pack names from 污染山麓，海加尔山", attachedTainted.name == "Tainted Foothills" and attachedTainted.nameCN == "污染山麓", tostring(attachedTainted.name) .. "/" .. tostring(attachedTainted.nameCN))
-- Riverglades: the pack nodes farholde_keep / rogmar had no nameCN, so a zhCN
-- snapshot that recorded "法霍德要塞，河林" or "洛格玛，河林" never matched and the
-- opened Riverglades flight was dropped (unknown counts as not opened).
-- nameCN now comes from client flight lists ("法霍德要塞，河林" in Issue #22,
-- #29, #32, #47; "洛格玛，河林" in Issue #22, 2026-11-29) and the client names
-- recorded in RouteData/BindLocations.lua (foreverera-riverglades).
local farholdeCompoundRG = addon.Taxi.LookupPackFlightNames("法霍德要塞，河林")
check("riverglades compound zh 法霍德要塞，河林 matches Farholde Keep", farholdeCompoundRG and farholdeCompoundRG.name == "Farholde Keep" and farholdeCompoundRG.nameCN == "法霍德要塞", farholdeCompoundRG and tostring(farholdeCompoundRG.name) .. "/" .. tostring(farholdeCompoundRG.nameCN))
local farholdeShortRG = addon.Taxi.LookupPackFlightNames("法霍德要塞")
check("riverglades short zh 法霍德要塞 matches Farholde Keep", farholdeShortRG and farholdeShortRG.name == "Farholde Keep" and farholdeShortRG.nameCN == "法霍德要塞", farholdeShortRG and tostring(farholdeShortRG.name) .. "/" .. tostring(farholdeShortRG.nameCN))
local farholdeENRG = addon.Taxi.LookupPackFlightNames("Farholde Keep")
check("riverglades English Farholde Keep still matches", farholdeENRG and farholdeENRG.name == "Farholde Keep", farholdeENRG and tostring(farholdeENRG.name))
local rogmarCompoundRG = addon.Taxi.LookupPackFlightNames("洛格玛，河林")
check("riverglades compound zh 洛格玛，河林 matches Rog'mar", rogmarCompoundRG and rogmarCompoundRG.name == "Rog'mar" and rogmarCompoundRG.nameCN == "洛格玛", rogmarCompoundRG and tostring(rogmarCompoundRG.name) .. "/" .. tostring(rogmarCompoundRG.nameCN))
local rogmarShortRG = addon.Taxi.LookupPackFlightNames("洛格玛")
check("riverglades short zh 洛格玛 matches Rog'mar", rogmarShortRG and rogmarShortRG.name == "Rog'mar" and rogmarShortRG.nameCN == "洛格玛", rogmarShortRG and tostring(rogmarShortRG.name) .. "/" .. tostring(rogmarShortRG.nameCN))
local attachedFarholdeRG = addon.Taxi.AttachPackNames({ name = "法霍德要塞，河林" })
check("riverglades AttachPackNames fills pack names from 法霍德要塞，河林", attachedFarholdeRG.name == "Farholde Keep" and attachedFarholdeRG.nameCN == "法霍德要塞", tostring(attachedFarholdeRG.name) .. "/" .. tostring(attachedFarholdeRG.nameCN))

local keepDiscoveredRG = WayorderDB.discoveredTaxi
WayorderDB.discoveredTaxi = {
    ["n:法霍德要塞，河林"] = { name = "法霍德要塞，河林", isUndiscovered = false },
    ["n:洛格玛，河林"] = { name = "洛格玛，河林", isUndiscovered = false },
}
local snapRG = addon.Taxi.Snapshot(1453)
local persistedFarholdeRG = nodeByName(snapRG.nodes, "Farholde Keep") or nodeByName(snapRG.nodes, "法霍德要塞")
local persistedRogmarRG = nodeByName(snapRG.nodes, "Rog'mar") or nodeByName(snapRG.nodes, "洛格玛")
check("riverglades persisted 法霍德要塞，河林 is discovered as Farholde Keep", persistedFarholdeRG and persistedFarholdeRG.isUndiscovered == false and persistedFarholdeRG.name == "Farholde Keep" and persistedFarholdeRG.nameCN == "法霍德要塞", persistedFarholdeRG and tostring(persistedFarholdeRG.name) .. "/" .. tostring(persistedFarholdeRG.nameCN) .. "/" .. tostring(persistedFarholdeRG.isUndiscovered))
check("riverglades persisted 洛格玛，河林 is discovered as Rog'mar", persistedRogmarRG and persistedRogmarRG.isUndiscovered == false and persistedRogmarRG.name == "Rog'mar" and persistedRogmarRG.nameCN == "洛格玛", persistedRogmarRG and tostring(persistedRogmarRG.name) .. "/" .. tostring(persistedRogmarRG.nameCN) .. "/" .. tostring(persistedRogmarRG.isUndiscovered))
WayorderDB.discoveredTaxi = keepDiscoveredRG

local keepDiscovered47 = WayorderDB.discoveredTaxi
WayorderDB.discoveredTaxi = {
    ["n:污染山麓，海加尔山"] = { name = "污染山麓，海加尔山", isUndiscovered = false },
    ["n:永恒之巅，海加尔山"] = { name = "永恒之巅，海加尔山", isUndiscovered = false },
}
local snap47 = addon.Taxi.Snapshot(1453)
local persistedTainted = nodeByName(snap47.nodes, "Tainted Foothills") or nodeByName(snap47.nodes, "污染山麓")
local persistedSummit = nodeByName(snap47.nodes, "Summit of Eternity") or nodeByName(snap47.nodes, "永恒之巅")
check("issue47 persisted 污染山麓，海加尔山 is discovered as Tainted Foothills", persistedTainted and persistedTainted.isUndiscovered == false and persistedTainted.name == "Tainted Foothills" and persistedTainted.nameCN == "污染山麓", persistedTainted and tostring(persistedTainted.name) .. "/" .. tostring(persistedTainted.nameCN) .. "/" .. tostring(persistedTainted.isUndiscovered))
check("issue47 persisted 永恒之巅，海加尔山 is discovered as Summit of Eternity", persistedSummit and persistedSummit.isUndiscovered == false and persistedSummit.name == "Summit of Eternity" and persistedSummit.nameCN == "永恒之巅", persistedSummit and tostring(persistedSummit.name) .. "/" .. tostring(persistedSummit.nameCN) .. "/" .. tostring(persistedSummit.isUndiscovered))
WayorderDB.discoveredTaxi = keepDiscovered47
end)()

print("----")
if failed > 0 then
    print("FAILED " .. failed)
    os.exit(1)
else
    print("ALL PASSED")
end
