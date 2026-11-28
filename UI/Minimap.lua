-- Wayorder: minimap overlay for the current segment only.
-- Positions use C_Minimap.GetViewRadius (official, Forever 16001) and
-- C_Map world coordinates. Does not call C_Navigation.
local addonName, addon = ...
addon.UI = addon.UI or {}
local UI = addon.UI
local L = addon.L

local overlay
local linePool = {}
local usedLines = 0
local instruction
local lastUpdate = 0

-- Fallback diameters (yards) when GetViewRadius is missing. Same outdoor
-- table used by common map libraries; prefer the official API.
local FALLBACK_RADIUS = {
    indoor = { [0] = 150, [1] = 120, [2] = 90, [3] = 60, [4] = 40, [5] = 25 },
    outdoor = { [0] = 233 + 1/3, [1] = 200, [2] = 166 + 2/3, [3] = 133 + 1/3, [4] = 100, [5] = 66 + 2/3 },
}

local function ViewRadius()
    if C_Minimap and C_Minimap.GetViewRadius then
        local r = C_Minimap.GetViewRadius()
        if addon.Util.IsReadable(r) and r and r > 0 then
            return r
        end
    end
    local zoom = Minimap and Minimap.GetZoom and Minimap:GetZoom() or 0
    local indoor = "outdoor"
    if GetCVar then
        local z = tonumber(GetCVar("minimapZoom"))
        if z and Minimap and Minimap.GetZoom and z ~= Minimap:GetZoom() then
            indoor = "indoor"
        end
    end
    local t = FALLBACK_RADIUS[indoor] or FALLBACK_RADIUS.outdoor
    return t[zoom] or t[0]
end

-- Convert a map point to a pixel offset from the minimap center.
-- Axes follow HereBeDragons: GetWorldPosFromMapPos x=north, y=west.
local function MinimapOffset(mapId, x, y, player)
    if not player or not Minimap then
        return nil
    end
    local Draw = UI.Draw
    local pc, pwx, pwy = Draw.WorldPos(player.uiMapID, player.x, player.y)
    local tc, twx, twy = Draw.WorldPos(mapId, x, y)
    if not pc or not tc or pc ~= tc then
        return nil
    end
    -- HBD pin x is west-axis, y is north-axis, offset = player - pin.
    local xDist = pwy - twy
    local yDist = pwx - twx
    if GetCVar and GetCVar("rotateMinimap") == "1" then
        local facing = GetPlayerFacing and GetPlayerFacing()
        if facing == nil or not addon.Util.IsReadable(facing) then
            return nil
        end
        local mapSin, mapCos = math.sin(facing), math.cos(facing)
        local dx, dy = xDist, yDist
        xDist = dx * mapCos - dy * mapSin
        yDist = dx * mapSin + dy * mapCos
    end
    local radius = ViewRadius()
    if not radius or radius <= 0 then
        return nil
    end
    local halfW = Minimap:GetWidth() / 2
    local halfH = Minimap:GetHeight() / 2
    local diffX, diffY = xDist / radius, yDist / radius
    local dist2 = diffX * diffX + diffY * diffY
    local limit = 0.92 * 0.92
    if dist2 > limit then
        local dist = math.sqrt(dist2)
        diffX = diffX / dist * 0.92
        diffY = diffY / dist * 0.92
    end
    return diffX * halfW, -diffY * halfH
end

local function EnsureOverlay()
    if overlay or not Minimap then
        return overlay
    end
    overlay = CreateFrame("Frame", "WayorderMinimapOverlay", Minimap)
    overlay:SetAllPoints()
    overlay:SetFrameStrata("MEDIUM")
    overlay:SetFrameLevel((Minimap.GetFrameLevel and Minimap:GetFrameLevel() or 0) + 8)
    overlay:EnableMouse(false)
    instruction = overlay:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    instruction:SetPoint("TOP", overlay, "BOTTOM", 0, -2)
    instruction:SetTextColor(0.90, 0.92, 0.94)
    if instruction.SetWordWrap then
        instruction:SetWordWrap(false)
    end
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

local function ReleaseUnused()
    local i
    for i = usedLines + 1, #linePool do
        linePool[i]:Hide()
    end
end

local function HideAll()
    usedLines = 0
    ReleaseUnused()
    if instruction then
        instruction:SetText("")
        instruction:Hide()
    end
end

local function confHasProvisional(legs)
    local i
    for i = 1, #legs do
        if legs[i].confidence == "provisional" then
            return true
        end
    end
    return false
end

