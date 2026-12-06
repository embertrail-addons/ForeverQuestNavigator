local _, addon = ...
local L = addon.L
-- "Where next" tab of the Zones section: is moving on worth it, this zone against the
-- recommended one, the plan (finish here, travel, first stop) with "Guide me", the zones
-- ranked by XP per hour and zones without Questie quests. Built from the design kit.
local Kit = addon.UI.Kit
local WIDTH, HEIGHT, TOP = 600, 560, 44
local ROWS = 8
local page

local function Number(value) return tostring(math.floor((value or 0) + .5)) end

-- {caption, value} of a zone value for a tile.
local function TileValues(value, caption)
    if not value then return caption, nil end
    return caption, L.AdviceTileValue:format(value.quests, Number(value.xp), Number(value.perHour))
end

-- The steps of the plan for a recommended switch.
function addon.AdviceSteps(result)
    local steps = {}
    if not (result and result.switch and result.best) then return steps end
    if (result.readyHere or 0) > 0 then steps[#steps + 1] = L.AdviceFinishHere:format(result.readyHere) end
    local best = result.best.zone
    local travel = result.best.travel or {}
    local minutes = travel.minutes or 0
    if travel.kind == "flight" then
        steps[#steps + 1] = L.AdviceStepFly:format(travel.node or best.name, minutes)
    elseif travel.kind == "ship" then
        steps[#steps + 1] = L.AdviceStepShip:format(best.name, minutes)
    else
        steps[#steps + 1] = L.AdviceStepWalk:format(best.name, minutes)
    end
    if result.firstStop then steps[#steps + 1] = L.AdviceFirstStop:format(result.firstStop.count) end
    return steps
end

local function Create()
    local frame = addon.UI.CreateWindow(WIDTH, HEIGHT, L.AdviceTitle)
    frame.hubPage = "advice"
    -- Verdict in an accent frame.
    local banner = CreateFrame("Frame", nil, frame)
    banner:SetPoint("TOPLEFT", 16, -TOP) banner:SetSize(WIDTH - 32, 28)
    Kit.Outline(banner, "accent")
    banner.label = addon.UI.CreateLabel(banner, "GameFontNormal")
    banner.label:SetPoint("LEFT", 10, 0) banner.label:SetPoint("RIGHT", -10, 0) banner.label:SetJustifyH("LEFT")
    addon.UI.Theme.Bind(banner.label, "accent", nil, "text")
    frame.banner = banner
    -- Here against there.
    frame.tiles = {}
    local tileWidth = (WIDTH - 32 - 6) / 2
    for index = 1, 2 do
        local tile = Kit.Tile(frame)
        tile:SetWidth(tileWidth)
        tile:SetPoint("TOPLEFT", 16 + (index - 1) * (tileWidth + 6), -(TOP + 36))
        frame.tiles[index] = tile
    end
    -- The plan.
    frame.planSection = Kit.Section(frame)
    frame.planSection:SetPoint("TOPLEFT", 16, -(TOP + 80)) frame.planSection:SetWidth(WIDTH - 32)
    frame.planSection:Set(L.AdvicePlanTitle)
    frame.steps = {}
    for index = 1, 3 do
        local step = addon.UI.CreateLabel(frame, "GameFontHighlightSmall")
        step:SetPoint("TOPLEFT", 20, -(TOP + 80 + Kit.SECTION_HEIGHT + 4 + (index - 1) * 16))
        step:SetWidth(WIDTH - 220) step:SetJustifyH("LEFT") step:SetMaxLines(1)
        frame.steps[index] = step
    end
    frame.guide = Kit.Button(frame, L.AdviceGuide, 170, function()
        if frame.result and frame.actions and frame.actions.guide then frame.actions.guide(frame.result) end
    end, "primary")
    frame.guide:SetPoint("TOPRIGHT", -16, -(TOP + 80 + Kit.SECTION_HEIGHT + 2))
    frame.openZone = Kit.Button(frame, L.AdviceOpenZone, 170, function()
        local best = frame.result and frame.result.best
        if best and frame.actions and frame.actions.zone then frame.actions.zone(best.zone) end
    end)
    frame.openZone:SetPoint("TOPRIGHT", -16, -(TOP + 80 + Kit.SECTION_HEIGHT + 30))
    -- Ranking.
    local rankTop = TOP + 80 + Kit.SECTION_HEIGHT + 64
    frame.rankSection = Kit.Section(frame)
    frame.rankSection:SetPoint("TOPLEFT", 16, -rankTop) frame.rankSection:SetWidth(WIDTH - 32)
    frame.rows = {}
    for index = 1, ROWS do
        local row = Kit.Row(frame)
        row:SetPoint("TOPLEFT", 16, -(rankTop + Kit.SECTION_HEIGHT + 2 + (index - 1) * Kit.ROW_HEIGHT))
        row:SetWidth(WIDTH - 32)
        row:SetScript("OnClick", function(self)
            if self.data and frame.actions and frame.actions.zone then frame.actions.zone(self.data.zone) end
        end)
        frame.rows[index] = row
    end
    frame.uncovered = addon.UI.CreateLabel(frame, "GameFontDisableSmall")
    frame.uncovered:SetPoint("BOTTOMLEFT", 18, 16) frame.uncovered:SetPoint("BOTTOMRIGHT", -18, 16)
    frame.uncovered:SetJustifyH("LEFT") frame.uncovered:SetMaxLines(2)

    function frame:Refresh()
        local input = self.source and self.source() or {}
        local result = input.result
        self.result = result
        if not result then
            self.banner.label:SetText(input.unavailable and L.AtlasNeedsQuestie or L.AtlasBuilding)
            for _, tile in ipairs(self.tiles) do tile:Hide() end
            for _, step in ipairs(self.steps) do step:SetText("") end
            for _, row in ipairs(self.rows) do row:Set(nil) end
            self.guide:Hide() self.openZone:Hide() self.planSection:Hide() self.rankSection:Hide()
            self.uncovered:SetText("")
            return
        end
        self.banner.label:SetText(result.switch and L.AdviceSwitchYes or L.AdviceSwitchNo)
        local here, best = result.current, result.best
        self.tiles[1]:Set(TileValues(here, L.AdviceHereTile:format(result.here and result.here.name or "?")))
        self.tiles[2]:Set(TileValues(best, best and L.AdviceBestTile:format(best.zone.name) or L.AdviceNoOther))
        for _, tile in ipairs(self.tiles) do tile:Show() end
        local steps = addon.AdviceSteps(result)
        self.planSection:SetShown(#steps > 0)
        for index, step in ipairs(self.steps) do step:SetText(steps[index] and (index .. ".  " .. steps[index]) or "") end
        self.guide:SetShown(result.switch == true and result.firstStop ~= nil)
        self.openZone:SetShown(best ~= nil)
        local ranked = result.ranked or {}
        local top = ranked[1] and ranked[1].perHour or 0
        self.rankSection:Show() self.rankSection:Set(L.AdviceRanking, #ranked)
        for index, row in ipairs(self.rows) do
            local value = ranked[index]
            local groupNote = value and (value.group or 0) > 0 and ("  " .. addon.UI.Theme.Text("xp", L.DungeonGroupShort:format(value.group))) or ""
            if value and value.dungeon then groupNote = "  " .. addon.UI.Theme.Text("muted", L.AdviceDungeonTag:format(value.quests)) end
            row:Set(value and {id = value.zone.id, zone = value.zone, title = value.zone.name .. groupNote,
                level = value.recommended or addon.ZoneFacts and addon.ZoneFacts.StartLevel(value.zone) or value.zone.minLevel, difficulty = addon.ZoneAtlas.Difficulty(value.zone, input.level),
                chip = L.AdviceRowChip:format(Number(value.perHour)),
                chipRole = best and value.zone.id == best.zone.id and "accent" or result.here and value.zone.id == result.here.id and "xp" or "muted",
                fraction = top > 0 and value.perHour / top or nil,
                selected = result.here ~= nil and value.zone.id == result.here.id})
        end
        local names = {}
        for index, entry in ipairs(result.uncovered or {}) do
            if index <= 5 then names[index] = ("%s (%d-%d)"):format(entry.name, entry.min, entry.max) end
        end
        self.uncovered:SetText(#names > 0 and L.AdviceUncovered:format(table.concat(names, ", ")) or "")
    end
    addon.UI.RefreshWhileShown(frame, 2)
    frame:HookScript("OnShow", function(self) self:Refresh() end)
    return frame
end

-- source() -> {result (F.ZoneAdvice), level, unavailable}; actions: guide(result), zone(zone).
function addon.ShowAdvicePage(source, actions)
    page = page or Create()
    addon.UI.AdvicePage = page
    page.source, page.actions = source, actions or {}
    page:Refresh()
    addon.UI.ToolHub.Show(page, "advice")
    return page
end
