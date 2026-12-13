local addonName = "ForeverQuestNavigator"
local testsPassed = 0

local function equal(actual, expected)
    assert(actual == expected, ("Expected %s, got %s"):format(tostring(expected), tostring(actual)))
end

local function near(actual, expected)
    assert(math.abs(actual - expected) < 0.000001, ("Expected about %s, got %s"):format(expected, actual))
end

local function test(name, run)
    run()
    testsPassed = testsPassed + 1
    print("PASS " .. name)
end

local function loadAddon(env, includeBootstrap)
    local addon = {}
    local interface
    for line in io.lines(addonName .. ".toc") do
        interface = interface or line:match("^## Interface: (%d+)$")
        if line:match("%.lua$") then
            local path = line:gsub("\\", "/")
            local chunk = assert(loadfile(path))
            if path ~= "Core/Bootstrap.lua" or includeBootstrap then
                setfenv(chunk, env)(addonName, addon)
            end
        end
    end
    equal(interface, "16001")
    return addon
end

local addon = loadAddon(getfenv(), false)

local mapType = { Continent = 2, Zone = 3, Dungeon = 4, Micro = 5 }
local mockUI, noOp = assert(loadfile("tests/mock_ui.lua"))()

assert(loadfile("tests/core_logic.lua"))()(test, equal, near, loadAddon, addon)
assert(loadfile("tests/navigator_ui.lua"))()(test, equal, near, mockUI, loadAddon)
assert(loadfile("tests/ui_pages.lua"))()(test, equal, near, mockUI, loadAddon, noOp)
assert(loadfile("tests/features_0_4.lua"))()(test, equal, near, mockUI, loadAddon, noOp)
assert(loadfile("tests/features_0_5.lua"))()(test, equal, near, mockUI, loadAddon)
assert(loadfile("tests/features_0_6.lua"))()(test, equal, near, mockUI, loadAddon)
assert(loadfile("tests/features_0_7.lua"))()(test, equal, near, mockUI, loadAddon)
assert(loadfile("tests/features_0_8.lua"))()(test, equal, near, mockUI, loadAddon)
assert(loadfile("tests/features_0_9.lua"))()(test, equal, near, mockUI, loadAddon)
assert(loadfile("tests/features_0_10.lua"))()(test, equal, near, mockUI, loadAddon)
assert(loadfile("tests/features_0_11.lua"))()(test, equal, near, mockUI, loadAddon)
assert(loadfile("tests/features_0_12.lua"))()(test, equal, near, mockUI, loadAddon)
assert(loadfile("tests/features_0_13.lua"))()(test, equal, near, mockUI, loadAddon)
assert(loadfile("tests/features_0_14.lua"))()(test, equal, near, mockUI, loadAddon)
assert(loadfile("tests/features_0_15.lua"))()(test, equal, near, mockUI, loadAddon)
assert(loadfile("tests/features_0_16.lua"))()(test, equal, near, mockUI, loadAddon)
assert(loadfile("tests/languages.lua"))()(test, equal, near, mockUI, loadAddon, noOp)
assert(loadfile("tests/integration.lua"))()(test, equal, near, mockUI, loadAddon, noOp, mapType, addonName)

assert(loadfile("tests/new_features.lua"))()(test, addon, equal, near)
assert(loadfile("tests/planning_features.lua"))()(test, addon, equal, near)
assert(loadfile("tests/personalization_features.lua"))()(test, addon, equal, near)
assert(loadfile("tests/routes_rewards.lua"))()(test, addon, equal, near)
assert(loadfile("tests/usability_insights.lua"))()(test, addon, equal, near)
assert(loadfile("tests/release_features.lua"))()(test, addon, equal, near)
assert(loadfile("tests/demo_features.lua"))()(test, addon, equal, near)
assert(loadfile("tests/stability_features.lua"))()(test, addon, equal, near)
assert(loadfile("tests/final_release_features.lua"))()(test, addon, equal, near)
assert(loadfile("tests/workspace_features.lua"))()(test, addon, equal, near)
assert(loadfile("tests/ux_features.lua"))()(test, addon, equal, near)
assert(loadfile("tests/pickup_planning.lua"))()(test, addon, equal, near)
assert(loadfile("tests/decision_brief.lua"))()(test, addon, equal, near)
assert(loadfile("tests/outing_improvements.lua"))()(test, addon, equal, near)
assert(loadfile("tests/tour_experience.lua"))()(test, addon, equal, near)
assert(loadfile("tests/adventure_support.lua"))()(test, addon, equal, near)
assert(loadfile("tests/journey_planning.lua"))()(test, addon, equal, near)
assert(loadfile("tests/mixed_quest_plan.lua"))()(test, addon, equal, near)
assert(loadfile("tests/presence_recovery.lua"))()(test, addon, equal, near)
assert(loadfile("tests/foundation.lua"))()(test, addon, equal, near)
assert(loadfile("tests/large_scenario.lua"))()(test, addon, equal, near)
test("Every addon file keeps headroom below Lua 5.1's 200 locals per main chunk", function()
    -- The WoW client refuses a file that exceeds the limit, which disables the whole addon.
    local minimum = 30
    for line in io.lines(addonName .. ".toc") do
        if line:match("%.lua$") then
            local path = line:gsub("\\", "/")
            local file = assert(io.open(path)) local source = file:read("*a") file:close()
            local names = {}
            for index = 1, minimum do names[index] = "headroomProbe" .. index end
            local _, problem = loadstring(source .. "\nlocal " .. table.concat(names, ", ") .. "\n", "=" .. path)
            assert(not problem, ("%s has fewer than %d free top-level locals; group state into tables: %s")
                :format(path, minimum, tostring(problem)))
        end
    end
end)
print(("%d tests passed (%s)."):format(testsPassed, _VERSION))
