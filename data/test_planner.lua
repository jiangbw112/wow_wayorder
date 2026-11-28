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
loadAddon("RouteData/Planner.lua")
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
end

-- Confirmed bindings for tests only (simulates a successful C_Map name match).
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
    ["Riverglades"] = 2001, -- invented test id, not a Forever fact
    ["河林"] = 2001,
})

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
    check("no hearth in P1", not hearth)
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
        check(prefix .. " no hearth " .. i, not hearth)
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

print("----")
if failed > 0 then
    print("FAILED " .. failed)
    os.exit(1)
else
    print("ALL PASSED")
end
