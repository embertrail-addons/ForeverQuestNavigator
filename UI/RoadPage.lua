local _, addon = ...
local L = addon.L
-- "Road to 60" tab of the Zones section: your way to the level cap in blocks of four
-- levels, with the zones and dungeons for each block and hours at your XP rate.
local WIDTH, HEIGHT = 600, 560
local ROWS = 8
local page

-- Row data for one block of the road.
function addon.RoadRow(block)
    local names = {}
    for index, zone in ipairs(block.zones or {}) do names[index] = zone.name end
    local title = L.RoadBlock:format(block.from, block.to) .. "  " .. (#names > 0 and table.concat(names, ", ") or L.RoadNoZone)
    local dungeons = {}
    for index, dungeon in ipairs(block.dungeons or {}) do
        if index <= 2 then dungeons[index] = dungeon.name end
    end
    if #dungeons > 0 then title = title .. "  " .. addon.UI.Theme.Text("muted", "· " .. table.concat(dungeons, ", ")) end
    return {id = block.from, zone = block.zones and block.zones[1], title = title, level = block.from,
        chip = block.hours and L.RoadHours:format(math.max(1, math.floor(block.hours + .5))) or nil, chipRole = "xp"}
end

-- Row data for one finished level of your way so far.
function addon.RoadHistoryRow(entry)
    return {id = "level" .. entry.level, title = L.RoadHistoryRow:format(entry.level, entry.level + 1)
        .. (entry.zone and ("  " .. addon.UI.Theme.Text("muted", entry.zone)) or ""),
        chip = entry.seconds and entry.seconds > 0 and addon.LevelLog.Duration(entry.seconds) or nil, chipRole = "muted"}
end

local function Create()
    local frame = addon.UI.ListPage({key = "road", title = L.RoadTitle, width = WIDTH, height = HEIGHT, rows = {ROWS, 5},
        click = function(page, data) if data.zone and page.actions and page.actions.zone then page.actions.zone(data.zone) end end})
    function frame:Refresh()
        local input = self.source and self.source() or {}
        local road = input.road
        if not road then
            self.banner.label:SetText(input.unavailable and L.AtlasNeedsQuestie or L.AtlasBuilding)
            self.help:SetText("") self.section:Hide() self.sections[2]:Hide()
            for _, row in ipairs(self.rows) do row:Set(nil) end
            return
        end
        local hours = 0
        for _, block in ipairs(road) do hours = hours + (block.hours or 0) end
        if #road == 0 then self.banner.label:SetText(L.RoadDone)
        elseif hours > 0 then self.banner.label:SetText(L.RoadSummary:format(input.level or 0, input.maxLevel or 60, math.floor(hours + .5)))
        else self.banner.label:SetText(L.RoadSummaryNoRate:format(input.level or 0, input.maxLevel or 60)) end
        self.help:SetText(input.perHour and L.RoadHelp:format(math.floor(input.perHour + .5)) or L.RoadHelpNoRate)
        if input.average then self.help:SetText(self.help:GetText() .. "  " .. L.RoadAverage:format(addon.LevelLog.Duration(input.average))) end
        self:Fill(1, L.RoadSection, road, addon.RoadRow, true)
        -- Your way so far: the last level-ups with their play time and zone.
        self:Fill(2, L.RoadHistory, input.history, addon.RoadHistoryRow)
    end
    addon.UI.RefreshWhileShown(frame, 5)
    return frame
end

-- source() -> {road, level, maxLevel, perHour, unavailable}; actions: zone(zone).
function addon.ShowRoadPage(source, actions)
    page = page or Create()
    addon.UI.RoadPage = page
    page.source, page.actions = source, actions or {}
    page:Refresh()
    addon.UI.ToolHub.Show(page, "road")
    return page
end
