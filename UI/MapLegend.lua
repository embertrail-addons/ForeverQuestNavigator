local _, addon = ...
-- Compact FQN controls on the world map: a round button with the FQN compass (menu: legend, route line,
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
        -- Straight into the main window: progress and goals (attunements lead to their givers).
        local hub = addon.UI.ToolHub
        if hub and hub.Open then
            menu:CreateButton(L.HubPace, function() hub.Open("pace") end)
            menu:CreateButton(L.HubAttune, function() hub.Open("attune") end)
        end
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

-- Round like the minimap button and the other map buttons: the FQN compass in a gold ring.
local function MenuButton(parent)
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(28, 28) -- same geometry as the minimap button (UI/QuestTracker.lua)
    if button.RegisterForClicks then button:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
    local background = button:CreateTexture(nil, "BACKGROUND")
    background:SetSize(24, 24) background:SetPoint("CENTER")
    background:SetTexture(136467) -- Minimap button background
    local icon = button:CreateTexture(nil, "ARTWORK")
    icon:SetSize(20, 20) icon:SetPoint("CENTER")
    icon:SetTexture("Interface\\AddOns\\ForeverQuestNavigator\\Media\\icon")
    if icon.SetMask then icon:SetMask("Interface\\CharacterFrame\\TempPortraitAlphaMask")
    else icon:SetTexCoord(.08, .92, .08, .92) end
    button.icon = icon
    local border = button:CreateTexture(nil, "OVERLAY")
    border:SetSize(53, 53) border:SetPoint("CENTER", 10, -10)
    border:SetTexture(136430) -- Minimap tracking border
    if button.SetHighlightTexture then button:SetHighlightTexture(136477, "ADD") end -- Minimap button highlight
    button:SetScript("OnClick", function(self) OpenMenu(self) end)
    return button
end

function addon.UpdateMapLegend(map, target)
    if not map or not map.HookScript or not map.GetWidth then return end
    local legend = map.FQNLegend
    if not legend then
        local L = addon.L
        legend = CreateFrame("Frame", nil, map)
        map.FQNLegend = legend legend:SetSize(80, 36)
        if map.GetFrameLevel then legend:SetFrameLevel(map:GetFrameLevel() + 30) end
        legend:SetPoint("BOTTOMLEFT", 14, 32)
        legend.menu = MenuButton(legend)
        legend.menu:SetPoint("LEFT")
        legend.clear = addon.UI.CreateUtilityButton(legend, "x", 24, ClearMarkers)
        legend.clear:SetPoint("LEFT", legend.menu, "RIGHT", 4, 0)
        addon.UI.BindTooltip(legend.menu, function() return addon.L.MapLegend, addon.L.MapLegendHelp end)
        addon.UI.BindTooltip(legend.clear, function() return L.ClearFQNMarkers, L.ClearFQNMarkers end)
    end
    legend.target = target
    legend:Show()
    legend.clear:SetShown(target ~= nil)
end
