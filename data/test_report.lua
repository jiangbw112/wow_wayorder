-- Offline tests for route-planning error reports (Lua 5.1). No WoW client.
local addon = {
    Name = "Wayorder",
    Version = "0.1.4-test",
    UI = {},
    L = {},
    Destinations = {},
    Taxi = {},
    RouteData = {},
    Util = {},
    CONTRACT_VERSION = "0.1",
}
Wayorder = addon
WayorderDB = {}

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

-- Minimal locale used by report + Draw helpers.
addon.L.UI_INSTRUCTION_WALK = "步行到目的地"
addon.L.UI_INSTRUCTION_RIDE = "骑乘前往目的地"
addon.L.UI_INSTRUCTION_FLIGHT = "前往飞点"
addon.L.UI_INSTRUCTION_BOAT = "乘船"
addon.L.UI_INSTRUCTION_HEARTH = "建议使用炉石回到绑定点（请自行确认炉石可用；插件不会代替你使用）"
addon.L.UI_LEG_CURRENT = "当前"
addon.L.UI_PROVISIONAL = "暂定"
addon.L.UI_MODE_WALK = "步行"
addon.L.UI_MODE_RIDE = "骑乘"
addon.L.UI_MODE_FLIGHT = "飞行"
addon.L.UI_MODE_BOAT = "乘船"
addon.L.UI_MODE_HEARTH = "炉石"
addon.L.UI_REPORT_HINT = "请到 https://github.com/jiangbw112/wow_wayorder/issues 新建 issue，把下面全文贴进去。"
addon.L.UI_REPORT_PRIVACY = "报告含坐标和已开通飞点，不含角色名、账号、服务器名。"

loadAddon("Core/Util.lua")
loadAddon("UI/Draw.lua")
loadAddon("UI/Report.lua")

local failed = 0
local function check(name, cond, detail)
    if cond then
        print("OK  " .. name)
    else
        failed = failed + 1
        print("FAIL  " .. name .. "  " .. tostring(detail))
    end
end

local function has(text, needle)
    return type(text) == "string" and text:find(needle, 1, true) ~= nil
end

-- Official-like stubs. Report must use IsReadable and must not invent coords.
function addon.Util.IsReadable(value)
    return value ~= nil and value ~= "SECRET"
end
function addon.Util.IsReadableTable(value)
    return type(value) == "table"
end
function addon.Util.HasReadableCoords(entry)
    return addon.Util.IsReadable(entry and (entry.mapId or entry.uiMapID))
        and addon.Util.IsReadable(entry.x) and addon.Util.IsReadable(entry.y)
end

local UI = addon.UI
local ISSUES = "https://github.com/jiangbw112/wow_wayorder/issues"

local okStops = {
    {
        id = "quest:123",
        source = "quest_turnin",
        label = "西部荒野的任务",
        questId = 123,
        mapId = 1436,
        x = 0.2500,
        y = 0.5000,
        coordSource = "official",
    },
    {
        id = "map:1",
        source = "user",
        label = "当前位置",
        mapId = 1429,
        x = 0.4400,
        y = 0.6600,
        coordSource = "user",
    },
}

local okLegs = {
    {
        mode = "walk",
        instruction = "步行前往哨塔",
        confidence = "client",
        estSeconds = 90,
        from = { label = "当前位置", mapId = 1429, x = 0.44, y = 0.66 },
        to = { label = "哨塔", mapId = 1429, x = 0.50, y = 0.70 },
    },
    {
        mode = "flight",
        instruction = "在暴风城乘飞往铁炉堡",
        confidence = "provisional",
        estSeconds = nil,
        from = { label = "暴风城", mapId = 1453, x = 0.70, y = 0.15 },
        to = { label = "铁炉堡", mapId = 1455, x = 0.55, y = 0.48 },
    },
}
local segs = {
    { fromStopId = "map:1", toStopId = "quest:123", legs = { okLegs[1] } },
    { fromStopId = "quest:123", toStopId = "fp:if", isDetour = false, legs = { okLegs[2] } },
}

local okState = {
    status = "ok",
    selectedId = "alt1",
    selectedTitle = "最快",
    visitOrder = { "map:1", "quest:123" },
    segments = segs,
    worldMapRoute = { segments = segs },
    minimap = { currentSegment = segs[1] },
    alternatives = {
        {
            id = "alt1",
            title = "最快",
            selected = true,
            totalEstSeconds = 240,
            traits = { "预计时间约 4 分钟", "主要交通：步行或飞行", "换乘 1 次" },
        },
        {
            id = "alt2",
            title = "少换乘",
            totalEstSeconds = 300,
            traits = { "部分路段无计时（不虚构飞点或船运时间）", "主要交通：步行" },
        },
    },
    hearth = { considered = true, used = false, bindLocation = "狮王旅店", cooldown = "ready", reason = "not_better" },
    route = { status = "ok", hearth = { considered = true, used = false, bindLocation = "狮王旅店", cooldown = "ready" } },
}

