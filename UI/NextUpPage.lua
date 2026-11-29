local _, addon = ...
local L = addon.L
-- "Next up" page of the main window: list on the left (ready to turn in, quest log,
-- accept nearby), the selected quest on the right with a small zone map, its numbers,
-- the reason, item and reward icons and one main action. Built from the design kit.
local Kit = addon.UI.Kit
local WIDTH, HEIGHT, TOP = 600, 560, 44
local LIST_WIDTH, DETAIL_LEFT = 336, 372
local DETAIL_WIDTH = WIDTH - DETAIL_LEFT - 16
local MAX_REWARDS = 6
local page

local function FormatYards(yards)
    if type(yards) ~= "number" or yards ~= yards or yards < 0 or yards == math.huge then return nil end
    if yards >= 1000 then return ("~%.1fk yd"):format(yards / 1000) end
    return ("~%.0f yd"):format(yards)
end

-- Small zone map: the zone's map art scaled to the panel width, a pin for the target,
-- a dot for the player and a line between them. Hidden when the client has no map art.
local function CreateMiniMap(parent, width)
    local map = CreateFrame("Frame", nil, parent)
    map:SetSize(width, 1)
    map.background = map:CreateTexture(nil, "BACKGROUND")
    map.background:SetAllPoints()
    addon.UI.Theme.Bind(map.background, "surface", 1)
    Kit.Outline(map, "separator")
    map.tiles = {}
    map.target = map:CreateTexture(nil, "OVERLAY", nil, 2)
    map.target:SetSize(9, 9)
    addon.UI.Theme.Bind(map.target, "accent", 1)
    map.player = map:CreateTexture(nil, "OVERLAY", nil, 3)
    map.player:SetSize(6, 6) map.player:SetColorTexture(1, 1, 1, 1)
    if map.CreateLine then
        map.line = map:CreateLine(nil, "OVERLAY", nil, 1)
        if map.line.SetThickness then map.line:SetThickness(2) end
        addon.UI.Theme.Bind(map.line, "accent", .75)
    end
    -- Returns the shown height, or nil when nothing could be drawn.
    function map:Draw(mapID, target, player)
        local api = C_Map
        local layers = mapID and api and api.GetMapArtLayers and api.GetMapArtLayers(mapID)
        local layer = type(layers) == "table" and layers[1]
        local textures = layer and api.GetMapArtLayerTextures and api.GetMapArtLayerTextures(mapID, 1)
        if not (layer and type(textures) == "table" and #textures > 0 and (layer.layerWidth or 0) > 0 and (layer.tileWidth or 0) > 0) then
            self:Hide() return nil
        end
        local scale = width / layer.layerWidth
        local height = math.floor(layer.layerHeight * scale + .5)
        local columns = math.ceil(layer.layerWidth / layer.tileWidth)
        self:SetHeight(height)
        for index, file in ipairs(textures) do
            local tile = self.tiles[index] or self:CreateTexture(nil, "ARTWORK")
            self.tiles[index] = tile
            local column, row = (index - 1) % columns, math.floor((index - 1) / columns)
            tile:SetSize(layer.tileWidth * scale, layer.tileHeight * scale)
            tile:ClearAllPoints() tile:SetPoint("TOPLEFT", column * layer.tileWidth * scale, -row * layer.tileHeight * scale)
            tile:SetTexture(file) tile:Show()
        end
        for index = #textures + 1, #self.tiles do self.tiles[index]:Hide() end
        local function Place(region, point)
            local shown = point and type(point.x) == "number" and type(point.y) == "number"
                and point.x >= 0 and point.x <= 1 and point.y >= 0 and point.y <= 1
            region:SetShown(shown == true)
            if shown then region:ClearAllPoints() region:SetPoint("CENTER", self, "TOPLEFT", point.x * width, -point.y * height) end
            return shown
        end
        local hasTarget, hasPlayer = Place(self.target, target), Place(self.player, player)
        if self.line then
            self.line:SetShown(hasTarget and hasPlayer)
            if hasTarget and hasPlayer then
                self.line:SetStartPoint("TOPLEFT", self, player.x * width, -player.y * height)
                self.line:SetEndPoint("TOPLEFT", self, target.x * width, -target.y * height)
            end
        end
        self:Show()
        return height
    end
    map:Hide()
    return map
end

-- Item or reward icon with the game's item tooltip.
local function CreateIcon(parent, size)
    local icon = CreateFrame("Button", nil, parent)
    icon:SetSize(size, size)
    icon.texture = icon:CreateTexture(nil, "ARTWORK")
    icon.texture:SetAllPoints()
    Kit.Outline(icon, "separator")
    icon:SetScript("OnEnter", function(self)
        if not (self.info and GameTooltip) then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if self.info.itemID and GameTooltip.SetItemByID then GameTooltip:SetItemByID(self.info.itemID)
        else GameTooltip:SetText(self.info.name or L.RewardItemPending) end
        GameTooltip:Show()
    end)
    icon:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    icon:Hide()
    return icon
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
    frame.keyHint = addon.UI.CreateLabel(frame, "GameFontDisableSmall")
    frame.keyHint:SetPoint("BOTTOMRIGHT", frame, "BOTTOMLEFT", 16 + LIST_WIDTH, 16)
    frame.keyHint:SetText(L.NextUpKeys)
    frame.empty = addon.UI.CreateLabel(frame, "GameFontHighlightSmall")
    frame.empty:SetPoint("TOPLEFT", 18, -(listTop + 6)) frame.empty:SetWidth(LIST_WIDTH - 8)
    frame.empty:SetJustifyH("LEFT") frame.empty:SetText(L.NextUpEmpty)

    -- Detail panel.
    local divider = Kit.Divider(frame)
    divider:SetWidth(1) divider:SetPoint("TOPLEFT", DETAIL_LEFT - 12, -TOP) divider:SetPoint("BOTTOMLEFT", DETAIL_LEFT - 12, 16)
    local title = addon.UI.CreateLabel(frame, "GameFontNormal")
    title:SetPoint("TOPLEFT", DETAIL_LEFT, -TOP) title:SetWidth(DETAIL_WIDTH)
    title:SetJustifyH("LEFT") title:SetMaxLines(2)
    local subtitle = addon.UI.CreateLabel(frame, "GameFontDisableSmall")
    subtitle:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -3) subtitle:SetWidth(DETAIL_WIDTH)
    subtitle:SetJustifyH("LEFT") subtitle:SetMaxLines(1)
    frame.map = CreateMiniMap(frame, DETAIL_WIDTH)
    local tileWidth = (DETAIL_WIDTH - 6) / 2
    frame.tiles = {}
    for index = 1, 4 do
        local tile = Kit.Tile(frame)
        tile:SetWidth(tileWidth)
        frame.tiles[index] = tile
    end
    local why = Kit.Section(frame)
    why:SetWidth(DETAIL_WIDTH) why:Set(L.NextUpWhy)
    local reason = addon.UI.CreateLabel(frame, "GameFontHighlightSmall")
    reason:SetWidth(DETAIL_WIDTH) reason:SetJustifyH("LEFT") reason:SetMaxLines(5)
    local shared = addon.UI.CreateLabel(frame, "GameFontHighlightSmall")
    shared:SetWidth(DETAIL_WIDTH) shared:SetJustifyH("LEFT") shared:SetMaxLines(2)
    shared:SetTextColor(.4, .8, 1)
    -- Quest item to use: icon and name.
    frame.item = CreateIcon(frame, 18)
    frame.itemLabel = addon.UI.CreateLabel(frame, "GameFontHighlightSmall")
    frame.itemLabel:SetPoint("LEFT", frame.item, "RIGHT", 6, 0) frame.itemLabel:SetWidth(DETAIL_WIDTH - 26)
    frame.itemLabel:SetJustifyH("LEFT") frame.itemLabel:SetMaxLines(1)
    -- Reward icons in one line under a caption.
    frame.rewardCaption = addon.UI.CreateLabel(frame, "GameFontDisableSmall")
    frame.rewardCaption:SetText(L.NextUpRewards)
    frame.rewards = {}
    for index = 1, MAX_REWARDS do frame.rewards[index] = CreateIcon(frame, 22) end
    local guide = Kit.Button(frame, L.NextUpGuide, DETAIL_WIDTH, function() frame:Act(frame.shownEntry, "guide") end, "primary")
    guide:SetPoint("BOTTOMLEFT", DETAIL_LEFT, 44)
    local map = Kit.Button(frame, L.NextUpMap, DETAIL_WIDTH, function() frame:Act(frame.shownEntry, "map") end)
    map:SetPoint("BOTTOMLEFT", DETAIL_LEFT, 16)
    frame.detail = {title = title, subtitle = subtitle, why = why, reason = reason, shared = shared, guide = guide, map = map}
    frame.select = addon.UI.CreateLabel(frame, "GameFontDisableSmall")
    frame.select:SetPoint("TOPLEFT", DETAIL_LEFT, -TOP) frame.select:SetWidth(DETAIL_WIDTH)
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
    -- Arrow keys move the selection, Enter guides there (only while the mouse is over the page).
    function frame:Step(delta)
        local entries = self.entries or {}
        if #entries == 0 then return end
        local position = 1
        for index, entry in ipairs(entries) do if self.shownEntry and entry.id == self.shownEntry.id then position = index end end
        position = math.max(1, math.min(#entries, position + delta))
        self.selectedID = entries[position].id
        -- Keep the selection in view.
        local line = self.lineOf and self.lineOf[self.selectedID]
        if line then
            if line <= self.offset then self.offset = math.max(0, line - 2)
            elseif line > self.offset + #self.slots then self.offset = line - #self.slots end
        end
        self:Refresh()
    end
    function frame:HandleKey(key)
        if key == "UP" then self:Step(-1) return true end
        if key == "DOWN" then self:Step(1) return true end
        if key == "ENTER" then self:Act(self.shownEntry, "guide") return true end
        return false
    end
    if frame.EnableKeyboard and frame.SetPropagateKeyboardInput then
        frame:SetScript("OnKeyDown", function(self, key)
            local handled = self:HandleKey(key)
            self:SetPropagateKeyboardInput(not handled)
        end)
        frame.keys = CreateFrame("Frame", nil, frame)
        frame.keys:SetScript("OnUpdate", function()
            local over = frame.IsMouseOver and frame:IsMouseOver() and not (InCombatLockdown and InCombatLockdown())
            if over ~= frame.keyboard then frame.keyboard = over frame:EnableKeyboard(over == true) end
        end)
    end
    function frame:ShowDetail(entry)
        local detail = self.detail
        self.shownEntry = entry
        self.select:SetShown(entry == nil)
        for _, region in pairs(detail) do region:SetShown(entry ~= nil) end
        for _, tile in ipairs(self.tiles) do tile:SetShown(entry ~= nil) end
        self.map:SetShown(false) self.item:Hide() self.itemLabel:Hide() self.rewardCaption:Hide()
        for _, icon in ipairs(self.rewards) do icon:Hide() end
        if not entry then return end
        local input = self.input or {}
        detail.title:SetText(entry.title)
        local parts = {}
        if entry.level then parts[#parts + 1] = L.NextUpLevel .. " " .. entry.level end
        if entry.difficulty and L["DifficultyShort_" .. entry.difficulty] then parts[#parts + 1] = L["DifficultyShort_" .. entry.difficulty] end
        if entry.active then parts[#parts + 1] = L.NextUpActiveShort end
        detail.subtitle:SetText(table.concat(parts, " · "))
        local y = TOP + detail.title:GetStringHeight() + 22
        -- Zone map with the target and the player.
        local target = input.target and input.target(entry)
        local player = target and input.player and input.player(target.mapID)
        local mapHeight = target and self.map:Draw(target.mapID, target, player)
        if mapHeight then
            self.map:ClearAllPoints() self.map:SetPoint("TOPLEFT", DETAIL_LEFT, -y)
            y = y + mapHeight + 8
        end
        local values = {
            {L.NextUpXP, entry.xp and tostring(entry.xp) or nil},
            {L.NextUpDistance, FormatYards(entry.yards)},
            entry.kind == "offer" and {L.NextUpLevel, entry.level and tostring(entry.level) or nil} or {L.NextUpGoals, entry.goals},
            {L.NextUpState, entry.kind == "offer" and L.NextUpToAccept or (entry.quest.readyToTurnIn and L.ReadyToTurnIn or L.NextUpInLog)},
        }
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
        local sharedText = entry.shared and #entry.shared > 0 and L.NextUpShared:format(table.concat(entry.shared, ", ")) or ""
        detail.shared:SetText(sharedText)
        if sharedText ~= "" then y = y + detail.shared:GetStringHeight() + 6 end
        -- Quest item to use.
        local item = input.item and input.item(entry)
        if item then
            self.item.info = item
            self.item.texture:SetTexture(item.texture or "Interface\\Icons\\INV_Misc_QuestionMark")
            self.item:ClearAllPoints() self.item:SetPoint("TOPLEFT", DETAIL_LEFT, -y)
            self.item:Show() self.itemLabel:SetText(L.QuestItemAction .. ": " .. (item.name or "")) self.itemLabel:Show()
            y = y + 24
        end
        -- Reward icons.
        local rewards = input.rewards and input.rewards(entry) or {}
        if #rewards > 0 then
            self.rewardCaption:ClearAllPoints() self.rewardCaption:SetPoint("TOPLEFT", DETAIL_LEFT, -y) self.rewardCaption:Show()
            y = y + 16
            for index, icon in ipairs(self.rewards) do
                local info = rewards[index]
                icon.info = info
                icon:SetShown(info ~= nil)
                if info then
                    icon.texture:SetTexture(info.texture or "Interface\\Icons\\INV_Misc_QuestionMark")
                    icon:ClearAllPoints() icon:SetPoint("TOPLEFT", DETAIL_LEFT + (index - 1) * 26, -y)
                end
            end
        end
        -- Offers cannot be guided to as a quest yet; their main action is the map.
        detail.guide:SetShown(entry.kind == "quest")
        detail.map:SetText(entry.kind == "offer" and L.NextUpShowPickup or L.NextUpMap)
    end
    function frame:Refresh()
        if not self.source then return end
        local input = self.source()
        self.input = input
        local sections = addon.NextUp.Build(input)
        self.activeID = input.activeID
        local entry = addon.NextUp.Pick(sections, self.selectedID, input.activeID)
        if entry and input.why and not entry.why then entry.why = input.why(entry) end
        -- Current step.
        local active
        self.entries = {}
        for _, section in ipairs(sections) do
            for _, candidate in ipairs(section.entries) do
                self.entries[#self.entries + 1] = candidate
                if candidate.id == input.activeID then active = candidate end
            end
        end
        self.current:SetShown(active ~= nil)
        if active then
            self.current.label:SetText(L.NextUpActive:format(active.title))
            self.current.distance:SetText(FormatYards(active.yards) or "")
        end
        -- List.
        local lines = addon.NextUp.Lines(sections)
        self.lineOf = {}
        for index, line in ipairs(lines) do if line.entry then self.lineOf[line.entry.id] = index end end
        self.offset = math.max(0, math.min(self.offset or 0, #lines - #self.slots))
        for index, slot in ipairs(self.slots) do
            local line = lines[index + self.offset]
            slot.section:SetShown(line ~= nil and line.section ~= nil)
            if line and line.section then slot.section:Set(line.section.title, #line.section.entries) end
            local data = line and line.entry
            slot.row:Set(data and {id = data.id, entry = data, level = data.level, difficulty = data.difficulty, icon = data.icon,
                fraction = data.fraction, title = data.title, chip = data.chip, chipRole = data.chipRole,
                selected = entry ~= nil and data.id == entry.id})
        end
        self.empty:SetShown(#lines == 0)
        self.count:SetText(#lines > #self.slots and L.ListCount:format(self.offset + 1, math.min(#lines, self.offset + #self.slots), #lines) or "")
        self:ShowDetail(entry)
    end
    addon.UI.RefreshWhileShown(frame, 2)
    frame:HookScript("OnShow", function(self) self:Refresh() end)
    return frame
end

-- source() returns the input of addon.NextUp.Build plus why(entry), target(entry),
-- player(mapID), item(entry) and rewards(entry).
-- actions: guide(questID), map(questID), offerMap(questID). selectID picks a quest to show.
function addon.ShowNextUp(source, actions, selectID)
    page = page or Create()
    page.source, page.actions = source, actions
    if selectID then page.selectedID = selectID end
    page:Refresh()
    addon.UI.ToolHub.Show(page, "next")
    return page
end
