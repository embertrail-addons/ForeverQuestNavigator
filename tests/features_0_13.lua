-- Tests for levelling as a journey: split times and the level card, the safe level range,
-- walking paths and the ghost, rested XP and the end of the evening, breaks, trainer costs,
-- the riding savings plan, route codes, the journal by day, the week's trend and the tip.
return function(test, equal, near, mockUI, loadAddon)
    local function Load()
        local frames, createFrame, createFont = mockUI()
        local env = setmetatable({ CreateFrame = createFrame, CreateFont = createFont, UIParent = {},
            GetLocale = function() return "enUS" end, InCombatLockdown = function() return false end,
            GameTooltip = { SetOwner = function() end, SetText = function() end, AddLine = function() end, Show = function() end,
                Hide = function() end, IsOwned = function() return false end } }, { __index = _G })
        return loadAddon(env, false), env, frames, createFrame
    end

    test("Journey: splits, level card, safe range, paths, ghost, rested, break, trainer, riding, route code, days, trend, tip", function()
        local ui = Load()
        local L = ui.L
        -- Splits.
        local Splits = ui.Splits
        equal(Splits.Clock(3130), "52:10") equal(Splits.Clock(3730), "1:02:10") equal(Splits.Signed(-270), "-4:30")
        local store = {}
        local previous, best = Splits.Record(store, 30, 3400, "Anna")
        equal(previous, nil) equal(best, true)
        previous, best = Splits.Record(store, 30, 3130, "Bob")
        equal(previous.seconds, 3400) equal(best, true) equal(store[30].name, "Bob")
        previous, best = Splits.Record(store, 30, 3500, "Cid")
        equal(best, false) equal(Splits.Result(3500, previous, best), "58:20 (+6:10)")
        equal(Splits.Result(3000, {seconds = 3130}, true), "50:00 " .. L.SplitNewBest:format("-2:10"))
        equal(Splits.Live(store, 30, 730), L.SplitLive:format(30, "12:10") .. " · " .. L.SplitBest:format("52:10", "Bob"))
        equal(#Splits.Page(store, {[30] = 3500}), 1)
        equal(Splits.Card({level = 31, seconds = 3130, quests = 9, deaths = 1, perHour = 9800, zone = "Barrens"}),
            table.concat({L.CardLevel:format(31, "52:10"), L.CardQuests:format(9), L.CardDeaths:format(1), L.CardRate:format(9800), "Barrens"}, " · "))
        -- Safe range from fights.
        local Safety, fights = ui.Safety, {}
        for _ = 1, 6 do Safety.Add(fights, 0, false) Safety.Add(fights, 1, false) Safety.Add(fights, 2, false) end
        Safety.Add(fights, 3, true) Safety.Add(fights, 3, true) Safety.Add(fights, 3, false)
        local window = Safety.Window(fights)
        equal(window.safe, 2) equal(window.risky, 3) equal(window.fights, 6)
        equal(Safety.Penalty(window, 33, 30), 60) equal(Safety.Penalty(window, 32, 30), nil)
        equal(Safety.Window({}), nil)
        Safety.Add(fights, 12, false) equal(fights[5].fights, 1) -- clamped
        -- Paths: a U-shaped way around a "mountain".
        local Paths, walked = ui.Paths, {}
        for i = 10, 50 do Paths.Learn(walked, {x = .10, y = i / 100}) end
        for i = 10, 50 do Paths.Learn(walked, {x = i / 100, y = .50}) end
        for i = 10, 50 do Paths.Learn(walked, {x = .50, y = i / 100}) end
        assert(walked.count > 100 and walked.count <= 121)
        equal(Paths.Learn(walked, {x = .105, y = .105}), false) -- same cell
        local route = Paths.Route(walked, {x = .10, y = .10}, {x = .50, y = .10})
        assert(route and #route >= 40)
        local function D(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2) * 1000 end
        assert(Paths.Length(route, D) > 1000) -- around, not 400 straight
        equal(Paths.Route(walked, {x = .10, y = .10}, {x = .90, y = .90}), nil)
        local samples = {}
        for t = 0, 8 do samples[#samples + 1] = {at = t, yards = 200 - t * .3, moving = true} end
        equal(Paths.Stuck(samples, 8), true)
        samples[#samples].yards = 150
        equal(Paths.Stuck(samples, 8), false)
        -- Ghost path.
        local list = {}
        equal(ui.GhostPath.Add(list, {x = .1, y = .1}), true) equal(ui.GhostPath.Add(list, {x = .1, y = .11}), true)
        equal(ui.GhostPath.Add(list, {x = .1, y = .112}), false)
        local points, name = ui.GhostPath.Pick({Me = {faction = "Horde", maps = {[5] = list}}, Alt = {name = "Alt", faction = "Horde", maps = {[5] = list}},
            Ally = {faction = "Alliance", maps = {[5] = {1, 1, 2, 2, 3, 3}}}}, {key = "Me", faction = "Horde"}, 5)
        equal(name, "Alt") equal(#points, 2)
        -- Rested XP, rest spots, the evening.
        equal(ui.Rested.Bubbles(20000, 0, 8, true), 1) equal(ui.Rested.Bubbles(20000, 0, 8, false), .3)
        equal(ui.Rested.Bubbles(20000, 29000, 800, true), 30)
        local spots = {}
        equal(ui.RestSpots.Add(spots, {mapID = 5, x = .5, y = .5, name = "Inn"}), true)
        equal(ui.RestSpots.Add(spots, {mapID = 5, x = .51, y = .5}), false)
        equal(ui.RestSpots.Evening(10, 9), "go") equal(ui.RestSpots.Evening(30, 9), "quest")
        -- Breaks after 90 minutes; a gap of more than 10 minutes starts again.
        local breaks = {}
        equal(ui.Break.Update(breaks, 0), false) equal(ui.Break.Update(breaks, 300), false)
        for clock = 600, 5400, 300 do ui.Break.Update(breaks, clock) end
        equal(ui.Break.Update(breaks, 5400), true)
        equal(ui.Break.Update(breaks, 7000), false)
        -- Trainer costs and money.
        local costs = {}
        ui.TrainerCosts.Learn(costs, {{level = 30, cost = 9000}, {level = 30, cost = 3000}, {level = 32, cost = 15000}, {level = 28, cost = 500, category = "used"}})
        equal(costs[30], 12000) equal(costs[28], nil)
        local level, cost = ui.TrainerCosts.Next(costs, 31)
        equal(level, 32) equal(cost, 15000)
        equal(ui.TrainerCosts.Money(12000), L.MoneyGold:format(1.2)) equal(ui.TrainerCosts.Money(4500), L.MoneySilver:format(45))
        -- Riding savings plan.
        local plan = ui.MountPlan.Plan({money = 300000, bags = 100000, level = 35, price = 900000, perLevel = 120000})
        equal(plan.missing, 500000) equal(plan.perLevel, 100000) equal(plan.onTrack, true)
        equal(ui.MountPlan.Describe(plan), L.MountPlanLine:format(L.MoneyGold:format(50), L.MoneyGold:format(10)) .. " " .. L.MountOnTrack)
        equal(ui.MountPlan.Plan({money = 1, level = 40}), nil)
        equal(ui.MountPlan.Describe(ui.MountPlan.Plan({money = 990000, level = 39})), L.MountReady)
        -- Route code.
        local code = ui.RouteCode.Export({12, 345, 6789})
        equal(code, "FQN1:R:12.345.6789")
        local ids, missing = ui.RouteCode.Import("look: " .. code .. " !", {[345] = true, [12] = true})
        equal(table.concat(ids, ","), "12,345") equal(missing, 1)
        equal(ui.RouteCode.Import("nonsense", {}), nil)
        -- The journal by day.
        local day = 86400 * 20000
        local lines = ui.JournalDays.Lines({{kind = "level", at = day + 100, args = {level = 18, zone = "Barrens"}},
            {kind = "level", at = day + 900, args = {level = 19}}, {kind = "death", at = day + 950, args = {zone = "Barrens"}},
            {kind = "zone", at = day + 86400, args = {zone = "Ashenvale"}}}, function() return 11 end, function() return "D" end)
        equal(#lines, 2)
        equal(lines[2], table.concat({L.JournalDay:format(1, "D"), "Barrens", L.CardQuests:format(11), L.JournalDayLevels:format(17, 19), L.CardDeaths:format(1)}, " · "))
        -- The week's trend and the tip.
        local weeks = {}
        local week = ui.Trend.Week(day)
        ui.Trend.Add(weeks, week - 1, {seconds = 3600, xp = 10000, quest = 2400, town = 1200})
        ui.Trend.Add(weeks, week, {seconds = 3600, xp = 12000, quest = 3000, town = 600})
        local result = ui.Trend.Compare(weeks, week)
        equal(result.change, 20) equal(result.sink, "town")
        equal(ui.Trend.Describe(result), table.concat({L.TrendRate:format(12000), L.TrendChange:format("+20"), L.TrendTown:format(33, 17),
            L.TrendSink:format(L.TimeUse_town, 17)}, " · "))
        for w = week - 10, week - 2 do ui.Trend.Add(weeks, w, {seconds = 1}) end
        local count = 0 for _ in pairs(weeks) do count = count + 1 end
        equal(count, ui.Trend.KEEP)
        equal(ui.Trend.Tip({seconds = 3600, quest = 2000, town = 1600}), "town")
        equal(ui.Trend.Tip({seconds = 3600, quest = 3600, deaths = 2}, {safe = 2}), "deaths")
        equal(ui.Trend.Tip({seconds = 3600, quest = 3600}), "good")
        equal(ui.Trend.Tip({seconds = 60}), nil)
        assert(ui.QuestValue.Explain({unsafe = 3}, L):find(L.WhyUnsafe:format(3), 1, true))
    end)

    test("Journey wiring: level card, fights, until an inn, trainer, route code, trend and the tip", function()
        local ui, env = Load()
        local clock = 86400 * 20000 + 3600
        env.ForeverQuestNavigatorDB = {}
        env.ForeverQuestNavigatorCharacterDB = {levelLog = {seconds = 600}, xpPace = {levels = {[30] = {all = 9000, quest = 6000, seconds = 3000, turnIns = 9}}}}
        env.UnitName = function() return "Anna" end
        env.GetRealmName = function() return "Realm" end
        env.UnitFactionGroup = function() return "Horde" end
        local level, money = 31, 5000
        env.UnitLevel = function(unit) return unit == "player" and level or 33 end
        env.UnitCanAttack = function() return true end
        env.GetMoney = function() return money end
        env.GetServerTime = function() return clock end
        local resting = false
        env.IsResting = function() return resting end
        env.UnitXPMax = function() return 20000 end
        env.GetXPExhaustion = function() return 0 end
        env.C_Map = {GetBestMapForUnit = function() return 5 end, GetPlayerMapPosition = function() return {x = .5, y = .5} end}
        ui.QuestLocation.GetDistanceMetric = function() return function(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2) * 1000 end end
        local hints = {}
        ui.Hint = function(kind, text) hints[#hints + 1] = {kind = kind, text = text} end
        local now = 0
        local S = {settings = {}, insights = {}, eligibleQuests = {{id = 7}, {id = 8}}, navigationSnapshot = {ranked = {{id = 8}, {id = 7}}}}
        local F = {SessionTime = function() return now end, ScheduleRefresh = function() end,
            StartTimeBudget = function(minutes) S.insights.timeBudget = ui.TimeBudget.Start(minutes, now) return S.insights.timeBudget end}
        ui.NavigatorJourney.Install(S, F)
        F.StartJourney()
        -- Trainer window: costs of the next ranks.
        env.GetNumTrainerServices = function() return 2 end
        env.GetTrainerServiceInfo = function() return "Spell", "", "unavailable" end
        env.GetTrainerServiceCost = function(index) return index * 6000 end
        env.GetTrainerServiceLevelReq = function() return 32 end
        local frame = F.JourneyFrame and F.JourneyFrame()
        frame.scripts.OnEvent(frame, "TRAINER_SHOW")
        equal(env.ForeverQuestNavigatorCharacterDB.trainerCosts[32], 18000)
        equal(F.TrainerLine(), ui.L.TrainerNext:format(32, ui.TrainerCosts.Money(18000)))
        -- Level card with the split and the trainer.
        F.JourneyLevelUp(32, {level = 31, seconds = 3130, zone = "Barrens"})
        equal(hints[1].kind, "levelCard")
        assert(hints[1].text:find(ui.L.CardLevel:format(32, "52:10"), 1, true))
        assert(hints[1].text:find(ui.L.CardTrainerShort:format(ui.TrainerCosts.Money(18000), ui.TrainerCosts.Money(13000)), 1, true))
        equal(env.ForeverQuestNavigatorDB.levelSplits[31].seconds, 3130)
        -- Fights: two levels above, survived.
        level = 31
        frame.scripts.OnEvent(frame, "PLAYER_REGEN_DISABLED")
        frame.scripts.OnEvent(frame, "PLAYER_REGEN_ENABLED")
        equal(env.ForeverQuestNavigatorCharacterDB.safety[2].fights, 1)
        frame.scripts.OnEvent(frame, "PLAYER_REGEN_DISABLED")
        frame.scripts.OnEvent(frame, "PLAYER_DEAD")
        equal(env.ForeverQuestNavigatorCharacterDB.safety[2].deaths, 1)
        equal(env.ForeverQuestNavigatorCharacterDB.levelDeaths[31], 1)
        -- Rest spot learned, then /fqn until ends there.
        resting = true
        frame.scripts.OnEvent(frame, "PLAYER_UPDATE_RESTING")
        equal(#env.ForeverQuestNavigatorCharacterDB.restSpots, 1)
        resting = false
        F.Evening("until 5")
        equal(S.insights.timeBudget.minutes, 5)
        now = 200
        equal(F.JourneyStatus(nil), ui.L.EveningGo:format(ui.L.EveningInn, 1))
        assert(S.temporaryDetour)
        resting = true
        frame.scripts.OnEvent(frame, "PLAYER_UPDATE_RESTING")
        equal(hints[#hints].kind, "breakHint")
        -- Route code: your order out, a friend's order in.
        F.RouteCode("")
        F.RouteCode("route FQN1:R:7.99.8")
        equal(table.concat(S.timelineOrder, ","), "7,8")
        -- The week: collected from the session's time use; the tip once a day.
        local use = {quest = 0, town = 0}
        S.session = {data = {timeUse = use, deaths = 0}, Summary = function() return {xp = use.quest * 3, quests = 0} end}
        now = 300 F.JourneyTick()
        use.quest, use.town = 3000, 1500
        now = 400 F.JourneyTick()
        local week = env.ForeverQuestNavigatorCharacterDB.weeks[ui.Trend.Week(clock)]
        equal(week.quest, 3000) equal(week.seconds, 4500)
        assert(F.TrendLine():find(ui.L.TrendRate:format(7200), 1, true))
        equal(hints[#hints].kind, "dailyTip")
        local tips = #hints
        now = 500 F.JourneyTick()
        equal(#hints, tips)
    end)

    test("Next action key with a quest window open: no error, the window comes first", function()
        local ui = Load()
        local S, F = {settings = {}}, {SessionTime = function() return 0 end}
        local asked = 0
        F.NextStepDecision = function() asked = asked + 1 return {kind = "take", stop = {mapID = 1}} end
        ui.NavigatorLookahead.Install(S, F)
        ui.SmartKey.Dialog = function() return "accept" end
        local extra = ui.SmartKey.extra()
        equal(extra.dialog, "accept") equal(extra.guide, false) equal(asked, 0)
        ui.SmartKey.Dialog = function() return nil end
        extra = ui.SmartKey.extra()
        equal(extra.dialog, nil) equal(extra.guide, true)
        F.NextStepDecision = function() return nil end
        equal(ui.SmartKey.extra().guide, false)
        S.settings.smartKeyQuests = false
        ui.SmartKey.Dialog = function() return "accept" end
        equal(ui.SmartKey.extra().dialog, nil)
    end)
end
