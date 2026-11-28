-- Wayorder: world-map overlay for the currently selected route.
-- Parent the drawings to ScrollContainer.Child so they follow pan/zoom.
-- Uses official MapCanvas callbacks when present; does not call C_Navigation.
local addonName, addon = ...
addon.UI = addon.UI or {}
local UI = addon.UI
local L = addon.L

local overlay
local chip
local pickerButton
local linePool = {}
local pinPool = {}
local warnPool = {}
local detourPool = {}
local usedLines, usedPins, usedWarns, usedDetours = 0, 0, 0, 0
local providerRegistered = false
local hooked = false

local function CanvasChild()
    if not WorldMapFrame or not WorldMapFrame.ScrollContainer then
        return nil
    end
    return WorldMapFrame.ScrollContainer.Child
end

local function EnsureOverlay()
    local child = CanvasChild()
    if not child then
        return nil
    end
    if overlay and overlay:GetParent() ~= child then
        overlay:SetParent(child)
        overlay:SetAllPoints()
    end
    if overlay then
        return overlay
    end
    overlay = CreateFrame("Frame", "WayorderWorldMapOverlay", child)
    overlay:SetAllPoints()
    overlay:SetFrameStrata("MEDIUM")
    overlay:SetFrameLevel((child.GetFrameLevel and child:GetFrameLevel() or 0) + 20)
    overlay:EnableMouse(false)
    overlay:Show()
    return overlay
end

local function AcquireLine()
    usedLines = usedLines + 1
    local line = linePool[usedLines]
    if not line then
        line = overlay:CreateLine(nil, "OVERLAY", nil, 7)
        linePool[usedLines] = line
    end
    line:Show()
    return line
end

local function AcquirePin()
    usedPins = usedPins + 1
    local pin = pinPool[usedPins]
    if not pin then
        pin = CreateFrame("Frame", nil, overlay)
        pin:SetSize(20, 20)
        pin:EnableMouse(true)
        pin.ring = pin:CreateTexture(nil, "BACKGROUND")
        pin.ring:SetPoint("CENTER")
        pin.ring:SetSize(28, 28)
        pin.ring:SetTexture("Interface\\Buttons\\WHITE8x8")
        pin.bg = pin:CreateTexture(nil, "ARTWORK")
        pin.bg:SetPoint("CENTER")
        pin.bg:SetSize(18, 18)
        pin.bg:SetTexture("Interface\\Buttons\\WHITE8x8")
        pin.border = pin:CreateTexture(nil, "OVERLAY")
        pin.border:SetPoint("CENTER")
        pin.border:SetSize(18, 18)
        pin.border:SetTexture("Interface\\Buttons\\WHITE8x8")
        pin.border:SetDrawLayer("BORDER")
        pin.fill = pin:CreateTexture(nil, "ARTWORK")
        pin.fill:SetPoint("CENTER")
        pin.fill:SetSize(16, 16)
        pin.fill:SetTexture("Interface\\Buttons\\WHITE8x8")
        pin.label = pin:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        pin.label:SetPoint("CENTER", 0, 0)
        pin.name = pin:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        pin.name:SetPoint("LEFT", pin, "RIGHT", 4, 0)
        pin:SetScript("OnEnter", function(self)
            if not self.tooltip then
                return
            end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(self.tooltip, 1, 1, 1, 1, true)
            GameTooltip:Show()
        end)
        pin:SetScript("OnLeave", function()
            GameTooltip:Hide()
        end)
        pinPool[usedPins] = pin
    end
    pin:Show()
    return pin
end

local function AcquireWarn()
    usedWarns = usedWarns + 1
    local mark = warnPool[usedWarns]
    if not mark then
        mark = CreateFrame("Frame", nil, overlay)
        mark:SetSize(14, 14)
        mark:EnableMouse(true)
        mark.dot = mark:CreateTexture(nil, "ARTWORK")
        mark.dot:SetAllPoints()
        mark.dot:SetTexture("Interface\\Buttons\\WHITE8x8")
        mark:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(L.UI_WARNING_HOSTILE, 1, 0.85, 0.3, 1, true)
            GameTooltip:Show()
        end)
        mark:SetScript("OnLeave", function()
            GameTooltip:Hide()
        end)
        warnPool[usedWarns] = mark
    end
    mark:Show()
    return mark
end

