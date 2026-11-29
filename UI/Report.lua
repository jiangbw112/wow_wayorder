-- Wayorder: route-planning error report for GitHub Issues.
-- Display-only: builds a copyable text snapshot. No HTTP, no auto-upload,
-- and no item-use, taxi-click, or movement APIs. Never records character name,
-- account, or realm.
local addonName, addon = ...
addon.UI = addon.UI or {}
local UI = addon.UI
local L = addon.L

local ISSUES_URL = "https://github.com/jiangbw112/wow_wayorder/issues"

local dialog
local noteBox
local bodyBox
local scroll

local SOURCE_LABEL = {
    quest_turnin = "任务（待交）",
    quest_objective = "任务（进行中）",
    user = "自定义",
    map_point = "地图点",
}

local function Util()
    return addon.Util
end

local function Readable(value)
    local U = Util()
    if not U or not U.IsReadable then
        return value ~= nil
    end
    return U.IsReadable(value)
end

local function ReadableTable(value)
    local U = Util()
    if not U or not U.IsReadableTable then
        return type(value) == "table"
    end
    return U.IsReadableTable(value)
end

local function SafeText(value)
    if not Readable(value) then
        return nil
    end
    local typ = type(value)
    if typ == "string" or typ == "number" or typ == "boolean" then
        return value
    end
    return nil
end

local function SafeNumber(value)
    if not Readable(value) or type(value) ~= "number" then
        return nil
    end
    return value
end

local function FmtCoord(value)
    local n = SafeNumber(value)
    if n == nil then
        return nil
    end
    return string.format("%.4f", n)
end

local function NowText(override)
    if type(override) == "string" and override ~= "" then
        return override
    end
    if date then
        local ok, text = pcall(date, "%Y-%m-%d %H:%M:%S")
        if ok and type(text) == "string" and Readable(text) then
            return text
        end
    end
    if os and os.date then
        local ok, text = pcall(os.date, "%Y-%m-%d %H:%M:%S")
        if ok and type(text) == "string" then
            return text
        end
    end
    return "未知"
end

local function Meta(field)
    if not GetAddOnMetadata then
        return nil
    end
    local name = addon.Name or "Wayorder"
    local ok, value = pcall(GetAddOnMetadata, name, field)
    if ok and Readable(value) and value ~= "" then
        return value
    end
    return nil
end