local function DrawSegment(state)
    usedLines = 0
    if not overlay then
        return
    end
    if not UI.ShouldShowOverlays(state) then
        HideAll()
        return
    end
    local status = state.status or (state.route and state.route.status)
    if status ~= "ok" or not state.minimap or not state.minimap.currentSegment then
        HideAll()
        return
    end
    local player = addon.Util.GetPlayerMapPosition()
    if not player or player.x == nil then
        HideAll()
        return
    end
    local Draw = UI.Draw
    local legs = state.minimap.currentSegment.legs or {}
    local i, k
    for i = 1, #legs do
        local leg = legs[i]
        local style = Draw.LegStyle(leg, state.minimap.currentSegment)
        local conf = leg.confidence or state.minimap.currentSegment.confidence
        local alpha = (conf == "provisional") and Draw.PROVISIONAL_ALPHA or Draw.SOLID_ALPHA
        local path = Draw.LegPath(leg)
        for k = 1, #path - 1 do
            local x1, y1 = MinimapOffset(path[k].mapId, path[k].x, path[k].y, player)
            local x2, y2 = MinimapOffset(path[k + 1].mapId, path[k + 1].x, path[k + 1].y, player)
            if x1 and x2 then
                local line = AcquireLine()
                line:SetThickness(2.2)
                line:SetColorTexture(style.r, style.g, style.b, alpha)
                line:SetStartPoint("CENTER", overlay, x1, y1)
                line:SetEndPoint("CENTER", overlay, x2, y2)
            end
        end
    end
    ReleaseUnused()
    local text = Draw.DecorateInstruction(state, Draw.CurrentInstruction(state))
    if instruction then
        if text and text ~= "" then
            if confHasProvisional(legs) then
                instruction:SetText(string.format(L.UI_NEXT, text .. "  ·  " .. L.UI_PROVISIONAL))
            else
                instruction:SetText(string.format(L.UI_NEXT, text))
            end
            -- Hide the under-minimap sentence when the main hint bar is visible,
            -- unless the hint bar is suppressed (combat etc.). Keep a short cue.
            instruction:Show()
        else
            instruction:SetText("")
            instruction:Hide()
        end
    end
end

function UI.RefreshMinimap()
    if not Minimap then
        return
    end
    EnsureOverlay()
    local state = UI.GetDisplayState()
    DrawSegment(state)
end

local minimapButton

local function EnsureMinimapButton()
    if minimapButton or not Minimap then
        return minimapButton
    end
    -- Parent to the cluster / UIParent so the circular minimap mask does not clip it.
    local parent = _G.MinimapCluster or UIParent
    local template = BackdropTemplateMixin and "BackdropTemplate" or nil
    minimapButton = CreateFrame("Button", "WayorderMinimapButton", parent, template)
    minimapButton:SetSize(40, 28)
    minimapButton:SetPoint("TOPRIGHT", Minimap, "TOPLEFT", -6, 0)
    minimapButton:SetFrameStrata("MEDIUM")
    minimapButton:SetFrameLevel(((Minimap.GetFrameLevel and Minimap:GetFrameLevel()) or 0) + 16)
    minimapButton:EnableMouse(true)
    minimapButton:RegisterForClicks("LeftButtonUp")
    UI.Draw.ApplyBackdrop(minimapButton, 0.08, 0.16, 0.22, 0.96, 0.35, 0.75, 1.0, 1)
    minimapButton.label = minimapButton:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    minimapButton.label:SetPoint("CENTER")
    minimapButton.label:SetText(L.UI_MINIMAP_BUTTON)
    minimapButton.label:SetTextColor(0.85, 0.95, 1)
    minimapButton:SetScript("OnClick", function()
        UI.OpenSelector()
    end)
    minimapButton:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText(L.UI_MINIMAP_TIP, 1, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    minimapButton:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)
    minimapButton:Show()
    return minimapButton
end

function UI.InitMinimap()
    if not Minimap then
        return
    end
    EnsureOverlay()
    EnsureMinimapButton()
    if not overlay.ticker then
        overlay:SetScript("OnUpdate", function(_, elapsed)
            lastUpdate = lastUpdate + elapsed
            if lastUpdate < 0.12 then
                return
            end
            lastUpdate = 0
            UI.OnTick()
        end)
        overlay.ticker = true
    end
    if overlay.RegisterEvent then
        overlay:RegisterEvent("MINIMAP_UPDATE_ZOOM")
        overlay:SetScript("OnEvent", function()
            UI.RefreshMinimap()
        end)
    end
    UI.RefreshMinimap()
end
