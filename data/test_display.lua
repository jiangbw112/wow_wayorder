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
addon.L.UI_EST_NONE = "时间未估"
addon.L.UI_EST_UNDER_MIN = "不足 1 分钟"
addon.L.UI_LEG_EST_MINUTES = "约 %d 分钟"
addon.L.UI_LEG_CURRENT = "当前"
addon.L.UI_PROVISIONAL = "暂定"
addon.L.UI_MODE_WALK = "步行"
addon.L.UI_MODE_RIDE = "骑乘"
addon.L.UI_MODE_FLIGHT = "飞行"
addon.L.UI_MODE_BOAT = "乘船"
addon.L.UI_MODE_ZEPPELIN = "飞艇"
addon.L.UI_MODE_TRAM = "电车"
addon.L.UI_MODE_PORTAL = "传送门"
addon.L.UI_MODE_HEARTH = "炉石"
addon.L.UI_HEARTH_HEADER = "炉石状态"
addon.L.UI_HEARTH_SUGGESTED = "本路线建议先使用炉石回到「%s」。请自行确认炉石可用；插件不会代替你使用。"
addon.L.UI_HEARTH_SUGGESTED_UNKNOWN_CD = "本路线建议先使用炉石回到「%s」。冷却状态未知，请自行确认炉石是否可用；插件不会代替你使用。"
addon.L.UI_HEARTH_NOT_USED = "本路线未使用炉石。"
addon.L.UI_HEARTH_BIND = "绑定点：%s"
addon.L.UI_HEARTH_BIND_UNKNOWN = "未读到绑定点名称"
addon.L.UI_HEARTH_COOLDOWN_READY = "冷却：已就绪"
addon.L.UI_HEARTH_COOLDOWN_NOT_READY = "冷却：未就绪"
addon.L.UI_HEARTH_COOLDOWN_UNKNOWN = "冷却：未知，请自行确认"
addon.L.UI_HEARTH_REASON_NO_BIND = "没有绑定点信息，未考虑炉石。"
addon.L.UI_HEARTH_REASON_UNMATCHED = "绑定点「%s」未能匹配到坐标，未使用炉石，也不会编造坐标。"
addon.L.UI_HEARTH_REASON_UNRESOLVED = "已匹配到绑定点「%s」，但无法解析地图，未使用炉石，也不会编造坐标。"
addon.L.UI_HEARTH_REASON_COOLDOWN = "炉石冷却中，本次未列入路线。"
addon.L.UI_HEARTH_REASON_HARD_AVOID = "绑定点位于硬躲开的敌对区域，不建议回炉进入该区。"
addon.L.UI_HEARTH_REASON_NOT_BETTER = "比较后走路或其它交通更合适，本路线不使用炉石。"
addon.L.UI_HEARTH_HINT = "只提供建议，插件不会代替你使用炉石。"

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

check("FormatLegDuration hides nil ETA", Draw.FormatLegDuration(nil) == "", Draw.FormatLegDuration(nil))
check("FormatLegDuration hides minutes", Draw.FormatLegDuration(180) == "", Draw.FormatLegDuration(180))
check("FormatDuration hides seconds", Draw.FormatDuration(45) == "", Draw.FormatDuration(45))
check("FormatAltDuration hides untimed", Draw.FormatAltDuration(nil) == "", Draw.FormatAltDuration(nil))

