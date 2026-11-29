-- Offline tests for request assembly: bind location, hearth cooldown, taxi ids.
local addon = {
    Destinations = {},
    Taxi = {},
    Util = {},
}

_G.WayorderDB = { ruleSet = "normal", avoidHostilePlayers = false }

function addon.Destinations.GetStops()
    return {
        { id = "s1", source = "user", mapId = 1431, x = 0.77, y = 0.44, label = "Darkshire" },
    }
end

-- Loaded after stubs replace these.
local function loadAddon(rel)
    local candidates = { rel, "../" .. rel }
    local fn, err
    local i
    for i = 1, #candidates do
        fn, err = loadfile(candidates[i])
        if fn then
            fn("Wayorder", addon)
            return
        end
    end
    error("load " .. rel .. ": " .. tostring(err))
end

loadAddon("Core/Util.lua")
loadAddon("RouteData/RouteData.lua")

local failed = 0
local function check(name, cond, detail)
    if cond then
        print("OK  " .. name)
    else
        failed = failed + 1
        print("FAIL  " .. name .. "  " .. tostring(detail))
    end
end

-- BindLocation uses GetBindLocation() raw localized name, nothing else.
_G.GetBindLocation = function()
    return "狮王旅店"
end
check("BindLocation returns raw name", addon.Util.BindLocation() == "狮王旅店")
_G.GetBindLocation = function()
    return ""
end
check("BindLocation empty is nil", addon.Util.BindLocation() == nil)
_G.GetBindLocation = nil
check("BindLocation missing API is nil", addon.Util.BindLocation() == nil)

-- Hearth cooldown: missing API => unknown (not a fake ready/unready).
_G.GetItemCooldown = nil
_G.C_Container = nil
_G.C_Item = nil
_G.GetTime = function() return 100 end
local known, ready, remain = addon.Util.HearthCooldown()
check("cooldown missing API is unknown", known == false and ready == nil and remain == nil, tostring(known) .. "," .. tostring(ready))

-- Known and ready (start=0, duration=0).
_G.GetItemCooldown = function(id)
    check("hearth uses item id 6948", id == 6948, tostring(id))
    return 0, 0
end
addon.Util.BindHearthCooldownAPI()
known, ready, remain = addon.Util.HearthCooldown()
check("cooldown known ready", known == true and ready == true and remain == 0, tostring(known) .. "," .. tostring(ready) .. "," .. tostring(remain))

-- Known and not ready.
_G.GetItemCooldown = function(id)
    return 50, 3600
end
addon.Util.BindHearthCooldownAPI()
_G.GetTime = function() return 80 end
known, ready, remain = addon.Util.HearthCooldown()
check("cooldown known not ready", known == true and ready == false and remain == 3570, tostring(known) .. "," .. tostring(ready) .. "," .. tostring(remain))

-- Unreadable values => unknown.
addon.Util.IsReadable = function(v)
    if v == "secret" then
        return false
    end
    return v ~= nil
end
_G.GetItemCooldown = function(id)
    return "secret", "secret"
end
addon.Util.BindHearthCooldownAPI()
known, ready, remain = addon.Util.HearthCooldown()
check("unreadable cooldown is unknown", known == false and ready == nil and remain == nil)

-- Restore readable for request assembly.
function addon.Util.IsReadable(v)
    return v ~= nil
end
function addon.Util.IsReadableTable(v)
    return type(v) == "table"
end
_G.GetBindLocation = function()
    return "Lion's Pride Inn"
end
_G.GetItemCooldown = nil
_G.C_Container = {
    GetItemCooldown = function(id)
        return 0, 0
    end,
}
addon.Util.BindHearthCooldownAPI()
_G.GetTime = function() return 1 end

local refreshed
function addon.Taxi.RefreshDiscovery(mapId, extras)
    refreshed = { mapId = mapId, extras = extras }
    return { mapID = mapId, nodes = { { nodeID = 15, isUndiscovered = false } } }
end
function addon.Taxi.DiscoveredNodeIDs(nodes)
    return { 15 }
end

function addon.Util.GetPlayerMapPosition()
    return { uiMapID = 1431, x = 0.5, y = 0.5 }
end
function addon.Util.PlayerFaction()
    return "alliance"
end
function addon.Util.PlayerLevel()
    return 40
end
function addon.Util.PlayerClassToken()
    return "WARRIOR"
end

local request = addon.RouteData.BuildRequest({})
check("request assembled", request and request.player)
check("bindLocation from GetBindLocation", request.player.bindLocation == "Lion's Pride Inn")
check("hearthCooldownKnown true", request.player.hearthCooldownKnown == true)
check("hearthReady true", request.player.hearthReady == true)
check("hearthCooldownRemaining seconds", request.player.hearthCooldownRemaining == 0)
check("discoveredTaxiNodes confirmed only", request.player.discoveredTaxiNodes and request.player.discoveredTaxiNodes[1] == 15)
check("plan-time snapshot uses current and stop maps", refreshed and refreshed.mapId == 1431 and refreshed.extras and refreshed.extras[1] == 1431, refreshed and tostring(refreshed.mapId))

-- Unknown cooldown fields: known is omitted/false, ready/remaining nil.
_G.C_Container = nil
_G.GetItemCooldown = nil
_G.C_Item = nil
addon.Util.BindHearthCooldownAPI()
request = addon.RouteData.BuildRequest({})
check("unknown cooldown omits known or sets falsy", request.player.hearthCooldownKnown == nil or request.player.hearthCooldownKnown == false, tostring(request.player.hearthCooldownKnown))
check("unknown cooldown ready is nil", request.player.hearthReady == nil)
check("unknown cooldown remaining is nil", request.player.hearthCooldownRemaining == nil)
check("bind still written when cooldown unknown", request.player.bindLocation == "Lion's Pride Inn")

-- Binding is sticky: replacing the global after Bind is ignored until rebind.
local boundCalls = 0
_G.GetItemCooldown = function(id)
    boundCalls = boundCalls + 1
    return 0, 0
end
addon.Util.BindHearthCooldownAPI()
local reboundCalls = 0
_G.GetItemCooldown = function(id)
    reboundCalls = reboundCalls + 1
    return 1, 1
end
known, ready, remain = addon.Util.HearthCooldown()
check("cooldown uses load/bind snapshot, not later global", boundCalls == 1 and reboundCalls == 0 and known == true and ready == true, tostring(boundCalls) .. "," .. tostring(reboundCalls))
addon.Util.BindHearthCooldownAPI()
known, ready, remain = addon.Util.HearthCooldown()
check("rebind picks up new cooldown API", reboundCalls == 1 and known == true, tostring(reboundCalls) .. "," .. tostring(known))
_G.GetItemCooldown = nil
_G.C_Container = nil
_G.C_Item = nil
addon.Util.BindHearthCooldownAPI()

-- No use/cast APIs in this helper file.
local utilSrc
local fh = io.open("Core/Util.lua", "r") or io.open("../Core/Util.lua", "r")
utilSrc = fh:read("*a")
fh:close()
check("Util never calls UseItem", not utilSrc:find("UseItem(", 1, true))
check("Util never calls UseAction", not utilSrc:find("UseAction(", 1, true))
check("Util never calls CastSpell", not utilSrc:find("CastSpell(", 1, true))

print("----")
if failed > 0 then
    print("FAILED " .. failed)
    os.exit(1)
else
    print("ALL PASSED")
end
