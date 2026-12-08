local _, addon = ...
local L = addon.L
local ShowTextTooltip = addon.UI.ShowTextTooltip
local HideTextTooltip = addon.UI.HideTextTooltip
local FullTextIfTruncated = addon.UI.FullTextIfTruncated

function addon.CreateActiveQuestCard(parent)
    local activeBackdrop = parent:CreateTexture(nil, "BACKGROUND")
    activeBackdrop:SetPoint("TOPLEFT", 8, -29)
    addon.UI.Theme.Bind(activeBackdrop, "active", 0.32)
    local accent = parent:CreateTexture(nil, "ARTWORK")
    accent:SetPoint("TOPLEFT", activeBackdrop, "TOPLEFT", 0, 0)
    accent:SetPoint("BOTTOMLEFT", activeBackdrop, "BOTTOMLEFT", 0, 0)
    accent:SetWidth(2)
    addon.UI.Theme.Bind(accent, "accent", .9)
    local title = addon.UI.CreateLabel(parent, "GameFontNormal")
    addon.UI.Theme.Bind(title, "text", nil, "text")
    title:SetPoint("TOPLEFT", 14, -35)
    title:SetPoint("TOPRIGHT", -104, -35)
    title:SetJustifyH("LEFT")
    title:SetMaxLines(2)

    local objective = addon.UI.CreateLabel(parent, "GameFontHighlightSmall")
    objective:SetPoint("TOPLEFT", title, "BOTTOMLEFT", -42, -5)
    objective:SetPoint("TOPRIGHT", title, "BOTTOMRIGHT", 90, -5)
    objective:SetJustifyH("LEFT")

    local activeDistance = addon.UI.CreateLabel(parent, "GameFontHighlightSmall")
    activeDistance:SetPoint("TOPRIGHT", -14, -36)
    -- Difficulty as a small chip next to the title (guided layout).
    local chip = addon.UI.Kit.Chip(parent)
    return { backdrop = activeBackdrop, accent = accent, title = title, objective = objective, distance = activeDistance, chip = chip }
end

-- Objective cards: a small symbol for what the objective wants (kill, collect, use, explore).
local OBJECTIVE_ICONS = {
    monster = "Interface\\TargetingFrame\\UI-TargetingFrame-Skull",
    item = "Interface\\Icons\\INV_Misc_Bag_08",
    object = "Interface\\Icons\\INV_Misc_Gear_01",
    event = "Interface\\Icons\\INV_Misc_Map_01",
}
addon.ObjectiveIcons = OBJECTIVE_ICONS

function addon.CreateObjectiveRow(parent, actions)
    local row = CreateFrame("Button", nil, parent)
    -- Card look: a quiet surface behind every objective.
    row.card = row:CreateTexture(nil, "BACKGROUND", nil, -1)
    row.card:SetAllPoints() addon.UI.Theme.Bind(row.card, "surface", .35)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(13, 13)
    row.icon:Hide()
    row.indicator = addon.UI.CreateLabel(row, "GameFontNormalSmall")
    row.indicator:SetPoint("TOPLEFT", 1, -1)
    row.label = addon.UI.CreateLabel(row, "GameFontHighlightSmall")
    row.label:SetPoint("TOPLEFT", 13, -1)
    row.label:SetPoint("TOPRIGHT", -2, -1)
    row.label:SetJustifyH("LEFT")
    row.label:SetMaxLines(2)
    local highlight = addon.UI.AddRowHighlight(row)
    row.goalHighlight = highlight
    row.activeMark = row:CreateTexture(nil, "BACKGROUND")
    row.activeMark:SetAllPoints()
    addon.UI.Theme.Bind(row.activeMark, "highlight", .12)
    row.activeMark:Hide()
    row.accent = row:CreateTexture(nil, "ARTWORK")
    row.accent:SetPoint("TOPLEFT") row.accent:SetPoint("BOTTOMLEFT") row.accent:SetWidth(2)
    addon.UI.Theme.Bind(row.accent, "accent", .9)
    row.caption = addon.UI.CreateLabel(row, "GameFontNormalSmall")
    addon.UI.Theme.Bind(row.caption, "muted", nil, "text")
    row.caption:SetPoint("TOPLEFT", 8, -2)
    row.caption:SetMaxLines(2)
    row.caption:SetJustifyH("LEFT")
    -- Same mobs, other quest: "+ Murloc Eyes · Drop 3/8" under the objective, in blue.
    row.shared = addon.UI.CreateLabel(row, "GameFontHighlightSmall")
    row.shared:SetJustifyH("LEFT")
    row.shared:SetTextColor(.4, .8, 1)
    row.shared:Hide()
    row.flash = row:CreateTexture(nil, "BACKGROUND", nil, 2)
    row.flash:SetAllPoints() addon.UI.Theme.Bind(row.flash, "success", .35) row.flash:Hide()
    row.counter = addon.UI.CreateLabel(row, "GameFontHighlightSmall")
    row.counter:SetJustifyH("RIGHT")
    row.barBackground = row:CreateTexture(nil, "BACKGROUND")
    row.barBackground:SetPoint("BOTTOMLEFT", 8, 0) row.barBackground:SetPoint("BOTTOMRIGHT", -4, 0)
    row.barBackground:SetHeight(3) addon.UI.Theme.Bind(row.barBackground, "muted", .18)
    row.bar = row:CreateTexture(nil, "ARTWORK")
    row.bar:SetPoint("BOTTOMLEFT", 8, 0) row.bar:SetHeight(3)
    addon.UI.Theme.Bind(row.bar, "accent", .85)
    -- Glow over the bar when the counter goes up.
    row.barGlow = row:CreateTexture(nil, "OVERLAY")
    row.barGlow:SetPoint("BOTTOMLEFT", row.barBackground, "BOTTOMLEFT", 0, -1)
    row.barGlow:SetPoint("BOTTOMRIGHT", row.barBackground, "BOTTOMRIGHT", 0, -1)
    row.barGlow:SetHeight(5) addon.UI.Theme.Bind(row.barGlow, "accent", .55) row.barGlow:Hide()
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row:SetScript("OnClick", function(self, button)
        if not (self.goal and self.goal.selectable) then return end
        if button == "RightButton" then
            actions.avoidObjective(self.goal.index)
        else
            actions.selectObjective(self.goal.index)
        end
    end)
    row:SetScript("OnEnter", function(self)
        local detail = self.goal.selectable and (self.locked and L.ResumeAutomaticObjective or L.NavigateToObjective)
        if self.goal.selectable then
            detail = detail .. "\n" .. (self.goal.avoided and L.RestoreObjectiveHint or L.AvoidObjectiveHint)
        end
        if self.goal.sharedText then detail = self.goal.sharedText .. (detail and ("\n" .. detail) or "") end
        ShowTextTooltip(self, self.goal.text, detail)
    end)
    row:SetScript("OnLeave", HideTextTooltip)
    row:SetScript("OnHide", HideTextTooltip)
    return row
end
