local _, addon = ...
local L = addon.L
-- Looking ahead in the running addon (logic in Core/Lookahead.lua and Core/Pace.lua): what
-- to finish before you switch zone (chains, the last quests here, quests that open at the
-- next level), quest rewards that are upgrades, detours on the way, elite targets, the steps
-- after a flight, the week's level goal, quests to share with your FQN group, following the
-- group leader's target, learning item and mob spots of every quest, and the why of the
-- next step for the navigator's tooltip.
-- Installed by Core/Bootstrap.lua with the shared state S and functions F.
addon.NavigatorLookahead = {}

function addon.NavigatorLookahead.Install(S, F)
    local state = {told = {}, upgradesAt = nil, upgrades = {}, progress = {}}
    local function Now() return F.SessionTime() end
    local function Objectives(questID)
        local goals = C_QuestLog and C_QuestLog.GetQuestObjectives and C_QuestLog.GetQuestObjectives(questID)
        return type(goals) == "table" and goals or {}
    end
    local function Title(quest) return quest.title or L.QuestNumber:format(quest.id) end
    local function Grouped() return IsInGroup ~= nil and IsInGroup() == true end
    local function Distance(a, b)
        local metric = a and addon.QuestLocation.GetDistanceMetric(C_Map, a)
        return metric and metric(a, b)
    end
    local function PlayerPoint()
        local mapID = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
        local own = mapID and addon.Client.MapPosition(mapID)
        return own and {mapID = mapID, x = own.x, y = own.y} or nil
    end
    local function Marker(questID)
        local measured = S.questMeasurements and S.questMeasurements[questID]
        return measured and measured.marker and measured.marker.mapID and measured.marker or nil
    end
    local function KillsLeft(questID)
        local left = 0
        for _, goal in ipairs(Objectives(questID)) do
            if not goal.finished and addon.Client.Number(goal.numRequired) and addon.Client.Number(goal.numFulfilled) then
                left = left + math.max(0, goal.numRequired - goal.numFulfilled)
            end
        end
        return left
    end

    ---------------------------------------------------------------------------------------
    -- Before switching zone: quests opening at the next level, a chain to finish, the last
    -- few quests here. Returns soon, chain, finish (each may be nil).
    function F.LookaheadZone(here, rates)
        if S.settings.lookahead == false or not here then return nil, nil, nil end
        local soon
        if (here.soon or 0) > 0 and F.LevelPace then
            local _, forecast = F.LevelPace()
            local level = addon.Client.Level()
            if forecast and level then soon = {count = here.soon, minutes = forecast.minutes, level = level + 1} end
        end
        local source = addon.ZoneAtlas.QuestieSource(C_QuestLog)
        local local_, count = {}, 0
        for _, quest in ipairs(S.eligibleQuests or {}) do
            local marker = Marker(quest.id)
            if not quest.readyToTurnIn and marker and marker.mapID == here.mapID then
                count = count + 1
                local_[#local_ + 1] = {id = quest.id, title = Title(quest), xp = addon.QuestLog.GetTurnInXP(quest)}
            end
        end
        local chain
        if source then
            chain = addon.Chains.Pick(local_, function(id)
                local ok, value = pcall(source.field, id, "nextQuestInChain")
                return ok and value or nil
            end, function(id) return source.xp and source.xp(id) end, rates and rates.questXP)
        end
        local finish = count > 0 and count <= 3 and {count = count, minutes = count * ((rates and rates.minutesPerQuest) or 8)} or nil
        return soon, chain, finish
    end

    ---------------------------------------------------------------------------------------
    -- Quests whose reward is an upgrade for you (rank a little higher), every 30 seconds.
    function F.UpgradeQuests()
        if S.settings.showRewardComparison == false then return nil end
        local now = Now()
        if state.upgradesAt and now - state.upgradesAt < 30 then return state.upgrades end
        state.upgradesAt, state.upgrades = now, {}
        for _, quest in ipairs(S.eligibleQuests or {}) do
            local info = addon.QuestRewards.Client(quest.id)
            for _, kind in ipairs({"fixed", "choices"}) do
                for _, item in ipairs(info and info[kind] or {}) do
                    if addon.RewardComparison.IsUpgrade(item) then state.upgrades[quest.id] = true end
                end
            end
        end
        return state.upgrades
    end

    ---------------------------------------------------------------------------------------
    -- Status line: after a flight, an elite target, or a detour on the way (one of them).
    local function DetourLine(active)
        local target = active and not active.readyToTurnIn and Marker(active.id)
        local player = target and PlayerPoint()
        if not player then return nil end
        local candidates = {}
        for _, quest in ipairs(S.eligibleQuests or {}) do
            local marker = quest.id ~= active.id and not quest.readyToTurnIn and Marker(quest.id)
            if marker then candidates[#candidates + 1] = {id = quest.id, title = Title(quest), marker = marker, left = KillsLeft(quest.id)} end
        end
        local detour = addon.Detour.Best(player, target, candidates, Distance)
        return detour and L.DetourLine:format(detour.extra, detour.title) or nil
    end
    local function EliteLine(active)
        local measured = active and S.questMeasurements and S.questMeasurements[active.id]
        if not (measured and addon.Client.Number(measured.yards) and measured.yards > 150) then return nil end
        if not addon.EliteRisk(active, Grouped(), addon.Client.Level()) then return nil end
        for _, quest in ipairs(S.navigationSnapshot and S.navigationSnapshot.ranked or {}) do
            if quest.id ~= active.id and not (quest.elite or quest.group) then return L.EliteAheadFirst:format(Title(quest)) end
        end
        return L.EliteAhead
    end
    function F.LookaheadStatus(active)
        if S.settings.lookahead == false then return nil end
        if S.flight and S.flight.active then
            return addon.FlightPreview(S.navigationSnapshot and S.navigationSnapshot.ranked, 3)
        end
        return EliteLine(active) or DetourLine(active)
    end

    ---------------------------------------------------------------------------------------
    -- Week goal: /fqn weekgoal 50 (until Sunday), /fqn weekgoal off.
    local function Character()
        local character = ForeverQuestNavigatorCharacterDB
        return type(character) == "table" and character or nil
    end
    function F.WeekGoalLine()
        local character = Character()
        local goal = character and character.weekGoal
        local level, clock = addon.Client.Level(), GetServerTime and GetServerTime()
        if not (goal and level and clock) then return nil end
        if level >= goal.level then return L.WeekGoalReached:format(goal.level) end
        if clock > goal["until"] then return nil end
        local days = math.max(1, math.ceil((goal["until"] - clock) / 86400))
        local rates = F.PaceRates and F.PaceRates()
        local perHour = rates and not rates.rough and rates.perHour or (F.XPPerHour and F.XPPerHour())
        local plan = addon.WeekGoal.Plan({need = addon.ZoneFacts.XPBetween(level, addon.Client.XP(), goal.level), perHour = perHour,
            days = days, minutesPerDay = addon.WeekGoal.MinutesPerDay(character.sessionHistory, clock)})
        -- Without a known pace yet: just the goal.
        return addon.WeekGoal.Describe(goal, plan) or L.WeekGoalSet:format(goal.level)
    end
    function F.WeekGoal(text)
        local character = Character()
        if not character then return end
        local value = (text or ""):match("(%d+)")
        if (text or ""):find("off", 1, true) then character.weekGoal = nil print("FQN | " .. L.WeekGoalCleared) return end
        local target, level = tonumber(value), addon.Client.Level()
        local clock = GetServerTime and GetServerTime()
        if not (target and level and clock) or target <= level or target > 60 then print("FQN | " .. L.WeekGoalUsage) return end
        local today = date and date("*t", clock)
        local days = addon.WeekGoal.DaysToSunday(today and today.wday)
        local endOfToday = clock + (today and (86399 - (today.hour * 3600 + today.min * 60 + today.sec)) or 0)
        character.weekGoal = {level = target, ["until"] = endOfToday + (days - 1) * 86400}
        print("FQN | " .. F.WeekGoalLine())
    end

    ---------------------------------------------------------------------------------------
    -- Group: quests mates have that you can take here; the leader's target.
    local function GroupMatch()
        if S.settings.groupMatch == false or not (addon.GroupSync.Showing(S.settings) and F.ZoneAdvice) then return nil end
        local result = F.ZoneAdvice()
        local here = result and result.here
        if not here then return nil end
        local available, mine = {}, {}
        for _, quest in ipairs(here.available or {}) do if quest.fits then available[quest.id] = quest.title or L.QuestNumber:format(quest.id) end end
        for _, quest in ipairs(S.eligibleQuests or {}) do mine[quest.id] = true end
        return addon.GroupMatch.Match(addon.GroupSync.peers, available, mine)
    end
    function F.GroupMatchLine() return addon.GroupMatch.Describe(GroupMatch()) end
    local function IsLeader(name)
        if not UnitIsGroupLeader then return false end
        local short = type(name) == "string" and name:match("^[^-]+") or name
        return addon.Client.Flag(UnitIsGroupLeader, name) == true or addon.Client.Flag(UnitIsGroupLeader, short) == true
    end
    local function FollowLeader()
        if S.settings.followLeader == false or not Grouped() or not F.SelectQuest then return end
        if UnitIsGroupLeader and UnitIsGroupLeader("player") then return end
        local eligible = {}
        for _, quest in ipairs(S.eligibleQuests or {}) do eligible[quest.id] = true end
        local target, leader = addon.GroupMatch.LeaderTarget(addon.GroupSync.peers, IsLeader, eligible)
        if target and target ~= state.leaderTarget then
            state.leaderTarget = target
            F.SelectQuest(target)
            addon.Hint("followLeader", L.FollowLeaderNotice:format(leader))
        elseif not target then state.leaderTarget = nil end
    end

    ---------------------------------------------------------------------------------------
    -- Learn where every quest's objectives make progress (items too), not only the shown one.
    local function LearnAll()
        if not F.FieldProgress then return end
        local watched = S.shownQuests and S.shownQuests[1]
        for _, quest in ipairs(S.eligibleQuests or {}) do
            if not quest.readyToTurnIn and quest.id ~= (watched and watched.id) and quest.id ~= S.combatQuestID then
                local index = addon.QuestLocation.ObserveProgress(state.progress, quest.id, Objectives(quest.id), Now())
                if index then F.FieldProgress(quest.id, index) end
            end
        end
    end

    ---------------------------------------------------------------------------------------
    -- Tick (from F.CalmTick, once a second).
    function F.LookaheadTick(active)
        local now = Now()
        if state.slowAt and now - state.slowAt < 2 then return end
        state.slowAt = now
        LearnAll()
        FollowLeader()
        local match = GroupMatch()
        local key = match and match[1] and (match[1].id .. ":" .. #match) or nil
        if key and key ~= state.matchKey then addon.Hint("groupMatch", addon.GroupMatch.Describe(match)) end
        state.matchKey = key
        -- Once per session, a minute in: where the week's goal stands.
        if not state.told.week and now >= 60 then
            state.told.week = true
            local line = F.WeekGoalLine()
            if line then addon.Hint("weekGoal", line) end
        end
    end

    -- One key: quest windows and the next step (UI/SmartKey.lua).
    addon.SmartKey.extra = function()
        local dialog = S.settings.smartKeyQuests ~= false and addon.SmartKey.Dialog() or nil
        -- With a quest window open the window comes first; no next step is asked for then.
        local decision
        if not dialog and F.NextStepDecision then decision = F.NextStepDecision(false) end
        return {dialog = dialog, guide = type(decision) == "table" and decision.stop ~= nil}
    end
    addon.SmartKey.guide = function() if F.GuideNextStep then F.GuideNextStep(F.NextStepDecision(false)) end end

    -- The why of the next step for the navigator's tooltip.
    addon.NextStepWhy = function() return F.NextStepWhy and F.NextStepWhy() or nil end
end
