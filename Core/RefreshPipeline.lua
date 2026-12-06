local _, addon = ...
local L = addon.L
local integration = addon.QuestieIntegration
-- The navigator's full refresh as named stages: read the quest log, combat markers, own
-- state, map POIs, Questie objectives, turn-ins, eligible quests, chains, render,
-- distances, offers, tail. Each stage gets one context table, may stop the run (return
-- true) and is measured as "refresh:<stage>" in /fqn perf.
-- Installed by Core/Bootstrap.lua with the shared navigator state S and functions F.
local Pipeline = {}
addon.RefreshPipeline = Pipeline

-- Generic runner: stages = {{name, run(ctx) -> stop}}. Returns the name of the stage that
-- stopped the run, or nil when all ran.
function Pipeline.Run(stages, ctx, perf)
    for _, stage in ipairs(stages) do
        local started = perf and perf:Begin()
        local stop = stage.run(ctx)
        if perf then perf:Finish("refresh:" .. stage.name, started) end
        if stop then return stage.name end
    end
end

function Pipeline.Install(S, F)
    local function Empty(message)
        S.nearbyOffers = nil
        S.tracker:RenderNearbyOffers()
        F.RenderEmpty(message)
        return true
    end

    Pipeline.stages = {
        {name = "read", run = function(ctx)
            S.refreshPending = false
            addon.UpdateRecovery()
            S.movementState = nil
            addon.QuestRewards.Clear()
            S.navigationSnapshot = nil
            S.routeChains = nil
            S.turnInLocations, S.questJourneys = S.turnInLocations or {}, nil
            S.questMeasurements = nil
            S.objectiveDistances = nil
            S.questDestinations = {}
            ctx.quests, ctx.used = addon.QuestLog.Read(C_QuestLog)
            -- Questie turn-in lookups are expensive and never change for a quest: keep them,
            -- but only for quests still in the log (also the per-map turn-in markers).
            local inLog = {}
            for _, quest in ipairs(ctx.quests or {}) do inLog[quest.id] = true end
            -- Unknown results are retried (Questie data can arrive after the first lookup).
            for id, location in pairs(S.turnInLocations) do
                if not inLog[id] or location == false then S.turnInLocations[id] = nil end
            end
            S.insights.turnInMarkers = S.insights.turnInMarkers or {}
            for key in pairs(S.insights.turnInMarkers) do
                if not inLog[tonumber(key:match("^(%d+)"))] then S.insights.turnInMarkers[key] = nil end
            end
        end},
        {name = "combat", run = function(ctx)
            S.insights.combatMarkers = integration.GetCombatMarkers(ctx.quests, C_QuestLog)
            S.insights.sharedCounts = addon.TargetMarks.SharedCounts(S.insights.combatMarkers, ctx.quests)
        end},
        {name = "state", run = function(ctx)
            local quests = ctx.quests
            if S.valueModel and quests then
                S.insights.effortState = S.insights.effortState or {}
                addon.QuestValue.ObserveEffort(S.valueModel, S.insights.effortState, quests, F.SessionTime())
            end
            S.insights.newlyAccepted = {}
            if quests then
                local present = {}
                for _, quest in ipairs(quests) do
                    present[quest.id] = true
                    if S.insights.previousQuestIDs and not S.insights.previousQuestIDs[quest.id] then S.insights.newlyAccepted[quest.id] = true end
                end
                S.insights.previousQuestIDs = present
                for id in pairs(S.insights.previousCamps or {}) do if not present[id] then S.insights.previousCamps[id] = nil end end
            end
            addon.OutingLedger.Sync(S.insights.roundLedger, quests, C_QuestLog and C_QuestLog.GetQuestObjectives,
                C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted)
            if S.workspace then S.workspace:Sync(quests, S.skippedQuestIDs) end
            if not S.insights.lastLevel or S.insights.lastLevel <= 0 then
                local level = addon.Client.Level()
                if type(level) == "number" and level > 0 then S.insights.lastLevel = level end
            end
            S.questCapacity = addon.QuestCapacity.FromCount(ctx.used, C_QuestLog, MAX_QUESTLOG_QUESTS)
            addon.SyncExcursion(quests)
            if quests and S.heldQuest and addon.TrackerState.HoldEnded(S.heldQuest, quests) then
                S.heldQuest, S.manualQuestID, S.objectiveLock, S.outing = nil, nil, nil, nil
                F.UpdateQuestLogButton()
            end
            local progress = addon.TrackerState.Progress(quests, C_QuestLog, S.skippedQuestIDs)
            if progress and F.ZoneGoalText then
                progress.goal = F.ZoneGoalText()
                local goal = F.ZoneGoalProgress and F.ZoneGoalProgress()
                progress.goalFraction = goal and goal.total > 0 and goal.done / goal.total or nil
            end
            S.tracker:SetProgress(progress)
            if quests then
                local present = {}
                for _, quest in ipairs(quests) do
                    present[quest.id] = true
                    local avoided = S.avoidedObjectives[quest.id]
                    if avoided then
                        local goals = C_QuestLog.GetQuestObjectives and C_QuestLog.GetQuestObjectives(quest.id)
                        for index in pairs(avoided) do
                            if quest.readyToTurnIn or (goals and (not goals[index] or goals[index].finished)) then avoided[index] = nil end
                        end
                    end
                end
                for id in pairs(S.avoidedObjectives) do if not present[id] then S.avoidedObjectives[id] = nil end end
            end
            if not quests then return Empty(L.QuestLogUnavailable) end
        end},
        {name = "poi", run = function(ctx)
            local _
            ctx.mapType = Enum and Enum.UIMapType
            S.questMarkers, _, ctx.localMaps, ctx.targetMaps, S.playerZoneID = addon.QuestLocation.GetLocalQuestMarkers(C_Map, C_QuestLog, ctx.mapType, true)
            S.questTargetMaps = ctx.targetMaps
            S.distanceMaps = ctx.localMaps
            if not S.questMarkers or (IsInInstance and IsInInstance()) then return Empty(L.OutdoorMapUnavailable) end
            S.objectiveMarkers, S.killMarkers = nil, nil
        end},
        {name = "objectives", run = function(ctx)
            if ctx.localMaps and integration.IsReady() then
                S.objectiveMarkers, S.killMarkers = integration.GetObjectiveMarkers(ctx.quests, C_QuestLog, ctx.targetMaps,
                    S.settings.useQuestieKillLocations)
                for id, markers in pairs(S.objectiveMarkers or {}) do S.questMarkers[id] = markers end
            end
        end},
        {name = "turnins", run = function(ctx) F.SetTurnInMarkers(ctx.quests, ctx.mapType, ctx.targetMaps) end},
        {name = "eligible", run = function(ctx)
            local quests = ctx.quests
            addon.AdventureSupport.ApplyCorrections(S.questMarkers, quests, S.targetCorrections, C_QuestLog.GetQuestObjectives)
            local explicitID = S.manualQuestID or (S.workspace and S.workspace:Current())
            if explicitID then
                for _, quest in ipairs(quests) do
                    if quest.id == explicitID and (not quest.special or quest.readyToTurnIn) then
                        S.questMarkers[quest.id] = S.questMarkers[quest.id] or {}
                        break
                    end
                end
            end
            S.eligibleQuests = addon.QuestPrioritizer.Rank(quests, S.skippedQuestIDs, S.questMarkers)
            local excursionStop = addon.ExcursionPlan.Current(S.insights.excursion)
            S.eligibleQuests = addon.RepeatablePolicy.Quests(S.eligibleQuests, S.settings.repeatablePolicy,
                S.manualQuestID or S.workspace and S.workspace:Current() or excursionStop and excursionStop.quest.id)
            F.UpdateSharedItems()
            if S.insights.pendingLevel then
                S.insights.levelReport = {entries = addon.QuestInsights.LevelChanges(S.eligibleQuests, S.insights.pendingLevel.before, S.insights.pendingLevel.after),
                    deadline = F.SessionTime() + 60}
                S.insights.pendingLevel = nil
            end
            if #S.eligibleQuests == 0 then
                S.manualQuestID = nil
                S.heldQuest = nil
                F.RenderEmpty(L.NoMatchingQuests)
                F.RefreshNearbyOffers(ctx.localMaps, ctx.targetMaps, ctx.mapType)
                return true
            end
            local measured = {}
            for _, quest in ipairs(S.eligibleQuests) do
                local markers = S.questMarkers and S.questMarkers[quest.id]
                if not quest.readyToTurnIn and not (S.objectiveMarkers and S.objectiveMarkers[quest.id]) then
                    local destination = F.GetQuestDestination(quest.id)
                    local target = destination and destination.questieTrigger
                    if not target and (not markers or #markers == 0) then
                        target = addon.QuestLocation.GetOutdoorWaypoint(C_Map, C_QuestLog, ctx.mapType, ctx.targetMaps, quest.id)
                    end
                    if target then
                        target.objective = true
                        markers = { target }
                        S.questMarkers[quest.id] = markers
                    end
                end
                if markers and #markers > 0 then measured[#measured + 1] = quest.id end
            end
            addon.AdventureSupport.ApplyCorrections(S.questMarkers, S.eligibleQuests, S.targetCorrections, C_QuestLog.GetQuestObjectives)
            local seen = {}
            for _, id in ipairs(measured) do seen[id] = true end
            for _, quest in ipairs(S.eligibleQuests) do
                if not seen[quest.id] and S.questMarkers[quest.id] and #S.questMarkers[quest.id] > 0 then measured[#measured + 1] = quest.id end
            end
            ctx.measured = measured
        end},
        {name = "chains", run = function(ctx)
            if #S.eligibleQuests == 0 or not integration.IsReady() then return end
            -- Chains change with quests, finished objectives, level, skips and maps - not with every kill.
            local skipped = {}
            for id in pairs(S.skippedQuestIDs or {}) do skipped[#skipped + 1] = id end
            table.sort(skipped)
            local chainKey = integration.StateKey(S.eligibleQuests, C_QuestLog, integration.MapKey(ctx.targetMaps) .. ":"
                .. tostring(addon.Client.Level()) .. ":" .. table.concat(skipped, ",") .. ":" .. (S.insights.questDataVersion or 0))
            local cached = S.insights.chainCache
            if cached and cached.key == chainKey and F.SessionTime() - cached.at < 60 then
                S.routeChains = cached.chains
            else
                S.routeChains = addon.QuestieRoutes.GetChains(C_Map, C_QuestLog, S.eligibleQuests, S.questMarkers,
                    S.killMarkers, S.skippedQuestIDs, ctx.targetMaps)
                S.insights.chainCache = S.routeChains and {key = chainKey, at = F.SessionTime(), chains = S.routeChains} or nil
            end
        end},
        {name = "render", run = function(ctx)
            S.measurableQuestIDs = #ctx.measured > 0 and ctx.measured or nil
            if not S.measurableQuestIDs then S.objectiveLock = nil end
            if not S.measurableQuestIDs or not F.TrackingVisible() then
                local level = addon.Client.Level()
                local ranked = addon.QuestPrioritizer.RankByDistance(S.eligibleQuests, {}, nil, level)
                F.RenderQuestList(ranked, nil, nil, nil, level, addon.QuestLog.GetXPToNextLevel())
                F.UpdateMapMarker()
            end
        end},
        {name = "distances", run = function() F.UpdateDistanceTicker() end},
        {name = "offers", run = function(ctx) F.RefreshNearbyOffers(ctx.localMaps, ctx.targetMaps, ctx.mapType) end},
        {name = "tail", run = function()
            if S.tracker.SetAdvice and F.AdviceShort then S.tracker:SetAdvice(F.AdviceShort()) end
            addon.RefreshQuestNotepad()
            if S.settings.groupSync then addon.GroupSync.MarkDirty() F.SyncGroup() end
        end},
    }

    function F.RunRefresh()
        return Pipeline.Run(Pipeline.stages, {}, addon.Performance)
    end
end
