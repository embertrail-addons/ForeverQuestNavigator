local _, addon = ...

local function FullTextIfTruncated(label)
    if label:IsTruncated() then return label:GetText() end
end

local function ShowTextTooltip(owner, heading, detail)
    if not (heading or detail) then return end
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    local Theme = addon.UI and addon.UI.Theme
    if Theme and heading then GameTooltip:SetText(heading, Theme.Color("heading")) else GameTooltip:SetText(heading or detail) end
    local sectioned = false
    for line in ((detail or "") .. "\n"):gmatch("(.-)\n") do
        if line:match(":%s*$") and #line <= 40 then sectioned = true break end
    end
    if heading and detail and not (Theme and sectioned) then
        GameTooltip:AddLine(detail, 1, 1, 1, true)
    elseif heading and detail then
        -- Lines ending in ":" are section captions (accent); a blank line becomes a small gap.
        for line in (detail .. "\n"):gmatch("(.-)\n") do
            if Theme and line:match(":%s*$") and #line <= 40 then
                local r, g, b = Theme.Color("accent")
                GameTooltip:AddLine(line, r, g, b, true)
            else
                GameTooltip:AddLine(line == "" and " " or line, 1, 1, 1, true)
            end
        end
    end
    GameTooltip:Show()
end

local function HideTextTooltip(owner)
    if GameTooltip:IsOwned(owner) then GameTooltip:Hide() end
end

addon.UI = {
    FullTextIfTruncated = FullTextIfTruncated,
    ShowTextTooltip = ShowTextTooltip,
    HideTextTooltip = HideTextTooltip,
}

function addon.CreateDirectionArrow(parent, size)
    local arrow = CreateFrame("Frame", nil, parent)
    arrow:SetSize(size, size)
    arrow:Hide()
    local lines = {}
    for index = 1, 3 do
        local line = arrow:CreateLine(nil, "ARTWORK")
        addon.UI.Theme.Bind(line, "accent", 1)
        line:SetThickness(2)
        lines[index] = line
    end
    local lastRight, lastForward
    local style, tone = "classic", nil
    local ring -- compass style: a static ring of short lines around the arrow
    function arrow:SetDirection(right, forward)
        if right == lastRight and forward == lastForward then return end
        lastRight, lastForward = right, forward
        if not right then
            -- No direction (arrived, working the camp): the needle goes, the progress ring stays.
            self.pointing = false
            for _, line in ipairs(lines) do line:Hide() end
            self:SetShown(self.ringLit == true)
            return
        end
        self.pointing = true
        for _, line in ipairs(lines) do line:Show() end
        local scale = size / 20
        local bold = style == "bold"
        local tipX, tipY = (bold and 9 or 8) * scale * right, (bold and 9 or 8) * scale * forward
        local tail = bold and -9 or -7
        local head = bold and 3 or 4
        lines[1]:SetStartPoint("CENTER", self, tail * scale * right, tail * scale * forward)
        lines[2]:SetStartPoint("CENTER", self, scale * (2 * right - head * forward), scale * (2 * forward + head * right))
        lines[3]:SetStartPoint("CENTER", self, scale * (2 * right + head * forward), scale * (2 * forward - head * right))
        for _, line in ipairs(lines) do line:SetEndPoint("CENTER", self, tipX, tipY) end
        self:Show()
    end
    -- Arrow look: classic (chevron), compass (with a ring) or bold (thick needle).
    function arrow:SetStyle(value)
        value = (value == "compass" or value == "bold") and value or "classic"
        if value == style then return end
        style = value
        for _, line in ipairs(lines) do line:SetThickness(style == "bold" and 4 or 2) end
        if style == "compass" and not ring then
            ring = {}
            local radius = size / 2 - 1
            for index = 1, 16 do
                local a, b = (index - 1) * math.pi / 8, (index - .45) * math.pi / 8
                local line = self:CreateLine(nil, "BACKGROUND")
                addon.UI.Theme.Bind(line, "accent", .45)
                line:SetThickness(1)
                line:SetStartPoint("CENTER", self, radius * math.cos(a), radius * math.sin(a))
                line:SetEndPoint("CENTER", self, radius * math.cos(b), radius * math.sin(b))
                ring[index] = line
            end
        end
        for _, line in ipairs(ring or {}) do line:SetShown(style == "compass") end
        lastRight, lastForward = nil, nil
    end
    -- Colour by situation: navi (flight master stop), here (at the target), travel; nil = accent.
    -- Colours come from the chosen palette (Core/Chronicle.lua: colour vision deficiencies).
    local TONES = {navi = true, here = true, travel = true}
    function arrow:SetTone(value)
        if value == tone and addon.activePalette == arrow.palette then return end
        tone, arrow.palette = TONES[value] and value or nil, addon.activePalette
        local r, g, b = addon.UI.Theme.Color("accent")
        if tone then r, g, b = unpack(addon.Palettes.Get(addon.activePalette)[tone]) end
        for _, line in ipairs(lines) do line:SetColorTexture(r, g, b, 1) end
        if arrow.ApplyRing then arrow:ApplyRing() end
    end
    function arrow:GetLook() return style, tone end
    -- Progress ring: twelve dots around the arrow, lit by the share of the quest done
    -- (Core/Calm.lua addon.Ring); nil hides it. Colours are set directly (no theme binding
    -- per call).
    -- Small dots just outside the arrow tip, under the arrow; hidden while the arrow points
    -- to a flight master (the ring belongs to the quest, not to that stop).
    local dots, ringKey, ringFraction, ringRole
    function arrow:SetRing(fraction, role)
        ringFraction, ringRole = fraction, role
        self:ApplyRing()
    end
    function arrow:ApplyRing()
        local fraction, role = ringFraction, ringRole
        local lit = type(fraction) == "number" and tone ~= "navi" and addon.Ring.Lit(fraction) or nil
        local key = lit and (lit .. ":" .. tostring(role)) or nil
        if key == ringKey then return end
        ringKey = key
        self.ringLit = lit ~= nil
        if not lit then
            for _, dot in ipairs(dots or {}) do dot:Hide() end
            if not self.pointing then self:Hide() end
            return
        end
        if not self.pointing then self:Show() end
        if not dots then
            dots = {}
            local radius, dotSize = size / 2 + 2, math.max(2, math.floor(size / 14))
            for index = 1, addon.Ring.SEGMENTS do
                local dot = self:CreateTexture(nil, "BACKGROUND")
                dot:SetSize(dotSize, dotSize)
                local x, y = addon.Ring.Point(index, radius)
                dot:SetPoint("CENTER", self, "CENTER", x, y)
                dots[index] = dot
            end
        end
        local r, g, b = addon.UI.Theme.Color(role or "accent")
        local sr, sg, sb = addon.UI.Theme.Color("separator")
        for index, dot in ipairs(dots) do
            if index <= lit then dot:SetColorTexture(r, g, b, .9) else dot:SetColorTexture(sr, sg, sb, .25) end
            dot:Show()
        end
    end
    return arrow
