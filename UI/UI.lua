-- Wayorder: player UI controller.
-- Opens the formal 航线 panel, keeps slash commands as a fallback, and
-- refreshes overlays from GetDisplayState() on DISPLAY_UPDATED.
local addonName, addon = ...
addon.UI = addon.UI or {}
local UI = addon.UI
local L = addon.L

local initialized = false

function UI.EnsureWorldMapLoaded()
    if WorldMapFrame then
        return true
    end
    if C_AddOns and C_AddOns.LoadAddOn then
        pcall(C_AddOns.LoadAddOn, "Blizzard_WorldMap")
    elseif LoadAddOn then
        pcall(LoadAddOn, "Blizzard_WorldMap")
    end
    return WorldMapFrame ~= nil
end

function UI.OpenWorldMap()
    UI.EnsureWorldMapLoaded()
    if not WorldMapFrame then
        return false
    end
    if WorldMapFrame:IsShown() then
        return true
    end
    if OpenWorldMap then
        OpenWorldMap()
        if WorldMapFrame:IsShown() then
            return true
        end
    end
    if ShowUIPanel then
        ShowUIPanel(WorldMapFrame)
        if WorldMapFrame:IsShown() then
            return true
        end
    end
    if ToggleWorldMap then
        ToggleWorldMap()
    end
    return WorldMapFrame:IsShown()
end

function UI.ShouldShowOverlays(state)
    state = state or UI.GetDisplayState()
    if not state or not state.enabled then
        return false
    end
    if UI.IsArrivalDismissed and UI.IsArrivalDismissed() then
        return false
    end
    local status = state.status or (state.route and state.route.status)
    return status == "ok"
end

function UI.PlanRoute(opts)
    opts = opts or {}
    local count = addon.Destinations.Count()
    if count <= addon.SOFT_STOP_LIMIT then
        addon.RouteData.SetAllowApproximate(false)
    end
    if opts.confirm then
        addon.RouteData.SetAllowApproximate(true)
    end
    UI.ResetArrivalState()
    local result, bundle = addon.RouteData.RequestRoute({
        allowApproximateOrder = opts.confirm or nil,
    })
    if bundle and bundle.needsApproximateConfirmation then
        return result, bundle
    end
    if result and (result.status == "ok" or result.ok) then
        addon.Waypoints.SetToCurrentSegment()
    end
    return result, bundle
end

local replanning = false

-- Drop arrived stops, then plan the remainder from the player's new origin.
function UI.ReplanRemaining(opts)
    if replanning then
        return
    end
    opts = opts or {}
    replanning = true
    local ok, err = pcall(function()
        local state = UI.GetDisplayState()
        local stops = state.stops or {}
        local i
        -- Walk backwards so Destinations.Remove by id stays valid.
        for i = #stops, 1, -1 do
            if stops[i].status == "visited" then
                addon.Destinations.Remove(stops[i].id)
            end
        end
        if addon.Destinations.Count() > 0 then
            UI.PlanRoute(opts)
        end
    end)
    replanning = false
    if not ok then
        error(err)
    end
end

function UI.PickAlternative(indexOrId)
    local chosen = addon.RouteData.Pick(indexOrId)
    if not chosen then
        addon.Util.Print(L.ROUTE_NO_ALTS)
        return nil
    end
    -- Same post-pick path as /wayorder pick: switch display, then set the
    -- official waypoint from the new current segment.
    addon.Waypoints.SetToCurrentSegment()
    return chosen
end

function UI.AddMapPin()
    local pin = addon.Waypoints.GetCurrentUserPoint()
    if not pin then
        addon.Util.Print(L.NEED_PIN)
        if UI.IsPanelShown and UI.IsPanelShown() then
            -- Leave the existing panel message; Destinations did not change.
        end
        return false
    end
    local ok, reason = addon.Destinations.AddMapPoint(pin.uiMapID, pin.x, pin.y, "地图选点")
    if not ok and reason == "HARD_LIMIT" then
        addon.Util.Print(L.HARD_LIMIT)
    elseif not ok and reason == "ALREADY" then
        addon.Util.Print(L.ALREADY)
    elseif ok then
        addon.Util.Print(L.ADDED)
        if reason == "SOFT_LIMIT" then
            addon.Util.Print(L.SOFT_LIMIT)
        end
    end
    return ok
end

function UI.AddHere()
    local pos = addon.Util.GetPlayerMapPosition()
    if not pos or pos.x == nil then
        addon.Util.Print(L.NEED_POS)
        return false
    end
    local ok, reason = addon.Destinations.AddMapPoint(pos.uiMapID, pos.x, pos.y, "当前位置")
    if not ok and reason == "HARD_LIMIT" then
        addon.Util.Print(L.HARD_LIMIT)
    elseif ok then
        addon.Util.Print(L.ADDED)
        if reason == "SOFT_LIMIT" then
            addon.Util.Print(L.SOFT_LIMIT)
        end
    end
    return ok
end

-- Clear stops (including map pins), the planned RouteBundle, and the official
-- C_Map user waypoint. Does not touch Questie or other addons' markers.
function UI.ClearAll()
    if UI.SetSuppressPrefill then
        UI.SetSuppressPrefill(true)
    end
    if UI.ResetArrivalState then
        UI.ResetArrivalState()
    end
    addon.Destinations.Clear()
    addon.RouteData.Clear()
    addon.Waypoints.Clear()
end

function UI.OpenSelector()
    UI.Init()
    UI.OpenWorldMap()
    UI.ShowPanel()
end

function UI.Refresh()
    if not initialized then
        return
    end
    UI.RefreshPanel()
    UI.RefreshWorldMap()
    UI.RefreshMinimap()
    UI.RefreshHintBar()
    UI.RefreshMapChip()
end

function UI.OnTick()
    if not initialized then
        return
    end
    -- Position-sensitive pieces only; the panel is event-driven.
    UI.RefreshMinimap()
    UI.RefreshHintBar()
end

function UI.Show()
    UI.OpenSelector()
end

function UI.Toggle()
    UI.Init()
    if UI.IsPanelShown() then
        UI.HidePanel()
        return
    end
    UI.OpenSelector()
end

function UI.Init()
    if initialized then
        return
    end
    initialized = true
    UI.InitWorldMap()
    UI.InitMinimap()
    UI.InitHintBar()
    UI.Refresh()
end

addon.Util.Register("DISPLAY_UPDATED", function()
    UI.Refresh()
end)
