local _, addon = ...
-- Design kit: the small set of building blocks every FQN window uses, so all of them
-- share one look. One accent colour (theme role "accent") marks the main action and
-- the current selection; everything else stays quiet.
--   Section  muted caption with a count and a thin line under it
--   Row      one dense line: difficulty dot, level, title, chip on the right
--   Chip     short status word on a tinted background ("Ready to turn in", "4/10")
--   Tile     caption and one large value (XP, distance, ...)
--   Button   secondary by default; kind "primary" gets the accent frame and text
local Kit = {}
addon.UI.Kit = Kit
local Theme = addon.UI.Theme

Kit.ROW_HEIGHT = 20
Kit.SECTION_HEIGHT = 22

-- Fills a texture with a theme role and keeps it in sync with theme changes.
local function Paint(texture, role, alpha) Theme.Bind(texture, role, alpha) return texture end

function Kit.Divider(parent)
    local line = parent:CreateTexture(nil, "ARTWORK")
    line:SetHeight(1)
    return Paint(line, "separator", .55)
end

function Kit.Section(parent)
    local section = CreateFrame("Frame", nil, parent)
    section:SetHeight(Kit.SECTION_HEIGHT)
    section.label = addon.UI.CreateLabel(section, "GameFontDisableSmall")
    section.label:SetPoint("BOTTOMLEFT", 2, 5)
    section.label:SetJustifyH("LEFT")
    section.line = Kit.Divider(section)
    section.line:SetPoint("BOTTOMLEFT", 0, 1) section.line:SetPoint("BOTTOMRIGHT", 0, 1)
    function section:Set(text, count)
        self.label:SetText(count and (text .. "  ·  " .. count) or text)
    end
    return section
end

-- Chip colours: role of the text; the background is the same role, faint.
function Kit.Chip(parent)
    local chip = CreateFrame("Frame", nil, parent)
    chip:SetHeight(16)
    chip.background = chip:CreateTexture(nil, "BACKGROUND")
    chip.background:SetAllPoints()
    chip.label = addon.UI.CreateLabel(chip, "GameFontHighlightSmall")
    chip.label:SetPoint("CENTER", 0, 0)
    chip.label:SetMaxLines(1)
    -- maxWidth (optional): the chip never gets wider; shorter (optional) is used first when
    -- text does not fit, and whatever still does not fit is cut with "...".
    function chip:Set(text, role, maxWidth, shorter)
        self:SetShown(text ~= nil and text ~= "")
        if not text or text == "" then return end
        role = role or "muted"
        if self.label.SetWidth then self.label:SetWidth(0) end
        self.label:SetText(text)
        local width = self.label:GetStringWidth() or 0
        if maxWidth and shorter and width + 12 > maxWidth then
            self.label:SetText(shorter)
            width = self.label:GetStringWidth() or 0
        end
        if maxWidth and width + 12 > maxWidth then
            width = math.max(0, maxWidth - 12)
            if self.label.SetWordWrap then self.label:SetWordWrap(false) end
            if self.label.SetWidth then self.label:SetWidth(width) end
        end
        self.label:SetTextColor(Theme.Color(role))
        local r, g, b = Theme.Color(role)
        self.background:SetColorTexture(r, g, b, .16)
        self:SetWidth(math.ceil(width + 12))
    end
    chip:Hide()
    return chip
end

-- "12" for seconds, "3m" from one minute on; nil when ready.
function Kit.FormatCooldown(remaining)
    if type(remaining) ~= "number" or remaining <= 0 then return nil end
    if remaining >= 60 then return math.ceil(remaining / 60) .. "m" end
    return tostring(math.ceil(remaining))
end

