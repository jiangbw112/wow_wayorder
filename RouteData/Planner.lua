-- Wayorder route planner (finalized RouteRequest / RouteResult).
-- Uses transport-v0.1 static pack plus optional C_TaxiMap discovery.
-- Does not invent flight/boat/zeppelin/tram/portal travel seconds.
-- Lua 5.1 compatible. No movement or travel-execution APIs.
local addonName, addon = ...
local Planner = {}
addon.Planner = Planner

local SOFT_LIMIT = 8
local HARD_LIMIT = 12
local WALK_SPEED = 7.0
local RIDE_SPEED_60 = 7.0 * 1.6
local RIDE_SPEED_100 = 14.0
local DEFAULT_ZONE_YARDS = 4000
local UNTIMED_BOARD = 45
local UNTIMED_RANK_SPEED = 22
local DEFAULT_SOFT_PVP = 180
local ARRIVE_EPS = 0.04
local ARRIVE_EPS_SQ = ARRIVE_EPS * ARRIVE_EPS
-- Same-map "already in this town" radius (0-1 map units). Wider than ARRIVE_EPS
-- so a player already in Booty Bay is treated as local, but Grom'gol is not.
local LOCAL_TOWN_EPS = 0.15
-- Classic hearthstone cast time is public knowledge (~10 seconds). Used only
-- as an internal ranking cost. Loading-screen time is not invented and is
-- never copied into estSeconds / totalEstSeconds.
local HEARTH_CAST_SECONDS = 10
-- A stop is a cost-increase detour when adding it back to the remaining
-- tour raises internal cost by at least this fraction of the remaining tour.
-- See EvaluateDetours: the 20% threshold is unchanged; a uniqueness guard
-- prevents every stop on an even short tour from being flagged.
local DETOUR_COST_RATIO = 0.20
-- Coarse cross-zone land fallback: several default-zone widths at ground
-- speed, used only as an internal ranking weight (never copied to estSeconds).
-- Kept above a typical untimed flight hop so discovered flights stay preferred
-- on the fastest profile.
local CROSS_ZONE_WALK_ZONES = 3
-- Cheaper than a last-resort direct ride: used only to reach a same-continent
-- transit node (flight/dock/portal) when the official graph is still disconnected.
-- Feeder + an untimed flight hop must stay cheaper than a direct cross-zone ride.
local TRANSIT_FEEDER_ZONES = 1
-- Additional default-zone widths charged for each extra zone hop after the
-- first, so a closer landing (Ratchet) is cheaper than a long ride from a
-- farther one (Theramore). The first hop stays at TRANSIT_FEEDER_ZONES so
-- "walk to a nearby flight point, then fly" remains cheaper than a direct
-- CROSS_ZONE_WALK_ZONES ride.
local FEEDER_EXTRA_HOP_ZONES = 2
-- Cross-map land ranking uses only hop-count zone widths. Do not subtract
-- local 0..1 coordinates from two different maps (they are not a shared
-- world space). Same-map legs still use YardDistance01. Internal ranking
-- only; never copied to estSeconds.

local mapInfoOverride = {}
local zoneToMapId = {}
-- Name-only fallback from LearnMapName. Never used when C_Map can answer,
-- and never stored in mapInfoOverride (a shell would skip world size / parent).
local mapNameFallback = {}
local discoveredNameOverride = nil -- set of node ids for tests
-- Filled when the adjacency table is loaded; used earlier for pack name aliases.
local zoneCanonLookup = nil
local ZoneHops
local ZonePath
local ZoneNameOfPlace
local ResolveNodeMapId

local function CanonZoneName(name)
    if type(name) ~= "string" or name == "" then
        return nil
    end
    local key = string.lower(name)
    if zoneCanonLookup then
        return zoneCanonLookup[name] or zoneCanonLookup[key] or key
    end
    return key
end

local function ZoneNameEquals(a, b)
    if type(a) ~= "string" or type(b) ~= "string" or a == "" or b == "" then
        return false
    end
    if string.lower(a) == string.lower(b) then
        return true
    end
    local ca, cb = CanonZoneName(a), CanonZoneName(b)
    return ca ~= nil and cb ~= nil and ca == cb
end

-- Observed on the open taxi map; not pinned with live dumpids. Used only
-- to ignore already-polluted mapIdByZoneName entries that stored these
-- unreliable frames. Not a product fact: do not treat them as Riverglades
-- or any other named zone, and do not write them into the transport pack
-- or test zone bindings as Forever facts.
local UNRELIABLE_TAXI_FRAME_MAP_IDS = {
    [2548] = true,
    [2652] = true,
}

-- Same "place, zone" / "地名，区域" rule as Taxi.StripFlightZoneSuffix.
-- Planner tests load this file without Taxi.lua, so the helper is local.
-- Lua 5.1 character classes are byte-wise, so a class such as [^，]
-- treats any UTF-8 byte of U+FF0C (EF BC 8C) as a terminator and fails
-- on names like 瑟银哨塔，灼热峡谷. Find the last literal fullwidth "，"
-- or ASCII ", " instead of a multibyte character class.
local function LastLiteralIndex(s, lit)
    local found
    local from = 1
    while true do
        local i = s:find(lit, from, true)
        if not i then
            return found
        end
        found = i
        from = i + #lit
    end
end

