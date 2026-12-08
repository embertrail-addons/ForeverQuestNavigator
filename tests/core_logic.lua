-- Quest log, ranking, distances, access points, sessions and offers (pure logic).
return function(test, equal, near, loadAddon, addon)
    test("Nearly complete hints require known counters and only give attainable quests a small bonus", function()
        local goals = { { text = "Enemies", type = "monster", numFulfilled = 8, numRequired = 10 } }
        local api = { GetQuestObjectives = function() return goals end }
        local progress = addon.QuestTools.Progress(api, 1)
        equal(progress.nearly, true)
        equal(progress.remaining, 2)
        local quest = { id = 1, level = 10, progress = progress }
        equal(addon.QuestTools.ProgressHint(quest), "Almost done · 2 enemies left")
        equal(addon.QuestPrioritizer.GetProgressBonus(quest, 10), 30)
        local other = { id = 2, level = 10 }
        local ranked = addon.QuestPrioritizer.RankByDistance({other, quest}, {[1] = {yards = 105}, [2] = {yards = 100}}, {other, quest}, 10)
        equal(ranked[1].id, 1)
        quest.level = 14
        equal(addon.QuestPrioritizer.GetProgressBonus(quest, 10), 0)
        goals[1].numFulfilled = nil
        equal(addon.QuestTools.Progress(api, 1), nil)
        goals[1].numFulfilled, goals[1].numRequired = 0, 1
        equal(addon.QuestTools.Progress(api, 1).nearly, false)
    end)

    test("Access search is literal, matches German names and distinguishes active from turned-in quests", function()
        local entries = {
            {questID = 1, title = "Ältere Quest", zone = "Hillsbrad", name = "Cave [north]"},
            {questID = 2, title = "Other quest", zone = "Alterac", name = "Entrance"},
        }
        local api = { IsOnQuest = function(id) return id == 1 end, IsQuestFlaggedCompleted = function(id) return id == 2 end }
        equal(#addon.QuestTools.FilterAccess(entries, "ältere", "all", api), 1)
        equal(#addon.QuestTools.FilterAccess(entries, "[north]", "all", api), 1)
        equal(addon.QuestTools.FilterAccess(entries, "", "current", api)[1].questID, 1)
        equal(addon.QuestTools.FilterAccess(entries, "", "completed", api)[1].questID, 2)
        equal(#addon.QuestTools.FilterAccess(entries, "Hillsbrad", "completed", api), 0)
    end)

    test("Quest notes retain saved positions and have no selection side effects", function()
        local saved = {}
        local point = {mapID = 10, x = 0.2, y = 0.3}
        equal(addon.QuestTools.ToggleNote(saved, 1, "Later", point, true), true)
        point.x = 0.8
        local api = { IsOnQuest = function() return false end }
        local notes = addon.QuestTools.Notes(saved, api, function() end)
        near(notes[1].point.x, 0.2)
        equal(notes[1].status, "Remembered for later")
        equal(addon.QuestTools.ToggleNote(saved, 1), false)
        equal(next(saved), nil)
    end)

    test("Access management distinguishes objectives and retains unrelated records", function()
        local point = { mapID = 10, x = 0.3, y = 0.4 }
        local saved = { [1] = { [0] = { point = point, name = "A" }, [2] = { point = point, name = "B" } },
            [2] = { [1] = { point = point, name = "C" } }, bad = "ignore" }
        local entries = addon.TravelSupport.ListAccess(saved, { GetMapInfo = function() return { name = "Zone" } end },
            function(id) return "Quest " .. id end)
        equal(#entries, 3)
        equal(entries[2].index, 2)
        assert(addon.TravelSupport.RenameAccess(saved, 1, 2, "  New name  "))
        equal(saved[1][2].name, "New name")
        equal(saved[1][0].name, "A")
        addon.TravelSupport.RemoveAccess(saved, 1, 2)
        equal(saved[1][2], nil)
        equal(saved[2][1].name, "C")
        addon.TravelSupport.RemoveAccess(saved, 1, 0)
        equal(saved[1], nil)
    end)

    test("Known return travel can outweigh proximity without overriding difficulty tiers", function()
        local quests = { { id = 1, level = 10 }, { id = 2, level = 10 } }
        local measurements = { [1] = { yards = 100 }, [2] = { yards = 200 } }
        local journeys = { [1] = { extraYards = 2000 }, [2] = { extraYards = 100 } }
        equal(addon.QuestPrioritizer.RankByDistance(quests, measurements, nil, 10)[1].id, 1)
        equal(addon.QuestPrioritizer.RankByDistance(quests, measurements, nil, 10, journeys)[1].id, 2)
        quests[2].level = 14
        equal(addon.QuestPrioritizer.RankByDistance(quests, measurements, nil, 10, journeys)[1].id, 1)
        equal(addon.TravelSupport.PlanningPenalty({ readyToTurnIn = true }, nil, true), 0)
        equal(addon.TravelSupport.PlanningPenalty({}, nil, true), 200)
    end)

    test("Journey estimates require known unfinished goals and include a saved access exit", function()
        local map = { GetMapWorldSize = function() return 1000, 1000 end }
        local first = { mapID = 10, x = 0.2, y = 0.5, objectiveIndex = 1 }
        local second = { mapID = 10, x = 0.4, y = 0.5, objectiveIndex = 2 }
        local finish = { mapID = 10, x = 0.1, y = 0.5 }
        local objectives = { { text = "A" }, { text = "B" } }
        local distances = { { marker = first }, { marker = second } }
        local journey = addon.TravelSupport.BuildJourney(map, {}, { yards = 100, marker = first }, objectives, distances, finish)
        near(journey.totalYards, 600)
        near(journey.returnYards, 300)
        distances[2] = nil
        equal(addon.TravelSupport.BuildJourney(map, {}, { yards = 100, marker = first }, objectives, distances, finish), nil)
        objectives[2].finished = true
        local measured = { yards = 50, travelYards = 150, marker = finish, objectiveMarker = first, accessLeg = 100, accessExit = finish }
        journey = addon.TravelSupport.BuildJourney(map, {}, measured, objectives, distances, { mapID = 10, x = 0, y = 0.5 })
        near(journey.totalYards, 350)
        near(journey.returnYards, 200)
        equal(journey.goals, 1)
    end)

    test("Saved access navigation switches to the objective at the gate and rejects a distant replacement spawn", function()
        local playerX = 0
        local map = { GetMapWorldSize = function() return 1000, 1000 end,
            GetPlayerMapPosition = function() return { x = playerX, y = 0.5 } end }
        local target = { mapID = 10, x = 0.4, y = 0.5, objectiveIndex = 1 }
        local saved, passed = {}, {}
        assert(addon.TravelSupport.SaveAccess(saved, 1, target, { mapID = 10, x = 0.2, y = 0.5 }, "Gate"))
        local measured = { [1] = { yards = 400, marker = target } }
        addon.TravelSupport.ApplyAccess(map, { { id = 1 } }, measured, { [10] = true }, saved, passed)
        equal(measured[1].marker.accessPoint, true)
        near(measured[1].marker.x, 0.2)
        equal(measured[1].objectiveMarker, target)
        near(measured[1].travelYards, 400)
        playerX, measured[1] = 0.2, { yards = 200, marker = target }
        addon.TravelSupport.ApplyAccess(map, { { id = 1 } }, measured, { [10] = true }, saved, passed)
        equal(measured[1].marker, target)
        equal(passed["1:1"], true)
        local other = { mapID = 10, x = 0.9, y = 0.5, objectiveIndex = 1 }
        equal(addon.TravelSupport.GetAccess(saved, 1, other, map), nil)
    end)

    test("Session XP crosses a level boundary once and played time resumes without counting offline time", function()
        local session = addon.Session.New(nil, 100)
        session:CaptureXP(34, 900, 1000)
        session:CaptureXP(34, 200, 1200)
        equal(session.data.xp, 0)
        session:CaptureXP(35, 200, 1200)
        session:CaptureXP(35, 200, 1200)
        equal(session.data.xp, 300)
        equal(session.data.levels, 1)
        session:TurnIn(1, "Repeatable", 300)
        session:TurnIn(1, "Repeatable", 0)
        session:TurnIn(2, nil, nil)
        equal(session.data.completed, 3)
        equal(session.data.questXP, 300)
        equal(session.data.unknownRewards, 1)
        session:Save(160)
        local resumed = addon.Session.New(session.data, 1000)
        resumed:CaptureXP(35, 200, 1200)
        resumed:CaptureXP(35, 250, 1200)
        equal(resumed.data.xp, 350)
        assert(resumed:Describe(1060):find("0 h 2 min", 1, true))
        resumed:CaptureXP(38, 100, 1600)
        equal(resumed.data.lowerBound, true)
        for id = 3, 25 do resumed:TurnIn(id, nil, 10) end
        equal(#resumed.data.recent, 20)
    end)

    test("Questie access hints respect phase and objective association, and route finishers use the nearest known spawn", function()
        local extras = {
            { { [100] = { {45, 50}, {50, 50, 3} } }, 3, "Cave entrance", 2 },
            { { [100] = { {49, 50} } }, 3, "Other objective", 1 },
            { nil, 3, "Path helper", 2, { { "monster", 7 } } },
        }
        local modules = {
            ZoneDB = { GetUiMapIdByAreaId = function(_, area) return area / 10 end },
            Phasing = { IsSpawnVisible = function(phase) return phase ~= 3 end },
        }
        local env = setmetatable({
            QuestieLoader = { ImportModule = function(_, name) return modules[name] end },
            LibQuestieDB = {
                Quest = { extraObjectives = function() return extras end, finishedBy = function() return { {7} } end },
                Npc = { spawns = function() return { [100] = { {30, 50}, {90, 50} } } end, name = function() return "Finisher" end },
                Object = {},
            },
        }, { __index = _G })
        local routes = loadAddon(env, false).QuestieRoutes
        local map = { GetMapWorldSize = function() return 1000, 1000 end,
            GetMapInfo = function() return { mapType = 3 } end }
        local target = { mapID = 10, x = 0.5, y = 0.5, objectiveIndex = 2 }
        local hints = routes.GetAccessHints(map, {Zone = 3}, {[10] = true}, 1, target)
        equal(#hints, 3)
        equal(hints[1].text, "Cave entrance")
        near(hints[1].point.x, 0.45)
        local finisher, known, name = routes.GetOutdoorTurnInMarker(map, {Zone = 3}, {[10] = true}, 1, target)
        equal(known, true)
        near(finisher.x, 0.3)
        equal(name, "Finisher")
        equal(extras[1][1][100][1][1], 45)
    end)

    test("Arrival has a departure margin and resets for a new objective or missing coordinates", function()
        local quest = { id = 1 }
        local measured = { yards = 11, marker = { mapID = 10, x = 0.5, y = 0.5, objectiveIndex = 1 } }
        local state, arrived = addon.TrackerState.Arrival(nil, quest, measured)
        equal(arrived, true)
        measured.yards = 18
        state, arrived = addon.TrackerState.Arrival(state, quest, measured)
        equal(arrived, true)
        measured.marker.objectiveIndex = 2
        state, arrived = addon.TrackerState.Arrival(state, quest, measured)
        equal(arrived, false)
        measured.yards = 10
        state, arrived = addon.TrackerState.Arrival(state, quest, measured)
        equal(arrived, true)
        measured.yards = 21
        state, arrived = addon.TrackerState.Arrival(state, quest, measured)
        equal(arrived, false)
        state, arrived = addon.TrackerState.Arrival(state, quest, nil)
        equal(state, nil)
        equal(arrived, false)
    end)

    test("Progress counts unfinished goals and ready quests, excluding skipped and special objectives", function()
        local quests = { { id = 1 }, { id = 2, readyToTurnIn = true }, { id = 3 },
            { id = 4, special = true }, { id = 5 }, { id = 6, failed = true } }
        local summary = addon.TrackerState.Progress(quests, { GetQuestObjectives = function(id)
            if id == 1 then return { { text = "A" }, { text = "B", finished = true }, { text = "C" } } end
        end }, { [5] = true })
        equal(summary.open, 2)
        equal(summary.turnIns, 1)
        equal(summary.unknown, 1)
    end)

    test("A held quest releases on completion, removal or failure; a held turn-in waits for removal", function()
        local hold = { id = 1, turnIn = false }
        assert(not addon.TrackerState.HoldEnded(hold, { { id = 1 } }))
        equal(addon.TrackerState.HoldEnded(hold, { { id = 1, readyToTurnIn = true } }), true)
        equal(addon.TrackerState.HoldEnded(hold, { { id = 1, failed = true } }), true)
        equal(addon.TrackerState.HoldEnded(hold, {}), true)
        hold.turnIn = true
        assert(not addon.TrackerState.HoldEnded(hold, { { id = 1, readyToTurnIn = true } }))
    end)

    test("Offer announcements are silent on initial scan and do not repeat on refresh or reentry", function()
        local seen, fresh = addon.TrackerState.NewOffers(nil, { { id = 1, recommended = true } })
        equal(next(fresh), nil)
        seen, fresh = addon.TrackerState.NewOffers(seen, { { id = 2, recommended = true } })
        equal(fresh[2], true)
        seen, fresh = addon.TrackerState.NewOffers(seen, {})
        seen, fresh = addon.TrackerState.NewOffers(seen, { { id = 2, recommended = true } })
        equal(next(fresh), nil)
    end)

    test("Target groups use an 80-yard anchor radius without chaining distant targets together", function()
        local map = { GetMapWorldSize = function() return 1000, 1000 end }
        local function entry(id, x, mapID)
            return { quest = { id = id }, target = { mapID = mapID or 10, x = x, y = 0.5 }, yards = id * 10 }
        end
        local groups = addon.BuildTargetGroups(map, { entry(1, 0.1), entry(2, 0.16), entry(3, 0.22), entry(4, 0.1, 20) }, "Test zone")
        equal(#groups, 3)
        equal(#groups[1].entries, 2)
        equal(groups[1].place, "Test zone")
        equal(groups[2].entries[1].quest.id, 3)
        equal(groups[3].entries[1].quest.id, 4)
    end)

    test("Long-distance navigation holds small improvements but switches for clear gains or lost targets", function()
        local quests = { { id = 1, level = 10 }, { id = 2, level = 10 } }
        local measured = { [1] = { yards = 1000 }, [2] = { yards = 950 } }
        local ranked = addon.QuestPrioritizer.RankByDistance(quests, measured, quests, 10)
        equal(ranked[1].id, 1)
        measured[2].yards = 850
        ranked = addon.QuestPrioritizer.RankByDistance(quests, measured, ranked, 10)
        equal(ranked[1].id, 2)
        measured[2] = nil
        ranked = addon.QuestPrioritizer.RankByDistance(quests, measured, ranked, 10)
        equal(ranked[1].id, 1)
        quests[1].level = 13
        measured[2] = { yards = 1050 }
        ranked = addon.QuestPrioritizer.RankByDistance(quests, measured, ranked, 10)
        equal(ranked[1].id, 2)
    end)

    test("Unknown objective, XP and level data do not improve offer scores", function()
        local offer = { level = 10, yards = 60, objectiveYards = 400, levelPenalty = 0, xp = 1000 }
        local known = addon.Recommendation.ScoreOffer(offer)
        offer.xp = nil
        assert(addon.Recommendation.ScoreOffer(offer) > known)
        known = addon.Recommendation.ScoreOffer(offer)
        offer.objectiveYards = nil
        assert(addon.Recommendation.ScoreOffer(offer) > known)
        known = addon.Recommendation.ScoreOffer(offer)
        offer.level = nil
        offer.levelPenalty = addon.QuestPrioritizer.GetLevelPenalty(offer, 10)
        assert(addon.Recommendation.ScoreOffer(offer) > known)
        local reason = addon.Recommendation.Describe({ id = 1 }, nil, 10)
        assert(reason:find("coordinates unknown", 1, true))
        assert(reason:find("level unknown", 1, true))
        assert(reason:find("route unknown", 1, true))
    end)

    test("Diagnostic report records the selected objective and distinguishes distance score from route reasons", function()
        local report = addon.Recommendation.BuildReport({
            version = "0.1.55", playerLevel = 34, mapID = 10, activeID = 36, manual = true,
            quests = { { id = 36, level = 36 }, { id = 37 } },
            measurements = { [36] = { yards = 200, marker = { mapID = 20, x = 0.4, y = 0.5, objectiveIndex = 2 } } },
            reason = "Manual selection", route = "Follow-up route",
        })
        assert(report:find("version=0.1.55", 1, true))
        assert(report:find("mode=manual quest", 1, true))
        assert(report:find("activeQuest=36", 1, true))
        assert(report:find("distanceScore=300.0 map=20 x=0.4 y=0.5 objective=2", 1, true))
        assert(report:find("quest=37 level=unknown", 1, true))
        assert(report:find("selectionReasons:\nManual selection", 1, true))
        assert(report:find("routeDetails:\nFollow-up route", 1, true))
        assert(not report:find("playerName", 1, true))
        local empty = addon.Recommendation.BuildReport({})
        assert(empty:find("activeQuest=none", 1, true))
    end)

    test("Outing order keeps the usual recommendation when savings are small or a closer quest is too high", function()
        local map = { GetMapWorldSize = function() return 1000, 1000 end }
        local ranked = { { id = 1, level = 10 }, { id = 2, level = 12 } }
        local measurements = {
            [1] = { yards = 600, marker = { mapID = 10, x = 0.8, y = 0.5 } },
            [2] = { yards = 570, marker = { mapID = 10, x = 0.77, y = 0.5 } },
        }
        local plan = addon.QuestRoute.PlanOuting(map, ranked, measurements, 10)
        equal(plan.stops[1].id, 1)
        equal(plan.saving, 0)
        ranked[2].level = 13
        equal(addon.QuestRoute.PlanOuting(map, ranked, measurements, 10), nil)
    end)

    test("Stops along the way include reachable objectives and turn-ins with a small detour", function()
        local map = { GetMapWorldSize = function() return 1000, 1000 end }
        local ranked = { { id = 1, level = 10 }, { id = 2, level = 11 },
            { id = 3, level = 13, readyToTurnIn = true }, { id = 4, level = 10 } }
        local measurements = {
            [1] = { yards = 600, marker = { mapID = 10, x = 0.8, y = 0.5 } },
            [2] = { yards = 400, marker = { mapID = 10, x = 0.6, y = 0.5 } },
            [3] = { yards = 200, marker = { mapID = 10, x = 0.4, y = 0.5 } },
            [4] = { yards = 500, marker = { mapID = 10, x = 0.2, y = 1 } },
        }
        local stops = addon.QuestRoute.GetStopsOnApproach(map, ranked[1], ranked, measurements, 10)
        equal(#stops, 2)
        equal(stops[1].quest.id, 3)
        equal(stops[2].quest.id, 2)
    end)

    test("Quest log reads accepted player-facing quests and quest state", function()
        local entries = {
            { questID = 0, isHeader = true, isCollapsed = true },
            { questID = 10, title = "Collect supplies", level = 8 },
            { questID = 11, isHidden = true },
            { questID = 12, isInternalOnly = true },
            { questID = 13, isTask = true },
            { questID = 14 },
            [8] = { questID = 15 },
            [9] = { questID = 16 },
        }
        local quests = addon.QuestLog.Read({
            GetNumQuestLogEntries = function() return 9, 7 end,
            GetInfo = function(index) return entries[index] end,
            IsOnQuest = function(id) return id ~= 14 end,
            IsComplete = function(id) return id == 10 end,
            IsFailed = function(id) return id == 15 end,
            IsQuestDisabledForSession = function(id) return id == 16 end,
        })
        equal(#quests, 3)
        equal(quests[1].id, 10)
        equal(quests[1].title, "Collect supplies")
        equal(quests[1].level, 8)
        equal(quests[1].readyToTurnIn, true)
        equal(quests[2].failed, true)
        equal(quests[3].disabled, true)
        equal(addon.QuestLog.Read({}), nil)
    end)

    test("Ranking uses level then quest ID and excludes failed and disabled quests", function()
        local quests = {
            { id = 1, level = 0 },
            { id = 20, level = 19 },
            { id = 30, level = 18 },
            { id = 4, level = 18, readyToTurnIn = true },
            { id = 5, level = 2, failed = true },
            { id = 6, level = 2, disabled = true },
            { id = 7 },
        }
        local ranked = addon.QuestPrioritizer.Rank(quests)
        equal(#ranked, 5)
        equal(ranked[1].id, 4)
        equal(ranked[2].id, 30)
        equal(ranked[3].id, 20)
        equal(ranked[4].id, 1)
        equal(ranked[5].id, 7)
        equal(quests[1].id, 1)
    end)

    test("Ranking includes elite quests and respects skips", function()
        local quests = {
            { id = 1, level = 5, elite = true, readyToTurnIn = true },
            { id = 2, level = 6 },
            { id = 3, level = 7, elite = true },
            { id = 4, level = 8, elite = false },
        }
        equal(addon.QuestPrioritizer.Rank(quests)[1].id, 1)
        local ranked = addon.QuestPrioritizer.Rank(quests, { [1] = true, [2] = true })
        equal(#ranked, 2)
        equal(ranked[1].id, 3)
    end)

    local mapType = { Continent = 2, Zone = 3, Dungeon = 4, Micro = 5 }

    test("Local quest markers cover the current subzone and its zone, without continent markers", function()
        local playerMapID = 11
        local maps = {
            [1] = { mapType = mapType.Continent },
            [10] = { mapType = mapType.Zone, name = "Westfall", parentMapID = 1 },
            [11] = { mapType = mapType.Micro, parentMapID = 10 },
            [12] = { mapType = mapType.Dungeon, name = "Deadmines", parentMapID = 10 },
            [13] = { mapType = mapType.Micro, parentMapID = 13 },
        }
        local mapAPI = {
            GetBestMapForUnit = function(unit)
                equal(unit, "player")
                return playerMapID
            end,
            GetMapInfo = function(id) return maps[id] end,
        }
        local questAPI = { GetQuestsOnMap = function(id)
            assert(id ~= 1, "Continent markers do not imply a local quest")
            return ({
                [10] = { { questID = 5, x = 0.3, y = 0.4 }, { questID = 6, isMapIndicatorQuest = true } },
                [11] = { { questID = 7 } },
            })[id]
        end }

        local localQuests, name = addon.QuestLocation.GetLocalQuestMarkers(mapAPI, questAPI, mapType)
        equal(name, "Westfall")
        equal(localQuests[5][1].mapID, 10)
        equal(localQuests[5][1].x, 0.3)
        equal(localQuests[6], nil)
        equal(#localQuests[7], 0)

        playerMapID = 12
        local dungeonQuests = addon.QuestLocation.GetLocalQuestMarkers(mapAPI, questAPI, mapType)
        equal(next(dungeonQuests), nil)
        for _, id in ipairs({ 0, 1, 13 }) do
            playerMapID = id
            equal(addon.QuestLocation.GetLocalQuestMarkers(mapAPI, questAPI, mapType), nil)
        end
        equal(addon.QuestLocation.GetLocalQuestMarkers(mapAPI, nil, mapType), nil)
    end)

    test("Distances use the closest marker and scale each axis in yards", function()
        local lookups = {}
        local api = {
            GetPlayerMapPosition = function(id, unit)
                equal(unit, "player")
                lookups[id] = (lookups[id] or 0) + 1
                if id == 99 then return { x = 0, y = 0 } end
                return { x = 0.25, y = 0.25 }
            end,
            GetMapWorldSize = function(id)
                if id == 77 then return 1000, 0 end
                return 1000, 500
            end,
        }
        local markers = {
            [1] = { { mapID = 10, x = 0.75, y = 0.75 }, { mapID = 10, x = 0.55, y = 0.65 } },
            [2] = { { mapID = 10, x = 0.25, y = 0.25 } },
            [3] = { { mapID = 99, x = 0.25, y = 0.25 } },
            [4] = { { mapID = 77, x = 0.25, y = 0.25 } },
        }
        local measurements = addon.QuestLocation.MeasureQuests(api, markers, { 1, 2, 3, 4, 5 })
        equal(math.floor(measurements[1].yards + 0.5), 361)
        equal(measurements[2].yards, 0)
        equal(measurements[3], nil)
        equal(measurements[4], nil)
        equal(measurements[5], nil)
        equal(lookups[10], 1)
        near(measurements[1].east, 300 / measurements[1].yards)
        near(measurements[1].north, -200 / measurements[1].yards)
        equal(measurements[2].east, nil)
    end)

    test("The objective you just made progress on stays the target while it is not much farther", function()
        local Q = addon.QuestLocation
        local store = {}
        local goals = {{numFulfilled = 0, numRequired = 5}, {numFulfilled = 0, numRequired = 5}}
        equal(Q.ObserveProgress(store, 7, goals, 0), nil)
        goals[2].numFulfilled = 1
        equal(Q.ObserveProgress(store, 7, goals, 10), 2)
        equal(Q.ProgressedObjectives(store, 20)[7], 2)
        equal(Q.ObserveProgress(store, 7, goals, 30), nil) equal(Q.ProgressedObjectives(store, 30)[7], 2)
        -- Old progress expires.
        equal(Q.ProgressedObjectives(store, 10 + Q.PROGRESS_WINDOW + 1)[7], nil)
        -- A finished objective is no longer preferred.
        goals[2].numFulfilled = 2 Q.ObserveProgress(store, 7, goals, 200)
        goals[2].numFulfilled, goals[2].finished = 5, true Q.ObserveProgress(store, 7, goals, 210)
        equal(Q.ProgressedObjectives(store, 210)[7], nil)
        equal(Q.ObserveProgress(store, 7, nil, 0), nil)
        -- Grunts (objective 1) 100 yards away, hunters (objective 2) 200 yards away.
        local api = {
            GetPlayerMapPosition = function() return {x = .01, y = .5} end,
            GetMapWorldSize = function() return 1000, 1000 end,
        }
        local markers = {[7] = {{mapID = 1, x = .11, y = .5, objectiveIndex = 1}, {mapID = 1, x = .21, y = .5, objectiveIndex = 2},
            {mapID = 1, x = .51, y = .5, objectiveIndex = 3}}}
        equal(Q.MeasureQuests(api, markers, {7})[7].marker.objectiveIndex, 1)
        equal(Q.MeasureQuests(api, markers, {7}, nil, nil, nil, nil, {[7] = 2})[7].marker.objectiveIndex, 2)
        -- Much farther away: the nearest objective wins again.
        equal(Q.MeasureQuests(api, markers, {7}, nil, nil, nil, nil, {[7] = 3})[7].marker.objectiveIndex, 1)
        -- A chosen objective (lock) still wins.
        equal(Q.MeasureQuests(api, markers, {7}, nil, nil, {questID = 7, index = 3}, nil, {[7] = 2})[7].marker.objectiveIndex, 3)
    end)

    test("Direction rotates with the character and handles unavailable facing", function()
        local east = { east = 1, north = 0 }
        local right, forward = addon.QuestLocation.GetRelativeDirection(east, 0)
        near(right, 1)
        near(forward, 0)
        right, forward = addon.QuestLocation.GetRelativeDirection(east, math.pi / 2)
        near(right, 0)
        near(forward, -1)
        right, forward = addon.QuestLocation.GetRelativeDirection(east, 3 * math.pi / 2)
        near(right, 0)
        near(forward, 1)
        equal(addon.QuestLocation.GetRelativeDirection(east, nil), nil)
        equal(addon.QuestLocation.GetRelativeDirection(east, math.huge), nil)
        equal(addon.QuestLocation.GetRelativeDirection(nil, 0), nil)
    end)

    test("Area overview counts distinct local goals and excludes avoided goals and neighboring zones", function()
        local api = {
            GetMapInfo = function(id) return { mapType = mapType.Zone, name = "Zone " .. id } end,
            GetMapWorldSize = function() return 1000, 1000 end,
            GetPlayerMapPosition = function() return { x = 0.5, y = 0.5 } end,
        }
        local quests = { { id = 1 }, { id = 2, readyToTurnIn = true }, { id = 3 } }
        local markers = {
            [1] = {
                { mapID = 10, x = 0.6, y = 0.5, objectiveIndex = 1 },
                { mapID = 10, x = 0.7, y = 0.5, objectiveIndex = 1 },
                { mapID = 20, x = 0.6, y = 0.5, objectiveIndex = 2 },
                { mapID = 10, x = 0.8, y = 0.5, objectiveIndex = 3 },
            },
            [2] = { { mapID = 10, x = 0.9, y = 0.5 } },
            [3] = { { mapID = 20, x = 0.55, y = 0.5 } },
        }
        local overview = addon.BuildAreaOverview(api, mapType, 10, quests, markers,
            { [10] = true, [20] = true }, { [1] = { [3] = true } })
        equal(overview.objectives, 1)
        equal(overview.turnIns, 1)
        equal(#overview.entries, 2)
        equal(overview.entries[1].quest.id, 1)
        equal(overview.entries[2].quest.id, 2)
        equal(overview.entries[2].action, "turnIn")
    end)

    test("Ranking with a zone excludes remote and unmapped quests regardless of level", function()
        local quests = { { id = 1, level = 3 }, { id = 2, level = 5 }, { id = 3, level = 9 } }
        local ranked = addon.QuestPrioritizer.Rank(quests, nil, { [3] = true, [99] = true })
        equal(#ranked, 1)
        equal(ranked[1].id, 3)
        equal(#addon.QuestPrioritizer.Rank(quests, nil, {}), 0)
        equal(addon.QuestPrioritizer.Rank(quests)[1].id, 1)
    end)

    test("Distance sorting keeps unknown quests last and uses a margin to switch", function()
        local quests = { { id = 1 }, { id = 2 }, { id = 3 }, { id = 4 } }
        local measurements = { [2] = { yards = 120 }, [3] = { yards = 100 } }
        local ranked, previous = addon.QuestPrioritizer.RankByDistance(quests, measurements)
        equal(ranked[1].id, 3)
        equal(ranked[2].id, 2)
        equal(ranked[3].id, 1)
        equal(ranked[4].id, 4)

        measurements[2].yards = 90
        ranked, previous = addon.QuestPrioritizer.RankByDistance(quests, measurements, previous)
        equal(ranked[1].id, 3)
        measurements[2].yards = 75
        ranked, previous = addon.QuestPrioritizer.RankByDistance(quests, measurements, previous)
        equal(ranked[1].id, 2)

        measurements[2] = nil
        ranked, previous = addon.QuestPrioritizer.RankByDistance(quests, measurements, previous)
        equal(ranked[1].id, 3)
        equal(ranked[2].id, 1)
        equal(ranked[3].id, 2)
        equal(#previous, 1)

        local grouped = { [1] = { yards = 100 }, [2] = { yards = 88 }, [3] = { yards = 76 } }
        ranked = addon.QuestPrioritizer.RankByDistance(quests, grouped, quests)
        equal(ranked[1].id, 2)
    end)

    test("Difficulty tiers favor attainable quests while keeping turn-ins ranked by distance", function()
        local env = setmetatable({ UnitQuestTrivialLevelRange = function() return 6 end }, { __index = _G })
        local priority = loadAddon(env, false).QuestPrioritizer
        equal(priority.GetDifficulty({ level = 37 }, 34), "red")
        equal(priority.GetDifficulty({ level = 36 }, 34), "orange")
        equal(priority.GetDifficulty({ level = 35 }, 34), "orange")
        equal(priority.GetDifficulty({ level = 34 }, 34), "yellow")
        equal(priority.GetDifficulty({ level = 33 }, 34), "yellow")
        equal(priority.GetDifficulty({ level = 32 }, 34), "green")
        equal(priority.GetDifficulty({ level = 28 }, 34), "green")
        equal(priority.GetDifficulty({ level = 27 }, 34), "gray")
        local crown = { id = 1, level = 39 }
        local goldir = { id = 2, level = 36 }
        local hammer = { id = 3, level = 32 }
        local trivial = { id = 4, level = 27 }
        local quests = { trivial, hammer, goldir, crown }
        local distances = { [1] = { yards = 386 }, [2] = { yards = 786 }, [3] = { yards = 2146 }, [4] = { yards = 10 } }
        local ranked = priority.RankByDistance(quests, distances, { crown, goldir, hammer }, 34)
        equal(ranked[1], goldir)
        equal(ranked[2], hammer)
        equal(ranked[3], trivial)
        equal(ranked[4], crown)
        crown.readyToTurnIn = true
        ranked = priority.RankByDistance(quests, distances, nil, 34)
        equal(ranked[1], crown)
        ranked = priority.RankByDistance(quests, {}, nil, 34)
        equal(ranked[1], hammer)
    end)

    test("Navigation skips finished and blank goals and handles missing data", function()
        local api = {
            GetQuestObjectives = function(id)
                equal(id, 10)
                return {
                    { text = "Wolves slain: 8/8", finished = true },
                    { text = "", finished = false },
                    { text = "Supplies collected: 2/6", finished = false },
                }
            end,
        }
        local nextObjective, index = addon.QuestLog.GetNextObjective(api, 10)
        equal(nextObjective.text, "Supplies collected: 2/6")
        equal(index, 3)
        equal(addon.QuestLog.GetNextObjective({ GetQuestObjectives = function() end }, 10), nil)
        equal(addon.QuestLog.GetNextObjective({}, 10), nil)
    end)

    test("Questie status reports missing, unloaded and loaded states", function()
        local missing = addon.ReadQuestieStatus({
            IsAddOnLoaded = function() return false, false end,
            DoesAddOnExist = function() return false end,
        })
        equal(missing, "Not installed")

        local loaded = false
        local api = {
            IsAddOnLoaded = function(name) equal(name, "Questie"); return true, loaded end,
            DoesAddOnExist = function(name) equal(name, "Questie"); return true end,
        }
        equal(addon.ReadQuestieStatus(api), "Not loaded")
        loaded = true
        equal(addon.ReadQuestieStatus(api), "Loaded")
        equal(addon.ReadQuestieStatus(nil), "Unknown")
    end)
end
