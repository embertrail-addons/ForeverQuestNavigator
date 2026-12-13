local _, addon = ...
-- Normalizes and migrates saved settings. Pure: no frames, no game state, so every
-- rule is unit-testable. Existing players keep their values; new keys get defaults.
local Defaults = {}
addon.SettingsDefaults = Defaults

local function Finite(value) return type(value) == "number" and math.abs(value) < math.huge end
local function On(value) return value ~= false end
local function Off(value) return value == true end

local function RowCount(value, default)
    if type(value) ~= "number" or not (value >= 2 and value <= 5) then return default end
    return math.floor(value)
end

-- limits: DEFAULT_OPACITY, DEFAULT_OFFER_RADIUS, MAX_OFFER_RADIUS.
-- isNew: true when no saved settings existed (fresh install).
function Defaults.Normalize(settings, limits, isNew)
    local knownLanguage = false
    for _, language in ipairs(addon.Languages or {}) do if language.code == settings.language then knownLanguage = true end end
    if not knownLanguage then settings.language = "auto" end
    settings.showUpdateNotes = On(settings.showUpdateNotes)
    settings.x = Finite(settings.x) and settings.x or 0
    settings.y = Finite(settings.y) and settings.y or 140
    if settings.displayMode ~= "full" and settings.displayMode ~= "arrow" and settings.displayMode ~= "off" then
        settings.displayMode = settings.hidden == true and "off" or "full"
    end
    addon.TrackerPresentation.MigrateNavigatorView(settings)
    settings.detailMode = settings.detailMode == "compact" and "compact" or "detailed"
    settings.highContrast = Off(settings.highContrast)
    settings.theme = ({graphite = true, parchment = true, midnight = true})[settings.theme] and settings.theme or "graphite"
    settings.reducedColors = Off(settings.reducedColors)
    settings.repeatablePolicy = addon.RepeatablePolicy.Mode(settings.repeatablePolicy)
    settings.navigatorLayout = settings.navigatorLayout == "lists" and "lists" or "guided"
    -- Group sync became default-on in 0.2.2: switch it on once, later choices stay.
    if not settings.groupSyncDefaultOn then settings.groupSync, settings.groupSyncDefaultOn = true, true end
    -- Sounds are opt-in since 0.8.0: switched off once for everyone, only an explicit choice turns them on.
    if not settings.soundsOptIn then settings.questSounds, settings.soundsOptIn = false, true end
    -- Hint kinds switched off with a right click on a notice ("Don't show again").
    local muted = {}
    if type(settings.mutedHints) == "table" then
        for kind, on in pairs(settings.mutedHints) do if type(kind) == "string" and on == true then muted[kind] = true end end
    end
    settings.mutedHints = muted
    -- The group search question for elite quests is opt-in as well (switched off once).
    if not settings.hardAloneOptIn then settings.hardAloneHint, settings.hardAloneOptIn = false, true end
    for _, key in ipairs({"showTravelPreparation", "quietNavigation", "showRouteMarkers", "showQuestRewards",
        "showRewardComparison", "showTravelTime", "adaptiveLayout", "showLevelHints", "useQuestieKillLocations",
        "showQuestieOffers", "showDirectionArrow", "showScreenArrow", "showQuestXP", "difficultyWords",
        "rememberNavigation", "showRouteLine", "iconLabels", "allGoals", "nameplateMarks", "quietInstances", "groupSync", "toastNotices",
        "compactWhileMounted", "showArrivalTime", "bagWarning", "leftoverItems", "hearthHint", "suppliesHint", "cleanupHint", "zoneAdvice",
        "logSpaceHint", "upgradeHint", "classQuestHint", "naviFlights", "naviHearth", "spawnMemory", "busyCamps",
        "bindHint", "gatheringHint", "groupWaitHint", "arrowColors", "learnedWays", "minimapTrail", "routeDanger", "deathSpots", "flashOnAttack", "cityVisit", "bankItems", "paceHints", "altRoute", "chainChapters", "journal", "zoneMastery", "groupReady",
        "situationStage", "microFeedback", "mapPlan", "tooltipHints", "logBadges", "greyItems", "groupPing", "mapClicks", "sessionHeat", "resumeHint", "timedQuests", "learnGivers", "dailyChallenge",
        "hintBudget", "questBundles", "returnPlanner", "departureSupplies", "bagForecast", "groupNeed", "navigatorWheel",
        "hoverDetails", "progressRing", "newsTour", "levelPace", "nextStep",
        "lookahead", "groupMatch", "followLeader", "smartKeyQuests", "splits", "levelCard", "safeLevels", "learnPaths",
        "ghostPath", "breakHint", "mountPlan", "dailyTip", "safetyNet", "preflight", "chapters", "records", "questStartItems", "failedQuests", "gathering", "dungeonRuns", "goldRate", "ghostGuide", "deathRecap", "classCheck", "mailHint", "rewardValue", "questSummary", "brokerFeed", "endgame", "wayCommand"}) do
        settings[key] = On(settings[key])
    end
    for _, key in ipairs({"areaOverviewExpanded", "allowTrackerResize", "lockTrackerPosition",
        "lockNavigationPosition", "minimapArrow", "autoFade", "colorblindColors", "largeControls", "collapseQuestieTracker", "minimapStatus", "safeRouteOrder",
        "edgeBar", "questSounds", "hardAloneHint", "voiceNavigation", "ringView", "guildKnowledge", "zenMode", "zoneColors"}) do
        settings[key] = Off(settings[key])
    end
    settings.colorPalette = addon.Palettes[settings.colorPalette] and settings.colorPalette ~= "order" and settings.colorPalette ~= "Get"
        and settings.colorPalette or "default"
    settings.arrowStyle = (settings.arrowStyle == "compass" or settings.arrowStyle == "bold") and settings.arrowStyle or "classic"
    for key in pairs(addon.TrackerPresentation.QUIET_DEFAULT) do
        settings[key] = addon.TrackerPresentation.QuietLevel(settings, key)
    end
    settings.accentColor = ({ember = true, frost = true, nature = true, arcane = true})[settings.accentColor] and settings.accentColor or "theme"
    settings.mapBadges = (settings.mapBadges == "log" or settings.mapBadges == "off") and settings.mapBadges or "fit"
    local hubScale = settings.hubScale
    settings.hubScale = type(hubScale) == "number" and hubScale >= 70 and hubScale <= 130 and hubScale or 100
    local font = settings.fontPercent
    settings.fontPercent = type(font) == "number" and font >= 80 and font <= 140 and font or 100
    settings.acceptedRows = RowCount(settings.acceptedRows, 2)
    settings.offerRows = RowCount(settings.offerRows, 3)
    settings.trackerMaxHeight = addon.TrackerPresentation.HeightLimit(settings.trackerMaxHeight)
    settings.includeElite, settings.currentZoneOnly, settings.showTurnInStar, settings.sortByDistance = nil, nil, nil, nil
    local radius = settings.questieOfferRadius
    settings.questieOfferRadius = type(radius) == "number" and radius >= 50
        and radius <= limits.MAX_OFFER_RADIUS and radius or limits.DEFAULT_OFFER_RADIUS
    if settings.displayMode == "arrow" and not settings.showDirectionArrow then settings.displayMode = "full" end
    settings.hidden = settings.displayMode ~= "full"
    if not (Finite(settings.screenArrowX) and Finite(settings.screenArrowY)) then
        settings.screenArrowX, settings.screenArrowY = nil, nil
    end
    local opacity = settings.opacityPercent
    settings.opacityPercent = type(opacity) == "number" and opacity >= 0 and opacity <= 100 and opacity or limits.DEFAULT_OPACITY
    -- Experience level: fresh installs start simple; existing players keep their choice.
    if settings.simpleNavigator == nil then settings.simpleNavigator = isNew == true end
    -- The news tour is for players who knew an older version; a fresh install starts with the
    -- introduction instead.
    if isNew == true and settings.tourVersion == nil then settings.tourVersion = addon.NewsTour and addon.NewsTour.VERSION end
    settings.simpleNavigator = settings.simpleNavigator == true
    if not (Finite(settings.hubX) and Finite(settings.hubY)) then settings.hubX, settings.hubY = nil, nil end
    return settings
end

local characterTables = {"questNotes", "targetCorrections", "laterQuests", "knownVendors", "hiddenOffers",
    "accessPoints", "confirmedFlightPoints", "flightRoutes"}

function Defaults.NormalizeCharacter(character)
    for _, key in ipairs(characterTables) do
        if type(character[key]) ~= "table" then character[key] = {} end
    end
    return character
end
