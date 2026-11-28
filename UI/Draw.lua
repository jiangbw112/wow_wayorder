-- Wayorder: shared overlay helpers (colors, projection, copy). No drawing here.
local addonName, addon = ...
addon.UI = addon.UI or {}
local UI = addon.UI
local L = addon.L

local Draw = {}
UI.Draw = Draw

Draw.MODE_STYLE = {
    walk = { r = 0.35, g = 0.75, b = 1.00, dashOn = 0, dashOff = 0 },
    ride = { r = 0.35, g = 0.75, b = 1.00, dashOn = 0, dashOff = 0 },
    flight = { r = 0.95, g = 0.72, b = 0.22, dashOn = 10, dashOff = 5 },
    boat = { r = 0.30, g = 0.82, b = 0.52, dashOn = 5, dashOff = 5 },
    zeppelin = { r = 0.30, g = 0.82, b = 0.52, dashOn = 5, dashOff = 5 },
    tram = { r = 0.72, g = 0.55, b = 0.95, dashOn = 2, dashOff = 6 },
    portal = { r = 0.72, g = 0.55, b = 0.95, dashOn = 2, dashOff = 6 },
    -- Distinct from portal and walk; hearth is never styled as a portal.
    hearth = { r = 0.95, g = 0.42, b = 0.38, dashOn = 3, dashOff = 4 },
}

Draw.PROFILE_STYLE = {
    fastest = { r = 0.95, g = 0.72, b = 0.28 },
    fewer_transfers = { r = 0.40, g = 0.72, b = 0.95 },
    avoid_hostile = { r = 0.95, g = 0.55, b = 0.30 },
}

Draw.PROVISIONAL_ALPHA = 0.50
Draw.SOLID_ALPHA = 0.95

local MODE_FALLBACK = {
    walk = "UI_INSTRUCTION_WALK",
    ride = "UI_INSTRUCTION_RIDE",
    flight = "UI_INSTRUCTION_FLIGHT",
    boat = "UI_INSTRUCTION_BOAT",
    zeppelin = "UI_INSTRUCTION_ZEPPELIN",
    tram = "UI_INSTRUCTION_TRAM",
    portal = "UI_INSTRUCTION_PORTAL",
    hearth = "UI_INSTRUCTION_HEARTH",
}

function Draw.ModeStyle(mode)
    return Draw.MODE_STYLE[mode or ""] or Draw.MODE_STYLE.walk
end

function Draw.ProfileStyle(profile)
    return Draw.PROFILE_STYLE[profile or ""] or Draw.PROFILE_STYLE.fastest
end

function Draw.ProfileLabel(profile)
    if profile == "fewer_transfers" then
        return L.UI_PROFILE_TRANSFERS
    end
    if profile == "avoid_hostile" then
        return L.UI_PROFILE_HOSTILE
    end
    if profile == "fastest" then
        return L.UI_PROFILE_FASTEST
    end
    return profile or ""
end

function Draw.InstructionForLeg(leg)
    if not leg then
        return ""
    end
    if type(leg.instruction) == "string" and leg.instruction ~= "" then
        return leg.instruction
    end
    local key = MODE_FALLBACK[leg.mode or ""]
    if key and L[key] then
        return L[key]
    end
    return L.UI_INSTRUCTION_WALK
end

function Draw.CurrentInstruction(state)
    if not state or not state.minimap or not state.minimap.currentSegment then
        return nil
    end
    local legs = state.minimap.currentSegment.legs
    if not legs or #legs == 0 then
        return nil
    end
    return Draw.InstructionForLeg(legs[1])
end

-- Travel ETAs are not shown to players. These helpers stay so leftover
-- callers cannot accidentally print "时间未估" or "约 N 分钟".
-- estSeconds / totalEstSeconds remain in GetDisplayState for internal use.
function Draw.FormatDuration(seconds)
    return ""
end

function Draw.FormatAltDuration(seconds)
    return ""
end

function Draw.FormatLegDuration(seconds)
    return ""
end

