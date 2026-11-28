-- Wayorder: next-step hint, off-route prompt, and arrival confirmation.
-- Does not auto-move the character. Off-route never force-reroutes.
local addonName, addon = ...
addon.UI = addon.UI or {}
local UI = addon.UI
local L = addon.L

local bar
local label
local replanButton
local arrivalUntil = 0
local dismissedArrival = false
local lastVisitedCount = 0
local lastRouteToken
local OFFROUTE_YARDS = 120

local function InLowInterference()
    if UnitAffectingCombat and UnitAffectingCombat("player") then
        return true
    end
    if CinematicFrame and CinematicFrame:IsShown() then
        return true
    end
    if MovieFrame and MovieFrame:IsShown() then
        return true
    end
    if GossipFrame and GossipFrame:IsShown() then
        return true
    end
    if QuestFrame and QuestFrame:IsShown() then
        return true
    end
    return false
end

local function RouteToken(state)
    if not state then
        return nil
    end
    local parts = { state.selectedId or "", table.concat(state.visitOrder or {}, ",") }
    return table.concat(parts, "|")
end

local function VisitedCount(state)
    local n = 0
    local stops = state and state.stops or {}
    local i
    for i = 1, #stops do
        if stops[i].status == "visited" then
            n = n + 1
        end
    end
    return n
end

local function AllArrived(state)
    local stops = state and state.stops or {}
    if #stops == 0 then
        return false
    end
    local last = stops[#stops]
    if last.status == "visited" then
        return true
    end
    if last.status ~= "current" then
        return false
    end
    local i
    for i = 1, #stops - 1 do
        if stops[i].status ~= "visited" then
            return false
        end
    end
    local pos = addon.Util.GetPlayerMapPosition()
    if not pos or pos.x == nil or not last.mapId then
        return false
    end
    if pos.uiMapID ~= last.mapId then
        return false
    end
    local dx, dy = (last.x or 0) - pos.x, (last.y or 0) - pos.y
    -- Same map-unit epsilon the planner uses to mark arrival.
    return math.sqrt(dx * dx + dy * dy) <= 0.04
end

local function EnsureBar()
    if bar then
        return bar
    end
    local template = BackdropTemplateMixin and "BackdropTemplate" or nil
    bar = CreateFrame("Frame", "WayorderHintBar", UIParent, template)
    bar:SetSize(560, 32)
    bar:SetPoint("BOTTOM", UIParent, "BOTTOM", 0, 220)
    bar:SetFrameStrata("MEDIUM")
    bar:SetMovable(true)
    bar:EnableMouse(true)
    bar:RegisterForDrag("LeftButton")
    bar:SetScript("OnDragStart", bar.StartMoving)
    bar:SetScript("OnDragStop", bar.StopMovingOrSizing)
    UI.Draw.ApplyBackdrop(bar, 0.07, 0.08, 0.10, 0.92, 0.40, 0.48, 0.55, 0.95)

    label = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    label:SetPoint("LEFT", 12, 0)
    label:SetPoint("RIGHT", -150, 0)
    label:SetJustifyH("LEFT")
    if label.SetWordWrap then
        label:SetWordWrap(false)
    end

    replanButton = UI.Draw.NewButton(bar, L.UI_REPLAN, 120, 22, function()
        UI.ReplanRemaining()
    end)
    replanButton:SetPoint("RIGHT", -8, 0)
    replanButton:Hide()
    bar:Hide()
    return bar
end

function UI.ResetArrivalState()
    arrivalUntil = 0
    dismissedArrival = false
end

function UI.IsArrivalDismissed()
    return dismissedArrival
end

function UI.RefreshHintBar()
    EnsureBar()
    local state = UI.GetDisplayState()
    local token = RouteToken(state)
    if token ~= lastRouteToken then
        lastRouteToken = token
        lastVisitedCount = VisitedCount(state)
        dismissedArrival = false
        arrivalUntil = 0
    end

    if not state or not state.enabled or dismissedArrival then
        bar:Hide()
        return
    end

    local status = state.status or (state.route and state.route.status)
    if status ~= "ok" then
        bar:Hide()
        return
    end

    if AllArrived(state) then
        if arrivalUntil == 0 then
            arrivalUntil = (GetTime and GetTime() or 0) + 4
        end
        local now = GetTime and GetTime() or 0
        if now >= arrivalUntil then
            dismissedArrival = true
            bar:Hide()
            addon.Waypoints.ClearIfOwned()
            UI.RefreshWorldMap()
            UI.RefreshMinimap()
            return
        end
        if InLowInterference() then
            bar:Hide()
            return
        end
        label:SetText(L.UI_ARRIVED)
        replanButton:Hide()
        bar:Show()
        return
    else
        arrivalUntil = 0
    end

    local visited = VisitedCount(state)
    if visited > lastVisitedCount then
        -- Update the count first so a nested DISPLAY_UPDATED (from Remove)
        -- cannot re-enter auto-replan on the same snapshot.
        lastVisitedCount = visited
        UI.ReplanRemaining({ silent = true })
        return
    end
    lastVisitedCount = visited

    if InLowInterference() then
        bar:Hide()
        return
    end

    local yards = UI.Draw.OffRouteYards(state)
    local off = yards and yards > OFFROUTE_YARDS
    local instruction = UI.Draw.DecorateInstruction(state, UI.Draw.CurrentInstruction(state))
    local text
    if off then
        text = L.UI_OFFROUTE
        if instruction and instruction ~= "" then
            text = text .. "  ·  " .. instruction
        else
            local detour = UI.Draw.CurrentDetourLabel(state)
            if detour then
                text = text .. "  ·  " .. detour
            end
        end
        replanButton:Show()
    else
        if instruction and instruction ~= "" then
            local provisional
            local legs = state.minimap.currentSegment and state.minimap.currentSegment.legs or {}
            local i
            for i = 1, #legs do
                if legs[i].confidence == "provisional" then
                    provisional = true
                    break
                end
            end
            if provisional then
                text = string.format(L.UI_NEXT, instruction .. "  ·  " .. L.UI_PROVISIONAL)
            else
                text = string.format(L.UI_NEXT, instruction)
            end
        else
            local detour = UI.Draw.CurrentDetourLabel(state)
            if detour then
                text = detour
            end
        end
        -- Hostile reminder stays a suffix; do not auto-reroute.
        local marks = UI.Draw.CollectHostileWarnings({ state.minimap.currentSegment })
        if marks and #marks > 0 then
            text = (text or "") 
            if text ~= "" then
                text = text .. "  ·  " .. L.UI_WARNING_HOSTILE
            else
                text = L.UI_WARNING_HOSTILE
            end
            replanButton:Show()
        else
            if off then
                replanButton:Show()
            else
                replanButton:Hide()
            end
        end
    end

    if not text or text == "" then
        bar:Hide()
        return
    end
    label:SetText(text)
    bar:Show()
end

function UI.InitHintBar()
    EnsureBar()
    UI.RefreshHintBar()
end
