-- Wayorder: slash commands, events, and enable toggle. Loads last.
-- The only registered slash command is /wayorder (no short alias).
local addonName, addon = ...
local L = addon.L
local Util = addon.Util

local enabled = true

-- Chat hint: tell the player to open the flight master's taxi map so
-- opened flight points can be recorded. At most once per login/load.
local taxiDiscoveryHintPrinted = false

local function PrintTaxiDiscoveryHint()
    if taxiDiscoveryHintPrinted then
        return
    end
    taxiDiscoveryHintPrinted = true
    if L and L.TAXI_DISCOVERY_HINT then
        Util.Print(L.TAXI_DISCOVERY_HINT)
    end
end

function addon.GetEnabled()
    return enabled
end

function addon.SetEnabled(value, opts)
    opts = opts or {}
    enabled = not not value
    if WayorderDB then
        WayorderDB.enabled = enabled
    end
    if enabled then
        if addon.UI and addon.UI.ResetArrivalState then
            addon.UI.ResetArrivalState()
        end
        addon.Waypoints.SetToCurrentSegment()
        if not opts.silent then
            Util.Print(L.ENABLED)
        end
    else
        addon.Waypoints.ClearIfOwned()
        if not opts.silent then
            Util.Print(L.DISABLED)
        end
    end
    Util.Notify("DISPLAY_UPDATED")
end

local function PrintQuestList(includeProgress)
    local list
    if includeProgress then
        list = addon.QuestLog.Enumerate()
    else
        list = addon.QuestLog.GetTurnIns()
    end
    addon.QuestLog.SetLastList(list)
    if #list == 0 then
        if includeProgress then
            Util.Print(L.NO_QUESTS)
        else
            Util.Print(L.NO_TURNINS)
        end
        return
    end
    Util.Print(includeProgress and L.QUEST_LIST_ALL or L.QUEST_LIST_TURNINS)
    local i
    for i = 1, #list do
        local e = list[i]
        local flag = e.isTurnIn and L.QUEST_FLAG_TURNIN or L.QUEST_FLAG_PROGRESS
        local coord
        if e.hasOfficialCoords then
            coord = string.format("路点 地图%d (%.2f, %.2f)", e.uiMapID, e.x, e.y)
        else
            coord = Util.FormatCoords(e)
        end
        Util.Print(string.format("  %d. [%d] %s（%s，%s）", i, e.questID, e.title, flag, coord))
    end
    Util.Print(L.QUEST_LIST_ADD_HINT)
end

