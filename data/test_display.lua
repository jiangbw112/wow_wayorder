-- Offline tests for hearth display projection (not styled or worded as portal).
local addon = { UI = {}, L = {} }
addon.L.UI_INSTRUCTION_WALK = "步行到目的地"
addon.L.UI_INSTRUCTION_PORTAL = "前往传送门"
addon.L.UI_INSTRUCTION_HEARTH = "建议使用炉石回到绑定点（请自行确认炉石可用；插件不会代替你使用）"
addon.L.UI_DETOUR_MARK = "绕路"
addon.L.UI_DETOUR_REASON_CONTINENT = "跨大陆折返"
addon.L.UI_DETOUR_REASON_ZONE = "跨区折返"
addon.L.UI_DETOUR_REASON_COST = "明显绕路"
addon.L.UI_DETOUR_REASON_SEP = "；"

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

loadAddon("UI/Draw.lua")

local failed = 0
local function check(name, cond, detail)
    if cond then
        print("OK  " .. name)
    else
        failed = failed + 1
        print("FAIL  " .. name .. "  " .. tostring(detail))
    end
end

local Draw = addon.UI.Draw
check("hearth style exists", Draw.MODE_STYLE.hearth ~= nil)
check("hearth style is not portal", Draw.MODE_STYLE.hearth ~= Draw.MODE_STYLE.portal)
check("hearth style is not walk", Draw.MODE_STYLE.hearth ~= Draw.MODE_STYLE.walk)
check("ModeStyle hearth uses hearth", Draw.ModeStyle("hearth") == Draw.MODE_STYLE.hearth)

local text = Draw.InstructionForLeg({ mode = "hearth" })
check("hearth fallback is hearth copy", text == addon.L.UI_INSTRUCTION_HEARTH, text)
check("hearth fallback is not portal", text ~= addon.L.UI_INSTRUCTION_PORTAL)
check("hearth fallback is not walk", text ~= addon.L.UI_INSTRUCTION_WALK)

local planned = "建议使用炉石，返回绑定点（狮王旅店）。请自行确认炉石可用；本插件不会代替你使用炉石。"
check("planner instruction preferred", Draw.InstructionForLeg({ mode = "hearth", instruction = planned }) == planned)
check("portal fallback unchanged", Draw.InstructionForLeg({ mode = "portal" }) == addon.L.UI_INSTRUCTION_PORTAL)

check("detour style exists", Draw.DETOUR_STYLE ~= nil)
check("detour style is not walk", Draw.DETOUR_STYLE ~= Draw.MODE_STYLE.walk)

local rec = {
    id = "quest:1",
    label = "远方的任务",
    reason = "continent_reversal",
    reasons = { "continent_reversal", "cost_increase" },
    extraInternalCost = 120,
    costRatio = 0.4,
}
local reasons = Draw.FormatDetourReasons(rec)
check("all reasons translated", reasons == "跨大陆折返；明显绕路", reasons)
check("reasons are not times", not tostring(reasons):find("分") and not tostring(reasons):find("秒") and not tostring(reasons):find("120") and not tostring(reasons):find("0.4"), reasons)

check("zone reason", Draw.FormatDetourReasons({ reason = "zone_reversal" }) == "跨区折返")
check("empty detourStops is nil", Draw.DetourStops({ route = { detourStops = {} } }) == nil)
check("missing route is nil", Draw.DetourStops({}) == nil)
check("present detourStops kept", Draw.DetourStops({ route = { detourStops = { rec } } })[1] == rec)

check("isDetour on segment", Draw.IsDetourSegment({ isDetour = true, legs = {} }) == true)
check("isDetour on legs", Draw.IsDetourSegment({ isDetour = false, legs = { { isDetour = true } } }) == true)
check("non-detour segment", Draw.IsDetourSegment({ isDetour = false, legs = { { isDetour = false } } }) == false)

local state = {
    route = { detourStops = { rec } },
    minimap = { currentSegment = { isDetour = true, toStopId = "quest:1", legs = { { mode = "walk", isDetour = true, instruction = "步行到目的地" } } } },
}
local label = Draw.SegmentDetourLabel(state, state.minimap.currentSegment)
check("segment label lists all reasons", label == "绕路  ·  跨大陆折返；明显绕路", label)
check("leg style uses detour color", Draw.LegStyle(state.minimap.currentSegment.legs[1], state.minimap.currentSegment) == Draw.DETOUR_STYLE)
check("walk style unchanged without flag", Draw.LegStyle({ mode = "walk" }, { isDetour = false }) == Draw.MODE_STYLE.walk)

local decorated = Draw.DecorateInstruction(state, "步行到目的地")
check("instruction mentions detour", decorated == "步行到目的地  ·  绕路  ·  跨大陆折返；明显绕路", decorated)
check("no decorate without current detour", Draw.DecorateInstruction({ minimap = { currentSegment = { isDetour = false, legs = {} } } }, "步行到目的地") == "步行到目的地")

print("----")
if failed > 0 then
    print("FAILED " .. failed)
    os.exit(1)
else
    print("ALL PASSED")
end