end

function addon.CreateNavigationDisplay(settings)
    local navigation = CreateFrame("Frame", nil, UIParent)
    navigation:SetSize(260, 44)
    local function AnchorNavigation()
        navigation:ClearAllPoints()
        navigation.edge = settings.edgeBar == true
        if navigation.edge then
            -- Edge bar: one line docked to the top edge of the screen.
            navigation:SetPoint("TOP", UIParent, "TOP", 0, -2)
        elseif settings.screenArrowX and settings.screenArrowY then
            navigation:SetPoint("CENTER", UIParent, "CENTER", settings.screenArrowX, settings.screenArrowY)
        else
            navigation:SetPoint("TOP", UIParent, "TOP", 0, -80)
        end
    end
    AnchorNavigation()
    navigation:SetClampedToScreen(true)
    navigation:SetMovable(true)
    navigation:EnableMouse(true)
    navigation:RegisterForDrag("LeftButton")
    local movingNavigation
    navigation:SetScript("OnDragStart", function(self)
        if (settings.lockNavigationPosition or settings.edgeBar) and not self.arranging then return end
        movingNavigation = true
        addon.UI.HideTextTooltip(self)
        self:StartMoving()
    end)
    local function StopNavigationDrag(self)
        if not movingNavigation then return end
        movingNavigation = false
        self:StopMovingOrSizing()
        local x, y = self:GetCenter()
        local centerX, centerY = UIParent:GetCenter()
        if x and y then
            x, y = x - centerX, y - centerY
            if self.arranging then x, y = addon.LayoutGeometry.Snap(x, y, self:GetWidth(), self:GetHeight(), UIParent:GetWidth(), UIParent:GetHeight()) end
            settings.screenArrowX, settings.screenArrowY = x, y
        end
        AnchorNavigation()
    end
    navigation:SetScript("OnDragStop", StopNavigationDrag)
    navigation:SetScript("OnEnter", function(self)
        self.expanded = true
        self:UpdateLayout()
        local body = self.goal:GetText() ~= "" and self.goal:GetText() or nil
        -- Why the "Next step" says what it says (Core/Pace.lua Next.Why).
        local why = addon.NextStepWhy and addon.NextStepWhy()
        if why then body = (body and (body .. "\n\n") or "") .. addon.L.WhyTitle .. "\n" .. why end
        addon.UI.ShowTextTooltip(self, self.title:GetText(), body)
    end)
    navigation:SetScript("OnLeave", function(self)
        HideTextTooltip(self) self.expanded = false self:UpdateLayout()
    end)
    navigation:SetScript("OnHide", function(self)
        HideTextTooltip(self)
        self.expanded = false
        StopNavigationDrag(self)
    end)
    local navigationBackground = navigation:CreateTexture(nil, "BACKGROUND")
    navigationBackground:SetAllPoints()
    if addon.UI.Kit then addon.UI.Kit.Outline(navigation, "separator") end
    navigation.edge = navigation:CreateTexture(nil, "ARTWORK")
    navigation.edge:SetPoint("TOPLEFT", 1, -1) navigation.edge:SetPoint("BOTTOMLEFT", 1, 1) navigation.edge:SetWidth(2)
    addon.UI.Theme.Bind(navigation.edge, "accent", .9)
    navigation.arrow = addon.CreateDirectionArrow(navigation, 32)
    navigation.arrow:SetPoint("TOPLEFT", 8, -6)
    navigation.title = addon.UI.CreateLabel(navigation, "GameFontNormal")
    navigation.title:SetPoint("TOPLEFT", 47, -6)
    navigation.title:SetPoint("TOPRIGHT", -9, -6)
    navigation.title:SetJustifyH("LEFT")
    navigation.title:SetMaxLines(1)
    addon.UI.Theme.Bind(navigation.title, "text", nil, "text")
    navigation.distance = addon.UI.CreateLabel(navigation, "GameFontHighlightSmall")
    navigation.distance:SetPoint("TOPRIGHT", navigation.title, "BOTTOMRIGHT", 0, -3)
    -- Distances read calmer without "~" (the tooltip explains the estimate).
    local setDistance = navigation.distance.SetText
    function navigation.distance:SetText(text)
        setDistance(self, type(text) == "string" and (text:gsub("^~", "")) or text)
    end
    -- Thin progress bar under the distance: share of the current leg already covered.
    navigation.progressTrack = navigation:CreateTexture(nil, "ARTWORK")
    navigation.progressTrack:SetSize(70, 3)
    navigation.progressTrack:SetPoint("TOPRIGHT", navigation.distance, "BOTTOMRIGHT", 0, -2)
    addon.UI.Theme.Bind(navigation.progressTrack, "separator", .6)
    navigation.progressFill = navigation:CreateTexture(nil, "OVERLAY")
    navigation.progressFill:SetHeight(3)
    navigation.progressFill:SetPoint("TOPLEFT", navigation.progressTrack, "TOPLEFT")
    addon.UI.Theme.Bind(navigation.progressFill, "accent", 1)
    navigation.progressTrack:Hide() navigation.progressFill:Hide()
    function navigation:SetProgress(fraction)
        self.progress = fraction
        local shown = type(fraction) == "number"
        self.progressTrack:SetShown(shown) self.progressFill:SetShown(shown)
        if shown then self.progressFill:SetWidth(math.max(1, 70 * fraction)) end
    end
    navigation.goal = addon.UI.CreateLabel(navigation, "GameFontHighlightSmall")
    navigation.goal:SetPoint("TOPLEFT", navigation.title, "BOTTOMLEFT", 0, -3)
    navigation.goal:SetPoint("TOPRIGHT", navigation.distance, "TOPLEFT", -7, 0)
    navigation.goal:SetMaxLines(1)
    navigation.goal:SetJustifyH("LEFT")
    navigation.status = addon.UI.CreateLabel(navigation, "GameFontHighlightSmall")
    navigation.status:SetPoint("TOPLEFT", 47, -43)
    navigation.status:SetPoint("TOPRIGHT", -9, -43)
    navigation.status:SetJustifyH("LEFT")
    navigation.status:SetMaxLines(4)
    navigation.status:Hide()
    navigation.notice = addon.UI.CreateLabel(navigation, "GameFontNormalSmall")
    navigation.notice:SetJustifyH("LEFT")
    navigation.notice:SetMaxLines(2)
    navigation.notice:Hide()
    navigation.state = addon.UI.CreateLabel(navigation, "GameFontNormalSmall")
    navigation.state:SetPoint("TOPLEFT", 45, -7)
    navigation.state:SetWidth(12)
    addon.UI.Theme.Bind(navigation.state, "accent", nil, "text")
    function navigation:SetQuestState(quest, manual)
        local special = quest and (quest.readyToTurnIn or manual)
        self.state:SetText(special and addon.QuestState.Read(quest, false, manual) or "")
        self.state:SetShown(special == true)
    end
    function navigation:UpdateLayout(remeasure)
        -- Text sizes are only right once the game has laid out the new anchors: measure again
        -- in the next frame (otherwise an old two-line height leaves a gap under the goal).
        if not remeasure then self.remeasure = true end
        if self.noticeDeadline and GetTime and GetTime() >= self.noticeDeadline then
            self.noticeDeadline, self.noticeSeconds = nil, nil
            self.notice:Hide()
        end
        -- Compact bar: smaller arrow, one line (goal with progress + distance), no extra lines.
        -- The edge bar is the compact bar, wider and docked to the top of the screen.
        local edge = settings.edgeBar == true
        if edge ~= (self.edge == true) then AnchorNavigation() end
        local compact = settings.compactBar == true or edge
        self.arrow:SetScale(compact and .65 or 1)
        self:SetWidth(edge and 380 or compact and 220 or 260)
        -- Without arrow and ring the text starts at the left edge instead of leaving a gap.
        local left = not self.arrow:IsShown() and 10 or compact and 32 or 47
        self.title:SetShown(self.expanded == true)
        local hasGoal = self.goal:GetText() and self.goal:GetText() ~= ""
        -- Keep a useful action even for quests without an objective counter.
        local primary = hasGoal and self.goal or self.title
        if not hasGoal then self.title:Show() end
        primary:ClearAllPoints()
        self.state:ClearAllPoints() self.state:SetPoint("TOPLEFT", left - 2, -7)
        primary:SetPoint("TOPLEFT", self.state:IsShown() and left + 14 or left, -6)
        primary:SetPoint("TOPRIGHT", -math.max(52, (self.distance:GetStringWidth() or 0) + 20), -6)
        self.distance:ClearAllPoints()
        self.distance:SetPoint("TOPRIGHT", -9, -6)
        if hasGoal and self.expanded then
            self.title:ClearAllPoints()
            self.title:SetPoint("TOPLEFT", left, -26)
            self.title:SetPoint("TOPRIGHT", -9, -26)
        end
        local bottom = math.max(26, 10 + math.max(primary:GetStringHeight(), self.distance:GetStringHeight() + (self.progress and 5 or 0)))
        if hasGoal and self.expanded then bottom = math.max(bottom, 30 + self.title:GetStringHeight()) end
        self.status:ClearAllPoints()
        self.status:SetPoint("TOPLEFT", left, -bottom)
        self.status:SetPoint("TOPRIGHT", -9, -bottom)
        local height = math.max(44, bottom + 6)
        if compact then
            self.status:Hide() self.notice:Hide()
            self:SetHeight(math.max(24, 10 + primary:GetStringHeight()))
            return
        end
        if self.status:IsShown() then height = bottom + self.status:GetStringHeight() + 6 end
        if self.notice:IsShown() then
            self.notice:ClearAllPoints()
            self.notice:SetPoint("TOPLEFT", left, -height)
            self.notice:SetPoint("TOPRIGHT", -9, -height)
            height = height + self.notice:GetStringHeight() + 7
        end
        self:SetHeight(height)
    end
    function navigation:Notify(message)
        if self.quiet then return end
        self.notice:SetText(message)
        self.notice:Show()
        self.noticeSeconds = 4
        self.noticeDeadline = GetTime and GetTime() + 4
        self:UpdateLayout()
    end
    navigation:SetScript("OnUpdate", function(self, elapsed)
        if self.remeasure then self.remeasure = nil self:UpdateLayout(true) end
        if not self.noticeSeconds then return end
        self.noticeSeconds = self.noticeSeconds - elapsed
        if self.noticeSeconds <= 0 then
            self.noticeSeconds = nil
            self.notice:Hide()
            self:UpdateLayout()
        end
    end)
    function navigation:SetStatus(status)
        self.status:SetText(status or "")
        self.status:SetShown(status ~= nil)
        self:UpdateLayout()
    end
    navigation:Hide()
    function navigation:UpdateOpacity()
        local r, g, b = addon.UI.Theme.Color("background")
        navigationBackground:SetColorTexture(r, g, b, settings.opacityPercent / 100)
    end

    function navigation:ResetPosition()
        StopNavigationDrag(self)
        settings.screenArrowX, settings.screenArrowY = nil, nil
        AnchorNavigation()
    end
    navigation.Reanchor = AnchorNavigation

    return navigation
end
