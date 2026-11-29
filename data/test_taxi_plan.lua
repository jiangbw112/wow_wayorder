-- Offline reproduction: Searing Gorge to Ashenvale uses persisted taxi-map
-- discovery. Does not edit Planner.lua; it only feeds a request the way
-- RouteData.BuildRequest would (taxi snapshot + discoveredTaxiNodes).
local addon = {
    CONTRACT_VERSION = "0.1",
    SOFT_STOP_LIMIT = 8,
    HARD_STOP_LIMIT = 12,
    REASON_NO_STOPS = "NO_STOPS",
    REASON_MISSING_COORDS = "MISSING_COORDS",
    REASON_STOP_LIMIT = "STOP_LIMIT_EXCEEDED",
    REASON_NO_PLAYER_POSITION = "NO_PLAYER_POSITION",
    L = { NO_STOPS = "还没有停靠点。" },
    Util = {
        IsReadable = function(v) return v ~= nil end,
        Notify = function() end,
        VectorXY = function(pos)
            if type(pos) ~= "table" then
                return nil, nil
            end
            if pos.x ~= nil then
                return pos.x, pos.y
            end
            return pos[1], pos[2]
        end,
    },
    RouteData = {},
    Planner = {},
}
function addon.RouteData.RegisterPlanner(fn)
    addon._planner = fn
end

_G.WayorderDB = {}

