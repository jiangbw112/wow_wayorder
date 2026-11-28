-- Wayorder: small helpers. No arithmetic on unreadble (secret/nil) values.
local addonName, addon = ...
local Util = {}
addon.Util = Util

function Util.Trim(s)
    if not s then
        return ""
    end
    return (tostring(s):gsub("^%s+", ""):gsub("%s+$", ""))
end

function Util.Print(...)
    local parts = {}
    local n = select("#", ...)
    local i
    for i = 1, n do
        parts[i] = tostring(select(i, ...))
    end
    DEFAULT_CHAT_FRAME:AddMessage("|cff6ec1ffWayorder|r " .. table.concat(parts, " "))
end

function Util.IsReadable(value)
    if value == nil then
        return false
    end
    -- Forever inherits secret values. Comparing or doing math on a secret errors.
    if issecretvalue and issecretvalue(value) then
        return false
    end
    if canaccessvalue and not canaccessvalue(value) then
        return false
    end
    return true
end

function Util.IsReadableTable(value)
    if type(value) ~= "table" then
        return false
    end
    if issecrettable and issecrettable(value) then
        return false
    end
    if canaccesstable and not canaccesstable(value) then
        return false
    end
    return true
end


function Util.HasReadableCoords(entry)
    if type(entry) ~= "table" then
        return false
    end
    local mapId = entry.mapId or entry.uiMapID
    return Util.IsReadable(mapId) and Util.IsReadable(entry.x) and Util.IsReadable(entry.y)
end

-- Display string for a stop or quest entry. Does not say "无官方坐标" when
-- Questie or the player already provided a readable point.
function Util.FormatCoords(entry)
    if not Util.HasReadableCoords(entry) then
        return "缺坐标"
    end
    local mapId = entry.mapId or entry.uiMapID
    local text = string.format("地图%d (%.2f, %.2f)", mapId, entry.x, entry.y)
    if entry.coordSource == "questie" then
        text = text .. "〔Questie〕"
    end
    return text
end


function Util.VectorXY(pos)
    if not Util.IsReadableTable(pos) then
        return nil
    end
    if pos.GetXY then
        local x, y = pos:GetXY()
        if Util.IsReadable(x) and Util.IsReadable(y) then
            return x, y
        end
        return nil
    end
    if Util.IsReadable(pos.x) and Util.IsReadable(pos.y) then
        return pos.x, pos.y
    end
    return nil
end

-- Build a UiMapPoint from documented fields (uiMapID, position, optional z).
-- Constructor helpers are used only when present; names are not assumed.
function Util.MakeUiMapPoint(uiMapID, x, y, z)
    if UiMapPoint then
        if UiMapPoint.CreateFromCoordinates then
            if z ~= nil then
                return UiMapPoint.CreateFromCoordinates(uiMapID, x, y, z)
            end
            return UiMapPoint.CreateFromCoordinates(uiMapID, x, y)
        end
        if UiMapPoint.CreateFromVector2D and CreateVector2D then
            return UiMapPoint.CreateFromVector2D(uiMapID, CreateVector2D(x, y))
        end
    end
    local position
    if CreateVector2D then
        position = CreateVector2D(x, y)
    else
        position = { x = x, y = y }
    end
    local point = { uiMapID = uiMapID, position = position }
    if z ~= nil then
        point.z = z
    end
    return point
end

function Util.PlayerFaction()
    if not UnitFactionGroup then
        return nil
    end
    local faction = UnitFactionGroup("player")
    if Util.IsReadable(faction) and type(faction) == "string" then
        return string.lower(faction)
    end
    return nil
end

function Util.PlayerLevel()
    if not UnitLevel then
        return nil
    end
    local level = UnitLevel("player")
    if Util.IsReadable(level) then
        return level
    end
    return nil
end

function Util.PlayerClassToken()
    if not UnitClass then
        return nil
    end
    local _, token = UnitClass("player")
    if Util.IsReadable(token) then
        return token
    end
    return nil
end

function Util.GetPlayerMapPosition()
    if not C_Map or not C_Map.GetBestMapForUnit or not C_Map.GetPlayerMapPosition then
        return nil
    end
    local uiMapID = C_Map.GetBestMapForUnit("player")
    if not Util.IsReadable(uiMapID) then
        return nil
    end
    local pos = C_Map.GetPlayerMapPosition(uiMapID, "player")
    local x, y = Util.VectorXY(pos)
    if x == nil then
        return { uiMapID = uiMapID }
    end
    return { uiMapID = uiMapID, x = x, y = y }
end

function Util.BindLocation()
    if not GetBindLocation then
        return nil
    end
    local name = GetBindLocation()
    if Util.IsReadable(name) and name ~= "" then
        return name
    end
    return nil
end

-- Classic hearthstone item id is a public value. Remaining time is only
-- written into the request so the planner can disable a hearth leg; this
-- helper never uses the item (no UseItem / UseAction / CastSpell).
-- Forever cooldown APIs have not been live-verified. Prefer GetItemCooldown
-- when present, then C_Container.GetItemCooldown, then C_Item.GetItemCooldown.
-- If none is readable, return known=false so the planner may still suggest
-- a hearth and remind the player to confirm.
local HEARTHSTONE_ITEM_ID = 6948

