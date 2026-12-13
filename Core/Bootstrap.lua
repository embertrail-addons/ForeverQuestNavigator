local addonName, addon = ...
local L = addon.L
local events = CreateFrame("Frame")
-- Navigator state shared with the extracted modules. Every field belongs to a named area
-- listed in Core/StateSchema.lua (tests/test_state_schema.py keeps the list complete).
-- One table keeps the main chunk far below Lua 5.1's 200-local limit.
local S = {
    skippedQuestIDs = {}, skipOrder = 0, refreshPending = false, questDestinations = {},
    previousObjectives = {}, avoidedObjectives = {}, turnInLocations = {},
    savedAccessPoints = {}, passedAccessPoints = {}, questNotes = {}, targetCorrections = {},
    temporaryFeedback = {}, campAvoidance = {},
    insights = {sharedItems = {}, laterQuests = {}, knownVendors = {}, hiddenOffers = {}, offerSuppressed = {}},
    comfort = {}, -- comfort hints (Core/NavigatorComfort.lua)
}
-- Named frames (event frame, tracker, minimap and quest log buttons) for callers and tests.
addon.Frames = setmetatable({events = events}, {__index = function(_, key) return S[key] end})
-- Functions shared with extracted modules; filled where they are defined.
local F = {}
local integration = addon.QuestieIntegration
local ScheduleRefresh
local SetDisplayMode
local RefreshNearbyOffers
function addon.GetNavigationSnapshot() return S.navigationSnapshot end
function addon.UpdateRecovery(event)
    if not addon.CorpseNavigation then return end
    local previous = addon.RecoveryState
    local wasActive = previous and previous.active
    local state = addon.CorpseNavigation.Update(previous, C_Map, C_DeathInfo,
        {dead = UnitIsDead, ghost = UnitIsGhost, either = UnitIsDeadOrGhost}, GetTime and GetTime() or 0, event)
    addon.RecoveryState = state
    if state.active and not wasActive then addon.RecoveryQuestID = S.shownQuests and S.shownQuests[1] and S.shownQuests[1].id end
    if not state.active then addon.RecoveryQuestID = nil end
    if S.tracker and S.tracker.SetRecoveryState then S.tracker:SetRecoveryState(state.active and state or nil) end
    return state
end
-- Grouped state keeps the main chunk well below Lua 5.1's 200-local limit.
-- shown: last rendered navigator content (used to skip identical re-renders).
local shown = {zones = {}, rewards = {}, alternativeRoutes = {}}
local tickers = {} -- distance, direction, questie
local flight = {active = false} -- active, questID, confirmedPoints, routes, taxiMapOpen
local LIMITS = {MINIMUM_FLIGHT_HINT_DISTANCE = 1500, DEFAULT_OPACITY = 80,
    DEFAULT_OFFER_RADIUS = 350, MAX_OFFER_RADIUS = 1000}

local function BuildDecisionBrief(snapshot, mapType)
    snapshot = snapshot or {}
    snapshot.bags = addon.JourneyPlanning.Bags(C_Container, NUM_BAG_SLOTS)
    snapshot.collecting = false
    local quest = snapshot.view and snapshot.view.quest
    if quest and not quest.readyToTurnIn and C_QuestLog and C_QuestLog.GetQuestObjectives then
        local ok, goals = pcall(C_QuestLog.GetQuestObjectives, quest.id)
        if ok and type(goals) == "table" then for _, goal in ipairs(goals) do
            if goal.type == "item" and not goal.finished then snapshot.collecting = true break end
        end end
    end
    snapshot.laterCount = 0
    snapshot.offerUndo = addon.OfferUndoAvailable and addon.OfferUndoAvailable() or false
    local context = addon.GetLaterContext and addon.GetLaterContext() or {}
    for _, entry in ipairs(addon.JourneyPlanning.Later(S.insights.laterQuests, context, C_QuestLog)) do
        if entry.due then snapshot.laterCount = snapshot.laterCount + 1 end
    end
    return addon.DecisionBrief.Build(snapshot, S.insights.roundLedger, C_Map, mapType)
end