local walk = { mode = "walk", instruction = "步行前往哨塔", estSeconds = nil }
local hearthLeg = { mode = "hearth", instruction = planned, estSeconds = nil }
local flight = { mode = "flight", instruction = "前往飞点：暴风城", estSeconds = 90, confidence = "provisional" }
local segs = {
    { fromStopId = nil, toStopId = "hearthbind", isDetour = false, legs = { hearthLeg } },
    { fromStopId = "hearthbind", toStopId = "quest:1", isDetour = false, legs = { walk } },
    { fromStopId = "quest:1", toStopId = "quest:2", isDetour = false, legs = { flight } },
}
local routeState = {
    status = "ok",
    segments = segs,
    worldMapRoute = { segments = segs },
    minimap = { currentSegment = segs[2] },
    hearth = { considered = true, used = true, bindLocation = "狮王旅店", bindResolved = true, cooldown = "unknown" },
}
local flat = Draw.FlattenLegs(routeState)
check("flatten keeps order", #flat == 3 and flat[1].leg == hearthLeg and flat[3].leg == flight, #flat)
check("current segment marked", flat[2].isCurrent == true and flat[1].isCurrent == false and flat[3].isCurrent == false)
check("past segment marked", flat[1].isPast == true and flat[2].isPast == false)

local line1 = Draw.FormatLegLine(1, flat[1])
check("hearth line uses planner instruction", line1:find(planned, 1, true) ~= nil, line1)
check("hearth line mode 炉石", line1:find("炉石", 1, true) ~= nil, line1)
check("hearth line has no ETA placeholder", line1:find("时间未估", 1, true) == nil and not line1:find("10 秒", 1, true) and not line1:find("分钟", 1, true), line1)

local line2 = Draw.FormatLegLine(2, flat[2])
check("current badge", line2:find("当前", 1, true) ~= nil, line2)
check("walk instruction kept", line2:find("步行前往哨塔", 1, true) ~= nil, line2)

local line3 = Draw.FormatLegLine(3, flat[3])
check("provisional flagged", line3:find("暂定", 1, true) ~= nil, line3)
check("flight line has no ETA", line3:find("约 2 分钟", 1, true) == nil and line3:find("时间未估", 1, true) == nil and line3:find("全程", 1, true) == nil and line3:find("不足 1 分钟", 1, true) == nil, line3)
check("flight instruction kept", line3:find("前往飞点：暴风城", 1, true) ~= nil, line3)

local used = Draw.FormatHearthStatus(routeState.hearth)
check("used hearth suggests bind", used:find("狮王旅店", 1, true) ~= nil, used)
check("used unknown cd asks confirm", used:find("冷却状态未知", 1, true) ~= nil, used)
check("used never click-to-cast", used:find("不会代替你使用", 1, true) ~= nil, used)
check("hearth from state.hearth", Draw.HearthFromState(routeState) == routeState.hearth)
check("hearth from route.hearth", Draw.HearthFromState({ route = { hearth = routeState.hearth } }) == routeState.hearth)
check("no hearth is nil", Draw.HearthFromState({}) == nil)

local cd = Draw.FormatHearthStatus({ considered = true, used = false, reason = "cooldown", bindLocation = "狮王旅店", cooldown = "not_ready" })
check("cooldown reason", cd:find("冷却中", 1, true) ~= nil and cd:find("未就绪", 1, true) ~= nil, cd)
check("cooldown still has bind", cd:find("绑定点：狮王旅店", 1, true) ~= nil, cd)

local avoid = Draw.FormatHearthStatus({ considered = true, used = false, reason = "hard_avoid", bindLocation = "奥格瑞玛", bindResolved = true })
check("hard avoid copy", avoid:find("敌对区域", 1, true) ~= nil, avoid)

local unmatched = Draw.FormatHearthStatus({ considered = true, used = false, reason = "unmatched_name", bindLocation = "未知旅店" })
check("unmatched does not invent coords", unmatched:find("不会编造坐标", 1, true) ~= nil, unmatched)

local nobind = Draw.FormatHearthStatus({ considered = false, used = false, reason = "no_bind", bindResolved = false })
check("no bind", nobind:find("没有绑定点信息", 1, true) ~= nil, nobind)

local traits = {
    "预计时间约 3 分 10 秒",
    "预计时间约 40 秒",
    "部分路段无计时（不虚构飞点或船运时间）",
    "主要交通：步行或骑乘",
    "换乘 2 次",
    "明显绕路 1 处（仍会前往）",
}
local vis = Draw.VisibleTraits(traits)
check("eta traits filtered", #vis == 3, table.concat(vis, "|"))
check("keeps transit trait", vis[1] == "主要交通：步行或骑乘", vis[1])
check("keeps transfer trait", vis[2] == "换乘 2 次", vis[2])
check("keeps detour trait", vis[3] == "明显绕路 1 处（仍会前往）", vis[3])
check("filters 预计时间约 分", Draw.IsEtaCopy("预计时间约 3 分 10 秒") == true)
check("filters 无计时", Draw.IsEtaCopy("部分路段无计时（不虚构飞点或船运时间）") == true)
check("does not filter 绕路", Draw.IsEtaCopy("明显绕路 1 处（仍会前往）") == false)
check("walk line has no ETA words", not line2:find("时间未估", 1, true) and not line2:find("分钟", 1, true), line2)

print("----")
if failed > 0 then
    print("FAILED " .. failed)
    os.exit(1)
else
    print("ALL PASSED")
end
