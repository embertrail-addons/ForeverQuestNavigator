local _, addon = ...
-- Stage of the navigator: a card right above it that changes with what you do. Travelling it
-- shows the arrival time large, working the objectives, at a turn-in the person and the best
-- reward, in a city the errands, during a timed quest the countdown. Also the small feedback:
-- a glow when an objective moves and a check mark when it is done.
local Banner = {}
addon.StageBanner = Banner
local Theme = addon.UI.Theme
local ICONS = {travel = "Interface\\Icons\\Ability_Rogue_Sprint", work = "Interface\\Icons\\Ability_DualWield",
    turnIn = "Interface\\GossipFrame\\ActiveQuestIcon", city = "Interface\\Icons\\INV_Misc_Bag_10",
    flight = "Interface\\Icons\\Ability_Mount_Wyvern_01", timer = "Interface\\Icons\\INV_Misc_PocketWatch_01"}

local function Build(tracker)
    local frame = CreateFrame("Frame", nil, tracker)
    frame:SetSize(260, 30)
    frame:SetPoint("BOTTOMLEFT", tracker, "TOPLEFT", 0, 4)
    frame:SetPoint("BOTTOMRIGHT", tracker, "TOPRIGHT", 0, 4)
    frame.background = frame:CreateTexture(nil, "BACKGROUND")
    frame.background:SetAllPoints()
    Theme.Bind(frame.background, "surface", .92)
    addon.UI.Kit.Outline(frame, "accent")
    frame.icon = frame:CreateTexture(nil, "ARTWORK")
    -- Compact: caption and the main line share the first row, details (at most two lines) below.
    frame.icon:SetSize(20, 20) frame.icon:SetPoint("TOPLEFT", 6, -5)
    frame.caption = addon.UI.CreateLabel(frame, "GameFontDisableSmall")
    frame.caption:SetPoint("TOPLEFT", 32, -9)
    frame.caption:SetJustifyH("LEFT") frame.caption:SetMaxLines(1)
    frame.big = addon.UI.CreateLabel(frame, "GameFontNormal")
    frame.big:SetPoint("LEFT", frame.caption, "RIGHT", 6, 0) frame.big:SetPoint("RIGHT", frame, "RIGHT", -30, 0)
    frame.big:SetJustifyH("LEFT") frame.big:SetMaxLines(1)
    frame.sub = addon.UI.CreateLabel(frame, "GameFontHighlightSmall")
    frame.sub:SetPoint("TOPLEFT", 32, -26) frame.sub:SetPoint("RIGHT", -8, 0)
    frame.sub:SetJustifyH("LEFT") frame.sub:SetMaxLines(2)
    frame.glow = frame:CreateTexture(nil, "OVERLAY")
    frame.glow:SetAllPoints() Theme.Bind(frame.glow, "accent", .35) frame.glow:Hide()
    frame.check = frame:CreateTexture(nil, "OVERLAY", nil, 2)
    frame.check:SetSize(22, 22) frame.check:SetPoint("TOPRIGHT", -5, -4)
    frame.check:SetTexture("Interface\\RaidFrame\\ReadyCheck-Ready") frame.check:Hide()
    frame:Hide()
    return frame
end

-- model = {phase, caption, big, sub, urgent} or nil to hide.
function Banner.Update(tracker, model)
    if not tracker then return end
    if not model then if Banner.frame then Banner.frame:Hide() end return end
    Banner.frame = Banner.frame or Build(tracker)
    local frame = Banner.frame
    frame.icon:SetTexture(ICONS[model.urgent and "timer" or model.phase] or ICONS.travel)
    frame.caption:SetText(model.caption or "")
    frame.big:SetText(model.big or "")
    frame.sub:SetText(model.sub or "")
    frame.sub:SetShown(model.sub ~= nil and model.sub ~= "")
    local lines = model.sub and model.sub ~= "" and select(2, model.sub:gsub("\n", "")) + 1 or 0
    frame:SetHeight(30 + math.min(2, lines) * 12 + (lines > 0 and 2 or 0))
    local r, g, b = Theme.Color("accent")
    if model.urgent then r, g, b = 1, .35, .25 end
    frame.big:SetTextColor(r, g, b)
    if not frame:IsShown() then frame:Show() addon.UI.Kit.FadeIn(frame, .25) end
    Banner.model = model
end

-- kind: "step" (an objective moved), "done" (an objective is finished), "complete" (the quest).
function Banner.Pulse(kind)
    local frame = Banner.frame
    if not (frame and frame:IsShown()) then return end
    addon.UI.Kit.Flash(frame.glow, kind == "step" and .5 or 1)
    if kind ~= "step" then addon.UI.Kit.Flash(frame.check, 1.4) end
    Banner.lastPulse = kind
end