-- Bound once at load (and when tests call BindHearthCooldownAPI after
-- stubbing globals). HearthCooldown itself does not re-probe each call.
local getItemCooldownFn

function Util.BindHearthCooldownAPI()
    if GetItemCooldown then
        getItemCooldownFn = GetItemCooldown
    elseif C_Container and C_Container.GetItemCooldown then
        getItemCooldownFn = C_Container.GetItemCooldown
    elseif C_Item and C_Item.GetItemCooldown then
        getItemCooldownFn = C_Item.GetItemCooldown
    else
        getItemCooldownFn = nil
    end
end

Util.BindHearthCooldownAPI()

function Util.HearthCooldown()
    -- Returns known, ready, remainingSeconds. All nil-safe; unknown when
    -- the official cooldown API is missing or unreadable.
    if not getItemCooldownFn then
        return false, nil, nil
    end
    local start, duration = getItemCooldownFn(HEARTHSTONE_ITEM_ID)
    if not Util.IsReadable(start) or not Util.IsReadable(duration) then
        return false, nil, nil
    end
    local now = 0
    if GetTime then
        local t = GetTime()
        if Util.IsReadable(t) and type(t) == "number" then
            now = t
        end
    end
    local remaining = 0
    if type(start) == "number" and type(duration) == "number" and duration > 0 then
        remaining = start + duration - now
        if remaining < 0 then
            remaining = 0
        end
    end
    return true, remaining <= 0, remaining
end

function Util.Notify(eventName, payload)
    local list = addon.callbacks[eventName]
    if not list then
        return
    end
    -- Snapshot so a subscriber can Register/Unregister mid-dispatch.
    local snapshot = {}
    for i = 1, #list do
        snapshot[i] = list[i]
    end
    for i = 1, #snapshot do
        local fn = snapshot[i]
        if fn then
            local ok, err = pcall(fn, payload)
            if not ok and DEFAULT_CHAT_FRAME and DEFAULT_CHAT_FRAME.AddMessage then
                DEFAULT_CHAT_FRAME:AddMessage("|cff6ec1ffWayorder|r callback error: " .. tostring(err))
            end
        end
    end
end

-- Coalesce repeated calls into one run. Prefer C_Timer.After (0 = next frame
-- in-game). If token.frame has SetScript, fall back to a one-shot OnUpdate.
-- Offline tests without either run immediately; tests can stub C_Timer to
-- assert that a burst is batched.
function Util.ScheduleOnce(token, delay, fn)
    if type(token) ~= "table" or type(fn) ~= "function" then
        return
    end
    if token.scheduled then
        return
    end
    token.scheduled = true
    local function run()
        if not token.scheduled then
            return
        end
        token.scheduled = false
        fn()
    end
    if C_Timer and C_Timer.After then
        C_Timer.After(delay or 0, run)
        return
    end
    local frame = token.frame
    if frame and frame.SetScript then
        frame:SetScript("OnUpdate", function(self)
            self:SetScript("OnUpdate", nil)
            run()
        end)
        return
    end
    run()
end

-- Trailing debounce: each call postpones fn until `delay` seconds after
-- the latest call (unlike ScheduleOnce, which ignores repeats).
-- Without C_Timer, a delay > 0 is not fired automatically so we never
-- wipe stops just because a timer API is missing. Tests call the
-- function under test (e.g. MarkStable) directly.
function Util.Debounce(token, delay, fn)
    if type(token) ~= "table" or type(fn) ~= "function" then
        return
    end
    token.generation = (token.generation or 0) + 1
    local gen = token.generation
    local function run()
        if token.generation ~= gen then
            return
        end
        fn()
    end
    delay = delay or 0
    if C_Timer and C_Timer.After then
        C_Timer.After(delay, run)
        return
    end
    local frame = token.frame
    if delay > 0 and frame and frame.SetScript and GetTime then
        local start = GetTime()
        if type(start) == "number" then
            frame:SetScript("OnUpdate", function(self)
                if token.generation ~= gen then
                    return
                end
                local now = GetTime()
                if type(now) == "number" and now - start >= delay then
                    self:SetScript("OnUpdate", nil)
                    run()
                end
            end)
            return
        end
    end
    if delay <= 0 then
        run()
    end
end

function Util.Register(eventName, fn)
    addon.callbacks[eventName] = addon.callbacks[eventName] or {}
    table.insert(addon.callbacks[eventName], fn)
end

function Util.Count(t)
    if type(t) ~= "table" then
        return 0
    end
    return #t
end

function Util.CopyStops(stops)
    local out = {}
    local i
    for i = 1, #stops do
        local s = stops[i]
        out[i] = {
            id = s.id or s.stopId,
            source = s.source or s.kind,
            questId = s.questId or s.questID,
            mapId = s.mapId or s.uiMapID,
            label = s.label or s.title,
            x = s.x,
            y = s.y,
            hasOfficialCoords = not not s.hasOfficialCoords,
            missingCoordsReason = s.missingCoordsReason,
            coordSource = s.coordSource,
        }
    end
    return out
end
