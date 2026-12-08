-- Tests for the field notes (spawn memory, crowded camps, time plan, hearthstone binding,
-- gathering, respawn learning), group route and waiting, problem report and the UI check.
return function(test, equal, near, mockUI, loadAddon)
    local function Load()
        local frames, createFrame, createFont = mockUI()
        local env = setmetatable({ CreateFrame = createFrame, CreateFont = createFont, UIParent = {},
            GetLocale = function() return "enUS" end, InCombatLockdown = function() return false end,
            GameTooltip = { SetOwner = function() end, SetText = function() end, AddLine = function() end, Show = function() end,
                Hide = function() end, IsOwned = function() return false end } }, { __index = _G })
        return loadAddon(env, false), env, frames
    end

    test("Spawn memory merges nearby points, keeps the most confirmed and adds them as learned markers", function()
        local ui = Load()
        local Memory = ui.SpawnMemory
        local store = Memory.New()
        assert(Memory.Record(store, 7, 2, {mapID = 1, x = .40, y = .40}, 10))
        assert(Memory.Record(store, 7, 2, {mapID = 1, x = .405, y = .40}, 20))
        equal(#store.quests[7][2], 1) equal(store.quests[7][2][1].n, 2) near(store.quests[7][2][1].x, .4025)
        assert(Memory.Record(store, 7, 2, {mapID = 1, x = .60, y = .40}, 30))
        equal(#store.quests[7][2], 2)
        equal(Memory.Record(store, 7, 2, {mapID = 1, x = 0, y = 0}, 40), false)
        equal(Memory.Record(store, 7, 2, {mapID = 1}, 40), false)
        for index = 1, 8 do Memory.Record(store, 7, 2, {mapID = 2, x = index / 10, y = .5}, 50 + index) end
        equal(#store.quests[7][2], Memory.LIMIT)
        equal(store.quests[7][2][1].n, 2) -- the confirmed point stays
        -- Merge: Questie markers plus learned ones of open objectives, cached.
        local questie = {mapID = 1, x = .1, y = .1, objectiveIndex = 2, targetKind = "area", npcID = 99}
        local markers = {[7] = {questie}, [8] = {{mapID = 1, x = .2, y = .2, objectiveIndex = 1}}}
        local cache = {}
        local merged = Memory.Merge(markers, store, cache)
        equal(merged[8], markers[8])
        equal(merged[7][1], questie) equal(#merged[7], 1 + Memory.LIMIT)
        local learned = merged[7][2]
        equal(learned.learned, true) equal(learned.objectiveIndex, 2) equal(learned.npcID, 99) equal(learned.objective, true)
        equal(Memory.Merge(markers, store, cache), merged)
        Memory.Record(store, 7, 2, {mapID = 1, x = .41, y = .40}, 60)
        assert(Memory.Merge(markers, store, cache) ~= merged)
        -- Objective 1 has no Questie target left (done): its learned points are not added.
        Memory.Record(store, 8, 3, {mapID = 1, x = .3, y = .3}, 70)
        equal(#Memory.Merge(markers, store, cache)[8], 1)
        equal(Memory.Merge(markers, Memory.New(), {}), markers)
        equal(Memory.Prune(store, {[7] = true}), 1) equal(store.quests[8], nil)
    end)

    test("Learned spawn points count as 40 yards closer and are named as seen before", function()
        local ui = Load()
        local api = {GetPlayerMapPosition = function() return {x = .01, y = .5} end, GetMapWorldSize = function() return 1000, 1000 end}
        local markers = {[7] = {{mapID = 1, x = .11, y = .5, objectiveIndex = 1}, {mapID = 1, x = .14, y = .5, objectiveIndex = 1, learned = true}}}
        local measured = ui.QuestLocation.MeasureQuests(api, markers, {7})[7]
        equal(measured.marker.learned, true) near(measured.yards, 130, 1e-6)
        markers[7][2].x = .20
        equal(ui.QuestLocation.MeasureQuests(api, markers, {7})[7].marker.learned, nil)
        equal(ui.NavigationHints.Short({learned = true}), ui.L.TargetShort_learned)
    end)

    test("Crowded camp: several players at the objective and no progress for 90 seconds, then not again soon", function()
        local ui = Load()
        local Crowd, state = ui.CrowdCheck, {}
        local function at(now, players, yards, progressed)
            return Crowd.Check(state, {questID = 7, players = players, yards = yards or 40, progressed = progressed, now = now})
        end
        equal(at(0, 4), false) equal(at(60, 4), false) equal(at(95, 4), true)
        equal(at(100, 4), false) -- warned already
        equal(at(500, 4), false) equal(at(700, 4), true) -- REPEAT passed
        state = {}
        equal(at(0, 4), false) equal(at(50, 4, 40, true), false) equal(at(120, 4), false) equal(at(215, 4), true)
        state = {}
        equal(at(0, 2), false) equal(at(200, 2), false)
        equal(at(300, 5, 200), false) equal(at(500, 5, 200), false)
    end)

    test("Time plan: work, then wrap up with time for the turn-ins and the inn, then over", function()
        local ui = Load()
        local Budget = ui.TimeBudget
        local budget = Budget.Start("45", 100)
        equal(budget.minutes, 45) equal(budget.untilTime, 100 + 45 * 60)
        equal(Budget.Start("x"), nil) equal(Budget.Start(1, 0).minutes, 5) equal(Budget.Start(999, 0).minutes, 240)
        equal(Budget.Phase(budget, 100, 2), "work")
        local phase, left = Budget.Phase(budget, budget.untilTime - 250, 2)
        equal(phase, "wrapup") equal(left, 250)
        equal(Budget.Phase(budget, budget.untilTime - 250, 0), "work")
        equal(Budget.Phase(budget, budget.untilTime, 0), "over")
        equal(Budget.Phase(nil, 0, 0), nil)
    end)

    test("Hearthstone binding, gathering tracking, group route and waiting", function()
        local ui = Load()
        equal(ui.BindAdvice.Check({zone = 2, hearthZone = 1, here = 5, there = 0}), true)
        equal(ui.BindAdvice.Check({zone = 2, hearthZone = 1, here = 5, there = 3}), false)
        equal(ui.BindAdvice.Check({zone = 2, hearthZone = 2, here = 5, there = 0}), false)
        equal(ui.BindAdvice.Check({zone = 2, hearthZone = 1, here = 2, there = 0}), false)
        local missing = ui.Gathering.Missing({known = function(spell) return spell == 2580 end,
            active = function() return false end})
        equal(#missing, 1) equal(missing[1], "mining")
        equal(#ui.Gathering.Missing({known = function() return true end, active = function() return nil end}), 0)
        -- Herbs tracked: no hint for mining (only one tracking at a time).
        equal(#ui.Gathering.Missing({known = function() return true end, active = function(spell) return spell == 2383 end}), 0)
        equal(#ui.Gathering.Missing({known = function() return true end, active = function() return false end}), 2)
        -- Group route: shared open quests only, nearest first, turn-ins after objectives.
        local mine = {{id = 1}, {id = 2}, {id = 3, readyToTurnIn = true}, {id = 4}}
        local peers = {Anna = {state = {quests = {{id = 1, done = 0, total = 5}, {id = 2, done = 1, total = 3},
            {id = 3, done = 5, total = 5}, {id = 5, done = 0, total = 1}}}},
            Bob = {state = {quests = {{id = 3, done = 0, total = 2}}}}}
        local points = {[1] = {x = 500, y = 0}, [2] = {x = 100, y = 0}, [3] = {x = 700, y = 0}, [4] = {x = 0, y = 0}}
        local stops = ui.GroupRoute.Build(mine, peers, function(id) return points[id] end, {x = 0, y = 0})
        equal(#stops, 3) equal(stops[1].id, 2) equal(stops[2].id, 1) equal(stops[3].id, 3) equal(stops[3].stage, "turnIn")
        equal(#ui.GroupRoute.Build(mine, {}, function(id) return points[id] end, nil), 0)
        -- Waiting: dead first, then flights, then the farthest.
        local me = {x = 0, y = 0}
        equal(ui.GroupWait.Check(me, {{name = "A", point = {x = 100, y = 0}}}), nil)
        local wait = ui.GroupWait.Check(me, {{name = "A", point = {x = 300, y = 0}}, {name = "B", point = {x = 400, y = 0}}})
        equal(wait.name, "B") equal(wait.reason, "far") equal(wait.yards, 400)
        equal(ui.GroupWait.Check(me, {{name = "A", point = {x = 400, y = 0}}, {name = "C", flying = true}}).reason, "flying")
        equal(ui.GroupWait.Check(me, {{name = "C", flying = true}, {name = "D", dead = true}}).name, "D")
    end)

    test("Respawn times are learned from what you saw and used for the countdown", function()
        local ui = Load()
        local Respawn = ui.Respawn
        local learned = {}
        local state = Respawn.New(learned)
        Respawn.Killed(state, "Grunt", 100)
        equal(Respawn.Remaining(state, "Grunt", 160), 240)
        equal(Respawn.Seen(state, "Grunt", 220), 120) equal(learned.Grunt, 120)
        Respawn.Killed(state, "Grunt", 300)
        equal(Respawn.Remaining(state, "Grunt", 360), 60)
        equal(Respawn.Seen(state, "Grunt", 480), 140) -- (120 * 2 + 180) / 3
        Respawn.Killed(state, "Grunt", 500)
        equal(Respawn.Seen(state, "Grunt", 505), nil) equal(learned.Grunt, 140) -- too short to be a respawn
        equal(Respawn.Seen(state, "Nobody", 10), nil)
    end)

    test("Problem report lists the situation and other addons, nothing private", function()
        local ui = Load()
        local report = ui.ProblemReport.Build({version = "0.6.0", zoneMap = 1411, situation = {combat = true, group = true},
            addons = {"Questie", "LFG-HowItShouldBe", "bad name;drop", "Leatrix_Plus"}})
        assert(report:find("zoneMap=1411", 1, true)) assert(report:find("situation=combat,group", 1, true))
        assert(report:find("otherAddons=Questie,LFG-HowItShouldBe,Leatrix_Plus", 1, true))
        assert(not report:find("bad name", 1, true))
        assert(ui.ProblemReport.Build({}):find("situation=none", 1, true))
    end)

    test("UI check finds hidden objectives and overlapping rows in a quiet situation", function()
        local ui = Load()
        local function Row(goal, shown, top, bottom)
            return {goal = goal, IsShown = function() return shown end, GetTop = function() return top end,
                GetBottom = function() return bottom end}
        end
        local open, done = {}, {finished = true}
        local rows = {Row(open, true, 100, 80), Row(open, true, 78, 60), Row(done, false)}
        local count, shown = ui.UISelfTest.CheckGoals(rows, "goals", true)
        equal(count, 2) equal(shown, 2)
        local ok, problem = pcall(ui.UISelfTest.CheckGoals, rows, "minimal", true)
        equal(ok, false) assert(tostring(problem):find("instead of 1", 1, true))
        rows[2] = Row(open, false)
        ok, problem = pcall(ui.UISelfTest.CheckGoals, rows, "goals", true)
        equal(ok, false) assert(tostring(problem):find("hidden", 1, true))
        assert(pcall(ui.UISelfTest.CheckGoals, rows, "goals", false))
        rows[2] = Row(open, true, 90, 70)
        ok, problem = pcall(ui.UISelfTest.CheckGoals, rows, "full", true)
        equal(ok, false) assert(tostring(problem):find("overlap", 1, true))
    end)

    test("Landing pick: the quest you flew for wins in its zone, otherwise the best quest of the landing zone", function()
        local ui = Load()
        local Choose = ui.LandingPick.Choose
        local ranked = {{id = 1, zones = {[10] = true}}, {id = 2, zones = {[20] = true}}, {id = 3, zones = {[20] = true}}}
        equal(Choose({zone = 20, previousZones = {[10] = true}, ranked = ranked}), 2)
        equal(Choose({zone = 10, previousZones = {[10] = true}, ranked = ranked}), "stay")
        equal(Choose({zone = 30, previousZones = {[10] = true}, ranked = ranked}), "none")
        equal(Choose({zone = 20, ranked = ranked}), 2)
        equal(Choose({ranked = ranked}), nil)
    end)

    test("Landing wiring: after a flight to another zone its best quest is shown with a notice", function()
        local ui, env = Load()
        local now = 1000
        env._G = env
        env.ForeverQuestNavigatorDB = {}
        env.Enum = {UIMapType = {Zone = 3}}
        env.C_Map = {GetBestMapForUnit = function() return 20 end, GetPlayerMapPosition = function() return {x = .5, y = .5} end,
            GetMapWorldSize = function() return 1000, 1000 end,
            GetMapInfo = function(mapID) return {mapType = 3, parentMapID = 0, name = mapID == 20 and "Tanaris" or "Barrens"} end}
        local notices = {}
        ui.Notice = function(text) notices[#notices + 1] = text end
        local barrens, tanaris = {id = 1, title = "Raptors"}, {id = 2, title = "Pirates"}
        local S = {flight = {active = false}, settings = {}, insights = {}, playerZoneID = 20,
            questMarkers = {[2] = {{mapID = 20, x = .4, y = .4}}}, questMeasurements = {[1] = {marker = {mapID = 10}}}}
        local F = {SessionTime = function() return now end, ScheduleRefresh = function() end}
        ui.NavigatorField.Install(S, F)
        F.FieldLanded(true, nil) equal(S.insights.field.landed, nil)
        F.FieldLanded(false, 1)
        F.FieldLanding({barrens, tanaris})
        equal(S.insights.landingPick.id, 2)
        equal(notices[1], ui.L.LandedSuggest:format("Tanaris", "Pirates"))
        -- Only once per landing; the pick ends when the quest is done or you leave the zone.
        F.FieldLanding({barrens, tanaris}) equal(#notices, 1) equal(S.insights.landingPick.id, 2)
        F.FieldLanding({barrens, {id = 2, readyToTurnIn = true}}) equal(S.insights.landingPick, nil)
        -- Landed where the quest you flew for is: nothing changes.
        S.questMeasurements[1].marker.mapID = 20
        F.FieldLanded(false, 1) F.FieldLanding({barrens, tanaris})
        equal(S.insights.landingPick, nil) equal(#notices, 1)
        -- No accepted quest here: hint at the offers; a manual choice is left alone.
        S.questMeasurements, S.questMarkers = {}, {}
        F.FieldLanded(false, 1) F.FieldLanding({barrens})
        equal(notices[2], ui.L.LandedNoQuest:format("Tanaris"))
        S.manualQuestID = 1 S.questMarkers = {[2] = {{mapID = 20}}}
        F.FieldLanded(false, 1) F.FieldLanding({barrens, tanaris})
        equal(S.insights.landingPick, nil) equal(#notices, 2)
        -- Flight point chosen on the taxi map: the suggestion comes at take-off and is shown in flight.
        S.manualQuestID = nil
        env.GetTaxiMapID = function() return 1414 end
        env.C_TaxiMap = {GetAllTaxiNodes = function() return {{slotIndex = 2, nodeID = 5, name = "Barrens", position = {x = .5, y = .5}},
            {slotIndex = 4, nodeID = 9, name = "Gadgetzan", position = {x = .6, y = .8}}} end}
        env.C_Map.GetMapInfoAtPosition = function(_, x) return {mapID = x > .55 and 20 or 10} end
        S.questMarkers, S.questMeasurements = {[2] = {{mapID = 20}}}, {[1] = {marker = {mapID = 10}}}
        S.navigationSnapshot, S.shownQuests = {ranked = {barrens, tanaris}}, {barrens}
        F.FieldTaxiTaken(4) equal(S.insights.field.destination.zone, 20)
        F.FieldLanded(true, nil)
        equal(S.flight.questID, 2) equal(S.insights.landingPick.id, 2)
        equal(notices[#notices], ui.L.FlightSuggest:format("Tanaris", "Pirates"))
        local told = #notices
        F.FieldLanded(false, 2) F.FieldLanding({barrens, tanaris})
        equal(#notices, told) equal(S.insights.landingPick.id, 2)
        -- Flying to the suggested quest's zone: nothing at take-off.
        F.FieldTaxiTaken(2) F.FieldLanded(true, nil)
        equal(S.insights.landingPick, nil) equal(#notices, told)
        -- Too late: the landing is forgotten after a while.
        S.manualQuestID = nil
        F.FieldLanded(false, 1) now = now + 60 F.FieldLanding({barrens, tanaris})
        equal(S.insights.landingPick, nil) equal(S.insights.field.landed, nil)
    end)

    test("Field wiring: progress is remembered, the time plan and waiting show in the status, colours follow", function()
        local ui, env = Load()
        local now = 1000
        env._G = env
        env.ForeverQuestNavigatorDB = {}
        env.GetServerTime = function() return 5 end
        env.Enum = {UIMapType = {Zone = 3}}
        env.C_Map = {GetBestMapForUnit = function() return 1 end, GetPlayerMapPosition = function(_, unit)
                return unit == "party1" and {x = .5, y = .1} or {x = .1, y = .1} end,
            GetMapWorldSize = function() return 1000, 1000 end, GetMapInfo = function() return {mapType = 3, parentMapID = 0} end}
        env.IsInGroup = function() return true end
        env.IsInRaid = function() return false end
        env.UnitExists = function(unit) return unit == "party1" end
        env.UnitName = function() return "Anna" end
        env.UnitIsDeadOrGhost = function() return false end
        env.UnitOnTaxi = function() return false end
        local notices = {}
        ui.Notice = function(text) notices[#notices + 1] = text end
        local quest = {id = 7, title = "Grunts"}
        local S = {flight = {active = false}, settings = {}, insights = {}, shownQuests = {quest}, eligibleQuests = {quest, {id = 9, readyToTurnIn = true}}}
        local F = {SessionTime = function() return now end, ScheduleRefresh = function() end}
        ui.NavigatorField.Install(S, F)
        F.FieldProgress(7, 2)
        local spawns = env.ForeverQuestNavigatorDB.spawns.quests[7][2]
        equal(#spawns, 1) near(spawns[1].x, .1)
        S.settings.spawnMemory = false F.FieldProgress(7, 2) equal(spawns[1].n, 1)
        local markers = {[7] = {{mapID = 1, x = .2, y = .2, objectiveIndex = 2}}}
        equal(F.FieldMarkers(markers), markers)
        S.settings.spawnMemory = nil
        equal(#F.FieldMarkers(markers)[7], 2)
        -- Anna is 400 yards away; the time plan is in its last minutes.
        F.StartTimeBudget(5)
        now = now + 5 * 60 - 200
        local status = F.FieldStatus(quest, false)
        assert(status:find(ui.L.WaitFar:format("Anna", 400), 1, true))
        assert(status:find(ui.L.TimeLeftWrapUp:format(4), 1, true))
        F.FieldUpdate(quest, nil)
        equal(notices[1], ui.L.TimeWrapUp:format(4, 1))
        equal(F.ArrowTone(false, false), "travel") equal(F.ArrowTone(true, false), "here")
        S.temporaryDetour = {navi = true} equal(F.ArrowTone(false, false), "navi")
        S.settings.arrowColors = false equal(F.ArrowTone(true, false), nil)
        local situation = F.Situation() equal(situation.group, true) equal(situation.combat, false)
    end)
end
