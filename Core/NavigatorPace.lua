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

    -- What you are doing right now: quest, town, flight, dead, idle (standing still for a
    -- minute out of combat) or nil while away. Only "quest" counts for the pace.
    local function Activity(elapsed)
        if UnitIsAFK and UnitIsAFK("player") then return nil end
        if UnitIsDeadOrGhost and UnitIsDeadOrGhost("player") then return "dead" end
        if UnitOnTaxi and UnitOnTaxi("player") then return "flight" end
        if IsResting and IsResting() then state.still = 0 return "town" end
        local speed = addon.Client.Speed()
        local fighting = InCombatLockdown and InCombatLockdown()
        if (speed and speed > 0) or fighting then state.still = 0 return "quest" end
        state.still = (state.still or 0) + elapsed
        return state.still >= 60 and "idle" or "quest"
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

    -- Share of the quest still to do, and the XP of the kills it still needs.
    local function Left(quest, level)
        local goals = C_QuestLog and C_QuestLog.GetQuestObjectives and C_QuestLog.GetQuestObjectives(quest.id)
        if type(goals) ~= "table" then return 1, 0 end
        local fraction = addon.Ring.Fraction(goals)
        local kills = 0
        for _, goal in ipairs(goals) do
            if goal.type == "monster" and not goal.finished and addon.Client.Number(goal.numRequired) and addon.Client.Number(goal.numFulfilled) then
                kills = kills + math.max(0, goal.numRequired - goal.numFulfilled)
            end
        end
        local mob = Pace.MobXP(math.min(level, quest.level or level)) * addon.ZoneAdvice.LevelFactor(quest.level, level)
        return 1 - (fraction or 0), kills * mob
    end

    -- Steps in the order you will do them: ready quests nearest first, then the navigator's
    -- ranking (at most twelve).
    local function Steps(rates, level, limit)
        local ready, open = {}, {}
        local pace = S.valueModel and addon.Client.Number(S.valueModel.speed) and S.valueModel.speed or Pace.RUN
        local ranked = S.navigationSnapshot and S.navigationSnapshot.ranked or S.eligibleQuests or {}
        for _, quest in ipairs(ranked) do
            local measured = S.questMeasurements and S.questMeasurements[quest.id]
            local yards = measured and addon.Client.Number(measured.yards) and measured.yards or 600
            local walk = math.min(10, yards / pace)
            local step = {title = quest.title or L.QuestNumber:format(quest.id), xp = QuestXP(quest, rates, level), yards = yards}
            if quest.readyToTurnIn then step.minutes = math.max(.5, walk) ready[#ready + 1] = step
            else
                local left, killXP = Left(quest, level)
                step.minutes, step.killXP = math.max(.5, rates.minutesPerQuest * left + walk), killXP
                open[#open + 1] = step
            end
        end
        table.sort(ready, function(a, b) return a.yards < b.yards end)
        local steps = {}
        for _, list in ipairs({ready, open}) do
            for _, step in ipairs(list) do if #steps < (limit or 12) then steps[#steps + 1] = step end end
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
        local open = {}
        for _, quest in ipairs(S.eligibleQuests or {}) do
            local measured = not quest.readyToTurnIn and S.questMeasurements and S.questMeasurements[quest.id]
            if measured and measured.marker and measured.marker.mapID then open[#open + 1] = measured.marker end
        end
        local stop = Next.PickStop(givers, open)
        if not stop then return nil end
        local own = PlayerPoint()
        state.take = {count = stop.count, name = stop.npc, stop = stop, withOpen = stop.withOpen, yards = own and Distance(own, stop) or nil}
        return state.take
    end

    function F.NextStepDecision(returning)
        if S.settings.nextStep == false or not F.ZoneAdvice then return nil end
        local result = F.ZoneAdvice()
        if not result then return nil end
        local rates = F.PaceRates() or {}
        local open = 0
        for _, quest in ipairs(S.eligibleQuests or {}) do if not quest.readyToTurnIn then open = open + 1 end end
        local ctx = {returning = returning, open = open, free = S.questCapacity and S.questCapacity.free or 0, take = TakeHere(result),
            drop = F.LowXPQuests(rates)}
        -- With a group: a dungeon run that clearly beats questing here.
        if IsInGroup and IsInGroup() and result.current then
            for _, value in ipairs(result.ranked or {}) do
                if value.dungeon then ctx.dungeon = {name = value.zone.name, here = result.current.perHour, there = value.perHour} break end
            end
        end
        local best = result.best
        if best then
            local here = result.here
            ctx.best = {name = best.zone.name, stop = result.firstStop}
            if result.switch then
                local alternatives = {}
                for _, value in ipairs(result.ranked or {}) do
                    if #alternatives >= 2 then break end
                    if not value.dungeon and value ~= best and value.zone ~= (here or {}) then
                        alternatives[#alternatives + 1] = L.WhyZoneRate:format(value.zone.name, PersonalRate(value, rates))
                    end
                end
                ctx.switch = {name = best.zone.name, here = PersonalRate(result.current, rates), there = PersonalRate(best, rates),
                    minutes = best.travel and best.travel.minutes, kind = best.travel and best.travel.kind, node = best.travel and best.travel.node,
                    otherContinent = here ~= nil and best.zone.continent ~= here.continent, stop = result.firstStop, alternatives = alternatives}
                ctx.soon, ctx.chain, ctx.finish = F.LookaheadZone and F.LookaheadZone(here, rates)
            end
        end
        local decision = Next.Stable(state.next, Next.Decide(ctx), F.SessionTime())
        state.why = decision and Next.Why(decision) or nil
        return decision
    end

    function F.NextStepWhy() return state.why end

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
        if elapsed > 0 then
            local activity = Activity(elapsed)
            local use = S.session and S.session.data and S.session.data.timeUse
            if activity and use then use[activity] = (use[activity] or 0) + math.min(elapsed, 5) end
            if activity == "dead" and state.activity ~= "dead" and S.session then S.session.data.deaths = (S.session.data.deaths or 0) + 1 end
            state.activity = activity
            if level and activity == "quest" then Pace.AddTime(Data(), level, elapsed) end
        end
        if not state.lineAt or now - state.lineAt >= 5 then
            state.lineAt = now
            state.line = F.LevelPace() or (F.EndgameLine and F.EndgameLine())
            local split = state.line and F.SplitShort and F.SplitShort()
            if split then state.line = state.line .. " · " .. split end
            if S.tracker and S.tracker.SetPace then S.tracker:SetPace(state.line) end
        end
    end
    function F.PaceLine() return state.line end

    -- Quests that hardly give XP any more (Core/Pace.lua LogCleanup).
    function F.LowXPQuests(rates)
        local level = addon.Client.Level()
        local quests = {}
        for _, quest in ipairs(S.eligibleQuests or {}) do
            quests[#quests + 1] = {id = quest.id, title = quest.title or L.QuestNumber:format(quest.id), level = quest.level,
                xp = addon.QuestLog.GetTurnInXP(quest), readyToTurnIn = quest.readyToTurnIn}
        end
        return addon.LogCleanup.List(quests, level, rates and rates.questXP)
    end
    local function CleanupLine(rates)
        local list, names = F.LowXPQuests(rates), {}
        for index, entry in ipairs(list) do if index <= 4 then names[#names + 1] = entry.title end end
        return #names > 0 and L.CleanupLine:format(table.concat(names, ", ")) or nil
    end

    -- /fqn tonight 90: what fits into the time you have.
    function F.Tonight(minutes)
        local level, xp, maximum = addon.Client.Level(), addon.Client.XP(), addon.Client.XPMax()
        if not (level and xp and maximum) then return nil end
        local rates = Pace.Rates(Data(), level)
        return Pace.Budget({minutes = minutes, xp = xp, maximum = maximum, level = level, rested = addon.Client.Rested(),
            rates = rates, steps = Steps(rates, level, 30)}), rates
    end
    local tonightMinutes = 60
    function F.ShowTonight(text)
        local minutes = tonumber(text and text:match("%d+")) or tonightMinutes
        tonightMinutes = math.max(15, math.min(360, minutes))
        local body, result
        addon.ShowReport("tonight", L.TonightTitle, function()
            local budget, rates = F.Tonight(tonightMinutes)
            local lines = {Pace.DescribeBudget(budget, tonightMinutes)}
            local blocks = {{kind = "text", text = L.TonightHelp, muted = true}}
            local buttons = {}
            for _, choice in ipairs({30, 60, 90, 120, 180}) do
                buttons[#buttons + 1] = {label = Pace.Duration(choice), run = function() F.ShowTonight(tostring(choice)) end}
            end
            blocks[#blocks + 1] = {kind = "buttons", buttons = buttons}
            if budget then
                blocks[#blocks + 1] = {kind = "tiles", tiles = {{L.TonightTileTime, Pace.Duration(tonightMinutes)},
                    {L.TonightTileXP, tostring(math.floor(budget.xp + .5))}, {L.TonightTileLevel, tostring(math.floor(budget.level * 10) / 10)},
                    {L.TonightTileQuests, tostring(#budget.done)}}}
                blocks[#blocks + 1] = {kind = "section", text = L.TonightPlan, count = #budget.done}
                for index, title in ipairs(budget.done) do blocks[#blocks + 1] = {kind = "row", title = index .. ". " .. title} end
                if budget.left >= 5 then blocks[#blocks + 1] = {kind = "text", text = L.TonightMore:format(Pace.Duration(budget.left))} end
                if budget.rough then blocks[#blocks + 1] = {kind = "text", text = L.TonightRough, muted = true} end
            else blocks[#blocks + 1] = {kind = "text", text = L.PaceNoForecast} end
            local cleanup = rates and CleanupLine(rates)
            if cleanup then
                lines[#lines + 1] = cleanup
                blocks[#blocks + 1] = {kind = "section", text = L.PaceCleanup}
                blocks[#blocks + 1] = {kind = "text", text = cleanup}
            end
            local decision = F.NextStepDecision(false)
            if decision then
                lines[#lines + 1] = Next.Text(decision)
                blocks[#blocks + 1] = {kind = "section", text = L.PaceNext}
                blocks[#blocks + 1] = {kind = "text", text = Next.Text(decision)}
            end
            body, result = table.concat(lines, "\n\n"), budget
            return {blocks = blocks, actions = {{label = L.HubPace, run = function() F.ShowPace() end}}}
        end)
        return body, result
    end

    -- /fqn pace: forecast, where your XP comes from and the next step.
    function F.ShowPace()
        local rates = F.PaceRates()
        local lines = {Pace.DescribeRates(rates), F.LevelPace() or L.PaceNoForecast}
        local cleanup = rates and CleanupLine(rates)
        if cleanup then lines[#lines + 1] = cleanup end
        local week = F.WeekGoalLine and F.WeekGoalLine()
        if week then lines[#lines + 1] = week end
        for _, line in ipairs(F.JourneyLines and F.JourneyLines() or {}) do lines[#lines + 1] = line end
        for _, line in ipairs(F.ToolkitLines and F.ToolkitLines() or {}) do lines[#lines + 1] = line end
        local group = F.GroupMatchLine and F.GroupMatchLine()
        if group then lines[#lines + 1] = group end
        local decision = F.NextStepDecision(false)
        lines[#lines + 1] = decision and Next.Text(decision) or L.NextNone
        local why = decision and Next.Why(decision)
        if why then lines[#lines + 1] = L.WhyTitle .. "\n" .. why end
        addon.ShowReport("pace", L.PaceTitle, F.PacePage)
        return lines
    end
    -- The pace page: tiles, the forecast, where XP comes from, the extras and the next step.
    function F.PacePage()
        local rates = F.PaceRates()
        local level, xp, maximum = addon.Client.Level(), addon.Client.XP(), addon.Client.XPMax()
        local rested = addon.Client.Rested()
        local forecastText, forecast = F.LevelPace()
        local known = level and xp and maximum and maximum > 0
        local blocks = {{kind = "text", text = L.PaceHelp, muted = true}, {kind = "tiles", tiles = {
            {L.PaceTileLevel, known and L.LevelProgress:format(level, math.floor(xp / maximum * 100)) or "–"},
            {L.PaceTileRate, rates and rates.perHour and L.PaceTileRateValue:format(rates.perHour) or "–"},
            {L.PaceTileNext, forecast and forecast.minutes and Pace.Duration(forecast.minutes) or "–"},
            {L.PaceTileRested, known and rested and rested > 0 and ("%d %%"):format(math.floor(rested / maximum * 100)) or "–"}}}}
        local function Section(title, text)
            if not text or text == "" then return end
            blocks[#blocks + 1] = {kind = "section", text = title}
            blocks[#blocks + 1] = {kind = "text", text = text}
        end
        Section(L.PaceForecast, forecastText or L.PaceNoForecast)
        Section(L.PaceSources, Pace.DescribeRates(rates))
        Section(L.PaceCleanup, rates and CleanupLine(rates))
        local extras = {}
        local week = F.WeekGoalLine and F.WeekGoalLine()
        if week then extras[#extras + 1] = week end
        for _, line in ipairs(F.JourneyLines and F.JourneyLines() or {}) do extras[#extras + 1] = line end
        for _, line in ipairs(F.ToolkitLines and F.ToolkitLines() or {}) do extras[#extras + 1] = line end
        local group = F.GroupMatchLine and F.GroupMatchLine()
        if group then extras[#extras + 1] = group end
        if #extras > 0 then
            blocks[#blocks + 1] = {kind = "section", text = L.PaceExtras, count = #extras}
            for _, line in ipairs(extras) do blocks[#blocks + 1] = {kind = "text", text = line} end
        end
        local decision = F.NextStepDecision(false)
        Section(L.PaceNext, decision and Next.Text(decision) or L.NextNone)
        local why = decision and Next.Why(decision)
        if why then
            blocks[#blocks + 1] = {kind = "section", text = L.WhyTitle}
            blocks[#blocks + 1] = {kind = "text", text = why, muted = true}
        end
        return {live = true, blocks = blocks, actions = {
            {label = L.HubTonight, run = function() F.ShowTonight() end},
            {label = L.HubSplits, run = function() if F.ShowSplits then F.ShowSplits() end end},
            {label = L.HubTrend, run = function() if F.ShowTrend then F.ShowTrend() end end}}}
    end
end
