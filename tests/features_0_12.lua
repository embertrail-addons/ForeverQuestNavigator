-- Tests for 0.9.0: the hint budget and muting, quest bundles, the return planner, supplies and
-- bag space before leaving a town, what group mates still need, the progress ring, the news
-- tour, the "What is on" page and the feature and performance checks.
return function(test, equal, near, mockUI, loadAddon)
    local function Load()
        local frames, createFrame, createFont = mockUI()
        local env = setmetatable({ CreateFrame = createFrame, CreateFont = createFont, UIParent = {},
            GetLocale = function() return "enUS" end, InCombatLockdown = function() return false end,
            GameTooltip = { SetOwner = function() end, SetText = function() end, AddLine = function() end, Show = function() end,
                Hide = function() end, IsOwned = function() return false end } }, { __index = _G })
        return loadAddon(env, false), env, frames, createFrame
    end

    test("Calm helpers: hint budget, bundles, return plan, bag forecast, group need, ring, tour and the active list", function()
        local ui = Load()
        local Budget = ui.HintBudget
        local state = Budget.New()
        equal(Budget.Decide(state, 0, {}), "show")
        equal(Budget.Decide(state, 30, {}), "queue")
        equal(Budget.Decide(state, 31, {urgent = true}), "show")
        equal(Budget.Decide(state, 200, {busy = true}), "queue")
        equal(Budget.Decide(state, 200, {muted = true}), "drop")
        Budget.Queue(state, "a", 200, "first") Budget.Queue(state, "a", 210, "again") Budget.Queue(state, "b", 210, "second")
        equal(#state.queue, 2) equal(state.queue[1].show, "again")
        equal(Budget.Next(state, 220, true), nil) -- busy
        equal(Budget.Next(state, 220, false, function(key) return key == "a" end).key, "b")
        equal(Budget.Next(state, 250, false), nil) -- gap of 90 s after the last one
        Budget.Queue(state, "c", 300, "old")
        equal(Budget.Next(state, 700, false), nil) -- stale after five minutes

        local Bundles = ui.Bundles
        local function Distance(a, b) return math.abs(a.x - b.x) * 1000 end
        local points = {[1] = {mapID = 5, x = .50}, [2] = {mapID = 5, x = .55}, [3] = {mapID = 5, x = .90}, [4] = {mapID = 6, x = .50}}
        local quests = {{id = 2, title = "B"}, {id = 1, title = "A"}, {id = 3, title = "C"}, {id = 4, title = "D"}, {id = 5, readyToTurnIn = true}}
        local members = Bundles.Around(1, quests, points, Distance)
        equal(#members, 2) equal(members[1].id, 1) equal(members[2].id, 2)
        equal(Bundles.Around(3, quests, points, Distance), nil)
        equal(Bundles.Left({{numRequired = 10, numFulfilled = 4}, {finished = true, numRequired = 3, numFulfilled = 3}, {finished = false}}), 7)

        local Return = ui.ReturnPlan
        equal(Return.Plan({ready = 2}), nil)
        local first = Return.Plan({ready = 3, hearth = 0, open = {{title = "Far", yards = 900}, {title = "Near", yards = 80}}})
        equal(first.kind, "first") equal(first.near[1].title, "Near") equal(#first.near, 1)
        local wait = Return.Plan({ready = 4, hearth = 130, open = {}})
        equal(wait.kind, "wait") equal(wait.minutes, 3)
        equal(Return.Plan({ready = 3, hearth = 0}).kind, "now") equal(Return.Plan({ready = 3}).hearth, false)

        local Bags = ui.BagForecast
        local rate = {}
        Bags.Add(rate, 20, 0, false)
        Bags.Add(rate, 18, 300, false) -- 5 minutes, 2 slots
        Bags.Add(rate, 18, 600, true) -- at rest: not counted
        equal(Bags.Minutes(rate), nil) -- under ten minutes of questing
        Bags.Add(rate, 18, 900, false) Bags.Add(rate, 14, 1200, false) -- 15 minutes in all, 6 slots
        equal(Bags.Minutes(rate, 12), 30)
        Bags.Add(rate, 30, 1500, false) -- sold: free goes up, nothing counted as use
        equal(rate.used, 6)

        local peers = {Anna = {state = {quests = {{id = 7, done = 1, total = 3}}}}, Bob = {state = {quests = {{id = 7, done = 3, total = 3}}}},
            Cleo = {state = {quests = {{id = 7, done = 0, total = 3}, {id = 8, done = 0, total = 1}}}}}
        equal(ui.GroupNeed.Text(peers, 7), "Anna 1/3, Cleo 0/3") equal(ui.GroupNeed.Text(peers, 9), nil)

        local Ring = ui.Ring
        near(Ring.Fraction({{numRequired = 10, numFulfilled = 5}, {numRequired = 2, numFulfilled = 2, finished = true}}), .75)
        equal(Ring.Fraction({}), nil) equal(Ring.Lit(.5), 6) equal(Ring.Lit(nil), 0) equal(Ring.Lit(2), 12)
        local x, y = Ring.Point(1, 10) near(x, 0) near(y, 10)
        x, y = Ring.Point(4, 10) near(x, 10) near(y, 0)

        equal(ui.NewsTour.Due({introSeen = true}), true) equal(ui.NewsTour.Due({introSeen = true, newsTour = false}), false)
        equal(ui.NewsTour.Due({}), false) equal(ui.NewsTour.Due({introSeen = true, tourVersion = ui.NewsTour.VERSION}), false)

        local catalog = {{key = "gathering", name = "Calm", kind = "boolean"}, {key = "journal", name = "Journal", kind = "boolean"},
            {key = "zenMode", name = "Zen", kind = "boolean"}, {key = "language", name = "Language", kind = "string"},
            {key = "toastNotices", name = "Toasts", kind = "boolean"}}
        local list = ui.ActiveList.List(catalog, {gathering = true, journal = true, zenMode = false, toastNotices = true, language = "auto"})
        equal(#list.fresh, 1) equal(list.fresh[1].key, "gathering") equal(#list.on, 1) equal(list.on[1].key, "journal")

        local text, slow = ui.PerfCheck.Describe({{name = "plan", mean = 9, worst = 12, budget = 8}, {name = "stage", mean = .5, worst = -1, budget = 2},
            {name = "calm", mean = .2, worst = .3, budget = 2}}, 2048)
        equal(slow, 1) assert(text:find(ui.L.PerfSomeSlow:format(1), 1, true)) assert(text:find(ui.L.PerfMemory:format(2), 1, true))
        assert(text:find(ui.L.PerfFailed, 1, true))

        local supplies = ui.Comfort.Supplies({food = 20, drink = 3, reagent = 0}, {drink = true, reagent = "Ankh", poison = true},
            {food = 10, drink = 10, ammo = 400}, ui.L.DepartureSupplies)
        assert(supplies:find(ui.L.SupplyReagent:format("Ankh"), 1, true)) assert(supplies:find(ui.L.SupplyPoison, 1, true))
        assert(supplies:find("^" .. ui.L.DepartureSupplies:match("^[^%%]+")))
    end)

    test("Hints go through the budget: held in combat and at a turn-in, shown later, muted with a right click", function()
        local ui, env = Load()
        local clock, combat = 1000, false
        env.GetTime = function() return clock end
        env.InCombatLockdown = function() return combat end
        local shown = {}
        local realNotice = ui.Notice
        ui.Notice = function(text, role, kind) shown[#shown + 1] = text return realNotice(text, role, kind) end
        local settings = {toastNotices = true, journal = true}
        local values = {}
        ui.SettingsController.settings = settings
        ui.SettingsController.catalog = {{key = "journal", name = "Journal", kind = "boolean",
            control = {SetValue = function(_, value) values.journal = value settings.journal = value end}}}
        ui.Hint("journal", "one")
        equal(shown[1], "one")
        ui.Hint("journal", "two") -- inside the gap: waits
        equal(#shown, 1)
        clock = clock + 95 combat = true
        ui.HintPump() equal(#shown, 1) -- in combat: still waiting
        combat = false
        ui.HintPump() equal(shown[2], "two")
        ui.HintBudget.phase = "turnIn"
        clock = clock + 200
        ui.Hint("journal", "three") equal(#shown, 2)
        ui.HintBudget.phase = nil
        ui.HintPump() equal(shown[3], "three")
        ui.Hint("timedQuests", "urgent", "warning", true) equal(shown[4], "urgent") -- urgent ignores the gap
        -- Right click on a hint card: the setting goes off, nothing more of that kind.
        local card = ui.UI.Toasts[1]
        equal(card.kind, "timedQuests")
        clock = clock + 200
        ui.Hint("journal", "four")
        local journalCard = ui.UI.Toasts[1]
        equal(journalCard.kind, "journal")
        journalCard.scripts.OnClick(journalCard, "RightButton")
        equal(values.journal, false)
        assert(shown[#shown]:find(ui.L.HintMuted:format("Journal"), 1, true))
        clock = clock + 200
        local count = #shown
        ui.Hint("journal", "five") equal(#shown, count)
        -- Kinds without a setting are remembered in settings.mutedHints.
        ui.MuteHint("milestones")
        equal(settings.mutedHints.milestones, true)
        equal(ui.HintLabel("milestones"), ui.L.HintKind_milestones)
        clock = clock + 200
        ui.Hint("milestones", "six") equal(#shown, count + 1) -- only the mute notice
        ui.UnmuteHint("milestones") equal(settings.mutedHints.milestones, nil)
        -- With the budget off, hints come right away (still respecting mutes).
        settings.hintBudget = false
        ui.Hint("milestones", "seven") ui.Hint("milestones", "eight")
        equal(shown[#shown], "eight")
        -- Questions offer "Don't ask again" only with a kind.
        local ask = ui.ShowFieldAsk("Title", "Text", "Go", function() end, "busyCamps")
        equal(ask.never:IsShown(), true)
        ask.never:Click()
        equal(settings.mutedHints.busyCamps, true)
        ask = ui.ShowFieldAsk("Title", "Text", "Go", function() end)
        equal(ask.never:IsShown(), false)
    end)

    test("Calm wiring: bundle and return lines, ring, wheel, town checks, group need, active page, tour and checks", function()
        local ui, env, frames, createFrame = Load()
        env.ForeverQuestNavigatorDB, env.ForeverQuestNavigatorCharacterDB = {}, {}
        env.GetServerTime = function() return 5000 end
        env.GetTime = function() return 100 end
        env.C_Map = {GetBestMapForUnit = function() return 5 end}
        env.UnitClass = function() return "Shaman", "SHAMAN" end
        env.UnitLevel = function() return 32 end
        env.GetItemCount = function(id) return id == 6948 and 1 or 0 end
        env.GetItemInfo = function(id) return id == 17030 and "Ankh" or nil end
        env.C_Container = {GetItemCooldown = function() return 0, 0 end}
        local resting = false
        env.IsResting = function() return resting end
        local objectives = {[1] = {{numRequired = 10, numFulfilled = 5, text = "Raptor: 5/10"}}, [2] = {{numRequired = 4, numFulfilled = 0, text = "Egg: 0/4"}},
            [3] = {{numRequired = 1, numFulfilled = 0}}}
        env.C_QuestLog = {GetQuestObjectives = function(id) return objectives[id] or {} end}
        ui.QuestLocation.GetDistanceMetric = function() return function(a, b) return math.abs(a.x - b.x) * 1000 end end
        local hints, selected = {}, nil
        ui.Hint = function(kind, text) hints[#hints + 1] = {kind = kind, text = text} end
        ui.HintPump = function() end
        local tracker = createFrame("Frame")
        function tracker:SetRing(fraction, role) self.ring, self.ringRole = fraction, role end
        local a, b, c = {id = 1, title = "Raptors"}, {id = 2, title = "Eggs"}, {id = 3, title = "Far"}
        local S = {settings = {}, tracker = tracker, eligibleQuests = {a, b, c}, shownQuests = {a, b, c},
            questMeasurements = {[1] = {yards = 50, marker = {mapID = 5, x = .50}}, [2] = {yards = 60, marker = {mapID = 5, x = .55}},
                [3] = {yards = 1500, marker = {mapID = 5, x = .95}}}}
        local now = 0
        local F = {SessionTime = function() return now end, SelectQuest = function(id) selected = id end,
            SupplyCounts = function() return {food = 20, drink = 20}, {drink = true} end,
            BagAPI = function() return {free = function(bag) return bag == 0 and 4 or 0 end, slots = function() return 16 end} end}
        ui.NavigatorCalm.Install(S, F)
        F.CalmTick(a)
        near(tracker.ring, .5) equal(tracker.ringRole, "accent")
        equal(F.CalmStatus(), ui.L.BundleLine:format(2, 9, "Raptors, Eggs"))
        -- Three quests ready: first the objective right here, then back.
        a.readyToTurnIn, c.readyToTurnIn = true, true
        local d = {id = 4, title = "Done", readyToTurnIn = true}
        S.eligibleQuests = {a, b, c, d}
        now = 5 F.CalmTick(b)
        equal(F.CalmStatus(), ui.L.ReturnFirst:format(3, "Eggs", 1))
        b.readyToTurnIn = true
        now = 10 F.CalmTick(b)
        equal(F.CalmStatus(), ui.L.ReturnNowHearth:format(4))
        equal(hints[#hints].kind, "returnPlanner")
        equal(tracker.ring, nil) -- all ready: the quest mark says it, no ring
        -- Mouse wheel: through the shown quests, round and round.
        F.CycleQuest(-1) equal(selected, 2)
        F.CycleQuest(-1) equal(selected, 3)
        F.CycleQuest(-1) equal(selected, 1)
        F.CycleQuest(1) equal(selected, 3)
        S.settings.navigatorWheel = false selected = nil F.CycleQuest(-1) equal(selected, nil)
        -- In town before a far target: supplies (the Ankh is missing) and bags, once per stay.
        b.readyToTurnIn = false
        env.ForeverQuestNavigatorCharacterDB.bagRate = {used = 12, minutes = 30, free = 4}
        resting = true
        now = 40 F.CalmTick(c)
        local kinds = {}
        for _, hint in ipairs(hints) do kinds[hint.kind] = hint.text end
        assert(kinds.departureSupplies:find("Ankh", 1, true))
        equal(kinds.bagForecast, ui.L.BagForecast:format(10, 4))
        local count = #hints
        now = 60 F.CalmTick(c) equal(#hints, count)
        -- Group need line for tooltips.
        ui.GroupSync.peers = {Anna = {state = {quests = {{id = 2, done = 1, total = 4}}}}}
        equal(F.GroupNeedLine(2), ui.L.TipGroupNeed:format("Anna 1/4"))
        S.settings.groupNeed = false equal(F.GroupNeedLine(2), nil)
        -- What is on: switch off from the page, it shows up below and comes back.
        local values = {}
        local function Control(key) return {SetValue = function(_, value) values[key] = value S.settings[key] = value end} end
        ui.SettingsController.catalog = {{key = "dungeonRuns", name = "Dungeon runs", kind = "boolean", control = Control("dungeonRuns")},
            {key = "journal", name = "Journal", kind = "boolean", control = Control("journal")}}
        ui.SettingsController.settings = S.settings
        S.settings.dungeonRuns, S.settings.journal = true, true
        local data = F.ActiveData()
        equal(data.fresh[1].key, "dungeonRuns") equal(data.on[1].key, "journal")
        local actionsUsed = {}
        ui.UI.ToolHub.Show = function(frame, key) actionsUsed.page = key end
        local page = F.ShowActive()
        equal(actionsUsed.page, "active")
        local row = page.sections[2].rows[1]
        equal(row.data.title, "Journal")
        row:Click()
        equal(values.journal, false)
        equal(page.sections[3].rows[1].data.title, "Journal")
        page.sections[3].rows[1]:Click()
        equal(values.journal, true)
        -- News tour: try, turn off, done marks the version.
        S.settings.introSeen = true
        local tour = F.ShowTour()
        equal(tour.index, 1) equal(tour.heading2.text, ui.L.Tour_itemsTitle)
        tour.nextCard:Click() tour.nextCard:Click()
        equal(tour.index, 3) equal(tour.heading2.text, ui.L.Tour_runsTitle)
        tour.off:Click() equal(values.dungeonRuns, false) equal(tour.index, 4)
        for _ = 1, #ui.NewsTour.CARDS - 4 do tour.nextCard:Click() end
        equal(tour.nextCard.text or tour.nextCard:GetText(), ui.L.TourDone)
        tour.nextCard:Click()
        equal(tour:IsShown(), false) equal(S.settings.tourVersion, ui.NewsTour.VERSION)
    end)

    test("Leveling pace: kill and quest XP per level, forecast along the quests, next step instructions", function()
        local ui = Load()
        local Pace, Next, L = ui.XPPace, ui.NextStep, ui.L
        local data = Pace.New({levels = {[20] = {all = "x", quest = 10}}})
        equal(data.levels[20].all, 0)
        -- 20 minutes at level 30: 6000 XP, 3600 of it from 6 turn-ins.
        for _ = 1, 240 do Pace.AddTime(data, 30, 5) end
        Pace.AddTime(data, 30, 60) -- a long gap counts at most five seconds
        Pace.AddXP(data, 30, 6000)
        for _ = 1, 6 do Pace.AddQuest(data, 30, 600) end
        local rates = Pace.Rates(data, 30)
        near(rates.killPerMinute, 2400 * 60 / 1205) near(rates.questXP, 600) equal(rates.rough, false)
        near(rates.minutesPerQuest, 1205 / 60 / 6) near(rates.killShare, .4)
        -- Older levels count less, kill XP scaled to the higher level.
        local older = Pace.Rates(data, 31)
        assert(older.killPerMinute > rates.killPerMinute)
        equal(Pace.Rates({}, 10).rough, true)
        Pace.AddXP(data, 40, 1) -- a new level drops levels six below
        equal(data.levels[30], nil)
        -- Forecast: kills while working, turn-in XP at the end, rested doubles kills.
        local flat = {killPerMinute = 100, minutesPerQuest = 5, questXP = 500}
        local f = Pace.Forecast({need = 1200, rates = flat, steps = {{title = "A", xp = 500, minutes = 2}, {title = "B", xp = 500, minutes = 3}}})
        equal(f.count, 2) equal(f.last, "B") near(f.minutes, 5)
        f = Pace.Forecast({need = 150, rates = flat, steps = {{title = "A", xp = 500, minutes = 2}}})
        equal(f.count, 0) near(f.minutes, 1.5)
        f = Pace.Forecast({need = 300, rested = 1000, rates = flat, steps = {{title = "A", xp = 0, minutes = 2}}})
        near(f.minutes, 1.5)
        f = Pace.Forecast({need = 2000, rates = flat, steps = {{title = "A", xp = 500, minutes = 2}}})
        near(f.extra, 1300 / 200) equal(f.count, 1)
        equal(Pace.Describe({minutes = 34.6, count = 3}, 46), L.PaceLevelQuests:format(46, L.PaceMinutes:format(35), 3))
        equal(Pace.Describe({minutes = 70, count = 1, last = "Raptors", rough = true}, 46),
            L.PaceLevelOne:format(46, L.PaceHours:format(1, 10), "Raptors") .. L.PaceRough)
        equal(Pace.Describe({minutes = 50, count = 1, extra = 30}, 46), L.PaceLevelMore:format(46, L.PaceMinutes:format(50)))
        assert(Pace.DescribeRates(rates):find("40 %", 1, true))

        -- Next step: switch (other continent needs a clear gain), take quests, find quests.
        local switch = {name = "Feralas", here = 4000, there = 11000, minutes = 12, kind = "ship"}
        equal(Next.Decide({switch = switch}).kind, "switch")
        equal(Next.Decide({switch = switch, returning = true}), nil)
        local weak = {name = "Feralas", here = 8000, there = 11000, minutes = 12, kind = "ship", otherContinent = true}
        equal(Next.Decide({switch = weak, open = 5}), nil)
        local take = {count = 4, name = "Hamuul", yards = 120}
        local decision = Next.Decide({switch = weak, take = take, free = 2, open = 5})
        equal(decision.kind, "take") equal(decision.count, 2)
        equal(Next.Decide({take = {count = 3, yards = 2000}, free = 5, open = 6}), nil)
        equal(Next.Decide({take = {count = 3, yards = 2000}, free = 5, open = 1}).kind, "take")
        equal(Next.Decide({take = take, free = 0, open = 0, best = {name = "Feralas"}}).kind, "find")
        equal(Next.Text(Next.Decide({switch = switch})), L.NextPrefix .. L.NextSwitch:format("Feralas", 4000, 11000) .. L.NextTravelShip:format(12))
        equal(Next.Text(decision), L.NextPrefix .. L.NextTake:format(2, "Hamuul"))
        equal(Next.Text({kind = "take", count = 1, yards = 233}), L.NextPrefix .. L.NextTakeOne:format(L.NextNear:format(230)))
        -- Stable: a new instruction waits 30 seconds, going away is immediate.
        local hold = {}
        equal(Next.Stable(hold, {kind = "take", name = "A"}, 0).name, "A")
        equal(Next.Stable(hold, {kind = "take", name = "B"}, 10).name, "A")
        equal(Next.Stable(hold, {kind = "take", name = "B"}, 31).name, "B")
        equal(Next.Stable(hold, nil, 32), nil)
    end)

    test("Pace wiring: questing time, forecast in the progress line, next step with guide button, /fqn pace", function()
        local ui, env, frames, createFrame = Load()
        env.ForeverQuestNavigatorDB, env.ForeverQuestNavigatorCharacterDB = {}, {}
        env.UnitLevel = function() return 30 end
        env.UnitXP = function() return 1000 end
        env.UnitXPMax = function() return 2200 end
        env.GetXPExhaustion = function() return nil end
        local resting = false
        env.IsResting = function() return resting end
        env.C_QuestLog = {GetQuestObjectives = function() return {{numRequired = 10, numFulfilled = 5}} end}
        env.C_Map = {GetBestMapForUnit = function() return 5 end, GetPlayerMapPosition = function() return {x = .5, y = .5} end}
        local asked, guided, shown = nil, nil, nil
        ui.Ask = function(kind, title, text, label, action) asked = {kind = kind, text = text, action = action} end
        ui.ShowTextWindow = function(key, text) shown = text end
        ui.ShowReport = function(key, title, build) shown = ui.Report.Text(build()) end
        ui.QuestLog.GetTurnInXP = function(quest) return quest.xp end
        local tracker = createFrame("Frame")
        function tracker:SetPace(text) self.pace = text end
        local a, b = {id = 1, title = "Raptors", xp = 400}, {id = 2, title = "Done", xp = 500, readyToTurnIn = true}
        local here = {id = 17, name = "Barrens", mapID = 5, continent = 1}
        local far = {id = 357, name = "Feralas", mapID = 69, continent = 1}
        local result = {here = here, current = {zone = here, xp = 1000, quests = 4, travel = {minutes = 0}},
            best = {zone = far, xp = 9000, quests = 10, take = 8, travel = {minutes = 12, kind = "flight", node = "Camp Mojache"}},
            switch = true, firstStop = {mapID = 69, x = .7, y = .4, count = 5, npc = "Hadoken"}}
        local now = 0
        local S = {settings = {}, tracker = tracker, eligibleQuests = {a, b}, navigationSnapshot = {ranked = {a, b}},
            questMeasurements = {[1] = {yards = 200}, [2] = {yards = 400}}, questCapacity = {free = 5}}
        local F = {SessionTime = function() return now end, ZoneAdvice = function() return result end,
            PickupAdvice = function() return {} end, GuideToPoint = function(mapID, x, y, name) guided = {mapID, name} end}
        ui.NavigatorPace.Install(S, F)
        -- Questing time and XP land in the character's pace memory, resting does not count.
        F.PaceTick() now = 4 F.PaceTick()
        F.PaceXP(30, 300) F.PaceQuest(200)
        resting = true now = 8 F.PaceTick()
        local level = env.ForeverQuestNavigatorCharacterDB.xpPace.levels[30]
        equal(level.seconds, 4) equal(level.all, 300) equal(level.quest, 200) equal(level.turnIns, 1)
        -- The forecast: ready quest first, then the open one; rough with little data.
        local text, forecast = F.LevelPace()
        equal(forecast.count, 1) equal(forecast.rough, true) -- kills on the way finish it before the second turn-in
        assert(text:find("31", 1, true))
        now = 20 F.PaceTick() equal(tracker.pace, F.LevelPace())
        S.settings.levelPace = false equal(F.LevelPace(), nil) S.settings.levelPace = nil
        -- Next step: switch to Feralas with the flight, and once a card that guides there.
        local line = F.NextStepLine(false)
        assert(line:find("Feralas", 1, true)) assert(line:find("Camp Mojache", 1, true))
        equal(asked.kind, "nextStep")
        asked.action() equal(guided[1], 69) equal(guided[2], "Hadoken")
        asked = nil F.NextStepLine(false) equal(asked, nil)
        equal(F.NextStepLine(true), nil) -- a return plan comes first
        S.settings.nextStep = false equal(F.NextStepLine(false), nil) S.settings.nextStep = nil
        -- /fqn pace
        local lines = F.ShowPace()
        equal(#lines, 4) assert(shown:find(lines[1], 1, true)) assert(lines[4]:find(ui.L.WhyTitle, 1, true))
    end)

    test("Leveling helpers: known kills, givers by your open quests, grey quests, tonight, lessons, dungeons", function()
        local ui = Load()
        local Pace, Next, L = ui.XPPace, ui.NextStep, ui.L
        -- Known kill XP beats the usual rate when a quest still needs many kills.
        local flat = {killPerMinute = 100, minutesPerQuest = 5, questXP = 500}
        local f = Pace.Forecast({need = 1000, rates = flat, steps = {{title = "Wolves", xp = 0, minutes = 2, killXP = 1200}}})
        equal(f.count, 0) near(f.minutes, 2 * 1000 / 1200)
        -- Givers: the cluster next to your open quests wins over a slightly bigger one.
        local givers = {{mapID = 1, x = .1, y = .1, npc = "Far"}, {mapID = 1, x = .11, y = .1}, {mapID = 1, x = .12, y = .1},
            {mapID = 1, x = .6, y = .6, npc = "Near"}, {mapID = 1, x = .61, y = .6}}
        local stop = Next.PickStop(givers, {{mapID = 1, x = .62, y = .62}})
        equal(stop.npc, "Near") equal(stop.count, 2) equal(stop.withOpen, 1)
        equal(Next.PickStop(givers, {}).npc, "Far")
        -- Take with open quests there even when far; text names it.
        local take = Next.Decide({take = {count = 2, yards = 3000, withOpen = 1, name = "Near"}, free = 3, open = 6})
        equal(take.kind, "take") equal(Next.Text(take), L.NextPrefix .. L.NextTake:format(2, "Near") .. L.NextWithOpen:format(1))
        -- Grey and tiny quests; a full log with better quests nearby says which to drop.
        local list = ui.LogCleanup.List({{id = 1, title = "Old", level = 20}, {id = 2, title = "Small", level = 29, xp = 90},
            {id = 3, title = "Good", level = 30, xp = 900}, {id = 4, title = "Old ready", level = 10, readyToTurnIn = true}}, 30, 800)
        equal(#list, 2) equal(list[1].title, "Old") equal(list[2].title, "Small")
        local drop = Next.Decide({take = {count = 3, yards = 100}, free = 0, open = 8, drop = list})
        equal(drop.kind, "drop") equal(Next.Text(drop), L.NextPrefix .. L.NextDrop:format("Old", 3))
        -- Dungeon with a group only when it clearly beats questing here.
        equal(Next.Decide({dungeon = {name = "Wailing Caverns", here = 5000, there = 9000}}).kind, "dungeon")
        equal(Next.Decide({dungeon = {name = "Wailing Caverns", here = 8000, there = 9000}}), nil)
        -- Tonight: what fits in 30 minutes.
        local budget = Pace.Budget({minutes = 30, xp = 0, maximum = 5000, level = 30, rates = flat,
            steps = {{title = "A", xp = 500, minutes = 10}, {title = "B", xp = 500, minutes = 15}, {title = "C", xp = 500, minutes = 20}}})
        equal(#budget.done, 2) equal(budget.left, 5) equal(budget.xp, 25 * 100 + 1000 + 5 * 100 + 500)
        near(budget.level, 30 + 4500 / 5000)
        local text = Pace.DescribeBudget(budget, 30)
        assert(text:find("1. A", 1, true)) assert(text:find(L.TonightMore:format(Pace.Duration(5)), 1, true))
        -- Lessons: shares, and a tip for the biggest loss.
        equal(Pace.Lessons({quest = 300}), nil)
        local shares, tip = Pace.Lessons({quest = 1800, town = 900, flight = 0, dead = 300, idle = 0}, 3)
        equal(shares, L.LessonShares:format(60, 30, 0, 10, 0))
        equal(tip, L.LessonDead:format(3, 5))
        local _, good = Pace.Lessons({quest = 3000, town = 300}, 0)
        equal(good, L.LessonGood)
        -- The recap carries them.
        local session = ui.Session.New({timeUse = {quest = 1800, town = 900, dead = 300}, deaths = 3, completed = 2}, 0)
        assert(session:Recap(3000):find(L.LessonDead:format(3, 5), 1, true))
    end)

    test("Leveling wiring: time use and deaths in the session, /fqn tonight, drop advice from the log", function()
        local ui, env, frames, createFrame = Load()
        env.ForeverQuestNavigatorDB, env.ForeverQuestNavigatorCharacterDB = {}, {}
        env.UnitLevel = function() return 30 end
        env.UnitXP = function() return 1000 end
        env.UnitXPMax = function() return 5000 end
        local dead, resting, speed = false, false, 7
        env.UnitIsDeadOrGhost = function() return dead end
        env.IsResting = function() return resting end
        env.GetUnitSpeed = function() return speed end
        env.C_QuestLog = {GetQuestObjectives = function() return {{type = "monster", numRequired = 10, numFulfilled = 4}} end}
        local shown
        ui.ShowTextWindow = function(key, text) shown = text end
        ui.ShowReport = function(key, title, build) shown = ui.Report.Text(build()) end
        ui.QuestLog.GetTurnInXP = function(quest) return quest.xp end
        local old = {id = 1, title = "Old", level = 18}
        local good = {id = 2, title = "Good", level = 30, xp = 1500}
        local now = 0
        local S = {settings = {}, eligibleQuests = {old, good}, navigationSnapshot = {ranked = {good, old}}, questMeasurements = {},
            session = ui.Session.New(nil, 0)}
        local F = {SessionTime = function() return now end}
        ui.NavigatorPace.Install(S, F)
        F.PaceTick() now = 5 F.PaceTick()
        dead = true now = 10 F.PaceTick() now = 15 F.PaceTick()
        dead, resting = false, true now = 20 F.PaceTick()
        resting, speed = false, 0
        for second = 25, 120, 5 do now = second F.PaceTick() end
        local use = S.session.data.timeUse
        equal(use.dead, 10) equal(S.session.data.deaths, 1) equal(use.town, 5)
        equal(use.quest, 5 + 55) equal(use.idle, 45) -- standing still counts after a minute
        -- Tonight: the good quest first (navigator order), the grey one named as hardly worth it.
        local body, budget = F.ShowTonight("tonight 45")
        equal(budget.done[1], "Good")
        assert(shown:find("1. Good", 1, true), shown) assert(shown:find(ui.L.CleanupLine:format("Old"), 1, true))
        assert(body:find(ui.L.CleanupLine:format("Old"), 1, true))
        equal(F.LowXPQuests({questXP = 1000})[1].title, "Old")
    end)

    test("Looking ahead: chains, detours, elite, flight preview, week goal, group match, leader, wait and why", function()
        local ui = Load()
        local L, Next = ui.L, ui.NextStep
        -- Chains: follow-ups and their XP; the one close to a big reward wins.
        local nextOf = {[1] = 2, [2] = 3, [10] = 11, [11] = 12, [12] = 13, [13] = 14, [20] = 20}
        local xp = {[2] = 800, [3] = 2000, [11] = 100, [12] = 100, [13] = 100, [14] = 100}
        local rest = ui.Chains.Remaining(1, function(id) return nextOf[id] end, function(id) return xp[id] end)
        equal(rest.steps, 2) equal(rest.xp, 2800)
        equal(ui.Chains.Remaining(20, function(id) return nextOf[id] end, function() return 0 end).steps, 0) -- loops stop
        local chain = ui.Chains.Pick({{id = 1, title = "Raptor chain", xp = 500}, {id = 10, title = "Long", xp = 500}},
            function(id) return nextOf[id] end, function(id) return xp[id] end, 600)
        equal(chain.title, "Raptor chain") equal(chain.steps, 2) equal(chain.xp, 3300)
        equal(ui.Chains.Pick({{id = 1, xp = 0}}, function(id) return nextOf[id] end, function(id) return xp[id] end, 5000), nil)
        -- Detours: the cheap one before the target.
        local function D(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2) end
        local detour = ui.Detour.Best({x = 0, y = 0}, {x = 500, y = 0}, {{id = 2, title = "Near", marker = {x = 200, y = 60}},
            {id = 3, title = "Off", marker = {x = 200, y = 300}}, {id = 4, title = "Behind", marker = {x = 600, y = 0}}}, D)
        equal(detour.title, "Near") equal(detour.extra, 10)
        equal(ui.Detour.Best({x = 0, y = 0}, {x = 50, y = 0}, {}, D), nil)
        -- Elite: alone and not three levels above.
        equal(ui.EliteRisk({elite = true, level = 30}, false, 30), true)
        equal(ui.EliteRisk({elite = true, level = 30}, true, 30), false)
        equal(ui.EliteRisk({elite = true, level = 30}, false, 33), false)
        equal(ui.EliteRisk({level = 30}, false, 30), false)
        -- After the flight.
        equal(ui.FlightPreview({{id = 1, title = "A"}, {id = 2, title = "B", readyToTurnIn = true}, {id = 3, title = "C"}, {id = 4, title = "D"}}),
            L.FlightPreview:format("1. A · 2. " .. L.FlightPreviewTurnIn:format("B") .. " · 3. C"))
        -- Week goal.
        equal(ui.WeekGoal.DaysToSunday(1), 1) equal(ui.WeekGoal.DaysToSunday(2), 7) equal(ui.WeekGoal.DaysToSunday(7), 2)
        local plan = ui.WeekGoal.Plan({need = 60000, perHour = 10000, days = 3, minutesPerDay = 150})
        equal(plan.perDay, 120) equal(plan.onTrack, true)
        equal(ui.WeekGoal.Describe({level = 50}, plan), L.WeekGoalOnTrack:format(50, ui.XPPace.Duration(120)))
        plan = ui.WeekGoal.Plan({need = 60000, perHour = 10000, days = 3, minutesPerDay = 60})
        equal(ui.WeekGoal.Describe({level = 50}, plan), L.WeekGoalBehind:format(50, ui.XPPace.Duration(120), ui.XPPace.Duration(60)))
        equal(ui.WeekGoal.MinutesPerDay({{ended = 999000, seconds = 7 * 3600}, {ended = 1, seconds = 99999}}, 1000000), 60) -- older than a week: left out
        -- Group: mates' quests you can take here; the leader's target.
        local peers = {Anna = {state = {target = 7, quests = {{id = 5}, {id = 6}}}}, Bob = {state = {target = 9, quests = {{id = 5}}}}}
        local match = ui.GroupMatch.Match(peers, {[5] = "Wolves", [6] = "Bears"}, {[6] = true})
        equal(#match, 1) equal(match[1].title, "Wolves") equal(table.concat(match[1].members, ","), "Anna,Bob")
        equal(ui.GroupMatch.Describe(match), L.GroupMatchLine:format(1, "Wolves (Anna, Bob)"))
        equal(ui.GroupMatch.LeaderTarget(peers, function(name) return name == "Bob" end, {[9] = true}), 9)
        equal(ui.GroupMatch.LeaderTarget(peers, function(name) return name == "Bob" end, {[7] = true}), nil)
        -- Next step: wait for quests at the next level, finish a chain, the last quests first.
        local switch = {name = "Feralas", here = 4000, there = 11000, minutes = 12, kind = "walk"}
        local wait = Next.Decide({switch = switch, soon = {count = 5, minutes = 18, level = 31}})
        equal(wait.kind, "wait") equal(Next.Text(wait), L.NextPrefix .. L.NextWait:format(18, 31, 5))
        equal(Next.Decide({switch = switch, soon = {count = 5, minutes = 60, level = 31}}).kind, "switch")
        local finish = Next.Decide({switch = switch, chain = {id = 1, title = "Raptor chain", steps = 2, xp = 3300}})
        equal(Next.Text(finish), L.NextPrefix .. L.NextChain:format("Raptor chain", 2, 3300, "Feralas"))
        local last = Next.Decide({switch = switch, finish = {count = 2, minutes = 12}})
        equal(Next.Text(last), L.NextPrefix .. L.NextFinishFirst:format(2, 12) .. L.NextSwitch:format("Feralas", 4000, 11000) .. L.NextTravelWalk:format(12))
        -- Why, for the tooltip.
        switch.alternatives = {"Desolace ~6000 XP/h"}
        local why = Next.Why(Next.Decide({switch = switch}))
        assert(why:find(L.WhySwitch:format(4000, 11000, 12), 1, true)) assert(why:find(L.WhyOthers:format("Desolace ~6000 XP/h"), 1, true))
        equal(Next.Why({kind = "drop"}), L.WhyDrop)
        -- Upgrade rewards count in the ranking explanation.
        assert(ui.QuestValue.Explain({upgrade = true}, L):find(L.WhyUpgrade, 1, true))
        local adjustments = ui.QuestValue.Adjustments({quests = {{id = 1}, {id = 2}}, measurements = {[1] = {yards = 100}, [2] = {yards = 100}},
            model = {prefer = {}}, upgrades = {[2] = true}})
        equal(adjustments[2], -40) equal(adjustments[1], nil)
    end)

    test("One key for quest windows and the next step; focus mode", function()
        local ui, env = Load()
        local Smart = ui.SmartKey
        equal(Smart.Choose(nil, {}, 0, {dialog = "accept"}), "quest")
        equal(Smart.Choose({id = 1}, {}, 0, {guide = true}), "item")
        equal(Smart.Choose(nil, {}, 0, {guide = true}), "guide")
        equal(Smart.Choose(nil, {}, 0), "map")
        local function Frame(shown) return {IsShown = function() return shown end, IsEnabled = function() return true end} end
        env.QuestFrame, env.QuestFrameAcceptButton = Frame(true), Frame(true)
        equal(Smart.Dialog(), "accept")
        env.QuestFrameAcceptButton, env.QuestFrameCompleteButton = Frame(false), Frame(true)
        equal(Smart.Dialog(), "complete")
        env.QuestFrameCompleteButton, env.QuestFrameCompleteQuestButton = Frame(false), Frame(true)
        env.GetNumQuestChoices = function() return 3 end
        equal(Smart.Dialog(), nil) -- a choice stays yours
        env.GetNumQuestChoices = function() return 0 end
        equal(Smart.Dialog(), "reward")
        env.QuestFrame = Frame(false)
        env.GossipFrame = Frame(true)
        local selected
        env.C_GossipInfo = {GetActiveQuests = function() return {{questID = 4, isComplete = false}} end,
            GetAvailableQuests = function() return {{questID = 9}} end, SelectAvailableQuest = function(id) selected = id end}
        equal(Smart.Dialog(), "gossip")
        Smart.RunDialog("gossip") equal(selected, 9)
        local accepted, rewarded = false, "none"
        env.AcceptQuest = function() accepted = true end
        env.GetQuestReward = function(choice) rewarded = choice end
        Smart.RunDialog("accept") equal(accepted, true)
        Smart.RunDialog("reward") equal(rewarded, nil)
    end)

    test("Lookahead wiring: flight preview, elite and detour lines, leader, group match, item spots, week goal", function()
        local ui, env = Load()
        env.ForeverQuestNavigatorDB, env.ForeverQuestNavigatorCharacterDB = {}, {sessionHistory = {}}
        env.UnitLevel = function() return 30 end
        env.UnitXP = function() return 0 end
        env.UnitXPMax = function() return 10000 end
        env.GetServerTime = function() return 1000000 end
        local grouped = false
        env.IsInGroup = function() return grouped end
        env.UnitIsGroupLeader = function(unit) return unit == "Bob" end
        env.C_Map = {GetBestMapForUnit = function() return 5 end, GetPlayerMapPosition = function() return {x = 0, y = 0} end}
        local goals = {[2] = {{numRequired = 5, numFulfilled = 1}}}
        env.C_QuestLog = {GetQuestObjectives = function(id) return goals[id] or {} end}
        ui.QuestLocation.GetDistanceMetric = function() return function(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2) * 1000 end end
        local hints, selected, learned = {}, nil, {}
        ui.Hint = function(kind, text) hints[#hints + 1] = {kind = kind, text = text} end
        local elite = {id = 1, title = "Ogres", elite = true, level = 31}
        local near = {id = 2, title = "Wolves"}
        local S = {settings = {}, flight = {active = true}, eligibleQuests = {elite, near}, shownQuests = {elite},
            navigationSnapshot = {ranked = {elite, near}}, questMeasurements = {[1] = {yards = 500, marker = {mapID = 5, x = .5, y = 0}},
                [2] = {yards = 200, marker = {mapID = 5, x = .2, y = .06}}}}
        local now = 0
        local F = {SessionTime = function() return now end, SelectQuest = function(id) selected = id end,
            FieldProgress = function(id, index) learned[#learned + 1] = id .. ":" .. index end}
        ui.NavigatorLookahead.Install(S, F)
        equal(F.LookaheadStatus(elite), ui.FlightPreview(S.navigationSnapshot.ranked, 3))
        S.flight.active = false
        equal(F.LookaheadStatus(elite), ui.L.EliteAheadFirst:format("Wolves"))
        elite.elite = nil
        equal(F.LookaheadStatus(elite), ui.L.DetourLine:format(10, "Wolves"))
        S.settings.lookahead = false equal(F.LookaheadStatus(elite), nil) S.settings.lookahead = nil
        -- Item and mob spots of every quest: progress on Wolves is learned.
        F.LookaheadTick(elite)
        goals[2][1].numFulfilled = 2
        now = 3 F.LookaheadTick(elite)
        equal(learned[1], "2:1")
        -- The leader's target becomes yours once, with a notice.
        grouped = true
        ui.GroupSync.Showing = function() return true end
        ui.GroupSync.peers = {Bob = {state = {target = 2, quests = {}}}}
        now = 6 F.LookaheadTick(elite)
        equal(selected, 2) equal(hints[#hints].kind, "followLeader")
        selected = nil now = 9 F.LookaheadTick(elite) equal(selected, nil)
        -- Week goal: set until Sunday, a line with the plan.
        F.WeekGoal("weekgoal 35")
        equal(env.ForeverQuestNavigatorCharacterDB.weekGoal.level, 35)
        assert(env.ForeverQuestNavigatorCharacterDB.weekGoal["until"] >= 1000000)
        assert(F.WeekGoalLine():find("35", 1, true))
        F.WeekGoal("off") equal(env.ForeverQuestNavigatorCharacterDB.weekGoal, nil)
    end)
end
