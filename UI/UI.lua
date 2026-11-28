-- Wayorder: first-slice debug window. Functional, not final art.
-- The UI team owns presentation; this is only enough for in-game acceptance.
local addonName, addon = ...
addon.UI = addon.UI or {}
local UI = addon.UI

local frame
local body

local function EnsureFrame()
    if frame then
        return frame
    end
    local template = BackdropTemplateMixin and "BackdropTemplate" or nil
    frame = CreateFrame("Frame", "WayorderDebugFrame", UIParent, template)
    frame:SetSize(360, 420)
    frame:SetPoint("RIGHT", UIParent, "RIGHT", -40, 0)
    frame:SetFrameStrata("DIALOG")
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
    if frame.SetBackdrop then
        frame:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8x8",
            edgeFile = "Interface\\Buttons\\WHITE8x8",
            edgeSize = 1,
        })
        frame:SetBackdropColor(0, 0, 0, 0.80)
        frame:SetBackdropBorderColor(0.4, 0.6, 0.8, 0.9)
    end

    local title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 12, -10)
    title:SetText("Wayorder 调试")

    local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", 0, 0)
    close:SetScript("OnClick", function()
        frame:Hide()
    end)

    local function MakeButton(text, x, y, click)
        local b = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
        b:SetSize(80, 22)
        b:SetPoint("TOPLEFT", x, y)
        b:SetText(text)
        b:SetScript("OnClick", click)
        return b
    end

    MakeButton("刷新", 12, -36, function()
        addon.Destinations.RefreshQuestStops()
        UI.Refresh()
    end)
    MakeButton("请求路线", 98, -36, function()
        addon.RouteData.RequestRoute()
        UI.Refresh()
    end)
    MakeButton("设路点", 184, -36, function()
        addon.Waypoints.SetToStop(addon.Destinations.GetFocus())
        UI.Refresh()
    end)
    MakeButton("清除路点", 270, -36, function()
        addon.Waypoints.Clear()
        UI.Refresh()
    end)

    body = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    body:SetPoint("TOPLEFT", 12, -66)
    body:SetPoint("BOTTOMRIGHT", -12, 12)
    body:SetJustifyH("LEFT")
    body:SetJustifyV("TOP")
    if body.SetWordWrap then
        body:SetWordWrap(true)
    end

    frame:Hide()
    return frame
end

local function LinesForState(state)
    local lines = {}
    local function add(s)
        table.insert(lines, s)
    end
    add(string.format("开关：%s    合约：%s", state.enabled and "开" or "关", state.contractVersion))
    add(string.format("停靠点：%d / 默认 %d / 硬顶 %d", state.stopLimit.count, state.stopLimit.defaultLimit, state.stopLimit.hardLimit))
    add("")
    add("目的地选择：")
    if #state.destinations == 0 then
        add("  （空）用 /wayorder list 然后 add <序号>")
    else
        local i
        for i = 1, #state.destinations do
            local d = state.destinations[i]
            local mark = d.isFocus and ">" or " "
            local coord
            if d.hasOfficialCoords then
                coord = string.format(" 地图%d (%.2f, %.2f)", d.mapId or d.uiMapID, d.x, d.y)
            else
                coord = " 无官方坐标"
            end
            add(string.format("%s %d. %s [%s]%s", mark, i, d.label or d.title or "?", d.id or d.stopId, coord))
        end
    end
    add("")
    if state.needsApproximateConfirmation then
        add("9–12 停靠：请先 /wayorder route confirm，或缩到 8 个以内。")
    end
    if state.alternatives and #state.alternatives > 0 then
        add("备选路线（/wayorder pick 1|2|3）：")
        local i
        for i = 1, #state.alternatives do
            local a = state.alternatives[i]
            local mark = a.selected and " [当前]" or ""
            local est = a.totalEstSeconds
            local estText = (est == nil) and "含无法计时路段" or (tostring(math.floor((est or 0) / 60 + 0.5)) .. " 分钟级")
            add(string.format("  %d.%s %s（%s）", i, mark, a.title or "?", estText))
            if a.traits and #a.traits > 0 then
                add("     特点：" .. table.concat(a.traits, "；"))
            end
        end
    end
    local route = state.route
    if not route then
        add("路线：尚未请求。/wayorder route")
    elseif route.status == "ok" or route.ok then
        add("路线状态：ok")
        add("访问顺序：" .. table.concat(state.visitOrder or {}, " -> "))
        if state.stops and #state.stops > 0 then
            local i
            for i = 1, #state.stops do
                local s = state.stops[i]
                add(string.format("  %s %s（%s）", s.statusLabel or s.status, s.label or s.id, s.id))
            end
        end
        local segs = state.segments or {}
        local i, j
        for i = 1, #segs do
            local legs = segs[i].legs or {}
            for j = 1, #legs do
                local leg = legs[j]
                local conf = leg.confidence or segs[i].confidence or ""
                local tag = (conf == "provisional") and " 〔暂定〕" or ""
                add(string.format("  段%d [%s/%s]%s %s", j, leg.mode or "?", conf, tag, leg.instruction or ""))
            end
        end
    else
        add("路线：未完成  原因 " .. tostring(route.reason or route.status or "?"))
        add(route.message or "")
        local missing = route.missingCoords or {}
        local i
        for i = 1, #missing do
            add(string.format("  缺坐标：%s %s", missing[i].stopId, missing[i].title or ""))
        end
    end
    add("")
    add("大地图全程：visitOrder " .. tostring(#(state.worldMapRoute.visitOrder or {})) .. " / segments " .. tostring(#(state.worldMapRoute.segments or {})))
    if state.minimap.currentSegment then
        local cs = state.minimap.currentSegment
        add("小地图当前段：" .. tostring(cs.fromStopId or "?") .. " -> " .. tostring(cs.toStopId or state.minimap.currentStopId or ""))
    else
        add("小地图当前段：尚无规划段（" .. tostring(state.minimap.currentStopId or "无") .. "）")
    end
    add("路点：" .. (state.waypoint.message or (state.waypoint.hasUserWaypoint and "有官方路点" or "无")))
    if state.arrow.visible and state.arrow.deviation then
        add(string.format("箭头：偏离 %.0f°", state.arrow.deviation * 180 / math.pi))
    else
        add("箭头：隐藏（" .. tostring(state.arrow.hiddenReason or "NO_TARGET") .. "）")
    end
    add("偏离不强制拉回：forceReroute=" .. tostring(state.offRoute.forceReroute))
    return table.concat(lines, "\n")
end

function UI.Refresh()
    if not frame or not frame:IsShown() then
        return
    end
    local state = UI.GetDisplayState()
    if body then
        body:SetText(LinesForState(state))
    end
end

function UI.Toggle()
    EnsureFrame()
    if frame:IsShown() then
        frame:Hide()
    else
        frame:Show()
        UI.Refresh()
    end
end

function UI.Show()
    EnsureFrame()
    frame:Show()
    UI.Refresh()
end

addon.Util.Register("DISPLAY_UPDATED", function()
    UI.Refresh()
end)