local function AcquireDetourMark()
    usedDetours = usedDetours + 1
    local mark = detourPool[usedDetours]
    if not mark then
        mark = CreateFrame("Frame", nil, overlay)
        mark:SetSize(72, 16)
        mark:EnableMouse(true)
        mark.bg = mark:CreateTexture(nil, "BACKGROUND")
        mark.bg:SetAllPoints()
        mark.bg:SetTexture("Interface\\Buttons\\WHITE8x8")
        mark.bg:SetColorTexture(0.12, 0.05, 0.02, 0.82)
        mark.label = mark:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        mark.label:SetPoint("CENTER", 0, 1)
        mark.label:SetTextColor(1.0, 0.72, 0.38)
        mark:SetScript("OnEnter", function(self)
            if not self.tooltip then
                return
            end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(self.tooltip, 1, 0.85, 0.55, 1, true)
            GameTooltip:Show()
        end)
        mark:SetScript("OnLeave", function()
            GameTooltip:Hide()
        end)
        detourPool[usedDetours] = mark
    end
    mark:Show()
    return mark
end

local function ReleaseUnused()
    local i
    for i = usedLines + 1, #linePool do
        linePool[i]:Hide()
    end
    for i = usedPins + 1, #pinPool do
        pinPool[i]:Hide()
    end
    for i = usedWarns + 1, #warnPool do
        warnPool[i]:Hide()
    end
    for i = usedDetours + 1, #detourPool do
        detourPool[i]:Hide()
    end
end

local function HideAll()
    usedLines, usedPins, usedWarns, usedDetours = 0, 0, 0, 0
    ReleaseUnused()
end

local function CanvasXY(x, y)
    local w, h = overlay:GetWidth(), overlay:GetHeight()
    if not w or w == 0 then
        local child = CanvasChild()
        w = child and child:GetWidth() or 0
        h = child and child:GetHeight() or 0
    end
    return x * w, -y * h
end

local function Clip01(x, y)
    return x >= -0.05 and x <= 1.05 and y >= -0.05 and y <= 1.05
end

local function OutCode(x, y, minV, maxV)
    local c = 0
    if x < minV then
        c = c + 1
    end
    if x > maxV then
        c = c + 2
    end
    if y < minV then
        c = c + 4
    end
    if y > maxV then
        c = c + 8
    end
    return c
end

local function HasBit(code, mask)
    return math.floor(code / mask) % 2 == 1
end

-- Clip a line to [0,1]x[0,1] with a small margin (Cohen–Sutherland).
local function ClipLine(x1, y1, x2, y2)
    local minV, maxV = -0.02, 1.02
    local c1, c2 = OutCode(x1, y1, minV, maxV), OutCode(x2, y2, minV, maxV)
    local guard = 0
    while guard < 8 do
        guard = guard + 1
        if c1 == 0 and c2 == 0 then
            return x1, y1, x2, y2
        end
        if (HasBit(c1, 1) and HasBit(c2, 1)) or (HasBit(c1, 2) and HasBit(c2, 2)) or (HasBit(c1, 4) and HasBit(c2, 4)) or (HasBit(c1, 8) and HasBit(c2, 8)) then
            return nil
        end
        local c = (c1 ~= 0) and c1 or c2
        local x, y = x1, y1
        if HasBit(c, 8) then
            local dy = (y2 - y1)
            x = x1 + (x2 - x1) * (maxV - y1) / (dy ~= 0 and dy or 1)
            y = maxV
        elseif HasBit(c, 4) then
            local dy = (y2 - y1)
            x = x1 + (x2 - x1) * (minV - y1) / (dy ~= 0 and dy or 1)
            y = minV
        elseif HasBit(c, 2) then
            local dx = (x2 - x1)
            y = y1 + (y2 - y1) * (maxV - x1) / (dx ~= 0 and dx or 1)
            x = maxV
        else
            local dx = (x2 - x1)
            y = y1 + (y2 - y1) * (minV - x1) / (dx ~= 0 and dx or 1)
            x = minV
        end
        if c == c1 then
            x1, y1 = x, y
            c1 = OutCode(x1, y1, minV, maxV)
        else
            x2, y2 = x, y
            c2 = OutCode(x2, y2, minV, maxV)
        end
    end
    return nil
end

