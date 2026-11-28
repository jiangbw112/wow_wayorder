-- Offline tests for bind-location name matching (Lua 5.1).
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

loadAddon("RouteData/BindLocations.lua")
assert(addon.BindLocations, "BindLocations missing")

local failed = 0
local function check(name, cond, detail)
    if cond then
        print("OK  " .. name)
    else
        failed = failed + 1
        print("FAIL  " .. name .. "  " .. tostring(detail))
    end
end

local B = addon.BindLocations
check("goldshire english", B.Lookup("Goldshire") and B.Lookup("Goldshire").id == "goldshire")
check("goldshire padded case", B.Lookup("  the LION'S PRIDE inn  ") and B.Lookup("  the LION'S PRIDE inn  ").id == "goldshire")
check("goldshire zhCN", B.Lookup("狮王之傲旅店") and B.Lookup("狮王之傲旅店").id == "goldshire")
check("orgrimmar zhCN", B.Lookup("奥格瑞玛") and B.Lookup("奥格瑞玛").id == "orgrimmar")
check("crossroads the-prefix", B.Lookup("Crossroads") and B.Lookup("The Crossroads") and B.Lookup("Crossroads").id == B.Lookup("The Crossroads").id)
check("unknown name", B.Lookup("完全不存在的旅店xyz") == nil)
check("too-generic inn does not match", B.Lookup("Inn") == nil)
check("trade district not used as alias", B.Lookup("贸易区") == nil)
check("riverglades zone is not a bind name", B.Lookup("河林") == nil)
check("farholde aliases", B.Lookup("Farholde Keep") and B.Lookup("法霍德要塞") and B.Lookup("远霍尔德") and B.Lookup("Farholde Keep").id == "farholde_keep")
check("powderfuse aliases", B.Lookup("火药熔港") and B.Lookup("爆破引线港") and B.Lookup("火药熔港").id == "powderfuse_port")

local rec = B.Lookup("Goldshire")
local x, y = B.Coord01(rec)
check("coord conversion 0-1", x and math.abs(x - 0.438) < 0.0001 and math.abs(y - 0.658) < 0.0001, tostring(x) .. "," .. tostring(y))
check("mapId left empty", rec.mapId == nil)
check("has sources", rec.sources and #rec.sources > 0)
check("entry count", #B.entries == 54, tostring(#B.entries))

print("----")
if failed > 0 then
    print("FAILED " .. failed)
    os.exit(1)
else
    print("ALL PASSED")
end
