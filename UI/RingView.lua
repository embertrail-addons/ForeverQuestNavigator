local _, addon = ...
-- Ring around the screen centre: a small arrow per open objective of the shown quest on a
-- circle around your character, the current objective larger and in the accent colour.
-- Never takes the mouse; hidden on flights and when the setting is off.
local Ring = {RADIUS = 130, arrows = {}}
addon.RingView = Ring

local function Frame()
    if Ring.frame or not (CreateFrame and UIParent) then return Ring.frame end
    local frame = CreateFrame("Frame", "ForeverQuestNavigatorRing", UIParent)
    frame:SetSize(Ring.RADIUS * 2 + 40, Ring.RADIUS * 2 + 40)
    frame:SetPoint("CENTER", UIParent, "CENTER", 0, -20)
    if frame.EnableMouse then frame:EnableMouse(false) end
    if frame.SetFrameStrata then frame:SetFrameStrata("LOW") end
    frame:Hide()
    Ring.frame = frame
    return frame
end

local function Arrow(index)
    local arrow = Ring.arrows[index]
    if arrow then return arrow end
    arrow = Ring.frame:CreateTexture(nil, "OVERLAY")
    arrow:SetTexture("Interface\\Minimap\\MiniMap-QuestArrow")
    Ring.arrows[index] = arrow
    return arrow
end

-- Angle on the ring (clockwise from the top) for a direction relative to your facing.
function Ring.Place(right, forward)
    if type(right) ~= "number" or type(forward) ~= "number" or (right == 0 and forward == 0) then return nil end
    local angle = math.atan2(right, forward)
    return angle, math.sin(angle) * Ring.RADIUS, math.cos(angle) * Ring.RADIUS
end

-- entries: {{right, forward, current}} or nil to hide.
function Ring.Update(entries)
    local frame = entries and #entries > 0 and Frame()
    Ring.shown = 0
    if frame then
        local r, g, b = addon.UI.Theme.Color("accent")
        for _, entry in ipairs(entries) do
            local angle, x, y = Ring.Place(entry.right, entry.forward)
            if angle then
                Ring.shown = Ring.shown + 1
                local arrow = Arrow(Ring.shown)
                local size = entry.current and 30 or 20
                arrow:SetSize(size, size)
                arrow:ClearAllPoints()
                arrow:SetPoint("CENTER", frame, "CENTER", x, y)
                if arrow.SetRotation then arrow:SetRotation(-angle) end
                if arrow.SetVertexColor then
                    if entry.current then arrow:SetVertexColor(r, g, b, .95) else arrow:SetVertexColor(1, 1, 1, .55) end
                end
                arrow:Show()
            end
        end
        frame:SetShown(Ring.shown > 0)
    elseif Ring.frame then
        Ring.frame:Hide()
    end
    for index = Ring.shown + 1, #Ring.arrows do Ring.arrows[index]:Hide() end
end
