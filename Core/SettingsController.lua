local _, addon = ...
local L = addon.L
addon.SettingsController = {}
-- Categories of the settings page in menu order ("basic" = the essentials); see CATEGORY below.
addon.SettingsCategoryOrder = {"basic", "general", "window", "way", "advice", "hints", "group", "look"}

function addon.SettingsController.Register(context)
    local settings = context.settings
    addon.SettingsController.settings = settings
    local ShowSession = context.ShowSession
    local ShowAccessManager = context.ShowAccessManager
    local ShowNotepad = context.ShowNotepad
    local UpdateQuestieTicker = context.UpdateQuestieTicker
    local ScheduleRefresh = context.ScheduleRefresh
    local SetDisplayMode = context.SetDisplayMode
    local UpdateDirectionTicker = context.UpdateDirectionTicker
    local RestoreAvoidedObjectives = context.RestoreAvoidedObjectives
    local ShowDiagnostics = context.ShowDiagnostics
    local DEFAULT_OPACITY = context.DEFAULT_OPACITY
    local DEFAULT_OFFER_RADIUS = context.DEFAULT_OFFER_RADIUS
    local MAX_OFFER_RADIUS = context.MAX_OFFER_RADIUS
    local catalog, byControl = {}, {}
    local currentSection
    addon.SettingsController.catalog = catalog
    -- Essentials shown first; search and "Show all settings" reach every other option.
    local basic = { simpleNavigator = true, opacityPercent = true, fontPercent = true, toastNotices = true,
        showQuestieOffers = true, showTargetMarks = true, language = true, theme = true, zoneAdvice = true,
        groupSync = true, showDirectionArrow = true, detailMode = true, hintBudget = true, nextStep = true }
    -- Category of each setting on the settings page and in the game's Options (subcategories).
    -- Unlisted settings go to "general"; the order is addon.SettingsCategoryOrder.
    local CATEGORY = {
        language = "general", showUpdateNotes = "general", rememberNavigation = "general", toastNotices = "general",
        minimapStatus = "general", questSounds = "general", simpleNavigator = "general",
        detailMode = "window", navigatorView = "window", trackerWidth = "window", trackerMaxHeight = "window",
        opacityPercent = "window", fontPercent = "window", acceptedRows = "window", offerRows = "window",
        allowTrackerResize = "window", lockTrackerPosition = "window", compactBar = "window", adaptiveLayout = "window",
        autoFade = "window", compactWhileMounted = "window", collapseQuestieTracker = "window", showQuestXP = "window",
        iconLabels = "window", allGoals = "window", showQuestRewards = "window", showRewardComparison = "window",
        difficultyWords = "window",
        showDirectionArrow = "way", showScreenArrow = "way", minimapArrow = "way", lockNavigationPosition = "way",
        showRouteMarkers = "way", showRouteLine = "way", showTravelTime = "way", showArrivalTime = "way",
        quietNavigation = "way", quietInstances = "way", showTravelPreparation = "way",
        showLevelHints = "advice", zoneAdvice = "advice", repeatablePolicy = "advice", safeRouteOrder = "advice",
        showQuestieOffers = "advice", questieOfferRadius = "advice", useQuestieKillLocations = "advice",
        bagWarning = "hints", leftoverItems = "hints", hearthHint = "hints", suppliesHint = "hints", cleanupHint = "hints",
        logSpaceHint = "hints", upgradeHint = "hints", classQuestHint = "hints", naviFlights = "way", naviHearth = "way",
        spawnMemory = "way", arrowStyle = "way", arrowColors = "way", busyCamps = "advice", bindHint = "hints",
        gatheringHint = "hints", groupWaitHint = "group", edgeBar = "window", quietCombatView = "window",
        quietRideView = "window", quietFlightView = "window", quietInstanceView = "window",
        groupQuestHints = "group", groupSync = "group", showTargetMarks = "group", nameplateMarks = "group",
        theme = "look", accentColor = "look", hubScale = "look", highContrast = "look", colorblindColors = "look",
        reducedColors = "look", largeControls = "look", colorPalette = "look",
        learnedWays = "way", minimapTrail = "way", routeDanger = "way", deathSpots = "way", voiceNavigation = "way", ringView = "window", flashOnAttack = "hints", cityVisit = "hints", bankItems = "hints", paceHints = "advice", altRoute = "advice", chainChapters = "advice", journal = "hints", zoneMastery = "hints", groupReady = "group", hardAloneHint = "group", guildKnowledge = "group",
        situationStage = "window", microFeedback = "window", zenMode = "window", zoneColors = "look", mapPlan = "way", tooltipHints = "hints", logBadges = "hints", greyItems = "hints", groupPing = "group", mapClicks = "way", sessionHeat = "advice", resumeHint = "hints", timedQuests = "hints", learnGivers = "advice", dailyChallenge = "hints",
        hintBudget = "general", questBundles = "advice", returnPlanner = "advice", departureSupplies = "hints", bagForecast = "hints",
        groupNeed = "group", navigatorWheel = "window", hoverDetails = "window", progressRing = "way", newsTour = "general", levelPace = "advice", nextStep = "advice", lookahead = "advice", groupMatch = "group", followLeader = "group",
        smartKeyQuests = "way", focusMode = "window",
        safetyNet = "advice", carefulMode = "advice", preflight = "hints", chapters = "hints", records = "hints", guildRace = "group", questStartItems = "hints", failedQuests = "hints", gathering = "hints", dungeonRuns = "hints", goldRate = "advice", ghostGuide = "advice", deathRecap = "advice", classCheck = "advice", mailHint = "advice", autoSellGrey = "advice", autoRepair = "advice", rewardValue = "advice", questSummary = "advice", streamerBar = "window", brokerFeed = "window", endgame = "advice", wayCommand = "way", tomtomBridge = "way",
        splits = "advice", levelCard = "advice", levelPhoto = "advice", safeLevels = "advice", learnPaths = "way", ghostPath = "way", breakHint = "advice", mountPlan = "advice", dailyTip = "advice",
    }
    addon.SettingsController.CATEGORY = CATEGORY
    local Owner -- category or subcategory of the game's Options for a setting (set below)
    local logicKeys = {repeatablePolicy=true, showQuestieOffers=true, questieOfferRadius=true, useQuestieKillLocations=true,
        rememberNavigation=true}
    local ranges = { questieOfferRadius = {50, MAX_OFFER_RADIUS, 50}, opacityPercent = {0, 100, 5},
        fontPercent = {80, 140, 10}, acceptedRows = {2, 5, 1}, offerRows = {2, 5, 1},
        trackerMaxHeight = {360, 1000, 20}, trackerWidth = {330, 640, 10}, hubScale = {70, 130, 10} }
    local function RegisterSetting(owner, variable, key, db, kind, name, default)
        owner = Owner and Owner(key) or owner
        local control = Settings.RegisterAddOnSetting(owner, variable, key, db, kind, name, default)
        local entry = { key = key, name = name, control = control, basic = basic[key], section = currentSection,
            category = CATEGORY[key] or "general", owner = owner,
            effect = logicKeys[key] and "logic" or "view",
            kind = kind == Settings.VarType.Boolean and "boolean" or kind }
        if key == "language" then
            entry.choices = {"auto"}
            for _, language in ipairs(addon.Languages) do
                if addon.LanguageAvailable(language.code) then entry.choices[#entry.choices + 1] = language.code end
            end
        end
        if key == "detailMode" then entry.choices = {"detailed", "compact"} end
        if key == "navigatorView" then entry.choices = {"goal", "all"} end
        if key == "theme" then entry.choices = {"graphite", "parchment", "midnight"} end
        if key == "repeatablePolicy" then entry.choices = {"level", "show", "hide"} end
        local range = ranges[key]
        if range then entry.minimum, entry.maximum, entry.step = unpack(range) end
        catalog[#catalog + 1], byControl[control] = entry, entry
        return control
    end
    local function Checkbox(owner, control, help)
        byControl[control].help = help
        return Settings.CreateCheckbox(byControl[control].owner or owner, control, help)
    end
    local function Slider(owner, control, options, help)
        byControl[control].help = help
        return Settings.CreateSlider(byControl[control].owner or owner, control, options, help)
    end
    local function Dropdown(owner, control, options, help)
        byControl[control].help = help
        return Settings.CreateDropdown(byControl[control].owner or owner, control, options, help)
    end
    local category = Settings.RegisterVerticalLayoutCategory("Forever Quest Navigator")
    -- The game's Options show the same categories as the settings page: "general" on the main
    -- page, the others as subcategories (standard controls only, see below).
    local subcategories = {}
    if Settings.RegisterVerticalLayoutSubcategory then
        for _, id in ipairs(addon.SettingsCategoryOrder or {}) do
            if id ~= "basic" and id ~= "general" then
                subcategories[id] = Settings.RegisterVerticalLayoutSubcategory(category, L["SettingsCat_" .. id])
            end
        end
    end
    Owner = function(key) return subcategories[CATEGORY[key] or "general"] or category end
    -- Only standard controls go into the game's Options. Custom entries (section headers, buttons)
    -- were evaluated by the Options search with FQN's taint and made WoW block IsUserOAuthed()
    -- ("ADDON_ACTION_FORBIDDEN"). Their actions stay available in /fqn tools and as commands.
    local function Section(name) currentSection = name end
    addon.SettingsActions = addon.SettingsActions or {}
    local function Action(key, action) addon.SettingsActions[key] = action end
    Section(L.SettingsGeneral)
    local simple = RegisterSetting(category, "FOREVERQUESTNAVIGATOR_SIMPLE", "simpleNavigator", settings,
        Settings.VarType.Boolean, L.JourneySimple, false)
    simple:SetValueChangedCallback(ScheduleRefresh)
    Checkbox(category, simple, L.JourneySimpleHelp)
    local groupHints = RegisterSetting(category, "FOREVERQUESTNAVIGATOR_GROUP_HINTS", "groupQuestHints", settings,
        Settings.VarType.Boolean, L.AdventureGroupOn, false)
    groupHints:SetValueChangedCallback(ScheduleRefresh)
    Checkbox(category, groupHints, L.AdventureGroupHelp)
    local groupSync = RegisterSetting(category, "FOREVERQUESTNAVIGATOR_GROUP_SYNC", "groupSync", settings,
        Settings.VarType.Boolean, L.GroupSync, true)
    groupSync:SetValueChangedCallback(function(_, value)
        if not value then addon.GroupSync.Reset() else addon.GroupSync.MarkDirty() if addon.SyncGroup then addon.SyncGroup() end end
        ScheduleRefresh()
    end)
    Checkbox(category, groupSync, L.GroupSyncHelp)
    local difficultyWords = RegisterSetting(category, "FOREVERQUESTNAVIGATOR_DIFFICULTY_WORDS", "difficultyWords", settings,
        Settings.VarType.Boolean, L.AdventureDifficultyWords, true)
    difficultyWords:SetValueChangedCallback(ScheduleRefresh)
    Checkbox(category, difficultyWords, L.AdventureDifficultyHelp)
    local repeatables = RegisterSetting(category, "FOREVERQUESTNAVIGATOR_REPEATABLES", "repeatablePolicy", settings,
        Settings.VarType.String, L.RepeatablePolicy, "show")
    local repeatOptions = Settings.CreateControlTextContainer()
    for _, key in ipairs({"level", "show", "hide"}) do repeatOptions:Add(key, L["RepeatablePolicy_" .. key]) end
    repeatables:SetValueChangedCallback(ScheduleRefresh)
    Dropdown(category, repeatables, function() return repeatOptions:GetData() end, L.RepeatablePolicyHelp)
    local remember = RegisterSetting(category, "FOREVERQUESTNAVIGATOR_REMEMBER_NAVIGATION", "rememberNavigation", settings,
        Settings.VarType.Boolean, L.RememberNavigation, true)
    remember:SetValueChangedCallback(function() addon.ForgetRememberedNavigation() end)
    Checkbox(category, remember, L.RememberNavigationHelp)
    local language = RegisterSetting(category, "FOREVERQUESTNAVIGATOR_LANGUAGE",
        "language", settings, Settings.VarType.String, L.Language, "auto")
    local languageOptions = Settings.CreateControlTextContainer()
    languageOptions:Add("auto", L.LanguageAutomatic)
    for _, entry in ipairs(addon.Languages) do
        if addon.LanguageAvailable(entry.code) then languageOptions:Add(entry.code, entry.name) end
    end
    language:SetValueChangedCallback(function() print(L.LanguageReload) end)
    Dropdown(category, language, function() return languageOptions:GetData() end, L.LanguageHelp)
    local updates = RegisterSetting(category, "FOREVERQUESTNAVIGATOR_UPDATE_NOTES", "showUpdateNotes", settings,
        Settings.VarType.Boolean, L.ShowUpdateNotes, true)
    Checkbox(category, updates, L.ShowUpdateNotesHelp)
    local function RefreshQuestieSettings()
        UpdateQuestieTicker()
        ScheduleRefresh()
    end
    Section(L.SettingsRecommendations)
    local levelHints = RegisterSetting(category, "FOREVERQUESTNAVIGATOR_LEVEL_HINTS", "showLevelHints", settings,
        Settings.VarType.Boolean, L.ShowLevelHints, true)
    levelHints:SetValueChangedCallback(function() if not settings.showLevelHints then addon.HideLevelNotice() end ScheduleRefresh() end)
    Checkbox(category, levelHints, L.LevelBetterHelp)
    local killLocations = RegisterSetting(category, "FOREVERQUESTNAVIGATOR_QUESTIE_KILL_LOCATIONS",
        "useQuestieKillLocations", settings, Settings.VarType.Boolean, L.KillLocations, true)
    killLocations:SetValueChangedCallback(RefreshQuestieSettings)
    Checkbox(category, killLocations,
        L.KillLocationsHelp)

    local nearbyOffers = RegisterSetting(category, "FOREVERQUESTNAVIGATOR_QUESTIE_NEARBY_OFFERS",
        "showQuestieOffers", settings, Settings.VarType.Boolean, L.Offers, true)
    nearbyOffers:SetValueChangedCallback(RefreshQuestieSettings)
    Checkbox(category, nearbyOffers,
        L.OffersHelp)

    local radius = RegisterSetting(category, "FOREVERQUESTNAVIGATOR_QUESTIE_OFFER_RADIUS",
        "questieOfferRadius", settings, Settings.VarType.Number, L.OfferRadius, DEFAULT_OFFER_RADIUS)
    local radiusOptions = Settings.CreateSliderOptions(50, MAX_OFFER_RADIUS, 50)
    radiusOptions:SetLabelFormatter(MinimalSliderWithSteppersMixin.Label.Right, function(value)
        return ("%.0f yd"):format(value)
    end)
    radius:SetValueChangedCallback(ScheduleRefresh)
    Slider(category, radius, radiusOptions, L.OfferRadiusHelp)

    Section(L.SettingsNavigation)
    local travelTime = RegisterSetting(category, "FOREVERQUESTNAVIGATOR_TRAVEL_TIME", "showTravelTime", settings,
        Settings.VarType.Boolean, L.ShowTravelTime, true)
    travelTime:SetValueChangedCallback(ScheduleRefresh)
    Checkbox(category, travelTime, L.ShowTravelTimeHelp)
    local routeMarkers = RegisterSetting(category, "FOREVERQUESTNAVIGATOR_ROUTE_MARKERS",
        "showRouteMarkers", settings, Settings.VarType.Boolean, L.RouteMarkers, true)
    routeMarkers:SetValueChangedCallback(context.UpdateMapMarker)
    Checkbox(category, routeMarkers, L.RouteMarkersHelp)
    local minimapArrow = RegisterSetting(category, "FOREVERQUESTNAVIGATOR_MINIMAP_ARROW",
        "minimapArrow", settings, Settings.VarType.Boolean, L.MinimapArrow, false)
    minimapArrow:SetValueChangedCallback(function() context.UpdateDirectionTicker() end)
    Checkbox(category, minimapArrow, L.MinimapArrowHelp)
    local routeLine = RegisterSetting(category, "FOREVERQUESTNAVIGATOR_ROUTE_LINE",
        "showRouteLine", settings, Settings.VarType.Boolean, L.RouteLine, true)
    routeLine:SetValueChangedCallback(function(_, value)
        addon.CanvasMarkers.showLine = value ~= false
        context.UpdateMapMarker()
    end)
    Checkbox(category, routeLine, L.RouteLineHelp)
    function addon.ToggleRouteLine() routeLine:SetValue(not (settings.showRouteLine ~= false)) end
    local quiet = RegisterSetting(category, "FOREVERQUESTNAVIGATOR_QUIET_NAVIGATION",
        "quietNavigation", settings, Settings.VarType.Boolean, L.QuietNavigation, true)
    quiet:SetValueChangedCallback(function() UpdateDirectionTicker() ScheduleRefresh() end)
    Checkbox(category, quiet, L.QuietNavigationHelp)
    local quietInstances = RegisterSetting(category, "FOREVERQUESTNAVIGATOR_QUIET_INSTANCES",
        "quietInstances", settings, Settings.VarType.Boolean, L.QuietInstances, true)
    quietInstances:SetValueChangedCallback(function() ScheduleRefresh() end)
    Checkbox(category, quietInstances, L.QuietInstancesHelp)
    local preparation = RegisterSetting(category, "FOREVERQUESTNAVIGATOR_TRAVEL_PREPARATION",
        "showTravelPreparation", settings, Settings.VarType.Boolean, L.TravelPreparation, true)
    preparation:SetValueChangedCallback(ScheduleRefresh)
    Checkbox(category, preparation, L.TravelPreparationHelp)
    local direction = RegisterSetting(category, "FOREVERQUESTNAVIGATOR_SHOW_DIRECTION_ARROW",
        "showDirectionArrow", settings, Settings.VarType.Boolean, L.DirectionArrow, true)
    direction:SetValueChangedCallback(function()
        if not settings.showDirectionArrow and settings.displayMode == "arrow" then
            SetDisplayMode("full")
        else
            UpdateDirectionTicker()
        end
    end)
    Checkbox(category, direction, L.DirectionArrowHelp)

    local screenArrow = RegisterSetting(category, "FOREVERQUESTNAVIGATOR_SHOW_SCREEN_ARROW",
        "showScreenArrow", settings, Settings.VarType.Boolean, L.ScreenArrow, true)
    screenArrow:SetValueChangedCallback(UpdateDirectionTicker)
    Checkbox(category, screenArrow, L.ScreenArrowHelp)
    local lockNavigation = RegisterSetting(category, "FOREVERQUESTNAVIGATOR_LOCK_NAVIGATION_POSITION",
        "lockNavigationPosition", settings, Settings.VarType.Boolean, L.LockNavigationPosition, false)
    Checkbox(category, lockNavigation, L.LockNavigationPositionHelp)
    Action("restoreObjectives", RestoreAvoidedObjectives)

    Section(L.SettingsAppearance)
    local function AppearanceChanged()
        addon.UI.Theme.Apply(settings.highContrast, settings.theme, settings.reducedColors)
        context.getTracker():UpdateOpacity()
        context.getTracker():UpdateListSettings()
        addon.RefreshAppearancePreview()
        ScheduleRefresh()
    end
    local theme = RegisterSetting(category, "FOREVERQUESTNAVIGATOR_THEME", "theme", settings,
        Settings.VarType.String, L.Design, "graphite")
    local themeOptions = Settings.CreateControlTextContainer()
    for _, key in ipairs({"graphite", "parchment", "midnight"}) do themeOptions:Add(key, addon.UI.Theme.Swatch(key) .. " " .. L["Design_" .. key]) end
    theme:SetValueChangedCallback(AppearanceChanged)
    Dropdown(category, theme, function() return themeOptions:GetData() end, L.DesignHelp)
    -- Size of the main window (also Ctrl + mouse wheel over its sidebar).
    local hubScale = RegisterSetting(category, "FOREVERQUESTNAVIGATOR_HUB_SCALE", "hubScale", settings,
        Settings.VarType.Number, L.HubScale, 100)
    local hubScaleOptions = Settings.CreateSliderOptions(70, 130, 10)
    hubScaleOptions:SetLabelFormatter(MinimalSliderWithSteppersMixin.Label.Right, function(value) return ("%.0f%%"):format(value) end)
    hubScale:SetValueChangedCallback(function() if addon.UI.ToolHub and addon.UI.ToolHub.Resize then addon.UI.ToolHub.Resize() end end)
    Slider(category, hubScale, hubScaleOptions, L.HubScaleHelp)
    -- Event notices as cards at the top of the screen or as chat lines.
    -- Fade the navigator in cities, inns and on flights; the mouse brings it back.
    local questieTracker = RegisterSetting(category, "FOREVERQUESTNAVIGATOR_COLLAPSE_QUESTIE", "collapseQuestieTracker", settings,
        Settings.VarType.Boolean, L.CollapseQuestieTracker, false)
    questieTracker:SetValueChangedCallback(function() if addon.Integrations then addon.Integrations.SyncQuestieTracker() end end)
    Checkbox(category, questieTracker, L.CollapseQuestieTrackerHelp)
    local fade = RegisterSetting(category, "FOREVERQUESTNAVIGATOR_AUTO_FADE", "autoFade", settings,
        Settings.VarType.Boolean, L.AutoFade, false)
    Checkbox(category, fade, L.AutoFadeHelp)
    -- Comfort: riding view, arrival time, bag and hearth hints, leftover quest items.
    local mounted = RegisterSetting(category, "FOREVERQUESTNAVIGATOR_COMPACT_MOUNTED", "compactWhileMounted", settings,
        Settings.VarType.Boolean, L.CompactWhileMounted, true)
    Checkbox(category, mounted, L.CompactWhileMountedHelp)
    local arrival = RegisterSetting(category, "FOREVERQUESTNAVIGATOR_ARRIVAL_TIME", "showArrivalTime", settings,
        Settings.VarType.Boolean, L.ShowArrivalTime, true)
    Checkbox(category, arrival, L.ShowArrivalTimeHelp)
    local bags = RegisterSetting(category, "FOREVERQUESTNAVIGATOR_BAG_WARNING", "bagWarning", settings,
        Settings.VarType.Boolean, L.BagWarning, true)
    Checkbox(category, bags, L.BagWarningHelp)
    local leftovers = RegisterSetting(category, "FOREVERQUESTNAVIGATOR_LEFTOVER_ITEMS", "leftoverItems", settings,
        Settings.VarType.Boolean, L.LeftoverItemsSetting, true)
    Checkbox(category, leftovers, L.LeftoverItemsHelp)
    local hearthHint = RegisterSetting(category, "FOREVERQUESTNAVIGATOR_HEARTH_HINT", "hearthHint", settings,
        Settings.VarType.Boolean, L.HearthHintSetting, true)
    Checkbox(category, hearthHint, L.HearthHintHelp)
    local supplies = RegisterSetting(category, "FOREVERQUESTNAVIGATOR_SUPPLIES_HINT", "suppliesHint", settings,
        Settings.VarType.Boolean, L.SuppliesHint, true)
    Checkbox(category, supplies, L.SuppliesHintHelp)
    local safeOrder = RegisterSetting(category, "FOREVERQUESTNAVIGATOR_SAFE_ORDER", "safeRouteOrder", settings,
        Settings.VarType.Boolean, L.SafeRouteOrder, false)
    Checkbox(category, safeOrder, L.SafeRouteOrderHelp)
    local zoneAdvice = RegisterSetting(category, "FOREVERQUESTNAVIGATOR_ZONE_ADVICE", "zoneAdvice", settings,
        Settings.VarType.Boolean, L.ZoneAdviceSetting, true)
    zoneAdvice:SetValueChangedCallback(ScheduleRefresh)
    Checkbox(category, zoneAdvice, L.ZoneAdviceSettingHelp)
    local cleanup = RegisterSetting(category, "FOREVERQUESTNAVIGATOR_CLEANUP_HINT", "cleanupHint", settings,
        Settings.VarType.Boolean, L.CleanupHint, true)
    Checkbox(category, cleanup, L.CleanupHintHelp)
    local logSpace = RegisterSetting(category, "FOREVERQUESTNAVIGATOR_LOG_SPACE_HINT", "logSpaceHint", settings,
        Settings.VarType.Boolean, L.LogSpaceHint, true)
    Checkbox(category, logSpace, L.LogSpaceHintHelp)
    local upgrade = RegisterSetting(category, "FOREVERQUESTNAVIGATOR_UPGRADE_HINT", "upgradeHint", settings,
        Settings.VarType.Boolean, L.UpgradeHint, true)
    Checkbox(category, upgrade, L.UpgradeHintHelp)
    local classQuests = RegisterSetting(category, "FOREVERQUESTNAVIGATOR_CLASS_QUEST_HINT", "classQuestHint", settings,
        Settings.VarType.Boolean, L.ClassQuestHint, true)
    Checkbox(category, classQuests, L.ClassQuestHintHelp)
    local naviFlights = RegisterSetting(category, "FOREVERQUESTNAVIGATOR_NAVI_FLIGHTS", "naviFlights", settings,
        Settings.VarType.Boolean, L.NaviFlights, true)
    naviFlights:SetValueChangedCallback(ScheduleRefresh)
    Checkbox(category, naviFlights, L.NaviFlightsHelp)
    local naviHearth = RegisterSetting(category, "FOREVERQUESTNAVIGATOR_NAVI_HEARTH", "naviHearth", settings,
        Settings.VarType.Boolean, L.NaviHearthSetting, true)
    Checkbox(category, naviHearth, L.NaviHearthSettingHelp)
    -- Field notes (Core/NavigatorField.lua): each one can be switched off.
    for _, entry in ipairs({
        {"spawnMemory", "FOREVERQUESTNAVIGATOR_SPAWN_MEMORY", "SpawnMemory", "SpawnMemoryHelp"},
        {"busyCamps", "FOREVERQUESTNAVIGATOR_BUSY_CAMPS", "BusyCamps", "BusyCampsHelp"},
        {"bindHint", "FOREVERQUESTNAVIGATOR_BIND_HINT", "BindHintSetting", "BindHintSettingHelp"},
        {"gatheringHint", "FOREVERQUESTNAVIGATOR_GATHERING_HINT", "GatheringHintSetting", "GatheringHintSettingHelp"},
        {"groupWaitHint", "FOREVERQUESTNAVIGATOR_GROUP_WAIT_HINT", "GroupWaitHint", "GroupWaitHintHelp"},
        {"arrowColors", "FOREVERQUESTNAVIGATOR_ARROW_COLORS", "ArrowColors", "ArrowColorsHelp"},
    }) do
        local control = RegisterSetting(category, entry[2], entry[1], settings, Settings.VarType.Boolean, L[entry[3]], true)
        control:SetValueChangedCallback(ScheduleRefresh)
        Checkbox(category, control, L[entry[4]])
    end
    -- The way there, the city visit, pace, earlier characters, journal and group extras
    -- (Core/NavigatorWays.lua, Core/NavigatorChronicle.lua).
    for _, entry in ipairs({
        {"learnedWays", "FOREVERQUESTNAVIGATOR_LEARNED_WAYS", "LearnedWays", "LearnedWaysHelp", true},
        {"minimapTrail", "FOREVERQUESTNAVIGATOR_MINIMAP_TRAIL", "MinimapTrail", "MinimapTrailHelp", true},
        {"routeDanger", "FOREVERQUESTNAVIGATOR_ROUTE_DANGER", "RouteDangerSetting", "RouteDangerSettingHelp", true},
        {"deathSpots", "FOREVERQUESTNAVIGATOR_DEATH_SPOTS", "DeathSpots", "DeathSpotsHelp", true},
        {"voiceNavigation", "FOREVERQUESTNAVIGATOR_VOICE_NAVIGATION", "VoiceNavigation", "VoiceNavigationHelp", false},
        {"ringView", "FOREVERQUESTNAVIGATOR_RING_VIEW", "RingViewSetting", "RingViewSettingHelp", false},
        {"flashOnAttack", "FOREVERQUESTNAVIGATOR_FLASH_ON_ATTACK", "FlashOnAttack", "FlashOnAttackHelp", true},
        {"cityVisit", "FOREVERQUESTNAVIGATOR_CITY_VISIT", "CityVisitSetting", "CityVisitSettingHelp", true},
        {"bankItems", "FOREVERQUESTNAVIGATOR_BANK_ITEMS", "BankItems", "BankItemsHelp", true},
        {"paceHints", "FOREVERQUESTNAVIGATOR_PACE_HINTS", "PaceHints", "PaceHintsHelp", true},
        {"altRoute", "FOREVERQUESTNAVIGATOR_ALT_ROUTE", "AltRouteSetting", "AltRouteSettingHelp", true},
        {"chainChapters", "FOREVERQUESTNAVIGATOR_CHAIN_CHAPTERS", "ChainChapters", "ChainChaptersHelp", true},
        {"journal", "FOREVERQUESTNAVIGATOR_JOURNAL", "JournalSetting", "JournalSettingHelp", true},
        {"zoneMastery", "FOREVERQUESTNAVIGATOR_ZONE_MASTERY", "ZoneMastery", "ZoneMasteryHelp", true},
        {"groupReady", "FOREVERQUESTNAVIGATOR_GROUP_READY", "GroupReady", "GroupReadyHelp", true},
        {"hardAloneHint", "FOREVERQUESTNAVIGATOR_HARD_ALONE", "HardAloneHint", "HardAloneHintHelp", false},
        {"guildKnowledge", "FOREVERQUESTNAVIGATOR_GUILD_KNOWLEDGE", "GuildKnowledge", "GuildKnowledgeHelp", false},
        {"situationStage", "FOREVERQUESTNAVIGATOR_SITUATION_STAGE", "StageSetting", "StageSettingHelp", true},
        {"microFeedback", "FOREVERQUESTNAVIGATOR_MICRO_FEEDBACK", "MicroFeedback", "MicroFeedbackHelp", true},
        {"zenMode", "FOREVERQUESTNAVIGATOR_ZEN_MODE", "ZenMode", "ZenModeHelp", false},
        {"zoneColors", "FOREVERQUESTNAVIGATOR_ZONE_COLORS", "ZoneColors", "ZoneColorsHelp", false},
        {"mapPlan", "FOREVERQUESTNAVIGATOR_MAP_PLAN", "MapPlanSetting", "MapPlanSettingHelp", true},
        {"tooltipHints", "FOREVERQUESTNAVIGATOR_TOOLTIP_HINTS", "TooltipHints", "TooltipHintsHelp", true},
        {"logBadges", "FOREVERQUESTNAVIGATOR_LOG_BADGES", "LogBadges", "LogBadgesHelp", true},
        {"greyItems", "FOREVERQUESTNAVIGATOR_GREY_ITEMS", "GreyItems", "GreyItemsHelp", true},
        {"groupPing", "FOREVERQUESTNAVIGATOR_GROUP_PING", "GroupPing", "GroupPingHelp", true},
        {"mapClicks", "FOREVERQUESTNAVIGATOR_MAP_CLICKS", "MapClicks", "MapClicksHelp", true},
        {"sessionHeat", "FOREVERQUESTNAVIGATOR_SESSION_HEAT", "SessionHeat", "SessionHeatHelp", true},
        {"resumeHint", "FOREVERQUESTNAVIGATOR_RESUME_HINT", "ResumeHint", "ResumeHintHelp", true},
        {"timedQuests", "FOREVERQUESTNAVIGATOR_TIMED_QUESTS", "TimedQuests", "TimedQuestsHelp", true},
        {"learnGivers", "FOREVERQUESTNAVIGATOR_LEARN_GIVERS", "LearnGivers", "LearnGiversHelp", true},
        {"dailyChallenge", "FOREVERQUESTNAVIGATOR_DAILY_CHALLENGE", "DailyChallenge", "DailyChallengeHelp", true},
        {"hintBudget", "FOREVERQUESTNAVIGATOR_HINT_BUDGET", "HintBudgetSetting", "HintBudgetSettingHelp", true},
        {"questBundles", "FOREVERQUESTNAVIGATOR_QUEST_BUNDLES", "QuestBundles", "QuestBundlesHelp", true},
        {"returnPlanner", "FOREVERQUESTNAVIGATOR_RETURN_PLANNER", "ReturnPlanner", "ReturnPlannerHelp", true},
        {"departureSupplies", "FOREVERQUESTNAVIGATOR_DEPARTURE_SUPPLIES", "DepartureSuppliesSetting", "DepartureSuppliesSettingHelp", true},
        {"bagForecast", "FOREVERQUESTNAVIGATOR_BAG_FORECAST", "BagForecastSetting", "BagForecastSettingHelp", true},
        {"groupNeed", "FOREVERQUESTNAVIGATOR_GROUP_NEED", "GroupNeed", "GroupNeedHelp", true},
        {"navigatorWheel", "FOREVERQUESTNAVIGATOR_NAVIGATOR_WHEEL", "NavigatorWheel", "NavigatorWheelHelp", true},
        {"hoverDetails", "FOREVERQUESTNAVIGATOR_HOVER_DETAILS", "HoverDetails", "HoverDetailsHelp", true},
        {"progressRing", "FOREVERQUESTNAVIGATOR_PROGRESS_RING", "ProgressRing", "ProgressRingHelp", true},
        {"newsTour", "FOREVERQUESTNAVIGATOR_NEWS_TOUR", "NewsTour", "NewsTourHelp", true},
        {"levelPace", "FOREVERQUESTNAVIGATOR_LEVEL_PACE", "LevelPace", "LevelPaceHelp", true},
        {"nextStep", "FOREVERQUESTNAVIGATOR_NEXT_STEP", "NextStepSetting", "NextStepSettingHelp", true},
        {"lookahead", "FOREVERQUESTNAVIGATOR_LOOKAHEAD", "Lookahead", "LookaheadHelp", true},
        {"groupMatch", "FOREVERQUESTNAVIGATOR_GROUP_MATCH", "GroupMatchSetting", "GroupMatchSettingHelp", true},
        {"followLeader", "FOREVERQUESTNAVIGATOR_FOLLOW_LEADER", "FollowLeader", "FollowLeaderHelp", true},
        {"smartKeyQuests", "FOREVERQUESTNAVIGATOR_SMART_KEY_QUESTS", "SmartKeyQuests", "SmartKeyQuestsHelp", true},
        {"focusMode", "FOREVERQUESTNAVIGATOR_FOCUS_MODE", "FocusMode", "FocusModeHelp", false},
        {"splits", "FOREVERQUESTNAVIGATOR_SPLITS", "SplitsSetting", "SplitsSettingHelp", true},
        {"levelCard", "FOREVERQUESTNAVIGATOR_LEVEL_CARD", "LevelCard", "LevelCardHelp", true},
        {"levelPhoto", "FOREVERQUESTNAVIGATOR_LEVEL_PHOTO", "LevelPhoto", "LevelPhotoHelp", false},
        {"safeLevels", "FOREVERQUESTNAVIGATOR_SAFE_LEVELS", "SafeLevels", "SafeLevelsHelp", true},
        {"learnPaths", "FOREVERQUESTNAVIGATOR_LEARN_PATHS", "LearnPaths", "LearnPathsHelp", true},
        {"ghostPath", "FOREVERQUESTNAVIGATOR_GHOST_PATH", "GhostPathSetting", "GhostPathSettingHelp", true},
        {"breakHint", "FOREVERQUESTNAVIGATOR_BREAK_HINT", "BreakHint", "BreakHintHelp", true},
        {"mountPlan", "FOREVERQUESTNAVIGATOR_MOUNT_PLAN", "MountPlanSetting", "MountPlanSettingHelp", true},
        {"dailyTip", "FOREVERQUESTNAVIGATOR_DAILY_TIP", "DailyTip", "DailyTipHelp", true},
        {"safetyNet", "FOREVERQUESTNAVIGATOR_SAFETY_NET", "SafetyNet", "SafetyNetHelp", true},
        {"carefulMode", "FOREVERQUESTNAVIGATOR_CAREFUL_MODE", "CarefulMode", "CarefulModeHelp", false},
        {"preflight", "FOREVERQUESTNAVIGATOR_PREFLIGHT", "PreflightSetting", "PreflightSettingHelp", true},
        {"chapters", "FOREVERQUESTNAVIGATOR_CHAPTERS", "ChaptersSetting", "ChaptersSettingHelp", true},
        {"records", "FOREVERQUESTNAVIGATOR_RECORDS", "RecordsSetting", "RecordsSettingHelp", true},
        {"guildRace", "FOREVERQUESTNAVIGATOR_GUILD_RACE", "GuildRaceSetting", "GuildRaceSettingHelp", false},
        {"questStartItems", "FOREVERQUESTNAVIGATOR_QUEST_START_ITEMS", "StartItemsSetting", "StartItemsSettingHelp", true},
        {"failedQuests", "FOREVERQUESTNAVIGATOR_FAILED_QUESTS", "FailedQuestsSetting", "FailedQuestsSettingHelp", true},
        {"gathering", "FOREVERQUESTNAVIGATOR_GATHERING", "GatheringSetting", "GatheringSettingHelp", true},
        {"dungeonRuns", "FOREVERQUESTNAVIGATOR_DUNGEON_RUNS", "DungeonRunsSetting", "DungeonRunsSettingHelp", true},
        {"goldRate", "FOREVERQUESTNAVIGATOR_GOLD_RATE", "GoldRateSetting", "GoldRateSettingHelp", true},
        {"ghostGuide", "FOREVERQUESTNAVIGATOR_GHOST_GUIDE", "GhostGuide", "GhostGuideHelp", true},
        {"deathRecap", "FOREVERQUESTNAVIGATOR_DEATH_RECAP", "DeathRecap", "DeathRecapHelp", true},
        {"classCheck", "FOREVERQUESTNAVIGATOR_CLASS_CHECK", "ClassCheck", "ClassCheckHelp", true},
        {"mailHint", "FOREVERQUESTNAVIGATOR_MAIL_HINT", "MailHint", "MailHintHelp", true},
        {"autoSellGrey", "FOREVERQUESTNAVIGATOR_AUTO_SELL_GREY", "AutoSellGrey", "AutoSellGreyHelp", false},
        {"autoRepair", "FOREVERQUESTNAVIGATOR_AUTO_REPAIR", "AutoRepair", "AutoRepairHelp", false},
        {"rewardValue", "FOREVERQUESTNAVIGATOR_REWARD_VALUE", "RewardValue", "RewardValueHelp", true},
        {"questSummary", "FOREVERQUESTNAVIGATOR_QUEST_SUMMARY", "QuestSummary", "QuestSummaryHelp", true},
        {"streamerBar", "FOREVERQUESTNAVIGATOR_STREAMER_BAR", "StreamerBar", "StreamerBarHelp", false},
        {"brokerFeed", "FOREVERQUESTNAVIGATOR_BROKER_FEED", "BrokerFeed", "BrokerFeedHelp", true},
        {"endgame", "FOREVERQUESTNAVIGATOR_ENDGAME", "EndgameSetting", "EndgameSettingHelp", true},
        {"wayCommand", "FOREVERQUESTNAVIGATOR_WAY_COMMAND", "WayCommand", "WayCommandHelp", true},
        {"tomtomBridge", "FOREVERQUESTNAVIGATOR_TOMTOM_BRIDGE", "TomTomBridge", "TomTomBridgeHelp", false},
    }) do
        local control = RegisterSetting(category, entry[2], entry[1], settings, Settings.VarType.Boolean, L[entry[3]], entry[5])
        control:SetValueChangedCallback(ScheduleRefresh)
        Checkbox(category, control, L[entry[4]])
    end
    local palette = RegisterSetting(category, "FOREVERQUESTNAVIGATOR_COLOR_PALETTE", "colorPalette", settings,
        Settings.VarType.String, L.ColorPalette, "default")
    local paletteOptions = Settings.CreateControlTextContainer()
    for _, key in ipairs(addon.Palettes.order) do paletteOptions:Add(key, L["Palette_" .. key]) end
    palette:SetValueChangedCallback(function(_, value)
        addon.activePalette = value
        context.getTracker():SetArrowTone(nil)
        ScheduleRefresh()
    end)
    Dropdown(category, palette, function() return paletteOptions:GetData() end, L.ColorPaletteHelp)
    local arrowStyle = RegisterSetting(category, "FOREVERQUESTNAVIGATOR_ARROW_STYLE", "arrowStyle", settings,
        Settings.VarType.String, L.ArrowStyle, "classic")
    local arrowOptions = Settings.CreateControlTextContainer()
    for _, key in ipairs({"classic", "compass", "bold"}) do arrowOptions:Add(key, L["ArrowStyle_" .. key]) end
    arrowStyle:SetValueChangedCallback(function() context.getTracker():SetArrowTone(nil) ScheduleRefresh() end)
    Dropdown(category, arrowStyle, function() return arrowOptions:GetData() end, L.ArrowStyleHelp)
    local edgeBar = RegisterSetting(category, "FOREVERQUESTNAVIGATOR_EDGE_BAR", "edgeBar", settings,
        Settings.VarType.Boolean, L.EdgeBar, false)
    edgeBar:SetValueChangedCallback(function(_, value)
        -- The bar replaces the window: arrow only while it is on, the full window afterwards.
        if value then settings.showDirectionArrow = true SetDisplayMode("arrow") else SetDisplayMode("full") end
        context.getTracker():UpdateNavigatorLayout()
    end)
    Checkbox(category, edgeBar, L.EdgeBarHelp)
    for _, entry in ipairs({
        {"quietCombatView", "FOREVERQUESTNAVIGATOR_QUIET_COMBAT", "QuietCombatView"},
        {"quietRideView", "FOREVERQUESTNAVIGATOR_QUIET_RIDE", "QuietRideView"},
        {"quietFlightView", "FOREVERQUESTNAVIGATOR_QUIET_FLIGHT", "QuietFlightView"},
        {"quietInstanceView", "FOREVERQUESTNAVIGATOR_QUIET_INSTANCE", "QuietInstanceView"},
    }) do
        local control = RegisterSetting(category, entry[2], entry[1], settings, Settings.VarType.String, L[entry[3]],
            addon.TrackerPresentation.QUIET_DEFAULT[entry[1]])
        local options = Settings.CreateControlTextContainer()
        for _, key in ipairs({"full", "goals", "minimal"}) do options:Add(key, L["QuietView_" .. key]) end
        control:SetValueChangedCallback(function() context.getTracker():UpdateNavigatorLayout() end)
        Dropdown(category, control, function() return options:GetData() end, L.QuietViewHelp)
    end
    local minimapStatus = RegisterSetting(category, "FOREVERQUESTNAVIGATOR_MINIMAP_STATUS", "minimapStatus", settings,
        Settings.VarType.Boolean, L.MinimapStatus, false)
    minimapStatus:SetValueChangedCallback(function(_, value) if not value and addon.MinimapStatus then addon.MinimapStatus.Set(nil) end ScheduleRefresh() end)
    Checkbox(category, minimapStatus, L.MinimapStatusHelp)
    local accent = RegisterSetting(category, "FOREVERQUESTNAVIGATOR_ACCENT", "accentColor", settings,
        Settings.VarType.String, L.AccentColor, "theme")
    local accentOptions = Settings.CreateControlTextContainer()
    for _, key in ipairs({"theme", "ember", "frost", "nature", "arcane"}) do accentOptions:Add(key, L["Accent_" .. key]) end
    accent:SetValueChangedCallback(function(_, value) addon.UI.Theme.SetAccent(value) addon.RefreshAppearancePreview() ScheduleRefresh() end)
    Dropdown(category, accent, function() return accentOptions:GetData() end, L.AccentColorHelp)
    local toasts = RegisterSetting(category, "FOREVERQUESTNAVIGATOR_TOAST_NOTICES", "toastNotices", settings,
        Settings.VarType.Boolean, L.ToastNotices, true)
    Checkbox(category, toasts, L.ToastNoticesHelp)
    local reduced = RegisterSetting(category, "FOREVERQUESTNAVIGATOR_REDUCED_COLORS", "reducedColors", settings,
        Settings.VarType.Boolean, L.ReducedColors, false)
    reduced:SetValueChangedCallback(AppearanceChanged)
    Checkbox(category, reduced, L.ReducedColorsHelp)
    local adaptive = RegisterSetting(category, "FOREVERQUESTNAVIGATOR_ADAPTIVE_LAYOUT", "adaptiveLayout", settings,
        Settings.VarType.Boolean, L.AdaptiveLayout, true)
    adaptive:SetValueChangedCallback(function() context.getTracker():UpdateListSettings() ScheduleRefresh() end)
    Checkbox(category, adaptive, L.AdaptiveLayoutHelp)
    local rewards = RegisterSetting(category, "FOREVERQUESTNAVIGATOR_QUEST_REWARDS",
        "showQuestRewards", settings, Settings.VarType.Boolean, L.ShowQuestRewards, true)
    rewards:SetValueChangedCallback(ScheduleRefresh)
    Checkbox(category, rewards, L.ShowQuestRewardsHelp)
    local comparison = RegisterSetting(category, "FOREVERQUESTNAVIGATOR_REWARD_COMPARISON", "showRewardComparison", settings,
        Settings.VarType.Boolean, L.ShowRewardComparison, true)
    comparison:SetValueChangedCallback(ScheduleRefresh)
    Checkbox(category, comparison, L.ShowRewardComparisonHelp)
    local contrast = RegisterSetting(category, "FOREVERQUESTNAVIGATOR_HIGH_CONTRAST",
        "highContrast", settings, Settings.VarType.Boolean, L.HighContrast, false)
    contrast:SetValueChangedCallback(function()
        addon.UI.Theme.Apply(settings.highContrast, settings.theme, settings.reducedColors)
        context.getTracker():UpdateOpacity()
        context.getTracker():UpdateListSettings()
        addon.RefreshAppearancePreview()
        ScheduleRefresh()
    end)
    Checkbox(category, contrast, L.HighContrastHelp)
    local colorblindColors = RegisterSetting(category, "FOREVERQUESTNAVIGATOR_COLORBLIND", "colorblindColors", settings,
        Settings.VarType.Boolean, L.ColorblindColors, false)
    colorblindColors:SetValueChangedCallback(function(_, value) addon.UI.Theme.SetColorblind(value) ScheduleRefresh() end)
    Checkbox(category, colorblindColors, L.ColorblindColorsHelp)
    local largeControls = RegisterSetting(category, "FOREVERQUESTNAVIGATOR_LARGE_CONTROLS", "largeControls", settings,
        Settings.VarType.Boolean, L.LargeControls, false)
    largeControls:SetValueChangedCallback(function() print("FQN | " .. L.LargeControlsReload) end)
    Checkbox(category, largeControls, L.LargeControlsHelp)
    local detailMode = RegisterSetting(category, "FOREVERQUESTNAVIGATOR_DETAIL_MODE",
        "detailMode", settings, Settings.VarType.String, L.DetailMode, "detailed")
    local detailOptions = Settings.CreateControlTextContainer()
    detailOptions:Add("detailed", L.DetailDetailed)
    detailOptions:Add("compact", L.DetailCompact)
    detailMode:SetValueChangedCallback(function()
        context.getTracker():UpdateListSettings()
        addon.RefreshAppearancePreview()
    end)
    Dropdown(category, detailMode, function() return detailOptions:GetData() end, L.DetailModeHelp)
    local view = RegisterSetting(category, "FOREVERQUESTNAVIGATOR_NAVIGATOR_VIEW", "navigatorView", settings,
        Settings.VarType.String, L.NavigatorView, "all")
    local viewOptions = Settings.CreateControlTextContainer()
    for _, key in ipairs({"goal", "all"}) do viewOptions:Add(key, L["NavigatorView_" .. key]) end
    view:SetValueChangedCallback(function() context.getTracker():SetNavigatorView(settings.navigatorView) end)
    Dropdown(category, view, function() return viewOptions:GetData() end, L.NavigatorViewHint)
    local maximum = RegisterSetting(category, "FOREVERQUESTNAVIGATOR_MAX_HEIGHT", "trackerMaxHeight", settings,
        Settings.VarType.Number, L.NavigatorMaxHeight, 600)
    maximum:SetValueChangedCallback(function() context.getTracker():UpdateNavigatorLayout() end)
    Slider(category, maximum, Settings.CreateSliderOptions(360, 1000, 20), L.NavigatorMaxHeightHelp)
    local width = RegisterSetting(category, "FOREVERQUESTNAVIGATOR_WIDTH", "trackerWidth", settings,
        Settings.VarType.Number, L.NavigatorWidth, 352)
    width:SetValueChangedCallback(function()
        context.getTracker():SetWidth(settings.trackerWidth)
        context.getTracker():UpdateListSettings() addon.RefreshAppearancePreview()
    end)
    Slider(category, width, Settings.CreateSliderOptions(330, 640, 10), L.NavigatorWidthHelp)
    local questXP = RegisterSetting(category, "FOREVERQUESTNAVIGATOR_SHOW_QUEST_XP",
        "showQuestXP", settings, Settings.VarType.Boolean, L.ShowQuestXP, true)
    questXP:SetValueChangedCallback(function() ScheduleRefresh() addon.RefreshAppearancePreview() end)
    Checkbox(category, questXP, L.ShowQuestXPHelp)
    local iconLabels = RegisterSetting(category, "FOREVERQUESTNAVIGATOR_ICON_LABELS",
        "iconLabels", settings, Settings.VarType.Boolean, L.IconLabels, true)
    iconLabels:SetValueChangedCallback(function(_, value) addon.UI.iconLabels = value ~= false ScheduleRefresh() end)
    Checkbox(category, iconLabels, L.IconLabelsHelp)
    local allGoals = RegisterSetting(category, "FOREVERQUESTNAVIGATOR_ALL_GOALS",
        "allGoals", settings, Settings.VarType.Boolean, L.AllGoals, true)
    allGoals:SetValueChangedCallback(ScheduleRefresh)
    Checkbox(category, allGoals, L.AllGoalsHelp)
    local targetMarks = RegisterSetting(category, "FOREVERQUESTNAVIGATOR_TARGET_MARKS",
        "showTargetMarks", settings, Settings.VarType.Boolean, L.TargetMarkTitle, false)
    targetMarks:SetValueChangedCallback(function(_, value) addon.ToggleTargetMarks(value == true) end)
    Checkbox(category, targetMarks, L.TargetMarkHelp)
    local nameplateMarks = RegisterSetting(category, "FOREVERQUESTNAVIGATOR_NAMEPLATE_MARKS",
        "nameplateMarks", settings, Settings.VarType.Boolean, L.NameplateMarks, true)
    nameplateMarks:SetValueChangedCallback(function(_, value) addon.NameplateMarks.SetEnabled(value) end)
    Checkbox(category, nameplateMarks, L.NameplateMarksHelp)
    local questSounds = RegisterSetting(category, "FOREVERQUESTNAVIGATOR_QUEST_SOUNDS",
        "questSounds", settings, Settings.VarType.Boolean, L.QuestSounds, false)
    Checkbox(category, questSounds, L.QuestSoundsHelp)
    local compactBar = RegisterSetting(category, "FOREVERQUESTNAVIGATOR_COMPACT_BAR",
        "compactBar", settings, Settings.VarType.Boolean, L.CompactBar, false)
    compactBar:SetValueChangedCallback(function() ScheduleRefresh() end)
    Checkbox(category, compactBar, L.CompactBarHelp)

    local opacity = RegisterSetting(category, "FOREVERQUESTNAVIGATOR_TRACKER_OPACITY",
        "opacityPercent", settings, Settings.VarType.Number, L.Opacity, DEFAULT_OPACITY)
    local opacityOptions = Settings.CreateSliderOptions(0, 100, 5)
    opacityOptions:SetLabelFormatter(MinimalSliderWithSteppersMixin.Label.Right, function(value)
        return ("%.0f%%"):format(value)
    end)
    opacity:SetValueChangedCallback(function() context.getTracker():UpdateOpacity() addon.RefreshAppearancePreview() end)
    Slider(category, opacity, opacityOptions, L.OpacityHelp)
    local resize = RegisterSetting(category, "FOREVERQUESTNAVIGATOR_ALLOW_TRACKER_RESIZE",
        "allowTrackerResize", settings, Settings.VarType.Boolean, L.AllowTrackerResize, false)
    resize:SetValueChangedCallback(function() context.getTracker():UpdateResizeGrip() end)
    Checkbox(category, resize, L.AllowTrackerResizeHelp)
    local lockTracker = RegisterSetting(category, "FOREVERQUESTNAVIGATOR_LOCK_TRACKER_POSITION",
        "lockTrackerPosition", settings, Settings.VarType.Boolean, L.LockTrackerPosition, false)
    Checkbox(category, lockTracker, L.LockTrackerPositionHelp)
    local font = RegisterSetting(category, "FOREVERQUESTNAVIGATOR_FONT_PERCENT",
        "fontPercent", settings, Settings.VarType.Number, L.FontSize, 100)
    font:SetValueChangedCallback(function() context.getTracker():UpdateFontSize() addon.RefreshAppearancePreview() end)
    local fontOptions = Settings.CreateSliderOptions(80, 140, 10)
    fontOptions:SetLabelFormatter(MinimalSliderWithSteppersMixin.Label.Right, function(value)
        return ("%.0f%%"):format(value)
    end)
    Slider(category, font, fontOptions, L.FontSizeHelp)
    local function RegisterRowCount(key, variable, name, defaultValue)
        local count = RegisterSetting(category, variable, key, settings, Settings.VarType.Number, name, defaultValue)
        count:SetValueChangedCallback(function() context.getTracker():UpdateListSettings() end)
        local options = Settings.CreateSliderOptions(2, 5, 1)
        options:SetLabelFormatter(MinimalSliderWithSteppersMixin.Label.Right, function(value) return tostring(value) end)
        Slider(category, count, options, L.ListRowsHelp)
        return count
    end
    local acceptedRows = RegisterRowCount("acceptedRows", "FOREVERQUESTNAVIGATOR_ACCEPTED_ROWS", L.AcceptedRows, 2)
    local offerRows = RegisterRowCount("offerRows", "FOREVERQUESTNAVIGATOR_OFFER_ROWS", L.OfferRows, 3)
    Action("resetPositions", function() context.getTracker():ResetPositions() end)
    Action("resetAppearance", function()
        detailMode:SetValue("detailed")
        contrast:SetValue(false)
        opacity:SetValue(DEFAULT_OPACITY)
        font:SetValue(100)
        acceptedRows:SetValue(2)
        offerRows:SetValue(3)
        maximum:SetValue(600) view:SetValue("all") width:SetValue(352)
        resize:SetValue(false)
        lockTracker:SetValue(false)
        lockNavigation:SetValue(false)
        context.getTracker():ResetAppearance()
        ScheduleRefresh()
    end)
    Section(L.SettingsDiagnostics)
    Settings.RegisterAddOnCategory(category)
    return category
end