-- Cooldown swipe over an item icon plus the remaining time as a number. Parent it to a
-- plain (not secure) frame so it keeps updating in combat. The global cooldown after
-- using an item only gets the swipe, no number.
function Kit.CooldownOverlay(parent, icon, textAnchor)
    local overlay = {}
    if CreateFrame then
        local ok, cooldown = pcall(CreateFrame, "Cooldown", nil, parent, "CooldownFrameTemplate")
        if ok and cooldown then
            overlay.cooldown = cooldown
            cooldown:SetAllPoints(icon)
            if cooldown.SetHideCountdownNumbers then cooldown:SetHideCountdownNumbers(true) end
        end
    end
    overlay.text = addon.UI.CreateLabel(parent, "GameFontHighlightSmall")
    if textAnchor then textAnchor(overlay.text) else overlay.text:SetPoint("CENTER", icon, "CENTER", 0, 0) end
    overlay.text:Hide()
    function overlay:Set(start, duration, remaining)
        if self.cooldown and self.cooldown.SetCooldown then
            if (duration or 0) > 0 then self.cooldown:SetCooldown(start, duration) else self.cooldown:SetCooldown(0, 0) end
        end
        local text = (duration or 0) > 2 and Kit.FormatCooldown(remaining) or nil
        self.text:SetText(text or "")
        self.text:SetShown(text ~= nil)
        self.remaining = text and remaining or nil
    end
    return overlay
end

-- Clickable chip (counts that open something, e.g. "13 ready to turn in").
function Kit.ChipButton(parent)
    local button = CreateFrame("Button", nil, parent)
    button:SetHeight(18)
    button.background = button:CreateTexture(nil, "BACKGROUND")
    button.background:SetAllPoints()
    button.label = addon.UI.CreateLabel(button, "GameFontHighlightSmall")
    button.label:SetPoint("CENTER", 0, 0) button.label:SetMaxLines(1)
    button.textLabel = button.label
    if button.SetFontString then button:SetFontString(button.label) end
    addon.UI.AddRowHighlight(button)
    function button:SetChip(text, role)
        role = role or "muted"
        self.label:SetText(text or "")
        local r, g, b = Theme.Color(role)
        self.label:SetTextColor(r, g, b)
        self.background:SetColorTexture(r, g, b, .16)
        self:SetWidth(math.ceil((self.label:GetStringWidth() or 0) + 14))
    end
    function button:SetText(text) self:SetChip(text, self.role) end
    return button
end

-- Difficulty colour of a quest level for the dot ("green", "yellow", ...); gray when unknown.
local function DotColor(difficulty) return Theme.Color("difficulty_" .. (difficulty or "gray")) end

function Kit.Row(parent)
    local row = CreateFrame("Button", nil, parent)
    row:SetHeight(Kit.ROW_HEIGHT)
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row.selected = Paint(row:CreateTexture(nil, "BACKGROUND"), "surface", 1)
    row.selected:SetAllPoints() row.selected:Hide()
    row.bar = Paint(row:CreateTexture(nil, "ARTWORK"), "accent", 1)
    row.bar:SetPoint("TOPLEFT") row.bar:SetPoint("BOTTOMLEFT") row.bar:SetWidth(2) row.bar:Hide()
    addon.UI.AddRowHighlight(row)
    row.dot = row:CreateTexture(nil, "ARTWORK")
    row.dot:SetSize(7, 7) row.dot:SetPoint("LEFT", 8, 0)
    row.level = addon.UI.CreateLabel(row, "GameFontDisableSmall")
    row.level:SetPoint("LEFT", 20, 0) row.level:SetWidth(22) row.level:SetJustifyH("LEFT")
    -- Small quest-state symbol ("!" to accept, "?" to turn in) in front of the title.
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(12, 12) row.icon:SetPoint("LEFT", 44, 0) row.icon:Hide()
    row.chip = Kit.Chip(row)
    row.chip:SetPoint("RIGHT", -4, 0)
    row.label = addon.UI.CreateLabel(row, "GameFontHighlightSmall")
    row.label:SetPoint("LEFT", 44, 0) row.label:SetPoint("RIGHT", row.chip, "LEFT", -6, 0)
    row.label:SetJustifyH("LEFT") row.label:SetMaxLines(1)
    -- Hairline progress under the row: a faint track and the done part in the accent colour.
    row.track = Paint(row:CreateTexture(nil, "BORDER"), "separator", .35)
    row.track:SetPoint("BOTTOMLEFT", 44, 1) row.track:SetPoint("BOTTOMRIGHT", -4, 1) row.track:SetHeight(1) row.track:Hide()
    row.progress = Paint(row:CreateTexture(nil, "ARTWORK"), "accent", .8)
    row.progress:SetPoint("BOTTOMLEFT", 44, 1) row.progress:SetHeight(1) row.progress:Hide()
    -- data: {level, difficulty, title, chip, chipRole, selected, icon (texture path), fraction (0..1)}
    function row:Set(data)
        self.data = data
        self:SetShown(data ~= nil)
        if not data then return end
        local r, g, b = DotColor(data.difficulty)
        self.dot:SetColorTexture(r, g, b, 1)
        self.level:SetText(data.level and tostring(data.level) or "")
        self.icon:SetShown(data.icon ~= nil)
        if data.icon then self.icon:SetTexture(data.icon) end
        self.label:SetPoint("LEFT", data.icon and 60 or 44, 0)
        self.label:SetText(data.title or "")
        self.chip:Set(data.chip, data.chipRole)
        if not self.chip:IsShown() then self.label:SetPoint("RIGHT", -4, 0)
        else self.label:SetPoint("RIGHT", self.chip, "LEFT", -6, 0) end
        self.selected:SetShown(data.selected == true) self.bar:SetShown(data.selected == true)
        local fraction = type(data.fraction) == "number" and math.max(0, math.min(1, data.fraction)) or nil
        self.track:SetShown(fraction ~= nil) self.progress:SetShown(fraction ~= nil and fraction > 0)
        if fraction and fraction > 0 then
            local width = (self.GetWidth and self:GetWidth() or 0) - 48
            self.progress:SetWidth(math.max(1, width * fraction))
        end
    end
    row:Hide()
    return row
