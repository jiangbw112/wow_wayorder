-- Wayorder: shared constants. Forever-only addon (interface 16001).
local addonName, addon = ...
addon.Name = addonName
addon.Version = "0.1.11"
-- Public alias so /dump Wayorder and other teams share one table.
Wayorder = addon

-- Ratified route contract (compatible with 0.1-provisional request shapes).
addon.CONTRACT_VERSION = "0.1"

addon.SOFT_STOP_LIMIT = 8
addon.HARD_STOP_LIMIT = 12

addon.KIND_QUEST_TURNIN = "quest_turnin"
addon.KIND_QUEST_PROGRESS = "quest_progress"
addon.KIND_MAP_POINT = "map_point"

addon.REASON_NO_PLANNER = "NO_PLANNER"
addon.REASON_NO_STOPS = "NO_STOPS"
addon.REASON_MISSING_COORDS = "MISSING_COORDS"
addon.REASON_STOP_LIMIT = "STOP_LIMIT_EXCEEDED"
addon.REASON_NO_OFFICIAL_WAYPOINT = "NO_OFFICIAL_WAYPOINT"
addon.REASON_CANNOT_SET_ON_MAP = "CANNOT_SET_ON_MAP"
addon.REASON_SET_FAILED = "SET_FAILED"
addon.REASON_NO_PLAYER_POSITION = "NO_PLAYER_POSITION"
addon.REASON_DISABLED = "DISABLED"
addon.REASON_SUPERTRACK_UNCONFIRMED = "WAYPOINT_SET_SUPERTRACK_UNCONFIRMED"
addon.REASON_NO_PATH = "NO_PATH"
addon.REASON_HOSTILE_BLOCK = "HOSTILE_BLOCK"
addon.REASON_PLANNER_ERROR = "PLANNER_ERROR"

addon.callbacks = addon.callbacks or {}
