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
    discoveredTaxiNodes  = { number, ... } or nil,  -- optional; C_TaxiMap ids of confirmed discovered nodes
    ruleSet              = string or nil,           -- exact API values TBD in-game
    avoidHostilePlayers  = boolean or nil,
    bindLocation         = string or nil,  -- GetBindLocation(); Phase 1 hearth uses this
    hearthCooldownKnown  = boolean or nil, -- plugin should set true when official cooldown was readable
    hearthReady          = boolean or nil, -- true/false when known; ignored unless known or remaining is set
    hearthCooldownRemaining = number or nil, -- optional seconds; >0 with a readable value means not ready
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
                                        -- low_confidence | untimed | stay_aboard | undiscovered_taxi | detour
      isDetour    = boolean or nil,     -- incremental; see Detours below
      legs = {
        {
          mode               = "walk" | "ride" | "flight" | "boat" | "zeppelin" | "tram" | "portal" | "hearth",
          from               = { id, mapId, x, y, label },
          to                 = { id, mapId, x, y, label },
          instruction        = string,  -- display only; player acts on it.
                                        -- If the player is already in the
                                        -- destination city/zone and this
                                        -- walk/ride only leads to tram/boat/
                                        -- zeppelin/flight/portal, the text
                                        -- names that transit (矿道地铁 / 码头 /
                                        -- 飞点, etc.) instead of repeating the
                                        -- city. Cross-zone walk/ride may also
                                        -- name known intermediate zones from
                                        -- the land-adjacency path (途经C前往B)
                                        -- when the planner already knows a
                                        -- must-pass zone; no new 0.1 fields,
                                        -- and no invented coordinates or
                                        -- zone-center points. Adjacent or
                                        -- same-map legs stay "前往B". Flight /
                                        -- boat / zeppelin / tram / portal
                                        -- instructions are unchanged.
                                        -- Never includes estimated
                                        -- minutes or seconds.
          estSeconds         = number or nil,
          goldCost           = "unknown" | number,  -- copper when sourced
          confidence         = "official" | "client" | "provisional",
          requiresDiscovered = boolean,
          oneWay             = boolean,
          stayAboard         = boolean or nil,
          isDetour           = boolean or nil,  -- incremental; same meaning as the parent segment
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
  detourStops     = { ... },            -- incremental; see Detours below. Empty when none.
  internalTourCost = number or nil,     -- incremental; internal graph weight of the tour
  internalCostUnit = "internal" or nil, -- not official travel seconds
}

kind is a compatibility projection of mode for the first-slice snapshot only:
  flight -> taxi, ride -> walk, zeppelin -> boat,
  tram / portal / hearth kept as themselves (never project hearth to portal).
The ratified field is mode, not kind.

Hearth (Phase 1 incremental):
  Only the current hearthstone bind is considered (no class teleports or
  other teleport items). A route uses at most one hearth leg, and only from
  the origin to the resolved bind point, then regular transport to the stops.
  The planner compares the best no-hearth tour with the best hearth-first
  tour for every profile (fastest / fewer_transfers / avoid_hostile) and
  keeps hearth only when that profile's internal cost is strictly better.
  Do not force a hearth leg onto every route, and do not insert hearth
  between later stops (the stone would be on cooldown). If the player is
  already near the bind point, walking wins and hearth is not used.

  GetBindLocation() returns a localized subzone name, not coordinates. The
  static inn/bind table in RouteData/BindLocations.lua resolves the name to
  a map and C_Map 0-1 coordinates. If the name cannot be matched, or the
  mapId cannot be resolved, or the bind itself sits in a hard-avoid area
  (for example an Alliance character bound in Orgrimmar), do not add a
  hearth edge and say so in result.warnings / result.hearth; never invent
  coordinates. Output is display-only: suggest using the hearthstone, never
  auto-cast or issue UseItem / click-to-cast instructions.

  Cooldown fields on player: only when the request clearly says the cooldown
  is known and the stone is not ready (hearthCooldownKnown == true and
  hearthReady == false, or a provided hearthCooldownRemaining > 0) is the
  hearth edge disabled. If cooldown is unknown, the planner may still
  suggest hearth and should warn the player to confirm the cooldown
  themselves. Internal ranking uses the publicly known ~10 second classic
  cast time as HEARTH_CAST_SECONDS; that value is not written to
  estSeconds or totalEstSeconds (the hearth leg stays untimed because
  loading-screen time is not official data).

  Optional RouteResult.hearth (incremental, not a new contract version):
    considered, used, bindLocation, bindResolved,
    reason = "unmatched_name" | "unresolved_coords" | "cooldown" |
             "hard_avoid" | "not_better" | "no_bind" | nil,
    cooldown = "ready" | "not_ready" | "unknown" | nil

Flight discovery:
  Only flight points confirmed discovered may be used on a flight leg.
  An unknown discovery state is treated as not opened -- never "temporarily
  usable". The plugin should snapshot C_TaxiMap.GetTaxiNodesForMap on the
  current map and related maps (parents/children and stop maps), persist
  confirmed discovered nodeIDs in WayorderDB, and put those IDs in
  player.discoveredTaxiNodes. The static pack does not contain C_TaxiMap
  numeric IDs, and the planner will not invent them. A named taxi snapshot
  is required to mark pack flight points as opened (matched by name /
  nameCN, after stripping a single Forever "place, zone" / "地名，区域"
  suffix so "冰风岗，西瘟疫之地" matches 冰风岗 / Chillwind Camp). Already
  persisted compound names match on later lookups without reopening the
  taxi map. discoveredTaxiNodes IDs alone, without a snapshot that carries
  those names, do not confirm discovery of a pack node; numeric IDs only
  confirm a snapshot node that already has the same nodeID. Walking to an
  undiscovered flight master to learn it is allowed; flying from or to
  that node is not.

  Confirmation of an opened flight point requires GetAllTaxiNodes state
  Current or Reachable (Enum.FlightPathState or those string forms),
  recorded when the taxi map is open. isUndiscovered=false alone is not
  confirmation: if that flag is false but state is Unreachable, missing,
  or otherwise not Current/Reachable, the node stays unknown and must
  not be persisted or used on a flight leg. Bare numeric state values
  are not assumed. Unreachable is not itself a wipe of an already
  confirmed record.

  WayorderDB is account-wide SavedVariables. Opened-flight records are
  stored per character (name plus realm when available) in
  discoveredTaxiByCharacter. The older account-level discoveredTaxi
  table is preserved as discoveredTaxiLegacy and is not used for
  planning once a character key is known; it is not imported into the
  new buckets, because it may mix characters, factions, and nodes that
  were only visible on the taxi map. Multiple persisted objects that
  refer to the same flight (split zh/en names, or leftover "place, zone"
  keys) are merged when read; old keys are kept.

  WayorderDB.mapIdByZoneName may only store zone names from
  C_Map.GetMapInfo (and its children). Flight labels such as
  "鹰巢山，辛特兰" must not be written there. Already-polluted compound
  keys are ignored at read time; correct zone bindings (for example
  辛特兰=1425, 西瘟疫之地=1422, 暴风城=1453) are left in place.

  Coordinates from the open taxi map are used as zone-map coordinates
  only when x/y are in C_Map 0-1. Values outside that range, or
  negative, are not used to draw lines or select points. Some taxi-map
  frames have been observed under uiMapID 2548 (Eastern Kingdoms) and
  2652 (Kalimdor); those IDs have not been pinned with a live dumpids
  and are used only as an unreliable-frame filter, not as product facts
  (do not treat them as Riverglades or any other named zone, and do not
  write them into the static transport pack or zone-name bindings).

Detours (Phase 1 incremental; does not change 0.1 main fields):
  Planning is one open tour of every checked stop that has coordinates
  (delivery-style). visitOrder must contain all of those stops; stops that
  lack coordinates stay in missingCoords and are skipped, never silently
  dropped if they have coords. Flight masters, docks, boats, portals and
  other transport nodes appear only on legs, never as required visitOrder
  stops. The start is the player's current position; the tour does not
  return to the start.

  After the all-stop tour is chosen, each RouteResult (including every
  RouteBundle alternative, because each profile has its own costs) may
  mark obvious detours. A marked stop stays in visitOrder; the flag is
  only for the UI.

  A single-stop tour never has a detour (there is no leave-one-out
  remainder).

  Cost rule (v0, internal weights, never invented seconds):
    For each stop T, re-solve the tour of the remaining stops with the
    same pairwise matrix. extraInternalCost = fullTourCost - remainingCost.
    T is a candidate for reason "cost_increase" when remainingCost > 0
    and extraInternalCost >= 0.20 * remainingCost. The 20% threshold is
    the v0 default: large enough to mean "obvious" (a fifth of the rest
    of the trip) without only catching extreme outliers. Because v0.1
    static data usually leaves totalEstSeconds nil, this comparison uses
    the planner's internal graph weight, not official travel time.
    extraInternalCost is reported in that same internal unit (costUnit =
    "internal") and must not be copied into estSeconds.

    Uniqueness guard (calibration, not a change of 20%): if every stop
    in the tour would independently pass the 20% test, the trip is evenly
    composed (removing any hop is a large fraction of a short remainder)
    and none is a distinctive cost detour. In that case no stop gets
    reason "cost_increase". If only a subset pass, those stops are marked.
    A far last stop that uniquely adds >= 20% on top of the other targets
    is marked: it is out of the way of the rest, even if visited last.
    If more than half the stops would pass 20% and every stop shares the
    origin's map, cost_increase is also suppressed: endpoints of a tight
    same-map cluster are not distinctive detours. Reversal reasons still apply.

  Cross-zone / cross-continent reversal (testable, using the chosen
  visitOrder plus the origin):
    Index 0 is the origin; indices 1..n are visitOrder. Stop T at index k
    has zone_reversal when there exist i < k < j such that mapId(i) and
    mapId(j) are non-nil and equal, and mapId(k) is non-nil and different
    (left a zone and later returned to it for another selected stop, or
    returned to the origin's zone for a later stop).
    It has continent_reversal when the same pattern holds for known
    continents (eastern_kingdoms / kalimdor, from ResolveMap). If a
    continent is unknown for any of the three points, that triple does
    not count as continent_reversal.
    These geographic reasons still apply when the uniqueness guard
    suppresses cost_increase.

  RouteResult.detourStops[] (order follows visitOrder):
    id, label,
    reason  = "cost_increase" | "zone_reversal" | "continent_reversal"
              (primary: continent_reversal, then zone_reversal, then
              cost_increase),
    reasons = { ... }  -- all that apply, same enum
    extraInternalCost, remainingInternalCost, costRatio  -- numbers or nil
    costUnit = "internal" or nil   -- omitted when cost fields are nil
    Never invent extraEstSeconds / official seconds.

  isDetour is set on both layers:
    segments[i].isDetour = true when the segment arrives at a detour
    stop (toStopId) or leaves one (fromStopId) toward the next stop.
    Every leg of such a segment also has isDetour = true. Other
    segments/legs of an ok result have isDetour = false. This is the
    stretch the UI should highlight for that detour.

Land fallback and sea crossings (Phase 1 incremental; does not change
0.1 main fields or bump the major version):
  Origin and every checked stop that has coordinates must be joinable
  on land when they are on the same continent. Same-map pairs with
  coordinates get a direct walk or ride edge and must not depend on a
  static flight point to become connected. Ground mode follows the
  existing level rule (walk below 40, ride at 40+).

  Planning is staged so land fallback is a last resort and cannot
  crowd out official transport. Phase 1 is the official graph only:
  flight / boat / zeppelin / portal / tram, plus same-map walk/ride
  (including a short hop to a local flight master). If that tour is
  still disconnected, phase 2 adds cheaper feeder edges from virtuals
  to same-continent transit nodes that already have verified
  coordinates (so "walk to a flight point, then fly" stays cheaper
  than "ride straight to the destination"). A feeder V→T is added
  only when V cannot already reach T, and either V is still off the
  official transit network or some other virtual can already reach T
  (last-mile to a landing the other side has arrived at). Being able
  to board some official edge is not enough to skip all feeders --
  reaching Steamwheedle Port does not mean the player has reached
  Stormwind. If official transport already carries that point to the
  needed port (for example Searing Gorge already reaches Booty Bay by
  flight), the planner must not add a cheaper cross-zone land shortcut
  to Booty Bay, Powderfuse Port, or another same-continent dock that
  would displace the flight. Last-mile feeders on a still-disconnected
  stretch remain allowed. Feeder cost is one default-zone width for a
  same-zone or adjacent-zone hop, then more for each extra zone hop
  (classic / pack zone adjacency, not a road mesh), so a closer
  recorded landing is preferred over a long ride from a farther one.
  Official flight / boat / zeppelin / tram / portal legs, and same-zone
  walks between static nodes, receive from/to.mapId from the node's
  resolved zone map when that binding is known. Only if the tour is still
  disconnected does phase 3 add a direct same-continent land fallback
  between virtuals (internal cost of several default-zone widths at
  ground speed). Cross-zone land legs are provisional, estSeconds stays
  nil, and a warning says this is not a terrain mesh. Do not invent
  coordinates or a road network.

  Continent comes first from the transport pack's zone / zoneCN
  (e.g. 灰谷 / Ashenvale = kalimdor), not only from C_Map parent map
  names. If a continent is still unknown, do not add a cross-ocean
  land ride; resolve the zone name against the pack, then use port
  connections. Eastern Kingdoms to Ashenvale must go to a verified
  port and take a boat (or recorded zeppelin/portal), never a single
  ride across the sea.

  Crossing the sea is not a failure reason. If the player is inland,
  plan walk/ride to a known dock or boat/zeppelin endpoint that already
  has verified coordinates, then a recorded boat/zeppelin/portal leg.
  Unused or coordinate-less docks are not given invented positions
  (do not invent dock coordinates). When a recorded crossing exists,
  use it. Sea travel may only use boat or zeppelin pairings already
  listed in the transport pack; do not invent a route between two
  docks just because both have coordinates (do not invent sailings).
  Hard-avoid
  (enemy capital / enemy flight point / guarded outpost) is still
  applied first so official transport prefers to go around; if that
  disconnects the graph, offer a land fallback with a danger_zone
  warning instead of status infeasible. Mid-route danger remains
  warn-only and does not rewrite the path.

  status infeasible / NO_PATH is reserved for cases where the planner
  still cannot join the stops from verified data -- for example there
  is no verified-coordinate port, usable recorded route, or portal
  that can reach another continent, and a land fallback is not
  applicable. The message must say what is missing (need a known port
  or portal; docks and sailings will not be invented). Do not say only
  that "no route exists" or that the transport graph has no path.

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
  NO_PATH             cannot form a suggestion from verified coords and
                      transport data (not a generic "no route exists";
                      see Land fallback below). Hard-avoid alone must not
                      produce this when a land fallback is possible.
  HOSTILE_BLOCK       reserved; hard-avoid of enemy capitals / flight
                      points / guarded outposts no longer fails the whole
                      route when a warned land fallback can be offered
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
