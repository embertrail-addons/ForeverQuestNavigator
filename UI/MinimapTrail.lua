local _, addon = ...
-- Trail on the minimap: a few small dots along the way ahead (your own way where FQN
-- learned one, else straight to the target). Positions come from addon.Trail.
local Trail = {dots = {}}
addon.MinimapTrail = Trail

local function Dot(index)
    local dot = Trail.dots[index]
    if dot or not (Minimap and CreateFrame) then return dot end
    dot = CreateFrame("Frame", nil, Minimap)
    dot:SetSize(7, 7)
    if dot.SetFrameStrata then dot:SetFrameStrata("HIGH") end
    if dot.SetFrameLevel and Minimap.GetFrameLevel then dot:SetFrameLevel(Minimap:GetFrameLevel() + 40) end
    dot.texture = dot:CreateTexture(nil, "OVERLAY")
    dot.texture:SetAllPoints()
    if dot.texture.SetColorTexture then dot.texture:SetColorTexture(1, .82, .25, .9) end
    dot:Hide()
    Trail.dots[index] = dot
    return dot
end

-- dots: {{east, north}} in yards from you, or nil to hide.
function Trail.Update(dots)
    Trail.shown = 0
    if dots and Minimap then
        local zoom = Minimap.GetZoom and Minimap:GetZoom() or 0
        local indoor = IsIndoors and IsIndoors() == true
        local width = Minimap.GetWidth and Minimap:GetWidth() or 140
        local rotating = GetCVar and GetCVar("rotateMinimap") == "1"
        local facing = rotating and addon.Client.Facing() or nil
        for index, entry in ipairs(dots) do
            local x, y = addon.Trail.Pixel(entry, zoom, indoor, width, facing, rotating)
            local dot = x and Dot(index)
            if dot then
                dot:ClearAllPoints()
                dot:SetPoint("CENTER", Minimap, "CENTER", x, y)
                dot:SetAlpha(1 - (index - 1) * .14)
                dot:Show()
                Trail.shown = Trail.shown + 1
            end
        end
    end
    for index = Trail.shown + 1, #Trail.dots do Trail.dots[index]:Hide() end
end
