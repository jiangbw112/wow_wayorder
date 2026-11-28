-- Offline checks for the once-per-login taxi discovery chat hint.
local addon = {}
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

loadAddon("Core/Locale.lua")

local failed = 0
local function check(name, cond, detail)
    if cond then
        print("OK  " .. name)
    else
        failed = failed + 1
        print("FAIL  " .. name .. "  " .. tostring(detail))
    end
end

local HINT = "请先找飞行管理员打开一次飞点图，路书才能读取哪些飞点已开通。插件不会替你点击飞行。"
check("locale hint is set", addon.L and addon.L.TAXI_DISCOVERY_HINT == HINT, addon.L and tostring(addon.L.TAXI_DISCOVERY_HINT))
check("locale hint is Chinese", addon.L.TAXI_DISCOVERY_HINT and addon.L.TAXI_DISCOVERY_HINT:find("飞点图", 1, true) and addon.L.TAXI_DISCOVERY_HINT:find("已开通", 1, true))

local function readSrc(rel)
    local fh = io.open(rel, "r") or io.open("../" .. rel, "r")
    local src = fh:read("*a")
    fh:close()
    return src
end

local core = readSrc("Core/Core.lua")
check("hint printed via Util.Print to default chat", core:find("Util.Print(L.TAXI_DISCOVERY_HINT)", 1, true) ~= nil)
check("once-per-load flag exists", core:find("taxiDiscoveryHintPrinted", 1, true) ~= nil)
check("PLAYER_LOGIN prints the hint", core:find("PLAYER_LOGIN", 1, true) and core:find("PrintTaxiDiscoveryHint()", 1, true))
check("ADDON_LOADED can print if already logged in", core:find("IsLoggedIn()", 1, true) and core:find("PrintTaxiDiscoveryHint()", 1, true))

-- The TAXIMAP_OPENED / zone-change / route branches must not call the hint
-- directly. Count occurrences of PrintTaxiDiscoveryHint() call sites.
local calls, pos = 0, 1
while true do
    local a, b = core:find("PrintTaxiDiscoveryHint()", pos, true)
    if not a then
        break
    end
    calls = calls + 1
    pos = b + 1
end
-- Definition `local function PrintTaxiDiscoveryHint()` plus two call sites.
check("hint has exactly two call sites (login and mid-session load)", calls == 3, tostring(calls))

local taxiOpen = core:find('event == "TAXIMAP_OPENED"', 1, true)
local zone = core:find('event == "PLAYER_ENTERING_WORLD" or event == "ZONE_CHANGED_NEW_AREA"', 1, true)
local login = core:find('event == "PLAYER_LOGIN"', 1, true)
check("taximap and zone handlers exist", taxiOpen and zone and login)
if taxiOpen and zone and login then
    -- No PrintTaxiDiscoveryHint after the TAXIMAP_OPENED or zone branches.
    local afterTaxi = core:sub(taxiOpen, taxiOpen + 400)
    local afterZone = core:sub(zone, zone + 500)
    check("TAXIMAP_OPENED does not print the hint", not afterTaxi:find("PrintTaxiDiscoveryHint", 1, true), afterTaxi)
    check("zone change does not print the hint", not afterZone:find("PrintTaxiDiscoveryHint", 1, true), afterZone)
end

check("hint text does not mention TakeTaxiNode as an action to run", not HINT:find("TakeTaxiNode", 1, true))
check("Core still does not call TakeTaxiNode", not core:find("TakeTaxiNode", 1, true))

print("----")
if failed > 0 then
    print("FAILED " .. failed)
    os.exit(1)
else
    print("ALL PASSED")
end