local function DrawSolidOrDashed(x1, y1, x2, y2, style, alpha)
    local cx1, cy1, cx2, cy2 = ClipLine(x1, y1, x2, y2)
    if not cx1 then
        return
    end
    local dashOn, dashOff = style.dashOn or 0, style.dashOff or 0
    local function place(a1, b1, a2, b2)
        local line = AcquireLine()
        line:SetThickness(2.4)
        line:SetColorTexture(style.r, style.g, style.b, alpha)
        local sx, sy = CanvasXY(a1, b1)
        local ex, ey = CanvasXY(a2, b2)
        line:SetStartPoint("TOPLEFT", overlay, sx, sy)
        line:SetEndPoint("TOPLEFT", overlay, ex, ey)
    end
    if dashOn <= 0 or dashOff <= 0 then
        place(cx1, cy1, cx2, cy2)
        return
    end
    local w, h = overlay:GetWidth(), overlay:GetHeight()
    if not w or w == 0 then
        place(cx1, cy1, cx2, cy2)
        return
    end
    local dx, dy = (cx2 - cx1) * w, (cy2 - cy1) * h
    local len = math.sqrt(dx * dx + dy * dy)
    if len < 2 then
        place(cx1, cy1, cx2, cy2)
        return
    end
    local period = dashOn + dashOff
    local t = 0
    while t < len do
        local t2 = t + dashOn
        if t2 > len then
            t2 = len
        end
        local u1, u2 = t / len, t2 / len
        place(cx1 + (cx2 - cx1) * u1, cy1 + (cy2 - cy1) * u1, cx1 + (cx2 - cx1) * u2, cy1 + (cy2 - cy1) * u2)
        t = t + period
    end
end

local function PlaceAt(frame, x, y)
    local px, py = CanvasXY(x, y)
    frame:ClearAllPoints()
    frame:SetPoint("CENTER", overlay, "TOPLEFT", px, py)
end

local function StylePin(pin, stop, detour)
    local status = stop.status or "pending"
    pin.ring:Hide()
    if status == "visited" then
        pin.fill:SetColorTexture(0.25, 0.28, 0.32, 0.95)
        pin.label:SetTextColor(0.65, 0.67, 0.70)
        pin.name:SetTextColor(0.65, 0.67, 0.70)
    elseif status == "current" then
        pin.fill:SetColorTexture(0.16, 0.32, 0.42, 0.95)
        pin.label:SetTextColor(0.85, 0.95, 1)
        pin.name:SetTextColor(0.95, 0.97, 1)
        pin.ring:Show()
        pin.ring:SetColorTexture(0.35, 0.75, 1.0, 0.85)
    else
        pin.fill:SetColorTexture(0.08, 0.09, 0.11, 0.95)
        pin.label:SetTextColor(0.92, 0.93, 0.94)
        pin.name:SetTextColor(0.90, 0.92, 0.94)
    end
    -- Hollow ring looks messy with a solid square; draw a darker border via size.
    pin.bg:SetColorTexture(0.55, 0.58, 0.62, 1)
    pin.label:SetText(tostring(stop.visitIndex or ""))
    local name = stop.label or ""
    local tip = (stop.label or stop.id or "") .. "  ·  " .. (stop.statusLabel or status)
    if detour then
        pin.bg:SetColorTexture(0.98, 0.55, 0.22, 1)
        if status ~= "visited" then
            pin.fill:SetColorTexture(0.28, 0.12, 0.06, 0.95)
            pin.name:SetTextColor(1.0, 0.78, 0.45)
        end
        name = name .. "  ·  " .. L.UI_DETOUR_MARK
        tip = tip .. "  ·  " .. UI.Draw.FormatDetourReasons(detour) .. "  ·  " .. L.UI_DETOUR_HINT
    end
    pin.name:SetText(name)
    pin.tooltip = tip
end

local function PlaceDetourLabel(state, seg, mapID)
    local Draw = UI.Draw
    if not Draw.IsDetourSegment(seg) then
        return
    end
    local text = Draw.SegmentDetourLabel(state, seg)
    if not text then
        return
    end
    local midX, midY
    local legs = seg.legs or {}
    local j, k
    for j = 1, #legs do
        local path = Draw.LegPath(legs[j])
        for k = 1, #path - 1 do
            local ax, ay = Draw.Project(path[k].mapId, path[k].x, path[k].y, mapID)
            local bx, by = Draw.Project(path[k + 1].mapId, path[k + 1].x, path[k + 1].y, mapID)
            if ax and bx then
                local mx, my = (ax + bx) / 2, (ay + by) / 2
                if Clip01(mx, my) then
                    midX, midY = mx, my
                    break
                end
            end
        end
        if midX then
            break
        end
    end
    if not midX then
        return
    end
    local mark = AcquireDetourMark()
    PlaceAt(mark, midX, midY)
    -- Nudge the tag slightly off the stroke so it stays readable.
    local px, py = CanvasXY(midX, midY)
    mark:ClearAllPoints()
    mark:SetPoint("BOTTOM", overlay, "TOPLEFT", px, py + 8)
    mark.label:SetText(text)
    mark.tooltip = text .. "\n" .. L.UI_DETOUR_HINT
    local width = (mark.label.GetStringWidth and mark.label:GetStringWidth()) or 64
    mark:SetWidth(math.max(48, width + 12))
