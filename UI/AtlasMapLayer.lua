local _, addon = ...
local L = addon.L
-- Zone atlas on the world map: on a continent map every zone with quests that fit your
-- level gets a small green badge with the number of such quests. Hover: zone and counts;
-- click: the zone in FQN's Zones page. Badges are own canvas children (no Blizzard pins).
local Layer = {badges = {}}
addon.AtlasMapLayer = Layer

local function Continent(mapID)
    local info = mapID and C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(mapID)
    local types = Enum and Enum.UIMapType
    return info and types and info.mapType == types.Continent
end

-- Centre of a zone on a continent map (0..1), or nil.
function Layer.Center(zoneMapID, continentMapID)
    if not (C_Map and C_Map.GetMapRectOnMap and zoneMapID and continentMapID) then return end
    local ok, left, right, top, bottom = pcall(C_Map.GetMapRectOnMap, zoneMapID, continentMapID)
    if not (ok and type(left) == "number" and type(right) == "number" and type(top) == "number" and type(bottom) == "number") then return end
    if right <= left or bottom <= top then return end
    return (left + right) / 2, (top + bottom) / 2
end

local function Badge(canvas, index)
    local badge = Layer.badges[index]
    if badge then return badge end
    badge = CreateFrame("Button", nil, canvas)
    badge:SetSize(26, 18)
    badge.background = badge:CreateTexture(nil, "BACKGROUND")
    badge.background:SetAllPoints()
    addon.UI.Theme.Bind(badge.background, "success", .85)
    badge.text = badge:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    badge.text:SetPoint("CENTER") badge.text:SetTextColor(0, 0, 0, 1)
    if badge.SetIgnoreParentScale then badge:SetIgnoreParentScale(false) end
    badge:SetScript("OnEnter", function(self)
        if not (GameTooltip and self.zone) then return end
        local zone = self.zone
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(zone.name)
        GameTooltip:AddLine(L.AtlasMapTooltip:format(zone.fitting, #zone.available, zone.completed, zone.total), 1, 1, 1, true)
        GameTooltip:AddLine(L.AtlasMapClick, .7, .7, .7, true)
        GameTooltip:Show()
    end)
    badge:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    badge:SetScript("OnClick", function(self) if self.zone and Layer.open then Layer.open(self.zone) end end)
    Layer.badges[index] = badge
    return badge
end

function Layer.Refresh()
    local map = WorldMapFrame
    local shown = map and map.IsShown and map:IsShown()
    local mapID = shown and map.GetMapID and map:GetMapID()
    local zones = Layer.zones and Layer.zones()
    local count = 0
    if shown and Continent(mapID) and zones then
        local canvas = map.GetCanvas and map:GetCanvas()
        local width, height = canvas and canvas:GetWidth(), canvas and canvas:GetHeight()
        if canvas and width and height and width > 0 then
            for _, zone in ipairs(zones) do
                if zone.fitting > 0 and not zone.dungeon and zone.mapID then
                    local x, y = Layer.Center(zone.mapID, mapID)
                    if x then
                        count = count + 1
                        local badge = Badge(canvas, count)
                        badge.zone = zone
                        badge.text:SetText(tostring(zone.fitting))
                        local scale = 1 / ((canvas.GetScale and canvas:GetScale()) or 1)
                        badge:SetScale(math.max(.5, math.min(4, scale)))
                        badge:ClearAllPoints()
                        badge:SetPoint("CENTER", canvas, "TOPLEFT", x * width / badge:GetScale(), -y * height / badge:GetScale())
                        badge:Show()
                    end
                end
            end
        end
    end
    for index = count + 1, #Layer.badges do Layer.badges[index]:Hide() end
    Layer.wanted = shown and Continent(mapID) or false
    return count
end

-- zones() -> atlas zones or nil; open(zone) shows the zone in FQN. Polls only while the map is open.
function Layer.Start(zones, open)
    if Layer.driver or not CreateFrame or not WorldMapFrame then return end
    Layer.zones, Layer.open = zones, open
    Layer.driver = CreateFrame("Frame", nil, WorldMapFrame)
    Layer.driver:SetScript("OnUpdate", function(self, elapsed)
        self.elapsed = (self.elapsed or 0) + (elapsed or 0)
        if self.elapsed < .5 then return end
        self.elapsed = 0
        Layer.Refresh()
    end)
end
