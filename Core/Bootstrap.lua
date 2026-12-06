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
local GetQuestDestination
local UpdateQuestLogButton
local RefreshNearbyOffers
local AdoptTour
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
    if S.settings.showRouteMarkers ~= false and S.shownQuests and S.shownQuests[1].id == id then return OutingMapRoute() or shown.routePreview end
    local destination = GetQuestDestination and GetQuestDestination(id)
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
        S.session:CaptureXP(addon.Client.Level(), addon.Client.XP(), addon.Client.XPMax())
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
        addon.Client.XP(), addon.Client.XPMax(), average)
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
    local destination = GetQuestDestination(S.markedQuestID)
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
    local quest = S.shownQuests and S.shownQuests[1]
    local measurement = quest and S.questMeasurements and S.questMeasurements[quest.id]
    local loaded = C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded("Questie")
    local markers = addon.GetMapMarkerStatus()
    local report = addon.ProblemReport.Build({version = C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata(addonName, "Version"),
        quest = quest, marker = measurement and measurement.marker, yards = measurement and measurement.yards,
        level = addon.Client.Level(), manual = S.manualQuestID ~= nil,
        decision = S.navigationSnapshot and S.navigationSnapshot.decision, questieLoaded = loaded, questieReady = not not integration.IsReady(),
        markerCount = markers.count, tourStops = S.workspace and #S.workspace.plan.stops, errors = addon.ErrorLog.Summary()})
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

local function FlightStep(quest)
    return addon.FlightPoints.Step(quest, quest and S.questMeasurements and S.questMeasurements[quest.id], C_QuestLog)
end

local function UpdateFlightState()
    local recovery = addon.UpdateRecovery()
    if recovery and recovery.active then
        S.combatQuestID = nil S.tracker:SetCombatView(false)
        if F.DeathHint then F.DeathHint(recovery) end
        return
    end
    if S.comfort.deathHinted and F.DeathHint then F.DeathHint(nil) end
    local onTaxi = UnitOnTaxi and UnitOnTaxi("player")
    local flying = onTaxi == true or onTaxi == 1
    if flying ~= flight.active then
        flight.active = flying
        flight.questID = flying and S.shownQuests and S.shownQuests[1] and S.shownQuests[1].id or nil
    end
    S.tracker:SetFlightView(flying, FlightStep(S.shownQuests and S.shownQuests[1]))
    local fighting = InCombatLockdown and InCombatLockdown() == true
    S.insights.engagement = nil
    if fighting then
        local matches = addon.ObjectivePresence.Engaged({guid = UnitGUID, canAttack = UnitCanAttack, dead = UnitIsDeadOrGhost,
            same = UnitIsUnit, threat = UnitThreatSituation}, S.insights.combatMarkers or S.questMarkers, S.eligibleQuests, C_QuestLog, S.avoidedObjectives, S.objectiveLock)
        local current = S.shownQuests and S.shownQuests[1] and S.shownQuests[1].id
        local selected = current and matches[current] and current or S.combatQuestID and matches[S.combatQuestID] and S.combatQuestID
        if not selected then for _, q in ipairs(S.eligibleQuests or {}) do if matches[q.id] then selected = q.id break end end end
        if selected then S.insights.engagement = matches[selected] end
        local explicit = S.manualQuestID or S.objectiveLock or addon.ExcursionPlan.Current(S.insights.excursion) or S.workspace and S.workspace:Current() or S.temporaryDetour
        if explicit then S.combatQuestID = nil
        elseif selected then
            S.combatQuestID = selected
        elseif not S.combatQuestID and S.settings.quietNavigation ~= false then S.combatQuestID = current end
    end
    if not fighting then S.combatQuestID = nil end
    S.tracker:SetCombatView(fighting == true and S.settings.quietNavigation ~= false)
    S.tracker:SetInstanceView(S.settings.quietInstances ~= false and IsInInstance and IsInInstance() == true)
    S.tracker:SetMountedView(S.settings.compactWhileMounted ~= false and not flying and IsMounted ~= nil and not not IsMounted())
    F.QuestHints()
    if F.ComfortHints then F.ComfortHints() end
    if S.insights.leftInstance and S.questMeasurements and S.eligibleQuests then
        S.insights.leftInstance = nil
        local text = addon.InstanceQuests.NextTurnIn(S.eligibleQuests, S.questMeasurements, L)
        if text then addon.Notice(text, "success") end
    end
    if fighting or flying then addon.HideLevelNotice() end
end

local function UpdateDirection()
    if addon.DemoMode.IsActive() then return end
    local performanceStart = addon.Performance:Begin()
    UpdateFlightState()
    local recovery = addon.RecoveryState
    if recovery and recovery.active then
        local m = recovery.ghost and recovery.target and addon.TemporaryDetour.Measure(C_Map, recovery.target)
        if recovery.target and not m then recovery.target.world = nil end
        local facing = addon.Client.Facing()
        local right, forward = addon.QuestLocation.GetRelativeDirection(m, facing)
        S.tracker:RenderRecovery(recovery, m, right, forward)
        S.tracker:RenderRowDirections(nil)
        addon.Performance:Finish("direction", performanceStart)
        return
    end
    local returnPoint = S.workspace and S.workspace:ReturnTarget()
    if returnPoint and not S.temporaryDetour and not S.manualQuestID and not S.combatQuestID and not flight.active
        and addon.TemporaryDetour.IsOutdoor(C_Map, Enum and Enum.UIMapType, returnPoint.mapID) then
        S.temporaryDetour = addon.TemporaryDetour.New(returnPoint.mapID, returnPoint.x, returnPoint.y, returnPoint.name)
        S.temporaryDetour.tourReturn = true
    end
    if S.temporaryDetour then
        S.detourMeasurement = addon.TemporaryDetour.Measure(C_Map, S.temporaryDetour)
        if S.detourMeasurement and S.detourMeasurement.yards <= 12 and not S.temporaryDetour.excursion and not flight.active and not (IsInInstance and IsInInstance()) then
            if S.temporaryDetour.tourReturn and S.workspace then S.workspace:Arrived() end
            S.temporaryDetour, S.detourMeasurement = nil, nil
            S.tracker:SetDetour(nil)
            addon.Notice(L.DetourReturned)
            ScheduleRefresh()
        else
            S.tracker:SetDetour(S.temporaryDetour, S.detourMeasurement)
        end
    end
    local facing
    local inInstance = IsInInstance and IsInInstance()
    if not inInstance and not flight.active and GetPlayerFacing then
        facing = addon.Client.Facing()
    end
    local right, forward = addon.QuestLocation.GetRelativeDirection(S.temporaryDetour and S.detourMeasurement or S.activeDirection, facing)
    local active = S.shownQuests and S.shownQuests[1]
    local measurement = active and S.questMeasurements and S.questMeasurements[active.id]
    local arrived
    S.arrivalState, arrived = addon.TrackerState.Arrival(S.arrivalState, active, measurement)
    local here = active and S.navigationSnapshot and S.navigationSnapshot.presence and S.navigationSnapshot.presence[active.id]
    local engaged = active and S.insights.engagement and S.insights.engagement.questID == active.id
    local working = here ~= nil or engaged
    local status
    if flight.active then
        status, arrived, S.arrivalState = FlightStep(active), false, nil
    elseif inInstance then
        status = L.NavigationInstance
    elseif engaged then status = L.QuestEnemyEngaged
    elseif not measurement then
        status = active and next(S.avoidedObjectives[active.id] or {}) and L.NavigationAvoided or L.NavigationUnknown
    elseif here then status = L.QuestSpawnNeighborhood
    elseif arrived then
        status = addon.NavigationHints.NextAction(active, measurement and measurement.marker, S.tracker:GetQuestItemHint())
    elseif not right then
        status = L.NavigationFacingUnavailable
    end
    if S.temporaryDetour then
        arrived = false
        status = flight.active and L.FlightGeneric or inInstance and L.NavigationInstance or not S.detourMeasurement and L.NavigationUnknown
            or S.temporaryDetour.tourReturn and L.ReturnJourney
            or S.temporaryDetour.excursion and (L.ExcursionCurrent .. ": " .. S.temporaryDetour.name) or L.DetourActive
    end
    if arrived or working or inInstance or flight.active then right, forward = nil, nil end
    if S.navigationSnapshot then S.navigationSnapshot.arrived, S.navigationSnapshot.flying = arrived or working, flight.active end
    S.tracker:SetJourneyPhase(flight.active and "flight" or active and active.readyToTurnIn and "turnIn" or (arrived or working) and "work" or "travel")
    S.tracker:RenderDirection(right, forward, status, arrived and not inInstance, working)
    addon.MinimapArrow.Update(S.settings, right, forward, facing)
    S.tracker:RenderRowDirections(facing)
    local report = S.insights.levelReport
    if report and not report.notified and #report.entries > 0 then
        if S.settings.showLevelHints == false or SessionTime() > report.deadline then report.notified = true
        elseif not flight.active and not (InCombatLockdown and InCombatLockdown())
            and (S.tracker:IsVisible() or S.settings.displayMode == "arrow") then
            report.notified = true
            addon.ShowLevelNotice(#report.entries, function() addon.OpenAdventure("level") end,
                S.tracker:IsVisible() and S.tracker or S.tracker.navigation)
        end
    end
    addon.Performance:Finish("direction", performanceStart)
end

local function TrackingVisible()
    return S.tracker:IsVisible() or S.settings.displayMode == "arrow"
end

local function UpdateDirectionTicker()
    if TrackingVisible() and (S.settings.showDirectionArrow or S.settings.minimapArrow or S.temporaryDetour or (S.workspace and S.workspace:ReturnTarget()) or addon.RecoveryState and addon.RecoveryState.active) then
        UpdateDirection()
        local canRotate = addon.RecoveryState and addon.RecoveryState.active or
            (((S.settings.showDirectionArrow or S.settings.minimapArrow) and GetPlayerFacing and (S.measurableQuestIDs or S.nearbyOffers) or S.temporaryDetour)
                and not flight.active and not (IsInInstance and IsInInstance()))
        if canRotate and not tickers.direction then
            tickers.direction = C_Timer.NewTicker(0.2, addon.ErrorLog.Wrap("direction", UpdateDirection))
        elseif not canRotate and tickers.direction then
            tickers.direction:Cancel()
            tickers.direction = nil
        end
        return
    end

    if tickers.direction then
        tickers.direction:Cancel()
        tickers.direction = nil
    end
    S.tracker:RenderDirection()
    addon.MinimapArrow.Update(S.settings)
    S.tracker:RenderRowDirections()
end

local function UpdateDistances(force)
    UpdateFlightState()
    if addon.RecoveryState and addon.RecoveryState.active then return end
    local origin = addon.MovementGate.Sample(C_Map)
    local phase = tostring(flight.active) .. ":" .. tostring(S.combatQuestID) .. ":" .. tostring(IsInInstance and IsInInstance())
    if S.insights.levelHold and SessionTime() >= S.insights.levelHold.untilTime then S.insights.levelHold = nil end
    local deadline = S.insights.levelHold and S.insights.levelHold.untilTime
    for _, entry in pairs(S.temporaryFeedback) do if not deadline or entry.untilTime < deadline then deadline = entry.untilTime end end
    for _, entries in pairs(S.campAvoidance) do
        for _, entry in ipairs(entries) do if not deadline or entry.untilTime < deadline then deadline = entry.untilTime end end
    end
    local current = S.navigationSnapshot and S.navigationSnapshot.activeMeasurement
    if force == false and not addon.MovementGate.ShouldUpdate(S.movementState, origin, phase,
        current and current.yards <= 50, deadline, SessionTime()) then
        if addon.Performance.enabled then addon.Performance.skipped = addon.Performance.skipped + 1 end
        return
    end
    if S.measurableQuestIDs and not S.refreshPending then
        S.movementState = {point = origin, phase = phase, deadline = deadline}
        local performanceStart = addon.Performance:Begin()
        local snapshot = addon.NavigationController.Compute({
            mapAPI = C_Map, mapType = Enum and Enum.UIMapType, questAPI = C_QuestLog,
            playerLevel = addon.Client.Level(), questieReady = integration.IsReady(),
            distanceOrder = S.distanceOrder,
            flying = flight.active or S.combatQuestID ~= nil, manual = S.manualQuestID ~= nil or addon.ExcursionPlan.Current(S.insights.excursion) ~= nil, routeChains = S.routeChains,
            onTaxi = flight.active, detour = S.temporaryDetour ~= nil,
            feedback = S.temporaryFeedback, now = SessionTime(),
            groupCounts = addon.GroupSync.Showing(S.settings) and addon.GroupSync.Counts() or nil,
            campAvoidance = S.campAvoidance,
            previousCamps = S.insights.previousCamps,
            previousPresence = S.insights.presence,
            capacity = S.questCapacity,
            xpNeeded = addon.QuestLog.GetXPToNextLevel(),
            questMarkers = S.questMarkers,
            measurableQuestIDs = S.measurableQuestIDs,
            distanceMaps = S.distanceMaps,
            previousObjectives = S.previousObjectives,
            objectiveLock = S.objectiveLock,
            avoidedObjectives = S.avoidedObjectives,
            eligibleQuests = S.eligibleQuests,
            savedAccessPoints = S.savedAccessPoints,
            passedAccessPoints = S.passedAccessPoints,
            turnInLocations = S.turnInLocations,
            questTargetMaps = S.questTargetMaps,
            valueModel = S.valueModel,
            sharedQuests = S.insights.sharedCounts,
        })
        addon.Performance:Finish("planning", performanceStart)
        S.navigationSnapshot = snapshot
        -- Learn the real travel speed from how fast the active target comes closer.
        local active = S.shownQuests and S.shownQuests[1]
        local activeMeasured = active and snapshot.measurements and snapshot.measurements[active.id]
        if S.valueModel and activeMeasured and not flight.active then
            S.insights.speedState = S.insights.speedState or {}
            addon.QuestValue.ObserveSpeed(S.valueModel, S.insights.speedState, active.id, activeMeasured.yards, SessionTime())
        end
        S.insights.previousCamps = snapshot.previousCamps
        S.insights.presence = snapshot.presence
        S.questMeasurements, S.objectiveDistances = snapshot.measurements, snapshot.objectiveDistances
        S.previousObjectives, S.objectiveLock = snapshot.previousObjectives, snapshot.objectiveLock
        S.questJourneys, S.distanceOrder = snapshot.journeys, snapshot.distanceOrder
        local measurements, ranked, playerLevel = snapshot.measurements, snapshot.ranked, snapshot.playerLevel
        if flight.active then
            local found
            for _, candidate in ipairs(ranked) do if candidate.id == flight.questID then found = true break end end
            if not found then flight.questID = ranked[1] and ranked[1].id end
        end
        local routeQuest, route = snapshot.routeQuest, snapshot.route
        local xpNeeded, levelUpQuest, nextQuest = snapshot.xpNeeded, snapshot.levelUpQuest, snapshot.nextQuest
        local note, details
        local perf = addon.Performance
        local step = perf:Begin()
        local trip = not (flight.active or S.combatQuestID) and UpdateOuting(snapshot.planningRanked, measurements, playerLevel, levelUpQuest or routeQuest or S.objectiveLock)
        perf:Finish("dist:outing", step)
        if levelUpQuest then
            routeQuest, note = levelUpQuest, L.LevelUpOnTurnIn
        elseif trip then
            routeQuest = trip.stops[1].quest
            local rounded = math.floor((trip.saving + 5) / 10) * 10
            if trip.inProgress then
                note = L.NextOutingStop
            elseif rounded > 0 then
                note = L.OutingSaving:format(rounded)
            else
                note = DescribeRecommendation(routeQuest, playerLevel)
            end
            details = DescribeOuting(trip.stops)
        elseif routeQuest then
            local rounded = math.floor((route.saving + 5) / 10) * 10
            note = L.FollowUpSaving:format(route.depth, rounded)
            details = DescribeRoute(routeQuest, route)
        end
        local forecast = not (trip or levelUpQuest) and route
        snapshot.decision = levelUpQuest and "levelUp" or trip and "outing" or route and "followUp" or "ranking"
        snapshot.decisionSaving = not levelUpQuest and ((trip and trip.saving) or (route and route.saving)) or nil
        step = perf:Begin()
        F.RenderQuestList(ranked, routeQuest, note, details, playerLevel, xpNeeded, nextQuest, forecast)
        S.tracker:SetFlightView(flight.active, FlightStep(S.shownQuests[1]))
        perf:Finish("dist:render", step)
        step = perf:Begin()
        UpdateMapMarker()
        perf:Finish("dist:map", step)
        local activeMeasurement = snapshot.activeMeasurement
        S.activeDirection = activeMeasurement and activeMeasurement.east and activeMeasurement or nil
        step = perf:Begin()
        S.tracker:RenderDistances(measurements)
        perf:Finish("dist:tracker", step)
        -- Nearby offers on the timer: every 5 s while moving, every 30 s while standing (scanning
        -- Questie's quest-giver pins is expensive in cities); quest-log updates always rescan.
        if RefreshNearbyOffers and F.OfferRescanDue() then
            step = perf:Begin()
            RefreshNearbyOffers(S.distanceMaps, S.questTargetMaps, Enum and Enum.UIMapType)
            perf:Finish("dist:offers", step)
        end
        UpdateDirectionTicker()
    end
end

local function UpdateDistanceTicker()
    UpdateFlightState()
    if TrackingVisible() and S.measurableQuestIDs then
        UpdateDistances()
        if not tickers.distance then
            tickers.distance = C_Timer.NewTicker(1, addon.ErrorLog.Wrap("distance", function() UpdateDistances(false) end))
        end
    else
        if tickers.distance then
            tickers.distance:Cancel()
            tickers.distance = nil
        end
        S.activeDirection = nil
        UpdateDirectionTicker()
    end
end

local function RenderEmpty(message)
    S.navigationSnapshot = nil
    S.insights.pickupPlanning = nil
    S.tracker:SetPickupPlanning(nil)
    S.tracker:SetDecisionBrief(nil)
    S.combatQuestID = nil
    S.eligibleQuests, S.shownQuests, S.distanceOrder, S.measurableQuestIDs = nil, nil, nil, nil
    S.outing = nil
    shown.reason, shown.routeDetails, S.questMeasurements = nil, nil, nil
    S.arrivalState = nil
    flight.questID = nil
    S.questJourneys = nil
    S.objectiveLock, S.previousObjectives = nil, {}
    UpdateMapMarker()
    S.tracker:Render(nil, message, S.skippedQuestIDs)
    UpdateDistanceTicker()
    addon.RefreshQuestNotepad()
end

local function UpdateQuestieTicker()
    if TrackingVisible() and integration.IsReady() and (S.settings.useQuestieKillLocations or S.settings.showQuestieOffers) then
        if not tickers.questie then
            tickers.questie = C_Timer.NewTicker(5, ScheduleRefresh)
            ScheduleRefresh()
        end
    elseif tickers.questie then
        tickers.questie:Cancel()
        tickers.questie = nil
    end
end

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
        local active = S.shownQuests and GetQuestDestination(S.shownQuests[1].id)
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
    UpdateDirectionTicker()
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

-- Group sync helpers (opt-in). Names are normalized like CHAT_MSG_ADDON senders.
local function GroupMembers()
    local members, raid = {}, IsInRaid and IsInRaid()
    for index = 1, raid and 40 or 4 do
        local unit = (raid and "raid" or "party") .. index
        if addon.Client.Flag(UnitExists, unit) == true and addon.Client.Flag(UnitIsUnit, unit, "player") ~= true then
            local name, realm = addon.Client.NameRealm(unit)
            if name then
                members[realm and (name .. "-" .. realm) or name] = true
            end
        end
    end
    return members
end

local function SyncGroup()
    local Sync = addon.GroupSync
    if not (S.settings and S.settings.groupSync and C_ChatInfo) then return end
    local channel = IsInRaid and IsInRaid() and "RAID" or IsInGroup and IsInGroup() and "PARTY" or nil
    if not channel then Sync.dirty = false return end
    local now, fighting = SessionTime(), InCombatLockdown and InCombatLockdown()
    if Sync.ReadyToSend(now, fighting) then
        local target = S.shownQuests and S.shownQuests[1] and S.shownQuests[1].id
        Sync.Send(C_ChatInfo, channel, Sync.Collect(addon.QuestLog.Read(C_QuestLog), C_QuestLog, target), now)
    elseif Sync.dirty and not fighting and not S.insights.syncScheduled and C_Timer then
        S.insights.syncScheduled = true
        C_Timer.After(Sync.INTERVAL, function() S.insights.syncScheduled = nil SyncGroup() end)
    end
end
addon.SyncGroup = SyncGroup

-- Sends the own tour to the group (explicit action; requires group sync to be on).
local function ShareTour()
    if not (S.settings and S.settings.groupSync) then print("FQN | " .. L.TourShareNeedsSync) return false end
    local channel = IsInRaid and IsInRaid() and "RAID" or IsInGroup and IsInGroup() and "PARTY" or nil
    local stops = S.workspace and S.workspace.plan and S.workspace.plan.stops or {}
    if not channel then print("FQN | " .. L.TourShareNoGroup) return false end
    if #stops == 0 then print("FQN | " .. L.TourShareEmpty) return false end
    local ok = addon.GroupSync.ShareTour(C_ChatInfo, channel, stops)
    print("FQN | " .. (ok and L.TourShared:format(math.min(#stops, addon.GroupSync.TOUR_MAX)) or L.TourShareFailed))
    return ok
end
addon.ShareTour = ShareTour

-- Tour as plain chat text for players without FQN: preview first, send only on click.
local function ShowTourChat()
    local stops = S.workspace and S.workspace.plan and S.workspace.plan.stops or {}
    if #stops == 0 then print("FQN | " .. L.TourShareEmpty) return end
    local titles = {}
    for _, quest in ipairs(addon.QuestLog.Read(C_QuestLog) or {}) do titles[quest.id] = quest.title end
    local messages = addon.TourPlan.ChatMessages(stops, function(id) return titles[id] end,
        function(stage) return stage == "turnIn" and L.TourChatTurnIn or L.TourChatObjective end, L.TourChatPrefix)
    local channel = IsInRaid and IsInRaid() and "RAID" or IsInGroup and IsInGroup() and "PARTY" or nil
    addon.ShowTourChat(messages, channel and SendChatMessage and function(list)
        for _, message in ipairs(list) do SendChatMessage(message, channel) end
    end or nil)
end
addon.ShowTourChatPreview = ShowTourChat

-- Target-mark window: NPC names from Questie (kill targets, givers, finishers), with the
-- objective text as fallback for kill targets.
local BuildTargetMarkEntries
local function TargetMarkEntries()
    local cache, now = S.insights.marksCache, SessionTime()
    local shown = S.shownQuests and S.shownQuests[1]
    local key = (shown and shown.id or 0) .. ":" .. tostring(S.insights.combatMarkers)
    if cache and cache.key == key and now - cache.at < 1 then return cache.entries, cache.extra end
    local entries, extra = BuildTargetMarkEntries()
    S.insights.marksCache = {key = key, at = now, entries = entries, extra = extra}
    return entries, extra
end
BuildTargetMarkEntries = function()
    local relations = S.insights.combatMarkers or {}
    local shown = S.shownQuests and S.shownQuests[1]
    -- Second result: the active quest's usable item, the unlooted-corpse count and the
    -- mobs of group members' current quests (shared marks).
    local extra = {loot = addon.NameplateMarks.LootCount()}
    if shown and not shown.readyToTurnIn and not addon.DemoMode.IsActive() then
        extra.item = addon.QuestItemHints.Find(C_QuestLog, shown.id)
    end
    if addon.GroupSync.Showing(S.settings) then
        extra.shared = {}
        for member, peer in pairs(addon.GroupSync.peers or {}) do
            local target = peer.state and peer.state.target
            if target and target ~= (shown and shown.id) then
                S.insights.mateMobs = S.insights.mateMobs or {}
                local names = S.insights.mateMobs[target] or integration.QuestMobNames(target)
                S.insights.mateMobs[target] = names
                for _, name in ipairs(names) do extra.shared[name] = extra.shared[name] or member end
            end
        end
    end
    local entries = addon.TargetMarks.Collect({
        quests = S.eligibleQuests, shownID = shown and shown.id,
        killers = function(id)
            -- Item objectives list every hostile mob that drops the item, each with the item text.
            local names, goals = {}, nil
            for _, relation in ipairs(relations[id] or {}) do
                local name = integration.NpcName(relation.npcID)
                goals = goals or C_QuestLog.GetQuestObjectives and C_QuestLog.GetQuestObjectives(id) or {}
                local goal = goals[relation.objectiveIndex]
                local item = goal and goal.type == "item" and type(goal.text) == "string"
                    and goal.text:gsub("%s*:?%s*%d+%s*/%s*%d+%s*$", "") or nil
                if name then
                    names[#names + 1] = {name = name, item = item ~= "" and item or nil, progress = addon.TargetMarks.Progress(goal),
                        npcID = relation.npcID}
                end
            end
            return names
        end,
        objectives = function(id) return C_QuestLog.GetQuestObjectives and C_QuestLog.GetQuestObjectives(id) end,
        finisher = function(id) return integration.QuestNpcName(id, "finishedBy") end,
    })
    -- Mobs that also count for other open quests ("Murloc Eyes · Drop 3/8"), and mobs that
    -- stay marked for those quests after the shown quest no longer needs them.
    if shown then
        S.insights.sharedMemory = S.insights.sharedMemory or {}
        addon.TargetMarks.Annotate(entries, {relations = relations, shownID = shown.id, quests = S.eligibleQuests,
            objectives = function(id) return C_QuestLog.GetQuestObjectives and C_QuestLog.GetQuestObjectives(id) end,
            npcName = integration.NpcName, memory = S.insights.sharedMemory, L = L})
    end
    -- Danger: elite mobs or mobs three or more levels above the player; told once per quest.
    local level = addon.Client.Level()
    local warned = {}
    for _, entry in ipairs(entries) do
        local info = entry.npcID and type(level) == "number" and integration.NpcInfo(entry.npcID)
        if info then
            local above = info.level and info.level - level or 0
            if info.elite then entry.danger = L.DangerElite
            elseif above >= 3 then entry.danger = L.DangerLevel:format(above) end
            if entry.danger then warned[#warned + 1] = entry.name .. " (" .. entry.danger .. ")" end
        end
        entry.respawn = addon.NameplateMarks.RespawnText(entry.name)
    end
    S.insights.dangerWarned = S.insights.dangerWarned or {}
    if shown and #warned > 0 and not S.insights.dangerWarned[shown.id] then
        S.insights.dangerWarned[shown.id] = true
        addon.Notice(L.DangerWarning:format(table.concat(warned, ", ")), "difficulty_red")
    end
    return entries, extra
end

-- show: true/false, or nil to toggle. Secure buttons cannot be shown or hidden in combat.
-- The window then appears by itself whenever the active quest has targets (outside instances).
function addon.ToggleTargetMarks(show)
    if InCombatLockdown and InCombatLockdown() then print("FQN | " .. L.TargetMarkCombat) return end
    if show == nil then show = not S.settings.showTargetMarks end
    if show and not S.targetMarks then S.targetMarks = addon.CreateTargetMarkWindow(S.settings, TargetMarkEntries) end
    S.settings.showTargetMarks = show == true
    if S.targetMarks then S.targetMarks:SetEnabled(show == true) end
end

-- Local group test: simulated member plus a shared-tour offer; nothing is sent.
local function GroupTest(enable)
    local Sync = addon.GroupSync
    if not enable then
        Sync.StopTest()
        print("FQN | " .. L.GroupTestStopped)
    else
        local ok, stops = Sync.StartTest(addon.QuestLog.Read(C_QuestLog), C_QuestLog, SessionTime())
        if not ok then print("FQN | " .. L.GroupTestNoQuests) return end
        print("FQN | " .. L.GroupTestStarted:format(Sync.TEST_NAME))
        if stops then addon.NoticeQueue.Push("tourOffer", 35, function() return addon.ShowTourOffer(Sync.TEST_NAME, stops, AdoptTour) end) end
    end
    S.insights.groupAdvice = nil
    if S.measurableQuestIDs and TrackingVisible() then UpdateDistances() end
    ScheduleRefresh()
end
F.GroupTest = GroupTest

-- Adds shared stops for quests in the own log to the end of the own tour; nothing is removed.
function AdoptTour(stops)
    local quests, byID = addon.QuestLog.Read(C_QuestLog) or {}, {}
    for _, quest in ipairs(quests) do byID[quest.id] = quest end
    local present = {}
    for _, stop in ipairs(S.workspace and S.workspace.plan.stops or {}) do present[stop.id] = true end
    local added, missing = 0, 0
    for _, stop in ipairs(stops) do
        local quest = byID[stop.id]
        if not quest then missing = missing + 1
        elseif not present[stop.id] and S.workspace then
            S.workspace:Action("add", {quest = quest})
            present[stop.id], added = true, added + 1
        end
    end
    print("FQN | " .. L.TourAdopted:format(added, missing))
    ScheduleRefresh()
    return added, missing
end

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
    if not (S.eligibleQuests and S.measurableQuestIDs and TrackingVisible()) then return ScheduleRefresh() end
    UpdateSharedItems()
    UpdateDistances()
    if RefreshNearbyOffers then RefreshNearbyOffers(S.distanceMaps, S.questTargetMaps, Enum and Enum.UIMapType) end
end

local function CanPinQuest(id)
    return type(id) == "number" and id > 0 and C_QuestLog and C_QuestLog.IsOnQuest
        and C_QuestLog.IsOnQuest(id) and not S.skippedQuestIDs[id]
        and not (C_QuestLog.IsFailed and C_QuestLog.IsFailed(id))
        and not (C_QuestLog.IsQuestDisabledForSession and C_QuestLog.IsQuestDisabledForSession(id))
        and (not addon.QuestLog.IsSpecialQuest(C_QuestLog, id) or (S.questMarkers and S.questMarkers[id] ~= nil))
end

UpdateQuestLogButton = function()
    if not S.questLogButton then return end
    local id = S.questLogDetails.questID
    local selected = id ~= nil and id == S.manualQuestID
    S.questLogButton:SetText(selected and L.ClearActiveQuest or L.SetActiveQuest)
    S.questLogButton:SetShown(selected or CanPinQuest(id) == true)
end

local function ApplyQuestAction(action, value)
    if action == "prioritize" then addon.PauseExcursion() end
    local state = { held = S.heldQuest, manual = S.manualQuestID, lock = S.objectiveLock, outing = S.outing,
        flying = flight.active, flightID = flight.questID, quest = S.shownQuests and S.shownQuests[1],
        distances = S.objectiveDistances, avoided = S.avoidedObjectives, previous = S.previousObjectives,
        skipped = S.skippedQuestIDs, order = S.skipOrder }
    local effect = addon.QuestActions.Apply(state, action, value)
    S.heldQuest, S.manualQuestID, S.objectiveLock, S.outing = state.held, state.manual, state.lock, state.outing
    flight.questID, S.avoidedObjectives, S.skipOrder = state.flightID, state.avoided, state.order
    if S.workspace then
        if effect.selection then
            S.workspace.pending = nil
            if S.manualQuestID then
                S.workspace.plan.running = false
                S.workspace.context.cancelReturn()
            end
        end
        S.workspace:Save()
    end
    if effect.selection then UpdateQuestLogButton() end
    if effect.undo then S.tracker:ShowUndoSkip(effect.undo) end
    if effect.refresh then ScheduleRefresh() end
    if effect.measure then UpdateDistances() end
end

local function SelectQuest(questID)
    S.insights.levelHold = nil
    -- A manual pick against the automatic recommendation teaches the preferred kind of work.
    local recommended = not S.manualQuestID and S.shownQuests and S.shownQuests[1]
    if questID and recommended and S.valueModel then
        for _, quest in ipairs(S.eligibleQuests or {}) do
            if quest.id == questID then addon.QuestValue.LearnChoice(S.valueModel, quest, recommended) break end
        end
    end
    if questID or addon.ExcursionPlan.Current(S.insights.excursion) then addon.PauseExcursion() end
    ApplyQuestAction("select", questID)
end

local function ToggleQuestHold()
    addon.PauseExcursion()
    ApplyQuestAction("hold")
end

local function SelectObjective(index)
    ApplyQuestAction("objective", index)
end

local function AvoidObjective(index)
    ApplyQuestAction("avoid", index)
end

local function RestoreAvoidedObjectives()
    ApplyQuestAction("restoreObjectives")
end

local function AddQuestLogButton()
    if S.questLogButton or not (QuestMapFrame and QuestMapFrame.DetailsFrame and hooksecurefunc
        and QuestMapFrame_ShowQuestDetails) then return end
    S.questLogDetails = QuestMapFrame.DetailsFrame
    local back = S.questLogDetails.BackFrame and S.questLogDetails.BackFrame.BackButton
    S.questLogButton = CreateFrame("Button", nil, S.questLogDetails.BackFrame or S.questLogDetails, "UIPanelButtonTemplate")
    S.questLogButton:SetSize(165, 22)
    if back then
        S.questLogButton:SetPoint("LEFT", back, "RIGHT", 7, 0)
    else
        S.questLogButton:SetPoint("TOPRIGHT", -25, -14)
    end
    S.questLogButton:SetScript("OnClick", function()
        local id = S.questLogDetails.questID
        if id == S.manualQuestID then
            SelectQuest(nil)
        elseif CanPinQuest(id) then
            SelectQuest(id)
        end
    end)
    hooksecurefunc("QuestMapFrame_ShowQuestDetails", UpdateQuestLogButton)
    UpdateQuestLogButton()
end

local function AddQuestLogMenu()
    if not (Menu and Menu.ModifyMenu) then return end
    Menu.ModifyMenu("MENU_QUEST_MAP_LOG_TITLE", function(owner, menu)
        local id = owner and owner.questID
        if type(id) ~= "number" or id <= 0 or not (C_QuestLog and C_QuestLog.IsOnQuest
            and C_QuestLog.IsOnQuest(id)) then return end
        if id == S.manualQuestID then
            menu:CreateButton(L.ClearActiveQuest, function() SelectQuest(nil) end)
        elseif CanPinQuest(id) then
            menu:CreateButton(L.SetActiveQuest, function()
                if CanPinQuest(id) then SelectQuest(id) end
            end)
        end
    end)
end

local function AddQuestieTrackerMenu()
    if S.questieTrackerMenuHooked or not (integration.IsReady() and hooksecurefunc) then return end
    local ok, menu = pcall(QuestieLoader.ImportModule, QuestieLoader, "TrackerMenu")
    if not (ok and menu and type(menu.addShowInQuestLogOption) == "function") then return end
    hooksecurefunc(menu, "addShowInQuestLogOption", function(entries, quest)
        local id = quest and quest.Id
        if not CanPinQuest(id) then return end
        entries[#entries + 1] = {
            text = id == S.manualQuestID and L.ClearActiveQuest or L.SetActiveQuest,
            func = function()
                if id == S.manualQuestID then
                    SelectQuest(nil)
                elseif CanPinQuest(id) then
                    SelectQuest(id)
                end
            end,
        }
    end)
    S.questieTrackerMenuHooked = true
end

local function ConnectQuestie()
    AddQuestieTrackerMenu()
    local api = Questie and Questie.API
    if api and api.RegisterOnReady and not S.questieReadyRegistered then
        S.questieReadyRegistered = pcall(api.RegisterOnReady, function()
            AddQuestieTrackerMenu()
            UpdateQuestieTicker()
            ScheduleRefresh()
        end)
    end
end

GetQuestDestination = function(questID)
    local measurement = S.questMeasurements and S.questMeasurements[questID]
    local markers = S.questMarkers and S.questMarkers[questID]
    local marker = measurement and measurement.marker or markers and markers[1]
    if not measurement and S.avoidedObjectives[questID] then
        marker = nil
        for _, candidate in ipairs(markers or {}) do
            if not S.avoidedObjectives[questID][candidate.objectiveIndex] then marker = candidate break end
        end
        if not marker then return end
    end
    if not (C_Map and markers) then return end
    local cached = S.questDestinations[questID]
    if cached and cached.marker == marker then return cached end
    local mapType = Enum and Enum.UIMapType
    local ready = C_QuestLog and C_QuestLog.IsComplete and C_QuestLog.IsComplete(questID)
    local mapID, target, turnInName, questieTrigger
    if marker and ((S.objectiveMarkers and S.objectiveMarkers[questID]) or marker.objective or marker.outdoorTurnIn or marker.personalCorrection) then
        mapID = marker.mapID
        turnInName = marker.turnInName
    elseif integration.IsReady() then
        if ready and S.questTargetMaps and mapType then
            local turnIn, _, name = addon.QuestieRoutes.GetOutdoorTurnInMarker(C_Map, mapType, S.questTargetMaps, questID)
            mapID = turnIn and turnIn.mapID
            target = turnIn
            turnInName = name
        elseif not ready then
            local ambiguous, trigger
            mapID, ambiguous, trigger = addon.QuestieRoutes.GetObjectiveMap(C_Map, mapType, questID)
            if ambiguous and marker then mapID = marker.mapID end
            if trigger and addon.QuestLocation.IsOutdoorMap(C_Map, mapType, trigger.mapID, S.questTargetMaps) then
                local objective = addon.QuestLog.GetNextObjective(C_QuestLog, questID)
                if not objective or objective.type == "event" then questieTrigger = trigger end
            end
        end
    end
    mapID = mapID or addon.QuestLocation.GetDestinationMap(C_Map, mapType, questID, marker)
        or (marker and marker.mapID) or markers.mapID
    if not mapID then return end
    if marker then target = addon.QuestLocation.ProjectMarker(C_Map, marker, mapID) or marker end
    local zoneID, zoneName = addon.QuestLocation.GetZone(C_Map, mapType, target and target.mapID or mapID)
    local destination = {
        mapID = mapID, zoneID = zoneID, zoneName = zoneName, marker = marker, target = target,
        turnInName = turnInName, questieTrigger = questieTrigger,
    }
    S.questDestinations[questID] = destination
    return destination
end

local function OpenQuestMap(questID)
    if not (C_Map and C_Map.OpenWorldMap) then return end
    if InCombatLockdown and InCombatLockdown() then
        print(L.CombatMap)
        return
    end
    local destination = GetQuestDestination(questID)
    if not destination then return end
    local target = destination.target
    local mapID = target and target.mapID or destination.mapID
    local accepted = C_QuestLog and C_QuestLog.IsOnQuest and C_QuestLog.IsOnQuest(questID)
    local mapOpened = accepted and not (QuestMapFrame and QuestMapFrame.DetailsFrame)
    if mapOpened then addon.Client.OpenMap(mapID) end
    if not (accepted and addon.OpenQuestDetails(questID, mapID)) then
        if accepted and C_QuestLog.SetSelectedQuest then C_QuestLog.SetSelectedQuest(questID) end
        if not mapOpened then addon.Client.OpenMap(mapID) end
    end
    S.markedQuestID = questID
    addon.ShowQuestMapMarker(target, ClearMapMarker, CurrentMapRoute(questID))
    if EventRegistry and EventRegistry.TriggerEvent then
        EventRegistry:TriggerEvent("MapCanvas.PingQuestID", questID)
    end
end

local function OpenOfferMap(id)
    local offer
    for _, candidate in ipairs(S.nearbyOffers or {}) do
        if candidate.id == id then offer = candidate break end
    end
    if not (offer and offer.marker and C_Map and C_Map.OpenWorldMap) then return end
    if InCombatLockdown and InCombatLockdown() then print(L.CombatMap) return end
    S.markedQuestID = nil
    addon.Client.OpenMap(offer.marker.mapID)
    addon.ShowQuestMapMarker(offer.marker, ClearMapMarker, {{target = offer.marker, quest = offer, single = true}})
end

local function OpenRouteStop(stop)
    if not stop or not stop.target then return end
    if stop.quest and C_QuestLog.IsOnQuest(stop.quest.id) and stop.action ~= "accept" then
        local destination = GetQuestDestination(stop.quest.id)
        local target = destination and destination.target
        if target and target.mapID == stop.target.mapID and target.x == stop.target.x and target.y == stop.target.y then
            OpenQuestMap(stop.quest.id)
            return
        end
    end
    if InCombatLockdown and InCombatLockdown() then print(L.CombatMap) return end
    if not (C_Map and C_Map.OpenWorldMap) then return end
    S.markedQuestID = nil
    addon.Client.OpenMap(stop.target.mapID)
    addon.ShowQuestMapMarker(stop.target, ClearMapMarker)
end

local function ShowTargetReport(questID, isOffer)
    local measured = S.questMeasurements and S.questMeasurements[questID]
    if isOffer then
        for _, offer in ipairs(S.nearbyOffers or {}) do if offer.id == questID then measured = offer break end end
    end
    local function Point(point)
        if not addon.TravelSupport.ValidPoint(point) then return "unknown" end
        return ("map=%d x=%.6f y=%.6f objective=%s access=%s"):format(point.mapID, point.x, point.y,
            tostring(point.objectiveIndex or "unknown"), tostring(point.accessPoint == true))
    end
    local playerMap = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
    local position = playerMap and addon.Client.MapPosition(playerMap)
    local player = position and { mapID = playerMap, x = position.x, y = position.y }
    local text = table.concat({ "FQN target position feedback", "reportedQuest=" .. tostring(questID),
        "kind=" .. (isOffer and "quest offer" or "accepted quest"),
        "navigationTarget: " .. Point(measured and measured.marker),
        "objectiveTarget: " .. Point(measured and (measured.objectiveMarker or measured.marker)),
        "playerPosition: " .. Point(player), "", L.ReportDescription, "", BuildDiagnostics() }, "\n")
    addon.ShowPositionReport(text)
end

local function SwitchCamp(questID)
    local quest
    for _, candidate in ipairs(S.eligibleQuests or {}) do if candidate.id == questID then quest = candidate break end end
    local current = quest and S.questMeasurements and S.questMeasurements[questID]
    local alternative = quest and addon.CampAlternatives.Switch(C_Map, quest, current, S.questMarkers[questID], S.campAvoidance, SessionTime())
    if not alternative then print(L.NoAlternativeCamp) return end
    local held = S.heldQuest
    SelectQuest(questID)
    if held and held.id == questID then S.heldQuest = held end
    S.objectiveLock = {questID = questID, index = alternative.objectiveIndex}
    S.previousObjectives[questID], S.outing = nil, nil
end

-- Quest context menu of the navigator and quest log (Core/NavigatorQuestMenu.lua).
for name, fn in pairs({
    ApplyQuestAction = ApplyQuestAction, CanPinQuest = CanPinQuest,
    ClearTemporaryFeedback = ClearTemporaryFeedback, OpenOfferMap = OpenOfferMap, OpenQuestMap = OpenQuestMap,
    OpenRouteStop = OpenRouteStop, RecordAccessChange = RecordAccessChange, ScheduleRefresh = ScheduleRefresh,
    SelectQuest = SelectQuest, SessionTime = SessionTime, ShowTargetReport = ShowTargetReport,
    SwitchCamp = SwitchCamp, ToggleQuestHold = ToggleQuestHold,
}) do F[name] = fn end
S.flight = flight
addon.NavigatorQuestMenu.Install(S, F)

-- Planning, outing, access point, notepad and skip actions of the navigator (Core/NavigatorPlanning.lua).
for name, fn in pairs({
    ApplyQuestAction = ApplyQuestAction, ClearTemporaryFeedback = ClearTemporaryFeedback,
    GetQuestDestination = GetQuestDestination, OpenRouteStop = OpenRouteStop,
    RecordAccessChange = RecordAccessChange, ScheduleRefresh = ScheduleRefresh, SelectQuest = SelectQuest,
    SessionTime = SessionTime, TrackingVisible = TrackingVisible, UpdateDirection = UpdateDirection,
    UpdateDirectionTicker = UpdateDirectionTicker, UpdateDistances = UpdateDistances,
}) do F[name] = fn end
addon.NavigatorPlanning.Install(S, F)
for name, fn in pairs({
    UpdateQuestLogButton = UpdateQuestLogButton, RenderEmpty = RenderEmpty, SetTurnInMarkers = SetTurnInMarkers,
    UpdateSharedItems = UpdateSharedItems, RefreshNearbyOffers = RefreshNearbyOffers,
    UpdateMapMarker = UpdateMapMarker, UpdateDistanceTicker = UpdateDistanceTicker, SyncGroup = SyncGroup,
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
        UpdateQuestieTicker = UpdateQuestieTicker,
        ScheduleRefresh = ScheduleRefresh,
        SetDisplayMode = SetDisplayMode,
        UpdateDirectionTicker = UpdateDirectionTicker,
        RestoreAvoidedObjectives = RestoreAvoidedObjectives,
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
        UpdateDistanceTicker()
        UpdateQuestieTicker()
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
            if id and not CanPinQuest(id) then return false end
            if policy == "complete" or policy == "turnIn" then ApplyQuestAction("prioritize", {id = id, turnIn = policy == "turnIn"})
            else SelectQuest(id) end
            return true
        end,
        destination = GetQuestDestination, restore = F.RestoreQuest, map = OpenRouteStop,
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
    ShowSession = ShowSession, ShowSetup = ShowSetup, ShowTargetReport = ShowTargetReport,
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
            resumeAutoSelect = function() SelectQuest(nil) end,
            toggleQuestHold = ToggleQuestHold,
            getQuestHold = function() return S.heldQuest ~= nil end,
            openSettings = OpenSettings,
            openFinder = function() addon.OpenWorkspace("finder") end,
            openQuestMap = OpenQuestMap,
            openQuestMenu = F.OpenQuestMenu,
            openOfferMap = OpenOfferMap,
            openRouteStop = OpenRouteStop,
            selectObjective = SelectObjective,
            avoidObjective = AvoidObjective,
            restoreAvoidedObjectives = RestoreAvoidedObjectives,
            hideTracker = function() SetDisplayMode("off") end,
            refreshMeasurements = UpdateDistances,
            questTarget = function(id) local destination = GetQuestDestination(id) return destination and destination.target end,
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
                if quest then OpenQuestMap(quest.id) end
            elseif action == "hold" then ToggleQuestHold()
            elseif action == "plan" then F.ShowPlanning()
            elseif action == "feedback" then F.ShowFeedback()
            elseif action == "camp" then SwitchCamp(S.shownQuests and S.shownQuests[1] and S.shownQuests[1].id)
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
                    SelectQuest(cycle.ids[cycle.index])
                end
                S.insights.questCycle = cycle
            end
        end
        AddQuestLogMenu()
        local function UpdateTrackers()
            UpdateDistanceTicker()
            UpdateQuestieTicker()
        end
        S.tracker:HookScript("OnShow", UpdateTrackers)
        S.tracker:HookScript("OnHide", UpdateTrackers)

        addon.EventController.RegisterRuntime(events)

        F.RegisterCommands()
        SLASH_FOREVERQUESTNAVIGATOR1 = "/fqn"
        SlashCmdList.FOREVERQUESTNAVIGATOR = function(message)
            addon.Commands.Dispatch(message, S.settings.simpleNavigator)
        end

        ConnectQuestie()
        addon.ConfigureUXHub()
        ScheduleRefresh()
    elseif S.tracker and name == "Questie" then
        ConnectQuestie()
    end
    if S.tracker then AddQuestLogButton() end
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
        local character = ForeverQuestNavigatorCharacterDB
        if character then
            character.milestones = character.milestones or {}
            local mark = addon.Milestones.TurnIn(character.milestones, addon.Milestones.Day(WallClock()))
            if mark then addon.Notice(L.MilestoneDaily:format(mark), "success") end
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
    visible = TrackingVisible,
    measure = UpdateDistances,
    levelUp = function(level)
        if S.atlasRunner then S.atlasRunner:Invalidate() end
        if type(level) == "number" and level % 2 == 0 and S.settings.showLevelHints ~= false then
            addon.Notice(L.TrainerReminder:format(level))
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
        AddQuestLogButton()
        if not S.minimapButton then
            S.minimapButton = addon.CreateMinimapButton(S.settings, CycleDisplayMode, OpenSettings)
        end
        if S.settings.showTargetMarks and not S.targetMarks then addon.ToggleTargetMarks(true) end
        addon.NameplateMarks.Start(TargetMarkEntries, S.settings)
        -- One key for the next useful action, and the optional fade in cities and on flights.
        addon.SmartKey.Start(function()
            return S.tracker and S.tracker.questItem and S.tracker.questItem.hint, TargetMarkEntries()
        end, function()
            local quest = S.shownQuests and S.shownQuests[1]
            if quest then OpenQuestMap(quest.id) end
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
            if text then addon.Notice(text) end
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
        if event == "TAXIMAP_CLOSED" or event == "PLAYER_ENTERING_WORLD" then flight.taxiMapOpen = false end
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
    updateQuestLog = UpdateQuestLogButton,
    refresh = ScheduleRefresh,
    refreshItems = RefreshItems,
    refreshGroup = function()
        if addon.GroupSync.Prune(GroupMembers()) then S.insights.groupAdvice = nil end
        if S.settings and S.settings.groupSync then addon.GroupSync.MarkDirty() SyncGroup() end
        ScheduleRefresh()
    end,
    addonMessage = function(prefix, text, _, sender)
        if prefix ~= addon.GroupSync.PREFIX or not (S.settings and S.settings.groupSync) then return end
        local name = Ambiguate and type(sender) == "string" and Ambiguate(sender, "none") or sender
        if type(text) == "string" and text:sub(1, 3) == "T1|" then
            local stops = GroupMembers()[name] and addon.GroupSync.DecodeTour(text)
            if stops then addon.NoticeQueue.Push("tourOffer", 35, function() return addon.ShowTourOffer(name, stops, AdoptTour) end) end
            return
        end
        if addon.GroupSync.Receive(name, text, GroupMembers(), SessionTime()) then
            S.insights.groupAdvice = nil
            if S.measurableQuestIDs and TrackingVisible() then UpdateDistances() end
        end
    end,
    itemRewardsUpdated = function()
        if addon.QuestRewards.HasPending() then addon.QuestRewards.Clear() return true end
    end,
})
