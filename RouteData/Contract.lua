--[[
Wayorder RouteRequest / RouteResult
===================================
STATUS: 0.1 (ratified Phase 1 wire format).

This replaces 0.1-provisional as the field contract. The planner still accepts
the first-slice provisional request shape so the current installable addon keeps
working during the swap.

Coordinates are C_Map / C_QuestLog map-space (typically 0-1). Never invent a
coordinate when an official API or the player did not provide one. Static
transport /way values are zone-local 0-100 and are converted only after a
uiMapID is bound from live C_TaxiMap or a confirmed C_Map.GetMapInfo name match.

Output is display-only. Legs must never instruct the plugin to move the
character, click a flight master, or call TakeTaxiNode / other travel-execution
APIs. Mid-route danger is warn-only; do not auto-reroute.

------------------------------------------------------------------------
RouteRequest
------------------------------------------------------------------------
{
  contractVersion = "0.1",
  requestedAt     = number,             -- optional, GetTime()
  origin = {                            -- player start; required to plan
    mapId = number,                     -- uiMapID
    x     = number,                     -- C_Map 0-1
    y     = number,
  },
  player = {
    faction              = "alliance" | "horde" | "neutral" | string,
    level                = number or nil,
    classToken           = string or nil,  -- optional; e.g. "DRUID"
    discoveredTaxiNodes  = { number, ... } or nil,  -- optional; C_TaxiMap ids
    ruleSet              = string or nil,           -- exact API values TBD in-game
    avoidHostilePlayers  = boolean or nil,
    bindLocation         = string or nil,  -- unused in Phase 1 (hearth deferred)
  },
  stops = {
    {
      id                   = string,    -- stable in this request, e.g. "quest:123"
      source               = "quest_turnin" | "quest_objective" | "user",
      questId              = number or nil,
      mapId                = number or nil,
      x                    = number or nil,
      y                    = number or nil,
      label                = string or nil,
      hasOfficialCoords    = boolean or nil,
      missingCoordsReason  = string or nil,
    },
    ...
  },
  taxi = {                              -- adopted from the first-slice adapter; live C_TaxiMap snapshot
    mapID          = number or nil,
    nodes          = { { nodeID, name, uiMapID, x, y, faction, factionName, isUndiscovered, atlasName }, ... },
    atFlightMaster = boolean,
    reachable      = { { nodeID, name, uiMapID, x, y, state, slotIndex }, ... },
  },
  options = {
    defaultStopLimit       = 8,
    hardStopLimit          = 12,
    allowApproximateOrder  = boolean or nil,  -- 9-12 may be planned as approximate anyway
    avoidHostileTaxi       = true,            -- hard avoid of enemy flight points is always on
    avoidHostilePlayers    = boolean or nil,
  },
}

Compatibility aliases accepted on input (0.1-provisional / first slice):
  origin may be omitted; use player.uiMapID / player.x / player.y
  stop.id     <- stopId
  stop.source <- kind  (quest_progress -> quest_objective, map_point -> user)
  stop.questId <- questID
  stop.mapId  <- uiMapID
  stop.label  <- title
  player.faction may be "Alliance" / "Horde" (normalized)

------------------------------------------------------------------------
RouteResult
------------------------------------------------------------------------
{
  contractVersion = "0.1",
  dataVersion     = "0.1.0",            -- static transport pack
  status          = "ok" | "empty" | "over_cap" | "infeasible",
  ok              = boolean,            -- also kept so the first-slice plugin can read it
  reason          = string or nil,      -- machine-readable when ok is false
  message         = string,             -- human-readable, typically zhCN
  defaultStopLimit = 8,
  hardStopLimit    = 12,
  stopCount        = number,
  orderExact       = boolean or nil,    -- true when <= default cap; false for 9-12
  infeasibleReason = "no_path" | "hostile_block" | "missing_coords" | "too_many_stops" | nil,
  infeasibleMessage -- optional; message is the canonical text
  requestStopIds  = { string, ... },
  missingCoords   = {                   -- adopted from the first-slice adapter; stops skipped for lack of coords
    { stopId, title, reason },
  },
  visitOrder      = { string, ... },    -- stop ids, no origin; empty when not ok
  segments = {
    {
      fromStopId  = "origin" | string,
      toStopId    = string,
      estSeconds  = number or nil,      -- Phase 1 pack has no travel times; usually nil
      confidence  = "official" | "client" | "provisional",
      warnings    = { string, ... },    -- danger_zone | hostile_nearby | pvp_zone |
                                        -- low_confidence | untimed | stay_aboard | undiscovered_taxi
      legs = {
        {
          mode               = "walk" | "ride" | "flight" | "boat" | "zeppelin" | "tram" | "portal",
          from               = { id, mapId, x, y, label },
          to                 = { id, mapId, x, y, label },
          instruction        = string,  -- display only; player acts on it
          estSeconds         = number or nil,
          goldCost           = "unknown" | number,  -- copper when sourced
          confidence         = "official" | "client" | "provisional",
          requiresDiscovered = boolean,
          oneWay             = boolean,
          stayAboard         = boolean or nil,
          warnings           = { string, ... },
          -- compatibility / pin fields for the current display snapshot:
          kind, label, detail, fromStopId, toStopId,
          uiMapID, x, y, taxiNodeID, canSetWaypoint, warning, legIndex
        },
      },
    },
  },
  legs            = { ... },            -- flattened segments[].legs, for the current UI snapshot
  totalEstSeconds = number or nil,      -- nil if any leg is untimed (Phase 1 default)
  warnings        = { string, ... },    -- trip-level
}

Phase 1 does not emit hearth_hint or use the hearthstone. kind is a
compatibility projection of mode for the first-slice snapshot only:
  flight -> taxi, ride -> walk, zeppelin -> boat, tram/portal kept as themselves.
The ratified field is mode, not kind.

currentStopIndex and currentLegIndex are NOT part of this contract. The
display layer should derive the current stop/leg from visitOrder and the
player's position. The planner may fill currentLegIndex = 1 as a temporary
compatibility value for the first-slice snapshot; do not treat it as authoritative.

Reasons:
  NO_PLANNER          planner / static data not registered (should not occur once loaded)
  NO_STOPS            empty destination list          -> status empty
  MISSING_COORDS      no stop has usable coordinates  -> status infeasible
  STOP_LIMIT_EXCEEDED more than the hard cap          -> status over_cap
  NO_PLAYER_POSITION  player map position unreadable
  NO_PATH             no suggestion path with current data / hard avoid
  HOSTILE_BLOCK       blocked by enemy capital / flight point / guarded outpost
  PLANNER_ERROR       internal error; visitOrder left empty

Planner.Plan(request, profileName?) still returns one RouteResult, which
is useful for tests and single-profile calls. The official Phase 1 output
of a planning call is a RouteBundle from Planner.PlanBundle(request).
Wayorder.RouteData.RegisterPlanner(fn) may still receive a function that
returns one RouteResult. RouteData.RequestRoute returns
(selected RouteResult, RouteBundle). The plugin must not invent visitOrder.

------------------------------------------------------------------------
RouteBundle (official Phase 1 multi-route output)
------------------------------------------------------------------------
RouteRequest and RouteResult fields above are unchanged. alternatives is
official Phase 1 output, not a pending extension.

{
  primary = RouteResult,            -- default suggestion: alternatives[1].result
                                    -- when any alt exists; otherwise the failure result
  alternatives = {                  -- 0 to 3 truly distinct routes, never padded
    {
      id               = "alt1" | "alt2" | "alt3",  -- compacted after dedup, in keep order
      profile          = "fastest" | "fewer_transfers" | "avoid_hostile",
      title            = string,    -- zhCN: "最快（时间最可比）" /
                                    -- "少坐船或少换乘" / "更躲开敌对区域"
      traits           = { string, ... },  -- display bullets (time or untimed note,
                                           -- modes, transfer count, exact/approx order,
                                           -- warning kinds). Not a new RouteResult field.
      totalEstSeconds  = number or nil,    -- copy of result.totalEstSeconds
      result           = RouteResult,      -- full 0.1 result for this profile
    },
  },
  needsApproximateConfirmation = boolean,  -- the planner returns false; the addon
                                           -- adapter may set true and skip planning
                                           -- when there are 9-12 stops and the player
                                           -- has not confirmed approximate order
                                           -- (`/wayorder route confirm`).
}

Profile intent (internal weights only; never invent estSeconds):
  fastest           default / primary when it succeeds; comparable-time winner
  fewer_transfers   penalize non-walk/ride transfers and boat/zeppelin legs
  avoid_hostile     extra soft penalty near hostile / danger / PvP; hard avoid
                    of enemy capitals, enemy flight points, and guarded outposts
                    is always on for every profile

Dedup: two routes are the same when visitOrder and the sequence of leg
modes plus from/to node ids match. Keep the earlier profile (fastest,
then fewer_transfers, then avoid_hostile). If only one distinct walkable
suggestion exists, return exactly one entry. Never emit a near-duplicate
just to fill three slots.

If the fastest profile is not status "ok" (empty / over_cap / infeasible),
return that failure as primary and alternatives = {}. Do not invent
fallback routes.

selectedId is NOT part of RouteBundle or RouteResult. The addon stores it
after `/wayorder pick 1|2|3` (or an alt id) and GetDisplayState exposes
alternatives[] / selectedId / selectedTitle. Pick must only switch the
displayed RouteResult to the chosen alternative's result; it must not
replan or move the character.

------------------------------------------------------------------------
UI display snapshot (Wayorder.UI.GetDisplayState)
------------------------------------------------------------------------
See UI/DisplayData.lua. World map shows the whole trip; minimap shows the
current segment only. offRoute.forceReroute = false in Phase 1.
alternatives[] / selectedId / selectedTitle are official Phase 1 display
fields; the snapshot lists the bundle's alternatives and which one is picked.
]]

local addonName, addon = ...
local Contract = {}
addon.RouteContract = Contract

function Contract.Version()
    return addon.CONTRACT_VERSION
end
