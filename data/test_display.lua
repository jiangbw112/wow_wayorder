-- Offline tests for hearth display projection (not styled or worded as portal).
local addon = { UI = {}, L = {} }
addon.L.UI_INSTRUCTION_WALK = "步行到目的地"
addon.L.UI_INSTRUCTION_PORTAL = "前往传送门"
addon.L.UI_INSTRUCTION_HEARTH = "建议使用炉石回到绑定点（请自行确认炉石可用；插件不会代替你使用）"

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

loadAddon("UI/Draw.lua")

local failed = 0
local function check(name, cond, detail)
    if cond then
        print("OK  " .. name)
    else
        failed = failed + 1
        print("FAIL  " .. name .. "  " .. tostring(detail))
    end
end

local Draw = addon.UI.Draw
check("hearth style exists", Draw.MODE_STYLE.hearth ~= nil)
check("hearth style is not portal", Draw.MODE_STYLE.hearth ~= Draw.MODE_STYLE.portal)
check("hearth style is not walk", Draw.MODE_STYLE.hearth ~= Draw.MODE_STYLE.walk)
check("ModeStyle hearth uses hearth", Draw.ModeStyle("hearth") == Draw.MODE_STYLE.hearth)

local text = Draw.InstructionForLeg({ mode = "hearth" })
check("hearth fallback is hearth copy", text == addon.L.UI_INSTRUCTION_HEARTH, text)
check("hearth fallback is not portal", text ~= addon.L.UI_INSTRUCTION_PORTAL)
check("hearth fallback is not walk", text ~= addon.L.UI_INSTRUCTION_WALK)

local planned = "建议使用炉石，返回绑定点（狮王旅店）。请自行确认炉石可用；本插件不会代替你使用炉石。"
check("planner instruction preferred", Draw.InstructionForLeg({ mode = "hearth", instruction = planned }) == planned)
check("portal fallback unchanged", Draw.InstructionForLeg({ mode = "portal" }) == addon.L.UI_INSTRUCTION_PORTAL)

print("----")
if failed > 0 then
    print("FAILED " .. failed)
    os.exit(1)
else
    print("ALL PASSED")
end
