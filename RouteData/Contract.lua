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

The route team registers: Wayorder.RouteData.RegisterPlanner(fn)
where fn(request) returns a RouteResult. The plugin must not invent visitOrder.

------------------------------------------------------------------------
UI display snapshot (Wayorder.UI.GetDisplayState)
------------------------------------------------------------------------
See UI/DisplayData.lua. World map shows the whole trip; minimap shows the
current segment only. offRoute.forceReroute = false in Phase 1.
]]

local addonName, addon = ...
local Contract = {}
addon.RouteContract = Contract

function Contract.Version()
    return addon.CONTRACT_VERSION
end