local function Line(lines, text)
    lines[#lines + 1] = text or ""
end

local function PlaceLabel(place)
    if type(place) ~= "table" then
        return "（无）"
    end
    local label = SafeText(place.label or place.name or place.nameCN or place.id)
    local mapId = SafeNumber(place.mapId or place.uiMapID)
    local x = FmtCoord(place.x)
    local y = FmtCoord(place.y)
    local parts = {}
    if label then
        parts[#parts + 1] = tostring(label)
    end
    if mapId then
        parts[#parts + 1] = "mapId=" .. tostring(mapId)
    end
    if x and y then
        parts[#parts + 1] = "(" .. x .. ", " .. y .. ")"
    elseif not x and not y then
        parts[#parts + 1] = "缺坐标"
    else
        parts[#parts + 1] = "坐标不可读"
    end
    if #parts == 0 then
        return "（无）"
    end
    return table.concat(parts, " ")
end

local function SourceLabel(stop)
    local source = stop and (stop.source or stop.kind)
    local raw = SafeText(source)
    local label = SOURCE_LABEL[raw or ""] or raw or "未知"
    local title = stop and SafeText(stop.label or stop.title)
    if title == "当前位置" then
        return "当前位置"
    end
    if title == "地图选点" then
        return "地图选点"
    end
    return label
end

local function CollectPlayer(opts)
    opts = opts or {}
    if opts.player then
        return opts.player
    end
    local U = Util()
    local player = {}
    if U and U.PlayerFaction then
        player.faction = U.PlayerFaction()
    end
    if U and U.PlayerLevel then
        player.level = U.PlayerLevel()
    end
    local pos = U and U.GetPlayerMapPosition and U.GetPlayerMapPosition()
    if type(pos) == "table" then
        player.uiMapID = SafeNumber(pos.uiMapID or pos.mapId)
        player.x = SafeNumber(pos.x)
        player.y = SafeNumber(pos.y)
    end
    if player.uiMapID and C_Map and C_Map.GetMapInfo then
        local ok, info = pcall(C_Map.GetMapInfo, player.uiMapID)
        if ok and ReadableTable(info) then
            player.zone = SafeText(info.name)
        end
    end
    return player
end

local function CollectHearth(opts, state)
    if opts and opts.hearth then
        return opts.hearth
    end
    local hearth = {}
    local U = Util()
    if U and U.BindLocation then
        hearth.bindLocation = U.BindLocation()
    end
    if U and U.HearthCooldown then
        local known, ready = U.HearthCooldown()
        hearth.known = not not known
        if known then
            hearth.ready = not not ready
        else
            hearth.ready = nil
        end
    end
    -- Planner summary, if any, is extra context and must not invent coords.
    local summary = (state and UI.Draw and UI.Draw.HearthFromState and UI.Draw.HearthFromState(state))
        or (state and state.hearth)
        or (state and state.route and state.route.hearth)
    if type(summary) == "table" then
        hearth.used = summary.used
        hearth.considered = summary.considered
        hearth.reason = SafeText(summary.reason)
        if not hearth.bindLocation then
            hearth.bindLocation = SafeText(summary.bindLocation)
        end
        if summary.cooldown == "ready" or summary.cooldown == "not_ready" or summary.cooldown == "unknown" then
            hearth.cooldown = summary.cooldown
        end
    end
    return hearth
end

local function CollectStops(opts)
    if opts and opts.stops then
        return opts.stops
    end
    if addon.Destinations and addon.Destinations.GetStops then
        return addon.Destinations.GetStops() or {}
    end
    return {}
end

local function CollectTaxi(opts)
    if opts and opts.discoveredTaxi then
        return opts.discoveredTaxi
    end
    if addon.Taxi and addon.Taxi.PersistedDiscoveredNodes then
        return addon.Taxi.PersistedDiscoveredNodes() or {}
    end
    return {}
end

local function CollectFlags(opts)
    if opts and opts.flags then
        return opts.flags
    end
    local flags = {}
    local db = _G.WayorderDB
    if type(db) == "table" then
        flags.avoidHostilePlayers = db.avoidHostilePlayers
    end
    if addon.GetEnabled then
        flags.enabled = not not addon.GetEnabled()
    end
    if addon.RouteData and addon.RouteData.GetAllowApproximate then
        flags.allowApproximateOrder = not not addon.RouteData.GetAllowApproximate()
    elseif addon.RouteData and addon.RouteData.allowApproximate then
        flags.allowApproximateOrder = not not addon.RouteData.allowApproximate
    end
    return flags
end

local function VisibleTraits(traits)
    if UI.Draw and UI.Draw.VisibleTraits then
        return UI.Draw.VisibleTraits(traits)
    end
    return traits or {}
end

-- Never format estSeconds / totalEstSeconds or write "时间未估".
local function FormatLegForReport(index, entry)
    local leg = (entry and entry.leg) or entry
    if not leg then
        return tostring(index) .. ". （空路段）"
    end
    local bits = { tostring(index) .. "." }
    if entry and entry.isCurrent and L and L.UI_LEG_CURRENT then
        bits[#bits + 1] = L.UI_LEG_CURRENT
    end
    if UI.Draw and UI.Draw.ModeLabel then
        local mode = UI.Draw.ModeLabel(leg.mode)
        if mode and mode ~= "" then
            bits[#bits + 1] = mode
        end
    elseif SafeText(leg.mode) then
        bits[#bits + 1] = tostring(leg.mode)
    end
    bits[#bits + 1] = "从 " .. PlaceLabel(leg.from)
    bits[#bits + 1] = "到 " .. PlaceLabel(leg.to)
    local conf = SafeText(leg.confidence or (entry and entry.segment and entry.segment.confidence))
    if conf then
        bits[#bits + 1] = "confidence=" .. tostring(conf)
        if conf == "provisional" then
            bits[#bits + 1] = (L and L.UI_PROVISIONAL) or "暂定"
        end
    end
    if UI.Draw and UI.Draw.InstructionForLeg then
        local inst = UI.Draw.InstructionForLeg(leg)
        if inst and inst ~= "" then
            bits[#bits + 1] = inst
        end
    elseif SafeText(leg.instruction) then
        bits[#bits + 1] = tostring(leg.instruction)
    end
    return table.concat(bits, "  ")
end

function UI.IssuesUrl()
    return ISSUES_URL
end

-- opts: note, now, version, interface, player, hearth, stops, discoveredTaxi,
-- flags, state. Missing fields are collected from live official APIs.
function UI.BuildRouteReport(opts)
    opts = opts or {}
    local state = opts.state
    if not state and UI.GetDisplayState then
        state = UI.GetDisplayState()
    end
    state = state or {}

    local lines = {}
    Line(lines, "=== 路书 规划反馈 ===")
    Line(lines, (L and L.UI_REPORT_HINT) or ("请到 " .. ISSUES_URL .. " 新建 issue，把下面全文贴进去。"))
    Line(lines, (L and L.UI_REPORT_PRIVACY) or "报告含坐标和已开通飞点，不含角色名、账号、服务器名。")
    Line(lines, "")

    Line(lines, "[插件]")
    local tocVersion = opts.version or Meta("Version") or addon.Version or "未知"
    local coreVersion = addon.Version
    Line(lines, "版本：" .. tostring(tocVersion))
    if coreVersion and tostring(coreVersion) ~= tostring(tocVersion) then
        Line(lines, "内部版本：" .. tostring(coreVersion))
    end
    Line(lines, "TOC Interface：" .. tostring(opts.interface or Meta("Interface") or "16001"))
    Line(lines, "时间：" .. NowText(opts.now))
    Line(lines, "")

    local player = CollectPlayer(opts)
    Line(lines, "[玩家]")
    Line(lines, "阵营：" .. (SafeText(player.faction) and tostring(player.faction) or "未读到"))
    Line(lines, "等级：" .. (SafeNumber(player.level) and tostring(player.level) or "未读到"))
    Line(lines, "uiMapID：" .. (SafeNumber(player.uiMapID or player.mapId) and tostring(player.uiMapID or player.mapId) or "未读到"))
    local px, py = FmtCoord(player.x), FmtCoord(player.y)
    if px and py then
        Line(lines, "坐标：" .. px .. ", " .. py)
    else
        Line(lines, "坐标：未读到（不编造）")
    end
    Line(lines, "区名：" .. (SafeText(player.zone) and tostring(player.zone) or "未读到"))
    Line(lines, "")

    local hearth = CollectHearth(opts, state)
    Line(lines, "[炉石]")
    Line(lines, "绑定点：" .. (SafeText(hearth.bindLocation) and tostring(hearth.bindLocation) or "未读到"))
    local known = hearth.known
    if known == nil and hearth.cooldown then
        known = hearth.cooldown ~= "unknown"
    end
    if known == true then
        Line(lines, "冷却是否已知：是")
    elseif known == false then
        Line(lines, "冷却是否已知：否")
    else
        Line(lines, "冷却是否已知：未知")
    end
    local ready
    if hearth.ready ~= nil then
        ready = hearth.ready
    elseif hearth.cooldown == "ready" then
        ready = true
    elseif hearth.cooldown == "not_ready" then
        ready = false
    end
    if ready == true then
        Line(lines, "是否就绪：是")
    elseif ready == false then
        Line(lines, "是否就绪：否")
    else
        Line(lines, "是否就绪：未知")
    end
    if hearth.used then
        Line(lines, "当前路线是否建议使用炉石：是（只做建议，不会代替使用）")
    elseif hearth.considered then
        Line(lines, "当前路线是否建议使用炉石：否")
    end
    if SafeText(hearth.reason) then
        Line(lines, "规划说明：" .. tostring(hearth.reason))
    end
    Line(lines, "")

    local flags = CollectFlags(opts)
    Line(lines, "[规划开关]")
    local avoid = flags.avoidHostilePlayers
    if avoid == nil then
        Line(lines, "avoidHostilePlayers：未设置")
    else
        Line(lines, "avoidHostilePlayers：" .. tostring(not not avoid))
    end
    if flags.allowApproximateOrder == nil then
        Line(lines, "allowApproximateOrder：未设置")
    else
        Line(lines, "allowApproximateOrder：" .. tostring(not not flags.allowApproximateOrder))
    end
    if flags.enabled == nil then
        Line(lines, "图层显示：未知")
    else
        Line(lines, "图层显示：" .. (flags.enabled and "开" or "关"))
    end
    Line(lines, "")

    local stops = CollectStops(opts)
    Line(lines, "[停靠点] 共 " .. tostring(#stops) .. " 个（按玩家勾选顺序）")
    if #stops == 0 then
        Line(lines, "（无停靠点）")
    else
        local i
        for i = 1, #stops do
            local s = stops[i] or {}
            local bits = { tostring(i) .. "." }
            bits[#bits + 1] = "id=" .. tostring(SafeText(s.id or s.stopId) or "（无）")
            bits[#bits + 1] = "来源=" .. SourceLabel(s)
            if SafeText(s.source or s.kind) then
                bits[#bits + 1] = "source=" .. tostring(s.source or s.kind)
            end
            bits[#bits + 1] = "标题=" .. tostring(SafeText(s.label or s.title) or "（无）")
            local qid = SafeNumber(s.questId or s.questID)
            bits[#bits + 1] = "questId=" .. (qid and tostring(qid) or "（无）")
            local mapId = SafeNumber(s.mapId or s.uiMapID)
            bits[#bits + 1] = "mapId=" .. (mapId and tostring(mapId) or "（无）")
            local U = Util()
            if U and U.HasReadableCoords and U.HasReadableCoords(s) then
                bits[#bits + 1] = "坐标=" .. (FmtCoord(s.x) or "?") .. ", " .. (FmtCoord(s.y) or "?")
            else
                bits[#bits + 1] = "坐标=缺坐标"
            end
            bits[#bits + 1] = "坐标来源=" .. tostring(SafeText(s.coordSource) or "（无）")
            Line(lines, table.concat(bits, "  "))
        end
    end
    local visitOrder = state.visitOrder
    if type(visitOrder) ~= "table" then
        visitOrder = {}
    end
    if #visitOrder == 0 then
        Line(lines, "visitOrder：（无）")
    else
        Line(lines, "visitOrder：" .. table.concat(visitOrder, " -> "))
    end
    Line(lines, "")

    local taxis = CollectTaxi(opts)
    Line(lines, "[已开通飞点] 共 " .. tostring(#taxis) .. " 个（本地记录，含名称；未知视为未开通）")
    if #taxis == 0 then
        Line(lines, "（无已记录飞点。请先找飞行管理员打开一次飞点图。）")
    else
        local i
        for i = 1, #taxis do
            local n = taxis[i] or {}
            local name = SafeText(n.name) or "（无名称）"
            local nameCN = SafeText(n.nameCN) or "（无）"
            local mapId = SafeNumber(n.uiMapID or n.mapId)
            local bits = { "-" }
            bits[#bits + 1] = "name=" .. tostring(name)
            bits[#bits + 1] = "nameCN=" .. tostring(nameCN)
            bits[#bits + 1] = "uiMapID=" .. (mapId and tostring(mapId) or "（无）")
            Line(lines, table.concat(bits, "  "))
        end
    end
    Line(lines, "")

    local route = state.route
    local status = state.status or (route and (route.status or (route.ok and "ok") or route.reason))
    Line(lines, "[选用路线]")
    Line(lines, "标题：" .. tostring(SafeText(state.selectedTitle) or "（无）"))
    Line(lines, "selectedId：" .. tostring(SafeText(state.selectedId) or "（无）"))
    Line(lines, "状态：" .. tostring(SafeText(status) or "（无规划结果）"))
    if status and status ~= "ok" then
        local reason = route and (route.reason or route.infeasibleReason)
        local message = route and (route.message or route.infeasibleMessage)
        Line(lines, "失败原因：" .. tostring(SafeText(reason) or "（无）"))
        Line(lines, "失败说明：" .. tostring(SafeText(message) or "（无）"))
    end
    local selectedTraits
    local alts = state.alternatives or {}
    local i
    for i = 1, #alts do
        if alts[i] and (alts[i].selected or alts[i].id == state.selectedId) then
            selectedTraits = alts[i].traits
            break
        end
    end
    if selectedTraits then
        local vis = VisibleTraits(selectedTraits)
        if #vis > 0 then
            Line(lines, "特点：" .. table.concat(vis, "；"))
        else
            Line(lines, "特点：（无，或仅含已隐藏的预估时间）")
        end
    else
        Line(lines, "特点：（无）")
    end
    Line(lines, "")

    Line(lines, "[备选路线] 共 " .. tostring(#alts) .. " 条")
    if #alts == 0 then
        Line(lines, "（无备选）")
    else
        for i = 1, #alts do
            local a = alts[i] or {}
            local title = SafeText(a.title) or a.id or ("方案 " .. i)
            local mark = (a.selected or a.id == state.selectedId) and " [当前]" or ""
            local vis = VisibleTraits(a.traits)
            local traitText = (#vis > 0) and table.concat(vis, "；") or "（无）"
            Line(lines, tostring(i) .. ". " .. tostring(title) .. mark .. "  特点：" .. traitText)
        end
    end
    Line(lines, "")

    Line(lines, "[完整路段]")
    local legs = {}
    if UI.Draw and UI.Draw.FlattenLegs then
        legs = UI.Draw.FlattenLegs(state) or {}
    end
    if #legs == 0 then
        Line(lines, "（无路段）")
    else
        for i = 1, #legs do
            Line(lines, FormatLegForReport(i, legs[i]))
        end
    end
    Line(lines, "")

    local note = opts.note
    if type(note) == "string" then
        note = note:gsub("^%s+", ""):gsub("%s+$", "")
    else
        note = ""
    end
    Line(lines, "[玩家备注]")
    if note == "" then
        Line(lines, "（无）")
    else
        Line(lines, note)
    end

    return table.concat(lines, "\n"), { time = NowText(opts.now), note = note }
end

local function EnsureDB()
    _G.WayorderDB = _G.WayorderDB or {}
    return _G.WayorderDB
end

function UI.GetLastReport()
    local db = _G.WayorderDB
    if type(db) == "table" and type(db.lastReport) == "table" and type(db.lastReport.text) == "string" then
        return db.lastReport
    end
    return nil
end

function UI.SaveLastReport(text, meta)
    if type(text) ~= "string" or text == "" then
        return nil
    end
    local db = EnsureDB()
    meta = meta or {}
    db.lastReport = {
        text = text,
        time = meta.time or NowText(),
        note = meta.note or "",
    }
    return db.lastReport
end

local function HighlightBody()
    if not bodyBox then
        return
    end
    if bodyBox.SetFocus then
        bodyBox:SetFocus()
    end
    if bodyBox.HighlightText then
        bodyBox:HighlightText()
    end
end

local function SetBodyText(text)
    if not bodyBox then
        return
    end
    bodyBox:SetText(text or "")
    if bodyBox.SetCursorPosition then
        bodyBox:SetCursorPosition(0)
    end
    HighlightBody()
end

local function GenerateAndShow(note, silent)
    local text, meta = UI.BuildRouteReport({ note = note })
    UI.SaveLastReport(text, meta)
    SetBodyText(text)
    if not silent and addon.Util and addon.Util.Print then
        addon.Util.Print(L.UI_REPORT_CHAT)
    end
    return text
end

local function LoadLast(silent)
    local last = UI.GetLastReport()
    if not last then
        if not silent and addon.Util and addon.Util.Print then
            addon.Util.Print(L.UI_REPORT_NO_LAST)
        end
        return nil
    end
    if noteBox and last.note then
        noteBox:SetText(last.note)
    end
    SetBodyText(last.text)
    return last
end

local function EnsureDialog()
    if dialog then
        return dialog
    end
    local template = BackdropTemplateMixin and "BackdropTemplate" or nil
    dialog = CreateFrame("Frame", "WayorderReportDialog", UIParent, template)
    dialog:SetSize(560, 520)
    dialog:SetPoint("CENTER")
    dialog:SetToplevel(true)
    dialog:EnableMouse(true)
    dialog:SetMovable(true)
    dialog:RegisterForDrag("LeftButton")
    dialog:SetScript("OnDragStart", dialog.StartMoving)
    dialog:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
    end)
    if UI.Draw and UI.Draw.ApplyBackdrop then
        UI.Draw.ApplyBackdrop(dialog, 0.07, 0.08, 0.10, 0.96, 0.38, 0.45, 0.52, 0.95)
    end
    if UI.ApplyOverlayLevel then
        UI.ApplyOverlayLevel(dialog)
    else
        dialog:SetFrameStrata("FULLSCREEN_DIALOG")
        dialog:SetFrameLevel(250)
    end

    local title = dialog:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 16, -14)
    title:SetText(L.UI_REPORT_TITLE)

    local close = CreateFrame("Button", nil, dialog, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", 0, 0)
    close:SetScript("OnClick", function()
        dialog:Hide()
    end)

    local hint = dialog:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    hint:SetPoint("TOPLEFT", 16, -38)
    hint:SetPoint("RIGHT", -16, 0)
    hint:SetJustifyH("LEFT")
    if hint.SetWordWrap then
        hint:SetWordWrap(true)
    end
    hint:SetText(L.UI_REPORT_HINT)

    local privacy = dialog:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    privacy:SetPoint("TOPLEFT", hint, "BOTTOMLEFT", 0, -4)
    privacy:SetPoint("RIGHT", -16, 0)
    privacy:SetJustifyH("LEFT")
    if privacy.SetWordWrap then
        privacy:SetWordWrap(true)
    end
    privacy:SetText(L.UI_REPORT_PRIVACY)

    local noteLabel = dialog:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    noteLabel:SetPoint("TOPLEFT", privacy, "BOTTOMLEFT", 0, -10)
    noteLabel:SetText(L.UI_REPORT_NOTE_LABEL)

    noteBox = CreateFrame("EditBox", "WayorderReportNote", dialog, "InputBoxTemplate")
    noteBox:SetHeight(20)
    noteBox:SetPoint("TOPLEFT", noteLabel, "BOTTOMLEFT", 0, -4)
    noteBox:SetPoint("RIGHT", -16, 0)
    noteBox:SetAutoFocus(false)
    noteBox:SetMaxLetters(400)
    noteBox:SetScript("OnEscapePressed", function(self)
        self:ClearFocus()
    end)
    noteBox:SetScript("OnEnterPressed", function()
        GenerateAndShow(noteBox:GetText())
    end)

    local copyHint = dialog:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    copyHint:SetPoint("TOPLEFT", noteBox, "BOTTOMLEFT", 0, -8)
    copyHint:SetPoint("RIGHT", -16, 0)
    copyHint:SetJustifyH("LEFT")
    copyHint:SetText(L.UI_REPORT_COPY)

    scroll = CreateFrame("ScrollFrame", "WayorderReportScroll", dialog, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", copyHint, "BOTTOMLEFT", 0, -8)
    scroll:SetPoint("BOTTOMRIGHT", -36, 48)

    bodyBox = CreateFrame("EditBox", "WayorderReportBody", scroll)
    bodyBox:SetMultiLine(true)
    bodyBox:SetAutoFocus(false)
    bodyBox:SetFontObject(ChatFontNormal or GameFontHighlightSmall)
    bodyBox:SetWidth(500)
    bodyBox:SetTextInsets(4, 4, 4, 4)
    if bodyBox.SetMaxLetters then
        bodyBox:SetMaxLetters(0)
    end
    bodyBox:SetScript("OnEscapePressed", function()
        dialog:Hide()
    end)
    bodyBox:SetScript("OnEditFocusGained", function(self)
        if self.HighlightText then
            self:HighlightText()
        end
    end)
    bodyBox:SetScript("OnTextChanged", function(self)
        local h = 200
        if self.GetStringHeight then
            h = math.max(200, (self:GetStringHeight() or 200) + 20)
        end
        self:SetHeight(h)
    end)
    scroll:SetScrollChild(bodyBox)

    local gen = UI.Draw.NewButton(dialog, L.UI_REPORT_GENERATE, 140, 22, function()
        GenerateAndShow(noteBox:GetText())
    end)
    gen:SetPoint("BOTTOMLEFT", 16, 14)

    local last = UI.Draw.NewButton(dialog, L.UI_REPORT_LAST, 110, 22, function()
        LoadLast()
    end)
    last:SetPoint("LEFT", gen, "RIGHT", 8, 0)

    dialog:Hide()
    dialog:SetScript("OnShow", function()
        if UI.ApplyOverlayLevel then
            UI.ApplyOverlayLevel(dialog)
        end
        if dialog.Raise then
            dialog:Raise()
        end
        HighlightBody()
    end)
    return dialog
end

function UI.OpenRouteReport(opts)
    opts = opts or {}
    EnsureDialog()
    if UI.ApplyOverlayLevel then
        UI.ApplyOverlayLevel(dialog)
    end
    dialog:Show()
    if dialog.Raise then
        dialog:Raise()
    end
    if opts.lastOnly then
        if not LoadLast() then
            GenerateAndShow(opts.note or (noteBox and noteBox:GetText()) or "")
        end
        return dialog
    end
    if opts.forceNew or not UI.GetLastReport() then
        if noteBox and opts.note then
            noteBox:SetText(opts.note)
        end
        GenerateAndShow((opts.note or (noteBox and noteBox:GetText()) or ""))
        return dialog
    end
    LoadLast(true)
    return dialog
end

function UI.HideRouteReport()
    if dialog then
        dialog:Hide()
    end
end

