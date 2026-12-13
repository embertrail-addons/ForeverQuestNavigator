local _, addon = ...
local L = addon.L
local Hub = {actions = {}, history = {}, forward = {}, pages = {}, groups = {}}
addon.UI.ToolHub = Hub

local function Demo() return addon.DemoMode and addon.DemoMode.IsActive() end
-- Sidebar width and navigation spacing.
local SIDEBAR, NAV_TOP, NAV_STEP = 160, 88, 30
-- Every page sits in one fixed content area, so the window keeps its size when you switch
-- pages (narrower pages are centred). Taller pages only grow the window downwards.
local CONTENT_WIDTH, MIN_HEIGHT = 650, 600
Hub.CONTENT_WIDTH = CONTENT_WIDTH
-- Groups pinned to the bottom of the sidebar (settings, help), from the bottom up.
local BOTTOM_NAV = 76
-- One icon per sidebar group.
local ICONS = {next = "Interface\\Icons\\INV_Misc_Spyglass_03", atlas = "Interface\\Icons\\INV_Misc_Map_01",
    route = "Interface\\Icons\\Ability_Rogue_Sprint", history = "Interface\\Icons\\INV_Misc_PocketWatch_01",
    journey = "Interface\\Icons\\Ability_Hunter_Pathfinding", goals = "Interface\\Icons\\INV_Misc_Key_14",
    story = "Interface\\Icons\\INV_Misc_Book_09",
    settings = "Interface\\Icons\\INV_Misc_Gear_01", help = "Interface\\Icons\\INV_Misc_QuestionMark"}
