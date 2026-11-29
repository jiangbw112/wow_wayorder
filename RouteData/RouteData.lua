-- Wayorder: assemble a 0.1 RouteRequest and consume RouteResult / alternatives.
-- The planner itself lives in Planner.lua and registers on load.
local addonName, addon = ...
local RouteData = addon.RouteData or {}
addon.RouteData = RouteData

local planner
local lastRequest
local lastResult
local lastBundle
local selectedId
local allowApproximate = false

function RouteData.RegisterPlanner(fn)
    planner = fn
end

function RouteData.HasPlanner()
    return planner ~= nil or (addon.Planner and addon.Planner.Plan ~= nil)
end

function RouteData.GetLastRequest()
    return lastRequest
end

function RouteData.GetLastResult()
    return lastResult
end

function RouteData.GetLastBundle()
    return lastBundle
end

function RouteData.GetSelectedId()
    return selectedId
end

-- Drop the last plan so the UI no longer draws a route. Does not touch
-- Destinations or official user waypoints; UI.ClearAll coordinates those.
function RouteData.Clear()
    lastRequest = nil
    lastResult = nil
    lastBundle = nil
    selectedId = nil
    allowApproximate = false
    addon.Util.Notify("DISPLAY_UPDATED")
end

function RouteData.GetSelectedResult()
    if lastBundle and lastBundle.alternatives then
        local i
        for i = 1, #lastBundle.alternatives do
            local alt = lastBundle.alternatives[i]
            if alt.id == selectedId then
                return alt.result, alt
            end
        end
        if lastBundle.primary then
            return lastBundle.primary, lastBundle.alternatives[1]
        end
    end
    return lastResult, nil
end

function RouteData.SetAllowApproximate(value)
    allowApproximate = not not value
end

function RouteData.GetAllowApproximate()
    return allowApproximate
end

function RouteData.NeedsApproximateConfirmation(stopCount)
    stopCount = stopCount or addon.Destinations.Count()
    return stopCount >= 9 and stopCount <= addon.HARD_STOP_LIMIT and not allowApproximate
end

local function MapSource(source)
    if source == "quest_progress" then
        return "quest_objective"
    end
    if source == "map_point" then
        return "user"
    end
    return source
end

