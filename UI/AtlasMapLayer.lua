local _, addon = ...
local L = addon.L
-- Zone atlas on the world map. On a continent map every zone with quests for you gets a
-- small badge: number of quests, frame colour = difficulty for your level, an arrow when
-- your current route leads there. Filter (settings.mapBadges): "fit" (fitting quests),
-- "log" (quests in your log) or "off". On a zone map one summary card shows the zone's
-- numbers and the nearest quest giver. Hover: details. Badge left-click: opens the zone on
-- the map (like clicking the zone); right-click: the zone in FQN's Zones page.
-- Badges are own canvas children (no Blizzard pins).
local Layer = {badges = {}}
addon.AtlasMapLayer = Layer
Layer.FILTERS = {"fit", "log", "off"}

local function MapType(mapID)
    local info = mapID and C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(mapID)
    return info and info.mapType
end
local function Continent(mapID)
    local types = Enum and Enum.UIMapType
    return types ~= nil and MapType(mapID) == types.Continent
end
local function ZoneMap(mapID)
    local types = Enum and Enum.UIMapType
    return types ~= nil and MapType(mapID) == types.Zone
end

-- Centre of a zone on a continent map (0..1), or nil.
function Layer.Center(zoneMapID, continentMapID)
    if not (C_Map and C_Map.GetMapRectOnMap and zoneMapID and continentMapID) then return end
    local ok, left, right, top, bottom = pcall(C_Map.GetMapRectOnMap, zoneMapID, continentMapID)
    if not (ok and type(left) == "number" and type(right) == "number" and type(top) == "number" and type(bottom) == "number") then return end
    if right <= left or bottom <= top then return end
    return (left + right) / 2, (top + bottom) / 2
end

function Layer.Filter(settings)
    local value = settings and settings.mapBadges
    return (value == "log" or value == "off") and value or "fit"
end

-- Badges to draw: {{zone, count, role, route}}. route: {[mapID] = true} of the current route.
function Layer.Pick(zones, filter, level, route)
    local picked = {}
    if filter == "off" then return picked end
    for _, zone in ipairs(zones or {}) do
        local count = filter == "log" and zone.inLog or zone.fitting
        if count and count > 0 and not zone.dungeon and zone.mapID then
            picked[#picked + 1] = {zone = zone, count = count,
                role = "difficulty_" .. addon.ZoneAtlas.Difficulty(zone, level),
                route = route ~= nil and route[zone.mapID] == true}
        end
    end
    return picked
end

-- Zones the current FQN route visits, from the stops' map IDs.
function Layer.RouteMaps()
    local maps
    for _, stop in ipairs(Layer.route or {}) do
        local mapID = stop.target and stop.target.mapID
        if mapID then maps = maps or {} maps[mapID] = true end
    end
    return maps
end

local function Edges(frame)
    frame.edges = {}
    for index, points in ipairs({{"TOPLEFT", "TOPRIGHT"}, {"BOTTOMLEFT", "BOTTOMRIGHT"}, {"TOPLEFT", "BOTTOMLEFT"}, {"TOPRIGHT", "BOTTOMRIGHT"}}) do
        local edge = frame:CreateTexture(nil, "BORDER")
        edge:SetPoint(points[1]) edge:SetPoint(points[2])
        if index <= 2 then edge:SetHeight(1) else edge:SetWidth(1) end
        frame.edges[index] = edge
    end
end
local function PaintEdges(frame, role)
    local r, g, b = addon.UI.Theme.Color(role)
    for _, edge in ipairs(frame.edges) do edge:SetColorTexture(r, g, b, 1) end
end

