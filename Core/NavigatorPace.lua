local _, addon = ...
local L = addon.L
-- Your leveling pace in the running addon (logic in Core/Pace.lua): kill and quest XP per
-- level saved per character, the level forecast in the navigator's progress line, the
-- "Next step" instruction (accept quests, switch zone or continent, find new quests) with
-- a button that guides you there, and /fqn pace.
-- Installed by Core/Bootstrap.lua with the shared state S and functions F.
addon.NavigatorPace = {}

function addon.NavigatorPace.Install(S, F)
    local Pace, Next = addon.XPPace, addon.NextStep
    local state = {next = {}, asked = {}}

    local function Data()
        local character = ForeverQuestNavigatorCharacterDB
        if type(character) ~= "table" then return nil end
        if not state.normalized or character.xpPace ~= state.data then
            character.xpPace = Pace.New(character.xpPace)
            state.data, state.normalized = character.xpPace, true
        end
        return character.xpPace
    end

    function F.PaceXP(level, delta) Pace.AddXP(Data(), level, delta) end
    function F.PaceQuest(xp) Pace.AddQuest(Data(), addon.Client.Level(), xp) end

    -- Questing time: not at rest, not on a flight, not away, not dead.
    local function Questing()
        if IsResting and IsResting() then return false end
        if UnitOnTaxi and UnitOnTaxi("player") then return false end
        if UnitIsAFK and UnitIsAFK("player") then return false end
        if UnitIsDeadOrGhost and UnitIsDeadOrGhost("player") then return false end
        return true
    end

    function F.PaceRates()
        local level = addon.Client.Level()
        return level and Pace.Rates(Data(), level) or nil, level
    end

    local function QuestXP(quest, rates, level)
        local xp = addon.QuestLog.GetTurnInXP(quest)
        if addon.Client.Number(xp) and xp > 0 then return xp end
        return rates.questXP or addon.ZoneAdvice.EstimateXP(quest.level or level, level)
    end

    local function Left(quest)
        local goals = C_QuestLog and C_QuestLog.GetQuestObjectives and C_QuestLog.GetQuestObjectives(quest.id)
        local fraction = type(goals) == "table" and addon.Ring.Fraction(goals) or nil
        return 1 - (fraction or 0)
    end

    -- Steps in the order you will do them: ready quests nearest first, then the navigator's
    -- ranking (at most twelve).
    local function Steps(rates, level)
        local ready, open = {}, {}
        local pace = S.valueModel and addon.Client.Number(S.valueModel.speed) and S.valueModel.speed or Pace.RUN
        local ranked = S.navigationSnapshot and S.navigationSnapshot.ranked or S.eligibleQuests or {}
        for _, quest in ipairs(ranked) do
            local measured = S.questMeasurements and S.questMeasurements[quest.id]
            local yards = measured and addon.Client.Number(measured.yards) and measured.yards or 600
            local walk = math.min(10, yards / pace)
            local step = {title = quest.title or L.QuestNumber:format(quest.id), xp = QuestXP(quest, rates, level), yards = yards}
            if quest.readyToTurnIn then step.minutes = math.max(.5, walk) ready[#ready + 1] = step
            else step.minutes = math.max(.5, rates.minutesPerQuest * Left(quest) + walk) open[#open + 1] = step end
        end
        table.sort(ready, function(a, b) return a.yards < b.yards end)
        local steps = {}
        for _, list in ipairs({ready, open}) do
            for _, step in ipairs(list) do if #steps < 12 then steps[#steps + 1] = step end end
        end
        return steps
    end

    function F.LevelPace()
        if S.settings.levelPace == false then return nil end
        local level, xp, maximum = addon.Client.Level(), addon.Client.XP(), addon.Client.XPMax()
        local top = GetMaxPlayerLevel and GetMaxPlayerLevel() or 60
        if not (level and xp and maximum and maximum > 0) or level >= top then return nil end
        local rates = Pace.Rates(Data(), level)
        local forecast = Pace.Forecast({need = maximum - xp, rested = addon.Client.Rested(), rates = rates,
            steps = Steps(rates, level), level = level})
        return Pace.Describe(forecast, level + 1), forecast
    end

    ---------------------------------------------------------------------------------------
    -- Next step.
    local function Distance(a, b)
        local metric = a and addon.QuestLocation.GetDistanceMetric(C_Map, a)
        return metric and metric(a, b)
    end
    local function PlayerPoint()
        local mapID = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
        local own = mapID and addon.Client.MapPosition(mapID)
        return own and {mapID = mapID, x = own.x, y = own.y} or nil
    end
    -- Your own XP per hour in a zone: its quest XP over your minutes per quest plus travel.
    local function PersonalRate(value, rates)
        if not value then return 0 end
        local minutes = value.quests * (rates.minutesPerQuest or 8) + (value.travel and value.travel.minutes or 0)
        return minutes > 0 and math.floor(value.xp * 60 / minutes / 10 + .5) * 10 or 0
    end
    -- Takeable quests around you (Questie givers in this zone), cached per comparison.
    local function TakeHere(result)
        if state.takeFor == result and state.takeAt and F.SessionTime() - state.takeAt < 30 then return state.take end
        state.takeFor, state.takeAt, state.take = result, F.SessionTime(), nil
        local here = result and result.here
        if not (here and F.PickupAdvice) then return nil end
        local take = {}
        for _, entry in ipairs(F.PickupAdvice(here)) do
            if entry.verdict == "take" then take[entry.quest.id] = true end
        end
        local givers = {}
        for _, giver in ipairs(addon.ZoneAtlas.Givers(addon.ZoneAtlas.QuestieSource(C_QuestLog), here, 40)) do
            if take[giver.questID] then givers[#givers + 1] = giver end
        end
        local stop = addon.ZoneAdvice.FirstStop(givers)
        if not stop then return nil end
        local own = PlayerPoint()
        state.take = {count = stop.count, name = stop.npc, stop = stop, yards = own and Distance(own, stop) or nil}
        return state.take
    end

    function F.NextStepDecision(returning)
        if S.settings.nextStep == false or not F.ZoneAdvice then return nil end
        local result = F.ZoneAdvice()
        if not result then return nil end
        local rates = F.PaceRates() or {}
        local open = 0
        for _, quest in ipairs(S.eligibleQuests or {}) do if not quest.readyToTurnIn then open = open + 1 end end
        local ctx = {returning = returning, open = open, free = S.questCapacity and S.questCapacity.free or 0, take = TakeHere(result)}
        local best = result.best
        if best then
            local here = result.here
            ctx.best = {name = best.zone.name, stop = result.firstStop}
            if result.switch then
                ctx.switch = {name = best.zone.name, here = PersonalRate(result.current, rates), there = PersonalRate(best, rates),
                    minutes = best.travel and best.travel.minutes, kind = best.travel and best.travel.kind, node = best.travel and best.travel.node,
                    otherContinent = here ~= nil and best.zone.continent ~= here.continent, stop = result.firstStop}
            end
        end
        return Next.Stable(state.next, Next.Decide(ctx), F.SessionTime())
    end

    -- Guide to where the instruction points (first quest giver there).
    function F.GuideNextStep(decision)
        local stop = decision and decision.stop
        if stop and F.GuideToPoint then F.GuideToPoint(stop.mapID, stop.x, stop.y, stop.npc or decision.name or L.NextTitle) end
    end

    -- Status line, and once per instruction a card with "Guide me" (hint budget applies).
    function F.NextStepLine(returning)
        local decision = F.NextStepDecision(returning)
        if not decision then return nil end
        local text = Next.Text(decision)
        local key = Next.Key(decision) .. ":" .. tostring(addon.Client.Level())
        if decision.kind ~= "find" or decision.stop then
            if not state.asked[key] and decision.stop then
                state.asked[key] = true
                addon.Ask("nextStep", L.NextTitle, text, L.NextGuide, function() F.GuideNextStep(decision) end)
            end
        end
        return text
    end

    -- Tick (from F.CalmTick, once a second): questing time and the progress line.
    function F.PaceTick()
        local now = F.SessionTime()
        local elapsed = state.tickAt and now - state.tickAt or 0
        state.tickAt = now
        local level = addon.Client.Level()
        if level and elapsed > 0 and Questing() then Pace.AddTime(Data(), level, elapsed) end
        if not state.lineAt or now - state.lineAt >= 5 then
            state.lineAt = now
            state.line = F.LevelPace()
            if S.tracker and S.tracker.SetPace then S.tracker:SetPace(state.line) end
        end
    end
    function F.PaceLine() return state.line end

    -- /fqn pace: forecast, where your XP comes from and the next step.
    function F.ShowPace()
        local rates = F.PaceRates()
        local lines = {Pace.DescribeRates(rates), F.LevelPace() or L.PaceNoForecast}
        local decision = F.NextStepDecision(false)
        lines[#lines + 1] = decision and Next.Text(decision) or L.NextNone
        addon.ShowTextWindow("pace", table.concat(lines, "\n\n"), L.PaceTitle, L.PaceHelp)
        return lines
    end
end