local function StripFlightZoneSuffix(name)
    if type(name) ~= "string" then
        return nil
    end
    local s = name:gsub("^%s+", ""):gsub("%s+$", "")
    if s == "" then
        return s
    end
    local function splitAt(sep)
        local idx = LastLiteralIndex(s, sep)
        if not idx then
            return nil, nil
        end
        local place = s:sub(1, idx - 1):gsub("^%s+", ""):gsub("%s+$", "")
        local zone = s:sub(idx + #sep):gsub("^%s+", ""):gsub("%s+$", "")
        if place ~= "" and zone ~= "" then
            return place, zone
        end
        return nil, nil
    end
    local place, zone = splitAt("，")
    if not place then
        place, zone = splitAt(", ")
    end
    if place and zone then
        return place
    end
    return s
end

local function IsCompoundPlaceZoneName(name)
    if type(name) ~= "string" then
        return false
    end
    local trimmed = name:gsub("^%s+", ""):gsub("%s+$", "")
    local stripped = StripFlightZoneSuffix(name)
    return type(stripped) == "string" and stripped ~= "" and stripped ~= trimmed
end

local function FlightNameKey(name)
    local s = StripFlightZoneSuffix(name)
    if type(s) ~= "string" then
        return nil
    end
    s = s:gsub("^%s+", ""):gsub("%s+$", "")
    if s == "" then
        return nil
    end
    return string.lower(s)
end

local function IsUnreliableTaxiFrameMapId(mapId)
    return mapId ~= nil and UNRELIABLE_TAXI_FRAME_MAP_IDS[mapId] == true
end

local function IndexMapName(mapId, name)
    if mapId == nil or type(name) ~= "string" or name == "" then
        return
    end
    if IsCompoundPlaceZoneName(name) or IsUnreliableTaxiFrameMapId(mapId) then
        return
    end
    zoneToMapId[string.lower(name)] = mapId
end

function Planner.SetMapInfo(mapId, info)
    mapInfoOverride[mapId] = info
    if info then
        IndexMapName(mapId, info.zone)
        IndexMapName(mapId, info.zoneCN)
        IndexMapName(mapId, info.name)
    end
end

function Planner.ClearMapInfo()
    mapInfoOverride = {}
    zoneToMapId = {}
    mapNameFallback = {}
end

function Planner.LearnMapName(mapId, name)
    -- Only maintain the name index. Do not write a {mapId,name,zone} shell
    -- into mapInfoOverride: ResolveMap would then skip C_Map.GetMapWorldSize
    -- and the parent-chain continent walk, leaving zones with no static
    -- nodes (Elwynn, Dun Morogh, Durotar, Mulgore, ...) without a continent
    -- or a real map size.
    IndexMapName(mapId, name)
    if mapId and name and not mapNameFallback[mapId] then
        mapNameFallback[mapId] = { mapId = mapId, name = name, zone = name }
    end
end

function Planner.ResolveZoneMapId(name)
    if type(name) ~= "string" or name == "" then
        return nil
    end
    -- Compound flight labels are not zone names. Ignore already-polluted
    -- keys; do not invent a binding and do not clear correct zone names.
    if IsCompoundPlaceZoneName(name) then
        return nil
    end
    local key = string.lower(name)
    if zoneToMapId[key] then
        return zoneToMapId[key]
    end
    if WayorderDB and type(WayorderDB.mapIdByZoneName) == "table" then
        local id = WayorderDB.mapIdByZoneName[key] or WayorderDB.mapIdByZoneName[name]
        if id and not IsUnreliableTaxiFrameMapId(id) then
            return id
        end
    end
    for id, info in pairs(mapInfoOverride) do
        if string.lower(info.zone or "") == key
            or string.lower(info.zoneCN or "") == key
            or string.lower(info.name or "") == key then
            return id
        end
    end
    return nil
end

function Planner.SetDiscoveredNodeIds(ids)
    if ids == nil then
        discoveredNameOverride = nil
        return
    end
    discoveredNameOverride = {}
    for i = 1, #ids do
        discoveredNameOverride[ids[i]] = true
    end
end

-- Route-team test hook: zone/name -> uiMapID bindings (not Forever facts).
function Planner.SetTestZoneMaps(nameToMapId)
    if not nameToMapId then
        return
    end
    local byId = {}
    local name, mapId
    for name, mapId in pairs(nameToMapId) do
        if mapId then
            local info = byId[mapId] or { mapId = mapId }
            -- Heuristic: CJK in the first UTF-8 byte range for Chinese labels.
            local b1 = string.byte(name, 1)
            if b1 and b1 >= 228 then
                info.zoneCN = info.zoneCN or name
            else
                info.zone = info.zone or name
            end
            info.name = info.zone or info.name or name
            -- Continents used by the v0.1 pack, derived from zone names in the pack.
            local z = string.lower(name)
            if string.find(z, "kalimdor", 1, true) or string.find(z, "卡利姆多", 1, true)
                or string.find(z, "darnassus", 1, true) or string.find(z, "达纳苏斯", 1, true)
                or string.find(z, "teldrassil", 1, true) or string.find(z, "泰达希尔", 1, true)
                or string.find(z, "darkshore", 1, true) or string.find(z, "黑海岸", 1, true)
                or string.find(z, "tanaris", 1, true) or string.find(z, "塔纳利斯", 1, true)
                or string.find(z, "orgrimmar", 1, true) or string.find(z, "奥格瑞玛", 1, true)
                or string.find(z, "thunder bluff", 1, true) or string.find(z, "雷霆崖", 1, true)
                or string.find(z, "mulgore", 1, true) or string.find(z, "durotar", 1, true)
                or string.find(z, "barrens", 1, true) or string.find(z, "ashenvale", 1, true)
                or string.find(z, "desolace", 1, true) or string.find(z, "feralas", 1, true)
                or string.find(z, "moonglade", 1, true) or string.find(z, "winterspring", 1, true)
                or string.find(z, "silithus", 1, true) or string.find(z, "ungoro", 1, true)
                or string.find(z, "dustwallow", 1, true) or string.find(z, "azshara", 1, true)
                or string.find(z, "felwood", 1, true) or string.find(z, "stonetalon", 1, true)
                or string.find(z, "thousand needles", 1, true) then
                info.continent = "kalimdor"
            else
                info.continent = info.continent or "eastern_kingdoms"
            end
            byId[mapId] = info
        end
    end
    local id, info
    for id, info in pairs(byId) do
        Planner.SetMapInfo(id, info)
    end
end

local function Data()
    return addon.Transport or addon.TransportData
end

local function lower(s)
    if not s then
        return nil
    end
    return string.lower(s)
end

-- Continent from the transport pack's zone / zoneCN, not from C_Map parent names.
local packContinentByZone = nil

local function IndexPackContinents()
    if packContinentByZone then
        return packContinentByZone
    end
    packContinentByZone = {}
    local pack = Data()
    if not pack or not pack.nodes then
        return packContinentByZone
    end
    local i
    for i = 1, #pack.nodes do
        local n = pack.nodes[i]
        if n.continent then
            local names = { n.zone, n.zoneCN }
            local k
            for k = 1, #names do
                if names[k] and names[k] ~= "" then
                    packContinentByZone[lower(names[k])] = n.continent
                    local canon = CanonZoneName(names[k])
                    if canon then
                        packContinentByZone[canon] = n.continent
                    end
                end
            end
        end
    end
    return packContinentByZone
end

local function ContinentFromPackName(name)
    if type(name) ~= "string" or name == "" then
        return nil
    end
    local idx = IndexPackContinents()
    local hit = idx[lower(name)]
    if hit then
        return hit
    end
    local canon = CanonZoneName(name)
    if canon and canon ~= lower(name) then
        return idx[canon]
    end
    return nil
end

local function confRank(c)
    if c == "official" then
        return 1
    end
    if c == "client" then
        return 2
    end
    return 3
end

local function worstConf(a, b)
    if confRank(a or "provisional") >= confRank(b or "provisional") then
        return a or "provisional"
    end
    return b or "provisional"
end

local function Warn(kind, text)
    return { kind = kind, severity = "warn", text = text }
end

local function GroundSpeed(level)
    level = tonumber(level) or 1
    if level >= 60 then
        return RIDE_SPEED_100, "ride"
    end
    if level >= 40 then
        return RIDE_SPEED_60, "ride"
    end
    return WALK_SPEED, "walk"
end

local function CopyWarnings(list)
    local out = {}
    if not list then
        return out
    end
    local i
    for i = 1, #list do
        out[i] = { kind = list[i].kind, severity = list[i].severity or "warn", text = list[i].text }
    end
    return out
end

local function AppendWarn(list, kind, text)
    local i
    for i = 1, #list do
        if list[i].kind == kind and list[i].text == text then
            return
        end
    end
    list[#list + 1] = Warn(kind, text)
end

function Planner.ResolveMap(mapId)
    if mapId ~= nil and mapInfoOverride[mapId] then
        return mapInfoOverride[mapId]
    end
    if mapId ~= nil and C_Map then
        local info = {}
        local got = false
        if C_Map.GetMapInfo then
            local mi = C_Map.GetMapInfo(mapId)
            if mi then
                info.zone = mi.name
                info.name = mi.name
                info.mapType = mi.mapType
                info.parent = mi.parentMapID
                got = true
            end
        end
        if C_Map.GetMapWorldSize then
            local w, h = C_Map.GetMapWorldSize(mapId)
            if addon.Util and addon.Util.IsReadable and addon.Util.IsReadable(w) then
                info.widthYards = w
                info.heightYards = h
                got = true
            elseif type(w) == "number" and type(h) == "number" then
                info.widthYards = w
                info.heightYards = h
                got = true
            end
        end
        -- Climb parents to guess continent when possible.
        if C_Map.GetMapInfo and info.parent then
            local pid = info.parent
            local guard = 0
            while pid and guard < 8 do
                guard = guard + 1
                local p = C_Map.GetMapInfo(pid)
                if not p then
                    break
                end
                local n = lower(p.name or "")
                if n == "eastern kingdoms" or n == "东部王国" then
                    info.continent = "eastern_kingdoms"
                    got = true
                    break
                end
                if n == "kalimdor" or n == "卡利姆多" then
                    info.continent = "kalimdor"
                    got = true
                    break
                end
                pid = p.parentMapID
            end
        end
        -- Prefer the static pack's zone/zoneCN -> continent (e.g. 灰谷 / Ashenvale
        -- is kalimdor). Do not rely only on C_Map parent map names.
        local packC = ContinentFromPackName(info.zone)
            or ContinentFromPackName(info.zoneCN)
            or ContinentFromPackName(info.name)
        if packC then
            info.continent = packC
            got = true
        end
        if got then
            return info
        end
    end
    if mapId ~= nil and mapNameFallback[mapId] then
        return mapNameFallback[mapId]
    end
    return nil
end

local function IndexData()
    local pack = Data()
    local byId = {}
    local byZone = {}
    local i
    for i = 1, #pack.nodes do
        local n = pack.nodes[i]
        byId[n.id] = n
        local keys = { lower(n.zone), lower(n.zoneCN) }
        local cz = CanonZoneName(n.zone)
        local czCN = CanonZoneName(n.zoneCN)
        if cz then
            keys[#keys + 1] = cz
        end
        if czCN then
            keys[#keys + 1] = czCN
        end
        local k
        for k = 1, #keys do
            if keys[k] then
                byZone[keys[k]] = byZone[keys[k]] or {}
                byZone[keys[k]][#byZone[keys[k]] + 1] = n
            end
        end
    end
    return pack, byId, byZone
end

local function MapMatchesNode(resolved, node)
    if not resolved then
        return false
    end
    local names = { lower(resolved.zone), lower(resolved.zoneCN), lower(resolved.name) }
    local targets = { lower(node.zone), lower(node.zoneCN) }
    local i, j
    for i = 1, #names do
        if names[i] then
            for j = 1, #targets do
                if targets[j] and ZoneNameEquals(names[i], targets[j]) then
                    return true
                end
            end
        end
    end
    return false
end

local function NodesInMap(mapId, byZone, byId)
    local resolved = Planner.ResolveMap(mapId)
    local out = {}
    local seen = {}
    if resolved then
        local keys = { lower(resolved.zone), lower(resolved.zoneCN), lower(resolved.name) }
        local k, i
        for k = 1, 3 do
            local canon = CanonZoneName(keys[k])
            if canon then
                keys[#keys + 1] = canon
            end
        end
        for k = 1, #keys do
            local list = keys[k] and byZone[keys[k]]
            if list then
                for i = 1, #list do
                    if not seen[list[i].id] then
                        seen[list[i].id] = true
                        out[#out + 1] = list[i]
                    end
                end
            end
        end
    end
    -- If zone names are unbound, still include static nodes whose uiMapID
    -- was already filled from the taxi snapshot (do not invent ids).
    if mapId ~= nil and byId then
        local id, n
        for id, n in pairs(byId) do
            if n and not seen[n.id] and ResolveNodeMapId(n) == mapId then
                seen[n.id] = true
                out[#out + 1] = n
            end
        end
    end
    return out, resolved
end

local function ZoneYards(resolved)
    local w = resolved and resolved.widthYards or DEFAULT_ZONE_YARDS
    local h = resolved and resolved.heightYards or DEFAULT_ZONE_YARDS
    local official = resolved and resolved.widthYards and resolved.heightYards
    return w, h, official
end

-- /way 0-100 -> C_Map 0-1
local function ToMap01(x)
    if x == nil then
        return nil
    end
    return x / 100
end

local function PlaceFromNode(node, mapId)
    return {
        id = node.id,
        mapId = mapId,
        x = ToMap01(node.x),
        y = ToMap01(node.y),
        label = node.nameCN or node.name,
    }
end

local function PlaceFromStop(stop)
    return {
        id = stop.id or "origin",
        mapId = stop.mapId,
        x = stop.x,
        y = stop.y,
        label = stop.label,
    }
end

local function SameFactionOrNeutral(edgeFaction, playerFaction)
    if not edgeFaction or edgeFaction == "neutral" then
        return true
    end
    return edgeFaction == playerFaction
end

local function IsHardAvoidNode(node, playerFaction, exceptionIds)
    if exceptionIds and exceptionIds[node.id] then
        return false
    end
    if node.hardAvoidFor and node.hardAvoidFor == playerFaction then
        -- enemy_capital / enemy_flight_point / enemy_guarded_outpost
        if node.capital or node.kind == "flight" or node.guarded then
            return true
        end
        -- guarded enemy docks/portals (e.g. Stormwind Harbor) are also blocked mid-route
        if (node.kind == "dock" or node.kind == "portal") and (node.guarded or node.capital) then
            return true
        end
    end
    if node.faction and node.faction ~= "neutral" and node.faction ~= playerFaction then
        -- enemy flight points, capitals, and guarded non-dock outposts
        if node.kind == "flight" or node.capital or (node.guarded and node.kind ~= "dock") then
            return true
        end
    end
    return false
end

local function DestinationWarning(node, playerFaction)
    if not node then
        return nil
    end
    if node.faction and node.faction ~= "neutral" and node.faction ~= playerFaction then
        if node.capital then
            return Warn("danger_zone", "目的地在敌对主城（" .. (node.nameCN or node.name) .. "），仍为你规划，请自行判断风险。")
        end
        if node.guarded then
            return Warn("hostile_nearby", "目的地附近有敌对守卫（" .. (node.nameCN or node.name) .. "）。")
        end
        if node.kind == "flight" then
            return Warn("hostile_nearby", "目的地是敌对飞点（" .. (node.nameCN or node.name) .. "）。")
        end
    end
    return nil
end

local function HasCoords(n)
    return n and type(n.x) == "number" and type(n.y) == "number"
end

local function PlacesClose(a, b)
    if not a or not b or a.mapId == nil or a.mapId ~= b.mapId then
        return false
    end
    if not HasCoords(a) or not HasCoords(b) then
        return false
    end
    local dx, dy = a.x - b.x, a.y - b.y
    return (dx * dx + dy * dy) <= ARRIVE_EPS_SQ
end

local function NearbyUndiscoveredFlight(place, byZone, byId, discovery)
    if not place or place.mapId == nil then
        return nil
    end
    local nodes = NodesInMap(place.mapId, byZone, byId)
    local i
    for i = 1, #nodes do
        local nd = nodes[i]
        if nd.kind == "flight" and HasCoords(nd) then
            local nPlace = PlaceFromNode(nd, place.mapId)
            if PlacesClose(place, nPlace) and (not discovery or discovery(nd.id) ~= "yes") then
                return nd
            end
        end
    end
    return nil
end

-- Direct same-map walks can skip the static flight-master node. If a stop
-- (or the origin) sits on an undiscovered flight master, still tell the
-- player they can walk there to learn it.
local function AnnotateLearnFlightWarnings(extra, segments, originPlace, stops, byZone, byId, discovery)
    local function note(place)
        local nd = NearbyUndiscoveredFlight(place, byZone, byId, discovery)
        if nd then
            AppendWarn(extra, "undiscovered_taxi", "此处飞行管理员尚未开通，可自行前往学习飞点；本次不会从这里安排飞行。")
            return true
        end
        return false
    end
    note(originPlace)
    local si, li
    for si = 1, #(stops or {}) do
        if note(PlaceFromStop(stops[si])) then
            for li = 1, #(segments or {}) do
                local seg = segments[li]
                if seg.toStopId == stops[si].id or seg.fromStopId == stops[si].id then
                    local j
                    for j = 1, #(seg.legs or {}) do
                        AppendWarn(seg.legs[j].warnings, "undiscovered_taxi", "此处飞行管理员尚未开通，可自行前往学习飞点；本次不会从这里安排飞行。")
                    end
                end
            end
        end
    end
end

local function YardDistance01(x1, y1, x2, y2, widthYards, heightYards)
    local dx = (x2 - x1) * widthYards
    local dy = (y2 - y1) * heightYards
    return math.sqrt(dx * dx + dy * dy)
end

local function BuildDiscovery(request, byId)
    -- Returns function(nodeId) -> "yes" | "no".
    -- Unknown is treated as not discovered: only confirmed flight points may
    -- be used for flight legs. Walking to an undiscovered flight master is
    -- still allowed elsewhere.
    -- The static pack does not contain C_TaxiMap numeric IDs, and this
    -- planner will not invent them. player.discoveredTaxiNodes alone cannot
    -- mark a pack node as opened; a taxi snapshot with node names (matched
    -- to pack name / nameCN) is required. Numeric IDs only confirm a
    -- snapshot node that already carries the same nodeID.
    if discoveredNameOverride then
        return function(id)
            if discoveredNameOverride[id] then
                return "yes"
            end
            return "no"
        end
    end
    local discoveredIds = {}
    if request.player and type(request.player.discoveredTaxiNodes) == "table" then
        local i, v
        for i, v in ipairs(request.player.discoveredTaxiNodes) do
            if v ~= nil then
                discoveredIds[v] = true
            end
        end
    end
    local byName = {}
    local function note(name, status)
        if not name or not status then
            return
        end
        -- Match pack name / nameCN after stripping a "place, zone" suffix
        -- so "冰风岗，西瘟疫之地" confirms 冰风岗 / Chillwind Camp.
        local key = FlightNameKey(name)
        if not key then
            return
        end
        if status == "yes" then
            byName[key] = "yes"
        elseif byName[key] ~= "yes" then
            byName[key] = "no"
        end
    end
    local snap = request._taxiSnapshot
    if snap and snap.nodes then
        local i
        for i = 1, #snap.nodes do
            local n = snap.nodes[i]
            local status
            if n.isUndiscovered == false then
                status = "yes"
            elseif n.isUndiscovered == true then
                status = "no"
            elseif n.nodeID and discoveredIds[n.nodeID] then
                status = "yes"
            end
            if status then
                note(n.name, status)
                note(n.nameCN, status)
            end
        end
    end
    return function(id)
        local node = byId[id]
        if not node then
            return "no"
        end
        local a = byName[FlightNameKey(node.name)]
        local b = byName[FlightNameKey(node.nameCN)]
        if a == "yes" or b == "yes" then
            return "yes"
        end
        return "no"
    end
end

local function NewGraph()
    return { adj = {}, nodes = {} }
end

local function EnsureGNode(graph, id, meta)
    if not graph.nodes[id] then
        graph.nodes[id] = meta or { id = id }
        graph.adj[id] = {}
    elseif meta then
        -- ConnectVirtual / AddEdge may create a node before FillStaticEdges
        -- attaches kind and the pack node. Fill in missing metadata only.
        local existing = graph.nodes[id]
        if meta.kind and existing.kind == nil then
            existing.kind = meta.kind
        end
        if meta.node and existing.node == nil then
            existing.node = meta.node
        end
        if meta.place and existing.place == nil then
            existing.place = meta.place
        end
    end
    return graph.nodes[id]
end

local function AddEdge(graph, fromId, toId, edge)
    EnsureGNode(graph, fromId)
    EnsureGNode(graph, toId)
    graph.adj[fromId][#graph.adj[fromId] + 1] = { to = toId, edge = edge }
end

local function TransportRankWeight(fromNode, toNode, resolvedFrom, resolvedTo, mode)
    -- Internal ranking only; never copied to estSeconds.
    local x1, y1, x2, y2 = ToMap01(fromNode and fromNode.x), ToMap01(fromNode and fromNode.y), ToMap01(toNode and toNode.x), ToMap01(toNode and toNode.y)
    if x1 and y1 and x2 and y2 and fromNode and toNode and ZoneNameEquals(fromNode.zone, toNode.zone) then
        local w, h = ZoneYards(resolvedFrom or resolvedTo or {})
        local yards = YardDistance01(x1, y1, x2, y2, w, h)
        return UNTIMED_BOARD + yards / UNTIMED_RANK_SPEED
    end
    -- Cross-zone untimed rank: differentiate portal / tram / flight / boat
    -- and land distance (ZoneHops). Do not invent travel seconds.
    local hops = ZoneHops(fromNode and (fromNode.zone or fromNode.zoneCN), toNode and (toNode.zone or toNode.zoneCN))
    -- portal / tram are direct shortcuts; do not inflate them with overland
    -- ZoneHops (Stormwind↔Ironforge is 8 land hops). Internal rank only.
    -- Pack direct flights are already a single hop too: overland ZoneHops
    -- would make Ironforge→Aerie Peak (5) beat Ironforge→Chillwind Camp (6)
    -- even when Chillwind is the closer landing. Flatten hopPart for
    -- untimed flights; do not invent estSeconds.
    local hopPart
    if mode == "portal" then
        hopPart = 0
    elseif mode == "tram" then
        hopPart = 25
    elseif mode == "flight" then
        hopPart = 30
    elseif hops == nil then
        hopPart = 90
    elseif hops <= 0 then
        hopPart = 20
    else
        hopPart = 30 + hops * 20
    end
    local modePart = 40
    if mode == "portal" then
        modePart = 0
    elseif mode == "tram" then
        modePart = 15
    elseif mode == "flight" then
        modePart = 30
    elseif mode == "boat" or mode == "zeppelin" then
        modePart = 55
    end
    return UNTIMED_BOARD + hopPart + modePart
end

local function MakeWalkEdge(fromPlace, toPlace, resolved, level, confidence)
    local speed, mode = GroundSpeed(level)
    local w, h, hasSize = ZoneYards(resolved or {})
    local est = nil
    if fromPlace.x and fromPlace.y and toPlace.x and toPlace.y then
        local yards = YardDistance01(fromPlace.x, fromPlace.y, toPlace.x, toPlace.y, w, h)
        est = yards / speed
    end
    local conf = confidence or (hasSize and "client" or "provisional")
    local warnings = {}
    if est == nil then
        AppendWarn(warnings, "untimed", "这段步行/骑乘没有可用计时。")
    elseif not hasSize then
        conf = "provisional"
        AppendWarn(warnings, "low_confidence", "地图尺寸未回填，步行时间按粗略默认距离估算。")
    end
    local labelTo = toPlace.label or "目的地"
    local instruction
    if mode == "ride" then
        instruction = "骑乘前往" .. labelTo
    else
        instruction = "步行前往" .. labelTo
    end
    local weight
    if est ~= nil then
        weight = est
    else
        weight = UNTIMED_BOARD + 30
    end
    return {
        mode = mode,
        from = fromPlace,
        to = toPlace,
        instruction = instruction,
        estSeconds = est,
        goldCost = "unknown",
        confidence = conf,
        requiresDiscovered = false,
        oneWay = false,
        warnings = warnings,
        _weight = weight,
    }
end

local function ModeVerb(mode)
    if mode == "boat" then
        return "乘船"
    end
    if mode == "zeppelin" then
        return "乘飞艇"
    end
    if mode == "tram" then
        return "乘坐矿道地铁"
    end
    if mode == "portal" then
        return "进入传送门"
    end
    if mode == "flight" then
        return "乘飞往"
    end
    if mode == "ride" then
        return "骑乘前往"
    end
    if mode == "hearth" then
        return "使用炉石返回"
    end
    return "前往"
end

local function MakeTransportEdge(fromNode, toNode, spec, mapFrom, mapTo, discovery, profile, request)
    local fromPlace = PlaceFromNode(fromNode, mapFrom)
    local toPlace = PlaceFromNode(toNode, mapTo)
    local fromLabel = fromNode.nameCN or fromNode.name
    local toLabel = toNode.nameCN or toNode.name
    local mode = spec.mode
    local instruction
    if mode == "flight" then
        instruction = "在" .. fromLabel .. "乘飞往" .. toLabel
    else
        instruction = "在" .. fromLabel .. ModeVerb(mode) .. "前往" .. toLabel
    end
    local warnings = {}
    local est = spec.estSeconds -- may be nil; do not invent
    if est == nil then
        AppendWarn(warnings, "untimed", "该" .. (mode == "flight" and "飞行" or "交通") .. "路段没有收录旅行时间，不虚构秒数。")
    end
    if spec.confidence == "provisional" then
        AppendWarn(warnings, "low_confidence", "该路段信心度为暂定，请以游戏内为准。")
    end
    local gold = "unknown"
    if spec._forwardGold ~= nil then
        gold = spec._forwardGold
    elseif spec.goldCostCopper ~= nil then
        gold = spec.goldCostCopper
    end
    if spec.requiresDiscovered then
        local a = discovery(fromNode.id)
        local b = discovery(toNode.id)
        -- Only confirmed discovered nodes may be flown. Unknown == not opened.
        if a ~= "yes" or b ~= "yes" then
            return nil
        end
    end
    local weight
    if est ~= nil then
        weight = est
    else
        weight = TransportRankWeight(fromNode, toNode, Planner.ResolveMap(mapFrom), Planner.ResolveMap(mapTo), mode)
    end
    -- transferPenalty is applied in Dijkstra on actual mode switches, not
    -- on every transit hop (consecutive flights are one takeoff).
    if profile.boatPenalty and (mode == "boat" or mode == "zeppelin") then
        weight = weight + profile.boatPenalty
    end
    return {
        mode = mode,
        from = fromPlace,
        to = toPlace,
        instruction = instruction,
        estSeconds = est,
        goldCost = gold,
        confidence = spec.confidence or "client",
        requiresDiscovered = not not spec.requiresDiscovered,
        oneWay = not not spec.oneWay,
        stayAboard = nil,
        stayAboardHint = spec.stayAboardHint,
        cycleId = spec._cycleId,
        warnings = warnings,
        _weight = weight,
        _fromNodeId = fromNode.id,
        _toNodeId = toNode.id,
        -- Internal only; used to keep same-continent connecting flights
        -- as one boarding. Not a 0.1 public field.
        _fromContinent = fromNode.continent,
        _toContinent = toNode.continent,
    }
end

local CONTESTED_ZONE_CANON = {
    ["stranglethorn vale"] = true,
    ["hillsbrad foothills"] = true,
    ["tanaris"] = true,
    ["searing gorge"] = true,
    ["eastern plaguelands"] = true,
}

local function IsContestedNode(node)
    if not node then
        return false
    end
    local c = CanonZoneName(node.zone) or CanonZoneName(node.zoneCN)
    return c ~= nil and CONTESTED_ZONE_CANON[c] == true
end

local function ApplyHostileWeight(edge, toNode, playerFaction, profile, request)
    if not toNode then
        return
    end
    local soft = (request.player.ruleSet == "pvp" or request.player.ruleSet == "rp-pvp" or request.player.avoidHostilePlayers)
    local penalty = 0
    if profile.hostilePenalty and profile.hostilePenalty > 0 then
        if toNode.faction and toNode.faction ~= "neutral" and toNode.faction ~= playerFaction then
            penalty = penalty + profile.hostilePenalty
            AppendWarn(edge.warnings, "danger_zone", "这条备选尽量绕开敌对区域，但仍可能经过风险地带。")
        end
        -- Soft contested / free-for-all hubs: only affect profile comparison
        -- (avoid_hostile vs others). Do not invent automatic reroutes, and
        -- do not relax hard-avoid of enemy capitals, flight points, or guards.
        if IsContestedNode(toNode) then
            penalty = penalty + math.floor(profile.hostilePenalty * 0.45)
            AppendWarn(edge.warnings, "danger_zone", "这条备选尽量绕开争夺区或中立混战枢纽，但仍可能经过风险地带。")
        end
    elseif soft then
        if toNode.faction and toNode.faction ~= "neutral" and toNode.faction ~= playerFaction then
            penalty = penalty + DEFAULT_SOFT_PVP
            AppendWarn(edge.warnings, "pvp_zone", "当前规则集或选项要求躲开敌对玩家，经过该区域有额外风险。")
        end
        if IsContestedNode(toNode) then
            penalty = penalty + DEFAULT_SOFT_PVP
            AppendWarn(edge.warnings, "pvp_zone", "当前规则集或选项要求躲开敌对玩家，经过该争夺区有额外风险。")
        end
    end
    edge._weight = (edge._weight or 0) + penalty
end

local CYCLE_ID = "loop:auberdine_menethil_southshore"

-- Continue in same file: place points, fill edges, dijkstra, tsp, result.
function Planner._DebugConstants()
    return { soft = SOFT_LIMIT, hard = HARD_LIMIT }
end

Planner.SOFT_LIMIT = SOFT_LIMIT
Planner.HARD_LIMIT = HARD_LIMIT

-- The rest is attached below via the main Plan function in this file.

local function emptyResult(status, reason, message, stopCount, extra)
    local reasonCode
    if status == "empty" then
        reasonCode = "NO_STOPS"
    elseif status == "over_cap" then
        reasonCode = "STOP_LIMIT_EXCEEDED"
    elseif reason == "missing_coords" then
        reasonCode = "MISSING_COORDS"
    elseif reason == "no_path" then
        reasonCode = "NO_PATH"
    elseif reason == "hostile_block" then
        reasonCode = "HOSTILE_BLOCK"
    elseif reason == "NO_PLAYER_POSITION" then
        reasonCode = "NO_PLAYER_POSITION"
        reason = nil
    else
        reasonCode = reason
    end
    local r = {
        contractVersion = (addon.CONTRACT_VERSION or "0.1"),
        dataVersion = "0.1.0",
        status = status,
        ok = false,
        reason = reasonCode,
        message = message or "",
        defaultStopLimit = SOFT_LIMIT,
        hardStopLimit = HARD_LIMIT,
        stopCount = stopCount or 0,
        orderExact = true,
        infeasibleReason = reason,
        infeasibleMessage = message,
        requestStopIds = {},
        missingCoords = {},
        visitOrder = {},
        segments = {},
        legs = {},
        totalEstSeconds = nil,
        warnings = {},
        detourStops = {},
        currentLegIndex = 1,
    }
    if extra then
        local k, v
        for k, v in pairs(extra) do
            r[k] = v
        end
    end
    return r
end

local function CopyPlace(p)
    if not p then
        return nil
    end
    return { id = p.id, mapId = p.mapId, x = p.x, y = p.y, label = p.label }
end

local function CopyLeg(leg, stayAboard, disembarkLabel)
    local w = CopyWarnings(leg.warnings)
    local out = {
        mode = leg.mode,
        from = CopyPlace(leg.from),
        to = CopyPlace(leg.to),
        instruction = leg.instruction,
        estSeconds = leg.estSeconds,
        goldCost = leg.goldCost,
        confidence = leg.confidence,
        requiresDiscovered = not not leg.requiresDiscovered,
        oneWay = not not leg.oneWay,
        cycleId = leg.cycleId,
        stayAboardHint = leg.stayAboardHint,
        warnings = w,
        -- Internal only; stripped after AnnotateLandViaInstructions.
        _fromZone = leg._fromZone,
        _toZone = leg._toZone,
    }
    if stayAboard or leg.stayAboard then
        out.stayAboard = true
        if stayAboard then
            -- Look-ahead supplies the true disembark label when the next
            -- dock is only an intermediate stop on a one-way cycle.
            local label = disembarkLabel
            if not label or label == "" then
                label = (leg.to and (leg.to.label or "")) or "下一码头"
            end
            out.instruction = "留在船上，下一站在" .. label .. "再下船"
            AppendWarn(out.warnings, "stay_aboard", "这是单向循环航线，请留在船上多坐一站。")
        end
    end
    -- pathPoints intentionally omitted (v0.1 data does not provide them).
    return out
end

local function IsOfficialTransitMode(mode)
    return mode == "flight" or mode == "boat" or mode == "zeppelin"
        or mode == "tram" or mode == "portal"
end

local function IsGroundMode(mode)
    return mode == nil or mode == "walk" or mode == "ride"
end

-- How the path arrived at the current node. Used to forbid splicing a
-- Phase 2 feeder walk with ordinary ground at a transit node without
-- boarding official transit ("ride to Stormwind, then ride to Darkshire").
local function ArrivalKind(edge)
    if not edge then
        return "start"
    end
    if IsOfficialTransitMode(edge.mode) then
        return "transit"
    end
    if edge._feederWalk then
        return "feeder"
    end
    if IsGroundMode(edge.mode) then
        return "ground"
    end
    return "other"
end

-- A static transit node (flight/dock/portal/tram station). ConnectVirtual
-- may create the node before FillStaticEdges attaches kind="static"; official
-- transit edges still identify it. Virtuals are never treated as transit.
local function IsStaticTransitGraphNode(graph, nodeId)
    local meta = graph and graph.nodes and graph.nodes[nodeId]
    if meta and meta.kind == "virtual" then
        return false
    end
    if meta and meta.kind == "static" then
        return true
    end
    local adj = graph and graph.adj and graph.adj[nodeId] or {}
    local i
    for i = 1, #adj do
        if IsOfficialTransitMode(adj[i].edge and adj[i].edge.mode) then
            return true
        end
    end
    return false
end

-- Transit nodes the source can already reach by ordinary ground (same-map
-- walk, not a Phase 2 feeder and not official transit). A later tram/boat
-- cycle must not "launder" arrival kind to unlock a feeder from these nodes.
local function GroundLockedTransitFrom(graph, src)
    local locked = {}
    if not graph or not src then
        return locked
    end
    local q, head, seen = { src }, 1, { [src] = true }
    while head <= #q do
        local cur = q[head]
        head = head + 1
        if IsStaticTransitGraphNode(graph, cur) and cur ~= src then
            locked[cur] = true
        end
        local adj, i = graph.adj[cur] or {}, nil
        for i = 1, #adj do
            local item = adj[i]
            local edge = item.edge
            if edge and IsGroundMode(edge.mode) and not edge._feederWalk
                and not IsOfficialTransitMode(edge.mode) and not seen[item.to] then
                seen[item.to] = true
                q[#q + 1] = item.to
            end
        end
    end
    if IsStaticTransitGraphNode(graph, src) then
        -- Origin itself is a virtual key; if it coincides with a transit
        -- node id, lock it too. Normally src is origin/stop virtual.
        locked[src] = true
    end
    return locked
end

-- arrivedKind is how we reached nodeId. locked is GroundLockedTransitFrom
-- for this search source.
-- 1. After a Phase 2 feeder walk, the next edge must be official transit,
--    or a short adjacent (1 zone-width) feeder into a city followed by a
--    same-map last mile to a virtual (Dun Morogh → Ironforge → 大锻炉).
--    A longer feeder plus a same-map last mile (Duskwood → Stormwind FP
--    → cathedral, 3 zone widths) would undercut Phase 3 and is blocked.
--    A legal last mile after flight, boat, or tram arrives as "transit".
--    If this node is already the destination, the search stops.
-- 2. After ordinary ground into a static transit node, a feeder walk may
--    not continue through that node without boarding official transit.
--    Virtuals may still take a feeder out to a transit node.
-- 3. A later official-transit return (e.g. tram to Ironforge and back)
--    must not "launder" arrival kind to unlock a feeder from a transit
--    node the source can already walk to.
-- 4. The same return must not unlock a last-mile walk/ride either.
--    Phase 3 keeps a CROSS_ZONE_WALK_ZONES floor so official transit
--    stays preferred; a tram or boat loop is therefore cheaper than
--    direct land and would win if a feeder arrival plus a return trip
--    could then walk to the destination. TransitLaunderGroundBlocked
--    compares costs: a later, more expensive transit arrival at a node
--    already reached by feeder or ordinary ground cannot take a ground
--    next edge. A cheaper official arrival (flight/tram/boat that beat
--    the feeder) still allows the legal last mile.

-- True when nextEdge is a same-map walk/ride from a transit node to a
-- virtual stop (the in-city last mile).
local function IsSameMapVirtualLastMile(graph, nextEdge, nextNodeId)
    if not nextEdge or not IsGroundMode(nextEdge.mode) then
        return false
    end
    local toMeta = graph and graph.nodes and nextNodeId and graph.nodes[nextNodeId]
    if not (toMeta and toMeta.kind == "virtual") then
        return false
    end
    local fromMap = nextEdge.from and nextEdge.from.mapId
    local toMap = nextEdge.to and nextEdge.to.mapId
    return fromMap ~= nil and fromMap == toMap
end

local function FeederSplicingBlocked(graph, nodeId, arrivedKind, nextEdge, locked, nextNodeId, prevEdge)
    if not nextEdge then
        return false
    end
    if nextEdge._feederWalk and locked and locked[nodeId] then
        return true
    end
    if arrivedKind == "feeder" then
        if IsOfficialTransitMode(nextEdge.mode) then
            return false
        end
        if IsGroundMode(nextEdge.mode) then
            -- Narrow exception: adjacent 1-width feeder + same-map last mile.
            -- Literal "block every ground edge after a feeder" would also
            -- drop Dun Morogh → Ironforge → 大锻炉 onto a Phase 3 floor
            -- that no longer names 铁炉堡, and would send Duskwood through
            -- a tram loop unless TransitLaunderGroundBlocked is also on.
            if prevEdge and prevEdge._feederWalk
                and (prevEdge._feederZones or 0) <= TRANSIT_FEEDER_ZONES
                and IsSameMapVirtualLastMile(graph, nextEdge, nextNodeId) then
                return false
            end
            return true
        end
        return false
    end
    if arrivedKind == "ground" and nextEdge._feederWalk then
        return IsStaticTransitGraphNode(graph, nodeId)
    end
    return false
end

-- arrivedKind is "transit" at nodeId, cost is the cost of this arrival,
-- and bestNonTransitCost[nodeId] is the best feeder/ground arrival found
-- so far. If a cheaper or equal non-transit arrival already exists, this
-- official-transit visit is a laundering loop, not a useful landing, and
-- a further walk/ride must not continue. A cheaper official arrival still
-- allows the last mile (flight into Chillwind, tram into Stormwind).
local function TransitLaunderGroundBlocked(arrivedKind, nextEdge, nodeId, bestNonTransitCost, currentCost)
    if arrivedKind ~= "transit" or not nextEdge or not IsGroundMode(nextEdge.mode) then
        return false
    end
    local prior = bestNonTransitCost and nodeId and bestNonTransitCost[nodeId]
    if prior == nil or currentCost == nil then
        return false
    end
    return prior <= currentCost
end

-- Defined below (after FlightContinent); forward-declared so TransferExtra
-- uses the same same-continent connecting-flight rule as the board waiver.
local SameContinentConnectingFlights

local function TransferExtra(prevEdge, nextEdge, transferPenalty)
    local penalty = transferPenalty or 0
    if penalty <= 0 or not nextEdge then
        return 0
    end
    if IsGroundMode(nextEdge.mode) then
        return 0
    end
    if not prevEdge or IsGroundMode(prevEdge.mode) then
        return penalty
    end
    if SameContinentConnectingFlights(prevEdge, nextEdge) then
        return 0
    end
    if prevEdge.mode == "boat" and nextEdge.mode == "boat"
        and prevEdge.stayAboardHint and nextEdge.stayAboardHint
        and prevEdge.cycleId and prevEdge.cycleId == nextEdge.cycleId then
        return 0
    end
    return penalty
end

-- Consecutive same-continent flights are one boarding: the player clicks
-- the destination once at the flight master. Do not invent a direct pack
-- edge. Continent comes from the pack node, with a mapId fallback.
local function FlightContinent(edge, which)
    if not edge then
        return nil
    end
    if which == "from" then
        if edge._fromContinent then
            return edge._fromContinent
        end
        if edge.from and edge.from.mapId then
            return Planner.ContinentOfMap(edge.from.mapId)
        end
        return edge._toContinent
    end
    if edge._toContinent then
        return edge._toContinent
    end
    if edge.to and edge.to.mapId then
        return Planner.ContinentOfMap(edge.to.mapId)
    end
    return edge._fromContinent
end

function SameContinentConnectingFlights(prevEdge, nextEdge)
    if not prevEdge or not nextEdge then
        return false
    end
    if prevEdge.mode ~= "flight" or nextEdge.mode ~= "flight" then
        return false
    end
    local a = FlightContinent(prevEdge, "to") or FlightContinent(prevEdge, "from")
    local b = FlightContinent(nextEdge, "from") or FlightContinent(nextEdge, "to")
    if a and b and a ~= b then
        return false
    end
    return true
end

-- Waive the baked-in UNTIMED_BOARD on a continuing untimed flight hop of
-- the same boarding. Timed hops use estSeconds and have no board fee.
local function ConnectingFlightBoardWaiver(prevEdge, nextEdge)
    if not SameContinentConnectingFlights(prevEdge, nextEdge) then
        return 0
    end
    if nextEdge.estSeconds ~= nil then
        return 0
    end
    return UNTIMED_BOARD
end

local function StateKey(nodeId, coordless, mode, cycleId, transferPenalty, arrivedKind)
    local kind = arrivedKind or "start"
    if (transferPenalty or 0) <= 0 then
        -- fastest / avoid_hostile: no transfer cost, so do not split state
        -- by mode or cycleId. Arrival kind is still split so a cheaper
        -- ordinary-ground arrival cannot hide a legal feeder after transit.
        -- A flight arrival is still split from tram / boat / zeppelin
        -- arrivals: only a same-continent flight arrival waives the next
        -- untimed flight's UNTIMED_BOARD, so collapsing them would let a
        -- cheaper tram arrival hide the cheaper connecting flight.
        local fly = (mode == "flight") and "f" or ""
        return tostring(nodeId) .. "\1" .. (coordless and "1" or "0") .. "\1" .. kind .. fly
    end
    return tostring(nodeId) .. "\1" .. (coordless and "1" or "0") .. "\1" .. tostring(mode or "") .. "\1" .. tostring(cycleId or "") .. "\1" .. kind
end

-- Unweighted reachability. Also forbids virtual -> coordless -> virtual
-- pure walk chains (see ConnectVirtual), and Phase 2 feeder / ordinary
-- ground splices at transit nodes (see FeederSplicingBlocked).
local function ReachableFrom(graph, src)
    local reached = { [src] = true }
    if not graph or not src then
        return reached
    end
    local locked = GroundLockedTransitFrom(graph, src)
    local q, head = { { id = src, coordless = false, arrivedKind = "start", edge = nil } }, 1
    local seen = {}
    seen[src .. "\1" .. "0" .. "\1" .. "start"] = true
    while head <= #q do
        local cur = q[head]
        head = head + 1
        local adj = graph.adj[cur.id] or {}
        local i
        for i = 1, #adj do
            local item = adj[i]
            local edge = item.edge
            local nextCoordless = not not (edge and edge._coordlessWalk)
            if not (cur.coordless and nextCoordless)
                and not FeederSplicingBlocked(graph, cur.id, cur.arrivedKind, edge, locked, item.to, cur.edge) then
                local nextKind = ArrivalKind(edge)
                local sk = item.to .. "\1" .. (nextCoordless and "1" or "0") .. "\1" .. nextKind
                if not seen[sk] then
                    seen[sk] = true
                    reached[item.to] = true
                    q[#q + 1] = { id = item.to, coordless = nextCoordless, arrivedKind = nextKind, edge = edge }
                end
            end
        end
    end
    return reached
end

local function PathExists(graph, src, dest)
    if not graph or not src or not dest then
        return false
    end
    if src == dest then
        return true
    end
    return ReachableFrom(graph, src)[dest] == true
end

-- State-augmented shortest path: transfer penalties apply on mode switches
-- (consecutive flights are one takeoff), and coordless-walk chains are skipped.
-- Returns dist[node] (best cost) and a reconstruct(dest) closure.
local function Dijkstra(graph, src, transferPenalty)
    transferPenalty = transferPenalty or 0
    local distS, prevS, prevEdgeS, nodeOf, coordlessOf, arrivedOf = {}, {}, {}, {}, {}, {}
    local seen = {}
    local locked = GroundLockedTransitFrom(graph, src)
    local bestNonTransitCost = {}
    local startKey = StateKey(src, false, nil, nil, transferPenalty, "start")
    distS[startKey] = 0
    nodeOf[startKey] = src
    coordlessOf[startKey] = false
    arrivedOf[startKey] = "start"
    local dist, bestState = { [src] = 0 }, { [src] = startKey }
    while true do
        local best, bestD = nil, nil
        local k, d
        for k, d in pairs(distS) do
            if not seen[k] then
                if bestD == nil or d < bestD then
                    best = k
                    bestD = d
                end
            end
        end
        if best == nil then
            break
        end
        seen[best] = true
        local bestNode = nodeOf[best]
        if dist[bestNode] == nil or bestD < dist[bestNode] then
            dist[bestNode] = bestD
            bestState[bestNode] = best
        end
        local arrivedCoordless = not not coordlessOf[best]
        local arrivedKind = arrivedOf[best] or "start"
        if arrivedKind == "feeder" or arrivedKind == "ground" then
            if bestNonTransitCost[bestNode] == nil or bestD < bestNonTransitCost[bestNode] then
                bestNonTransitCost[bestNode] = bestD
            end
        end
        local prevEdge = prevEdgeS[best]
        local adj = graph.adj[bestNode] or {}
        local i
        for i = 1, #adj do
            local item = adj[i]
            local edge = item.edge or {}
            local nextCoordless = not not edge._coordlessWalk
            if not (arrivedCoordless and nextCoordless)
                and not FeederSplicingBlocked(graph, bestNode, arrivedKind, edge, locked, item.to, prevEdge)
                and not TransitLaunderGroundBlocked(arrivedKind, edge, bestNode, bestNonTransitCost, bestD) then
                local boardWaiver = ConnectingFlightBoardWaiver(prevEdge, edge)
                local add = (edge._weight or 0) - boardWaiver
                if add < 0 then
                    add = 0
                end
                local nd = bestD + add + TransferExtra(prevEdge, edge, transferPenalty)
                local nextKind = ArrivalKind(edge)
                if nextKind == "feeder" or nextKind == "ground" then
                    if bestNonTransitCost[item.to] == nil or nd < bestNonTransitCost[item.to] then
                        bestNonTransitCost[item.to] = nd
                    end
                end
                local sk = StateKey(item.to, nextCoordless, edge.mode, edge.cycleId, transferPenalty, nextKind)
                if distS[sk] == nil or nd < distS[sk] then
                    distS[sk] = nd
                    prevS[sk] = best
                    prevEdgeS[sk] = edge
                    nodeOf[sk] = item.to
                    coordlessOf[sk] = nextCoordless
                    arrivedOf[sk] = nextKind
                end
            end
        end
    end
    local function reconstruct(dest)
        if src == dest then
            return {}, 0
        end
        local st = bestState[dest]
        if not st or dist[dest] == nil then
            return nil
        end
        local stack = {}
        while st and st ~= startKey do
            local e = prevEdgeS[st]
            if not e then
                return nil
            end
            stack[#stack + 1] = e
            st = prevS[st]
        end
        if st ~= startKey then
            return nil
        end
        local path = {}
        local i
        for i = #stack, 1, -1 do
            path[#path + 1] = stack[i]
        end
        return path
    end
    return dist, reconstruct
end


local function PlacesWithin(a, b, eps)
    if not a or not b or a.mapId == nil or a.mapId ~= b.mapId then
        return false
    end
    if not HasCoords(a) or not HasCoords(b) then
        return false
    end
    local dx, dy = a.x - b.x, a.y - b.y
    return (dx * dx + dy * dy) <= (eps * eps)
end

local function LabelMatchesZone(label, resolved)
    if type(label) ~= "string" or label == "" or not resolved then
        return false
    end
    local l = lower(label)
    local names = { resolved.zone, resolved.zoneCN, resolved.name }
    local i
    for i = 1, #names do
        if names[i] and names[i] ~= "" then
            local zn = lower(names[i])
            if l == zn or string.find(l, zn, 1, true) or string.find(zn, l, 1, true) then
                return true
            end
        end
    end
    return false
end

-- True when the walk starts already inside the destination city (same city
-- map) or inside the destination settlement on a larger zone map.
local function AlreadyInDestinationLocale(fromPlace, toPlace)
    if not fromPlace or not toPlace then
        return false
    end
    if fromPlace.mapId == nil or toPlace.mapId == nil or fromPlace.mapId ~= toPlace.mapId then
        return false
    end
    if LabelMatchesZone(toPlace.label, Planner.ResolveMap(toPlace.mapId)) then
        return true
    end
    return PlacesWithin(fromPlace, toPlace, LOCAL_TOWN_EPS)
end

-- Destination noun only; never includes minutes, seconds, or 约需.
local function LocalTransitNoun(nextMode)
    if nextMode == "tram" then
        return "矿道地铁"
    end
    if nextMode == "boat" then
        return "码头"
    end
    if nextMode == "zeppelin" then
        return "飞艇塔"
    end
    if nextMode == "flight" then
        return "飞点"
    end
    if nextMode == "portal" then
        return "传送门"
    end
    return nil
end

-- Rewrite "步行/骑乘前往某城" when the player is already in that city/zone
-- and this ground leg only leads to tram / boat / zeppelin / flight / portal.
-- Does not change path, mode, costs, or estSeconds. No estimated duration
-- is written into instruction.
function Planner.ClarifyLocalTransitInstructions(legs)
    local i
    for i = 1, #(legs or {}) - 1 do
        local leg = legs[i]
        local nxt = legs[i + 1]
        if leg and nxt and (leg.mode == "walk" or leg.mode == "ride") then
            local noun = LocalTransitNoun(nxt.mode)
            if noun and AlreadyInDestinationLocale(leg.from, leg.to) then
                if leg.mode == "ride" then
                    leg.instruction = "骑乘前往" .. noun
                else
                    leg.instruction = "步行前往" .. noun
                end
            end
        end
    end
    return legs
end

local function StayAboardDisembarkLabel(path, startIndex)
    -- Graph is unchanged: the path still visits every intermediate dock.
    -- The stay-aboard instruction should name the last consecutive
    -- stayAboardHint boat destination, not the first intermediate dock.
    local last = startIndex
    local j
    for j = startIndex + 1, #path do
        if path[j] and path[j].stayAboardHint and path[j].mode == "boat" then
            last = j
        else
            break
        end
    end
    local dest = path[last] and path[last].to
    if dest and dest.label and dest.label ~= "" then
        return dest.label
    end
    return nil
end

-- If a path between two virtuals is entirely walk/ride (no official
-- transit), show a single origin-to-destination land leg. Intermediate
-- transit nodes used only as land waypoints are not helpful to display
-- (e.g. "ride to Southshore Dock, then ride to Pamela") and are not a
-- 0.1 mid-point contract; via zones are then annotated as usual.
local function MergePureLandLegs(legs)
    if not legs or #legs < 2 then
        return legs
    end
    local i
    for i = 1, #legs do
        if not IsGroundMode(legs[i].mode) then
            return legs
        end
    end
    local first, last = legs[1], legs[#legs]
    -- Keep ordinary city approaches (Dun Morogh → Ironforge → 大锻炉).
    -- Only collapse land waypoints when the destination is on a
    -- different map from every intermediate landing.
    local destMap = last.to and last.to.mapId
    if destMap ~= nil then
        for i = 1, #legs - 1 do
            local midMap = legs[i].to and legs[i].to.mapId
            if midMap ~= nil and midMap == destMap then
                return legs
            end
        end
    end
    local warnings, conf, timed, total = {}, first.confidence, true, 0
    for i = 1, #legs do
        conf = worstConf(conf, legs[i].confidence)
        if legs[i].estSeconds == nil then
            timed = false
        else
            total = total + legs[i].estSeconds
        end
        local j
        for j = 1, #(legs[i].warnings or {}) do
            AppendWarn(warnings, legs[i].warnings[j].kind, legs[i].warnings[j].text)
        end
    end
    local labelTo = (last.to and last.to.label) or "目的地"
    local instruction
    if first.mode == "ride" or last.mode == "ride" then
        instruction = "骑乘前往" .. labelTo
        first.mode = "ride"
    else
        instruction = "步行前往" .. labelTo
    end
    first.to = CopyPlace(last.to)
    first.instruction = instruction
    first.estSeconds = timed and total or nil
    first.confidence = conf
    first.warnings = warnings
    first.oneWay = not not first.oneWay
    first._fromZone = first._fromZone or ZoneNameOfPlace(first.from)
    first._toZone = last._toZone or ZoneNameOfPlace(last.to)
    return { first }
end

-- Merge consecutive same-continent flights into one displayed boarding.
-- Keep only the first origin and last destination; do not list intermediate
-- flight points or write "via" maps. Do not invent a direct pack edge,
-- estSeconds, or a through-ticket gold fare.
local function MergeConnectingFlightPath(path)
    if not path or #path < 2 then
        return path
    end
    local out = {}
    local i = 1
    while i <= #path do
        local first = path[i]
        if not first or first.mode ~= "flight" then
            out[#out + 1] = first
            i = i + 1
        else
            local lastIdx = i
            local j
            for j = i + 1, #path do
                if SameContinentConnectingFlights(path[j - 1], path[j]) then
                    lastIdx = j
                else
                    break
                end
            end
            if lastIdx == i then
                out[#out + 1] = first
            else
                local last = path[lastIdx]
                local warnings = CopyWarnings(first.warnings)
                local conf = first.confidence
                local timed, total = true, 0
                local requiresDiscovered = not not first.requiresDiscovered
                local oneWay = not not first.oneWay
                local k
                for k = i, lastIdx do
                    conf = worstConf(conf, path[k].confidence)
                    if path[k].estSeconds == nil then
                        timed = false
                    else
                        total = total + path[k].estSeconds
                    end
                    if path[k].requiresDiscovered then
                        requiresDiscovered = true
                    end
                    if path[k].oneWay then
                        oneWay = true
                    end
                    local w
                    for w = 1, #(path[k].warnings or {}) do
                        AppendWarn(warnings, path[k].warnings[w].kind, path[k].warnings[w].text)
                    end
                end
                local fromLabel = (first.from and first.from.label) or "飞点"
                local toLabel = (last.to and last.to.label) or "目的地"
                out[#out + 1] = {
                    mode = "flight",
                    from = first.from,
                    to = last.to,
                    instruction = "在" .. fromLabel .. "乘飞往" .. toLabel,
                    estSeconds = timed and total or nil,
                    goldCost = "unknown",
                    confidence = conf,
                    requiresDiscovered = requiresDiscovered,
                    oneWay = oneWay,
                    warnings = warnings,
                    _fromZone = first._fromZone,
                    _toZone = last._toZone,
                    _fromContinent = first._fromContinent,
                    _toContinent = last._toContinent,
                }
            end
            i = lastIdx + 1
        end
    end
    return out
end

local function FinalizeLegChain(path)
    path = MergeConnectingFlightPath(path)
    -- Consecutive same-cycle boats: the first leg keeps its boarding
    -- instruction; stayAboard and "remain on board, get off at X" go on
    -- the continuation legs. The path still visits every dock; no direct
    -- Menethil <-> Auberdine sailing is invented.
    local legs = {}
    local i
    for i = 1, #path do
        local stay = false
        local disembarkLabel = nil
        if i > 1 then
            local a, b = path[i - 1], path[i]
            if a.mode == "boat" and b.mode == "boat"
                and a.stayAboardHint and b.stayAboardHint
                and a.cycleId and a.cycleId == b.cycleId then
                stay = true
                disembarkLabel = StayAboardDisembarkLabel(path, i)
            end
        end
        legs[i] = CopyLeg(path[i], stay, disembarkLabel)
    end
    Planner.ClarifyLocalTransitInstructions(legs)
    legs = MergePureLandLegs(legs)
    Planner.AnnotateLandViaInstructions(legs)
    return legs
end

local function LegsMetrics(legs)
    local total = 0
    local timed = true
    local conf = "official"
    local warnings = {}
    local i, j
    for i = 1, #legs do
        local leg = legs[i]
        conf = worstConf(conf, leg.confidence)
        if leg.estSeconds == nil then
            timed = false
        else
            total = total + leg.estSeconds
        end
        for j = 1, #leg.warnings do
            AppendWarn(warnings, leg.warnings[j].kind, leg.warnings[j].text)
        end
    end
    return (timed and total or nil), conf, warnings
end

local function NearestNeighbor(ids, matrix, originKey)
    local left = {}
    local i
    for i = 1, #ids do
        left[ids[i]] = true
    end
    local order = {}
    local cur = originKey
    while #order < #ids do
        local best, bestC = nil, nil
        local id
        for i = 1, #ids do
            id = ids[i]
            if left[id] then
                local cell = matrix[cur] and matrix[cur][id]
                if cell and (bestC == nil or cell.cost < bestC) then
                    best = id
                    bestC = cell.cost
                end
            end
        end
        if not best then
            return nil
        end
        order[#order + 1] = best
        left[best] = nil
        cur = best
    end
    return order
end

local function TourCost(order, matrix, originKey)
    local cost = 0
    local prev = originKey
    local i
    for i = 1, #order do
        local cell = matrix[prev] and matrix[prev][order[i]]
        if not cell then
            return nil
        end
        cost = cost + cell.cost
        prev = order[i]
    end
    return cost
end

local function TwoOpt(order, matrix, originKey)
    local improved = true
    local guard = 0
    local c0 = TourCost(order, matrix, originKey)
    while improved and guard < 80 do
        improved = false
        guard = guard + 1
        local i, k
        for i = 1, #order - 1 do
            for k = i + 1, #order do
                local cand = {}
                local a
                for a = 1, i - 1 do
                    cand[#cand + 1] = order[a]
                end
                -- Reverse is valid but weak on asymmetric graphs; still
                -- accepted only when TourCost improves.
                for a = k, i, -1 do
                    cand[#cand + 1] = order[a]
                end
                for a = k + 1, #order do
                    cand[#cand + 1] = order[a]
                end
                local c1 = TourCost(cand, matrix, originKey)
                if c1 and c0 and c1 + 0.0001 < c0 then
                    order = cand
                    c0 = c1
                    improved = true
                end
            end
        end
    end
    return order
end

-- Or-opt: translate a 1-3 node segment without reversing directed edges.
local function OrOpt(order, matrix, originKey)
    local improved = true
    local guard = 0
    local c0 = TourCost(order, matrix, originKey)
    while improved and guard < 80 do
        improved = false
        guard = guard + 1
        local len, i, pos
        for len = 1, 3 do
            for i = 1, #order - len + 1 do
                local mid, rest = {}, {}
                local a
                for a = 1, #order do
                    if a >= i and a < i + len then
                        mid[#mid + 1] = order[a]
                    else
                        rest[#rest + 1] = order[a]
                    end
                end
                for pos = 1, #rest + 1 do
                    if pos ~= i then
                        local cand = {}
                        for a = 1, pos - 1 do
                            cand[#cand + 1] = rest[a]
                        end
                        for a = 1, #mid do
                            cand[#cand + 1] = mid[a]
                        end
                        for a = pos, #rest do
                            cand[#cand + 1] = rest[a]
                        end
                        local c1 = TourCost(cand, matrix, originKey)
                        if c1 and c0 and c1 + 0.0001 < c0 then
                            order = cand
                            c0 = c1
                            improved = true
                        end
                    end
                end
            end
        end
    end
    return order
end

-- Open-path Held-Karp: dp[mask][j] = min cost to visit mask ending at j.
-- Zero permutations. Fine for n <= 12 as well (2^12 * n^2).
local function HeldKarpTable(ids, matrix, originKey)
    local n = #ids
    local dp, parent = {}, {}
    local BIT = {}
    local j, k, mask
    for j = 1, n do
        BIT[j] = math.floor(2 ^ (j - 1))
    end
    local function bitj(j)
        return BIT[j]
    end
    for j = 1, n do
        local cell = matrix[originKey] and matrix[originKey][ids[j]]
        if cell then
            local m = BIT[j]
            dp[m] = dp[m] or {}
            dp[m][j] = cell.cost
        end
    end
    local full = math.floor(2 ^ n) - 1
    for mask = 1, full do
        for j = 1, n do
            local bj = BIT[j]
            if math.floor(mask / bj) % 2 == 1 then
                local prev = mask - bj
                if prev ~= 0 then
                    local prevRow = dp[prev]
                    if prevRow then
                        for k = 1, n do
                            if k ~= j and math.floor(prev / BIT[k]) % 2 == 1 then
                                local cprev = prevRow[k]
                                local cell = matrix[ids[k]] and matrix[ids[k]][ids[j]]
                                if cprev and cell then
                                    local cand = cprev + cell.cost
                                    dp[mask] = dp[mask] or {}
                                    parent[mask] = parent[mask] or {}
                                    if dp[mask][j] == nil or cand < dp[mask][j] then
                                        dp[mask][j] = cand
                                        parent[mask][j] = k
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    local function indexOf(id)
        local i
        for i = 1, n do
            if ids[i] == id then
                return i
            end
        end
        return nil
    end
    local function maskOf(list)
        local m, i = 0
        for i = 1, #list do
            local ix = indexOf(list[i])
            if ix then
                m = m + bitj(ix)
            end
        end
        return m
    end
    local function bestForMask(mask)
        if mask == 0 then
            return {}, 0
        end
        local bestJ, bestC = nil, nil
        for j = 1, n do
            local c = dp[mask] and dp[mask][j]
            if c and (bestC == nil or c < bestC) then
                bestJ, bestC = j, c
            end
        end
        if not bestJ then
            return nil, nil
        end
        local acc, m, jj = {}, mask, bestJ
        while m ~= 0 do
            acc[#acc + 1] = ids[jj]
            local pj = parent[m] and parent[m][jj]
            m = m - bitj(jj)
            jj = pj
            if m ~= 0 and not jj then
                return nil, nil
            end
        end
        local order = {}
        local i
        for i = #acc, 1, -1 do
            order[#order + 1] = acc[i]
        end
        return order, bestC
    end
    local order, cost = bestForMask(full)
    return {
        order = order,
        cost = cost,
        bestForMask = bestForMask,
        maskOf = maskOf,
        costOfList = function(list)
            local _, c = bestForMask(maskOf(list))
            return c
        end,
    }
end

local function ExactOrder(ids, matrix, originKey)
    if #ids == 0 then
        return {}, 0
    end
    if #ids == 1 then
        local cell = matrix[originKey] and matrix[originKey][ids[1]]
        if not cell then
            return nil
        end
        return { ids[1] }, cell.cost
    end
    local hk = HeldKarpTable(ids, matrix, originKey)
    if not hk or not hk.order then
        return nil
    end
    return hk.order, hk.cost, hk
end


-- uiMapIDs taken from the current request's taxi snapshot, keyed by
-- lowercased node name / nameCN. Only IDs already present on the
-- snapshot are stored; nothing is invented.
local snapshotMapByName = {}

local function LearnSnapshotNodeMaps(request)
    snapshotMapByName = {}
    local snap = request and (request._taxiSnapshot or request.taxi)
    if not snap or type(snap.nodes) ~= "table" then
        return
    end
    local i
    for i = 1, #snap.nodes do
        local n = snap.nodes[i]
        local mid = n and (n.uiMapID or n.mapId)
        if mid ~= nil and not IsUnreliableTaxiFrameMapId(mid) then
            local key = FlightNameKey(n.name)
            if key then
                snapshotMapByName[key] = mid
            end
            key = FlightNameKey(n.nameCN)
            if key then
                snapshotMapByName[key] = mid
            end
        end
    end
end

function ResolveNodeMapId(node)
    if not node then
        return nil
    end
    local byZone = Planner.ResolveZoneMapId(node.zone) or Planner.ResolveZoneMapId(node.zoneCN)
    if byZone then
        return byZone
    end
    -- Zone name is unbound: still fill mapId when the taxi snapshot
    -- already carries a uiMapID for this node. Do not invent one.
    -- Look up the English name and the Chinese name separately: a CN-only
    -- snapshot will not be under FlightNameKey(node.name), and the pack
    -- English name is almost always non-empty.
    local key = FlightNameKey(node.name)
    if key and snapshotMapByName[key] ~= nil then
        return snapshotMapByName[key]
    end
    key = FlightNameKey(node.nameCN)
    if key and snapshotMapByName[key] ~= nil then
        return snapshotMapByName[key]
    end
    return nil
end

-- Build graph edges after virtual points exist.
local function FillStaticEdges(graph, request, profile, pack, byId, exceptionIds, discovery, mapOfNode)
    local playerFaction = request.player.faction
    local level = request.player.level or 1
    local i
    mapOfNode = mapOfNode or {}
    for i = 1, #(pack.nodes or {}) do
        local n = pack.nodes[i]
        if n and mapOfNode[n.id] == nil then
            mapOfNode[n.id] = ResolveNodeMapId(n)
        end
    end

    local function allowNode(node)
        if not node or node.routable == false then
            return false
        end
        if node.requiresClass then
            if not request._playerClass or string.upper(request._playerClass) ~= string.upper(node.requiresClass) then
                return false
            end
        end
        if IsHardAvoidNode(node, playerFaction, exceptionIds) then
            return false
        end
        return true
    end

    -- Same-zone walk among static nodes with coords.
    local byZ = {}
    for i = 1, #pack.nodes do
        local n = pack.nodes[i]
        if allowNode(n) and HasCoords(n) then
            local z = n.zone or "?"
            byZ[z] = byZ[z] or {}
            byZ[z][#byZ[z] + 1] = n
        end
        if allowNode(n) then
            EnsureGNode(graph, n.id, { kind = "static", node = n })
        end
    end
    local z, list
    for z, list in pairs(byZ) do
        local a, b
        for a = 1, #list do
            for b = 1, #list do
                if a ~= b then
                    local na, nb = list[a], list[b]
                    local resolved = Planner.ResolveMap(mapOfNode[na.id])
                    local edge = MakeWalkEdge(PlaceFromNode(na, mapOfNode[na.id]), PlaceFromNode(nb, mapOfNode[nb.id]), resolved, level)
                    ApplyHostileWeight(edge, nb, playerFaction, profile, request)
                    AddEdge(graph, na.id, nb.id, edge)
                end
            end
        end
    end

    local function addSpec(spec, fwdGold, revGold)
        local fromN, toN = byId[spec["from"]], byId[spec["to"]]
        if not fromN or not toN then
            return
        end
        if not allowNode(fromN) or not allowNode(toN) then
            -- Still allow if both are exceptions? allowNode already honors exceptions.
            return
        end
        if not SameFactionOrNeutral(spec.faction, playerFaction) then
            return
        end
        if spec.requiresClass and (not request._playerClass or string.upper(request._playerClass) ~= string.upper(spec.requiresClass)) then
            return
        end
        local s = {}
        local k, v
        for k, v in pairs(spec) do
            s[k] = v
        end
        if spec.stayAboardHint then
            s._cycleId = CYCLE_ID
        end
        s._forwardGold = fwdGold
        local e1 = MakeTransportEdge(fromN, toN, s, mapOfNode[fromN.id], mapOfNode[toN.id], discovery, profile, request)
        if e1 then
            ApplyHostileWeight(e1, toN, playerFaction, profile, request)
            AddEdge(graph, fromN.id, toN.id, e1)
        end
        if not spec.oneWay then
            local s2 = {}
            for k, v in pairs(spec) do
                s2[k] = v
            end
            s2._forwardGold = revGold
            if spec.stayAboardHint then
                s2._cycleId = CYCLE_ID
            end
            local e2 = MakeTransportEdge(toN, fromN, s2, mapOfNode[toN.id], mapOfNode[fromN.id], discovery, profile, request)
            if e2 then
                ApplyHostileWeight(e2, fromN, playerFaction, profile, request)
                AddEdge(graph, toN.id, fromN.id, e2)
            end
        end
    end

    for i = 1, #pack.flightEdges do
        local e = pack.flightEdges[i]
        addSpec(e, e.goldCostCopper, e.goldCostCopperReverse or e.goldCostCopper)
    end
    for i = 1, #pack.transitEdges do
        addSpec(pack.transitEdges[i], nil, nil)
    end
    -- landNotes are transfer hints without a mesh; same-zone walk already covers
    -- Powderfuse Port <-> Farholde Keep / Rog'mar. Cross-zone notes without
    -- coordinates are not turned into invented edges.
end

local function ConnectVirtual(graph, virtId, place, resolved, level, pack, byId, byZone, exceptionIds, playerFaction, profile, request, discovery)
    EnsureGNode(graph, virtId, { kind = "virtual", place = place })
    local nodes, res = NodesInMap(place.mapId, byZone, byId)
    if resolved then
        res = resolved
    end
    local i
    for i = 1, #nodes do
        local n = nodes[i]
        if n.routable ~= false and not IsHardAvoidNode(n, playerFaction, exceptionIds) then
            if not n.requiresClass or (request._playerClass and string.upper(request._playerClass) == string.upper(n.requiresClass)) then
                local nPlace = PlaceFromNode(n, place.mapId)
                if HasCoords(n) and place.x and place.y then
                    local e1 = MakeWalkEdge(place, nPlace, res, level)
                    local e2 = MakeWalkEdge(nPlace, place, res, level)
                    if n.kind == "flight" and discovery and discovery(n.id) ~= "yes" then
                        AppendWarn(e1.warnings, "undiscovered_taxi", "此处飞行管理员尚未开通，可自行前往学习飞点；本次不会从这里安排飞行。")
                        AppendWarn(e2.warnings, "undiscovered_taxi", "此处飞行管理员尚未开通，可自行前往学习飞点；本次不会从这里安排飞行。")
                    end
                    ApplyHostileWeight(e1, n, playerFaction, profile, request)
                    ApplyHostileWeight(e2, nil, playerFaction, profile, request)
                    AddEdge(graph, virtId, n.id, e1)
                    AddEdge(graph, n.id, virtId, e2)
                elseif not HasCoords(n) then
                    -- Coord-less node (forgotten_coast, darnassus portal): untimed
                    -- walk. Do not invent estSeconds. Raised internal weight, and
                    -- Dijkstra refuses virtual -> coordless -> virtual walk chains.
                    local e1 = MakeWalkEdge(place, nPlace, res, level, "provisional")
                    local e2 = MakeWalkEdge(nPlace, place, res, level, "provisional")
                    e1.estSeconds = nil
                    e2.estSeconds = nil
                    local speed = GroundSpeed(level)
                    local raised = DEFAULT_ZONE_YARDS / speed
                    e1._weight = math.max(e1._weight or 0, raised)
                    e2._weight = math.max(e2._weight or 0, raised)
                    e1._coordlessWalk = true
                    e2._coordlessWalk = true
                    AddEdge(graph, virtId, n.id, e1)
                    AddEdge(graph, n.id, virtId, e2)
                end
            end
        end
    end
    -- If this virtual point is itself an exact static node (same zone + very close), also alias?
    -- Close snap: if a static node is almost the same point, add a cheap walk (already done).
end

local function NodeUsable(node, request, playerFaction, exceptionIds)
    if not node or node.routable == false then
        return false
    end
    if node.requiresClass then
        if not request._playerClass or string.upper(request._playerClass) ~= string.upper(node.requiresClass) then
            return false
        end
    end
    if IsHardAvoidNode(node, playerFaction, exceptionIds) then
        return false
    end
    return true
end

local function ContinentOfMap(mapId)
    local info = Planner.ResolveMap(mapId)
    if not info then
        return nil
    end
    local packC = ContinentFromPackName(info.zone)
        or ContinentFromPackName(info.zoneCN)
        or ContinentFromPackName(info.name)
    if packC then
        return packC
    end
    return info.continent
end

function Planner.ContinentOfMap(mapId)
    return ContinentOfMap(mapId)
end

local function NodeOnPlaceMap(node, place)
    if not node or not place or place.mapId == nil then
        return false
    end
    if ResolveNodeMapId(node) == place.mapId then
        return true
    end
    return MapMatchesNode(Planner.ResolveMap(place.mapId), node)
end

-- same_map | same_continent | unknown_continent | different_continent
local function LandReach(contA, mapA, contB, mapB)
    if mapA ~= nil and mapB ~= nil and mapA == mapB then
        return "same_map"
    end
    if contA and contB then
        if contA == contB then
            return "same_continent"
        end
        return "different_continent"
    end
    -- One or both continents unknown: do not treat as confirmed cross-ocean.
    return "unknown_continent"
end

-- Internal ranking yards for a land fallback / feeder.
-- Same map: real YardDistance01 on that map's yards.
-- Cross-map: hop-count zone widths only. Never subtract local 0..1
-- coordinates from two different maps (they are not a shared world space,
-- and ResolveMap(from) or ResolveMap(to) made the same edge asymmetric).
-- Hop-based floor is unchanged so official transit stays preferred.
-- Never copied to estSeconds.
local function LandFallbackRankYards(fromPlace, toPlace, zones)
    if fromPlace and toPlace and fromPlace.mapId ~= nil and fromPlace.mapId == toPlace.mapId
        and HasCoords(fromPlace) and HasCoords(toPlace) then
        local w, h = ZoneYards(Planner.ResolveMap(fromPlace.mapId) or {})
        return YardDistance01(fromPlace.x, fromPlace.y, toPlace.x, toPlace.y, w, h)
    end
    return DEFAULT_ZONE_YARDS * (zones or CROSS_ZONE_WALK_ZONES)
end

local function MakeLandFallbackEdge(fromPlace, toPlace, kind, level, hostileBlocked, zones)
    local speed, mode = GroundSpeed(level)
    local warnings = {}
    local labelTo = toPlace.label or "目的地"
    local instruction
    if mode == "ride" then
        instruction = "骑乘前往" .. labelTo
    else
        instruction = "步行前往" .. labelTo
    end
    AppendWarn(warnings, "untimed", "这段跨区步行/骑乘没有可用计时，不虚构旅行秒数。")
    AppendWarn(warnings, "low_confidence", "这是粗略陆上保底，不是地形级路网，可能需要自行寻路。")
    if hostileBlocked then
        AppendWarn(warnings, "danger_zone", "常规交通被敌对区域硬限制挡住，已改为陆上保底，请自行判断风险。")
    end
    return {
        mode = mode,
        from = fromPlace,
        to = toPlace,
        instruction = instruction,
        estSeconds = nil,
        goldCost = "unknown",
        confidence = "provisional",
        requiresDiscovered = false,
        oneWay = false,
        warnings = warnings,
        _weight = LandFallbackRankYards(fromPlace, toPlace, zones) / speed,
        _walkFallback = true,
        _fallbackKind = kind,
        -- Internal zone names for via-annotation when a place has no mapId.
        -- Not 0.1 contract fields; stripped after instruction rewrite.
        _fromZone = ZoneNameOfPlace(fromPlace),
        _toZone = ZoneNameOfPlace(toPlace),
    }
end

local function IsTransitNode(node)
    return node and (node.kind == "flight" or node.kind == "dock" or node.kind == "portal")
end

local function VirtHostile(virt, allVirts, hostilePair)
    if not hostilePair or not virt then
        return false
    end
    local i
    for i = 1, #(allVirts or {}) do
        if allVirts[i].id ~= virt.id and hostilePair(virt.id, allVirts[i].id) then
            return true
        end
    end
    return false
end

-- Classic / pack zone adjacency for last-mile feeder costing only.
-- Not a road mesh, not travel seconds, and not invented coordinates.
-- Unknown or unlisted pairs fall back to CROSS_ZONE_WALK_ZONES hops.
local ZONE_NAME_CANON = {
    ["提瑞斯法林地"] = "tirisfal glades",
    ["银松森林"] = "silverpine forest",
    ["希尔斯布莱德丘陵"] = "hillsbrad foothills",
    ["奥特兰克山脉"] = "alterac mountains",
    ["阿拉希高地"] = "arathi highlands",
    ["辛特兰"] = "the hinterlands",
    ["西瘟疫之地"] = "western plaguelands",
    ["东瘟疫之地"] = "eastern plaguelands",
    ["湿地"] = "wetlands",
    ["洛克莫丹"] = "loch modan",
    ["丹莫罗"] = "dun morogh",
    ["铁炉堡"] = "ironforge",
    ["荒芜之地"] = "badlands",
    ["灼热峡谷"] = "searing gorge",
    ["燃烧平原"] = "burning steppes",
    ["赤脊山"] = "redridge mountains",
    ["艾尔文森林"] = "elwynn forest",
    ["暴风城"] = "stormwind city",
    ["西部荒野"] = "westfall",
    ["暮色森林"] = "duskwood",
    ["逆风小径"] = "deadwind pass",
    ["悲伤沼泽"] = "swamp of sorrows",
    ["诅咒之地"] = "blasted lands",
    ["荆棘谷"] = "stranglethorn vale",
    ["幽暗城"] = "undercity",
    ["泰达希尔"] = "teldrassil",
    ["达纳苏斯"] = "darnassus",
    ["黑海岸"] = "darkshore",
    ["灰谷"] = "ashenvale",
    ["艾萨拉"] = "azshara",
    ["费伍德森林"] = "felwood",
    ["月光林地"] = "moonglade",
    ["冬泉谷"] = "winterspring",
    ["海加尔山"] = "mount hyjal",
    ["石爪山"] = "stonetalon mountains",
    ["石爪山脉"] = "stonetalon mountains",
    ["辛德拉"] = "shen'dralas",
    ["shendralas"] = "shen'dralas",
    ["shen'dralas"] = "shen'dralas",
    ["泽风岛"] = "zephras isle",
    ["zephras isle"] = "zephras isle",
    ["凄凉之地"] = "desolace",
    ["贫瘠之地"] = "the barrens",
    ["杜隆塔尔"] = "durotar",
    ["奥格瑞玛"] = "orgrimmar",
    ["莫高雷"] = "mulgore",
    ["雷霆崖"] = "thunder bluff",
    ["尘泥沼泽"] = "dustwallow marsh",
    ["千针石林"] = "thousand needles",
    ["塔纳利斯"] = "tanaris",
    ["安戈洛环形山"] = "un'goro crater",
    ["希利苏斯"] = "silithus",
    ["菲拉斯"] = "feralas",
    ["河林"] = "riverglades",
}

local ZONE_ADJACENCY = {
    { "tirisfal glades", "silverpine forest" },
    { "tirisfal glades", "western plaguelands" },
    { "tirisfal glades", "undercity" },
    { "silverpine forest", "hillsbrad foothills" },
    { "hillsbrad foothills", "alterac mountains" },
    { "hillsbrad foothills", "arathi highlands" },
    { "hillsbrad foothills", "western plaguelands" },
    { "alterac mountains", "western plaguelands" },
    { "western plaguelands", "eastern plaguelands" },
    -- The Hinterlands has a single Classic land entrance from Hillsbrad
    -- Foothills (the hinterlands pass). It is not land-adjacent to the
    -- Western or Eastern Plaguelands, or to the Arathi Highlands.
    { "hillsbrad foothills", "the hinterlands" },
    { "arathi highlands", "wetlands" },
    { "wetlands", "loch modan" },
    { "loch modan", "dun morogh" },
    { "loch modan", "badlands" },
    { "dun morogh", "ironforge" },
    { "badlands", "searing gorge" },
    { "searing gorge", "burning steppes" },
    { "burning steppes", "redridge mountains" },
    { "redridge mountains", "elwynn forest" },
    { "redridge mountains", "duskwood" },
    -- Classic Redridge is not land-adjacent to the Swamp of Sorrows
    -- (go via Duskwood and Deadwind Pass, or via Riverglades on Forever).
    { "elwynn forest", "stormwind city" },
    { "elwynn forest", "westfall" },
    { "elwynn forest", "duskwood" },
    { "westfall", "duskwood" },
    { "duskwood", "deadwind pass" },
    { "duskwood", "stranglethorn vale" },
    { "deadwind pass", "swamp of sorrows" },
    { "swamp of sorrows", "blasted lands" },
    { "darkshore", "ashenvale" },
    -- Darkshore is not land-adjacent to Felwood (the road goes through Ashenvale).
    { "ashenvale", "felwood" },
    { "ashenvale", "stonetalon mountains" },
    { "ashenvale", "the barrens" },
    { "ashenvale", "azshara" },
    { "felwood", "moonglade" },
    { "felwood", "winterspring" },
    { "moonglade", "winterspring" },
    { "winterspring", "mount hyjal" },
    { "stonetalon mountains", "the barrens" },
    { "stonetalon mountains", "desolace" },
    { "desolace", "feralas" },
    { "the barrens", "durotar" },
    { "durotar", "orgrimmar" },
    { "the barrens", "mulgore" },
    { "mulgore", "thunder bluff" },
    { "the barrens", "dustwallow marsh" },
    { "the barrens", "thousand needles" },
    -- Dustwallow Marsh is not land-adjacent to Thousand Needles (go via the Barrens).
    { "thousand needles", "tanaris" },
    { "thousand needles", "feralas" },
    { "tanaris", "un'goro crater" },
    { "un'goro crater", "silithus" },
    -- Feralas is not land-adjacent to Silithus (go via Thousand Needles,
    -- Tanaris, and Un'Goro Crater).
    -- Shen'dralas (辛德拉) land entry: transport pack land:desolace__shendralas
    -- notes a Blizzard path through the Valley of Bones south of Desolace,
    -- between Mulgore and Desolace. No flight point; no unconfirmed neighbors
    -- (e.g. Feralas) are added.
    { "shen'dralas", "desolace" },
    { "shen'dralas", "mulgore" },
    { "teldrassil", "darnassus" },
    -- Riverglades land neighbors, from the official Found Photos recap
    -- (https://news.blizzard.com/en-gb/article/24304071/world-of-warcraft-forever-found-photos-panel-recap):
    -- "a land connected to surrounding regions like the Burning Steppes,
    -- Redridge Mountains, the Swamp of Sorrows, and the Badlands".
    -- Wowhead's zone overview (2026-11-19) also lists Badlands, Burning
    -- Steppes, and Redridge, with on-foot access from northern Redridge
    -- and southern Badlands. Tanaris is reached only by the recorded
    -- Steamwheedle boat, not by land. No official uiMapID is stored here
    -- (the test-only id 2001 is not a Forever fact).
    { "riverglades", "badlands" },
    { "riverglades", "burning steppes" },
    { "riverglades", "redridge mountains" },
    { "riverglades", "swamp of sorrows" },
}

local zoneAdjGraph = nil
zoneCanonLookup = ZONE_NAME_CANON

local function EnsureZoneAdjGraph()
    if zoneAdjGraph then
        return zoneAdjGraph
    end
    zoneAdjGraph = {}
    local i, a, b
    local function link(x, y)
        x, y = CanonZoneName(x), CanonZoneName(y)
        if not x or not y or x == y then
            return
        end
        zoneAdjGraph[x] = zoneAdjGraph[x] or {}
        zoneAdjGraph[y] = zoneAdjGraph[y] or {}
        zoneAdjGraph[x][y] = true
        zoneAdjGraph[y][x] = true
    end
    for i = 1, #ZONE_ADJACENCY do
        a, b = ZONE_ADJACENCY[i][1], ZONE_ADJACENCY[i][2]
        link(a, b)
    end
    -- Known islands with no recorded land adjacency still occupy a node
    -- so ZoneHops to a mainland zone is nil (island), not "unknown zone".
    -- Teldrassil/Darnassus are already in the graph (linked to each other
    -- only). Zephras Isle has no land edges in the pack.
    local isolated = { "zephras isle", "teldrassil", "darnassus" }
    for i = 1, #isolated do
        local c = CanonZoneName(isolated[i])
        if c then
            zoneAdjGraph[c] = zoneAdjGraph[c] or {}
        end
    end
    return zoneAdjGraph
end

-- Shortest land-adjacency path (canonical zone names), including the
-- start and end. Neighbors are visited in sorted order so a tie among
-- equal-length paths is stable. Not a road mesh: zone names only, no
-- invented coordinates. Nil when a name is unlisted or the two zones
-- have no recorded land connection.
local function SortedAdjNeighbors(g, cur)
    local keys, k = {}, nil
    for k, _ in pairs(g[cur] or {}) do
        keys[#keys + 1] = k
    end
    table.sort(keys)
    return keys
end

ZonePath = function(nameA, nameB)
    local a, b = CanonZoneName(nameA), CanonZoneName(nameB)
    if not a or not b then
        return nil
    end
    if a == b then
        return { a }
    end
    local g = EnsureZoneAdjGraph()
    if not g[a] or not g[b] then
        return nil
    end
    local q, dist, parent, head = { a }, { [a] = 0 }, {}, 1
    while head <= #q do
        local cur = q[head]
        head = head + 1
        if cur == b then
            local stack, p = {}, b
            while p do
                stack[#stack + 1] = p
                p = parent[p]
            end
            local path, i = {}, #stack
            while i >= 1 do
                path[#path + 1] = stack[i]
                i = i - 1
            end
            return path
        end
        local nbs = SortedAdjNeighbors(g, cur)
        local i
        for i = 1, #nbs do
            local nb = nbs[i]
            if dist[nb] == nil then
                dist[nb] = dist[cur] + 1
                parent[nb] = cur
                q[#q + 1] = nb
            end
        end
    end
    return nil
end

ZoneHops = function(nameA, nameB)
    local path = ZonePath(nameA, nameB)
    if not path then
        return nil
    end
    return #path - 1
end

-- Test hook: adjacency hop count (nil if unlisted or not connected by land).
function Planner.TestZoneHops(nameA, nameB)
    return ZoneHops(nameA, nameB)
end

-- Test hook: canonical zone path, including endpoints.
function Planner.TestZonePath(nameA, nameB)
    return ZonePath(nameA, nameB)
end

local zoneDisplayCN = nil

local function HasNonAscii(s)
    local i
    for i = 1, #s do
        if string.byte(s, i) >= 128 then
            return true
        end
    end
    return false
end

-- Prefer the official longer Chinese name when one label is a prefix of
-- another (石爪山 / 石爪山脉). Built once from ZONE_NAME_CANON.
local function EnsureZoneDisplayCN()
    if zoneDisplayCN then
        return zoneDisplayCN
    end
    zoneDisplayCN = {}
    local keys, k = {}, nil
    for k, _ in pairs(ZONE_NAME_CANON) do
        keys[#keys + 1] = k
    end
    table.sort(keys)
    local i
    for i = 1, #keys do
        k = keys[i]
        if HasNonAscii(k) then
            local canon = ZONE_NAME_CANON[k]
            local prev = zoneDisplayCN[canon]
            if not prev or (#k > #prev and string.sub(k, 1, #prev) == prev) then
                zoneDisplayCN[canon] = k
            end
        end
    end
    return zoneDisplayCN
end

local function DisplayZoneName(canon)
    return EnsureZoneDisplayCN()[canon] or canon
end

ZoneNameOfPlace = function(place)
    if not place or place.mapId == nil then
        return nil
    end
    local info = Planner.ResolveMap(place.mapId)
    if not info then
        return nil
    end
    return info.zone or info.name or info.zoneCN
end

-- Rewrite walk/ride instructions so a known multi-zone land path names
-- its intermediate zones. Uses only the adjacency path already used for
-- ZoneHops; does not invent coordinates, estSeconds, or new 0.1 fields.
-- Adjacent or same-map legs, and official transit modes, are left alone.
-- Called from FinalizeLegChain after local-transit clarification.
function Planner.AnnotateLandViaInstructions(legs)
    local i
    for i = 1, #(legs or {}) do
        local leg = legs[i]
        if leg and (leg.mode == "walk" or leg.mode == "ride") then
            local fromName = ZoneNameOfPlace(leg.from) or leg._fromZone
            local toName = ZoneNameOfPlace(leg.to) or leg._toZone
            local path = ZonePath(fromName, toName)
            if path and #path >= 3 then
                local names, j = {}, nil
                for j = 2, #path - 1 do
                    names[#names + 1] = DisplayZoneName(path[j])
                end
                if #names > 0 then
                    local verb
                    if leg.mode == "ride" then
                        verb = "骑乘"
                    else
                        verb = "步行"
                    end
                    local labelTo = (leg.to and leg.to.label) or "目的地"
                    leg.instruction = verb .. "途经" .. table.concat(names, "、") .. "前往" .. labelTo
                end
            end
        end
        -- Internal fields are not part of the 0.1 contract.
        if leg then
            leg._fromZone = nil
            leg._toZone = nil
        end
    end
    return legs
end

local function ZonesAreLandIslands(nameA, nameB)
    local a, b = CanonZoneName(nameA), CanonZoneName(nameB)
    if not a or not b or a == b then
        return false
    end
    local g = EnsureZoneAdjGraph()
    -- Both zones are in the land graph (including isolated islands) but
    -- have no recorded land path. Distinct from unknown / unlisted names,
    -- which still use the conservative default hop count.
    return g[a] ~= nil and g[b] ~= nil and ZoneHops(nameA, nameB) == nil
end

local function FeederZoneWidths(fromPlace, toNode)
    local fromName = ZoneNameOfPlace(fromPlace)
    local toName = toNode and (toNode.zone or toNode.zoneCN)
    if ZonesAreLandIslands(fromName, toName) then
        return nil
    end
    local hops = ZoneHops(fromName, toName)
    if hops == nil then
        hops = CROSS_ZONE_WALK_ZONES
    end
    if hops <= 1 then
        return TRANSIT_FEEDER_ZONES
    end
    return TRANSIT_FEEDER_ZONES + (hops - 1) * FEEDER_EXTRA_HOP_ZONES
end

-- Phase 1: same-map direct walk/ride among virtuals (includes a short
-- hop to a local flight master on the same map). Never a last-resort edge.
local function AddSameMapVirtualWalks(graph, newVirts, allVirts, level)
    if not newVirts or #newVirts == 0 then
        return
    end
    allVirts = allVirts or newVirts
    local i, j, k
    for i = 1, #newVirts do
        for j = 1, #allVirts do
            local a, b = newVirts[i], allVirts[j]
            if a.id ~= b.id and HasCoords(a.place) and HasCoords(b.place)
                and a.place.mapId ~= nil and a.place.mapId == b.place.mapId then
                local already = false
                for k = 1, i - 1 do
                    if newVirts[k].id == b.id then
                        already = true
                    end
                end
                if not already then
                    local resolved = Planner.ResolveMap(a.place.mapId)
                    AddEdge(graph, a.id, b.id, MakeWalkEdge(a.place, b.place, resolved, level))
                    AddEdge(graph, b.id, a.id, MakeWalkEdge(b.place, a.place, resolved, level))
                end
            end
        end
    end
end

-- True when the reached-set can already reach a node that has an official
-- transit edge (flight / boat / zeppelin / tram / portal). Same-map
-- walk/ride and land feeders do not count: standing next to an
-- undiscovered flight master is not yet "on" the official network.
local function DistReachesOfficialTransit(graph, dist)
    if not graph or not dist then
        return false
    end
    local id, adj, i
    for id, _ in pairs(dist) do
        adj = graph.adj[id] or {}
        for i = 1, #adj do
            if IsOfficialTransitMode(adj[i].edge and adj[i].edge.mode) then
                return true
            end
        end
    end
    return false
end

-- Phase 2: connect virtuals to same-continent transit nodes that already
-- have coordinates, so an inland player can reach a flight point or dock.
-- Feeder cost is one zone for an adjacent/same-zone hop, then more for
-- each extra zone hop, so a closer landing is preferred.
--
-- A feeder V→T is added only when V cannot already reach T, and either:
--   * V is still off the official transit network (needs a way onto it), or
--   * some other virtual can already reach T (last-mile / joining the
--     landing the other side already arrived at).
-- Being able to board *some* official edge is not enough to skip feeders:
-- a Tanaris player who can take Steamwheedle → Powderfuse has not
-- automatically reached Stormwind, and the Stormwind side may still need
-- a last-mile feeder to that landing. Do not add a cheaper land shortcut
-- to a same-continent port already on V's official path (e.g. Searing
-- Gorge already flies to Booty Bay, so no origin→Booty Bay / Powderfuse
-- feeder just because Maraudon still needs a last mile).
local function AddTransitFeeders(graph, newVirts, allVirts, pack, request, profile, exceptionIds, playerFaction, level, hostilePair)
    if not newVirts or #newVirts == 0 then
        return
    end
    allVirts = allVirts or newVirts
    local reachedBy, onOfficial = {}, {}
    local officialTransit = {}
    local fromId, adj, ei
    for fromId, adj in pairs(graph.adj or {}) do
        for ei = 1, #adj do
            if IsOfficialTransitMode(adj[ei].edge and adj[ei].edge.mode) then
                officialTransit[fromId] = true
                officialTransit[adj[ei].to] = true
            end
        end
    end
    local i, u, ni
    for i = 1, #allVirts do
        local virt = allVirts[i]
        if virt and virt.id and graph.adj[virt.id] then
            reachedBy[virt.id] = ReachableFrom(graph, virt.id)
        else
            reachedBy[virt.id] = {}
        end
        onOfficial[virt.id] = DistReachesOfficialTransit(graph, reachedBy[virt.id])
    end
    for i = 1, #newVirts do
        local virt = newVirts[i]
        local vCont = ContinentOfMap(virt.place.mapId)
        if vCont and HasCoords(virt.place) then
            local reached = reachedBy[virt.id] or {}
            local hostile = VirtHostile(virt, allVirts, hostilePair)
            for ni = 1, #(pack.nodes or {}) do
                local n = pack.nodes[ni]
                if IsTransitNode(n) and NodeUsable(n, request, playerFaction, exceptionIds)
                    and HasCoords(n) and not NodeOnPlaceMap(n, virt.place)
                    and n.continent == vCont and officialTransit[n.id] then
                    if reached[n.id] ~= nil then
                        -- Already on this official (or earlier) path;
                        -- do not undercut it with a land shortcut.
                    else
                        local useful = not onOfficial[virt.id]
                        if not useful then
                            for u = 1, #allVirts do
                                local other = allVirts[u]
                                if other.id ~= virt.id then
                                    local oReached = reachedBy[other.id]
                                    if oReached and oReached[n.id] ~= nil then
                                        useful = true
                                        break
                                    end
                                end
                            end
                        end
                        if useful then
                            local nMap = ResolveNodeMapId(n)
                            local nPlace = PlaceFromNode(n, nMap)
                            nPlace.label = n.nameCN or n.name or nPlace.label
                            local zones = FeederZoneWidths(virt.place, n)
                            if zones == nil then
                                -- Island pair: no land feeder.
                            else
                            local virtZone = ZoneNameOfPlace(virt.place)
                            local nodeZone = n.zone or n.zoneCN
                            local e1 = MakeLandFallbackEdge(virt.place, nPlace, "same_continent", level, hostile, zones)
                            local e2 = MakeLandFallbackEdge(nPlace, virt.place, "same_continent", level, hostile, zones)
                            -- Phase 2 feeders: not ordinary Phase 3 land. Marked
                            -- so Dijkstra cannot splice them with ground through
                            -- a transit node without boarding official transit.
                            e1._feederWalk = true
                            e2._feederWalk = true
                            e1._feederZones = zones
                            e2._feederZones = zones
                            e1._fromZone = e1._fromZone or virtZone
                            e1._toZone = e1._toZone or nodeZone
                            e2._fromZone = e2._fromZone or nodeZone
                            e2._toZone = e2._toZone or virtZone
                            ApplyHostileWeight(e1, n, playerFaction, profile, request)
                            AddEdge(graph, virt.id, n.id, e1)
                            AddEdge(graph, n.id, virt.id, e2)
                            end
                        end
                    end
                end
            end
        end
    end
end

-- Phase 3 last resort: direct same-continent land between virtuals.
-- Never used for unknown or different continents (no cross-ocean riding).
local function AddDirectLandFallbacks(graph, newVirts, allVirts, level, hostilePair)
    if not newVirts or #newVirts == 0 then
        return
    end
    allVirts = allVirts or newVirts
    local i, j, k
    for i = 1, #newVirts do
        for j = 1, #allVirts do
            local a, b = newVirts[i], allVirts[j]
            if a.id ~= b.id and HasCoords(a.place) and HasCoords(b.place) then
                local already = false
                for k = 1, i - 1 do
                    if newVirts[k].id == b.id then
                        already = true
                    end
                end
                if not already then
                    local kind = LandReach(ContinentOfMap(a.place.mapId), a.place.mapId, ContinentOfMap(b.place.mapId), b.place.mapId)
                    if kind == "same_continent"
                        and not ZonesAreLandIslands(ZoneNameOfPlace(a.place), ZoneNameOfPlace(b.place)) then
                        local hops = ZoneHops(ZoneNameOfPlace(a.place), ZoneNameOfPlace(b.place))
                        -- Floor stays at CROSS_ZONE_WALK_ZONES so a short hop
                        -- cannot undercut feeder + official transit. Farther
                        -- pairs grow at least as steeply as FeederZoneWidths
                        -- (FEEDER_EXTRA_HOP_ZONES per extra hop). Never copied
                        -- to estSeconds.
                        local zones = CROSS_ZONE_WALK_ZONES
                        if hops ~= nil then
                            zones = CROSS_ZONE_WALK_ZONES + math.max(0, hops - 1) * FEEDER_EXTRA_HOP_ZONES
                        end
                        local hostile = hostilePair and hostilePair(a.id, b.id) or false
                        AddEdge(graph, a.id, b.id, MakeLandFallbackEdge(a.place, b.place, kind, level, hostile, zones))
                        AddEdge(graph, b.id, a.id, MakeLandFallbackEdge(b.place, a.place, kind, level, hostile, zones))
                    end
                end
            end
        end
    end
end

-- Sea crossings may only use boat / zeppelin pairings already in the
-- transport pack. Do not invent a complete bipartite graph among docks
-- that merely have coordinates (that produced "Steamwheedle Port to
-- Stormwind Harbor", which is not a recorded route). Official pack edges
-- are already added in FillStaticEdges. Never invent dock coordinates
-- or sailings.
--
-- SeaEndpointIds and MakeProvisionalBoatEdge were the old bipartite
-- injector and have been removed. This hook is left as a sealed no-op
-- so AugmentUntilRoutable's "sea" stage cannot silently grow a forged
-- sailing (for example 热砂港 → 暴风城港口) if it is reconnected.
-- Do not fill this function back in.
local function AddProvisionalSeaLinks(graph, virtPlaces, pack, byId, request, profile, exceptionIds, playerFaction)
    return
end

local function DescribeUnreachable(origin, stops)
    local oC = origin and ContinentOfMap(origin.mapId) or nil
    local i
    local hasUnknown = (oC == nil)
    local otherCont = false
    for i = 1, #(stops or {}) do
        local c = ContinentOfMap(stops[i].mapId)
        if not c then
            hasUnknown = true
        end
        if oC and c and oC ~= c then
            otherCont = true
        end
    end
    if otherCont then
        return "没有已核实坐标的港口、可用航线或传送可以到达对岸停靠点，无法规划过海（不会编造码头位置，也不会编造航线）。"
    end
    if hasUnknown then
        return "部分地图未能确认所属大陆，以当前已核实的坐标和交通数据无法给出完整建议（不会编造坐标、码头或航线）。"
    end
    return "以当前已核实的坐标和交通数据，无法给出连接这些停靠点的建议（不会编造坐标、码头或航线）。"
end

-- Test hook: player-visible unreachable copy. Does not change reason enums.
function Planner.DescribeUnreachableForTest(origin, stops)
    return DescribeUnreachable(origin, stops)
end

local function Stitch(order, matrix, originKey)
    local segments = {}
    local prev = originKey
    local i
    for i = 1, #order do
        local id = order[i]
        local cell = matrix[prev][id]
        local legs = FinalizeLegChain(cell.path)
        local est, conf, warnings = LegsMetrics(legs)
        segments[i] = {
            fromStopId = (prev == originKey) and "origin" or prev,
            toStopId = id,
            estSeconds = est,
            confidence = conf,
            warnings = warnings,
            legs = legs,
        }
        prev = id
    end
    return segments
end

local function TotalOf(segments, extraWarnings)
    local total = 0
    local timed = true
    local warnings = extraWarnings or {}
    local i, j
    for i = 1, #segments do
        if segments[i].estSeconds == nil then
            timed = false
        else
            total = total + segments[i].estSeconds
        end
        for j = 1, #(segments[i].warnings or {}) do
            AppendWarn(warnings, segments[i].warnings[j].kind, segments[i].warnings[j].text)
        end
    end
    return (timed and total or nil), warnings
end


local function ImportPersistedMapNames()
    if WayorderDB and type(WayorderDB.mapIdByZoneName) == "table" then
        local name, id
        for name, id in pairs(WayorderDB.mapIdByZoneName) do
            -- Ignore polluted "place, zone" keys and unverified taxi-map
            -- frames; leave correct zone bindings (e.g. 辛特兰=1425) intact.
            if not IsCompoundPlaceZoneName(name) and not IsUnreliableTaxiFrameMapId(id) then
                IndexMapName(id, name)
            end
        end
    end
end

local function HearthReadyState(player)
    player = player or {}
    if player.hearthCooldownKnown == true then
        if player.hearthReady == false then
            return "not_ready"
        end
        if player.hearthReady == true then
            return "ready"
        end
        if type(player.hearthCooldownRemaining) == "number" then
            if player.hearthCooldownRemaining > 0 then
                return "not_ready"
            end
            return "ready"
        end
        return "unknown"
    end
    if type(player.hearthCooldownRemaining) == "number" then
        if player.hearthCooldownRemaining > 0 then
            return "not_ready"
        end
        return "ready"
    end
    return "unknown"
end

local function MapInfoMatchesZone(resolved, zone, zoneCN)
    if not resolved then
        return false
    end
    local names = { lower(resolved.zone), lower(resolved.zoneCN), lower(resolved.name) }
    local targets = { lower(zone), lower(zoneCN) }
    local i, j
    for i = 1, #names do
        if names[i] then
            for j = 1, #targets do
                if targets[j] and ZoneNameEquals(names[i], targets[j]) then
                    return true
                end
            end
        end
    end
    return false
end

local function BindIsHardAvoid(place, playerFaction, byZone, byId)
    if not place or not place.mapId then
        return false
    end
    local nodes = NodesInMap(place.mapId, byZone, byId)
    local i
    for i = 1, #nodes do
        if nodes[i].capital and IsHardAvoidNode(nodes[i], playerFaction, {}) then
            return true, nodes[i]
        end
    end
    local best, bestD = nil, nil
    for i = 1, #nodes do
        local n = nodes[i]
        if HasCoords(n) and place.x and place.y then
            local dx = ToMap01(n.x) - place.x
            local dy = ToMap01(n.y) - place.y
            local d = math.sqrt(dx * dx + dy * dy)
            if bestD == nil or d < bestD then
                best, bestD = n, d
            end
        end
    end
    if best and bestD and bestD <= 0.15 and IsHardAvoidNode(best, playerFaction, {}) then
        return true, best
    end
    return false
end

local function EvaluateHearth(request, byId, byZone)
    local info = { considered = false, used = false, usable = false, reason = "no_bind", bindResolved = false }
    local player = request.player or {}
    local name = player.bindLocation
    if type(name) ~= "string" then
        return info
    end
    name = name:gsub("^%s+", ""):gsub("%s+$", "")
    if name == "" then
        return info
    end
    info.bindLocation = name
    info.considered = true
    local catalog = addon.BindLocations
    local rec = catalog and catalog.Lookup and catalog.Lookup(name)
    if not rec then
        info.reason = "unmatched_name"
        return info
    end
    local mapId = rec.mapId or Planner.ResolveZoneMapId(rec.zone) or Planner.ResolveZoneMapId(rec.zoneCN)
    if not mapId then
        local candidates = {}
        if request.origin and request.origin.mapId then
            candidates[#candidates + 1] = request.origin.mapId
        end
        local i
        local stops = request.stops or {}
        for i = 1, #stops do
            if stops[i].mapId then
                candidates[#candidates + 1] = stops[i].mapId
            end
        end
        if request._taxiSnapshot and request._taxiSnapshot.nodes then
            for i = 1, #request._taxiSnapshot.nodes do
                local n = request._taxiSnapshot.nodes[i]
                local mid = n.uiMapID or n.mapId
                -- Do not use unreliable taxi-map frames or non-zone-map
                -- coordinates as zone candidates for lining or selection.
                local x, y = n.x, n.y
                local zoneCoord = type(x) == "number" and type(y) == "number"
                    and x >= 0 and x <= 1 and y >= 0 and y <= 1
                if mid and not IsUnreliableTaxiFrameMapId(mid) and (x == nil or zoneCoord) then
                    candidates[#candidates + 1] = mid
                end
            end
        end
        for i = 1, #candidates do
            if MapInfoMatchesZone(Planner.ResolveMap(candidates[i]), rec.zone, rec.zoneCN) then
                mapId = candidates[i]
                break
            end
        end
    end
    local x, y
    if catalog.Coord01 then
        x, y = catalog.Coord01(rec)
    elseif type(rec.x) == "number" and type(rec.y) == "number" then
        x, y = rec.x / 100, rec.y / 100
    end
    if not mapId or x == nil or y == nil then
        info.reason = "unresolved_coords"
        return info
    end
    info.bindResolved = true
    info.record = rec
    info.place = {
        id = "hearthbind",
        mapId = mapId,
        x = x,
        y = y,
        label = rec.labelCN or rec.label or name,
    }
    info.confidence = rec.confidence or "client"
    if BindIsHardAvoid(info.place, player.faction, byZone, byId) then
        info.reason = "hard_avoid"
        return info
    end
    local cd = HearthReadyState(player)
    info.cooldown = cd
    if cd == "not_ready" then
        info.reason = "cooldown"
        return info
    end
    info.usable = true
    info.reason = nil
    return info
end

local function MakeHearthEdge(fromPlace, toPlace, hearth, cooldownUnknown)
    local label = (toPlace and toPlace.label) or hearth.bindLocation or "炉石绑定点"
    local warnings = {}
    AppendWarn(warnings, "untimed", "炉石内部按约 10 秒施法比较，不含加载屏，不把该秒数写入行程预计时间。")
    if cooldownUnknown then
        AppendWarn(warnings, "low_confidence", "请自行确认炉石是否已冷却完毕。")
    end
    return {
        mode = "hearth",
        from = fromPlace,
        to = toPlace,
        instruction = "建议使用炉石，返回绑定点（" .. label .. "）。请自行确认炉石可用；本插件不会代替你使用炉石。",
        estSeconds = nil,
        goldCost = "unknown",
        confidence = hearth.confidence or "client",
        requiresDiscovered = false,
        oneWay = true,
        warnings = warnings,
        _weight = HEARTH_CAST_SECONDS,
        _fromNodeId = fromPlace and fromPlace.id,
        _toNodeId = toPlace and toPlace.id,
    }
end

local function AttachHearthWarnings(list, hearth)
    if not hearth or not hearth.considered then
        return
    end
    local name = hearth.bindLocation or ""
    if hearth.reason == "unmatched_name" then
        AppendWarn(list, "low_confidence", "绑定点名称「" .. name .. "」未能匹配到旅店/绑定点表中的坐标，本次未考虑炉石，也不会编造坐标。")
    elseif hearth.reason == "unresolved_coords" then
        AppendWarn(list, "low_confidence", "已匹配到绑定点「" .. name .. "」，但无法解析其地图编号，本次未考虑炉石，也不会编造坐标。")
    elseif hearth.reason == "cooldown" then
        AppendWarn(list, "low_confidence", "炉石当前不可用（冷却中），本次未把炉石当作可走路段。")
    elseif hearth.reason == "hard_avoid" then
        AppendWarn(list, "danger_zone", "绑定点位于硬躲开的敌对区域，本次不建议回炉进入该区。")
    end
end

local function HearthSummary(hearth)
    if not hearth then
        return { considered = false, used = false, bindResolved = false }
    end
    return {
        considered = not not hearth.considered,
        used = not not hearth.used,
        bindLocation = hearth.bindLocation,
        bindResolved = not not hearth.bindResolved,
        reason = hearth.reason,
        cooldown = hearth.cooldown,
    }
end

local function OrderTour(matrix, originKey, stopIds)
    local n = #stopIds
    if n == 0 then
        return { order = {}, orderExact = true, cost = 0 }
    end
    local order, orderExact, hk
    if n <= SOFT_LIMIT then
        order, _, hk = ExactOrder(stopIds, matrix, originKey)
        orderExact = true
    else
        order = NearestNeighbor(stopIds, matrix, originKey)
        if order then
            order = TwoOpt(order, matrix, originKey)
            order = OrOpt(order, matrix, originKey)
        else
            -- NN can get stuck on a sparse asymmetric graph even when a
            -- tour exists. Held-Karp is used only as a feasibility fallback;
            -- orderExact stays false for 9-12 per contract.
            order, _, hk = ExactOrder(stopIds, matrix, originKey)
        end
        orderExact = false
    end
    if not order then
        return nil
    end
    return {
        order = order,
        orderExact = orderExact,
        cost = TourCost(order, matrix, originKey),
        hk = hk,
    }
end

function Planner.SolveOrderForTest(ids, matrix, originKey)
    return OrderTour(matrix, originKey, ids)
end

function Planner.HeldKarpForTest(ids, matrix, originKey)
    return HeldKarpTable(ids, matrix, originKey)
end

function Planner.ResolveNodeMapIdForTest(node)
    return ResolveNodeMapId(node)
end

function Planner.LearnSnapshotNodeMapsForTest(request)
    LearnSnapshotNodeMaps(request)
end

function Planner.TransportRankWeightForTest(fromNode, toNode, mode, resolvedFrom, resolvedTo)
    return TransportRankWeight(fromNode, toNode, resolvedFrom, resolvedTo, mode)
end

function Planner.LandFallbackRankYardsForTest(fromPlace, toPlace, zones)
    return LandFallbackRankYards(fromPlace, toPlace, zones)
end

function Planner.FeederZoneWidthsForHopsForTest(hops)
    hops = tonumber(hops)
    if hops == nil then
        hops = CROSS_ZONE_WALK_ZONES
    end
    if hops <= 1 then
        return TRANSIT_FEEDER_ZONES
    end
    return TRANSIT_FEEDER_ZONES + (hops - 1) * FEEDER_EXTRA_HOP_ZONES
end

function Planner.DirectLandZoneWidthsForTest(hops)
    hops = tonumber(hops)
    if hops == nil then
        return CROSS_ZONE_WALK_ZONES
    end
    return CROSS_ZONE_WALK_ZONES + math.max(0, hops - 1) * FEEDER_EXTRA_HOP_ZONES
end

local function SolveTour(graph, originKey, stopIds, n, transferPenalty)
    local keys = { originKey }
    local si
    for si = 1, n do
        keys[#keys + 1] = stopIds[si]
    end
    local matrix = {}
    local a, b
    for a = 1, #keys do
        local src = keys[a]
        local dist, reconstruct = Dijkstra(graph, src, transferPenalty)
        matrix[src] = {}
        for b = 1, #keys do
            local dest = keys[b]
            if src ~= dest then
                local path = reconstruct(dest)
                if path then
                    matrix[src][dest] = { cost = dist[dest], path = path }
                end
            end
        end
    end
    local tour = OrderTour(matrix, originKey, stopIds)
    if not tour then
        return nil
    end
    tour.matrix = matrix
    return tour
end

local function TryTour(graph, originKey, stopIds, n, transferPenalty)
    if not graph or not originKey or not (graph.adj[originKey] and #graph.adj[originKey] > 0) then
        return nil
    end
    return SolveTour(graph, originKey, stopIds, n, transferPenalty)
end

-- Official transport first; only add feeders, then direct land if the
-- tour is still disconnected. The "sea" stage calls a sealed no-op
-- (AddProvisionalSeaLinks) and must not invent sailings.
local function AugmentUntilRoutable(graph, virtPlaces, newVirts, pack, byId, request, profile, exceptionIds, playerFaction, level, originKey, stopIds, n, hostilePair, already, transferPenalty)
    already = already or { feeders = false, direct = false, sea = false }
    if transferPenalty == nil then
        transferPenalty = (profile and profile.transferPenalty) or 0
    end
    -- New virtuals added after an earlier official/feeder graph exists
    -- (notably a hearth bind in another zone) still need last-mile
    -- feeders before we reuse the existing tour. Otherwise TryTour would
    -- immediately return the old origin path and never connect the bind.
    if already.feeders and newVirts then
        AddTransitFeeders(graph, newVirts, virtPlaces, pack, request, profile, exceptionIds, playerFaction, level, hostilePair)
    end
    local tour = TryTour(graph, originKey, stopIds, n, transferPenalty)
    if tour then
        return tour, already
    end
    if not already.feeders then
        AddTransitFeeders(graph, newVirts or virtPlaces, virtPlaces, pack, request, profile, exceptionIds, playerFaction, level, hostilePair)
        already.feeders = true
        -- Phase 2 no longer early-returns. When Phase 3 still has to add
        -- direct land, that branch will call TryTour once and would
        -- overwrite a solve here. Only solve at the end of Phase 2 when
        -- direct land has already been added.
        if already.direct then
            tour = TryTour(graph, originKey, stopIds, n, transferPenalty)
        end
        -- Do not return yet: a feeder-stage path may only be connected by a
        -- long official detour (boats around a locked local transit node).
        -- Phase 3 direct land between virtuals must still be able to compete.
        -- Weights keep official flight/tram/boat preferred when they are
        -- actually useful.
    end
    if not already.direct then
        AddDirectLandFallbacks(graph, newVirts or virtPlaces, virtPlaces, level, hostilePair)
        already.direct = true
        tour = TryTour(graph, originKey, stopIds, n, transferPenalty) or tour
        if tour then
            return tour, already
        end
    elseif newVirts then
        AddDirectLandFallbacks(graph, newVirts, virtPlaces, level, hostilePair)
        tour = TryTour(graph, originKey, stopIds, n, transferPenalty) or tour
        if tour then
            return tour, already
        end
    elseif tour then
        return tour, already
    end
    if not already.sea then
        AddProvisionalSeaLinks(graph, virtPlaces, pack, byId, request, profile, exceptionIds, playerFaction)
        already.sea = true
        tour = TryTour(graph, originKey, stopIds, n, transferPenalty)
    end
    return tour, already
end

local function PointMapId(index, order, origin, stopById)
    if index == 0 then
        return origin and origin.mapId
    end
    local stop = stopById[order[index]]
    return stop and (stop.mapId or stop.uiMapID)
end

local function PointContinent(mapId)
    if mapId == nil then
        return nil
    end
    return ContinentOfMap(mapId)
end

-- T at visit index k (1-based) causes a zone reversal when a point before it
-- (origin or an earlier stop) and a later selected stop share a uiMapID, and
-- T itself is on a different map. Same idea for continents when both sides
-- and T have a known continent.
local function ReversalReasons(order, origin, stopById, k)
    local zone, continent = false, false
    local mapK = PointMapId(k, order, origin, stopById)
    local contK = PointContinent(mapK)
    local i, j
    for i = 0, k - 1 do
        local mapI = PointMapId(i, order, origin, stopById)
        local contI = PointContinent(mapI)
        for j = k + 1, #order do
            local mapJ = PointMapId(j, order, origin, stopById)
            local contJ = PointContinent(mapJ)
            if mapI ~= nil and mapJ ~= nil and mapK ~= nil and mapI == mapJ and mapK ~= mapI then
                zone = true
            end
            if contI and contJ and contK and contI == contJ and contK ~= contI then
                continent = true
            end
        end
    end
    return zone, continent
end

local function PrimaryDetourReason(reasons)
    local rank = { continent_reversal = 1, zone_reversal = 2, cost_increase = 3 }
    local best, bestR = nil, nil
    local i
    for i = 1, #reasons do
        local r = rank[reasons[i]] or 9
        if bestR == nil or r < bestR then
            best, bestR = reasons[i], r
        end
    end
    return best
end

-- Evaluate obvious detours on an already-chosen all-stop tour.
-- Cost uses the planner's internal graph weight, never invented seconds.
function Planner.EvaluateDetours(order, matrix, originKey, origin, stops, fullCost, hk)
    local detourStops, costHits, allStats, stopById = {}, {}, {}, {}
    local i
    if type(stops) == "table" then
        if stops[1] then
            for i = 1, #stops do
                if stops[i].id then
                    stopById[stops[i].id] = stops[i]
                end
            end
        else
            stopById = stops
        end
    end
    if not order or #order <= 1 then
        return detourStops
    end
    if not hk then
        hk = matrix and HeldKarpTable(order, matrix, originKey) or nil
    end
    for i = 1, #order do
        local rest = {}
        local j
        for j = 1, #order do
            if j ~= i then
                rest[#rest + 1] = order[j]
            end
        end
        local extra, ratio, restCost
        if #rest > 0 and type(fullCost) == "number" and matrix then
            restCost = hk and hk.costOfList(rest) or nil
            if type(restCost) ~= "number" then
                local restTour = OrderTour(matrix, originKey, rest)
                restCost = restTour and restTour.cost or nil
            end
            if type(restCost) == "number" then
                extra = fullCost - restCost
                if restCost > 0 then
                    ratio = extra / restCost
                    if extra >= (DETOUR_COST_RATIO * restCost) then
                        costHits[order[i]] = true
                    end
                end
                allStats[order[i]] = {
                    extra = extra,
                    restCost = restCost,
                    ratio = ratio,
                }
            end
        end
    end
    -- Uniqueness guard: if every stop passes 20%, the trip is evenly composed
    -- and none is a distinctive cost detour. The threshold stays 20%.
    local costCount = 0
    local id
    for id, _ in pairs(costHits) do
        costCount = costCount + 1
    end
    local allowCost = costCount > 0 and costCount < #order
    -- Same-map majority: endpoints of a tight same-map tour often pass
    -- 20% of a tiny remainder without being distinctive. The 20% ratio is
    -- unchanged; this only suppresses when more than half the stops would
    -- be flagged and all stops share the origin's map. Reversal reasons
    -- still apply.
    if allowCost and costCount * 2 > #order then
        local originMap = origin and origin.mapId or nil
        local allSame, k = true, nil
        for k = 1, #order do
            local st = stopById[order[k]]
            local sm = st and (st.mapId or st.uiMapID)
            if sm == nil or (originMap ~= nil and sm ~= originMap) then
                allSame = false
                break
            end
            if originMap == nil then
                originMap = sm
            end
        end
        if allSame and originMap ~= nil then
            allowCost = false
        end
    end

    for i = 1, #order do
        local id = order[i]
        local reasons = {}
        local zoneRev, contRev = ReversalReasons(order, origin, stopById, i)
        if contRev then
            reasons[#reasons + 1] = "continent_reversal"
        end
        if zoneRev then
            reasons[#reasons + 1] = "zone_reversal"
        end
        local hit = allowCost and costHits[id] or nil
        if hit then
            reasons[#reasons + 1] = "cost_increase"
        end
        -- Cost fields are still reported when computed, even if the uniqueness
        -- guard suppressed cost_increase, so the UI can show the numbers.
        -- Reuse allStats from the first pass; do not rebuild the tour.
        local stats = allStats[id]
        if #reasons > 0 then
            local stop = stopById[id] or {}
            local rec = {
                id = id,
                label = stop.label or stop.title,
                reason = PrimaryDetourReason(reasons),
                reasons = reasons,
                costUnit = "internal",
            }
            if stats then
                rec.extraInternalCost = stats.extra
                rec.remainingInternalCost = stats.restCost
                rec.costRatio = stats.ratio
            end
            if rec.extraInternalCost == nil then
                rec.costUnit = nil
            end
            detourStops[#detourStops + 1] = rec
        end
    end
    return detourStops
end

function Planner.DetourCostRatio()
    return DETOUR_COST_RATIO
end

local function AnnotateDetourFlags(segments, detourIds)
    local i, j
    for i = 1, #(segments or {}) do
        local seg = segments[i]
        local mark = (seg.toStopId and detourIds[seg.toStopId]) or (seg.fromStopId and detourIds[seg.fromStopId])
        seg.isDetour = not not mark
        for j = 1, #(seg.legs or {}) do
            seg.legs[j].isDetour = not not mark
        end
    end
end

local function PlanOnce(request, profile)
    local pack, byId, byZone = IndexData()
    local rawStops = request.stops or {}
    local nAll = #rawStops
    if nAll == 0 then
        return emptyResult("empty", nil, "没有停靠点。", 0)
    end
    if nAll > HARD_LIMIT then
        return emptyResult("over_cap", "too_many_stops", "停靠点超过硬顶 12，请先缩范围。", nAll)
    end
    local origin = request.origin
    if not origin or origin.mapId == nil or origin.x == nil or origin.y == nil then
        return emptyResult("infeasible", "NO_PLAYER_POSITION", "读不到起点位置（origin）。", nAll)
    end
    local stops, missingList, allIds = {}, {}, {}
    local mi
    for mi = 1, nAll do
        local s = rawStops[mi]
        allIds[#allIds + 1] = s.id or s.stopId
        if s.mapId == nil or s.x == nil or s.y == nil then
            missingList[#missingList + 1] = {
                stopId = s.id or s.stopId,
                title = s.label or s.title,
                reason = s.missingCoordsReason or "MISSING_COORDS",
            }
        else
            stops[#stops + 1] = s
        end
    end
    if #stops == 0 then
        return emptyResult("infeasible", "missing_coords", "停靠点都缺少坐标，不会编造坐标。", nAll, {
            missingCoords = missingList,
            requestStopIds = allIds,
        })
    end
    request._missingCoords = missingList
    request._requestStopIds = allIds
    local n = #stops
    -- 9-12: planner uses approximate order (orderExact=false). The plugin
    -- prompts before calling when allowApproximateOrder is not set.

    local playerFaction = request.player.faction
    local level = request.player.level or 1
    -- Zone bindings and the current taxi snapshot must be in place before
    -- markExceptionsInto: NodesInMap already consults ResolveNodeMapId,
    -- which reads zoneToMapId and snapshotMapByName. Learning after the
    -- first mark would reuse the previous request's leftover snapshot.
    ImportPersistedMapNames()
    LearnSnapshotNodeMaps(request)
    local exceptionIds = {}
    -- Mark static nodes very close to origin/stops in the same zone as exceptions (destinations).
    local function markExceptionsInto(target, mapId, x, y)
        local nodes = NodesInMap(mapId, byZone, byId)
        local place = { mapId = mapId, x = x, y = y }
        local i
        for i = 1, #nodes do
            local nd = nodes[i]
            if nd.capital == true then
                target[nd.id] = true
            elseif HasCoords(nd) and PlacesWithin(place, PlaceFromNode(nd, mapId), LOCAL_TOWN_EPS) then
                target[nd.id] = true
            end
        end
    end
    Planner._lastExceptionIds = exceptionIds
    Planner._lastHearthExceptionIds = nil
    markExceptionsInto(exceptionIds, request.origin.mapId, request.origin.x, request.origin.y)
    local si
    for si = 1, n do
        markExceptionsInto(exceptionIds, stops[si].mapId, stops[si].x, stops[si].y)
    end

    local graph = NewGraph()
    local discovery = BuildDiscovery(request, byId)
    local mapOfNode = {}

    local originKey = "origin"
    local originPlace = { id = "origin", mapId = request.origin.mapId, x = request.origin.x, y = request.origin.y, label = "当前位置" }
    local originResolved = Planner.ResolveMap(request.origin.mapId)
    ConnectVirtual(graph, originKey, originPlace, originResolved, level, pack, byId, byZone, exceptionIds, playerFaction, profile, request, discovery)

    local virtOf = {}
    local virtPlaces = { { id = originKey, place = originPlace } }
    for si = 1, n do
        local s = stops[si]
        local vid = s.id
        virtOf[s.id] = vid
        local place = PlaceFromStop(s)
        local resolved = Planner.ResolveMap(s.mapId)
        ConnectVirtual(graph, vid, place, resolved, level, pack, byId, byZone, exceptionIds, playerFaction, profile, request, discovery)
        virtPlaces[#virtPlaces + 1] = { id = vid, place = place }
    end

    FillStaticEdges(graph, request, profile, pack, byId, exceptionIds, discovery, mapOfNode)
    AddSameMapVirtualWalks(graph, virtPlaces, virtPlaces, level)

    local stopIds = {}
    for si = 1, n do
        stopIds[si] = stops[si].id
    end

    -- Reachability on the official transport graph (hard-avoid still applied),
    -- used to tell a missing-data land fallback from one forced by hostility.
    local preLandReach = {}
    local pi, pj
    for pi = 1, #virtPlaces do
        local reached = ReachableFrom(graph, virtPlaces[pi].id)
        preLandReach[virtPlaces[pi].id] = {}
        for pj = 1, #virtPlaces do
            if pi ~= pj then
                preLandReach[virtPlaces[pi].id][virtPlaces[pj].id] = reached[virtPlaces[pj].id] == true
            end
        end
    end
    local relaxedReach = nil
    local function hostilePair(idA, idB)
        if preLandReach[idA] and preLandReach[idA][idB] then
            return false
        end
        if not relaxedReach then
            relaxedReach = {}
            local needRelax = false
            local a, b
            for a = 1, #virtPlaces do
                for b = 1, #virtPlaces do
                    if a ~= b and not (preLandReach[virtPlaces[a].id] and preLandReach[virtPlaces[a].id][virtPlaces[b].id]) then
                        needRelax = true
                    end
                end
            end
            if needRelax then
                local relaxEx = {}
                local k
                for k = 1, #pack.nodes do
                    if pack.nodes[k].id then
                        relaxEx[pack.nodes[k].id] = true
                    end
                end
                local rg = NewGraph()
                ConnectVirtual(rg, originKey, originPlace, originResolved, level, pack, byId, byZone, relaxEx, playerFaction, profile, request, discovery)
                for k = 1, n do
                    local s = stops[k]
                    ConnectVirtual(rg, s.id, PlaceFromStop(s), Planner.ResolveMap(s.mapId), level, pack, byId, byZone, relaxEx, playerFaction, profile, request, discovery)
                end
                FillStaticEdges(rg, request, profile, pack, byId, relaxEx, discovery, {})
                AddSameMapVirtualWalks(rg, virtPlaces, virtPlaces, level)
                for k = 1, #virtPlaces do
                    local reached = ReachableFrom(rg, virtPlaces[k].id)
                    relaxedReach[virtPlaces[k].id] = {}
                    local m
                    for m = 1, #virtPlaces do
                        if k ~= m then
                            relaxedReach[virtPlaces[k].id][virtPlaces[m].id] = reached[virtPlaces[m].id] == true
                        end
                    end
                end
            end
        end
        return relaxedReach[idA] and relaxedReach[idA][idB] and true or false
    end

    local already = { feeders = false, direct = false, sea = false }
    local transferPenalty = (profile and profile.transferPenalty) or 0
    local without
    without, already = AugmentUntilRoutable(graph, virtPlaces, virtPlaces, pack, byId, request, profile, exceptionIds, playerFaction, level, originKey, stopIds, n, hostilePair, already, transferPenalty)

    local function FirstPathMode(tour, fromKey)
        local first = tour and tour.order and tour.order[1]
        local cell = first and tour.matrix and tour.matrix[fromKey] and tour.matrix[fromKey][first]
        local path = cell and cell.path
        return path and path[1] and path[1].mode
    end

    -- Independent hearth branch: clean graph, bind is the search origin,
    -- Phase 1-3 run on their own already table. Later stops cannot borrow
    -- a bidirectional hearthbind shortcut on the without graph.
    local hearth = EvaluateHearth(request, byId, byZone)
    local function PlanHearthBranch()
        -- Hearth branch exemptions come from stops only. The original
        -- origin (e.g. an opposing capital the player is leaving) must
        -- not stay exempt after the player hearths away.
        local hearthEx = {}
        local hi
        for hi = 1, n do
            markExceptionsInto(hearthEx, stops[hi].mapId, stops[hi].x, stops[hi].y)
        end
        Planner._lastHearthExceptionIds = hearthEx
        local hg = NewGraph()
        local bindResolved = Planner.ResolveMap(hearth.place.mapId)
        ConnectVirtual(hg, "hearthbind", hearth.place, bindResolved, level, pack, byId, byZone, hearthEx, playerFaction, profile, request, discovery)
        local hVirts = { { id = "hearthbind", place = hearth.place } }
        local si
        for si = 1, n do
            local s = stops[si]
            local place = PlaceFromStop(s)
            ConnectVirtual(hg, s.id, place, Planner.ResolveMap(s.mapId), level, pack, byId, byZone, hearthEx, playerFaction, profile, request, discovery)
            hVirts[#hVirts + 1] = { id = s.id, place = place }
        end
        FillStaticEdges(hg, request, profile, pack, byId, hearthEx, discovery, {})
        AddSameMapVirtualWalks(hg, hVirts, hVirts, level)
        local hAlready = { feeders = false, direct = false, sea = false }
        local tour = select(1, AugmentUntilRoutable(hg, hVirts, hVirts, pack, byId, request, profile, hearthEx, playerFaction, level, "hearthbind", stopIds, n, nil, hAlready, transferPenalty))
        if not tour or not tour.order or not tour.matrix then
            return nil
        end
        local unknownCd = (hearth.cooldown == "unknown")
        local hearthEdge = MakeHearthEdge(originPlace, hearth.place, hearth, unknownCd)
        tour.matrix[originKey] = tour.matrix[originKey] or {}
        local si2
        for si2 = 1, n do
            local dest = stopIds[si2]
            local cell = tour.matrix["hearthbind"] and tour.matrix["hearthbind"][dest]
            if cell then
                local path = { hearthEdge }
                local pi
                for pi = 1, #(cell.path or {}) do
                    path[#path + 1] = cell.path[pi]
                end
                tour.matrix[originKey][dest] = { cost = HEARTH_CAST_SECONDS + cell.cost, path = path }
            end
        end
        local first = tour.order[1]
        if not (tour.matrix[originKey] and tour.matrix[originKey][first]) then
            return nil
        end
        tour.cost = HEARTH_CAST_SECONDS + (tour.cost or 0)
        -- tour.hk was built from "hearthbind", so costOfList does not
        -- include the cast. chosen.cost already has +HEARTH_CAST_SECONDS;
        -- wrap costOfList to keep EvaluateDetours leave-one-out aligned
        -- (empty list stays 0; do not recompute the table).
        if tour.hk then
            local innerCostOfList = tour.hk.costOfList
            tour.hk.costOfList = function(list)
                if type(list) ~= "table" or #list == 0 then
                    return 0
                end
                local c = innerCostOfList(list)
                if c == nil then
                    return nil
                end
                return HEARTH_CAST_SECONDS + c
            end
        end
        return tour
    end

    local with = nil
    if hearth.usable then
        with = PlanHearthBranch()
    end

    if not without and not with then
        local why = DescribeUnreachable(request.origin, stops)
        local extraFail = {}
        AttachHearthWarnings(extraFail, hearth)
        local r = emptyResult("infeasible", "no_path", why, request._requestStopIds and #request._requestStopIds or n, { hearth = HearthSummary(hearth), warnings = extraFail, missingCoords = request._missingCoords or {}, requestStopIds = request._requestStopIds or allIds })
        return r
    end

    local chosen
    if with and with.cost and (not without or without.cost == nil or (with.cost + 0.0001) < without.cost)
        and FirstPathMode(with, originKey) == "hearth" then
        chosen = with
        hearth.used = true
        hearth.reason = nil
    else
        chosen = without
        if hearth.usable then
            hearth.reason = "not_better"
        end
    end

    local order, orderExact, matrix = chosen.order, chosen.orderExact, chosen.matrix

    -- Destination-in-hostile warnings.
    local extra = {}
    AttachHearthWarnings(extra, hearth)
    for si = 1, n do
        local stopPlace = { mapId = stops[si].mapId, x = stops[si].x, y = stops[si].y }
        local nodes = NodesInMap(stops[si].mapId, byZone, byId)
        local j
        for j = 1, #nodes do
            local nd = nodes[j]
            local near = nd.capital == true or (HasCoords(nd) and PlacesWithin(stopPlace, PlaceFromNode(nd, stops[si].mapId), LOCAL_TOWN_EPS))
            if near then
                local w = DestinationWarning(nd, playerFaction)
                if w then
                    AppendWarn(extra, w.kind, w.text)
                end
            end
        end
    end

    local segments = Stitch(order, matrix, originKey)
    AnnotateLearnFlightWarnings(extra, segments, originPlace, stops, byZone, byId, discovery)
    local total, warnings = TotalOf(segments, extra)
    if not orderExact then
        AppendWarn(warnings, "low_confidence", "停靠点为 9–12 个，访问顺序为近似解，不是精确最优。")
    end
    local detourStops = Planner.EvaluateDetours(order, matrix, originKey, request.origin, stops, chosen.cost, chosen.hk)
    local detourIds = {}
    local di
    for di = 1, #detourStops do
        detourIds[detourStops[di].id] = detourStops[di]
    end
    AnnotateDetourFlags(segments, detourIds)
    if #detourStops > 0 then
        AppendWarn(warnings, "detour", "有 " .. tostring(#detourStops) .. " 处停靠为明显绕路，仍会列入访问顺序，不会丢弃。")
    end
    return {
        contractVersion = (addon.CONTRACT_VERSION or "0.1"),
        dataVersion = "0.1.0",
        status = "ok",
        ok = true,
        reason = nil,
        message = "已规划建议路线。",
        defaultStopLimit = SOFT_LIMIT,
        hardStopLimit = HARD_LIMIT,
        stopCount = request._requestStopIds and #request._requestStopIds or n,
        orderExact = orderExact,
        visitOrder = order,
        segments = segments,
        totalEstSeconds = total,
        warnings = warnings,
        missingCoords = request._missingCoords or {},
        requestStopIds = request._requestStopIds or order,
        currentLegIndex = 1,
        hearth = HearthSummary(hearth),
        detourStops = detourStops,
        internalTourCost = chosen.cost,
        internalCostUnit = "internal",
    }
end

local function TraitsFor(result)
    local traits = {}
    if result.totalEstSeconds ~= nil then
        local m = math.floor(result.totalEstSeconds / 60)
        local s = math.floor(result.totalEstSeconds - m * 60)
        if m > 0 then
            traits[#traits + 1] = string.format("预计时间约 %d 分 %d 秒", m, s)
        else
            traits[#traits + 1] = string.format("预计时间约 %d 秒", s)
        end
    else
        traits[#traits + 1] = "部分路段无计时（不虚构飞点或船运时间）"
    end
    local modes, transfer = {}, 0
    local seen = {}
    local i, j
    local prevTransit = nil
    for i = 1, #result.segments do
        -- A new segment starts at a stop already reached. Do not merge
        -- independent flights / boats across that visit.
        prevTransit = nil
        local legs = result.segments[i].legs or {}
        for j = 1, #legs do
            local leg = legs[j]
            local m = leg.mode
            if m == "walk" or m == "ride" then
                prevTransit = nil
            elseif m ~= nil then
                local merge = false
                if prevTransit then
                    if prevTransit.mode == "flight" and m == "flight" then
                        merge = true
                    elseif prevTransit.mode == "boat" and m == "boat" and leg.stayAboard == true
                        and prevTransit.cycleId and prevTransit.cycleId == leg.cycleId then
                        merge = true
                    end
                end
                if not merge then
                    transfer = transfer + 1
                end
                prevTransit = leg
                if not seen[m] then
                    seen[m] = true
                    local label = ({ flight = "飞", boat = "船", zeppelin = "飞艇", tram = "地铁", portal = "传送门", hearth = "炉石" })[m] or m
                    modes[#modes + 1] = label
                end
            end
        end
    end
    if #modes > 0 then
        traits[#traits + 1] = "主要交通：" .. table.concat(modes, "、")
    else
        traits[#traits + 1] = "主要交通：步行或骑乘"
    end
    traits[#traits + 1] = "换乘 " .. tostring(transfer) .. " 次"
    if result.orderExact then
        traits[#traits + 1] = "精确访问顺序"
    else
        traits[#traits + 1] = "近似访问顺序"
    end
    if result.detourStops and #result.detourStops > 0 then
        traits[#traits + 1] = "明显绕路 " .. tostring(#result.detourStops) .. " 处（仍会前往）"
    end
    if result.warnings and #result.warnings > 0 then
        local kinds = {}
        local seenk = {}
        for i = 1, #result.warnings do
            local k = result.warnings[i].kind
            if not seenk[k] then
                seenk[k] = true
                kinds[#kinds + 1] = k
            end
        end
        traits[#traits + 1] = "警告：" .. table.concat(kinds, "、")
    end
    return traits
end

function Planner.TraitsForTest(result)
    return TraitsFor(result)
end

local function Signature(result)
    if not result or result.status ~= "ok" then
        return nil
    end
    local parts = { table.concat(result.visitOrder or {}, ",") }
    local i, j
    for i = 1, #result.segments do
        local legs = result.segments[i].legs or {}
        local ms = {}
        for j = 1, #legs do
            ms[#ms + 1] = legs[j].mode
            if legs[j].from and legs[j].from.id then
                ms[#ms + 1] = legs[j].from.id
            end
            if legs[j].to and legs[j].to.id then
                ms[#ms + 1] = legs[j].to.id
            end
        end
        parts[#parts + 1] = table.concat(ms, "-")
    end
    return table.concat(parts, "|")
end

local function MapSource(kind, source)
    if source then
        return source
    end
    if kind == "quest_progress" then
        return "quest_objective"
    end
    if kind == "map_point" then
        return "user"
    end
    return kind
end

function Planner.NormalizeRequest(raw)
    raw = raw or {}
    local player = raw.player or {}
    local faction = player.faction
    if type(faction) == "string" then
        faction = string.lower(faction)
    end
    local origin = raw.origin
    if not origin and (player.mapId or player.uiMapID) then
        origin = { mapId = player.mapId or player.uiMapID, x = player.x, y = player.y }
    end
    local stops = {}
    local list = raw.stops or {}
    local i
    for i = 1, #list do
        local s = list[i]
        stops[i] = {
            id = s.id or s.stopId,
            source = MapSource(s.kind, s.source),
            questId = s.questId or s.questID,
            mapId = s.mapId or s.uiMapID,
            x = s.x,
            y = s.y,
            label = s.label or s.title,
            hasOfficialCoords = s.hasOfficialCoords,
            missingCoordsReason = s.missingCoordsReason,
        }
    end
    local allow = raw.allowApproximateOrder
    if allow == nil and raw.options then
        allow = raw.options.allowApproximateOrder
    end
    local avoidHostile = player.avoidHostilePlayers
    if avoidHostile == nil and raw.options then
        avoidHostile = raw.options.avoidHostilePlayers
    end
    return {
        contractVersion = raw.contractVersion or (addon.CONTRACT_VERSION or "0.1"),
        requestedAt = raw.requestedAt,
        origin = origin,
        player = {
            faction = faction,
            level = player.level,
            classToken = player.classToken,
            discoveredTaxiNodes = player.discoveredTaxiNodes,
            ruleSet = player.ruleSet or "normal",
            avoidHostilePlayers = not not avoidHostile,
            bindLocation = player.bindLocation,
            hearthCooldownKnown = player.hearthCooldownKnown,
            hearthReady = player.hearthReady,
            hearthCooldownRemaining = player.hearthCooldownRemaining,
        },
        stops = stops,
        taxi = raw.taxi,
        options = raw.options,
        allowApproximateOrder = allow,
        _taxiSnapshot = raw.taxi or raw._taxiSnapshot,
        _playerClass = player.classToken or raw._playerClass,
    }
end

local function KindFromMode(mode)
    if mode == "flight" then
        return "taxi"
    end
    if mode == "ride" then
        return "walk"
    end
    if mode == "zeppelin" then
        return "boat"
    end
    return mode
end

local function ProjectLegs(result)
    local flat = {}
    local segs = result.segments or {}
    local i, j, idx
    idx = 0
    for i = 1, #segs do
        local legs = segs[i].legs or {}
        for j = 1, #legs do
            local leg = legs[j]
            idx = idx + 1
            local to = leg.to or {}
            leg.kind = KindFromMode(leg.mode)
            leg.detail = leg.instruction
            leg.label = to.label or leg.label
            leg.uiMapID = to.mapId
            leg.x = to.x
            leg.y = to.y
            leg.fromStopId = segs[i].fromStopId
            leg.toStopId = segs[i].toStopId
            leg.canSetWaypoint = (to.mapId ~= nil and to.x ~= nil and to.y ~= nil)
            leg.legIndex = idx
            if leg.stayAboard and not leg.warning then
                leg.warning = "请留在船上多坐一站。"
            end
            flat[#flat + 1] = leg
        end
    end
    result.legs = flat
    -- Compatibility placeholder only; display layer must derive the current
    -- segment from visitOrder and player position, not this field.
    result.currentLegIndex = 1
    return result
end

function Planner.Plan(request, profileName)
    local profiles = {
        fastest = { name = "fastest", transferPenalty = 0, boatPenalty = 0, hostilePenalty = 0 },
        fewer_transfers = { name = "fewer_transfers", transferPenalty = 380, boatPenalty = 260, hostilePenalty = 0 },
        avoid_hostile = { name = "avoid_hostile", transferPenalty = 0, boatPenalty = 0, hostilePenalty = 850 },
    }
    local profile = profiles[profileName or "fastest"] or profiles.fastest
    local req = Planner.NormalizeRequest(request)
    local result = PlanOnce(req, profile)
    return ProjectLegs(result)
end

function Planner.PlanBundle(request)
    request = Planner.NormalizeRequest(request)
    local n = request.stops and #request.stops or 0
    local specs = {
        { id = "alt1", title = "最快（时间最可比）", profile = "fastest" },
        { id = "alt2", title = "少坐船或少换乘", profile = "fewer_transfers" },
        { id = "alt3", title = "更躲开敌对区域", profile = "avoid_hostile" },
    }
    local alts, seen = {}, {}
    local i
    for i = 1, #specs do
        local result = Planner.Plan(request, specs[i].profile)
        if result.status == "ok" then
            local sig = Signature(result)
            if sig and not seen[sig] then
                seen[sig] = true
                alts[#alts + 1] = {
                    id = "alt" .. tostring(#alts + 1),
                    profile = specs[i].profile,
                    title = specs[i].title,
                    traits = TraitsFor(result),
                    totalEstSeconds = result.totalEstSeconds,
                    result = result,
                }
            end
        elseif #alts == 0 and i == 1 then
            -- First profile failed: return that failure as primary, no fake alts.
            return { primary = result, alternatives = {}, needsApproximateConfirmation = false }
        end
    end
    if #alts == 0 then
        local failed = Planner.Plan(request, "fastest")
        return { primary = failed, alternatives = {}, needsApproximateConfirmation = false }
    end
    -- Prefer the comparable-time winner as primary (already first if ok).
    -- Re-number ids in insertion order.
    for i = 1, #alts do
        alts[i].id = "alt" .. tostring(i)
    end
    return {
        primary = alts[1].result,
        alternatives = alts,
        needsApproximateConfirmation = false,
    }
end

-- Display-layer helpers (not part of RouteResult).
-- Wording is owned by Locale; fallbacks keep the same zhCN if Locale is absent
-- (offline planner tests load this file on its own).
local PROGRESS_STATUS_LABEL = {
    visited = (addon.L and addon.L.PROGRESS_VISITED) or "已过",
    current = (addon.L and addon.L.PROGRESS_CURRENT) or "当前",
    pending = (addon.L and addon.L.PROGRESS_PENDING) or "未到",
}

function Planner.DeriveProgress(result, playerPos)
    -- Monotonic progress stored on the result: leaving stop 1 does not
    -- bounce back, and standing at stop 3 does not mark 1 and 2 visited.
    -- Display-only; does not move the player.
    local stops = {}
    if not result or not result.visitOrder then
        return stops, nil
    end
    local currentIdx = 1
    local visited = 0
    if result.status == "ok" and #result.visitOrder > 0 then
        visited = result._progressVisited or 0
        if playerPos and playerPos.mapId and playerPos.x and playerPos.y then
            local nextIdx = visited + 1
            while nextIdx <= #result.visitOrder do
                local seg = result.segments and result.segments[nextIdx]
                local last = seg and seg.legs and seg.legs[#seg.legs]
                local p = last and last.to or nil
                local arrived = false
                if p and p.mapId == playerPos.mapId and p.x and p.y then
                    local dx, dy = p.x - playerPos.x, p.y - playerPos.y
                    if dx * dx + dy * dy <= ARRIVE_EPS_SQ then
                        arrived = true
                    end
                end
                if not arrived then
                    break
                end
                visited = nextIdx
                result._progressVisited = visited
                nextIdx = visited + 1
            end
        end
        if visited >= #result.visitOrder then
            currentIdx = #result.visitOrder
        else
            currentIdx = visited + 1
        end
    end
    local i
    for i = 1, #result.visitOrder do
        local status
        if result.status ~= "ok" then
            status = "pending"
        elseif visited >= #result.visitOrder or i <= visited then
            status = "visited"
        elseif i == currentIdx then
            status = "current"
        else
            status = "pending"
        end
        local label = PROGRESS_STATUS_LABEL[status]
        stops[i] = { id = result.visitOrder[i], status = status, statusLabel = label, visitIndex = i }
    end
    local currentSegment = nil
    if result.segments and result.segments[currentIdx] then
        currentSegment = result.segments[currentIdx]
    end
    return stops, currentIdx, currentSegment
end

if addon.RouteData and addon.RouteData.RegisterPlanner then
    addon.RouteData.RegisterPlanner(Planner.Plan)
end

return Planner
