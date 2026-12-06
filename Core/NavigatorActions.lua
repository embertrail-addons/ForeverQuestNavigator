local _, addon = ...
local L = addon.L
local integration = addon.QuestieIntegration
-- Quest actions of the navigator: pinning, holding, selecting and avoiding objectives.
-- Installed by Core/Bootstrap.lua with the shared navigator state S, functions F and
-- shared tables.
addon.NavigatorActions = {}

function addon.NavigatorActions.Install(S, F, shared)
    local flight = shared.flight
    local function CanPinQuest(id)
        return type(id) == "number" and id > 0 and C_QuestLog and C_QuestLog.IsOnQuest
            and C_QuestLog.IsOnQuest(id) and not S.skippedQuestIDs[id]
            and not (C_QuestLog.IsFailed and C_QuestLog.IsFailed(id))
            and not (C_QuestLog.IsQuestDisabledForSession and C_QuestLog.IsQuestDisabledForSession(id))
            and (not addon.QuestLog.IsSpecialQuest(C_QuestLog, id) or (S.questMarkers and S.questMarkers[id] ~= nil))
    end

    local UpdateQuestLogButton = function()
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
        if effect.refresh then F.ScheduleRefresh() end
        if effect.measure then F.UpdateDistances() end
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

    F.ApplyQuestAction = ApplyQuestAction
    F.AvoidObjective = AvoidObjective
    F.CanPinQuest = CanPinQuest
    F.RestoreAvoidedObjectives = RestoreAvoidedObjectives
    F.SelectObjective = SelectObjective
    F.SelectQuest = SelectQuest
    F.ToggleQuestHold = ToggleQuestHold
    F.UpdateQuestLogButton = UpdateQuestLogButton
end
