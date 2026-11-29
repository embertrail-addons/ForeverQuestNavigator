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
    function chip:Set(text, role)
        self:SetShown(text ~= nil and text ~= "")
        if not text or text == "" then return end
        role = role or "muted"
        self.label:SetText(text)
        self.label:SetTextColor(Theme.Color(role))
        local r, g, b = Theme.Color(role)
        self.background:SetColorTexture(r, g, b, .16)
        self:SetWidth(math.ceil((self.label:GetStringWidth() or 0) + 12))
    end
    chip:Hide()
    return chip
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
    row.chip = Kit.Chip(row)
    row.chip:SetPoint("RIGHT", -4, 0)
    row.label = addon.UI.CreateLabel(row, "GameFontHighlightSmall")
    row.label:SetPoint("LEFT", 44, 0) row.label:SetPoint("RIGHT", row.chip, "LEFT", -6, 0)
    row.label:SetJustifyH("LEFT") row.label:SetMaxLines(1)
    -- data: {level, difficulty, title, chip, chipRole, selected}
    function row:Set(data)
        self.data = data
        self:SetShown(data ~= nil)
        if not data then return end
        local r, g, b = DotColor(data.difficulty)
        self.dot:SetColorTexture(r, g, b, 1)
        self.level:SetText(data.level and tostring(data.level) or "")
        self.label:SetText(data.title or "")
        self.chip:Set(data.chip, data.chipRole)
        if not self.chip:IsShown() then self.label:SetPoint("RIGHT", -4, 0)
        else self.label:SetPoint("RIGHT", self.chip, "LEFT", -6, 0) end
        self.selected:SetShown(data.selected == true) self.bar:SetShown(data.selected == true)
    end
    row:Hide()
    return row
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

-- Sidebar entry: flat text, accent bar and a raised surface when selected.
function Kit.NavItem(button)
    if button.background then button.background:Hide() end
    button.raised = button.raised or Paint(button:CreateTexture(nil, "BACKGROUND"), "surface", 1)
    button.raised:SetAllPoints() button.raised:Hide()
    if button.textLabel then
        button.textLabel:ClearAllPoints() button.textLabel:SetPoint("LEFT", 12, 0)
        button.textLabel:SetJustifyH("LEFT")
    end
    function button:SetSelected(selected)
        self.raised:SetShown(selected)
        if self.selection then self.selection:SetShown(selected) end
        if self.textLabel then self.textLabel:SetTextColor(Theme.Color(selected and "heading" or "muted")) end
    end
    return button
end