local function ShowZoneTooltip(self)
    if not (GameTooltip and self.zone) then return end
    local zone = self.zone
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(zone.name)
    GameTooltip:AddLine(L.AtlasMapTooltip:format(zone.fitting, #zone.available, zone.completed, zone.total), 1, 1, 1, true)
    if zone.inLog > 0 then GameTooltip:AddLine(L.AtlasMapInLog:format(zone.inLog), 1, 1, 1, true) end
    -- The first fitting quests by name.
    local shown = 0
    for _, quest in ipairs(zone.available or {}) do
        if not quest.fits or shown >= 5 then break end
        shown = shown + 1
        GameTooltip:AddLine(("[%s] %s"):format(tostring(quest.level or "?"), quest.title or "?"), .85, .85, .85)
    end
    if shown < zone.fitting then GameTooltip:AddLine(L.AtlasMapMore:format(zone.fitting - shown), .6, .6, .6) end
    if self.route then GameTooltip:AddLine(L.AtlasMapOnRoute, 1, .82, .34, true) end
    if self.giver then GameTooltip:AddLine(L.AtlasNearestGiver:format(self.giver), .4, .8, 1, true) end
    GameTooltip:AddLine(self.isBadge and L.AtlasBadgeClick or L.AtlasMapClick, .7, .7, .7, true)
    GameTooltip:Show()
end

local function Plate(parent)
    local plate = CreateFrame("Button", nil, parent)
    -- Above Questie's and Blizzard's pins (they sit a few hundred levels over the canvas).
    if plate.SetFrameLevel and parent.GetFrameLevel then plate:SetFrameLevel(math.min(9000, parent:GetFrameLevel() + 4000)) end
    -- Dark plate, coloured frame, white number: readable on every map texture.
    plate.background = plate:CreateTexture(nil, "BACKGROUND")
    plate.background:SetAllPoints()
    plate.background:SetColorTexture(.05, .06, .07, .92)
    Edges(plate)
    plate.text = plate:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    plate.text:SetPoint("CENTER", 0, 0) plate.text:SetTextColor(1, 1, 1, 1)
    plate:SetScript("OnEnter", ShowZoneTooltip)
    plate:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    if plate.RegisterForClicks then plate:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
    plate:SetScript("OnClick", function(self, button) Layer.Click(self, button) end)
    return plate
end

local function Badge(canvas, index)
    local badge = Layer.badges[index]
    if badge then return badge end
    badge = Plate(canvas)
    badge.isBadge = true
    badge:SetSize(22, 16)
    badge.text:SetFontObject(GameFontHighlightSmall or badge.text:GetFontObject())
    if badge.SetIgnoreParentScale then badge:SetIgnoreParentScale(false) end
    -- Route arrow at the left edge.
    badge.routeMark = badge:CreateTexture(nil, "OVERLAY")
    badge.routeMark:SetSize(12, 12)
    badge.routeMark:SetPoint("RIGHT", badge, "LEFT", 1, 0)
    badge.routeMark:SetTexture("Interface\\Minimap\\MiniMap-QuestArrow")
    badge.routeMark:Hide()
    Layer.badges[index] = badge
    return badge
end

-- Summary card on a zone map: "FQN · 5 fitting · 3 in log".
local function Summary(map)
    if Layer.summary then return Layer.summary end
    local card = Plate(map)
    card:SetSize(180, 22)
    local anchor = map.ScrollContainer or map
    card:SetPoint("TOP", anchor, "TOP", 0, -8)
    card.text:SetFontObject(GameFontHighlightSmall or card.text:GetFontObject())
    Layer.summary = card
    return card
end

local function NearestGiver(zone, mapID)
    if not Layer.givers then return end
    local position = addon.Client.MapPosition(mapID)
    local best, bestDistance
    for _, giver in ipairs(Layer.givers(zone) or {}) do
        local distance = position and ((giver.x - position.x) ^ 2 + (giver.y - position.y) ^ 2) or 0
        if not bestDistance or distance < bestDistance then best, bestDistance = giver, distance end
    end
    return best and best.title
end

function Layer.Refresh()
    local map = WorldMapFrame
    local shown = map and map.IsShown and map:IsShown()
    local mapID = shown and map.GetMapID and map:GetMapID()
    local zones = Layer.zones and Layer.zones()
    local filter = Layer.Filter(Layer.settings)
    local level = addon.Client.Level()
    -- Nothing changed since the last pass (same map, zoom, data, filter, route): keep the badges.
    local canvas = shown and map.GetCanvas and map:GetCanvas()
    local advice = Layer.advice and Layer.advice()
    local adviceKey = advice and advice.switch and advice.here and advice.best and (advice.here.id .. ">" .. advice.best.zone.id) or "-"
    local signature = adviceKey .. ":" .. tostring(mapID) .. ":" .. tostring(zones) .. ":" .. filter .. ":" .. tostring(level) .. ":"
        .. tostring(Layer.route) .. ":" .. tostring(canvas and canvas.GetScale and canvas:GetScale()) .. ":"
        .. tostring(canvas and canvas:GetWidth())
    if shown and signature == Layer.signature then return Layer.count or 0 end
    Layer.signature = shown and signature or nil
    local started = addon.Performance:Begin()
    local count = 0
    if shown and Continent(mapID) and zones then
        local width, height = canvas and canvas:GetWidth(), canvas and canvas:GetHeight()
        if canvas and width and height and width > 0 then
            for _, entry in ipairs(Layer.Pick(zones, filter, level, Layer.RouteMaps())) do
                local x, y = Layer.Center(entry.zone.mapID, mapID)
                if x then
                    count = count + 1
                    local badge = Badge(canvas, count)
                    badge.zone, badge.route, badge.giver = entry.zone, entry.route, nil
                    badge.text:SetText(tostring(entry.count))
                    badge:SetWidth(math.max(22, (badge.text:GetStringWidth() or 0) + 10))
                    PaintEdges(badge, entry.role)
                    badge.routeMark:SetShown(entry.route)
                    local scale = 1 / ((canvas.GetScale and canvas:GetScale()) or 1)
                    badge:SetScale(math.max(.5, math.min(4, scale)))
                    badge:ClearAllPoints()
                    badge:SetPoint("CENTER", canvas, "TOPLEFT", x * width / badge:GetScale(), -y * height / badge:GetScale())
                    badge:Show()
                end
            end
        end
    end
    for index = count + 1, #Layer.badges do Layer.badges[index]:Hide() end
    -- Where next: a line from this zone to the recommended one when both are on this continent.
    local drawn = false
    if adviceKey ~= "-" and shown and Continent(mapID) and canvas and canvas.CreateLine then
        local fromX, fromY = Layer.Center(advice.here.mapID, mapID)
        local toX, toY = Layer.Center(advice.best.zone.mapID, mapID)
        local width, height = canvas:GetWidth(), canvas:GetHeight()
        if fromX and toX and width and width > 0 then
            Layer.adviceLine = Layer.adviceLine or canvas:CreateLine(nil, "OVERLAY", nil, 6)
            local line = Layer.adviceLine
            local scale = 1 / ((canvas.GetScale and canvas:GetScale()) or 1)
            if line.SetThickness then line:SetThickness(5 * math.max(.5, math.min(4, scale))) end
            if line.SetColorTexture then local r, g, b = addon.UI.Theme.Color("accent") line:SetColorTexture(r, g, b, .8) end
            line:SetStartPoint("TOPLEFT", canvas, fromX * width, -fromY * height)
            line:SetEndPoint("TOPLEFT", canvas, toX * width, -toY * height)
            line:Show()
            drawn = true
        end
    end
    if Layer.adviceLine and not drawn then Layer.adviceLine:Hide() end
    -- Zone map: one summary card.
    local zone
    if shown and filter ~= "off" and ZoneMap(mapID) then
        for _, candidate in ipairs(zones or {}) do
            if candidate.mapID == mapID and not candidate.dungeon then zone = candidate break end
        end
    end
    if zone and (zone.fitting > 0 or zone.inLog > 0) then
        local card = Summary(map)
        card.zone, card.route = zone, (Layer.RouteMaps() or {})[mapID] == true
        if card.zoneID ~= zone.id then card.zoneID, card.giver = zone.id, NearestGiver(zone, mapID) end
        card.text:SetText(L.AtlasZoneSummary:format(zone.fitting, zone.inLog))
        card:SetWidth(math.max(120, (card.text:GetStringWidth() or 0) + 20))
        PaintEdges(card, "difficulty_" .. addon.ZoneAtlas.Difficulty(zone, level))
        card:Show()
    elseif Layer.summary then
        Layer.summary:Hide() Layer.summary.zoneID = nil
    end
    Layer.wanted = shown and (Continent(mapID) or ZoneMap(mapID)) or false
    Layer.count = count
    addon.Performance:Finish("atlas:map", started)
    return count
end

-- zones() -> atlas zones or nil; open(zone) shows the zone in FQN; givers(zone) -> quest
-- givers with map positions. Polls only while the map is open.
function Layer.Start(zones, open, settings, givers)
    Layer.settings, Layer.givers = settings or Layer.settings, givers or Layer.givers
    if Layer.driver or not WorldMapFrame then return end
    Layer.zones, Layer.open = zones, open
    -- Polls only while the world map is open (one more check after closing hides the badges).
    Layer.driver = addon.Scheduler.Every("atlas:map", .5, Layer.Refresh, {when = function()
        local shown = WorldMapFrame:IsShown()
        local run = shown or Layer.wasShown
        Layer.wasShown = shown
        return run
    end})
    if addon.UpdateMapLegend then addon.UpdateMapLegend(WorldMapFrame, WorldMapFrame.FQNLegend and WorldMapFrame.FQNLegend.target) end
end

-- Badge: left-click zooms the world map into the zone, right-click shows it in FQN.
-- The zone card on a zone map always opens FQN.
function Layer.Click(plate, button)
    local zone = plate and plate.zone
    if not zone then return end
    local map = WorldMapFrame
    local mapID = plate.isBadge and button ~= "RightButton" and addon.Client.ShowableMap(zone.mapID)
    if mapID and map and map.SetMapID then
        map:SetMapID(mapID)
    elseif Layer.open then
        Layer.open(zone)
    end
end

-- Sets the badge filter ("fit", "log" or "off"; FQN menu on the map).
function Layer.SetFilter(value)
    if Layer.settings then Layer.settings.mapBadges = value end
    Layer.signature = nil
    Layer.Refresh()
end