end

-- Shows a region and fades it out over `seconds` (e.g. a finished objective flashing green).
function Kit.Flash(region, seconds)
    if not region then return end
    seconds = seconds or 1
    region:Show() if region.SetAlpha then region:SetAlpha(1) end
    local parent = region.GetParent and region:GetParent() or UIParent
    region.flashDriver = region.flashDriver or CreateFrame("Frame", nil, parent)
    local age = 0
    region.flashDriver:SetScript("OnUpdate", function(self, elapsed)
        age = age + (elapsed or seconds)
        local alpha = math.max(0, 1 - age / seconds)
        if region.SetAlpha then region:SetAlpha(alpha) end
        if alpha <= 0 then region:Hide() self:SetScript("OnUpdate", nil) end
    end)
end

-- Fades a frame in over `seconds` (page switches, notices). Without OnUpdate it just shows.
function Kit.FadeIn(frame, seconds)
    if not (frame.SetAlpha and frame.SetScript) then return end
    seconds = seconds or .15
    local elapsedTotal = 0
    frame:SetAlpha(0)
    frame.fadeDriver = frame.fadeDriver or CreateFrame("Frame", nil, frame)
    frame.fadeDriver:SetScript("OnUpdate", function(self, elapsed)
        elapsedTotal = elapsedTotal + (elapsed or seconds)
        local alpha = math.min(1, elapsedTotal / seconds)
        frame:SetAlpha(alpha)
        if alpha >= 1 then self:SetScript("OnUpdate", nil) end
    end)
end

function Kit.Tile(parent)
    local tile = CreateFrame("Frame", nil, parent)
    tile:SetHeight(38)
    tile.background = Paint(tile:CreateTexture(nil, "BACKGROUND"), "surface", 1)
    tile.background:SetAllPoints()
    tile.caption = addon.UI.CreateLabel(tile, "GameFontDisableSmall")
    tile.caption:SetPoint("TOPLEFT", 7, -5) tile.caption:SetPoint("TOPRIGHT", -7, -5)
    tile.caption:SetJustifyH("LEFT") tile.caption:SetMaxLines(1)
    tile.value = addon.UI.CreateLabel(tile, "GameFontHighlight")
    tile.value:SetPoint("BOTTOMLEFT", 7, 5) tile.value:SetPoint("BOTTOMRIGHT", -7, 5)
    tile.value:SetJustifyH("LEFT") tile.value:SetMaxLines(1)
    function tile:Set(caption, value)
        self.caption:SetText(caption or "")
        self.value:SetText(value or "—")
    end
    return tile
end

-- A one-pixel frame in the accent colour around a region (primary buttons, the current step).
function Kit.Outline(frame, role)
    frame.outline = frame.outline or {}
    for index, points in ipairs({{"TOPLEFT", "TOPRIGHT"}, {"BOTTOMLEFT", "BOTTOMRIGHT"}, {"TOPLEFT", "BOTTOMLEFT"}, {"TOPRIGHT", "BOTTOMRIGHT"}}) do
        local edge = frame.outline[index] or frame:CreateTexture(nil, "BORDER")
        frame.outline[index] = edge
        edge:ClearAllPoints() edge:SetPoint(points[1]) edge:SetPoint(points[2])
        if index <= 2 then edge:SetHeight(1) else edge:SetWidth(1) end
        Paint(edge, role or "accent", 1)
    end
    return frame
