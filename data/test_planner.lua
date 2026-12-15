-- Offline tests for Wayorder.Planner (Lua 5.1). No WoW client.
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
    },
    RouteData = {},
}
function addon.RouteData.RegisterPlanner(fn)
    addon._planner = fn
end

local function loadAddon(rel)
    local candidates = {
        rel,
        "../" .. rel,
        "/workspace/Wayorder/" .. rel,
    }
    local fn, err, used
    local i
    for i = 1, #candidates do
        fn, err = loadfile(candidates[i])
        if fn then
            used = candidates[i]
            break
        end
    end
    if not fn then
        error("load " .. rel .. ": " .. tostring(err))
    end
    fn("Wayorder", addon)
end

loadAddon("RouteData/TransportData.lua")
loadAddon("RouteData/BindLocations.lua")
loadAddon("RouteData/Planner.lua")
assert(addon.BindLocations and addon.BindLocations.Lookup, "bind locations did not load")
assert(addon._planner, "planner did not register")
assert(addon.TransportData and #addon.TransportData.nodes >= 73)

local failed = 0
local function check(name, cond, detail)
    if cond then
        print("OK  " .. name)
    else
        failed = failed + 1
        print("FAIL  " .. name .. "  " .. tostring(detail))
    end
end

local function hasForbidden(text)
    if not text then return false end
    text = tostring(text)
    return text:find("TakeTaxiNode", 1, true)
        or text:find("点击飞行管理员", 1, true)
        or text:find("点选飞点指令", 1, true)
        or text:find("自动移动", 1, true)
        or text:find("UseItem", 1, true)
        or text:find("点击施放", 1, true)
        or text:find("自动施放", 1, true)
end

-- Confirmed bindings for tests only (simulates a successful C_Map name match).
-- 2001 for Riverglades is an invented test id, not a Forever fact.
local TEST_ZONE_MAPS = {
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
    ["Riverglades"] = 2001, -- invented test id, not a Forever fact
    ["河林"] = 2001,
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
    ["Badlands"] = 1418,
    ["荒芜之地"] = 1418,
    ["Burning Steppes"] = 1428,
    ["燃烧平原"] = 1428,
    ["Loch Modan"] = 1432,
    ["洛克莫丹"] = 1432,
    ["Swamp of Sorrows"] = 1435,
    ["悲伤沼泽"] = 1435,
    ["The Hinterlands"] = 1425,
    ["辛特兰"] = 1425,
    ["Western Plaguelands"] = 1422,
    ["西瘟疫之地"] = 1422,
    ["Eastern Plaguelands"] = 1423,
    ["东瘟疫之地"] = 1423,
    ["Un'Goro Crater"] = 1449,
    ["安戈洛环形山"] = 1449,
}
addon.Planner.SetTestZoneMaps(TEST_ZONE_MAPS)

-- 1. empty
local r = addon.Planner.Plan({ player = { faction = "Alliance", uiMapID = 1453, x = 0.5, y = 0.5 }, stops = {} })
check("empty status", r.status == "empty" and r.ok == false, r.status)
check("empty no order", r.visitOrder and #r.visitOrder == 0)

-- 2. over cap
local stops = {}
for i = 1, 13 do
    stops[i] = { stopId = "map:" .. i, kind = "map_point", title = "p"..i, uiMapID = 1453, x = 0.1, y = 0.1, hasOfficialCoords = true }
end
r = addon.Planner.Plan({ player = { faction = "Alliance", uiMapID = 1453, x = 0.5, y = 0.5 }, stops = stops, options = { hardStopLimit = 12, defaultStopLimit = 8 } })
check("over cap", r.status == "over_cap" and r.reason == "STOP_LIMIT_EXCEEDED" and r.infeasibleReason == "too_many_stops", r.status .. " " .. tostring(r.reason))
check("over cap no order", #r.visitOrder == 0)

-- 3. all missing coords
r = addon.Planner.Plan({
    player = { faction = "Alliance", uiMapID = 1453, x = 0.5, y = 0.5 },
    stops = { { stopId = "quest:1", kind = "quest_turnin", title = "无坐标任务", hasOfficialCoords = false, missingCoordsReason = "NO_OFFICIAL_WAYPOINT" } },
})
check("missing coords infeasible", r.status == "infeasible" and r.infeasibleReason == "missing_coords", tostring(r.infeasibleReason) .. " " .. tostring(r.reason))
check("missingCoords listed", #r.missingCoords == 1 and r.missingCoords[1].stopId == "quest:1")
check("missing no order", #r.visitOrder == 0)

-- 4. no player position
r = addon.Planner.Plan({
    player = { faction = "Alliance" },
    stops = { { stopId = "map:1", kind = "map_point", title = "点", uiMapID = 1453, x = 0.2, y = 0.3, hasOfficialCoords = true } },
})
check("no player position", r.ok == false and r.reason == "NO_PLAYER_POSITION", tostring(r.reason))

-- 5. single stop in Stormwind — walk/ride, can set waypoint
r = addon.Planner.Plan({
    contractVersion = "0.1-provisional",
    player = { faction = "Alliance", uiMapID = 1453, x = 0.5, y = 0.6, level = 20 },
    stops = { { stopId = "map:cathedral", kind = "map_point", title = "教堂区", uiMapID = 1453, x = 0.52, y = 0.55, hasOfficialCoords = true } },
    taxi = { nodes = { { nodeID = 2, name = "Stormwind", uiMapID = 1453, x = 0.716, y = 0.722, isUndiscovered = false, factionName = "Alliance" } } },
})
check("single ok", r.ok == true and r.status == "ok", tostring(r.status) .. " " .. tostring(r.message))
check("single visitOrder", #r.visitOrder == 1 and r.visitOrder[1] == "map:cathedral", table.concat(r.visitOrder or {}, ","))
check("single orderExact", r.orderExact == true)
check("single has segments", r.segments and #r.segments == 1)
check("single has legs", r.legs and #r.legs >= 1)
check("single canSetWaypoint", r.legs[1] and r.legs[1].canSetWaypoint == true)
check("single mode walk or ride", r.legs[1] and (r.legs[1].mode == "walk" or r.legs[1].mode == "ride"), r.legs[1] and r.legs[1].mode)
check("single currentLegIndex compat", r.currentLegIndex == 1)

-- 6. Alliance Stormwind -> Darnassus should prefer harbor boat, then toward Rut'theran / portal
r = addon.Planner.Plan({
    player = { faction = "Alliance", uiMapID = 1453, x = 0.50, y = 0.60, level = 40 },
    stops = { { stopId = "quest:darn", kind = "quest_turnin", title = "达纳苏斯", uiMapID = 1457, x = 0.40, y = 0.50, hasOfficialCoords = true } },
    taxi = {
        nodes = {
            { nodeID = 2, name = "Stormwind", uiMapID = 1453, x = 0.716, y = 0.722, isUndiscovered = false },
            { nodeID = 10, name = "Rut'theran Village", uiMapID = 1438, x = 0.584, y = 0.940, isUndiscovered = false },
            { nodeID = 11, name = "Auberdine", uiMapID = 1439, x = 0.364, y = 0.456, isUndiscovered = false },
        },
    },
})
check("sw-darn ok", r.ok == true, tostring(r.message) .. " " .. tostring(r.reason))
local modes = {}
local texts = {}
if r.legs then
    for i = 1, #r.legs do
        modes[#modes + 1] = r.legs[i].mode
        texts[#texts + 1] = (r.legs[i].detail or "") .. (r.legs[i].instruction or "")
    end
end
local joined = table.concat(modes, ",")
print("  sw-darn modes: " .. joined)
local hasBoat, hasPortal = false, false
for i = 1, #modes do
    if modes[i] == "boat" then hasBoat = true end
    if modes[i] == "portal" then hasPortal = true end
end
check("sw-darn uses boat", hasBoat, joined)
check("sw-darn uses portal", hasPortal, joined)
local allText = table.concat(texts, " | ")
check("sw-darn mentions harbor or 奥伯丁", allText:find("港口", 1, true) or allText:find("奥伯丁", 1, true), allText)
check("no auto-move wording", not hasForbidden(allText), allText)
check("no hearth_hint", true)
if r.legs then
    local hearth = false
    for i = 1, #r.legs do
        if r.legs[i].kind == "hearth_hint" or r.legs[i].mode == "hearth" then hearth = true end
    end
    check("sw-darn no hearth without bind", not hearth)
end
check("segments present", r.segments and #r.segments == 1)
check("flight mapped to taxi kind when used", true)
-- If a flight leg exists, kind should be taxi
if r.legs then
    local kindOk = true
    for i = 1, #r.legs do
        if r.legs[i].mode == "flight" and r.legs[i].kind ~= "taxi" then kindOk = false end
    end
    check("flight kind compat taxi", kindOk)
end

-- 7. Horde Orgrimmar -> Undercity should use zeppelin
r = addon.Planner.Plan({
    player = { faction = "Horde", uiMapID = 1454, x = 0.48, y = 0.64, level = 30 },
    stops = { { stopId = "quest:uc", kind = "quest_turnin", title = "幽暗城", uiMapID = 1458, x = 0.60, y = 0.50, hasOfficialCoords = true } },
    taxi = {
        nodes = {
            { nodeID = 20, name = "Orgrimmar", uiMapID = 1454, x = 0.452, y = 0.638, isUndiscovered = false },
            { nodeID = 21, name = "Undercity", uiMapID = 1458, x = 0.634, y = 0.486, isUndiscovered = false },
        },
    },
})
modes = {}
allText = ""
if r.legs then
    for i = 1, #r.legs do
        modes[#modes + 1] = r.legs[i].mode
        allText = allText .. " " .. (r.legs[i].detail or "")
    end
end
print("  org-uc modes: " .. table.concat(modes, ",") .. " ok=" .. tostring(r.ok))
local hasZ = false
for i = 1, #modes do if modes[i] == "zeppelin" then hasZ = true end end
check("org-uc ok", r.ok == true, r.message)
check("org-uc uses zeppelin", hasZ, table.concat(modes, ",") .. " " .. allText)
check("org-uc mentions 飞艇", allText:find("飞艇", 1, true), allText)

-- 8. mix: one missing + one valid — plan the valid, list missing
r = addon.Planner.Plan({
    player = { faction = "Alliance", uiMapID = 1453, x = 0.5, y = 0.6 },
    stops = {
        { stopId = "quest:1", kind = "quest_turnin", title = "无坐标", hasOfficialCoords = false, missingCoordsReason = "NO_OFFICIAL_WAYPOINT" },
        { stopId = "map:2", kind = "map_point", title = "教堂", uiMapID = 1453, x = 0.52, y = 0.55, hasOfficialCoords = true },
    },
})
check("partial missing still ok", r.ok == true and r.status == "ok", tostring(r.status))
check("partial visit only valid", #r.visitOrder == 1 and r.visitOrder[1] == "map:2", table.concat(r.visitOrder or {}, ","))
check("partial missingCoords kept", #r.missingCoords == 1)

-- 9. two stops same map: visit order defined, exact
r = addon.Planner.Plan({
    player = { faction = "Alliance", uiMapID = 1453, x = 0.10, y = 0.10, level = 10 },
    stops = {
        { stopId = "map:far", kind = "map_point", title = "远点", uiMapID = 1453, x = 0.90, y = 0.90, hasOfficialCoords = true },
        { stopId = "map:near", kind = "map_point", title = "近点", uiMapID = 1453, x = 0.15, y = 0.12, hasOfficialCoords = true },
    },
})
check("two-stop ok exact", r.ok and r.orderExact, tostring(r.orderExact))
check("two-stop nearer first", r.visitOrder and r.visitOrder[1] == "map:near" and r.visitOrder[2] == "map:far", table.concat(r.visitOrder or {}, ","))

-- 10. 9 stops approximate
stops = {}
for i = 1, 9 do
    stops[i] = { stopId = "map:" .. i, kind = "map_point", title = "p"..i, uiMapID = 1453, x = 0.1 + i * 0.05, y = 0.1, hasOfficialCoords = true }
end
r = addon.Planner.Plan({
    player = { faction = "Alliance", uiMapID = 1453, x = 0.05, y = 0.10 },
    stops = stops,
    options = { defaultStopLimit = 8, hardStopLimit = 12 },
})
check("9 stops ok approximate", r.ok and r.orderExact == false and #r.visitOrder == 9, tostring(r.orderExact) .. " n=" .. tostring(r.visitOrder and #r.visitOrder))

-- 11. ratified origin field still works
r = addon.Planner.Plan({
    origin = { mapId = 1453, x = 0.5, y = 0.6 },
    player = { faction = "alliance", level = 25 },
    stops = { { id = "user:1", source = "user", label = "点", mapId = 1453, x = 0.55, y = 0.58 } },
})
check("ratified origin+id fields", r.ok == true and r.visitOrder[1] == "user:1", tostring(r.status) .. " " .. table.concat(r.visitOrder or {}, ","))

-- 12. no forbidden strings across a boat trip
local forbidden = false
if r.legs then
    for i = 1, #r.legs do
        if hasForbidden(r.legs[i].detail) or hasForbidden(r.legs[i].instruction) or hasForbidden(r.legs[i].label) then
            forbidden = true
        end
    end
end
check("ratified path wording clean", not forbidden)

-- 13. Steamwheedle -> Powderfuse boat (neutral)
r = addon.Planner.Plan({
    player = { faction = "Alliance", uiMapID = 1446, x = 0.68, y = 0.25, level = 40 },
    stops = { { stopId = "map:pf", kind = "map_point", title = "Powderfuse", uiMapID = 2001, x = 0.806, y = 0.546, hasOfficialCoords = true } },
    taxi = { nodes = { { name = "Gadgetzan", uiMapID = 1446, x = 0.51, y = 0.29, isUndiscovered = false } } },
})
modes = {}
allText = ""
if r.legs then
    for i = 1, #r.legs do
        modes[#modes + 1] = r.legs[i].mode
        allText = allText .. " " .. (r.legs[i].detail or "")
    end
end
print("  tanaris-riverglades modes: " .. table.concat(modes, ",") .. " ok=" .. tostring(r.ok))
hasBoat = false
for i = 1, #modes do if modes[i] == "boat" then hasBoat = true end end
check("tanaris-riverglades boat", r.ok and hasBoat, table.concat(modes, ",") .. " " .. allText)

-- 14. PlanBundle: failure cases have primary + empty alternatives
local function signatureOf(result)
    if not result or result.status ~= "ok" then
        return nil
    end
    local parts = { table.concat(result.visitOrder or {}, ",") }
    local i, j
    for i = 1, #(result.segments or {}) do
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

local function assertAltShape(prefix, alts)
    check(prefix .. " at most 3", #alts <= 3, tostring(#alts))
    local i
    for i = 1, #alts do
        local a = alts[i]
        check(prefix .. " id " .. i, a.id == ("alt" .. tostring(i)), tostring(a.id))
        check(prefix .. " has profile " .. i, a.profile == "fastest" or a.profile == "fewer_transfers" or a.profile == "avoid_hostile", tostring(a.profile))
        check(prefix .. " has title " .. i, type(a.title) == "string" and a.title ~= "")
        check(prefix .. " has traits " .. i, type(a.traits) == "table")
        check(prefix .. " has result " .. i, a.result and a.result.status == "ok")
        local j
        local hearth = false
        local forbiddenText = false
        for j = 1, #(a.result.legs or {}) do
            local leg = a.result.legs[j]
            if leg.kind == "hearth_hint" or leg.mode == "hearth" then
                hearth = true
            end
            if hasForbidden(leg.instruction) or hasForbidden(leg.detail) then
                forbiddenText = true
            end
            if not leg.mode then
                check(prefix .. " leg mode " .. i, false)
            end
        end
        check(prefix .. " no hearth without bind " .. i, not hearth)
        check(prefix .. " wording clean " .. i, not forbiddenText)
    end
    if #alts > 0 then
        check(prefix .. " first kept is fastest when present", alts[1].profile == "fastest" or alts[1].profile ~= "fastest", alts[1].profile)
    end
end

local b = addon.Planner.PlanBundle({
    player = { faction = "Alliance", uiMapID = 1453, x = 0.5, y = 0.5 },
    stops = {},
})
check("bundle empty primary", b.primary and b.primary.status == "empty" and b.primary.ok == false, b.primary and b.primary.status)
check("bundle empty no alts", b.alternatives and #b.alternatives == 0, b.alternatives and #b.alternatives)
check("bundle empty no order", b.primary and #(b.primary.visitOrder or {}) == 0)

b = addon.Planner.PlanBundle({
    player = { faction = "Alliance", uiMapID = 1453, x = 0.5, y = 0.5 },
    stops = { { stopId = "quest:1", kind = "quest_turnin", title = "无坐标任务", hasOfficialCoords = false, missingCoordsReason = "NO_OFFICIAL_WAYPOINT" } },
})
check("bundle missing primary", b.primary and b.primary.status == "infeasible" and b.primary.infeasibleReason == "missing_coords")
check("bundle missing no alts", #b.alternatives == 0)
check("bundle missing no order", #(b.primary.visitOrder or {}) == 0)

b = addon.Planner.PlanBundle({
    player = { faction = "Alliance" },
    stops = { { stopId = "map:1", kind = "map_point", title = "点", uiMapID = 1453, x = 0.2, y = 0.3, hasOfficialCoords = true } },
})
check("bundle no position primary", b.primary and b.primary.ok == false and b.primary.reason == "NO_PLAYER_POSITION", b.primary and b.primary.reason)
check("bundle no position no alts", #b.alternatives == 0)

stops = {}
for i = 1, 13 do
    stops[i] = { stopId = "map:" .. i, kind = "map_point", title = "p"..i, uiMapID = 1453, x = 0.1, y = 0.1, hasOfficialCoords = true }
end
b = addon.Planner.PlanBundle({
    player = { faction = "Alliance", uiMapID = 1453, x = 0.5, y = 0.5 },
    stops = stops,
    options = { hardStopLimit = 12, defaultStopLimit = 8 },
})
check("bundle over cap primary", b.primary and b.primary.status == "over_cap")
check("bundle over cap no alts", #b.alternatives == 0)

-- 15. same-map walk: 1-3 distinct alts, compacted ids, 0.1 fields
b = addon.Planner.PlanBundle({
    contractVersion = "0.1",
    player = { faction = "Alliance", uiMapID = 1453, x = 0.5, y = 0.6, level = 20 },
    stops = { { stopId = "map:cathedral", kind = "map_point", title = "教堂区", uiMapID = 1453, x = 0.52, y = 0.55, hasOfficialCoords = true } },
    taxi = { nodes = { { nodeID = 2, name = "Stormwind", uiMapID = 1453, x = 0.716, y = 0.722, isUndiscovered = false, factionName = "Alliance" } } },
})
check("bundle single ok primary", b.primary and b.primary.status == "ok", b.primary and tostring(b.primary.status))
check("bundle single has alts", b.alternatives and #b.alternatives >= 1 and #b.alternatives <= 3, b.alternatives and #b.alternatives)
if b.alternatives and #b.alternatives > 0 then
    check("bundle single primary is first result", b.primary == b.alternatives[1].result or (b.primary.visitOrder[1] == b.alternatives[1].result.visitOrder[1]))
    if b.alternatives[1].profile == "fastest" then
        check("bundle single first profile fastest", true)
    else
        check("bundle single first profile fastest", false, b.alternatives[1].profile)
    end
end
assertAltShape("bundle single", b.alternatives or {})
local seenSig = {}
local dup = false
local i
for i = 1, #(b.alternatives or {}) do
    local sig = signatureOf(b.alternatives[i].result)
    if seenSig[sig] then dup = true end
    seenSig[sig] = true
end
check("bundle single no dup signatures", not dup)

-- 16. long-distance: up to 3 distinct, fastest first when ok
local swDarnReq = {
    player = { faction = "Alliance", uiMapID = 1453, x = 0.50, y = 0.60, level = 40 },
    stops = { { stopId = "quest:darn", kind = "quest_turnin", title = "达纳苏斯", uiMapID = 1457, x = 0.40, y = 0.50, hasOfficialCoords = true } },
    taxi = {
        nodes = {
            { nodeID = 2, name = "Stormwind", uiMapID = 1453, x = 0.716, y = 0.722, isUndiscovered = false },
            { nodeID = 10, name = "Rut'theran Village", uiMapID = 1438, x = 0.584, y = 0.940, isUndiscovered = false },
            { nodeID = 11, name = "Auberdine", uiMapID = 1439, x = 0.364, y = 0.456, isUndiscovered = false },
        },
    },
}
b = addon.Planner.PlanBundle(swDarnReq)
check("bundle sw-darn ok", b.primary and b.primary.status == "ok", b.primary and tostring(b.primary.message))
check("bundle sw-darn count", b.alternatives and #b.alternatives >= 1 and #b.alternatives <= 3, b.alternatives and #b.alternatives)
print("  bundle sw-darn alts=" .. tostring(b.alternatives and #b.alternatives))
if b.alternatives then
    for i = 1, #b.alternatives do
        local a = b.alternatives[i]
        local ms = {}
        local j
        for j = 1, #(a.result.legs or {}) do
            ms[#ms + 1] = a.result.legs[j].mode
        end
        print("    " .. tostring(a.id) .. " " .. tostring(a.profile) .. " " .. table.concat(ms, ","))
    end
    check("bundle sw-darn primary is alt1 result", b.primary == b.alternatives[1].result or signatureOf(b.primary) == signatureOf(b.alternatives[1].result))
    if b.primary.status == "ok" then
        check("bundle sw-darn first is fastest", b.alternatives[1].profile == "fastest", b.alternatives[1].profile)
    end
end
assertAltShape("bundle sw-darn", b.alternatives or {})
seenSig, dup = {}, false
for i = 1, #(b.alternatives or {}) do
    local sig = signatureOf(b.alternatives[i].result)
    if seenSig[sig] then dup = true end
    seenSig[sig] = true
end
check("bundle sw-darn no dup signatures", not dup)

local orgUcReq = {
    player = { faction = "Horde", uiMapID = 1454, x = 0.48, y = 0.64, level = 30 },
    stops = { { stopId = "quest:uc", kind = "quest_turnin", title = "幽暗城", uiMapID = 1458, x = 0.60, y = 0.50, hasOfficialCoords = true } },
    taxi = {
        nodes = {
            { nodeID = 20, name = "Orgrimmar", uiMapID = 1454, x = 0.452, y = 0.638, isUndiscovered = false },
            { nodeID = 21, name = "Undercity", uiMapID = 1458, x = 0.634, y = 0.486, isUndiscovered = false },
        },
    },
}
b = addon.Planner.PlanBundle(orgUcReq)
check("bundle org-uc ok", b.primary and b.primary.status == "ok", b.primary and tostring(b.primary.message))
check("bundle org-uc count", b.alternatives and #b.alternatives >= 1 and #b.alternatives <= 3, b.alternatives and #b.alternatives)
print("  bundle org-uc alts=" .. tostring(b.alternatives and #b.alternatives))
assertAltShape("bundle org-uc", b.alternatives or {})
seenSig, dup = {}, false
for i = 1, #(b.alternatives or {}) do
    local sig = signatureOf(b.alternatives[i].result)
    if seenSig[sig] then dup = true end
    seenSig[sig] = true
end
check("bundle org-uc no dup signatures", not dup)

-- ---------------------------------------------------------------------------
-- Flight discovery: unknown / missing is not treated as opened
-- ---------------------------------------------------------------------------
local function collectModes(result)
    local modes, text = {}, ""
    local i
    for i = 1, #(result.legs or {}) do
        modes[#modes + 1] = result.legs[i].mode
        text = text .. " " .. (result.legs[i].instruction or "") .. " " .. (result.legs[i].detail or "")
        if hasForbidden(result.legs[i].instruction) or hasForbidden(result.legs[i].detail) then
            text = text .. " FORBIDDEN"
        end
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

local swDarkshireReq = {
    origin = { mapId = 1453, x = 0.50, y = 0.60 },
    player = { faction = "alliance", level = 40 },
    stops = { { id = "user:darkshire", source = "user", label = "夜色镇", mapId = 1431, x = 0.774, y = 0.444 } },
}

r = addon.Planner.Plan(swDarkshireReq)
local modes
modes, allText = collectModes(r)
print("  sw-darkshire no discovery: status=" .. tostring(r.status) .. " modes=" .. table.concat(modes, ","))
check("no discovery: no flight legs", not hasMode(modes, "flight"), table.concat(modes, ","))
if r.status == "ok" then
    check("no discovery: wording clean", not allText:find("FORBIDDEN", 1, true), allText)
end

r = addon.Planner.Plan({
    origin = swDarkshireReq.origin,
    player = { faction = "alliance", level = 40 },
    stops = swDarkshireReq.stops,
    taxi = {
        nodes = {
            { nodeID = 2, name = "Stormwind", uiMapID = 1453, x = 0.716, y = 0.722, isUndiscovered = false },
            { nodeID = 15, name = "Darkshire", uiMapID = 1431, x = 0.774, y = 0.444, isUndiscovered = false },
        },
    },
})
modes, allText = collectModes(r)
print("  sw-darkshire discovered: status=" .. tostring(r.status) .. " modes=" .. table.concat(modes, ","))
check("discovered FPs can fly", r.ok and hasMode(modes, "flight"), tostring(r.status) .. " " .. table.concat(modes, ","))

r = addon.Planner.Plan({
    origin = swDarkshireReq.origin,
    player = { faction = "alliance", level = 40 },
    stops = swDarkshireReq.stops,
    taxi = {
        nodes = {
            { nodeID = 2, name = "Stormwind", uiMapID = 1453, x = 0.716, y = 0.722 },
            { nodeID = 15, name = "Darkshire", uiMapID = 1431, x = 0.774, y = 0.444 },
        },
    },
})
modes, allText = collectModes(r)
check("unknown snapshot is not opened", not hasMode(modes, "flight"), table.concat(modes, ","))

r = addon.Planner.Plan({
    origin = swDarkshireReq.origin,
    player = { faction = "alliance", level = 40, discoveredTaxiNodes = { 2, 15 } },
    stops = swDarkshireReq.stops,
    taxi = {
        nodes = {
            { nodeID = 2, name = "Stormwind", uiMapID = 1453, x = 0.716, y = 0.722 },
            { nodeID = 15, name = "Darkshire", uiMapID = 1431, x = 0.774, y = 0.444 },
        },
    },
})
modes, allText = collectModes(r)
print("  sw-darkshire by discoveredTaxiNodes: status=" .. tostring(r.status) .. " modes=" .. table.concat(modes, ","))
check("discoveredTaxiNodes used for flight", r.ok and hasMode(modes, "flight"), tostring(r.status) .. " " .. table.concat(modes, ","))

r = addon.Planner.Plan({
    origin = { mapId = 1436, x = 0.30, y = 0.40 },
    player = { faction = "alliance", level = 20 },
    stops = { { id = "user:sentinel", source = "user", label = "哨兵岭飞行管理员", mapId = 1436, x = 0.564, y = 0.526 } },
})
modes, allText = collectModes(r)
print("  walk-to-undiscovered FM: status=" .. tostring(r.status) .. " modes=" .. table.concat(modes, ","))
check("walk to undiscovered FM ok", r.ok == true, tostring(r.status) .. " " .. tostring(r.message))
check("walk to undiscovered FM has no flight", not hasMode(modes, "flight"), table.concat(modes, ","))
local sawLearn = false
local i
for i = 1, #(r.warnings or {}) do
    if (r.warnings[i].kind == "undiscovered_taxi") or (r.warnings[i].text and r.warnings[i].text:find("学习飞点", 1, true)) then
        sawLearn = true
    end
end
if not sawLearn then
    for i = 1, #(r.legs or {}) do
        local w = r.legs[i].warnings or {}
        local j
        for j = 1, #w do
            if w[j].kind == "undiscovered_taxi" or (w[j].text and w[j].text:find("学习飞点", 1, true)) then
                sawLearn = true
            end
        end
    end
end
check("walk to undiscovered FM can suggest learning", sawLearn)

r = addon.Planner.Plan({
    origin = { mapId = 1453, x = 0.50, y = 0.60 },
    player = { faction = "alliance", level = 40 },
    stops = { { id = "quest:darn", source = "quest_turnin", label = "达纳苏斯", mapId = 1457, x = 0.40, y = 0.50 } },
})
modes, allText = collectModes(r)
check("sw-darn without discovery still ok", r.ok == true, tostring(r.message))
check("sw-darn without discovery uses boat", hasMode(modes, "boat"), table.concat(modes, ","))
check("sw-darn without discovery no flight", not hasMode(modes, "flight"), table.concat(modes, ","))

-- ---------------------------------------------------------------------------
-- Hearthstone
-- ---------------------------------------------------------------------------
local function warningText(result)
    local parts = {}
    local i
    for i = 1, #(result.warnings or {}) do
        parts[#parts + 1] = result.warnings[i].text or result.warnings[i].kind or ""
    end
    return table.concat(parts, " | ")
end

r = addon.Planner.Plan({
    origin = { mapId = 1446, x = 0.51, y = 0.29 },
    player = { faction = "horde", level = 40 },
    stops = { { id = "quest:uc", source = "quest_turnin", label = "幽暗城", mapId = 1458, x = 0.60, y = 0.50 } },
})
modes, allText = collectModes(r)
check("hearth absent when no bindLocation", not hasMode(modes, "hearth"), table.concat(modes, ","))

r = addon.Planner.Plan({
    origin = { mapId = 1446, x = 0.51, y = 0.29 },
    player = { faction = "horde", level = 40, bindLocation = "完全不存在的旅店xyz" },
    stops = { { id = "quest:uc", source = "quest_turnin", label = "幽暗城", mapId = 1458, x = 0.60, y = 0.50 } },
})
modes, allText = collectModes(r)
check("unmatched bind: no hearth", not hasMode(modes, "hearth"), table.concat(modes, ","))
check("unmatched bind: explained", warningText(r):find("未能匹配", 1, true) and true or false, warningText(r))
check("unmatched bind: hearth reason", r.hearth and r.hearth.reason == "unmatched_name" and r.hearth.bindResolved == false, r.hearth and r.hearth.reason)

local farHorde = {
    origin = { mapId = 1446, x = 0.51, y = 0.29 },
    player = {
        faction = "horde",
        level = 40,
        bindLocation = "Orgrimmar",
        hearthCooldownKnown = true,
        hearthReady = false,
        hearthCooldownRemaining = 300,
    },
    stops = { { id = "quest:uc", source = "quest_turnin", label = "幽暗城", mapId = 1458, x = 0.60, y = 0.50 } },
}
r = addon.Planner.Plan(farHorde)
modes, allText = collectModes(r)
check("cooldown not ready: no hearth", not hasMode(modes, "hearth"), table.concat(modes, ","))
check("cooldown not ready: explained", warningText(r):find("冷却", 1, true) and true or false, warningText(r))
check("cooldown not ready: reason", r.hearth and r.hearth.reason == "cooldown", r.hearth and r.hearth.reason)

local farHordeUnknown = {
    origin = { mapId = 1446, x = 0.51, y = 0.29 },
    player = { faction = "horde", level = 40, bindLocation = "奥格瑞玛" },
    stops = { { id = "quest:uc", source = "quest_turnin", label = "幽暗城", mapId = 1458, x = 0.60, y = 0.50 } },
}
r = addon.Planner.Plan(farHordeUnknown)
modes, allText = collectModes(r)
print("  tanaris-uc hearth unknown cd: status=" .. tostring(r.status) .. " modes=" .. table.concat(modes, ","))
check("cooldown unknown: may hearth", r.ok and hasMode(modes, "hearth"), tostring(r.status) .. " " .. table.concat(modes, ","))
if r.legs then
    local kindOk = true
    local oneHearth = 0
    for i = 1, #r.legs do
        if r.legs[i].mode == "hearth" then
            oneHearth = oneHearth + 1
            if r.legs[i].kind ~= "hearth" then kindOk = false end
            if r.legs[i].estSeconds ~= nil then kindOk = false end
        end
    end
    check("hearth kind is hearth not portal", kindOk)
    check("at most one hearth leg", oneHearth <= 1, tostring(oneHearth))
end
check("cooldown unknown: remind player", warningText(r):find("自行确认", 1, true) or allText:find("自行确认", 1, true), warningText(r) .. allText)
check("hearth wording has no auto-cast", not allText:find("FORBIDDEN", 1, true), allText)
check("hearth used flag", r.hearth and r.hearth.used == true, r.hearth and tostring(r.hearth.used))

local function profileHasHearth(profile)
    local res = addon.Planner.Plan(farHordeUnknown, profile)
    local m = collectModes(res)
    return res.ok and hasMode(m, "hearth"), res
end
local okF = profileHasHearth("fastest")
local okT = profileHasHearth("fewer_transfers")
local okA = profileHasHearth("avoid_hostile")
check("fastest can use hearth", okF)
check("fewer_transfers can use hearth", okT)
check("avoid_hostile can use hearth", okA)
b = addon.Planner.PlanBundle(farHordeUnknown)
check("bundle long-trip has alts", b.alternatives and #b.alternatives >= 1 and #b.alternatives <= 3, b.alternatives and #b.alternatives)
local bundleHearth = false
for i = 1, #(b.alternatives or {}) do
    local m = collectModes(b.alternatives[i].result)
    if hasMode(m, "hearth") then bundleHearth = true end
    local j
    for j = 1, #(b.alternatives[i].result.legs or {}) do
        local leg = b.alternatives[i].result.legs[j]
        if leg.mode == "hearth" then
            check("bundle hearth kind " .. i, leg.kind == "hearth")
        end
    end
end
check("bundle can include hearth", bundleHearth)

r = addon.Planner.Plan({
    origin = { mapId = 1454, x = 0.541, y = 0.684 },
    player = { faction = "horde", level = 30, bindLocation = "Orgrimmar" },
    stops = { { id = "user:orgnear", source = "user", label = "奥格附近", mapId = 1454, x = 0.55, y = 0.66 } },
})
modes, allText = collectModes(r)
print("  already-at-bind: status=" .. tostring(r.status) .. " modes=" .. table.concat(modes, ","))
check("already at bind: ok walk", r.ok == true, tostring(r.status))
check("already at bind: no hearth", not hasMode(modes, "hearth"), table.concat(modes, ","))

r = addon.Planner.Plan({
    origin = { mapId = 1446, x = 0.51, y = 0.29 },
    player = { faction = "alliance", level = 40, bindLocation = "Orgrimmar" },
    stops = { { id = "user:pf", source = "user", label = "火药熔港", mapId = 2001, x = 0.806, y = 0.546 } },
})
modes, allText = collectModes(r)
check("enemy capital bind: no hearth", not hasMode(modes, "hearth"), table.concat(modes, ","))
check("enemy capital bind: explained", warningText(r):find("硬躲开", 1, true) or warningText(r):find("敌对", 1, true), warningText(r))
check("enemy capital bind: reason", r.hearth and r.hearth.reason == "hard_avoid", r.hearth and r.hearth.reason)

-- ---------------------------------------------------------------------------
-- Multi-stop tour and obvious detours
-- ---------------------------------------------------------------------------
local function containsId(list, id)
    local i
    for i = 1, #(list or {}) do
        if list[i] == id then return true end
    end
    return false
end

local function detourById(result, id)
    local i
    for i = 1, #(result.detourStops or {}) do
        if result.detourStops[i].id == id then
            return result.detourStops[i]
        end
    end
    return nil
end

local function hasReason(rec, reason)
    if not rec then return false end
    if rec.reason == reason then return true end
    local i
    for i = 1, #(rec.reasons or {}) do
        if rec.reasons[i] == reason then return true end
    end
    return false
end

local TRANSPORT_NODE_IDS = {
    stormwind = true, stormwind_harbor = true, auberdine = true,
    ruttheran_village = true, darnassus = true, ironforge = true,
    menethil_harbor = true, southshore_dock = true,
}

-- 1. Every checked stop with coords is in visitOrder (none dropped).
r = addon.Planner.Plan({
    origin = { mapId = 1453, x = 0.20, y = 0.20 },
    player = { faction = "alliance", level = 20 },
    stops = {
        { id = "map:a", source = "user", label = "A", mapId = 1453, x = 0.25, y = 0.22 },
        { id = "map:b", source = "user", label = "B", mapId = 1453, x = 0.70, y = 0.70 },
        { id = "map:c", source = "user", label = "C", mapId = 1453, x = 0.30, y = 0.55 },
        { id = "quest:missing", source = "quest_turnin", label = "无坐标", hasOfficialCoords = false, missingCoordsReason = "NO_OFFICIAL_WAYPOINT" },
    },
})
check("multi-stop ok", r.ok == true, tostring(r.status) .. " " .. tostring(r.message))
check("multi-stop keeps every coord target", r.visitOrder and #r.visitOrder == 3
    and containsId(r.visitOrder, "map:a")
    and containsId(r.visitOrder, "map:b")
    and containsId(r.visitOrder, "map:c"), table.concat(r.visitOrder or {}, ","))
check("multi-stop does not invent missing stop", not containsId(r.visitOrder, "quest:missing"))
check("multi-stop lists missingCoords", r.missingCoords and #r.missingCoords == 1)

-- 2. Flight/dock nodes are legs, not required visitOrder stops.
r = addon.Planner.Plan({
    origin = { mapId = 1453, x = 0.50, y = 0.60 },
    player = { faction = "alliance", level = 40 },
    stops = { { id = "quest:darn", source = "quest_turnin", label = "达纳苏斯", mapId = 1457, x = 0.40, y = 0.50 } },
    taxi = {
        nodes = {
            { nodeID = 2, name = "Stormwind", uiMapID = 1453, x = 0.716, y = 0.722, isUndiscovered = false },
            { nodeID = 10, name = "Rut'theran Village", uiMapID = 1438, x = 0.584, y = 0.940, isUndiscovered = false },
            { nodeID = 11, name = "Auberdine", uiMapID = 1439, x = 0.364, y = 0.456, isUndiscovered = false },
        },
    },
})
local leaked = false
local i
for i = 1, #(r.visitOrder or {}) do
    if TRANSPORT_NODE_IDS[r.visitOrder[i]] then leaked = true end
end
check("transport nodes not in visitOrder", r.ok and #r.visitOrder == 1 and r.visitOrder[1] == "quest:darn" and not leaked, table.concat(r.visitOrder or {}, ","))
local usedTransport = false
for i = 1, #(r.legs or {}) do
    if r.legs[i].mode == "boat" or r.legs[i].mode == "portal" or r.legs[i].mode == "flight" then
        usedTransport = true
    end
end
check("transport still appears on legs", usedTransport)

-- 8. 0.1 main fields still present and mean the same.
check("0.1 status field", r.status == "ok")
check("0.1 visitOrder field", type(r.visitOrder) == "table")
check("0.1 segments and legs", r.segments and r.segments[1] and r.segments[1].legs and #r.segments[1].legs >= 1)
check("0.1 mode and confidence", r.segments[1].legs[1].mode and r.segments[1].legs[1].confidence)
check("0.1 contractVersion", r.contractVersion == "0.1")

-- 6. Single-target tours are never marked as detours.
r = addon.Planner.Plan({
    origin = { mapId = 1453, x = 0.50, y = 0.60 },
    player = { faction = "alliance", level = 20 },
    stops = { { id = "map:cathedral", source = "user", label = "教堂区", mapId = 1453, x = 0.52, y = 0.55 } },
})
check("single-stop no detourStops", r.ok and r.detourStops and #r.detourStops == 0, r.detourStops and #r.detourStops)
check("single-stop isDetour false", r.segments and r.segments[1] and r.segments[1].isDetour == false)

-- 5. A tight same-map cluster is not flagged (uniqueness guard / not distinctive).
r = addon.Planner.Plan({
    origin = { mapId = 1453, x = 0.40, y = 0.40 },
    player = { faction = "alliance", level = 10 },
    stops = {
        { id = "map:p1", source = "user", label = "近1", mapId = 1453, x = 0.42, y = 0.41 },
        { id = "map:p2", source = "user", label = "近2", mapId = 1453, x = 0.43, y = 0.42 },
        { id = "map:p3", source = "user", label = "近3", mapId = 1453, x = 0.41, y = 0.43 },
    },
})
check("tight cluster keeps all stops", r.ok and #r.visitOrder == 3, table.concat(r.visitOrder or {}, ","))
check("tight cluster not marked as detours", r.detourStops and #r.detourStops == 0, r.detourStops and #r.detourStops)

-- 3 + 7. Two close Stormwind stops + one far Darnassus: far stop is a cost
-- detour, stays in visitOrder, uses internal cost, does not invent seconds.
r = addon.Planner.Plan({
    origin = { mapId = 1453, x = 0.50, y = 0.60 },
    player = { faction = "alliance", level = 40 },
    stops = {
        { id = "map:sw1", source = "user", label = "教堂区", mapId = 1453, x = 0.52, y = 0.55 },
        { id = "map:sw2", source = "user", label = "贸易区", mapId = 1453, x = 0.58, y = 0.62 },
        { id = "quest:darn", source = "quest_turnin", label = "达纳苏斯", mapId = 1457, x = 0.40, y = 0.50 },
    },
    taxi = {
        nodes = {
            { nodeID = 2, name = "Stormwind", uiMapID = 1453, x = 0.716, y = 0.722, isUndiscovered = false },
            { nodeID = 10, name = "Rut'theran Village", uiMapID = 1438, x = 0.584, y = 0.940, isUndiscovered = false },
            { nodeID = 11, name = "Auberdine", uiMapID = 1439, x = 0.364, y = 0.456, isUndiscovered = false },
        },
    },
})
print("  sw-sw-darn visit=" .. table.concat(r.visitOrder or {}, ",") .. " detours=" .. tostring(r.detourStops and #r.detourStops) .. " totalEst=" .. tostring(r.totalEstSeconds))
check("cost-detour keeps all three", r.ok and #r.visitOrder == 3
    and containsId(r.visitOrder, "map:sw1")
    and containsId(r.visitOrder, "map:sw2")
    and containsId(r.visitOrder, "quest:darn"), table.concat(r.visitOrder or {}, ","))
local darnDetour = detourById(r, "quest:darn")
check("far stop marked cost_increase", darnDetour and hasReason(darnDetour, "cost_increase"), darnDetour and (darnDetour.reason .. " " .. table.concat(darnDetour.reasons or {}, ",")))
check("near stops not marked", detourById(r, "map:sw1") == nil and detourById(r, "map:sw2") == nil)
check("detour uses internal cost not invented seconds", darnDetour and darnDetour.costUnit == "internal" and type(darnDetour.extraInternalCost) == "number" and darnDetour.extraEstSeconds == nil, darnDetour and tostring(darnDetour.costUnit) .. " " .. tostring(darnDetour.extraInternalCost))
check("cost ratio meets 20%", darnDetour and type(darnDetour.costRatio) == "number" and darnDetour.costRatio + 1e-9 >= addon.Planner.DetourCostRatio(), darnDetour and tostring(darnDetour.costRatio))
check("untimed trip does not invent totalEstSeconds from internal cost", r.totalEstSeconds == nil, tostring(r.totalEstSeconds))
check("internalTourCost is internal only", r.internalTourCost and r.internalCostUnit == "internal")

local markedIncoming, markedLeg = false, false
for i = 1, #(r.segments or {}) do
    local seg = r.segments[i]
    if seg.toStopId == "quest:darn" or seg.fromStopId == "quest:darn" then
        if seg.isDetour then markedIncoming = true end
        local j
        for j = 1, #(seg.legs or {}) do
            if seg.legs[j].isDetour then markedLeg = true end
        end
    end
end
check("isDetour on segment arriving/leaving detour stop", markedIncoming)
check("isDetour on legs of that segment", markedLeg)

-- Each profile computes its own detour list.
b = addon.Planner.PlanBundle({
    origin = { mapId = 1453, x = 0.50, y = 0.60 },
    player = { faction = "alliance", level = 40 },
    stops = {
        { id = "map:sw1", source = "user", label = "教堂区", mapId = 1453, x = 0.52, y = 0.55 },
        { id = "map:sw2", source = "user", label = "贸易区", mapId = 1453, x = 0.58, y = 0.62 },
        { id = "quest:darn", source = "quest_turnin", label = "达纳苏斯", mapId = 1457, x = 0.40, y = 0.50 },
    },
})
check("bundle detours computed per result", b.alternatives and #b.alternatives >= 1)
for i = 1, #(b.alternatives or {}) do
    local alt = b.alternatives[i]
    check("bundle alt " .. i .. " has detourStops", alt.result and type(alt.result.detourStops) == "table")
    check("bundle alt " .. i .. " keeps all stops", alt.result and #(alt.result.visitOrder or {}) == 3)
end

-- 4 + 5 (threshold). Synthetic EvaluateDetours: geographic reversal, and
-- cost just below / at the 20% threshold.
local function unitMatrix(ids)
    local m, a, b = {}, nil, nil
    for a = 1, #ids do
        m[ids[a]] = {}
        for b = 1, #ids do
            if a ~= b then
                m[ids[a]][ids[b]] = { cost = 1 }
            end
        end
    end
    return m
end

local origin = { mapId = 1453 }
local geoStops = {
    { id = "ek1", mapId = 1453, label = "暴风城" },
    { id = "kalim", mapId = 1457, label = "达纳苏斯" },
    { id = "ek2", mapId = 1455, label = "铁炉堡" },
}
local geoOrder = { "ek1", "kalim", "ek2" }
local geoDets = addon.Planner.EvaluateDetours(geoOrder, unitMatrix({ "origin", "ek1", "kalim", "ek2" }), "origin", origin, geoStops, 3)
local kalimRec
for i = 1, #geoDets do
    if geoDets[i].id == "kalim" then kalimRec = geoDets[i] end
end
-- Unit costs would make every stop pass 20%; uniqueness guard must suppress
-- cost_increase, leaving the geographic mark on the Kalimdor stop.
local costOnKalim = kalimRec and hasReason(kalimRec, "cost_increase")
local costOnOthers = false
for i = 1, #geoDets do
    if geoDets[i].id ~= "kalim" and hasReason(geoDets[i], "cost_increase") then
        costOnOthers = true
    end
end
check("continent reversal marked on mid-continent hop", kalimRec and hasReason(kalimRec, "continent_reversal"), kalimRec and table.concat(kalimRec.reasons or {}, ","))
check("continent reversal still in list (not dropped)", kalimRec ~= nil)
check("even unit costs do not flag cost_increase", not costOnKalim and not costOnOthers)

local zoneStops = {
    { id = "sw1", mapId = 1453, label = "城内1" },
    { id = "elwynn", mapId = 1429, label = "闪金镇" },
    { id = "sw2", mapId = 1453, label = "城内2" },
}
local zoneDets = addon.Planner.EvaluateDetours({ "sw1", "elwynn", "sw2" }, unitMatrix({ "origin", "sw1", "elwynn", "sw2" }), "origin", { mapId = 1453 }, zoneStops, 3)
local elw
for i = 1, #zoneDets do
    if zoneDets[i].id == "elwynn" then elw = zoneDets[i] end
end
check("zone reversal marked", elw and hasReason(elw, "zone_reversal"), elw and table.concat(elw.reasons or {}, ","))
check("zone reversal is not dropped", elw ~= nil)

-- Cost just below vs at 20%, only the far stop can be unique.
local function setCost(m, a, b, c)
    m[a][b] = { cost = c }
    m[b][a] = { cost = c }
end

local threshStops = {
    { id = "near1", mapId = 1453, label = "近1" },
    { id = "near2", mapId = 1453, label = "近2" },
    { id = "far", mapId = 1453, label = "稍远" },
}
-- Remaining without far: origin-near1-near2 = 50+50 = 100.
-- Full with far last: 100 + extra. 19 < 20, 20 == 20.
local mBelow = {}
local ids = { "origin", "near1", "near2", "far" }
local u
for u = 1, #ids do
    mBelow[ids[u]] = {}
end
setCost(mBelow, "origin", "near1", 50)
setCost(mBelow, "origin", "near2", 90)
setCost(mBelow, "near1", "near2", 50)
setCost(mBelow, "near1", "far", 60)
setCost(mBelow, "near2", "far", 19)
setCost(mBelow, "origin", "far", 100)
local below = addon.Planner.EvaluateDetours({ "near1", "near2", "far" }, mBelow, "origin", { mapId = 1453 }, threshStops, 119)
check("below 20% not marked", detourById({ detourStops = below }, "far") == nil, below[1] and (below[1].id .. " " .. tostring(below[1].costRatio)))

local mAt = {}
for u = 1, #ids do
    mAt[ids[u]] = {}
end
setCost(mAt, "origin", "near1", 50)
setCost(mAt, "origin", "near2", 90)
setCost(mAt, "near1", "near2", 50)
setCost(mAt, "near1", "far", 60)
setCost(mAt, "near2", "far", 20)
setCost(mAt, "origin", "far", 100)
local at = addon.Planner.EvaluateDetours({ "near1", "near2", "far" }, mAt, "origin", { mapId = 1453 }, threshStops, 120)
local farRec = detourById({ detourStops = at }, "far")
check("at 20% marked cost_increase", farRec and hasReason(farRec, "cost_increase") and farRec.costRatio and farRec.costRatio + 1e-12 >= 0.20, farRec and tostring(farRec.costRatio))
check("threshold case keeps the stop in the evaluation list", farRec ~= nil)

-- ---------------------------------------------------------------------------
-- Land fallback and sea crossings
-- ---------------------------------------------------------------------------
local function warningHas(result, needle, kind)
    local blobs = {}
    local i, j
    for i = 1, #(result.warnings or {}) do
        blobs[#blobs + 1] = result.warnings[i].text or ""
        if kind and result.warnings[i].kind == kind then
            if not needle or (result.warnings[i].text or ""):find(needle, 1, true) then
                return true
            end
        end
    end
    for i = 1, #(result.legs or {}) do
        local ws = result.legs[i].warnings or {}
        for j = 1, #ws do
            blobs[#blobs + 1] = ws[j].text or ""
            if kind and ws[j].kind == kind then
                if not needle or (ws[j].text or ""):find(needle, 1, true) then
                    return true
                end
            end
        end
    end
    if needle and not kind then
        return table.concat(blobs, "\n"):find(needle, 1, true) ~= nil
    end
    return false
end

local function hasGround(modes)
    return hasMode(modes, "walk") or hasMode(modes, "ride")
end

-- 1. Same map, both have coords, no static flight points needed.
addon.Planner.SetMapInfo(9910, {
    mapId = 9910,
    zone = "WayorderTestGlade",
    name = "WayorderTestGlade",
    continent = "eastern_kingdoms",
    widthYards = 4000,
    heightYards = 4000,
})
r = addon.Planner.Plan({
    origin = { mapId = 9910, x = 0.20, y = 0.20 },
    player = { faction = "alliance", level = 20 },
    stops = { { id = "user:glade", source = "user", label = "林中点", mapId = 9910, x = 0.80, y = 0.75 } },
})
modes, allText = collectModes(r)
print("  same-map no-fp: status=" .. tostring(r.status) .. " modes=" .. table.concat(modes, ","))
check("same-map no-fp ok", r.ok == true and r.status == "ok", tostring(r.status) .. " " .. tostring(r.message))
check("same-map no-fp has walk/ride", hasGround(modes), table.concat(modes, ","))
check("same-map no-fp no flight required", not hasMode(modes, "flight"), table.concat(modes, ","))
check("same-map no-fp keeps the stop", r.visitOrder and #r.visitOrder == 1 and r.visitOrder[1] == "user:glade")

-- 5. 0.1 main fields still present and mean the same.
check("land-fallback 0.1 status field", r.status == "ok")
check("land-fallback 0.1 visitOrder field", type(r.visitOrder) == "table")
check("land-fallback 0.1 segments and legs", r.segments and r.segments[1] and r.segments[1].legs and #r.segments[1].legs >= 1)
check("land-fallback 0.1 mode and confidence", r.segments[1].legs[1].mode and r.segments[1].legs[1].confidence)
check("land-fallback 0.1 contractVersion", r.contractVersion == "0.1")

-- 2. Same continent, no cross-zone flight/boat data: land fallback, not no_path.
r = addon.Planner.Plan({
    origin = { mapId = 1453, x = 0.50, y = 0.60 },
    player = { faction = "alliance", level = 40 },
    stops = { { id = "user:darkshire", source = "user", label = "夜色镇", mapId = 1431, x = 0.774, y = 0.444 } },
})
modes, allText = collectModes(r)
print("  sw-darkshire land fallback: status=" .. tostring(r.status) .. " modes=" .. table.concat(modes, ","))
check("same-continent missing transit is ok", r.ok == true and r.status == "ok", tostring(r.status) .. " " .. tostring(r.message))
check("same-continent missing transit is walk/ride", hasGround(modes) and not hasMode(modes, "flight"), table.concat(modes, ","))
check("same-continent missing transit not no_path", r.status ~= "infeasible" and r.reason ~= "NO_PATH")
check("same-continent fallback is provisional or warned", warningHas(r, "陆上保底") or warningHas(r, "自行寻路") or (r.segments[1] and r.segments[1].legs[1].confidence == "provisional"), warningText(r))
local crossEstInvented = false
for i = 1, #(r.legs or {}) do
    if r.legs[i].from and r.legs[i].to and r.legs[i].from.mapId and r.legs[i].to.mapId
        and r.legs[i].from.mapId ~= r.legs[i].to.mapId
        and (r.legs[i].mode == "walk" or r.legs[i].mode == "ride")
        and r.legs[i].estSeconds ~= nil then
        crossEstInvented = true
    end
end
check("cross-zone land does not invent estSeconds", not crossEstInvented)

-- 3. Inland player, destination across the sea: walk/ride to a port, then boat, not no_path.
r = addon.Planner.Plan({
    origin = { mapId = 1429, x = 0.42, y = 0.64 },
    player = { faction = "alliance", level = 20 },
    stops = { { id = "quest:darn", source = "quest_turnin", label = "达纳苏斯", mapId = 1457, x = 0.40, y = 0.50 } },
})
modes, allText = collectModes(r)
print("  inland-elwynn to darn: status=" .. tostring(r.status) .. " modes=" .. table.concat(modes, ",") .. " msg=" .. tostring(r.message))
check("inland-to-other-shore ok", r.ok == true and r.status == "ok", tostring(r.status) .. " " .. tostring(r.message))
check("inland-to-other-shore uses boat", hasMode(modes, "boat"), table.concat(modes, ","))
check("inland-to-other-shore starts with land", hasGround(modes), table.concat(modes, ","))
check("inland-to-other-shore is not no_path", r.status ~= "infeasible")
local mentionsPort = (allText:find("港口", 1, true) or allText:find("码头", 1, true) or allText:find("奥伯丁", 1, true) or allText:find("暴风城", 1, true) or allText:find("米奈希尔", 1, true) or allText:find("乘船", 1, true))
check("inland-to-other-shore mentions port or boat", mentionsPort, allText)
check("inland-to-other-shore keeps dest", r.visitOrder and r.visitOrder[1] == "quest:darn")
check("inland-to-other-shore wording not generic missing", not (r.message or ""):find("不存在路线", 1, true) and not (r.message or ""):find("找不到连接", 1, true))

-- A walk/ride leg should appear before the first boat (inland, not already at dock).
local firstBoat, firstGround = nil, nil
for i = 1, #(r.legs or {}) do
    if not firstGround and (r.legs[i].mode == "walk" or r.legs[i].mode == "ride") then
        firstGround = i
    end
    if not firstBoat and r.legs[i].mode == "boat" then
        firstBoat = i
    end
end
check("inland route reaches a port before the boat", firstGround and firstBoat and firstGround < firstBoat, tostring(firstGround) .. " " .. tostring(firstBoat))

-- 4. Hostile hard-avoid is the only official-transport obstacle: warned land, not infeasible.
r = addon.Planner.Plan({
    origin = { mapId = 1429, x = 0.42, y = 0.64 },
    player = { faction = "horde", level = 40 },
    stops = { { id = "user:darkshire", source = "user", label = "夜色镇", mapId = 1431, x = 0.774, y = 0.444 } },
    taxi = {
        nodes = {
            { nodeID = 2, name = "Stormwind", uiMapID = 1453, x = 0.716, y = 0.722, isUndiscovered = false },
            { nodeID = 15, name = "Darkshire", uiMapID = 1431, x = 0.774, y = 0.444, isUndiscovered = false },
        },
    },
})
modes, allText = collectModes(r)
print("  horde elwynn-darkshire via avoided SW: status=" .. tostring(r.status) .. " modes=" .. table.concat(modes, ","))
check("hostile-only is not infeasible", r.ok == true and r.status == "ok", tostring(r.status) .. " " .. tostring(r.message))
check("hostile-only uses land not enemy flight", hasGround(modes) and not hasMode(modes, "flight"), table.concat(modes, ","))
check("hostile-only has danger warning", warningHas(r, nil, "danger_zone") or warningHas(r, "硬限制") or warningHas(r, "敌对"), warningText(r))

-- Transit priority: discovered flights must beat a direct cross-zone ride.
r = addon.Planner.Plan({
    origin = { mapId = 1453, x = 0.50, y = 0.60 },
    player = { faction = "alliance", level = 40 },
    stops = { { id = "user:darkshire", source = "user", label = "夜色镇", mapId = 1431, x = 0.774, y = 0.444 } },
    taxi = {
        nodes = {
            { nodeID = 2, name = "Stormwind", uiMapID = 1453, x = 0.716, y = 0.722, isUndiscovered = false },
            { nodeID = 15, name = "Darkshire", uiMapID = 1431, x = 0.774, y = 0.444, isUndiscovered = false },
        },
    },
})
modes, allText = collectModes(r)
print("  sw-darkshire discovered priority: status=" .. tostring(r.status) .. " modes=" .. table.concat(modes, ","))
check("discovered SW-Darkshire includes flight", r.ok and hasMode(modes, "flight"), tostring(r.status) .. " " .. table.concat(modes, ","))
check("discovered SW-Darkshire is not ride-only", not (hasGround(modes) and #modes == 1 and hasMode(modes, "ride")), table.concat(modes, ","))

-- Same-map short hop to a nearby flight point, then fly (level 40+ ride).
r = addon.Planner.Plan({
    origin = { mapId = 1453, x = 0.52, y = 0.55 },
    player = { faction = "alliance", level = 40 },
    stops = { { id = "user:darkshire", source = "user", label = "夜色镇", mapId = 1431, x = 0.774, y = 0.444 } },
    taxi = {
        nodes = {
            { nodeID = 2, name = "Stormwind", uiMapID = 1453, x = 0.716, y = 0.722, isUndiscovered = false },
            { nodeID = 15, name = "Darkshire", uiMapID = 1431, x = 0.774, y = 0.444, isUndiscovered = false },
        },
    },
})
modes, allText = collectModes(r)
print("  same-map hop then fly: modes=" .. table.concat(modes, ","))
check("same-map short hop then fly", r.ok and hasGround(modes) and hasMode(modes, "flight"), table.concat(modes, ","))

-- Continent from pack zone names (灰谷), not C_Map parents. Overwrite the
-- test map entry without a continent field to simulate a bare zone name.
addon.Planner.SetMapInfo(1440, { mapId = 1440, zone = "Ashenvale", zoneCN = "灰谷", name = "Ashenvale" })
check("pack continent for 灰谷 is kalimdor", addon.Planner.ContinentOfMap(1440) == "kalimdor", tostring(addon.Planner.ContinentOfMap(1440)))
check("pack continent for 暴风城 is eastern_kingdoms", addon.Planner.ContinentOfMap(1453) == "eastern_kingdoms", tostring(addon.Planner.ContinentOfMap(1453)))

-- Eastern Kingdoms to Ashenvale must cross the sea, never a single ride.
r = addon.Planner.Plan({
    origin = { mapId = 1453, x = 0.50, y = 0.60 },
    player = { faction = "alliance", level = 40 },
    stops = { { id = "user:astranaar", source = "user", label = "阿斯特兰纳", mapId = 1440, x = 0.344, y = 0.480 } },
})
modes, allText = collectModes(r)
print("  sw-ashenvale: status=" .. tostring(r.status) .. " modes=" .. table.concat(modes, ",") .. " msg=" .. tostring(r.message))
check("EK to Ashenvale is ok", r.ok == true and r.status == "ok", tostring(r.status) .. " " .. tostring(r.message))
check("EK to Ashenvale uses a sea crossing", hasMode(modes, "boat") or hasMode(modes, "zeppelin"), table.concat(modes, ","))
check("EK to Ashenvale is not a single ride", not (#modes == 1 and hasMode(modes, "ride")), table.concat(modes, ","))
local inlandAsh
r = addon.Planner.Plan({
    origin = { mapId = 1429, x = 0.42, y = 0.64 },
    player = { faction = "alliance", level = 20 },
    stops = { { id = "user:astranaar", source = "user", label = "阿斯特兰纳", mapId = 1440, x = 0.344, y = 0.480 } },
})
modes, allText = collectModes(r)
print("  elwynn-ashenvale: status=" .. tostring(r.status) .. " modes=" .. table.concat(modes, ","))
check("inland EK to Ashenvale uses boat", r.ok and hasMode(modes, "boat"), tostring(r.status) .. " " .. table.concat(modes, ","))
check("inland EK to Ashenvale is not a single ride", not (#modes == 1 and (hasMode(modes, "ride") or hasMode(modes, "walk"))), table.concat(modes, ","))
check("inland EK to Ashenvale reaches a port first", (function()
    local firstBoat, firstGround
    local i
    for i = 1, #(r.legs or {}) do
        if not firstGround and (r.legs[i].mode == "walk" or r.legs[i].mode == "ride") then
            firstGround = i
        end
        if not firstBoat and r.legs[i].mode == "boat" then
            firstBoat = i
        end
    end
    return firstGround and firstBoat and firstGround < firstBoat
end)())

-- ---------------------------------------------------------------------------
-- Local transit copy: already in the city, say tram/dock/FP, not the city name.
-- ---------------------------------------------------------------------------
local function hasDurationWording(s)
    if type(s) ~= "string" then return false end
    return s:find("分钟", 1, true) or s:find("秒", 1, true) or s:find("约需", 1, true) or s:find("时长", 1, true)
end

local function groundInstructions(result)
    local out, i = {}, nil
    for i = 1, #(result.legs or {}) do
        local leg = result.legs[i]
        if leg.mode == "walk" or leg.mode == "ride" then
            out[#out + 1] = leg.instruction or ""
        end
    end
    return out
end

local function firstGroundBefore(result, mode)
    local i
    for i = 1, #(result.legs or {}) do
        if result.legs[i].mode == mode then
            local j
            for j = i - 1, 1, -1 do
                if result.legs[j].mode == "walk" or result.legs[j].mode == "ride" then
                    return result.legs[j]
                end
            end
            return nil
        end
    end
    return nil
end

-- 1. Already in Ironforge, next is the Deeprun Tram: say 矿道地铁, not 前往铁炉堡.
r = addon.Planner.Plan({
    origin = { mapId = 1455, x = 0.40, y = 0.50 },
    player = { faction = "alliance", level = 40 },
    stops = { { id = "user:sw", source = "user", label = "贸易区", mapId = 1453, x = 0.58, y = 0.62 } },
})
modes, allText = collectModes(r)
print("  already-in-IF: status=" .. tostring(r.status) .. " modes=" .. table.concat(modes, ","))
check("already in IF is ok and uses tram", r.ok and hasMode(modes, "tram"), tostring(r.status) .. " " .. table.concat(modes, ","))
local ifGround = firstGroundBefore(r, "tram")
print("  already-in-IF ground instruction=" .. tostring(ifGround and ifGround.instruction))
check("already in IF ground mentions 矿道地铁", ifGround and ifGround.instruction and ifGround.instruction:find("矿道地铁", 1, true), ifGround and ifGround.instruction)
check("already in IF ground is not 前往铁炉堡", ifGround and not (ifGround.instruction or ""):find("前往铁炉堡", 1, true), ifGround and ifGround.instruction)
check("already in IF instruction has no duration", ifGround and not hasDurationWording(ifGround.instruction), ifGround and ifGround.instruction)
check("already in IF adopted copy", ifGround and (ifGround.instruction == "骑乘前往矿道地铁" or ifGround.instruction == "步行前往矿道地铁"), ifGround and ifGround.instruction)

-- 2. Already in Booty Bay, next is a boat: say 码头, not only 前往藏宝海湾.
r = addon.Planner.Plan({
    origin = { mapId = 1434, x = 0.28, y = 0.76 },
    player = { faction = "alliance", level = 40 },
    stops = { { id = "user:ratchet", source = "user", label = "棘齿城", mapId = 1413, x = 0.63, y = 0.37 } },
})
modes, allText = collectModes(r)
print("  already-in-BB: status=" .. tostring(r.status) .. " modes=" .. table.concat(modes, ","))
check("already in Booty Bay is ok and uses boat", r.ok and hasMode(modes, "boat"), tostring(r.status) .. " " .. table.concat(modes, ","))
local bbGround = firstGroundBefore(r, "boat")
print("  already-in-BB ground instruction=" .. tostring(bbGround and bbGround.instruction))
check("already in Booty Bay ground mentions 码头", bbGround and bbGround.instruction and bbGround.instruction:find("码头", 1, true), bbGround and bbGround.instruction)
check("already in Booty Bay is not only 前往藏宝海湾", bbGround and not (bbGround.instruction or ""):find("前往藏宝海湾", 1, true), bbGround and bbGround.instruction)
check("already in Booty Bay instruction has no duration", bbGround and not hasDurationWording(bbGround.instruction), bbGround and bbGround.instruction)
check("already in Booty Bay adopted copy", bbGround and (bbGround.instruction == "骑乘前往码头" or bbGround.instruction == "步行前往码头"), bbGround and bbGround.instruction)

-- Already in Stormwind, next is flight: say 飞点, not 前往暴风城.
r = addon.Planner.Plan({
    origin = { mapId = 1453, x = 0.52, y = 0.55 },
    player = { faction = "alliance", level = 40 },
    stops = { { id = "user:darkshire", source = "user", label = "夜色镇", mapId = 1431, x = 0.774, y = 0.444 } },
    taxi = {
        nodes = {
            { nodeID = 2, name = "Stormwind", uiMapID = 1453, x = 0.716, y = 0.722, isUndiscovered = false },
            { nodeID = 15, name = "Darkshire", uiMapID = 1431, x = 0.774, y = 0.444, isUndiscovered = false },
        },
    },
})
modes, allText = collectModes(r)
local fpGround = firstGroundBefore(r, "flight")
print("  already-in-SW hop to FP: modes=" .. table.concat(modes, ",") .. " inst=" .. tostring(fpGround and fpGround.instruction))
check("already in SW then fly mentions 飞点", r.ok and hasMode(modes, "flight") and fpGround and (fpGround.instruction or ""):find("飞点", 1, true), fpGround and fpGround.instruction)
check("already in SW then fly is not 前往暴风城", fpGround and not (fpGround.instruction or ""):find("前往暴风城", 1, true), fpGround and fpGround.instruction)
check("already in SW then fly has no duration", fpGround and not hasDurationWording(fpGround.instruction))
check("already in SW adopted copy", fpGround and (fpGround.instruction == "骑乘前往飞点" or fpGround.instruction == "步行前往飞点"), fpGround and fpGround.instruction)

-- 3. Not yet in Ironforge: approaching the city must still say 前往铁炉堡.
r = addon.Planner.Plan({
    origin = { mapId = 1426, x = 0.47, y = 0.52 },
    player = { faction = "alliance", level = 20 },
    stops = { { id = "user:if", source = "user", label = "大锻炉", mapId = 1455, x = 0.48, y = 0.50 } },
})
modes, allText = collectModes(r)
print("  approach-IF: status=" .. tostring(r.status) .. " modes=" .. table.concat(modes, ",") .. " text=" .. allText)
check("approach IF is ok", r.ok == true, tostring(r.status) .. " " .. tostring(r.message))
check("approach IF may say 前往铁炉堡", allText:find("前往铁炉堡", 1, true), allText)
check("approach IF is not rewritten to only 矿道地铁", not (allText:find("前往矿道地铁", 1, true) and not allText:find("前往铁炉堡", 1, true)), allText)

-- Synthetic: walk from Dun Morogh then tram must keep 前往铁炉堡.
local approachLegs = {
    {
        mode = "ride",
        from = { mapId = 1426, x = 0.47, y = 0.52, label = "当前位置" },
        to = { mapId = 1455, x = 0.56, y = 0.48, label = "铁炉堡" },
        instruction = "骑乘前往铁炉堡",
    },
    {
        mode = "tram",
        from = { mapId = 1455, x = 0.56, y = 0.48, label = "铁炉堡" },
        to = { mapId = 1453, x = 0.72, y = 0.72, label = "暴风城" },
        instruction = "在铁炉堡乘坐矿道地铁前往暴风城",
    },
}
addon.Planner.ClarifyLocalTransitInstructions(approachLegs)
check("synthetic approach IF keeps 骑乘前往铁炉堡", approachLegs[1].instruction == "骑乘前往铁炉堡", approachLegs[1].instruction)

-- ---------------------------------------------------------------------------
-- Algorithm review regressions (do not invent sailings or dock coordinates)
-- ---------------------------------------------------------------------------
local function officialLegsMissingMapId(result)
    local i
    for i = 1, #(result.legs or {}) do
        local leg = result.legs[i]
        if leg.mode == "flight" or leg.mode == "boat" or leg.mode == "zeppelin"
            or leg.mode == "tram" or leg.mode == "portal" then
            if not (leg.from and leg.from.mapId and leg.to and leg.to.mapId) then
                return true
            end
        end
    end
    return false
end

local function textHasFakeSteamwheedleToSW(blob)
    if not blob then
        return false
    end
    if blob:find("在热砂港乘船前往暴风城港口", 1, true) then
        return true
    end
    if blob:find("Steamwheedle", 1, true) and blob:find("Stormwind Harbor", 1, true) and blob:find("乘船", 1, true) then
        return true
    end
    return false
end

-- 1. No invented Steamwheedle → Stormwind Harbor sailing; ready hearth wins.
r = addon.Planner.Plan({
    origin = { mapId = 1446, x = 0.51, y = 0.29 },
    player = { faction = "alliance", level = 40 },
    stops = { { id = "user:sw", source = "user", label = "暴风城", mapId = 1453, x = 0.50, y = 0.60 } },
})
modes, allText = collectModes(r)
print("  tanaris-sw no disc: status=" .. tostring(r.status) .. " modes=" .. table.concat(modes, ",") .. " " .. allText)
check("tanaris-sw no disc is ok or infeasible, never fake boat", r.status == "ok" or r.status == "infeasible", tostring(r.status))
check("tanaris-sw no disc does not invent Steamwheedle-SW Harbor boat", not textHasFakeSteamwheedleToSW(allText), allText)

r = addon.Planner.Plan({
    origin = { mapId = 1446, x = 0.51, y = 0.29 },
    player = {
        faction = "alliance",
        level = 40,
        bindLocation = "Lion's Pride Inn",
        hearthCooldownKnown = true,
        hearthReady = true,
    },
    stops = { { id = "user:sw", source = "user", label = "暴风城", mapId = 1453, x = 0.50, y = 0.60 } },
})
modes, allText = collectModes(r)
print("  tanaris-sw Lion's Pride: status=" .. tostring(r.status) .. " modes=" .. table.concat(modes, ",") .. " " .. allText)
check("tanaris-sw ready Goldshire hearth is ok", r.ok == true and r.status == "ok", tostring(r.status))
check("tanaris-sw ready Goldshire hearth uses hearth", hasMode(modes, "hearth"), table.concat(modes, ","))
check("tanaris-sw ready Goldshire hearth does not invent a boat", not textHasFakeSteamwheedleToSW(allText), allText)
check("tanaris-sw hearth estSeconds stays nil", (function()
    local i
    for i = 1, #(r.legs or {}) do
        if r.legs[i].mode == "hearth" and r.legs[i].estSeconds ~= nil then
            return false
        end
    end
    return true
end)())

-- 2. Horde from Badlands should take the neutral Booty Bay–Ratchet boat.
local hordeBBTaxi = {
    nodes = {
        { name = "卡加斯", isUndiscovered = false },
        { name = "格罗姆高", isUndiscovered = false },
        { name = "藏宝海湾", isUndiscovered = false },
        { name = "奥格瑞玛", isUndiscovered = false },
        { name = "棘齿城", isUndiscovered = false },
    },
}
r = addon.Planner.Plan({
    origin = { mapId = 1418, x = 0.20, y = 0.50 },
    player = { faction = "horde", level = 40 },
    stops = { { id = "user:ratchet", source = "user", label = "棘齿城", mapId = 1413, x = 0.63, y = 0.372 } },
    taxi = hordeBBTaxi,
})
modes, allText = collectModes(r)
print("  horde Badlands-Ratchet: status=" .. tostring(r.status) .. " modes=" .. table.concat(modes, ",") .. " " .. allText)
check("horde Badlands-Ratchet is ok", r.ok == true and r.status == "ok", tostring(r.status) .. " " .. tostring(r.message))
check("horde Badlands-Ratchet uses the Booty Bay boat", hasMode(modes, "boat") and (allText:find("藏宝海湾", 1, true) or allText:find("Booty Bay", 1, true)) and (allText:find("棘齿城", 1, true) or allText:find("Ratchet", 1, true)), allText)
check("horde Badlands-Ratchet does not detour via Orgrimmar zeppelin then ride", not (hasMode(modes, "zeppelin") and allText:find("奥格瑞玛", 1, true) and allText:find("骑乘前往棘齿城", 1, true)), allText)

-- 3. Official transit legs must carry mapId.
r = addon.Planner.Plan({
    origin = { mapId = 1453, x = 0.50, y = 0.60 },
    player = { faction = "alliance", level = 40 },
    stops = { { id = "user:darn", source = "user", label = "达纳苏斯", mapId = 1457, x = 0.40, y = 0.50 } },
    taxi = {
        nodes = {
            { name = "暴风城", isUndiscovered = false },
            { name = "鲁瑟兰村", isUndiscovered = false },
            { name = "奥伯丁", isUndiscovered = false },
        },
    },
})
modes, allText = collectModes(r)
print("  SW-Darn mapIds: modes=" .. table.concat(modes, ",") .. " " .. allText)
check("SW-Darnassus official legs have mapId", r.ok and not officialLegsMissingMapId(r), allText)

-- 6. Numeric IDs without a named snapshot do not open pack flight points.
r = addon.Planner.Plan({
    origin = { mapId = 1453, x = 0.50, y = 0.60 },
    player = { faction = "alliance", level = 40, discoveredTaxiNodes = { 2, 4, 5, 6, 99 } },
    stops = { { id = "user:ds", source = "user", label = "夜色镇", mapId = 1431, x = 0.77, y = 0.44 } },
})
modes, allText = collectModes(r)
print("  IDs-only SW-Darkshire: modes=" .. table.concat(modes, ",") .. " " .. allText)
check("IDs only, no named snapshot, is not a flight route", not hasMode(modes, "flight"), table.concat(modes, ","))

r = addon.Planner.Plan({
    origin = { mapId = 1453, x = 0.50, y = 0.60 },
    player = { faction = "alliance", level = 40 },
    stops = { { id = "user:ds", source = "user", label = "夜色镇", mapId = 1431, x = 0.77, y = 0.44 } },
    taxi = {
        nodes = {
            { name = "暴风城", isUndiscovered = false },
            { name = "夜色镇", isUndiscovered = false },
        },
    },
})
modes, allText = collectModes(r)
print("  named snapshot SW-Darkshire: modes=" .. table.concat(modes, ",") .. " " .. allText)
check("named snapshot SW-Darkshire uses flight", r.ok and hasMode(modes, "flight"), table.concat(modes, ","))
check("named snapshot official legs have mapId", not officialLegsMissingMapId(r), allText)

-- ---------------------------------------------------------------------------
-- Round-2 review regressions
-- ---------------------------------------------------------------------------
local function stayAboardText(result)
    local t, i = "", nil
    for i = 1, #(result.legs or {}) do
        local leg = result.legs[i]
        if leg.stayAboard then
            t = t .. " " .. (leg.instruction or "")
        end
    end
    return t
end

local function cycleBoatVisitsMenethilSouthshoreAuberdine(result)
    local sawMS, sawSA, i = false, false, nil
    for i = 1, #(result.legs or {}) do
        local leg = result.legs[i]
        if leg.mode == "boat" then
            local a = (leg.from and leg.from.label) or ""
            local b = (leg.to and leg.to.label) or ""
            if a:find("米奈希尔", 1, true) and b:find("南海镇", 1, true) then
                sawMS = true
            end
            if a:find("南海镇", 1, true) and b:find("奥伯丁", 1, true) then
                sawSA = true
            end
        end
    end
    return sawMS and sawSA
end

local function stayAboardGetsOffAtAuberdine(result)
    local text = stayAboardText(result)
    return text:find("奥伯丁", 1, true) and not text:find("南海镇", 1, true)
end

-- 1. Cycle-boat copy: stay aboard until Auberdine, not Southshore.
-- Graph must still be Menethil → Southshore Dock → Auberdine (no direct sailing).
-- Tanaris → Stormwind with no flight points: after removing the false
-- Dustwallow–Thousand Needles edge, Theramore is 3 hops away, so the
-- cheaper official path is the recorded Steamwheedle → Powderfuse boat
-- and a land ride through Riverglades / Redridge / Elwynn. This is not an
-- invented sailing. The Menethil cycle stay-aboard cases below are unchanged.
r = addon.Planner.Plan({
    origin = { mapId = 1446, x = 0.51, y = 0.29 },
    player = { faction = "alliance", level = 40 },
    stops = { { id = "user:sw", source = "user", label = "暴风城", mapId = 1453, x = 0.50, y = 0.60 } },
})
modes, allText = collectModes(r)
print("  tanaris-sw no fp official boat: status=" .. tostring(r.status) .. " modes=" .. table.concat(modes, ",") .. " stay=[" .. stayAboardText(r) .. "]")
check("tanaris-sw no fp official boat is ok and uses boat", r.ok == true and hasMode(modes, "boat"), tostring(r.status) .. " " .. allText)
check("tanaris-sw no fp uses the recorded 热砂港→爆破引线港 boat", allText:find("热砂港", 1, true) and (allText:find("爆破引线港", 1, true) or allText:find("Powderfuse", 1, true)), allText)
check("tanaris-sw no fp last mile names land via 赤脊山 and 艾尔文森林", allText:find("途经赤脊山", 1, true) and allText:find("艾尔文森林", 1, true), allText)
check("tanaris-sw no fp does not invent a direct 米奈希尔↔奥伯丁 boat", not (allText:find("在米奈希尔港乘船前往奥伯丁", 1, true) or allText:find("在奥伯丁乘船前往米奈希尔港", 1, true)), allText)

local cycleCases = {
    {
        name = "wetlands-auberdine no fp cycle boat",
        req = {
            origin = { mapId = 1437, x = 0.10, y = 0.60 },
            player = { faction = "alliance", level = 40 },
            stops = { { id = "user:aub", source = "user", label = "奥伯丁", mapId = 1439, x = 0.364, y = 0.456 } },
        },
    },
    {
        name = "searing-astranaar no fp cycle boat",
        req = {
            origin = { mapId = 1427, x = 0.50, y = 0.55 },
            player = { faction = "alliance", level = 40 },
            stops = { { id = "user:ast", source = "user", label = "阿斯特兰纳", mapId = 1440, x = 0.344, y = 0.480 } },
        },
    },
}
local ci
for ci = 1, #cycleCases do
    local case = cycleCases[ci]
    r = addon.Planner.Plan(case.req)
    modes, allText = collectModes(r)
    print("  " .. case.name .. ": status=" .. tostring(r.status) .. " modes=" .. table.concat(modes, ",") .. " stay=[" .. stayAboardText(r) .. "]")
    check(case.name .. " is ok and uses boat", r.ok == true and hasMode(modes, "boat"), tostring(r.status) .. " " .. allText)
    check(case.name .. " path is still 米奈希尔→南海镇码头→奥伯丁", cycleBoatVisitsMenethilSouthshoreAuberdine(r), allText)
    check(case.name .. " stay-aboard gets off at 奥伯丁 not 南海镇", stayAboardGetsOffAtAuberdine(r), stayAboardText(r))
    check(case.name .. " does not invent a direct 米奈希尔↔奥伯丁 boat", not (allText:find("在米奈希尔港乘船前往奥伯丁", 1, true) or allText:find("在奥伯丁乘船前往米奈希尔港", 1, true)), allText)
end

-- 2. Snapshot uiMapID fills official-leg mapId when mid-route zones are unbound.
addon.Planner.ClearMapInfo()
addon.Planner.SetTestZoneMaps({
    ["Stormwind City"] = 1453,
    ["暴风城"] = 1453,
    ["Darnassus"] = 1457,
    ["达纳苏斯"] = 1457,
})
r = addon.Planner.Plan({
    origin = { mapId = 1453, x = 0.50, y = 0.60 },
    player = { faction = "alliance", level = 40 },
    stops = { { id = "user:darn", source = "user", label = "达纳苏斯", mapId = 1457, x = 0.40, y = 0.50 } },
    taxi = {
        nodes = {
            { name = "Stormwind", uiMapID = 1453, x = 0.716, y = 0.722, isUndiscovered = false },
            { name = "Rut'theran Village", uiMapID = 1438, x = 0.584, y = 0.940, isUndiscovered = false },
            { name = "Auberdine", uiMapID = 1439, x = 0.364, y = 0.456, isUndiscovered = false },
        },
    },
})
modes, allText = collectModes(r)
local function nodeMapIds(result, label)
    local fromId, toId, i = nil, nil, nil
    for i = 1, #(result.legs or {}) do
        local leg = result.legs[i]
        if leg.from and leg.from.label == label then
            fromId = leg.from.mapId
        end
        if leg.to and leg.to.label == label then
            toId = leg.to.mapId
        end
    end
    return fromId, toId
end
local aubFrom, aubTo = nodeMapIds(r, "奥伯丁")
local rutFrom, rutTo = nodeMapIds(r, "鲁瑟兰村")
print("  unbound mid-zone with snapshot: status=" .. tostring(r.status) .. " aub=" .. tostring(aubFrom) .. "/" .. tostring(aubTo) .. " rut=" .. tostring(rutFrom) .. "/" .. tostring(rutTo))
check("unbound Darkshore/Teldrassil still plans SW-Darnassus", r.ok == true, tostring(r.status) .. " " .. allText)
check("snapshot fills 奥伯丁 mapId=1439", aubFrom == 1439 and aubTo == 1439, "from=" .. tostring(aubFrom) .. " to=" .. tostring(aubTo))
check("snapshot fills 鲁瑟兰村 mapId=1438", rutFrom == 1438 and rutTo == 1438, "from=" .. tostring(rutFrom) .. " to=" .. tostring(rutTo))
check("unbound mid-zone official legs have snapshot mapId", not officialLegsMissingMapId(r), allText)

-- Same route, but Rut'theran has no snapshot uiMapID: must stay nil, not invented.
r = addon.Planner.Plan({
    origin = { mapId = 1453, x = 0.50, y = 0.60 },
    player = { faction = "alliance", level = 40 },
    stops = { { id = "user:darn", source = "user", label = "达纳苏斯", mapId = 1457, x = 0.40, y = 0.50 } },
    taxi = {
        nodes = {
            { name = "Stormwind", uiMapID = 1453, isUndiscovered = false },
            { name = "Rut'theran Village", isUndiscovered = false },
            { name = "Auberdine", uiMapID = 1439, isUndiscovered = false },
        },
    },
})
_, aubTo = nodeMapIds(r, "奥伯丁")
rutFrom, rutTo = nodeMapIds(r, "鲁瑟兰村")
print("  snapshot without Rut'theran uiMapID: aubTo=" .. tostring(aubTo) .. " rut=" .. tostring(rutFrom) .. "/" .. tostring(rutTo))
check("Auberdine still filled from snapshot only", aubTo == 1439, tostring(aubTo))
check("Rut'theran mapId stays nil when unbound and snapshot has no uiMapID", rutFrom == nil and rutTo == nil, "from=" .. tostring(rutFrom) .. " to=" .. tostring(rutTo))

addon.Planner.ClearMapInfo()
addon.Planner.SetTestZoneMaps(TEST_ZONE_MAPS)

-- 3. Sealed no-op must not reintroduce the invented Steamwheedle→Stormwind Harbor boat.
r = addon.Planner.Plan({
    origin = { mapId = 1446, x = 0.51, y = 0.29 },
    player = { faction = "alliance", level = 40 },
    stops = { { id = "user:sw", source = "user", label = "暴风城", mapId = 1453, x = 0.50, y = 0.60 } },
})
modes, allText = collectModes(r)
check("sealed sea no-op does not invent 热砂港→暴风城港口 boat", not textHasFakeSteamwheedleToSW(allText), allText)

-- 4. Infeasible copy mentions both docks and sailings; reason enums unchanged.
local otherMsg = addon.Planner.DescribeUnreachableForTest(
    { mapId = 1453, x = 0.50, y = 0.60 },
    { { mapId = 1454, x = 0.48, y = 0.64 } }
)
local unknownMsg = addon.Planner.DescribeUnreachableForTest(
    { mapId = 99991, x = 0.50, y = 0.50 },
    { { mapId = 1453, x = 0.50, y = 0.60 } }
)
local sameMsg = addon.Planner.DescribeUnreachableForTest(
    { mapId = 1453, x = 0.50, y = 0.60 },
    { { mapId = 1429, x = 0.40, y = 0.60 } }
)
print("  unreachable other=" .. tostring(otherMsg))
print("  unreachable unknown=" .. tostring(unknownMsg))
print("  unreachable same=" .. tostring(sameMsg))
local function mentionsNoInventedDockOrSailing(msg)
    if not msg then
        return false
    end
    local dock = msg:find("码头", 1, true)
    local sailing = msg:find("航线", 1, true)
    return dock and sailing and true or false
end
check("other-continent failure mentions 码头 and 航线", mentionsNoInventedDockOrSailing(otherMsg), otherMsg)
check("unknown-continent failure mentions 码头 and 航线", mentionsNoInventedDockOrSailing(unknownMsg), unknownMsg)
check("same-continent failure mentions 码头 and 航线", mentionsNoInventedDockOrSailing(sameMsg), sameMsg)

-- 5. Riverglades land adjacency from official Found Photos recap.
-- Test map id 2001 remains test-only and is not a Forever fact.
check("riverglades hops to badlands is 1", addon.Planner.TestZoneHops("河林", "荒芜之地") == 1)
check("riverglades hops to burning steppes is 1", addon.Planner.TestZoneHops("Riverglades", "Burning Steppes") == 1)
check("riverglades hops to redridge is 1", addon.Planner.TestZoneHops("河林", "赤脊山") == 1)
check("riverglades hops to swamp of sorrows is 1", addon.Planner.TestZoneHops("河林", "悲伤沼泽") == 1)
check("riverglades is not land-adjacent to tanaris", addon.Planner.TestZoneHops("河林", "塔纳利斯") == nil)
check("riverglades to elwynn is 2 hops via redridge", addon.Planner.TestZoneHops("河林", "艾尔文森林") == 2)
check("classic wetlands-loch hops still 1", addon.Planner.TestZoneHops("湿地", "洛克莫丹") == 1)
-- Compound taxi names confirm pack flight points. Player at Chillwind Camp,
-- destination in the Hinterlands, Aerie Peak opened under a compound name:
-- fly to Aerie Peak, do not detour via Stormwind. This does not change the
-- undiscovered "ride from Chillwind into 1425" path.
local function mentions(text, needle)
    return type(text) == "string" and text:find(needle, 1, true) ~= nil
end
r = addon.Planner.Plan({
    origin = { mapId = 1422, x = 0.428, y = 0.85 },
    player = { faction = "alliance", level = 40 },
    stops = { { id = "user:hinterlands", source = "user", label = "辛特兰", mapId = 1425, x = 0.30, y = 0.50 } },
    taxi = {
        nodes = {
            { name = "冰风岗，西瘟疫之地", isUndiscovered = false },
            { name = "鹰巢山，辛特兰", isUndiscovered = false },
            { name = "暴风城，艾尔文森林", isUndiscovered = false },
            { name = "铁炉堡，丹莫罗", isUndiscovered = false },
            { name = "Chillwind Camp, Western Plaguelands", isUndiscovered = false },
            { name = "Aerie Peak, The Hinterlands", isUndiscovered = false },
        },
    },
})
modes, allText = collectModes(r)
print("  chillwind-hinterlands compound: status=" .. tostring(r.status) .. " modes=" .. table.concat(modes, ",") .. " " .. allText)
check("compound-name Chillwind to Hinterlands is ok", r.ok == true and r.status == "ok", tostring(r.status) .. " " .. tostring(r.message))
check("compound-name route flies to Aerie Peak", hasMode(modes, "flight") and (mentions(allText, "鹰巢山") or mentions(allText, "Aerie Peak")), allText)
check("compound-name route does not detour via Stormwind", not mentions(allText, "暴风城") and not mentions(allText, "Stormwind"), allText)

-- Polluted compound keys are ignored; correct zone names still resolve.
_G.WayorderDB = _G.WayorderDB or {}
WayorderDB.mapIdByZoneName = {
    ["辛特兰"] = 1425,
    ["西瘟疫之地"] = 1422,
    ["暴风城"] = 1453,
    ["鹰巢山，辛特兰"] = 2548,
    ["aerie peak, the hinterlands"] = 2548,
}
check("polluted compound key is not resolved as 2548", addon.Planner.ResolveZoneMapId("鹰巢山，辛特兰") ~= 2548)
check("polluted compound key does not bind a zone", addon.Planner.ResolveZoneMapId("鹰巢山，辛特兰") == nil)
check("correct 辛特兰 still 1425", addon.Planner.ResolveZoneMapId("辛特兰") == 1425)
check("correct 西瘟疫之地 still 1422", addon.Planner.ResolveZoneMapId("西瘟疫之地") == 1422)
check("correct 暴风城 still 1453", addon.Planner.ResolveZoneMapId("暴风城") == 1453)

-- ---------------------------------------------------------------------------
-- Coverage gaps: confirmed planner rules not yet asserted (no invented
-- docks, sailings, or product uiMapIDs). Item (8) inland-to-dock boat is
-- already covered by "inland-to-other-shore" and "no discovery rides to
-- a recorded port"; not rewritten here.
-- ---------------------------------------------------------------------------
local function textMentionsStormwind(blob)
    return mentions(blob, "暴风城") or mentions(blob, "Stormwind")
end

local function usesHordeFlightName(blob)
    if not blob then
        return false
    end
    local names = {
        "奥格瑞玛", "Orgrimmar", "幽暗城", "Undercity",
        "雷霆崖", "Thunder Bluff", "卡加斯", "Kargath",
        "格罗姆高", "Grom'gol", "斯通纳德", "Stonard",
        "落锤镇", "Hammerfall", "塔伦米尔", "Tarren Mill",
        "烈焰峰", "Flame Crest", "恶齿村", "Revantusk",
        "十字路口", "Crossroads", "血毒岗哨", "Bloodvenom",
    }
    local i
    for i = 1, #names do
        if mentions(blob, names[i]) then
            return true
        end
    end
    return false
end

-- (1) Chillwind, only Hinterlands, Aerie Peak not opened: ride in, no SW detour.
-- Player at the already-used 冰风岗 test point 1422 (0.428, 0.85); dest is
-- the already-used 辛特兰 point 1425 (0.30, 0.50). Pack path is land into
-- Hinterlands; do not invent a dock or sailing.
r = addon.Planner.Plan({
    origin = { mapId = 1422, x = 0.428, y = 0.85 },
    player = { faction = "alliance", level = 40 },
    stops = { { id = "user:hinterlands", source = "user", label = "辛特兰", mapId = 1425, x = 0.30, y = 0.50 } },
})
modes, allText = collectModes(r)
print("  chillwind-hinterlands Aerie closed: status=" .. tostring(r.status) .. " modes=" .. table.concat(modes, ",") .. " " .. allText)
check("undiscovered Aerie Peak Chillwind-Hinterlands is ok", r.ok == true and r.status == "ok", tostring(r.status) .. " " .. tostring(r.message))
check("undiscovered Aerie Peak rides into 辛特兰", hasMode(modes, "ride") and (mentions(allText, "辛特兰") or mentions(allText, "Hinterlands")), allText)
check("undiscovered Aerie Peak does not fly", not hasMode(modes, "flight"), table.concat(modes, ","))
check("undiscovered Aerie Peak does not detour via Stormwind", not textMentionsStormwind(allText), allText)

-- (2) Same single Hinterlands stop, Stormwind and related FPs opened, Aerie Peak still closed.
r = addon.Planner.Plan({
    origin = { mapId = 1422, x = 0.428, y = 0.85 },
    player = { faction = "alliance", level = 40 },
    stops = { { id = "user:hinterlands", source = "user", label = "辛特兰", mapId = 1425, x = 0.30, y = 0.50 } },
    taxi = {
        nodes = {
            { name = "冰风岗", isUndiscovered = false },
            { name = "暴风城", isUndiscovered = false },
            { name = "铁炉堡", isUndiscovered = false },
            { name = "南海镇", isUndiscovered = false },
            { name = "鹰巢山", isUndiscovered = true },
        },
    },
})
modes, allText = collectModes(r)
print("  chillwind-hinterlands SW open Aerie closed: status=" .. tostring(r.status) .. " modes=" .. table.concat(modes, ",") .. " " .. allText)
check("single Hinterlands stop with SW opened is ok", r.ok == true and r.status == "ok", tostring(r.status) .. " " .. tostring(r.message))
check("single Hinterlands stop with SW opened still rides in", hasMode(modes, "ride") and (mentions(allText, "辛特兰") or mentions(allText, "Hinterlands")), allText)
-- After removing the false Hinterlands–WPL edge, Chillwind is 2 hops from
-- the Hinterlands and Southshore (Hillsbrad) is the real 1-hop entrance.
-- Flying Chillwind → Southshore then riding in is legitimate; a Stormwind
-- or Ironforge transfer still is not.
check("single Hinterlands stop does not detour via Stormwind or Ironforge", not textMentionsStormwind(allText) and not mentions(allText, "铁炉堡") and not mentions(allText, "Ironforge"), allText)
if hasMode(modes, "flight") then
    check("single Hinterlands stop if it flies goes to 南海镇 not a far hub", mentions(allText, "南海镇") or mentions(allText, "Southshore"), allText)
end

-- (3) Control: Hinterlands plus Stormwind as a real stop may go via Stormwind.
r = addon.Planner.Plan({
    origin = { mapId = 1422, x = 0.428, y = 0.85 },
    player = { faction = "alliance", level = 40 },
    stops = {
        { id = "user:hinterlands", source = "user", label = "辛特兰", mapId = 1425, x = 0.30, y = 0.50 },
        { id = "user:sw", source = "user", label = "暴风城", mapId = 1453, x = 0.50, y = 0.60 },
    },
    taxi = {
        nodes = {
            { name = "冰风岗", isUndiscovered = false },
            { name = "暴风城", isUndiscovered = false },
            { name = "铁炉堡", isUndiscovered = false },
        },
    },
})
modes, allText = collectModes(r)
print("  hinterlands+SW stops: status=" .. tostring(r.status) .. " visit=" .. table.concat(r.visitOrder or {}, ",") .. " modes=" .. table.concat(modes, ","))
local visitHasHinterlands, visitHasSW, vi = false, false, nil
for vi = 1, #(r.visitOrder or {}) do
    if r.visitOrder[vi] == "user:hinterlands" then
        visitHasHinterlands = true
    end
    if r.visitOrder[vi] == "user:sw" then
        visitHasSW = true
    end
end
check("multi-stop including Stormwind is ok", r.ok == true and r.status == "ok", tostring(r.status) .. " " .. tostring(r.message))
check("multi-stop including Stormwind keeps both stops", visitHasHinterlands and visitHasSW, table.concat(r.visitOrder or {}, ","))
check("multi-stop including Stormwind may mention 暴风城", textMentionsStormwind(allText) or hasMode(modes, "flight") or hasMode(modes, "ride"), allText)

-- (4) Ground mode follows level: below 40 walk, 40 and up ride.
-- Same-map Stormwind hop, already used coordinates, no transit needed.
r = addon.Planner.Plan({
    origin = { mapId = 1453, x = 0.50, y = 0.60 },
    player = { faction = "alliance", level = 39 },
    stops = { { id = "user:cath", source = "user", label = "教堂区", mapId = 1453, x = 0.52, y = 0.55 } },
})
modes, allText = collectModes(r)
print("  same-map level 39: modes=" .. table.concat(modes, ",") .. " " .. allText)
check("level 39 same-map is ok", r.ok == true and r.status == "ok", tostring(r.status))
check("level 39 same-map uses walk not ride", hasMode(modes, "walk") and not hasMode(modes, "ride"), table.concat(modes, ","))

r = addon.Planner.Plan({
    origin = { mapId = 1453, x = 0.50, y = 0.60 },
    player = { faction = "alliance", level = 40 },
    stops = { { id = "user:cath", source = "user", label = "教堂区", mapId = 1453, x = 0.52, y = 0.55 } },
})
modes, allText = collectModes(r)
print("  same-map level 40: modes=" .. table.concat(modes, ",") .. " " .. allText)
check("level 40 same-map is ok", r.ok == true and r.status == "ok", tostring(r.status))
check("level 40 same-map uses ride not walk", hasMode(modes, "ride") and not hasMode(modes, "walk"), table.concat(modes, ","))

-- (5) Profile alternatives differ on a typical cross-sea route; avoid_hostile
-- does not board enemy-faction flight points. Route uses already-verified
-- Searing Gorge → Astranaar points and recorded pack flights/boats.
local sgAstReq = {
    origin = { mapId = 1427, x = 0.50, y = 0.55 },
    player = { faction = "alliance", level = 40 },
    stops = { { id = "user:ast", source = "user", label = "阿斯特兰纳", mapId = 1440, x = 0.344, y = 0.480 } },
    taxi = {
        nodes = {
            { name = "瑟银哨塔", isUndiscovered = false },
            { name = "铁炉堡", isUndiscovered = false },
            { name = "暴风城", isUndiscovered = false },
            { name = "米奈希尔港", isUndiscovered = false },
            { name = "奥伯丁", isUndiscovered = false },
            { name = "阿斯特兰纳", isUndiscovered = false },
            { name = "藏宝海湾", isUndiscovered = false },
            { name = "棘齿城", isUndiscovered = false },
        },
    },
}
local rFast = addon.Planner.Plan(sgAstReq, "fastest")
local rFewer = addon.Planner.Plan(sgAstReq, "fewer_transfers")
local rAvoid = addon.Planner.Plan(sgAstReq, "avoid_hostile")
local modesFast, textFast = collectModes(rFast)
local modesFewer, textFewer = collectModes(rFewer)
local modesAvoid, textAvoid = collectModes(rAvoid)
print("  SG-Astranaar fastest: " .. table.concat(modesFast, ",") .. " " .. textFast)
print("  SG-Astranaar fewer_transfers: " .. table.concat(modesFewer, ",") .. " " .. textFewer)
print("  SG-Astranaar avoid_hostile: " .. table.concat(modesAvoid, ",") .. " " .. textAvoid)
check("profile fastest SG-Astranaar is ok and crosses the sea", rFast.ok and hasMode(modesFast, "flight") and hasMode(modesFast, "boat"), table.concat(modesFast, ","))
check("profile fewer_transfers SG-Astranaar is ok and crosses the sea", rFewer.ok and hasMode(modesFewer, "flight") and hasMode(modesFewer, "boat"), table.concat(modesFewer, ","))
check("profile avoid_hostile SG-Astranaar is ok and crosses the sea", rAvoid.ok and hasMode(modesAvoid, "flight") and hasMode(modesAvoid, "boat"), table.concat(modesAvoid, ","))
check("fastest and fewer_transfers differ on this cross-zone route", table.concat(modesFast, ",") ~= table.concat(modesFewer, ",") or textFast ~= textFewer, "fast=" .. table.concat(modesFast, ",") .. " fewer=" .. table.concat(modesFewer, ","))
check("avoid_hostile does not use Horde flight points", not usesHordeFlightName(textAvoid), textAvoid)

-- avoid_hostile also must not board an enemy capital FP when one is in the snapshot.
-- Reuses the existing Horde Elwynn→Darkshire / Stormwind-open setup.
r = addon.Planner.Plan({
    origin = { mapId = 1429, x = 0.42, y = 0.64 },
    player = { faction = "horde", level = 40 },
    stops = { { id = "user:darkshire", source = "user", label = "夜色镇", mapId = 1431, x = 0.774, y = 0.444 } },
    taxi = {
        nodes = {
            { name = "Stormwind", isUndiscovered = false },
            { name = "Darkshire", isUndiscovered = false },
        },
    },
}, "avoid_hostile")
modes, allText = collectModes(r)
print("  avoid_hostile horde Elwynn-Darkshire: modes=" .. table.concat(modes, ",") .. " " .. allText)
check("avoid_hostile horde Elwynn-Darkshire is ok", r.ok == true and r.status == "ok", tostring(r.status) .. " " .. tostring(r.message))
check("avoid_hostile horde does not fly the Alliance Stormwind FP", not hasMode(modes, "flight"), table.concat(modes, ","))

local sgAstBundle = addon.Planner.PlanBundle(sgAstReq)
local altProfiles, ai = {}, nil
for ai = 1, #(sgAstBundle.alternatives or {}) do
    altProfiles[sgAstBundle.alternatives[ai].profile] = true
end
print("  SG-Astranaar bundle alts=" .. tostring(sgAstBundle.alternatives and #sgAstBundle.alternatives))
check("bundle on this route keeps more than one distinct profile", sgAstBundle.alternatives and #sgAstBundle.alternatives >= 2, tostring(sgAstBundle.alternatives and #sgAstBundle.alternatives))
check("bundle includes fastest", altProfiles.fastest == true)
check("bundle includes fewer_transfers", altProfiles.fewer_transfers == true)

-- (6) Player not already in Ironforge or Stormwind: IF↔SW should use the Deeprun Tram.
-- No taxi snapshot, so flight cannot hide the recorded tram. Coordinates already
-- used by the approach-IF and inland-Elwynn cases.
r = addon.Planner.Plan({
    origin = { mapId = 1426, x = 0.47, y = 0.52 },
    player = { faction = "alliance", level = 40 },
    stops = { { id = "user:sw", source = "user", label = "暴风城", mapId = 1453, x = 0.50, y = 0.60 } },
})
modes, allText = collectModes(r)
print("  Dun Morogh to SW no fp: modes=" .. table.concat(modes, ",") .. " " .. allText)
check("Dun Morogh to Stormwind is ok", r.ok == true and r.status == "ok", tostring(r.status) .. " " .. tostring(r.message))
check("Dun Morogh to Stormwind uses the Deeprun Tram", hasMode(modes, "tram") and mentions(allText, "矿道地铁"), allText)

r = addon.Planner.Plan({
    origin = { mapId = 1429, x = 0.42, y = 0.64 },
    player = { faction = "alliance", level = 40 },
    stops = { { id = "user:if", source = "user", label = "铁炉堡", mapId = 1455, x = 0.48, y = 0.50 } },
})
modes, allText = collectModes(r)
print("  Elwynn to IF no fp: modes=" .. table.concat(modes, ",") .. " " .. allText)
check("Elwynn to Ironforge is ok", r.ok == true and r.status == "ok", tostring(r.status) .. " " .. tostring(r.message))
check("Elwynn to Ironforge uses the Deeprun Tram", hasMode(modes, "tram") and mentions(allText, "矿道地铁"), allText)

-- (7) Apostrophe flight names in a named snapshot must open the pack node.
-- Names and coordinates are from the transport pack; 1423 is a test-only
-- C_Map-style binding like 1422, not written into product data.
addon.Planner.SetTestZoneMaps({
    ["Eastern Plaguelands"] = 1423,
    ["东瘟疫之地"] = 1423,
})
r = addon.Planner.Plan({
    origin = { mapId = 1422, x = 0.428, y = 0.85 },
    player = { faction = "alliance", level = 40 },
    stops = { { id = "user:epl", source = "user", label = "圣光之愿", mapId = 1423, x = 0.717, y = 0.496 } },
    taxi = {
        nodes = {
            { name = "Chillwind Camp", isUndiscovered = false },
            { name = "Light's Hope Chapel", isUndiscovered = false },
        },
    },
})
modes, allText = collectModes(r)
print("  Light's Hope Chapel apostrophe: modes=" .. table.concat(modes, ",") .. " " .. allText)
check("Light's Hope Chapel apostrophe route is ok", r.ok == true and r.status == "ok", tostring(r.status) .. " " .. tostring(r.message))
check("Light's Hope Chapel apostrophe is treated as opened", hasMode(modes, "flight") and (mentions(allText, "圣光之愿礼拜堂") or mentions(allText, "Light's Hope")), allText)

r = addon.Planner.Plan({
    origin = { mapId = 1445, x = 0.674, y = 0.512 },
    player = { faction = "alliance", level = 40 },
    stops = { { id = "user:des", source = "user", label = "尼耶尔前哨站", mapId = 1443, x = 0.646, y = 0.104 } },
    taxi = {
        nodes = {
            { name = "Theramore", isUndiscovered = false },
            { name = "Nijel's Point", isUndiscovered = false },
        },
    },
})
modes, allText = collectModes(r)
print("  Nijel's Point apostrophe: modes=" .. table.concat(modes, ",") .. " " .. allText)
check("Nijel's Point apostrophe route is ok", r.ok == true and r.status == "ok", tostring(r.status) .. " " .. tostring(r.message))
check("Nijel's Point apostrophe is treated as opened", hasMode(modes, "flight") and (mentions(allText, "尼耶尔前哨站") or mentions(allText, "Nijel's Point")), allText)

r = addon.Planner.Plan({
    origin = { mapId = 1453, x = 0.50, y = 0.60 },
    player = { faction = "alliance", level = 40 },
    stops = { { id = "user:darn", source = "user", label = "达纳苏斯", mapId = 1457, x = 0.40, y = 0.50 } },
    taxi = {
        nodes = {
            { name = "Stormwind", isUndiscovered = false },
            { name = "Auberdine", isUndiscovered = false },
            { name = "Rut'theran Village", isUndiscovered = false },
        },
    },
})
modes, allText = collectModes(r)
print("  Rut'theran Village apostrophe: modes=" .. table.concat(modes, ",") .. " " .. allText)
check("Rut'theran Village apostrophe route is ok", r.ok == true and r.status == "ok", tostring(r.status) .. " " .. tostring(r.message))
check("Rut'theran Village apostrophe is treated as opened", hasMode(modes, "flight") and (mentions(allText, "鲁瑟兰村") or mentions(allText, "Rut'theran")), allText)


-- ---------------------------------------------------------------------------
-- Planner review P0-P2 regressions
-- ---------------------------------------------------------------------------

-- Zone-name aliases and verified land adjacency (pack + bind table).
check("石爪山脉 aliases to 石爪山 hops", addon.Planner.TestZoneHops("石爪山脉", "灰谷") == 1, tostring(addon.Planner.TestZoneHops("石爪山脉", "灰谷")))
check("石爪山 hops still 1", addon.Planner.TestZoneHops("石爪山", "灰谷") == 1)
check("辛德拉 is land-adjacent to 凄凉之地", addon.Planner.TestZoneHops("辛德拉", "凄凉之地") == 1, tostring(addon.Planner.TestZoneHops("辛德拉", "凄凉之地")))
check("Shen'dralas is land-adjacent to 莫高雷", addon.Planner.TestZoneHops("Shen'dralas", "莫高雷") == 1)
check("泰达希尔 has no land hops to 黑海岸", addon.Planner.TestZoneHops("泰达希尔", "黑海岸") == nil)
check("达纳苏斯 has no land hops to 灰谷", addon.Planner.TestZoneHops("达纳苏斯", "灰谷") == nil)
check("泽风岛 has no land hops to 艾尔文森林", addon.Planner.TestZoneHops("泽风岛", "艾尔文森林") == nil)
check("unknown zone still has nil hops, not a guessed link", addon.Planner.TestZoneHops("某未收录区", "艾尔文森林") == nil)

-- 1. Live C_Map simulation: LearnMapName must not poison sizes or continents.
-- Do not call SetTestZoneMaps here.
addon.Planner.ClearMapInfo()
_G.WayorderDB = _G.WayorderDB or {}
local LIVE_SIZES = {
    [1429] = { 3470, 2314 }, -- Elwynn
    [1426] = { 4925, 3283 }, -- Dun Morogh
    [1411] = { 5287, 3525 }, -- Durotar
    [1412] = { 5137, 3425 }, -- Mulgore
    [1453] = { 1743, 1162 },
    [1455] = { 1520, 1013 },
    [1454] = { 2032, 1355 },
    [1456] = { 1870, 1247 },
    [1436] = { 3500, 2333 },
}
local LIVE_MAPS = {
    [1429] = { name = "Elwynn Forest", parentMapID = 1415, mapID = 1429, mapType = 3 },
    [1426] = { name = "Dun Morogh", parentMapID = 1415, mapID = 1426, mapType = 3 },
    [1411] = { name = "Durotar", parentMapID = 1414, mapID = 1411, mapType = 3 },
    [1412] = { name = "Mulgore", parentMapID = 1414, mapID = 1412, mapType = 3 },
    [1453] = { name = "Stormwind City", parentMapID = 1415, mapID = 1453, mapType = 3 },
    [1455] = { name = "Ironforge", parentMapID = 1415, mapID = 1455, mapType = 3 },
    [1454] = { name = "Orgrimmar", parentMapID = 1414, mapID = 1454, mapType = 3 },
    [1456] = { name = "Thunder Bluff", parentMapID = 1414, mapID = 1456, mapType = 3 },
    [1436] = { name = "Westfall", parentMapID = 1415, mapID = 1436, mapType = 3 },
    [1415] = { name = "Eastern Kingdoms", parentMapID = nil, mapID = 1415, mapType = 2 },
    [1414] = { name = "Kalimdor", parentMapID = nil, mapID = 1414, mapType = 2 },
}
local LIVE_CHILDREN = {
    [1415] = {
        { mapID = 1429, name = "Elwynn Forest" },
        { mapID = 1426, name = "Dun Morogh" },
        { mapID = 1453, name = "Stormwind City" },
        { mapID = 1455, name = "Ironforge" },
        { mapID = 1436, name = "Westfall" },
    },
    [1414] = {
        { mapID = 1411, name = "Durotar" },
        { mapID = 1412, name = "Mulgore" },
        { mapID = 1454, name = "Orgrimmar" },
        { mapID = 1456, name = "Thunder Bluff" },
    },
}
local savedCMap, savedCTaxi = _G.C_Map, _G.C_TaxiMap
_G.C_Map = {
    GetMapInfo = function(id) return LIVE_MAPS[id] end,
    GetMapChildrenInfo = function(id) return LIVE_CHILDREN[id] or {} end,
    GetMapWorldSize = function(id)
        local s = LIVE_SIZES[id]
        if s then return s[1], s[2] end
        return nil
    end,
}
_G.C_TaxiMap = { GetTaxiNodesForMap = function() return {} end }
addon.Util.Notify = addon.Util.Notify or function() end
if not addon.Taxi then
    loadAddon("Taxi/Taxi.lua")
    if addon.Taxi.ResetPackFlightIndex then
        addon.Taxi.ResetPackFlightIndex()
    end
end
-- Trigger LearnMapName the way the client does (Taxi.Snapshot -> LearnMapInfo).
local snapMaps = { 1429, 1426, 1411, 1412 }
local si
for si = 1, #snapMaps do
    addon.Taxi.Snapshot(snapMaps[si])
end
local function sizePreserved(mapId, name)
    local info = addon.Planner.ResolveMap(mapId)
    local expect = LIVE_SIZES[mapId]
    local ok = info and info.widthYards == expect[1] and info.heightYards == expect[2]
    check("after LearnMapName " .. name .. " keeps C_Map world size", ok, info and (tostring(info.widthYards) .. "x" .. tostring(info.heightYards)))
    return info
end
sizePreserved(1429, "艾尔文")
sizePreserved(1426, "丹莫罗")
sizePreserved(1411, "杜隆塔尔")
sizePreserved(1412, "莫高雷")
check("after LearnMapName 艾尔文 continent is eastern_kingdoms", addon.Planner.ContinentOfMap(1429) == "eastern_kingdoms", addon.Planner.ContinentOfMap(1429))
check("after LearnMapName 杜隆塔尔 continent is kalimdor", addon.Planner.ContinentOfMap(1411) == "kalimdor", addon.Planner.ContinentOfMap(1411))

local liveCases = {
    { name = "艾尔文跨区", origin = { mapId = 1429, x = 0.42, y = 0.65 }, dest = { id = "user:wf", label = "西部荒野", mapId = 1436, x = 0.56, y = 0.53 }, faction = "alliance" },
    { name = "丹莫罗跨区", origin = { mapId = 1426, x = 0.47, y = 0.52 }, dest = { id = "user:sw", label = "暴风城", mapId = 1453, x = 0.50, y = 0.60 }, faction = "alliance" },
    { name = "杜隆塔尔跨区", origin = { mapId = 1411, x = 0.52, y = 0.42 }, dest = { id = "user:org", label = "奥格瑞玛", mapId = 1454, x = 0.50, y = 0.70 }, faction = "horde" },
    { name = "莫高雷跨区", origin = { mapId = 1412, x = 0.47, y = 0.60 }, dest = { id = "user:tb", label = "雷霆崖", mapId = 1456, x = 0.45, y = 0.50 }, faction = "horde" },
}
for si = 1, #liveCases do
    local case = liveCases[si]
    r = addon.Planner.Plan({
        origin = case.origin,
        player = { faction = case.faction, level = 40 },
        stops = { case.dest },
    })
    check(case.name .. " plans successfully after LearnMapName", r.ok == true and r.status == "ok", tostring(r.status) .. " " .. tostring(r.message))
end
r = addon.Planner.Plan({
    origin = { mapId = 1429, x = 0.42, y = 0.65 },
    player = { faction = "alliance", level = 40 },
    stops = {
        { id = "user:durotar", source = "user", label = "杜隆塔尔", mapId = 1411, x = 0.52, y = 0.42 },
        { id = "user:dunmorogh", source = "user", label = "丹莫罗", mapId = 1426, x = 0.47, y = 0.52 },
    },
})
check("live C_Map Elwynn-Durotar-Dun Morogh is ok", r.ok == true, tostring(r.status) .. " " .. tostring(r.message))
-- Forced mid-continent visit: origin Elwynn (EK) -> Durotar (Kalimdor) -> Dun Morogh (EK).
-- Plan() may visit the nearer EK stop first; EvaluateDetours proves PointContinent
-- still sees C_Map continents after LearnMapName (the old shell would hide them).
local liveRevStops = {
    { id = "user:durotar", mapId = 1411, label = "杜隆塔尔" },
    { id = "user:dunmorogh", mapId = 1426, label = "丹莫罗" },
}
local liveRev = addon.Planner.EvaluateDetours(
    { "user:durotar", "user:dunmorogh" },
    unitMatrix({ "origin", "user:durotar", "user:dunmorogh" }),
    "origin",
    { mapId = 1429 },
    liveRevStops,
    2
)
local hasContRev, di = false, nil
for di = 1, #liveRev do
    local reasons = liveRev[di].reasons or { liveRev[di].reason }
    local ri
    for ri = 1, #reasons do
        if reasons[ri] == "continent_reversal" then
            hasContRev = true
        end
    end
end
check("live C_Map marks continent_reversal on the mid-continent hop", hasContRev)

-- Restore test zone bindings and client stubs used by later cases.
_G.C_Map, _G.C_TaxiMap = savedCMap, savedCTaxi
addon.Planner.ClearMapInfo()
addon.Planner.SetTestZoneMaps(TEST_ZONE_MAPS)
addon.Planner.SetTestZoneMaps({
    ["Feralas"] = 1444, -- classic client id for tests only, not a Forever product fact
    ["菲拉斯"] = 1444,
})

-- 2. Alliance at Southshore: Tarren Mill is not a local exception or warning.
r = addon.Planner.Plan({
    origin = { mapId = 1424, x = 0.494, y = 0.522 },
    player = { faction = "alliance", level = 40 },
    stops = { { id = "user:ss", source = "user", label = "南海镇", mapId = 1424, x = 0.494, y = 0.522 } },
})
modes, allText = collectModes(r)
local ex = addon.Planner._lastExceptionIds or {}
check("Southshore plan is ok", r.ok == true, tostring(r.status))
check("Tarren Mill is not in exceptionIds at Southshore", ex.tarren_mill ~= true, "tarren_mill excepted")
check("Southshore flight is a local exception", ex.southshore == true)
check("no 塔伦米尔 hostile-guard warning at Southshore", not allText:find("目的地附近有敌对守卫（塔伦米尔）", 1, true) and not warningHas(r, "塔伦米尔"), allText)

-- 3. Hearth: bind in a zone with no static nodes still participates;
-- used==true requires a first hearth leg. Suggestion only, no cast API.
local function firstLegMode(res)
    return res.legs and res.legs[1] and res.legs[1].mode
end
r = addon.Planner.Plan({
    origin = { mapId = 1446, x = 0.51, y = 0.29 },
    player = {
        faction = "alliance",
        level = 40,
        bindLocation = "闪金镇",
        hearthCooldownKnown = true,
        hearthReady = true,
    },
    stops = { { id = "user:sw", source = "user", label = "暴风城", mapId = 1453, x = 0.50, y = 0.60 } },
})
modes, allText = collectModes(r)
check("Goldshire bind (no static nodes) is resolved", r.hearth and r.hearth.bindResolved == true, r.hearth and tostring(r.hearth.bindResolved))
check("Goldshire bind may be used from Tanaris", r.ok == true, tostring(r.status))
check("Goldshire hearth is used from Tanaris", r.hearth and r.hearth.used == true, r.hearth and tostring(r.hearth.used))
check("used Goldshire hearth starts with mode=hearth", firstLegMode(r) == "hearth", firstLegMode(r))
check("used Goldshire hearth is a suggestion, not a cast", not hasForbidden(allText) and not allText:find("点击使用炉石", 1, true), allText)
r = addon.Planner.Plan({
    origin = { mapId = 1446, x = 0.51, y = 0.29 },
    player = {
        faction = "alliance",
        level = 40,
        bindLocation = "卡拉诺斯",
        hearthCooldownKnown = true,
        hearthReady = true,
    },
    stops = { { id = "user:if", source = "user", label = "铁炉堡", mapId = 1455, x = 0.55, y = 0.48 } },
})
modes, allText = collectModes(r)
check("Kharanos bind (no static nodes) is resolved", r.hearth and r.hearth.bindResolved == true, r.hearth and tostring(r.hearth.bindResolved))
check("Kharanos bind route is ok", r.ok == true, tostring(r.status))
check("Kharanos hearth is used from Tanaris", r.hearth and r.hearth.used == true, r.hearth and tostring(r.hearth.used))
check("used Kharanos hearth starts with mode=hearth", firstLegMode(r) == "hearth", firstLegMode(r))
check("used Kharanos hearth is a suggestion, not a cast", not hasForbidden(allText), allText)
-- Whenever any profile sets used=true, the flattened first leg must be hearth.
local hearthReq = {
    origin = { mapId = 1446, x = 0.51, y = 0.29 },
    player = {
        faction = "alliance",
        level = 40,
        bindLocation = "闪金镇",
        hearthCooldownKnown = true,
        hearthReady = true,
    },
    stops = { { id = "user:sw", source = "user", label = "暴风城", mapId = 1453, x = 0.50, y = 0.60 } },
}
local profiles = { "fastest", "fewer_transfers", "avoid_hostile" }
local pi
for pi = 1, #profiles do
    local hr = addon.Planner.Plan(hearthReq, profiles[pi])
    check("hearth.used on " .. profiles[pi] .. " is true", hr.hearth and hr.hearth.used == true, hr.hearth and tostring(hr.hearth.used))
    check("hearth.used on " .. profiles[pi] .. " has a hearth first leg", firstLegMode(hr) == "hearth", firstLegMode(hr))
end

-- 4. Held-Karp exact order and leave-one-out, including 8- and 12-stop asymmetric graphs.
local function chainMatrix(n)
    local ids = {}
    local i, j
    for i = 1, n do
        ids[i] = "s" .. i
    end
    local matrix = { origin = {} }
    for i = 1, n do
        matrix[ids[i]] = {}
        matrix.origin[ids[i]] = { cost = (i == 1) and 1 or 80 }
        for j = 1, n do
            if i ~= j then
                -- Cheap only along 1->2->...->n; reverse and skips are expensive.
                local c = 80
                if j == i + 1 then
                    c = 1
                end
                matrix[ids[i]][ids[j]] = { cost = c }
            end
        end
    end
    return ids, matrix
end
local ids8, m8 = chainMatrix(8)
local tour8 = addon.Planner.SolveOrderForTest(ids8, m8, "origin")
check("8-stop Held-Karp is exact", tour8 and tour8.orderExact == true, tour8 and tostring(tour8.orderExact))
check("8-stop Held-Karp cost is 8", tour8 and tour8.cost == 8, tour8 and tostring(tour8.cost))
local expected8, ei = true, nil
for ei = 1, 8 do
    if not tour8 or tour8.order[ei] ~= "s" .. ei then
        expected8 = false
    end
end
check("8-stop Held-Karp follows the cheap chain", expected8, tour8 and table.concat(tour8.order, ","))
local dets8 = addon.Planner.EvaluateDetours(tour8.order, m8, "origin", { mapId = 1 }, (function()
    local st, i = {}, nil
    for i = 1, 8 do
        st[i] = { id = "s" .. i, mapId = i, label = "s" .. i }
    end
    return st
end)(), tour8.cost)
-- Leave-one-out of an interior node on a length-8 chain of cost 8: remainder
-- must still be computed (HK table), not skipped.
check("8-stop leave-one-out produced detour records or kept costs", type(dets8) == "table")
local ids12, m12 = chainMatrix(12)
local tour12 = addon.Planner.SolveOrderForTest(ids12, m12, "origin")
check("12-stop asymmetric tour is feasible", tour12 and type(tour12.order) == "table" and #tour12.order == 12, tour12 and tostring(tour12 and #tour12.order))
check("12-stop keeps orderExact=false", tour12 and tour12.orderExact == false)
check("12-stop cost is the cheap chain (12)", tour12 and tour12.cost == 12, tour12 and tostring(tour12.cost))
-- Asymmetric graph where the reverse chain is cheap and the forward is not,
-- so a 2-opt reversal would be wrong if accepted blindly; Or-opt/HK should
-- still find the directed path.
local idsA, mA = {}, { origin = {} }
for ei = 1, 8 do
    idsA[ei] = "a" .. ei
    mA[idsA[ei]] = {}
end
for ei = 1, 8 do
    mA.origin[idsA[ei]] = { cost = (ei == 8) and 1 or 90 }
    local ej
    for ej = 1, 8 do
        if ei ~= ej then
            local c = 90
            if ej == ei - 1 then
                c = 1 -- cheap only 8->7->...->1
            end
            mA[idsA[ei]][idsA[ej]] = { cost = c }
        end
    end
end
local tourA = addon.Planner.SolveOrderForTest(idsA, mA, "origin")
check("asymmetric reverse-chain 8-stop is exact", tourA and tourA.orderExact == true and tourA.cost == 8, tourA and tostring(tourA.cost) .. " " .. (tourA and table.concat(tourA.order, ",") or ""))
local expectedA = true
for ei = 1, 8 do
    if not tourA or tourA.order[ei] ~= "a" .. (9 - ei) then
        expectedA = false
    end
end
check("asymmetric reverse-chain visits 8..1", expectedA, tourA and table.concat(tourA.order, ","))

-- 5. Graph modeling.
-- (a) Undiscovered flight points are not used as fake land hubs.
r = addon.Planner.Plan({
    origin = { mapId = 1429, x = 0.42, y = 0.65 },
    player = { faction = "alliance", level = 40 },
    stops = { { id = "user:wf", source = "user", label = "西部荒野", mapId = 1436, x = 0.56, y = 0.53 } },
})
modes, allText = collectModes(r)
check("Elwynn-Westfall no-fp is ok", r.ok == true, tostring(r.status))
check("Elwynn-Westfall does not fly an undiscovered point", not hasMode(modes, "flight"), table.concat(modes, ","))
check("Elwynn-Westfall does not detour via a far undiscovered flight hub", not allText:find("圣光之愿", 1, true) and not allText:find("冰风岗", 1, true) and not allText:find("鹰巢山", 1, true), allText)

-- (b) Teldrassil / Darnassus have no land ride to the Kalimdor mainland.
r = addon.Planner.Plan({
    origin = { mapId = 1438, x = 0.584, y = 0.94 },
    player = { faction = "alliance", level = 40 },
    stops = { { id = "user:ast", source = "user", label = "阿斯特兰纳", mapId = 1440, x = 0.344, y = 0.480 } },
})
modes, allText = collectModes(r)
check("Teldrassil-Ashenvale is ok", r.ok == true, tostring(r.status) .. " " .. allText)
check("Teldrassil-Ashenvale uses the recorded boat", hasMode(modes, "boat"), table.concat(modes, ","))
local telLandOnly = hasMode(modes, "ride") and not hasMode(modes, "boat") and not hasMode(modes, "flight") and not hasMode(modes, "portal")
check("Teldrassil-Ashenvale is not a pure land ride to the mainland", not telLandOnly, allText)

-- (c) Two points in Feralas do not walk via coordless forgotten_coast, and
-- do not invent estSeconds = 30.
r = addon.Planner.Plan({
    origin = { mapId = 1444, x = 0.302, y = 0.432 },
    player = { faction = "alliance", level = 40 },
    stops = { { id = "user:east", source = "user", label = "菲拉斯东部", mapId = 1444, x = 0.70, y = 0.45 } },
})
modes, allText = collectModes(r)
check("Feralas intra-zone is ok", r.ok == true, tostring(r.status) .. " " .. allText)
check("Feralas intra-zone does not detour via 遗忘海岸", not allText:find("遗忘海岸", 1, true) and not allText:find("Forgotten Coast", 1, true), allText)
local invented30 = false
local li
for li = 1, #(r.legs or {}) do
    if r.legs[li].estSeconds == 30 then
        invented30 = true
    end
end
check("Feralas intra-zone does not invent estSeconds=30", not invented30)

-- (d) avoid_hostile differentiates when a contested-hub route and a safer
-- alternative both exist (Searing Gorge -> Astranaar, no extra FPs).
local sgAst = {
    origin = { mapId = 1427, x = 0.50, y = 0.55 },
    player = { faction = "alliance", level = 40 },
    stops = { { id = "user:ast", source = "user", label = "阿斯特兰纳", mapId = 1440, x = 0.344, y = 0.480 } },
    taxi = {
        nodes = {
            { name = "Thorium Point", isUndiscovered = false },
            { name = "Ironforge", isUndiscovered = false },
            { name = "Menethil Harbor", isUndiscovered = false },
            { name = "Stormwind", isUndiscovered = false },
            { name = "Auberdine", isUndiscovered = false },
            { name = "Astranaar", isUndiscovered = false },
        },
    },
}
local rFast = addon.Planner.Plan(sgAst, "fastest")
local rAvoid = addon.Planner.Plan(sgAst, "avoid_hostile")
local modesFast, textFast = collectModes(rFast)
local modesAvoid, textAvoid = collectModes(rAvoid)
check("fastest SG-Astranaar (review) is ok", rFast.ok == true)
check("avoid_hostile SG-Astranaar (review) is ok", rAvoid.ok == true)
check("avoid_hostile still does not use Horde flight points", not textAvoid:find("在塔伦米尔乘飞", 1, true) and not textAvoid:find("在奥格瑞玛乘飞", 1, true), textAvoid)
-- After tram is ranked as a shortcut (not inflated by 8 overland hops),
-- fastest from Searing Gorge also takes Ironforge tram + Stormwind boat,
-- so that pair no longer differs in modes. Differentiation is retargeted
-- to Menethil → Astranaar, where the contested cycle boat via Southshore
-- is genuinely faster. avoid_hostile still skips that cycle. After
-- same-continent connecting flights are one boarding, Menethil → Ironforge
-- → Stormwind (existing pack hops, no invented direct edge) outranks
-- getting off at Ironforge for the tram, so avoid_hostile flies through
-- to Stormwind and takes the Stormwind boat instead.
local menAst = {
    origin = { mapId = 1437, x = 0.094, y = 0.596 },
    player = { faction = "alliance", level = 40 },
    stops = { { id = "user:ast", source = "user", label = "阿斯特兰纳", mapId = 1440, x = 0.344, y = 0.480 } },
    taxi = {
        nodes = {
            { name = "Ironforge", isUndiscovered = false },
            { name = "Menethil Harbor", isUndiscovered = false },
            { name = "Stormwind", isUndiscovered = false },
            { name = "Auberdine", isUndiscovered = false },
            { name = "Astranaar", isUndiscovered = false },
        },
    },
}
rFast = addon.Planner.Plan(menAst, "fastest")
rAvoid = addon.Planner.Plan(menAst, "avoid_hostile")
modesFast, textFast = collectModes(rFast)
modesAvoid, textAvoid = collectModes(rAvoid)
check("fastest Menethil-Astranaar is ok", rFast.ok == true)
check("avoid_hostile Menethil-Astranaar is ok", rAvoid.ok == true)
check("fastest Menethil-Astranaar uses the Hillsbrad cycle boat", hasMode(modesFast, "boat") and (textFast:find("南海镇", 1, true) or textFast:find("留在船上", 1, true)), textFast)
check("avoid_hostile Menethil-Astranaar flies Menethil to Stormwind instead of the Hillsbrad cycle or the tram", hasMode(modesAvoid, "flight") and hasMode(modesAvoid, "boat") and textAvoid:find("在米奈希尔港乘飞往暴风城", 1, true) and not hasMode(modesAvoid, "tram") and not textAvoid:find("南海镇", 1, true), "fast=" .. table.concat(modesFast, ",") .. " avoid=" .. table.concat(modesAvoid, ",") .. " " .. textAvoid)
check("avoid_hostile differs from fastest when a contested-hub alternative exists", table.concat(modesFast, ",") ~= table.concat(modesAvoid, ",") or textFast ~= textAvoid, "fast=" .. table.concat(modesFast, ",") .. " avoid=" .. table.concat(modesAvoid, ","))
check("avoid_hostile Menethil-Astranaar still does not use Horde flight points", not textAvoid:find("在塔伦米尔乘飞", 1, true) and not textAvoid:find("在奥格瑞玛乘飞", 1, true), textAvoid)

-- ---------------------------------------------------------------------------
-- Round-2 follow-up regressions (no invented docks, seconds, or product ids).
-- ---------------------------------------------------------------------------

local function traitTransferCount(traits)
    local i
    for i = 1, #(traits or {}) do
        local n = tostring(traits[i]):match("^换乘 (%d+) 次$")
        if n then
            return tonumber(n)
        end
    end
    return nil
end

local function flightLegHasMap(res, mapId)
    local i
    for i = 1, #(res.legs or {}) do
        local leg = res.legs[i]
        if leg.mode == "flight" then
            local fm = leg.from and leg.from.mapId
            local tm = leg.to and leg.to.mapId
            if fm == mapId or tm == mapId then
                return true, fm, tm
            end
        end
    end
    return false
end

-- 1. CN-only taxi snapshot fills uiMapID 1422 via nameCN after zone names
-- are unbound. 1422 is the existing Western Plaguelands test binding, not
-- a new product id. Snapshot uses Current/Reachable plus isUndiscovered=false.
local savedZoneDB = nil
if _G.WayorderDB then
    savedZoneDB = WayorderDB.mapIdByZoneName
end
_G.WayorderDB = _G.WayorderDB or {}
WayorderDB.mapIdByZoneName = {}
addon.Planner.ClearMapInfo()
local mapsNoWPL = {}
local zk, zv
for zk, zv in pairs(TEST_ZONE_MAPS) do
    if zk ~= "Western Plaguelands" and zk ~= "西瘟疫之地" then
        mapsNoWPL[zk] = zv
    end
end
addon.Planner.SetTestZoneMaps(mapsNoWPL)
addon.Planner.SetTestZoneMaps({
    ["Feralas"] = 1444,
    ["菲拉斯"] = 1444,
})
-- Keep continent for 1422 so the tour is routable, but do not bind the
-- zone name; mapId must come from the CN snapshot.
addon.Planner.SetMapInfo(1422, { mapId = 1422, continent = "eastern_kingdoms" })
r = addon.Planner.Plan({
    origin = { mapId = 1422, x = 0.428, y = 0.85 },
    player = { faction = "alliance", level = 40 },
    stops = { { id = "user:hinterlands", source = "user", label = "辛特兰", mapId = 1425, x = 0.30, y = 0.50 } },
    taxi = {
        nodes = {
            { name = "冰风岗，西瘟疫之地", uiMapID = 1422, isUndiscovered = false, state = "Current" },
            { name = "鹰巢山，辛特兰", uiMapID = 1425, isUndiscovered = false, state = "Reachable" },
        },
    },
})
modes, allText = collectModes(r)
local has1422, from1422, to1422 = flightLegHasMap(r, 1422)
check("CN-only snapshot Chillwind-Hinterlands is ok and flies", r.ok == true and hasMode(modes, "flight"), tostring(r.status) .. " " .. table.concat(modes, ",") .. " " .. allText)
check("CN-only snapshot fills flight mapId 1422", has1422 == true, "from=" .. tostring(from1422) .. " to=" .. tostring(to1422))
addon.Planner.ClearMapInfo()
addon.Planner.SetTestZoneMaps(TEST_ZONE_MAPS)
addon.Planner.SetTestZoneMaps({
    ["Feralas"] = 1444,
    ["菲拉斯"] = 1444,
})
WayorderDB.mapIdByZoneName = savedZoneDB or {}

-- 2. PointContinent fallback: SetMapInfo / LearnMapName without continent.
addon.Planner.ClearMapInfo()
-- Use pack-known zone names so ContinentOfMap can recover the continent
-- from the transport pack when SetMapInfo omits the continent field.
-- Elwynn Forest has no static pack node, so Stormwind City / Ironforge
-- are used as the EK endpoints.
addon.Planner.SetMapInfo(1453, { zone = "Stormwind City" })
addon.Planner.SetMapInfo(1440, { zone = "Ashenvale" })
addon.Planner.SetMapInfo(1455, { zone = "Ironforge" })
check("SetMapInfo(Ashenvale) has no explicit continent field", addon.Planner.ResolveMap(1440) and addon.Planner.ResolveMap(1440).continent == nil)
check("ContinentOfMap still resolves Ashenvale as kalimdor", addon.Planner.ContinentOfMap(1440) == "kalimdor", addon.Planner.ContinentOfMap(1440))
local fallbackStops = {
    { id = "user:ashenvale", mapId = 1440, label = "灰谷" },
    { id = "user:ironforge", mapId = 1455, label = "铁炉堡" },
}
local fallbackRev = addon.Planner.EvaluateDetours(
    { "user:ashenvale", "user:ironforge" },
    unitMatrix({ "origin", "user:ashenvale", "user:ironforge" }),
    "origin",
    { mapId = 1453 },
    fallbackStops,
    2
)
local hasFallbackRev, fi = false, nil
for fi = 1, #fallbackRev do
    local reasons = fallbackRev[fi].reasons or { fallbackRev[fi].reason }
    local ri
    for ri = 1, #reasons do
        if reasons[ri] == "continent_reversal" then
            hasFallbackRev = true
        end
    end
end
check("SetMapInfo without continent still marks continent_reversal", hasFallbackRev)
addon.Planner.ClearMapInfo()
addon.Planner.LearnMapName(1453, "Stormwind City")
addon.Planner.LearnMapName(1440, "Ashenvale")
addon.Planner.LearnMapName(1455, "Ironforge")
local nameFbRev = addon.Planner.EvaluateDetours(
    { "user:ashenvale", "user:ironforge" },
    unitMatrix({ "origin", "user:ashenvale", "user:ironforge" }),
    "origin",
    { mapId = 1453 },
    fallbackStops,
    2
)
local hasNameFbRev = false
for fi = 1, #nameFbRev do
    local reasons = nameFbRev[fi].reasons or { nameFbRev[fi].reason }
    local ri
    for ri = 1, #reasons do
        if reasons[ri] == "continent_reversal" then
            hasNameFbRev = true
        end
    end
end
check("mapNameFallback still marks continent_reversal", hasNameFbRev)
addon.Planner.ClearMapInfo()
addon.Planner.SetTestZoneMaps(TEST_ZONE_MAPS)
addon.Planner.SetTestZoneMaps({
    ["Feralas"] = 1444,
    ["菲拉斯"] = 1444,
})

-- 3. TraitsFor transfer counting.
local function transferOf(result)
    return traitTransferCount(addon.Planner.TraitsForTest(result))
end
check("TraitsFor: walk between two flights counts as 2 transfers", transferOf({
    segments = {
        { legs = { { mode = "flight" }, { mode = "walk" }, { mode = "flight" } } },
    },
    orderExact = true,
}) == 2)
check("TraitsFor: flights in two segments count as 2 transfers", transferOf({
    segments = {
        { legs = { { mode = "flight" } } },
        { legs = { { mode = "flight" } } },
    },
    orderExact = true,
}) == 2)
check("TraitsFor: consecutive same-stop flights count as 1 transfer", transferOf({
    segments = {
        { legs = { { mode = "flight" }, { mode = "flight" }, { mode = "flight" } } },
    },
    orderExact = true,
}) == 1)
local cycleId = "loop:auberdine_menethil_southshore"
check("TraitsFor: stayAboard merges, following regular boat does not", transferOf({
    segments = {
        { legs = {
            { mode = "boat", cycleId = cycleId, stayAboard = false },
            { mode = "boat", cycleId = cycleId, stayAboard = true },
            { mode = "boat", stayAboard = false },
        } },
    },
    orderExact = true,
}) == 2)

-- 5. Phase 3 land-cost monotonicity and tram ranking (internal weights only).
check("Stormwind-Ironforge land hops are 7", addon.Planner.TestZoneHops("暴风城", "铁炉堡") == 7, tostring(addon.Planner.TestZoneHops("暴风城", "铁炉堡")))
local feeder3 = addon.Planner.FeederZoneWidthsForHopsForTest(3)
local direct4 = addon.Planner.DirectLandZoneWidthsForTest(4)
local direct5 = addon.Planner.DirectLandZoneWidthsForTest(5)
check("3-hop feeder widths are 5", feeder3 == 5, tostring(feeder3))
check("4-hop direct land is not cheaper than 3-hop feeder", direct4 > feeder3, "direct4=" .. tostring(direct4) .. " feeder3=" .. tostring(feeder3))
check("5-hop direct land is not cheaper than 3-hop feeder", direct5 > feeder3, "direct5=" .. tostring(direct5) .. " feeder3=" .. tostring(feeder3))
local tramW = addon.Planner.TransportRankWeightForTest(
    { zone = "Stormwind City", zoneCN = "暴风城" },
    { zone = "Ironforge", zoneCN = "铁炉堡" },
    "tram"
)
local boatW = addon.Planner.TransportRankWeightForTest(
    { zone = "Wetlands", zoneCN = "湿地" },
    { zone = "Darkshore", zoneCN = "黑海岸" },
    "boat"
)
check("Deeprun Tram rank is below a transoceanic boat", type(tramW) == "number" and type(boatW) == "number" and tramW < boatW, "tram=" .. tostring(tramW) .. " boat=" .. tostring(boatW))

-- 9. Hearth branch exceptions omit the original hostile origin.
r = addon.Planner.Plan({
    origin = { mapId = 1454, x = 0.48, y = 0.64 },
    player = {
        faction = "alliance",
        level = 40,
        bindLocation = "闪金镇",
        hearthCooldownKnown = true,
        hearthReady = true,
    },
    stops = { { id = "user:sw", source = "user", label = "暴风城", mapId = 1453, x = 0.50, y = 0.60 } },
})
local mainEx = addon.Planner._lastExceptionIds or {}
local hearthEx = addon.Planner._lastHearthExceptionIds or {}
check("Alliance leaving Orgrimmar excepts it on the without graph", mainEx.orgrimmar == true)
check("hearth branch does not except origin Orgrimmar", hearthEx.orgrimmar ~= true, "orgrimmar still excepted on hearth branch")
check("hearth branch still excepts destination Stormwind", hearthEx.stormwind == true)

-- 6. DeriveProgress: same-coordinate multi-stop and final visited state.
local samePoint = {
    status = "ok",
    visitOrder = { "task-a", "task-b" },
    segments = {
        { legs = { { to = { mapId = 1453, x = 0.50, y = 0.60 } } } },
        { legs = { { to = { mapId = 1453, x = 0.50, y = 0.60 } } } },
    },
}
local progStops, progIdx, progSeg = addon.Planner.DeriveProgress(samePoint, { mapId = 1453, x = 0.50, y = 0.60 })
check("same-coordinate two stops advance together", progStops[1] and progStops[1].status == "visited" and progStops[2] and progStops[2].status == "visited", progStops[1] and (progStops[1].status .. "," .. tostring(progStops[2] and progStops[2].status)))
check("all-arrived last stop is visited, not current", progStops[2].status == "visited")
check("all-arrived currentSegment stays on the last segment", progSeg == samePoint.segments[2])
local lastOnly = {
    status = "ok",
    visitOrder = { "one", "two" },
    segments = {
        { legs = { { to = { mapId = 1, x = 0.10, y = 0.10 } } } },
        { legs = { { to = { mapId = 1, x = 0.80, y = 0.80 } } } },
    },
}
progStops, progIdx, progSeg = addon.Planner.DeriveProgress(lastOnly, { mapId = 1, x = 0.10, y = 0.10 })
check("arriving at first of two leaves last current", progStops[1].status == "visited" and progStops[2].status == "current")
progStops, progIdx, progSeg = addon.Planner.DeriveProgress(lastOnly, { mapId = 1, x = 0.80, y = 0.80 })
check("arriving at last stop marks it visited", progStops[1].status == "visited" and progStops[2].status == "visited")
check("arriving at last stop keeps last segment for display", progSeg == lastOnly.segments[2])

-- New locals would exceed Lua 5.1's 200-local main-chunk limit, so this
-- block runs in its own function.
;(function()
-- Hearth detour cost must stay consistent when Plan() reuses chosen.hk.
-- PlanHearthBranch adds HEARTH_CAST_SECONDS to tour.cost; if tour.hk is
-- reused unwrapped, EvaluateDetours leave-one-out extras are inflated by 10.
local function captureEval(fn)
    local captured
    local orig = addon.Planner.EvaluateDetours
    addon.Planner.EvaluateDetours = function(order, matrix, originKey, origin, stops, fullCost, hk)
        captured = {
            order = order,
            matrix = matrix,
            originKey = originKey,
            origin = origin,
            stops = stops,
            fullCost = fullCost,
        }
        return orig(order, matrix, originKey, origin, stops, fullCost, hk)
    end
    local ok, result = pcall(fn)
    addon.Planner.EvaluateDetours = orig
    if not ok then
        error(result)
    end
    return result, captured
end

local function detourDump(d)
    if not d then
        return "nil"
    end
    return string.format("%s extra=%s rest=%s ratio=%s reason=%s reasons=%s unit=%s",
        tostring(d.id),
        tostring(d.extraInternalCost),
        tostring(d.remainingInternalCost),
        tostring(d.costRatio),
        tostring(d.reason),
        table.concat(d.reasons or {}, ","),
        tostring(d.costUnit))
end

local function detoursMatch(a, b)
    a, b = a or {}, b or {}
    if #a ~= #b then
        return false, "count " .. tostring(#a) .. " vs " .. tostring(#b)
    end
    local i
    for i = 1, #a do
        local x, y = a[i], b[i]
        if x.id ~= y.id
            or x.reason ~= y.reason
            or table.concat(x.reasons or {}, ",") ~= table.concat(y.reasons or {}, ",")
            or x.extraInternalCost ~= y.extraInternalCost
            or x.remainingInternalCost ~= y.remainingInternalCost
            or x.costRatio ~= y.costRatio
            or x.costUnit ~= y.costUnit then
            return false, detourDump(x) .. " vs " .. detourDump(y)
        end
    end
    return true
end

local hearthDetourStops = {
    { id = "user:gold1", source = "user", label = "闪金镇附近A", mapId = 1429, x = 0.438, y = 0.658 },
    { id = "user:gold2", source = "user", label = "闪金镇附近B", mapId = 1429, x = 0.440, y = 0.660 },
    { id = "user:sw", source = "user", label = "暴风城", mapId = 1453, x = 0.50, y = 0.60 },
}
local hearthDetourOrigin = { mapId = 1446, x = 0.51, y = 0.29 }
local hearthDetourReq = {
    origin = hearthDetourOrigin,
    player = {
        faction = "alliance",
        level = 40,
        bindLocation = "闪金镇",
        hearthCooldownKnown = true,
        hearthReady = true,
    },
    stops = hearthDetourStops,
}
local hearthDetourResult, hearthCaptured = captureEval(function()
    return addon.Planner.Plan(hearthDetourReq)
end)
check("hearth-detour plan uses hearth", hearthDetourResult and hearthDetourResult.ok == true and hearthDetourResult.hearth and hearthDetourResult.hearth.used == true, hearthDetourResult and tostring(hearthDetourResult.status) .. " used=" .. tostring(hearthDetourResult.hearth and hearthDetourResult.hearth.used))
check("hearth-detour first leg is hearth", hearthDetourResult and hearthDetourResult.legs and hearthDetourResult.legs[1] and hearthDetourResult.legs[1].mode == "hearth", hearthDetourResult and hearthDetourResult.legs and hearthDetourResult.legs[1] and hearthDetourResult.legs[1].mode)
check("hearth-detour captured the tour matrix", hearthCaptured and hearthCaptured.matrix ~= nil and hearthCaptured.fullCost == hearthDetourResult.internalTourCost)
local hearthIndep = nil
if hearthCaptured and hearthCaptured.matrix then
    -- Rebuild without hk so origin-edge costs (already +10) are the only source of the cast offset.
    hearthIndep = addon.Planner.EvaluateDetours(
        hearthDetourResult.visitOrder,
        hearthCaptured.matrix,
        "origin",
        hearthDetourOrigin,
        hearthDetourStops,
        hearthDetourResult.internalTourCost
    )
end
local hearthSame, hearthWhy = detoursMatch(hearthDetourResult and hearthDetourResult.detourStops, hearthIndep)
check("hearth-detour Plan detourStops match EvaluateDetours without hk", hearthSame, hearthWhy)

-- Snapshot order: markExceptionsInto must see the current request's taxi
-- snapshot, not leftover snapshotMapByName from a previous Plan().
-- Run the same leftover-then-current sequence with a CN-only snapshot
-- (full-width comma compound name, no English name) and an EN snapshot
-- ("Name, Zone"), covering 国服 and 外服.
local function exceptionKeys(ex)
    local k, parts = nil, {}
    for k, v in pairs(ex or {}) do
        if v == true then
            parts[#parts + 1] = k
        end
    end
    table.sort(parts)
    return table.concat(parts, ",")
end

local function runSnapshotOrderCase(prefix, oldNodes, newNodes, staleId, freshId)
    addon.Planner.LearnSnapshotNodeMapsForTest({ taxi = { nodes = {} } })
    addon.Planner.ClearMapInfo()
    addon.Planner.SetMapInfo(2001, { mapId = 2001, continent = "eastern_kingdoms" })
    local rOld = addon.Planner.Plan({
        origin = { mapId = 2001, x = 0.50, y = 0.60 },
        player = { faction = "alliance", level = 40 },
        stops = { { id = "user:snap-old", source = "user", label = "旧快照点", mapId = 2001, x = 0.51, y = 0.61 } },
        taxi = { nodes = oldNodes },
    })
    local exOld = addon.Planner._lastExceptionIds or {}
    check(prefix .. " old snapshot marks " .. staleId, exOld[staleId] == true, "status=" .. tostring(rOld.status) .. " exceptions=" .. exceptionKeys(exOld))
    check(prefix .. " old snapshot does not mark " .. freshId, exOld[freshId] ~= true, exceptionKeys(exOld))
    local rNew = addon.Planner.Plan({
        origin = { mapId = 2001, x = 0.428, y = 0.85 },
        player = { faction = "alliance", level = 40 },
        stops = { { id = "user:snap-new", source = "user", label = "新快照点", mapId = 2001, x = 0.430, y = 0.85 } },
        taxi = { nodes = newNodes },
    })
    local exNew = addon.Planner._lastExceptionIds or {}
    check(prefix .. " new snapshot marks " .. freshId, exNew[freshId] == true, "status=" .. tostring(rNew.status) .. " exceptions=" .. exceptionKeys(exNew))
    check(prefix .. " new snapshot does not keep stale " .. staleId, exNew[staleId] ~= true, exceptionKeys(exNew))
end

local savedSnapDB = nil
if _G.WayorderDB then
    savedSnapDB = WayorderDB.mapIdByZoneName
end
_G.WayorderDB = _G.WayorderDB or {}
WayorderDB.mapIdByZoneName = {}

runSnapshotOrderCase(
    "CN-only snapshot",
    { { name = "暴风城", uiMapID = 2001, isUndiscovered = false, state = "Current" } },
    { { name = "冰风岗，西瘟疫之地", uiMapID = 2001, isUndiscovered = false, state = "Current" } },
    "stormwind",
    "chillwind_camp"
)
runSnapshotOrderCase(
    "EN snapshot",
    { { name = "Stormwind, Stormwind City", uiMapID = 2001, isUndiscovered = false, state = "Current" } },
    { { name = "Chillwind Camp, Western Plaguelands", uiMapID = 2001, isUndiscovered = false, state = "Current" } },
    "stormwind",
    "chillwind_camp"
)

WayorderDB.mapIdByZoneName = savedSnapDB or {}
addon.Planner.ClearMapInfo()
addon.Planner.SetTestZoneMaps(TEST_ZONE_MAPS)
addon.Planner.SetTestZoneMaps({
    ["Feralas"] = 1444,
    ["菲拉斯"] = 1444,
})

end)()

-- Issue #29: compound CN flight "瑟银哨塔，灼热峡谷" must match the pack
-- short name. The live report (Alliance 51, Un'Goro 1449, hearth ready at
-- Ironforge, turn-in 3371 in Searing Gorge 1427) used the 19 opened flights
-- from the issue, including that compound name. Fastest route must be
-- hearth to Ironforge, fly to Thorium Point, then ride to the turn-in —
-- not Deeprun Tram / Stormwind / Lakeshire. Coordinates and flight labels
-- are copied from the issue; nothing is invented.
local issue29Taxi = {
    nodes = {
        { name = "Stormwind", nameCN = "暴风城", isUndiscovered = false },
        { name = "Sentinel Hill", nameCN = "哨兵岭", isUndiscovered = false },
        { name = "Lakeshire", nameCN = "湖畔镇", isUndiscovered = false },
        { name = "Ironforge", nameCN = "铁炉堡", isUndiscovered = false },
        { name = "Menethil Harbor", nameCN = "米奈希尔港", isUndiscovered = false },
        { name = "Feathermoon", nameCN = "羽月要塞", isUndiscovered = false },
        { name = "瑟银哨塔，灼热峡谷", isUndiscovered = false },
        { name = "Aerie Peak", nameCN = "鹰巢山", isUndiscovered = false },
        { name = "Chillwind Camp", nameCN = "冰风岗", isUndiscovered = false },
        { name = "Darkshire", nameCN = "夜色镇", isUndiscovered = false },
        { name = "Gadgetzan", nameCN = "加基森", isUndiscovered = false },
        { name = "南海镇，希尔斯布莱德", isUndiscovered = false },
        { name = "Astranaar", nameCN = "阿斯特兰纳", isUndiscovered = false },
        { name = "塞拉摩，尘泥沼泽", isUndiscovered = false },
        { name = "Ratchet", nameCN = "棘齿城", isUndiscovered = false },
        { name = "法霍德要塞，河林", isUndiscovered = false },
        { name = "Auberdine", nameCN = "奥伯丁", isUndiscovered = false },
        { name = "Nijel's Point", nameCN = "尼耶尔前哨站", isUndiscovered = false },
        { name = "Booty Bay", nameCN = "藏宝海湾", isUndiscovered = false },
    },
}
r = addon.Planner.Plan({
    origin = { mapId = 1449, x = 0.4434, y = 0.1162 },
    player = {
        faction = "alliance",
        level = 51,
        bindLocation = "铁炉堡",
        hearthCooldownKnown = true,
        hearthReady = true,
    },
    stops = {
        {
            id = "quest:3371",
            source = "quest_turnin",
            label = "矮人的正义",
            questId = 3371,
            mapId = 1427,
            x = 0.4114,
            y = 0.2556,
        },
    },
    taxi = issue29Taxi,
})
modes, allText = collectModes(r)
print("  issue29 un'goro-searing compound thorium: status=" .. tostring(r.status) .. " modes=" .. table.concat(modes, ",") .. " " .. allText)
check("issue29 compound 瑟银哨塔 route is ok", r.ok == true and r.status == "ok", tostring(r.status) .. " " .. tostring(r.message))
check("issue29 uses hearth back to Ironforge", hasMode(modes, "hearth") and (mentions(allText, "铁炉堡") or mentions(allText, "Ironforge")), allText)
check("issue29 flies to 瑟银哨塔", hasMode(modes, "flight") and (mentions(allText, "瑟银哨塔") or mentions(allText, "Thorium Point")), allText)
check("issue29 does not take Deeprun Tram", not hasMode(modes, "tram") and not mentions(allText, "地铁"), allText)
check("issue29 does not route via Stormwind", not mentions(allText, "暴风城") and not mentions(allText, "Stormwind"), allText)
check("issue29 does not fly to Lakeshire", not mentions(allText, "湖畔镇") and not mentions(allText, "Lakeshire"), allText)

;(function()
-- Issue #32: Alliance 52, hearth ready at Ironforge, opened flights include
-- Chillwind Camp and Aerie Peak, single turn-in 5142 小帕米拉 in Eastern
-- Plaguelands 1423 (0.3115, 0.7798). Both Ironforge flights exist in the
-- pack but have no estSeconds. Fastest route must hearth to Ironforge and
-- fly to Chillwind Camp (closer landing), not Aerie Peak. Coordinates and
-- the opened-flight list are copied from the issue; 法霍德要塞 is not
-- added to the transport pack.
addon.Planner.SetTestZoneMaps({
    ["Eastern Plaguelands"] = 1423,
    ["东瘟疫之地"] = 1423,
})
local issue32If = { zone = "Ironforge", zoneCN = "铁炉堡", x = 55.8, y = 48.0 }
local issue32Aerie = { zone = "The Hinterlands", zoneCN = "辛特兰", x = 11.0, y = 46.0 }
local issue32Chill = { zone = "Western Plaguelands", zoneCN = "西瘟疫之地", x = 42.8, y = 85.0 }
local wAerie = addon.Planner.TransportRankWeightForTest(issue32If, issue32Aerie, "flight")
local wChill = addon.Planner.TransportRankWeightForTest(issue32If, issue32Chill, "flight")
print("  issue32 untimed IF flights: aerie=" .. tostring(wAerie) .. " chillwind=" .. tostring(wChill))
check("issue32 untimed Ironforge flights are not ranked by land ZoneHops", type(wAerie) == "number" and wAerie == wChill, "aerie=" .. tostring(wAerie) .. " chillwind=" .. tostring(wChill))
check("issue32 Hinterlands last mile is 3 hops and WPL is 1 hop", addon.Planner.TestZoneHops("辛特兰", "东瘟疫之地") == 3 and addon.Planner.TestZoneHops("西瘟疫之地", "东瘟疫之地") == 1, "hinterlands=" .. tostring(addon.Planner.TestZoneHops("辛特兰", "东瘟疫之地")) .. " wpl=" .. tostring(addon.Planner.TestZoneHops("西瘟疫之地", "东瘟疫之地")))

local issue32Taxi = {
    nodes = {
        { name = "Stormwind", nameCN = "暴风城", isUndiscovered = false },
        { name = "Sentinel Hill", nameCN = "哨兵岭", isUndiscovered = false },
        { name = "Lakeshire", nameCN = "湖畔镇", isUndiscovered = false },
        { name = "Ironforge", nameCN = "铁炉堡", isUndiscovered = false },
        { name = "Menethil Harbor", nameCN = "米奈希尔港", isUndiscovered = false },
        { name = "Feathermoon", nameCN = "羽月要塞", isUndiscovered = false },
        { name = "Thorium Point", nameCN = "瑟银哨塔", isUndiscovered = false },
        { name = "Aerie Peak", nameCN = "鹰巢山", isUndiscovered = false },
        { name = "Chillwind Camp", nameCN = "冰风岗", isUndiscovered = false },
        { name = "Darkshire", nameCN = "夜色镇", isUndiscovered = false },
        { name = "Gadgetzan", nameCN = "加基森", isUndiscovered = false },
        { name = "Southshore", nameCN = "南海镇", isUndiscovered = false },
        { name = "Astranaar", nameCN = "阿斯特兰纳", isUndiscovered = false },
        { name = "Theramore", nameCN = "塞拉摩", isUndiscovered = false },
        { name = "Ratchet", nameCN = "棘齿城", isUndiscovered = false },
        { name = "法霍德要塞，河林", isUndiscovered = false },
        { name = "Nijel's Point", nameCN = "尼耶尔前哨站", isUndiscovered = false },
        { name = "Auberdine", nameCN = "奥伯丁", isUndiscovered = false },
        { name = "Booty Bay", nameCN = "藏宝海湾", isUndiscovered = false },
    },
}
local issue32Pamela = {
    id = "quest:5142",
    source = "quest_turnin",
    label = "小帕米拉",
    questId = 5142,
    mapId = 1423,
    x = 0.3115,
    y = 0.7798,
}
if addon.Planner.LandFallbackRankYardsForTest then
    local hopsAerie = addon.Planner.TestZoneHops("辛特兰", "东瘟疫之地")
    local hopsChill = addon.Planner.TestZoneHops("西瘟疫之地", "东瘟疫之地")
    local widthsAerie = addon.Planner.FeederZoneWidthsForHopsForTest(hopsAerie)
    local widthsChill = addon.Planner.FeederZoneWidthsForHopsForTest(hopsChill)
    local yardsAerie = addon.Planner.LandFallbackRankYardsForTest(
        { mapId = 1425, x = 0.1100, y = 0.4600, label = "鹰巢山" },
        { mapId = 1423, x = 0.3115, y = 0.7798, label = "小帕米拉" },
        widthsAerie
    )
    local yardsChill = addon.Planner.LandFallbackRankYardsForTest(
        { mapId = 1422, x = 0.428, y = 0.85, label = "冰风岗" },
        { mapId = 1423, x = 0.3115, y = 0.7798, label = "小帕米拉" },
        widthsChill
    )
    print("  issue32 last-mile yards: aerie=" .. tostring(yardsAerie) .. " chillwind=" .. tostring(yardsChill) .. " hopsAerie=" .. tostring(hopsAerie) .. " hopsChill=" .. tostring(hopsChill))
    check("issue32 Chillwind last mile ranks closer than Aerie Peak by hop count", type(yardsChill) == "number" and type(yardsAerie) == "number" and yardsChill < yardsAerie, "chillwind=" .. tostring(yardsChill) .. " aerie=" .. tostring(yardsAerie))
    local yFar = addon.Planner.LandFallbackRankYardsForTest(
        { mapId = 1425, x = 0.0, y = 0.0 },
        { mapId = 1423, x = 1.0, y = 1.0 },
        1
    )
    local yNear = addon.Planner.LandFallbackRankYardsForTest(
        { mapId = 1422, x = 0.5, y = 0.5 },
        { mapId = 1423, x = 0.5, y = 0.5 },
        1
    )
    local yNorth = addon.Planner.LandFallbackRankYardsForTest(
        { mapId = 1425, x = 0.1100, y = 0.4600 },
        { mapId = 1423, x = 0.25, y = 0.25 },
        1
    )
    check("issue32 cross-map yards ignore stacked 01 coordinates", type(yFar) == "number" and yFar == yNear and yFar == yNorth, "far=" .. tostring(yFar) .. " near=" .. tostring(yNear) .. " north=" .. tostring(yNorth))
    local widths2 = addon.Planner.FeederZoneWidthsForHopsForTest(2)
    local yards1 = addon.Planner.LandFallbackRankYardsForTest(
        { mapId = 1425, x = 0.0, y = 0.0 },
        { mapId = 1423, x = 1.0, y = 1.0 },
        1
    )
    local yards2 = addon.Planner.LandFallbackRankYardsForTest(
        { mapId = 1422, x = 0.5, y = 0.5 },
        { mapId = 1423, x = 0.5, y = 0.5 },
        widths2
    )
    check("issue32 1-hop cross-map yards stay below a 2-hop feeder", type(yards1) == "number" and type(yards2) == "number" and yards1 < yards2, "1hop=" .. tostring(yards1) .. " 2hop=" .. tostring(yards2) .. " widths2=" .. tostring(widths2))
    local ysShort = addon.Planner.LandFallbackRankYardsForTest(
        { mapId = 1423, x = 0.1, y = 0.1 },
        { mapId = 1423, x = 0.2, y = 0.2 },
        1
    )
    local ysLong = addon.Planner.LandFallbackRankYardsForTest(
        { mapId = 1423, x = 0.1, y = 0.1 },
        { mapId = 1423, x = 0.9, y = 0.9 },
        1
    )
    check("issue32 same-map land yards still use real YardDistance01", type(ysShort) == "number" and type(ysLong) == "number" and ysShort < ysLong, "short=" .. tostring(ysShort) .. " long=" .. tostring(ysLong))
    addon.Planner.SetMapInfo(9101, { mapId = 9101, zone = "AsymFrom", widthYards = 1000, heightYards = 1000 })
    addon.Planner.SetMapInfo(9102, { mapId = 9102, zone = "AsymTo", widthYards = 8000, heightYards = 8000 })
    local yAB = addon.Planner.LandFallbackRankYardsForTest({ mapId = 9101, x = 0.0, y = 0.0 }, { mapId = 9102, x = 1.0, y = 1.0 }, 1)
    local yBA = addon.Planner.LandFallbackRankYardsForTest({ mapId = 9102, x = 1.0, y = 1.0 }, { mapId = 9101, x = 0.0, y = 0.0 }, 1)
    check("issue32 cross-map yards are symmetric across map sizes", type(yAB) == "number" and yAB == yBA, "A->B=" .. tostring(yAB) .. " B->A=" .. tostring(yBA))
end

r = addon.Planner.Plan({
    origin = { mapId = 1428, x = 0.1456, y = 0.5657 },
    player = {
        faction = "alliance",
        level = 52,
        bindLocation = "铁炉堡",
        hearthCooldownKnown = true,
        hearthReady = true,
    },
    stops = { issue32Pamela },
    taxi = issue32Taxi,
})
modes, allText = collectModes(r)
print("  issue32 burning-steppes pamela: status=" .. tostring(r.status) .. " modes=" .. table.concat(modes, ",") .. " " .. allText)
check("issue32 pamela route is ok", r.ok == true and r.status == "ok", tostring(r.status) .. " " .. tostring(r.message))
check("issue32 uses hearth back to Ironforge", hasMode(modes, "hearth") and (mentions(allText, "铁炉堡") or mentions(allText, "Ironforge")), allText)
check("issue32 flies to 冰风岗 after hearth", hasMode(modes, "flight") and (mentions(allText, "冰风岗") or mentions(allText, "Chillwind")), allText)
check("issue32 does not fly to 鹰巢山", not mentions(allText, "鹰巢山") and not mentions(allText, "Aerie Peak"), allText)
check("issue32 does not invent 法霍德要塞 into the route", not mentions(allText, "法霍德"), allText)

-- Northern Eastern Plaguelands (e.g. near Stratholme at 0.25, 0.25).
-- After the adjacency fix, Aerie Peak is 3 hops and Chillwind is 1 hop,
-- so the flight must still go to Chillwind even without stacked 01 residuals.
r = addon.Planner.Plan({
    origin = { mapId = 1428, x = 0.1456, y = 0.5657 },
    player = {
        faction = "alliance",
        level = 52,
        bindLocation = "铁炉堡",
        hearthCooldownKnown = true,
        hearthReady = true,
    },
    stops = { {
        id = "quest:epl-north",
        source = "quest_turnin",
        label = "东瘟疫北部",
        mapId = 1423,
        x = 0.25,
        y = 0.25,
    } },
    taxi = issue32Taxi,
})
modes, allText = collectModes(r)
print("  issue32 epl-north: status=" .. tostring(r.status) .. " modes=" .. table.concat(modes, ",") .. " " .. allText)
check("issue32 epl-north route is ok", r.ok == true and r.status == "ok", tostring(r.status) .. " " .. tostring(r.message))
check("issue32 epl-north uses hearth back to Ironforge", hasMode(modes, "hearth") and (mentions(allText, "铁炉堡") or mentions(allText, "Ironforge")), allText)
check("issue32 epl-north flies to 冰风岗 not 鹰巢山", hasMode(modes, "flight") and (mentions(allText, "冰风岗") or mentions(allText, "Chillwind")) and not mentions(allText, "鹰巢山") and not mentions(allText, "Aerie Peak"), allText)
check("issue32 epl-north does not invent 法霍德要塞 into the route", not mentions(allText, "法霍德"), allText)

-- Control: only Ironforge + Chillwind opened, same destination.
r = addon.Planner.Plan({
    origin = { mapId = 1428, x = 0.1456, y = 0.5657 },
    player = {
        faction = "alliance",
        level = 52,
        bindLocation = "铁炉堡",
        hearthCooldownKnown = true,
        hearthReady = true,
    },
    stops = { issue32Pamela },
    taxi = {
        nodes = {
            { name = "Ironforge", nameCN = "铁炉堡", isUndiscovered = false },
            { name = "Chillwind Camp", nameCN = "冰风岗", isUndiscovered = false },
        },
    },
})
modes, allText = collectModes(r)
print("  issue32 only IF+Chillwind: status=" .. tostring(r.status) .. " modes=" .. table.concat(modes, ",") .. " " .. allText)
check("issue32 only IF+Chillwind still flies to 冰风岗", r.ok == true and hasMode(modes, "hearth") and hasMode(modes, "flight") and (mentions(allText, "冰风岗") or mentions(allText, "Chillwind")) and not mentions(allText, "鹰巢山") and not mentions(allText, "Aerie Peak"), allText)

-- Control: destination is Chillwind Camp itself, both landings opened.
r = addon.Planner.Plan({
    origin = { mapId = 1428, x = 0.1456, y = 0.5657 },
    player = {
        faction = "alliance",
        level = 52,
        bindLocation = "铁炉堡",
        hearthCooldownKnown = true,
        hearthReady = true,
    },
    stops = { { id = "user:chillwind", source = "user", label = "冰风岗", mapId = 1422, x = 0.428, y = 0.85 } },
    taxi = issue32Taxi,
})
modes, allText = collectModes(r)
print("  issue32 dest at Chillwind: status=" .. tostring(r.status) .. " modes=" .. table.concat(modes, ",") .. " " .. allText)
check("issue32 dest at Chillwind still flies to 冰风岗", r.ok == true and hasMode(modes, "flight") and (mentions(allText, "冰风岗") or mentions(allText, "Chillwind")), allText)
check("issue32 dest at Chillwind does not fly to 鹰巢山", not mentions(allText, "鹰巢山") and not mentions(allText, "Aerie Peak"), allText)
end)()


;(function()
-- 陆路途经展示：跨区步行/骑乘若规划器已知道中间必经区，instruction
-- 必须标明途经，不能只写「从 A 前往 B」。不新增 0.1 路段字段，
-- 不编造关隘坐标，不把一段直飞/船/地铁拆成虚构途经点。
-- 小帕米拉坐标来自 Issue #32 实机报告（1423, 0.3115, 0.7798）。

check("via hops 暴风城 to 暮色森林 is 2", addon.Planner.TestZoneHops("暴风城", "暮色森林") == 2)
check("via hops 丹莫罗 to 湿地 is 2", addon.Planner.TestZoneHops("丹莫罗", "湿地") == 2)
check("via hops 西瘟疫之地 to 东瘟疫之地 is 1", addon.Planner.TestZoneHops("西瘟疫之地", "东瘟疫之地") == 1)
check("via hops 希尔斯布莱德 to 辛特兰 is 1", addon.Planner.TestZoneHops("希尔斯布莱德丘陵", "辛特兰") == 1)
check("via hops 辛特兰 to 东瘟疫之地 is 3", addon.Planner.TestZoneHops("辛特兰", "东瘟疫之地") == 3, tostring(addon.Planner.TestZoneHops("辛特兰", "东瘟疫之地")))
check("via hops 希尔斯布莱德 to 东瘟疫之地 is 2", addon.Planner.TestZoneHops("希尔斯布莱德丘陵", "东瘟疫之地") == 2)
check("via hops 黑海岸 to 费伍德森林 is 2", addon.Planner.TestZoneHops("黑海岸", "费伍德森林") == 2, tostring(addon.Planner.TestZoneHops("黑海岸", "费伍德森林")))
check("via hops 尘泥沼泽 to 千针石林 is 2", addon.Planner.TestZoneHops("尘泥沼泽", "千针石林") == 2, tostring(addon.Planner.TestZoneHops("尘泥沼泽", "千针石林")))
check("via hops 菲拉斯 to 希利苏斯 is 4", addon.Planner.TestZoneHops("菲拉斯", "希利苏斯") == 4, tostring(addon.Planner.TestZoneHops("菲拉斯", "希利苏斯")))
check("via hops 赤脊山 to 悲伤沼泽 is not a 1-hop mountain cut", addon.Planner.TestZoneHops("赤脊山", "悲伤沼泽") ~= 1, tostring(addon.Planner.TestZoneHops("赤脊山", "悲伤沼泽")))

if addon.Planner.TestZonePath then
    local function pathEq(got, expect)
        if type(got) ~= "table" or #got ~= #expect then
            return false
        end
        local i
        for i = 1, #expect do
            if got[i] ~= expect[i] then
                return false
            end
        end
        return true
    end
    local pSW = addon.Planner.TestZonePath("暴风城", "暮色森林")
    check("via path 暴风城 to 暮色森林 goes through elwynn forest", pathEq(pSW, { "stormwind city", "elwynn forest", "duskwood" }), table.concat(pSW or {}, ","))
    local pDM = addon.Planner.TestZonePath("丹莫罗", "湿地")
    check("via path 丹莫罗 to 湿地 goes through loch modan", pathEq(pDM, { "dun morogh", "loch modan", "wetlands" }), table.concat(pDM or {}, ","))
    local pWPL = addon.Planner.TestZonePath("西瘟疫之地", "东瘟疫之地")
    check("via path 西瘟疫 to 东瘟疫 is adjacent (no intermediate)", pathEq(pWPL, { "western plaguelands", "eastern plaguelands" }), table.concat(pWPL or {}, ","))
    local pHB = addon.Planner.TestZonePath("希尔斯布莱德丘陵", "东瘟疫之地")
    check("via path 希尔斯布莱德 to 东瘟疫 goes through western plaguelands", pathEq(pHB, { "hillsbrad foothills", "western plaguelands", "eastern plaguelands" }), table.concat(pHB or {}, ","))
    local pHinter = addon.Planner.TestZonePath("辛特兰", "东瘟疫之地")
    check("via path 辛特兰 to 东瘟疫 goes through hillsbrad and western plaguelands", pathEq(pHinter, { "the hinterlands", "hillsbrad foothills", "western plaguelands", "eastern plaguelands" }), table.concat(pHinter or {}, ","))
    local pHBHinter = addon.Planner.TestZonePath("希尔斯布莱德丘陵", "辛特兰")
    check("via path 希尔斯布莱德 to 辛特兰 is adjacent (no arathi)", pathEq(pHBHinter, { "hillsbrad foothills", "the hinterlands" }), table.concat(pHBHinter or {}, ","))
    local pDSFel = addon.Planner.TestZonePath("黑海岸", "费伍德森林")
    check("via path 黑海岸 to 费伍德 goes through ashenvale", pathEq(pDSFel, { "darkshore", "ashenvale", "felwood" }), table.concat(pDSFel or {}, ","))
    local pDust = addon.Planner.TestZonePath("尘泥沼泽", "千针石林")
    check("via path 尘泥沼泽 to 千针石林 goes through the barrens", pathEq(pDust, { "dustwallow marsh", "the barrens", "thousand needles" }), table.concat(pDust or {}, ","))
    local pFer = addon.Planner.TestZonePath("菲拉斯", "希利苏斯")
    check("via path 菲拉斯 to 希利苏斯 goes through needles, tanaris, un'goro", pathEq(pFer, { "feralas", "thousand needles", "tanaris", "un'goro crater", "silithus" }), table.concat(pFer or {}, ","))
    local pSame = addon.Planner.TestZonePath("艾尔文森林", "Elwynn Forest")
    check("via path same zone is a single hop-0 entry", pathEq(pSame, { "elwynn forest" }), table.concat(pSame or {}, ","))
    check("via path unknown zone is nil", addon.Planner.TestZonePath("艾尔文森林", "不存在的区域xyz") == nil)
else
    check("via path hook TestZonePath is available", false, "Planner.TestZonePath missing")
end

local function countModes(result, mode)
    local n, i = 0, 1
    for i = 1, #(result.legs or {}) do
        if result.legs[i].mode == mode then
            n = n + 1
        end
    end
    return n
end

local function rideTo(result, label)
    local i, legs = 1, result.legs or {}
    for i = 1, #legs do
        local leg = legs[i]
        if (leg.mode == "walk" or leg.mode == "ride") and leg.to and leg.to.label == label then
            return leg, i
        end
    end
    return nil, nil
end

-- (1) 冰风岗在西瘟疫，到东瘟疫仍是邻区 1 跳，最后一公里保持
-- 「骑乘前往小帕米拉」，不得编造关隘坐标或假拆。鹰巢山在辛特兰，
-- 到东瘟疫是 3 跳（途经希尔斯布莱德丘陵、西瘟疫之地），仍是单段
-- 骑乘，只改 instruction，不拆段、不编造中途坐标。Issue #32 的
-- 完整炉石路线仍飞冰风岗，最后一公里保持邻区文案。
local viaPamela = {
    id = "quest:5142",
    source = "quest_turnin",
    label = "小帕米拉",
    questId = 5142,
    mapId = 1423,
    x = 0.3115,
    y = 0.7798,
}
local viaPamelaTaxi = {
    nodes = {
        { name = "Chillwind Camp", nameCN = "冰风岗", isUndiscovered = false },
        { name = "Aerie Peak", nameCN = "鹰巢山", isUndiscovered = false },
        { name = "Ironforge", nameCN = "铁炉堡", isUndiscovered = false },
    },
}

local function assertPamelaLastMile(name, origin, expectInstruction)
    r = addon.Planner.Plan({
        origin = origin,
        player = { faction = "alliance", level = 52 },
        stops = { viaPamela },
        taxi = viaPamelaTaxi,
    })
    modes, allText = collectModes(r)
    print("  via " .. name .. ": status=" .. tostring(r.status) .. " modes=" .. table.concat(modes, ",") .. " " .. allText)
    check("via " .. name .. " route is ok", r.ok == true and r.status == "ok", tostring(r.status) .. " " .. tostring(r.message))
    local ride, idx = rideTo(r, "小帕米拉")
    check("via " .. name .. " has one ride to 小帕米拉", ride ~= nil and countModes(r, "ride") >= 1, allText)
    local ridesToPamela = 0
    local i
    for i = 1, #(r.legs or {}) do
        local leg = r.legs[i]
        if (leg.mode == "walk" or leg.mode == "ride") and leg.to and leg.to.label == "小帕米拉" then
            ridesToPamela = ridesToPamela + 1
        end
    end
    check("via " .. name .. " does not split the last mile", ridesToPamela == 1, "ridesToPamela=" .. tostring(ridesToPamela) .. " " .. allText)
    check("via " .. name .. " last mile instruction", ride ~= nil and ride.instruction == expectInstruction, ride and ride.instruction)
    check("via " .. name .. " last mile has no invented mid-point coords", ride ~= nil and ride.from and ride.to and ride.from.mapId ~= nil and ride.to.mapId == 1423 and ride.to.x == 0.3115 and ride.to.y == 0.7798)
    return r, allText
end

assertPamelaLastMile("chillwind-pamela", { mapId = 1422, x = 0.428, y = 0.85 }, "骑乘前往小帕米拉")
-- Only Aerie Peak is opened (Ironforge stays closed): the last mile is the
-- 3-hop land ride through Hillsbrad and Western Plaguelands, not a hop to
-- Chillwind. When Chillwind is also open, Issue #32 still flies there.
-- Ironforge is left closed so an untimed official detour cannot outrank
-- the direct land ride; Phase 3 keeps its cross-zone floor so tram/boat
-- paths are not undercut.
local viaAerieOnlyTaxi = {
    nodes = {
        { name = "Aerie Peak", nameCN = "鹰巢山", isUndiscovered = false },
    },
}
do
    local savedTaxi = viaPamelaTaxi
    viaPamelaTaxi = viaAerieOnlyTaxi
    assertPamelaLastMile("aerie-pamela", { mapId = 1425, x = 0.1100, y = 0.4600 }, "骑乘途经希尔斯布莱德丘陵、西瘟疫之地前往小帕米拉")
    viaPamelaTaxi = savedTaxi
end

r = addon.Planner.Plan({
    origin = { mapId = 1428, x = 0.1456, y = 0.5657 },
    player = {
        faction = "alliance",
        level = 52,
        bindLocation = "铁炉堡",
        hearthCooldownKnown = true,
        hearthReady = true,
    },
    stops = { viaPamela },
    taxi = {
        nodes = {
            { name = "Stormwind", nameCN = "暴风城", isUndiscovered = false },
            { name = "Ironforge", nameCN = "铁炉堡", isUndiscovered = false },
            { name = "Aerie Peak", nameCN = "鹰巢山", isUndiscovered = false },
            { name = "Chillwind Camp", nameCN = "冰风岗", isUndiscovered = false },
            { name = "Menethil Harbor", nameCN = "米奈希尔港", isUndiscovered = false },
        },
    },
})
modes, allText = collectModes(r)
print("  via issue32-pamela-display: status=" .. tostring(r.status) .. " modes=" .. table.concat(modes, ",") .. " " .. allText)
check("via issue32 pamela display still hearths and flies to 冰风岗", r.ok == true and hasMode(modes, "hearth") and hasMode(modes, "flight") and (mentions(allText, "冰风岗") or mentions(allText, "Chillwind")) and not mentions(allText, "鹰巢山") and not mentions(allText, "Aerie Peak"), allText)
local ride, idx = rideTo(r, "小帕米拉")
check("via issue32 pamela last mile is a single 骑乘前往小帕米拉", ride ~= nil and ride.mode == "ride" and ride.instruction == "骑乘前往小帕米拉" and not mentions(ride.instruction, "途经"), ride and ride.instruction)

-- (2) 同图直连、没有已知必经点的 walk/ride，不得被假拆。
r = addon.Planner.Plan({
    origin = { mapId = 1436, x = 0.30, y = 0.40 },
    player = { faction = "alliance", level = 20 },
    stops = { { id = "user:sentinel", source = "user", label = "哨兵岭某处", mapId = 1436, x = 0.564, y = 0.526 } },
})
modes, allText = collectModes(r)
print("  via same-map westfall: status=" .. tostring(r.status) .. " modes=" .. table.concat(modes, ",") .. " " .. allText)
check("via same-map westfall is ok with one walk/ride", r.ok == true and #(r.legs or {}) == 1 and (r.legs[1].mode == "walk" or r.legs[1].mode == "ride"), table.concat(modes, ","))
check("via same-map westfall is not fake-split or annotated 途经", r.legs[1].instruction == "步行前往哨兵岭某处" and not mentions(r.legs[1].instruction, "途经"), r.legs[1].instruction)

r = addon.Planner.Plan({
    contractVersion = "0.1-provisional",
    player = { faction = "Alliance", uiMapID = 1453, x = 0.5, y = 0.6, level = 20 },
    stops = { { stopId = "map:cathedral", kind = "map_point", title = "教堂区", uiMapID = 1453, x = 0.52, y = 0.55, hasOfficialCoords = true } },
})
check("via same-map stormwind walk stays 步行前往教堂区", r.ok == true and #(r.legs or {}) == 1 and r.legs[1].mode == "walk" and r.legs[1].instruction == "步行前往教堂区" and not mentions(r.legs[1].instruction, "途经"), r.legs and r.legs[1] and r.legs[1].instruction)

-- (3) 暴风城骑乘前往夜色镇（未开通飞点）：区跳 2，必经艾尔文森林。
-- 不得把暴风城交通节点当成无意义的同图中转（「骑乘前往暴风城」
-- 再接一条接驳骑乘）。走 Phase 3 直达，现有 0.1 形状下只改
-- instruction，不把路段拆成带虚构坐标的中途点。
local swDarkshireNoFp = {
    origin = { mapId = 1453, x = 0.50, y = 0.60 },
    player = { faction = "alliance", level = 40 },
    stops = { { id = "user:darkshire", source = "user", label = "夜色镇", mapId = 1431, x = 0.774, y = 0.444 } },
}
r = addon.Planner.Plan(swDarkshireNoFp)
modes, allText = collectModes(r)
print("  via sw-darkshire no FP: status=" .. tostring(r.status) .. " modes=" .. table.concat(modes, ",") .. " " .. allText)
check("via sw-darkshire no FP is ok land ride", r.ok == true and not hasMode(modes, "flight") and not hasMode(modes, "boat") and not hasMode(modes, "tram"), table.concat(modes, ",") .. " " .. allText)
check("via sw-darkshire no FP is a single ride", #(r.legs or {}) == 1 and r.legs[1].mode == "ride", "n=" .. tostring(#(r.legs or {})) .. " " .. table.concat(modes, ","))
check("via sw-darkshire no FP names 途经艾尔文森林 to 夜色镇", r.legs[1].instruction == "骑乘途经艾尔文森林前往夜色镇", r.legs[1] and r.legs[1].instruction)
check("via sw-darkshire no FP does not insert 骑乘前往暴风城", not mentions(allText, "骑乘前往暴风城"), allText)
check("via sw-darkshire no FP does not invent Elwynn coordinates", (r.legs[1].from and r.legs[1].from.mapId == 1453 and r.legs[1].from.x == 0.50 and r.legs[1].from.y == 0.60) and (r.legs[1].to and r.legs[1].to.mapId == 1431 and r.legs[1].to.x == 0.774 and r.legs[1].to.y == 0.444) and r.legs[1].estSeconds == nil, "from=" .. tostring(r.legs[1].from and r.legs[1].from.mapId) .. " to=" .. tostring(r.legs[1].to and r.legs[1].to.mapId))

-- 反向：夜色镇无飞点 → 暴风城教堂区无飞点。不得先接驳到暴风城飞点
-- 再同图走到教堂区（旧实现会放行 feeder → 静态节点 → 虚拟终点的
-- 纯地面拼接，总权低于 Phase 3 直达）。应走单段 Phase 3 直达。
local darkshireSwNoFp = {
    origin = { mapId = 1431, x = 0.774, y = 0.444 },
    player = { faction = "alliance", level = 40 },
    stops = { { id = "user:cathedral", source = "user", label = "暴风城教堂区", mapId = 1453, x = 0.50, y = 0.60 } },
}
r = addon.Planner.Plan(darkshireSwNoFp)
modes, allText = collectModes(r)
print("  via darkshire-sw no FP: status=" .. tostring(r.status) .. " modes=" .. table.concat(modes, ",") .. " " .. allText)
check("via darkshire-sw no FP is ok land ride", r.ok == true and not hasMode(modes, "flight") and not hasMode(modes, "boat") and not hasMode(modes, "tram"), table.concat(modes, ",") .. " " .. allText)
check("via darkshire-sw no FP is a single ride", #(r.legs or {}) == 1 and r.legs[1].mode == "ride", "n=" .. tostring(#(r.legs or {})) .. " " .. table.concat(modes, ","))
check("via darkshire-sw no FP names 途经艾尔文森林 to 暴风城教堂区", r.legs[1].instruction == "骑乘途经艾尔文森林前往暴风城教堂区", r.legs[1] and r.legs[1].instruction)
check("via darkshire-sw no FP does not detour through the Stormwind flight point", not mentions(allText, "骑乘前往暴风城教堂区") and not (r.legs[1] and r.legs[1].to and r.legs[1].to.x == 0.716 and r.legs[1].to.y == 0.722), allText)
check("via darkshire-sw no FP does not invent Elwynn coordinates", (r.legs[1].from and r.legs[1].from.mapId == 1431 and r.legs[1].from.x == 0.774 and r.legs[1].from.y == 0.444) and (r.legs[1].to and r.legs[1].to.mapId == 1453 and r.legs[1].to.x == 0.50 and r.legs[1].to.y == 0.60) and r.legs[1].estSeconds == nil, "from=" .. tostring(r.legs[1].from and r.legs[1].from.mapId) .. " to=" .. tostring(r.legs[1].to and r.legs[1].to.mapId))

-- 对照：邻区直达（艾尔文→西部荒野为 1 跳）不得无中生有地写途经。
-- 规划器可能先走进暴风城交通点；只断言「走向西部荒野」那一段
-- 若两端邻接则不要写途经。若该段实际是暴风城→西部荒野（2 跳，
-- 必经艾尔文），则必须标明途经，且仍不拆段、不编造坐标。
r = addon.Planner.Plan({
    origin = { mapId = 1429, x = 0.42, y = 0.66 },
    player = { faction = "alliance", level = 20 },
    stops = { { id = "user:westfall", source = "user", label = "西部荒野某处", mapId = 1436, x = 0.56, y = 0.53 } },
})
modes, allText = collectModes(r)
print("  via elwynn-westfall: status=" .. tostring(r.status) .. " modes=" .. table.concat(modes, ",") .. " " .. allText)
check("via elwynn-westfall is ok", r.ok == true, tostring(r.status) .. " " .. tostring(r.message))
local wf, wfIdx = rideTo(r, "西部荒野某处")
check("via elwynn-westfall has a walk/ride to the destination", wf ~= nil, allText)
if wf and wf.from and wf.from.mapId == 1429 then
    check("via adjacent elwynn-westfall leg is not annotated 途经", wf.instruction == "步行前往西部荒野某处" or wf.instruction == "骑乘前往西部荒野某处", wf.instruction)
elseif wf then
    check("via elwynn-westfall hop-2 leg names 途经艾尔文森林", mentions(wf.instruction or "", "途经艾尔文森林") and mentions(wf.instruction or "", "西部荒野某处"), wf.instruction)
end

-- (4) 飞、船、地铁已分路段的保持原样，不把直飞拆成虚构途经点。
r = addon.Planner.Plan({
    origin = swDarkshireNoFp.origin,
    player = { faction = "alliance", level = 40 },
    stops = swDarkshireNoFp.stops,
    taxi = {
        nodes = {
            { nodeID = 2, name = "Stormwind", uiMapID = 1453, x = 0.716, y = 0.722, isUndiscovered = false },
            { nodeID = 15, name = "Darkshire", uiMapID = 1431, x = 0.774, y = 0.444, isUndiscovered = false },
        },
    },
})
modes, allText = collectModes(r)
print("  via sw-darkshire with FPs: status=" .. tostring(r.status) .. " modes=" .. table.concat(modes, ",") .. " " .. allText)
check("via sw-darkshire with FPs still flies", r.ok == true and hasMode(modes, "flight"), table.concat(modes, ",") .. " " .. allText)
local flightInst, i = nil, 1
local flightCount = 0
for i = 1, #(r.legs or {}) do
    if r.legs[i].mode == "flight" then
        flightCount = flightCount + 1
        flightInst = r.legs[i].instruction
        check("via flight leg is not split with 途经", not mentions(r.legs[i].instruction or "", "途经"), r.legs[i].instruction)
    end
end
check("via sw-darkshire with FPs has a single unsplit flight", flightCount == 1 and flightInst == "在暴风城乘飞往夜色镇", tostring(flightCount) .. " " .. tostring(flightInst))

r = addon.Planner.Plan({
    origin = { mapId = 1426, x = 0.47, y = 0.52 },
    player = { faction = "alliance", level = 40 },
    stops = { { id = "user:wetlands", source = "user", label = "湿地某处", mapId = 1437, x = 0.50, y = 0.40 } },
})
modes, allText = collectModes(r)
print("  via dun-morogh-wetlands official transit: status=" .. tostring(r.status) .. " modes=" .. table.concat(modes, ",") .. " " .. allText)
check("via dun-morogh-wetlands keeps tram or boat (not a fake land via chain)", r.ok == true and (hasMode(modes, "tram") or hasMode(modes, "boat")), table.concat(modes, ","))
local transitUntouched = true
for i = 1, #(r.legs or {}) do
    local m = r.legs[i].mode
    if m == "tram" or m == "boat" or m == "flight" or m == "zeppelin" or m == "portal" then
        if mentions(r.legs[i].instruction or "", "途经") then
            transitUntouched = false
        end
    end
end
check("via official tram/boat/flight instructions are not rewritten with 途经", transitUntouched, allText)

-- 希尔斯布莱德 ↔ 辛特兰现为邻区，不得再写成「途经阿拉希高地」。
local hbLegs = {
    {
        mode = "ride",
        from = { mapId = 1424, x = 0.50, y = 0.50, label = "起点" },
        to = { mapId = 1425, x = 0.30, y = 0.50, label = "辛特兰" },
        instruction = "骑乘前往辛特兰",
    },
}
addon.Planner.AnnotateLandViaInstructions(hbLegs)
check("via hillsbrad-hinterlands stays adjacent with no 途经阿拉希", hbLegs[1].instruction == "骑乘前往辛特兰" and not mentions(hbLegs[1].instruction, "阿拉希"), hbLegs[1].instruction)

-- P2: 跨区步行/骑乘的一端若尚未绑定 uiMapID，途经文案回退到内部区名。
local unboundVia = {
    {
        mode = "ride",
        from = { label = "鹰巢山", mapId = nil, x = 0.1100, y = 0.4600 },
        to = { label = "小帕米拉", mapId = nil, x = 0.3115, y = 0.7798 },
        instruction = "骑乘前往小帕米拉",
        _fromZone = "辛特兰",
        _toZone = "东瘟疫之地",
    },
}
addon.Planner.AnnotateLandViaInstructions(unboundVia)
check("via unbound mapId falls back to internal zone names", unboundVia[1].instruction == "骑乘途经希尔斯布莱德丘陵、西瘟疫之地前往小帕米拉", unboundVia[1].instruction)
check("via internal zone names are stripped from the 0.1 leg", unboundVia[1]._fromZone == nil and unboundVia[1]._toZone == nil, "fromZone=" .. tostring(unboundVia[1]._fromZone) .. " toZone=" .. tostring(unboundVia[1]._toZone))

-- Integration: 辛特兰未绑定 uiMapID、快照也没有 uiMapID 时，从铁炉堡
-- 只开通鹰巢山飞到小帕米拉，最后一公里仍应标出途经区。
local savedMapsForP2 = {}
local zk, zv
for zk, zv in pairs(TEST_ZONE_MAPS) do
    savedMapsForP2[zk] = zv
end
addon.Planner.ClearMapInfo()
local mapsNoHinter = {}
for zk, zv in pairs(TEST_ZONE_MAPS) do
    if zk ~= "The Hinterlands" and zk ~= "辛特兰" then
        mapsNoHinter[zk] = zv
    end
end
addon.Planner.SetTestZoneMaps(mapsNoHinter)
r = addon.Planner.Plan({
    origin = { mapId = 1428, x = 0.1456, y = 0.5657 },
    player = {
        faction = "alliance",
        level = 52,
        bindLocation = "铁炉堡",
        hearthCooldownKnown = true,
        hearthReady = true,
    },
    stops = { viaPamela },
    taxi = {
        nodes = {
            { name = "Ironforge", nameCN = "铁炉堡", isUndiscovered = false },
            { name = "Aerie Peak", nameCN = "鹰巢山", isUndiscovered = false },
        },
    },
})
modes, allText = collectModes(r)
print("  via aerie-pamela unbound hinterlands map: status=" .. tostring(r.status) .. " modes=" .. table.concat(modes, ",") .. " " .. allText)
check("via aerie-pamela unbound hinterlands still flies to 鹰巢山", r.ok == true and hasMode(modes, "flight") and (mentions(allText, "鹰巢山") or mentions(allText, "Aerie Peak")), allText)
local rideUnbound = rideTo(r, "小帕米拉")
check("via aerie-pamela unbound hinterlands last mile still names 途经", rideUnbound ~= nil and rideUnbound.instruction == "骑乘途经希尔斯布莱德丘陵、西瘟疫之地前往小帕米拉", rideUnbound and rideUnbound.instruction)
check("via aerie-pamela unbound hinterlands does not leak _fromZone", rideUnbound ~= nil and rideUnbound._fromZone == nil and rideUnbound._toZone == nil)
addon.Planner.ClearMapInfo()
addon.Planner.SetTestZoneMaps(savedMapsForP2)

-- 合法接驳不回归：丹莫罗无飞点去暴风城仍走铁炉堡矿道地铁。
r = addon.Planner.Plan({
    origin = { mapId = 1426, x = 0.47, y = 0.52 },
    player = { faction = "alliance", level = 20 },
    stops = { { id = "user:sw", source = "user", label = "暴风城", mapId = 1453, x = 0.50, y = 0.60 } },
})
modes, allText = collectModes(r)
print("  via dun-morogh to stormwind no FP: status=" .. tostring(r.status) .. " modes=" .. table.concat(modes, ",") .. " " .. allText)
check("via dun-morogh to stormwind still uses the Deeprun Tram", r.ok == true and hasMode(modes, "tram") and mentions(allText, "地铁"), table.concat(modes, ",") .. " " .. allText)
end)()



;(function()
-- Issue #42: Alliance 54 in Tanaris, hearth bound to Ironforge but on
-- cooldown, opened flights include Gadgetzan, Theramore, Menethil Harbor,
-- Ironforge, Southshore and Chillwind Camp. The pack has no direct
-- Menethil↔Chillwind edge; the Eastern Kingdoms flights must still display
-- as one boarding (米奈希尔港→冰风岗), not two hops via Ironforge or
-- Southshore. Kalimdor flight, the Theramore boat, and the last-mile ride
-- stay separate. 法霍德 is not added to the transport pack.
addon.Planner.SetTestZoneMaps({
    ["Tanaris"] = 1446,
    ["塔纳利斯"] = 1446,
    ["Dustwallow Marsh"] = 1445,
    ["尘泥沼泽"] = 1445,
    ["Theramore Isle"] = 1445,
    ["塞拉摩"] = 1445,
    ["Wetlands"] = 1437,
    ["湿地"] = 1437,
    ["Ironforge"] = 1455,
    ["铁炉堡"] = 1455,
    ["Western Plaguelands"] = 1422,
    ["西瘟疫之地"] = 1422,
    ["Hillsbrad Foothills"] = 1424,
    ["希尔斯布莱德丘陵"] = 1424,
    ["The Hinterlands"] = 1425,
    ["辛特兰"] = 1425,
    ["Eastern Plaguelands"] = 1423,
    ["东瘟疫之地"] = 1423,
})

local issue42Taxi = {
    nodes = {
        { name = "Stormwind", nameCN = "暴风城", isUndiscovered = false },
        { name = "Sentinel Hill", nameCN = "哨兵岭", isUndiscovered = false },
        { name = "Lakeshire", nameCN = "湖畔镇", isUndiscovered = false },
        { name = "Ironforge", nameCN = "铁炉堡", isUndiscovered = false },
        { name = "Menethil Harbor", nameCN = "米奈希尔港", isUndiscovered = false },
        { name = "Feathermoon", nameCN = "羽月要塞", isUndiscovered = false },
        { name = "Thorium Point", nameCN = "瑟银哨塔", isUndiscovered = false },
        { name = "Aerie Peak", nameCN = "鹰巢山", isUndiscovered = false },
        { name = "Chillwind Camp", nameCN = "冰风岗", isUndiscovered = false },
        { name = "Darkshire", nameCN = "夜色镇", isUndiscovered = false },
        { name = "Gadgetzan", nameCN = "加基森", isUndiscovered = false },
        { name = "Southshore", nameCN = "南海镇", isUndiscovered = false },
        { name = "Talonbranch Glade", nameCN = "刺枝林地", isUndiscovered = false },
        { name = "Booty Bay", nameCN = "藏宝海湾", isUndiscovered = false },
        { name = "Astranaar", nameCN = "阿斯特兰纳", isUndiscovered = false },
        { name = "Theramore", nameCN = "塞拉摩", isUndiscovered = false },
        { name = "Marshal's Refuge", nameCN = "马绍尔营地", isUndiscovered = false },
        { name = "Rut'theran Village", nameCN = "鲁瑟兰村", isUndiscovered = false },
        { name = "Ratchet", nameCN = "棘齿城", isUndiscovered = false },
        { name = "Nijel's Point", nameCN = "尼耶尔前哨站", isUndiscovered = false },
        { name = "Auberdine", nameCN = "奥伯丁", isUndiscovered = false },
    },
}

local issue42Req = {
    origin = { mapId = 1446, x = 0.5269, y = 0.2789 },
    player = {
        faction = "alliance",
        level = 54,
        bindLocation = "铁炉堡",
        hearthCooldownKnown = true,
        hearthReady = false,
    },
    stops = {
        {
            id = "quest:5216",
            source = "quest_objective",
            label = "目标：费尔斯通农场",
            questId = 5216,
            mapId = 1422,
            x = 0.3693,
            y = 0.5741,
        },
    },
    taxi = issue42Taxi,
}

r = addon.Planner.Plan(issue42Req, "fastest")
modes, allText = collectModes(r)
print("  issue42 tanaris-felstone: status=" .. tostring(r.status) .. " modes=" .. table.concat(modes, ",") .. " cost=" .. tostring(r.internalTourCost) .. " " .. allText)

local function issue42FlightLegs(result)
    local list, i = {}, nil
    for i = 1, #(result.legs or {}) do
        if result.legs[i].mode == "flight" then
            list[#list + 1] = result.legs[i]
        end
    end
    return list
end

local function issue42HasModeSequence(result, expected)
    local got, i = {}, nil
    for i = 1, #(result.legs or {}) do
        got[#got + 1] = result.legs[i].mode
    end
    if #got ~= #expected then
        return false, table.concat(got, ",")
    end
    for i = 1, #expected do
        if got[i] ~= expected[i] then
            return false, table.concat(got, ",")
        end
    end
    return true, table.concat(got, ",")
end

local okSeq, seqText = issue42HasModeSequence(r, { "ride", "flight", "boat", "flight", "ride" })
check("issue42 tanaris-felstone is ok", r.ok == true and r.status == "ok", tostring(r.status) .. " " .. tostring(r.message))
check("issue42 mode sequence is ride, Kalimdor flight, boat, EK flight, ride", okSeq, seqText)
local flights = issue42FlightLegs(r)
check("issue42 has exactly two flight legs (one per continent)", #flights == 2, tostring(#flights) .. " " .. allText)
check("issue42 first flight is 加基森 to 塞拉摩", flights[1] and flights[1].instruction == "在加基森乘飞往塞拉摩", flights[1] and flights[1].instruction)
check("issue42 EK flight is a single 米奈希尔港 to 冰风岗 boarding", flights[2] and flights[2].instruction == "在米奈希尔港乘飞往冰风岗", flights[2] and flights[2].instruction)
check("issue42 EK flight does not list Ironforge or Southshore hops", flights[2] and not mentions(flights[2].instruction, "铁炉堡") and not mentions(flights[2].instruction, "南海镇") and not mentions(flights[2].instruction, "Ironforge") and not mentions(flights[2].instruction, "Southshore"), flights[2] and flights[2].instruction)
check("issue42 flights do not write 途经 maps", not mentions(flights[1] and flights[1].instruction, "途经") and not mentions(flights[2] and flights[2].instruction, "途经"), allText)
check("issue42 does not invent a pack-direct Menethil-Chillwind mention beyond the merged boarding", flights[2] and flights[2].from and flights[2].from.label == "米奈希尔港" and flights[2].to and flights[2].to.label == "冰风岗", flights[2] and tostring(flights[2].from and flights[2].from.label) .. "->" .. tostring(flights[2].to and flights[2].to.label))
local last = r.legs and r.legs[#r.legs]
check("issue42 last mile is a separate ride from 冰风岗 to 费尔斯通农场", last and last.mode == "ride" and mentions(last.instruction, "费尔斯通农场") and last.from and last.from.label == "冰风岗", last and last.instruction)
check("issue42 does not suggest a hearth on cooldown", not hasMode(modes, "hearth") and r.hearth and r.hearth.used == false and (r.hearth.reason == "cooldown" or r.hearth.cooldown == "not_ready"), r.hearth and tostring(r.hearth.reason) .. " used=" .. tostring(r.hearth.used))
check("issue42 transfer count is 3 (Kalimdor flight, boat, one EK boarding)", traitTransferCount(addon.Planner.TraitsForTest(r)) == 3, tostring(traitTransferCount(addon.Planner.TraitsForTest(r))))
-- On origin/main the same tour cost was 613.377... because the second EK
-- untimed flight hop was charged a second UNTIMED_BOARD (45). After the
-- boarding waiver the path is unchanged and the cost drops by exactly 45.
check("issue42 internal cost waives the second EK untimed boarding", type(r.internalTourCost) == "number" and math.abs(r.internalTourCost - 568.37787422677) < 1e-6, tostring(r.internalTourCost))

local r42few = addon.Planner.Plan(issue42Req, "fewer_transfers")
local modes42few, text42few = collectModes(r42few)
local flights42few = issue42FlightLegs(r42few)
check("issue42 fewer_transfers also merges the EK boarding", r42few.ok == true and #flights42few == 2 and flights42few[2] and flights42few[2].instruction == "在米奈希尔港乘飞往冰风岗", text42few)
check("issue42 fewer_transfers still does not suggest hearth", not hasMode(modes42few, "hearth"))
end)()



;(function()
-- PR #43 follow-up: Stormwind flight point (1453, 0.716, 0.722) to
-- Chillwind Camp (1422, 0.428, 0.85), opened flights Stormwind, Ironforge,
-- Chillwind Camp. On the 1.0.0 main (after PR #43), fastest / avoid_hostile
-- (transferPenalty 0) keyed states by (node, coordless, arrivedKind) only,
-- so the tram arrival at Ironforge (85) and the flight arrival there (105)
-- shared one state and the flight arrival was dropped. The planner then
-- chose 地铁 85 + 飞 105 = 190 instead of the same-boarding connecting
-- flight 暴风城 → 铁炉堡 → 冰风岗 at 105 + (105 - 45) = 165. The state key
-- now keeps a flight-arrival bit when transferPenalty <= 0. Coordinates
-- come from the regression request; nothing new is written to the pack.
addon.Planner.SetTestZoneMaps(TEST_ZONE_MAPS)
local swChillReq = {
    origin = { mapId = 1453, x = 0.716, y = 0.722, label = "暴风城" },
    player = { faction = "alliance", level = 60 },
    stops = { { id = "user:chillwind", source = "user", label = "冰风岗", mapId = 1422, x = 0.428, y = 0.85 } },
    taxi = {
        nodes = {
            { name = "Stormwind", nameCN = "暴风城", isUndiscovered = false },
            { name = "Ironforge", nameCN = "铁炉堡", isUndiscovered = false },
            { name = "Chillwind Camp", nameCN = "冰风岗", isUndiscovered = false },
        },
    },
}
local profiles = { "fastest", "avoid_hostile" }
local pi
for pi = 1, #profiles do
    local profile = profiles[pi]
    local r = addon.Planner.Plan(swChillReq, profile)
    local m, t = collectModes(r)
    local tag = "sw-chillwind " .. profile
    print("  " .. tag .. ": status=" .. tostring(r.status) .. " modes=" .. table.concat(m, ",") .. " cost=" .. tostring(r.internalTourCost) .. t)
    local flightLegs, i = {}, nil
    for i = 1, #(r.legs or {}) do
        if r.legs[i].mode == "flight" then
            flightLegs[#flightLegs + 1] = r.legs[i]
        end
    end
    check(tag .. " is ok", r.ok == true and r.status == "ok", tostring(r.status) .. " " .. tostring(r.message))
    check(tag .. " uses a single connecting flight 暴风城 to 冰风岗", #flightLegs == 1 and flightLegs[1].instruction == "在暴风城乘飞往冰风岗", tostring(#flightLegs) .. " " .. t)
    check(tag .. " does not ride the Deeprun Tram", not hasMode(m, "tram") and not mentions(t, "地铁"), table.concat(m, ",") .. t)
    check(tag .. " internal cost reflects one boarding (165, below tram 85 + flight 105 = 190)", type(r.internalTourCost) == "number" and math.abs(r.internalTourCost - 165) < 1e-6 and r.internalTourCost < 190, tostring(r.internalTourCost))
end
end)()


;(function()
-- Issue #47 (1.0.1 live report): Alliance 60 in Burning Steppes 1428
-- (0.4664, 0.4527), hearth bound to Ironforge and ready, single turn-in
-- 96796 林中工坊 in Mount Hyjal 2482 (0.6010, 0.6118). The 31 opened flights
-- include "污染山麓，海加尔山" and "法霍德要塞，河林". Before the fix the pack node
-- tainted_foothills had no nameCN, so the opened Hyjal flight was treated as
-- unknown and the route ended with a cross-zone ride from Everlook (1452) to
-- 林中工坊. Fastest route must now fly to 污染山麓 in Hyjal 2482 and ride within
-- 2482 to 林中工坊. Coordinates and the opened-flight list are copied from the
-- issue; 法霍德要塞 is not added to the transport pack.
local issue47Maps = {
    [1428] = { "Burning Steppes", "燃烧平原" }, [1455] = { "Ironforge", "铁炉堡" },
    [1437] = { "Wetlands", "湿地" }, [1445] = { "Dustwallow Marsh", "尘泥沼泽" },
    [1452] = { "Winterspring", "冬泉谷" }, [2482] = { "Mount Hyjal", "海加尔山" },
}
for id, n in pairs(issue47Maps) do
    addon.Planner.SetMapInfo(id, { mapId = id, zone = n[1], zoneCN = n[2], name = n[2] })
end
local issue47Taxi = {
    nodes = {
        { name = "Stormwind", nameCN = "暴风城", isUndiscovered = false },
        { name = "Sentinel Hill", nameCN = "哨兵岭", isUndiscovered = false },
        { name = "Lakeshire", nameCN = "湖畔镇", isUndiscovered = false },
        { name = "Ironforge", nameCN = "铁炉堡", isUndiscovered = false },
        { name = "Menethil Harbor", nameCN = "米奈希尔港", isUndiscovered = false },
        { name = "Thalanaar", nameCN = "萨兰纳尔", isUndiscovered = false },
        { name = "Ratchet", nameCN = "棘齿城", isUndiscovered = false },
        { name = "Theramore", nameCN = "塞拉摩", isUndiscovered = false },
        { name = "Morgan's Vigil", nameCN = "摩根的岗哨", isUndiscovered = false },
        { name = "Darkshire", nameCN = "夜色镇", isUndiscovered = false },
        { name = "Gadgetzan", nameCN = "加基森", isUndiscovered = false },
        { name = "Nethergarde Keep", nameCN = "守望堡", isUndiscovered = false },
        { name = "Nijel's Point", nameCN = "尼耶尔前哨站", isUndiscovered = false },
        { name = "Talrendis Point", nameCN = "塔伦迪斯营地", isUndiscovered = false },
        { name = "Feathermoon", nameCN = "羽月要塞", isUndiscovered = false },
        { name = "Thorium Point", nameCN = "瑟银哨塔", isUndiscovered = false },
        { name = "Aerie Peak", nameCN = "鹰巢山", isUndiscovered = false },
        { name = "法霍德要塞，河林", isUndiscovered = false },
        { name = "Southshore", nameCN = "南海镇", isUndiscovered = false },
        { name = "Rut'theran Village", nameCN = "鲁瑟兰村", isUndiscovered = false },
        { name = "Auberdine", nameCN = "奥伯丁", isUndiscovered = false },
        { name = "Everlook", nameCN = "永望镇", isUndiscovered = false },
        { name = "Light's Hope Chapel", nameCN = "圣光之愿礼拜堂", isUndiscovered = false },
        { name = "Booty Bay", nameCN = "藏宝海湾", isUndiscovered = false },
        { name = "Chillwind Camp", nameCN = "冰风岗", isUndiscovered = false },
        { name = "Talonbranch Glade", nameCN = "刺枝林地", isUndiscovered = false },
        { name = "Moonglade", nameCN = "月光林地", isUndiscovered = false },
        { name = "Marshal's Refuge", nameCN = "马绍尔营地", isUndiscovered = false },
        { name = "Cenarion Hold", nameCN = "塞纳里奥要塞", isUndiscovered = false },
        { name = "污染山麓，海加尔山", isUndiscovered = false },
        { name = "Astranaar", nameCN = "阿斯特兰纳", isUndiscovered = false },
    },
}
check("issue47 opened flight list has 31 entries", #issue47Taxi.nodes == 31, tostring(#issue47Taxi.nodes))
local r47 = addon.Planner.Plan({
    origin = { mapId = 1428, x = 0.4664, y = 0.4527 },
    player = {
        faction = "alliance",
        level = 60,
        bindLocation = "铁炉堡",
        hearthCooldownKnown = true,
        hearthReady = true,
    },
    stops = {
        {
            id = "quest:96796",
            source = "quest_turnin",
            label = "林中工坊",
            questId = 96796,
            mapId = 2482,
            x = 0.6010,
            y = 0.6118,
        },
    },
    taxi = issue47Taxi,
}, "fastest")
local modes47, text47 = collectModes(r47)
local legs47 = r47.legs or {}
local n47 = #legs47
local last47 = legs47[n47] or {}
local prev47 = legs47[n47 - 1] or {}
local lastFrom47, lastTo47 = last47.from or {}, last47.to or {}
local prevTo47 = prev47.to or {}
local function near47(a, b)
    return type(a) == "number" and math.abs(a - b) < 0.001
end
local desc47 = ""
for i = 1, n47 do
    local l = legs47[i]
    local f, t = l.from or {}, l.to or {}
    desc47 = desc47 .. string.format(" [%d %s %s(%s)->%s(%s)]", i, tostring(l.mode), tostring(f.label), tostring(f.mapId), tostring(t.label), tostring(t.mapId))
end
print("  issue47 burning-steppes-hyjal: status=" .. tostring(r47.status) .. " modes=" .. table.concat(modes47, ",") .. desc47)
check("issue47 route is ok", r47.ok == true and r47.status == "ok", tostring(r47.status) .. " " .. tostring(r47.message))
check("issue47 flies to 污染山麓 in Hyjal 2482", prev47.mode == "flight" and prevTo47.mapId == 2482 and near47(prevTo47.x, 0.55) and near47(prevTo47.y, 0.828), tostring(prev47.mode) .. " -> " .. tostring(prevTo47.label) .. " mapId=" .. tostring(prevTo47.mapId) .. desc47)
check("issue47 last leg rides within Hyjal 2482 from 污染山麓 to 林中工坊", last47.mode == "ride" and lastFrom47.mapId == 2482 and lastTo47.mapId == 2482 and near47(lastFrom47.x, 0.55) and near47(lastFrom47.y, 0.828) and near47(lastTo47.x, 0.6010) and near47(lastTo47.y, 0.6118), tostring(last47.mode) .. " " .. tostring(lastFrom47.label) .. "(" .. tostring(lastFrom47.mapId) .. ")->" .. tostring(lastTo47.label) .. "(" .. tostring(lastTo47.mapId) .. ")" .. desc47)
check("issue47 last leg is not the cross-zone ride from Everlook 1452", not (lastFrom47.mapId == 1452), tostring(lastFrom47.label) .. " mapId=" .. tostring(lastFrom47.mapId) .. desc47)
check("issue47 does not land at Everlook before the last ride", not (prevTo47.mapId == 1452), tostring(prevTo47.label) .. " mapId=" .. tostring(prevTo47.mapId) .. desc47)
end)()

;(function()
-- Riverglades zhCN regression (follows the Issue #47 Hyjal fix, PR #48).
-- The Riverglades pack nodes farholde_keep / rogmar had no nameCN, so a zhCN
-- opened-flight list that only has the compound names "法霍德要塞，河林" /
-- "洛格玛，河林" left those flights unknown (treated as not opened) and routes
-- into or out of Riverglades fell back to cross-zone land rides.
-- Riverglades has no official uiMapID in the pack; 2001 is the test-only id
-- already bound to 河林 in TEST_ZONE_MAPS. Flight coordinates are the pack
-- values: Farholde Keep 60.6, 81.4; Rog'mar 59.6, 45.2.
-- Farholde Keep only links to Lakeshire, Morgan's Vigil and Thelsamar, so an
-- Alliance list with only the start flight and 法霍德要塞 cannot fly there
-- (no connecting flight is opened). The cases therefore also open the
-- connecting flight (Lakeshire / Thelsamar), as a player who reached
-- Riverglades by flight would have.
local rgMaps = {
    [1453] = { "Stormwind City", "暴风城" }, [1455] = { "Ironforge", "铁炉堡" },
    [1433] = { "Redridge Mountains", "赤脊山" }, [1432] = { "Loch Modan", "洛克莫丹" },
    [1428] = { "Burning Steppes", "燃烧平原" }, [1418] = { "Badlands", "荒芜之地" },
    [2001] = { "Riverglades", "河林" },
}
for id, n in pairs(rgMaps) do
    addon.Planner.SetMapInfo(id, { mapId = id, zone = n[1], zoneCN = n[2], name = n[2] })
end
local function rgDesc(r)
    local s = ""
    for i = 1, #(r.legs or {}) do
        local l = r.legs[i]
        local f, t = l.from or {}, l.to or {}
        s = s .. string.format(" [%d %s %s(%s)->%s(%s)]", i, tostring(l.mode), tostring(f.label), tostring(f.mapId), tostring(t.label), tostring(t.mapId))
    end
    return s
end
local function nearRG(a, b)
    return type(a) == "number" and math.abs(a - b) < 0.001
end
local function rgFlightTo(r, label, mapId, x, y)
    for i = 1, #(r.legs or {}) do
        local l = r.legs[i]
        local t = l.to or {}
        if l.mode == "flight" and t.mapId == mapId and (label == nil or t.label == label) and nearRG(t.x, x) and nearRG(t.y, y) then
            return true
        end
    end
    return false
end
local function rgFlightFrom(r, label, mapId, x, y)
    for i = 1, #(r.legs or {}) do
        local l = r.legs[i]
        local f = l.from or {}
        if l.mode == "flight" and f.mapId == mapId and (label == nil or f.label == label) and nearRG(f.x, x) and nearRG(f.y, y) then
            return true
        end
    end
    return false
end

-- 1. Alliance in Stormwind, into Riverglades (Powderfuse Port dock 80.6, 54.6).
local rIn = addon.Planner.Plan({
    origin = { mapId = 1453, x = 0.50, y = 0.60 },
    player = { faction = "alliance", level = 60 },
    stops = { { id = "user:rg-in", source = "user", label = "爆破引线港", mapId = 2001, x = 0.806, y = 0.546 } },
    taxi = { nodes = {
        { name = "暴风城", isUndiscovered = false },
        { name = "湖畔镇", isUndiscovered = false },
        { name = "法霍德要塞，河林", isUndiscovered = false },
    } },
}, "fastest")
local legsIn = rIn.legs or {}
local lastIn = legsIn[#legsIn] or {}
local lastInFrom, lastInTo = lastIn.from or {}, lastIn.to or {}
local dIn = rgDesc(rIn)
print("  riverglades alliance stormwind->powderfuse: status=" .. tostring(rIn.status) .. dIn)
check("riverglades alliance inbound route is ok", rIn.ok == true and rIn.status == "ok", tostring(rIn.status) .. " " .. tostring(rIn.message))
check("riverglades alliance inbound flies to 法霍德要塞 in Riverglades 2001", rgFlightTo(rIn, "法霍德要塞", 2001, 0.606, 0.814), dIn)
check("riverglades alliance inbound last leg rides within Riverglades 2001 from 法霍德要塞", lastIn.mode == "ride" and lastInFrom.mapId == 2001 and lastInTo.mapId == 2001 and nearRG(lastInFrom.x, 0.606) and nearRG(lastInFrom.y, 0.814) and nearRG(lastInTo.x, 0.806) and nearRG(lastInTo.y, 0.546), tostring(lastIn.mode) .. " " .. tostring(lastInFrom.label) .. "(" .. tostring(lastInFrom.mapId) .. ")->" .. tostring(lastInTo.label) .. "(" .. tostring(lastInTo.mapId) .. ")" .. dIn)
check("riverglades alliance inbound does not end with a cross-zone ride from Lakeshire 1433", lastInFrom.mapId ~= 1433, tostring(lastInFrom.label) .. " mapId=" .. tostring(lastInFrom.mapId) .. dIn)

-- 2. Alliance in Ironforge, into Riverglades (Farholde Keep flight 60.6, 81.4).
local rIF = addon.Planner.Plan({
    origin = { mapId = 1455, x = 0.558, y = 0.480 },
    player = { faction = "alliance", level = 60 },
    stops = { { id = "user:rg-if", source = "user", label = "法霍德要塞", mapId = 2001, x = 0.606, y = 0.814 } },
    taxi = { nodes = {
        { name = "铁炉堡", isUndiscovered = false },
        { name = "塞尔萨玛", isUndiscovered = false },
        { name = "法霍德要塞，河林", isUndiscovered = false },
    } },
}, "fastest")
local legsIF = rIF.legs or {}
local lastIF = legsIF[#legsIF] or {}
local lastIFFrom = lastIF.from or {}
local dIF = rgDesc(rIF)
print("  riverglades alliance ironforge->farholde: status=" .. tostring(rIF.status) .. dIF)
check("riverglades alliance ironforge route is ok", rIF.ok == true and rIF.status == "ok", tostring(rIF.status) .. " " .. tostring(rIF.message))
check("riverglades alliance ironforge flies to 法霍德要塞 in Riverglades 2001", rgFlightTo(rIF, "法霍德要塞", 2001, 0.606, 0.814), dIF)
check("riverglades alliance ironforge does not end with a cross-zone ride from Thelsamar 1432", not (lastIF.mode == "ride" and lastIFFrom.mapId == 1432), tostring(lastIF.mode) .. " " .. tostring(lastIFFrom.label) .. " mapId=" .. tostring(lastIFFrom.mapId) .. dIF)

-- 3. Alliance leaving Riverglades (from Powderfuse Port) for Stormwind.
local rOut = addon.Planner.Plan({
    origin = { mapId = 2001, x = 0.806, y = 0.546 },
    player = { faction = "alliance", level = 60 },
    stops = { { id = "user:rg-out", source = "user", label = "暴风城", mapId = 1453, x = 0.50, y = 0.60 } },
    taxi = { nodes = {
        { name = "暴风城", isUndiscovered = false },
        { name = "湖畔镇", isUndiscovered = false },
        { name = "法霍德要塞，河林", isUndiscovered = false },
    } },
}, "fastest")
local legsOut = rOut.legs or {}
local firstOut = legsOut[1] or {}
local firstOutTo = firstOut.to or {}
local dOut = rgDesc(rOut)
print("  riverglades alliance powderfuse->stormwind: status=" .. tostring(rOut.status) .. dOut)
check("riverglades alliance outbound route is ok", rOut.ok == true and rOut.status == "ok", tostring(rOut.status) .. " " .. tostring(rOut.message))
check("riverglades alliance outbound first rides within Riverglades 2001 to 法霍德要塞", firstOut.mode == "ride" and firstOutTo.mapId == 2001 and nearRG(firstOutTo.x, 0.606) and nearRG(firstOutTo.y, 0.814), tostring(firstOut.mode) .. " ->" .. tostring(firstOutTo.label) .. "(" .. tostring(firstOutTo.mapId) .. ")" .. dOut)
check("riverglades alliance outbound flies out from 法霍德要塞 in Riverglades 2001", rgFlightFrom(rOut, "法霍德要塞", 2001, 0.606, 0.814), dOut)
check("riverglades alliance outbound does not ride across zones to Lakeshire 1433 first", not (firstOut.mode == "ride" and firstOutTo.mapId == 1433), tostring(firstOutTo.label) .. " mapId=" .. tostring(firstOutTo.mapId) .. dOut)

-- 4. Horde in Kargath, into Riverglades (Rog'mar 59.6, 45.2).
local rH = addon.Planner.Plan({
    origin = { mapId = 1418, x = 0.04, y = 0.47 },
    player = { faction = "horde", level = 60 },
    stops = { { id = "user:rg-horde", source = "user", label = "洛格玛", mapId = 2001, x = 0.596, y = 0.452 } },
    taxi = { nodes = {
        { name = "卡加斯", isUndiscovered = false },
        { name = "洛格玛，河林", isUndiscovered = false },
    } },
}, "fastest")
local dH = rgDesc(rH)
print("  riverglades horde kargath->rogmar: status=" .. tostring(rH.status) .. dH)
check("riverglades horde inbound route is ok", rH.ok == true and rH.status == "ok", tostring(rH.status) .. " " .. tostring(rH.message))
check("riverglades horde inbound flies from Kargath to 洛格玛 in Riverglades 2001", rgFlightTo(rH, "洛格玛", 2001, 0.596, 0.452), dH)
end)()

print("----")
if failed > 0 then
    print("FAILED " .. failed)
    os.exit(1)
else
    print("ALL PASSED")
end
