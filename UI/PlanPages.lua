local _, addon = ...
local L = addon.L
-- Pages of the main window for the plan: the timeline of the next half hour (drag a stop to
-- change the order), your own cockpit of tiles, the heatmap of the session and the what-if
-- comparison of zones.
local Kit = addon.UI.Kit
local Theme = addon.UI.Theme
local WIDTH, TOP = 600, 44

local function Page(key, title, height)
    local frame = addon.UI.CreateWindow(WIDTH, height or 560, title)
    frame.hubPage = key
    frame.help = addon.UI.CreateLabel(frame, "GameFontDisableSmall")
    frame.help:SetPoint("TOPLEFT", 18, -TOP) frame.help:SetPoint("TOPRIGHT", -18, -TOP)
    frame.help:SetJustifyH("LEFT") frame.help:SetMaxLines(3)
    frame.body = addon.UI.CreateLabel(frame, "GameFontHighlightSmall")
    frame.body:SetJustifyH("LEFT")
    return frame
end

-- Accent frame around a region, created once and only shown or hidden afterwards.
local function Highlight(region, on)
    if not region.highlightFrame then
        region.highlightFrame = CreateFrame("Frame", nil, region)
        region.highlightFrame:SetAllPoints()
        Kit.Outline(region.highlightFrame, "accent")
    end
    region.highlightFrame:SetShown(on == true)
end

-- Cursor x in the frame's coordinates, or nil when the client cannot tell.
local function CursorX(frame)
    if not (GetCursorPosition and frame.GetLeft and frame.GetEffectiveScale) then return nil end
    local x = GetCursorPosition()
    local left = frame:GetLeft()
    if not (x and left) then return nil end
    return x / frame:GetEffectiveScale() - left
end
local function CursorPoint(frame)
    if not (GetCursorPosition and frame.GetLeft and frame.GetTop and frame.GetEffectiveScale) then return nil end
    local x, y = GetCursorPosition()
    local left, top, scale = frame:GetLeft(), frame:GetTop(), frame:GetEffectiveScale()
    if not (x and y and left and top) then return nil end
    return x / scale - left, top - y / scale
end

