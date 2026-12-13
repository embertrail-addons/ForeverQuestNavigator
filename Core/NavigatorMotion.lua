local _, addon = ...
local L = addon.L
local integration = addon.QuestieIntegration
-- Flight state, the direction arrow, distance and Questie tickers, and the empty state.
-- Installed by Core/Bootstrap.lua with the shared navigator state S, functions F and
-- shared tables.
addon.NavigatorMotion = {}

function addon.NavigatorMotion.Install(S, F, shared)
    local shown, tickers, flight = shared.shown, shared.tickers, shared.flight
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
            local flewFor = flight.questID
            flight.questID = flying and S.shownQuests and S.shownQuests[1] and S.shownQuests[1].id or nil
            if F.NaviFlightChanged then F.NaviFlightChanged(flying) end
            if F.FieldLanded then F.FieldLanded(flying, flewFor) end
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
            if text then addon.Hint("instanceQuests", text, "success") end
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
        -- Helping a mate or the navi (flight master first) may set the stop the arrow leads to.
        if F.HelpUpdate then F.HelpUpdate() end
        if F.NaviUpdate then F.NaviUpdate() end
        if S.temporaryDetour then
            S.detourMeasurement = addon.TemporaryDetour.Measure(C_Map, S.temporaryDetour)
            if S.detourMeasurement and S.detourMeasurement.yards <= 12 and not S.temporaryDetour.excursion and not S.temporaryDetour.navi and not S.temporaryDetour.helping and not flight.active and not (IsInInstance and IsInInstance()) then
                if S.temporaryDetour.tourReturn and S.workspace then S.workspace:Arrived() end
                S.temporaryDetour, S.detourMeasurement = nil, nil
                S.tracker:SetDetour(nil)
                addon.Notice(L.DetourReturned)
                F.ScheduleRefresh()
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
        -- Learned ways may lead another way than the straight line (Core/NavigatorWays.lua).
        local wayNote
        if F.WaysDirection and not inInstance and not flight.active then
            local steered
            steered, wayNote = F.WaysDirection(S.temporaryDetour and S.detourMeasurement or S.activeDirection, active, arrived, working)
            if steered and facing then right, forward = addon.QuestLocation.GetRelativeDirection(steered, facing) end
        end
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
                or S.temporaryDetour.status or S.temporaryDetour.tourReturn and L.ReturnJourney
                or S.temporaryDetour.excursion and (L.ExcursionCurrent .. ": " .. S.temporaryDetour.name) or L.DetourActive
        end
        -- Navi without a stop (hearthstone first): the way to take replaces the plain status.
        local navi = S.insights.navi
        if not S.temporaryDetour and not arrived and not working and not flight.active and navi and navi.status
            and navi.questID == (active and active.id) then status = navi.status end
        -- Field notes: who the group waits for, respawn countdown, the time plan.
        local extra = F.FieldStatus(active, working)
        if extra then status = status and (status .. "\n" .. extra) or extra end
        for _, more in ipairs({wayNote or false, F.ChronicleStatus and F.ChronicleStatus(active, working) or false,
            F.StageStatus and F.StageStatus() or false, F.CalmStatus and F.CalmStatus() or false,
            F.LookaheadStatus and F.LookaheadStatus(active) or false, F.JourneyStatus and F.JourneyStatus(active) or false,
            F.ToolkitStatus and F.ToolkitStatus() or false, F.CompanionStatus and F.CompanionStatus() or false}) do
            if more then status = status and (status .. "\n" .. more) or more end
        end
        if F.ChronicleUpdate then F.ChronicleUpdate(active) end
        if F.StageTick then F.StageTick(active) end
        if F.CalmTick then F.CalmTick(active) end
        if F.StageUpdate then F.StageUpdate(active, {arrived = arrived, working = working, yards = measurement and measurement.yards}) end
        if F.WaysRing then F.WaysRing(active, facing) end
        F.FieldUpdate(active, measurement)
        S.tracker:SetArrowTone(F.ArrowTone(arrived, working))
        if arrived or working or inInstance or flight.active then right, forward = nil, nil end
        if S.navigationSnapshot then S.navigationSnapshot.arrived, S.navigationSnapshot.flying = arrived or working, flight.active end
        S.tracker:SetJourneyPhase(flight.active and "flight" or active and active.readyToTurnIn and "turnIn" or (arrived or working) and "work" or "travel")
        S.tracker:RenderDirection(right, forward, status, arrived and not inInstance, working)
        addon.MinimapArrow.Update(S.settings, right, forward, facing)
        S.tracker:RenderRowDirections(facing)
        local report = S.insights.levelReport
        if report and not report.notified and #report.entries > 0 then
            if S.settings.showLevelHints == false or F.SessionTime() > report.deadline then report.notified = true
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
        if S.insights.levelHold and F.SessionTime() >= S.insights.levelHold.untilTime then S.insights.levelHold = nil end
        local deadline = S.insights.levelHold and S.insights.levelHold.untilTime
        for _, entry in pairs(S.temporaryFeedback) do if not deadline or entry.untilTime < deadline then deadline = entry.untilTime end end
        for _, entries in pairs(S.campAvoidance) do
            for _, entry in ipairs(entries) do if not deadline or entry.untilTime < deadline then deadline = entry.untilTime end end
        end
        local current = S.navigationSnapshot and S.navigationSnapshot.activeMeasurement
        if force == false and not addon.MovementGate.ShouldUpdate(S.movementState, origin, phase,
            current and current.yards <= 50, deadline, F.SessionTime()) then
            if addon.Performance.enabled then addon.Performance.skipped = addon.Performance.skipped + 1 end
            return
        end
        if S.measurableQuestIDs and not S.refreshPending then
            S.movementState = {point = origin, phase = phase, deadline = deadline}
            local performanceStart = addon.Performance:Begin()
            -- Note which objective of the shown quest just made progress, so the navigator
            -- follows the mobs you are actually killing.
            S.insights.objectiveProgress = S.insights.objectiveProgress or {}
            local watched = S.shownQuests and S.shownQuests[1]
            for _, questID in pairs({watched and watched.id or false, S.combatQuestID or false}) do
                local progressed = questID and addon.QuestLocation.ObserveProgress(S.insights.objectiveProgress, questID,
                    C_QuestLog.GetQuestObjectives and C_QuestLog.GetQuestObjectives(questID), F.SessionTime())
                if progressed then
                    F.FieldProgress(questID, progressed)
                    if F.ChronicleProgress then F.ChronicleProgress(questID, progressed) end
                    if F.StageProgress then F.StageProgress(questID, progressed) end
                end
            end
            local snapshot = addon.NavigationController.Compute({
                mapAPI = C_Map, mapType = Enum and Enum.UIMapType, questAPI = C_QuestLog,
                playerLevel = addon.Client.Level(), questieReady = integration.IsReady(),
                distanceOrder = S.distanceOrder,
                flying = flight.active or S.combatQuestID ~= nil, manual = S.manualQuestID ~= nil or addon.ExcursionPlan.Current(S.insights.excursion) ~= nil, routeChains = S.routeChains,
                onTaxi = flight.active, detour = S.temporaryDetour ~= nil,
                feedback = S.temporaryFeedback, now = F.SessionTime(),
                groupCounts = addon.GroupSync.Showing(S.settings) and addon.GroupSync.Counts() or nil,
                campAvoidance = S.campAvoidance,
                previousCamps = S.insights.previousCamps,
                previousPresence = S.insights.presence,
                capacity = S.questCapacity,
                xpNeeded = addon.QuestLog.GetXPToNextLevel(),
                questMarkers = F.FieldMarkers(S.questMarkers),
                measurableQuestIDs = S.measurableQuestIDs,
                distanceMaps = S.distanceMaps,
                previousObjectives = S.previousObjectives,
                objectiveLock = S.objectiveLock,
                progressedObjectives = addon.QuestLocation.ProgressedObjectives(S.insights.objectiveProgress, F.SessionTime()),
                avoidedObjectives = S.avoidedObjectives,
                eligibleQuests = S.eligibleQuests,
                savedAccessPoints = S.savedAccessPoints,
                passedAccessPoints = S.passedAccessPoints,
                turnInLocations = S.turnInLocations,
                questTargetMaps = S.questTargetMaps,
                valueModel = S.valueModel,
                sharedQuests = S.insights.sharedCounts,
                upgradeQuests = F.UpgradeQuests and F.UpgradeQuests() or nil,
                safeWindow = F.SafeWindow and F.SafeWindow() or nil,
                altOrder = F.AltOrder and F.AltOrder() or nil,
                manualOrder = F.TimelineBonus and F.TimelineBonus() or nil,
                paceLeft = F.PaceLeftAll and F.PaceLeftAll() or nil,
            })
            addon.Performance:Finish("planning", performanceStart)
            S.navigationSnapshot = snapshot
            -- Learn the real travel speed from how fast the active target comes closer.
            local active = S.shownQuests and S.shownQuests[1]
            local activeMeasured = active and snapshot.measurements and snapshot.measurements[active.id]
            if S.valueModel and activeMeasured and not flight.active then
                S.insights.speedState = S.insights.speedState or {}
                addon.QuestValue.ObserveSpeed(S.valueModel, S.insights.speedState, active.id, activeMeasured.yards, F.SessionTime())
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
            elseif F.FieldLanding then
                F.FieldLanding(ranked)
            end
            local routeQuest, route = snapshot.routeQuest, snapshot.route
            local xpNeeded, levelUpQuest, nextQuest = snapshot.xpNeeded, snapshot.levelUpQuest, snapshot.nextQuest
            local note, details
            local perf = addon.Performance
            local step = perf:Begin()
            local trip = not (flight.active or S.combatQuestID) and F.UpdateOuting(snapshot.planningRanked, measurements, playerLevel, levelUpQuest or routeQuest or S.objectiveLock)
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
                    note = F.DescribeRecommendation(routeQuest, playerLevel)
                end
                details = F.DescribeOuting(trip.stops)
            elseif routeQuest then
                local rounded = math.floor((route.saving + 5) / 10) * 10
                note = L.FollowUpSaving:format(route.depth, rounded)
                details = F.DescribeRoute(routeQuest, route)
            end
            local forecast = not (trip or levelUpQuest) and route
            snapshot.decision = levelUpQuest and "levelUp" or trip and "outing" or route and "followUp" or "ranking"
            snapshot.decisionSaving = not levelUpQuest and ((trip and trip.saving) or (route and route.saving)) or nil
            step = perf:Begin()
            F.RenderQuestList(ranked, routeQuest, note, details, playerLevel, xpNeeded, nextQuest, forecast)
            S.tracker:SetFlightView(flight.active, FlightStep(S.shownQuests[1]))
            perf:Finish("dist:render", step)
            step = perf:Begin()
            F.UpdateMapMarker()
            perf:Finish("dist:map", step)
            local activeMeasurement = snapshot.activeMeasurement
            S.activeDirection = activeMeasurement and activeMeasurement.east and activeMeasurement or nil
            step = perf:Begin()
            S.tracker:RenderDistances(measurements)
            perf:Finish("dist:tracker", step)
            -- Nearby offers on the timer: every 5 s while moving, every 30 s while standing (scanning
            -- Questie's quest-giver pins is expensive in cities); quest-log updates always rescan.
            if F.RefreshNearbyOffers and F.OfferRescanDue() then
                step = perf:Begin()
                F.RefreshNearbyOffers(S.distanceMaps, S.questTargetMaps, Enum and Enum.UIMapType)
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
        F.UpdateMapMarker()
        S.tracker:Render(nil, message, S.skippedQuestIDs)
        UpdateDistanceTicker()
        addon.RefreshQuestNotepad()
    end

    local function UpdateQuestieTicker()
        if TrackingVisible() and integration.IsReady() and (S.settings.useQuestieKillLocations or S.settings.showQuestieOffers) then
            if not tickers.questie then
                tickers.questie = C_Timer.NewTicker(5, F.ScheduleRefresh)
                F.ScheduleRefresh()
            end
        elseif tickers.questie then
            tickers.questie:Cancel()
            tickers.questie = nil
        end
    end

    F.RenderEmpty = RenderEmpty
    F.TrackingVisible = TrackingVisible
    F.UpdateDirection = UpdateDirection
    F.UpdateDirectionTicker = UpdateDirectionTicker
    F.UpdateDistanceTicker = UpdateDistanceTicker
    F.UpdateDistances = UpdateDistances
    F.UpdateQuestieTicker = UpdateQuestieTicker
end
