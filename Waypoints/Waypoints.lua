-- Wayorder: official user waypoints and super-tracking only.
-- Does not call unconfirmed navigation APIs. Does not report a fake super-track success.
local addonName, addon = ...
local Waypoints = {}
addon.Waypoints = Waypoints

local lastResult = { ok = false, reason = nil, message = nil, superTrackConfirmed = nil }
-- True only while the current official user waypoint was written by Wayorder.
local owned = false
local expectedMap, expectedX, expectedY

function Waypoints.GetLastResult()
    return lastResult
end

function Waypoints.HasUserWaypoint()
    if C_Map and C_Map.HasUserWaypoint then
        return not not C_Map.HasUserWaypoint()
    end
    return false
end

function Waypoints.IsOwned()
    return owned and Waypoints.HasUserWaypoint()
end

local function Remember(ok, reason, message, superTrackConfirmed)
    lastResult = {
        ok = ok,
        reason = reason,
        message = message,
        superTrackConfirmed = superTrackConfirmed,
    }
    addon.Util.Notify("DISPLAY_UPDATED")
    return ok, reason, lastResult
end

local function RememberExpected(uiMapID, x, y)
    owned = true
    expectedMap = uiMapID
    expectedX = x
    expectedY = y
end

local function ClearOwnership()
    owned = false
    expectedMap, expectedX, expectedY = nil, nil, nil
end

-- Called on USER_WAYPOINT_UPDATED so a player-placed pin is not treated as ours.
function Waypoints.OnUserWaypointUpdated()
    if not Waypoints.HasUserWaypoint() then
        ClearOwnership()
        return
    end
    if not owned then
        return
    end
    local point = Waypoints.GetCurrentUserPoint()
    if not point or expectedMap == nil then
        ClearOwnership()
        return
    end
    if point.uiMapID ~= expectedMap then
        ClearOwnership()
        return
    end
    local dx = (point.x or 0) - (expectedX or 0)
    local dy = (point.y or 0) - (expectedY or 0)
    if (dx * dx + dy * dy) > (0.002 * 0.002) then
        ClearOwnership()
    end
end

-- Try to super-track a user waypoint. Absence of confirmation is not treated as success.
local function TrySuperTrackUserWaypoint()
    if not C_SuperTrack or not C_SuperTrack.SetSuperTrackedUserWaypoint then
        return false
    end
    C_SuperTrack.SetSuperTrackedUserWaypoint(true)
    if C_SuperTrack.IsSuperTrackingUserWaypoint then
        return not not C_SuperTrack.IsSuperTrackingUserWaypoint()
    end
    return false
end

function Waypoints.SetToCoords(uiMapID, x, y, questID)
    if not addon.Util.IsReadable(uiMapID) or not addon.Util.IsReadable(x) or not addon.Util.IsReadable(y) then
        return Remember(false, addon.REASON_MISSING_COORDS, addon.L.NO_COORDS, nil)
    end
    if not C_Map or not C_Map.CanSetUserWaypointOnMap or not C_Map.SetUserWaypoint then
        return Remember(false, addon.REASON_SET_FAILED, addon.L.WAYPOINT_FAIL, nil)
    end
    if not C_Map.CanSetUserWaypointOnMap(uiMapID) then
        return Remember(false, addon.REASON_CANNOT_SET_ON_MAP, addon.L.CANNOT_SET, nil)
    end
    local point = addon.Util.MakeUiMapPoint(uiMapID, x, y)
    local wasSet = C_Map.SetUserWaypoint(point)
    if not wasSet then
        return Remember(false, addon.REASON_SET_FAILED, addon.L.WAYPOINT_FAIL, nil)
    end
    RememberExpected(uiMapID, x, y)
    if questID and C_SuperTrack and C_SuperTrack.SetSuperTrackedQuestID then
        C_SuperTrack.SetSuperTrackedQuestID(questID)
    end
    local st = TrySuperTrackUserWaypoint()
    if st then
        return Remember(true, nil, addon.L.WAYPOINT_SET, true)
    end
    return Remember(true, addon.REASON_SUPERTRACK_UNCONFIRMED, addon.L.WAYPOINT_SET_NO_ST, false)
end

function Waypoints.SetToStop(stop)
    if not stop then
        return Remember(false, addon.REASON_NO_STOPS, addon.L.NO_STOPS, nil)
    end
    local mapId = stop.mapId or stop.uiMapID
    local questId = stop.questId or stop.questID
    if not addon.Util.HasReadableCoords(stop) then
        return Remember(false, addon.REASON_MISSING_COORDS, addon.L.NO_COORDS, nil)
    end
    return Waypoints.SetToCoords(mapId, stop.x, stop.y, questId)
end

-- Set the official pin to the current segment's settable endpoint.
-- Same logic used by /wayorder pick; the player UI must call this rather
-- than inventing a second waypoint path.
function Waypoints.SetToCurrentSegment()
    if not addon.GetEnabled or not addon.GetEnabled() then
        return Remember(false, addon.REASON_DISABLED, addon.L.DISABLED, nil)
    end
    local state = addon.UI.GetDisplayState()
    local seg = state.minimap and state.minimap.currentSegment
    if not seg or not seg.legs then
        return nil
    end
    local j
    for j = #seg.legs, 1, -1 do
        local leg = seg.legs[j]
        local to = leg.to or {}
        local mapId = to.mapId or leg.uiMapID
        local x = to.x or leg.x
        local y = to.y or leg.y
        if mapId and x and y then
            return Waypoints.SetToCoords(mapId, x, y)
        end
    end
    return nil
end

function Waypoints.Clear()
    if C_Map and C_Map.ClearUserWaypoint then
        C_Map.ClearUserWaypoint()
    end
    ClearOwnership()
    return Remember(true, nil, addon.L.WAYPOINT_CLEAR, nil)
end

-- Hide-layer helper: only clear a pin Wayorder itself wrote.
function Waypoints.ClearIfOwned()
    if not Waypoints.IsOwned() then
        return false
    end
    Waypoints.Clear()
    return true
end

function Waypoints.GetCurrentUserPoint()
    if not C_Map or not C_Map.GetUserWaypoint or not Waypoints.HasUserWaypoint() then
        return nil
    end
    local point = C_Map.GetUserWaypoint()
    if not point then
        return nil
    end
    local x, y = addon.Util.VectorXY(point.position)
    if not addon.Util.IsReadable(point.uiMapID) or x == nil then
        return nil
    end
    return { uiMapID = point.uiMapID, x = x, y = y, z = point.z }
end
