local _, addon = ...
local L = addon.L
-- /fqn perf as a page: every measured section (refresh stages, clock jobs, pages, map)
-- with its mean and maximum time and a bar relative to the slowest. Measuring starts with
-- the page (or /fqn perf on) and costs a little itself.
local Kit = addon.UI.Kit
local WIDTH, HEIGHT = 600, 560
local ROWS = 18
local page

-- Rows from Performance.sections: {name, mean, maximum, count} by mean, slowest first.
function addon.PerfRows(sections)
    local rows = {}
    for name, section in pairs(sections or {}) do
        if section.count and section.count > 0 then
            rows[#rows + 1] = {name = name, mean = section.total / section.count, maximum = section.maximum or 0, count = section.count}
        end
    end
    table.sort(rows, function(a, b) if a.mean ~= b.mean then return a.mean > b.mean end return a.name < b.name end)
    return rows
end

local function Create()
    local frame = addon.UI.ListPage({key = "perf", title = L.PerformanceTitle, width = WIDTH, height = HEIGHT, rows = ROWS, banner = false})
    frame.summary = frame.help
    frame.copy = Kit.Button(frame, L.PerfCopy, 170, function()
        addon.ShowTextWindow("performance", addon.Performance:Report(), L.PerformanceTitle, L.PerformanceHelp)
    end)
    frame.copy:SetPoint("BOTTOMRIGHT", -16, 14)
    function frame:Refresh()
        local perf = addon.Performance
        self.summary:SetText(perf.enabled and L.PerfPageHelp or L.PerformanceDisabled)
        local rows = addon.PerfRows(perf.sections)
        local slowest = rows[1] and rows[1].mean or 0
        self.section:Set(L.PerfSections, #rows)
        for index, row in ipairs(self.rows) do
            local entry = rows[index]
            row:Set(entry and {id = entry.name, title = entry.name,
                chip = L.PerfChip:format(entry.mean, entry.maximum), chipRole = entry.mean >= 5 and "warning" or "muted",
                fraction = slowest > 0 and entry.mean / slowest or nil} or nil)
        end
    end
    addon.UI.RefreshWhileShown(frame, 1)
    return frame
end

function addon.ShowPerfPage()
    if addon.Performance and not addon.Performance.enabled and addon.Performance.Start then addon.Performance:Start() end
    page = page or Create()
    page:Refresh()
    addon.UI.ToolHub.Show(page, "perf")
    return page
end