-- A started outing shows up to six upcoming stops on the map (and the route line).
local function OutingMapRoute()
    local plan = S.insights.excursion
    if not (plan and plan.started and plan.stops) then return end
    local route = {}
    for index = plan.index or 1, #plan.stops do
        local stop = plan.stops[index]
        if stop.target and not stop.done then
            route[#route + 1] = {target = stop.target, quest = stop.quest, action = stop.action}
            if #route >= 6 then break end
        end
    end
    return #route > 1 and route or nil
end

local function CurrentMapRoute(id)
    if S.settings.showRouteMarkers ~= false and S.shownQuests and S.shownQuests[1].id == id then
        return OutingMapRoute() or (F.RoundMapRoute and F.RoundMapRoute()) or shown.routePreview
    end
    local destination = F.GetQuestDestination and F.GetQuestDestination(id)
    if destination and destination.target then
        for _, quest in ipairs(S.eligibleQuests or {}) do
            if quest.id == id then return {{target = destination.target, quest = quest, single = true}} end
        end
    end
end

local function SessionTime()
    return GetTime and GetTime() or 0
end

addon.Undo = addon.UndoHistory.New(20, function()
    addon.RefreshUndoHistory()
    addon.RefreshProfilePreview()
    addon.RefreshAccessRouteEditor()
    addon.RefreshFeedbackManager()
end)
function addon.UndoLastChange()
    local ok, label = addon.Undo:Undo()
    print("FQN | " .. (ok and (L.UndoDone .. ": " .. label) or label))
end

local function RecordAccessChange(id, index, before)
    addon.Undo:Capture(L.UndoAccess:format(id), function()
        return S.savedAccessPoints[id] and S.savedAccessPoints[id][index]
    end, function(value)
        if value then
            S.savedAccessPoints[id] = S.savedAccessPoints[id] or {}
            S.savedAccessPoints[id][index] = value
        else addon.TravelSupport.RemoveAccess(S.savedAccessPoints, id, index) end
        S.passedAccessPoints[id .. ":" .. index], S.outing = nil, nil
        addon.RefreshAccessManager() ScheduleRefresh()
    end, before, S.savedAccessPoints[id] and S.savedAccessPoints[id][index])
end

local function ClearTemporaryFeedback(id)
    local removed = {}
    for key, entry in pairs(S.temporaryFeedback) do
        if not id or key == id then removed[key] = addon.UndoHistory.Copy(entry) S.temporaryFeedback[key] = nil end
    end
    if next(removed) then addon.Undo:Push(L.UndoFeedback, function()
        local valid = {}
        for key, entry in pairs(removed) do
            if S.temporaryFeedback[key] then return false end
            if C_QuestLog.IsOnQuest(key) then
                local copy = {[key] = addon.UndoHistory.Copy(entry)}
                if addon.RecommendationFeedback.Get(copy, {id = key, readyToTurnIn = C_QuestLog.IsComplete(key)},
                    S.questMeasurements and S.questMeasurements[key], SessionTime()) then valid[key] = copy[key] end
            end
        end
        if not next(valid) then return false end
        for key, entry in pairs(valid) do S.temporaryFeedback[key] = entry end
        S.outing = nil ScheduleRefresh() return true
    end) end
    S.outing = nil ScheduleRefresh()
end

local function WallClock() return GetServerTime and GetServerTime() or nil end

local function CaptureSessionXP()
    if S.session and UnitXP and UnitXPMax and UnitLevel then
        local delta, level = S.session:CaptureXP(addon.Client.Level(), addon.Client.XP(), addon.Client.XPMax())
        if delta and F.PaceXP then F.PaceXP(level, delta) end
        S.session:Save(SessionTime(), WallClock())
    end
end

-- Zone with the most nearby open quests, as a "next time" suggestion for the recap.
local function SuggestZone()
    if not S.eligibleQuests then return end
    local ok, zones = pcall(addon.BuildZoneOverview, C_Map, Enum and Enum.UIMapType, S.eligibleQuests, S.navigationSnapshot)
    local best
    for _, zone in ipairs(ok and zones or {}) do
        if zone.id and (not best or zone.quests > best.quests) then best = zone end
    end
    return best and best.name
end

-- Today's level goal: text for the session overview (nil when no goal is set).
local function GoalText()
    local character = ForeverQuestNavigatorCharacterDB
    local goal = character and addon.DailyGoal.Current(character, addon.DailyGoal.Today(WallClock()))
    if not goal then return nil end
    local data = S.session and S.session.data
    local average = data and data.completed > data.unknownRewards and data.questXP / (data.completed - data.unknownRewards) or nil
    local progress = UnitLevel and UnitXP and UnitXPMax and addon.DailyGoal.Progress(goal, addon.Client.Level(),
        addon.Client.XP(), addon.Client.XPMax(), average, F.XPPerHour and F.XPPerHour() or nil)
    return addon.DailyGoal.Describe(goal, progress), progress
end
F.GoalText = GoalText

local function ShowSession()
    if S.session then addon.ShowSessionDashboard(function() return S.session end, SessionTime, SuggestZone, GoalText) end
end

local function ClearMapMarker()
    S.markedQuestID = nil
    addon.ShowQuestMapMarker()
end
addon.ClearFQNMapMarkers = ClearMapMarker

local function UpdateMapMarker()
    if addon.DemoMode.IsActive() then return end
    if not S.markedQuestID then return end
    if not (C_QuestLog and C_QuestLog.IsOnQuest and C_QuestLog.IsOnQuest(S.markedQuestID)) then
        ClearMapMarker()
        return
    end
    local destination = F.GetQuestDestination(S.markedQuestID)
    addon.ShowQuestMapMarker(destination and destination.target, ClearMapMarker, CurrentMapRoute(S.markedQuestID))
end

local function FlightAPI()
    return {Enum = Enum, GetTaxiMapID = GetTaxiMapID, C_TaxiMap = C_TaxiMap, C_Map = C_Map,
        GetNumRoutes = GetNumRoutes, TaxiGetNodeSlot = TaxiGetNodeSlot}
end

local function ConfirmFlightPoints()
    addon.FlightPoints.Confirm(flight, FlightAPI())
end

local function GetFlightHint(questID, destination, flightContext)
    return addon.FlightPoints.Hint(destination, {
        measurement = S.questMeasurements and S.questMeasurements[questID], minimum = LIMITS.MINIMUM_FLIGHT_HINT_DISTANCE,
        playerZoneID = S.playerZoneID, flightContext = flightContext, confirmedPoints = flight.confirmedPoints,
        faction = UnitFactionGroup and UnitFactionGroup("player"),
    }, FlightAPI())
end

local function DescribeDestination(quest, destination)
    local measured = S.questMeasurements and S.questMeasurements[quest.id]
    local target = measured and measured.objectiveMarker or destination.target
    local map = C_Map.GetMapInfo(target and target.mapID or destination.mapID)
    local place = map and map.name or destination.zoneName
    if target and place then
        place = ("%s (%.1f, %.1f)"):format(place, target.x * 100, target.y * 100)
    end
    local nextStop = quest.readyToTurnIn and L.TurnIn or L.QuestObjective
    if destination.turnInName then nextStop = L.TurnInTo:format(destination.turnInName) end
    return place and (nextStop .. ": " .. place) or nextStop
end

local function DescribeRecommendation(quest, playerLevel)
    local measurement = S.questMeasurements and S.questMeasurements[quest.id]
    local distance = measurement and (measurement.yards <= 500 and L.NearbyTarget or L.TravelDistance)
    local level = addon.QuestPrioritizer.GetLevel(quest)
    local fit
    if quest.readyToTurnIn then
        return
    elseif level and type(playerLevel) == "number" and playerLevel > 0 then
        local gap = level - playerLevel
        if gap == 0 then
            fit = L.YourLevel
        elseif gap > 0 then
            fit = (gap == 1 and L.LevelAboveOne or L.LevelAboveMany):format(gap)
        else
            fit = (gap == -1 and L.LevelBelowOne or L.LevelBelowMany):format(-gap)
        end
    end
    if distance and fit then return distance .. " · " .. fit end
    return distance or fit
end

function addon.DescribeQuest(quest, measurement, noRewards)
    local text = addon.Recommendation.Describe(quest, measurement,
        addon.Client.Level(), S.routeChains and S.routeChains[quest.id])
    if S.settings and S.settings.showQuestXP and not addon.QuestLog.GetTurnInXP(quest) then
        text = text .. "\n" .. L.UnknownXP
    end
    if not quest.readyToTurnIn then
        local journey = S.questJourneys and S.questJourneys[quest.id]
        text = text .. "\n" .. (journey and L.JourneyEstimate:format(journey.totalYards, journey.returnYards) or L.JourneyUnknown)
        if journey then text = text .. "\n" .. L.JourneyEstimateHelp end
        if S.questJourneys then
            local format = journey and L.JourneyPriority or L.JourneyUncertainty
            text = text .. "\n" .. format:format(addon.TravelSupport.PlanningPenalty(quest, journey, true))
        end
    end
    if measurement and measurement.objectiveMarker then
        local marker = measurement.marker
        text = text .. "\n" .. L.AccessRoute:format(marker.accessName or L.SavedAccess, marker.x * 100, marker.y * 100, measurement.accessLeg)
    end
    local note = S.questNotes[quest.id]
    if not noRewards and type(note) == "table" and type(note.text) == "string" then text = text .. "\n" .. L.QuestNoteText:format(note.text) end
    text = text .. "\n" .. L.QuestMenuHint
    local progress = addon.QuestTools.ProgressHint(quest)
    if progress then text = text .. "\n" .. progress end
    if not noRewards and S.settings.showQuestRewards ~= false then text = text .. "\n" .. addon.QuestRewards.Describe(addon.QuestRewards.Client(quest.id)) end
    if not noRewards and S.settings.showQuestRewards ~= false and S.settings.showRewardComparison ~= false then
        local comparison = addon.RewardComparison.Describe(addon.QuestRewards.Client(quest.id))
        if comparison then text = text .. "\n" .. comparison end
    end
    for _, item in ipairs(S.insights.sharedItems) do
        for _, contribution in ipairs(item.quests) do
            if contribution.quest.id == quest.id then
                text = text .. "\n" .. item.name .. ": " .. L.SharedRequired:format(item.required, #item.quests)
                    .. " · " .. (item.remaining and L.SharedRemaining:format(item.remaining) or L.SharedInventoryUnknown)
            end
        end
    end
    local feedback = addon.RecommendationFeedback.Get(S.temporaryFeedback, quest, measurement, SessionTime())
    if feedback then
        local key = ({hard = "FeedbackHard", blocked = "FeedbackBlocked", inconvenient = "FeedbackInconvenient"})[feedback.kind]
        text = text .. "\n" .. L[key] .. "\n" .. L.FeedbackHelp
    end
    return text
end

local function BuildDiagnostics()
    local active = S.shownQuests and S.shownQuests[1]
    local version = C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata(addonName, "Version")
    local report = addon.Recommendation.BuildReport({
        version = version, questie = addon.ReadQuestieStatus(C_AddOns),
        playerLevel = addon.Client.Level(), mapID = S.playerZoneID,
        manual = S.manualQuestID ~= nil, objectiveLock = S.objectiveLock ~= nil, held = S.heldQuest ~= nil,
        activeID = active and active.id, quests = S.shownQuests or S.eligibleQuests,
        measurements = S.questMeasurements, reason = shown.reason, route = shown.routeDetails, journeys = S.questJourneys,
        adjustments = S.navigationSnapshot and S.navigationSnapshot.adjustments,
    })
    local marker = addon.GetMapMarkerStatus()
    report = report .. ("\nmapMarkers: backend=%s count=%d target=%s"):format(marker.backend, marker.count, tostring(marker.hasTarget))
    report = report .. "\n" .. marker.detail
    return report
end

local function ShowDiagnostics()
    addon.ShowDiagnosticReport(BuildDiagnostics())
end

function addon.OpenProblemReport()
    local version = C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata(addonName, "Version")
    local quest = S.shownQuests and S.shownQuests[1]
    local measurement = quest and S.questMeasurements and S.questMeasurements[quest.id]
    local loaded = C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded("Questie")
    local markers = addon.GetMapMarkerStatus()
    local report = addon.ProblemReport.Build({version = version,
        quest = quest, marker = measurement and measurement.marker, yards = measurement and measurement.yards,
        level = addon.Client.Level(), manual = S.manualQuestID ~= nil,
        decision = S.navigationSnapshot and S.navigationSnapshot.decision, questieLoaded = loaded, questieReady = not not integration.IsReady(),
        markerCount = markers.count, tourStops = S.workspace and #S.workspace.plan.stops, errors = addon.ErrorLog.Summary(version),
        zoneMap = S.playerZoneID, situation = F.Situation(), addons = F.OtherAddons()})
    addon.ShowTextWindow("problemReport", report, L.ProblemReportTitle, L.ProblemReportPrivacy)
end

local function DescribeRoute(quest, route)
    return addon.TrackerPresentation.Route(quest, route)
end

local function DescribeOuting(stops)
    return addon.TrackerPresentation.Outing(stops)
end

local function UpdateOuting(ranked, measurements, playerLevel, followUp)
    if S.manualQuestID or followUp or addon.ExcursionPlan.Current(S.insights.excursion) then
        S.outing = nil
        return
    end
    if S.outing then
        local byID = {}
        for _, quest in ipairs(ranked) do byID[quest.id] = quest end
        local remaining = {}
        for _, stop in ipairs(S.outing.stops) do
            local quest = byID[stop.quest.id]
            if quest and measurements[quest.id] and not (S.navigationSnapshot.feedback and S.navigationSnapshot.feedback[quest.id])
                and not addon.QuestPrioritizer.IsLowPriority(quest, playerLevel) then
                local objectives = stop.objectiveIndex and C_QuestLog.GetQuestObjectives
                    and C_QuestLog.GetQuestObjectives(quest.id)
                local plannedObjective = objectives and objectives[stop.objectiveIndex]
                if (quest.readyToTurnIn == true) == stop.turnIn
                    and not (plannedObjective and plannedObjective.finished) then
                    stop.quest = quest
                    remaining[#remaining + 1] = stop
                else
                    S.outing.inProgress = true
                end
            elseif not C_QuestLog.IsOnQuest(stop.quest.id) then
                S.outing.inProgress = true
            end
        end
        S.outing.stops = remaining
        if S.outing.inProgress and #remaining > 0 then return S.outing end
    end

    S.outing = nil
    local plan = addon.QuestRoute.PlanOuting(C_Map, ranked, measurements, playerLevel, S.questJourneys)
    if not plan then return end
    local stops = {}
    for index, quest in ipairs(plan.stops) do
        local objectiveIndex
        if not quest.readyToTurnIn then
            local marker = measurements[quest.id].marker
            objectiveIndex = marker and marker.objectiveIndex
            if not objectiveIndex then
                local _, nextIndex = addon.QuestLog.GetNextObjective(C_QuestLog, quest.id)
                objectiveIndex = nextIndex
            end
        end
        stops[index] = { quest = quest, objectiveIndex = objectiveIndex, turnIn = quest.readyToTurnIn == true }
    end
    S.outing = { stops = stops, saving = plan.saving }
    return S.outing
end

for name, fn in pairs({DescribeOuting = DescribeOuting, DescribeRecommendation = DescribeRecommendation, DescribeRoute = DescribeRoute, SessionTime = SessionTime, UpdateMapMarker = UpdateMapMarker, UpdateOuting = UpdateOuting}) do F[name] = fn end
addon.NavigatorMotion.Install(S, F, {shown = shown, tickers = tickers, flight = flight})

local function SetTurnInMarkers(quests, mapType, targetMaps)
    for _, quest in ipairs(quests) do
        local marker, known
        if quest.readyToTurnIn then
            if integration.IsReady() then
                -- Cached per quest and set of shown maps (see Refresh).
                local maps = {}
                for id in pairs(targetMaps or {}) do maps[#maps + 1] = id end
                table.sort(maps)
                local key = quest.id .. ":" .. table.concat(maps, ",")
                local cached = S.insights.turnInMarkers and S.insights.turnInMarkers[key]
                if not cached then
                    local name
                    marker, known, name = addon.QuestieRoutes.GetOutdoorTurnInMarker(C_Map, mapType, targetMaps, quest.id)
                    if marker then marker.turnInName = name end
                    cached = {marker = marker or false, known = known or false}
                    if S.insights.turnInMarkers and marker then S.insights.turnInMarkers[key] = cached end
                end
                marker, known = cached.marker or nil, cached.known or nil
            end
            if not known and (quest.special or not S.questMarkers[quest.id] or #S.questMarkers[quest.id] == 0) then
                marker = addon.QuestLocation.GetOutdoorWaypoint(C_Map, C_QuestLog, mapType, targetMaps, quest.id)
            end
        end
        if marker then
            marker.outdoorTurnIn = true
            S.questMarkers[quest.id] = { marker }
        elseif quest.special then
            -- Keep completed special quests visible even without an outdoor pin.
            S.questMarkers[quest.id] = quest.readyToTurnIn and {} or nil
        end
    end
end

RefreshNearbyOffers = function(localMaps, targetMaps, mapType)
    S.insights.offersAt = SessionTime()
    local offers
    if S.settings.showQuestieOffers and S.tracker:IsVisible() and integration.IsReady() and UnitLevel then
        local level = addon.Client.Level()
        local active = S.shownQuests and F.GetQuestDestination(S.shownQuests[1].id)
        local offerAnchors = {}
        local plan = S.insights.excursion
        for index = plan and plan.index or 1, plan and #plan.stops or 0 do
            local stop = plan.stops[index]
            if stop.action == "accept" and not stop.done and #offerAnchors < 3 then offerAnchors[#offerAnchors + 1] = stop.target end
        end
        local scan = addon.Performance:Begin()
        offers = integration.GetNearbyOffers(C_Map, C_QuestLog, localMaps, targetMaps, mapType,
            level, S.settings.questieOfferRadius, active and active.target, true, offerAnchors)
        addon.Performance:Finish("offers:scan", scan)
    end
    offers = offers and addon.MixedQuestPlan.Filter(offers, S.insights.hiddenOffers,
        S.insights.excursion and S.insights.excursion.excludedOffers, S.insights.offerSuppressed)
    offers = offers and addon.RepeatablePolicy.Offers(offers, S.settings.repeatablePolicy)
    S.nearbyOffers = offers and #offers > 0 and offers or nil
    if offers then
        addon.PlanningInsights.AnnotateOffers(C_Map, offers, S.eligibleQuests, S.questMeasurements or {}, S.shownQuests and S.shownQuests[1],
            S.questCapacity)
    end
    local planStart = addon.Performance:Begin()
    local pickupPlan = addon.PickupPlanning.Build(C_Map, offers, S.eligibleQuests, S.questMeasurements or {},
        S.shownQuests and S.shownQuests[1], S.navigationSnapshot and S.navigationSnapshot.capacity or S.questCapacity,
        S.navigationSnapshot and S.navigationSnapshot.playerLevel or (addon.Client.Level()), S.navigationSnapshot and S.navigationSnapshot.feedback,
        S.navigationSnapshot and S.navigationSnapshot.chains, mapType, nil, S.navigationSnapshot and S.navigationSnapshot.finishers)
    if offers then
        local fresh
        S.seenRecommendedOffers, fresh = addon.TrackerState.NewOffers(S.seenRecommendedOffers, offers)
        S.tracker:SetNewOffers(fresh)
    end
    addon.Performance:Finish("offers:plan", planStart)
    if S.navigationSnapshot then S.navigationSnapshot.pickupPlanning = pickupPlan end
    S.insights.pickupPlanning = pickupPlan
    if S.navigationSnapshot then
        S.navigationSnapshot.brief = BuildDecisionBrief(S.navigationSnapshot, Enum and Enum.UIMapType)
        S.tracker:SetDecisionBrief(S.navigationSnapshot.brief)
    else
        S.tracker:SetDecisionBrief(BuildDecisionBrief({pickupPlanning = pickupPlan, capacity = S.questCapacity}, mapType))
    end
    S.tracker:SetPickupPlanning(pickupPlan)
    S.tracker:RenderNearbyOffers(S.nearbyOffers, S.settings.showQuestXP)
    F.UpdateDirectionTicker()
end

function addon.PauseExcursion()
    if S.insights.excursion then S.insights.excursion.running = false end
    if S.temporaryDetour and S.temporaryDetour.excursion then
        S.temporaryDetour, S.detourMeasurement = nil, nil
        S.tracker:SetDetour(nil)
    end
end
function addon.SyncExcursion(quests)
    if addon.RecoveryState and addon.RecoveryState.active then return end
    local plan = S.insights.excursion
    if not (plan and plan.running) then return end
    addon.ExcursionPlan.Sync(plan, quests, C_QuestLog and C_QuestLog.GetQuestObjectives,
        C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted, S.skippedQuestIDs)
    local stop = addon.ExcursionPlan.Current(plan)
    if stop and stop.action == "accept" then
        if S.questCapacity and S.questCapacity.full then plan.status = L.QuestLogFull addon.PauseExcursion() return end
        S.temporaryDetour = addon.TemporaryDetour.New(stop.target.mapID, stop.target.x, stop.target.y, L.ExcursionAction_accept)
        if not S.temporaryDetour then plan.status = L.ExcursionStale addon.PauseExcursion() return end
        S.temporaryDetour.name = L.ExcursionAction_accept .. ": " .. (stop.quest.title or "")
        S.temporaryDetour.excursion, S.temporaryDetour.questID = true, stop.quest.id
    elseif S.temporaryDetour and S.temporaryDetour.excursion then
        S.temporaryDetour, S.detourMeasurement = nil, nil S.tracker:SetDetour(nil)
    end
end

for name, fn in pairs({SessionTime = SessionTime}) do F[name] = fn end
addon.NavigatorGroup.Install(S, F, {shown = shown})

local function UpdateSharedItems()
    S.insights.sharedItems = addon.QuestInsights.SharedItems(S.eligibleQuests,
        function(id) return C_QuestLog.GetQuestObjectives and C_QuestLog.GetQuestObjectives(id) end,
        integration.GetObjectiveItemID, C_Item and C_Item.GetItemCount or GetItemCount, GetItemInfo)
end

-- Full refresh: the named stages in Core/RefreshPipeline.lua.
local function Refresh() F.RunRefresh() end
-- Forget remembered Questie lookups (turn-in positions, NPC data), e.g. after its data changed.
function addon.ClearQuestieCaches()
    integration.ClearResultCache()
    S.insights.chainCache = nil
    S.turnInLocations = {}
    S.insights.turnInMarkers = {}
    integration.ClearNpcCache()
end

-- Timed for /fqn perf ("refresh"); every caller uses this wrapped version.
local UntimedRefresh = Refresh
Refresh = function()
    local started = addon.Performance:Begin()
    UntimedRefresh()
    addon.Performance:Finish("refresh", started)
end

ScheduleRefresh = function()
    if not S.refreshPending then
        S.refreshPending = true
        -- In combat, coalesce bursts of quest-log events into fewer full rebuilds.
        C_Timer.After(InCombatLockdown and InCombatLockdown() and 1 or 0.1, addon.ErrorLog.Wrap("refresh", Refresh))
    end
end

-- Light path for bag, gear and mount changes: quest log and markers are unchanged.
local function RefreshItems()
    if S.refreshPending then return end
    if not (S.eligibleQuests and S.measurableQuestIDs and F.TrackingVisible()) then return ScheduleRefresh() end
    UpdateSharedItems()
    F.UpdateDistances()
    if RefreshNearbyOffers then RefreshNearbyOffers(S.distanceMaps, S.questTargetMaps, Enum and Enum.UIMapType) end
end

addon.NavigatorActions.Install(S, F, {flight = flight})

for name, fn in pairs({BuildDiagnostics = BuildDiagnostics, CanPinQuest = F.CanPinQuest, ClearMapMarker = ClearMapMarker, CurrentMapRoute = CurrentMapRoute, SelectQuest = F.SelectQuest, SessionTime = SessionTime}) do F[name] = fn end
addon.NavigatorQuestie.Install(S, F, {})

-- Quest context menu of the navigator and quest log (Core/NavigatorQuestMenu.lua).
for name, fn in pairs({
    ApplyQuestAction = F.ApplyQuestAction, CanPinQuest = F.CanPinQuest,
    ClearTemporaryFeedback = ClearTemporaryFeedback, OpenOfferMap = F.OpenOfferMap, OpenQuestMap = F.OpenQuestMap,
    OpenRouteStop = F.OpenRouteStop, RecordAccessChange = RecordAccessChange, ScheduleRefresh = ScheduleRefresh,
    SelectQuest = F.SelectQuest, SessionTime = SessionTime, ShowTargetReport = F.ShowTargetReport,
    SwitchCamp = F.SwitchCamp, ToggleQuestHold = F.ToggleQuestHold,
}) do F[name] = fn end
S.flight = flight
addon.NavigatorQuestMenu.Install(S, F)

-- Planning, outing, access point, notepad and skip actions of the navigator (Core/NavigatorPlanning.lua).
for name, fn in pairs({
    ApplyQuestAction = F.ApplyQuestAction, ClearTemporaryFeedback = ClearTemporaryFeedback,
    GetQuestDestination = F.GetQuestDestination, OpenRouteStop = F.OpenRouteStop,
    RecordAccessChange = RecordAccessChange, ScheduleRefresh = ScheduleRefresh, SelectQuest = F.SelectQuest,
    SessionTime = SessionTime, TrackingVisible = F.TrackingVisible, UpdateDirection = F.UpdateDirection,
    UpdateDirectionTicker = F.UpdateDirectionTicker, UpdateDistances = F.UpdateDistances,
}) do F[name] = fn end
addon.NavigatorPlanning.Install(S, F)
for name, fn in pairs({
    UpdateQuestLogButton = F.UpdateQuestLogButton, RenderEmpty = F.RenderEmpty, SetTurnInMarkers = SetTurnInMarkers,
    UpdateSharedItems = UpdateSharedItems, RefreshNearbyOffers = RefreshNearbyOffers,
    UpdateMapMarker = UpdateMapMarker, UpdateDistanceTicker = F.UpdateDistanceTicker, SyncGroup = F.SyncGroup,
}) do F[name] = fn end
for name, fn in pairs({
    BuildDecisionBrief = BuildDecisionBrief, DescribeDestination = DescribeDestination,
    DescribeRecommendation = DescribeRecommendation, GetFlightHint = GetFlightHint,
}) do F[name] = fn end
addon.NavigatorRender.Install(S, F, shown)
addon.RefreshPipeline.Install(S, F)
addon.NavigatorHints.Install(S, F)
addon.NavigatorHub.Install(S, F)
addon.NavigatorAdvice.Install(S, F)
addon.NavigatorComfort.Install(S, F)
addon.NavigatorLog.Install(S, F)
addon.NavigatorNavi.Install(S, F)
addon.NavigatorHelp.Install(S, F)
addon.NavigatorField.Install(S, F)
addon.NavigatorWays.Install(S, F)
addon.NavigatorChronicle.Install(S, F)
addon.NavigatorStage.Install(S, F)
addon.NavigatorCalm.Install(S, F)
addon.NavigatorPace.Install(S, F)
addon.NavigatorLookahead.Install(S, F)
addon.NavigatorJourney.Install(S, F)
addon.NavigatorToolkit.Install(S, F)
addon.NavigatorCompanion.Install(S, F)
addon.NavigatorDiscovery.Install(S, F)

local function RegisterSettings()
    return addon.SettingsController.Register({
        getTracker = function() return S.tracker end,
        ShowZones = F.ShowZones, ShowFixture = F.ShowFixture,
        ShowPlanning = F.ShowPlanning,
        ShowFeedback = F.ShowFeedback, ShowProfiles = F.ShowProfiles, UpdateMapMarker = UpdateMapMarker,
        ShowHistory = function() addon.ShowUndoHistory(addon.Undo) end, ShowLevelChanges = F.ShowLevelChanges,
        settings = S.settings,
        ShowSession = ShowSession,
        ShowAccessManager = F.ShowAccessManager,
        ShowNotepad = F.ShowNotepad,
        UpdateQuestieTicker = F.UpdateQuestieTicker,
        ScheduleRefresh = ScheduleRefresh,
        SetDisplayMode = SetDisplayMode,
        UpdateDirectionTicker = F.UpdateDirectionTicker,
        RestoreAvoidedObjectives = F.RestoreAvoidedObjectives,
        ShowDiagnostics = ShowDiagnostics,
        DEFAULT_OPACITY = LIMITS.DEFAULT_OPACITY,
        DEFAULT_OFFER_RADIUS = LIMITS.DEFAULT_OFFER_RADIUS,
        MAX_OFFER_RADIUS = LIMITS.MAX_OFFER_RADIUS,
    })
end

SetDisplayMode = function(mode)
    local wasArrowOnly = S.settings.displayMode == "arrow"
    S.settings.displayMode = mode
    S.settings.hidden = mode ~= "full"
    local wasShown = S.tracker:IsShown()
    S.tracker:SetShown(mode == "full")
    if wasShown == S.tracker:IsShown() then
        F.UpdateDistanceTicker()
        F.UpdateQuestieTicker()
    end
    if mode == "full" and wasArrowOnly then ScheduleRefresh() end
    if S.targetMarks then S.targetMarks:Refresh() end
end

local function CycleDisplayMode()
    if S.settings.displayMode == "full" then
        SetDisplayMode(S.settings.showDirectionArrow and "arrow" or "off")
    elseif S.settings.displayMode == "arrow" then
        SetDisplayMode("off")
    else
        SetDisplayMode("full")
    end
end

local function ToggleTracker()
    SetDisplayMode(S.tracker:IsShown() and "off" or "full")
end

local function OpenSettings()
    addon.ShowQuickSettings(addon.SettingsController.catalog, S.settings,
        function() Settings.OpenToCategory(S.settingsCategory:GetID()) end, F.ShowPlanning, F.ShowFeedback, F.ShowProfiles,
        function() addon.ShowUndoHistory(addon.Undo) end)
end

local function AddonVersion()
    return C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata(addonName, "Version")
end

local function InitializeWorkspace(character)
    S.workspace = addon.PlanningRuntime.New(character, S.settings, {
        priority = function() return S.manualQuestID, S.heldQuest end,
        -- Safe route order (setting): risky quests go last when the detour is small.
        danger = function(id)
            if S.settings.safeRouteOrder ~= true then return false end
            for _, quest in ipairs(S.eligibleQuests or {}) do
                if quest.id == id then return addon.Comfort.Danger(quest, addon.Client.Level()) ~= nil end
            end
            return false
        end,
        read = function()
            return {quests = addon.QuestLog.Read(C_QuestLog), offers = S.nearbyOffers, skipped = S.skippedQuestIDs,
                measurements = S.questMeasurements, turnInTour = S.navigationSnapshot and S.navigationSnapshot.turnInTour,
                repeatablePolicy = S.settings.repeatablePolicy}
        end,
        select = function(id, policy)
            if id and not F.CanPinQuest(id) then return false end
            if policy == "complete" or policy == "turnIn" then F.ApplyQuestAction("prioritize", {id = id, turnIn = policy == "turnIn"})
            else F.SelectQuest(id) end
            return true
        end,
        destination = F.GetQuestDestination, restore = F.RestoreQuest, map = F.OpenRouteStop,
        changed = ScheduleRefresh,
        prepareStart = function() addon.PauseExcursion() S.temporaryDetour, S.detourMeasurement = nil, nil S.tracker:SetDetour(nil) end,
        cancelReturn = function()
            if S.temporaryDetour and S.temporaryDetour.tourReturn then S.temporaryDetour, S.detourMeasurement = nil, nil S.tracker:SetDetour(nil) end
        end,
    })
end

local function RunSelfTest()
    local mapID = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
    local position = mapID and addon.Client.MapPosition(mapID)
    local quests = addon.QuestLog.Read(C_QuestLog)
    local text = addon.SelfTest.Run(getfenv and getfenv(1) or _G, {version = AddonVersion(),
        build = GetBuildInfo and select(1, GetBuildInfo()), locale = GetLocale and GetLocale(),
        mapID = mapID or "none", position = position ~= nil, quests = quests and #quests})
    addon.ShowTextWindow("selftest", text, L.SelfTestTitle, L.SelfTestHelp)
end
F.RunSelfTest = RunSelfTest

local function ShowSetup(done)
    return addon.ShowSetup(S.settings, {catalog = addon.SettingsController.catalog, done = done,
        questie = C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded("Questie") and true or false,
        setDisplayMode = SetDisplayMode})
end

-- Registration of all /fqn commands (Core/NavigatorCommands.lua).
for name, fn in pairs({
    AddonVersion = AddonVersion, CaptureSessionXP = CaptureSessionXP, OpenSettings = OpenSettings,
    ScheduleRefresh = ScheduleRefresh, SessionTime = SessionTime, ShowDiagnostics = ShowDiagnostics,
    ShowSession = ShowSession, ShowSetup = ShowSetup, ShowTargetReport = F.ShowTargetReport,
    ToggleTracker = ToggleTracker, UpdateMapMarker = UpdateMapMarker,
}) do F[name] = fn end
addon.NavigatorCommands.Install(S, F)

local function AddonLoaded(name)
    if name == addonName and not S.tracker then
        S.settings = ForeverQuestNavigatorDB
        S.insights.hadSettings = type(S.settings) == "table" and next(S.settings) ~= nil
        if type(S.settings) ~= "table" then
            S.settings = {}
            ForeverQuestNavigatorDB = S.settings
        end
        addon.SettingsDefaults.Normalize(S.settings, LIMITS, not S.insights.hadSettings)
        if type(S.settings.errorLog) ~= "table" then S.settings.errorLog = {} end
        addon.ErrorLog.Attach(S.settings.errorLog)
        addon.ErrorLog.version = AddonVersion()
        addon.UI.iconLabels = S.settings.iconLabels ~= false
        addon.CanvasMarkers.showLine = S.settings.showRouteLine ~= false
        if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then
            pcall(C_ChatInfo.RegisterAddonMessagePrefix, addon.GroupSync.PREFIX)
        end
        addon.SetLanguage(S.settings.language)
        S.insights.lastLevel = addon.Client.Level()
        addon.UI.Theme.Apply(S.settings.highContrast, S.settings.theme, S.settings.reducedColors)
        addon.UI.Theme.SetColorblind(S.settings.colorblindColors)
        addon.activePalette = S.settings.colorPalette
        F.StartWays()
        F.StartChronicle()
        F.StartStage()
        F.StartCalm()
        F.StartJourney()
        F.StartToolkit()
        F.StartCompanion()
        F.StartDiscovery()
        addon.UI.Theme.SetAccent(S.settings.accentColor)
        addon.UI.SetLargeControls(S.settings.largeControls)
        F.LoadSkippedQuests()
        local character = addon.SettingsDefaults.NormalizeCharacter(ForeverQuestNavigatorCharacterDB)
        -- Own appearance per character (if chosen); account values come back at logout.
        S.accountProfile = addon.CharacterProfile.Apply(S.settings, character)
        if S.accountProfile then addon.UI.Theme.Apply(S.settings.highContrast, S.settings.theme, S.settings.reducedColors) end
        character.valueModel = addon.QuestValue.Model(character.valueModel)
        S.valueModel = character.valueModel
        InitializeWorkspace(character)
        S.questNotes, S.targetCorrections = character.questNotes, character.targetCorrections
        S.insights.laterQuests, S.insights.knownVendors = character.laterQuests, character.knownVendors
        S.insights.hiddenOffers, S.savedAccessPoints = character.hiddenOffers, character.accessPoints
        S.session = addon.Session.New(character.session, SessionTime())
        S.insights.offerRecap = S.session:ShouldOfferRecap(WallClock(), 1800)
        character.session = S.session.data
        flight.confirmedPoints, flight.routes = character.confirmedFlightPoints, character.flightRoutes

        S.settingsCategory = RegisterSettings()
        local version = C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata(addonName, "Version")
        S.insights.updateVersion = addon.ReleaseNotes.Initialize(S.settings, version, S.insights.hadSettings)
        S.tracker = addon.CreateQuestTracker(S.settings, {
            skip = F.SkipQuest,
            resetSkips = F.ResetSkips,
            restore = F.RestoreQuest,
            resumeAutoSelect = function() F.SelectQuest(nil) end,
            toggleQuestHold = F.ToggleQuestHold,
            getQuestHold = function() return S.heldQuest ~= nil end,
            openSettings = OpenSettings,
            openFinder = function() addon.OpenWorkspace("finder") end,
            openQuestMap = F.OpenQuestMap,
            openQuestMenu = F.OpenQuestMenu,
            openOfferMap = F.OpenOfferMap,
            openRouteStop = F.OpenRouteStop,
            selectObjective = F.SelectObjective,
            avoidObjective = F.AvoidObjective,
            restoreAvoidedObjectives = F.RestoreAvoidedObjectives,
            hideTracker = function() SetDisplayMode("off") end,
            refreshMeasurements = F.UpdateDistances,
            questTarget = function(id) local destination = F.GetQuestDestination(id) return destination and destination.target end,
        }, version)
        S.tracker:UpdateListSettings()
        BINDING_HEADER_FOREVERQUESTNAVIGATOR = "Forever Quest Navigator"
        BINDING_NAME_FOREVERQUESTNAVIGATOR_TOGGLE = L.BindingToggle
        BINDING_NAME_FOREVERQUESTNAVIGATOR_MAP = L.BindingMap
        BINDING_NAME_FOREVERQUESTNAVIGATOR_HOLD = L.BindingHold
        BINDING_NAME_FOREVERQUESTNAVIGATOR_PLAN = L.BindingPlan
        BINDING_NAME_FOREVERQUESTNAVIGATOR_CAMP = L.BindingCamp
        BINDING_NAME_FOREVERQUESTNAVIGATOR_FEEDBACK = L.BindingFeedback
        BINDING_NAME_FOREVERQUESTNAVIGATOR_MENU = L.BindingMenu
        BINDING_NAME_FOREVERQUESTNAVIGATOR_NEXT = L.BindingNext
        BINDING_NAME_FOREVERQUESTNAVIGATOR_MARKS = L.BindingMarks
        _G["BINDING_NAME_CLICK ForeverQuestNavigatorMarkNext:LeftButton"] = L.BindingMarkNext
        _G["BINDING_NAME_CLICK ForeverQuestNavigatorMarkTurnIn:LeftButton"] = L.BindingMarkTurnIn
        _G["BINDING_NAME_CLICK ForeverQuestNavigatorSmartAction:LeftButton"] = L.BindingSmart
        ForeverQuestNavigator_HandleBinding = function(action)
            if action == "toggle" then ToggleTracker()
            elseif action == "map" then
                local quest = S.shownQuests and S.shownQuests[1]
                if quest then F.OpenQuestMap(quest.id) end
            elseif action == "hold" then F.ToggleQuestHold()
            elseif action == "plan" then F.ShowPlanning()
            elseif action == "feedback" then F.ShowFeedback()
            elseif action == "camp" then F.SwitchCamp(S.shownQuests and S.shownQuests[1] and S.shownQuests[1].id)
            elseif action == "menu" then addon.ShowCommandMenu(S.settings)
            elseif action == "marks" then addon.ToggleTargetMarks()
            elseif action == "next" then
                -- Cycles through the shown recommendations; presses within 10 s continue the same cycle.
                local cycle, now = S.insights.questCycle, SessionTime()
                if not cycle or now - cycle.at > 10 then
                    cycle = {ids = {}, index = 1}
                    for _, quest in ipairs(S.shownQuests or {}) do cycle.ids[#cycle.ids + 1] = quest.id end
                end
                cycle.at = now
                if #cycle.ids > 1 then
                    cycle.index = cycle.index % #cycle.ids + 1
                    F.SelectQuest(cycle.ids[cycle.index])
                end
                S.insights.questCycle = cycle
            end
        end
        F.AddQuestLogMenu()
        local function UpdateTrackers()
            F.UpdateDistanceTicker()
            F.UpdateQuestieTicker()
        end
        S.tracker:HookScript("OnShow", UpdateTrackers)
        S.tracker:HookScript("OnHide", UpdateTrackers)

        addon.EventController.RegisterRuntime(events)

        F.RegisterCommands()
        SLASH_FOREVERQUESTNAVIGATOR1 = "/fqn"
        SlashCmdList.FOREVERQUESTNAVIGATOR = function(message)
            addon.Commands.Dispatch(message, S.settings.simpleNavigator)
        end

        F.ConnectQuestie()
        addon.ConfigureUXHub()
        ScheduleRefresh()
    elseif S.tracker and name == "Questie" then
        F.ConnectQuestie()
    end
    if S.tracker then F.AddQuestLogButton() end
end

events:RegisterEvent("ADDON_LOADED")
addon.EventController.Bind(events, {
    recovery = addon.UpdateRecovery,
    captureXP = CaptureSessionXP,
    turnIn = function(arg, rewardXP)
        if S.atlasRunner then S.atlasRunner:Invalidate() end
        if S.insights.levelHold and S.insights.levelHold.id == arg then S.insights.levelHold = nil end
        S.insights.lastTurnIn, S.insights.turnInUntil = arg, SessionTime() + 10
        addon.ExcursionPlan.HandedIn(S.insights.excursion, arg, rewardXP)
        if not S.session then return end
        local title
        for _, quest in ipairs(S.eligibleQuests or {}) do if quest.id == arg then title = quest.title break end end
        S.session:TurnIn(arg, title, rewardXP, GetRealZoneText and GetRealZoneText() or nil, WallClock())
        if F.PaceQuest then F.PaceQuest(rewardXP) end
        local character = ForeverQuestNavigatorCharacterDB
        if character then
            character.milestones = character.milestones or {}
            local mark = addon.Milestones.TurnIn(character.milestones, addon.Milestones.Day(WallClock()))
            if mark then addon.Hint("milestones", L.MilestoneDaily:format(mark), "success") end
        end
        S.session:Save(SessionTime(), WallClock())
        S.comfort.leftoverDue = SessionTime() + 3
    end,
    saveSession = function()
        if S.session then S.session:Save(SessionTime(), WallClock()) end
        if S.workspace then S.workspace:Save() end
        addon.CharacterProfile.Store(S.settings, ForeverQuestNavigatorCharacterDB, S.accountProfile)
    end,
    hearthBound = function() F.RecordHearth() end,
    questComplete = function() if F.QuestCompleteHint then F.QuestCompleteHint() end end,
    -- WoW blocked a protected action and blames FQN: remember the function name (shown in
    -- /fqn problem) and name it once in chat, so the cause can be found.
    actionBlocked = function(event, blockedAddon, action)
        if addon.ErrorLog.Blocked(event, blockedAddon, action, addonName, GetServerTime and GetServerTime() or nil) then
            print("FQN | " .. L.BlockedAction:format(tostring(action or "?")))
        end
    end,
    -- Turn-ins, accepted/removed quests and loaded quest data can change chains and Questie results.
    questDataChanged = function()
        S.insights.questDataVersion = (S.insights.questDataVersion or 0) + 1
        integration.ClearResultCache()
    end,
    loaded = AddonLoaded,
    hasMeasurements = function() return S.measurableQuestIDs ~= nil end,
    visible = F.TrackingVisible,
    measure = F.UpdateDistances,
    levelUp = function(level)
        if S.atlasRunner then S.atlasRunner:Invalidate() end
        local character = ForeverQuestNavigatorCharacterDB
        if character and type(level) == "number" then
            character.levelLog = character.levelLog or {}
            addon.LevelLog.Tick(character.levelLog, SessionTime())
            local entry = addon.LevelLog.Record(character.levelLog, level - 1, GetRealZoneText and GetRealZoneText() or nil, WallClock())
            if F.JourneyLevelUp then F.JourneyLevelUp(level, entry) end
        end
        if type(level) == "number" and level % 2 == 0 and S.settings.showLevelHints ~= false then
            addon.Hint("showLevelHints", L.TrainerReminder:format(level))
        end
        if S.shownQuests and S.shownQuests[1] then S.insights.levelHold = {id = S.shownQuests[1].id, untilTime = SessionTime() + 60} end
        S.outing, S.distanceOrder = nil, nil
        if type(level) == "number" and level > 0 then
            if S.insights.lastLevel and S.insights.lastLevel > 0 and level > S.insights.lastLevel then
                S.insights.pendingLevel = {before = S.insights.lastLevel, after = level}
            end
            if not S.insights.lastLevel or level > S.insights.lastLevel then S.insights.lastLevel = level end
        end
    end,
    enterWorld = function()
        if S.insights.offerRecap and S.session then
            S.insights.offerRecap = nil
            addon.NoticeQueue.Push("recap", 40, function()
                return addon.ShowSessionRecapNotice(S.session:Recap(SessionTime(), SuggestZone()), {
                    open = ShowSession,
                    reset = function() addon.Commands.Dispatch("session reset") end,
                })
            end)
        end
        F.AddQuestLogButton()
        if not S.minimapButton then
            S.minimapButton = addon.CreateMinimapButton(S.settings, CycleDisplayMode, OpenSettings)
        end
        if S.settings.showTargetMarks and not S.targetMarks then addon.ToggleTargetMarks(true) end
        addon.NameplateMarks.Start(F.TargetMarkEntries, S.settings)
        -- One key for the next useful action, and the optional fade in cities and on flights.
        addon.SmartKey.Start(function()
            return S.tracker and S.tracker.questItem and S.tracker.questItem.hint, F.TargetMarkEntries()
        end, function()
            local quest = S.shownQuests and S.shownQuests[1]
            if quest then F.OpenQuestMap(quest.id) end
        end)
        addon.SmartKey.StartFade(S.settings, function() return {S.tracker, S.tracker and S.tracker.navigation} end)
        F.AtlasRunner()
        addon.Integrations.Start(S.settings, S.tracker)
        if addon.MinimapStatus then addon.MinimapStatus.Start(S.settings) end
        -- Entering a dungeon: which open quests belong there. Leaving: next turn-in (announced
        -- once the navigator has measured again, see UpdateFlightState).
        S.insights.instance = S.insights.instance or {}
        local inside = IsInInstance and IsInInstance() == true
        local change = addon.InstanceQuests.Transition(S.insights.instance, inside, inside and GetInstanceInfo and GetInstanceInfo() or nil)
        if change == "enter" then
            local text = addon.InstanceQuests.Summary(addon.QuestLog.Read(C_QuestLog), S.insights.instance.name, L)
            if text then addon.Hint("instanceQuests", text) end
        elseif change == "leave" then
            S.insights.leftInstance = true
        end
        if S.workspace and S.workspace.pending and not S.workspace.announced then
            S.workspace.announced = true print("FQN | " .. L.ResumeOffer)
        end
    end,
    introduction = function()
        -- Automatic windows go through the notice queue: one at a time, never in combat or on a taxi.
        local Queue = addon.NoticeQueue
        local function Introduction()
            Queue.Push("introduction", 20, function() return addon.ShowIntroduction(S.settings) end)
        end
        if S.settings and not S.settings.introSeen then
            if not S.insights.hadSettings and not S.settings.setupDone then
                Queue.Push("setup", 10, function() return ShowSetup(Introduction) end)
            else Introduction() end
        end
        if S.settings and S.settings.introSeen and S.insights.updateVersion and not addon.DemoMode.IsActive() then
            local version = S.insights.updateVersion
            S.insights.updateVersion = nil
            if S.settings.showUpdateNotes then
                Queue.Push("updateNotes", 30, function() return addon.ShowReleaseNotes(S.settings, version) end)
            else S.settings.lastSeenVersion = version end
        end
    end,
    taxi = function(event)
        addon.NoticeQueue.Pump()
        if event == "TAXIMAP_OPENED" then flight.taxiMapOpen = true end
        if event == "TAXIMAP_CLOSED" or event == "PLAYER_ENTERING_WORLD" then flight.taxiMapOpen = false F.NaviTaxiClosed() end
        if event == "TAXIMAP_OPENED" then F.NaviTaxiOpened() end
        if flight.taxiMapOpen and (event == "TAXIMAP_OPENED" or event == "TAXI_NODE_STATUS_CHANGED") then
            ConfirmFlightPoints()
        end
    end,
    removeQuest = function(id)
        S.temporaryFeedback[id] = nil
        S.campAvoidance[id] = nil
        S.skippedQuestIDs[id] = nil
        if S.manualQuestID == id then S.manualQuestID, S.heldQuest = nil, nil end
    end,
    updateQuestLog = F.UpdateQuestLogButton,
    refresh = ScheduleRefresh,
    refreshItems = RefreshItems,
    refreshGroup = function()
        if addon.GroupSync.Prune(F.GroupMembers()) then S.insights.groupAdvice = nil end
        if S.settings and S.settings.groupSync then addon.GroupSync.MarkDirty() F.SyncGroup() end
        ScheduleRefresh()
    end,
    addonMessage = function(prefix, text, _, sender)
        if prefix ~= addon.GroupSync.PREFIX or not (S.settings and S.settings.groupSync) then return end
        local name = Ambiguate and type(sender) == "string" and Ambiguate(sender, "none") or sender
        if type(text) == "string" and text:sub(1, 3) == "H1|" then F.ReceiveAsk(name, text) return end
        if type(text) == "string" and text:sub(1, 3) == "T1|" then
            local stops = F.GroupMembers()[name] and addon.GroupSync.DecodeTour(text)
            if stops then addon.NoticeQueue.Push("tourOffer", 35, function() return addon.ShowTourOffer(name, stops, F.AdoptTour) end) end
            return
        end
        if addon.GroupSync.Receive(name, text, F.GroupMembers(), SessionTime()) then
            S.insights.groupAdvice = nil
            if S.measurableQuestIDs and F.TrackingVisible() then F.UpdateDistances() end
        end
    end,
    itemRewardsUpdated = function()
        if addon.QuestRewards.HasPending() then addon.QuestRewards.Clear() return true end
    end,
})
-- ScheduleRefresh is assigned after its forward declaration; the extracted modules call it through F.
F.ScheduleRefresh = ScheduleRefresh
