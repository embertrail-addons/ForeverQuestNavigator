local addonName = "ForeverQuestNavigator"
local testsPassed = 0

local function equal(actual, expected)
    assert(actual == expected, ("Expected %s, got %s"):format(tostring(expected), tostring(actual)))
end

local function near(actual, expected)
    assert(math.abs(actual - expected) < 0.000001, ("Expected about %s, got %s"):format(expected, actual))
end

local function test(name, run)
    run()
    testsPassed = testsPassed + 1
    print("PASS " .. name)
end

local function loadAddon(env, includeBootstrap)
    local addon = {}
    local interface
    for line in io.lines(addonName .. ".toc") do
        interface = interface or line:match("^## Interface: (%d+)$")
        if line:match("%.lua$") then
            local path = line:gsub("\\", "/")
            local chunk = assert(loadfile(path))
            if path ~= "Core/Bootstrap.lua" or includeBootstrap then
                setfenv(chunk, env)(addonName, addon)
            end
        end
    end
    equal(interface, "16001")
    return addon
end

local addon = loadAddon(getfenv(), false)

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

local function noOp() end

local function mockUI()
    local frames = {}
    local methods = {}
    for _, method in ipairs({
        "SetPoint", "SetClampedToScreen", "SetMovable", "SetBackdrop", "SetBackdropColor",
        "EnableMouse", "RegisterForDrag", "StartMoving", "StopMovingOrSizing",
        "ClearAllPoints", "SetJustifyH", "SetMaxLines", "SetAllPoints", "SetColorTexture", "SetBackdropBorderColor",
        "SetFontString", "SetFontObject", "SetNormalFontObject", "SetDisabledFontObject",
        "SetFrameStrata", "SetTexture", "SetTexCoord", "SetTextColor", "SetAtlas", "SetVertexColor",
        "SetHighlightFontObject",
        "RegisterForClicks", "EnableMouseWheel",
        "SetStartPoint", "SetThickness",
        "SetHighlightTexture",
        "SetMultiLine", "SetAutoFocus", "SetFocus", "HighlightText", "SetVerticalScroll",
        "SetMaxLetters", "ClearFocus",
    }) do
        methods[method] = noOp
    end

    function methods:RegisterEvent(event) self.events[event] = true end
    function methods:SetHitRectInsets(...) self.hitInsets = {...} end
    function methods:SetAttribute(key, value)
        self.attributes = self.attributes or {} self.attributes[key] = value
    end
    function methods:SetCooldown(start, duration) self.cooldownStart, self.cooldownDuration = start, duration end
    function methods:SetScript(script, callback) self.scripts[script] = callback end
    function methods:HookScript(script, callback)
        local previous = self.scripts[script]
        self.scripts[script] = function(...)
            if previous then previous(...) end
            callback(...)
        end
    end
    function methods:GetCenter() return 500, 400 end
    function methods:IsShown() return self.shown end
    methods.IsVisible = methods.IsShown
    function methods:Hide() self:SetShown(false) end
    function methods:Show() self:SetShown(true) end
    function methods:SetEnabled(enabled) self.enabled = enabled end
    function methods:SetChecked(checked) self.checked = checked end
    function methods:SetAlpha(alpha) self.alpha = alpha end
    function methods:SetFontString(label) self.fontString = label end
    function methods:GetFontString() return self.fontString end
    function methods:GetText() return self.text end
    function methods:GetFont() return "Fonts/FRIZQT__.TTF", 12, "" end
    function methods:SetFont(_, size) self.fontSize = size end
    function methods:IsTruncated() return self.truncated == true end
    function methods:StartMoving() self.startedMoving = (self.startedMoving or 0) + 1 end
    function methods:SetBackdropColor(_, _, _, alpha) self.backdropAlpha = alpha end
    function methods:SetColorTexture(_, _, _, alpha) self.colorAlpha = alpha end
    function methods:SetBackdropBorderColor(_, _, _, alpha) self.borderAlpha = alpha end
    function methods:IsMouseOver() return false end
    function methods:SetHeight(height) self.height = height end
    function methods:GetHeight() return self.height end
    function methods:SetSize(width, height) self.width, self.height = width, height end
    function methods:SetWidth(width) self.width = width end
    function methods:GetWidth() return self.width end
    function methods:SetParent(parent) self.parent = parent end
    function methods:SetScale(scale) self.scale = scale end
    function methods:GetEffectiveScale() return 0.5 end
    function methods:SetPoint(...)
        self.point = {...} self.points = self.points or {} self.points[self.point[1]] = self.point
    end
    function methods:ClearAllPoints() self.point, self.points = nil, {} end
    function methods:GetFrameLevel() return 1 end
    function methods:SetFrameLevel() end

    function methods:Click(mouseButton)
        assert(self.shown and self.enabled ~= false, "Cannot click a hidden or disabled control")
        self.scripts.OnClick(self, mouseButton or "LeftButton")
    end

    function methods:CreateTexture()
        local texture = setmetatable({parent = self}, { __index = methods })
        self.textures = self.textures or {}
        self.textures[#self.textures + 1] = texture
        return texture
    end

    function methods:CreateLine()
        local line = setmetatable({parent = self}, { __index = methods })
        self.lines[#self.lines + 1] = line
        return line
    end

    function methods:SetEndPoint(_, _, x, y)
        self.tipX, self.tipY = x, y
    end

    function methods:CreateFontString()
        local fontString = setmetatable({ shown = true, parent = self }, { __index = methods })
        self.labels[#self.labels + 1] = fontString
        return fontString
    end

    function methods:SetText(value) self.text = value end
    function methods:SetScrollChild(child) self.child = child end
    function methods:GetStringHeight()
        if not self.text or self.text == "" then return 0 end
        local _, lineBreaks = self.text:gsub("\n", "")
        return (self.fontSize or 12) * (1 + lineBreaks)
    end
    function methods:GetStringWidth()
        return #(self.text or "") * (self.fontSize or 12) * 0.5
    end

    function methods:SetShown(shown)
        if self.shown ~= shown then
            self.shown = shown
            local callback = self.scripts and self.scripts[shown and "OnShow" or "OnHide"]
            if callback then callback(self) end
        end
    end

    local function createFrame(_, _, parent, template)
        local frame = setmetatable({ events = {}, scripts = {}, labels = {}, lines = {}, shown = true }, { __index = methods })
        frame.parent = parent
        frame.template = template
        frames[#frames + 1] = frame
        return frame
    end
    local function createFont()
        return setmetatable({}, { __index = methods })
    end
    return frames, createFrame, createFont
end

assert(loadfile("tests/navigator_ui.lua"))()(test, equal, near, mockUI, loadAddon)

test("Area groups expand into individual quests while single targets remain directly clickable", function()
    local frames, createFrame, createFont = mockUI()
    local env = setmetatable({ CreateFrame = createFrame, CreateFont = createFont,
        GetLocale = function() return "enUS" end, GameTooltip = { IsOwned = function() return false end } }, { __index = _G })
    local ui = loadAddon(env, false)
    local selected
    local settings = {}
    local area = ui.CreateAreaOverview({}, settings, { onLayout = noOp, openRouteStop = function(entry) selected = entry.quest.id end })
    local function entry(id) return { quest = { id = id, title = "Quest " .. id }, objectives = 1, yards = id * 10 } end
    area:SetData({ objectives = 3, turnIns = 0, entries = {}, groups = {
        { key = 1, place = "Camp", entries = { entry(1), entry(2) } },
        { key = 3, place = "Road", entries = { entry(3) } },
    } })
    area.header:Click()
    local group, single
    for _, frame in ipairs(frames) do
        if frame.group then group = frame end
        if frame.entry and frame.entry.quest.id == 3 then single = frame end
    end
    assert(group and group.text:find("2 quest targets", 1, true))
    single:Click()
    equal(selected, 3)
    group:Click()
    equal(settings.targetGroupsExpanded[1], true)
    local child
    for _, frame in ipairs(frames) do
        if frame.entry and frame.entry.quest.id == 2 then child = frame end
    end
    assert(child and child:IsShown())
    child:Click()
    equal(selected, 2)
end)

test("Target marks list kill targets with skull and quest NPCs with star, shown quest first", function()
    local frames, createFrame, createFont = mockUI()
    local env = setmetatable({ CreateFrame = createFrame, CreateFont = createFont, UIParent = {},
        GetLocale = function() return "enUS" end }, { __index = _G })
    local ui = loadAddon(env, false)
    local Marks = ui.TargetMarks
    equal(Marks.KillName("Kobold Vermin slain: 3/10"), "Kobold Vermin")
    equal(Marks.KillName("Koboldungeziefer getötet: 0/10"), "Koboldungeziefer")
    equal(Marks.KillName("Gold Dust: 1/10"), nil)
    -- Only the quest the navigator shows is listed, never targets of other quests or offers.
    local quests = {{id = 1, title = "Wolves"}, {id = 2, title = "Report", readyToTurnIn = true}, {id = 3, title = "Kobolds"}}
    local function Collect(shownID)
        local result, names = Marks.Collect({quests = quests, shownID = shownID,
            killers = function(id) return id == 1 and {"Wolf", "Wolf", "Young Wolf"} or nil end,
            objectives = function(id) return id == 3 and {{type = "monster", text = "Kobold slain: 1/8"},
                {type = "monster", text = "Done slain: 8/8", finished = true}} or nil end,
            finisher = function(id) return id == 2 and "Marshal" or nil end,
        }), {}
        for index, entry in ipairs(result) do names[index] = entry.name .. "/" .. entry.icon end
        return table.concat(names, ","), result
    end
    equal(Collect(3), "Kobold/8")
    equal(Collect(1), "Wolf/8,Young Wolf/8")
    local turnIn, turnInEntries = Collect(2)
    equal(turnIn, "Marshal/1") equal(turnInEntries[1].kind, "turnIn")
    equal(Collect(nil), "")
    equal(Marks.Macro("Wolf"), "/cleartarget\n/targetexact Wolf")
    -- Every mob that drops the quest item is offered, each labelled with the item.
    local loot = Marks.Collect({quests = {{id = 4, title = "Pelts"}}, shownID = 4,
        killers = function() return {{name = "Wolf", item = "Pelt"}, {name = "Bear", item = "Pelt"}, {name = "Boar", item = "Pelt"}} end})
    equal(#loot, 3) equal(loot[2].name, "Bear") equal(loot[2].kind, "loot") equal(loot[3].item, "Pelt") equal(loot[3].icon, 8)

    local list = {{name = "Kobold", icon = 8, kind = "kill", questID = 3}, turnInEntries[1]}
    env.InCombatLockdown = function() return false end
    local window = ui.CreateTargetMarkWindow({}, function() return list end)
    equal(window.closeButton, nil, "only the settings switch the window off")
    window:SetEnabled(true)
    equal(window:IsShown(), true) equal(window.ticker:IsShown(), true)
    local row = window.rows[1]
    equal(row.template, "SecureActionButtonTemplate")
    -- Target by exact name and mark with /tm in the same secure macro (works where SetRaidTarget is restricted).
    equal(row.attributes.type, "macro") equal(row.attributes.macrotext, "/cleartarget\n/targetexact Kobold\n/tm [exists] 8")
    equal(window.rows[2].attributes.macrotext, "/cleartarget\n/targetexact Marshal\n/tm [exists] 1")
    equal(row:IsShown(), true) equal(window.rows[3]:IsShown(), false)
    local marked
    env.UnitExists = function() return true end
    env.UnitName = function() return "Kobold" end
    env.GetRaidTargetIndex = function() return marked end
    env.SetRaidTarget = function(_, icon) marked = icon end
    row.scripts.PostClick(row) equal(marked, nil, "the macro marks, not addon code")
    equal(window.status:IsShown(), false)
    window.rows[2].scripts.PostClick(window.rows[2])
    assert(window.status.text:find("Marshal", 1, true)) equal(window.heading:IsShown(), false)
    -- The target can arrive after the click; the target-changed event clears the note.
    env.UnitName = function() return "Marshal" end
    window.scripts.OnEvent(window, "PLAYER_TARGET_CHANGED")
    equal(window.status:IsShown(), false) equal(window.heading:IsShown(), true)

    -- Nameplates: every visible mob of the active quest gets the badge with progress, not only the target.
    local plates, names, raid = {}, {nameplate1 = "Kobold", nameplate2 = "Kobold", nameplate3 = "Rabbit", target = "Kobold"}, {}
    for unit in pairs(names) do plates[unit] = createFrame("Frame") end
    env.C_NamePlate = {GetNamePlateForUnit = function(unit) return plates[unit] end}
    env.UnitName = function(unit) return names[unit] end
    env.UnitIsDead = function(unit) return unit == "nameplate2" and names.dead end
    env.GetRaidTargetIndex = function(unit) return raid[unit] end
    env.SetRaidTarget = function(unit, icon) raid[unit] = icon end
    list = {{name = "Kobold", icon = 8, kind = "loot", item = "Candle", progress = "3/8", questID = 3}}
    local settings = {}
    local nameplates = ui.NameplateMarks
    nameplates.Start(function() return list end, settings)
    local driver = nameplates.driver
    for unit in pairs(names) do driver.scripts.OnEvent(driver, "NAME_PLATE_UNIT_ADDED", unit) end
    local function Badge(unit) for _, frame in ipairs(frames) do if frame.parent == plates[unit] then return frame end end end
    equal(Badge("nameplate1"):IsShown(), true) equal(Badge("nameplate2"):IsShown(), true) equal(Badge("nameplate3"), nil)
    equal(Badge("nameplate1").progress.text, "3/8")
    names.dead = true driver.scripts.OnEvent(driver, "UNIT_HEALTH", "nameplate2")
    equal(Badge("nameplate2"):IsShown(), false)
    nameplates.SetEnabled(false) equal(Badge("nameplate1"):IsShown(), false)
    nameplates.SetEnabled(true) equal(Badge("nameplate1"):IsShown(), true)
    -- No raid marks from addon code (forbidden on WoW Forever clients); a unit with a raid icon needs no badge.
    driver.scripts.OnEvent(driver, "PLAYER_TARGET_CHANGED") equal(raid.target, nil)
    raid.nameplate1 = 8 driver.scripts.OnEvent(driver, "RAID_TARGET_UPDATE") equal(Badge("nameplate1"):IsShown(), false)
    raid.nameplate1 = nil
    -- Inside instances names, GUIDs and flags can be secret: no badge, no kill counted, no error.
    local secret = setmetatable({}, {__index = function() error("secret indexed") end})
    env.issecretvalue = function(value) return value == secret end
    local realName, realDead = env.UnitName, env.UnitIsDead
    env.UnitName, env.UnitIsDead, env.UnitGUID, env.GetRaidTargetIndex = function() return secret end, function() return secret end, function() return secret end, function() return secret end
    driver.scripts.OnEvent(driver, "NAME_PLATE_UNIT_ADDED", "nameplate1") equal(Badge("nameplate1"):IsShown(), false)
    driver.scripts.OnEvent(driver, "UNIT_HEALTH", "nameplate1")
    env.GetNumLootItems, env.GetLootSourceInfo, env.UnitExists = function() return 1 end, function() return secret end, function() return true end
    driver.scripts.OnEvent(driver, "LOOT_OPENED")
    equal(#nameplates.UnitsFor({Kobold = true}), 0) equal(nameplates.VisibleAlive("Kobold"), 0)
    env.UnitName, env.UnitIsDead, env.UnitGUID, env.GetRaidTargetIndex, env.issecretvalue = realName, realDead, nil, function(unit) return raid[unit] end, nil
    env.GetNumLootItems, env.GetLootSourceInfo, env.UnitExists = nil, nil, nil
    driver.scripts.OnEvent(driver, "NAME_PLATE_UNIT_ADDED", "nameplate1") equal(Badge("nameplate1"):IsShown(), true)
    -- Key bindings: secure buttons target and mark the first quest mob or the turn-in NPC with /tm.
    nameplates.UpdateKeys({{name = "Kobold", icon = 8, kind = "kill"}, {name = "Marshal", icon = 1, kind = "turnIn"}})
    equal(nameplates.keys[nameplates.KEY_NEXT].attributes.macrotext, ui.TargetMarks.Macro("Kobold", 8))
    equal(nameplates.keys[nameplates.KEY_TURN_IN].attributes.macrotext, ui.TargetMarks.Macro("Marshal", 1))
    equal(nameplates.keys[nameplates.KEY_NEXT].template, "SecureActionButtonTemplate")
    -- The quest-mob key cycles through living nameplate units with a quest mob's name.
    assert(nameplates.keys[nameplates.KEY_NEXT].attributes["fqn-count"] >= 1)
    equal(nameplates.keys[nameplates.KEY_NEXT].attributes["fqn-name"], "Kobold")
    nameplates.UpdateKeys({})
    equal(nameplates.keys[nameplates.KEY_TURN_IN].attributes.macrotext, "")
    raid.nameplate1 = nil
    driver.scripts.OnEvent(driver, "NAME_PLATE_UNIT_REMOVED", "nameplate1") equal(Badge("nameplate1"):IsShown(), false)
    -- Loot reminder without the combat log (forbidden for addons on newer clients): a quest mob seen
    -- dying on a nameplate or as the target, not tagged by someone else, counts as a kill.
    local clock = 100
    env.GetTime = function() return clock end
    local dead, guids, tapDenied = {nameplate2 = true}, {}, {}
    for unit, info in pairs({nameplate4 = {"Kobold", "Creature-1"}, nameplate5 = {"Rabbit", "Creature-2"},
        nameplate6 = {"Kobold", "Creature-3"}, nameplate7 = {"Kobold", "Creature-4"}, nameplate8 = {"Kobold", "Creature-9"}}) do
        names[unit], guids[unit], plates[unit] = info[1], info[2], createFrame("Frame")
        driver.scripts.OnEvent(driver, "NAME_PLATE_UNIT_ADDED", unit)
    end
    env.UnitIsDead = function(unit) return dead[unit] == true end
    env.UnitGUID = function(unit) return guids[unit] end
    env.UnitIsTapDenied = function(unit) return tapDenied[unit] == true end
    dead.nameplate4 = true driver.scripts.OnEvent(driver, "UNIT_HEALTH", "nameplate4")
    dead.nameplate5 = true driver.scripts.OnEvent(driver, "UNIT_HEALTH", "nameplate5") -- not a quest mob
    equal(nameplates.LootCount(), 1)
    driver.scripts.OnEvent(driver, "UNIT_HEALTH", "nameplate4") equal(nameplates.LootCount(), 1, "one death counts once")
    tapDenied.nameplate7, dead.nameplate7 = true, true
    driver.scripts.OnEvent(driver, "NAME_PLATE_UNIT_REMOVED", "nameplate7")
    equal(nameplates.LootCount(), 1, "mobs tagged by someone else do not count")
    env.GetNumLootItems = function() return 1 end env.GetLootSourceInfo = function() return "Creature-1" end
    driver.scripts.OnEvent(driver, "LOOT_OPENED") equal(nameplates.LootCount(), 0)
    dead.nameplate6 = true driver.scripts.OnEvent(driver, "NAME_PLATE_UNIT_REMOVED", "nameplate6")
    equal(nameplates.LootCount(), 1, "a death is noticed when the plate goes away")
    clock = clock + 200 equal(nameplates.LootCount(), 0, "old corpses are forgotten")
    -- Respawn: with no living Kobold in sight, the estimate is shown.
    driver.scripts.OnEvent(driver, "NAME_PLATE_UNIT_REMOVED", "target")
    clock = 1000
    dead.nameplate8 = true driver.scripts.OnEvent(driver, "UNIT_HEALTH", "nameplate8")
    clock = 1100 equal(nameplates.RespawnText("Kobold"), ui.L.RespawnIn:format(4))
    dead.nameplate2 = false equal(nameplates.RespawnText("Kobold"), nil, "a living one in sight needs no estimate")
    -- Group members' quest mobs: faded skull with the member's name.
    nameplates.Set(list, {Rabbit = "Anna"})
    equal(Badge("nameplate3"):IsShown(), true) equal(Badge("nameplate3").progress.text, "Anna")
    env.GetTime = nil

    -- Mark window: quest item on top, progress in rows, loot line at the bottom.
    local extra = {item = {id = 77, name = "Torch", count = 2, texture = 1}, loot = 2}
    local itemSettings = {}
    local itemWindow = ui.CreateTargetMarkWindow(itemSettings, function() return list, extra end)
    itemWindow:SetEnabled(true)
    -- Hidden together with all windows from the minimap icon.
    itemSettings.displayMode = "off" itemWindow:Refresh() equal(itemWindow:IsShown(), false)
    itemSettings.displayMode = "full" itemWindow:Refresh() equal(itemWindow:IsShown(), true)
    -- Background follows the navigator opacity.
    itemSettings.opacityPercent = 30 itemWindow:UpdateOpacity() near(itemWindow.backdropAlpha, .3)
    equal(itemWindow.itemButton.attributes.type, "item") equal(itemWindow.itemButton.attributes.item, "item:77")
    equal(itemWindow.itemButton.label.text, "Torch ×2")
    equal(itemWindow.divider:IsShown(), true, "a line separates the item from the targets")
    assert(itemWindow.rows[1].label.text:find("3/8", 1, true))
    -- Rows cycle through the living mobs of that name shown on nameplates.
    equal(itemWindow.rows[1].attributes["fqn-unit1"], "nameplate2") equal(itemWindow.rows[1].attributes["fqn-icon"], 8)
    assert(itemWindow.loot:IsShown()) assert(itemWindow.loot.text:find("2", 1, true))
    -- Without mobs to mark the item stays in the navigator only.
    list = {} extra = {item = {id = 77, name = "Torch", count = 1}}
    itemWindow:Refresh() equal(itemWindow:IsShown(), false, "an item alone does not open the window")
    list = {{name = "Marshal", icon = 1, kind = "turnIn", questID = 2}}
    itemWindow:Refresh() equal(itemWindow:IsShown(), true) equal(itemWindow.itemButton:IsShown(), false, "no item next to a turn-in NPC")
    equal(itemWindow.divider:IsShown(), false, "no line without an item")
    extra = {} list = {} itemWindow:Refresh() equal(itemWindow:IsShown(), false) equal(itemWindow.itemButton.attributes.type, nil)

    -- Instances: quests listed under the dungeon heading, and the next turn-in after leaving.
    local Instance, L = ui.InstanceQuests, ui.L
    local quests = {{id = 1, title = "Into the Mines", header = "The Deadmines"}, {id = 2, title = "Wolves", header = "Elwynn Forest"},
        {id = 3, title = "Red Silk", header = "the deadmines "}}
    assert(Instance.Summary(quests, "The Deadmines", L):find("2", 1, true))
    equal(Instance.Summary(quests, "Ragefire Chasm", L), nil)
    local state = {}
    equal(Instance.Transition(state, true, "The Deadmines"), "enter")
    equal(Instance.Transition(state, true, "The Deadmines"), nil)
    equal(Instance.Transition(state, false, nil), "leave")
    equal(Instance.Transition(state, false, nil), nil)
    equal(Instance.NextTurnIn({{id = 5, title = "Wolves"}, {id = 6, title = "Report", readyToTurnIn = true}}, {[6] = {yards = 120.4}}, L),
        L.InstanceLeftTurnIn:format("Report", 120))
    equal(Instance.NextTurnIn({{id = 5, title = "Wolves"}}, {}, L), nil)
    local log = {{isHeader = true, title = "The Deadmines"}, {questID = 11, title = "Oh Brother"},
        {isHeader = true, title = "Westfall"}, {questID = 12, title = "Harvest"}}
    local read = ui.QuestLog.Read({GetNumQuestLogEntries = function() return #log, 2 end, GetInfo = function(index) return log[index] end,
        IsOnQuest = function() return true end, IsComplete = function() return false end})
    equal(read[1].header, "The Deadmines") equal(read[2].header, "Westfall")
    -- Secure buttons stay unchanged in combat and update afterwards.
    env.InCombatLockdown = function() return true end
    list = {{name = "Other", icon = 1, kind = "accept", questID = 5}}
    window:Refresh() equal(row.attributes.macrotext, "/cleartarget\n/targetexact Kobold\n/tm [exists] 8")
    env.InCombatLockdown = function() return false end
    window:Refresh() equal(row.attributes.macrotext, "/cleartarget\n/targetexact Other\n/tm [exists] 1") equal(window.rows[2]:IsShown(), false)
    -- Only there while the active quest has targets, and never inside instances.
    list = {} window:Refresh() equal(window:IsShown(), false) equal(window.ticker:IsShown(), true)
    list = {{name = "Other", icon = 1, kind = "turnIn", questID = 5}} window:Refresh() equal(window:IsShown(), true)
    env.IsInInstance = function() return true end
    window:Refresh() equal(window:IsShown(), false)
    env.IsInInstance = function() return false end
    window:Refresh() equal(window:IsShown(), true)
    window:SetEnabled(false) equal(window:IsShown(), false) equal(window.ticker:IsShown(), false)
end)

test("A mob that serves two quests shows both: kind and progress in window, nameplate and navigator", function()
    local frames, createFrame, createFont = mockUI()
    local env = setmetatable({ CreateFrame = createFrame, CreateFont = createFont, UIParent = {},
        GetLocale = function() return "enUS" end, InCombatLockdown = function() return false end }, { __index = _G })
    local ui = loadAddon(env, false)
    local Marks, L = ui.TargetMarks, ui.L
    -- Quest 1 kills murlocs (npc 50), quest 2 collects murloc eyes from the same murlocs.
    local quests = {{id = 1, title = "Murloc Hunt"}, {id = 2, title = "Murloc Eyes"}, {id = 3, title = "Wolves"}}
    local goals = {
        [1] = {{type = "monster", text = "Murloc slain: 4/10", numFulfilled = 4, numRequired = 10}},
        [2] = {{type = "item", text = "Murloc Eye: 3/8", numFulfilled = 3, numRequired = 8}},
        [3] = {{type = "monster", text = "Wolf slain: 1/5", numFulfilled = 1, numRequired = 5}},
    }
    local relations = {[1] = {{objectiveIndex = 1, npcID = 50}}, [2] = {{objectiveIndex = 1, npcID = 50}},
        [3] = {{objectiveIndex = 1, npcID = 60}}}
    local function Objectives(id) return goals[id] end
    local byNpc, byObjective = Marks.SharedDetails(relations, 1, quests, Objectives)
    equal(#byNpc[50], 1) equal(byNpc[50][1].kind, "loot") equal(byNpc[50][1].item, "Murloc Eye")
    equal(byNpc[50][1].progress, "3/8") equal(byNpc[60], nil)
    equal(Marks.SharedText(byObjective[1][1], L), "Murloc Eyes · Drop 3/8")

    local memory = {}
    local function Entries(shownID)
        local entries = shownID == 1 and #relations[1] > 0
            and {{name = "Murloc", icon = 8, kind = "kill", questID = 1, title = "Murloc Hunt", progress = "4/10", npcID = 50}} or {}
        return Marks.Annotate(entries, {relations = relations, shownID = shownID, quests = quests, objectives = Objectives,
            npcName = function(id) return id == 50 and "Murloc" or nil end, memory = memory, L = L})
    end
    local entries = Entries(1)
    equal(entries[1].also[1].title, "Murloc Eyes") equal(entries[1].alsoFor, "Murloc Eyes · Drop 3/8")

    -- Window: the kind on the mob row and a blue second line for the other quest.
    local list = entries
    local window = ui.CreateTargetMarkWindow({}, function() return list end)
    window:SetEnabled(true)
    local row = window.rows[1]
    assert(row.label.text:find("Kill", 1, true)) assert(row.label.text:find("4/10", 1, true))
    equal(row.also:IsShown(), true) equal(row.also.text, "» Murloc Eyes · Drop 3/8")
    assert(row.height > 16, "the row grows for the second line")

    -- Nameplate: both progress values, the other quest's in blue.
    equal(ui.NameplateMarks.ProgressText(entries[1]), "4/10 · |cff66ccff3/8|r")
    equal(ui.NameplateMarks.ProgressText({progress = "2/6"}), "2/6")

    -- Kills done: the murloc stays listed for the eyes, with only what is still open.
    relations[1] = {}
    goals[1][1].numFulfilled, goals[1][1].finished = 10, true
    entries = Entries(1)
    equal(#entries, 1) equal(entries[1].name, "Murloc") equal(entries[1].carried, true)
    equal(entries[1].kind, "loot") equal(entries[1].questID, 2) equal(entries[1].progress, nil)
    equal(entries[1].alsoFor, "Murloc Eyes · Drop 3/8")
    equal(ui.NameplateMarks.ProgressText(entries[1]), "|cff66ccff3/8|r")
    list = entries window:Refresh()
    equal(row.label.text, "Murloc") equal(row.also.text, "» Murloc Eyes · Drop 3/8")
    -- Another quest shown: nothing carried over from the murlocs.
    equal(#Entries(3), 0)
    equal(#Entries(1), 0, "the memory belongs to the quest that was shown")
    -- Eyes collected too: nothing left to carry.
    relations[1] = {{objectiveIndex = 1, npcID = 50}}
    Entries(1) relations[1] = {} relations[2] = {}
    equal(#Entries(1), 0)

    -- Navigator: the line under the objective says what the same mobs bring for the other quest.
    local open = {{type = "monster", text = "Murloc slain: 4/10", numFulfilled = 4, numRequired = 10}}
    local targets = ui.TrackerPresentation.Targets({id = 1}, open, nil, nil, {}, nil)
    local copy = ui.TrackerPresentation.Targets({id = 1}, open, nil, nil, {}, nil)
    copy[1].sharedText = L.SharedObjective:format("Murloc Eyes · Drop 3/8")
    equal(ui.TrackerPresentation.SameTargets(targets, copy), false, "a new shared line re-renders the objectives")
    equal(copy[1].sharedText, "Also: Murloc Eyes · Drop 3/8")
    env.GameTooltip = { SetOwner = noOp, SetText = noOp, AddLine = noOp, Show = noOp, Hide = noOp, IsOwned = function() return false end }
    local tracker = ui.CreateQuestTracker({ x = 0, y = 0, opacityPercent = 80 }, {}, "0.2.8")
    tracker:Render({ id = 1, title = "Murloc Hunt", level = 10 }, "", {}, {}, false, nil, nil, nil, nil, nil, nil, copy)
    local goalRow = tracker.goalRows[1]
    equal(goalRow.shared:IsShown(), true) equal(goalRow.shared.text, "Also: Murloc Eyes · Drop 3/8")
    tracker:Render({ id = 1, title = "Murloc Hunt", level = 10 }, "", {}, {}, false, nil, nil, nil, nil, nil, nil, targets)
    equal(goalRow.shared:IsShown(), false)
end)

test("Next up page lists ready, log and nearby quests with a detail panel built from the design kit", function()
    local frames, createFrame, createFont = mockUI()
    local env = setmetatable({ CreateFrame = createFrame, CreateFont = createFont, UIParent = {},
        GetLocale = function() return "enUS" end, InCombatLockdown = function() return false end }, { __index = _G })
    local ui = loadAddon(env, false)
    local L, NextUp = ui.L, ui.NextUp
    -- Theme: one accent colour per palette, plus a raised surface for selections and tiles.
    local r, g, b = ui.UI.Theme.Color("accent")
    assert(r > .9 and g > .5 and b < .3, "graphite accent is ember")
    local goals = {
        [10] = {{text = "Murloc slain: 4/10", type = "monster", numFulfilled = 4, numRequired = 10},
                {text = "Murloc Eye: 8/8", type = "item", numFulfilled = 8, numRequired = 8, finished = true}},
        [11] = {{text = "Report", finished = true}},
        [12] = {{text = "Wolf slain: 0/5", type = "monster", numFulfilled = 0, numRequired = 5}},
    }
    local input = {
        quests = {{id = 10, title = "Murloc Hunt", level = 12}, {id = 11, title = "Report", level = 11, readyToTurnIn = true},
            {id = 10, title = "Murloc Hunt", level = 12}, {id = 12, title = "Wolves", level = 14, failed = true}},
        activeID = 10, measurements = {[10] = {yards = 140}, [11] = {yards = 1500}},
        offers = {{id = 20, title = "Clam Bait", level = 13, yards = 300, xp = 1300}, {id = 11, title = "Report"}},
        objectives = function(id) return goals[id] end,
        difficulty = function(quest) return quest.level >= 14 and "orange" or "green" end,
        xp = function(quest) return quest.id == 10 and 2650 or nil end,
        shared = function(id) return id == 10 and {"Murloc Eyes · Drop 3/8"} or nil end,
        why = function(entry) return "Why " .. entry.title end,
    }
    local sections = NextUp.Build(input)
    equal(#sections, 3)
    equal(sections[1].title, L.NextUpReady) equal(sections[1].entries[1].chip, "1.5k yd", "ready rows show the distance; the section names the state")
    equal(sections[1].entries[1].chipRole, "success")
    equal(sections[2].title, L.NextUpLog) equal(#sections[2].entries, 2, "duplicates appear once")
    local hunt = sections[2].entries[1]
    equal(hunt.chip, "4/10") equal(hunt.goals, "1/2") equal(hunt.active, true) equal(hunt.xp, 2650) equal(hunt.yards, 140)
    equal(hunt.shared[1], "Murloc Eyes · Drop 3/8")
    equal(sections[2].entries[2].chip, L.NextUpFailed)
    equal(sections[3].title, L.NextUpOffers) equal(#sections[3].entries, 1, "an offer already in the log is left out")
    equal(sections[3].entries[1].chip, L.QuestXPReward:format(1300))
    equal(NextUp.Pick(sections, nil, 10).id, 10)
    equal(NextUp.Pick(sections, 20, 10).id, 20)
    equal(NextUp.Pick(sections, 99, nil).id, 11)
    equal(#NextUp.Lines(sections), 7)
    equal(#NextUp.Build({}), 0)

    local calls = {}
    local page = ui.ShowNextUp(function() return input end, {
        guide = function(id) calls[#calls + 1] = "guide:" .. id end,
        map = function(id) calls[#calls + 1] = "map:" .. id end,
        offerMap = function(id) calls[#calls + 1] = "offer:" .. id end})
    equal(page:IsShown(), true)
    equal(page.current:IsShown(), true) equal(page.current.label.text, L.NextUpActive:format("Murloc Hunt"))
    equal(page.current.distance.text, "140 yd")
    -- Section caption, then rows; the shown quest is selected by default.
    equal(page.slots[1].section:IsShown(), true) equal(page.slots[1].row:IsShown(), false)
    equal(page.slots[1].section.label.text, L.NextUpReady .. "  ·  1")
    equal(page.slots[2].row.label.text, "Report") equal(page.slots[2].row.chip.label.text, "1.5k yd")
    local huntRow = page.slots[4].row
    equal(huntRow.label.text, "Murloc Hunt") equal(huntRow.selected:IsShown(), true) equal(huntRow.bar:IsShown(), true)
    equal(page.detail.title.text, "Murloc Hunt")
    equal(page.tiles[1].value.text, "2650") equal(page.tiles[2].value.text, "140 yd") equal(page.tiles[3].value.text, "1/2")
    equal(page.detail.reason.text, "· Why Murloc Hunt") equal(page.whyHover.text, "Why Murloc Hunt")
    equal(page.detail.shared.text, L.NextUpShared:format("Murloc Eyes · Drop 3/8"))
    equal(page.detail.guide:IsShown(), true) equal(page.detail.guide.primary, true)
    page.detail.guide.scripts.OnClick(page.detail.guide)
    page.detail.map.scripts.OnClick(page.detail.map)
    -- An offer: no guide button, the map shows its quest giver.
    local offerRow = page.slots[7].row
    equal(offerRow.label.text, "Clam Bait")
    offerRow.scripts.OnClick(offerRow, "LeftButton")
    equal(page.detail.title.text, "Clam Bait") equal(page.detail.guide:IsShown(), false)
    equal(page.detail.map.text, L.NextUpShowPickup) equal(page.tiles[2].value.text, "300 yd")
    page.detail.map.scripts.OnClick(page.detail.map)
    huntRow.scripts.OnClick(huntRow, "RightButton")
    equal(table.concat(calls, ","), "guide:10,map:10,offer:20,map:10")
    -- Long lists scroll with the mouse wheel and say which part is shown.
    for id = 100, 130 do input.quests[#input.quests + 1] = {id = id, title = "Quest " .. id, level = 10} end
    page:Refresh()
    assert(page.count.text:find("of", 1, true) or page.count.text ~= "", "the count shows while the list scrolls")
    page.scripts.OnMouseWheel(page, -1)
    equal(page.offset, 1)
    -- Nothing to show: a short invitation instead of an empty list.
    input.quests, input.offers, input.activeID = {}, {}, nil
    page:Refresh()
    equal(page.empty:IsShown(), true) equal(page.current:IsShown(), false) equal(page.select:IsShown(), true)
end)

test("Every window uses the design kit: framed buttons, tiles, sections and accent version numbers", function()
    local frames, createFrame, createFont = mockUI()
    local env = setmetatable({ CreateFrame = createFrame, CreateFont = createFont, UIParent = {},
        GameTooltip = { SetOwner = noOp, SetText = noOp, AddLine = noOp, Show = noOp, Hide = noOp, IsOwned = function() return false end },
        GetLocale = function() return "enUS" end, InCombatLockdown = function() return false end }, { __index = _G })
    local ui = loadAddon(env, false)
    local L = ui.L
    -- Window buttons: secondary style with a hairline frame; primary buttons add the accent.
    local window = ui.UI.CreateWindow(300, 200, "Test", {hub = false})
    local button = ui.UI.CreateWindowButton(window, "Secondary", 120, function() end)
    equal(#button.outline, 4)
    local primary = ui.UI.Kit.Button(window, "Primary", 120, function() end, "primary")
    equal(primary.primary, true) equal(#primary.outline, 4, "the frame is reused, not doubled")
    -- Chips size to their text and hide when empty.
    local chip = ui.UI.Kit.Chip(window)
    chip:Set("Ready", "success") equal(chip:IsShown(), true) equal(chip.label.text, "Ready")
    chip:Set(nil) equal(chip:IsShown(), false)
    -- Session overview: key numbers as tiles, sections with counts.
    local session = {data = {xp = 150, completed = 2, questXP = 120, levels = 1, unknownRewards = 0,
        recent = {{id = 1, title = "Wolves", xp = 100}, {id = 2, title = "Bears"}}}, Elapsed = function() return 3725 end,
        Describe = function() return "summary" end}
    ui.ShowSessionDashboard(function() return session end, function() return 0 end)
    local dashboard
    for _, frame in ipairs(frames) do if frame.tiles and frame.cards then dashboard = frame end end
    equal(#dashboard.tiles, 6) equal(dashboard.tiles[1].caption.text, L.StatTime)
    equal(dashboard.cards[1].text, "01:02:05") equal(dashboard.cards[2].text, "150")
    equal(dashboard.recentSection.label.text, L.SessionRecent .. "  ·  2")
    equal(dashboard.rows[1].reward.text, L.SessionReward:format(100)) equal(dashboard.rows[2].reward.text, L.UnknownXP)
    -- What's new: version numbers in the accent colour.
    local notes = ui.ShowReleaseNotes({showUpdateNotes = true}, "0.2.8")
    assert(notes.text.text:find("|cff%x%x%x%x%x%x0%.2%.8|r"), "the version line is coloured")
    assert(notes.text.text:find("Forever Quest Navigator 0.2.8", 1, true))
end)

test("Polish: notice cards, search, row icons and progress, mini map, rewards, keys, level bar and swatches", function()
    local frames, createFrame, createFont = mockUI()
    local messages = {}
    local env = setmetatable({ CreateFrame = createFrame, CreateFont = createFont, UIParent = {},
        GameTooltip = { SetOwner = noOp, SetText = noOp, AddLine = noOp, Show = noOp, Hide = noOp, IsOwned = function() return false end },
        GetLocale = function() return "enUS" end, InCombatLockdown = function() return false end,
        print = function(text) messages[#messages + 1] = text end }, { __index = _G })
    local ui = loadAddon(env, false)
    local L = ui.L
    -- Notice cards: newest on top, at most three, chat when switched off.
    local first = ui.Notice("First", "success")
    equal(first:IsShown(), true) equal(first.text.text, "First")
    ui.Notice("Second") ui.Notice("Third") ui.Notice("Fourth")
    equal(#ui.UI.Toasts, 3) equal(ui.UI.Toasts[1].text.text, "Fourth")
    local card = ui.UI.Toasts[1]
    card.scripts.OnUpdate(card, 8) equal(card:IsShown(), false) equal(#ui.UI.Toasts, 2)
    ui.SettingsController.settings = {toastNotices = false}
    ui.Notice("To chat") equal(messages[#messages], "FQN | To chat")
    ui.SettingsController.settings = nil
    -- Quest data: icons for accept / turn in, a progress fraction for open quests.
    local goals = {[1] = {{text = "Wolf slain: 3/6", type = "monster", numFulfilled = 3, numRequired = 6},
        {text = "Pelt: 0/2", type = "item", numFulfilled = 0, numRequired = 2}}}
    local input = {quests = {{id = 1, title = "Wolves", level = 10}, {id = 2, title = "Report", level = 10, readyToTurnIn = true}},
        offers = {{id = 3, title = "Wolf Pelts", level = 11, yards = 200, marker = {mapID = 5, x = .2, y = .3}}},
        activeID = 1, objectives = function(id) return goals[id] end,
        target = function(entry) return {mapID = 5, x = .5, y = .25} end,
        player = function() return {x = .25, y = .75} end,
        item = function(entry) return entry.id == 1 and {texture = 123, name = "Torch", itemID = 77} or nil end,
        rewards = function(entry) return entry.id == 1 and {{texture = 456, itemID = 88, name = "Boots"}, {name = "Gloves"}} or {} end}
    local sections = ui.NextUp.Build(input)
    equal(sections[1].entries[1].icon, ui.NextUp.ICON_TURN_IN) equal(sections[3].entries[1].icon, ui.NextUp.ICON_ACCEPT)
    equal(sections[2].entries[1].fraction, 3 / 8) equal(sections[1].entries[1].fraction, nil)
    -- Mini map from the zone's map art, with target, player and the line between them.
    env.C_Map = {GetMapArtLayers = function() return {{layerWidth = 1002, layerHeight = 668, tileWidth = 256, tileHeight = 256}} end,
        GetMapArtLayerTextures = function() local list = {} for index = 1, 12 do list[index] = 1000 + index end return list end}
    local page = ui.ShowNextUp(function() return input end, {}, nil)
    equal(page.map:IsShown(), true) equal(#page.map.tiles, 12) equal(page.map.tiles[12]:IsShown(), true)
    equal(page.map.target:IsShown(), true) equal(page.map.player:IsShown(), true)
    equal(page.item:IsShown(), true) equal(page.itemLabel.text, L.QuestItemAction .. ": Torch")
    equal(page.rewards[1]:IsShown(), true) equal(page.rewards[2]:IsShown(), true) equal(page.rewards[3]:IsShown(), false)
    equal(page.rewards[1].info.itemID, 88)
    local wolves = page.slots[4].row
    equal(wolves.label.text, "Wolves") equal(wolves.track:IsShown(), true) equal(wolves.progress:IsShown(), true)
    equal(page.slots[2].row.icon:IsShown(), true)
    -- Without map art the map stays hidden.
    env.C_Map = nil page:Refresh() equal(page.map:IsShown(), false)
    -- Keys: down moves the selection, enter guides there.
    local guided
    page.actions = {guide = function(id) guided = id end}
    page.selectedID = 2 page:Refresh()
    equal(page:HandleKey("DOWN"), true) equal(page.shownEntry.id, 1)
    equal(page:HandleKey("ENTER"), true) equal(guided, 1)
    equal(page:HandleKey("W"), false, "other keys go to the game")
    -- Search: quests, commands and settings in one list.
    ui.Commands.Register({key = "wolfmode", label = "QuestFinder", run = function() end})
    local results = ui.SearchResults("wol", {quests = function() return sections end,
        commands = function() return ui.Commands.Visible(false) end,
        settings = function() return {{key = "x", name = "Wolf colours", section = "Appearance"}} end})
    equal(results[1].title, L.SearchQuests) equal(#results[1].entries, 2)
    equal(results[2].title, L.SearchCommands) equal(results[2].entries[1].chip, "/fqn wolfmode")
    equal(results[3].title, L.SearchSettingsSection)
    equal(#ui.SearchResults("w", {}), 0, "one letter is not searched")
    local opened
    local search = ui.ShowSearch("wol", {quests = function() return sections end}, {quest = function(entry) opened = entry.id end})
    equal(search.summary.text, L.SearchFound:format(2, "wol"))
    search.slots[2].row.scripts.OnClick(search.slots[2].row) equal(opened, 1)
    -- Level bar and theme swatches.
    env.UnitLevel, env.UnitXP, env.UnitXPMax = function() return 31 end, function() return 620 end, function() return 1000 end
    local bar = ui.UI.Kit.LevelBar(page, 100)
    bar:Update() equal(bar.label.text, L.LevelProgress:format(31, 62)) equal(bar.fill.width, 62)
    env.UnitXPMax = function() return 0 end bar:Update() equal(bar:IsShown(), false)
    local swatch = ui.UI.Theme.Swatch("graphite")
    equal(select(2, swatch:gsub("|T", "")), 2) equal(ui.UI.Theme.Swatch("nothing"), "")
    -- Window size: 70-130 %, Ctrl + mouse wheel steps of 10 %.
    local hubSettings = {hubScale = 120}
    ui.UI.ToolHub.Configure({}, {settings = hubSettings})
    equal(ui.UI.ToolHub.Scale(), 1.2)
    ui.UI.ToolHub.StepScale(1) equal(hubSettings.hubScale, 130) ui.UI.ToolHub.StepScale(1) equal(hubSettings.hubScale, 130)
    ui.UI.ToolHub.StepScale(-1) equal(hubSettings.hubScale, 120)
end)

test("Zone atlas: availability, chains, level plan, finished zones, givers and the zone page", function()
    local frames, createFrame, createFont = mockUI()
    local env = setmetatable({ CreateFrame = createFrame, CreateFont = createFont, UIParent = {},
        GameTooltip = { SetOwner = noOp, SetText = noOp, AddLine = noOp, Show = noOp, Hide = noOp, IsOwned = function() return false end },
        GetLocale = function() return "enUS" end, InCombatLockdown = function() return false end }, { __index = _G })
    local ui = loadAddon(env, false)
    local Atlas, L = ui.ZoneAtlas, ui.L
    -- Two zones: Elwynn (level 5-10, a 3-step chain) and Westfall (15-20); one dungeon.
    local quests = {
        [1] = {name = "Wolves", questLevel = 6, requiredLevel = 4, nextQuestInChain = 2},
        [2] = {name = "More wolves", questLevel = 7, requiredLevel = 5, nextQuestInChain = 3},
        [3] = {name = "Wolf king", questLevel = 9, requiredLevel = 6},
        [4] = {name = "Kobolds", questLevel = 8, requiredLevel = 5, startedBy = {{40}}},
        [5] = {name = "Candles", questLevel = 11, requiredLevel = 9},
        [6] = {name = "Harvest", questLevel = 16, requiredLevel = 14},
        [7] = {name = "Murlocs", questLevel = 17, requiredLevel = 15},
        [8] = {name = "Gnolls", questLevel = 18, requiredLevel = 15},
        [9] = {name = "Deadmines", questLevel = 20, requiredLevel = 16},
    }
    local done, doable, log = {[1] = true}, {[2] = true, [4] = true, [6] = true, [7] = true, [8] = true}, {[5] = true}
    local source = {
        zones = function() return {[1] = {[12] = "Elwynn Forest", [40] = "Westfall"}, [9] = {[1581] = "The Deadmines"}} end,
        quests = function(area) return ({[12] = {[1] = true, [2] = true, [3] = true, [4] = true, [5] = true},
            [40] = {[6] = true, [7] = true, [8] = true}, [1581] = {[9] = true}})[area] end,
        field = function(id, name) return quests[id] and quests[id][name] end,
        doable = function(id) return doable[id] == true end,
        completed = function(id) return done[id] == true end,
        npc = function(id, name) return id == 40 and name == "spawns" and {[12] = {{42, 65}}} or nil end,
        uiMap = function(area) return ({[12] = 1429, [40] = 1436})[area] end,
        continent = function(category) return category == 9 and "Dungeons" or "Eastern Kingdoms" end,
        dungeon = function(area) return area == 1581 end,
    }
    local elwynn = Atlas.Zone(source, 12, "Elwynn Forest", 1, 8, log)
    equal(elwynn.total, 5) equal(elwynn.completed, 1) equal(elwynn.inLog, 1) equal(#elwynn.available, 2)
    equal(elwynn.fitting, 2) equal(elwynn.minLevel, 6) equal(elwynn.maxLevel, 11) equal(elwynn.mapID, 1429)
    equal(elwynn.soon, 0, "the wolf king needs the previous step, not a level")
    equal(#elwynn.chains, 1) equal(elwynn.chains[1].title, "Wolves") equal(#elwynn.chains[1].steps, 3)
    equal(elwynn.chains[1].done, 1) equal(elwynn.chains[1].nextID, 2)
    -- Givers: NPC spawns inside the zone as map points.
    local givers = Atlas.Givers(source, elwynn, 5)
    equal(#givers, 1) equal(givers[1].questID, 4) equal(givers[1].mapID, 1429) near(givers[1].x, .42) near(givers[1].y, .65)
    -- Build through the runner in steps (one zone per step).
    local finished = {}
    local atlasLevel = 8
    local runner = Atlas.Runner(function() return source, atlasLevel, log end, function(zones, previous)
        for _, zone in ipairs(Atlas.Finished(previous, zones)) do finished[#finished + 1] = zone.name end
    end)
    local steps = 0
    while runner.dirty or runner:Busy() do runner:Step(1) steps = steps + 1 assert(steps < 20) end
    assert(steps > 1, "the build is split into steps")
    equal(#runner.zones, 3)
    local fit = Atlas.Filter(runner.zones, "fit", 8)
    equal(#fit, 1) equal(fit[1].name, "Elwynn Forest")
    equal(#Atlas.Filter(runner.zones, "open", 8), 2) equal(#Atlas.Filter(runner.zones, "all", 8), 2)
    equal(Atlas.Filter(runner.zones, "dungeons", 8)[1].name, "The Deadmines")
    equal(Atlas.Difficulty(fit[1], 8), "green") equal(Atlas.Difficulty(Atlas.Filter(runner.zones, "all", 8)[2], 8), "red")
    -- Level plan from 13 to 18: Westfall has three fitting quests.
    local plan = Atlas.LevelPlan(runner.zones, 13, 18, 4)
    equal(#plan, 1) equal(plan[1].zone.name, "Westfall") equal(plan[1].count, 3)
    equal(#Atlas.LevelPlan(runner.zones, 13, 13, 4), 0)
    -- Finishing every available quest of a zone gives one "zone done" notice.
    done[2], done[4], done[5], doable[2], doable[4], log[5] = true, true, true, nil, nil, nil
    atlasLevel = 13 runner:Invalidate()
    while runner.dirty or runner:Busy() do runner:Step(1) end
    equal(table.concat(finished, ","), "Elwynn Forest")

    -- Zone page.
    local calls = {}
    local page = ui.ShowAtlas(function() return {zones = runner.zones, level = 13, maxLevel = 60} end,
        {guide = function(zone) calls[#calls + 1] = "guide:" .. zone.name end,
         giver = function(zone, id) calls[#calls + 1] = "giver:" .. id end,
         map = function(zone) calls[#calls + 1] = "map:" .. zone.name end})
    equal(page.filter, "fit") equal(page.plan:IsShown(), true)
    assert(page.plan.label.text:find("Westfall (3)", 1, true))
    equal(page.slots[1].section.label.text, "Eastern Kingdoms  ·  1")
    local row = page.slots[2].row
    assert(row.label.text:find("Westfall", 1, true)) equal(row.chip.label.text, L.AtlasAvailableChip:format(3))
    equal(row.track:IsShown(), true, "completion is shown as a thin bar")
    equal(page.detail.title.text, "Westfall") equal(page.tiles[1].value.text, "1 / 3") equal(page.tiles[3].value.text, "0 / 3")
    equal(page.questRows[1]:IsShown(), true) equal(page.questRows[4]:IsShown(), false)
    page.questRows[1].scripts.OnClick(page.questRows[1])
    page.detail.guide.scripts.OnClick(page.detail.guide)
    page.detail.mapButton.scripts.OnClick(page.detail.mapButton)
    equal(table.concat(calls, ","), "giver:" .. page.questRows[1].data.id .. ",guide:Westfall,map:Westfall")
    -- Filters: "All" lists Elwynn too, ordered by level; dungeons have their own list.
    page.filters[3].scripts.OnClick(page.filters[3])
    equal(page.filter, "all") equal(page.slots[2].row.label.text:find("Elwynn", 1, true) ~= nil, true)
    page.filters[4].scripts.OnClick(page.filters[4])
    equal(page.detail.title.text, "The Deadmines") equal(page.plan:IsShown(), false)
    -- While building (or without Questie) the page says so.
    page.source = function() return {unavailable = true} end page:Refresh()
    equal(page.status.text, L.AtlasNeedsQuestie) equal(page.detail.title:IsShown(), false)
    page.source = function() return {} end page:Refresh() equal(page.status.text, L.AtlasBuilding)

    -- Adjustments: changes, feedback and access points in one list.
    local undone, removed
    local adjust = ui.ShowAdjustments({
        changes = function() return {{label = "Profile applied"}, {label = "Quest skipped"}} end,
        feedback = function() return {{id = 7, quest = {id = 7, title = "Bears"}, kind = "group", seconds = 60}} end,
        access = function() return {{questID = 9, index = 0, title = "Cave quest", name = "Back door", point = {}}} end,
    }, {undo = function() undone = true return true, "Quest skipped" end,
        removeAccess = function(entry) removed = entry.name end})
    equal(adjust.slots[1].section.label.text, L.AdjustChanges .. "  ·  2")
    equal(adjust.slots[2].row.label.text, "Quest skipped") equal(adjust.slots[2].row.chip.label.text, L.AdjustLatest)
    equal(adjust.slots[5].row.label.text, "Bears") equal(adjust.slots[7].row.chip.label.text, "Back door")
    adjust.undo.scripts.OnClick(adjust.undo) equal(undone, true) equal(adjust.status.text, L.UndoDone .. ": Quest skipped")
    adjust.slots[7].row.scripts.OnClick(adjust.slots[7].row, "RightButton") equal(removed, "Back door")
    adjust.sources = {} adjust:Refresh() equal(adjust.empty:IsShown(), true) equal(adjust.undo.enabled, false)
    -- Help in one page: overview, the latest notes and the commands.
    local commandsOpened
    ui.ShowUXHelp({commands = function() commandsOpened = true end})
    local help
    for _, frame in ipairs(frames) do if frame.newsSection then help = frame end end
    equal(help.newsSection.label.text, L.HelpNews:format(ui.ReleaseNotes.history[1].version))
    equal(help.news.text, ui.ReleaseNotes.history[1].en)
    help.commands.scripts.OnClick(help.commands) equal(commandsOpened, true)
    -- Quest notes show in the "Next up" detail with a button to edit them.
    local noted
    local next = ui.ShowNextUp(function() return {quests = {{id = 3, title = "Kobolds", level = 8}}, activeID = 3,
        note = function() return "Bring torches" end} end, {note = function(id) noted = id end})
    equal(next.detail.note.text, "Bring torches") equal(next.detail.noteButton:IsShown(), true)
    next.detail.noteButton.scripts.OnClick(next.detail.noteButton) equal(noted, 3)
end)

test("Quest item cooldowns show on the icon: swipe and remaining time, also in combat", function()
    local frames, createFrame, createFont = mockUI()
    local now, combat = 100, false
    local env = setmetatable({ CreateFrame = createFrame, CreateFont = createFont, UIParent = {},
        GameTooltip = { SetOwner = noOp, SetText = noOp, AddLine = noOp, Show = noOp, Hide = noOp, IsOwned = function() return false end },
        GetLocale = function() return "enUS" end, InCombatLockdown = function() return combat end,
        GetTime = function() return now end }, { __index = _G })
    local ui = loadAddon(env, false)
    local Kit = ui.UI.Kit
    equal(Kit.FormatCooldown(12.2), "13") equal(Kit.FormatCooldown(61), "2m") equal(Kit.FormatCooldown(0), nil)
    -- Mark targets window: a quest-log item on a 30 s cooldown, 12 s left.
    env.GetQuestLogSpecialItemCooldown = function() return 82, 30, 1 end
    local hint = {id = 77, name = "Bait", count = 1, logIndex = 3, texture = 1}
    local list = {{name = "Murloc", icon = 8, kind = "kill", questID = 1}}
    local window = ui.CreateTargetMarkWindow({}, function() return list, {item = hint} end)
    window:SetEnabled(true)
    equal(window.itemButton:IsShown(), true)
    equal(window.itemCooldown.text:IsShown(), true) equal(window.itemCooldown.text.text, "12")
    -- In combat the secure rows stay as they are, but the time keeps counting down.
    combat, now = true, 105
    window.ticker.Refresh()
    equal(window.itemCooldown.text.text, "7")
    -- Ready again: no number.
    now = 120 window.ticker.Refresh()
    equal(window.itemCooldown.text:IsShown(), false)
    -- The global cooldown after a use only gets the swipe.
    env.GetQuestLogSpecialItemCooldown = function() return 119, 1.5, 1 end
    window.ticker.Refresh() equal(window.itemCooldown.text:IsShown(), false)
    -- Many mobs for one shared counter: "0/10" once in the header, not on every row.
    combat = false
    list = {{name = "Boar", icon = 8, kind = "loot", item = "Meat", progress = "0/10", questID = 5},
        {name = "Old boar", icon = 8, kind = "loot", item = "Meat", progress = "0/10", questID = 5}}
    window.ticker.Refresh()
    equal(window.heading.text, ui.L.TargetMarkTitle .. "  ·  0/10") equal(window.rows[1].label.text, "Boar")
    list[2].progress = "3/8" list[2].item = "Tusk" window.ticker.Refresh()
    equal(window.heading.text, ui.L.TargetMarkTitle) assert(window.rows[1].label.text:find("0/10", 1, true))
end)

test("Smart key, group section, sharing, chains, map badges, nearly-done zones and upgrades", function()
    local frames, createFrame, createFont = mockUI()
    local notices = {}
    local env = setmetatable({ CreateFrame = createFrame, CreateFont = createFont, UIParent = {},
        GameTooltip = { SetOwner = noOp, SetText = noOp, AddLine = noOp, Show = noOp, Hide = noOp, IsOwned = function() return false end },
        GetLocale = function() return "enUS" end, InCombatLockdown = function() return false end,
        print = function(text) notices[#notices + 1] = text end }, { __index = _G })
    local ui = loadAddon(env, false)
    local L = ui.L
    ui.SettingsController.settings = {toastNotices = false}
    -- Smart key: item first (unless cooling down), then marking mobs, then the turn-in NPC, else the map.
    local Smart = ui.SmartKey
    local mob, npc = {kind = "kill", name = "Boar"}, {kind = "turnIn", name = "Marshal"}
    equal(Smart.Choose({id = 1}, {mob}, 0), "item")
    equal(Smart.Choose({id = 1}, {mob}, 5), "mark")
    equal(Smart.Choose(nil, {npc}, 0), "turnIn")
    equal(Smart.Choose(nil, {}, 0), "map")
    -- Group members on a quest: own section first, names in the detail.
    local sections = ui.NextUp.Build({quests = {{id = 1, title = "Boars", level = 10}, {id = 2, title = "Wolves", level = 10}},
        mates = function(id) return id == 2 and "Ana 2/5" or nil end})
    equal(sections[1].title, L.NextUpGroup) equal(sections[1].entries[1].id, 2) equal(sections[1].entries[1].mates, "Ana 2/5")
    equal(sections[2].title, L.NextUpLog)
    -- Sharing: only in a group, with the game's share function.
    local pushed
    env.IsInGroup = function() return true end
    env.QuestLogPushQuest = function() pushed = true end
    env.C_QuestLog = {GetLogIndexForQuestID = function() return 4 end, GetTitleForQuestID = function() return "Wolves" end}
    equal(ui.QuestShare.Possible(), true)
    equal(ui.QuestShare.Share(2), true) equal(pushed, true)
    equal(notices[#notices], "FQN | " .. L.ShareQuestDone:format("Wolves"))
    env.IsInGroup = function() return false end
    equal(ui.QuestShare.Share(2), false) equal(notices[#notices], "FQN | " .. L.ShareQuestUnavailable)
    -- Zones: nearly done and all chains.
    local Atlas = ui.ZoneAtlas
    local chainA = {title = "Wolves", steps = {1, 2, 3}, done = 1}
    local chainB = {title = "Bears", steps = {4, 5}, done = 0}
    local before = {{id = 1, name = "Elwynn", available = {{}, {}, {}}, completed = 3, inLog = 0, chains = {chainA}},
        {id = 2, name = "Westfall", available = {{}}, completed = 0, inLog = 0, chains = {chainB}}}
    local after = {{id = 1, name = "Elwynn", available = {{}}, completed = 5, inLog = 1, chains = {chainA}}, before[2]}
    equal(Atlas.NearlyDone(before, after)[1].name, "Elwynn") equal(#Atlas.NearlyDone(after, after), 0)
    local chains = Atlas.AllChains(after)
    equal(chains[1].chain.title, "Wolves", "started chains first") equal(chains[2].chain.title, "Bears")
    local chainsPage = ui.ShowChains(function() return {zones = after, level = 10} end, {zone = function(zone) notices.zone = zone.name end})
    equal(chainsPage.slots[1].section.label.text, L.ChainsStarted .. "  ·  1")
    equal(chainsPage.slots[2].row.chip.label.text, L.AtlasChainStep:format(1, 3))
    chainsPage.slots[2].row.scripts.OnClick(chainsPage.slots[2].row) equal(notices.zone, "Elwynn")
    -- World map: the badge sits at the zone's centre on the continent map.
    env.C_Map = {GetMapRectOnMap = function() return .2, .4, .5, .7 end}
    local x, y = ui.AtlasMapLayer.Center(1429, 1415)
    near(x, .3) near(y, .6)
    env.C_Map = {GetMapRectOnMap = function() return .4, .2, .5, .7 end}
    equal(ui.AtlasMapLayer.Center(1429, 1415), nil, "an invalid rectangle gives no badge")
    -- Rewards: an upgrade marks the caption.
    local page = ui.ShowNextUp(function() return {quests = {{id = 3, title = "Kobolds", level = 8}}, activeID = 3,
        rewards = function() return {{name = "Boots", itemID = 9, upgrade = true}} end} end, {})
    assert(page.rewardCaption.text:find(L.RewardUpgrade, 1, true))
end)

test("Arrival time, bag and hearth hints, leftover items, today's forecast, mates, map badges, accents and minimap status", function()
    local frames, createFrame, createFont = mockUI()
    local env = setmetatable({ CreateFrame = createFrame, CreateFont = createFont, UIParent = {},
        GetLocale = function() return "enUS" end, InCombatLockdown = function() return false end }, { __index = _G })
    local ui = loadAddon(env, false)
    local L, Comfort = ui.L, ui.Comfort
    -- Arrival time: learned pace (yards per minute), a faster mount speed wins; under a minute stays quiet.
    equal(Comfort.Seconds(600, 300, 0), 120)
    equal(Comfort.Seconds(600, 300, 14), 600 / 14, "riding beats the learned walking pace")
    equal(Comfort.Seconds(600, nil, nil), nil)
    -- Secret values from the client are ignored, never compared (comparing them taints FQN).
    env.issecretvalue = function(value) return value == 14 end
    equal(Comfort.Seconds(600, 300, 14), 120) equal(Comfort.Seconds(14, 300), nil) equal(Comfort.Number(14), false)
    env.issecretvalue = nil
    equal(Comfort.FormatSeconds(45), nil) equal(Comfort.FormatSeconds(125), L.EtaMinutes:format(2))
    -- Bags: only before an open collect objective with 2 or fewer free slots.
    local goals = {{type = "monster", finished = false}, {type = "item", finished = false}}
    equal(Comfort.BagWarning(goals, 2), L.BagsNearlyFull:format(2))
    equal(Comfort.BagWarning(goals, 3), nil)
    equal(Comfort.BagWarning({{type = "item", finished = true}}, 0), nil)
    -- Leftover quest items: not needed by any objective, quest starters are kept.
    local left = Comfort.Leftovers({{name = "Murloc Eye", quest = true}, {name = "Old Letter", quest = true},
        {name = "Sealed Note", quest = true, starts = 77}, {name = "Old Letter", quest = true}}, {"Murloc Eye: 3/8"})
    equal(#left, 1) equal(left[1], "Old Letter")
    -- Hearthstone: resting in another zone with enough quests.
    equal(Comfort.HearthHint("Westfall", "Goldshire", true, 6), L.HearthHere:format("Westfall", 6, "Goldshire"))
    equal(Comfort.HearthHint("Westfall", "Westfall", true, 6), nil)
    equal(Comfort.HearthHint("Westfall", "Goldshire", true, 2), nil)
    equal(Comfort.HearthHint("Westfall", "Goldshire", false, 9), nil)
    -- Today's forecast: typical session length from the history (median), this session's XP rate.
    equal(Comfort.TypicalSeconds(nil), 3600)
    equal(Comfort.TypicalSeconds({{seconds = 7200}, {seconds = 5400}, {seconds = 3600}}), 5400)
    local today = Comfort.Today({xpPerHour = 6000, seconds = 1800}, nil, 10, 500, 2000, 300)
    equal(today.minutes, 30) equal(today.quests, 10) equal(today.level, 11.7)
    equal(Comfort.DescribeToday(today), L.TodayForecast:format(30, 10, 11.7))
    equal(Comfort.Today({seconds = 100}, nil, 10, 0, 100), nil, "no rate yet, no forecast")
    -- Group mates on the quest, nearest first; unknown distance last.
    local mates = Comfort.Mates({units = {"party1", "party2", "party3"},
        name = function(unit) return ({party1 = "Anna", party2 = "Ben", party3 = "Cleo"})[unit] end,
        onQuest = function(unit) return unit ~= "party2" end,
        distance = function(unit) return unit == "party1" and 120 or nil end}, 5)
    equal(#mates, 2) equal(mates[1].name, "Anna") equal(mates[2].name, "Cleo")
    equal(Comfort.DescribeMates(mates), L.MatesNearby:format("Anna 120 yd, Cleo"))
    -- Map badges: filter, difficulty colour and route mark.
    local Layer = ui.AtlasMapLayer
    local zones = {{id = 1, name = "Elwynn", fitting = 0, inLog = 2, mapID = 1429, minLevel = 1, maxLevel = 10, available = {}},
        {id = 2, name = "Westfall", fitting = 4, inLog = 1, mapID = 1436, minLevel = 9, maxLevel = 18, available = {}},
        {id = 3, name = "Deadmines", fitting = 3, inLog = 0, mapID = 9, dungeon = true, available = {}}}
    local picked = Layer.Pick(zones, "fit", 12, {[1436] = true})
    equal(#picked, 1) equal(picked[1].zone.name, "Westfall") equal(picked[1].count, 4)
    equal(picked[1].role, "difficulty_green") equal(picked[1].route, true)
    picked = Layer.Pick(zones, "log", 15)
    equal(#picked, 2) equal(picked[1].count, 2) equal(picked[1].role, "difficulty_gray") equal(picked[1].route, false)
    equal(#Layer.Pick(zones, "off", 12), 0)
    equal(Layer.Filter({mapBadges = "log"}), "log") equal(Layer.Filter({mapBadges = "nonsense"}), "fit")
    Layer.route = {{target = {mapID = 1436}}, {target = {mapID = 1436}}, {}}
    equal(Layer.RouteMaps()[1436], true)
    -- Badge: left-click zooms into the zone like a zone click, right-click opens FQN.
    local shownMap, opened
    env.WorldMapFrame = {SetMapID = function(_, id) shownMap = id end}
    Layer.open = function(zone) opened = zone.name end
    Layer.Click({isBadge = true, zone = zones[2]}, "LeftButton") equal(shownMap, 1436) equal(opened, nil)
    Layer.Click({isBadge = true, zone = zones[2]}, "RightButton") equal(opened, "Westfall")
    opened = nil Layer.Click({zone = zones[1]}, "LeftButton") equal(opened, "Elwynn") equal(shownMap, 1436)
    env.WorldMapFrame = nil
    -- Accent colours on top of the design; "theme" keeps the design's accent.
    local Theme = ui.UI.Theme
    local r0, g0, b0 = Theme.Color("accent")
    Theme.SetAccent("frost") local r1, _, b1 = Theme.Color("accent")
    assert(b1 > r1 and (r1 ~= r0 or b1 ~= b0), "frost is blue")
    Theme.SetAccent("theme") local r2, g2, b2 = Theme.Color("accent")
    equal(r2, r0) equal(g2, g0) equal(b2, b0)
    -- Minimap status only when switched on.
    env.Minimap = createFrame("Frame")
    local settings = {minimapStatus = false}
    ui.MinimapStatus.Start(settings)
    ui.MinimapStatus.Set("Wolves", "300 yd") equal(ui.MinimapStatus.frame, nil)
    settings.minimapStatus = true
    ui.MinimapStatus.Set("Wolves", "300 yd · 2 min")
    assert(ui.MinimapStatus.frame:IsShown()) equal(ui.MinimapStatus.frame.distance:GetText(), "300 yd · 2 min")
    ui.MinimapStatus.Set(nil) equal(ui.MinimapStatus.frame:IsShown(), false)
    local _ = frames
end)

test("Secret client values: every player number may be secret without errors", function()
    local frames, createFrame, createFont = mockUI()
    -- A secret value behaves like the client's: comparing or computing with it fails.
    local secretMeta = {__lt = function() error("compare secret") end, __le = function() error("compare secret") end,
        __add = function() error("arith secret") end, __sub = function() error("arith secret") end,
        __mul = function() error("arith secret") end, __div = function() error("arith secret") end,
        __unm = function() error("arith secret") end}
    local function Secret() return setmetatable({}, secretMeta) end
    local env = setmetatable({ CreateFrame = createFrame, CreateFont = createFont, UIParent = {},
        GetLocale = function() return "enUS" end, InCombatLockdown = function() return false end,
        issecretvalue = function(value) return getmetatable(value) == secretMeta end,
        UnitLevel = Secret, UnitXP = Secret, UnitXPMax = Secret, GetPlayerFacing = Secret,
        GetUnitSpeed = function() return Secret(), Secret() end,
        C_Map = {GetPlayerMapPosition = function() return {x = Secret(), y = Secret()} end,
            GetBestMapForUnit = function() return 1429 end} }, { __index = _G })
    local ui = loadAddon(env, false)
    local Client = ui.Client
    equal(Client.Level(), nil) equal(Client.XP(), nil) equal(Client.XPMax(), nil) equal(Client.Facing(), nil)
    equal(Client.Speed(), nil) equal(Client.RunSpeed(), nil) equal(Client.MapPosition(1429), nil)
    env.C_Map.GetPlayerMapPosition = function() return Secret() end
    equal(Client.MapPosition(1429), nil)
    -- Readers built on top of them stay quiet instead of failing.
    equal(ui.QuestLog.GetXPToNextLevel(), nil)
    local bar = ui.UI.Kit.LevelBar(createFrame("Frame"), 100)
    bar:Update() equal(bar:IsShown(), false)
    ui.TravelTime.Describe(500, {})
    equal(ui.Comfort.Seconds(600, 300, Client.Speed()), 120)
    equal(ui.Comfort.Today({xpPerHour = 6000, seconds = 1800}, nil, Client.Level(), Client.XP(), Client.XPMax(), 300), nil)
    -- Plain values come through unchanged.
    env.UnitLevel, env.UnitXP = function() return 20 end, function() return 150 end
    env.GetUnitSpeed = function() return 7, 7 end
    env.C_Map.GetPlayerMapPosition = function() return {x = .25, y = .5} end
    equal(Client.Level(), 20) equal(Client.XP(), 150) equal(Client.Speed(), 7) equal(Client.MapPosition(1429).y, .5)
    local _ = frames
end)

test("Feature check, supplies, timers, event quests, death advice, cleanup, dungeons, group search, alts and week", function()
    local frames, createFrame, createFont = mockUI()
    local env = setmetatable({ CreateFrame = createFrame, CreateFont = createFont, UIParent = {},
        GetLocale = function() return "enUS" end, InCombatLockdown = function() return false end }, { __index = _G })
    local ui = loadAddon(env, false)
    local L, Comfort = ui.L, ui.Comfort
    -- Feature check: counts and hints for open points.
    local text, open = ui.SelfTest.Features({version = "0.4.1", questie = true, zones = 42, mapLayer = true,
        smartKey = "F", speed = 410, level = true, xp = true, facing = true, position = true, errors = 0, groupSync = true})
    equal(open, 0) assert(text:find(L.CheckSummary:format("0.4.1", 8, 0), 1, true))
    text, open = ui.SelfTest.Features({version = "0.4.1", errors = 3})
    equal(open, 8) assert(text:find(L.CheckSmartKeyHint, 1, true)) assert(text:find(L.CheckErrorsHint, 1, true))
    -- Errors are counted per version (with repeats).
    ui.ErrorLog.Attach({})
    ui.ErrorLog.Record("refresh", "boom", nil, "0.4.0") ui.ErrorLog.Record("refresh", "boom", nil, "0.4.0")
    ui.ErrorLog.Record("tick", "other", nil, "0.3.0")
    equal(ui.ErrorLog.CountFor("0.4.0"), 2) equal(ui.ErrorLog.CountFor("0.4.1"), 0)
    -- Supplies: food always, drink for mana users, ammunition for hunters.
    equal(Comfort.Supplies({food = 2, drink = 1}, {drink = true}), L.SuppliesLow:format(L.SupplyFood:format(2) .. ", " .. L.SupplyDrink:format(1)))
    equal(Comfort.Supplies({food = 20, drink = 1}, {}), nil, "warriors need no drink")
    equal(Comfort.Supplies({food = 20, ammo = 150}, {ammo = true}), L.SuppliesLow:format(L.SupplyAmmo:format(150)))
    equal(Comfort.Supplies({food = 20, drink = 20, ammo = 800}, {drink = true, ammo = true}), nil)
    -- Timed quests.
    equal(Comfort.Clock(754), "12:34") equal(Comfort.Clock(5), "0:05")
    equal(Comfort.TimerStage(900), 0) equal(Comfort.TimerStage(240), 1) equal(Comfort.TimerStage(30), 2)
    -- Event / escort quests from Questie's special flags (bit 2).
    equal(Comfort.IsEventQuest(2), true) equal(Comfort.IsEventQuest(3), true) equal(Comfort.IsEventQuest(1), false)
    equal(not Comfort.IsEventQuest(nil), true)
    -- Death: only a long corpse run gets advice; below level 10 without resurrection sickness.
    equal(Comfort.DeathAdvice(300, 40, 30), nil)
    equal(Comfort.DeathAdvice(1500, 180, 30), L.DeathAdvice:format(3))
    equal(Comfort.DeathAdvice(1500, 180, 8), L.DeathAdviceLow:format(3))
    -- Cleanup: grey and far first; ready and pinned quests are never suggested.
    local quests = {{id = 1, title = "Old"}, {id = 2, title = "Far"}, {id = 3, title = "Ready", readyToTurnIn = true}, {id = 4, title = "Pinned"}, {id = 5, title = "Good"}}
    local facts = {[1] = {difficulty = "gray", yards = 300, xp = 90}, [2] = {difficulty = "green", yards = 5000, xp = 150},
        [3] = {difficulty = "gray"}, [4] = {difficulty = "gray", pinned = true}, [5] = {difficulty = "green", yards = 200, xp = 900}}
    local list = Comfort.Cleanup(quests, function(quest) return facts[quest.id] end)
    equal(#list, 2) equal(list[1].quest.id, 1) equal(list[2].quest.id, 2)
    equal(Comfort.DescribeCleanup(list)[1], "Old (" .. L.CleanupGray .. ", " .. L.CleanupLowXP .. ")")
    -- Dungeon preparation: you, synced or checked members, pickups.
    local dungeons = {{name = "The Deadmines", ids = {[10] = true, [11] = true, [12] = true}, logList = {{id = 10}},
        available = {{id = 12, title = "Red Silk"}}}, {name = "Wailing Caverns", ids = {[20] = true}, logList = {}, available = {}}}
    local prep = Comfort.DungeonPrep(dungeons, {Anna = {[10] = true, [11] = true}, Ben = {[99] = true}})
    equal(#prep, 1) equal(prep[1].mine, 1) equal(prep[1].members[1].name, "Anna") equal(prep[1].members[1].count, 2)
    local lines = Comfort.DescribeDungeonPrep(prep)
    equal(lines[1], "The Deadmines: " .. L.DungeonPrepYou:format(1) .. " · Anna 2")
    equal(lines[2], "   " .. L.DungeonPrepPickups:format(1, "Red Silk"))
    -- Group search text for the chat box.
    equal(Comfort.GroupSearchText({id = 7, level = 30, title = "The Crone"}, 1, 3), L.GroupSearchProgress:format("[30] The Crone", 1, 3))
    equal(Comfort.GroupSearchText({id = 7, level = 30, title = "The Crone"}), L.GroupSearchPlain:format("[30] The Crone"))
    -- Alts: current character first, then by level; age for the others.
    local now = 100 * 86400
    local alts = Comfort.DescribeCharacters({["A-R"] = {name = "Alt", class = "Mage", level = 20, updated = now - 3 * 86400},
        ["M-R"] = {name = "Main", class = "Warrior", level = 40, zone = "Desolace", quests = 18, hearth = "Nijel's Point", goal = 41, updated = now}}, now, "A-R")
    equal(alts[1], "Alt (Mage) · " .. L.AltLevel:format(20))
    equal(alts[2], "Main (Warrior) · " .. L.AltLevel:format(40) .. " · Desolace · " .. L.AltQuests:format(18) .. " · "
        .. L.AltHearth:format("Nijel's Point") .. " · " .. L.AltGoal:format(41) .. " · " .. L.AltToday)
    -- Week: daily turn-ins of the last seven days and sessions that ended in them.
    local week = Comfort.Week({{ended = now - 86400, seconds = 7200, xp = 30000, levels = 2, zone = "Desolace"},
        {ended = now - 20 * 86400, seconds = 9000, xp = 1, levels = 1, zone = "Old"}}, {[100] = 12, [99] = 3, [90] = 50}, 100)
    equal(week.quests, 15) equal(week.seconds, 7200) equal(week.levels, 2) equal(#week.daily, 7) equal(week.daily[7].quests, 12)
    local described = Comfort.DescribeWeek(week)
    assert(described:find(L.WeekTotals:format(15, 2, 0, 2, 30000), 1, true)) assert(described:find(L.WeekZones:format("Desolace"), 1, true))
    assert(not described:find("[^|]|[^|]"), "single | would be a WoW escape")
    local _ = frames
end)

test("Milestones, XP buckets, quest kinds, dungeon entrances, coach marks, colours and integrations", function()
    local frames, createFrame, createFont = mockUI()
    local notices = {}
    local env = setmetatable({ CreateFrame = createFrame, CreateFont = createFont, UIParent = {},
        GameTooltip = { SetOwner = noOp, SetText = noOp, AddLine = noOp, Show = noOp, Hide = noOp, IsOwned = function() return false end },
        GetLocale = function() return "enUS" end, InCombatLockdown = function() return false end,
        print = function(text) notices[#notices + 1] = text end }, { __index = _G })
    local ui = loadAddon(env, false)
    local L = ui.L
    ui.SettingsController.settings = {toastNotices = false}
    -- Milestones: 10 quests in a day, finished zones once, streak of days.
    local M, store = ui.Milestones, {}
    for _ = 1, 9 do equal(M.TurnIn(store, 100), nil) end
    equal(M.TurnIn(store, 100), 10)
    M.TurnIn(store, 99) M.TurnIn(store, 98)
    equal(M.Streak(store, 100), 3) equal(M.Streak(store, 101), 3, "today without a turn-in keeps yesterday's streak")
    equal(M.Zone(store, 12), 1) equal(M.Zone(store, 12), nil) equal(M.Zone(store, 40), 2)
    equal(M.Describe(store, 100), L.MilestoneLine:format(10, 2, 3))
    -- XP per 15 minutes, oldest first.
    local buckets = ui.Session.Buckets({{at = 7200 - 60, xp = 300}, {at = 7200 - 1000, xp = 200}, {at = 7200 - 1100, xp = 100}, {at = 0, xp = 999}}, 7200)
    equal(buckets[8], 300) equal(buckets[7], 300) equal(buckets[1], 0)
    -- Quest kinds and dungeon entrances from Questie fields.
    local fields = {[1] = {requiredClasses = 8}, [2] = {requiredSkill = {197, 50}}, [3] = {}}
    local source = {field = function(id, name) return fields[id][name] end}
    equal(ui.ZoneAtlas.QuestKind(source, 1), "class") equal(ui.ZoneAtlas.QuestKind(source, 2), "profession")
    equal(ui.ZoneAtlas.QuestKind(source, 3), nil)
    local dungeonSource = {quests = function() return {[5] = true} end, field = function(_, name) return name == "name" and "Into the mines" or 20 end,
        doable = function() return false end, completed = function() return false end,
        dungeon = function() return true end, entrance = function() return {mapID = 1436, x = .425, y = .717} end}
    local mines = ui.ZoneAtlas.Zone(dungeonSource, 1581, "The Deadmines", 9, 18, {[5] = true})
    equal(mines.inLog, 1) equal(mines.logList[1].title, "Into the mines") equal(mines.entrance.mapID, 1436)
    -- Coach marks: closing the last bubble records the version.
    local seen
    local anchor = createFrame("Frame")
    equal(ui.CoachMarks.Show({{anchor = anchor, text = "One"}, {anchor = anchor, text = "Two"}}, function() seen = true end), 2)
    ui.CoachMarks.bubbles[1].ok.scripts.OnClick(ui.CoachMarks.bubbles[1].ok) equal(seen, nil)
    ui.CoachMarks.bubbles[2].ok.scripts.OnClick(ui.CoachMarks.bubbles[2].ok) equal(seen, true)
    -- Colour-blind palette and larger controls.
    local Theme = ui.UI.Theme
    local r1 = Theme.Color("difficulty_green")
    Theme.SetColorblind(true) local r2, g2, b2 = Theme.Color("difficulty_green")
    assert(r1 ~= r2 and b2 > .8, "green turns blue for colour-blind players") Theme.SetColorblind(false)
    ui.UI.SetLargeControls(true) equal(ui.UI.ButtonHeight(1), 28) equal(ui.UI.Kit.ROW_HEIGHT, 26)
    ui.UI.SetLargeControls(false) equal(ui.UI.ButtonHeight(1), 22) equal(ui.UI.Kit.ROW_HEIGHT, 20)
    -- Questie tracker folds up while the navigator is shown and opens again afterwards.
    local folded = 0
    local questieTracker = {Collapse = function() folded = folded + 1 end, Expand = function() folded = folded - 1 end}
    env.QuestieLoader = {ImportModule = function(_, name) return name == "QuestieTracker" and questieTracker or nil end}
    local navigator = createFrame("Frame")
    local settings = {collapseQuestieTracker = true}
    navigator:Show()
    ui.Integrations.Start(settings, navigator) equal(folded, 1)
    navigator:Hide() equal(folded, 0)
    navigator:Show() equal(folded, 1)
    settings.collapseQuestieTracker = false ui.Integrations.SyncQuestieTracker() equal(folded, 0)
    -- TomTom waypoint when TomTom is there.
    equal(ui.Integrations.HasTomTom(), false)
    local waypoint
    env.TomTom = {AddWaypoint = function(_, mapID, x, y, options) waypoint = {mapID, x, y, options.title} end}
    equal(ui.Integrations.TomTom({mapID = 1429, x = .4, y = .6}, "Wolves"), true)
    equal(waypoint[1], 1429) equal(waypoint[4], "Wolves") equal(notices[#notices], "FQN | " .. L.TomTomSent:format("Wolves"))
end)

test("German UI uses the client locale and preserves quest text", function()
    local frames, createFrame, createFont = mockUI()
    local env = setmetatable({
        CreateFrame = createFrame,
        CreateFont = createFont,
        UIParent = {},
        GetLocale = function() return "deDE" end,
    }, { __index = _G })
    local localized = loadAddon(env, false)
    equal(localized.L.QuestNumber:format(42), "Quest 42")
    equal(localized.L.LevelAboveOne:format(1), "1 Stufe über dir")
    equal(localized.L.LevelAboveMany:format(2), "2 Stufen über dir")
    local tooltipText
    env.GameTooltip = {
        SetOwner = noOp,
        SetText = function(_, text) tooltipText = text end,
        Show = noOp,
        IsOwned = function() return false end,
    }
    local tracker = localized.CreateQuestTracker({ x = 0, y = 0, opacityPercent = 80, environmentExpanded = true }, {}, "0.1.54")
    local content = tracker.content
    tracker:Render({ id = 42, title = "Test der Lehre", level = 30 }, "Räuber getötet: 0/8", {},
        {}, false, nil, "Questziel", nil, nil, nil, { localized.L.QuestXPLevelUp:format(250, 31) })
    tracker:RenderNearbyOffers({ { title = "Frostrache", yards = 60 } })
    equal(content.labels[1].text, "[30] Test der Lehre")
    equal(content.labels[2].text, "Räuber getötet: 0/8")
    equal(content.labels[5].text, "−  Zum Annehmen (1)")
    equal(content.labels[9].text, "~250 EP · Stufe 31 bei Abgabe möglich")
    equal(tracker.settingsButton.width, 20)
    tracker.settingsButton.scripts.OnEnter(tracker.settingsButton)
    equal(tooltipText, "Einstellungen")
    equal(tracker.routeMap.text, "Karte")
    env.GetLocale = function() return "frFR" end
    equal(loadAddon(env, false).L.Settings, "Réglages")
    env.GetLocale = function() return "koKR" end
    equal(loadAddon(env, false).L.Settings, "Settings")
    localized.SetLanguage("deDE")
    equal(localized.L.Settings, "Einstellungen")
    localized.SetLanguage("auto")
    equal(localized.L.Settings, "Settings")
end)

test("Bundled languages load, follow client aliases and keep Russian to Russian clients", function()
    local _, createFrame, createFont = mockUI()
    local env = setmetatable({ CreateFrame = createFrame, CreateFont = createFont, UIParent = {},
        GetLocale = function() return "ruRU" end }, { __index = _G })
    local russian = loadAddon(env, false)
    equal(russian.L.Settings, "Настройки")
    equal(russian.LanguageAvailable("ruRU"), true)
    for _, code in ipairs({ "frFR", "esES", "itIT", "ptBR" }) do
        equal(russian.LanguageAvailable(code), true)
        russian.SetLanguage(code)
        equal(russian.L.QuestNumber:format(7):find("7", 1, true) ~= nil, true)
    end
    russian.SetLanguage("itIT")
    equal(russian.L.Settings, "Impostazioni")
    env.GetLocale = function() return "esMX" end
    equal(loadAddon(env, false).L.Settings, "Ajustes")
    env.GetLocale = function() return "ptPT" end
    equal(loadAddon(env, false).L.Settings, "Configurações")
    env.GetLocale = function() return "enUS" end
    local english = loadAddon(env, false)
    equal(english.LanguageAvailable("ruRU"), false)
    english.SetLanguage("ruRU")
    equal(english.L.Settings, "Settings")
end)

test("TOC startup and quest events update the tracker with or without optional addons", function()
    local frames, createFrame, createFont = mockUI()
    local timers, messages = {}, {}
    local distanceTicker, directionTicker, questieTicker
    local quests, objectives, complete, loaded = {}, {}, {}, {}
    local elite, settingsByKey = {}, {}
    local currentMapID, pinsByMap = 10, nil
    local playerX = 0.25
    local facing, inInstance = 0, false
    local historyMenu
    local category = { GetID = function() return 101 end }
    local openedCategory, openedMap, selectedQuest, pingedQuest
    local reads = 0
    local api = {
        GetNumQuestLogEntries = function()
            reads = reads + 1
            return #quests, #quests
        end,
        GetInfo = function(index) return quests[index] end,
        SetSelectedQuest = function(id) selectedQuest = id end,
        IsOnQuest = function() return true end,
        IsComplete = function(id) return complete[id] == true end,
        IsEliteQuest = function(id) return elite[id] == true end,
        GetQuestObjectives = function(id) return objectives[id] end,
        GetQuestsOnMap = function(id)
            if pinsByMap then return pinsByMap[id] end
            local pins = {}
            for _, quest in ipairs(quests) do
                pins[#pins + 1] = { questID = quest.questID }
            end
            return pins
        end,
    }
    local questMenu
    local env = setmetatable({
        CreateFrame = createFrame,
        CreateFont = createFont,
        UIParent = { GetCenter = function() return 400, 300 end },
        C_QuestLog = api,
        C_Map = {
            OpenWorldMap = function(id) openedMap = id end,
            GetBestMapForUnit = function() return currentMapID end,
            GetMapInfo = function(id)
                return { mapType = mapType.Zone, name = id == 10 and "Westfall" or "Elwynn Forest" }
            end,
            GetPlayerMapPosition = function() return { x = playerX, y = 0.5 } end,
            GetMapWorldSize = function() return 1000, 500 end,
        },
        Enum = { UIMapType = mapType },
        WorldMapFrame = {
            ShowQuests = function() error("Game quest panel is unavailable") end,
            SetMapID = function() error("Map changes must use the public API") end,
        },
        QuestMapFrame_ShowQuestDetails = function() error("Game quest details are unavailable") end,
        EventRegistry = { TriggerEvent = function(_, event, id)
            equal(event, "MapCanvas.PingQuestID")
            pingedQuest = id
        end },
        IsInInstance = function() return inInstance end,
        GetPlayerFacing = function()
            assert(not inInstance, "Do not read facing inside an instance")
            return facing
        end,
        MenuUtil = {
            CreateContextMenu = function(owner, populate)
                historyMenu = { entries = {} }
                function historyMenu:CreateTitle(title) self.title = title end
                function historyMenu:SetScrollMode() end
                function historyMenu:CreateDivider() end
                function historyMenu:CreateButton(label, select, id)
                    local child = { label = label, entries = {}, restore = select and function() select(id) end,
                        CreateButton = self.CreateButton, CreateTitle = self.CreateTitle, SetScrollMode = self.SetScrollMode }
                    self.entries[#self.entries + 1] = child
                    return child
                end
                populate(owner, historyMenu)
            end,
        },
        Menu = {
            ModifyMenu = function(tag, modifier)
                equal(tag, "MENU_QUEST_MAP_LOG_TITLE")
                questMenu = modifier
            end,
        },
        C_AddOns = {
            IsAddOnLoaded = function(name) return loaded[name] == true, loaded[name] == true end,
            DoesAddOnExist = function(name) return loaded[name] == true end,
            GetAddOnMetadata = function(name, key)
                equal(name, addonName)
                equal(key, "Version")
                return "0.1.54"
            end,
        },
        C_Timer = {
            After = function(_, callback) timers[#timers + 1] = callback end,
            NewTicker = function(seconds, callback)
                local ticker = { tick = callback }
                function ticker:Cancel() self.cancelled = true end
                if seconds == 1 then
                    distanceTicker = ticker
                elseif seconds == 5 then
                    questieTicker = ticker
                else
                    equal(seconds, 0.2)
                    directionTicker = ticker
                end
                return ticker
            end,
        },
        ForeverQuestNavigatorDB = { x = "invalid offset", hidden = true, includeElite = false, introSeen = true, navigatorLayout = "lists", difficultyWords = false,
            sortByDistance = false, currentZoneOnly = true },
        MinimalSliderWithSteppersMixin = { Label = { Right = 3 } },
        Settings = {
            VarType = { Boolean = "boolean", Number = "number", String = "string" },
            RegisterVerticalLayoutCategory = function(name)
                equal(name, "Forever Quest Navigator")
                return category
            end,
            RegisterAddOnSetting = function(owner, variable, key, db, variableType, name, defaultValue)
                equal(owner, category)
                equal(variable, ({
                    simpleNavigator = "FOREVERQUESTNAVIGATOR_SIMPLE",
                    groupQuestHints = "FOREVERQUESTNAVIGATOR_GROUP_HINTS",
                    difficultyWords = "FOREVERQUESTNAVIGATOR_DIFFICULTY_WORDS",
                    language = "FOREVERQUESTNAVIGATOR_LANGUAGE",
                    repeatablePolicy = "FOREVERQUESTNAVIGATOR_REPEATABLES",
                    theme = "FOREVERQUESTNAVIGATOR_THEME",
                    reducedColors = "FOREVERQUESTNAVIGATOR_REDUCED_COLORS",
                    navigatorLayout = "FOREVERQUESTNAVIGATOR_LAYOUT",
                    detailMode = "FOREVERQUESTNAVIGATOR_DETAIL_MODE",
                    navigatorView = "FOREVERQUESTNAVIGATOR_NAVIGATOR_VIEW",
                    trackerMaxHeight = "FOREVERQUESTNAVIGATOR_MAX_HEIGHT",
                    trackerWidth = "FOREVERQUESTNAVIGATOR_WIDTH",
                    highContrast = "FOREVERQUESTNAVIGATOR_HIGH_CONTRAST",
                    showTravelPreparation = "FOREVERQUESTNAVIGATOR_TRAVEL_PREPARATION",
                    quietNavigation = "FOREVERQUESTNAVIGATOR_QUIET_NAVIGATION",
                    showRouteMarkers = "FOREVERQUESTNAVIGATOR_ROUTE_MARKERS",
                    showQuestRewards = "FOREVERQUESTNAVIGATOR_QUEST_REWARDS",
                    rememberNavigation = "FOREVERQUESTNAVIGATOR_REMEMBER_NAVIGATION",
                    showRewardComparison = "FOREVERQUESTNAVIGATOR_REWARD_COMPARISON",
                    showTravelTime = "FOREVERQUESTNAVIGATOR_TRAVEL_TIME",
                    adaptiveLayout = "FOREVERQUESTNAVIGATOR_ADAPTIVE_LAYOUT",
                    showLevelHints = "FOREVERQUESTNAVIGATOR_LEVEL_HINTS",
                    showUpdateNotes = "FOREVERQUESTNAVIGATOR_UPDATE_NOTES",
                    showDirectionArrow = "FOREVERQUESTNAVIGATOR_SHOW_DIRECTION_ARROW",
                    showScreenArrow = "FOREVERQUESTNAVIGATOR_SHOW_SCREEN_ARROW",
                    showQuestXP = "FOREVERQUESTNAVIGATOR_SHOW_QUEST_XP",
                    useQuestieKillLocations = "FOREVERQUESTNAVIGATOR_QUESTIE_KILL_LOCATIONS",
                    showQuestieOffers = "FOREVERQUESTNAVIGATOR_QUESTIE_NEARBY_OFFERS",
                    questieOfferRadius = "FOREVERQUESTNAVIGATOR_QUESTIE_OFFER_RADIUS",
                    opacityPercent = "FOREVERQUESTNAVIGATOR_TRACKER_OPACITY",
                    allowTrackerResize = "FOREVERQUESTNAVIGATOR_ALLOW_TRACKER_RESIZE",
                    lockTrackerPosition = "FOREVERQUESTNAVIGATOR_LOCK_TRACKER_POSITION",
                    lockNavigationPosition = "FOREVERQUESTNAVIGATOR_LOCK_NAVIGATION_POSITION",
                    fontPercent = "FOREVERQUESTNAVIGATOR_FONT_PERCENT",
                    acceptedRows = "FOREVERQUESTNAVIGATOR_ACCEPTED_ROWS",
                    offerRows = "FOREVERQUESTNAVIGATOR_OFFER_ROWS",
                    iconLabels = "FOREVERQUESTNAVIGATOR_ICON_LABELS",
                    allGoals = "FOREVERQUESTNAVIGATOR_ALL_GOALS",
                    showTargetMarks = "FOREVERQUESTNAVIGATOR_TARGET_MARKS",
                    nameplateMarks = "FOREVERQUESTNAVIGATOR_NAMEPLATE_MARKS",
                    quietInstances = "FOREVERQUESTNAVIGATOR_QUIET_INSTANCES",
                    questSounds = "FOREVERQUESTNAVIGATOR_QUEST_SOUNDS",
                    compactBar = "FOREVERQUESTNAVIGATOR_COMPACT_BAR",
                    showRouteLine = "FOREVERQUESTNAVIGATOR_ROUTE_LINE",
                    groupSync = "FOREVERQUESTNAVIGATOR_GROUP_SYNC",
                    minimapArrow = "FOREVERQUESTNAVIGATOR_MINIMAP_ARROW",
                    hubScale = "FOREVERQUESTNAVIGATOR_HUB_SCALE",
                    toastNotices = "FOREVERQUESTNAVIGATOR_TOAST_NOTICES",
                    autoFade = "FOREVERQUESTNAVIGATOR_AUTO_FADE",
                    colorblindColors = "FOREVERQUESTNAVIGATOR_COLORBLIND",
                    largeControls = "FOREVERQUESTNAVIGATOR_LARGE_CONTROLS",
                    collapseQuestieTracker = "FOREVERQUESTNAVIGATOR_COLLAPSE_QUESTIE",
                    compactWhileMounted = "FOREVERQUESTNAVIGATOR_COMPACT_MOUNTED", showArrivalTime = "FOREVERQUESTNAVIGATOR_ARRIVAL_TIME",
                    bagWarning = "FOREVERQUESTNAVIGATOR_BAG_WARNING", leftoverItems = "FOREVERQUESTNAVIGATOR_LEFTOVER_ITEMS",
                    hearthHint = "FOREVERQUESTNAVIGATOR_HEARTH_HINT", minimapStatus = "FOREVERQUESTNAVIGATOR_MINIMAP_STATUS",
                    accentColor = "FOREVERQUESTNAVIGATOR_ACCENT",
                    suppliesHint = "FOREVERQUESTNAVIGATOR_SUPPLIES_HINT", cleanupHint = "FOREVERQUESTNAVIGATOR_CLEANUP_HINT",
                })[key])
                local expectedType = ({ opacityPercent = "number", questieOfferRadius = "number", language = "string",
                    fontPercent = "number", acceptedRows = "number", offerRows = "number", detailMode = "string",
                    navigatorView = "string", trackerMaxHeight = "number", trackerWidth = "number", hubScale = "number", theme = "string", accentColor = "string", navigatorLayout = "string", repeatablePolicy = "string" })[key]
                equal(variableType, expectedType or "boolean")
                equal(name, ({
                    simpleNavigator = "Simple mode",
                    groupQuestHints = "Show shared group quests",
                    difficultyWords = "Show difficulty as words",
                    language = "Language",
                    repeatablePolicy = "Repeatable quests",
                    theme = "Color design", reducedColors = "Reduce semantic colors", navigatorLayout = "Main window layout",
                    detailMode = "Tracker detail",
                    navigatorView = "Navigator view",
                    trackerMaxHeight = "Maximum navigator height",
                    trackerWidth = "Navigator width",
                    highContrast = "High contrast",
                    showTravelPreparation = "Show travel preparation hints",
                    quietNavigation = "Quiet navigation during combat",
                    showRouteMarkers = "Number the next stops on the map",
                    showQuestRewards = "Show gold and item rewards in tooltips",
                    rememberNavigation = "Remember quest tour and priority",
                    showRewardComparison = "Compare reward base stats",
                    showTravelTime = "Show approximate travel time",
                    adaptiveLayout = "Adapt details to narrow windows",
                    showLevelHints = "Show a hint when quests improve after levelling",
                    showUpdateNotes = "Show update notes",
                    opacityPercent = "Tracker opacity",
                    allowTrackerResize = "Allow changing window width",
                    lockTrackerPosition = "Lock tracker position",
                    lockNavigationPosition = "Lock navigation position",
                    fontPercent = "Text size",
                    acceptedRows = "Visible accepted quests",
                    offerRows = "Visible nearby offers",
                    showDirectionArrow = "Show direction arrow",
                    showScreenArrow = "Show navigation at top of screen",
                    showQuestXP = "Show quest XP in the tracker",
                    useQuestieKillLocations = "Use known enemy locations",
                    showQuestieOffers = "Show nearby quest offers",
                    questieOfferRadius = "Quest offer search radius",
                    iconLabels = "Symbols instead of action words",
                    allGoals = "Show all open objectives",
                    showTargetMarks = "Mark targets",
                    nameplateMarks = "Quest marks above mobs",
                    quietInstances = "Unobtrusive in instances",
                    questSounds = "Quest sounds",
                    compactBar = "Compact arrow bar",
                    showRouteLine = "Connect route stops with a line",
                    groupSync = "Share quest progress with my group",
                    minimapArrow = "Arrow on the minimap edge",
                    hubScale = "Main window size",
                    toastNotices = "Show notices as cards",
                    autoFade = "Fade in cities and on flights",
                    colorblindColors = "Colour-blind colours",
                    largeControls = "Larger controls",
                    collapseQuestieTracker = "Collapse Questie tracker while the navigator is shown",
                    compactWhileMounted = "Compact while riding", showArrivalTime = "Show arrival time",
                    bagWarning = "Warn about full bags", leftoverItems = "Name leftover quest items",
                    hearthHint = "Hearthstone hint at inns", minimapStatus = "Status under the minimap",
                    accentColor = "Accent colour",
                    suppliesHint = "Supplies check when leaving town", cleanupHint = "Cleanup tip when the quest log is full",
                })[key])
                local expectedDefault = true
                if key == "repeatablePolicy" then expectedDefault = "show" end
                if key == "theme" then expectedDefault = "graphite" end
                if key == "navigatorLayout" then expectedDefault = "guided" end
                if key == "reducedColors" then expectedDefault = false end
                if key == "groupQuestHints" then expectedDefault = false end
                if key == "minimapArrow" or key == "showTargetMarks" or key == "compactBar" or key == "autoFade" or key == "colorblindColors"
                    or key == "largeControls" or key == "collapseQuestieTracker" or key == "minimapStatus" then expectedDefault = false end
                if key == "accentColor" then expectedDefault = "theme" end
                if key == "simpleNavigator" then expectedDefault = false end
                if key == "opacityPercent" then expectedDefault = 80 end
                if key == "questieOfferRadius" then expectedDefault = 350 end
                if key == "language" then expectedDefault = "auto" end
                if key == "detailMode" then expectedDefault = "detailed" end
                if key == "highContrast" then expectedDefault = false end
                if key == "allowTrackerResize" then expectedDefault = false end
                if key == "lockTrackerPosition" or key == "lockNavigationPosition" then expectedDefault = false end
                if key == "fontPercent" or key == "hubScale" then expectedDefault = 100 end
                if key == "acceptedRows" then expectedDefault = 2 end
                if key == "offerRows" then expectedDefault = 3 end
                if key == "navigatorView" then expectedDefault = "all" end
                if key == "trackerMaxHeight" then expectedDefault = 600 end
                if key == "trackerWidth" then expectedDefault = 352 end
                equal(defaultValue, expectedDefault)
                local setting = { key = key }
                function setting:GetValue() return db[key] end
                function setting:SetValue(value)
                    db[key] = value
                    if self.callback then self.callback(self, value) end
                end
                function setting:SetValueChangedCallback(callback) self.callback = callback end
                settingsByKey[key] = setting
                return setting
            end,
            CreateControlTextContainer = function()
                local options = {}
                return {
                    Add = function(_, value, label) options[#options + 1] = { value = value, label = label } end,
                    GetData = function() return options end,
                }
            end,
            CreateDropdown = function(owner, setting, getOptions)
                equal(owner, category)
                local options = getOptions()
                if setting == settingsByKey.repeatablePolicy then
                    equal(#options, 3) equal(options[1].value, "level") equal(options[3].value, "hide") return
                end
                if setting == settingsByKey.theme then
                    equal(#options, 3) equal(options[1].value, "graphite") equal(options[3].value, "midnight") return
                end
                if setting == settingsByKey.accentColor then
                    equal(#options, 5) equal(options[1].value, "theme") equal(options[5].value, "arcane") return
                end
                if setting == settingsByKey.navigatorLayout then
                    equal(#options, 2) equal(options[1].value, "guided") equal(options[2].value, "lists") return
                end
                if setting == settingsByKey.navigatorView then
                    equal(#options, 2) equal(options[1].value, "goal") equal(options[2].value, "all") return
                end
                if setting == settingsByKey.detailMode then
                    equal(#options, 2)
                    equal(options[1].value, "detailed")
                    equal(options[2].value, "compact")
                    return
                end
                equal(setting, settingsByKey.language)
                -- auto, Deutsch, English, then the added languages; Russian only on a Russian client.
                local values = {}
                for index, option in ipairs(options) do values[index] = option.value end
                equal(table.concat(values, ","), "auto,deDE,enUS,frFR,esES,itIT,ptBR")
            end,
            CreateCheckbox = function(owner, registeredSetting)
                equal(owner, category)
                equal(registeredSetting, settingsByKey[registeredSetting.key])
            end,
            RegisterInitializer = function()
                error("custom entries in the game's Options make WoW block IsUserOAuthed() during the Options search")
            end,
            CreateSliderOptions = function(minimum, maximum, step)
                if minimum == 360 then equal(maximum, 1000) equal(step, 20) return {SetLabelFormatter = noOp} end
                if minimum == 330 then equal(maximum, 640) equal(step, 10) return {SetLabelFormatter = noOp} end
                if minimum == 70 then equal(maximum, 130) equal(step, 10) return {SetLabelFormatter = function(_, _, formatValue) equal(formatValue(90), "90%") end} end
                if minimum == 80 then
                    equal(maximum, 140)
                    equal(step, 10)
                    return { SetLabelFormatter = noOp }
                end
                if minimum == 2 then
                    equal(maximum, 5)
                    equal(step, 1)
                    return { SetLabelFormatter = noOp }
                end
                if minimum == 50 then
                    equal(maximum, 1000)
                    equal(step, 50)
                    return { SetLabelFormatter = function(_, label, formatValue)
                        equal(label, 3)
                        equal(formatValue(200), "200 yd")
                    end }
                end
                equal(minimum, 0)
                equal(maximum, 100)
                equal(step, 5)
                return { SetLabelFormatter = function(_, label, formatValue)
                    equal(label, 3)
                    equal(formatValue(65), "65%")
                end }
            end,
            CreateSlider = function(owner, registeredSetting)
                equal(owner, category)
                equal(registeredSetting, settingsByKey[registeredSetting.key])
            end,
            RegisterAddOnCategory = function(owner) equal(owner, category) end,
            OpenToCategory = function(id) openedCategory = id end,
        },
        SlashCmdList = {},
        print = function(message) messages[#messages + 1] = message end,
    }, { __index = getfenv() })

    local firstAddon = loadAddon(env, true)
    local eventFrame = firstAddon.Frames.events
    local function fire(event, ...)
        assert(eventFrame.events[event], "Unregistered event " .. event)
        eventFrame.scripts.OnEvent(eventFrame, event, ...)
    end
    local function flush()
        equal(#timers, 1)
        table.remove(timers, 1)()
    end

    local function QuestLogMenuEntry(questID)
        local label, action
        questMenu({ questID = questID }, {
            CreateButton = function(_, text, callback) label, action = text, callback end,
        })
        return label, action
    end

    local function PinQuest(questID)
        local label, action = QuestLogMenuEntry(questID)
        equal(label, "Set as active in FQN")
        action()
    end

    fire("ADDON_LOADED", "UnrelatedAddon")
    equal(#frames, 1)
    env.CreateSettingsButtonInitializer = function(name, buttonText, callback, help, searchable)
        assert(name == "Reset window positions" or name == "Restore avoided objectives" or name == "Reset appearance and positions"
            or name == "Open session overview" or name == "Saved access points" or name == "Appearance preview" or name == "Open diagnostic report"
            or name == "Quest notepad" or name == "Quick introduction" or name == "Zone overview" or name == "Export regression case" or name == "Quest planning"
            or name == "Temporary feedback" or name == "Appearance profiles" or name == "Changes and undo" or name == "Quests after your level-up"
            or name == "Find quests" or name == "My quest tour" or name == "Copy problem report" or name == "Arrange interface")
        equal(buttonText, name)
        equal(searchable, true)
        return { name = name, callback = callback }
    end
    local sections = {}
    env.CreateSettingsListSectionHeaderInitializer = function(name)
        sections[#sections + 1] = name
        return { section = name }
    end
    local tooltip = { AddLine = noOp, Show = noOp }
    function tooltip:SetOwner(owner) self.owner = owner end
    function tooltip:IsOwned(owner) return self.owner == owner end
    function tooltip:SetText(text) self.text, self.lines = text, {} end
    function tooltip:AddLine(text) self.lines[#self.lines + 1] = text end
    function tooltip:Hide() self.owner, self.text = nil, nil end
    env.GameTooltip = tooltip
    fire("ADDON_LOADED", addonName)
    env.Minimap = createFrame()
    function env.Minimap:GetSize() return 198, 198 end
    function env.Minimap:GetEffectiveScale() return 0.5 end
    env.GetCursorPosition = function() return 250, 250 end
    fire("PLAYER_ENTERING_WORLD")
    local minimapButton = firstAddon.Frames.minimapButton
    local frameCount = #frames
    fire("PLAYER_ENTERING_WORLD")
    equal(#frames, frameCount)
    fire("QUEST_LOG_UPDATE")
    flush()
    local tracker = firstAddon.Frames.tracker
    local header, openSettings, close = tracker.header, tracker.settingsButton, tracker.closeButton
    local history, skip = tracker.historyButton, tracker.skipButton
    local content = tracker.content
    local title, objective = content.labels[1], content.labels[2]
    equal(reads, 1)
    equal(header.labels[2], nil) equal(tracker.version, "0.1.54")
    equal(#sections, 0, "no section headers in the game's Options")
    equal(tracker.backdropAlpha, 0.8)
    equal(env.ForeverQuestNavigatorDB.questieOfferRadius, 350)
    for _, key in ipairs({ "useQuestieKillLocations", "showQuestieOffers", "showDirectionArrow", "showQuestXP" }) do
        equal(env.ForeverQuestNavigatorDB[key], true)
    end
    equal(tracker:IsShown(), false)
    equal(env.ForeverQuestNavigatorDB.x, 0)
    equal(env.ForeverQuestNavigatorDB.includeElite, nil)
    equal(settingsByKey.includeElite, nil)
    equal(env.ForeverQuestNavigatorDB.currentZoneOnly, nil)
    equal(env.ForeverQuestNavigatorDB.sortByDistance, nil)
    equal(title.text, "No matching outdoor quests on the available maps.")
    equal(skip:IsShown(), false)
    equal(history.enabled, false)
    equal(history:IsShown(), false)

    local slash = env.SlashCmdList.FOREVERQUESTNAVIGATOR
    equal(minimapButton.point[2], env.Minimap)
    assert(minimapButton.icon, "Minimap button shows the compass icon")
    minimapButton:Click()
    equal(tracker:IsShown(), true)
    equal(env.ForeverQuestNavigatorDB.hidden, false)
    local resizeGrip
    for _, frame in ipairs(frames) do
        if frame.parent == content and frame.scripts.OnDragStart and frame.scripts.OnHide then
            resizeGrip = frame
        end
    end
    assert(resizeGrip)
    equal(resizeGrip:IsShown(), false)
    equal(tracker:GetWidth(), 352)
    local initialHeight = tracker:GetHeight()
    settingsByKey.allowTrackerResize:SetValue(true)
    equal(resizeGrip:IsShown(), true)
    resizeGrip.scripts.OnDragStart(resizeGrip)
    env.GetCursorPosition = function() return 50, 250 end
    resizeGrip.scripts.OnUpdate()
    equal(tracker:GetWidth(), 330)
    env.GetCursorPosition = function() return 500, 250 end
    resizeGrip.scripts.OnUpdate()
    equal(tracker:GetWidth(), 640)
    env.GetCursorPosition = function() return 274, 250 end
    resizeGrip.scripts.OnUpdate()
    equal(tracker:GetWidth(), 400)
    equal(env.ForeverQuestNavigatorDB.trackerWidth, 400)
    settingsByKey.allowTrackerResize:SetValue(false)
    equal(resizeGrip:IsShown(), false)
    equal(resizeGrip.scripts.OnUpdate, nil)
    equal(tracker:GetHeight(), initialHeight)
    env.GetCursorPosition = function() return 250, 250 end
    minimapButton:Click()
    equal(tracker:IsShown(), false)
    equal(env.ForeverQuestNavigatorDB.hidden, true)
    equal(env.ForeverQuestNavigatorDB.displayMode, "arrow")
    minimapButton:Click()
    equal(env.ForeverQuestNavigatorDB.displayMode, "off")
    equal(minimapButton:IsShown(), true)
    minimapButton.scripts.OnMouseDown(minimapButton, "LeftButton")
    minimapButton.scripts.OnDragStart(minimapButton)
    minimapButton.scripts.OnUpdate(minimapButton)
    minimapButton.scripts.OnDragStop(minimapButton)
    near(minimapButton.point[4], 0)
    near(minimapButton.point[5], 104)
    near(env.ForeverQuestNavigatorDB.minimapAngle, math.pi / 2)
    equal(minimapButton.scripts.OnUpdate, nil)
    minimapButton:Click()
    equal(tracker:IsShown(), false)
    minimapButton:Click("RightButton")
    equal(historyMenu.title, "Forever Quest Navigator")
    local settingsEntry
    for _, entry in ipairs(historyMenu.entries) do if entry.label == "Quick settings" then settingsEntry = entry end end
    assert(settingsEntry, "Minimap menu offers quick settings")
    settingsEntry.restore()
    local quickSettings
    for _, frame in ipairs(frames) do if frame.heading and frame.heading.text == "FQN settings" then quickSettings = frame end end
    assert(quickSettings and quickSettings:IsShown())
    quickSettings.native:Click()
    equal(openedCategory, category:GetID())
    equal(tracker:IsShown(), false)
    minimapButton.scripts.OnMouseDown(minimapButton, "LeftButton")
    minimapButton:Click()
    equal(tracker:IsShown(), true)
    openSettings:Click()
    equal(openedCategory, category:GetID())
    settingsByKey.opacityPercent:SetValue(65)
    equal(tracker.backdropAlpha, 0.65)
    equal(tracker.borderAlpha, 0.65)
    equal(tracker.alpha, nil)
    settingsByKey.opacityPercent:SetValue(100)
    equal(tracker.backdropAlpha, 1)
    settingsByKey.opacityPercent:SetValue(0)
    equal(tracker.backdropAlpha, 0)
    equal(tracker.borderAlpha, 0)
    header.scripts.OnDragStop()
    equal(env.ForeverQuestNavigatorDB.x, 100)
    equal(env.ForeverQuestNavigatorDB.y, 100 + tracker:GetHeight() / 2)
    close:Click()
    equal(env.ForeverQuestNavigatorDB.hidden, true)

    slash("status")
    equal(messages[1], "FQN | Questie: Not installed")
    loaded.Questie = true
    fire("ADDON_LOADED", "Questie")
    slash(" Status ")
    equal(messages[2], "FQN | Questie: Loaded")
    slash("settings")
    equal(openedCategory, category:GetID())
    equal(env.ForeverQuestNavigatorDB.language, "auto")
    settingsByKey.language:SetValue("enUS")
    equal(env.ForeverQuestNavigatorDB.language, "enUS")
    equal(messages[3], "FQN | Language saved. Type /reload to apply the change.")

    quests[1] = { questID = 1, level = 9, title = "Supplies" }
    quests[2] = { questID = 2, level = 8, title = "Wolves" }
    objectives[2] = { { text = "Wolves slain: 0/8" } }
    fire("QUEST_ACCEPTED", 2)
    fire("QUEST_LOG_UPDATE")
    flush()
    equal(reads, 2)
    equal(title.text, "[8] Wolves")
    local function FindGoal(owner, index)
        for _, candidate in ipairs(frames) do
            if (candidate.parent == owner or candidate.parent == owner.scrollBody) and candidate.goal and candidate.goal.index == index then return candidate end
        end
        error("Goal missing: " .. index)
    end
    equal(FindGoal(content, 1).label.text, "Wolves slain")
    equal(FindGoal(content, 1).counter.text, "0/8")

    objectives[2][1].text = "Wolves slain: 3/8"
    fire("QUEST_LOG_CRITERIA_UPDATE", 2)
    flush()
    equal(FindGoal(content, 1).label.text, "Wolves slain")
    equal(FindGoal(content, 1).counter.text, "3/8")

    complete[2] = true
    fire("QUEST_WATCH_UPDATE", 2)
    flush()
    equal(objective.text, "Ready to turn in")

    quests[2] = nil
    fire("QUEST_TURNED_IN", 2)
    fire("QUEST_REMOVED", 2)
    flush()
    equal(title.text, "[9] Supplies")
    equal(objective.text, "See the quest log for details.")

    quests[2] = { questID = 3, level = 7, title = "Elite wolves" }
    elite[3] = true
    fire("QUEST_ACCEPTED", 3)
    flush()
    equal(title.text, "[7] Elite wolves |cffffc447+|r")
    equal(skip:IsShown(), false)
    equal(history.enabled, false)

    tracker:OpenDetails() tracker.detailPanel.skip:Click()
    flush()
    equal(title.text, "[9] Supplies")
    equal(history.enabled, true)
    fire("QUEST_LOG_UPDATE")
    flush()
    equal(title.text, "[9] Supplies")

    tracker:OpenDetails() tracker.detailPanel.skip:Click()
    flush()
    equal(title.text, "No matching outdoor quests on the available maps.")
    equal(env.ForeverQuestNavigatorCharacterDB.skippedQuests[1].quest.title, "Supplies")
    equal(skip:IsShown(), false)
    equal(history.enabled, true)
    history:Click()
    equal(historyMenu.entries[1].label, "Restore all")
    historyMenu.entries[1].restore()
    flush()
    equal(title.text, "[7] Elite wolves |cffffc447+|r")
    equal(history.enabled, false)

    tracker:OpenDetails() tracker.detailPanel.skip:Click()
    flush()
    quests[2] = nil
    fire("QUEST_REMOVED", 3)
    flush()
    equal(history.enabled, false)
    quests[2] = { questID = 3, level = 7, title = "Elite wolves" }
    fire("QUEST_ACCEPTED", 3)
    flush()
    equal(title.text, "[7] Elite wolves |cffffc447+|r")

    pinsByMap = { [10] = { { questID = 1 } }, [20] = { { questID = 3 } } }
    fire("QUEST_POI_UPDATE")
    flush()
    equal(title.text, "[9] Supplies")
    currentMapID = 20
    fire("ZONE_CHANGED_NEW_AREA")
    flush()
    equal(title.text, "[7] Elite wolves |cffffc447+|r")
    currentMapID = 30
    fire("PLAYER_MAP_CHANGED", 20, 30)
    flush()
    equal(title.text, "No matching outdoor quests on the available maps.")
    currentMapID = nil
    fire("PLAYER_MAP_CHANGED", 30, 0)
    flush()
    equal(title.text, "Outdoor quest map unavailable.")

    env.C_QuestLog = nil
    fire("QUEST_LOG_UPDATE")
    flush()
    equal(title.text, "Quest log API unavailable.")
    equal(objective.text, "")

    env.C_QuestLog = api
    currentMapID = 10
    fire("QUEST_LOG_UPDATE")
    flush()
    tracker:OpenDetails() tracker.detailPanel.skip:Click()
    flush()
    equal(title.text, "No matching outdoor quests on the available maps.")

    settingsByKey.showQuestieOffers:SetValue(false)
    flush()
    local function FindTrackerButton(parent, text)
        for _, frame in ipairs(frames) do
            if (frame.parent == parent or frame.parent == parent.scrollBody) and frame.text == text then return frame end
        end
        error("Tracker button missing: " .. text)
    end
    local collapse = FindTrackerButton(tracker, "−")
    if not tracker:IsShown() then env.SlashCmdList.FOREVERQUESTNAVIGATOR("") end
    local expandedHeight = tracker:GetHeight()
    equal(collapse.text, "−")
    collapse:Click()
    equal(collapse.text, "+")
    equal(tracker:IsShown(), true)
    equal(content:IsShown(), true)
    equal(history:IsShown(), false)
    equal(tracker.point[1], "TOP")
    local collapsedHeight = tracker:GetHeight()
    assert(collapsedHeight < expandedHeight)
    equal(env.ForeverQuestNavigatorDB.collapsed, true)
    equal(settingsByKey.navigatorView:GetValue(), "goal")
    env.SlashCmdList.FOREVERQUESTNAVIGATOR("")

    env.GetLocale = function() return "deDE" end
    local reloadedAddon = loadAddon(env, true)
    -- What used to be buttons in the game's Options, reached the new way.
    env.OptionsAction = {
        resetPositions = function() env.SlashCmdList.FOREVERQUESTNAVIGATOR("reset") end,
        restoreObjectives = function() reloadedAddon.SettingsActions.restoreObjectives() end,
        resetAppearance = function() env.SlashCmdList.FOREVERQUESTNAVIGATOR("reset appearance") end,
        openSession = function() env.SlashCmdList.FOREVERQUESTNAVIGATOR("session") end,
        preview = function() reloadedAddon.ShowAppearancePreview(env.ForeverQuestNavigatorDB, reloadedAddon.SettingsController.catalog) end,
        accessManager = function() env.SlashCmdList.FOREVERQUESTNAVIGATOR("access") end,
        notepad = function() env.SlashCmdList.FOREVERQUESTNAVIGATOR("notes") end,
        introduction = function() reloadedAddon.ShowIntroduction(env.ForeverQuestNavigatorDB) end,
    }
    local named = reloadedAddon.Frames
    eventFrame = named.events
    fire("ADDON_LOADED", addonName)
    fire("PLAYER_ENTERING_WORLD")
    near(named.minimapButton.point[4], 0)
    near(named.minimapButton.point[5], 104)
    flush()
    equal(env.ForeverQuestNavigatorDB.includeElite, nil)
    local updatedTracker = named.tracker
    local updatedContent = updatedTracker.content
    equal(updatedContent.labels[1].text, "No matching outdoor quests on the available maps.")
    equal(updatedTracker.historyButton.enabled, true)

    local reloadedCollapse = FindTrackerButton(updatedTracker, "+")
    equal(reloadedCollapse.text, "+")
    equal(updatedContent:IsShown(), true)
    assert(updatedTracker:GetHeight() <= collapsedHeight)
    equal(updatedTracker:GetWidth(), 400)
    equal(env.ForeverQuestNavigatorDB.allowTrackerResize, false)
    equal(updatedTracker.backdropAlpha, 0)
    equal(env.ForeverQuestNavigatorDB.showQuestieOffers, false)
    local history = updatedTracker.historyButton
    updatedTracker:Show()
    reloadedCollapse:Click()
    equal(reloadedCollapse.text, "−")
    equal(updatedContent:IsShown(), true)
    equal(updatedTracker.point[1], "TOP")
    assert(updatedTracker:GetHeight() <= expandedHeight)
    equal(env.ForeverQuestNavigatorDB.collapsed, false)
    updatedTracker:Hide()
    env.SlashCmdList.FOREVERQUESTNAVIGATOR("")
    history:Click()
    equal(historyMenu.entries[2].label, "[9] Supplies")
    historyMenu.entries[2].restore()
    flush()
    equal(updatedContent.labels[1].text, "[9] Supplies")
    equal(env.ForeverQuestNavigatorCharacterDB.skippedQuests[1], nil)
    env.SlashCmdList.FOREVERQUESTNAVIGATOR("")
    local auto = updatedTracker.autoButton
    local activeCheckbox = updatedTracker.skipButton
    local rowOne, rowTwo = updatedTracker.acceptedRows[1], updatedTracker.acceptedRows[2]
    local arrow = updatedTracker.activeArrow
    local activeDistance = updatedContent.labels[3]
    title, objective = updatedContent.labels[1], updatedContent.labels[2]
    currentMapID = 10
    quests[3] = { questID = 4, level = 5, title = "Local patrol" }
    quests[4] = { questID = 5, level = 11, title = "Local courier" }
    quests[5] = { questID = 6, level = 12, title = "Local harvest" }
    pinsByMap[10] = { { questID = 1 }, { questID = 4, x = 0.5, y = 0.5 },
        { questID = 5, x = 0.55, y = 0.75 }, { questID = 6 } }
    fire("QUEST_LOG_UPDATE")
    flush()
    equal(title.text, "[5] Local patrol")
    equal(rowOne.label.text, "[9] Supplies")
    equal(rowTwo.label.text, "[11] Local courier")
    equal(auto.enabled, false)
    equal(auto:IsShown(), false)
    equal(distanceTicker, nil)
    env.SlashCmdList.FOREVERQUESTNAVIGATOR("")
    equal(activeDistance.text, "~250 yd")
    equal(rowOne.distance.text, "~325 yd")
    equal(rowTwo.distance.text, "—")
    local readsBeforeTick = reads
    local navigation
    for _, frame in ipairs(frames) do
        if frame.parent == env.UIParent and frame.point and frame.point[1] == "TOP"
            and frame.point[2] == env.UIParent and frame.point[3] == "TOP" then
            navigation = frame
        end
    end
    assert(navigation)
    equal(env.ForeverQuestNavigatorDB.showScreenArrow, true)
    equal(navigation:IsShown(), true)
    equal(navigation.title.text, "[5] Local patrol")
    navigation.title.truncated = true
    navigation.scripts.OnEnter(navigation)
    equal(tooltip.text, "[5] Local patrol")
    navigation.scripts.OnLeave(navigation)
    navigation.title.truncated = false
    rowOne.scripts.OnEnter(rowOne)
    equal(tooltip.text, rowOne.label.text)
    assert(tooltip.lines[1]:find("Known target", 1, true))
    rowOne.label.truncated = true
    rowOne.scripts.OnEnter(rowOne)
    equal(tooltip.text, rowOne.label.text)
    rowOne.scripts.OnLeave(rowOne)
    rowOne.label.truncated = false
    equal(navigation.distance.text, "250 yd")
    near(navigation.arrow.lines[1].tipX, 12.8)
    equal(arrow:IsShown(), false)
    equal(navigation.textures[1].colorAlpha, 0)
    settingsByKey.opacityPercent:SetValue(65)
    equal(navigation.textures[1].colorAlpha, 0.65)
    equal(navigation.alpha, nil)
    navigation.scripts.OnDragStart(navigation)
    function navigation:GetCenter() return 480, 360 end
    navigation.scripts.OnDragStop(navigation)
    equal(navigation.point[1], "CENTER")
    equal(navigation.point[4], 80)
    equal(navigation.point[5], 60)
    equal(env.ForeverQuestNavigatorDB.screenArrowX, 80)
    equal(env.ForeverQuestNavigatorDB.screenArrowY, 60)
    local moveCount = navigation.startedMoving
    settingsByKey.lockNavigationPosition:SetValue(true)
    navigation.scripts.OnDragStart(navigation)
    equal(navigation.startedMoving, moveCount)
    settingsByKey.lockNavigationPosition:SetValue(false)
    settingsByKey.lockTrackerPosition:SetValue(true)
    local reloadedHeader = updatedTracker.header
    local trackerMoves = updatedTracker.startedMoving
    reloadedHeader.scripts.OnDragStart()
    equal(updatedTracker.startedMoving, trackerMoves)
    settingsByKey.lockTrackerPosition:SetValue(false)
    env.OptionsAction.resetPositions()
    equal(env.ForeverQuestNavigatorDB.x, 0)
    equal(env.ForeverQuestNavigatorDB.screenArrowX, nil)
    equal(navigation.point[1], "TOP")
    equal(navigation.point[5], -80)

    settingsByKey.showScreenArrow:SetValue(false)
    equal(navigation:IsShown(), false)
    equal(arrow:IsShown(), true)
    near(arrow.lines[1].tipX, 8)
    near(arrow.lines[1].tipY, 0)
    facing = 3 * math.pi / 2
    directionTicker.tick()
    near(arrow.lines[1].tipX, 0)
    near(arrow.lines[1].tipY, 8)
    settingsByKey.showScreenArrow:SetValue(true)
    equal(arrow:IsShown(), false)
    near(navigation.arrow.lines[1].tipY, 12.8)

    settingsByKey.showDirectionArrow:SetValue(false)
    equal(arrow:IsShown(), false)
    equal(navigation:IsShown(), false)
    equal(directionTicker.cancelled, true)
    equal(distanceTicker.cancelled, nil)
    settingsByKey.showDirectionArrow:SetValue(true)
    equal(arrow:IsShown(), false)
    equal(navigation:IsShown(), true)

    inInstance = true
    directionTicker.tick()
    equal(arrow:IsShown(), false)
    distanceTicker.tick()
    equal(directionTicker.cancelled, true)
    inInstance = false
    playerX = 0.375
    distanceTicker.tick()
    equal(activeDistance.text, "~125 yd")
    equal(navigation.distance.text, "125 yd")
    equal(navigation:IsShown(), true)
    equal(arrow:IsShown(), false)
    equal(reads, readsBeforeTick)
    local reloadedMinimap = named.minimapButton
    settingsByKey.showScreenArrow:SetValue(false)
    reloadedMinimap:Click()
    equal(updatedTracker:IsShown(), false)
    equal(env.ForeverQuestNavigatorDB.displayMode, "arrow")
    equal(navigation:IsShown(), true)
    equal(distanceTicker.cancelled, nil)
    equal(directionTicker.cancelled, nil)
    reloadedMinimap:Click()
    equal(env.ForeverQuestNavigatorDB.displayMode, "off")
    equal(navigation:IsShown(), false)
    reloadedMinimap:Click()
    equal(updatedTracker:IsShown(), true)
    env.SlashCmdList.FOREVERQUESTNAVIGATOR("")
    equal(navigation:IsShown(), false)
    equal(distanceTicker.cancelled, true)
    equal(directionTicker.cancelled, true)

    settingsByKey.showScreenArrow:SetValue(false)
    env.SlashCmdList.FOREVERQUESTNAVIGATOR("")
    rowOne:Click()
    equal(openedMap, 10)
    equal(selectedQuest, 5)
    equal(title.text, "[5] Local patrol")
    equal(auto:IsShown(), false)
    PinQuest(5)
    flush()
    equal(title.text, "[11] Local courier")
    equal(rowOne.label.text, "[5] Local patrol")
    equal(auto.enabled, true)
    equal(auto:IsShown(), true)
    objectives[5] = { { text = "Letters delivered: 1/2" } }
    fire("QUEST_LOG_UPDATE")
    flush()
    equal(title.text, "[11] Local courier")
    equal(FindGoal(updatedContent, 1).label.text, "Letters delivered")

    updatedTracker.detailPanel:Hide()
    rowOne.detailButton:Click() updatedTracker.detailPanel.skip:Click()
    flush()
    equal(title.text, "[11] Local courier")
    equal(rowOne.label.text, "[9] Supplies")
    equal(rowTwo.label.text, "[12] Local harvest")
    equal(history.text, "Skipped (1)")
    updatedTracker:OpenDetails() updatedTracker.detailPanel.skip:Click()
    flush()
    equal(title.text, "[9] Supplies")
    equal(rowOne.label.text, "[12] Local harvest")
    equal(rowTwo:IsShown(), false)
    equal(auto.enabled, false)

    history:Click()
    equal(historyMenu.title, "Skipped quests")
    equal(historyMenu.entries[1].label, "Restore all")
    equal(historyMenu.entries[2].label, "[11] Local courier")
    equal(historyMenu.entries[3].label, "[5] Local patrol")
    historyMenu.entries[3].restore()
    flush()
    equal(title.text, "[5] Local patrol")
    equal(history.text, "Skipped (1)")

    PinQuest(1)
    flush()
    equal(title.text, "[9] Supplies")
    auto:Click()
    flush()
    equal(title.text, "[5] Local patrol")
    PinQuest(1)
    flush()
    currentMapID = 20
    fire("PLAYER_MAP_CHANGED", 10, 20)
    flush()
    equal(title.text, "[9] Supplies")
    equal(rowOne.label.text, "[7] Elite wolves |cffffc447+|r")
    local clearLabel, clearPin = QuestLogMenuEntry(1)
    equal(clearLabel, "Resume FQN auto select")
    clearPin()
    flush()
    equal(title.text, "[7] Elite wolves |cffffc447+|r")
    currentMapID = 10
    fire("PLAYER_MAP_CHANGED", 20, 10)
    flush()
    equal(title.text, "[5] Local patrol")

    playerX = 0.35
    pinsByMap[10][4] = { questID = 6, x = 0.25, y = 0.5 }
    fire("QUEST_POI_UPDATE")
    flush()
    equal(title.text, "[12] Local harvest")
    equal(activeDistance.text, "~100 yd")
    equal(rowOne.label.text, "[5] Local patrol")
    equal(rowTwo.label.text, "[9] Supplies")

    readsBeforeTick = reads
    playerX = 0.38
    distanceTicker.tick()
    equal(title.text, "[12] Local harvest")
    playerX = 0.42
    distanceTicker.tick()
    equal(title.text, "[5] Local patrol")
    equal(activeDistance.text, "~80 yd")
    equal(reads, readsBeforeTick)

    PinQuest(6)
    flush()
    equal(title.text, "[12] Local harvest")
    settingsByKey.showScreenArrow:SetValue(true)
    pinsByMap[10][4] = { questID = 6 }
    fire("QUEST_POI_UPDATE")
    flush()
    equal(navigation:IsShown(), true)
    equal(navigation.status.text, "Target position unknown")
    equal(navigation.arrow:IsShown(), false)
    pinsByMap[10][4] = { questID = 6, x = 0.25, y = 0.5 }
    playerX = 0.25
    fire("QUEST_POI_UPDATE")
    flush()
    equal(navigation.status.text, "Destination reached; check the quest log for the next action")
    equal(navigation.arrow:IsShown(), false)
    settingsByKey.showScreenArrow:SetValue(false)
    playerX = 0.48
    distanceTicker.tick()
    equal(title.text, "[12] Local harvest")
    auto:Click()
    flush()
    equal(title.text, "[5] Local patrol")

    -- Questie provides a local location for an accepted quest with no native pin.
    local ready
    equal(updatedTracker:IsVisible(), true)
    env._G = env
    env.UnitLevel = function() return 10 end
    env.Questie = { ICON_TYPE_SLAY = 1, API = { RegisterOnReady = function(callback) ready = callback end } }
    api.IsOnQuest = function(id) return id == 7 end
    api.IsQuestFlaggedCompleted = function(id) return id == 91 end
    quests = { { questID = 7, level = 9, title = "Boars" } }
    pinsByMap[10] = {}
    objectives[7] = {
        { finished = true, type = "monster", text = "Wolves slain: 8/8" },
        { type = "monster", text = "Boars slain: 0/8" },
    }
    playerX = 0.5
    facing = 0
    local spawn = { Icon = 1, Spawns = {
        [100] = { { 60, 50 }, { 55, 50 }, { 51, 50, 3 }, { -1, -1 } },
        [200] = { { 50.1, 50 } },
    } }
    local kill = { Type = "monster", Id = 3 }
    local cachedKill = { Type = "monster", Id = 3, spawnList = { [3] = spawn } }
    local activeQuest = { ObjectiveData = { [2] = kill }, Objectives = { [2] = cachedKill } }
    local framesByID = {}
    local modules = {
        ActiveQuests = { Get = function(id) return id == 7 and { quest = activeQuest } end },
        ZoneDB = { GetUiMapIdByAreaId = function(_, id) return id / 10 end },
        Phasing = { IsSpawnVisible = function(phase) return phase ~= 3 end },
        QuestieMap = { questIdFrames = framesByID },
    }
    env.QuestieLoader = { ImportModule = function(_, name) return assert(modules[name]) end }
    local function AddOffer(id, name, x, requiredLevel, starterType, questLevel)
        local frameName = "QuestieTestFrame" .. id
        framesByID[id] = { [frameName] = frameName }
        env[frameName] = { UiMapID = 10, x = x, y = 50, miniMapIcon = false, data = {
            Type = "available", Id = id, StarterType = starterType,
            QuestData = { name = name, requiredLevel = requiredLevel, level = questLevel },
        } }
    end
    AddOffer(7, "Already accepted", 50, 1)
    AddOffer(91, "Completed", 51, 1)
    AddOffer(92, "Level locked", 51, 11)
    AddOffer(93, "Item start", 52, 1, "itemFromMonster")
    AddOffer(94, "Near quest", 55, 1, nil, 8)
    AddOffer(95, "Distant quest", 90, 1)
    AddOffer(96, "Other nearby quest", 56, 1, nil, 10)

    fire("ADDON_LOADED", "Questie")
    env.Questie.API.isReady = true
    ready()
    flush()
    equal(title.text, "[9] Boars")
    local function Goal(index)
        return FindGoal(updatedContent, index)
    end
    equal(Goal(1).label.text, "Wolves slain")
    equal(Goal(1).goal.selectable, false)
    equal(Goal(1):IsShown(), false)
    local finished = FindTrackerButton(updatedContent, "+  1 completed objective")
    finished:Click()
    equal(Goal(1):IsShown(), true)
    equal(finished.text, "−  1 completed objective")
    Goal(1).label.truncated = true
    Goal(1).scripts.OnEnter(Goal(1))
    equal(tooltip.text, "Wolves slain: 8/8")
    finished:Click()
    equal(Goal(1):IsShown(), false)
    equal(tooltip.text, nil)
    equal(Goal(2).label.text, "Boars slain")
    equal(Goal(2).indicator.text, "")
    assert(Goal(2).caption.text:find("Current objective · ", 1, true) == 1)
    equal(activeDistance.point[2], Goal(2))
    equal(navigation.goal.text, "Boars slain: 0/8")
    equal(activeDistance.text, "~50 yd")
    local areaFrame
    for _, frame in ipairs(frames) do
        if frame.parent == updatedTracker.scrollBody and frame.SetData then areaFrame = frame end
    end
    assert(areaFrame)
    local areaHeader
    for _, frame in ipairs(frames) do
        if frame.parent == areaFrame and frame.text and frame.text:find("Here:", 1, true) then areaHeader = frame end
    end
    assert(areaHeader)
    equal(areaHeader.text, "+ Here: 1 objective · 0 turn-ins")
    equal(arrow:IsShown(), false)
    equal(navigation.status.text, "In a nearby quest spawn area · enemies may be present")
    objectives[7][3] = { type = "item", text = "Supplies collected: 0/3" }
    activeQuest.ObjectiveData[3] = { Type = "item", Id = 8 }
    activeQuest.Objectives[3] = { Type = "item", Id = 8,
        spawnList = { [51] = { Spawns = { [100] = { { 35, 50 } } } } } }
    fire("QUEST_LOG_CRITERIA_UPDATE", 7)
    flush()
    equal(activeDistance.text, "~50 yd")
    equal(areaHeader.text, "+ Here: 2 objectives · 0 turn-ins")
    areaHeader:Click()
    equal(env.ForeverQuestNavigatorDB.areaOverviewExpanded, true)
    local groupRow
    for _, frame in ipairs(frames) do
        if frame.parent == areaFrame and frame.group then groupRow = frame break end
    end
    if groupRow then groupRow:Click() end
    local areaRow
    for _, frame in ipairs(frames) do
        if frame.parent == areaFrame and frame.entry then areaRow = frame end
    end
    equal(areaRow.entry.quest.id, 7)
    equal(areaRow.entry.objectives, 2)
    areaRow:Click()
    equal(selectedQuest, 7)
    equal(title.text, "[9] Boars")
    areaHeader:Click()
    Goal(2):Click("RightButton")
    equal(activeDistance.text, "~150 yd")
    equal(Goal(2).goal.avoided, true)
    equal(Goal(3).indicator.text, "")
    equal(navigation.notice.text, "New navigation target")
    equal(areaHeader.text, "+ Here: 1 objective · 0 turn-ins")
    Goal(3):Click("RightButton")
    equal(activeDistance.text, "—")
    equal(navigation.status.text, "All known objectives are temporarily avoided")
    equal(areaFrame:IsShown(), false)
    env.OptionsAction.restoreObjectives()
    equal(activeDistance.text, "~50 yd")
    equal(Goal(2).goal.avoided, false)
    equal(areaHeader.text, "+ Here: 2 objectives · 0 turn-ins")
    navigation.scripts.OnUpdate(navigation, 5)
    equal(navigation.notice:IsShown(), false)
    Goal(3):Click()
    equal(activeDistance.text, "~150 yd")
    equal(navigation.goal.text, "Supplies collected: 0/3")
    assert(Goal(3).caption.text:find("Current objective · Fixed · ", 1, true) == 1)
    equal(activeDistance.point[2], Goal(3))
    local resetObjective = FindTrackerButton(updatedContent, "Back to automatic")
    equal(resetObjective:IsShown(), true)
    resetObjective:Click()
    equal(resetObjective:IsShown(), false)
    equal(activeDistance.text, "~50 yd")
    playerX = 0.44
    distanceTicker.tick()
    equal(Goal(2).indicator.text, "")
    equal(activeDistance.text, "~110 yd")
    playerX = 0.37
    distanceTicker.tick()
    equal(activeDistance.text, "~20 yd")
    equal(arrow:IsShown(), false)
    playerX = 0.5
    distanceTicker.tick()
    equal(activeDistance.text, "~50 yd")
    equal(arrow:IsShown(), false)
    Goal(2):Click()
    assert(Goal(2).caption.text:find("Current objective · Fixed · ", 1, true) == 1)
    objectives[7][2].finished = true
    fire("QUEST_LOG_CRITERIA_UPDATE", 7)
    flush()
    equal(Goal(2).goal.selectable, false)
    equal(Goal(2):IsShown(), false)
    equal(finished.text, "+  2 completed objectives")
    equal(Goal(3).indicator.text, "")
    equal(resetObjective:IsShown(), false)
    equal(activeDistance.text, "~150 yd")
    near(arrow.lines[1].tipX, -8)

    quests[2] = { questID = 8, level = 10, title = "Companion quest" }
    api.IsOnQuest = function(id) return id == 7 or id == 8 end
    pinsByMap[10] = { { questID = 8, x = 0.2, y = 0.5 } }
    fire("QUEST_LOG_UPDATE")
    flush()
    local nearby = updatedTracker.nearbyStopsButton
    equal(nearby.text, "+ 1 other target nearby")
    nearby:Click()
    equal(historyMenu.entries[1].label, "[10] Companion quest · ~150 yd")
    local offersHeading = updatedContent.labels[5]
    updatedTracker:RenderNearbyOffers({ { title = "New quest", yards = 70 } })
    rowOne.routeButton:Click()
    local headingTop = -offersHeading.point[2].point[3]
    local rowBottom = -rowOne.point[3] + rowOne:GetHeight()
    assert(headingTop - rowBottom >= 8)
    updatedTracker:RenderNearbyOffers()
    updatedTracker.detailPanel:Hide()
    rowOne.detailButton:Click() updatedTracker.detailPanel.skip:Click()
    flush()
    equal(nearby:IsShown(), false)
    quests[2], objectives[7][3], objectives[7][2].finished = nil, nil, nil
    api.IsOnQuest = function(id) return id == 7 end
    pinsByMap[10] = {}
    fire("QUEST_REMOVED", 8)
    settingsByKey.useQuestieKillLocations:SetValue(false)
    flush()
    equal(title.text, "No matching outdoor quests on the available maps.")
    settingsByKey.useQuestieKillLocations:SetValue(true)
    flush()
    equal(title.text, "[9] Boars")
    local offer = updatedContent.labels[5]
    equal(offer:IsShown(), false)
    settingsByKey.showQuestieOffers:SetValue(true)
    flush()
    equal(offer.text, "−  Pickups nearby / near destination (3)")
    equal(offer:IsShown(), true)
    local firstOffer, secondOffer = updatedTracker.offerRows[1], updatedTracker.offerRows[2]
    equal(firstOffer.label.text, "[10] Other nearby quest")
    equal(secondOffer.label.text, "[8] Near quest")
    equal(firstOffer.distance.text, "Pickup ~60 yd")
    equal(firstOffer.checkbox, nil)
    equal(firstOffer.recommendation:IsShown(), false)
    local offersToggle = offer.point[2]
    offersToggle:Click()
    equal(offer.text, "+  Pickups nearby / near destination (3)")
    equal(firstOffer:IsShown(), false)
    equal(env.ForeverQuestNavigatorDB.offersCollapsed, true)
    offersToggle:Click()
    equal(firstOffer:IsShown(), true)
    near(firstOffer.arrow.lines[1].tipX, 6)
    local offerSpawns = { [94] = 90, [95] = 54, [96] = 55, [98] = 52 }
    env.LibQuestieDB = {
        Quest = {
            triggerEnd = function(id)
                local x = offerSpawns[id]
                if x then return { "Target", { [100] = { { x, 50 } } } } end
            end,
            objectives = function() return {} end,
        },
    }
    env.UnitXP, env.UnitXPMax = function() return 1000 end, function() return 4000 end
    modules.QuestXP = { GetQuestLogRewardXP = function(_, id) if id == 96 then return 2400 end end }
    AddOffer(98, "Too high nearby", 51, 1, nil, 13)
    settingsByKey.questieOfferRadius:SetValue(1000)
    flush()
    equal(firstOffer.label.text, "[10] Other nearby quest")
    equal(firstOffer.details.text, "Target: Westfall · ~2400 XP · Accept before leaving")
    assert(firstOffer.fullDetails:find("Target: Westfall", 1, true))
    assert(firstOffer.fullDetails:find("~10 yd", 1, true))
    equal(firstOffer.recommendation:IsShown(), true)
    firstOffer.scripts.OnEnter(firstOffer)
    equal(tooltip.text, "[10] Other nearby quest")
    equal(firstOffer.measurement.recommendationReason, "nearTarget")
    near(firstOffer.measurement.journeyYards, 70)
    env.QuestieTestFrame96.data.QuestData.level = nil
    fire("QUEST_LOG_UPDATE")
    flush()
    equal(firstOffer.measurement.id, 96)
    equal(firstOffer.measurement.recommended, nil)
    assert(firstOffer.fullDetails:find("~10 yd", 1, true))
    env.QuestieTestFrame96.data.QuestData.level = 10
    fire("QUEST_LOG_UPDATE")
    flush()
    equal(firstOffer.measurement.recommended, true)
    local originalMarker = reloadedAddon.ShowQuestMapMarker
    local offerMarker
    reloadedAddon.ShowQuestMapMarker = function(target) offerMarker = target end
    local beforeOfferTitle = title.text
    local beforeSelected = selectedQuest
    firstOffer:Click()
    equal(openedMap, 10)
    near(offerMarker.x, 0.56)
    equal(selectedQuest, beforeSelected)
    equal(title.text, beforeOfferTitle)
    reloadedAddon.ShowQuestMapMarker = originalMarker
    do
    local hiddenID = firstOffer.measurement.id
    assert(reloadedAddon.SkipCurrentOffer(hiddenID, "hide"))
    flush()
    equal(env.ForeverQuestNavigatorCharacterDB.hiddenOffers[hiddenID].id, hiddenID)
    equal(env.ForeverQuestNavigatorCharacterDB.skippedQuests[hiddenID], nil)
    local hiddenPickups = reloadedAddon.OpenAdventure("hiddenOffers")
    equal(hiddenPickups.rows[1].entry.quest.id, hiddenID)
    hiddenPickups.rows[1].choose:Click() reloadedAddon.UI.ToolHub.root.close:Click()
    flush()
    equal(env.ForeverQuestNavigatorCharacterDB.hiddenOffers[hiddenID], nil)
    equal(firstOffer.measurement.id, hiddenID)
    assert(reloadedAddon.SkipCurrentOffer(hiddenID, "later"))
    flush()
    equal(env.ForeverQuestNavigatorCharacterDB.laterQuests[hiddenID].when, "round")
    assert(reloadedAddon.Undo:Undo()) flush()
    equal(env.ForeverQuestNavigatorCharacterDB.laterQuests[hiddenID], nil)
    equal(firstOffer.measurement.id, hiddenID)
    local previewWindow = reloadedAddon.OpenExcursionFromArea()
    local previewPlan, pickupID = previewWindow.plan
    for _, stop in ipairs(previewPlan.stops) do if stop.action == "accept" then pickupID = stop.quest.id break end end
    assert(pickupID)
    local previousCount = #previewPlan.stops
    local oldOnQuest = api.IsOnQuest
    api.IsOnQuest = function(id) return id == pickupID or oldOnQuest(id) end
    equal(reloadedAddon.SkipOfferStep(previewPlan, pickupID, "once"), false)
    equal(#previewPlan.stops, previousCount)
    api.IsOnQuest = oldOnQuest
    assert(reloadedAddon.SkipOfferStep(previewPlan, pickupID, "once"))
    equal(reloadedAddon.OfferUndoAvailable(previewPlan), true)
    for _, stop in ipairs(previewPlan.stops) do assert(stop.quest.id ~= pickupID) end
    assert(reloadedAddon.Undo:Undo()) equal(#previewPlan.stops, previousCount)
    reloadedAddon.UI.ToolHub.root.close:Click()
    flush()
    end
    equal(secondOffer.recommendation:IsShown(), true)
    equal(secondOffer.measurement.beforeDeparture, true)
    equal(firstOffer.distance.text, "Pickup ~60 yd")
    equal(updatedTracker.offerRows[3].label.text, "Distant quest")
    reloadedCollapse:Click()
    equal(firstOffer:IsShown(), false)
    equal(secondOffer:IsShown(), false)
    equal(title:IsShown(), true)
    equal(objective:IsShown(), false)
    equal(updatedContent:IsShown(), true)
    reloadedCollapse:Click()
    equal(firstOffer:IsShown(), true)
    equal(secondOffer:IsShown(), true)
    env.LibQuestieDB, env.UnitXP, env.UnitXPMax, framesByID[98] = nil, nil, nil, nil
    settingsByKey.questieOfferRadius:SetValue(200)
    flush()

    playerX = 0.25
    questieTicker.tick()
    flush()
    equal(offer:IsShown(), true)
    equal(firstOffer.measurement.routePickup, true)
    complete[7] = true
    pinsByMap[10] = { { questID = 7, x = 0.1, y = 0.5 } }
    fire("QUEST_LOG_UPDATE")
    flush()
    equal(objective.text, "Ready to turn in")
    equal(finished.text, "+  1 completed objective")
    equal(navigation.notice.text, "Quest ready to turn in")
    equal(activeDistance.text, "~150 yd")
    near(arrow.lines[1].tipX, -8)

    -- A is closer, but B's second follow-up returns to A.
    env.bit = { band = function() return 0 end }
    env.UnitRace = function() return "Human", "Human", 1 end
    env.UnitClass = function() return "Mage", "MAGE", 8 end
    local records = {
        [72] = { finishedBy = { { 2 } }, childQuests = { 73 } },
        [73] = { name = "Middle stop", startedBy = { { 2 } }, finishedBy = { { 3 } }, preQuestSingle = { 72 }, nextQuestInChain = 74 },
        [74] = { name = "Back to A", startedBy = { { 3 } }, finishedBy = { { 4 } }, preQuestGroup = { 73, 72 }, childQuests = { 75 } },
        [75] = { startedBy = { { 4 } }, finishedBy = { { 3 } }, preQuestSingle = { 74 } },
    }
    local questDB = setmetatable({ Get = function(id, field) return (records[id] or {})[field] end }, {
        __index = function(_, key)
            return function(id)
                local value = (records[id] or {})[key]
                if key == "requiredLevel" then return 5 end
                if key == "objectives" then return {} end
                return value
            end
        end,
    })
    local npcX = { [2] = 30, [3] = 41, [4] = 60 }
    env.LibQuestieDB = { Quest = questDB, Npc = { spawns = function(id) return { [100] = { { npcX[id], 50 } } } end } }
    playerX = 0.5
    api.IsOnQuest = function(id) return id == 71 or id == 72 end
    complete[71], complete[72] = true, true
    quests = { { questID = 71, level = 9, title = "Stop A" }, { questID = 72, level = 10, title = "Stop B" } }
    pinsByMap[10] = { { questID = 71, x = 0.6, y = 0.5 }, { questID = 72, x = 0.3, y = 0.5 } }
    fire("QUEST_LOG_UPDATE")
    flush()
    local routeNote = updatedContent.labels[6]
    equal(title.text, "[10] Stop B")
    equal(rowOne.label.text, "[9] Stop A")
    equal(routeNote.text, "Follow-up 2 saves ~200 yd")
    local heightWithRoute = updatedTracker.height
    local topWithRoute = updatedTracker.point[5]
    local routeToggle, routeDetails = updatedTracker.routeToggle, updatedTracker.routeDetails
    equal(routeDetails:IsShown(), false)
    equal(updatedTracker.routeMap:IsShown(), true)
    local alternativesHeading = updatedContent.labels[4]
    equal(alternativesHeading.text, "−  Other active quests (1)")
    local alternativesToggle = alternativesHeading.point[2]
    alternativesToggle:Click()
    equal(alternativesHeading.text, "+  Other active quests (1)")
    equal(rowOne:IsShown(), false)
    equal(env.ForeverQuestNavigatorDB.alternativesCollapsed, true)
    alternativesToggle:Click()
    equal(rowOne:IsShown(), true)
    routeToggle:Click()
    equal(routeDetails:IsShown(), true)
    assert(routeDetails.text:find("Turn in Stop B\nFollow-up 1: Middle stop\nFollow-up 2: Back to A\nSame visit: Stop A", 1, true))
    assert(not routeDetails.text:find("Estimated:", 1, true))
    equal(updatedTracker.height, heightWithRoute)
    assert(updatedTracker.detailPanel:IsShown())
    equal(updatedTracker.point[5], topWithRoute)
    routeToggle:Click()
    equal(updatedTracker.height, heightWithRoute)
    near(arrow.lines[1].tipX, -8)
    PinQuest(71)
    flush()
    equal(title.text, "[9] Stop A")
    equal(routeNote:IsShown(), false)
    equal(routeNote.text, "Manually selected · automatic choice paused")
    equal(routeToggle:IsShown(), true)
    auto:Click()
    flush()
    equal(title.text, "[10] Stop B")
    records[74].preQuestGroup = { 73, 999 }
    fire("QUEST_TURNED_IN", 999)
    flush()
    equal(title.text, "[9] Stop A")
    equal(routeNote:IsShown(), false)
    equal(routeNote.text, "Ready to turn in")

    local combat = false
    env.InCombatLockdown = function() return combat end

    -- Player is close to the next zone. Quest distance uses shared world
    -- coordinates even when the player has no position on that zone's map.
    env.LibQuestieDB = nil
    env.CreateVector2D = function(x, y) return { x = x, y = y } end
    env.C_Map.GetMapInfo = function(id)
        if id == 1 then return { mapType = mapType.Continent } end
        local names = { [10] = "Current zone", [20] = "Neighbor zone", [1416] = "Alteracgebirge", [1422] = "Westliche Pestländer" }
        return { mapType = mapType.Zone, parentMapID = 1, name = names[id] }
    end
    env.C_Map.GetMapChildrenInfo = function(id, mapKind, all)
        equal(id, 1)
        equal(mapKind, mapType.Zone)
        equal(all, true)
        return { { mapID = 10 }, { mapID = 20 }, { mapID = 30 } }
    end
    env.C_Map.GetWorldPosFromMapPos = function(id, position)
        return id == 30 and 2 or 1, {
            x = -position.y * 500,
            y = (id == 20 and -1000 or 0) - position.x * 1000,
        }
    end
    env.C_Map.GetPlayerMapPosition = function(id)
        if id == 10 then return { x = playerX, y = 0.5 } end
    end
    api.IsOnQuest = function() return true end
    complete[71], complete[72] = false, false
    quests = {
        { questID = 71, level = 10, title = "Same zone" },
        { questID = 72, level = 11, title = "Over the border" },
        { questID = 76, level = 9, title = "Different world" },
    }
    playerX = 0.98
    pinsByMap = {
        [10] = { { questID = 71, x = 0.70, y = 0.5 } },
        [20] = { { questID = 72, x = 0.03, y = 0.5 } },
        [30] = { { questID = 76, x = 0.98, y = 0.5 } },
    }
    fire("QUEST_POI_UPDATE")
    flush()
    equal(title.text, "[11] Over the border")
    local activeZone = updatedContent.labels[8]
    equal(activeZone.text, "Neighbor zone")
    equal(activeDistance.text, "~50 yd")
    equal(rowTwo.distance.text, "—")
    near(arrow.lines[1].tipX, 8)
    quests[2].level = 17
    fire("QUEST_LOG_UPDATE")
    flush()
    equal(title.text, "[10] Same zone")
    complete[72] = true
    fire("QUEST_LOG_UPDATE")
    flush()
    equal(title.text, "[17] Over the border")
    local questMapButton = updatedTracker.questMap
    questMapButton:Click()
    equal(openedMap, 20)
    equal(selectedQuest, 72)
    equal(pingedQuest, 72)

    records[74].preQuestGroup = { 73, 72 }
    api.IsOnQuest = function(id) return id == 71 or id == 72 end
    env.LibQuestieDB = { Quest = questDB, Npc = { spawns = function(id)
        if id == 4 then return { [200] = { { 3, 50 } } } end
        return { [100] = { { id == 2 and 80 or 88, 50 } } }
    end } }
    quests = { { questID = 71, level = 10, title = "A in the next zone" },
        { questID = 72, level = 10, title = "B in this zone" } }
    complete[71] = true
    pinsByMap = {
        [10] = { { questID = 72, x = 0.80, y = 0.5 } },
        [20] = { { questID = 71, x = 0.03, y = 0.5 } },
    }
    fire("QUEST_LOG_UPDATE")
    flush()
    equal(title.text, "[10] B in this zone")
    equal(rowOne.label.text, "[10] A in the next zone")
    equal(rowOne.zone.text, "Neighbor zone")
    equal(activeZone:IsShown(), false)
    equal(rowOne.distance.text, "~50 yd")
    equal(routeNote.text, "Follow-up 2 saves ~100 yd")
    near(arrow.lines[1].tipX, -8)

    api.GetQuestTagInfo = function(id)
        if id == 74 then return { tagID = 41 } end
    end
    fire("QUEST_DATA_LOAD_RESULT", 74)
    flush()
    equal(title.text, "[10] A in the next zone")
    equal(routeNote:IsShown(), false)
    equal(routeNote.text, "Ready to turn in")

    env.LibQuestieDB = nil
    quests = {
        { questID = 80, level = 10, title = "Outdoor elite" },
        { questID = 81, level = 10, title = "Dungeon objective" },
        { questID = 82, level = 10, title = "Raid objective" },
        { questID = 83, level = 10, title = "PvP objective" },
        { questID = 84, level = 10, title = "Heroic objective" },
        { questID = 85, level = 10, title = "Outdoor dungeon turn-in" },
        { questID = 86, level = 10, title = "Indoor dungeon turn-in" },
    }
    local questTags = { [80] = 1, [81] = 81, [82] = 88, [83] = 41, [85] = 81, [86] = 81 }
    api.GetQuestTagInfo = function(id) return questTags[id] and { tagID = questTags[id] } end
    modules.QuestieDB = { GetQuestTagInfo = function(id) return id == 84 and 85 or nil end }
    api.IsOnQuest = function(id) return id >= 80 and id <= 86 end
    api.GetNextWaypoint = function(id)
        if id == 85 then return 20, 0.04, 0.5 end
        if id == 86 then return 99, 0.4, 0.5 end
    end
    complete[85], complete[86] = true, true
    local getMapInfo = env.C_Map.GetMapInfo
    env.C_Map.GetMapInfo = function(id)
        if id == 99 then return { mapType = mapType.Dungeon, parentMapID = 10 } end
        return getMapInfo(id)
    end
    pinsByMap = { [10] = { { questID = 80, x = 0.88, y = 0.5 } } }
    for id = 81, 86 do
        pinsByMap[10][#pinsByMap[10] + 1] = { questID = id, x = 0.97, y = 0.5 }
    end
    fire("QUEST_LOG_UPDATE")
    flush()
    equal(title.text, "[10] Outdoor dungeon turn-in")
    equal(objective.text, "Ready to turn in")
    equal(rowOne.label.text, "[10] Outdoor elite |cffffc447+|r")
    equal(rowTwo:IsShown(), true)
    equal(rowTwo.label.text, "[10] Indoor dungeon turn-in")
    equal(reloadedAddon.GetNavigationSnapshot().measurements[86], nil)
    questMapButton:Click()
    equal(openedMap, 20)
    equal(selectedQuest, 85)
    equal(pingedQuest, 85)
    openedMap = nil
    combat = true
    questMapButton:Click()
    equal(openedMap, nil)
    equal(messages[#messages], "FQN | Open the quest map outside combat.")
    combat = false

    -- Gol'dir's discovery trigger, key drop, and hand-in all belong to Alterac.
    env.C_Map.GetMapChildrenInfo = function()
        return { { mapID = 10 }, { mapID = 1416 }, { mapID = 1422 } }
    end
    modules.ZoneDB.GetUiMapIdByAreaId = function(_, id)
        if id == 36 then return 1416 end
    end
    local alteracSpawns = { [36] = { { 60, 43.7 } } }
    env.LibQuestieDB = {
        Quest = {
            triggerEnd = function(id)
                equal(id, 503)
                return { "Find Gol'dir", alteracSpawns }
            end,
            objectives = function() return { { { 2316 } }, nil, { { 3704 } } } end,
            finishedBy = function() return { { 2316 } } end,
        },
        Npc = { spawns = function(id)
            assert(id == 2316 or id == 2431)
            return alteracSpawns
        end },
        Item = {
            npcDrops = function(id) equal(id, 3704) return { 2431 } end,
            objectDrops = function() return {} end,
        },
    }
    env.GetQuestUiMapID = function(id, ignoreWaypoints)
        equal(id, 503)
        equal(ignoreWaypoints, true)
        return 1422
    end
    api.IsOnQuest = function(id) return id == 503 end
    quests = { { questID = 503, level = 36, title = "Gol'dir" } }
    pinsByMap = { [1422] = { { questID = 503, x = 0.5, y = 0.5 } } }
    playerX = 0.88
    local playerMapOffset = 0
    local worldPosition = env.C_Map.GetWorldPosFromMapPos
    env.C_Map.GetWorldPosFromMapPos = function(id, position)
        local continent, point = worldPosition(id, position)
        if id == 10 then point.y = point.y - playerMapOffset end
        return continent, point
    end
    env.Enum.FlightPathFaction = { Neutral = 0, Horde = 1, Alliance = 2 }
    env.Enum.FlightPathState = { Current = 0, Reachable = 1, Unreachable = 2 }
    env.UnitFactionGroup = function() return "Horde" end
    env.GetTaxiMapID = function() return 1 end
    local taxiNodes = {
        { nodeID = 1, state = 1 }, { nodeID = 2, state = 2 }, { nodeID = 3, state = 0 },
    }
    local discoveredFlight = { nodeID = 1, name = "Test flight point", faction = 1,
        position = { x = 0.7, y = 0.437 }, isUndiscovered = false }
    local borderFlights = {}
    env.C_TaxiMap = { GetAllTaxiNodes = function(id)
        equal(id, 1)
        return taxiNodes
    end, GetTaxiNodesForMap = function(id)
        if id == 1 then return borderFlights end
        equal(id, 1416)
        return { discoveredFlight,
            { nodeID = 2, name = "Locked despite map flag", faction = 1,
                position = { x = 0.61, y = 0.437 }, isUndiscovered = false },
            { nodeID = 3, name = "Other faction", faction = 2,
                position = { x = 0.62, y = 0.437 }, isUndiscovered = false },
        }
    end }
    fire("QUEST_LOG_UPDATE")
    flush()
    equal(activeZone.text, "Alteracgebirge")
    equal(activeDistance.text, "~282 yd")
    equal(routeToggle:IsShown(), true)
    assert(routeNote.text:find("Nearby target", 1, true))
    routeToggle:Click()
    assert(routeDetails.text:find("Quest objective: Alteracgebirge", 1, true))
    assert(not routeDetails.text:find("Unlocked flight point", 1, true))
    equal(updatedTracker.routeMap.text, "Map")
    local marker, mapShown = nil, false
    env.Mixin = function(object, ...)
        for index = 1, select("#", ...) do
            for key, value in pairs(select(index, ...)) do object[key] = value end
        end
        return object
    end
    env.CreateFromMixins = function(...) return env.Mixin({}, ...) end
    env.GameTooltip.IsOwned = function() return false end
    env.MapCanvasDataProviderMixin = { GetMap = function(self) return self.map end }
    env.MapCanvasPinMixin = {
        SetPosition = function(self, x, y) self.x, self.y = x, y end,
        SetScalingLimits = noOp,
        UseFrameLevelType = function(self, layer) self.layer = layer end,
        SetPassThroughButtons = function(self, button) self.passThrough = button end,
        OnReleased = noOp,
    }
    local pinPool = {}
    env.WorldMapFrame = {
        GetMapID = function() return openedMap end,
        IsShown = function() return mapShown end,
        AddDataProvider = function(self, provider) self.provider, provider.map = provider, self end,
        OnMapChanged = function(self) self.provider:RefreshAllData() end,
        RemoveAllPinsByTemplate = function(_, template)
            equal(template, "ForeverQuestNavigatorTargetPinTemplate")
            for _, pin in ipairs(pinPool) do if pin:IsShown() then pin:Hide(); pin:OnReleased() end end
            env.WorldMapFrame.activePinCount = 0
        end,
        AcquirePin = function(_, template, ...)
            equal(template, "ForeverQuestNavigatorTargetPinTemplate")
            local index = (env.WorldMapFrame.activePinCount or 0) + 1
            env.WorldMapFrame.activePinCount = index
            local pin = pinPool[index]
            if not pin then
                pin = createFrame()
                env.ForeverQuestNavigator_InitializeTargetPin(pin)
                pin:OnLoad()
                pinPool[index] = pin
            end
            if index == 1 then marker = pin end
            pin:Show()
            pin:OnAcquired(...)
            pin:CheckMouseButtonPassthrough("RightButton")
            return pin
        end,
    }
    updatedTracker.routeMap:Click()
    equal(openedMap, 1416)
    equal(marker, nil)
    mapShown = true
    env.WorldMapFrame:OnMapChanged()
    equal(marker:IsShown(), true)
    equal(marker.layer, "PIN_FRAME_LEVEL_WAYPOINT_LOCATION")
    equal(marker.passThrough, "LeftButton")
    near(marker.x, 0.6)
    near(marker.y, 0.437)
    openedMap = 1422
    env.WorldMapFrame:OnMapChanged()
    equal(marker:IsShown(), false)
    openedMap = 1416
    env.WorldMapFrame:OnMapChanged()
    equal(marker:IsShown(), true)
    marker:OnClick("RightButton")
    equal(marker:IsShown(), false)
    distanceTicker.tick()
    equal(marker:IsShown(), false)
    updatedTracker.routeMap:Click()
    equal(marker:IsShown(), true)
    routeToggle:Click()
    playerMapOffset = 2200 reloadedAddon.QuestLocation.ClearWorldCache()
    distanceTicker.tick()
    assert(routeNote.text:find("Travel distance", 1, true))
    fire("TAXIMAP_OPENED")
    flush()
    equal(env.ForeverQuestNavigatorCharacterDB.confirmedFlightPoints[1], true)
    equal(env.ForeverQuestNavigatorCharacterDB.confirmedFlightPoints[2], nil)
    assert(routeNote.text:find("Travel distance", 1, true))
    routeToggle:Click()
    assert(routeDetails.text:find("Unlocked flight point: Test flight point (~100 yd from target)", 1, true))
    playerMapOffset = 0 reloadedAddon.QuestLocation.ClearWorldCache()
    distanceTicker.tick()
    equal(routeDetails:IsShown(), true)
    assert(not routeDetails.text:find("Unlocked flight point", 1, true))
    playerMapOffset = 2200 reloadedAddon.QuestLocation.ClearWorldCache()
    distanceTicker.tick()
    questMapButton:Click()
    equal(openedMap, 1416)
    discoveredFlight.isUndiscovered = true
    fire("TAXI_NODE_STATUS_CHANGED")
    flush()
    assert(routeNote.text:find("Travel distance", 1, true))
    assert(not routeDetails.text:find("Unlocked flight point", 1, true))
    borderFlights[1] = { nodeID = 4, name = "Neighbor flight point", faction = 0,
        position = { x = 0.65, y = 0.437 }, isUndiscovered = false }
    taxiNodes[4] = { nodeID = 4, state = 1 }
    fire("TAXI_NODE_STATUS_CHANGED")
    flush()
    assert(routeDetails.text:find("Unlocked flight point: Neighbor flight point (~50 yd from target)", 1, true))
    fire("TAXIMAP_CLOSED")
    flush()

    playerMapOffset = 1420 reloadedAddon.QuestLocation.ClearWorldCache()
    quests[2] = { questID = 501, level = 10, title = "Local task" }
    api.IsOnQuest = function(id) return id == 501 or id == 503 end
    pinsByMap[10] = { { questID = 501, x = 0.85, y = 0.5 } }
    env.GetQuestUiMapID = function(id) return id == 503 and 1422 or 10 end
    fire("QUEST_LOG_UPDATE")
    flush()
    equal(title.text, "[10] Local task")
    equal(rowOne.label.text, "[36] Gol'dir")
    equal(rowOne.distance.text, "~1700 yd")
    equal(rowOne.routeButton:IsShown(), true)
    equal(routeToggle:IsShown(), true)
    openedMap = nil
    rowOne.routeButton:Click()
    equal(rowOne.routeDetails:IsShown(), true)
    assert(rowOne.routeDetails.text:find("Unlocked flight point: Neighbor flight point (~50 yd from target)", 1, true))
    equal(title.text, "[10] Local task")
    equal(openedMap, nil)
    updatedTracker.detailPanel.map:Click()
    equal(openedMap, 1416)
    equal(title.text, "[10] Local task")
    playerMapOffset = 0 reloadedAddon.QuestLocation.ClearWorldCache()
    distanceTicker.tick()
    equal(rowOne.routeButton:IsShown(), true)
    equal(rowOne.routeDetails:IsShown(), true)
    assert(not rowOne.routeDetails.text:find("Unlocked flight point", 1, true))

    playerMapOffset = 2200 reloadedAddon.QuestLocation.ClearWorldCache()
    quests[2], pinsByMap[10] = nil, nil
    complete[503] = true
    fire("QUEST_LOG_UPDATE")
    flush()
    questMapButton:Click()
    equal(openedMap, 1416)
    equal(selectedQuest, 503)

    playerMapOffset = 2200 reloadedAddon.QuestLocation.ClearWorldCache()
    local mapProjection = env.C_Map.GetWorldPosFromMapPos
    env.C_Map.GetWorldPosFromMapPos = function(id, position)
        if id == 1 then return 1, { x = -position.y * 500, y = -position.x * 5000 } end
        return mapProjection(id, position)
    end
    taxiNodes[1] = { nodeID = 1, state = 0, slotIndex = 1, name = "Departure",
        position = { x = 0.61, y = 0.5 } }
    taxiNodes[2] = { nodeID = 2, state = 1, slotIndex = 2, name = "Arrival",
        position = { x = 0.13, y = 0.437 } }
    taxiNodes[3] = { nodeID = 3, state = 2, slotIndex = 3, name = "Intermediate stop",
        position = { x = 0.37, y = 0.5 } }
    taxiNodes[4] = nil
    env.GetNumRoutes = function(slot) equal(slot, 2); return 2 end
    env.TaxiGetNodeSlot = function(slot, index, source)
        equal(slot, 2)
        if index == 1 then return source and 1 or 3 end
        equal(index, 2)
        return source and 3 or 2
    end
    fire("TAXIMAP_OPENED")
    flush()
    assert(routeDetails.text:find("Fly: Departure to Arrival", 1, true))
    assert(routeDetails.text:find("~30 yd to departure · ~50 yd after landing", 1, true))
    assert(not routeDetails.text:find("Estimated:", 1, true))
    taxiNodes[3].position.x = 0.99
    fire("TAXI_NODE_STATUS_CHANGED")
    flush()
    assert(not routeDetails.text:find("Fly:", 1, true))
    taxiNodes[3].position.x = 0.37
    fire("TAXI_NODE_STATUS_CHANGED")
    flush()
    assert(routeDetails.text:find("Fly: Departure to Arrival", 1, true))
    playerMapOffset = 1300 reloadedAddon.QuestLocation.ClearWorldCache()
    distanceTicker.tick()
    assert(not routeDetails.text:find("Fly:", 1, true))
    playerMapOffset = 2200 reloadedAddon.QuestLocation.ClearWorldCache()
    taxiNodes[2].state = 2
    fire("TAXI_NODE_STATUS_CHANGED")
    flush()
    assert(not routeDetails.text:find("Fly:", 1, true))
    fire("TAXIMAP_CLOSED")
    flush()
    env.C_Map.GetWorldPosFromMapPos = mapProjection

    env.LibQuestieDB, env.GetQuestUiMapID = nil, nil
    env.C_Map.GetMapPosFromWorldPos = function(_, position)
        near(position.y, -500)
        return 1416, { x = 0.6, y = 0.437 }
    end
    fire("QUEST_LOG_UPDATE")
    flush()
    questMapButton:Click()
    equal(openedMap, 1416)

    -- A reachable quest on the approach saves backtracking across three stops.
    env.C_Map.GetMapPosFromWorldPos = nil
    playerMapOffset, playerX = 0, 0.2 reloadedAddon.QuestLocation.ClearWorldCache()
    quests = {
        { questID = 601, level = 10, title = "Main objective" },
        { questID = 602, level = 12, title = "On the approach" },
        { questID = 603, level = 10, title = "Outdoor hand-in" },
    }
    api.IsOnQuest = function(id) return id >= 601 and id <= 603 end
    complete[603] = true
    objectives[602] = { { text = "First objective" }, { text = "Second objective" } }
    pinsByMap = { [10] = {
        { questID = 601, x = 0.8, y = 0.5 },
        { questID = 602, x = 0.72, y = 0.5 },
        { questID = 603, x = 0.9, y = 0.5 },
    } }
    fire("QUEST_LOG_UPDATE")
    flush()
    equal(title.text, "[12] On the approach")
    equal(routeNote.text, "Outing saves ~160 yd")
    assert(routeDetails.text:find("1. Work on On the approach\n2. Work on Main objective\n3. Turn in Outdoor hand-in", 1, true))
    local preview = updatedTracker.routeStopPreview
    assert(preview)
    equal(preview:IsShown(), false)
    routeToggle:Click()
    equal(preview:IsShown(), true)
    local previewRows = {}
    for _, frame in ipairs(frames) do
        if frame.parent == preview and frame.stop then previewRows[#previewRows + 1] = frame end
    end
    equal(#previewRows, 3)
    equal(previewRows[1].stop.quest.id, 602)
    equal(previewRows[1].stop.current, true)
    near(previewRows[1].stop.yards, 520)
    equal(previewRows[2].stop.quest.id, 601)
    near(previewRows[2].stop.yards, 80)
    equal(previewRows[3].stop.quest.id, 603)
    equal(previewRows[3].stop.action, "turnIn")
    near(previewRows[3].stop.yards, 100)
    previewRows[2]:Click()
    equal(selectedQuest, 601)
    equal(title.text, "[12] On the approach")
    routeToggle:Click()
    equal(preview:IsShown(), false)
    env.GetQuestUiMapID = function(id) if id == 602 then return 1422 end end
    fire("QUEST_POI_UPDATE")
    flush()
    questMapButton:Click()
    equal(openedMap, 10)
    equal(marker:IsShown(), true)
    near(marker.x, 0.72)
    near(marker.y, 0.5)
    pinsByMap[10][2].x = 0.73
    fire("QUEST_POI_UPDATE")
    flush()
    near(marker.x, 0.73)
    objectives[602][1].finished = true
    fire("QUEST_LOG_CRITERIA_UPDATE", 602)
    flush()
    equal(title.text, "[10] Main objective")
    equal(routeNote.text, "Next stop on your outing")
    equal(previewRows[1].stop.quest.id, 601)
    assert(routeDetails.text:find("1. Work on Main objective\n2. Turn in Outdoor hand-in", 1, true))
    local stop = FindTrackerButton(updatedContent, "Objective: [12] On the approach")
    equal(stop:IsShown(), false)
    routeToggle:Click()
    equal(stop:IsShown(), true)
    stop:Click()
    equal(selectedQuest, 602)
    near(marker.x, 0.73)
    equal(title.text, "[10] Main objective")
    routeToggle:Click()
    equal(stop:IsShown(), false)
    complete[601] = true
    fire("QUEST_LOG_UPDATE")
    flush()
    equal(title.text, "[10] Outdoor hand-in")
    equal(routeNote.text, "Next stop on your outing")

    local playerLevel, playerXP = 10, 700
    env.UnitLevel = function() return playerLevel end
    env.UnitXP = function(unit) equal(unit, "player"); return playerXP end
    env.UnitXPMax = function() return 1000 end
    env.GetQuestLogRewardXP = function(id)
        if id == 701 then return 175 end
        if id == 702 then return 250 end
    end
    quests = {
        { questID = 701, level = 10, title = "Regular objective" },
        { questID = 702, level = 10, title = "Ready reward" },
        { questID = 703, level = 13, title = "Hard quest" },
    }
    api.IsOnQuest = function(id) return id >= 701 and id <= 703 end
    complete[702] = true
    pinsByMap[10] = {
        { questID = 701, x = 0.50, y = 0.5 },
        { questID = 702, x = 0.58, y = 0.5 },
        { questID = 703, x = 0.365, y = 0.5 },
    }
    fire("QUEST_LOG_UPDATE")
    flush()
    equal(title.text, "[10] Regular objective")
    local xpLabel = updatedContent.labels[9]
    equal(xpLabel.text, "~175 XP · ~125 to level 11")
    assert(routeDetails.text:find("125 XP still needed afterward", 1, true))
    equal(rowOne.reward.text, "~250 XP")
    assert(rowOne.actionBadge:IsShown()) equal(rowOne.actionBadge.text, "Turn in")
    equal(rowOne:GetHeight(), 38)
    equal(rowOne.reward.point[3], -24)
    equal(rowOne.routeButton.point[1], "RIGHT")
    assert(rowOne.routeDetails.text:find("50 XP still needed afterward", 1, true))
    settingsByKey.showQuestXP:SetValue(false)
    flush()
    equal(xpLabel:IsShown(), false)
    assert(not xpLabel.text:find("XP", 1, true))
    equal(rowOne.reward:IsShown(), false) assert(rowOne.actionBadge:IsShown())
    equal(env.ForeverQuestNavigatorDB.showQuestXP, false)
    settingsByKey.showQuestXP:SetValue(true)
    flush()
    equal(xpLabel:IsShown(), true)
    equal(rowOne.reward:IsShown(), true)
    playerXP = 710
    fire("PLAYER_XP_UPDATE", "player")
    equal(title.text, "[10] Regular objective")
    equal(xpLabel.text, "~175 XP · ~115 to level 11")
    assert(routeDetails.text:find("115 XP still needed afterward", 1, true))
    equal(rowOne.reward.text, "~250 XP")
    assert(rowOne.routeDetails.text:find("40 XP still needed afterward", 1, true))
    playerXP = 750
    fire("PLAYER_XP_UPDATE", "player")
    equal(title.text, "[10] Ready reward")
    equal(xpLabel.text, "~250 XP · level 11 possible")
    equal(routeDetails:IsShown(), false)
    equal(routeNote:IsShown(), false)
    assert(routeDetails.text:find("250 XP · 250 XP to level 11", 1, true))
    assert(routeDetails.text:find("Easier after leveling: Hard quest", 1, true))
    PinQuest(701)
    flush()
    equal(rowOne.reward.text, "~250 XP · Level-up possible")
    equal(rowOne:GetHeight(), 38)
    auto:Click()
    flush()
    equal(title.text, "[10] Ready reward")
    settingsByKey.showQuestXP:SetValue(false)
    flush()
    assert(not xpLabel.text:find("XP", 1, true))
    equal(title.text, "[10] Ready reward")
    assert(routeDetails.text:find("Easier after leveling: Hard quest", 1, true))
    env.IsXPUserDisabled = function() return true end
    fire("PLAYER_XP_UPDATE", "player")
    assert(not routeDetails.text:find("XP to level", 1, true))
    assert(not xpLabel.text:find("XP", 1, true))
    env.IsXPUserDisabled = nil
    playerLevel, playerXP = 11, 0
    table.remove(quests, 2)
    table.remove(pinsByMap[10], 2)
    api.IsOnQuest = function(id) return id == 701 or id == 703 end
    fire("PLAYER_LEVEL_UP", 11)
    fire("QUEST_TURNED_IN", 702)
    flush()
    equal(title.text, "[10] Regular objective")
    local levelReview = reloadedAddon.OpenAdventure("level")
    levelReview.primary:Click()
    flush()
    equal(title.text, "[13] Hard quest")
    assert(not routeDetails.text:find("XP to level", 1, true))

    quests = {
        { questID = 801, level = 11, title = "Near the player" },
        { questID = 802, level = 11, title = "Pinned objective" },
        { questID = 803, level = 11, title = "Near the pinned target" },
    }
    api.IsOnQuest = function(id) return id >= 801 and id <= 803 end
    pinsByMap[10] = {
        { questID = 801, x = 0.25, y = 0.5 },
        { questID = 802, x = 0.8, y = 0.5 },
        { questID = 803, x = 0.75, y = 0.5 },
    }
    fire("QUEST_LOG_UPDATE")
    flush()
    equal(title.text, "[11] Near the player")
    PinQuest(802)
    flush()
    equal(title.text, "[11] Pinned objective")
    equal(rowOne.label.text, "[11] Near the pinned target")
    equal(rowOne.distance.text, "~550 yd")
    equal(rowTwo.label.text, "[11] Near the player")
    rowOne:Click()
    equal(selectedQuest, 803)
    equal(title.text, "[11] Pinned objective")
    equal(QuestLogMenuEntry(nil), nil)
    table.remove(quests, 2)
    table.remove(pinsByMap[10], 2)
    fire("QUEST_REMOVED", 802)
    flush()
    equal(title.text, "[11] Near the player")
    equal(auto:IsShown(), false)

    local detailsPanel, backButton = createFrame(), createFrame()
    detailsPanel.BackFrame = { BackButton = backButton }
    env.QuestMapFrame = { DetailsFrame = detailsPanel }
    env.QuestMapFrame_ShowQuestDetails = function(id)
        detailsPanel.questID = id
        detailsPanel:Show()
    end
    env.QuestMapFrame_OpenToQuestDetails = function(id)
        selectedQuest = id
        openedMap = 1422
        env.QuestMapFrame_ShowQuestDetails(id)
    end
    env.WorldMapFrame.SetMapID = function(map, id) openedMap = id; map:OnMapChanged() end
    env.hooksecurefunc = function(owner, name, callback)
        if type(owner) == "string" then owner, name, callback = env, owner, name end
        local original = owner[name]
        owner[name] = function(...) original(...); callback(...) end
    end
    fire("ADDON_LOADED", "Blizzard_WorldMap")
    local pinButton = named.questLogButton
    equal(pinButton:IsShown(), false)
    rowOne:Click()
    equal(detailsPanel.questID, 803)
    equal(openedMap, 10)
    equal(marker:IsShown(), true)
    near(marker.x, 0.75)
    equal(title.text, "[11] Near the player")
    equal(pinButton.point[2], backButton)
    equal(pinButton.text, "Set as active in FQN")
    pinButton:Click()
    flush()
    equal(title.text, "[11] Near the pinned target")
    equal(pinButton.text, "Resume FQN auto select")
    pinButton:Click()
    flush()
    equal(title.text, "[11] Near the player")

    modules.TrackerMenu = { addShowInQuestLogOption = function(menu)
        menu[#menu + 1] = { text = "Show in Quest Log" }
    end }
    fire("ADDON_LOADED", "Questie")
    local trackerMenu = {}
    modules.TrackerMenu.addShowInQuestLogOption(trackerMenu, { Id = 803 })
    equal(trackerMenu[1].text, "Show in Quest Log")
    equal(trackerMenu[2].text, "Set as active in FQN")
    trackerMenu[2].func()
    flush()
    equal(title.text, "[11] Near the pinned target")
    trackerMenu = {}
    modules.TrackerMenu.addShowInQuestLogOption(trackerMenu, { Id = 803 })
    equal(trackerMenu[2].text, "Resume FQN auto select")
    trackerMenu[2].func()
    flush()
    equal(title.text, "[11] Near the player")
    env.QuestMapFrame_OpenToQuestDetails = function() error("Quest details are unavailable") end
    openedMap = nil
    rowOne:Click()
    equal(openedMap, 10)
    equal(marker:IsShown(), true)
    equal(title.text, "[11] Near the player")

    quests, pinsByMap[10] = {}, {}
    api.IsOnQuest = function(id) return id >= 901 and id <= 908 end
    env.UnitLevel = function() return 11 end
    for index = 1, 8 do
        local id = 900 + index
        quests[index] = { questID = id, level = 11, title = "Scrollable quest " .. index }
        pinsByMap[10][index] = { questID = id, x = 0.2 + index * 0.08, y = 0.5 }
    end
    fire("QUEST_LOG_UPDATE")
    flush()
    PinQuest(901)
    flush()
    local heading = updatedContent.labels[4]
    local acceptedToggle = heading.point[2]
    assert(heading.text:find("2/7", 1, true))
    local firstID = rowOne.questID
    acceptedToggle.scripts.OnMouseWheel(acceptedToggle, -1)
    equal(rowOne.questID, firstID)
    updatedTracker.moreEntries.accepted:Click() equal(rowOne.questID, firstID)
    settingsByKey.acceptedRows:SetValue(5)
    local function VisibleAcceptedRows()
        local count = 0
        for _, frame in ipairs(frames) do
            if frame.parent == updatedTracker.scrollBody and frame.checkbox and frame.questID and frame:IsShown() then
                count = count + 1
            end
        end
        return count
    end
    equal(VisibleAcceptedRows(), 5)
    settingsByKey.acceptedRows:SetValue(2)
    equal(VisibleAcceptedRows(), 2)
    settingsByKey.fontPercent:SetValue(140)
    near(title.fontSize, 16.8)
    near(navigation.title.fontSize, 16.8)
    assert(rowOne:GetHeight() <= 36)
    equal(rowOne.reward:IsShown(), false)
    equal(env.ForeverQuestNavigatorDB.detailMode, "detailed")
    settingsByKey.fontPercent:SetValue(100)
    near(title.fontSize, 12)
    local offerSamples = {}
    for index = 1, 6 do offerSamples[index] = { id = index, title = "Offer " .. index, yards = index * 10 } end
    updatedTracker:RenderNearbyOffers(offerSamples)
    settingsByKey.offerRows:SetValue(5)
    local offerHeading = updatedContent.labels[5]
    assert(offerHeading.text:find("5/6", 1, true))
    offerHeading.point[2].scripts.OnMouseWheel(offerHeading.point[2], -1)
    equal(firstOffer.label.text, "Offer 1")
    updatedTracker.moreEntries.offers:Click()
    equal(updatedTracker.offerRows[6].label.text, "Offer 6")
    settingsByKey.offerRows:SetValue(3)
    local mainMapButton = updatedTracker.questMap
    mainMapButton.scripts.OnEnter(mainMapButton)
    assert(tooltip.text:find("Scrollable quest 1", 1, true))
    assert(tooltip.lines[1]:find("Why this quest?", 1, true))
    assert(tooltip.lines[1]:find("You selected this quest", 1, true))
    updatedTracker:OpenDetails() updatedTracker.detailPanel.skip:Click()
    flush()
    equal(env.ForeverQuestNavigatorCharacterDB.skippedQuests[901].quest.id, 901)
    local undo = FindTrackerButton(updatedContent, "Quest skipped · Undo")
    equal(undo:IsShown(), true)
    undo:Click()
    flush()
    equal(env.ForeverQuestNavigatorCharacterDB.skippedQuests[901], nil)
    equal(undo:IsShown(), false)
    local nextSkipped = activeCheckbox.quest.id
    updatedTracker:OpenDetails() updatedTracker.detailPanel.skip:Click()
    flush()
    undo.scripts.OnUpdate(undo, 9)
    equal(undo:IsShown(), false)
    assert(env.ForeverQuestNavigatorCharacterDB.skippedQuests[nextSkipped])

    -- Exercise the real button/event flow, not just the hold state helper.
    env.LibQuestieDB = nil
    api.GetNextWaypoint = nil
    api.IsOnQuest = function(id) return id == 1001 or id == 1002 end
    quests = { { questID = 1001, title = "Held patrol", level = 11 }, { questID = 1002, title = "Other patrol", level = 11 } }
    pinsByMap[10] = { { questID = 1001, x = 0.51, y = 0.5 }, { questID = 1002, x = 0.7, y = 0.5 } }
    objectives[1001], objectives[1002] = { { text = "Patrol A" } }, { { text = "Patrol B" } }
    complete[1001], complete[1002], playerX = nil, nil, 0.5
    settingsByKey.showScreenArrow:SetValue(true)
    fire("QUEST_LOG_UPDATE")
    flush()
    equal(title.text, "[11] Held patrol")
    equal(activeDistance.text, "Arrived")
    equal(navigation.arrow:IsShown(), false)
    equal(updatedTracker.progressLine.text, "2 objectives open · 0 ready to turn in")
    updatedTracker.holdButton:Click()
    flush()
    equal(routeNote.text, "Following this quest until completed")
    playerX = 0.69
    distanceTicker.tick()
    equal(title.text, "[11] Held patrol")
    complete[1001] = true
    fire("QUEST_LOG_UPDATE")
    flush()
    equal(title.text, "[11] Other patrol")
    equal(updatedTracker.progressLine.text, "1 objective open · 1 ready to turn in")
    updatedTracker.holdButton.scripts.OnEnter(updatedTracker.holdButton)
    equal(tooltip.text, "Follow until completed")
    updatedTracker.holdButton:Click()
    flush()
    updatedTracker.holdButton:Click()
    flush()
    equal(routeNote.text, "Nearby target · Your level")

    updatedTracker:SetNewOffers({ [777] = true })
    local sample = { { id = 777, title = "New offer", level = 11, yards = 40, recommended = true } }
    updatedTracker:RenderNearbyOffers(sample)
    equal(firstOffer.discovery:IsShown(), true)
    firstOffer.scripts.OnUpdate(firstOffer, 5)
    equal(firstOffer.discovery:IsShown(), false)
    updatedTracker:RenderNearbyOffers(sample)
    equal(firstOffer.discovery:IsShown(), false)

    local skips = env.ForeverQuestNavigatorCharacterDB.skippedQuests
    local radius, language = env.ForeverQuestNavigatorDB.questieOfferRadius, env.ForeverQuestNavigatorDB.language
    settingsByKey.opacityPercent:SetValue(35)
    settingsByKey.fontPercent:SetValue(120)
    settingsByKey.acceptedRows:SetValue(5)
    settingsByKey.offerRows:SetValue(4)
    settingsByKey.allowTrackerResize:SetValue(true)
    env.ForeverQuestNavigatorDB.collapsed = true
    env.ForeverQuestNavigatorDB.targetGroupsExpanded = { [1001] = true }
    env.OptionsAction.resetAppearance()
    flush()
    equal(env.ForeverQuestNavigatorDB.opacityPercent, 80)
    equal(env.ForeverQuestNavigatorDB.fontPercent, 100)
    equal(env.ForeverQuestNavigatorDB.acceptedRows, 2)
    equal(env.ForeverQuestNavigatorDB.offerRows, 3)
    equal(env.ForeverQuestNavigatorDB.allowTrackerResize, false)
    equal(env.ForeverQuestNavigatorDB.collapsed, false)
    equal(next(env.ForeverQuestNavigatorDB.targetGroupsExpanded), nil)
    equal(updatedTracker:GetWidth(), 352)
    equal(env.ForeverQuestNavigatorCharacterDB.skippedQuests, skips)
    assert(skips[nextSkipped])
    equal(env.ForeverQuestNavigatorDB.language, language)
    equal(env.ForeverQuestNavigatorDB.questieOfferRadius, radius)

    -- Known completion routes, access-point menus and focused copyable reports.
    modules.ZoneDB.GetUiMapIdByAreaId = function(_, area) return area / 10 end
    env.LibQuestieDB = {
        Quest = {
            finishedBy = function(id) if id == 1002 then return { {9001} } end end,
            extraObjectives = function(id)
                if id == 1002 then return { { { [100] = { {60, 50} } }, 3, "Cave entrance", 0 } } end
            end,
        },
        Npc = { spawns = function() return { [100] = { {20, 50} } } end }, Object = {},
    }
    PinQuest(1002)
    flush()
    assert(routeDetails.text:find("Known goals and turn-in:", 1, true))
    local function MenuAction(label)
        local function Find(entries)
            for _, entry in ipairs(entries) do
                if entry.label == label and entry.restore then return entry.restore end
                local action = Find(entry.entries or {})
                if action then return action end
            end
        end
        local action = Find(historyMenu.entries)
        if action then action() return end
        error("Missing menu entry: " .. label)
    end
    mainMapButton:Click("RightButton")
    -- Skipping is offered directly in the quest menu, not only in the details panel.
    local skipEntry
    for _, entry in ipairs(historyMenu.entries) do if entry.label == reloadedAddon.L.SkipQuest then skipEntry = entry end end
    assert(skipEntry, "skip entry in the quest menu")
    MenuAction("When visiting this area")
    flush()
    equal(env.ForeverQuestNavigatorCharacterDB.laterQuests[1002].when, "visit")
    local laterPanel = reloadedAddon.OpenAdventure("later")
    equal(laterPanel.rows[1].entry.quest.id, 1002)
    laterPanel.rows[1].choose:Click()
    equal(env.ForeverQuestNavigatorCharacterDB.laterQuests[1002], nil)
    reloadedAddon.UI.ToolHub.root.close:Click()
    env.MerchantFrame = {IsShown = function() return true end}
    env.GetMerchantNumItems = function() return 2 end
    env.UnitName = function(unit) equal(unit, "npc") return "Visited seller" end
    local merchantPanel = reloadedAddon.OpenAdventure("bags")
    merchantPanel.primary:Click()
    equal(#env.ForeverQuestNavigatorCharacterDB.knownVendors, 1)
    equal(env.ForeverQuestNavigatorCharacterDB.knownVendors[1].name, "Visited seller")
    near(env.ForeverQuestNavigatorCharacterDB.knownVendors[1].point.x, playerX)
    reloadedAddon.UI.ToolHub.root.close:Click()
    env.MerchantFrame, env.GetMerchantNumItems, env.UnitName = nil, nil, nil
    mainMapButton:Click("RightButton")
    MenuAction("Save my position as this objective's access point")
    flush()
    near(env.ForeverQuestNavigatorCharacterDB.accessPoints[1002][0].point.x, 0.69)
    playerX = 0.4
    mainMapButton:Click("RightButton")
    MenuAction("Navigate via access point again")
    flush()
    assert(routeDetails.text:find("Via access:", 1, true))
    equal(navigation.goal.text, "Access: Saved access point")
    mainMapButton:Click()
    near(marker.x, 0.69)
    mainMapButton:Click("RightButton")
    MenuAction("Report an unsuitable target position")
    local function Window(title)
        for _, frame in ipairs(frames) do
            if frame.heading and frame.heading.text == title then return frame end
        end
        error("Missing window: " .. title)
    end
    local reportWindow = Window("FQN target position report")
    assert(reportWindow.edit.text:find("reportedQuest=1002", 1, true))
    assert(reportWindow.edit.text:find("navigationTarget: map=10 x=0.690000", 1, true))
    assert(reportWindow.edit.text:find("objectiveTarget: map=10 x=0.700000", 1, true))
    mainMapButton:Click("RightButton")
    MenuAction("Show hint on map: Cave entrance")
    near(marker.x, 0.6)
    mainMapButton:Click("RightButton")
    MenuAction("Use hint as access: Cave entrance")
    flush()
    mainMapButton:Click()
    near(marker.x, 0.6)
    playerX = 0.6
    distanceTicker.tick()
    mainMapButton:Click()
    near(marker.x, 0.7)
    mainMapButton:Click("RightButton")
    MenuAction("Remove this objective's access point")
    flush()
    equal(env.ForeverQuestNavigatorCharacterDB.accessPoints[1002][0], nil)
    local activeTitle = title.text
    rowOne:Click("RightButton")
    MenuAction("Report an unsuitable target position")
    assert(reportWindow.edit.text:find("reportedQuest=1001", 1, true))
    equal(title.text, activeTitle)
    if firstOffer:IsShown() and firstOffer.measurement then
        local id = firstOffer.measurement.id
        firstOffer:Click("RightButton")
        MenuAction("Report an unsuitable target position")
        assert(reportWindow.edit.text:find("reportedQuest=" .. id, 1, true))
        assert(reportWindow.edit.text:find("kind=quest offer", 1, true))
        equal(title.text, activeTitle)
    end

    local sessionNow, currentXP = 100, 100
    env.GetTime = function() return sessionNow end
    env.UnitXP = function() return currentXP end
    env.UnitXPMax = function() return 1000 end
    env.SlashCmdList.FOREVERQUESTNAVIGATOR("session reset")
    currentXP, sessionNow = 250, 160
    fire("PLAYER_XP_UPDATE", "player")
    fire("QUEST_TURNED_IN", 1001, 150)
    flush()
    env.OptionsAction.openSession()
    local sessionWindow = Window("FQN session overview")
    assert(sessionWindow.copyText:find("Played time: 0 h 1 min", 1, true))
    assert(sessionWindow.copyText:find("Observed XP gained: 150", 1, true))
    assert(sessionWindow.copyText:find("Known XP from quest turn-ins: 150", 1, true))
    assert(sessionWindow.copyText:find("Quests turned in: 1", 1, true))
    equal(env.ForeverQuestNavigatorCharacterDB.skippedQuests, skips)

    env.GetQuestLogRewardXP = function(id) return id == 1002 and 750 or 250 end
    settingsByKey.showQuestXP:SetValue(true)
    fire("QUEST_LOG_UPDATE")
    flush()
    if not routeDetails:IsShown() then routeToggle:Click() end
    local detailedHeight = updatedTracker.scrollBody:GetHeight()
    local selectedTitle = title.text
    settingsByKey.detailMode:SetValue("compact")
    equal(routeDetails:IsShown(), true)
    equal(rowOne.reward:IsShown(), false)
    assert(rowOne.actionBadge:IsShown()) equal(rowOne.actionBadge.text, "Turn in")
    equal(rowOne.routeButton:IsShown(), true)
    assert(updatedTracker.scrollBody:GetHeight() < detailedHeight)
    equal(title.text, selectedTitle)
    mainMapButton.scripts.OnEnter(mainMapButton)
    assert(tooltip.lines[1]:find("complete information", 1, true))
    assert(routeDetails.text:find("Known goals and turn-in", 1, true))
    assert(tooltip.lines[1]:find("750 XP", 1, true))
    assert(routeDetails.text:find("750 XP", 1, true))
    settingsByKey.detailMode:SetValue("detailed")
    equal(routeDetails:IsShown(), true)
    equal(rowOne.reward:IsShown(), true)
    env.OptionsAction.preview()
    local appearance = Window("Appearance preview")
    settingsByKey.opacityPercent:SetValue(0)
    near(appearance.sampleBackdrop.colorAlpha, 0)
    equal(appearance.sample.alpha, nil)
    settingsByKey.fontPercent:SetValue(120)
    near(appearance.sample.fontSize, 14.4)
    settingsByKey.detailMode:SetValue("compact")
    equal(appearance.xp:IsShown(), false)
    settingsByKey.detailMode:SetValue("detailed")
    equal(appearance.xp:IsShown(), true)
    env.OptionsAction.resetAppearance()
    flush()

    mainMapButton:Click("RightButton")
    MenuAction("Save my position as this objective's access point")
    flush()
    for id = 99991, 99996 do
        env.ForeverQuestNavigatorCharacterDB.accessPoints[id] = {
            [1] = { name = "Old access", questTitle = "Completed quest", point = { mapID = 10, x = 0.3, y = 0.5 } },
        }
    end
    env.OptionsAction.accessManager()
    local manager = Window("Saved access points")
    equal(manager.rows[1].entry.questID, 1002)
    manager.rows[1].edit:SetText("Back entrance")
    manager.rows[1].save:Click()
    flush()
    equal(env.ForeverQuestNavigatorCharacterDB.accessPoints[1002][0].name, "Back entrance")
    manager.rows[1].map:Click()
    near(marker.x, 0.6)
    manager.rows[1].remove:Click()
    flush()
    equal(env.ForeverQuestNavigatorCharacterDB.accessPoints[1002], nil)
    manager.next:Click()
    equal(manager.offset, 1)
    do
        local completedRow
        for _, row in ipairs(manager.rows) do if row.entry and row.entry.questID == 99996 then completedRow = row end end
        assert(completedRow and completedRow:IsShown(), "Scrolling reveals the sixth access point")
        assert(completedRow.label.text:find("Completed quest", 1, true))
        completedRow.remove:Click()
    end
    flush()
    equal(manager.offset, 0)
    equal(manager.previous.enabled, false)

    sessionWindow.scripts.OnUpdate(sessionWindow, 1)
    equal(sessionWindow.cards[2].text, "150")
    sessionWindow.copy:Click()
    local copy = Window("Copy session summary")
    local snapshot = copy.edit.text

    -- Search and status filters apply before pagination, including completed quests.
    mainMapButton:Click("RightButton")
    MenuAction("Save my position as this objective's access point")
    flush()
    local oldCompleted = api.IsQuestFlaggedCompleted
    api.IsQuestFlaggedCompleted = function(id) return id >= 99991 or oldCompleted and oldCompleted(id) end
    env.OptionsAction.accessManager()
    manager.search:SetText("99991")
    manager.search.scripts.OnTextChanged()
    equal(manager.rows[1].entry.questID, 99991)
    equal(manager.rows[2]:IsShown(), false)
    manager.search:SetText("")
    manager.search.scripts.OnTextChanged()
    manager.filter:Click()
    equal(manager.filterMode, "current")
    equal(manager.rows[1].entry.questID, 1002)
    equal(manager.rows[2]:IsShown(), false)
    manager.filter:Click()
    equal(manager.filterMode, "completed")
    equal(manager.rows[1].entry.questID, 99991)
    manager.filter:Click()
    manager.rows[1].remove:Click()
    flush()
    api.IsQuestFlaggedCompleted = oldCompleted

    -- The actual taxi state freezes the current target, then restores normal UI/ranking.
    env.LibQuestieDB.Npc.spawns = function() return { [100] = { {68, 50} } } end
    reloadedAddon.ClearQuestieCaches() -- the simulated database changed; real NPC positions never do
    env.ForeverQuestNavigator_HandleBinding("hold")
    flush()
    env.ForeverQuestNavigator_HandleBinding("hold")
    flush()
    playerX = 0.5
    fire("QUEST_LOG_UPDATE")
    flush()
    equal(activeCheckbox.quest.id, 1001)
    local onTaxi = false
    env.UnitOnTaxi = function() return onTaxi end
    onTaxi = true
    fire("PLAYER_CONTROL_LOST")
    flush()
    equal(rowOne:IsShown(), false)
    equal(navigation.arrow:IsShown(), false)
    equal(navigation.status.text, "After landing: turn in the selected quest")
    settingsByKey.showDirectionArrow:SetValue(false)
    equal(navigation:IsShown(), false)
    local flightSummaryShown
    for _, label in ipairs(updatedContent.labels) do
        if label.text == "After landing: turn in the selected quest" and label:IsShown() then flightSummaryShown = true end
    end
    equal(flightSummaryShown, true)
    equal(env.ForeverQuestNavigatorDB.detailMode, "detailed")
    playerX = 0.7
    distanceTicker.tick()
    equal(activeCheckbox.quest.id, 1001)
    onTaxi = false
    fire("PLAYER_CONTROL_GAINED")
    flush()
    equal(activeCheckbox.quest.id, 1002)
    equal(rowOne:IsShown(), true)
    settingsByKey.showDirectionArrow:SetValue(true)
    fire("PLAYER_CONTROL_LOST")
    flush()
    equal(rowOne:IsShown(), true)

    objectives[1002] = { {text = "Patrol enemies: 8/10", type = "monster", numFulfilled = 8, numRequired = 10} }
    fire("QUEST_LOG_CRITERIA_UPDATE", 1002)
    flush()
    assert(title.text:find("Almost done", 1, true))
    assert(routeNote.text:find("2 enemies left", 1, true))
    local beforeNotes = title.text
    mainMapButton:Click("RightButton")
    MenuAction("Remember for later")
    equal(title.text, beforeNotes)
    assert(env.ForeverQuestNavigatorCharacterDB.questNotes[1002])
    env.OptionsAction.notepad()
    local notepad = Window("Quest notepad")
    equal(notepad.rows[1].entry.id, 1002)
    notepad.rows[1].map:Click()
    equal(title.text, beforeNotes)
    notepad.rows[1].remove:Click()
    equal(env.ForeverQuestNavigatorCharacterDB.questNotes[1002], nil)
    equal(notepad.empty:IsShown(), true)

    equal(env.BINDING_NAME_FOREVERQUESTNAVIGATOR_MAP, "Open active FQN quest map")
    env.ForeverQuestNavigator_HandleBinding("map")
    equal(selectedQuest, 1002)
    env.ForeverQuestNavigator_HandleBinding("toggle")
    equal(updatedTracker:IsShown(), false)
    env.ForeverQuestNavigator_HandleBinding("toggle")
    equal(updatedTracker:IsShown(), true)
    do
        equal(env.BINDING_NAME_FOREVERQUESTNAVIGATOR_MENU, "Open command menu")
        env.ForeverQuestNavigator_HandleBinding("menu")
        assert(Window("All commands"):IsShown())
        env.ForeverQuestNavigator_HandleBinding("next") env.ForeverQuestNavigator_HandleBinding("next")
        updatedTracker.autoButton.scripts.OnClick(updatedTracker.autoButton)
        flush()
    end

    env.ForeverQuestNavigatorDB.introSeen = nil
    fire("PLAYER_ENTERING_WORLD")
    flush()
    local introduction = Window("Quick introduction")
    equal(introduction:IsShown(), true)
    introduction.next:Click()
    equal(introduction.step, 2)
    introduction.skip:Click()
    equal(env.ForeverQuestNavigatorDB.introSeen, true)
    fire("PLAYER_ENTERING_WORLD")
    flush()
    equal(introduction:IsShown(), false)
    env.OptionsAction.introduction()
    equal(introduction.step, 1)
    introduction.next:Click()
    introduction.next:Click()
    introduction.next:Click()
    equal(introduction:IsShown(), false)
    env.ForeverQuestNavigatorDB.introSeen = nil
    local previousCombat = env.InCombatLockdown
    env.InCombatLockdown = function() return true end
    fire("PLAYER_ENTERING_WORLD")
    flush()
    equal(introduction:IsShown(), false)
    env.InCombatLockdown = function() return false end
    fire("PLAYER_REGEN_ENABLED")
    flush()
    equal(introduction:IsShown(), true)
    introduction.skip:Click()
    do (function()
        local data = {quests = {{id = 701, title = "Alpha quest", level = 30}, {id = 702, title = "Beta quest", level = 30},
            {id = 703, title = "Skipped quest"}}, offers = {{id = 704, title = "Nearby offer"}}, skipped = {[703] = {quest = {id = 703}}},
            measurements = {[701] = {yards = 200, marker = {mapID = 10, x = .4, y = .5}},
                [702] = {yards = 100, marker = {mapID = 10, x = .6, y = .5}}}}
        local saved, selected, mapped
        local controller = reloadedAddon.PlanningWorkspace.New({read = function() return data end,
            priority = function() return selected end, remember = function() return true end, save = function(value) saved = value end,
            select = function(id) selected = id end, restore = function(id) data.skipped[id] = nil end,
            changed = function() end, cancelReturn = function() end,
            position = function() return {mapID = 10, x = .5, y = .5, name = "Return"} end,
            destination = function(id) return data.measurements[id] and {target = data.measurements[id].marker, zoneName = "Test zone"} end,
            map = function(entry) mapped = entry.quest.id end,
            metric = function() return function(a, b) return math.abs(a.x - b.x) * 1000 end end}, nil)
        local panel = reloadedAddon.ShowQuestWorkbench(controller, "finder")
        assert(panel:GetHeight() <= 650) equal(panel.search:IsShown(), true)
        panel.search:SetText("Alpha") panel.search.scripts.OnTextChanged()
        equal(panel.rows[1].entry.quest.id, 701) equal(panel.rows[2]:IsShown(), false)
        panel.rows[1]:Click() equal(mapped, 701) equal(selected, nil)
        panel.rows[1].add:Click() equal(controller.plan.stops[1].id, 701) equal(controller:Current(), nil)
        panel.rows[1].primary:Click() equal(selected, 701)
        panel.search:SetText("Skipped") panel.search.scripts.OnTextChanged()
        panel.filters[4]:Click() equal(panel.rows[1].entry.kind, "skipped")
        panel.rows[1].primary:Click() equal(data.skipped[703], nil)
        controller:Action("add", {quest = data.quests[2]})
        panel:SelectMode("tour") assert(panel:GetHeight() < 575) equal(panel.search:IsShown(), false)
        panel.rows[1].down:Click() equal(controller.plan.stops[1].id, 702)
        panel.optimize:Click() assert(controller.preview) equal(panel.start.enabled, false)
        panel.apply:Click() equal(controller.preview, nil)
        panel.returnHere:Click() equal(saved.plan.returnPoint.name, "Return")
        panel.start:Click() equal(controller:Current(), 702)
        panel.start:Click() equal(controller.plan.running, false)
        panel.rows[1].remove:Click() equal(#controller.plan.stops, 1)
        panel:Hide()
        env.SlashCmdList.FOREVERQUESTNAVIGATOR("find Other")
        equal(panel.controller, reloadedAddon.GetPlanningWorkspace()) equal(panel.search:GetText(), "Other")
        env.SlashCmdList.FOREVERQUESTNAVIGATOR("tour") equal(panel.mode, "tour")
        env.SlashCmdList.FOREVERQUESTNAVIGATOR("problem")
        local reportWindow = Window("Copy problem report")
        assert(reportWindow.edit.text:find("FQN problem report", 1, true))
        assert(not reportWindow.edit.text:find("accessName=", 1, true))
        panel:Hide() reportWindow:Hide()
    end)() end
    env.InCombatLockdown = previousCombat
    env.SlashCmdList.FOREVERQUESTNAVIGATOR("session")
    updatedTracker:Hide()
    equal(questieTicker.cancelled, true)
    currentXP, sessionNow = 300, 190
    fire("PLAYER_XP_UPDATE", "player")
    sessionWindow.scripts.OnUpdate(sessionWindow, 1)
    equal(sessionWindow.cards[2].text, "200")
    equal(copy.edit.text, snapshot)
    env.SlashCmdList.FOREVERQUESTNAVIGATOR("session")
    assert(sessionWindow.copyText:find("Observed XP gained: 200", 1, true))
    fire("PLAYER_LOGOUT")
    near(env.ForeverQuestNavigatorCharacterDB.session.seconds, 90)
    env.SlashCmdList.FOREVERQUESTNAVIGATOR("debug")
    local diagnostic
    for _, frame in ipairs(frames) do if frame.edit then diagnostic = frame end end
    assert(diagnostic and diagnostic:IsShown())
    assert(diagnostic.edit.text:find("FQN diagnostic report", 1, true))
    diagnostic.edit.scripts.OnEscapePressed()
    equal(diagnostic:IsShown(), false)
    env.SlashCmdList.FOREVERQUESTNAVIGATOR("debug")
    equal(diagnostic:IsShown(), true)
    env.SlashCmdList.FOREVERQUESTNAVIGATOR("zones")
    -- /fqn zones opens the zone atlas; without Questie it says so instead of listing zones.
    local zoneWindow
    for _, frame in ipairs(frames) do
        if frame.filters and frame.plan and frame.hubPage == "zones" then zoneWindow = frame end
    end
    assert(zoneWindow and zoneWindow:IsShown())
    zoneWindow.scripts.OnUpdate(zoneWindow, 1)
    equal(zoneWindow.status:IsShown(), true)
    local snapshot = reloadedAddon.GetNavigationSnapshot()
    assert(snapshot and snapshot.view and snapshot.activeQuestID == snapshot.view.quest.id)
    env.SlashCmdList.FOREVERQUESTNAVIGATOR("fixture")
    local fixtureDialog
    for _, frame in ipairs(frames) do
        if frame.edit and frame.edit.text and frame.edit.text:find('"schema":1', 1, true) then fixtureDialog = frame end
    end
    assert(fixtureDialog and fixtureDialog:IsShown())
    settingsByKey.highContrast:SetValue(true)
    flush()
    equal(reloadedAddon.UI.Theme.contrast, true)
    settingsByKey.highContrast:SetValue(false)
    flush()
    equal(reloadedAddon.UI.Theme.contrast, false)
    env.SlashCmdList.FOREVERQUESTNAVIGATOR("settings")
    local quick
    for _, frame in ipairs(frames) do if frame.heading and frame.heading.text == "FQN settings" then quick = frame end end
    assert(quick and quick:IsShown())
    equal(quick.rows[5]:IsShown(), true)
    quick.search:SetText("Quiet navigation")
    quick.search.scripts.OnTextChanged()
    equal(quick.rows[1].entry.key, "quietNavigation")
    equal(quick.rows[2]:IsShown(), false)
    quick.rows[1]:Click()
    equal(env.ForeverQuestNavigatorDB.quietNavigation, false)
    flush()
    quick.rows[1]:Click()
    equal(env.ForeverQuestNavigatorDB.quietNavigation, true)
    flush()
    quick.search:SetText("Tracker opacity")
    quick.search.scripts.OnTextChanged()
    local originalOpacity = env.ForeverQuestNavigatorDB.opacityPercent
    quick.rows[1]:Click() equal(env.ForeverQuestNavigatorDB.opacityPercent, originalOpacity)
    quick.rows[1].minus:Click()
    equal(env.ForeverQuestNavigatorDB.opacityPercent, math.max(0, originalOpacity - 5))
    settingsByKey.opacityPercent:SetValue(originalOpacity)
    quick.search:SetText("")
    quick.search.scripts.OnTextChanged()
    quick.advanced:Click()
    assert(quick.next.enabled)
    do (function()
        quick.search:SetText("Language") quick.search.scripts.OnTextChanged()
        equal(quick.rows[1].entry.key, "language") assert(quick.rows[1].choose:IsShown())
        local previousLanguage = env.ForeverQuestNavigatorDB.language
        quick.rows[1].choose:Click() equal(#historyMenu.entries, 7) -- auto, de, en, fr, es, it, pt-BR
        for _, entry in ipairs(historyMenu.entries) do if entry.label:find("Deutsch", 1, true) then entry.restore() break end end
        equal(env.ForeverQuestNavigatorDB.language, "deDE")
        settingsByKey.language:SetValue(previousLanguage)
        quick.search:SetText("no_such_fqn_setting") quick.search.scripts.OnTextChanged()
        equal(quick.rows[1]:IsShown(), false) equal(quick.clear:IsShown(), true)
        quick.clear:Click() equal(quick.search:GetText(), "")
        quick.search:SetText("Quiet navigation") quick.search.scripts.OnTextChanged()
        local previousQuiet = env.ForeverQuestNavigatorDB.quietNavigation
        quick.rows[1].toggle:Click() flush() equal(env.ForeverQuestNavigatorDB.quietNavigation, not previousQuiet)
        quick.rows[1].toggle:Click() flush() equal(env.ForeverQuestNavigatorDB.quietNavigation, previousQuiet)
        reloadedAddon.UI.ToolHub.Open("finder")
        reloadedAddon.UI.ToolHub.Open("settings")
        equal(quick.search:GetText(), "Quiet navigation")
        quick.clearQuery:Click() equal(quick.search:GetText(), "")
        local hub = reloadedAddon.UI.ToolHub
        hub.Open("help") equal(hub.key, "help") equal(quick:IsShown(), false)
        hub.root.back:Click() equal(hub.key, "settings") assert(quick:IsShown())
    end)() end
    reloadedAddon.UI.ToolHub.Open("automatic")
    local planning
    for _, frame in ipairs(frames) do if frame.heading and frame.heading.text == "Quest planning" then planning = frame end end
    assert(planning and planning:IsShown())
    planning.modeSelector:Click() equal(#historyMenu.entries, 10)
    historyMenu.entries[5].restore() equal(planning.mode, "items")
    planning:SelectMode("turnIns")
    planning.scripts.OnUpdate(planning, 1)
    assert(planning.summary.text:find("turn-ins", 1, true))
    env.SlashCmdList.FOREVERQUESTNAVIGATOR("plan")
    equal(planning:IsShown(), true)
    local previousCombat = env.InCombatLockdown
    updatedTracker:Show()
    if #timers > 0 then flush() end
    do
        equal(settingsByKey.navigatorLayout, nil)
        settingsByKey.navigatorView:SetValue("all")
        settingsByKey.theme:SetValue("midnight")
        settingsByKey.reducedColors:SetValue(true)
        flush()
        equal(reloadedAddon.UI.Theme.design, "midnight") equal(reloadedAddon.UI.Theme.reducedColors, true)
        assert(updatedTracker.nextBoard:IsShown())
        equal(updatedTracker.nextBoard.parent, updatedTracker.scrollBody)
        local previousEnvironment = updatedTracker.environmentExpanded
        updatedTracker.nextBoard.environment:Click() equal(updatedTracker.environmentExpanded, not previousEnvironment)
        updatedTracker.nextBoard.environment:Click() equal(updatedTracker.environmentExpanded, previousEnvironment)
        settingsByKey.theme:SetValue("graphite") settingsByKey.reducedColors:SetValue(false)
        settingsByKey.navigatorView:SetValue("goal") if #timers > 0 then flush() end
        equal(updatedTracker.nextBoard:IsShown(), false)
        settingsByKey.navigatorView:SetValue("all") if #timers > 0 then flush() end
    end
    local selectedBeforeCombat = reloadedAddon.GetNavigationSnapshot().activeQuestID
    env.InCombatLockdown = function() return true end
    fire("PLAYER_REGEN_DISABLED")
    flush()
    equal(reloadedAddon.GetNavigationSnapshot().activeQuestID, selectedBeforeCombat)
    equal(navigation.quiet, true)
    playerX = 0.5
    distanceTicker.tick()
    equal(reloadedAddon.GetNavigationSnapshot().activeQuestID, selectedBeforeCombat)
    local detailBeforeCombat = env.ForeverQuestNavigatorDB.detailMode
    env.InCombatLockdown = function() return false end
    fire("PLAYER_REGEN_ENABLED")
    flush()
    equal(navigation.quiet, false)
    equal(reloadedAddon.GetNavigationSnapshot().activeQuestID, 1001)
    equal(env.ForeverQuestNavigatorDB.detailMode, detailBeforeCombat)
    mainMapButton:Click("RightButton")
    MenuAction("Target unreachable — lower priority for 10 min")
    flush()
    equal(reloadedAddon.GetNavigationSnapshot().feedback[1001].kind, "blocked")
    equal(reloadedAddon.GetNavigationSnapshot().activeQuestID, 1002)
    equal(env.ForeverQuestNavigatorCharacterDB.skippedQuests[1001], nil)
    env.SlashCmdList.FOREVERQUESTNAVIGATOR("feedback")
    local feedbackManager = Window("Temporary feedback")
    equal(feedbackManager.rows[1].entry.id, 1001)
    assert(feedbackManager.rows[1].label.text:find("Target unreachable", 1, true))
    feedbackManager.rows[1].clear:Click()
    flush()
    equal(reloadedAddon.GetNavigationSnapshot().feedback[1001], nil)
    feedbackManager.scripts.OnUpdate(feedbackManager, 1)
    equal(feedbackManager.rows[1]:IsShown(), false)
    local beforeProfiles, beforeOpacity = env.ForeverQuestNavigatorCharacterDB.skippedQuests, env.ForeverQuestNavigatorDB.opacityPercent
    env.SlashCmdList.FOREVERQUESTNAVIGATOR("profiles")
    local profiles = Window("Appearance profiles")
    profiles.buttons[1]:Click()
    equal(env.ForeverQuestNavigatorDB.detailMode, detailBeforeCombat)
    equal(env.ForeverQuestNavigatorDB.opacityPercent, beforeOpacity)
    assert(profiles.preview.text:find("Changes before applying", 1, true))
    profiles.apply:Click()
    if #timers > 0 then flush() end
    equal(env.ForeverQuestNavigatorDB.detailMode, "compact")
    equal(env.ForeverQuestNavigatorCharacterDB.skippedQuests, beforeProfiles)
    profiles.buttons[2]:Click()
    profiles.apply:Click()
    if #timers > 0 then flush() end
    equal(env.ForeverQuestNavigatorDB.detailMode, "detailed")
    mainMapButton:Click()
    assert(env.WorldMapFrame.activePinCount >= 2)
    equal(marker.ordinal, 1) equal(marker.number.text, "1")
    equal(pinPool[2].ordinal, 2) equal(pinPool[2].number.text, "2")
    assert(marker.width > pinPool[2].width)
    settingsByKey.showRouteMarkers:SetValue(false)
    equal(env.WorldMapFrame.activePinCount, 1) equal(marker.ordinal, nil)
    settingsByKey.showRouteMarkers:SetValue(true)
    assert(env.WorldMapFrame.activePinCount >= 2)
    pinPool[2]:OnClick("RightButton")
    equal(env.WorldMapFrame.activePinCount, 0)
    mainMapButton:Click("RightButton")
    local feedbackGroup, diagnosticGroup
    local secondary
    for _, entry in ipairs(historyMenu.entries) do
        assert(entry.label ~= "Report an unsuitable target position")
        if entry.label == "More actions" then secondary = entry end
    end
    assert(secondary and #historyMenu.entries <= 7) -- compact top level; "skip" is a main action
    for _, entry in ipairs(secondary.entries) do
        if entry.label == "Recommendation feedback" then feedbackGroup = entry end
        if entry.label == "Diagnostics" then diagnosticGroup = entry end
    end
    assert(feedbackGroup and #feedbackGroup.entries >= 4)
    assert(diagnosticGroup and #diagnosticGroup.entries == 1)
    local originalObjectives = reloadedAddon.QuestieIntegration.GetObjectiveMarkers
    reloadedAddon.QuestieIntegration.GetObjectiveMarkers = function()
        return {[1002] = {{mapID = 10, x = .68, y = .5, objectiveIndex = 1}, {mapID = 10, x = .95, y = .5, objectiveIndex = 1}}}
    end
    fire("QUEST_LOG_UPDATE") flush()
    rowOne:Click("RightButton")
    MenuAction("Try another known area for this objective")
    flush()
    local switched = reloadedAddon.GetNavigationSnapshot()
    equal(switched.activeQuestID, 1002) equal(switched.objectiveLock.index, 1)
    near(switched.measurements[1002].marker.x, .95)
    equal(env.ForeverQuestNavigatorCharacterDB.skippedQuests[1002], nil)
    mainMapButton:Click("RightButton")
    MenuAction("Allow avoided objective areas again")
    flush()
    near(reloadedAddon.GetNavigationSnapshot().measurements[1002].marker.x, .68)
    mainMapButton:Click("RightButton")
    MenuAction(reloadedAddon.L.ClearActiveQuest)
    flush()
    equal(reloadedAddon.GetNavigationSnapshot().view.manual, false)
    do (function()
        local function Window(title)
            for _, frame in ipairs(frames) do if frame.heading and frame.heading.text == title then return frame end end
            error("Missing window " .. title)
        end
        env.SlashCmdList.FOREVERQUESTNAVIGATOR("share")
        local transfer = Window("Export / import appearance")
        local opacity = env.ForeverQuestNavigatorDB.opacityPercent
        transfer.input:SetText("FQN-DISPLAY-1\nopacityPercent=15")
        transfer.inspect:Click()
        equal(env.ForeverQuestNavigatorDB.opacityPercent, opacity)
        equal(transfer.apply.enabled, true)
        transfer.apply:Click()
        equal(env.ForeverQuestNavigatorDB.opacityPercent, 15)
        reloadedAddon.UndoLastChange()
        equal(env.ForeverQuestNavigatorDB.opacityPercent, opacity)
        env.SlashCmdList.FOREVERQUESTNAVIGATOR("detour")
        local detour = Window("Temporary stop")
        local selected = reloadedAddon.GetNavigationSnapshot().activeQuestID
        local px = playerX
        detour.inputs[1]:SetText(tostring(currentMapID))
        detour.inputs[2]:SetText(tostring((px + .1) * 100))
        detour.inputs[3]:SetText("50")
        detour.inputs[4]:SetText("Bridge stop")
        detour.start:Click()
        equal(detour.status.text, "Temporary stop active") flush()
        equal(reloadedAddon.GetNavigationSnapshot().activeQuestID, selected)
        detour.start:Click() flush()
        playerX = px + .1
        distanceTicker.tick()
        equal(detour.actions.active(), false) flush()
        playerX = px
        detour.map:Click()
        detour.cancel:Click() flush()
        equal(detour.status.text, "Quest navigation resumed.")
        equal(reloadedAddon.GetNavigationSnapshot().activeQuestID, selected)
    end)() end
    reloadedAddon.QuestieIntegration.GetObjectiveMarkers = originalObjectives
    local originalEntries, originalCapacity = api.GetNumQuestLogEntries, api.GetMaxNumQuestsCanAccept
    api.GetNumQuestLogEntries = function() return originalEntries(), 2 end
    api.GetMaxNumQuestsCanAccept = function() return 2 end
    fire("QUEST_LOG_UPDATE") flush()
    equal(reloadedAddon.GetNavigationSnapshot().capacity.full, true)
    assert(routeNote.text:find("Frees a quest-log slot", 1, true))
    mainMapButton:Click("RightButton")
    MenuAction("Inconvenient now — lower priority for 10 min")
    flush()
    env.SlashCmdList.FOREVERQUESTNAVIGATOR("feedback")
    assert(feedbackManager.rows[1]:IsShown())
    feedbackManager.all:Click()
    flush()
    feedbackManager.scripts.OnUpdate(feedbackManager, 1)
    equal(feedbackManager.all.enabled, false)
    equal(env.ForeverQuestNavigatorCharacterDB.skippedQuests, beforeProfiles)
    api.GetNumQuestLogEntries, api.GetMaxNumQuestsCanAccept = originalEntries, originalCapacity
    -- Lua 5.1 limits locals per function; keep the extra workflow in its own scope.
    do (function()
    planning:Hide()
    env.ForeverQuestNavigator_HandleBinding("plan")
    equal(planning:IsShown(), true)
    feedbackManager:Hide()
    env.ForeverQuestNavigator_HandleBinding("feedback")
    equal(feedbackManager:IsShown(), true)
    equal(env.BINDING_NAME_FOREVERQUESTNAVIGATOR_PLAN, "Open quest planning")
    equal(env.BINDING_NAME_FOREVERQUESTNAVIGATOR_CAMP, "Navigate to another known area for the active objective")
    reloadedAddon.QuestieIntegration.GetObjectiveMarkers = function()
        return {[1002] = {{mapID = 10, x = .68, y = .5, objectiveIndex = 1}, {mapID = 10, x = .95, y = .5, objectiveIndex = 1}}}
    end
    PinQuest(1002) flush()
    do (function()
        local review = reloadedAddon.OpenExcursionFromArea()
        local plan = {stops = {{quest = {id = 1002, title = "Other patrol"}, action = "objective",
            target = {mapID = 10, x = .68, y = .5, objectiveIndex = 1}}}, index = 1, xp = 0, unknownXP = 1, missing = 0}
        review.plan = plan review:Refresh()
        equal(plan.running, nil)
        review.start:Click() flush()
        equal(plan.running, true) equal(reloadedAddon.GetNavigationSnapshot().activeQuestID, 1002)
        review.pause:Click() flush() equal(plan.running, false)
        do (function()
            local originalOffers = reloadedAddon.QuestieIntegration.GetNearbyOffers
            local originalX, originalOffersSetting = playerX, env.ForeverQuestNavigatorDB.showQuestieOffers
            local offer = {id = 5555, title = "Pickup for outing", level = 11, levelPenalty = 0,
                marker = {mapID = 10, x = .5, y = .5}, objectiveMarker = {mapID = 10, x = .68, y = .5},
                objectiveYards = 180, journeyYards = 190, yards = 10, east = 10, north = 0}
            reloadedAddon.QuestieIntegration.GetNearbyOffers = function() return {offer} end
            env.ForeverQuestNavigatorDB.showQuestieOffers = true
            fire("QUEST_LOG_UPDATE") flush()
            review.plan = {stops = {{quest = offer, action = "accept", target = offer.marker}, plan.stops[1]},
                index = 1, xp = 0, unknownXP = 2, missing = 0}
            review:Refresh() review.start:Click() flush()
            assert(updatedTracker.detour and updatedTracker.detour.excursion)
            playerX = .5 directionTicker.tick()
            assert(updatedTracker.detour and updatedTracker.detour.excursion, "Arrival must wait for actual quest acceptance")
            review.pause:Click() flush() equal(updatedTracker.detour, nil)
            reloadedAddon.QuestieIntegration.GetNearbyOffers = originalOffers
            env.ForeverQuestNavigatorDB.showQuestieOffers, playerX = originalOffersSetting, originalX
            fire("QUEST_LOG_UPDATE") flush()
        end)() end
        review:Hide()
        PinQuest(1002) flush()
        do (function()
            local previousNote = reloadedAddon.UndoHistory.Copy(env.ForeverQuestNavigatorCharacterDB.questNotes[1002])
            local noteEditor = reloadedAddon.OpenQuestNote(1002, false)
            noteEditor.edit:SetText("Eingang im Norden · persönliche Notiz") noteEditor.save:Click() flush()
            equal(reloadedAddon.GetQuestNoteText(1002), "Eingang im Norden · persönliche Notiz")
            assert(updatedTracker.questSummary:GetText():find("Eingang im Norden", 1, true))
            assert(not reloadedAddon.GetNavigationSnapshot().view.reason:find("persönliche Notiz", 1, true))
            noteEditor = reloadedAddon.OpenQuestNote(1002, false) noteEditor.clear:Click() flush()
            equal(reloadedAddon.GetQuestNoteText(1002), nil)
            env.ForeverQuestNavigatorCharacterDB.questNotes[1002] = previousNote
            fire("QUEST_LOG_UPDATE") flush()
        end)() end
    end)() end
    do (function()
        mainMapButton:Click("RightButton")
        MenuAction("Prioritize until objectives complete") flush()
        assert(tooltip ~= nil)
        mainMapButton.scripts.OnEnter(mainMapButton)
        assert(tooltip.lines[1]:find("Prioritize until objectives complete", 1, true))
        mainMapButton:Click("RightButton")
        MenuAction("Prioritize until turned in") flush()
        mainMapButton.scripts.OnEnter(mainMapButton)
        assert(tooltip.lines[1]:find("Prioritize until turned in", 1, true))
        mainMapButton:Click("RightButton") MenuAction("Resume FQN auto select") flush()
        PinQuest(1002) flush()
    end)() end
    mainMapButton:Click("RightButton")
    MenuAction("Save my position as this objective's access point")
    flush()
    playerX = .58
    mainMapButton:Click("RightButton")
    MenuAction("Append my position as the next access waypoint")
    flush()
    local accessData = env.ForeverQuestNavigatorCharacterDB.accessPoints[1002][1]
    equal(#accessData.points, 2)
    mainMapButton:Click("RightButton")
    MenuAction("Navigate via access point again")
    flush()
    equal(reloadedAddon.GetNavigationSnapshot().measurements[1002].marker.accessStep, 1)
    env.OptionsAction.accessManager()
    manager.search:SetText("Other patrol") manager.search.scripts.OnTextChanged()
    local routeRow
    for _, row in ipairs(manager.rows) do if row.entry and row.entry.questID == 1002 and row.entry.index == 1 then routeRow = row end end
    assert(routeRow) routeRow.route:Click()
    local routeEditor = Window("Access route waypoints")
    equal(routeEditor.rows[2]:IsShown(), true)
    routeEditor.rows[2].up:Click()
    near(routeEditor.rows[1].point.x, .58)
    flush()
    routeEditor.rows[2].remove:Click()
    equal(#accessData.points, 1)
    flush()
    mainMapButton:Click("RightButton")
    MenuAction("Remove this objective's access point")
    flush()
    env.ForeverQuestNavigator_HandleBinding("camp")
    flush()
    near(reloadedAddon.GetNavigationSnapshot().measurements[1002].marker.x, .95)
    equal(env.ForeverQuestNavigatorCharacterDB.skippedQuests[1002], nil)

    local oldCanShow = api.ShouldShowQuestRewards
    api.ShouldShowQuestRewards = function(id) return id == 1002 end
    local rewardCalls, rewardSelection = 0, selectedQuest
    env.GetQuestLogRewardMoney = function(id) equal(id, 1002) rewardCalls = rewardCalls + 1 return 12345 end
    env.GetNumQuestLogRewards = function(id) equal(id, 1002) return 1 end
    env.GetNumQuestLogChoices = function(id) equal(id, 1002) return 2 end
    env.GetQuestLogRewardInfo = function(index, id) equal(id, 1002) return "Quest potion", nil, 3, 1, true, 10 end
    env.GetQuestLogChoiceInfo = function(index, id) equal(id, 1002) return index == 2 and "Quest staff" or nil, nil, 1, 2, true, 10 + index end
    fire("QUEST_LOG_UPDATE") flush()
    mainMapButton.scripts.OnEnter(mainMapButton)
    assert(updatedTracker.rewardDetails.text:find("1g 23s 45c", 1, true))
    assert(updatedTracker.rewardDetails.text:find("Guaranteed items:", 1, true))
    assert(updatedTracker.rewardDetails.text:find("Choose one reward:", 1, true))
    assert(not updatedTracker.detailExplanation.text:find("1g 23s 45c", 1, true))
    assert(tooltip.lines[1]:find("complete information", 1, true))
    equal(selectedQuest, rewardSelection)
    equal(reloadedAddon.QuestRewards.HasPending(), true)
    local callsBefore = rewardCalls
    distanceTicker.tick()
    equal(rewardCalls, callsBefore)
    settingsByKey.showQuestRewards:SetValue(false) flush()
    equal(rewardCalls, callsBefore)
    settingsByKey.showQuestRewards:SetValue(true) flush()
    env.GetItemInfo = function(id) if id == 11 then return "Quest sword" end end
    fire("GET_ITEM_INFO_RECEIVED", 11, true) flush()
    equal(reloadedAddon.QuestRewards.HasPending(), false)
    mainMapButton.scripts.OnEnter(mainMapButton)
    assert(updatedTracker.rewardDetails.text:find("Quest sword x1", 1, true))
    fire("GET_ITEM_INFO_RECEIVED", 15, true)
    equal(#timers, 0)
    equal(selectedQuest, rewardSelection)
    api.ShouldShowQuestRewards = oldCanShow
    do (function()
        local savedDetail = env.ForeverQuestNavigatorDB.detailMode
        profiles.buttons[1]:Click() profiles.apply:Click()
        if #timers > 0 then flush() end
        equal(env.ForeverQuestNavigatorDB.detailMode, "compact")
        env.SlashCmdList.FOREVERQUESTNAVIGATOR("undo")
        if #timers > 0 then flush() end
        equal(env.ForeverQuestNavigatorDB.detailMode, savedDetail)
        equal(env.ForeverQuestNavigatorCharacterDB.skippedQuests, beforeProfiles)

        mainMapButton:Click("RightButton") MenuAction("Save my position as this objective's access point") flush()
        playerX = .66
        mainMapButton:Click("RightButton") MenuAction("Append my position as the next access waypoint") flush()
        routeEditor:Refresh()
        equal(#env.ForeverQuestNavigatorCharacterDB.accessPoints[1002][1].points, 2)
        routeEditor.rows[2].remove:Click() flush()
        equal(#env.ForeverQuestNavigatorCharacterDB.accessPoints[1002][1].points, 1)
        env.SlashCmdList.FOREVERQUESTNAVIGATOR("undo") flush()
        equal(#env.ForeverQuestNavigatorCharacterDB.accessPoints[1002][1].points, 2)
        equal(routeEditor.rows[2]:IsShown(), true)

        mainMapButton:Click("RightButton") MenuAction("Too difficult — lower priority for 10 min") flush()
        env.SlashCmdList.FOREVERQUESTNAVIGATOR("feedback")
        feedbackManager.rows[1].clear:Click() flush()
        equal(reloadedAddon.GetNavigationSnapshot().feedback[1002], nil)
        env.SlashCmdList.FOREVERQUESTNAVIGATOR("undo") flush()
        equal(reloadedAddon.GetNavigationSnapshot().feedback[1002].kind, "hard")
        feedbackManager.rows[1].clear:Click() flush()
        local clockBefore = env.GetTime
        local now = clockBefore()
        env.GetTime = function() return now + 700 end
        equal(reloadedAddon.Undo:Undo(), false)
        equal(reloadedAddon.GetNavigationSnapshot().feedback[1002], nil)
        env.GetTime = clockBefore
        env.SlashCmdList.FOREVERQUESTNAVIGATOR("history")
        local history = Window("Changes and undo")
        assert(history:IsShown()) history.discard:Click()

        local oldLookup, oldCount, oldItemName, oldChains = reloadedAddon.QuestieIntegration.GetObjectiveItemID,
            env.GetItemCount, env.GetItemInfo, reloadedAddon.QuestieRoutes.GetChains
        reloadedAddon.QuestieIntegration.GetObjectiveItemID = function(id, index) if index == 1 then return 77 end end
        env.GetItemCount = function(id, bank) equal(id, 77) equal(bank, false) return 5 end
        env.GetItemInfo = function(id) if id == 77 then return "Shared supply" elseif id == 11 then return "Quest sword" end end
        objectives[1001] = {{text = "Supply A", type = "item", numRequired = 10, numFulfilled = 5}}
        objectives[1002] = {{text = "Supply B", type = "item", numRequired = 8, numFulfilled = 5}}
        reloadedAddon.QuestieRoutes.GetChains = function()
            return {[1002] = {finisher = {mapID = 10, x = .5, y = .5}, followUps = {"Next patrol"},
                stops = {{mapID = 10, x = .51, y = .5, action = "objective", depth = 1, questID = 2100, title = "Next patrol"}}}}
        end
        reloadedAddon.ClearQuestieCaches() -- the chain source was replaced in this test
        fire("QUEST_LOG_UPDATE") flush()
        local shared = reloadedAddon.GetNavigationSnapshot().sharedItems
        equal(#shared, 1) equal(shared[1].required, 18) equal(shared[1].remaining, 13)
        env.SlashCmdList.FOREVERQUESTNAVIGATOR("plan") planning:SelectMode("items")
        assert(planning.rows[1]:GetText():find("Shared supply", 1, true))
        assert(planning.rows[1]:GetText():find("13", 1, true))
        planning:SelectMode("chains")
        assert(planning.rows[2].detail:find("Next patrol", 1, true))
        assert(planning.rows[1].detail:find(reloadedAddon.L.UnknownFollowUps, 1, true))

        local oldLevel = env.UnitLevel
        quests[2].level = 14
        env.UnitLevel = function() return 12 end
        fire("PLAYER_LEVEL_UP", 12) flush()
        local levelButton
        for _, button in ipairs(frames) do if button.text == "One quest now fits your level better — click" then levelButton = button end end
        env.SlashCmdList.FOREVERQUESTNAVIGATOR("levels")
        assert(levelButton and levelButton:IsShown(), Window("Quests after your level-up").edit.text)
        levelButton:Click()
        local levelReport = Window("Quests after your level-up")
        assert(levelReport.edit.text:find("Other patrol", 1, true))

        local compute, computations = reloadedAddon.NavigationController.Compute, 0
        reloadedAddon.NavigationController.Compute = function(input) computations = computations + 1 return compute(input) end
        fire("QUEST_LOG_UPDATE") flush()
        local beforeIdle = computations
        distanceTicker.tick() distanceTicker.tick()
        equal(computations, beforeIdle)
        playerX = playerX + .0001 distanceTicker.tick()
        equal(computations, beforeIdle)
        playerX = playerX + .01 distanceTicker.tick()
        assert(computations > beforeIdle)
        local beforeProgress = computations
        objectives[1002][1].numFulfilled = 6
        fire("QUEST_LOG_CRITERIA_UPDATE", 1002) flush()
        assert(computations > beforeProgress)
        mainMapButton:Click("RightButton") MenuAction("Too difficult — lower priority for 10 min") flush()
        local beforeExpiry = computations
        local beforeClock, beforeNow = env.GetTime, env.GetTime()
        env.GetTime = function() return beforeNow + 700 end
        distanceTicker.tick()
        assert(computations > beforeExpiry)
        equal(reloadedAddon.GetNavigationSnapshot().feedback[1002], nil)
        env.GetTime = beforeClock
        reloadedAddon.NavigationController.Compute = compute
        settingsByKey.fontPercent:SetValue(140)
        equal(rowOne.reward:IsShown(), false) assert(rowOne.actionBadge:IsShown())
        settingsByKey.adaptiveLayout:SetValue(false) flush()
        assert(rowOne:GetHeight() > 36)
        equal(env.ForeverQuestNavigatorDB.detailMode, "detailed")
        settingsByKey.fontPercent:SetValue(100)
        settingsByKey.adaptiveLayout:SetValue(true) flush()
        env.UnitLevel, env.GetItemCount, env.GetItemInfo = oldLevel, oldCount, oldItemName
        reloadedAddon.QuestieIntegration.GetObjectiveItemID, reloadedAddon.QuestieRoutes.GetChains = oldLookup, oldChains
    end)() end
    do (function()
        local function Window(name)
            for index = #frames, 1, -1 do
                local frame = frames[index]
                if frame.heading and frame.heading.text == name then return frame end
            end
            error("Missing demo window " .. name)
        end
        local beforeSettings = reloadedAddon.UndoHistory.Copy(env.ForeverQuestNavigatorDB)
        local beforeCharacter = reloadedAddon.UndoHistory.Copy(env.ForeverQuestNavigatorCharacterDB)
        local data = {mapID = 10, level = 14, width = 1000, height = 500, zone = {name = "Demo DB zone"}, records = {}}
        for id = 1, 7 do
            data.records[id] = {id = id, title = "DB Demo Quest " .. id, level = 14, xp = 900,
                starter = {mapID = 10, x = .4, y = .4}, finisher = {mapID = 10, x = .4, y = .4},
                goals = {{index = 1, text = "DB objective " .. id}},
                markers = {{mapID = 10, x = .4 + id * .01, y = .4, objectiveIndex = 1, objective = true}}}
        end
        local loader = reloadedAddon.DemoData.Load
        reloadedAddon.DemoData.Load = function() return data end
        env.SlashCmdList.FOREVERQUESTNAVIGATOR("demo")
        equal(reloadedAddon.DemoMode.IsActive(), true) equal(updatedTracker:IsShown(), false)
        local controls = Window("Screenshot demo")
        equal(controls:IsShown(), true)
        controls.plan:Click()
        local planningDemo = Window("Quest planning")
        assert(planningDemo.demoBadge and planningDemo:IsShown())
        controls.scene:Click()
        equal(planningDemo.getModel().scene, "turnins")
        controls.map:Click()
        equal(openedMap, 10)
        controls.shot:Click()
        equal(controls:IsShown(), false)
        env.SlashCmdList.FOREVERQUESTNAVIGATOR("demo")
        equal(controls:IsShown(), true)
        fire("QUEST_LOG_UPDATE") flush()
        equal(updatedTracker:IsShown(), false)
        env.SlashCmdList.FOREVERQUESTNAVIGATOR("demo off") flush()
        equal(reloadedAddon.DemoMode.IsActive(), false) equal(updatedTracker:IsShown(), true)
        equal(planningDemo:IsShown(), false)
        assert(reloadedAddon.UndoHistory.Same(beforeSettings, env.ForeverQuestNavigatorDB))
        assert(reloadedAddon.UndoHistory.Same(beforeCharacter, env.ForeverQuestNavigatorCharacterDB))
        reloadedAddon.DemoData.Load = function() return nil, "Missing demo data" end
        env.SlashCmdList.FOREVERQUESTNAVIGATOR("demo")
        equal(reloadedAddon.DemoMode.IsActive(), false) equal(updatedTracker:IsShown(), true)
        reloadedAddon.DemoData.Load = loader
    end)() end
    reloadedAddon.QuestieIntegration.GetObjectiveMarkers = originalObjectives
    do (function()
        local live = reloadedAddon.GetPlanningWorkspace()
        local previousPlan, previousPending = live.plan, live.pending
        local previousX, oldComplete = playerX, complete[1002]
        live.plan, live.pending = reloadedAddon.TourPlan.New(), nil
        complete[1002] = nil
        live:Action("add", {quest = {id = 1002, title = "Other patrol"}})
        live:Action("start") flush()
        equal(reloadedAddon.GetNavigationSnapshot().activeQuestID, 1002)
        equal(reloadedAddon.GetNavigationSnapshot().decision, "tour")
        equal(env.ForeverQuestNavigatorCharacterDB.navigationPlan.plan.stops[1].id, 1002)
        complete[1002] = true fire("QUEST_LOG_UPDATE") flush()
        equal(#live.plan.stops, 0) equal(live.plan.running, false)
        complete[1002] = oldComplete
        live:Action("returnHere") flush()
        assert(live.plan.returnPoint)
        local returnX = live.plan.returnPoint.x
        playerX = returnX + .1
        live:Action("start") flush()
        assert(updatedTracker.detour and updatedTracker.detour.tourReturn)
        playerX = returnX
        directionTicker.tick()
        if #timers > 0 then flush() end
        equal(live.plan.running, false) equal(updatedTracker.detour, nil)
        live.plan, live.pending, playerX = previousPlan, previousPending, previousX
        live:Save()
    end)() end
    end)() end
    env.InCombatLockdown = previousCombat
    do (function()
        local dead, ghost, originalX = true, false, playerX
        env.UnitIsDead = function() return dead end
        env.UnitIsGhost = function() return ghost end
        env.UnitIsDeadOrGhost = function() return dead or ghost end
        env.C_DeathInfo = {GetCorpseMapPosition = function() return {x = .9, y = .5} end}
        fire("PLAYER_DEAD") flush()
        assert(updatedTracker.recoveryState and updatedTracker.recoveryState.active)
        dead, ghost = false, true fire("PLAYER_ALIVE") flush()
        directionTicker.tick()
        equal(updatedTracker.navigation.title.text, reloadedAddon.L.RecoveryTitle)
        equal(reloadedAddon.RecoveryState.target.x, .9)
        local frozen = reloadedAddon.RecoveryQuestID
        playerX = .1 fire("QUEST_LOG_UPDATE") flush() directionTicker.tick()
        equal(reloadedAddon.RecoveryQuestID, frozen)
        equal(updatedTracker.navigation.title.text, reloadedAddon.L.RecoveryTitle)
        equal(reloadedAddon.RecoveryState.target.x, .9)
        ghost = false fire("PLAYER_UNGHOST") flush()
        equal(updatedTracker.recoveryState, nil) equal(reloadedAddon.RecoveryState.target, nil)
        env.UnitIsDead, env.UnitIsGhost, env.UnitIsDeadOrGhost, env.C_DeathInfo = nil, nil, nil, nil
        playerX = originalX fire("QUEST_LOG_UPDATE") flush()
    end)() end
    do (function()
        local original = reloadedAddon.QuestieIntegration.GetCombatMarkers
        reloadedAddon.QuestieIntegration.GetCombatMarkers = function() return {[1002] = {{objectiveIndex = 1, npcID = 123}}} end
        PinQuest(1002) flush()
        env.InCombatLockdown = function() return true end
        env.UnitCanAttack = function(_, unit) return unit == "target" end
        env.UnitIsDeadOrGhost = function() return false end
        env.UnitGUID = function(unit) if unit == "target" then return "Creature-0-1-2-3-123-0001" end end
        env.UnitThreatSituation = function(_, unit) return unit == "target" and 1 or 0 end
        fire("QUEST_LOG_UPDATE") flush() fire("PLAYER_TARGET_CHANGED") directionTicker.tick()
        equal(updatedTracker.navigation.status.text, reloadedAddon.L.QuestEnemyEngaged)
        equal(reloadedAddon.GetNavigationSnapshot().activeQuestID, 1002)
        env.UnitGUID = function() error("identity unavailable") end
        fire("PLAYER_TARGET_CHANGED") directionTicker.tick()
        assert(updatedTracker.navigation.status.text ~= reloadedAddon.L.QuestEnemyEngaged)
        reloadedAddon.QuestieIntegration.GetCombatMarkers = original
        env.UnitCanAttack, env.UnitIsDeadOrGhost, env.UnitGUID, env.UnitThreatSituation = nil, nil, nil, nil
        env.InCombatLockdown = previousCombat fire("PLAYER_REGEN_ENABLED") flush()
    end)() end
    do (function()
        -- Found turn-in positions survive quest-log updates (Questie lookups are expensive).
        local original, lookups = reloadedAddon.QuestieRoutes.GetOutdoorTurnInMarker, {}
        reloadedAddon.QuestieRoutes.GetOutdoorTurnInMarker = function(api, mapType, maps, id, ...)
            local marker, known, name = original(api, mapType, maps, id, ...)
            if marker then lookups[id] = (lookups[id] or 0) + 1 end
            return marker, known, name
        end
        reloadedAddon.ClearQuestieCaches()
        fire("QUEST_LOG_UPDATE") flush() directionTicker.tick()
        local before = {}
        for id, count in pairs(lookups) do before[id] = count end
        assert(next(before), "at least one turn-in was looked up")
        fire("QUEST_LOG_UPDATE") flush() directionTicker.tick()
        fire("QUEST_LOG_UPDATE") flush() directionTicker.tick()
        for id, count in pairs(lookups) do equal(count, before[id] or 0, "no repeated turn-in lookup for quest " .. id) end
        reloadedAddon.QuestieRoutes.GetOutdoorTurnInMarker = original
        -- Quest chains are not rebuilt on a quest-log update that finishes nothing.
        local chainCalls, originalChains = 0, reloadedAddon.QuestieRoutes.GetChains
        reloadedAddon.QuestieRoutes.GetChains = function(...) chainCalls = chainCalls + 1 return originalChains(...) end
        reloadedAddon.ClearQuestieCaches()
        fire("QUEST_LOG_UPDATE") flush()
        local afterFirst = chainCalls
        fire("QUEST_LOG_UPDATE") flush()
        fire("QUEST_LOG_UPDATE") flush()
        assert(afterFirst >= 1) equal(chainCalls, afterFirst, "chains reused while nothing finished")
        fire("QUEST_DATA_LOAD_RESULT", 1001) flush()
        assert(chainCalls > afterFirst, "new quest data rebuilds the chains")
        reloadedAddon.QuestieRoutes.GetChains = originalChains
        -- /fqn perf breaks planning into its steps.
        local perf = reloadedAddon.Performance
        local oldClock = env.debugprofilestop
        env.debugprofilestop = function() return 0 end
        perf:Start() fire("QUEST_LOG_UPDATE") flush() directionTicker.tick()
        local report = perf:Report()
        assert(report:find("plan:measure", 1, true) and report:find("refresh:objectives", 1, true), report)
        perf.enabled = false env.debugprofilestop = oldClock
    end)() end
    do (function()
        -- A blocked protected action that names FQN is recorded with the function and told once.
        local before = #messages
        fire("ADDON_ACTION_FORBIDDEN", "OtherAddon", "CastSpellByName()")
        equal(#messages, before, "other addons are ignored")
        fire("ADDON_ACTION_FORBIDDEN", addonName, "Button:SetPassThroughButtons()")
        equal(#messages, before + 1) assert(messages[#messages]:find("SetPassThroughButtons", 1, true))
        fire("ADDON_ACTION_FORBIDDEN", addonName, "Button:SetPassThroughButtons()")
        equal(#messages, before + 1, "told only once")
        assert(table.concat(reloadedAddon.ErrorLog.Summary(), " "):find("forbidden x2", 1, true))
        -- A problem seen again in a newer version shows both: first and latest version.
        local log = reloadedAddon.ErrorLog
        log.Record("forbidden", "IsUserOAuthed()", nil, "0.2.8") log.Record("forbidden", "IsUserOAuthed()", nil, "0.3.0")
        assert(table.concat(log.Summary(), " "):find("forbidden x2 [0.2.8–0.3.0] IsUserOAuthed()", 1, true))
        -- Hearthstone binding is recorded per character.
        env.GetBindLocation = function() return "Goldshire" end
        fire("HEARTHSTONE_BOUND")
        local hearth = env.ForeverQuestNavigatorCharacterDB.hearth
        assert(hearth and hearth.name == "Goldshire" and hearth.mapID, "hearth point stored")
        -- /fqn time N opens the time-limited tour planner with N minutes.
        local opened, original = nil, reloadedAddon.OpenExcursionFromArea
        reloadedAddon.OpenExcursionFromArea = function(key, review) opened = {key = key, review = review} end
        env.SlashCmdList.FOREVERQUESTNAVIGATOR("time 45")
        assert(opened and opened.review == false, "time tour opened")
        reloadedAddon.OpenExcursionFromArea = original
        -- /fqn profile: own appearance, restored to the shared one when switched off.
        local db, character = env.ForeverQuestNavigatorDB, env.ForeverQuestNavigatorCharacterDB
        local font = db.fontPercent
        env.SlashCmdList.FOREVERQUESTNAVIGATOR("profile")
        equal(character.ownProfile, true)
        db.fontPercent = 130
        env.SlashCmdList.FOREVERQUESTNAVIGATOR("profile")
        equal(character.ownProfile, false) equal(db.fontPercent, font)
        env.GetBindLocation = nil
    end)() end
end)

assert(loadfile("tests/new_features.lua"))()(test, addon, equal, near)
assert(loadfile("tests/planning_features.lua"))()(test, addon, equal, near)
assert(loadfile("tests/personalization_features.lua"))()(test, addon, equal, near)
assert(loadfile("tests/routes_rewards.lua"))()(test, addon, equal, near)
assert(loadfile("tests/usability_insights.lua"))()(test, addon, equal, near)
assert(loadfile("tests/release_features.lua"))()(test, addon, equal, near)
assert(loadfile("tests/demo_features.lua"))()(test, addon, equal, near)
assert(loadfile("tests/stability_features.lua"))()(test, addon, equal, near)
assert(loadfile("tests/final_release_features.lua"))()(test, addon, equal, near)
assert(loadfile("tests/workspace_features.lua"))()(test, addon, equal, near)
assert(loadfile("tests/ux_features.lua"))()(test, addon, equal, near)
assert(loadfile("tests/pickup_planning.lua"))()(test, addon, equal, near)
assert(loadfile("tests/decision_brief.lua"))()(test, addon, equal, near)
assert(loadfile("tests/outing_improvements.lua"))()(test, addon, equal, near)
assert(loadfile("tests/tour_experience.lua"))()(test, addon, equal, near)
assert(loadfile("tests/adventure_support.lua"))()(test, addon, equal, near)
assert(loadfile("tests/journey_planning.lua"))()(test, addon, equal, near)
assert(loadfile("tests/mixed_quest_plan.lua"))()(test, addon, equal, near)
assert(loadfile("tests/presence_recovery.lua"))()(test, addon, equal, near)
assert(loadfile("tests/foundation.lua"))()(test, addon, equal, near)
assert(loadfile("tests/large_scenario.lua"))()(test, addon, equal, near)
test("Every addon file keeps headroom below Lua 5.1's 200 locals per main chunk", function()
    -- The WoW client refuses a file that exceeds the limit, which disables the whole addon.
    local minimum = 30
    for line in io.lines(addonName .. ".toc") do
        if line:match("%.lua$") then
            local path = line:gsub("\\", "/")
            local file = assert(io.open(path)) local source = file:read("*a") file:close()
            local names = {}
            for index = 1, minimum do names[index] = "headroomProbe" .. index end
            local _, problem = loadstring(source .. "\nlocal " .. table.concat(names, ", ") .. "\n", "=" .. path)
            assert(not problem, ("%s has fewer than %d free top-level locals; group state into tables: %s")
                :format(path, minimum, tostring(problem)))
        end
    end
end)
print(("%d tests passed (%s)."):format(testsPassed, _VERSION))