-- advanced pages are hidden in simple mode unless they are the page being shown.
local function Definition(key, label, title, advanced) return {key = key, label = label, title = title, advanced = advanced} end
-- options.simple(): true while the simple experience is active; options.settings stores the window position.
function Hub.Configure(actions, options)
    Hub.actions = actions
    Hub.options = options or {}
    -- Six entries in the sidebar; pages reached from elsewhere (details, notes, search, ...)
    -- live in a hidden group without tabs.
    Hub.groups = {
        {key = "next", label = L.HubNext, pages = {Definition("next", L.HubNow, L.NextUpTitle),
            Definition("finder", L.HubAllQuests, L.QuestWorkspace), Definition("log", L.HubLog, L.LogTitle),
            Definition("mates", L.HubMates, L.MatesTitle), Definition("timeline", L.HubTimeline, L.TimelineTitle),
            Definition("cockpit", L.HubCockpit, L.CockpitTitle)}},
        {key = "atlas", label = L.HubAtlas, pages = {Definition("zones", L.HubAtlas, L.AtlasTitle),
            Definition("advice", L.HubAdvice, L.AdviceTitle), Definition("road", L.HubRoad, L.RoadTitle),
            Definition("chains", L.HubChains, L.ChainsTitle), Definition("whatif", L.HubWhatIf, L.WhatIfTitle)}},
        {key = "route", label = L.HubRoute, pages = {
            Definition("tour", L.HubTour, L.QuestWorkspace, true), Definition("automatic", L.HubSuggestions, L.PlanningOverview, true),
            Definition("outing", L.HubOutingPage, L.ExcursionTitle, true), Definition("adventure", L.HubAdventure, L.AdventureTitle, true),
            Definition("detour", L.HubDetour, L.TemporaryDetour, true)}},
        -- Report pages (UI/ReportPage.lua): progress and goals.
        {key = "journey", label = L.HubJourney, pages = {Definition("today", L.HubToday, L.TodayTitle), Definition("pace", L.HubPace, L.PaceTitle),
            Definition("tonight", L.HubTonight, L.TonightTitle), Definition("splits", L.HubSplits, L.SplitsTitle),
            Definition("trend", L.HubTrend, L.TrendTitle), Definition("week", L.HubWeek, L.WeekTitle)}},
        {key = "goals", label = L.HubGoals, pages = {Definition("attune", L.HubAttune, L.AttuneTitle),
            Definition("classquests", L.HubClassQuests, L.ClassQuestsTitle), Definition("dungeonquests", L.HubDungeons, L.DungeonsTitle),
            Definition("find", L.HubFind, L.FindTitle), Definition("guide", L.HubGuide, L.GuideTitle),
            Definition("reputation", L.HubReputation, L.ReputationTitle), Definition("gathering", L.HubGathering, L.GatherTitle)}},
        {key = "story", label = L.HubStory, pages = {Definition("journal", L.HubJournal, L.HubJournal),
            Definition("chapters", L.HubChapters, L.ChaptersTitle), Definition("records", L.HubRecords, L.RecordsTitle),
            Definition("alts", L.HubAlts, L.AltTitle), Definition("dungeonruns", L.HubRuns, L.RunsTitle),
            Definition("guildrace", L.HubRace, L.RaceTitle)}},
        {key = "history", label = L.HubHistory, pages = {
            Definition("session", L.HubSession, L.SessionTitle), Definition("notices", L.HubNotices, L.NoticesTitle),
            Definition("heat", L.HubHeat, L.HeatTitle), Definition("changes", L.HubAdjust, L.AdjustTitle, true)}},
        {key = "settings", label = L.Settings, bottom = true, pages = {Definition("settings", L.HubOptions, L.QuickSettings),
            Definition("active", L.HubActive, L.ActiveTitle)}},
        {key = "help", label = L.HubHelp, bottom = true, pages = {Definition("help", L.HubOverview, L.HubHelpTitle),
            Definition("commands", L.HubCommands, L.CommandMenuTitle), Definition("whatsnew", L.HubWhatsNew, L.WhatsNew),
            Definition("perf", L.HubPerf, L.PerformanceTitle, true)}},
        {key = "more", label = L.HubSearch, hidden = true, pages = {
            Definition("search", L.HubSearch, L.HubSearchTitle), Definition("details", L.DetailsShort, L.NavigatorDetails),
            Definition("notes", L.HubNotes, L.QuestNotepad), Definition("feedback", L.HubFeedback, L.FeedbackManager),
            Definition("access", L.HubAccess, L.AccessManager), Definition("share", L.HubShare, L.DisplayTransfer),
            Definition("profiles", L.HubAppearance, L.AppearanceProfiles), Definition("history", L.HubChanges, L.ChangeHistory),
            Definition("city", L.HubReport, L.HubReport), Definition("altRoute", L.HubReport, L.HubReport),
            Definition("levelChanges", L.HubReport, L.HubReport), Definition("decision", L.HubReport, L.HubReport),
            Definition("sessionHistory", L.HubReport, L.HubReport), Definition("mapLegend", L.HubReport, L.HubReport),
            Definition("timeBudget", L.HubReport, L.HubReport), Definition("comparison", L.HubReport, L.HubReport),
            Definition("planningDetail", L.HubReport, L.HubReport), Definition("adventureHelp", L.HubReport, L.HubReport),
            Definition("adventureDetail", L.HubReport, L.HubReport)}},
    }
    for _, group in ipairs(Hub.groups) do for _, page in ipairs(group.pages) do page.group = group Hub.pages[page.key] = page end end
    Hub.ready = true