-- Timeline ------------------------------------------------------------------------------------
local TILE_W, TILE_H, GAP = 92, 74, 6
local timeline
local function CreateTimeline()
    local frame = Page("timeline", L.TimelineTitle, 360)
    frame.help:SetText(L.TimelineHelp)
    frame.lane = CreateFrame("Frame", nil, frame)
    frame.lane:SetPoint("TOPLEFT", 16, -(TOP + 44)) frame.lane:SetSize(WIDTH - 32, TILE_H + 30)
    frame.rail = frame.lane:CreateTexture(nil, "BACKGROUND")
    frame.rail:SetPoint("LEFT", 0, -8) frame.rail:SetPoint("RIGHT", 0, -8) frame.rail:SetHeight(2)
    Theme.Bind(frame.rail, "separator", 1)
    frame.tiles = {}
    for index = 1, addon.Timeline.MAX do
        local tile = CreateFrame("Button", nil, frame.lane)
        tile:SetSize(TILE_W - GAP, TILE_H)
        tile:SetPoint("TOPLEFT", (index - 1) * TILE_W, 0)
        tile.background = tile:CreateTexture(nil, "BACKGROUND") tile.background:SetAllPoints()
        Theme.Bind(tile.background, "surface", 1)
        Kit.Outline(tile, "separator")
        tile.clock = addon.UI.CreateLabel(tile, "GameFontNormalLarge")
        tile.clock:SetPoint("TOPLEFT", 6, -6)
        Theme.Bind(tile.clock, "accent", nil, "text")
        tile.title = addon.UI.CreateLabel(tile, "GameFontHighlightSmall")
        tile.title:SetPoint("TOPLEFT", 6, -28) tile.title:SetPoint("BOTTOMRIGHT", -6, 4)
        tile.title:SetJustifyH("LEFT") tile.title:SetMaxLines(3)
        tile.index = index
        tile:RegisterForDrag("LeftButton")
        tile:SetScript("OnDragStart", function(self) self.dragging = true if self.SetAlpha then self:SetAlpha(.5) end end)
        tile:SetScript("OnDragStop", function(self)
            self.dragging = nil if self.SetAlpha then self:SetAlpha(1) end
            local x = CursorX(frame.lane)
            local to = addon.Timeline.DropIndex(x, 0, TILE_W * frame.count, frame.count)
            if to and to ~= self.index and frame.actions then frame.actions.move(self.index, to) frame:Refresh() end
        end)
        tile:SetScript("OnClick", function(self, button)
            if not (frame.actions and self.stop) then return end
            if button == "RightButton" then frame.actions.move(self.index, self.index + 1)
            elseif IsShiftKeyDown and IsShiftKeyDown() then frame.actions.move(self.index, self.index - 1)
            else frame.actions.guide(self.stop.id) end
            frame:Refresh()
        end)
        if tile.RegisterForClicks then tile:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
        addon.UI.BindTooltip(tile, function() return tile.stop and tile.stop.title or "", L.TimelineTileHint end)
        frame.tiles[index] = tile
    end
    frame.body:SetPoint("TOPLEFT", frame.lane, "BOTTOMLEFT", 2, -4) frame.body:SetPoint("RIGHT", -18, 0)
    frame.reset = Kit.Button(frame, L.TimelineReset, 180, function()
        if frame.actions then frame.actions.reset() frame:Refresh() end
    end)
    frame.reset:SetPoint("BOTTOMLEFT", 16, 14)
    function frame:Refresh()
        local data = self.source and self.source() or {stops = {}}
        self.count = math.max(1, #data.stops)
        for index, tile in ipairs(self.tiles) do
            local stop = data.stops[index]
            tile.stop = stop
            tile:SetShown(stop ~= nil)
            if stop then
                tile.clock:SetText(stop.clock or "")
                tile.title:SetText(stop.title or "")
                Highlight(tile, index == 1)
            end
        end
        self.body:SetText(#data.stops == 0 and L.TimelineEmpty or (data.custom and L.TimelineCustom or L.TimelineAuto))
        self.reset:SetShown(data.custom == true)
    end
    addon.UI.RefreshWhileShown(frame, 5)
    return frame
end
function addon.ShowTimelinePage(source, actions)
    timeline = timeline or CreateTimeline()
    timeline.source, timeline.actions = source, actions
    addon.UI.TimelinePage = timeline
    timeline:Refresh()
    addon.UI.ToolHub.Show(timeline, "timeline")
    return timeline
end

-- Cockpit -------------------------------------------------------------------------------------
local COLUMNS, CELL_W, CELL_H = 3, 186, 64
local cockpit
local function CreateCockpit()
    local frame = Page("cockpit", L.CockpitTitle, 560)
    frame.help:SetText(L.CockpitHelp)
    frame.grid = CreateFrame("Frame", nil, frame)
    frame.grid:SetPoint("TOPLEFT", 16, -(TOP + 40)) frame.grid:SetSize(COLUMNS * (CELL_W + 8), 3 * (CELL_H + 8))
    frame.cells = {}
    for index = 1, #addon.Cockpit.TILES do
        local cell = CreateFrame("Button", nil, frame.grid)
        cell:SetSize(CELL_W, CELL_H)
        cell:SetPoint("TOPLEFT", ((index - 1) % COLUMNS) * (CELL_W + 8), -math.floor((index - 1) / COLUMNS) * (CELL_H + 8))
        cell.background = cell:CreateTexture(nil, "BACKGROUND") cell.background:SetAllPoints()
        Theme.Bind(cell.background, "surface", 1)
        Kit.Outline(cell, "separator")
        cell.caption = addon.UI.CreateLabel(cell, "GameFontDisableSmall")
        cell.caption:SetPoint("TOPLEFT", 8, -7) cell.caption:SetPoint("TOPRIGHT", -8, -7) cell.caption:SetJustifyH("LEFT")
        cell.value = addon.UI.CreateLabel(cell, "GameFontNormalLarge")
        cell.value:SetPoint("TOPLEFT", 8, -22) cell.value:SetPoint("TOPRIGHT", -8, -22) cell.value:SetJustifyH("LEFT")
        cell.value:SetMaxLines(1)
        Theme.Bind(cell.value, "accent", nil, "text")
        cell.detail = addon.UI.CreateLabel(cell, "GameFontHighlightSmall")
        cell.detail:SetPoint("BOTTOMLEFT", 8, 6) cell.detail:SetPoint("BOTTOMRIGHT", -8, 6) cell.detail:SetJustifyH("LEFT")
        cell.detail:SetMaxLines(1)
        cell.index = index
        cell:RegisterForDrag("LeftButton")
        cell:SetScript("OnDragStart", function(self) if self.SetAlpha then self:SetAlpha(.5) end end)
        cell:SetScript("OnDragStop", function(self)
            if self.SetAlpha then self:SetAlpha(1) end
            local x, y = CursorPoint(frame.grid)
            if not (x and y and frame.actions) then return end
            local column = math.max(0, math.min(COLUMNS - 1, math.floor(x / (CELL_W + 8))))
            local to = math.floor(math.max(0, y) / (CELL_H + 8)) * COLUMNS + column + 1
            frame.actions.move(self.index, math.min(to, frame.count)) frame:Refresh()
        end)
        cell:SetScript("OnClick", function(self, button)
            if button == "RightButton" and frame.actions and self.key then frame.actions.toggle(self.key) frame:Refresh() end
        end)
        if cell.RegisterForClicks then cell:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
        addon.UI.BindTooltip(cell, function() return cell.captionText or "", L.CockpitTileHint end)
        frame.cells[index] = cell
    end
    frame.chooser = addon.UI.CreateLabel(frame, "GameFontNormalSmall")
    frame.chooser:SetPoint("TOPLEFT", frame.grid, "BOTTOMLEFT", 0, -8)
    frame.chooser:SetText(L.CockpitChoose)
    frame.toggles = {}
    for index, key in ipairs(addon.Cockpit.TILES) do
        local toggle = Kit.Button(frame, L["Cockpit_" .. key], 108, function()
            if frame.actions then frame.actions.toggle(key) frame:Refresh() end
        end)
        toggle:SetPoint("TOPLEFT", frame.chooser, "BOTTOMLEFT", ((index - 1) % 5) * 114, -6 - math.floor((index - 1) / 5) * 30)
        toggle.key = key
        frame.toggles[index] = toggle
    end
    function frame:Refresh()
        local data = self.source and self.source() or {tiles = {}, enabled = {}}
        self.count = math.max(1, #data.tiles)
        for index, cell in ipairs(self.cells) do
            local tile = data.tiles[index]
            cell.key, cell.captionText = tile and tile.key, tile and tile.caption
            cell:SetShown(tile ~= nil)
            if tile then
                cell.caption:SetText(tile.caption or "") cell.value:SetText(tile.value or "—") cell.detail:SetText(tile.detail or "")
            end
        end
        local on = {}
        for _, key in ipairs(data.enabled) do on[key] = true end
        for _, toggle in ipairs(self.toggles) do
            Highlight(toggle, on[toggle.key])
            if toggle.textLabel then toggle.textLabel:SetAlpha(on[toggle.key] and 1 or .55) end
        end
    end
    addon.UI.RefreshWhileShown(frame, 2)
    return frame
end
function addon.ShowCockpitPage(source, actions)
    cockpit = cockpit or CreateCockpit()
    cockpit.source, cockpit.actions = source, actions
    addon.UI.CockpitPage = cockpit
    cockpit:Refresh()
    addon.UI.ToolHub.Show(cockpit, "cockpit")
    return cockpit
end

-- Heatmap ------------------------------------------------------------------------------------
local MAP_W = 420
local heat
local function CreateHeat()
    local frame = Page("heat", L.HeatTitle, 600)
    frame.help:SetText(L.HeatHelp)
    frame.map = Kit.MiniMap(frame, MAP_W)
    frame.map:SetPoint("TOPLEFT", 16, -(TOP + 40))
    frame.squares = {}
    frame.body:SetPoint("TOPLEFT", 16 + MAP_W + 12, -(TOP + 40)) frame.body:SetPoint("RIGHT", -16, 0)
    frame.body:SetMaxLines(24)
    function frame:Refresh()
        local data = self.source and self.source() or {}
        local height = data.mapID and self.map:Draw(data.mapID, nil, data.player)
        for _, square in ipairs(self.squares) do square:Hide() end
        if height then
            local size = MAP_W / addon.Heat.CELLS
            for index, entry in ipairs(data.squares or {}) do
                if index > 60 then break end
                local square = self.squares[index] or self.map:CreateTexture(nil, "OVERLAY", nil, 1)
                self.squares[index] = square
                square:SetSize(size, size * height / MAP_W)
                square:ClearAllPoints()
                square:SetPoint("CENTER", self.map, "TOPLEFT", entry.x * MAP_W, -entry.y * height)
                if entry.worst >= addon.Heat.STALL then square:SetColorTexture(1, .2, .15, .55)
                else square:SetColorTexture(1, .75, .2, .15 + .45 * entry.share) end
                square:Show()
            end
        end
        self.body:SetText(data.text or L.HeatEmpty)
    end
    return frame
end
function addon.ShowHeatPage(source)
    heat = heat or CreateHeat()
    heat.source = source
    addon.UI.HeatPage = heat
    heat:Refresh()
    addon.UI.ToolHub.Show(heat, "heat")
    return heat
end

-- What-if -------------------------------------------------------------------------------------
local whatIf
local function CreateWhatIf()
    local frame = Page("whatif", L.WhatIfTitle, 420)
    frame.help:SetText(L.WhatIfHelp)
    frame.rows = {}
    for index = 1, addon.WhatIf.MAX do
        local row = CreateFrame("Frame", nil, frame)
        row:SetSize(WIDTH - 32, 58)
        row:SetPoint("TOPLEFT", 16, -(TOP + 40 + (index - 1) * 64))
        row.background = row:CreateTexture(nil, "BACKGROUND") row.background:SetAllPoints()
        Theme.Bind(row.background, "surface", 1)
        row.name = addon.UI.CreateLabel(row, "GameFontNormal")
        row.name:SetPoint("TOPLEFT", 10, -8) row.name:SetWidth(200) row.name:SetJustifyH("LEFT")
        row.tiles = {}
        for column = 1, 3 do
            local tile = Kit.Tile(row)
            tile:SetPoint("TOPLEFT", 200 + (column - 1) * 124, -10) tile:SetWidth(118)
            row.tiles[column] = tile
        end
        frame.rows[index] = row
    end
    frame.body:SetPoint("BOTTOMLEFT", 18, 16) frame.body:SetPoint("RIGHT", -18, 0)
    function frame:Refresh()
        local data = self.source and self.source() or {rows = {}}
        for index, row in ipairs(self.rows) do
            local entry = data.rows[index]
            row:SetShown(entry ~= nil)
            if entry then
                row.name:SetText(entry.here and L.WhatIfStay:format(entry.name) or L.WhatIfGo:format(entry.name))
                Highlight(row, entry.best)
                row.tiles[1]:Set(L.WhatIfRate, entry.perHour > 0 and L.WhatIfPerHour:format(entry.perHour) or "—")
                row.tiles[2]:Set(L.WhatIfTravel, entry.here and "—" or L.WhatIfMinutes:format(entry.travel))
                row.tiles[3]:Set(L.WhatIfLevel, entry.minutes and L.WhatIfMinutes:format(entry.minutes) or "—")
            end
        end
        self.body:SetText(data.verdict or (#data.rows == 0 and L.WhatIfEmpty or ""))
    end
    return frame
end
function addon.ShowWhatIfPage(source)
    whatIf = whatIf or CreateWhatIf()
    whatIf.source = source
    addon.UI.WhatIfPage = whatIf
    whatIf:Refresh()
    addon.UI.ToolHub.Show(whatIf, "whatif")
    return whatIf
end
