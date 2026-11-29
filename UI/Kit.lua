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
        local level = UnitLevel and UnitLevel("player")
        local xp, maximum = UnitXP and UnitXP("player"), UnitXPMax and UnitXPMax("player")
        local known = type(level) == "number" and type(xp) == "number" and type(maximum) == "number" and maximum > 0
        self:SetShown(known == true)
        if not known then return end
        local fraction = math.max(0, math.min(1, xp / maximum))
        self.label:SetText(addon.L.LevelProgress:format(level, math.floor(fraction * 100)))
        self.fill:SetWidth(math.max(1, width * fraction))
    end
    return bar
end