local function DiscoveredIds(snapshot)
    local ids = {}
    if not snapshot or not snapshot.nodes then
        return ids
    end
    local i
    for i = 1, #snapshot.nodes do
        local n = snapshot.nodes[i]
        if n.nodeID and n.isUndiscovered == false then
            ids[#ids + 1] = n.nodeID
        end
    end
    return ids
end

function RouteData.BuildRequest(opts)
    opts = opts or {}
    local pos = addon.Util.GetPlayerMapPosition() or {}
    local origin
    if pos.uiMapID and pos.x ~= nil and pos.y ~= nil then
        origin = { mapId = pos.uiMapID, x = pos.x, y = pos.y }
    end
    local raw = addon.Destinations.GetStops()
    local stops = {}
    local i
    for i = 1, #raw do
        local s = raw[i]
        stops[i] = {
            id = s.id or s.stopId,
            source = MapSource(s.source or s.kind),
            questId = s.questId or s.questID,
            mapId = s.mapId or s.uiMapID,
            x = s.x,
            y = s.y,
            label = s.label or s.title,
        }
    end
    local extraMaps = {}
    local j
    for j = 1, #stops do
        if stops[j].mapId then
            extraMaps[#extraMaps + 1] = stops[j].mapId
        end
    end
    local snapshot
    if addon.Taxi.RefreshDiscovery then
        snapshot = addon.Taxi.RefreshDiscovery(pos.uiMapID, extraMaps)
    else
        snapshot = addon.Taxi.Snapshot(pos.uiMapID, extraMaps)
    end
    local discovered
    if addon.Taxi.DiscoveredNodeIDs then
        discovered = addon.Taxi.DiscoveredNodeIDs(snapshot and snapshot.nodes)
    else
        discovered = DiscoveredIds(snapshot)
    end
    local bindLocation
    if addon.Util.BindLocation then
        bindLocation = addon.Util.BindLocation()
    end
    local cooldownKnown, hearthReady, cooldownRemaining
    if addon.Util.HearthCooldown then
        cooldownKnown, hearthReady, cooldownRemaining = addon.Util.HearthCooldown()
    end
    local request = {
        origin = origin,
        stops = stops,
        player = {
            faction = addon.Util.PlayerFaction(),
            level = addon.Util.PlayerLevel(),
            classToken = addon.Util.PlayerClassToken(),
            discoveredTaxiNodes = discovered,
            -- ruleSet values must be confirmed in-game; "normal" is the safe default.
            ruleSet = (WayorderDB and WayorderDB.ruleSet) or "normal",
            avoidHostilePlayers = not not (WayorderDB and WayorderDB.avoidHostilePlayers),
            bindLocation = bindLocation,
            hearthCooldownKnown = cooldownKnown or nil,
            hearthReady = hearthReady,
            hearthCooldownRemaining = cooldownRemaining,
        },
        taxi = snapshot,
        allowApproximateOrder = opts.allowApproximateOrder or allowApproximate or nil,
    }
    return request
end

function RouteData.Pick(indexOrId)
    if not lastBundle or not lastBundle.alternatives then
        return nil
    end
    local alts = lastBundle.alternatives
    local chosen
    local n = tonumber(indexOrId)
    if n and alts[n] then
        chosen = alts[n]
    else
        local i
        for i = 1, #alts do
            if alts[i].id == tostring(indexOrId) then
                chosen = alts[i]
                break
            end
        end
    end
    if not chosen then
        return nil
    end
    selectedId = chosen.id
    lastResult = chosen.result
    addon.Util.Notify("DISPLAY_UPDATED")
    return chosen
end

function RouteData.RequestRoute(opts)
    opts = opts or {}
    local request = RouteData.BuildRequest(opts)
    lastRequest = request

    if RouteData.NeedsApproximateConfirmation(#request.stops) and not opts.allowApproximateOrder and not opts.skipPrompt then
        lastBundle = {
            primary = nil,
            alternatives = {},
            needsApproximateConfirmation = true,
            stopCount = #request.stops,
        }
        lastResult = nil
        selectedId = nil
        addon.Util.Notify("DISPLAY_UPDATED")
        return nil, lastBundle
    end

    if not RouteData.HasPlanner() then
        local failed = {
            contractVersion = "0.1",
            status = "infeasible",
            ok = false,
            reason = addon.REASON_NO_PLANNER,
            message = addon.L.NO_PLANNER,
            visitOrder = {},
            segments = {},
            legs = {},
            warnings = {},
            defaultStopLimit = addon.SOFT_STOP_LIMIT,
            hardStopLimit = addon.HARD_STOP_LIMIT,
            stopCount = #request.stops,
        }
        lastResult = failed
        lastBundle = { primary = failed, alternatives = {} }
        selectedId = nil
        addon.Util.Notify("DISPLAY_UPDATED")
        return failed, lastBundle
    end

    local bundle
    if addon.Planner and addon.Planner.PlanBundle then
        bundle = addon.Planner.PlanBundle(request)
    else
        local fn = planner or (addon.Planner and addon.Planner.Plan)
        local result = fn(request)
        bundle = { primary = result, alternatives = {}, needsApproximateConfirmation = false }
        if result and result.status == "ok" then
            bundle.alternatives = {{
                id = "alt1",
                title = "建议路线",
                traits = {},
                totalEstSeconds = result.totalEstSeconds,
                result = result,
            }}
        end
    end
    lastBundle = bundle
    if bundle.alternatives and #bundle.alternatives > 0 then
        selectedId = bundle.alternatives[1].id
        lastResult = bundle.alternatives[1].result
    else
        selectedId = nil
        lastResult = bundle.primary
    end
    addon.Util.Notify("DISPLAY_UPDATED")
    return lastResult, bundle
end