end
local function Simple() return Hub.options and Hub.options.simple and Hub.options.simple() == true end
-- Pages listed in the current mode; the active page always stays reachable.
function Hub.VisiblePages(group, activeKey)
    local pages, simple = {}, Simple()
    for _, page in ipairs(group.pages) do
        if not (simple and page.advanced) or page.key == activeKey then pages[#pages + 1] = page end
    end
    return pages
end
function Hub.LayoutNavigation(activeKey)
    if not Hub.root then return end
    local row, bottom = 0, 0
    for index = #Hub.groups, 1, -1 do
        local group = Hub.groups[index]
        local button = Hub.root.navigation[group.key]
        if button and group.bottom then
            button:ClearAllPoints() button:SetPoint("BOTTOMLEFT", 10, BOTTOM_NAV + bottom * NAV_STEP)
            bottom = bottom + 1
        end
    end
    for _, group in ipairs(Hub.groups) do
        local button = Hub.root.navigation[group.key]
        local visible = button ~= nil and #Hub.VisiblePages(group, activeKey) > 0
        if button then button:SetShown(visible) end
        if visible and not group.bottom then
            button:ClearAllPoints() button:SetPoint("TOPLEFT", 10, -NAV_TOP - row * NAV_STEP)
            row = row + 1
        end
    end
end
local function FindPage(frame)
    if frame.hubPage then return frame.hubPage end
    if frame.hubTitle == L.AccessRouteEditor then return "access" end
    for _, group in ipairs(Hub.groups) do
        for _, page in ipairs(group.pages) do if frame.hubTitle == page.title then return page.key end end
    end
end
function Hub.Resize()
    local frame, root = Hub.active, Hub.root
    if not (frame and root) then return end
    local left, top, ratio
    if root:IsShown() and root.GetLeft and root.GetTop then
        left, top = root:GetLeft(), root:GetTop()
        local parentScale = UIParent.GetEffectiveScale and UIParent:GetEffectiveScale() or 1
        ratio = (root.GetEffectiveScale and root:GetEffectiveScale() or 1) / parentScale
        if left and top then left, top = left * ratio, top * ratio end
    end
    local width, height = CONTENT_WIDTH + SIDEBAR + 30, math.max(MIN_HEIGHT, frame:GetHeight() + 46)
    root:SetSize(width, height)
    local availableWidth = UIParent and UIParent.GetWidth and UIParent:GetWidth() or 1024
    local availableHeight = UIParent and UIParent.GetHeight and UIParent:GetHeight() or 768
    if availableWidth > 0 and availableHeight > 0 and root.SetScale then
        root:SetScale(math.max(.4, math.min(Hub.Scale(), (availableWidth - 32) / width, (availableHeight - 32) / height)))
    end
    if left and top then
        local parentScale = UIParent.GetEffectiveScale and UIParent:GetEffectiveScale() or 1
        local nextRatio = (root.GetEffectiveScale and root:GetEffectiveScale() or 1) / parentScale
        root:ClearAllPoints() root:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left / nextRatio, top / nextRatio)
    end
end
-- Size of the main window chosen by the player (setting hubScale, 70-130 %).
function Hub.Scale()
    local store = Hub.options and Hub.options.settings
    local value = store and tonumber(store.hubScale) or 100
    return math.max(.7, math.min(1.3, value / 100))
end
-- Ctrl + mouse wheel over the sidebar changes the window size in 10 % steps.
function Hub.StepScale(delta)
    local store = Hub.options and Hub.options.settings
    if not store then return end
    local value = math.max(70, math.min(130, (tonumber(store.hubScale) or 100) + (delta > 0 and 10 or -10)))
    local control
    for _, entry in ipairs(addon.SettingsController and addon.SettingsController.catalog or {}) do
        if entry.key == "hubScale" then control = entry.control end
    end
    if control and control.SetValue then control:SetValue(value) else store.hubScale = value end
    Hub.Resize()
end
-- Search from the sidebar field: shows the results page for the query.
function Hub.Search(query)
    Hub.searchQuery = query
    if query and #query >= 2 then Hub.Open("search") end
end
-- Count shown on a sidebar group (nil or 0 hides it).
function Hub.SetBadge(groupKey, count)
    Hub.badges = Hub.badges or {}
    Hub.badges[groupKey] = count and count > 0 and tostring(count) or ""
    local button = Hub.root and Hub.root.navigation and Hub.root.navigation[groupKey]
    if button and button.badge then button.badge:SetText(Hub.badges[groupKey]) end
end
function Hub.PaintNavigation()
    if not Hub.root or not Hub.pages[Hub.key] then return end
    local selectedGroup = Hub.pages[Hub.key].group.key
    for key, button in pairs(Hub.root.navigation) do button:SetSelected(key == selectedGroup) end