function Draw.IsEtaCopy(text)
    if type(text) ~= "string" or text == "" then
        return false
    end
    if text:find("预计时间", 1, true) or text:find("预计约", 1, true) then
        return true
    end
    if text:find("时间未估", 1, true) or text:find("全程约", 1, true) then
        return true
    end
    if text:find("无法计时", 1, true) or text:find("无计时", 1, true) then
        return true
    end
    if text:find("不足 1 分钟", 1, true) then
        return true
    end
    if text:find("^约 %d+ 分钟") or text:find("^约 %d+ 秒") then
        return true
    end
    return false
end

function Draw.VisibleTraits(traits)
    local out = {}
    if type(traits) ~= "table" then
        return out
    end
    local i
    for i = 1, #traits do
        if not Draw.IsEtaCopy(traits[i]) then
            out[#out + 1] = traits[i]
        end
    end
    return out
end

local MODE_LABEL_KEYS = {
    walk = "UI_MODE_WALK",
    ride = "UI_MODE_RIDE",
    flight = "UI_MODE_FLIGHT",
    boat = "UI_MODE_BOAT",
    zeppelin = "UI_MODE_ZEPPELIN",
    tram = "UI_MODE_TRAM",
    portal = "UI_MODE_PORTAL",
    hearth = "UI_MODE_HEARTH",
}

function Draw.ModeLabel(mode)
    local key = MODE_LABEL_KEYS[mode or ""]
    if key and L[key] then
        return L[key]
    end
    return mode or ""
end

function Draw.SameSegment(a, b)
    if not a or not b then
        return false
    end
    if a == b then
        return true
    end
    local aFrom, bFrom = a.fromStopId, b.fromStopId
    local aTo, bTo = a.toStopId, b.toStopId
    if aFrom == nil and aTo == nil and bFrom == nil and bTo == nil then
        return false
    end
    return aFrom == bFrom and aTo == bTo
end

-- Flatten segments[].legs in visit order. Marks the current segment when
-- minimap.currentSegment can be matched (fromStopId/toStopId).
function Draw.FlattenLegs(state)
    local out = {}
    if not state then
        return out
    end
    local segments = (state.worldMapRoute and state.worldMapRoute.segments) or state.segments or {}
    local current = state.minimap and state.minimap.currentSegment
    local currentIndex
    local i
    if current then
        for i = 1, #segments do
            if Draw.SameSegment(segments[i], current) then
                currentIndex = i
                break
            end
        end
    end
    for i = 1, #segments do
        local seg = segments[i]
        local legs = seg.legs or {}
        local isCurrent = (currentIndex and i == currentIndex) or (not currentIndex and Draw.SameSegment(seg, current))
        local isPast = currentIndex and i < currentIndex
        local j
        for j = 1, #legs do
            out[#out + 1] = {
                leg = legs[j],
                segment = seg,
                isCurrent = not not isCurrent,
                isPast = not not isPast,
            }
        end
    end
    return out
end

function Draw.FormatLegLine(index, entry)
    local leg = (entry and entry.leg) or entry
    if not leg then
        return ""
    end
    local bits = { tostring(index) .. "." }
    if entry and entry.isCurrent then
        bits[#bits + 1] = L.UI_LEG_CURRENT
    end
    local mode = Draw.ModeLabel(leg.mode)
    if mode and mode ~= "" then
        bits[#bits + 1] = mode
    end
    local inst = Draw.InstructionForLeg(leg)
    if inst and inst ~= "" then
        bits[#bits + 1] = inst
    end
    local conf = leg.confidence or (entry and entry.segment and entry.segment.confidence)
    if conf == "provisional" then
        bits[#bits + 1] = L.UI_PROVISIONAL
    end
    if (leg.isDetour or (entry and entry.segment and Draw.IsDetourSegment(entry.segment))) and L.UI_DETOUR_MARK then
        bits[#bits + 1] = L.UI_DETOUR_MARK
    end
    return table.concat(bits, "  ")
end

function Draw.HearthFromState(state)
    if not state then
        return nil
    end
    if state.hearth then
        return state.hearth
    end
    return state.route and state.route.hearth or nil
end

local function BindName(hearth)
    local name = hearth and hearth.bindLocation
    if type(name) == "string" then
        name = name:gsub("^%s+", ""):gsub("%s+$", "")
        if name ~= "" then
            return name
        end
    end
    return nil
end

function Draw.FormatHearthStatus(hearth)
    if not hearth then
        return nil
    end
    local lines = {}
    local name = BindName(hearth)
    local shown = name or L.UI_HEARTH_BIND_UNKNOWN
    if hearth.used then
        if hearth.cooldown == "unknown" then
            lines[#lines + 1] = string.format(L.UI_HEARTH_SUGGESTED_UNKNOWN_CD, shown)
        else
            lines[#lines + 1] = string.format(L.UI_HEARTH_SUGGESTED, shown)
        end
    elseif hearth.reason == "no_bind" or (not hearth.considered and not name) then
        lines[#lines + 1] = L.UI_HEARTH_REASON_NO_BIND
    elseif hearth.reason == "unmatched_name" then
        lines[#lines + 1] = string.format(L.UI_HEARTH_REASON_UNMATCHED, shown)
    elseif hearth.reason == "unresolved_coords" then
        lines[#lines + 1] = string.format(L.UI_HEARTH_REASON_UNRESOLVED, shown)
    elseif hearth.reason == "cooldown" then
        lines[#lines + 1] = L.UI_HEARTH_REASON_COOLDOWN
    elseif hearth.reason == "hard_avoid" then
        lines[#lines + 1] = L.UI_HEARTH_REASON_HARD_AVOID
    elseif hearth.reason == "not_better" then
        lines[#lines + 1] = L.UI_HEARTH_REASON_NOT_BETTER
    else
        lines[#lines + 1] = L.UI_HEARTH_NOT_USED
    end
    if name and not hearth.used then
        lines[#lines + 1] = string.format(L.UI_HEARTH_BIND, name)
    end
    if hearth.cooldown == "ready" then
        lines[#lines + 1] = L.UI_HEARTH_COOLDOWN_READY
    elseif hearth.cooldown == "not_ready" then
        lines[#lines + 1] = L.UI_HEARTH_COOLDOWN_NOT_READY
    elseif hearth.cooldown == "unknown" and not hearth.used then
        -- When used, the suggested copy already asks the player to confirm.
        lines[#lines + 1] = L.UI_HEARTH_COOLDOWN_UNKNOWN
    elseif hearth.cooldown == "unknown" and hearth.used then
        -- already covered in the suggested sentence
    end
    if hearth.used then
        lines[#lines + 1] = L.UI_HEARTH_HINT
    end
    return table.concat(lines, "\n")
end

-- Warm, dashed stroke so detour stretches stand out from mode colors.
Draw.DETOUR_STYLE = { r = 0.98, g = 0.48, b = 0.22, dashOn = 7, dashOff = 4 }

local DETOUR_REASON_KEYS = {
    continent_reversal = "UI_DETOUR_REASON_CONTINENT",
    zone_reversal = "UI_DETOUR_REASON_ZONE",
    cost_increase = "UI_DETOUR_REASON_COST",
}

function Draw.DetourReasonLabel(reason)
    local key = DETOUR_REASON_KEYS[reason or ""]
    if key and L[key] then
        return L[key]
    end
    if type(reason) == "string" and reason ~= "" then
        return reason
    end
    return nil
end

-- List every reason in Chinese. Never treat extraInternalCost / costRatio as time.
function Draw.FormatDetourReasons(detour)
    local reasons
    if type(detour) == "table" then
        if type(detour.reasons) == "table" and #detour.reasons > 0 then
            reasons = detour.reasons
        elseif detour.reason then
            reasons = { detour.reason }
        elseif detour[1] then
            reasons = detour
        end
    elseif type(detour) == "string" then
        reasons = { detour }
    end
    if not reasons then
        return L.UI_DETOUR_MARK
    end
    local parts = {}
    local seen = {}
    local i
    for i = 1, #reasons do
        local label = Draw.DetourReasonLabel(reasons[i])
        if label and not seen[label] then
            seen[label] = true
            parts[#parts + 1] = label
        end
    end
    if #parts == 0 then
        return L.UI_DETOUR_MARK
    end
    return table.concat(parts, L.UI_DETOUR_REASON_SEP or "；")
end

function Draw.DetourStops(state)
    local route = state and state.route
    local list = route and route.detourStops
    if type(list) ~= "table" or #list == 0 then
        return nil
    end
    return list
end

function Draw.DetourById(state)
    local map = {}
    local list = Draw.DetourStops(state)
    if not list then
        return map
    end
    local i
    for i = 1, #list do
        local d = list[i]
        if d and d.id then
            map[d.id] = d
        end
    end
    return map
end

function Draw.IsDetourSegment(seg)
    if not seg then
        return false
    end
    if seg.isDetour then
        return true
    end
    local legs = seg.legs
    if not legs then
        return false
    end
    local i
    for i = 1, #legs do
        if legs[i].isDetour then
            return true
        end
    end
    return false
end

function Draw.SegmentDetour(state, seg)
    if not Draw.IsDetourSegment(seg) then
        return nil
    end
    local byId = Draw.DetourById(state)
    return (seg.toStopId and byId[seg.toStopId]) or (seg.fromStopId and byId[seg.fromStopId])
end

function Draw.SegmentDetourLabel(state, seg)
    local d = Draw.SegmentDetour(state, seg)
    if not d then
        if Draw.IsDetourSegment(seg) then
            return L.UI_DETOUR_MARK
        end
        return nil
    end
    local reasons = Draw.FormatDetourReasons(d)
    if reasons and reasons ~= "" and reasons ~= L.UI_DETOUR_MARK then
        return L.UI_DETOUR_MARK .. "  ·  " .. reasons
    end
    return L.UI_DETOUR_MARK
end

function Draw.CurrentDetourLabel(state)
    local seg = state and state.minimap and state.minimap.currentSegment
    return Draw.SegmentDetourLabel(state, seg)
end

function Draw.LegStyle(leg, segment)
    local style = Draw.ModeStyle(leg and leg.mode)
    if (leg and leg.isDetour) or Draw.IsDetourSegment(segment) then
        return Draw.DETOUR_STYLE
    end
    return style
end

function Draw.DecorateInstruction(state, text)
    if not text or text == "" then
        return text
    end
    local detour = Draw.CurrentDetourLabel(state)
    if detour then
        return text .. "  ·  " .. detour
    end
    return text
end

function Draw.WarningKind(w)
    if type(w) == "string" then
        return w
    end
    if type(w) == "table" then
        return w.kind or w[1]
    end
    return nil
end

function Draw.IsHostileWarning(kind)
    return kind == "danger_zone" or kind == "hostile_nearby" or kind == "pvp_zone"
end

function Draw.CollectHostileWarnings(segments)
    local marks = {}
    if not segments then
        return marks
    end
    local i, j, k
    for i = 1, #segments do
        local seg = segments[i]
        local seen = false
        local function consider(list, from, to)
            if seen or not list then
                return
            end
            for k = 1, #list do
                if Draw.IsHostileWarning(Draw.WarningKind(list[k])) then
                    marks[#marks + 1] = { from = from, to = to, kind = Draw.WarningKind(list[k]) }
                    seen = true
                    return
                end
            end
        end
        local legs = seg.legs or {}
        consider(seg.warnings, legs[1] and legs[1].from, legs[#legs] and legs[#legs].to)
        if not seen then
            for j = 1, #legs do
                consider(legs[j].warnings, legs[j].from, legs[j].to)
                if seen then
                    break
                end
            end
        end
    end
    return marks
end

function Draw.MakeVector(x, y)
    if CreateVector2D then
        return CreateVector2D(x, y)
    end
    return { x = x, y = y }
end

-- Returns continentID, worldX (north), worldY (west).
function Draw.WorldPos(mapId, x, y)
    if not C_Map or not C_Map.GetWorldPosFromMapPos then
        return nil
    end
    if not addon.Util.IsReadable(mapId) or not addon.Util.IsReadable(x) or not addon.Util.IsReadable(y) then
        return nil
    end
    local continentID, worldPosition = C_Map.GetWorldPosFromMapPos(mapId, Draw.MakeVector(x, y))
    local wx, wy = addon.Util.VectorXY(worldPosition)
    if not addon.Util.IsReadable(continentID) or wx == nil then
        return nil
    end
    return continentID, wx, wy
end

-- Project a stop/place in 0-1 coords onto targetMapId. Returns x, y or nil.
function Draw.Project(mapId, x, y, targetMapId)
    if not mapId or x == nil or y == nil or not targetMapId then
        return nil
    end
    if not addon.Util.IsReadable(mapId) or not addon.Util.IsReadable(x) or not addon.Util.IsReadable(y) then
        return nil
    end
    if mapId == targetMapId then
        return x, y
    end
    if not C_Map or not C_Map.GetMapPosFromWorldPos then
        return nil
    end
    local continentID, wx, wy = Draw.WorldPos(mapId, x, y)
    if not continentID then
        return nil
    end
    local _, mapPos = C_Map.GetMapPosFromWorldPos(continentID, Draw.MakeVector(wx, wy), targetMapId)
    local px, py = addon.Util.VectorXY(mapPos)
    if px == nil then
        return nil
    end
    return px, py
end

function Draw.PlaceOf(leg, which)
    local p = leg and leg[which]
    if p and p.mapId and p.x ~= nil and p.y ~= nil then
        return p
    end
    if which == "to" and leg then
        if (leg.mapId or leg.uiMapID) and leg.x ~= nil and leg.y ~= nil then
            return { mapId = leg.mapId or leg.uiMapID, x = leg.x, y = leg.y, label = leg.label }
        end
    end
    return p
end

function Draw.LegPath(leg)
    local points = {}
    local path = leg and leg.pathPoints
    if type(path) == "table" and #path >= 2 then
        local i
        for i = 1, #path do
            local p = path[i]
            local mapId = p.mapId or p.uiMapID
            if mapId and p.x ~= nil and p.y ~= nil then
                points[#points + 1] = { mapId = mapId, x = p.x, y = p.y }
            end
        end
    end
    if #points < 2 then
        local from = Draw.PlaceOf(leg, "from")
        local to = Draw.PlaceOf(leg, "to")
        points = {}
        if from and from.mapId and from.x ~= nil and from.y ~= nil then
            points[1] = { mapId = from.mapId, x = from.x, y = from.y }
        end
        if to and to.mapId and to.x ~= nil and to.y ~= nil then
            points[#points + 1] = { mapId = to.mapId, x = to.x, y = to.y }
        end
    end
    return points
end

-- Distance in yards from a world point to a segment, or nil if continents differ.
function Draw.DistanceToSegmentYards(playerMap, px, py, from, to)
    local pc, pwx, pwy = Draw.WorldPos(playerMap, px, py)
    if not pc or not from or not to then
        return nil
    end
    local ac, awx, awy = Draw.WorldPos(from.mapId or from.uiMapID, from.x, from.y)
    local bc, bwx, bwy = Draw.WorldPos(to.mapId or to.uiMapID, to.x, to.y)
    if not ac or not bc or ac ~= pc or bc ~= pc then
        return nil
    end
    local abx, aby = bwx - awx, bwy - awy
    local len2 = abx * abx + aby * aby
    if len2 < 1e-4 then
        local dx, dy = pwx - awx, pwy - awy
        return math.sqrt(dx * dx + dy * dy)
    end
    local t = ((pwx - awx) * abx + (pwy - awy) * aby) / len2
    if t < 0 then
        t = 0
    elseif t > 1 then
        t = 1
    end
    local qx, qy = awx + t * abx, awy + t * aby
    local dx, dy = pwx - qx, pwy - qy
    return math.sqrt(dx * dx + dy * dy)
end

function Draw.OffRouteYards(state)
    if not state or not state.minimap or not state.minimap.currentSegment then
        return nil
    end
    local pos = addon.Util.GetPlayerMapPosition()
    if not pos or pos.x == nil or pos.y == nil then
        return nil
    end
    local best
    local legs = state.minimap.currentSegment.legs or {}
    local i
    for i = 1, #legs do
        local d = Draw.DistanceToSegmentYards(pos.uiMapID, pos.x, pos.y, Draw.PlaceOf(legs[i], "from"), Draw.PlaceOf(legs[i], "to"))
        if d and (best == nil or d < best) then
            best = d
        end
    end
    return best
end

function Draw.SourceLabel(source)
    if source == "quest_objective" or source == "quest_progress" then
        return L.UI_SOURCE_OBJECTIVE
    end
    if source == "user" or source == "map_point" then
        return L.UI_SOURCE_USER
    end
    return L.UI_SOURCE_TURNIN
end

function Draw.ApplyBackdrop(frame, r, g, b, a, br, bg, bb, ba)
    if not frame.SetBackdrop then
        return
    end
    frame:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8x8",
        edgeFile = "Interface\\Buttons\\WHITE8x8",
        edgeSize = 1,
    })
    frame:SetBackdropColor(r or 0.07, g or 0.08, b or 0.10, a or 0.92)
    frame:SetBackdropBorderColor(br or 0.38, bg or 0.45, bb or 0.52, ba or 0.90)
end

function Draw.NewButton(parent, text, width, height, click)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(width or 100, height or 22)
    b:SetText(text or "")
    b:SetScript("OnClick", click)
    return b
end

local STRATA_RANK = {
    BACKGROUND = 1,
    LOW = 2,
    MEDIUM = 3,
    HIGH = 4,
    DIALOG = 5,
    FULLSCREEN = 6,
    FULLSCREEN_DIALOG = 7,
    TOOLTIP = 8,
}

-- Keep Wayorder controls at or above the world map. Parenting a HIGH
-- frame to a FULLSCREEN_DIALOG map puts it under the canvas.
function UI.ApplyOverlayLevel(frame)
    if not frame or not frame.SetFrameStrata then
        return
    end
    local want = "FULLSCREEN_DIALOG"
    local map = WorldMapFrame
    if map and map.GetFrameStrata then
        local s = map:GetFrameStrata()
        if s and (STRATA_RANK[s] or 0) > (STRATA_RANK[want] or 0) then
            want = s
        end
    end
    frame:SetFrameStrata(want)
    local level = 200
    if map and map.GetFrameLevel then
        local ml = map:GetFrameLevel()
        if type(ml) == "number" and (ml + 50) > level then
            level = ml + 50
        end
    end
    if frame.SetFrameLevel then
        frame:SetFrameLevel(level)
    end
    if frame.EnableMouse then
        frame:EnableMouse(true)
    end
    if frame.RegisterForClicks then
        frame:RegisterForClicks("LeftButtonUp")
    end
end

function UI.BindTooltip(frame, textFn)
    if not frame then
        return
    end
    frame:SetScript("OnEnter", function(self)
        local text = textFn
        if type(textFn) == "function" then
            text = textFn()
        end
        if not text or text == "" or not GameTooltip then
            return
        end
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText(text, 1, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    frame:SetScript("OnLeave", function()
        if GameTooltip then
            GameTooltip:Hide()
        end
    end)
end

function UI.ToggleLayer()
    local on = not addon.GetEnabled()
    addon.SetEnabled(on, { silent = true })
    local result = addon.RouteData and addon.RouteData.GetLastResult and addon.RouteData.GetLastResult()
    local hasRoute = result and (result.status == "ok" or result.ok)
    if on then
        addon.Util.Print(hasRoute and L.UI_LAYER_TOGGLED_ON or L.UI_LAYER_TOGGLED_ON_EMPTY)
    else
        addon.Util.Print(L.UI_LAYER_TOGGLED_OFF)
    end
    if UI.RefreshMapChip then
        UI.RefreshMapChip()
    end
    if UI.RefreshPanel then
        UI.RefreshPanel()
    end
end

return Draw
