local _, addon = ...
local L = addon.L
-- One-time hints after an update: small bubbles next to the new places in the main window
-- ("New: quest chains here"). "Got it" closes a bubble; when all are closed they do not
-- come back for this version (settings.coachVersion).
local Coach = {bubbles = {}}
addon.CoachMarks = Coach
Coach.VERSION = "0.4"

local function Bubble(index)
    local bubble = Coach.bubbles[index]
    if bubble then return bubble end
    bubble = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
    bubble:SetSize(220, 60) bubble:SetFrameStrata("FULLSCREEN_DIALOG")
    bubble:SetBackdrop({ bgFile = "Interface/Buttons/WHITE8X8", edgeFile = "Interface/Buttons/WHITE8X8", edgeSize = 1 })
    addon.UI.Theme.WatchFrame(bubble, function() return .96 end)
    addon.UI.Kit.Outline(bubble, "accent")
    bubble.text = addon.UI.CreateLabel(bubble, "GameFontHighlightSmall")
    bubble.text:SetPoint("TOPLEFT", 10, -8) bubble.text:SetPoint("TOPRIGHT", -10, -8)
    bubble.text:SetJustifyH("LEFT") bubble.text:SetMaxLines(4)
    bubble.ok = addon.UI.CreateWindowButton(bubble, L.CoachGotIt, 80, function() Coach.Close(bubble) end)
    bubble.ok:SetHeight(18) bubble.ok:SetPoint("BOTTOMRIGHT", -8, 6)
    bubble:Hide()
    Coach.bubbles[index] = bubble
    return bubble
end

-- marks: {{anchor = region, text = "..."}}; done() runs when the last bubble is closed.
function Coach.Show(marks, done)
    Coach.done, Coach.open = done, 0
    for index, mark in ipairs(marks) do
        if mark.anchor then
            local bubble = Bubble(index)
            bubble.text:SetText(mark.text)
            bubble:SetHeight(math.max(56, (bubble.text:GetStringHeight() or 12) + 36))
            bubble:ClearAllPoints()
            bubble:SetPoint("LEFT", mark.anchor, "RIGHT", 12, 0)
            bubble:Show()
            Coach.open = Coach.open + 1
        end
    end
    for index = #marks + 1, #Coach.bubbles do Coach.bubbles[index]:Hide() end
    return Coach.open
end

function Coach.Close(bubble)
    if not bubble:IsShown() then return end
    bubble:Hide()
    Coach.open = math.max(0, (Coach.open or 1) - 1)
    if Coach.open == 0 and Coach.done then local done = Coach.done Coach.done = nil done() end
end

function Coach.HideAll()
    for _, bubble in ipairs(Coach.bubbles) do bubble:Hide() end
end