end

function Kit.Button(parent, text, width, action, kind)
    local button = addon.UI.CreateWindowButton(parent, text, width, action)
    if kind == "primary" then
        Kit.Outline(button, "accent")
        Theme.Bind(button.textLabel, "accent", nil, "text")
        button.primary = true
    end
    return button
end

-- Sidebar entry: icon, flat text, accent bar and a raised surface when selected.
function Kit.NavItem(button, icon)
    if button.background then button.background:Hide() end
    -- Flat entries: no frame around each one.
    for _, edge in ipairs(button.outline or {}) do edge:SetAlpha(0) end
    button.raised = button.raised or Paint(button:CreateTexture(nil, "BACKGROUND"), "surface", 1)
    button.raised:SetAllPoints() button.raised:Hide()
    if icon then
        button.icon = button.icon or button:CreateTexture(nil, "ARTWORK")
        button.icon:SetSize(14, 14) button.icon:SetPoint("LEFT", 10, 0) button.icon:SetTexture(icon)
        if button.icon.SetTexCoord then button.icon:SetTexCoord(.08, .92, .08, .92) end
    end
    if button.textLabel then
        button.textLabel:ClearAllPoints() button.textLabel:SetPoint("LEFT", icon and 31 or 12, 0)
        button.textLabel:SetJustifyH("LEFT")
    end
    function button:SetSelected(selected)
        self.raised:SetShown(selected)
        if self.selection then self.selection:SetShown(selected) end
        if self.icon and self.icon.SetDesaturated then self.icon:SetDesaturated(not selected) end
        if self.textLabel then self.textLabel:SetTextColor(Theme.Color(selected and "heading" or "muted")) end
    end
    return button
end

-- Level and experience as a thin bar with "Level 31 · 62 %" (hidden at the level cap).
function Kit.LevelBar(parent, width)
    local bar = CreateFrame("Frame", nil, parent)
    bar:SetSize(width, 22)
    bar.label = addon.UI.CreateLabel(bar, "GameFontDisableSmall")
    bar.label:SetPoint("TOPLEFT", 0, 0) bar.label:SetJustifyH("LEFT")
    bar.track = Paint(bar:CreateTexture(nil, "BORDER"), "separator", .6)
    bar.track:SetPoint("BOTTOMLEFT", 0, 2) bar.track:SetSize(width, 3)
    bar.fill = Paint(bar:CreateTexture(nil, "ARTWORK"), "accent", 1)
    bar.fill:SetPoint("BOTTOMLEFT", 0, 2) bar.fill:SetHeight(3)
    function bar:Update()
        local level = addon.Client.Level()
        local xp, maximum = addon.Client.XP(), addon.Client.XPMax()
        local known = type(level) == "number" and type(xp) == "number" and type(maximum) == "number" and maximum > 0
        self:SetShown(known == true)
        if not known then return end
        local fraction = math.max(0, math.min(1, xp / maximum))
        self.label:SetText(addon.L.LevelProgress:format(level, math.floor(fraction * 100)))
        self.fill:SetWidth(math.max(1, width * fraction))
    end
    return bar
end

-- Small zone map: the zone's map art scaled to the panel width, a pin for the target,
-- a dot for the player and a line between them. Hidden when the client has no map art.
function Kit.MiniMap(parent, width)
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
function Kit.Icon(parent, size)
    local icon = CreateFrame("Button", nil, parent)
    icon:SetSize(size, size)
    icon.texture = icon:CreateTexture(nil, "ARTWORK")
    icon.texture:SetAllPoints()
    Kit.Outline(icon, "separator")
    icon:SetScript("OnEnter", function(self)
        if not (self.info and GameTooltip) then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if self.info.itemID and GameTooltip.SetItemByID then GameTooltip:SetItemByID(self.info.itemID)
        else GameTooltip:SetText(self.info.name or addon.L.RewardItemPending) end
        GameTooltip:Show()
    end)
    icon:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    icon:Hide()
    return icon
end