local maps = {
    [1427] = { name = "Searing Gorge", parentMapID = 1415, mapID = 1427 },
    [1440] = { name = "Ashenvale", parentMapID = 1414, mapID = 1440 },
    [1443] = { name = "Desolace", parentMapID = 1414, mapID = 1443 },
    [1415] = { name = "Eastern Kingdoms", parentMapID = nil, mapID = 1415 },
    [1414] = { name = "Kalimdor", parentMapID = nil, mapID = 1414 },
    [1455] = { name = "Ironforge", parentMapID = 1415, mapID = 1455 },
    [1450] = { name = "Moonglade", parentMapID = 1414, mapID = 1450 },
    [1439] = { name = "Darkshore", parentMapID = 1414, mapID = 1439 },
    [1437] = { name = "Wetlands", parentMapID = 1415, mapID = 1437 },
}
_G.C_Map = {
    GetMapInfo = function(id) return maps[id] end,
    GetMapChildrenInfo = function() return {} end,
}
_G.C_TaxiMap = {
    GetTaxiNodesForMap = function() return {} end,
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
loadAddon("RouteData/TransportData.lua")
loadAddon("RouteData/BindLocations.lua")
loadAddon("RouteData/Planner.lua")
addon.Taxi.ResetPackFlightIndex()
assert(addon._planner or (addon.Planner and addon.Planner.Plan), "planner did not register")

local failed = 0
local function check(name, cond, detail)
    if cond then
        print("OK  " .. name)
    else
        failed = failed + 1
        print("FAIL  " .. name .. "  " .. tostring(detail))
    end
end

addon.Planner.SetTestZoneMaps({
    ["Stormwind City"] = 1453,
    ["暴风城"] = 1453,
    ["Darkshore"] = 1439,
    ["黑海岸"] = 1439,
    ["Teldrassil"] = 1438,
    ["泰达希尔"] = 1438,
    ["Darnassus"] = 1457,
    ["达纳苏斯"] = 1457,
    ["Hillsbrad Foothills"] = 1424,
    ["希尔斯布莱德丘陵"] = 1424,
    ["Wetlands"] = 1437,
    ["湿地"] = 1437,
    ["Orgrimmar"] = 1454,
    ["奥格瑞玛"] = 1454,
    ["Undercity"] = 1458,
    ["幽暗城"] = 1458,
    ["Tanaris"] = 1446,
    ["塔纳利斯"] = 1446,
    ["Elwynn Forest"] = 1429,
    ["艾尔文森林"] = 1429,
    ["Westfall"] = 1436,
    ["西部荒野"] = 1436,
    ["Duskwood"] = 1431,
    ["暮色森林"] = 1431,
    ["Ironforge"] = 1455,
    ["铁炉堡"] = 1455,
    ["Dun Morogh"] = 1426,
    ["丹莫罗"] = 1426,
    ["The Barrens"] = 1413,
    ["贫瘠之地"] = 1413,
    ["Durotar"] = 1411,
    ["杜隆塔尔"] = 1411,
    ["Mulgore"] = 1412,
    ["莫高雷"] = 1412,
    ["Thunder Bluff"] = 1456,
    ["雷霆崖"] = 1456,
    ["Tirisfal Glades"] = 1420,
    ["提瑞斯法林地"] = 1420,
    ["Silverpine Forest"] = 1421,
    ["银松森林"] = 1421,
    ["Stranglethorn Vale"] = 1434,
    ["荆棘谷"] = 1434,
    ["Redridge Mountains"] = 1433,
    ["赤脊山"] = 1433,
    ["Ashenvale"] = 1440,
    ["灰谷"] = 1440,
    ["Searing Gorge"] = 1427,
    ["灼热峡谷"] = 1427,
    ["Desolace"] = 1443,
    ["凄凉之地"] = 1443,
    ["Dustwallow Marsh"] = 1445,
    ["尘泥沼泽"] = 1445,
    ["Theramore Isle"] = 1445,
    ["塞拉摩"] = 1445,
    ["Azshara"] = 1447,
    ["艾萨拉"] = 1447,
    ["Burning Steppes"] = 1428,
    ["燃烧平原"] = 1428,
    ["Loch Modan"] = 1432,
    ["洛克莫丹"] = 1432,
    ["Moonglade"] = 1450,
    ["月光林地"] = 1450,
})
addon.Planner.SetMapInfo(1427, { mapId = 1427, zone = "Searing Gorge", zoneCN = "灼热峡谷", name = "Searing Gorge", continent = "eastern_kingdoms" })
addon.Planner.SetMapInfo(1440, { mapId = 1440, zone = "Ashenvale", zoneCN = "灰谷", name = "Ashenvale", continent = "kalimdor" })
addon.Planner.SetMapInfo(1443, { mapId = 1443, zone = "Desolace", zoneCN = "凄凉之地", name = "Desolace", continent = "kalimdor" })
addon.Planner.SetMapInfo(1455, { mapId = 1455, zone = "Ironforge", zoneCN = "铁炉堡", name = "Ironforge", continent = "eastern_kingdoms" })
addon.Planner.SetMapInfo(1450, { mapId = 1450, zone = "Moonglade", zoneCN = "月光林地", name = "Moonglade", continent = "kalimdor" })
addon.Planner.SetMapInfo(1439, { mapId = 1439, zone = "Darkshore", zoneCN = "黑海岸", name = "Darkshore", continent = "kalimdor" })
addon.Planner.SetMapInfo(1437, { mapId = 1437, zone = "Wetlands", zoneCN = "湿地", name = "Wetlands", continent = "eastern_kingdoms" })

local function collectModes(result)
    local modes, text = {}, ""
    local i
    for i = 1, #(result.legs or {}) do
        modes[#modes + 1] = result.legs[i].mode
        local label = (result.legs[i].instruction or "") .. " " .. (result.legs[i].detail or "")
        local fromL = result.legs[i].from and (result.legs[i].from.label or "") or ""
        local toL = result.legs[i].to and (result.legs[i].to.label or "") or ""
        text = text .. " | " .. tostring(result.legs[i].mode) .. ":" .. fromL .. "->" .. toL .. " " .. label
    end
    return modes, text
end

local function hasMode(modes, mode)
    local i
    for i = 1, #modes do
        if modes[i] == mode then return true end
    end
    return false
end

local function textHas(text, ...)
    local i
    for i = 1, select("#", ...) do
        local s = select(i, ...)
        if text and text:find(s, 1, true) then
            return true
        end
    end
    return false
end

local function planFromSnapshot()
    local snap = addon.Taxi.Snapshot(1427, { 1440 })
    return addon.Planner.Plan({
        origin = { mapId = 1427, x = 0.50, y = 0.55 },
        player = {
            faction = "alliance",
            level = 40,
            discoveredTaxiNodes = addon.Taxi.DiscoveredNodeIDs(snap.nodes),
        },
        stops = { { id = "user:astranaar", source = "user", label = "阿斯特兰纳", mapId = 1440, x = 0.344, y = 0.480 } },
        taxi = snap,
    })
end

-- No confirmed taximap records: still go to a recorded port and take a
-- recorded boat (closer Menethil / Auberdine is fine; not a single
-- cross-ocean ride, and not an invented sailing).
local r = planFromSnapshot()
local modes, allText = collectModes(r)
print("  no-discovery SG-Ashenvale: status=" .. tostring(r.status) .. " modes=" .. table.concat(modes, ",") .. " legs=" .. allText)
check("no discovery still finds a sea route", r.ok == true and (hasMode(modes, "boat") or hasMode(modes, "zeppelin")), tostring(r.status) .. " " .. table.concat(modes, ","))
check("no discovery is not a flight route", not hasMode(modes, "flight"), table.concat(modes, ","))
check("no discovery rides to a recorded port", textHas(allText, "藏宝海湾", "Booty Bay", "米奈希尔港", "Menethil", "奥伯丁", "Auberdine"), allText)

-- Open the taxi map once; persist Current/Reachable under Chinese names
-- (no numeric nodeIDs), then close the map and plan from the local record.
_G.Enum = { FlightPathState = { Current = 0, Reachable = 1, Unreachable = 2 } }
_G.C_TaxiMap.GetAllTaxiNodes = function()
    return {
        { name = "瑟银哨塔", position = { x = 0.378, y = 0.306 }, state = Enum.FlightPathState.Current },
        { name = "铁炉堡", position = { x = 0.556, y = 0.478 }, state = Enum.FlightPathState.Reachable },
        { name = "暴风城", position = { x = 0.716, y = 0.722 }, state = Enum.FlightPathState.Reachable },
        { name = "藏宝海湾", position = { x = 0.274, y = 0.770 }, state = Enum.FlightPathState.Reachable },
        { name = "米奈希尔港", position = { x = 0.094, y = 0.596 }, state = Enum.FlightPathState.Reachable },
        { name = "棘齿城", position = { x = 0.630, y = 0.370 }, state = Enum.FlightPathState.Reachable },
        { name = "阿斯特兰纳", position = { x = 0.344, y = 0.480 }, state = Enum.FlightPathState.Reachable },
        { name = "塞拉摩", position = { x = 0.674, y = 0.512 }, state = Enum.FlightPathState.Reachable },
        { name = "奥伯丁", position = { x = 0.364, y = 0.456 }, state = Enum.FlightPathState.Reachable },
        { name = "塔伦迪斯营地", position = { x = 0.118, y = 0.775 }, state = Enum.FlightPathState.Reachable },
    }
end
addon.Taxi.OnTaximapOpened()
check("taximap persisted the opened nodes", addon.Taxi.CountPersisted() >= 9, tostring(addon.Taxi.CountPersisted()))
addon.Taxi.OnTaximapClosed()
_G.C_TaxiMap.GetAllTaxiNodes = function()
    return {}
end

r = planFromSnapshot()
modes, allText = collectModes(r)
print("  discovered SG-Ashenvale: status=" .. tostring(r.status) .. " modes=" .. table.concat(modes, ",") .. " legs=" .. allText)
check("confirmed discovery is ok", r.ok == true and r.status == "ok", tostring(r.status) .. " " .. tostring(r.message))
check("confirmed discovery uses flight", hasMode(modes, "flight"), table.concat(modes, ","))
check("confirmed discovery still crosses the sea", hasMode(modes, "boat") or hasMode(modes, "zeppelin"), table.concat(modes, ","))
check("confirmed discovery mentions Thorium Point or Menethil/Theramore", textHas(allText, "瑟银哨塔", "Thorium Point", "米奈希尔港", "Menethil", "塞拉摩", "Theramore", "铁炉堡", "Ironforge"), allText)
-- With flights available, the first long ride should not be the all-the-way
-- trek to Booty Bay that appears when nothing is discovered.
local firstRideToBooty = false
local i
for i = 1, #(r.legs or {}) do
    local leg = r.legs[i]
    if leg.mode == "flight" then
        break
    end
    if leg.mode == "ride" or leg.mode == "walk" then
        local blob = (leg.instruction or "") .. " " .. (leg.to and (leg.to.label or "") or "")
        if blob:find("藏宝海湾", 1, true) or blob:find("Booty Bay", 1, true) then
            firstRideToBooty = true
        end
    end
end
check("confirmed discovery does not start by riding to Booty Bay", not firstRideToBooty, allText)

-- EK-only (and EK+Ratchet) Searing Gorge → Maraudon: official EK flights
-- already reach Booty Bay, so a Kalimdor last-mile land fallback must not
-- also add a cheaper origin→Booty Bay feeder that crowds out that flight.
local function startsWithRideToBooty(result)
    local i
    for i = 1, #(result.legs or {}) do
        local leg = result.legs[i]
        if leg.mode == "flight" then
            return false
        end
        if leg.mode == "ride" or leg.mode == "walk" then
            local blob = (leg.instruction or "") .. " " .. (leg.to and (leg.to.label or "") or "")
            if blob:find("藏宝海湾", 1, true) or blob:find("Booty Bay", 1, true) then
                return true
            end
        end
    end
    return false
end

local function firstLegMentions(result, ...)
    local leg = result.legs and result.legs[1]
    if not leg then
        return false
    end
    local blob = (leg.instruction or "") .. " " .. (leg.to and (leg.to.label or "") or "")
    local i
    for i = 1, select("#", ...) do
        if blob:find(select(i, ...), 1, true) then
            return true
        end
    end
    return false
end

local function persistTaxi(nodes)
    _G.Enum = { FlightPathState = { Current = 0, Reachable = 1, Unreachable = 2 } }
    _G.WayorderDB.discoveredTaxi = {}
    _G.C_TaxiMap.GetAllTaxiNodes = function()
        return nodes
    end
    addon.Taxi.OnTaximapOpened()
    addon.Taxi.OnTaximapClosed()
    _G.C_TaxiMap.GetAllTaxiNodes = function()
        return {}
    end
end

local function planToMaraudon()
    local snap = addon.Taxi.Snapshot(1427, { 1443 })
    return addon.Planner.Plan({
        origin = { mapId = 1427, x = 0.50, y = 0.55 },
        player = {
            faction = "alliance",
            level = 40,
            discoveredTaxiNodes = addon.Taxi.DiscoveredNodeIDs(snap.nodes),
        },
        stops = { { id = "user:maraudon", source = "user", label = "玛拉顿", mapId = 1443, x = 0.29, y = 0.62 } },
        taxi = snap,
    })
end

local ekOnlyTaxi = {
    { name = "瑟银哨塔", position = { x = 0.378, y = 0.306 }, state = Enum.FlightPathState.Current },
    { name = "铁炉堡", position = { x = 0.556, y = 0.478 }, state = Enum.FlightPathState.Reachable },
    { name = "暴风城", position = { x = 0.716, y = 0.722 }, state = Enum.FlightPathState.Reachable },
    { name = "藏宝海湾", position = { x = 0.274, y = 0.770 }, state = Enum.FlightPathState.Reachable },
    { name = "摩根的岗哨", position = { x = 0.844, y = 0.682 }, state = Enum.FlightPathState.Reachable },
    { name = "米奈希尔港", position = { x = 0.094, y = 0.596 }, state = Enum.FlightPathState.Reachable },
}

persistTaxi(ekOnlyTaxi)
check("EK-only Maraudon persist kept only EK nodes", addon.Taxi.CountPersisted() == 6, tostring(addon.Taxi.CountPersisted()))
r = planToMaraudon()
modes, allText = collectModes(r)
print("  EK-only SG-Maraudon: status=" .. tostring(r.status) .. " modes=" .. table.concat(modes, ",") .. " legs=" .. allText)
check("EK-only SG-Maraudon is ok", r.ok == true and r.status == "ok", tostring(r.status) .. " " .. tostring(r.message))
check("EK-only SG-Maraudon uses flight", hasMode(modes, "flight"), table.concat(modes, ","))
check("EK-only SG-Maraudon still crosses the sea", hasMode(modes, "boat") or hasMode(modes, "zeppelin"), table.concat(modes, ","))
check("EK-only SG-Maraudon first rides to Thorium Point", firstLegMentions(r, "瑟银哨塔", "Thorium Point"), allText)
check("EK-only SG-Maraudon then flies", modes[2] == "flight", table.concat(modes, ","))
check("EK-only SG-Maraudon does not start by riding to Booty Bay", not startsWithRideToBooty(r), allText)

local ekPlusRatchet = {}
local i
for i = 1, #ekOnlyTaxi do
    ekPlusRatchet[i] = ekOnlyTaxi[i]
end
ekPlusRatchet[#ekPlusRatchet + 1] = { name = "棘齿城", position = { x = 0.630, y = 0.370 }, state = Enum.FlightPathState.Reachable }
persistTaxi(ekPlusRatchet)
r = planToMaraudon()
modes, allText = collectModes(r)
print("  EK+Ratchet SG-Maraudon: status=" .. tostring(r.status) .. " modes=" .. table.concat(modes, ",") .. " legs=" .. allText)
check("EK+Ratchet SG-Maraudon is ok", r.ok == true and r.status == "ok", tostring(r.status) .. " " .. tostring(r.message))
check("EK+Ratchet SG-Maraudon uses flight", hasMode(modes, "flight"), table.concat(modes, ","))
check("EK+Ratchet SG-Maraudon still crosses the sea", hasMode(modes, "boat") or hasMode(modes, "zeppelin"), table.concat(modes, ","))
check("EK+Ratchet SG-Maraudon first rides to Thorium Point", firstLegMentions(r, "瑟银哨塔", "Thorium Point"), allText)
check("EK+Ratchet SG-Maraudon then flies", modes[2] == "flight", table.concat(modes, ","))
check("EK+Ratchet SG-Maraudon does not start by riding to Booty Bay", not startsWithRideToBooty(r), allText)
do
    local tookBoat, longFromTheramore = false, false
    local j
    for j = 1, #(r.legs or {}) do
        local leg = r.legs[j]
        local fromL = leg.from and (leg.from.label or "") or ""
        local toL = leg.to and (leg.to.label or "") or ""
        local inst = leg.instruction or ""
        local blob = fromL .. " " .. toL .. " " .. inst
        if leg.mode == "boat" and (blob:find("藏宝海湾", 1, true) or blob:find("Booty Bay", 1, true))
            and (blob:find("棘齿城", 1, true) or blob:find("Ratchet", 1, true)) then
            tookBoat = true
        end
        if (leg.mode == "ride" or leg.mode == "walk")
            and (fromL:find("塞拉摩", 1, true) or fromL:find("Theramore", 1, true))
            and (toL:find("玛拉顿", 1, true) or toL:find("Maraudon", 1, true) or inst:find("玛拉顿", 1, true)) then
            longFromTheramore = true
        end
    end
    check("EK+Ratchet SG-Maraudon takes the Booty Bay–Ratchet boat", tookBoat, allText)
    check("EK+Ratchet SG-Maraudon does not long-ride from Theramore", not longFromTheramore, allText)
end

local ekPlusTheramoreNijel = {}
for i = 1, #ekOnlyTaxi do
    ekPlusTheramoreNijel[i] = ekOnlyTaxi[i]
end
ekPlusTheramoreNijel[#ekPlusTheramoreNijel + 1] = { name = "塞拉摩", position = { x = 0.674, y = 0.512 }, state = Enum.FlightPathState.Reachable }
ekPlusTheramoreNijel[#ekPlusTheramoreNijel + 1] = { name = "尼耶尔前哨站", position = { x = 0.646, y = 0.104 }, state = Enum.FlightPathState.Reachable }
persistTaxi(ekPlusTheramoreNijel)
r = planToMaraudon()
modes, allText = collectModes(r)
print("  EK+Theramore+Nijel SG-Maraudon: status=" .. tostring(r.status) .. " modes=" .. table.concat(modes, ",") .. " legs=" .. allText)
check("EK+Theramore+Nijel SG-Maraudon is ok", r.ok == true and r.status == "ok", tostring(r.status) .. " " .. tostring(r.message))
check("EK+Theramore+Nijel SG-Maraudon uses flight", hasMode(modes, "flight"), table.concat(modes, ","))
check("EK+Theramore+Nijel SG-Maraudon still crosses the sea", hasMode(modes, "boat") or hasMode(modes, "zeppelin"), table.concat(modes, ","))
check("EK+Theramore+Nijel SG-Maraudon first rides to Thorium Point", firstLegMentions(r, "瑟银哨塔", "Thorium Point"), allText)
check("EK+Theramore+Nijel SG-Maraudon does not start by riding to Booty Bay", not startsWithRideToBooty(r), allText)
check("EK+Theramore+Nijel SG-Maraudon uses Theramore or Nijel's Point", textHas(allText, "塞拉摩", "Theramore", "尼耶尔前哨站", "Nijel's"), allText)

-- Issue #22: Alliance in Ironforge, destination in Moonglade. Moonglade
-- appears on the open taxi map as isUndiscovered=false but Unreachable
-- (visible, not confirmed learned). That combination must not be written
-- as opened, and the route must not fly Auberdine → Moonglade.
-- Destination uses the pack Alliance Moonglade flight coordinates
-- (48, 67.2), already used by the live 0.1.6 report's flight leg.
-- uiMapID 1450 is only a test zone binding, not written into product data.
local function fliesAuberdineToMoonglade(result)
    local i
    for i = 1, #(result.legs or {}) do
        local leg = result.legs[i]
        if leg.mode == "flight" then
            local blob = table.concat({
                leg.instruction or "",
                " ",
                leg.detail or "",
                " ",
                leg.from and (leg.from.label or "") or "",
                "->",
                leg.to and (leg.to.label or "") or "",
            }, "")
            local fromAub = blob:find("奥伯丁", 1, true) or blob:find("Auberdine", 1, true)
            local toMoon = blob:find("月光林地", 1, true) or blob:find("Moonglade", 1, true) or blob:find("永夜港", 1, true) or blob:find("Nighthaven", 1, true)
            -- The reported instruction was "在奥伯丁乘飞往月光林地".
            if (leg.instruction or ""):find("在奥伯丁乘飞往月光林地", 1, true) then
                return true
            end
            if (leg.instruction or ""):find("乘飞往月光林地", 1, true) and fromAub then
                return true
            end
            if fromAub and toMoon then
                return true
            end
        end
    end
    return false
end

local function planIronforgeToMoonglade()
    local snap = addon.Taxi.Snapshot(1455, { 1450, 1439, 1437 })
    return addon.Planner.Plan({
        origin = { mapId = 1455, x = 0.558, y = 0.480 },
        player = {
            faction = "alliance",
            level = 51,
            discoveredTaxiNodes = addon.Taxi.DiscoveredNodeIDs(snap.nodes),
        },
        stops = { { id = "quest:7066", source = "quest_turnin", label = "生命之种", mapId = 1450, x = 0.480, y = 0.672 } },
        taxi = snap,
    }), snap
end

persistTaxi({
    { name = "铁炉堡", position = { x = 0.558, y = 0.480 }, state = Enum.FlightPathState.Current },
    { name = "米奈希尔港", position = { x = 0.094, y = 0.596 }, state = Enum.FlightPathState.Reachable },
    { name = "奥伯丁", position = { x = 0.364, y = 0.456 }, state = Enum.FlightPathState.Reachable },
    { name = "暴风城", position = { x = 0.716, y = 0.722 }, state = Enum.FlightPathState.Reachable },
    { name = "月光林地", position = { x = 0.480, y = 0.672 }, isUndiscovered = false, state = Enum.FlightPathState.Unreachable },
    { name = "永夜港", isUndiscovered = false, state = "Unreachable" },
})
local moonPersisted = addon.Taxi.PersistedDiscoveredNodes()
local moonWritten = false
local pi
for pi = 1, #moonPersisted do
    local n = moonPersisted[pi]
    local key = addon.Taxi.NormalizeName(n.name) or addon.Taxi.NormalizeName(n.nameCN)
    if key == "moonglade" or key == "月光林地" or key == "nighthaven" or key == "永夜港" then
        moonWritten = true
    end
end
check("issue22 Moonglade Unreachable is not persisted as opened", not moonWritten, tostring(addon.Taxi.CountPersisted()))

local rMoon, snapMoon = planIronforgeToMoonglade()
local modesMoon, textMoon = collectModes(rMoon)
print("  issue22 IF-Moonglade: status=" .. tostring(rMoon.status) .. " modes=" .. table.concat(modesMoon, ",") .. " legs=" .. textMoon)
local moonSnapNode
for pi = 1, #(snapMoon.nodes or {}) do
    local n = snapMoon.nodes[pi]
    local key = addon.Taxi.NormalizeName(n.name) or addon.Taxi.NormalizeName(n.nameCN)
    if (key == "moonglade" or key == "月光林地") and n.isUndiscovered == false then
        moonSnapNode = n
    end
end
check("issue22 snapshot does not mark Moonglade opened", moonSnapNode == nil, moonSnapNode and tostring(moonSnapNode.name))
check("issue22 IF-Moonglade still finds a route", rMoon.ok == true and rMoon.status == "ok", tostring(rMoon.status) .. " " .. tostring(rMoon.message))
check("issue22 does not fly Auberdine to Moonglade", not fliesAuberdineToMoonglade(rMoon), textMoon)
check("issue22 may use a recorded boat or land connection", hasMode(modesMoon, "boat") or hasMode(modesMoon, "zeppelin") or hasMode(modesMoon, "walk") or hasMode(modesMoon, "ride"), table.concat(modesMoon, ","))

print("----")
if failed > 0 then
    print("FAILED " .. failed)
    os.exit(1)
else
    print("ALL PASSED")
end