end

local function DrawRoute(state, mapID)
    usedLines, usedPins, usedWarns, usedDetours = 0, 0, 0, 0
    if not overlay or not mapID or not state then
        ReleaseUnused()
        return
    end
    if not UI.ShouldShowOverlays(state) then
        ReleaseUnused()
        return
    end
    local status = state.status or (state.route and state.route.status)
    if status ~= "ok" then
        ReleaseUnused()
        return
    end
    local Draw = UI.Draw
    local segments = (state.worldMapRoute and state.worldMapRoute.segments) or state.segments or {}
    local detourById = Draw.DetourById(state)
    local i, j
    for i = 1, #segments do
        local seg = segments[i]
        local legs = seg.legs or {}
        for j = 1, #legs do
            local leg = legs[j]
            local style = Draw.LegStyle(leg, seg)
            local conf = leg.confidence or seg.confidence
            local alpha = (conf == "provisional") and Draw.PROVISIONAL_ALPHA or Draw.SOLID_ALPHA
            local path = Draw.LegPath(leg)
            local k
            for k = 1, #path - 1 do
                local ax, ay = Draw.Project(path[k].mapId, path[k].x, path[k].y, mapID)
                local bx, by = Draw.Project(path[k + 1].mapId, path[k + 1].x, path[k + 1].y, mapID)
                if ax and bx then
                    DrawSolidOrDashed(ax, ay, bx, by, style, alpha)
                end
            end
        end
        PlaceDetourLabel(state, seg, mapID)
    end

    local stops = state.stops or {}
    for i = 1, #stops do
        local s = stops[i]
        if s.mapId and s.x ~= nil and s.y ~= nil then
            local x, y = Draw.Project(s.mapId, s.x, s.y, mapID)
            if x and Clip01(x, y) then
                local pin = AcquirePin()
                PlaceAt(pin, x, y)
                StylePin(pin, s, s.id and detourById[s.id])
            end
        end
    end

    local marks = Draw.CollectHostileWarnings(segments)
    for i = 1, #marks do
        local a, b = marks[i].from, marks[i].to
        if a and b then
            local x1, y1 = Draw.Project(a.mapId, a.x, a.y, mapID)
            local x2, y2 = Draw.Project(b.mapId, b.x, b.y, mapID)
            if x1 and x2 then
                local mx, my = (x1 + x2) / 2, (y1 + y2) / 2
                if Clip01(mx, my) then
                    local mark = AcquireWarn()
                    PlaceAt(mark, mx, my)
                    mark.dot:SetColorTexture(0.95, 0.72, 0.20, 0.95)
                end
            end
        end
    end
    ReleaseUnused()
end

function UI.RefreshWorldMap()
    if not WorldMapFrame or not WorldMapFrame:IsShown() then
        return
    end
    if not EnsureOverlay() then
        return
    end
    local mapID = WorldMapFrame.GetMapID and WorldMapFrame:GetMapID()
    local state = UI.GetDisplayState()
    DrawRoute(state, mapID)
    UI.RefreshMapChip(state)
end

local function UpdateChipText(state)
    if not chip or not chip.label then
        return
    end
    if state and state.enabled then
        chip.label:SetText(L.UI_LAYER_ON)
        if chip.SetBackdropBorderColor then
            chip:SetBackdropBorderColor(0.35, 0.75, 1.0, 1)
        end
    else
        chip.label:SetText(L.UI_LAYER_OFF)
        if chip.SetBackdropBorderColor then
            chip:SetBackdropBorderColor(0.75, 0.55, 0.20, 1)
        end
    end
end

function UI.RefreshMapChip(state)
    if not chip then
        return
    end
    if not WorldMapFrame or not WorldMapFrame:IsShown() then
        return
    end
    chip:Show()
    UI.ApplyOverlayLevel(chip)
    if chip.Raise then
        chip:Raise()
    end
    if pickerButton then
        pickerButton:Show()
        UI.ApplyOverlayLevel(pickerButton)
        if pickerButton.Raise then
            pickerButton:Raise()
        end
    end
    UpdateChipText(state or UI.GetDisplayState())