end
local function EnsureRoot()
    if Hub.root then return end
    local root = CreateFrame("Frame", "ForeverQuestNavigatorTools", UIParent, "BackdropTemplate")
    Hub.root = root root:Hide()
    root:SetPoint("CENTER") root:SetFrameStrata("DIALOG") root:SetClampedToScreen(true)
    root:SetMovable(true) root:EnableMouse(true) root:RegisterForDrag("LeftButton")
    root:SetScript("OnDragStart", root.StartMoving)
    root:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local store = Hub.options and Hub.options.settings
        if store and self.GetLeft and self.GetTop then store.hubX, store.hubY = self:GetLeft(), self:GetTop() end
    end)
    local store = Hub.options and Hub.options.settings
    if store and store.hubX and store.hubY then
        root:ClearAllPoints() root:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", store.hubX, store.hubY)
    end
    root:SetBackdrop({bgFile = "Interface/Buttons/WHITE8X8", edgeFile = "Interface/Buttons/WHITE8X8", edgeSize = 1})
    addon.UI.Theme.WatchFrame(root)
    -- Sidebar: a slightly raised strip with a hairline to the page.
    root.sidebar = root:CreateTexture(nil, "BACKGROUND", nil, 1)
    root.sidebar:SetPoint("TOPLEFT", 1, -1) root.sidebar:SetPoint("BOTTOMLEFT", 1, 1) root.sidebar:SetWidth(SIDEBAR - 1)
    addon.UI.Theme.Bind(root.sidebar, "surface", .7)
    root.sidebarLine = addon.UI.Kit.Divider(root)
    root.sidebarLine:SetWidth(1) root.sidebarLine:SetPoint("TOPLEFT", SIDEBAR, -1) root.sidebarLine:SetPoint("BOTTOMLEFT", SIDEBAR, 1)
    root.logo = root:CreateTexture(nil, "ARTWORK")
    root.logo:SetSize(18, 18) root.logo:SetPoint("TOPLEFT", 14, -13)
    root.logo:SetTexture("Interface\\AddOns\\ForeverQuestNavigator\\Media\\icon")
    root.heading = addon.UI.CreateLabel(root, "GameFontNormal")
    root.heading:SetPoint("LEFT", root.logo, "RIGHT", 7, 0) root.heading:SetText("FQN")
    root.subheading = addon.UI.CreateLabel(root, "GameFontDisableSmall")
    root.subheading:SetPoint("TOPLEFT", 14, -36) root.subheading:SetText("Forever Quest Navigator")
    -- Title of the shown page above its content, with a hairline under it.
    root.pageTitle = addon.UI.CreateLabel(root, "GameFontNormal")
    root.pageTitle:SetPoint("TOPLEFT", SIDEBAR + 70, -12) root.pageTitle:SetPoint("TOPRIGHT", -48, -12)
    root.pageTitle:SetJustifyH("LEFT") root.pageTitle:SetMaxLines(1)
    root.pageLine = addon.UI.Kit.Divider(root)
    root.pageLine:SetPoint("TOPLEFT", SIDEBAR + 1, -31) root.pageLine:SetPoint("TOPRIGHT", -1, -31)
    root.close = addon.UI.CreateUtilityButton(root, "×", 28, function() root:Hide() end)
    root.close:SetPoint("TOPRIGHT", -10, -10)
    -- Back and forward like a browser: going back keeps the page for "forward".
    local function Restore(entry)
        Hub.restoring = true
        if entry.frame.hubTitle == L.QuestWorkspace then Hub.Open(entry.key)
        else Hub.Present(entry.frame, entry.key) if entry.frame.Refresh then entry.frame:Refresh() end end
        Hub.restoring = nil
    end
    root.back = addon.UI.CreateUtilityButton(root, "<", 24, function()
        local entry = table.remove(Hub.history)
        if entry then
            if Hub.active then Hub.forward[#Hub.forward + 1] = {frame = Hub.active, key = Hub.key} end
            Restore(entry)
        end
    end)
    root.back:SetPoint("TOPLEFT", SIDEBAR + 12, -8) root.back:SetSize(24, 20)
    if addon.UI.BindTooltip then addon.UI.BindTooltip(root.back, function() return L.HubBack end) end
    root.forward = addon.UI.CreateUtilityButton(root, ">", 24, function()
        local entry = table.remove(Hub.forward)
        if entry then
            if Hub.active then Hub.history[#Hub.history + 1] = {frame = Hub.active, key = Hub.key} end
            Restore(entry)
        end
    end)
    root.forward:SetPoint("LEFT", root.back, "RIGHT", 2, 0) root.forward:SetSize(24, 20)
    if addon.UI.BindTooltip then addon.UI.BindTooltip(root.forward, function() return L.HubForward end) end
    -- Search across quests, commands and settings.
    root.search = CreateFrame("EditBox", nil, root, "InputBoxTemplate")
    root.search:SetSize(SIDEBAR - 30, 20) root.search:SetPoint("TOPLEFT", 20, -56)
    if root.search.SetAutoFocus then root.search:SetAutoFocus(false) end
    if root.search.SetMaxLetters then root.search:SetMaxLetters(40) end
    root.search:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    root.search:SetScript("OnEnterPressed", function(self) self:ClearFocus() Hub.Search(self:GetText()) end)
    root.search:SetScript("OnTextChanged", function(self, user)
        root.searchHint:SetShown((self:GetText() or "") == "")
        if user then Hub.Search(self:GetText()) end
    end)
    root.searchHint = addon.UI.CreateLabel(root.search, "GameFontDisableSmall")
    root.searchHint:SetPoint("LEFT", 2, 0) root.searchHint:SetText(L.HubSearchHint)
    -- Level progress above the help text.
    if addon.UI.Kit.LevelBar then
        root.levelBar = addon.UI.Kit.LevelBar(root, SIDEBAR - 28)
        root.levelBar:SetPoint("BOTTOMLEFT", 14, 14)
    end
    -- Today's goal (/fqn goal or the session page) above the level bar.
    root.goal = addon.UI.CreateLabel(root, "GameFontHighlightSmall")
    root.goal:SetPoint("BOTTOMLEFT", 14, 46) root.goal:SetWidth(SIDEBAR - 24)
    root.goalTrack = root:CreateTexture(nil, "ARTWORK")
    root.goalTrack:SetPoint("BOTTOMLEFT", 14, 40) root.goalTrack:SetSize(SIDEBAR - 28, 3)
    addon.UI.Theme.Bind(root.goalTrack, "surface", 1)
    root.goalFill = root:CreateTexture(nil, "OVERLAY")
    root.goalFill:SetPoint("LEFT", root.goalTrack, "LEFT") root.goalFill:SetHeight(3)
    addon.UI.Theme.Bind(root.goalFill, "accent", 1)
    root.goal:SetJustifyH("LEFT") root.goal:SetMaxLines(2)
    function root:UpdateGoal()
        local text, progress
        if Hub.options and Hub.options.goal then text, progress = Hub.options.goal() end
        self.goal:SetText(text or "") self.goal:SetShown(text ~= nil)
        local fraction = type(progress) == "table" and type(progress.fraction) == "number" and progress.fraction or nil
        self.goalTrack:SetShown(fraction ~= nil) self.goalFill:SetShown(fraction ~= nil)
        if fraction then self.goalFill:SetWidth(math.max(1, (SIDEBAR - 28) * fraction)) end
    end
    root:EnableMouseWheel(true)
    root:SetScript("OnMouseWheel", function(_, delta)
        if IsControlKeyDown and IsControlKeyDown() then Hub.StepScale(delta) end
    end)
    root:SetScript("OnUpdate", function(self, elapsed)
        self.levelElapsed = (self.levelElapsed or 2) + (elapsed or 0)
        if self.levelElapsed >= 2 then
            self.levelElapsed = 0
            if self.levelBar then self.levelBar:Update() end
            self:UpdateGoal()
        end
    end)
    root.navigation = {}
    for index, group in ipairs(Hub.groups) do
        local key = group.key
        if group.hidden then -- reached through the search field only
        else
        local button = addon.UI.CreateUtilityButton(root, group.label, 140, function()
            local visible = Hub.VisiblePages(group)
            local target = Hub.lastPages and Hub.lastPages[key]
            local allowed = false
            for _, page in ipairs(visible) do if page.key == target then allowed = true end end
            Hub.Open(allowed and target or (visible[1] or group.pages[1]).key)
        end)
        button:SetPoint("TOPLEFT", 10, -NAV_TOP - (index - 1) * NAV_STEP) -- placed by LayoutNavigation
        button:SetSize(SIDEBAR - 20, 24)
        button.selection = button:CreateTexture(nil, "ARTWORK")
        button.selection:SetPoint("TOPLEFT") button.selection:SetPoint("BOTTOMLEFT") button.selection:SetWidth(2)
        addon.UI.Theme.Bind(button.selection, "accent", 1)
        addon.UI.Kit.NavItem(button, ICONS[key])
        -- Small count at the right end (e.g. unread notices on History).
        if addon.UI.CreateLabel then
            button.badge = addon.UI.CreateLabel(button, "GameFontHighlightSmall")
            button.badge:SetPoint("RIGHT", -8, 0)
            addon.UI.Theme.Bind(button.badge, "accent", nil, "text")
            button.badge:SetText(Hub.badges and Hub.badges[key] or "")
        end
        root.navigation[key] = button
        end
    end
    root.tabs = {}
    for index = 1, 8 do
        local button = addon.UI.CreateUtilityButton(root, "", 100, function() end)
        button.selection = button:CreateTexture(nil, "ARTWORK")
        button.selection:SetPoint("BOTTOMLEFT") button.selection:SetPoint("BOTTOMRIGHT") button.selection:SetHeight(2)
        addon.UI.Theme.Bind(button.selection, "accent", 1)
        if button.background then button.background:Hide() end
        for _, edge in ipairs(button.outline or {}) do edge:SetAlpha(0) end
        root.tabs[index] = button
    end
    -- A hairline between the main sections and the ones pinned to the bottom.
    root.bottomLine = addon.UI.Kit.Divider(root)
    root.bottomLine:SetPoint("BOTTOMLEFT", 12, BOTTOM_NAV + 2 * NAV_STEP + 4) root.bottomLine:SetWidth(SIDEBAR - 24)
    root:SetScript("OnHide", function()
        if addon.CoachMarks then addon.CoachMarks.HideAll() end
        Hub.coaching = nil
        if Hub.switching then return end
        Hub.switching = true if Hub.active then Hub.active:Hide() end Hub.switching = nil
    end)
    if type(UISpecialFrames) == "table" then table.insert(UISpecialFrames, "ForeverQuestNavigatorTools") end
end
function Hub.Open(key)
    if Demo() then print("FQN | " .. L.DemoReadOnly) return end
    local action = Hub.actions[key]
    if action then action() end
end
-- OnShow does not fire when a panel's parent is hidden. Explicit opens must
-- reveal the tool window first, including panels whose own shown flag is set.
function Hub.Show(frame, key)
    key = key or FindPage(frame)
    if Hub.ready and not frame.hubStandalone and Hub.pages[key] then
        Hub.Present(frame, key)
    else frame:Show() end
end
addon.UI.ShowUtilityPanel = Hub.Show
function Hub.Present(frame, key)
    if not Hub.ready or Hub.switching or frame.hubStandalone then return end
    key = key or FindPage(frame)
    local page = Hub.pages[key]
    if not page then return end
    if Demo() then frame:Hide() print("FQN | " .. L.DemoReadOnly) return end
    EnsureRoot()
    Hub.switching = true
    local previous = Hub.active
    if previous and (previous ~= frame or Hub.key ~= key) and not Hub.restoring then
        Hub.history[#Hub.history + 1] = {frame = previous, key = Hub.key}
        Hub.forward = {}
        if #Hub.history > 12 then table.remove(Hub.history, 1) end
    end
    if previous and previous ~= frame then previous:Hide() end
    Hub.active, Hub.key = frame, key
    Hub.lastPages = Hub.lastPages or {} Hub.lastPages[page.group.key] = key
    -- Remembered over /reload: /fqn tools opens the page you had open last.
    local remembered = Hub.options and Hub.options.settings
    if remembered and not page.group.hidden then remembered.hubPage = key end
    frame.hubPage, frame.embedded = key, true
    -- Embedded pages hide their own heading, so they start 24 px higher, right below the tabs.
    frame:SetParent(Hub.root) frame:ClearAllPoints()
    frame:SetPoint("TOPLEFT", 174 + math.max(0, math.floor((CONTENT_WIDTH - frame:GetWidth()) / 2)), -32)
    if frame.closeButton then frame.closeButton:Hide() end
    -- The tab already names the page; the panel's own heading would repeat it.
    if frame.heading then frame.heading:Hide() end
    frame:SetScript("OnDragStart", function() Hub.root:StartMoving() end)
    frame:SetScript("OnDragStop", function() Hub.root:StopMovingOrSizing() end)
    addon.UI.Theme.Frame(frame, 0)
    if frame.OnEmbedded then frame:OnEmbedded() end
    Hub.Resize()
    for groupKey, button in pairs(Hub.root.navigation) do
        button:SetSelected(groupKey == page.group.key)
    end
    Hub.LayoutNavigation(key)
    Hub.PaintNavigation()
    -- Hidden pages show no tabs; the page title names them.
    local pages = page.group.hidden and {page} or Hub.VisiblePages(page.group, key)
    local count = #pages
    local width = math.min(150, (CONTENT_WIDTH - 20 - (count - 1) * 6) / count)
    for index, button in ipairs(Hub.root.tabs) do
        local entry = pages[index]
        button:SetShown(entry ~= nil and count > 1)
        if entry then
            button:SetWidth(width) button:ClearAllPoints() button:SetPoint("TOPLEFT", SIDEBAR + 16 + (index - 1) * (width + 6), -38)
            button:SetText(entry.label) button.selection:SetShown(entry.key == key)
            if button.textLabel then button.textLabel:SetTextColor(addon.UI.Theme.Color(entry.key == key and "heading" or "muted")) end
            button:SetScript("OnClick", function() Hub.Open(entry.key) end)
        end
    end
    Hub.root.back:SetEnabled(#Hub.history > 0) Hub.root.back:SetAlpha(#Hub.history > 0 and 1 or .35)
    Hub.root.forward:SetEnabled(#Hub.forward > 0) Hub.root.forward:SetAlpha(#Hub.forward > 0 and 1 or .35)
    Hub.root.pageTitle:SetText(page.title or page.label)
    Hub.root:Show() frame:Show()
    if Hub.root.levelBar then Hub.root.levelBar:Update() end
    Hub.root:UpdateGoal()
    local store = Hub.options and Hub.options.settings
    if addon.CoachMarks and store and store.coachVersion ~= addon.CoachMarks.VERSION and not Hub.coaching then
        Hub.coaching = true
        addon.CoachMarks.Show({
            {anchor = Hub.root.navigation.atlas, text = L.CoachZones},
            {anchor = Hub.root.search, text = L.CoachSearch},
            {anchor = Hub.root.navigation.help, text = L.CoachKey},
        }, function() store.coachVersion = addon.CoachMarks.VERSION end)
    end
    -- A short fade when switching pages; going back restores instantly.
    if not Hub.restoring and addon.UI.Kit.FadeIn and previous ~= frame then addon.UI.Kit.FadeIn(frame, .15) end
    Hub.switching = nil
end
function Hub.Attach(frame, title)
    frame.hubTitle = title
    frame:HookScript("OnShow", function(self) Hub.Present(self) end)
    frame:HookScript("OnHide", function(self)
        if Hub.active == self and not Hub.switching and Hub.root then Hub.root:Hide() end
    end)
    frame:HookScript("OnSizeChanged", function(self) if Hub.active == self and not Hub.switching then Hub.Resize() end end)
end
function Hub.Hide() if Hub.root then Hub.root:Hide() end end

local help
-- Help in one page: overview, what is new in this version, commands, and the tools.
function addon.ShowUXHelp(actions)
    local Kit = addon.UI.Kit
    if not help then
        help = addon.UI.CreateUtilityPanel(600, 470, L.HubHelpTitle)
        help.hubPage = "help"
        help.body = addon.UI.CreateLabel(help, "GameFontHighlightSmall")
        help.body:SetPoint("TOPLEFT", 18, -50) help.body:SetPoint("TOPRIGHT", -18, -50)
        help.body:SetJustifyH("LEFT") help.body:SetMaxLines(30) help.body:SetText(L.HubHelpBody .. "\n\n" .. L.HubNavigationHelp .. "\n" .. L.HubScaleHint)
        help.newsSection = Kit.Section(help) help.newsSection:SetWidth(564)
        help.news = addon.UI.CreateLabel(help, "GameFontHighlightSmall")
        help.news:SetWidth(560) help.news:SetJustifyH("LEFT") help.news:SetMaxLines(8)
        help.commandsSection = Kit.Section(help) help.commandsSection:SetWidth(564) help.commandsSection:Set(L.HubCommands)
        help.commandsText = addon.UI.CreateLabel(help, "GameFontHighlightSmall")
        help.commandsText:SetWidth(560) help.commandsText:SetJustifyH("LEFT") help.commandsText:SetMaxLines(3)
        help.commandsText:SetText(L.HelpCommandsIntro)
        help.report = addon.UI.CreateUtilityButton(help, L.ProblemReportTitle, 178, function() help.actions.problem() end)
        help.report:SetPoint("BOTTOMLEFT", 18, 52)
        help.diagnostic = addon.UI.CreateUtilityButton(help, L.DebugTitle, 178, function() help.actions.diagnostic() end)
        help.diagnostic:SetPoint("BOTTOM", 0, 52)
        help.commands = addon.UI.CreateUtilityButton(help, L.HelpAllCommands, 178, function()
            if help.actions.commands then help.actions.commands() end
        end)
        help.commands:SetPoint("BOTTOMRIGHT", -18, 52)
        help.guide = Kit.Button(help, L.Introduction, 270, function() help.actions.guide() end, "primary")
        help.guide:SetPoint("BOTTOMLEFT", 18, 18)
        help.updates = addon.UI.CreateUtilityButton(help, L.HelpAllNews, 270, function() help.actions.updates() end)
        help.updates:SetPoint("BOTTOMRIGHT", -18, 18)
    end
    help.actions = actions
    -- Latest version notes in the player's language.
    local latest = addon.ReleaseNotes and addon.ReleaseNotes.history and addon.ReleaseNotes.history[1]
    local language = L.LanguageCode
    help.newsSection:Set(latest and L.HelpNews:format(latest.version) or L.WhatsNew)
    help.news:SetText(latest and (latest[language] or latest.en) or "")
    local y = 50 + help.body:GetStringHeight() + 12
    help.newsSection:ClearAllPoints() help.newsSection:SetPoint("TOPLEFT", 18, -y)
    y = y + Kit.SECTION_HEIGHT + 4
    help.news:ClearAllPoints() help.news:SetPoint("TOPLEFT", 20, -y)
    y = y + help.news:GetStringHeight() + 12
    help.commandsSection:ClearAllPoints() help.commandsSection:SetPoint("TOPLEFT", 18, -y)
    y = y + Kit.SECTION_HEIGHT + 4
    help.commandsText:ClearAllPoints() help.commandsText:SetPoint("TOPLEFT", 20, -y)
    y = y + help.commandsText:GetStringHeight() + 96
    help:SetHeight(math.max(470, y)) Hub.Show(help)
end
