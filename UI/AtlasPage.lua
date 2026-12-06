local _, addon = ...
local L = addon.L
-- "Zones" page: every zone with quests, how many the character can take now, progress
-- per zone, a level plan, quest chains and the way to the next quest giver.
local Kit = addon.UI.Kit
local Atlas = addon.ZoneAtlas
local WIDTH, HEIGHT, TOP = 600, 600, 44
local LIST_WIDTH, DETAIL_LEFT = 336, 372
local DETAIL_WIDTH = WIDTH - DETAIL_LEFT - 16
-- Lowest y the detail list may reach: the guide button sits above the two bottom buttons.
local DETAIL_BOTTOM, EXTRA_ROW = HEIGHT - 80, 18
local FILTERS = {"fit", "open", "all", "dungeons"}
local page

-- Level range of a zone: its own range (zone facts) where known; one high-level quest would
-- otherwise turn Mulgore into "2-60". Else the span of its quest levels.
local function Range(zone)
    local facts = addon.ZoneFacts and not zone.dungeon and addon.ZoneFacts.Zone(zone)
    if facts and facts.city then return addon.L.ZoneCity end
    local minimum, maximum = zone.minLevel, zone.maxLevel
    if facts then minimum, maximum = facts.min, facts.max end
    if not minimum then return "" end
    if maximum and maximum ~= minimum then return minimum .. "–" .. maximum end
    return tostring(minimum)
end

-- Background driver: steps the runner one zone per frame while something needs the data.
function addon.CreateAtlasDriver(runner, wanted)
    local driver = CreateFrame("Frame")
    driver:SetScript("OnUpdate", function()
        if (runner.dirty or runner:Busy()) and wanted() then
            local started = addon.Performance and addon.Performance:Begin()
            runner:Step(1)
            if started then addon.Performance:Finish("atlas:step", started) end
        end
    end)
    return driver
end

local VERDICT_ROLES = {take = "success", room = "muted", group = "warning", later = "warning", skip = "muted"}

