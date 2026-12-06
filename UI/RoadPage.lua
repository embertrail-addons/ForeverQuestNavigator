local _, addon = ...
local L = addon.L
-- "Road to 60" tab of the Zones section: your way to the level cap in blocks of four
-- levels, with the zones and dungeons for each block and hours at your XP rate.
local Kit = addon.UI.Kit
local WIDTH, HEIGHT, TOP = 600, 560, 44
local ROWS = 9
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

local function Create()
    local frame = addon.UI.CreateWindow(WIDTH, HEIGHT, L.RoadTitle)
    frame.hubPage = "road"
    local banner = CreateFrame("Frame", nil, frame)
    banner:SetPoint("TOPLEFT", 16, -TOP) banner:SetSize(WIDTH - 32, 28)
    Kit.Outline(banner, "accent")
    banner.label = addon.UI.CreateLabel(banner, "GameFontNormal")
    banner.label:SetPoint("LEFT", 10, 0) banner.label:SetPoint("RIGHT", -10, 0) banner.label:SetJustifyH("LEFT")
    addon.UI.Theme.Bind(banner.label, "accent", nil, "text")
    frame.banner = banner
    frame.help = addon.UI.CreateLabel(frame, "GameFontDisableSmall")
    frame.help:SetPoint("TOPLEFT", 18, -(TOP + 36)) frame.help:SetPoint("TOPRIGHT", -18, -(TOP + 36))
    frame.help:SetJustifyH("LEFT") frame.help:SetMaxLines(2)
    frame.section = Kit.Section(frame)
    frame.section:SetPoint("TOPLEFT", 16, -(TOP + 64)) frame.section:SetWidth(WIDTH - 32)
    frame.rows = {}
    for index = 1, ROWS do
        local row = Kit.Row(frame)
        row:SetPoint("TOPLEFT", 16, -(TOP + 64 + Kit.SECTION_HEIGHT + 2 + (index - 1) * Kit.ROW_HEIGHT))
        row:SetWidth(WIDTH - 32)
        row:SetScript("OnClick", function(self)
            if self.data and self.data.zone and frame.actions and frame.actions.zone then frame.actions.zone(self.data.zone) end
        end)
        frame.rows[index] = row
    end
    function frame:Refresh()
        local input = self.source and self.source() or {}
        local road = input.road
        if not road then
            self.banner.label:SetText(input.unavailable and L.AtlasNeedsQuestie or L.AtlasBuilding)
            self.help:SetText("") self.section:Hide()
            for _, row in ipairs(self.rows) do row:Set(nil) end
            return
        end
        local hours = 0
        for _, block in ipairs(road) do hours = hours + (block.hours or 0) end
        if #road == 0 then self.banner.label:SetText(L.RoadDone)
        elseif hours > 0 then self.banner.label:SetText(L.RoadSummary:format(input.level or 0, input.maxLevel or 60, math.floor(hours + .5)))
        else self.banner.label:SetText(L.RoadSummaryNoRate:format(input.level or 0, input.maxLevel or 60)) end
        self.help:SetText(input.perHour and L.RoadHelp:format(math.floor(input.perHour + .5)) or L.RoadHelpNoRate)
        self.section:Show() self.section:Set(L.RoadSection, #road)
        for index, row in ipairs(self.rows) do
            local block = road[index]
            row:Set(block and addon.RoadRow(block) or nil)
        end
    end
    addon.UI.RefreshWhileShown(frame, 5)
    frame:HookScript("OnShow", function(self) self:Refresh() end)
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
