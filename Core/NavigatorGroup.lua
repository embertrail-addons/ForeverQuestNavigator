local _, addon = ...
local L = addon.L
local integration = addon.QuestieIntegration
-- Group sync, sharing and adopting tours, tour chat text, the target-mark window and the
-- local group test.
-- Installed by Core/Bootstrap.lua with the shared navigator state S, functions F and
-- shared tables.
addon.NavigatorGroup = {}

function addon.NavigatorGroup.Install(S, F, shared)
    local shown = shared.shown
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
        local now, fighting = F.SessionTime(), InCombatLockdown and InCombatLockdown()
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
        local cache, now = S.insights.marksCache, F.SessionTime()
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
            -- The quest you help a mate with: its mobs are marked too.
            local helping = S.insights.helping
            if helping then
                S.insights.mateMobs = S.insights.mateMobs or {}
                local names = S.insights.mateMobs[helping.id] or integration.QuestMobNames(helping.id)
                S.insights.mateMobs[helping.id] = names
                for _, name in ipairs(names) do extra.shared[name] = helping.member end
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
            addon.Hint("dangerWarning", L.DangerWarning:format(table.concat(warned, ", ")), "difficulty_red", true)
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
            local ok, stops = Sync.StartTest(addon.QuestLog.Read(C_QuestLog), C_QuestLog, F.SessionTime())
            if not ok then print("FQN | " .. L.GroupTestNoQuests) return end
            print("FQN | " .. L.GroupTestStarted:format(Sync.TEST_NAME))
            if stops then addon.NoticeQueue.Push("tourOffer", 35, function() return addon.ShowTourOffer(Sync.TEST_NAME, stops, F.AdoptTour) end) end
        end
        S.insights.groupAdvice = nil
        if S.measurableQuestIDs and F.TrackingVisible() then F.UpdateDistances() end
        F.ScheduleRefresh()
    end
    F.GroupTest = GroupTest

    -- Adds shared stops for quests in the own log to the end of the own tour; nothing is removed.
    local function AdoptTour(stops)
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
        F.ScheduleRefresh()
        return added, missing
    end

    F.AdoptTour = AdoptTour
    F.GroupMembers = GroupMembers
    F.SyncGroup = SyncGroup
    F.TargetMarkEntries = TargetMarkEntries
end