local function PrintStops()
    local stops = addon.Destinations.GetStops()
    if #stops == 0 then
        Util.Print(L.NO_STOPS)
        return
    end
    local focus = addon.Destinations.GetFocusIndex()
    Util.Print(string.format("已选停靠点 %d（默认上限 %d，硬顶 %d）：", #stops, addon.SOFT_STOP_LIMIT, addon.HARD_STOP_LIMIT))
    local i
    for i = 1, #stops do
        local s = stops[i]
        local mark = (i == focus) and ">" or " "
        local coord = Util.FormatCoords(s)
        Util.Print(string.format("%s %d. %s [%s] %s", mark, i, s.label or s.title or "?", s.id or s.stopId, coord))
    end
end

local function ReportAdd(ok, reason, stop)
    if ok then
        Util.Print(L.ADDED, stop and (stop.label or stop.title or stop.id or stop.stopId) or "")
        if reason == "SOFT_LIMIT" then
            Util.Print(L.SOFT_LIMIT)
        end
        PrintStops()
        return
    end
    if reason == "ALREADY" then
        Util.Print(L.ALREADY)
    elseif reason == "HARD_LIMIT" then
        Util.Print(L.HARD_LIMIT)
    elseif reason == "NO_COORDS" then
        Util.Print(L.NO_COORDS)
    else
        Util.Print(L.NOT_FOUND)
    end
end

local function FormatTraits(traits)
    local visible = traits
    if addon.UI and addon.UI.Draw and addon.UI.Draw.VisibleTraits then
        visible = addon.UI.Draw.VisibleTraits(traits)
    end
    if type(visible) ~= "table" or #visible == 0 then
        return "无特别标注"
    end
    return table.concat(visible, "；")
end

local function PrintRouteResult(result, heading)
    if not result then
        return
    end
    if heading then
        Util.Print(heading)
    end
    if result.status == "ok" or result.ok then
        if result.visitOrder and #result.visitOrder > 0 then
            Util.Print("访问顺序：" .. table.concat(result.visitOrder, " -> "))
        end
        if result.orderExact == false then
            Util.Print("访问顺序为近似（9–12 停靠）。")
        end
        local segs = result.segments or {}
        local i, j
        for i = 1, #segs do
            local legs = segs[i].legs or {}
            for j = 1, #legs do
                local leg = legs[j]
                local conf = leg.confidence or segs[i].confidence or ""
                local tag = ""
                if conf == "provisional" then
                    tag = " 〔暂定，界面应降低不透明度并标注〕"
                end
                local stay = ""
                if leg.stayAboard then
                    stay = " 〔请留在船上多坐一站〕"
                end
                Util.Print(string.format("  段%d [%s] %s%s%s", j, leg.mode or leg.kind or "?", leg.instruction or leg.detail or "", tag, stay))
            end
        end
        local warns = result.warnings or {}
        local w
        for w = 1, #warns do
            local entry = warns[w]
            local text
            if type(entry) == "table" then
                text = entry.text or entry.message
            else
                text = entry
            end
            if text and tostring(text) ~= "" then
                Util.Print("  提示：" .. tostring(text))
            end
        end
        return
    end
    Util.Print("路线未完成，原因：", result.reason or "?")
    if result.message then
        Util.Print(result.message)
    end
    local missing = result.missingCoords or {}
    local i
    for i = 1, #missing do
        Util.Print(string.format("  缺坐标：%s %s（%s）", missing[i].stopId or "?", missing[i].title or "", missing[i].reason or ""))
    end
end

local function ApplyCurrentWaypoint()
    local ok, reason, result = addon.Waypoints.SetToCurrentSegment()
    if result and result.message then
        Util.Print(result.message)
    end
end

local function PrintBundle(result, bundle)
    if bundle and bundle.needsApproximateConfirmation then
        Util.Print(string.format("当前停靠 %d 个。", bundle.stopCount or addon.Destinations.Count()))
        Util.Print(L.ROUTE_NEED_CONFIRM)
        return
    end
    local alts = bundle and bundle.alternatives or {}
    if #alts == 0 then
        PrintRouteResult(result)
        return
    end
    Util.Print(L.ROUTE_ALTS)
    local i
    for i = 1, #alts do
        local a = alts[i]
        local mark = (a.id == addon.RouteData.GetSelectedId()) and " [当前]" or ""
        Util.Print(string.format("  %d.%s %s", i, mark, a.title or ("方案 " .. i)))
        Util.Print("     特点：" .. FormatTraits(a.traits))
    end
    PrintRouteResult(result, "当前选用路线：")
end

local function PrintRoute(result)
    PrintRouteResult(result)
end

local function DumpIds()
    Util.Print("—— 游戏内回填（请把输出发给路线组）——")
    local pos = Util.GetPlayerMapPosition()
    if pos and pos.uiMapID then
        Util.Print(string.format("当前地图 uiMapID=%s  坐标 x=%.4f y=%.4f", tostring(pos.uiMapID), pos.x or -1, pos.y or -1))
        if C_Map and C_Map.GetMapInfo then
            local info = C_Map.GetMapInfo(pos.uiMapID)
            if info then
                Util.Print(string.format("  名称=%s  mapType=%s  parent=%s", tostring(info.name), tostring(info.mapType), tostring(info.parentMapID)))
                local parent = info.parentMapID
                local guard = 0
                while parent and guard < 8 do
                    guard = guard + 1
                    local pinfo = C_Map.GetMapInfo(parent)
                    if not pinfo then
                        break
                    end
                    Util.Print(string.format("  上级 %s  名称=%s  mapType=%s", tostring(parent), tostring(pinfo.name), tostring(pinfo.mapType)))
                    parent = pinfo.parentMapID
                end
            end
        end
    else
        Util.Print("读不到当前地图或玩家坐标（副本内或机密值限制时会这样）。")
    end
    if GetZonePVPInfo then
        local pvpType, isSub, faction = GetZonePVPInfo()
        Util.Print(string.format("GetZonePVPInfo: type=%s isSubZone=%s faction=%s", tostring(pvpType), tostring(isSub), tostring(faction)))
    else
        Util.Print("GetZonePVPInfo 不存在。")
    end
    Util.Print("player.ruleSet 当前默认 \"normal\"，待确认官方规则集返回值。")
    if C_GameRules and C_GameRules.IsGameRuleActive and Enum and Enum.GameRule then
        -- Only print names that actually exist on Enum.GameRule; do not invent IDs.
        local key, id
        if type(Enum.GameRule) == "table" then
            Util.Print("已探测到 Enum.GameRule（完整键名请对照客户端）。部分键：")
            local printed = 0
            for key, id in pairs(Enum.GameRule) do
                if type(key) == "string" then
                    local active = "?"
                    if type(id) == "number" and C_GameRules.IsGameRuleActive then
                        local ok, value = pcall(C_GameRules.IsGameRuleActive, id)
                        if ok then
                            active = tostring(value)
                        end
                    end
                    Util.Print(string.format("  GameRule %s = %s  active=%s", tostring(key), tostring(id), active))
                    printed = printed + 1
                    if printed >= 40 then
                        Util.Print("  （已截断到 40 条）")
                        break
                    end
                end
            end
        end
    end
    if C_TaxiMap and C_TaxiMap.GetTaxiNodesForMap and pos and pos.uiMapID then
        local nodes = C_TaxiMap.GetTaxiNodesForMap(pos.uiMapID)
        if type(nodes) == "table" and #nodes > 0 then
            Util.Print(string.format("C_TaxiMap.GetTaxiNodesForMap(%s)：%d 个节点", tostring(pos.uiMapID), #nodes))
            local i
            for i = 1, #nodes do
                local n = nodes[i]
                Util.Print(string.format("  nodeID=%s name=%s state=%s faction=%s x=%s y=%s",
                    tostring(n.nodeID or n.NodeID or n.taxiNodeID),
                    tostring(n.name or n.Name),
                    tostring(n.state or n.State),
                    tostring(n.faction or n.Faction or n.factionGroup),
                    tostring(n.position and n.position.x or n.x),
                    tostring(n.position and n.position.y or n.y)))
            end
        else
            Util.Print("C_TaxiMap.GetTaxiNodesForMap 返回空。请在有飞点的地图上再试。")
        end
    else
        Util.Print("当前无法调用 C_TaxiMap.GetTaxiNodesForMap。")
    end
    if C_TaxiMap and C_TaxiMap.GetAllTaxiNodes then
        Util.Print("C_TaxiMap.GetAllTaxiNodes 仅在打开飞行管理员界面时有效，请在飞点处再跑一次本命令。")
        local nodes = C_TaxiMap.GetAllTaxiNodes and C_TaxiMap.GetAllTaxiNodes()
        -- GetAllTaxiNodes may require a map id on some clients; try without, then with current map.
        if type(nodes) ~= "table" and pos and pos.uiMapID then
            local ok, value = pcall(C_TaxiMap.GetAllTaxiNodes, pos.uiMapID)
            if ok then
                nodes = value
            end
        end
        if type(nodes) == "table" and #nodes > 0 then
            Util.Print(string.format("GetAllTaxiNodes：%d 个（飞行管理员界面）", #nodes))
            local i
            for i = 1, #nodes do
                local n = nodes[i]
                Util.Print(string.format("  nodeID=%s name=%s state=%s",
                    tostring(n.nodeID or n.NodeID or n.slotIndex),
                    tostring(n.name or n.Name),
                    tostring(n.state or n.State)))
            end
        end
    end
    Util.Print(string.format("阵营=%s  等级=%s  职业=%s  avoidHostilePlayers=%s  ruleSet=%s",
        tostring(Util.PlayerFaction()),
        tostring(Util.PlayerLevel()),
        tostring(Util.PlayerClassToken()),
        tostring(WayorderDB and WayorderDB.avoidHostilePlayers),
        tostring((WayorderDB and WayorderDB.ruleSet) or "normal")))
    local persisted = addon.Taxi and addon.Taxi.PersistedDiscoveredNodes and addon.Taxi.PersistedDiscoveredNodes() or {}
    Util.Print(string.format("本地已记录已开通飞点 %d 个（仅在飞行管理员处打开飞点图时写入/刷新）", #persisted))
    local i
    for i = 1, #persisted do
        local n = persisted[i]
        Util.Print(string.format("  已开通 name=%s nameCN=%s nodeID=%s map=%s",
            tostring(n.name),
            tostring(n.nameCN),
            tostring(n.nodeID),
            tostring(n.uiMapID)))
        if i >= 40 then
            Util.Print("  （已截断到 40 条）")
            break
        end
    end
    if #persisted == 0 then
        Util.Print("尚无本地记录。请找飞行管理员打开一次飞点图，再跑 /wayorder dumpids 确认。")
    end
    Util.Print("还请在新区域（河湾林地、远霍尔德、火药熔港等）各跑一次 dumpids，记下 uiMapID。")
end

local function PrintStatus()
    Util.Print(string.format("Wayorder %s  开关：%s  合约：%s", addon.Version, enabled and "开" or "关", addon.CONTRACT_VERSION))
    Util.Print(string.format("停靠点 %d / %d（硬顶 %d）  规划器：%s", addon.Destinations.Count(), addon.SOFT_STOP_LIMIT, addon.HARD_STOP_LIMIT, addon.RouteData.HasPlanner() and "已注册" or "未接入"))
    local taxiCount = addon.Taxi and addon.Taxi.CountPersisted and addon.Taxi.CountPersisted() or 0
    Util.Print(string.format("已记录已开通飞点 %d 个（须在飞行管理员处打开飞点图后才会写入；未知视为未开通。详情 /wayorder dumpids）", taxiCount))
    local build, _, _, interface = GetBuildInfo()
    Util.Print(string.format("客户端 %s  接口 %s  项目ID %s", tostring(build), tostring(interface), tostring(WOW_PROJECT_ID)))
    if C_GameRules and C_GameRules.IsGameRuleActive and Enum and Enum.GameRule then
        local names = { "QuestLogSuperTrackingDisabled", "WorldMapTrackingPinDisabled" }
        local i
        for i = 1, #names do
            local id = Enum.GameRule[names[i]]
            if id ~= nil then
                Util.Print("GameRule " .. names[i] .. " = " .. tostring(C_GameRules.IsGameRuleActive(id)))
            end
        end
    end
    PrintStops()
    local last = addon.RouteData.GetLastResult()
    if last then
        PrintRoute(last)
    end
end

local function OnSlash(msg)
    msg = Util.Trim(msg)
    if msg == "" then
        addon.UI.OpenSelector()
        return
    end
    if msg == "help" then
        Util.Print(L.HELP)
        PrintStatus()
        return
    end
    local cmd, rest = msg:match("^(%S+)%s*(.*)$")
    cmd = string.lower(cmd or "")
    rest = Util.Trim(rest)

    if cmd == "list" then
        PrintQuestList(string.lower(rest) == "all")
    elseif cmd == "add" then
        if rest == "" then
            Util.Print(L.USAGE_ADD)
            return
        end
        local entry = addon.QuestLog.ResolveFromToken(rest)
        ReportAdd(addon.Destinations.AddQuestEntry(entry))
    elseif cmd == "addhere" then
        local pos = Util.GetPlayerMapPosition()
        if not pos or pos.x == nil then
            Util.Print(L.NEED_POS)
            return
        end
        ReportAdd(addon.Destinations.AddMapPoint(pos.uiMapID, pos.x, pos.y, "当前位置"))
    elseif cmd == "addpin" then
        local pin = addon.Waypoints.GetCurrentUserPoint()
        if not pin then
            Util.Print(L.NEED_PIN)
            return
        end
        ReportAdd(addon.Destinations.AddMapPoint(pin.uiMapID, pin.x, pin.y, "地图选点"))
    elseif cmd == "remove" then
        if rest == "" then
            Util.Print(L.USAGE_REMOVE)
            return
        end
        local ok = addon.Destinations.Remove(rest)
        if ok then
            Util.Print(L.REMOVED)
            PrintStops()
        else
            Util.Print(L.NOT_FOUND)
        end
    elseif cmd == "stops" then
        PrintStops()
    elseif cmd == "clearstops" then
        addon.Destinations.Clear()
        Util.Print(L.CLEARED_STOPS)
    elseif cmd == "clearall" then
        addon.UI.ClearAll()
        Util.Print(L.CLEARED_ALL)
    elseif cmd == "route" then
        local confirm = string.lower(rest) == "confirm"
        if confirm then
            addon.RouteData.SetAllowApproximate(true)
        end
        local result, bundle = addon.RouteData.RequestRoute({ allowApproximateOrder = confirm or nil })
        PrintBundle(result, bundle)
    elseif cmd == "confirm" then
        addon.RouteData.SetAllowApproximate(true)
        local result, bundle = addon.RouteData.RequestRoute({ allowApproximateOrder = true })
        PrintBundle(result, bundle)
    elseif cmd == "pick" then
        if rest == "" then
            Util.Print(L.USAGE_PICK)
            return
        end
        local chosen = addon.RouteData.Pick(rest)
        if not chosen then
            Util.Print(L.ROUTE_NO_ALTS)
            return
        end
        Util.Print(L.ROUTE_PICKED, chosen.title or chosen.id)
        PrintRouteResult(chosen.result)
        ApplyCurrentWaypoint()
    elseif cmd == "dumpids" then
        DumpIds()
    elseif cmd == "avoidpvp" then
        WayorderDB = WayorderDB or {}
        local v = string.lower(rest)
        if v == "on" or v == "1" or v == "true" then
            WayorderDB.avoidHostilePlayers = true
        elseif v == "off" or v == "0" or v == "false" then
            WayorderDB.avoidHostilePlayers = false
        else
            WayorderDB.avoidHostilePlayers = not WayorderDB.avoidHostilePlayers
        end
        Util.Print("avoidHostilePlayers = " .. tostring(WayorderDB.avoidHostilePlayers) .. "。重新 /wayorder route 后生效。")
    elseif cmd == "set" then
        if rest ~= "" then
            local n = tonumber(rest)
            if not n or not addon.Destinations.SetFocusIndex(n) then
                Util.Print(L.NOT_FOUND)
                return
            end
        end
        local ok, reason, result = addon.Waypoints.SetToStop(addon.Destinations.GetFocus())
        if result and result.message then
            Util.Print(result.message)
        end
    elseif cmd == "clear" then
        addon.Waypoints.Clear()
        Util.Print(L.WAYPOINT_CLEAR)
    elseif cmd == "toggle" then
        addon.SetEnabled(not enabled)
    elseif cmd == "ui" then
        addon.UI.Toggle()
    elseif cmd == "report" then
        if addon.UI.OpenRouteReport then
            addon.UI.OpenRouteReport()
        end
    elseif cmd == "status" then
        PrintStatus()
    else
        Util.Print(L.HELP)
    end
end

local function MaybeReplan(changed)
    if not changed then
        return
    end
    if addon.RouteData and addon.RouteData.GetLastBundle and addon.RouteData.GetLastBundle() then
        addon.RouteData.RequestRoute({})
    end
end

-- Burst QUEST_LOG_UPDATE / QUEST_WATCH_UPDATE / WAYPOINT_UPDATE into one
-- refresh and at most one replan. C_Timer.After(0) runs next frame in-game;
-- ScheduleOnce falls back to a frame OnUpdate or an immediate run in tests.
local questRefreshToken = {}
-- After login the log may flash 0 entries then fill across several events.
-- Unseen saved stops are only cleaned once updates have been quiet for this
-- long (trailing debounce). Seen-then-gone stops are dropped immediately.
local QUEST_LOG_SETTLE_DELAY = 1.5
local questSettleToken = {}

local function FlushQuestLogRefresh()
    local changed = addon.Destinations.RefreshQuestStops()
    MaybeReplan(changed)
end

local function OnQuestLogSettled()
    if addon.QuestLog and addon.QuestLog.MarkStable then
        addon.QuestLog.MarkStable()
    end
    local changed = addon.Destinations.RefreshQuestStops()
    MaybeReplan(changed)
end

local function ScheduleQuestLogRefresh()
    if addon.QuestLog and addon.QuestLog.NoteLogEvent then
        addon.QuestLog.NoteLogEvent()
    elseif addon.QuestLog and addon.QuestLog.Invalidate then
        addon.QuestLog.Invalidate()
    end
    Util.ScheduleOnce(questRefreshToken, 0, FlushQuestLogRefresh)
    -- Keep postponing settle until the post-login log goes quiet. Once
    -- stable, later events do not need another delayed unseen-cleanup.
    if Util.Debounce and addon.QuestLog and addon.QuestLog.IsStable
        and not addon.QuestLog.IsStable() then
        Util.Debounce(questSettleToken, QUEST_LOG_SETTLE_DELAY, OnQuestLogSettled)
    end
end

local function BindQuestieLifecycle()
    if not addon.QuestieCoords then
        return
    end
    addon.QuestieCoords.BindLifecycle({
        refreshStops = function()
            return addon.Destinations.RefreshQuestStops()
        end,
        hasPlan = function()
            return addon.RouteData and addon.RouteData.GetLastBundle and addon.RouteData.GetLastBundle() ~= nil
        end,
        replan = function()
            addon.RouteData.RequestRoute({})
        end,
    })
    addon.QuestieCoords.TryHookReady()
end

SLASH_WAYORDER1 = "/wayorder"
SlashCmdList.WAYORDER = OnSlash

local events = CreateFrame("Frame")
questRefreshToken.frame = events
questSettleToken.frame = events
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("QUEST_LOG_UPDATE")
events:RegisterEvent("QUEST_WATCH_UPDATE")
events:RegisterEvent("WAYPOINT_UPDATE")
events:RegisterEvent("USER_WAYPOINT_UPDATED")
events:RegisterEvent("TAXIMAP_OPENED")
events:RegisterEvent("TAXIMAP_CLOSED")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("ZONE_CHANGED_NEW_AREA")

events:SetScript("OnEvent", function(self, event, arg1)
    if event == "ADDON_LOADED" then
        if arg1 == "Questie" or arg1 == "QuestieDB" then
            BindQuestieLifecycle()
            return
        end
        if arg1 == "Blizzard_WorldMap" then
            if addon.UI and addon.UI.InitWorldMap then
                addon.UI.InitWorldMap()
            end
            return
        end
        if arg1 ~= addonName then
            return
        end
        WayorderDB = WayorderDB or {}
        if WayorderDB.enabled == nil then
            WayorderDB.enabled = true
        end
        enabled = not not WayorderDB.enabled
        addon.Destinations.Restore()
        BindQuestieLifecycle()
        -- Mid-session load or /reload may already be logged in here.
        -- The once-flag prevents a second print if PLAYER_LOGIN also fires.
        if IsLoggedIn and IsLoggedIn() then
            PrintTaxiDiscoveryHint()
        end
    elseif event == "PLAYER_LOGIN" then
        addon.Destinations.RefreshQuestStops()
        BindQuestieLifecycle()
        if addon.UI and addon.UI.Init then
            addon.UI.Init()
        end
        Util.Print(string.format(L.LOADED, addon.Version))
        PrintTaxiDiscoveryHint()
    elseif event == "QUEST_LOG_UPDATE" or event == "QUEST_WATCH_UPDATE" or event == "WAYPOINT_UPDATE" then
        ScheduleQuestLogRefresh()
    elseif event == "USER_WAYPOINT_UPDATED" then
        addon.Waypoints.OnUserWaypointUpdated()
        Util.Notify("DISPLAY_UPDATED")
    elseif event == "TAXIMAP_OPENED" then
        addon.Taxi.OnTaximapOpened(arg1)
    elseif event == "TAXIMAP_CLOSED" then
        addon.Taxi.OnTaximapClosed()
    elseif event == "PLAYER_ENTERING_WORLD" or event == "ZONE_CHANGED_NEW_AREA" then
        if addon.Taxi and addon.Taxi.RefreshDiscovery then
            addon.Taxi.RefreshDiscovery()
        end
        Util.Notify("DISPLAY_UPDATED")
    end
end)