end

local function EnsureChip()
    if chip or not WorldMapFrame then
        return chip
    end
    -- Parent to UIParent and use the map's own strata or higher, so a
    -- FULLSCREEN_DIALOG world map cannot swallow clicks or bury the panel.
    local template = BackdropTemplateMixin and "BackdropTemplate" or nil
    local anchor = WorldMapFrame.ScrollContainer or WorldMapFrame

    -- Put the stop picker in the corner so it is the first control players see.
    pickerButton = CreateFrame("Button", "WayorderMapPickerButton", UIParent, template)
    pickerButton:SetSize(128, 32)
    pickerButton:SetPoint("TOPRIGHT", anchor, "TOPRIGHT", -12, -12)
    UI.Draw.ApplyBackdrop(pickerButton, 0.08, 0.16, 0.22, 0.96, 0.35, 0.75, 1.0, 1)
    pickerButton.label = pickerButton:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    pickerButton.label:SetPoint("CENTER")
    pickerButton.label:SetText(L.UI_OPEN_PICKER)
    pickerButton.label:SetTextColor(0.85, 0.95, 1)
    UI.ApplyOverlayLevel(pickerButton)
    UI.BindTooltip(pickerButton, L.UI_OPEN_PICKER_TIP)
    pickerButton:SetScript("OnClick", function()
        UI.ShowPanel()
    end)

    chip = CreateFrame("Button", "WayorderMapLayerChip", UIParent, template)
    chip:SetSize(132, 32)
    chip:SetPoint("RIGHT", pickerButton, "LEFT", -6, 0)
    UI.Draw.ApplyBackdrop(chip, 0.07, 0.08, 0.10, 0.96, 0.40, 0.48, 0.55, 0.95)
    chip.label = chip:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    chip.label:SetPoint("CENTER")
    UI.ApplyOverlayLevel(chip)
    UI.BindTooltip(chip, function()
        if addon.GetEnabled() then
            return L.UI_LAYER_TIP_ON
        end
        return L.UI_LAYER_TIP_OFF
    end)
    chip:SetScript("OnClick", function()
        UI.ToggleLayer()
    end)
    -- Created on UIParent; keep hidden until the world map is open.
    pickerButton:Hide()
    chip:Hide()
    return chip
end

local function RegisterProvider()
    if providerRegistered or not WorldMapFrame or not WorldMapFrame.AddDataProvider then
        return
    end
    local mixin = MapCanvasDataProviderMixin
    local provider
    if mixin and CreateFromMixins then
        provider = CreateFromMixins(mixin)
    else
        provider = {}
    end
    function provider:OnAdded(mapCanvas)
        self:GetMap() -- keep mixin happy when present
    end
    function provider:RemoveAllData()
        HideAll()
    end
    function provider:RefreshAllData()
        UI.RefreshWorldMap()
    end
    function provider:OnMapChanged()
        UI.RefreshWorldMap()
    end
    function provider:OnCanvasScaleChanged()
        UI.RefreshWorldMap()
    end
    function provider:OnShow()
        UI.RefreshWorldMap()
    end
    WorldMapFrame:AddDataProvider(provider)
    providerRegistered = true
end

local function HookFallback()
    if hooked or not WorldMapFrame then
        return
    end
    hooked = true
    if WorldMapFrame.HookScript then
        WorldMapFrame:HookScript("OnShow", function()
            UI.RefreshWorldMap()
        end)
        WorldMapFrame:HookScript("OnHide", function()
            HideAll()
            if chip then
                chip:Hide()
            end
            if pickerButton then
                pickerButton:Hide()
            end
            if UI.HidePanel then
                UI.HidePanel()
            end
        end)
    end
    if hooksecurefunc then
        pcall(hooksecurefunc, WorldMapFrame, "OnMapChanged", function()
            UI.RefreshWorldMap()
        end)
        if WorldMapFrame.ScrollContainer then
            pcall(hooksecurefunc, WorldMapFrame.ScrollContainer, "SetZoomTarget", function()
                UI.RefreshWorldMap()
            end)
        end
    end
end

function UI.InitWorldMap()
    UI.EnsureWorldMapLoaded()
    if not WorldMapFrame then
        return
    end
    EnsureOverlay()
    EnsureChip()
    RegisterProvider()
    HookFallback()
    UI.RefreshWorldMap()
end
