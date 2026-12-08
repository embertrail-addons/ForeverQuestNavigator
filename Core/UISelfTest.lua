local _, addon = ...
-- /fqn check ui: opens every page of the main window and every view of the Zones page
-- once (invisible), shows each zone and dungeon in the detail panel, and checks which
-- zones the world map can draw. Errors are caught and listed instead of breaking the UI.
local UITest = {}
addon.UISelfTest = UITest

-- First line of an error, without the addon path.
local function Short(message)
    message = tostring(message or "?"):match("^[^\n]*") or "?"
    return (message:gsub("^.-AddOns[/\\]ForeverQuestNavigator[/\\]", ""))
end

-- steps = {{label, run}}. Runs each step protected. Returns {{label, ok, error}}.
function UITest.Run(steps)
    local results = {}
    for _, step in ipairs(steps or {}) do
        local ok, problem = pcall(step.run)
        results[#results + 1] = {label = step.label, ok = ok, error = not ok and Short(problem) or nil}
    end
    return results
end

-- Navigator objective rows in one situation (combat, riding, flight, instance): with level
-- "full" or "goals" every open objective is listed (when allGoals is on), with "minimal"
-- only one; shown rows must not overlap. Raises an error describing the problem.
function UITest.CheckGoals(rows, level, allGoals)
    local open, shown = 0, 0
    for _, row in ipairs(rows or {}) do
        local goal = row.goal
        if goal and not goal.finished and not goal.avoided then
            open = open + 1
            if row:IsShown() then shown = shown + 1 end
        end
    end
    if level ~= "minimal" and allGoals ~= false and shown < open then
        error(("%d of %d open objectives hidden"):format(open - shown, open), 0)
    end
    if level == "minimal" and open > 0 and shown ~= 1 then
        error(("%d open objectives shown instead of 1"):format(shown), 0)
    end
    local placed = {}
    for _, row in ipairs(rows or {}) do
        if row:IsShown() and row.GetTop and row:GetTop() and row:GetBottom() then placed[#placed + 1] = row end
    end
    table.sort(placed, function(a, b) return a:GetTop() > b:GetTop() end)
    for index = 2, #placed do
        if placed[index]:GetTop() > placed[index - 1]:GetBottom() + .5 then error("objective rows overlap", 0) end
    end
    return open, shown
end

-- Text for the report window: a summary line, the failures, then notes.
function UITest.Describe(results, notes)
    local L, failed = addon.L, {}
    for _, result in ipairs(results or {}) do
        if not result.ok then failed[#failed + 1] = ("-- %s: %s"):format(result.label, result.error) end
    end
    local lines = {L.UITestSummary:format(#results - #failed, #failed)}
    if #failed > 0 then
        lines[#lines + 1] = ""
        for _, line in ipairs(failed) do lines[#lines + 1] = line end
    end
    for _, note in ipairs(notes or {}) do
        lines[#lines + 1] = ""
        lines[#lines + 1] = note
    end
    return table.concat(lines, "\n"), #failed
end
