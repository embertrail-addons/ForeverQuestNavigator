-- Tests for the stage of the navigator and the plan around it: situation card, feedback, zen
-- mode, zone colours, timeline, cockpit, map plan, tooltips, quest log badges, grey items,
-- pings and waypoints, heatmap, "continue tomorrow", what-if, timed and escort quests,
-- learned quest givers and daily challenges.
return function(test, equal, near, mockUI, loadAddon)
    local function Load()
        local frames, createFrame, createFont = mockUI()
        local env = setmetatable({ CreateFrame = createFrame, CreateFont = createFont, UIParent = {},
            GetLocale = function() return "enUS" end, InCombatLockdown = function() return false end,
            GameTooltip = { SetOwner = function() end, SetText = function() end, AddLine = function() end, Show = function() end,
                Hide = function() end, IsOwned = function() return false end } }, { __index = _G })
        return loadAddon(env, false), env, frames, createFrame
    end

    test("Stage phases and the timeline: clock order, moving stops, drop slots and your own order", function()
        local ui = Load()
        equal(ui.Stage.Phase({flying = true, readyToTurnIn = true}), "flight")
        equal(ui.Stage.Phase({city = true, errands = 2}), "city")
        equal(ui.Stage.Phase({city = true, errands = 0, working = true}), "work")
        equal(ui.Stage.Phase({readyToTurnIn = true, arrived = true}), "turnIn")
        equal(ui.Stage.Phase({}), "travel")
        local Timeline = ui.Timeline
        local list = Timeline.Build({{id = 1, yards = 700, work = 60}, {id = 2, yards = 70}})
        equal(list[1].at, 100) equal(list[2].at, 170)
        local many = {}
        for index = 1, 20 do many[index] = {id = index, yards = 0} end
        equal(#Timeline.Build(many), Timeline.MAX)
        equal(#Timeline.Build({{id = 1, yards = 14000}, {id = 2, yards = 0}}), 1)
        equal(table.concat(Timeline.Move({1, 2, 3}, 3, 1), ","), "3,1,2")
        equal(table.concat(Timeline.Move({1, 2, 3}, 1, 9), ","), "2,3,1")
        equal(Timeline.DropIndex(150, 0, 300, 3), 2) equal(Timeline.DropIndex(-50, 0, 300, 3), 1) equal(Timeline.DropIndex(nil, 0, 300, 3), nil)
        local bonus = Timeline.Bonus({5, 6})
        equal(bonus[5], 400) equal(bonus[6], 360)
    end)

    test("Cockpit tiles, zone colours, feedback, zen fading and dashes with clock times", function()
        local ui = Load()
        local Cockpit = ui.Cockpit
        equal(Cockpit.Serialize(Cockpit.Parse("xp, bogus,xp,goal")), "xp,goal")
        equal(Cockpit.Serialize(Cockpit.Toggle({"xp"}, "goal")), "xp,goal")
        equal(Cockpit.Serialize(Cockpit.Toggle({"xp", "goal"}, "xp")), "goal")
        equal(Cockpit.Serialize(Cockpit.Toggle({"xp"}, "nonsense")), "xp")
        equal(#Cockpit.Parse(Cockpit.DEFAULT), 6)
        local tone, kind = ui.ZoneTone.For(1413)
        equal(kind, "desert") equal(tone, ui.ZoneTone.TONES.desert)
        equal(ui.ZoneTone.For(99), nil)
        equal(ui.Feedback.Kind(3, 4, 10), "step") equal(ui.Feedback.Kind(9, 10, 10), "done") equal(ui.Feedback.Kind(4, 4, 10), nil)
        local zen = {}
        equal(ui.Zen.Alpha(zen, "a", 0), 1) equal(ui.Zen.Alpha(zen, "a", 9), 0)
        equal(ui.Zen.Alpha(zen, "b", 10), 1) equal(ui.Zen.Alpha(zen, "b", 30, true), 1) equal(ui.Zen.Alpha(zen, "b", 30), 0)
        local dashes = ui.MapPlan.Dashes({x = 0, y = 0}, {x = 1, y = 0}, 4)
        equal(#dashes, 4) near(dashes[1].x2, .125) near(dashes[4].x1, .75)
        equal(ui.MapPlan.Clock(23 * 3600 + 59 * 60, 120), "00:01")
        equal(ui.MapPlan.Clock(9 * 3600, 5 * 60), "09:05")
    end)

    test("Tooltips, quest log badges, grey items, pings and waypoints", function()
        local ui = Load()
        local lines = ui.Tips.UnitLines({{title = "Raptors", progress = "3/8"}}, 3, "Claw")
        equal(#lines, 2) equal(lines[2].oneIn, 3)
        equal(#ui.Tips.UnitLines({}, 3, "Claw"), 0)
        equal(ui.Tips.ItemLines("Claw", {{quest = "Q", name = "Claw", have = 1, need = 5}}, {})[1].kind, "needed")
        equal(ui.Tips.ItemLines("Old Map", {}, {"Old Map"})[1].kind, "leftover")
        equal(#ui.Tips.ItemLines("Rock", {}, {"Old Map"}), 0) equal(#ui.Tips.ItemLines(nil), 0)
        local parts, perMinute = ui.Badges.For({rank = 1, nearly = true, xpPerMinute = 12.4})
        equal(table.concat(parts, ","), "first,nearly") equal(perMinute, 12)
        equal(#ui.Badges.For({rank = 2}), 0)
        local grey = ui.Grey.Plan(2, 5, 300, true)
        equal(grey.count, 5) equal(grey.value, 300)
        equal(ui.Grey.Plan(10, 5, 300, true), nil) equal(ui.Grey.Plan(2, 5, 300, false), nil) equal(ui.Grey.Plan(2, 1, 300, true), nil)
        local ping = ui.Ping.Decode(ui.Ping.Encode({mapID = 1413, x = .5, y = .25}))
        equal(ping.mapID, 1413) near(ping.x, .5) near(ping.y, .25)
        equal(ui.Ping.Decode("P1|1|1001|0"), nil) equal(ui.Ping.Decode("1|0|7:1:2"), nil) equal(ui.Ping.Encode({}), nil)
        local way = ui.Waypoint.Parse("45 60", 1413)
        equal(way.mapID, 1413) near(way.x, .45) near(way.y, .6) equal(way.name, nil)
        way = ui.Waypoint.Parse("#1429 45.5, 60 Goldshire inn", 1413)
        equal(way.mapID, 1429) near(way.x, .455) equal(way.name, "Goldshire inn")
        equal(ui.Waypoint.Parse("abc", 1), nil) equal(ui.Waypoint.Parse("120 5", 1), nil) equal(ui.Waypoint.Parse("4 5", nil), nil)
    end)

    test("Heatmap, continue tomorrow, what-if, timed and escort quests, quest givers and challenges", function()
        local ui = Load()
        local Heat = ui.Heat
        local store = {}
        Heat.Add(store, 1, .5, .5, 300, false) Heat.Add(store, 1, .5, .5, 300, false) Heat.Add(store, 1, .1, .1, 60, true)
        Heat.Add(store, 1, 2, .1, 60, true)
        local stalls = Heat.Stalls(store)
        equal(#stalls, 1) equal(stalls[1].seconds, 600) near(stalls[1].x, (6 + .5) / Heat.CELLS)
        local squares = Heat.Squares(store, 1)
        equal(#squares, 2) equal(squares[1].t, 600) equal(squares[1].share, 1) near(squares[2].share, .1)
        equal(ui.Resume.Due({at = 0, turnIns = 1}, 1000), true) equal(ui.Resume.Due({at = 0, turnIns = 0}, 1000), false)
        equal(ui.Resume.Due({at = 500, turnIns = 2}, 1000), false) equal(ui.Resume.Due(nil, 1000), false)
        local advice = {current = {zone = {id = 1, name = "A"}, perHour = 5000, travel = {minutes = 0}},
            ranked = {{zone = {id = 2, name = "B"}, perHour = 10000, travel = {minutes = 10}}, {zone = {id = 1, name = "A"}, perHour = 5000}}}
        local rows = ui.WhatIf.Rows(advice, 10000)
        equal(#rows, 2) equal(rows[1].here, true) equal(rows[1].minutes, 120) equal(rows[2].name, "B") equal(rows[2].minutes, 70)
        equal(#ui.WhatIf.Rows(nil, 100), 0)
        equal(ui.Timed.Text(125), "2:05") equal(ui.Timed.Urgent(100), true) equal(ui.Timed.Urgent(300), false)
        equal(ui.Timed.Escort({"Escort the caravan"}, {"escort"}), true) equal(ui.Timed.Escort({"Kill raptors"}, {"escort"}), false)
        local givers = {}
        ui.Givers.Record(givers, {mapID = 1, x = .5, y = .5, questID = 7, name = "Npc", title = "T", level = 10})
        equal(#ui.Givers.Near(givers, {mapID = 1, x = .52, y = .5}, function() return false end, 10), 1)
        equal(#ui.Givers.Near(givers, {mapID = 1, x = .52, y = .5}, function() return true end, 10), 0)
        equal(#ui.Givers.Near(givers, {mapID = 1, x = .52, y = .5}, function() return false end, 5), 0)
        equal(#ui.Givers.Near(givers, {mapID = 2, x = .5, y = .5}, function() return false end, 10), 0)
        local Challenges = ui.Challenges
        equal(Challenges.For(0), "fast") equal(Challenges.For(3), "explore")
        local fast = Challenges.Start(0)
        equal(Challenges.Track(fast, "turnIn", 0), false) equal(Challenges.Track(fast, "turnIn", 100), false)
        equal(Challenges.Track(fast, "turnIn", 200), true) equal(Challenges.Track(fast, "turnIn", 300), false)
        local slow = Challenges.Start(0)
        Challenges.Track(slow, "turnIn", 0) Challenges.Track(slow, "turnIn", 100) equal(Challenges.Track(slow, "turnIn", 1100), false)
        equal(slow.count, 1)
        local deathless = Challenges.Start(2)
        for _ = 1, 3 do Challenges.Track(deathless, "turnIn", 0) end
        Challenges.Track(deathless, "death", 0)
        equal(deathless.count, 0)
    end)

    test("Stage wiring: situation card, feedback, zen, timeline, cockpit, pings, tooltips, badges, heat, resume and challenges", function()
        local ui, env, frames, createFrame = Load()
        env._G = env
        env.ForeverQuestNavigatorDB = {}
        env.ForeverQuestNavigatorCharacterDB = {resume = {at = 0, zone = "Barrens", level = 10, turnIns = 2, next = "Raptors", questID = 7}}
        env.GetServerTime = function() return 86400 * 3 + 100 end
        env.C_Map = {GetBestMapForUnit = function() return 1413 end, GetMapInfo = function() return {name = "Barrens"} end,
            GetPlayerMapPosition = function() return {x = .5, y = .5} end}
        local objectives = {{type = "monster", numFulfilled = 3, numRequired = 10, finished = false, text = "Raptor slain: 3/10"},
            {type = "item", numFulfilled = 1, numRequired = 5, finished = false, text = "Raptor Head: 1/5"}}
        env.C_QuestLog = {GetQuestObjectives = function() return objectives end}
        local notices, asked, selected, refreshed = {}, nil, nil, 0
        ui.Notice = function(text) notices[#notices + 1] = text end
        ui.ShowFieldAsk = function(title, text, label, action) asked = {title = title, text = text, action = action} end
        local tracker = createFrame("Frame")
        local quest, ready = {id = 7, title = "Raptors"}, {id = 8, title = "Done", readyToTurnIn = true}
        local S = {flight = {active = false}, settings = {groupSync = true}, insights = {}, tracker = tracker,
            eligibleQuests = {quest, ready}, shownQuests = {quest}, navigationSnapshot = {ranked = {quest, ready}},
            questMeasurements = {[7] = {yards = 700}, [8] = {yards = 1400}}}
        local now = 0
        local F = {SessionTime = function() return now end, ZoneOf = function(id) return id end, ZoneFactsOf = function() return nil end,
            ScheduleRefresh = function() refreshed = refreshed + 1 end, SelectQuest = function(id) selected = id end,
            GroupMembers = function() return {Anna = true} end}
        ui.NavigatorStage.Install(S, F)
        -- Stage in the navigator: a symbol per phase, the clock time travelling, the person at a turn-in.
        tracker.SetStage = function(self, model) self.stage = model end
        tracker.Pulse = function(self, kind) self.lastPulse = kind end
        F.GetQuestDestination = function(id) return id == 8 and {turnInName = "Sergeant Ulka"} or nil end
        F.StageUpdate(quest, {yards = 700})
        equal(tracker.stage.phase, "travel") assert(tracker.stage.clock:match("^%d%d:%d%d$")) equal(tracker.stage.chip, nil)
        now = 1 F.StageUpdate(quest, {working = true})
        equal(tracker.stage.phase, "work") equal(tracker.stage.clock, nil)
        now = 2 F.StageUpdate(ready, {})
        equal(tracker.stage.phase, "turnIn") equal(tracker.stage.person, ui.L.StageTurnInAt:format("Sergeant Ulka")) equal(tracker.stage.chip, nil)
        now = 2.1 F.StageUpdate(quest, {working = true})
        equal(tracker.stage.phase, "turnIn") -- at most twice a second
        -- Capital: the errands as a status line.
        F.ZoneFactsOf = function() return {city = true} end
        F.ChronicleErrands = function() return {{kind = "trainer"}, {kind = "repair"}}, function(entry) return entry.kind end end
        now = 3 F.StageUpdate(quest, {})
        equal(tracker.stage.phase, "city") equal(F.StageStatus(), ui.L.StageCityLine:format(2, "trainer, repair"))
        F.ZoneFactsOf = function() return nil end
        -- Timed quest: a countdown chip, urgent in the last two minutes.
        env.C_QuestLog.GetTimeAllowed = function() return 900, 820 end
        now = 4 F.StageUpdate(quest, {})
        equal(tracker.stage.chip, ui.L.TimedLeft:format("1:20")) equal(tracker.stage.urgent, true)
        env.C_QuestLog.GetTimeAllowed = nil
        -- Feedback: a step, then a finished objective.
        F.StageProgress(7, 1) equal(tracker.lastPulse, "step")
        objectives[1].finished = true
        F.StageProgress(7, 1) equal(tracker.lastPulse, "done")
        objectives[1].finished = false
        S.settings.situationStage = false
        now = 5 F.StageUpdate(quest, {})
        equal(tracker.stage, nil) equal(F.StageStatus(), nil)
        -- Zen: fades out after a quiet while, back on progress.
        S.settings.zenMode = true
        now = 10 F.StageUpdate(quest, {}) equal(tracker.alpha, 1)
        now = 20 F.StageUpdate(quest, {}) equal(tracker.alpha, 0)
        objectives[1].numFulfilled = 4
        now = 21 F.StageUpdate(quest, {}) equal(tracker.alpha, 1)
        S.settings.zenMode = false
        now = 22 F.StageUpdate(quest, {}) equal(tracker.alpha, 1)
        -- Zone colours follow the zone and step back when switched off.
        S.settings.zoneColors = true F.StageZoneColor()
        equal(ui.UI.Theme.accent, ui.ZoneTone.TONES.desert)
        S.settings.zoneColors = false F.StageZoneColor()
        equal(ui.UI.Theme.accent, nil)
        -- Timeline: times from distances, your own order, the map clocks and the page.
        local data = F.TimelineData()
        equal(#data.stops, 2) equal(data.stops[1].at, 100) equal(data.stops[2].at, 440)
        equal(data.stops[2].title, ui.L.TimelineTurnIn:format("Done")) equal(data.custom, false)
        equal(ui.CanvasMarkers.ClockFor(7), data.stops[1].clock)
        F.ShowTimeline()
        local page = ui.UI.TimelinePage
        page.actions.move(2, 1)
        equal(S.timelineOrder[1], 8) equal(refreshed, 1) equal(F.TimelineBonus()[8], 400)
        page:Refresh()
        equal(page.tiles[1].stop.id, 8) equal(page.reset:IsShown(), true)
        -- Two rows of four inside the page: the fifth stop starts the second row.
        equal(page.tiles[5].point[2], 0) assert(page.tiles[5].point[3] < -70)
        assert(page.tiles[4].point[2] + page.tiles[4].width <= page.lane.width, "fits the page")
        page.actions.guide(7) equal(selected, 7)
        page.actions.reset() equal(S.timelineOrder, nil) equal(F.TimelineBonus(), nil)
        S.settings.mapPlan = false equal(ui.CanvasMarkers.ClockFor(7), nil) S.settings.mapPlan = nil
        S.insights.navi = {plan = {kind = "flight", steps = {{kind = "walk"}, {kind = "fly", from = {mapID = 1413, mapX = .5, mapY = .5},
            to = {mapID = 1440, mapX = .3, mapY = .3}}}}}
        equal(ui.CanvasMarkers.FlightLeg().to.mapID, 1440)
        -- Cockpit: default tiles, toggling one off.
        local cockpit = F.CockpitData()
        equal(cockpit.tiles[1].key, "goal") equal(cockpit.tiles[1].caption, ui.L.Cockpit_goal)
        F.ShowCockpit()
        ui.UI.CockpitPage.actions.toggle("goal")
        equal(F.CockpitData().tiles[1].key, "pace")
        ui.UI.CockpitPage.actions.move(1, 3)
        equal(env.ForeverQuestNavigatorDB.cockpit, "xp,level,pace,challenge,city")
        -- Waypoints and pings from the group.
        F.Waypoint("45 60 Camp")
        equal(S.temporaryDetour.name, "Camp") equal(S.temporaryDetour.mapID, 1413)
        F.Waypoint("nonsense") equal(S.temporaryDetour.name, "Camp")
        env.Ambiguate = function(name) return (name:gsub("%-.*", "")) end
        equal(F.ReceivePing("P1|1413|500|250", "Bob-Forever"), false)
        equal(F.ReceivePing("P1|1413|500|250", "Anna-Forever"), true)
        equal(S.temporaryDetour.ping, true) equal(notices[#notices], ui.L.PingReceived:format("Anna"))
        local sent
        env.IsInGroup = function() return true end
        env.C_ChatInfo = {SendAddonMessage = function(_, text, channel) sent = channel .. ":" .. text end}
        equal(F.GroupPing({mapID = 1413, x = .5, y = .5}), true) equal(sent, "PARTY:P1|1413|500|500")
        -- Tooltips.
        local tipLines = {}
        local tooltip = {GetUnit = function() return "Raptor" end, GetItem = function() return "Raptor Head" end,
            AddLine = function(_, text) tipLines[#tipLines + 1] = text end}
        env.issecretvalue = function() return true end
        equal(ui.NameplateMarks.EntryFor("Raptor"), nil) equal(ui.NameplateMarks.EntryFor(nil), nil)
        env.issecretvalue = nil
        ui.NameplateMarks.EntryFor = function(name) return name == "Raptor" and {questID = 7, title = "Raptors", progress = "4/10"} or nil end
        F.UnitTip(tooltip)
        equal(tipLines[1], ui.L.TipCounts:format("Raptors", "4/10"))
        -- Secret names (instances) are skipped, also by the real lookup.
        env.issecretvalue = function(value) return value == "SECRET" end
        local secretTip = {GetUnit = function() return "SECRET" end, GetItem = function() return "SECRET" end,
            AddLine = function() error("no lines for secret names") end}
        F.UnitTip(secretTip) F.ItemTip(secretTip)
        env.issecretvalue = nil
        F.ChronicleItemNeeds = function() return {{quest = "Raptors", name = "Raptor Head", have = 1, need = 5}} end
        F.LeftoverNames = function() return {"Old Map"} end
        F.ItemTip(tooltip)
        equal(tipLines[#tipLines], ui.L.TipNeeded:format("Raptors", 1, 5))
        tooltip.GetItem = function() return "Old Map" end
        F.ItemTip(tooltip)
        equal(tipLines[#tipLines], ui.L.TipLeftover)
        -- Quest log badges.
        env.QUESTS_DISPLAYED = 2
        env.GetQuestLogTitle = function(index) if index == 1 then return "Raptors", 10, nil, false, nil, nil, nil, 7 end return "Barrens", nil, nil, true end
        env.GetQuestLogRewardXP = function() return 600 end
        env.QuestLogTitle1, env.QuestLogTitle2 = createFrame("Button"), createFrame("Button")
        env.QuestLogTitle1.GetID = function() return 1 end env.QuestLogTitle2.GetID = function() return 2 end
        F.QuestLogBadges()
        equal(env.QuestLogTitle1.fqnBadge.text, ui.L.Badge_first .. " · " .. ui.L.BadgeXP:format(106))
        equal(env.QuestLogTitle2.fqnBadge.text, "")
        -- Ticks: the resume card after five seconds, today's challenge, the heatmap.
        now = 100 F.StageTick(quest)
        now = 105 F.StageTick(quest)
        assert(asked and asked.text:find(ui.L.ResumeTurnIns:format(2), 1, true))
        asked.action() equal(selected, 7)
        equal(notices[#notices], ui.L.ChallengeToday:format(ui.L.Challenge_explore:format(2)))
        for _ = 1, 60 do now = now + 10 F.StageTick(quest) end
        equal(env.ForeverQuestNavigatorCharacterDB.resume.turnIns, 1)
        local heat = F.HeatData()
        equal(heat.mapID, 1413) assert(heat.text:find(ui.L.HeatTip, 1, true)) equal(heat.squares[1].share, 1)
        F.ShowHeat() assert(ui.UI.HeatPage:IsShown())
        F.ShowWhatIf() equal(ui.UI.WhatIfPage.body.text, ui.L.WhatIfEmpty)
        -- Challenge of the day (day 3: two new zones).
        F.StageEvent("zone") F.StageEvent("zone")
        equal(notices[#notices], ui.L.ChallengeDone:format(ui.L.Challenge_explore:format(2)))
        equal(F.ChallengeLine(), ui.L.ChallengeLineDone:format(ui.L.Challenge_explore:format(2), 2, 2))
        -- Quest givers you met (without Questie).
        F.StartStage()
        local events
        for _, frame in ipairs(frames) do if frame.events and frame.events.QUEST_DETAIL then events = frame end end
        env.GetQuestID = function() return 9 end
        env.GetTitleText = function() return "Kodo Hunt" end
        env.UnitName = function() return "Hunter" end
        events.scripts.OnEvent(events, "QUEST_DETAIL")
        equal(env.ForeverQuestNavigatorDB.givers[9].title, "Kodo Hunt")
        now = now + 20
        equal(F.StageStatus(), ui.L.GiverNear:format("Kodo Hunt", "Hunter"))
        events.scripts.OnEvent(events, "CHAT_MSG_ADDON", "FQN1", "P1|1413|100|100", "PARTY", "Anna-Forever")
        near(S.temporaryDetour.x, .1)
    end)

    test("Sounds are off until switched on explicitly, for new and existing players; voice tones follow", function()
        local ui, env = Load()
        local limits = {DEFAULT_OPACITY = .9, DEFAULT_OFFER_RADIUS = 300, MAX_OFFER_RADIUS = 1000}
        equal(ui.SettingsDefaults.Normalize({}, limits, true).questSounds, false)
        local existing = ui.SettingsDefaults.Normalize({questSounds = true}, limits, false)
        equal(existing.questSounds, false) equal(existing.soundsOptIn, true)
        equal(existing.hardAloneHint, false)
        equal(ui.SettingsDefaults.Normalize({hardAloneHint = true}, limits, false).hardAloneHint, false)
        existing.questSounds = true
        equal(ui.SettingsDefaults.Normalize(existing, limits, false).questSounds, true)
        -- Spoken directions without text to speech: tones only with sounds on.
        local played = 0
        env.PlaySound = function() played = played + 1 end
        env.SOUNDKIT = {}
        env.ForeverQuestNavigatorDB, env.ForeverQuestNavigatorCharacterDB = {}, {}
        env.IsInInstance = function() return false end
        env.GetPlayerFacing = function() return 0 end
        local now = 0
        local S = {flight = {active = false}, settings = {voiceNavigation = true, learnedWays = false}, insights = {}}
        local F = {SessionTime = function() return now end, PlayerWorld = function() return {continent = 1, x = 0, y = 0}, 1 end,
            ZoneOf = function(id) return id end}
        ui.NavigatorWays.Install(S, F)
        F.WaysDirection({east = 200, north = 0}, {id = 7}, false, false)
        equal(played, 0)
        S.settings.questSounds = true
        now = 30
        F.WaysDirection({east = 0, north = 200}, {id = 8}, false, false)
        equal(played, 1)
    end)

    test("Group search question for hard quests: off by default, never at a turn-in", function()
        local ui, env = Load()
        env.ForeverQuestNavigatorDB, env.ForeverQuestNavigatorCharacterDB = {}, {}
        env.IsInInstance = function() return false end
        env.UnitLevel = function() return 20 end
        env.C_QuestLog = {GetQuestObjectives = function() return {} end}
        local asked = 0
        ui.ShowFieldAsk = function() asked = asked + 1 end
        local now = 0
        local S = {flight = {active = false}, settings = {}, insights = {}, eligibleQuests = {}}
        local F = {SessionTime = function() return now end, ZoneOf = function(id) return id end}
        ui.NavigatorChronicle.Install(S, F)
        local function Show(quest) now = now + 10 F.ChronicleUpdate(quest) end
        Show({id = 7, title = "Elite", elite = true})
        equal(asked, 0) -- off by default
        S.settings.hardAloneHint = true
        Show({id = 8, title = "Elite ready", elite = true, readyToTurnIn = true})
        equal(asked, 0) -- never at a turn-in
        Show({id = 9, title = "Elite open", elite = true})
        equal(asked, 1)
    end)
end