local function Create()
    local frame = addon.UI.CreateWindow(WIDTH, HEIGHT, L.AtlasTitle)
    frame.hubPage = "zones"
    frame.offset, frame.filter = 0, "fit"

    -- Filters.
    frame.filters = {}
    local filterWidth = (LIST_WIDTH - 18) / #FILTERS
    for index, key in ipairs(FILTERS) do
        local button = Kit.Button(frame, L["AtlasFilter_" .. key], filterWidth, function()
            frame.filter, frame.offset = key, 0 frame:Refresh()
        end)
        button:SetHeight(20)
        button:SetPoint("TOPLEFT", 16 + (index - 1) * (filterWidth + 6), -TOP)
        button.key = key
        button.selection = button:CreateTexture(nil, "ARTWORK")
        button.selection:SetPoint("BOTTOMLEFT") button.selection:SetPoint("BOTTOMRIGHT") button.selection:SetHeight(2)
        addon.UI.Theme.Bind(button.selection, "accent", 1)
        frame.filters[index] = button
    end

    -- Level plan in an accent frame.
    local plan = CreateFrame("Button", nil, frame)
    plan:SetPoint("TOPLEFT", 16, -(TOP + 28)) plan:SetSize(LIST_WIDTH, 34)
    Kit.Outline(plan, "accent")
    addon.UI.AddRowHighlight(plan)
    plan.label = addon.UI.CreateLabel(plan, "GameFontHighlightSmall")
    plan.label:SetPoint("LEFT", 8, 0) plan.label:SetPoint("RIGHT", -8, 0)
    plan.label:SetJustifyH("LEFT") plan.label:SetMaxLines(2)
    plan:SetScript("OnClick", function(self) if self.first then frame.selectedID = self.first frame:Refresh() end end)
    frame.plan = plan

    -- Zone list.
    local listTop = TOP + 70
    local slots = math.floor((HEIGHT - listTop - 34) / Kit.ROW_HEIGHT)
    frame.slots = {}
    for index = 1, slots do
        local y = -(listTop + (index - 1) * Kit.ROW_HEIGHT)
        local section = Kit.Section(frame)
        section:SetPoint("TOPLEFT", 16, y) section:SetWidth(LIST_WIDTH) section:SetHeight(Kit.ROW_HEIGHT) section:Hide()
        local row = Kit.Row(frame)
        row:SetPoint("TOPLEFT", 16, y) row:SetWidth(LIST_WIDTH)
        row:SetScript("OnClick", function(self, button)
            if not self.data then return end
            frame.selectedID = self.data.id
            if button == "RightButton" and frame.actions and frame.actions.map then frame.actions.map(self.data.zone) end
            frame:Refresh()
        end)
        row:EnableMouseWheel(true)
        row:SetScript("OnMouseWheel", function(_, delta) frame.offset = frame.offset - delta frame:Refresh() end)
        frame.slots[index] = {section = section, row = row}
    end
    frame:EnableMouseWheel(true)
    frame:SetScript("OnMouseWheel", function(_, delta) frame.offset = frame.offset - delta frame:Refresh() end)
    frame.count = addon.UI.CreateLabel(frame, "GameFontDisableSmall")
    frame.count:SetPoint("BOTTOMLEFT", 18, 16)
    frame.status = addon.UI.CreateLabel(frame, "GameFontHighlightSmall")
    frame.status:SetPoint("TOPLEFT", 18, -(listTop + 6)) frame.status:SetWidth(LIST_WIDTH - 8)
    frame.status:SetJustifyH("LEFT") frame.status:SetMaxLines(4)

    -- Detail panel.
    local divider = Kit.Divider(frame)
    divider:SetWidth(1) divider:SetPoint("TOPLEFT", DETAIL_LEFT - 12, -TOP) divider:SetPoint("BOTTOMLEFT", DETAIL_LEFT - 12, 16)
    local detail = {}
    detail.title = addon.UI.CreateLabel(frame, "GameFontNormal")
    detail.title:SetPoint("TOPLEFT", DETAIL_LEFT, -TOP) detail.title:SetWidth(DETAIL_WIDTH)
    detail.title:SetJustifyH("LEFT") detail.title:SetMaxLines(1)
    detail.subtitle = addon.UI.CreateLabel(frame, "GameFontDisableSmall")
    detail.subtitle:SetPoint("TOPLEFT", DETAIL_LEFT, -(TOP + 18)) detail.subtitle:SetWidth(DETAIL_WIDTH)
    detail.subtitle:SetJustifyH("LEFT") detail.subtitle:SetMaxLines(1)
    frame.map = Kit.MiniMap(frame, DETAIL_WIDTH)
    frame.tiles = {}
    for index = 1, 4 do
        local tile = Kit.Tile(frame)
        tile:SetWidth((DETAIL_WIDTH - 6) / 2)
        frame.tiles[index] = tile
    end
    detail.questsSection = Kit.Section(frame) detail.questsSection:SetWidth(DETAIL_WIDTH)
    frame.questRows = {}
    for index = 1, 5 do
        local row = Kit.Row(frame)
        row:SetWidth(DETAIL_WIDTH) row:SetHeight(18)
        row:SetScript("OnClick", function(self)
            if self.data and frame.actions and frame.actions.giver then frame.actions.giver(frame.shownZone, self.data.id) end
        end)
        frame.questRows[index] = row
    end
    detail.logLine = addon.UI.CreateLabel(frame, "GameFontHighlightSmall")
    detail.logLine:SetWidth(DETAIL_WIDTH) detail.logLine:SetJustifyH("LEFT") detail.logLine:SetMaxLines(3)
    addon.UI.Theme.Bind(detail.logLine, "xp", nil, "text")
    -- Quests that fit your level but are still locked, and why.
    detail.lockedSection = Kit.Section(frame) detail.lockedSection:SetWidth(DETAIL_WIDTH) detail.lockedSection:Set(L.LockedTitle)
    -- Dungeons: who in your group has quests for it.
    detail.groupLine = addon.UI.CreateLabel(frame, "GameFontHighlightSmall")
    detail.groupLine:SetWidth(DETAIL_WIDTH) detail.groupLine:SetJustifyH("LEFT") detail.groupLine:SetMaxLines(2)
    detail.groupLine:SetTextColor(.4, .8, 1)
    detail.chainsSection = Kit.Section(frame) detail.chainsSection:SetWidth(DETAIL_WIDTH) detail.chainsSection:Set(L.AtlasChains)
    -- Locked quests and chains as rows (full text in the tooltip), only as many as fit above the buttons.
    frame.extraRows = {}
    for index = 1, 6 do
        local row = Kit.Row(frame)
        row:SetWidth(DETAIL_WIDTH) row:SetHeight(EXTRA_ROW)
        if addon.UI.BindTooltip then addon.UI.BindTooltip(row, function(self) return self.tipTitle, self.tip end) end
        frame.extraRows[index] = row
    end
    detail.guide = Kit.Button(frame, L.AtlasGuide, DETAIL_WIDTH, function()
        local zone = frame.shownZone
        if not (zone and frame.actions) then return end
        if zone.dungeon and zone.entrance and frame.actions.entrance then frame.actions.entrance(zone)
        elseif frame.actions.guide then frame.actions.guide(zone) end
    end, "primary")
    detail.guide:SetPoint("BOTTOMLEFT", DETAIL_LEFT, 44)
    local half = (DETAIL_WIDTH - 6) / 2
    detail.mapButton = Kit.Button(frame, L.NextUpMap, half, function()
        if frame.shownZone and frame.actions and frame.actions.map then frame.actions.map(frame.shownZone) end
    end)
    detail.mapButton:SetPoint("BOTTOMLEFT", DETAIL_LEFT, 16)
    -- Zone goal: finish this zone, with progress in the navigator.
    detail.goalButton = Kit.Button(frame, L.ZoneGoalButton, half, function()
        if frame.shownZone and frame.actions and frame.actions.goal then
            frame.actions.goal(frame.shownZone)
            frame:ShowZone(frame.shownZone, frame.shownLevel)
        end
    end)
    detail.goalButton:SetPoint("BOTTOMLEFT", DETAIL_LEFT + half + 6, 16)
    frame.detail = detail

    -- Dungeon preparation entry (members with quests) for one dungeon zone, or nil.
    function frame:DungeonGroup(zone)
        -- Asked once per refresh (it checks every group member's quests).
        if not self.groupCache then self.groupCache = self.input and self.input.dungeonGroup and self.input.dungeonGroup() or {} end
        for _, entry in ipairs(self.groupCache) do if entry.zone.id == zone.id then return entry end end
    end
    function frame:ShowZone(zone, level)
        self.shownZone, self.shownLevel = zone, level
        for _, region in pairs(self.detail) do region:SetShown(zone ~= nil) end
        for _, tile in ipairs(self.tiles) do tile:SetShown(zone ~= nil) end
        for _, row in ipairs(self.questRows) do row:Hide() end
        for _, row in ipairs(self.extraRows) do row:Hide() end
        self.map:Hide()
        if not zone then return end
        detail.title:SetText(zone.name)
        local range = Range(zone)
        -- The zone's own level range and, for starting zones of the other faction, a warning.
        local facts = addon.ZoneFacts and addon.ZoneFacts.Zone(zone)
        local faction = self.input and self.input.faction
        local extra = ""
        if addon.ZoneFacts and addon.ZoneFacts.Hostile(zone, faction) then extra = extra .. " · " .. addon.UI.Theme.Text("warning", L.ZoneHostile) end
        local rangeText = range == L.ZoneCity and range or (L.NextUpLevel .. " " .. range)
        detail.subtitle:SetText((zone.continent or "") .. (range ~= "" and (" · " .. rangeText) or "") .. extra)
        local y = TOP + 38
        local player = self.input and self.input.player and self.input.player(zone.mapID)
        local mapHeight = zone.mapID and self.map:Draw(zone.mapID, nil, player)
        if mapHeight then
            self.map:ClearAllPoints() self.map:SetPoint("TOPLEFT", DETAIL_LEFT, -y)
            y = y + mapHeight + 8
        end
        local values = {
            {L.AtlasAvailable, zone.fitting .. " / " .. #zone.available},
            {L.NextUpInLog, tostring(zone.inLog)},
            {L.AtlasDone, zone.completed .. " / " .. zone.total},
            {L.AtlasSoon, tostring(zone.soon)},
        }
        local group = zone.dungeon and self:DungeonGroup(zone) or nil
        if zone.dungeon then
            -- Dungeons: recommended level, your quests, group members with quests, what you can still pick up.
            local recommended = addon.ZoneFacts and addon.ZoneFacts.Dungeon(zone, self.input and self.input.faction)
            values = {
                {L.DungeonRecommended, recommended and tostring(recommended) or nil},
                {L.NextUpInLog, tostring(zone.inLog)},
                {L.DungeonGroupTile, group and tostring(#group.members) or "0"},
                {L.DungeonPickupsTile, tostring(#zone.available)},
            }
        end
        for index, tile in ipairs(self.tiles) do
            tile:Set(values[index][1], values[index][2])
            tile:ClearAllPoints()
            tile:SetPoint("TOPLEFT", DETAIL_LEFT + ((index - 1) % 2) * (tile:GetWidth() + 6), -(y + math.floor((index - 1) / 2) * 44))
        end
        y = y + 92
        detail.questsSection:ClearAllPoints() detail.questsSection:SetPoint("TOPLEFT", DETAIL_LEFT, -y)
        detail.questsSection:Set(L.AtlasQuests, #zone.available)
        y = y + Kit.SECTION_HEIGHT + 2
        -- With verdicts: worthwhile quests first, each with "take", "if room", "group", "later" or "skip".
        local verdicts = not zone.dungeon and self.source and self.input and self.input.pickups and self.input.pickups(zone) or nil
        for index, row in ipairs(self.questRows) do
            local entry = verdicts and verdicts[index]
            local quest = entry and entry.quest or (not verdicts and zone.available[index]) or nil
            local fits = quest and quest.level and level and quest.level >= level - 4 and quest.level <= level + 3
            row:Set(quest and {id = quest.id, level = quest.level, title = quest.title or L.QuestNumber:format(quest.id),
                difficulty = fits and "green" or (quest.level and level and quest.level > level and "orange" or "gray"),
                chip = entry and addon.ZoneAdvice.VerdictText(entry.verdict) or nil,
                chipRole = entry and VERDICT_ROLES[entry.verdict] or nil})
            if quest and y + 18 > DETAIL_BOTTOM then row:Hide() quest = nil end
            if quest then row:ClearAllPoints() row:SetPoint("TOPLEFT", DETAIL_LEFT, -y) y = y + 18 end
        end
        if #zone.available == 0 then y = y + 4 end
        -- Dungeons: what you already carry for it.
        local carried = {}
        for index, quest in ipairs(zone.logList or {}) do if index <= 4 then carried[index] = quest.title or L.QuestNumber:format(quest.id) end end
        detail.logLine:SetShown(zone.dungeon == true and #carried > 0)
        if detail.logLine:IsShown() then
            detail.logLine:ClearAllPoints() detail.logLine:SetPoint("TOPLEFT", DETAIL_LEFT, -(y + 2))
            detail.logLine:SetText(L.AtlasDungeonLog:format(table.concat(carried, ", ")))
            y = y + detail.logLine:GetStringHeight() + 6
        end
        local mates = {}
        for _, member in ipairs(group and group.members or {}) do mates[#mates + 1] = ("%s %d"):format(member.name, member.count) end
        detail.groupLine:SetShown(#mates > 0)
        if #mates > 0 then
            detail.groupLine:ClearAllPoints() detail.groupLine:SetPoint("TOPLEFT", DETAIL_LEFT, -(y + 2))
            detail.groupLine:SetText(L.DungeonGroupLine:format(table.concat(mates, " · ")))
            y = y + detail.groupLine:GetStringHeight() + 6
        end
        -- Still locked and chains: a section only when at least one row fits above the buttons.
        local used = 0
        local function AddSection(section, title, count, entries)
            section:Hide()
            if #entries == 0 or y + 4 + Kit.SECTION_HEIGHT + 2 + EXTRA_ROW > DETAIL_BOTTOM then return end
            y = y + 4
            section:ClearAllPoints() section:SetPoint("TOPLEFT", DETAIL_LEFT, -y) section:Set(title, count) section:Show()
            y = y + Kit.SECTION_HEIGHT + 2
            for _, entry in ipairs(entries) do
                local row = self.extraRows[used + 1]
                if not row or y + EXTRA_ROW > DETAIL_BOTTOM then break end
                used = used + 1
                row:Set({title = entry.title, chip = entry.chip, chipRole = "muted", difficulty = entry.difficulty})
                row.tipTitle, row.tip = entry.title, entry.tip
                row:ClearAllPoints() row:SetPoint("TOPLEFT", DETAIL_LEFT, -y)
                y = y + EXTRA_ROW
            end
        end
        local locked = {}
        for _, line in ipairs(self.input and self.input.locked and self.input.locked(zone) or {}) do
            if type(line) == "table" then locked[#locked + 1] = {title = line.title, tip = line.reason, difficulty = "gray"}
            else locked[#locked + 1] = {title = tostring(line), difficulty = "gray"} end
        end
        AddSection(detail.lockedSection, L.LockedTitle, #(zone.locked or {}), locked)
        local chains = {}
        for index, chain in ipairs(zone.chains or {}) do
            if index > 3 then break end
            local step = L.AtlasChainStep:format(chain.done, #chain.steps)
            chains[index] = {title = chain.title or "", chip = ("%d/%d"):format(chain.done, #chain.steps), tip = step}
        end
        AddSection(detail.chainsSection, L.AtlasChains, #(zone.chains or {}), chains)
        detail.guide:SetShown(#zone.available > 0 or (zone.dungeon and zone.entrance ~= nil))
        detail.guide:SetText(zone.dungeon and zone.entrance and L.AtlasEntrance or L.AtlasGuide)
        local isGoal = self.actions and self.actions.isGoal and self.actions.isGoal(zone)
        detail.goalButton:SetText(isGoal and L.ZoneGoalClearButton or L.ZoneGoalButton)
        detail.goalButton:SetShown(not zone.dungeon and self.actions ~= nil and self.actions.goal ~= nil)
    end

    function frame:Refresh()
        if not self.source then return end
        local input = self.source()
        self.input, self.groupCache = input, nil
        for _, button in ipairs(self.filters) do button.selection:SetShown(button.key == self.filter) end
        local zones = input.zones
        if not zones then
            self.status:SetText(input.unavailable and L.AtlasNeedsQuestie or L.AtlasBuilding)
            self.status:Show() self.plan:Hide()
            for _, slot in ipairs(self.slots) do slot.section:Hide() slot.row:Hide() end
            self.count:SetText("")
            self:ShowZone(nil)
            return
        end
        local level = input.level
        local shown = Atlas.Filter(zones, self.filter, level)
        -- Dungeons Questie does not know yet come from the zone facts (level only).
        if self.filter == "dungeons" and addon.ZoneFacts then
            for _, extra in ipairs(addon.ZoneFacts.MissingDungeons(zones, input.faction)) do shown[#shown + 1] = extra end
        end
        self.status:SetShown(#shown == 0)
        self.status:SetText(L.AtlasNothing)
        -- Level plan.
        local target = level and math.min(level + 5, input.maxLevel or 60)
        local steps = Atlas.LevelPlan(zones, level, target, 4)
        local advice = input.advice
        local recommendedZone = advice and advice.switch and advice.best and advice.best.zone.id or nil
        self.plan:SetShown((#steps > 0 or recommendedZone ~= nil) and self.filter ~= "dungeons")
        if recommendedZone then
            -- Another zone clearly pays off more: say so instead of the level plan.
            local there, here = addon.ZoneAdvice.Describe(advice)
            self.plan.label:SetText(addon.UI.Theme.Text("accent", L.AdviceRecommended) .. " " .. there .. (here and ("\n" .. here) or ""))
            self.plan.first = recommendedZone
        elseif #steps > 0 then
            local parts = {}
            for index, step in ipairs(steps) do parts[index] = step.zone.name .. " (" .. step.count .. ")" end
            self.plan.label:SetText(L.AtlasPlan:format(target) .. "\n" .. table.concat(parts, " › "))
            self.plan.first = steps[1].zone.id
        end
        -- Sections per continent, in the filter's order; dungeons by how they fit your level.
        local sections, byContinent = {}, {}
        local Facts, faction = addon.ZoneFacts, input.faction
        local function Recommended(zone) return Facts and Facts.Dungeon(zone, faction) or zone.minLevel end
        if self.filter == "dungeons" then
            table.sort(shown, function(a, b)
                local ra, rb = Recommended(a) or 99, Recommended(b) or 99
                if ra ~= rb then return ra < rb end
                return a.name < b.name
            end)
        end
        for _, zone in ipairs(shown) do
            local key = zone.continent or ""
            if zone.dungeon then
                local fit = Facts and Facts.DungeonFit(Recommended(zone), level)
                key = fit == "now" and L.DungeonsNow or fit == "past" and L.DungeonsPast or L.DungeonsLater
            end
            local section = byContinent[key]
            if not section then section = {title = key, entries = {}} byContinent[key] = section sections[#sections + 1] = section end
            section.entries[#section.entries + 1] = zone
        end
        if self.filter == "dungeons" then
            local order = {[L.DungeonsNow] = 1, [L.DungeonsLater] = 2, [L.DungeonsPast] = 3}
            table.sort(sections, function(a, b) return (order[a.title] or 4) < (order[b.title] or 4) end)
        end
        local lines, selected = {}, nil
        for _, section in ipairs(sections) do
            lines[#lines + 1] = {section = section}
            for _, zone in ipairs(section.entries) do
                lines[#lines + 1] = {zone = zone}
                if zone.id == self.selectedID then selected = zone end
            end
        end
        selected = selected or (sections[1] and sections[1].entries[1])
        self.offset = math.max(0, math.min(self.offset or 0, #lines - #self.slots))
        for index, slot in ipairs(self.slots) do
            local line = lines[index + self.offset]
            slot.section:SetShown(line ~= nil and line.section ~= nil)
            if line and line.section then slot.section:Set(line.section.title, #line.section.entries) end
            local zone = line and line.zone
            local available = zone and #zone.available or 0
            local recommended = zone and zone.dungeon and Recommended(zone) or nil
            local fit = recommended and Facts and Facts.DungeonFit(recommended, level)
            local dungeonGroup = zone and zone.dungeon and self:DungeonGroup(zone)
            local groupText = dungeonGroup and #dungeonGroup.members > 0 and ("  " .. addon.UI.Theme.Text("xp", L.DungeonGroupShort:format(#dungeonGroup.members))) or ""
            slot.row:Set(zone and {id = zone.id, zone = zone, difficulty = Atlas.Difficulty(zone, level),
                -- Dungeons: recommended level; zones: where the zone starts (not its lowest quest).
                level = zone.dungeon and recommended or (Facts and Facts.StartLevel(zone) or zone.minLevel),
                title = zone.name .. "  " .. addon.UI.Theme.Text("muted", zone.dungeon and "" or Range(zone)) .. groupText,
                chip = zone.dungeon and recommended and L.DungeonLevelChip:format(recommended)
                    or zone.id == recommendedZone and L.AdviceChip or available > 0 and L.AtlasAvailableChip:format(available) or nil,
                chipRole = zone.dungeon and (fit == "now" and "accent" or "muted")
                    or zone.id == recommendedZone and "accent" or zone.fitting > 0 and "success" or "muted",
                fraction = zone.total > 0 and zone.completed / zone.total or nil,
                selected = selected ~= nil and zone.id == selected.id})
        end
        self.count:SetText(#lines > #self.slots and L.ListCount:format(self.offset + 1, math.min(#lines, self.offset + #self.slots), #lines) or "")
        self:ShowZone(selected, level)
    end
    addon.UI.RefreshWhileShown(frame, 1)
    frame:HookScript("OnShow", function(self) self:Refresh() end)
    return frame
end

-- source() -> {zones (nil while building), unavailable, level, maxLevel, player(mapID)}.
-- actions: guide(zone), giver(zone, questID), map(zone).
function addon.ShowAtlas(source, actions)
    page = page or Create()
    page.source, page.actions = source, actions
    page:Refresh()
    addon.UI.ToolHub.Show(page, "zones")
    return page
end
