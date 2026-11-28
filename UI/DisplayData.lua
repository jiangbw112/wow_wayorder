-- Wayorder: read-only display snapshot for the UI team.
-- World map consumes the selected result's segments[].legs.
-- Minimap draws only the current segment, derived from visitOrder + player
-- position. RouteResult.currentLegIndex is a planner placeholder and is
-- not authoritative. Presentation belongs to the UI team; this module
-- does not draw the world map.
local addonName, addon = ...

addon.UI = addon.UI or {}
local UI = addon.UI

local L = addon.L or {}
local STATUS_LABEL = {
    visited = L.PROGRESS_VISITED or "已过",
    current = L.PROGRESS_CURRENT or "当前",
    pending = L.PROGRESS_PENDING or "未到",
}

local function StopLookup(destinations)
    local byId = {}
    local i
    for i = 1, #destinations do
        local s = destinations[i]
        if s.id then
            byId[s.id] = s
        end
    end
    return byId
end

local function PlayerPos()
    local pos = addon.Util.GetPlayerMapPosition()
    if not pos or pos.x == nil or pos.y == nil then
        return nil
    end
    return { mapId = pos.uiMapID or pos.mapId, x = pos.x, y = pos.y }
end

local function EnrichStops(derived, destinations, visitOrder)
    local byId = StopLookup(destinations)
    local out = {}
    local i
    local src = derived or {}
    if #src == 0 and visitOrder then
        for i = 1, #visitOrder do
            src[i] = { id = visitOrder[i], status = "pending", statusLabel = STATUS_LABEL.pending, visitIndex = i }
        end
    end
    for i = 1, #src do
        local d = src[i]
        local meta = byId[d.id] or {}
        out[i] = {
            id = d.id,
            status = d.status or "pending",
            statusLabel = d.statusLabel or STATUS_LABEL[d.status or "pending"] or STATUS_LABEL.pending,
            visitIndex = d.visitIndex or i,
            source = meta.source,
            questId = meta.questId,
            mapId = meta.mapId,
            x = meta.x,
            y = meta.y,
            label = meta.label,
            hasOfficialCoords = not not meta.hasOfficialCoords,
            missingCoordsReason = meta.missingCoordsReason,
            coordSource = meta.coordSource,
        }
    end
    return out
end

local function FirstSettable(segment)
    if not segment or not segment.legs then
        return nil
    end
    local j
    -- Prefer the segment destination so the official pin points at the next stop.
    for j = #segment.legs, 1, -1 do
        local leg = segment.legs[j]
        if leg.canSetWaypoint then
            return leg
        end
    end
    return nil
end

function UI.GetDisplayState()
    local rawStops = addon.Destinations.GetStops()
    local focus = addon.Destinations.GetFocus()
    local result, selectedAlt = addon.RouteData.GetSelectedResult()
    local bundle = addon.RouteData.GetLastBundle()
    local wp = addon.Waypoints.GetLastResult() or {}

    local destinations = {}
    local i
    for i = 1, #rawStops do
        local s = rawStops[i]
        local id = s.id or s.stopId
        destinations[i] = {
            index = i,
            id = id,
            source = s.source or s.kind,
            label = s.label or s.title,
            questId = s.questId or s.questID,
            mapId = s.mapId or s.uiMapID,
            x = s.x,
            y = s.y,
            hasOfficialCoords = not not s.hasOfficialCoords,
            missingCoordsReason = s.missingCoordsReason,
            coordSource = s.coordSource,
            isFocus = (focus and (focus.id or focus.stopId) == id) or false,
        }
    end

    local visitOrder = {}
    local segments = {}
    local status
    local derivedStops, currentIdx, currentSegment
    if result then
        status = result.status
        visitOrder = result.visitOrder or {}
        segments = result.segments or {}
        if addon.Planner and addon.Planner.DeriveProgress then
            derivedStops, currentIdx, currentSegment = addon.Planner.DeriveProgress(result, PlayerPos())
        end
    end
    local stops = EnrichStops(derivedStops, destinations, visitOrder)

    local currentWaypoint = FirstSettable(currentSegment)
    local arrowTarget = nil
    if currentWaypoint then
        arrowTarget = {
            mapId = currentWaypoint.uiMapID or (currentWaypoint.to and currentWaypoint.to.mapId),
            uiMapID = currentWaypoint.uiMapID or (currentWaypoint.to and currentWaypoint.to.mapId),
            x = currentWaypoint.x or (currentWaypoint.to and currentWaypoint.to.x),
            y = currentWaypoint.y or (currentWaypoint.to and currentWaypoint.to.y),
        }
    elseif focus and addon.Util.HasReadableCoords(focus) then
        arrowTarget = focus
    end
    local arrow = addon.Arrow.Update(arrowTarget)

    local alternatives = {}
    if bundle and bundle.alternatives then
        for i = 1, #bundle.alternatives do
            local a = bundle.alternatives[i]
            alternatives[i] = {
                id = a.id,
                profile = a.profile,
                title = a.title,
                traits = a.traits or {},
                totalEstSeconds = a.totalEstSeconds,
                selected = (a.id == addon.RouteData.GetSelectedId()),
            }
        end
    end

    -- Do not write `GetEnabled() or true`: a real false would be swallowed.
    local layerOn = true
    if addon.GetEnabled then
        layerOn = not not addon.GetEnabled()
    end

    return {
        contractVersion = "0.1",
        enabled = layerOn,
        status = status,
        visitOrder = visitOrder,
        segments = segments,
        stops = stops,
        destinations = destinations,
        stopLimit = {
            count = #rawStops,
            defaultLimit = addon.SOFT_STOP_LIMIT,
            hardLimit = addon.HARD_STOP_LIMIT,
        },
        worldMapRoute = {
            visitOrder = visitOrder,
            segments = segments,
        },
        minimap = {
            currentSegment = currentSegment,
            currentStopId = currentSegment and currentSegment.toStopId or (stops[currentIdx or 1] and stops[currentIdx or 1].id) or (focus and (focus.id or focus.stopId)) or nil,
        },
        alternatives = alternatives,
        selectedId = addon.RouteData.GetSelectedId(),
        selectedTitle = selectedAlt and selectedAlt.title or nil,
        needsApproximateConfirmation = bundle and bundle.needsApproximateConfirmation or false,
        waypoint = {
            hasUserWaypoint = addon.Waypoints.HasUserWaypoint(),
            ok = wp.ok,
            reason = wp.reason,
            message = wp.message,
            superTrackConfirmed = wp.superTrackConfirmed,
        },
        arrow = {
            visible = not not arrow.visible,
            heading = arrow.heading,
            facing = arrow.facing,
            deviation = arrow.deviation,
            hiddenReason = arrow.hiddenReason,
        },
        route = result,
        -- Pass-through of RouteResult.hearth; do not invent a parallel schema.
        hearth = result and result.hearth or nil,
        offRoute = {
            detected = nil,
            forceReroute = false,
        },
    }
end
