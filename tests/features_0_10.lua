-- Tests for the way there (learned ways, trail, danger, voice, pace) and the story of a
-- character (city visit, level goal, bank, readiness, guild knowledge, earlier characters,
-- journal, chapters, mastery, palettes, settings as text) with their wiring.
return function(test, equal, near, mockUI, loadAddon)
    local function Load()
        local frames, createFrame, createFont = mockUI()
        local env = setmetatable({ CreateFrame = createFrame, CreateFont = createFont, UIParent = {},
            GetLocale = function() return "enUS" end, InCombatLockdown = function() return false end,
            GameTooltip = { SetOwner = function() end, SetText = function() end, AddLine = function() end, Show = function() end,
                Hide = function() end, IsOwned = function() return false end } }, { __index = _G })
        return loadAddon(env, false), env, frames, createFrame
    end

    -- Walks from point to point in steps of 10 yards.
    local function Walk(record, points)
        for index = 2, #points do
            local a, b = points[index - 1], points[index]
            local length = math.sqrt((b.x - a.x) ^ 2 + (b.y - a.y) ^ 2)
            for step = 0, math.floor(length / 10) do
                local part = step * 10 / length
                record({continent = 1, x = a.x + (b.x - a.x) * part, y = a.y + (b.y - a.y) * part})
            end
        end
        record({continent = 1, x = points[#points].x, y = points[#points].y})
    end

    test("Learned ways: the arrow follows your own way when it is clearly longer than the straight line", function()
        local ui = Load()
        local Ways = ui.Ways
        local store, last = Ways.New(), nil
        local function Record(point) last = Ways.Record(store, point, last) end
        -- Around an obstacle: north, west, back south. Straight A to B is 200 yards.
        Walk(Record, {{x = 0, y = 0}, {x = 300, y = 0}, {x = 300, y = -200}, {x = 0, y = -200}})
        local a, b = {continent = 1, x = 0, y = 0}, {continent = 1, x = 0, y = -200}
        local steer = assert(Ways.Steer(store, a, b))
        assert(steer.length > 700 and steer.length < 900, steer.length)
        assert(steer.point.x >= 30 and math.abs(steer.point.y) < 20, "leads north along the way first")
        -- Straight way: the straight line is fine.
        last = nil
        Walk(Record, {{x = -500, y = 0}, {x = -500, y = -300}})
        equal(Ways.Steer(store, {continent = 1, x = -500, y = 0}, {continent = 1, x = -500, y = -300}), nil)
        -- Unknown area, other continent, too close.
        equal(Ways.Steer(store, {continent = 1, x = 5000, y = 5000}, b), nil)
        equal(Ways.Steer(store, {continent = 2, x = 0, y = 0}, b), nil)
        equal(Ways.Steer(store, a, {continent = 1, x = 20, y = 0}), nil)
        -- A jump (teleport, loading screen) is not linked.
        local cells = store.count
        local jump = Ways.Record(store, {continent = 1, x = 2000, y = 2000}, last)
        equal(store.count, cells) equal(jump.cx, math.floor(2000 / Ways.CELL))
    end)

    test("Danger: deaths are merged, warned about and avoided by learned ways; high zones on the way", function()
        local ui = Load()
        local Danger, Ways = ui.Danger, ui.Ways
        local spots = {}
        Danger.Record(spots, {continent = 1, x = 300, y = -100}, 12, 1)
        Danger.Record(spots, {continent = 1, x = 310, y = -100}, 12, 2)
        equal(#spots, 1) equal(spots[1].n, 2)
        equal(Danger.Near(spots, {continent = 1, x = 320, y = -100}, 2), spots[1])
        equal(Danger.Near(spots, {continent = 1, x = 500, y = -100}, 2), nil)
        equal(Danger.Near(spots, {continent = 1, x = 320, y = -100}, 3), nil)
        -- Two ways around the obstacle; the northern one passes the death spot.
        local store, last = Ways.New(), nil
        local function Record(point) last = Ways.Record(store, point, last) end
        Walk(Record, {{x = 0, y = 0}, {x = 300, y = 0}, {x = 300, y = -200}, {x = 0, y = -200}})
        last = nil
        Walk(Record, {{x = 0, y = 0}, {x = -330, y = 0}, {x = -330, y = -200}, {x = 0, y = -200}})
        local a, b = {continent = 1, x = 0, y = 0}, {continent = 1, x = 0, y = -200}
        assert(Ways.Steer(store, a, b).point.x > 0, "the shorter northern way without danger")
        assert(Ways.Steer(store, a, b, Danger.Avoid(spots)).point.x < 0, "the southern way around the death spot")
        equal(Danger.Avoid({{continent = 1, x = 0, y = 0, n = 1}}), nil)
        -- Zones on the way: the first far above your level, capitals never.
        local zones = {{name = "Barrens", min = 10, max = 25}, {name = "Orgrimmar", city = true}, {name = "Desolace", min = 30, max = 40}}
        equal(Danger.RouteZone(zones, 14).name, "Desolace")
        equal(Danger.RouteZone(zones, 30), nil)
        equal(Danger.RouteZone(zones, nil), nil)
    end)

    test("Trail dots follow the way every 20 yards and fit the minimap at its zoom", function()
        local ui = Load()
        local Trail = ui.Trail
        local dots = Trail.Dots({x = 0, y = 0}, {{x = 30, y = 0}, {x = 30, y = -100}})
        equal(#dots, Trail.COUNT)
        near(dots[1].north, 20) near(dots[1].east, 0)
        near(dots[2].north, 30) near(dots[2].east, 10)
        local x, y = Trail.Pixel({east = 0, north = 20}, 0, false, 140, nil, false)
        near(x, 0) near(y, 20 * 140 / Trail.OUTDOOR[1])
        equal(Trail.Pixel({east = 0, north = 300}, 0, false, 140, nil, false), nil)
        -- Rotating minimap facing west: a target in the north is to the right.
        x, y = Trail.Pixel({east = 0, north = 20}, 0, false, 140, math.pi / 2, true)
        assert(x > 5 and math.abs(y) < .001)
        equal(#Trail.Dots(nil, {}), 0)
    end)

    test("Voice: turns, new targets, distance marks, held turns, a gap between cues and arrival once", function()
        local ui = Load()
        local Voice = ui.Voice
        equal(Voice.Turn(0, 1), "ahead") equal(Voice.Turn(1, 0), "right") equal(Voice.Turn(-1, 0), "left")
        equal(Voice.Turn(0, -1), "back") equal(Voice.Turn(.5, 1), "slightRight") equal(Voice.Turn(-.5, 1), "slightLeft")
        equal(Voice.Turn(nil, 1), nil)
        local state = {}
        local cue = Voice.Cue(state, {target = 1, right = 1, forward = 0, yards = 600, now = 0})
        equal(cue.turn, "right") equal(cue.yards, 600)
        equal(Voice.Cue(state, {target = 1, right = 1, forward = 0, yards = 600, now = 1}), nil)
        equal(Voice.Cue(state, {target = 1, right = 0, forward = 1, yards = 480, now = 3}), nil) -- too soon
        cue = Voice.Cue(state, {target = 1, right = 0, forward = 1, yards = 470, now = 7})
        equal(cue.turn, "ahead") equal(state.mark, 500)
        equal(Voice.Cue(state, {target = 1, right = -1, forward = 0, yards = 460, now = 14}), nil) -- turn not held yet
        cue = Voice.Cue(state, {target = 1, right = -1, forward = 0, yards = 450, now = 16})
        equal(cue.turn, "left")
        equal(Voice.Cue(state, {target = 1, arrived = true, now = 17}).arrived, true)
        equal(Voice.Cue(state, {target = 1, arrived = true, now = 30}), nil)
        equal(Voice.Cue(state, {target = 2, right = 0, forward = 1, yards = 90, now = 31}).turn, "ahead")
    end)

    test("Pace: time left from your progress, a long break starts again, drop rates from kills", function()
        local ui = Load()
        local Pace = ui.Pace
        local store = {}
        Pace.Progress(store, 7, 1, 0) Pace.Progress(store, 7, 1, 60)
        equal(Pace.StepSeconds(store, 7, 1), nil)
        Pace.Progress(store, 7, 1, 120)
        equal(Pace.StepSeconds(store, 7, 1), 60)
        equal(Pace.Left(store, 7, {{index = 1, have = 3, need = 10}, {index = 2, have = 0, need = 5}}), 420)
        equal(Pace.Left(store, 7, {{index = 1, have = 10, need = 10, finished = true}}), nil)
        Pace.Progress(store, 7, 1, 1000)
        equal(Pace.StepSeconds(store, 7, 1), nil)
        local drops = {}
        for _ = 1, 5 do Pace.Kill(drops, "7:2") end
        Pace.Item(drops, "7:2")
        equal(Pace.OneIn(drops, "7:2"), nil)
        for _ = 1, 4 do Pace.Kill(drops, "7:2") end
        Pace.Item(drops, "7:2") Pace.Item(drops, "7:2")
        equal(Pace.OneIn(drops, "7:2"), 3)
    end)

    test("City visit, level goal, bank items and quests hard alone", function()
        local ui = Load()
        local Errands = ui.Errands
        equal(Errands.TrainerDue(10, 8), true) equal(Errands.TrainerDue(10, 10), false) equal(Errands.TrainerDue(11, 10), false)
        equal(Errands.TrainerDue(13, 11), true) equal(Errands.TrainerDue(1, nil), false)
        local list = Errands.City({level = 10, trainedLevel = 8, durability = 50,
            turnIns = {{title = "Far", yards = 300}, {title = "Near", yards = 100}},
            professions = {{name = "Mining", rank = 73, max = 75}, {name = "Skinning", rank = 20, max = 75}},
            bank = {{name = "Linen Cloth", count = 2}}})
        local kinds = {}
        for _, entry in ipairs(list) do kinds[#kinds + 1] = entry.kind .. (entry.name and (":" .. entry.name) or "") end
        equal(table.concat(kinds, ","), "turnIn:Near,turnIn:Far,trainer,profession:Mining,bank:Linen Cloth,repair")
        equal(#Errands.City({level = 9, trainedLevel = 9, durability = 90}), 0)
        local goal = Errands.Goal({xpNeeded = 10000, xpPerHour = 5000, minutes = 150})
        equal(goal.minutes, 120) equal(goal.verdict, "easy")
        equal(Errands.Goal({xpNeeded = 10000, xpPerHour = 5000, minutes = 130}).verdict, "tight")
        equal(Errands.Goal({xpNeeded = 10000, xpPerHour = 5000, minutes = 100}).verdict, "no")
        equal(Errands.Goal({xpNeeded = 10000}).verdict, "unknown")
        equal(Errands.Goal({xpNeeded = 9000, xpPerHour = 5000, rested = 3000}).minutes, 72)
        equal(Errands.Goal({xpNeeded = 0}).verdict, "easy")
        local needs = Errands.BankNeeds({{quest = "Q", name = "Linen Cloth", have = 2, need = 10}, {quest = "Q", name = "Wool", have = 5, need = 5}},
            {["Linen Cloth"] = 20, Wool = 3})
        equal(#needs, 1) equal(needs[1].count, 8)
        equal(Errands.HardAlone({elite = true}, 20, 1), true) equal(Errands.HardAlone({elite = true}, 20, 3), false)
        equal(Errands.HardAlone({level = 23}, 20, 1), true) equal(Errands.HardAlone({level = 21}, 20, 1), false)
    end)

    test("Readiness, guild knowledge codec, earlier characters and their ghost", function()
        local ui = Load()
        local ready = ui.Readiness.Check(7, {Anna = {state = {quests = {{id = 7, done = 2, total = 2}}}},
            Bert = {state = {quests = {{id = 7, done = 1, total = 3}}}}, Cleo = {state = {quests = {{id = 8, done = 0, total = 1}}}}})
        equal(ready.ready[1], "Anna") equal(ready.missing[1].name, "Bert") equal(ready.missing[1].left, 2)
        equal(ui.Readiness.Check(9, {}), nil)
        local Guild = ui.GuildKnowledge
        local spawn = Guild.Decode(Guild.EncodeSpawn(7, 2, {mapID = 1429, x = .4567, y = .123}))
        equal(spawn.kind, "spawn") equal(spawn.questID, 7) equal(spawn.index, 2) near(spawn.point.x, .457) near(spawn.point.y, .123)
        local respawn = Guild.Decode(Guild.EncodeRespawn("Kolkar Bloodcharger", 184.4))
        equal(respawn.name, "Kolkar Bloodcharger") equal(respawn.seconds, 184)
        equal(Guild.Decode("G1|R|5|Boar"), nil) equal(Guild.Decode("G1|S|7|2|1429|1500|100"), nil)
        equal(Guild.Decode("1|0|7:1:2"), nil) equal(Guild.Decode(nil), nil)
        local Ghost = ui.Ghost
        local records = {A = {faction = "Horde", name = "Shamy", class = "SHAMAN"}, C = {faction = "Alliance", name = "Pally"}}
        Ghost.Add(records.A, 1, 10, 600) Ghost.Add(records.A, 2, 10, 900) Ghost.Add(records.A, 3, 10, 1300)
        Ghost.Add(records.C, 1, 10, 100)
        local me = {key = "B", faction = "Horde"}
        local ghost = Ghost.Compare(records, me, 1, 1200)
        equal(ghost.name, "Shamy") equal(ghost.seconds, -600)
        equal(Ghost.Compare(records, me, 1, 630).seconds, 0)
        equal(Ghost.Compare(records, me, 9, 100), nil)
        local nextID, name = Ghost.Next(records, me, 1, {[3] = true})
        equal(nextID, 3) equal(name, "Shamy")
        local order = Ghost.Order(records, me, {[2] = true, [3] = true})
        equal(order[2], 1) equal(order[3], 2)
        equal(Ghost.Order(records, {key = "A", faction = "Horde"}, {[2] = true}), nil)
    end)

    test("Journal, chain chapters, zone bests, palettes and settings as text", function()
        local ui = Load()
        local Journal = ui.Journal
        local journal = Journal.New()
        Journal.Add(journal, "level", 1, {level = 10, seconds = 900}) Journal.Add(journal, "level", 2, {level = 11, seconds = 1200})
        Journal.Add(journal, "chain", 3, {name = "Raptors", steps = 4}) Journal.Add(journal, "close", 4, {})
        Journal.Add(journal, "death", 5, {}) Journal.Add(journal, "master", 6, {})
        equal(journal.stats.fastest.level, 10) equal(journal.stats.longest.steps, 4)
        equal(journal.stats.close, 1) equal(journal.stats.deaths, 1) equal(journal.stats.mastered, 1) equal(#journal.events, 6)
        equal(Journal.CloseCall(10, 100, false), true) equal(Journal.CloseCall(20, 100, false), false) equal(Journal.CloseCall(10, 100, true), false)
        local fields = {[1] = {nextQuestInChain = 2, name = "The First"}, [2] = {preQuestSingle = {1}, nextQuestInChain = 3},
            [3] = {preQuestSingle = {2}}, [5] = {nextQuestInChain = 6}, [6] = {preQuestSingle = {5}}}
        local function Field(id, name) return fields[id] and fields[id][name] end
        local chapter = ui.Chapter.Of(Field, 2)
        equal(chapter.index, 2) equal(chapter.total, 3) equal(chapter.name, "The First")
        equal(ui.Chapter.Of(Field, 3).index, 3)
        equal(ui.Chapter.Of(Field, 6), nil)
        local bests = {}
        equal(ui.Mastery.Best(bests, 17, 3600, "A"), true) equal(ui.Mastery.Best(bests, 17, 4000, "B"), false)
        equal(ui.Mastery.Best(bests, 17, 3000, "B"), true) equal(bests[17].name, "B")
        equal(ui.Palettes.Get("redGreen"), ui.Palettes.redGreen) equal(ui.Palettes.Get("order"), ui.Palettes.default)
        equal(ui.Palettes.Get(nil), ui.Palettes.default)
        local Code = ui.SettingsCode
        local text = Code.Export({a = true, b = 5, c = "x;y", d = {}}, {"c", "a", "b", "d"})
        equal(text, "FQN-S1;a=b1;b=n5;c=sx%3By")
        local values = Code.Import("  " .. text .. "\n", {"a", "b", "c"}, {a = false, b = 1, c = "z"})
        equal(values.a, true) equal(values.b, 5) equal(values.c, "x;y")
        values = Code.Import(text, {"a", "b"}, {a = "string", b = 1})
        equal(values.a, nil) equal(values.b, 5) equal(values.c, nil)
        equal(Code.Import("hello", {"a"}, {}), nil)
    end)

    test("Ways wiring: learns while walking, steers the arrow, trail, voice, ring and deaths", function()
        local ui, env, frames, createFrame = Load()
        env._G = env
        env.ForeverQuestNavigatorDB, env.ForeverQuestNavigatorCharacterDB = {}, {}
        env.IsInInstance = function() return false end
        env.IsIndoors = function() return false end
        env.GetPlayerFacing = function() return 0 end
        env.GetServerTime = function() return 100 end
        env.Minimap = createFrame("Frame")
        env.Minimap.GetZoom = function() return 0 end
        local spoken = {}
        env.C_VoiceChat = {SpeakText = function(_, text) spoken[#spoken + 1] = text end}
        local notices = {}
        ui.Notice = function(text) notices[#notices + 1] = text end
        local now, player = 0, {continent = 1, x = 0, y = 0}
        local S = {flight = {active = false}, settings = {}, insights = {}}
        local F = {SessionTime = function() return now end, PlayerWorld = function() return player, 1 end, ZoneOf = function(id) return id end}
        ui.NavigatorWays.Install(S, F)
        Walk(function(point) player = point now = now + 1 F.WaysDirection(nil, nil, false, false) end,
            {{x = 0, y = 0}, {x = 300, y = 0}, {x = 300, y = -200}, {x = 0, y = -200}})
        assert(env.ForeverQuestNavigatorDB.ways.count > 40)
        -- Back at the start: the target 200 yards west lies behind the obstacle.
        player, now = {continent = 1, x = 0, y = 0}, now + 10
        local shown, note = F.WaysDirection({east = 200, north = 0}, {id = 7}, false, false)
        assert(shown.north > 30, "leads north first")
        assert(note:find(ui.L.WaysFollow:match("^[^%%]+"), 1, true))
        assert(ui.MinimapTrail.shown > 0)
        equal(#spoken, 0)
        S.settings.voiceNavigation = true
        now = now + 1
        F.WaysDirection({east = 200, north = 0}, {id = 7}, false, false)
        equal(#spoken, 1) assert(spoken[1]:find(ui.L.VoiceTurn_ahead, 1, true))
        S.settings.learnedWays = false
        shown = F.WaysDirection({east = 200, north = 0}, {id = 7}, false, false)
        equal(shown.east, 200)
        -- Ring: one arrow per objective, the current one first in size.
        S.settings.ringView = true
        S.objectiveDistances = {[7] = {[1] = {east = 0, north = 50, squared = 2500}, [2] = {east = 50, north = 0, squared = 2500}}}
        S.questMeasurements = {[7] = {marker = {objectiveIndex = 2}}}
        F.WaysRing({id = 7}, 0)
        equal(ui.RingView.shown, 2)
        S.settings.ringView = false F.WaysRing({id = 7}, 0)
        equal(ui.RingView.frame:IsShown(), false)
        -- Deaths are remembered where they happen; the second one warns when you come back.
        F.StartWays()
        local events
        for _, frame in ipairs(frames) do if frame.events and frame.events.PLAYER_DEAD then events = frame end end
        player = {continent = 1, x = 300, y = -100}
        events.scripts.OnEvent(events, "PLAYER_DEAD") events.scripts.OnEvent(events, "PLAYER_DEAD")
        equal(env.ForeverQuestNavigatorCharacterDB.deaths[1].n, 2)
        F.WaysDirection(nil, nil, false, false)
        equal(notices[#notices], ui.L.DeathSpotNear:format(2))
        local flashed
        env.FlashClientIcon = function() flashed = true end
        events.scripts.OnEvent(events, "PLAYER_REGEN_DISABLED")
        equal(flashed, true)
    end)

    test("Chronicle wiring: pace and readiness lines, level goal, journal, city visit, guild and settings text", function()
        local ui, env, frames = Load()
        env._G = env
        env.ForeverQuestNavigatorDB, env.ForeverQuestNavigatorCharacterDB = {}, {}
        env.IsInInstance = function() return false end
        env.UnitName = function() return "Tester" end
        env.GetRealmName = function() return "Forever" end
        env.UnitClass = function() return "Shaman", "SHAMAN" end
        env.UnitFactionGroup = function() return "Horde" end
        env.UnitLevel = function() return 20 end
        env.UnitXP = function() return 0 end
        env.UnitXPMax = function() return 23200 end
        env.GetServerTime = function() return 1700000000 end
        env.C_Map = {GetBestMapForUnit = function() return 17 end, GetMapInfo = function() return {name = "Barrens"} end}
        local objectives = {{type = "monster", numFulfilled = 3, numRequired = 10, finished = false, text = "Raptor slain: 3/10"},
            {type = "item", numFulfilled = 1, numRequired = 5, finished = false, text = "Raptor Head: 1/5"}}
        env.C_QuestLog = {GetQuestObjectives = function() return objectives end}
        local printed, notices, windows = {}, {}, {}
        env.print = function(text) printed[#printed + 1] = text end
        ui.Notice = function(text) notices[#notices + 1] = text end
        ui.ShowTextWindow = function(key, text, title, hint, action) windows[key] = {text = text, title = title, action = action} end
        local now = 0
        local quest = {id = 7, title = "Raptors"}
        local S = {flight = {active = false}, settings = {groupSync = true}, insights = {}, eligibleQuests = {quest}, shownQuests = {quest}}
        local F = {SessionTime = function() return now end, ZoneOf = function(id) return id end,
            TimeTour = function(text) S.tour = text end}
        ui.NavigatorChronicle.Install(S, F)
        -- Pace: three steps a minute apart; 7 kills for 2 heads.
        for _, at in ipairs({0, 60, 120}) do now = at F.ChronicleProgress(7, 1) end
        for _ = 1, 7 do ui.OnQuestMobKilled("Raptor") end
        F.ChronicleProgress(7, 2)
        ui.Pace.Item(env.ForeverQuestNavigatorDB.drops, "7:2")
        local status = F.ChronicleStatus(quest, true)
        assert(status:find(ui.L.PaceLeft:format(7), 1, true), status)
        assert(status:find(ui.L.PaceDrop:format(4), 1, true), status)
        ui.GroupSync.peers = {Anna = {state = {quests = {{id = 7, done = 2, total = 2}}}}}
        status = F.ChronicleStatus(quest, true)
        assert(status:find(ui.L.ReadyLine:format(ui.L.ReadyDone:format("Anna")), 1, true), status)
        ui.GroupSync.peers = {}
        equal(F.PaceLeftAll()[7], 420)
        -- Level goal without a known pace, then with one.
        F.LevelGoal("abc") equal(printed[#printed], "FQN | " .. ui.L.LevelGoalUsage)
        F.LevelGoal("21")
        assert(printed[#printed]:find("23200", 1, true))
        env.ForeverQuestNavigatorCharacterDB.sessionHistory = {{xpPerHour = 23200}}
        local result = F.LevelGoal("21 90")
        equal(result.minutes, 60) equal(result.verdict, "easy") equal(S.tour, "90")
        -- Journal: a zone, a close call and the page.
        F.StartChronicle()
        local events
        for _, frame in ipairs(frames) do if frame.events and frame.events.QUEST_TURNED_IN then events = frame end end
        events.scripts.OnEvent(events, "ZONE_CHANGED_NEW_AREA")
        local health = 100
        env.UnitHealth, env.UnitHealthMax = function() return health end, function() return 100 end
        events.scripts.OnEvent(events, "PLAYER_REGEN_DISABLED")
        health = 8 events.scripts.OnEvent(events, "UNIT_HEALTH", "player")
        health = 50 events.scripts.OnEvent(events, "PLAYER_REGEN_ENABLED")
        F.ShowJournal()
        assert(windows.journal.text:find(ui.L.Journal_zone:format("Barrens"), 1, true))
        assert(windows.journal.text:find(ui.L.Journal_close:format("Barrens", 8), 1, true))
        -- Turn-ins are recorded for later characters.
        events.scripts.OnEvent(events, "QUEST_TURNED_IN", 7)
        equal(env.ForeverQuestNavigatorDB.alts["Tester-Forever"].quests[1].id, 7)
        -- City visit: bank items and the trainer at an even level.
        env.ForeverQuestNavigatorCharacterDB.bank = {["Raptor Head"] = 3}
        env.ForeverQuestNavigatorCharacterDB.trainedLevel = 18
        F.ShowCityVisit()
        assert(windows.city.text:find(ui.L.Errand_trainer, 1, true))
        assert(windows.city.text:find(ui.L.Errand_bank:format(3, "Raptor Head"), 1, true))
        -- Guild knowledge only when switched on.
        env.IsInGuild = function() return true end
        local sent = {}
        env.C_ChatInfo = {SendAddonMessage = function(prefix, text, channel) sent[#sent + 1] = channel .. ":" .. text end}
        F.GuildShareSpawn(7, 1, {mapID = 1413, x = .5, y = .5})
        S.settings.guildKnowledge = true
        F.GuildShareSpawn(7, 1, {mapID = 1413, x = .5, y = .5})
        now = now + 100 F.ChronicleUpdate(quest)
        equal(#sent, 1) equal(sent[1], "GUILD:G1|S|7|1|1413|500|500")
        events.scripts.OnEvent(events, "CHAT_MSG_ADDON", "FQN1", "G1|R|240|Raptor", "GUILD", "Other-Forever")
        equal(env.ForeverQuestNavigatorDB.respawn.Raptor, 240)
        -- Settings as text: export, then import into changed settings.
        S.settings.paceHints = false
        F.ExportSettings()
        local text = windows.settingsExport.text
        assert(text:find("paceHints=b0", 1, true))
        S.settings.paceHints = true
        F.ImportSettings()
        windows.settingsImport.action.run(text)
        equal(S.settings.paceHints, false)
        equal(notices[#notices], ui.L.ImportDone:format(1))
    end)
end
