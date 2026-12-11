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

        local catalog = {{key = "hintBudget", name = "Calm", kind = "boolean"}, {key = "journal", name = "Journal", kind = "boolean"},
            {key = "zenMode", name = "Zen", kind = "boolean"}, {key = "language", name = "Language", kind = "string"},
            {key = "toastNotices", name = "Toasts", kind = "boolean"}}
        local list = ui.ActiveList.List(catalog, {hintBudget = true, journal = true, zenMode = false, toastNotices = true, language = "auto"})
        equal(#list.fresh, 1) equal(list.fresh[1].key, "hintBudget") equal(#list.on, 1) equal(list.on[1].key, "journal")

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
        ui.SettingsController.catalog = {{key = "hintBudget", name = "Calm hints", kind = "boolean", control = Control("hintBudget")},
            {key = "journal", name = "Journal", kind = "boolean", control = Control("journal")}}
        ui.SettingsController.settings = S.settings
        S.settings.hintBudget, S.settings.journal = true, true
        local data = F.ActiveData()
        equal(data.fresh[1].key, "hintBudget") equal(data.on[1].key, "journal")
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
        equal(tour.index, 1) equal(tour.heading2.text, ui.L.Tour_budgetTitle)
        tour.off:Click() equal(values.hintBudget, false) equal(tour.index, 2)
        tour.nextCard:Click() tour.nextCard:Click()
        equal(tour.nextCard.text or tour.nextCard:GetText(), ui.L.TourDone)
        tour.nextCard:Click()
        equal(tour:IsShown(), false) equal(S.settings.tourVersion, ui.NewsTour.VERSION)
    end)
end
