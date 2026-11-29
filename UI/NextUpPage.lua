local _, addon = ...
local L = addon.L
-- "Next up" page of the main window: list on the left (ready to turn in, quest log,
-- accept nearby), the selected quest on the right with its numbers, the reason and one
-- main action. Built only from the design kit (UI/Kit.lua).
local Kit = addon.UI.Kit
local WIDTH, HEIGHT, TOP = 600, 420, 44
local LIST_WIDTH, DETAIL_LEFT = 336, 372
local page

local function FormatYards(yards)
    if type(yards) ~= "number" or yards ~= yards or yards < 0 or yards == math.huge then return nil end
    if yards >= 1000 then return ("~%.1fk yd"):format(yards / 1000) end
    return ("~%.0f yd"):format(yards)
end

local function Create()
    local frame = addon.UI.CreateWindow(WIDTH, HEIGHT, L.NextUpTitle)
    frame.hubPage = "next"
    frame.offset, frame.selectedID = 0, nil

    -- Current step of the navigator, framed in the accent colour.
    local current = CreateFrame("Button", nil, frame)
    current:SetPoint("TOPLEFT", 16, -TOP) current:SetSize(LIST_WIDTH, 26)
    Kit.Outline(current, "accent")
    current.icon = addon.UI.CreateLabel(current, "GameFontNormalSmall")
    current.icon:SetPoint("LEFT", 8, 0)
    current.icon:SetText(addon.UI.ActionIcon("objective", 12))
    current.label = addon.UI.CreateLabel(current, "GameFontHighlightSmall")
    current.label:SetPoint("LEFT", 26, 0) current.label:SetPoint("RIGHT", -70, 0)
    current.label:SetJustifyH("LEFT") current.label:SetMaxLines(1)
    current.distance = addon.UI.CreateLabel(current, "GameFontDisableSmall")
    current.distance:SetPoint("RIGHT", -8, 0)
    addon.UI.AddRowHighlight(current)
    current:SetScript("OnClick", function() frame.selectedID = frame.activeID frame:Refresh() end)
    frame.current = current

    -- List: each slot shows either a section caption or a quest row.
    local listTop = TOP + 34
    local slots = math.floor((HEIGHT - listTop - 34) / Kit.ROW_HEIGHT)
    frame.slots = {}
    for index = 1, slots do
        local y = -(listTop + (index - 1) * Kit.ROW_HEIGHT)
        local section = Kit.Section(frame)
        section:SetPoint("TOPLEFT", 16, y) section:SetWidth(LIST_WIDTH) section:SetHeight(Kit.ROW_HEIGHT)
        section:Hide()
        local row = Kit.Row(frame)
        row:SetPoint("TOPLEFT", 16, y) row:SetWidth(LIST_WIDTH)
        row:SetScript("OnClick", function(self, button)
            if not self.data then return end
            frame.selectedID = self.data.id
            if button == "RightButton" then frame:Act(self.data.entry, "map") return end
            frame:Refresh()
        end)
        row:SetScript("OnDoubleClick", function(self) if self.data then frame:Act(self.data.entry, "guide") end end)
        row:EnableMouseWheel(true)
        row:SetScript("OnMouseWheel", function(_, delta) frame:Scroll(-delta) end)
        frame.slots[index] = {section = section, row = row}
    end
    frame:EnableMouseWheel(true)
    frame:SetScript("OnMouseWheel", function(_, delta) frame:Scroll(-delta) end)
    frame.count = addon.UI.CreateLabel(frame, "GameFontDisableSmall")
    frame.count:SetPoint("BOTTOMLEFT", 18, 16)
    frame.empty = addon.UI.CreateLabel(frame, "GameFontHighlightSmall")
    frame.empty:SetPoint("TOPLEFT", 18, -(listTop + 6)) frame.empty:SetWidth(LIST_WIDTH - 8)
    frame.empty:SetJustifyH("LEFT") frame.empty:SetText(L.NextUpEmpty)

    -- Detail panel.
    local divider = Kit.Divider(frame)
    divider:SetWidth(1) divider:SetPoint("TOPLEFT", DETAIL_LEFT - 12, -TOP) divider:SetPoint("BOTTOMLEFT", DETAIL_LEFT - 12, 16)
    local detailWidth = WIDTH - DETAIL_LEFT - 16
    local title = addon.UI.CreateLabel(frame, "GameFontNormal")
    title:SetPoint("TOPLEFT", DETAIL_LEFT, -TOP) title:SetWidth(detailWidth)
    title:SetJustifyH("LEFT") title:SetMaxLines(2)
    local subtitle = addon.UI.CreateLabel(frame, "GameFontDisableSmall")
    subtitle:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -3) subtitle:SetWidth(detailWidth)
    subtitle:SetJustifyH("LEFT") subtitle:SetMaxLines(1)
    local tileWidth = (detailWidth - 6) / 2
    frame.tiles = {}
    for index = 1, 4 do
        local tile = Kit.Tile(frame)
        tile:SetWidth(tileWidth)
        frame.tiles[index] = tile
    end
    local why = Kit.Section(frame)
    why:SetWidth(detailWidth) why:Set(L.NextUpWhy)
    local reason = addon.UI.CreateLabel(frame, "GameFontHighlightSmall")
    reason:SetWidth(detailWidth) reason:SetJustifyH("LEFT") reason:SetMaxLines(7)
    local shared = addon.UI.CreateLabel(frame, "GameFontHighlightSmall")
    shared:SetWidth(detailWidth) shared:SetJustifyH("LEFT") shared:SetMaxLines(2)
    shared:SetTextColor(.4, .8, 1)
    local guide = Kit.Button(frame, L.NextUpGuide, detailWidth, function() frame:Act(frame.shownEntry, "guide") end, "primary")
    guide:SetPoint("BOTTOMLEFT", DETAIL_LEFT, 44)
    local map = Kit.Button(frame, L.NextUpMap, detailWidth, function() frame:Act(frame.shownEntry, "map") end)
    map:SetPoint("BOTTOMLEFT", DETAIL_LEFT, 16)
    frame.detail = {title = title, subtitle = subtitle, why = why, reason = reason, shared = shared, guide = guide, map = map}
    frame.select = addon.UI.CreateLabel(frame, "GameFontDisableSmall")
    frame.select:SetPoint("TOPLEFT", DETAIL_LEFT, -TOP) frame.select:SetWidth(detailWidth)
    frame.select:SetJustifyH("LEFT") frame.select:SetText(L.NextUpSelect)

    function frame:Act(entry, action)
        if not (entry and self.actions) then return end
        if entry.kind == "offer" then
            if self.actions.offerMap then self.actions.offerMap(entry.id) end
        elseif action == "guide" then
            if self.actions.guide then self.actions.guide(entry.id) end
            self.selectedID = entry.id
        elseif self.actions.map then self.actions.map(entry.id) end
        self:Refresh()
    end
    function frame:Scroll(delta)
        self.offset = (self.offset or 0) + delta
        self:Refresh()
    end
    function frame:ShowDetail(entry)
        local detail = self.detail
        self.shownEntry = entry
        self.select:SetShown(entry == nil)
        for _, region in pairs(detail) do region:SetShown(entry ~= nil) end
        for _, tile in ipairs(self.tiles) do tile:SetShown(entry ~= nil) end
        if not entry then return end
        detail.title:SetText(entry.title)
        local parts = {}
        if entry.level then parts[#parts + 1] = L.NextUpLevel .. " " .. entry.level end
        if entry.difficulty and L["DifficultyShort_" .. entry.difficulty] then parts[#parts + 1] = L["DifficultyShort_" .. entry.difficulty] end
        if entry.active then parts[#parts + 1] = L.NextUpActiveShort end
        detail.subtitle:SetText(table.concat(parts, " · "))
        local values = {
            {L.NextUpXP, entry.xp and tostring(entry.xp) or nil},
            {L.NextUpDistance, FormatYards(entry.yards)},
            entry.kind == "offer" and {L.NextUpLevel, entry.level and tostring(entry.level) or nil} or {L.NextUpGoals, entry.goals},
            {L.NextUpState, entry.kind == "offer" and L.NextUpToAccept or (entry.quest.readyToTurnIn and L.ReadyToTurnIn or L.NextUpInLog)},
        }
        local y = TOP + detail.title:GetStringHeight() + 22
        for index, tile in ipairs(self.tiles) do
            tile:Set(values[index][1], values[index][2])
            tile:ClearAllPoints()
            tile:SetPoint("TOPLEFT", DETAIL_LEFT + ((index - 1) % 2) * (tile:GetWidth() + 6), -(y + math.floor((index - 1) / 2) * 44))
        end
        y = y + 92
        detail.why:ClearAllPoints() detail.why:SetPoint("TOPLEFT", DETAIL_LEFT, -y)
        y = y + Kit.SECTION_HEIGHT + 4
        detail.reason:ClearAllPoints() detail.reason:SetPoint("TOPLEFT", DETAIL_LEFT, -y)
        detail.reason:SetText(entry.why or "")
        y = y + detail.reason:GetStringHeight() + 6
        detail.shared:ClearAllPoints() detail.shared:SetPoint("TOPLEFT", DETAIL_LEFT, -y)
        detail.shared:SetText(entry.shared and #entry.shared > 0 and L.NextUpShared:format(table.concat(entry.shared, ", ")) or "")
        -- Offers cannot be guided to as a quest yet; their main action is the map.
        detail.guide:SetShown(entry.kind == "quest")
        detail.map:SetText(entry.kind == "offer" and L.NextUpShowPickup or L.NextUpMap)
    end
    function frame:Refresh()
        if not self.source then return end
        local input = self.source()
        local sections = addon.NextUp.Build(input)
        self.activeID = input.activeID
        local entry = addon.NextUp.Pick(sections, self.selectedID, input.activeID)
        if entry and input.why and not entry.why then entry.why = input.why(entry) end
        -- Current step.
        local active
        for _, section in ipairs(sections) do
            for _, candidate in ipairs(section.entries) do if candidate.id == input.activeID then active = candidate end end
        end
        self.current:SetShown(active ~= nil)
        if active then
            self.current.label:SetText(L.NextUpActive:format(active.title))
            self.current.distance:SetText(FormatYards(active.yards) or "")
        end
        -- List.
        local lines = addon.NextUp.Lines(sections)
        self.offset = math.max(0, math.min(self.offset or 0, #lines - #self.slots))
        for index, slot in ipairs(self.slots) do
            local line = lines[index + self.offset]
            slot.section:SetShown(line ~= nil and line.section ~= nil)
            if line and line.section then slot.section:Set(line.section.title, #line.section.entries) end
            local data = line and line.entry
            slot.row:Set(data and {id = data.id, entry = data, level = data.level, difficulty = data.difficulty,
                title = data.title, chip = data.chip, chipRole = data.chipRole, selected = entry ~= nil and data.id == entry.id})
        end
        self.empty:SetShown(#lines == 0)
        self.count:SetText(#lines > #self.slots and L.ListCount:format(self.offset + 1, math.min(#lines, self.offset + #self.slots), #lines) or "")
        self:ShowDetail(entry)
    end
    addon.UI.RefreshWhileShown(frame, 2)
    frame:HookScript("OnShow", function(self) self:Refresh() end)
    return frame
end

-- source() returns the input of addon.NextUp.Build plus why(entry) -> text.
-- actions: guide(questID), map(questID), offerMap(questID).
function addon.ShowNextUp(source, actions)
    page = page or Create()
    page.source, page.actions = source, actions
    page:Refresh()
    addon.UI.ToolHub.Show(page, "next")
    return page
end
