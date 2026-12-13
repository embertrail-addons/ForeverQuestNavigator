local _, addon = ...
local L = addon.L
-- Report pages of the main window: what used to be a plain text window (/fqn pace,
-- /fqn attune, splits, characters, ...) as a real page with tiles, sections, rows with a
-- progress bar and a click action, buttons and a scroll bar. "Copy as text" still gives the
-- plain text for chat or a bug report.
--
-- spec = {blocks = {...}, actions = {{label, run, primary}}, live = true}
-- blocks:
--   {kind = "tiles", tiles = {{caption, value}, ...}}      up to four tiles in a row
--   {kind = "section", text, count}                        caption with a hairline
--   {kind = "text", text, muted}                           wrapped paragraph
--   {kind = "row", title, detail, chip, chipRole, fraction, icon, run, tooltip, muted}
--   {kind = "buttons", buttons = {{label, run, primary}}}
local Report = {PAGES = {}}
addon.Report = Report
local Kit, Theme = addon.UI.Kit, addon.UI.Theme
local WIDTH, HEIGHT, TOP, BOTTOM = 600, 560, 44, 50
local INNER = WIDTH - 56
local pages = {}

-- Old text windows that read better as a page (no import field, nothing to copy into chat).
Report.TEXT_PAGES = {journal = true, city = true, altRoute = true, levelChanges = true, decision = true,
    sessionHistory = true, mapLegend = true, timeBudget = true, comparison = true, planningDetail = true,
    adventureHelp = true, adventureDetail = true}

