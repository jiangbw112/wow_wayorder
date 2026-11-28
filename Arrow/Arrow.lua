-- Wayorder: heading data for the official or debug arrow.
-- Hidden in instances, when values are unreadable, or when disabled.
-- Off-route does not force the waypoint back.
local addonName, addon = ...
local Arrow = {}
addon.Arrow = Arrow

local state = {
    visible = false,
    heading = nil,
    facing = nil,
    deviation = nil,
    hiddenReason = "NO_TARGET",
}

local function Hide(reason)
    state.visible = false
    state.heading = nil
    state.facing = nil
    state.deviation = nil
    state.hiddenReason = reason
    return state
end

local function ReadableNumber(v)
    return type(v) == "number" and addon.Util.IsReadable(v)
end

local function WorldPos(uiMapID, x, y)
    if not C_Map or not C_Map.GetWorldPosFromMapPos then
        return nil
    end
    if not ReadableNumber(uiMapID) or not ReadableNumber(x) or not ReadableNumber(y) then
        return nil
    end
    local position
    if CreateVector2D then
        position = CreateVector2D(x, y)
    else
        position = { x = x, y = y }
    end
    local continentID, worldPosition = C_Map.GetWorldPosFromMapPos(uiMapID, position)
    local wx, wy = addon.Util.VectorXY(worldPosition)
    if not ReadableNumber(continentID) or wx == nil then
        return nil
    end
    return continentID, wx, wy
end

function Arrow.GetState()
    return state
end

-- Target is { uiMapID, x, y }. Returns the updated state table.
function Arrow.Update(target)
    if addon.GetEnabled and not addon.GetEnabled() then
        return Hide(addon.REASON_DISABLED)
    end
    local mapId = target and (target.uiMapID or target.mapId)
    if not target or not ReadableNumber(mapId) or not ReadableNumber(target.x) or not ReadableNumber(target.y) then
        return Hide("NO_TARGET")
    end
    if not GetPlayerFacing then
        return Hide("NO_TARGET")
    end
    local facing = GetPlayerFacing()
    if facing == nil then
        -- Documented as nil in instanced content.
        return Hide("INSTANCE")
    end
    if not ReadableNumber(facing) then
        return Hide("SECRET")
    end
    local player = addon.Util.GetPlayerMapPosition()
    if not player or not ReadableNumber(player.x) or not ReadableNumber(player.y) then
        return Hide(addon.REASON_NO_PLAYER_POSITION)
    end
    local pc, px, py = WorldPos(player.uiMapID, player.x, player.y)
    local tc, tx, ty = WorldPos(mapId, target.x, target.y)
    if not pc or not tc or pc ~= tc then
        return Hide("NO_WORLD_POS")
    end
    local dx = tx - px
    local dy = ty - py
    if not ReadableNumber(dx) or not ReadableNumber(dy) then
        return Hide("SECRET")
    end
    -- World +y is north; GetPlayerFacing is 0 at north, increasing counterclockwise.
    local heading = math.atan2(-dx, dy)
    local deviation = heading - facing
    -- Normalize to [-pi, pi] without inventing helpers that touch unreadable values.
    local pi = math.pi
    while deviation > pi do
        deviation = deviation - (pi * 2)
    end
    while deviation < -pi do
        deviation = deviation + (pi * 2)
    end
    state.visible = true
    state.heading = heading
    state.facing = facing
    state.deviation = deviation
    state.hiddenReason = nil
    return state
end