local okText, okMeta = UI.BuildRouteReport({
    note = "铁炉堡这段飞点感觉不对",
    now = "2026-11-29 14:00:00",
    version = "0.1.4",
    interface = "16001",
    player = { faction = "alliance", level = 30, uiMapID = 1429, x = 0.4412, y = 0.6623, zone = "Elwynn Forest" },
    hearth = { bindLocation = "狮王旅店", known = true, ready = true },
    stops = okStops,
    visitOrder = okState.visitOrder,
    discoveredTaxi = {
        { name = "Stormwind", nameCN = "暴风城", uiMapID = 1453 },
        { name = "Ironforge", nameCN = "铁炉堡", uiMapID = 1455 },
    },
    flags = { avoidHostilePlayers = true, allowApproximateOrder = false, enabled = true },
    state = okState,
})

check("ok report is a string", type(okText) == "string" and #okText > 50, type(okText))
check("ok meta has time", okMeta and okMeta.time == "2026-11-29 14:00:00", okMeta and okMeta.time)
check("contains issues url", has(okText, ISSUES), okText:sub(1, 200))
check("contains privacy line", has(okText, "不含角色名、账号、服务器名"), okText)
check("plugin version", has(okText, "版本：0.1.4"), okText)
check("interface", has(okText, "TOC Interface：16001"), okText)
check("timestamp", has(okText, "2026-11-29 14:00:00"), okText)
check("player faction", has(okText, "阵营：alliance"), okText)
check("player level", has(okText, "等级：30"), okText)
check("player map", has(okText, "uiMapID：1429"), okText)
check("player coords", has(okText, "0.4412") and has(okText, "0.6623"), okText)
check("player zone", has(okText, "Elwynn Forest"), okText)
check("hearth bind", has(okText, "狮王旅店"), okText)
check("hearth known", has(okText, "冷却是否已知：是"), okText)
check("hearth ready", has(okText, "是否就绪：是"), okText)
check("stops header count", has(okText, "[停靠点] 共 2 个"), okText)
check("stop quest fields", has(okText, "id=quest:123") and has(okText, "questId=123") and has(okText, "source=quest_turnin"), okText)
check("stop current location source", has(okText, "来源=当前位置") and has(okText, "id=map:1"), okText)
check("visitOrder", has(okText, "visitOrder：map:1 -> quest:123"), okText)
check("taxi count", has(okText, "[已开通飞点] 共 2 个"), okText)
check("taxi names not just ids", has(okText, "name=Stormwind") and has(okText, "nameCN=暴风城") and has(okText, "uiMapID=1453"), okText)
check("avoidHostilePlayers", has(okText, "avoidHostilePlayers：true"), okText)
check("selected title", has(okText, "标题：最快"), okText)
check("alt listed", has(okText, "少换乘") and has(okText, "[备选路线] 共 2 条"), okText)
check("traits kept non-eta", has(okText, "主要交通：步行或飞行") and has(okText, "换乘 1 次"), okText)
check("eta traits stripped", not has(okText, "预计时间") and not has(okText, "部分路段无计时") and not has(okText, "时间未估"), okText)
check("no formatted estSeconds", not has(okText, "约 4 分钟") and not has(okText, "全程约") and not has(okText, "不足 1 分钟") and not has(okText, "totalEstSeconds"), okText)
check("leg walk text", has(okText, "步行") and has(okText, "步行前往哨塔"), okText)
check("leg from/to coords", has(okText, "哨塔") and has(okText, "mapId=1429"), okText)
check("leg provisional visible", has(okText, "暂定") and has(okText, "confidence=provisional"), okText)
check("player note", has(okText, "铁炉堡这段飞点感觉不对"), okText)
check("no character name key", not has(okText, "角色名") or has(okText, "不含角色名"), true)
check("no planted character name", not has(okText, "Thrall") and not has(okText, "测试角色"), okText)
check("no account", not has(okText, "Account") and not has(okText, "账号："), okText)
check("no realm field", not has(okText, "服务器") or has(okText, "不含") and has(okText, "服务器名"), has(okText, "服务器"))

-- Failed plan still produces a complete report.
local failState = {
    status = "infeasible",
    visitOrder = {},
    segments = {},
    alternatives = {},
    route = {
        status = "infeasible",
        reason = "NO_PATH",
        infeasibleReason = "NO_PATH",
        message = "这条路线不可行：对岸没有已核实的港口。",
    },
}
local failText = UI.BuildRouteReport({
    now = "2026-11-29 14:01:00",
    version = "0.1.4",
    interface = "16001",
    player = { faction = "horde", level = 12, uiMapID = 1411, x = 0.1, y = 0.2, zone = "Durotar" },
    hearth = { bindLocation = "剃刀岭", known = false, ready = nil },
    stops = { okStops[1] },
    discoveredTaxi = {},
    flags = { avoidHostilePlayers = false, enabled = true },
    state = failState,
})
check("fail has issues url", has(failText, ISSUES), failText:sub(1, 180))
check("fail has all section headers",
    has(failText, "[插件]") and has(failText, "[玩家]") and has(failText, "[炉石]")
        and has(failText, "[规划开关]") and has(failText, "[停靠点]")
        and has(failText, "[已开通飞点]") and has(failText, "[选用路线]")
        and has(failText, "[备选路线]") and has(failText, "[完整路段]")
        and has(failText, "[玩家备注]"),
    failText)
check("fail reason", has(failText, "失败原因：NO_PATH"), failText)
check("fail message", has(failText, "对岸没有已核实的港口"), failText)
check("fail status", has(failText, "状态：infeasible"), failText)
check("fail hearth unknown cd", has(failText, "冷却是否已知：否") and has(failText, "是否就绪：未知"), failText)
check("fail empty taxi still counted", has(failText, "[已开通飞点] 共 0 个"), failText)
check("fail no eta placeholder", not has(failText, "时间未估") and not has(failText, "预计时间"), failText)

-- Empty stops must not crash and must still have every section.
local emptyText, emptyMeta = UI.BuildRouteReport({
    now = "2026-11-29 14:02:00",
    version = "0.1.4",
    interface = "16001",
    player = { faction = nil, level = nil, uiMapID = nil },
    hearth = {},
    stops = {},
    discoveredTaxi = {},
    flags = {},
    state = {},
})
check("empty did not crash", type(emptyText) == "string" and #emptyText > 50, type(emptyText))
check("empty has issues url", has(emptyText, ISSUES), emptyText:sub(1, 180))
check("empty has all section headers",
    has(emptyText, "[插件]") and has(emptyText, "[玩家]") and has(emptyText, "[炉石]")
        and has(emptyText, "[规划开关]") and has(emptyText, "[停靠点] 共 0 个")
        and has(emptyText, "[已开通飞点] 共 0 个") and has(emptyText, "[选用路线]")
        and has(emptyText, "[备选路线]") and has(emptyText, "[完整路段]")
        and has(emptyText, "visitOrder：（无）") and has(emptyText, "[玩家备注]"),
    emptyText)
check("empty unreadables are explicit", has(emptyText, "阵营：未读到") and has(emptyText, "坐标：未读到（不编造）"), emptyText)
check("empty no invented coords", not has(emptyText, "0.0000, 0.0000"), emptyText)
check("empty no character/account/realm fields", not has(emptyText, "UnitName") and not has(emptyText, "GetRealmName") and not has(emptyText, "账号："), emptyText)

-- lastReport save/load
local saved = UI.SaveLastReport(okText, okMeta)
check("saves lastReport text", WayorderDB.lastReport and WayorderDB.lastReport.text == okText, saved and saved.time)
check("GetLastReport returns it", UI.GetLastReport() and UI.GetLastReport().text == okText)
check("lastReport has time", WayorderDB.lastReport.time == "2026-11-29 14:00:00")

-- Unreadable / secret coords must not be written as numbers.
local secretText = UI.BuildRouteReport({
    now = "2026-11-29 14:03:00",
    version = "0.1.4",
    interface = "16001",
    player = { faction = "alliance", level = 20, uiMapID = 1429, x = "SECRET", y = "SECRET", zone = "Elwynn Forest" },
    hearth = { bindLocation = "SECRET", known = false },
    stops = {
        { id = "quest:9", source = "quest_turnin", label = "秘密任务", questId = 9, mapId = 1429, x = "SECRET", y = "SECRET", coordSource = "official" },
    },
    discoveredTaxi = { { name = "SECRET", nameCN = "暴风城", uiMapID = "SECRET" } },
    flags = { avoidHostilePlayers = false },
    state = { status = "ok", visitOrder = { "quest:9" }, segments = {}, alternatives = {} },
})
check("secret player coords omitted", has(secretText, "坐标：未读到（不编造）") and not has(secretText, "x=SECRET"), secretText)
check("secret stop coords omitted", has(secretText, "坐标=缺坐标"), secretText)
check("secret bind omitted", has(secretText, "绑定点：未读到"), secretText)
check("secret taxi name omitted", has(secretText, "name=（无名称）") or not has(secretText, "name=SECRET"), secretText)

-- Source scan: report module must not call identity APIs.
local src
do
    local f = io.open("UI/Report.lua", "r") or io.open("../UI/Report.lua", "r")
    src = f:read("*a")
    f:close()
end
local banned = { "UnitName", "GetUnitName", "UnitFullName", "GetRealmName", "GetNormalizedRealmName", "GetRealmID", "BNGet", "GetAccount", "C_CopyToClipboard", "UseItem", "UseAction", "TakeTaxiNode", "MoveForwardStart", "InteractUnit" }
local b
for b = 1, #banned do
    check("source avoids " .. banned[b], not has(src, banned[b]), banned[b])
end

print("----")
if failed > 0 then
    print("FAILED " .. failed)
    os.exit(1)
else
    print("ALL PASSED")
end
