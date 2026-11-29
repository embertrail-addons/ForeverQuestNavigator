local _, addon = ...
-- Compact FQN controls on the world map: a small "FQN" button (menu: legend, route line,
-- zone badge filter, clear markers) and, while an FQN target is shown, an "x" that clears
-- FQN's markers.
local function ClearMarkers()
    if addon.ClearFQNMapMarkers then addon.ClearFQNMapMarkers() else addon.ShowQuestMapMarker() end
end

local function ShowLegend()
    addon.ShowTextWindow("mapLegend", addon.L.MapLegendHelp, addon.L.MapLegend, addon.L.MapLegendHelp)
end

local function OpenMenu(owner)
    local L = addon.L
    if not (MenuUtil and MenuUtil.CreateContextMenu) then return ShowLegend() end
    MenuUtil.CreateContextMenu(owner, function(_, menu)
        menu:CreateTitle("Forever Quest Navigator")
        menu:CreateButton(L.MapLegend, ShowLegend)
        menu:CreateButton(L.RouteLineShort, function() if addon.ToggleRouteLine then addon.ToggleRouteLine() end end)
        menu:CreateButton(L.ClearFQNMarkers, ClearMarkers)
        local layer = addon.AtlasMapLayer
        if layer then
            menu:CreateTitle(L.MapBadges)
            for _, value in ipairs(layer.FILTERS) do
                local label = L["MapBadges_" .. value]
                if menu.CreateRadio then
                    menu:CreateRadio(label, function() return layer.Filter(layer.settings) == value end, function() layer.SetFilter(value) end)
                else
                    menu:CreateButton(label, function() layer.SetFilter(value) end)
                end
            end
        end
    end)
end

function addon.UpdateMapLegend(map, target)
    if not map or not map.HookScript or not map.GetWidth then return end
    local legend = map.FQNLegend
    if not legend then
        local L = addon.L
        legend = CreateFrame("Frame", nil, map)
        map.FQNLegend = legend legend:SetSize(80, 22)
        if map.GetFrameLevel then legend:SetFrameLevel(map:GetFrameLevel() + 30) end
        legend:SetPoint("BOTTOMLEFT", 18, 38)
        legend.menu = addon.UI.CreateUtilityButton(legend, "FQN", 52, function(self) OpenMenu(self) end)
        legend.menu:SetPoint("LEFT")
        if addon.UI.Kit and addon.UI.Kit.Outline then addon.UI.Kit.Outline(legend.menu, "accent") end
        legend.clear = addon.UI.CreateUtilityButton(legend, "x", 24, ClearMarkers)
        legend.clear:SetPoint("LEFT", legend.menu, "RIGHT", 4, 0)
        addon.UI.BindTooltip(legend.menu, function() return addon.L.MapLegend, addon.L.MapLegendHelp end)
        addon.UI.BindTooltip(legend.clear, function() return L.ClearFQNMarkers, L.ClearFQNMarkers end)
    end
    legend.target = target
    legend:Show()
    legend.clear:SetShown(target ~= nil)
end
