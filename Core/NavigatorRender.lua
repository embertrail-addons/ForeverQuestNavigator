local _, addon = ...
local L = addon.L
local integration = addon.QuestieIntegration
-- Navigator content: choosing the shown quest, its notes, rewards, route preview, nearby
-- stops and the final render of the quest list (RenderQuestList).
-- Installed by Core/Bootstrap.lua with the shared navigator state S, functions F and the
-- table of last rendered content (shown, used to skip identical re-renders).
addon.NavigatorRender = {}

function addon.NavigatorRender.Install(S, F, shown)
    local function GetNearbyStops(quest, destination, ranked, playerLevel)
        if not (destination and destination.zoneID and destination.target) then return end
        local distance = addon.QuestLocation.GetDistanceMetric(C_Map, destination.target)
        if not distance then return end
        local stops
        for _, candidate in ipairs(ranked) do
            if candidate.id ~= quest.id and not addon.QuestPrioritizer.IsLowPriority(candidate, playerLevel) then
                local other = F.GetQuestDestination(candidate.id)
                if other and other.target and other.zoneID == destination.zoneID then
                    local range = distance(destination.target, other.target)
                    if range and range <= 500 then
                        stops = stops or {}
                        stops[#stops + 1] = { quest = candidate, yards = math.floor(range + 0.5) }
                    end
                end
            end
        end
        if stops then
            table.sort(stops, function(a, b)
                if a.yards ~= b.yards then return a.yards < b.yards end
                return a.quest.id < b.quest.id
            end)
        end
        return stops
    end

    local function SameNearbyStops(previous, current)
        if not previous or not current then return previous == current end
        if #previous ~= #current then return false end
        for index, stop in ipairs(current) do
            if previous[index].quest ~= stop.quest or previous[index].yards ~= stop.yards then return false end
        end
        return true
    end

    local function GetObjectiveTargets(quest, objectives)
        return addon.TrackerPresentation.Targets(quest, objectives, S.objectiveDistances, S.questMeasurements, S.avoidedObjectives, S.objectiveLock)
    end

    local SameObjectiveTargets = addon.TrackerPresentation.SameTargets

    local function SameApproachStops(a, b)
        if not a or not b then return a == b end
        if #a ~= #b then return false end
        for index, stop in ipairs(a) do
            if stop.quest ~= b[index].quest then return false end
        end
        return true
    end

    local function DescribeQuestXP(quest, xpNeeded, playerLevel)
        local reward = xpNeeded and addon.QuestLog.GetTurnInXP(quest)
        if not reward then return end
        if reward < xpNeeded then return L.QuestXPRemaining:format(reward, xpNeeded - reward), reward end
        if type(playerLevel) == "number" and playerLevel > 0 and playerLevel < math.huge then
            return L.QuestXPLevelUp:format(reward, playerLevel + 1), reward
        end
        return L.QuestXPReward:format(reward), reward
    end

    local function RankFromQuest(ranked, quest, destination, playerLevel)
        local measured = S.questMeasurements and S.questMeasurements[quest.id]
        local origin = measured and measured.objectiveMarker or destination and destination.target
        local distance = origin and addon.QuestLocation.GetDistanceMetric(C_Map, origin)
        if not distance then return ranked end
        local measurements = {}
        for _, candidate in ipairs(ranked) do
            if candidate.id ~= quest.id then
                local other = F.GetQuestDestination(candidate.id)
                local yards = other and other.target and distance(origin, other.target)
                if yards then measurements[candidate.id] = { yards = yards } end
            end
        end
        return addon.QuestPrioritizer.RankByDistance(ranked, measurements, nil, playerLevel, S.questJourneys)
    end

    local function SameAdditionalQuests(alternatives, zones, routes, rewards)
        if not S.shownQuests or #S.shownQuests ~= #alternatives + 1 then return false end
        for index, quest in ipairs(alternatives) do
            if S.shownQuests[index + 1] ~= quest or shown.zones[index + 1] ~= zones[index + 1]
                or shown.alternativeRoutes[index] ~= routes[index] or shown.rewards[index + 1] ~= rewards[index + 1] then
                return false
            end
        end
        return true
    end

    local function BuildRoutePreview(quest, destination, forecast, nextQuest)
        local target = destination and destination.target
        if not target then return end
        local measurements = S.questMeasurements or {}
        local first = measurements[quest.id]
        local preview = { { quest = quest, target = target, action = target.accessPoint and "access" or quest.readyToTurnIn and "turnIn" or "objective",
            yards = first and first.yards, current = true } }
        local distance = addon.QuestLocation.GetDistanceMetric(C_Map, target)
        if S.workspace and S.workspace:Current() == quest.id then
            for index = 2, math.min(3, #S.workspace.plan.stops) do
                local stop = S.workspace.plan.stops[index]
                local nextDestination = F.GetQuestDestination(stop.id)
                local candidate
                for _, entry in ipairs(S.eligibleQuests or {}) do if entry.id == stop.id then candidate = entry break end end
                if not (candidate and nextDestination and nextDestination.target) then break end
                preview[#preview + 1] = {quest = candidate, target = nextDestination.target,
                    action = candidate.readyToTurnIn and "turnIn" or "objective"}
            end
            return preview
        end
        local function AddStop(candidate, marker, action)
            if not marker or #preview == 3 then return end
            local previous = preview[#preview].target
            local yards = distance and distance(previous, marker)
            preview[#preview + 1] = { quest = candidate, target = marker, action = action, yards = yards }
        end
        if first and first.objectiveMarker then
            for index = 2, #(first.accessSteps or {}) do AddStop(quest, first.accessSteps[index], "access") end
            AddStop(quest, first.objectiveMarker, "objective")
        end
        if not (S.manualQuestID or S.objectiveLock) and S.outing and S.outing.stops[1]
            and S.outing.stops[1].quest.id == quest.id then
            for index = 2, #S.outing.stops do
                local candidate = S.outing.stops[index].quest
                local measured = measurements[candidate.id]
                AddStop(candidate, measured and measured.marker, candidate.readyToTurnIn and "turnIn" or "objective")
            end
        elseif not (S.manualQuestID or S.objectiveLock) and forecast and S.routeChains and S.routeChains[quest.id] then
            local chain = S.routeChains[quest.id]
            if not quest.readyToTurnIn then AddStop(quest, chain.finisher, "turnIn") end
            for _, stop in ipairs(chain.stops) do
                if stop.depth <= forecast.depth then
                    AddStop({ id = stop.questID, title = stop.title }, stop, stop.action)
                end
            end
        elseif nextQuest and not (S.manualQuestID or S.objectiveLock) then
            local measured = measurements[nextQuest.id]
            AddStop(nextQuest, measured and measured.marker, "objective")
        end
        local journey = S.questJourneys and S.questJourneys[quest.id]
        if journey and journey.goals == 1 then
            if journey.exitSteps then
                for _, point in ipairs(journey.exitSteps) do AddStop(quest, point, "access") end
            elseif journey.exit then AddStop(quest, journey.exit, "access") end
            AddStop(quest, journey.finisher, "turnIn")
        end
        return preview
    end

    local function SameRoutePreview(a, b)
        if not a or not b then return a == b end
        if #a ~= #b then return false end
        for index, stop in ipairs(a) do
            local other = b[index]
            if stop.quest.id ~= other.quest.id or stop.quest.title ~= other.quest.title or stop.action ~= other.action
                or stop.target.mapID ~= other.target.mapID or stop.target.x ~= other.target.x or stop.target.y ~= other.target.y
                or math.floor(stop.yards or -1) ~= math.floor(other.yards or -1) then return false end
        end
        return true
    end

    local function SameAreaOverview(a, b)
        if not a or not b then return a == b end
        if a.zoneID ~= b.zoneID or a.objectives ~= b.objectives or a.turnIns ~= b.turnIns or #a.entries ~= #b.entries then
            return false
        end
        for index, entry in ipairs(a.entries) do
            local other = b.entries[index]
            if entry.quest ~= other.quest or entry.yards ~= other.yards or entry.objectives ~= other.objectives
                or entry.target.mapID ~= other.target.mapID or entry.target.x ~= other.target.x or entry.target.y ~= other.target.y then
                return false
            end
        end
        return true
    end

    -- Which quest the navigator shows: explicit choices (manual, objective lock, recovery,
    -- flight, combat, outing, tour, detour, level hold) win over the route suggestion.
    local function ChooseShownQuest(ranked, routeQuest, routeNote, routeDetails, playerLevel)
        local quest = ranked[1]
        local tourID = S.workspace and S.workspace:Current()
        local excursionStop = addon.ExcursionPlan.Current(S.insights.excursion)
        local levelHold = S.insights.levelHold and F.SessionTime() <= S.insights.levelHold.untilTime and S.insights.levelHold.id
        local landingPick = S.insights.landingPick and S.insights.landingPick.id
        local selectedQuestID = S.manualQuestID or (S.objectiveLock and S.objectiveLock.questID) or addon.RecoveryQuestID or S.flight.questID or S.combatQuestID
            or (excursionStop and excursionStop.action ~= "accept" and excursionStop.quest.id) or tourID or (S.temporaryDetour and S.temporaryDetour.questID) or landingPick or levelHold
        if selectedQuestID then
            local manualQuest
            for _, candidate in ipairs(ranked) do
                if candidate.id == selectedQuestID then
                    manualQuest = candidate
                    break
                end
            end
            if manualQuest then
                quest = manualQuest
            else
                if levelHold == selectedQuestID then S.insights.levelHold, levelHold = nil, nil end
                if landingPick == selectedQuestID then S.insights.landingPick, landingPick = nil, nil end
                S.manualQuestID = nil
                S.heldQuest = nil
                S.objectiveLock = nil
                S.flight.questID = nil
                S.combatQuestID = nil
            end
        end
        if not (S.manualQuestID or S.objectiveLock or addon.RecoveryQuestID or S.flight.questID or S.combatQuestID or landingPick or levelHold or excursionStop or tourID or (S.temporaryDetour and S.temporaryDetour.questID)) and routeQuest then
            quest = routeQuest
        else
            routeNote = S.manualQuestID and (S.heldQuest and L.HeldQuestReason or L.ManualSelection)
                or F.DescribeRecommendation(quest, playerLevel)
            routeDetails = nil
        end
        if tourID and quest.id == tourID and not S.manualQuestID then
            routeNote = L.TourRunning S.navigationSnapshot.decision = "tour"
        end
        if excursionStop then routeNote = L.ExcursionCurrent S.navigationSnapshot.decision = "excursion" end
        if landingPick and quest.id == landingPick and not (S.manualQuestID or S.objectiveLock or excursionStop or tourID) then
            routeNote = L.LandedReason
        end
        if addon.RecoveryState and addon.RecoveryState.active and not addon.RecoveryQuestID then addon.RecoveryQuestID = quest.id end
        if levelHold and quest.id == levelHold and not (S.manualQuestID or S.objectiveLock or excursionStop or tourID) then
            routeNote = L.AdventureLevelShort S.navigationSnapshot.decision, S.navigationSnapshot.decisionSaving = "levelReview", nil
        end
        return quest, routeNote, routeDetails, tourID, excursionStop, levelHold
    end

    -- Short context note for the shown quest: progress, shared stops, feedback, group
    -- members and quest-log capacity. summaryImportant keeps the summary visible.
    local function ContextNote(quest, routeNote, routeQuest, tourID, playerLevel)
        local progressHint = addon.QuestTools.ProgressHint(quest)
        if progressHint then routeNote = routeNote and (routeNote .. " · " .. progressHint) or progressHint end
        local summaryImportant = not not (S.manualQuestID or tourID or routeQuest or quest.readyToTurnIn or progressHint
            or addon.QuestPrioritizer.GetDifficulty(quest, playerLevel) == "red")
        for _, bundle in ipairs(S.navigationSnapshot.decision == "ranking" and S.navigationSnapshot.bundles or {}) do
            for _, entry in ipairs(bundle.entries) do
                if entry.quest.id == quest.id then
                    local hint = L.SharedStopCount:format(#bundle.entries)
                    summaryImportant = true
                    routeNote = routeNote and (routeNote .. " · " .. hint) or hint
                    break
                end
            end
        end
        local feedback = S.navigationSnapshot.feedback and S.navigationSnapshot.feedback[quest.id]
        if feedback then routeNote = (routeNote and (routeNote .. " · ") or "") .. L.FeedbackActive summaryImportant = true end
        -- Mobs here also count for other open quests (for example kill murlocs + collect murloc eyes).
        -- The details ("Murloc Eyes · Drop 3/8") are shown under the matching objective line.
        local sharing = not quest.readyToTurnIn and addon.TargetMarks.SharedQuests(S.insights.combatMarkers, quest.id, S.eligibleQuests)
        if sharing and #sharing > 0 then summaryImportant = true end
        local mates = addon.GroupSync.Showing(S.settings) and addon.GroupSync.Describe(quest.id)
        if mates then routeNote = (routeNote and (routeNote .. " · ") or "") .. L.GroupSyncMates:format(mates) end
        local nearby = F.MatesNote and F.MatesNote(quest)
        local danger = addon.Comfort.DangerText(quest, playerLevel or addon.Client.Level())
        if danger then routeNote = (routeNote and (routeNote .. " · ") or "") .. danger summaryImportant = true end
        local timer = F.TimerNote and F.TimerNote(quest)
        if timer then routeNote = (routeNote and (routeNote .. " · ") or "") .. timer summaryImportant = true end
        if nearby then routeNote = (routeNote and (routeNote .. " · ") or "") .. nearby end
        if quest.readyToTurnIn and S.navigationSnapshot.capacity and (S.navigationSnapshot.capacity.full or S.navigationSnapshot.capacity.reserveNeeded) then
            routeNote = (routeNote and (routeNote .. " · ") or "") .. (S.navigationSnapshot.capacity.full and L.FreeQuestSlot or L.ReserveQuestSlot)
        end
        return routeNote, summaryImportant
    end

    -- XP line, reward details and the single-turn-in level-up forecast.
    local function DescribeRewardLines(quest, xpNeeded, playerLevel, routeQuest, routeNote, routeDetails, nextQuest)
        local rewardText, reward = DescribeQuestXP(quest, xpNeeded, playerLevel)
        local rewardDetails = S.settings.showQuestXP and xpNeeded and rewardText or nil
        if S.settings.showQuestRewards ~= false then
            local info = addon.QuestRewards.Client(quest.id)
            rewardDetails = (rewardDetails and (rewardDetails .. "\n") or "") .. addon.QuestRewards.Describe(info)
            local comparison = S.settings.showRewardComparison ~= false and addon.RewardComparison.Describe(info)
            if comparison then rewardDetails = rewardDetails .. "\n" .. comparison end
        end
        local rewards = {}
        if S.settings.showQuestXP and reward then
            rewards[1] = addon.TrackerPresentation.XPLine(reward, xpNeeded, playerLevel)
        end
        if reward and reward >= xpNeeded and type(playerLevel) == "number" and playerLevel > 0 and playerLevel < math.huge then
            if quest.readyToTurnIn and not S.manualQuestID and not (routeQuest and routeDetails) then
                routeNote = L.LevelUpOnTurnIn
            end
            local forecast = L.LevelUpForecast:format(reward, xpNeeded, playerLevel + 1)
            if nextQuest and quest == routeQuest then
                local title = nextQuest.title or L.QuestNumber:format(nextQuest.id)
                forecast = forecast .. "\n" .. L.LevelUpNextQuest:format(title)
            end
            routeDetails = routeDetails and (routeDetails .. "\n" .. forecast) or forecast
        elseif rewards[1] then
            routeDetails = routeDetails and (routeDetails .. "\n" .. rewardText) or rewardText
        end
        if routeNote == L.LevelUpOnTurnIn and S.settings.showQuestXP and reward and reward >= xpNeeded then routeNote = nil end
        return rewardText, reward, rewardDetails, rewards, routeNote, routeDetails
    end

    -- Level forecast over several of the nearest ready turn-ins, plus quests that unlock
    -- then (Questie pins and known follow-ups, cached for 30 seconds).
    local function LevelForecastLine(playerLevel, xpNeeded)
        local levelPlan = addon.LevelForecast.FromQuests(S.eligibleQuests, S.questMeasurements, addon.QuestLog.GetTurnInXP, xpNeeded)
        if levelPlan then
            local text = L.LevelForecastRoute:format(playerLevel + 1, levelPlan.count, levelPlan.total)
            -- Pins Questie draws plus known follow-ups from the database, cached for 30 seconds.
            local cache = S.insights.soonCache
            if not cache or cache.level ~= playerLevel or F.SessionTime() - cache.at > 30 then
                local ids = {}
                for _, quest in ipairs(S.eligibleQuests or {}) do ids[#ids + 1] = quest.id end
                for _, entry in ipairs(S.session and S.session.data.recent or {}) do ids[#ids + 1] = entry.id end
                local set = integration.SoonSet and integration.SoonSet() or {}
                for id in pairs(integration.SoonFollowUps and integration.SoonFollowUps(ids, playerLevel, S.questTargetMaps) or {}) do set[id] = true end
                local count = 0
                for _ in pairs(set) do count = count + 1 end
                cache = {level = playerLevel, at = F.SessionTime(), count = count}
                S.insights.soonCache = cache
            end
            if cache.count > 0 then text = text .. " · " .. L.LevelForecastUnlocks:format(cache.count) end
            return text
        end
    end

    local function RenderQuestList(ranked, routeQuest, routeNote, routeDetails, playerLevel, xpNeeded, nextQuest, forecast)
        S.navigationSnapshot = S.navigationSnapshot or { measurements = S.questMeasurements or {},
            objectiveDistances = S.objectiveDistances or {}, ranked = ranked, playerLevel = playerLevel, capacity = S.questCapacity }
        S.navigationSnapshot.sharedItems = S.insights.sharedItems
        S.navigationSnapshot.pickupPlanning = S.insights.pickupPlanning
        S.navigationSnapshot.chains = addon.QuestInsights.Chains(C_Map, Enum and Enum.UIMapType, ranked, S.routeChains, S.questMeasurements)
        local quest, tourID, excursionStop, levelHold
        quest, routeNote, routeDetails, tourID, excursionStop, levelHold =
            ChooseShownQuest(ranked, routeQuest, routeNote, routeDetails, playerLevel)
        local summaryImportant
        routeNote, summaryImportant = ContextNote(quest, routeNote, routeQuest, tourID, playerLevel)
        local destination = F.GetQuestDestination(quest.id)
        if S.manualQuestID then ranked = RankFromQuest(ranked, quest, destination, playerLevel) end
        local alternatives = {}
        for _, candidate in ipairs(ranked) do
            if candidate.id ~= quest.id then
                alternatives[#alternatives + 1] = candidate
            end
        end
        local rewardText, reward, rewardDetails, rewards
        rewardText, reward, rewardDetails, rewards, routeNote, routeDetails =
            DescribeRewardLines(quest, xpNeeded, playerLevel, routeQuest, routeNote, routeDetails, nextQuest)
        if xpNeeded and not (reward and reward >= xpNeeded) and type(playerLevel) == "number" and playerLevel > 0 then
            local text = LevelForecastLine(playerLevel, xpNeeded)
            if text then routeDetails = routeDetails and (routeDetails .. "\n" .. text) or text end
        end
        local nearbyStops = GetNearbyStops(quest, destination, ranked, playerLevel)
        local approachStops
        local flightContext = addon.QuestLocation.GetFlightContext(C_Map, S.distanceMaps, S.flight.routes)
        local zones, alternativeRoutes = {}, {}
        if destination then
            local nextStop = F.DescribeDestination(quest, destination)
            local measured = S.questMeasurements and S.questMeasurements[quest.id]
            if measured and measured.objectiveMarker then
                local marker = measured.marker
                nextStop = L.AccessRoute:format(marker.accessName or L.SavedAccess, marker.x * 100, marker.y * 100, measured.accessLeg)
                    .. "\n" .. nextStop
            end
            local journey = S.questJourneys and S.questJourneys[quest.id]
            if journey then nextStop = nextStop .. "\n" .. L.JourneyEstimate:format(journey.totalYards, journey.returnYards) end
            routeDetails = routeDetails and (nextStop .. "\n" .. routeDetails) or nextStop
            if destination.zoneID ~= S.playerZoneID then zones[1] = destination.zoneName end
            local flightText = F.GetFlightHint(quest.id, destination, flightContext)
            if flightText then
                routeDetails = routeDetails .. "\n" .. flightText
            else
                approachStops = addon.QuestRoute.GetStopsOnApproach(C_Map, quest, ranked, S.questMeasurements, playerLevel)
            end
        end
        for index, alternative in ipairs(alternatives) do
            local fullReward, xp
            if S.settings.showQuestXP then
                fullReward, xp = DescribeQuestXP(alternative, xpNeeded, playerLevel)
                if xp then
                    local format = xp >= xpNeeded and L.QuestXPCompactLevelUp or L.QuestXPReward
                    rewards[index + 1] = format:format(xp)
                end
            end
            local other = F.GetQuestDestination(alternative.id)
            if other then
                local details = F.DescribeDestination(alternative, other)
                local measured = S.questMeasurements and S.questMeasurements[alternative.id]
                if measured and measured.objectiveMarker then
                    local marker = measured.marker
                    details = L.AccessRoute:format(marker.accessName or L.SavedAccess, marker.x * 100, marker.y * 100, measured.accessLeg)
                        .. "\n" .. details
                end
                local journey = S.questJourneys and S.questJourneys[alternative.id]
                if journey then details = details .. "\n" .. L.JourneyEstimate:format(journey.totalYards, journey.returnYards) end
                if other.zoneID ~= S.playerZoneID then zones[index + 1] = other.zoneName end
                local hint = F.GetFlightHint(alternative.id, other, flightContext)
                if hint then details = details .. "\n" .. hint end
                if fullReward and fullReward ~= rewards[index + 1] then details = details .. "\n" .. fullReward end
                alternativeRoutes[index] = details
            end
        end
        local rawObjectives = C_QuestLog.GetQuestObjectives and C_QuestLog.GetQuestObjectives(quest.id)
        local targets = GetObjectiveTargets(quest, rawObjectives)
        if targets and not quest.readyToTurnIn then
            local _, byObjective = addon.TargetMarks.SharedDetails(S.insights.combatMarkers, quest.id, S.eligibleQuests,
                function(id) return C_QuestLog.GetQuestObjectives and C_QuestLog.GetQuestObjectives(id) end)
            for _, goal in ipairs(targets) do
                local lines = {}
                for index, record in ipairs(not goal.finished and byObjective[goal.index] or {}) do
                    if index <= 2 then lines[index] = L.SharedObjective:format(addon.TargetMarks.SharedText(record, L)) end
                end
                goal.sharedText = #lines > 0 and table.concat(lines, "\n") or nil
            end
        end
        local hasMap = destination ~= nil
        local text = quest.readyToTurnIn and L.ReadyToTurnIn or (not targets and L.SeeQuestLog or "")
        if quest.special and quest.readyToTurnIn and not (destination and destination.target) then text = text .. "\n" .. L.SpecialTurnInUnknown end
        local reasonLines = { L.WhyThisQuest }
        if S.heldQuest then reasonLines[#reasonLines + 1] = S.heldQuest.policy == "turnIn" and L.PriorityUntilTurnIn
            or S.heldQuest.policy == "complete" and L.PriorityUntilComplete or L.HeldQuestReason end
        if S.manualQuestID then
            reasonLines[#reasonLines + 1] = L.ManualQuestReason
        elseif S.objectiveLock then
            reasonLines[#reasonLines + 1] = L.ManualObjectiveReason
        else
            reasonLines[#reasonLines + 1] = L.AutomaticQuestReason
        end
        reasonLines[#reasonLines + 1] = addon.DescribeQuest(quest, S.questMeasurements and S.questMeasurements[quest.id], true)
        local fit = F.DescribeRecommendation(quest, playerLevel)
        if fit then reasonLines[#reasonLines + 1] = fit end
        if routeNote and routeNote ~= fit then reasonLines[#reasonLines + 1] = routeNote end
        if forecast then
            if routeDetails then reasonLines[#reasonLines + 1] = routeDetails end
        end
        local preparation = addon.TravelPreparation.Describe(S.questMeasurements and S.questMeasurements[quest.id], S.settings, C_Container, GetInventoryItemDurability, NUM_BAG_SLOTS)
        if preparation then
            reasonLines[#reasonLines + 1] = preparation
            routeDetails = routeDetails and (routeDetails .. "\n" .. preparation) or preparation
        end
        table.insert(reasonLines, S.heldQuest and 4 or 3, addon.Recommendation.Short(S.navigationSnapshot, quest, S.manualQuestID or S.objectiveLock))
        local reason = table.concat(reasonLines, "\n")
        local explanation = addon.NavigationHints.Why(S.navigationSnapshot, quest, S.manualQuestID or S.objectiveLock)
        -- Why this quest and not the next best one (only for automatic recommendations).
        local snapshotRanked = S.navigationSnapshot and S.navigationSnapshot.ranked
        local runnerUp = snapshotRanked and snapshotRanked[1] and (snapshotRanked[1].id == quest.id and snapshotRanked[2] or snapshotRanked[1])
        local valueFactors = S.navigationSnapshot and S.navigationSnapshot.factors
        local comparison = not (S.manualQuestID or S.objectiveLock) and runnerUp and runnerUp.id ~= quest.id and valueFactors
            and addon.QuestValue.Compare(valueFactors[quest.id], valueFactors[runnerUp.id], runnerUp.title, L)
        if comparison then explanation = explanation .. "\n" .. comparison end
        local quality = addon.NavigationHints.TargetText(S.questMeasurements and S.questMeasurements[quest.id] and S.questMeasurements[quest.id].marker)
        reason = reason .. "\n" .. explanation .. "\n" .. quality
        routeDetails = (routeDetails and routeDetails .. "\n" or "") .. quality
        local measured = S.questMeasurements and S.questMeasurements[quest.id]
        local travelTime = not S.flight.active and addon.TravelTime.Describe(measured and measured.yards, S.settings)
        if travelTime then routeDetails = routeDetails .. "\n" .. travelTime reason = reason .. "\n" .. travelTime end
        local overview = addon.BuildZoneOverview(C_Map, Enum and Enum.UIMapType, S.eligibleQuests, S.navigationSnapshot)
        local suggestion = addon.ZoneSuggestion.Find(overview, S.playerZoneID, S.manualQuestID or S.heldQuest
            or (S.settings.quietNavigation and (S.flight.active or (InCombatLockdown and InCombatLockdown()))), measured and measured.yards)
        if suggestion then
            local advisory = L.ZoneSuggestion:format(suggestion.name, suggestion.clusterSuitable, suggestion.clusterYards or suggestion.yards)
            routeDetails = routeDetails .. "\n" .. advisory reason = reason .. "\n" .. advisory
        end
        if not routeNote and not (S.settings.showQuestXP and reward and reward >= xpNeeded) then routeNote = explanation end
        local itemHint = not quest.readyToTurnIn and addon.QuestItemHints.Find(C_QuestLog, quest.id)
        if itemHint then
            local hint = L.QuestItemHint:format(itemHint.name)
            routeDetails = routeDetails and (routeDetails .. "\n" .. hint) or hint
            reason = reason .. "\n" .. hint
        end
        local comparison = addon.PlanningInsights.Compare(S.navigationSnapshot, quest, S.manualQuestID or S.objectiveLock)
        reason = reason .. "\n" .. comparison
        S.navigationSnapshot.comparison = comparison
        local preview = BuildRoutePreview(quest, destination, forecast, nextQuest)
        local area = addon.BuildAreaOverview(C_Map, Enum and Enum.UIMapType, S.playerZoneID, S.eligibleQuests,
            S.questMarkers or {}, S.distanceMaps, S.avoidedObjectives)
        if S.navigationSnapshot then
            S.navigationSnapshot.changeContext = {accepted = S.insights.newlyAccepted, turnedIn = S.insights.turnInUntil and F.SessionTime() <= S.insights.turnInUntil and S.insights.lastTurnIn or nil}
            S.navigationSnapshot.noteRevision = S.insights.noteRevision or 0
            S.navigationSnapshot.activeQuestID = quest.id
            S.navigationSnapshot.activeMeasurement = S.questMeasurements and S.questMeasurements[quest.id]
            S.navigationSnapshot.preparation = preparation
            S.navigationSnapshot.view = { quest = quest, objectives = text, alternatives = alternatives,
                changeNotice = addon.NavigationHints.Change(S.shownQuests and S.shownQuests[1], quest, S.navigationSnapshot, S.manualQuestID or S.objectiveLock),
                manual = S.manualQuestID ~= nil or excursionStop ~= nil, routeNote = routeNote, routeDetails = routeDetails, summaryImportant = summaryImportant,
                reason = reason, zones = zones, alternativeRoutes = alternativeRoutes, preview = preview, rewardDetails = rewardDetails,
                noteText = addon.GetQuestNoteText(quest.id),
                nearbyStops = nearbyStops, rewards = rewards, targets = targets, hasMap = hasMap,
                approachStops = approachStops, area = area }
            S.navigationSnapshot.flying = S.flight.active
            S.navigationSnapshot.excursionStep = excursionStop
            S.navigationSnapshot.excursionPlan = S.insights.excursion
            if excursionStop and excursionStop.action == "accept" then
                local measuredPickup = addon.TemporaryDetour.Measure(C_Map, excursionStop.target)
                S.navigationSnapshot.excursionYards = measuredPickup and measuredPickup.yards
            end
            S.navigationSnapshot.arrived = S.arrivalState and S.arrivalState.arrived
            S.navigationSnapshot.brief = F.BuildDecisionBrief(S.navigationSnapshot, Enum and Enum.UIMapType)
            S.tracker:SetDecisionBrief(S.navigationSnapshot.brief)
        end
        if S.shownQuests and S.shownQuests[1] == quest and S.shownQuests[2] == alternatives[1]
            and S.shownQuests[3] == alternatives[2] and shown.routeNote == routeNote and shown.routeDetails == routeDetails
            and shown.objectives == text
            and SameAdditionalQuests(alternatives, zones, alternativeRoutes, rewards)
            and shown.reason == reason
            and (S.tracker.noteRevision or 0) == (S.insights.noteRevision or 0)
            and (rewardDetails or "") == (S.tracker.rewardDetails and S.tracker.rewardDetails:GetText() or "")
            and SameRoutePreview(shown.routePreview, preview)
            and SameAreaOverview(shown.areaOverview, area)
            and shown.mapAvailable == hasMap
            and SameObjectiveTargets(shown.objectiveTargets, targets)
            and zones[1] == shown.zones[1] and zones[2] == shown.zones[2] and zones[3] == shown.zones[3]
            and alternativeRoutes[1] == shown.alternativeRoutes[1] and alternativeRoutes[2] == shown.alternativeRoutes[2]
            and rewards[1] == shown.rewards[1] and rewards[2] == shown.rewards[2] and rewards[3] == shown.rewards[3]
            and SameNearbyStops(shown.nearbyStops, nearbyStops) and SameApproachStops(shown.approachStops, approachStops) then
            return
        end
        -- Only numbers moved (distances while walking or working a camp): rebuild the tracker at
        -- most every 3 s. The arrow and the navigator distance update on their own every frame.
        local signature = addon.TrackerPresentation.Signature({quest = quest, objectives = text, routeNote = routeNote,
            routeDetails = routeDetails, reason = reason, rewardDetails = rewardDetails, noteRevision = S.insights.noteRevision or 0,
            hasMap = hasMap, alternatives = alternatives, alternativeRoutes = alternativeRoutes, zones = zones, rewards = rewards,
            nearbyStops = nearbyStops, approachStops = approachStops, preview = preview, area = area, targets = targets})
        local now = F.SessionTime()
        if S.shownQuests and S.shownQuests[1] == quest and shown.signature == signature
            and shown.renderedAt and now - shown.renderedAt < 3 and now >= shown.renderedAt then return end
        shown.signature, shown.renderedAt = signature, now

        shown.objectives = text
        shown.reason = reason
        shown.routePreview = preview
        shown.areaOverview = area
        shown.mapAvailable = hasMap
        shown.objectiveTargets = targets
        S.shownQuests = { quest }
        F.PlayQuestSound(quest)
        for _, alternative in ipairs(alternatives) do S.shownQuests[#S.shownQuests + 1] = alternative end
        shown.routeNote, shown.routeDetails = routeNote, routeDetails
        shown.zones, shown.alternativeRoutes = zones, alternativeRoutes
        shown.nearbyStops = nearbyStops
        shown.approachStops = approachStops
        shown.rewards = rewards
        local started = addon.Performance:Begin()
        S.tracker:RenderSnapshot(S.navigationSnapshot, S.skippedQuestIDs)
        addon.Performance:Finish("render:tracker", started)
    end

    F.RenderQuestList = RenderQuestList
end