-- Plain text of a spec (copy button, tests).
function Report.Text(spec)
    local lines = {}
    for _, block in ipairs(spec and spec.blocks or {}) do
        if block.kind == "tiles" then
            local parts = {}
            for _, tile in ipairs(block.tiles or {}) do parts[#parts + 1] = (tile[1] or "") .. ": " .. (tile[2] or "–") end
            lines[#lines + 1] = table.concat(parts, " · ")
        elseif block.kind == "section" then
            if #lines > 0 then lines[#lines + 1] = "" end
            lines[#lines + 1] = block.count and (block.text .. " · " .. block.count) or block.text
        elseif block.kind == "text" then lines[#lines + 1] = block.text
        elseif block.kind == "row" then
            local line = block.title or ""
            if block.detail and block.detail ~= "" then line = line .. " – " .. block.detail end
            if block.chip and block.chip ~= "" then line = line .. " [" .. block.chip .. "]" end
            lines[#lines + 1] = line
        end
    end
    return table.concat(lines, "\n")
end

-- An old plain text as blocks: paragraphs at blank lines; a paragraph whose first line ends
-- with ":" gets that line as its section caption.
function Report.FromText(text, hint)
    local blocks = {}
    if type(hint) == "string" and hint ~= "" then blocks[#blocks + 1] = {kind = "text", text = hint, muted = true} end
    text = (type(text) == "string" and text or ""):gsub("\r\n", "\n")
    for paragraph in (text .. "\n\n"):gmatch("(.-)\n%s*\n") do
        paragraph = paragraph:gsub("^%s+", ""):gsub("%s+$", "")
        if paragraph ~= "" then
            local first, rest = paragraph:match("^([^\n]-:)\n(.+)$")
            if first and #first <= 60 then
                blocks[#blocks + 1] = {kind = "section", text = first:gsub(":$", "")}
                blocks[#blocks + 1] = {kind = "text", text = rest}
            else blocks[#blocks + 1] = {kind = "text", text = paragraph} end
        end
    end
    return {blocks = blocks}
end

---------------------------------------------------------------------------------------------
-- Widgets, pooled per kind.
local function CreateRow(parent)
    local row = CreateFrame("Button", nil, parent)
    row:SetSize(INNER, 26)
    if row.RegisterForClicks then row:RegisterForClicks("LeftButtonUp") end
    addon.UI.AddRowHighlight(row)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(16, 16) row.icon:SetPoint("LEFT", 4, 0)
    row.chip = Kit.Chip(row)
    row.chip:SetPoint("RIGHT", -4, 0)
    row.detail = addon.UI.CreateLabel(row, "GameFontDisableSmall")
    row.detail:SetWidth(230) row.detail:SetJustifyH("RIGHT") row.detail:SetMaxLines(1)
    row.label = addon.UI.CreateLabel(row, "GameFontHighlightSmall")
    row.label:SetJustifyH("LEFT") row.label:SetMaxLines(1)
    row.track = row:CreateTexture(nil, "BORDER")
    row.track:SetPoint("BOTTOMLEFT", 24, 1) row.track:SetPoint("BOTTOMRIGHT", -4, 1) row.track:SetHeight(3)
    Theme.Bind(row.track, "separator", .45)
    row.fill = row:CreateTexture(nil, "ARTWORK")
    row.fill:SetPoint("BOTTOMLEFT", 24, 1) row.fill:SetHeight(3)
    Theme.Bind(row.fill, "accent", 1)
    row:SetScript("OnClick", function(self) if self.entry and self.entry.run then self.entry.run() end end)
    addon.UI.BindTooltip(row, function(self)
        local entry = self.entry
        if not entry or not (entry.tooltip or entry.run) then return nil end
        return entry.title, entry.tooltip
    end)
    function row:Set(entry)
        self.entry = entry
        local left = entry.icon and 24 or 6
        self.icon:SetShown(entry.icon ~= nil)
        if entry.icon then self.icon:SetTexture(entry.icon) end
        self.chip:Set(entry.chip, entry.chipRole)
        local chipShown = entry.chip ~= nil and entry.chip ~= ""
        self.detail:ClearAllPoints()
        if chipShown then self.detail:SetPoint("RIGHT", self.chip, "LEFT", -8, 0) else self.detail:SetPoint("RIGHT", -6, 0) end
        self.detail:SetText(entry.detail or "")
        local hasDetail = entry.detail ~= nil and entry.detail ~= ""
        self.label:ClearAllPoints() self.label:SetPoint("LEFT", left, 0)
        if hasDetail then self.label:SetPoint("RIGHT", self.detail, "LEFT", -8, 0)
        elseif chipShown then self.label:SetPoint("RIGHT", self.chip, "LEFT", -8, 0)
        else self.label:SetPoint("RIGHT", -6, 0) end
        self.label:SetText(entry.title or "")
        self.label:SetTextColor(Theme.Color(entry.muted and "muted" or (entry.run and "heading" or "text")))
        local fraction = type(entry.fraction) == "number" and math.max(0, math.min(1, entry.fraction)) or nil
        self.track:SetShown(fraction ~= nil) self.fill:SetShown(fraction ~= nil and fraction > 0)
        if fraction and fraction > 0 then self.fill:SetWidth(math.max(1, (INNER - 28) * fraction)) end
        self:SetHeight(fraction and 30 or 24)
    end
    return row
end

local function CreateText(parent)
    local label = addon.UI.CreateLabel(parent, "GameFontHighlightSmall")
    label:SetWidth(INNER - 8) label:SetJustifyH("LEFT")
    return label
end

local function CreateTiles(parent)
    local holder = CreateFrame("Frame", nil, parent)
    holder:SetSize(INNER, 40)
    holder.tiles = {}
    local width = (INNER - 3 * 8) / 4
    for index = 1, 4 do
        local tile = Kit.Tile(holder)
        tile:SetWidth(width) tile:SetPoint("TOPLEFT", (index - 1) * (width + 8), 0)
        holder.tiles[index] = tile
    end
    return holder
end

local function CreateButtons(parent)
    local holder = CreateFrame("Frame", nil, parent)
    holder:SetSize(INNER, 26)
    holder.buttons = {}
    return holder
end

local CREATE = {row = CreateRow, text = CreateText, tiles = CreateTiles, buttons = CreateButtons,
    section = function(parent) local section = Kit.Section(parent) section:SetWidth(INNER) return section end}

local function Acquire(page, kind)
    local pool = page.pools[kind]
    pool.used = pool.used + 1
    local widget = pool[pool.used]
    if not widget then widget = CREATE[kind](page.content) pool[pool.used] = widget end
    widget:Show()
    return widget
end

local function ButtonRow(holder, buttons, page)
    for _, button in ipairs(holder.buttons) do button:Hide() end
    local x = 0
    for index, entry in ipairs(buttons or {}) do
        local width = math.max(90, math.min(200, #(entry.label or "") * 7 + 24))
        local button = holder.buttons[index]
        if not button then
            button = Kit.Button(holder, "", width, function(self) if self.entry and self.entry.run then self.entry.run() end end,
                entry.primary and "primary" or nil)
            holder.buttons[index] = button
        end
        button.entry = entry
        button:SetWidth(width) button:SetText(entry.label or "")
        button:ClearAllPoints() button:SetPoint("LEFT", holder, "LEFT", x, 0)
        button:Show()
        x = x + width + 8
    end
    return page
end

local function Render(page, spec)
    for _, pool in pairs(page.pools) do
        for index = 1, pool.used do pool[index]:Hide() end
        pool.used = 0
    end
    local y = 0
    for _, block in ipairs(spec.blocks or {}) do
        local kind = block.kind
        if CREATE[kind] then
            local widget = Acquire(page, kind)
            widget:ClearAllPoints() widget:SetPoint("TOPLEFT", page.content, "TOPLEFT", kind == "text" and 4 or 0, -y)
            local height
            if kind == "section" then
                if y > 0 then y = y + 6 widget:ClearAllPoints() widget:SetPoint("TOPLEFT", page.content, "TOPLEFT", 0, -y) end
                widget:Set(block.text or "", block.count) height = Kit.SECTION_HEIGHT + 4
            elseif kind == "text" then
                widget:SetText(block.text or "")
                widget:SetTextColor(Theme.Color(block.muted and "muted" or "text"))
                height = (widget:GetStringHeight() or 12) + 8
            elseif kind == "row" then
                widget:Set(block) height = widget:GetHeight() + 2
            elseif kind == "tiles" then
                for index, tile in ipairs(widget.tiles) do
                    local entry = block.tiles and block.tiles[index]
                    tile:SetShown(entry ~= nil)
                    if entry then tile:Set(entry[1], entry[2]) end
                end
                height = 48
            elseif kind == "buttons" then
                ButtonRow(widget, block.buttons, page) height = 32
            end
            y = y + height
        end
    end
    page.content:SetHeight(math.max(1, y))
    page.empty:SetShown(y == 0)
    -- Buttons at the bottom of the page.
    ButtonRow(page.actionBar, spec.actions, page)
end

local function CreatePage(key, title)
    local page = addon.UI.CreateWindow(WIDTH, HEIGHT, title)
    page.hubPage = key
    page.pools = {}
    for kind in pairs(CREATE) do page.pools[kind] = {used = 0} end
    page.scroll = CreateFrame("ScrollFrame", nil, page, "UIPanelScrollFrameTemplate")
    page.scroll:SetPoint("TOPLEFT", 18, -TOP) page.scroll:SetPoint("BOTTOMRIGHT", -34, BOTTOM)
    page.content = CreateFrame("Frame", nil, page.scroll)
    page.content:SetSize(INNER, 1)
    page.scroll:SetScrollChild(page.content)
    page.empty = addon.UI.CreateLabel(page, "GameFontDisableSmall")
    page.empty:SetPoint("TOPLEFT", 20, -TOP) page.empty:SetText(L.ReportEmpty)
    page.actionBar = CreateButtons(page)
    page.actionBar:SetPoint("BOTTOMLEFT", 18, 14)
    page.copy = addon.UI.CreateUtilityButton(page, L.ReportCopy, 110, function()
        addon.ShowTextWindow("reportCopy", Report.Text(page.spec), page.title or "", L.ReportCopyHint)
    end)
    page.copy:SetPoint("BOTTOMRIGHT", -18, 14)
    function page:Refresh()
        local ok, spec = pcall(self.build)
        if not ok then
            if addon.ErrorLog and addon.ErrorLog.Record then pcall(addon.ErrorLog.Record, "report " .. key, spec) end
            spec = {blocks = {{kind = "text", text = L.ReportError}}}
        end
        self.spec = type(spec) == "table" and spec or {blocks = {}}
        Render(self, self.spec)
    end
    -- Live pages refresh every five seconds while shown (pace, tonight).
    page:SetScript("OnUpdate", function(self, elapsed)
        if not (self.spec and self.spec.live) then return end
        self.elapsed = (self.elapsed or 0) + (elapsed or 0)
        if self.elapsed >= 5 then self.elapsed = 0 self:Refresh() end
    end)
    return page
end

-- Shows (or refreshes) the report page `key`; build() returns the spec and is called again
-- on every refresh.
function addon.ShowReport(key, title, build)
    Report.PAGES[key] = true
    local page = pages[key]
    if not page then page = CreatePage(key, title) pages[key] = page end
    page.title, page.build = title, build
    if page.heading then page.heading:SetText(title) end
    local hub = addon.UI.ToolHub
    if hub and hub.pages and hub.pages[key] then hub.pages[key].title = title end
    page:Refresh()
    if hub and hub.Show then hub.Show(page, key) else page:Show() end
    return page
end
function Report.Page(key) return pages[key] end
