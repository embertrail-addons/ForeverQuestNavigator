local _, addon = ...
local L = addon.L

-- "Next" board of the guided navigator. It consumes the same decision model as planning
-- and diagnostics and never changes priority; ordinary clicks only open a destination.
-- Layout (design kit): a section caption, the next step as one compact row, the area as
-- chips (ready to turn in, to accept, active, XP) and a footer with "More nearby" and
-- "Plan ›". Rarely used actions (skip, map, notes) live in the step's "..." menu.
function addon.CreateNextSteps(owner, parent, settings, actions)
    local Kit, Theme = addon.UI.Kit, addon.UI.Theme
    local board = CreateFrame("Frame", nil, parent)
    board.caption = addon.UI.CreateLabel(board, "GameFontNormalSmall")
    board.caption:SetPoint("TOPLEFT") board.caption:SetPoint("TOPRIGHT") board.caption:SetJustifyH("LEFT")
    Theme.Bind(board.caption, "muted", nil, "text")
    board.caption:SetText(L.BriefNext)
    board.captionLine = Kit.Divider(board)
    board.areaCaption = addon.UI.CreateLabel(board, "GameFontNormalSmall")
    board.areaCaption:SetJustifyH("LEFT")
    Theme.Bind(board.areaCaption, "muted", nil, "text")
    board.areaLine = Kit.Divider(board)
    board.footerLine = Kit.Divider(board)

    -- Area chips: "2 to accept" opens the area's outing; "13 ready" the turn-in round.
    board.tour = Kit.ChipButton(board) board.tour.role = "accent"
    board.tour:SetScript("OnClick", function()
        local area = board.model and board.model.area
        if area and addon.OpenExcursionFromArea then addon.OpenExcursionFromArea(area.entries[1].quest.id) end
    end)
    addon.UI.BindTooltip(board.tour, function()
        local area = board.model and board.model.area
        return L.TourPreview, area and (addon.PickupPlanning.AreaSummary(area) .. "\n" .. L.PickupAreaHelp) or L.PickupAreaHelp
    end)
    board.closing = Kit.ChipButton(board) board.closing.role = "success"
    board.closing:SetScript("OnClick", function()
        if owner.openDecisionPlanning then owner.openDecisionPlanning("closing")
        elseif addon.OpenDecisionPlanning then addon.OpenDecisionPlanning("closing") end
    end)
    board.assist = Kit.ChipButton(board) board.assist.role = "warning"
    board.assist:SetScript("OnClick", function()
        local model = board.model or {}
        if model.acceptanceReview and addon.OpenOutingReview then addon.OpenOutingReview() return end
        if addon.OpenAdventure then addon.OpenAdventure(model.bagsWarning and "bags" or #(model.changes or {}) > 0 and "changes"
            or (model.laterCount or 0) > 0 and "later" or "departure") end
    end)
    board.chips = {Kit.Chip(board), Kit.Chip(board)}
    board.tourInfo = board.areaCaption

    board.rows = {}
    for index = 1, 3 do
        local row = CreateFrame("Button", nil, board)
        addon.UI.AddRowHighlight(row)
        row.label = addon.UI.CreateLabel(row, "GameFontHighlightSmall")
        row.label:SetJustifyH("LEFT") row.label:SetMaxLines(1)
        row.detail = addon.UI.CreateLabel(row, "GameFontDisableSmall")
        row.detail:SetJustifyH("LEFT") row.detail:SetMaxLines(1)
        row.distance = addon.UI.CreateLabel(row, "GameFontDisableSmall")
        row.distance:SetJustifyH("RIGHT")
        row.map = addon.UI.MakeButton(row) row.map:SetText(L.Map) row.map:Hide()
        row.menu = addon.UI.MakeButton(row) row.menu:SetText("...")
        if row.menu.background then row.menu.background:Hide() end
        Kit.Outline(row.menu, "separator")
        -- A click on the row shows the step on the map; skipping lives in the "..." menu.
        local function OpenStep()
            local step = row.step
            if not step then return end
            if step.target and actions.openRouteStop then actions.openRouteStop(step)
            elseif step.offer then actions.openOfferMap(step.quest.id)
            else actions.openQuestMap(step.quest.id) end
        end
        row.map:SetScript("OnClick", OpenStep)
        row:SetScript("OnClick", OpenStep)
        -- Without a quest menu, skipping stays reachable as a small link under the step.
        row.skip = addon.UI.MakeButton(row) row.skip:SetText(L.OfferSkip)
        addon.UI.StyleLink(row.skip)
        row.skip:SetScript("OnClick", function()
            if row.step and addon.SkipCurrentOffer then addon.SkipCurrentOffer(row.step.quest.id) end
        end)
        row.skip:Hide()
        row.menu:SetScript("OnClick", function(self)
            if row.step and actions.openQuestMenu then actions.openQuestMenu(self, row.step.quest.id, row.step.offer) end
        end)
        addon.UI.BindTooltip(row, function()
            if row.step then return row.step.quest.title, (row.step.detail or L.BriefNextHelp) .. "\n" .. L.BriefMapClick end
        end)
        addon.UI.BindTooltip(row.menu, function()
            return L.MoreActions, L.QuestMenuHint .. (row.step and row.step.kind == "accept" and ("\n" .. L.BriefSkipInMenu) or "")
        end)
        board.rows[index] = row
    end
    -- Footer: "More nearby" (lists every option) and "Plan ›" (planning views).
    board.environment = addon.UI.MakeButton(board)
    board.environment:SetScript("OnClick", function()
        if settings.simpleNavigator then if addon.OpenAdventure then addon.OpenAdventure() end return end
        owner.environmentExpanded = not owner.environmentExpanded
        settings.environmentExpanded = owner.environmentExpanded
        owner:UpdateNavigatorLayout()
    end)
    board.plan = addon.UI.MakeButton(board)
    board.plan:SetScript("OnClick", function()
        if owner.openPickupPlanning then owner.openPickupPlanning()
        elseif addon.UI.ToolHub and addon.UI.ToolHub.ready then
            local hub = addon.UI.ToolHub
            hub.Open(hub.lastPages and hub.lastPages.route or "automatic")
        elseif addon.OpenAdventure then addon.OpenAdventure("compare")
        elseif addon.OpenPickupPlanning then addon.OpenPickupPlanning() end
    end)
    board.progress = addon.UI.CreateLabel(board, "GameFontDisableSmall")
    board.progress:SetJustifyH("LEFT") board.progress:SetMaxLines(2)
    board.review = addon.UI.MakeButton(board) board.review:SetText(L.RoundReview)
    board.review:SetScript("OnClick", function() if addon.OpenOutingReview then addon.OpenOutingReview() end end)
    board.undoOffer = addon.UI.MakeButton(board) board.undoOffer:SetText(L.OfferUndo)
    board.undoOffer:SetScript("OnClick", function() if addon.UndoLastChange then addon.UndoLastChange() end end)
    for _, link in ipairs({board.plan, board.environment}) do addon.UI.StyleLink(link) end
    Theme.Bind(board.environment.textLabel, "muted", nil, "text")
    addon.UI.BindTooltip(board.plan, function() return L.BriefPlan, L.PickupPlanningHelp end)
    addon.UI.BindTooltip(board.closing, function() return L.BriefClosing, L.BriefClosingHelp end)
    addon.UI.BindTooltip(board.environment, function() return L.BriefEnvironment, L.BriefEnvironmentHelp end)

    function board:Render(model)
        self.model = model or {steps = {}, closing = {}}
        local ledger = self.model.ledger
        self.progress:SetText(ledger and L.BriefRoundProgress:format(ledger.completed, #ledger.steps)
            .. (ledger.changed > 0 and (" · " .. L.BriefRoundChanged:format(ledger.changed)) or "")
            .. (self.model.roundComplete and ("\n" .. L.BriefRoundDone) or "") or "")
    end

    -- Places shown chip buttons/chips left to right, wrapping. Returns the new y.
    local function FlowChips(chips, y, width)
        local x, any = 0, false
        for _, chip in ipairs(chips) do
            if chip:IsShown() then
                local chipWidth = chip:GetWidth() or 0
                if x > 0 and x + chipWidth > width then x, y = 0, y + 22 end
                chip:ClearAllPoints() chip:SetPoint("TOPLEFT", x, -y)
                x, any = x + chipWidth + 6, true
            end
        end
        return any and (y + 24) or y
    end

    function board:Layout(width, scale)
        local model, y = self.model or {steps = {}, closing = {}}, 0
        local simple = settings.simpleNavigator
        -- Section caption with a hairline.
        self.caption:SetText(L.BriefNext)
        local hasStep = #model.steps > 0
        self.caption:SetShown(hasStep) self.captionLine:SetShown(hasStep)
        if hasStep then
            self.caption:SetHeight(math.max(16, self.caption:GetStringHeight()))
            y = self.caption:GetHeight() + 2
            self.captionLine:ClearAllPoints() self.captionLine:SetPoint("TOPLEFT", 0, -y) self.captionLine:SetPoint("TOPRIGHT", 0, -y)
            y = y + 6
        end
        for index, row in ipairs(self.rows) do
            local step = index == 1 and model.steps[index] or nil
            row.step = step row:SetShown(step ~= nil)
            row.map:Hide()
            if step then
                row:ClearAllPoints() row:SetPoint("TOPLEFT", 0, -y) row:SetPoint("TOPRIGHT", 0, -y)
                local buttonHeight = addon.UI.ButtonHeight(scale)
                row.menu:SetShown(actions.openQuestMenu ~= nil)
                row.menu:ClearAllPoints() row.menu:SetPoint("TOPRIGHT", 0, 0)
                row.menu:SetSize(26 * scale, buttonHeight)
                row.distance:SetText(addon.UI.PlainDistance(addon.UI.FormatDistance(step)))
                row.distance:ClearAllPoints()
                row.distance:SetPoint("RIGHT", row.menu, "LEFT", -8, 0)
                -- Symbol and title on the first line; the action word and detail muted below.
                local icon = step.kind == "accept" and "accept" or step.kind == "turnIn" and "turnIn" or "objective"
                local title = addon.UI.FormatCardTitle(step.quest, model.playerLevel)
                row.label:SetText(addon.UI.ActionIcon(icon, 12) .. " " .. title)
                row.label:ClearAllPoints() row.label:SetPoint("LEFT", 0, 0) row.label:SetPoint("RIGHT", row.distance, "LEFT", -8, 0)
                row.label:SetPoint("TOP", row.menu, "TOP", 0, 0) row.label:SetPoint("BOTTOM", row.menu, "BOTTOM", 0, 0)
                local word = (L["BriefAction_" .. step.kind] or "%s"):gsub("%%s", ""):gsub("[:%s]+$", "")
                local detail = step.detail and step.detail ~= "" and step.detail or nil
                row.detail:SetText(word ~= "" and (detail and (word .. " · " .. detail) or word) or (detail or ""))
                row.detail:ClearAllPoints() row.detail:SetPoint("TOPLEFT", 16, -(buttonHeight - 2))
                row.detail:SetPoint("TOPRIGHT", 0, -(buttonHeight - 2))
                local detailHeight = math.min(row.detail:GetStringHeight() or 0, 14 * scale)
                row:SetHeight(buttonHeight + (row.detail:GetText() ~= "" and detailHeight or 0))
                row.skip:SetShown(step.kind == "accept" and not row.menu:IsShown())
                if row.skip:IsShown() then
                    row.skip.textLabel:ClearAllPoints() row.skip.textLabel:SetPoint("LEFT", 0, 0)
                    row.skip:ClearAllPoints() row.skip:SetPoint("TOPLEFT", 16, -row:GetHeight())
                    row.skip:SetSize((row.skip.textLabel:GetStringWidth() or 0) + 4, 18)
                    row:SetHeight(row:GetHeight() + 20)
                end
                y = y + row:GetHeight() + 6
            end
        end
        local area = model.area
        self.review:SetShown(model.review ~= nil and not simple)
        if self.review:IsShown() then
            addon.UI.LayoutActionRow(self.review, y, width, scale, 1)
            y = y + self.review:GetHeight() + 8
        end
        self.progress:SetShown(self.progress:GetText() ~= "" and not simple)
        if self.progress:IsShown() then
            self.progress:ClearAllPoints() self.progress:SetPoint("TOPLEFT", 0, -y) self.progress:SetPoint("TOPRIGHT", 0, -y)
            y = y + self.progress:GetStringHeight() + 8
        end
        self.undoOffer:SetShown(model.offerUndo == true)
        if self.undoOffer:IsShown() then addon.UI.LayoutActionRow(self.undoOffer, y, width, scale, 1) y = y + self.undoOffer:GetHeight() + 8 end
        -- Area as a caption with chips.
        local closingCount = #(model.closing or {})
        local showArea = area ~= nil and not simple
        local warning = model.acceptanceReview and L.MixedAcceptedReview or model.bagsWarning
            or #(model.changes or {}) > 0 and L.AdventureChangesCount:format(#model.changes)
            or (model.laterCount or 0) > 0 and L.JourneyLaterCount:format(model.laterCount) or nil
        local showChips = showArea or closingCount > 0 or warning ~= nil
        self.areaCaption:SetShown(showChips) self.areaLine:SetShown(showChips)
        if showChips then
            self.areaCaption:SetText(area and area.zone or (model.returnAdvice and model.returnAdvice.zone) or L.BriefClosing)
            self.areaCaption:ClearAllPoints() self.areaCaption:SetPoint("TOPLEFT", 0, -(y + 2)) self.areaCaption:SetPoint("TOPRIGHT", 0, -(y + 2))
            y = y + 2 + math.max(16, math.min(self.areaCaption:GetStringHeight() or 0, 16 * scale)) + 2
            self.areaLine:ClearAllPoints() self.areaLine:SetPoint("TOPLEFT", 0, -y) self.areaLine:SetPoint("TOPRIGHT", 0, -y)
            y = y + 6
        end
        self.closing:SetShown(closingCount > 0 and not simple)
        self.closing:SetEnabled(closingCount > 0)
        if self.closing:IsShown() then
            self.closing:SetChip((closingCount == 1 and L.NavChipReadyOne or L.NavChipReady):format(closingCount), "success")
        end
        local pickups = area and area.pickups or 0
        self.tour:SetShown(showArea)
        if showArea then
            -- Something to accept: an accent chip; otherwise a quiet "Review tour".
            self.tour:SetChip(pickups > 0 and (pickups == 1 and L.TourCardPickupOne or L.TourCardPickupMany):format(pickups) or L.TourPreview,
                pickups > 0 and "accent" or "muted")
        end
        self.assist:SetShown(warning ~= nil or (simple and (model.laterCount or 0) > 0))
        if self.assist:IsShown() then self.assist:SetChip(warning or L.AdventureTitle, "warning") end
        local active, xp = self.chips[1], self.chips[2]
        active:Set(showArea and (area.active or 0) > 0 and ((area.active == 1 and L.TourCardActiveOne or L.TourCardActiveMany):format(area.active)) or nil)
        xp:Set(showArea and (area.xp or 0) > 0 and addon.UI.PlainDistance(L.QuestXPReward:format(area.xp)) or nil, "xp")
        if showChips then y = FlowChips({self.closing, self.tour, self.assist, active, xp}, y, width) end
        -- Footer: "More nearby" left, "Plan ›" right, under a hairline.
        self.footerLine:ClearAllPoints() self.footerLine:SetPoint("TOPLEFT", 0, -(y + 2)) self.footerLine:SetPoint("TOPRIGHT", 0, -(y + 2))
        self.footerLine:Show()
        y = y + 8
        self.environment:SetText(simple and L.JourneyMore or (owner.environmentExpanded and "− " or "+ ") .. L.BriefEnvironmentShort)
        self.environment:Show()
        self.plan:SetText(L.NavPlan)
        self.plan:SetShown(area ~= nil and not simple)
        local lineHeight = math.max(18, 18 * (scale or 1))
        for _, link in ipairs({self.environment, self.plan}) do
            local label = link.textLabel
            label:ClearAllPoints() label:SetPoint("LEFT", 0, 0) label:SetMaxLines(1) label:SetJustifyH("LEFT")
            link:SetSize(math.min(width, (label:GetStringWidth() or 0) + 4), lineHeight)
        end
        self.environment:ClearAllPoints() self.environment:SetPoint("TOPLEFT", 0, -y)
        self.plan:ClearAllPoints() self.plan:SetPoint("TOPRIGHT", 0, -y)
        y = y + lineHeight + 2
        self:SetHeight(y)
        return self:GetHeight()
    end
    return board
end
