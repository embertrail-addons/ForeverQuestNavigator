-- Tests for the scheduler, the refresh pipeline, the notices page, the dashboard, quest
-- help, rested XP, danger, reputation and zone goals.
return function(test, equal, near, mockUI, loadAddon)
    local function Load()
        local frames, createFrame, createFont = mockUI()
        local env = setmetatable({ CreateFrame = createFrame, CreateFont = createFont, UIParent = {},
            GetLocale = function() return "enUS" end, InCombatLockdown = function() return false end }, { __index = _G })
        return loadAddon(env, false), env, frames
    end

    test("Scheduler runs due jobs by priority, honours when() and isolates errors", function()
        local ui, env = Load()
        local S, order = ui.Scheduler, {}
        S.jobs = {}
        S.Every("low", 1, function() order[#order + 1] = "low" end)
        S.Every("high", 1, function() order[#order + 1] = "high" end, {priority = 5})
        local open = false
        S.Every("map", .5, function() order[#order + 1] = "map" end, {when = function() return open end})
        equal(S.Step(.4), 0)
        equal(S.Step(.6), 2) equal(order[1], "high") equal(order[2], "low")
        open = true equal(S.Step(.1), 1) equal(order[3], "map")
        -- Replacing a job keeps one entry; cancelling removes it.
        S.Every("low", 2, function() end) equal(#S.jobs, 3)
        equal(S.Cancel("low"), true) equal(#S.jobs, 2)
        -- An error in one job does not stop the others (in game the error handler shows it).
        ui.ErrorLog.Attach({})
        local shown = 0
        env.geterrorhandler = function() return function() shown = shown + 1 end end
        S.Every("broken", .1, function() error("boom") end, {priority = 9})
        open = false
        equal(S.Step(1), 2) equal(shown, 1)
        equal(ui.ErrorLog.store.entries[1].where, "tick:broken")
        env.geterrorhandler = nil
    end)

    test("Refresh pipeline runs named stages in order, stops early and measures each", function()
        local ui = Load()
        local ran, measured = {}, {}
        local perf = {Begin = function() return 1 end, Finish = function(_, name) measured[#measured + 1] = name end}
        local stages = {
            {name = "read", run = function(ctx) ran[#ran + 1] = "read" ctx.quests = 3 end},
            {name = "poi", run = function(ctx) ran[#ran + 1] = "poi" return ctx.quests == 3 end},
            {name = "render", run = function() ran[#ran + 1] = "render" end},
        }
        equal(ui.RefreshPipeline.Run(stages, {}, perf), "poi")
        equal(#ran, 2) equal(measured[1], "refresh:read") equal(measured[2], "refresh:poi")
        equal(ui.RefreshPipeline.Run({stages[1], stages[3]}, {}, nil), nil)
    end)

    test("Notices are logged newest first with an unread count; sections split new and earlier", function()
        local ui = Load()
        local L, Log = ui.L, ui.NoticeLog
        Log.entries, Log.unread = {}, 0
        local counts = {}
        Log.changed = function(count) counts[#counts + 1] = count end
        ui.SettingsController.settings = {toastNotices = false}
        ui.Notice("First", "warning") ui.Notice("Second")
        equal(#Log.entries, 2) equal(Log.entries[1].text, "Second") equal(Log.unread, 2) equal(counts[2], 2)
        local sections = ui.NoticeSections(Log.entries, function() return "12:00" end)
        equal(#sections, 1) equal(sections[1].title, L.NoticesNew) equal(sections[1].entries[2].chipRole, "warning")
        Log.MarkRead() equal(Log.unread, 0) equal(counts[#counts], 0)
        ui.Notice("Third")
        sections = ui.NoticeSections(Log.entries)
        equal(#sections, 2) equal(sections[2].title, L.NoticesEarlier) equal(#sections[2].entries, 2)
        for index = 1, 50 do Log.Add("n" .. index) end
        equal(#Log.entries, Log.MAX)
    end)

    test("Dashboard tiles show level, rested share, today, turn-ins, group and week", function()
        local ui = Load()
        local L = ui.L
        local tiles = ui.DashboardTiles({level = 32, percent = 45, rested = 12, today = {quests = 8, level = 33.1},
            ready = 3, shared = 2, week = 54})
        equal(#tiles, 5)
        equal(tiles[1][1], L.DashLevelRested:format(12)) equal(tiles[1][2], L.DashLevelValue:format(32, 45))
        equal(tiles[2][2], L.DashTodayQuests:format(8)) equal(tiles[3][2], "3")
        equal(tiles[4][2], L.DashShared:format(2)) equal(tiles[5][2], L.DashWeekValue:format(54))
        tiles = ui.DashboardTiles({})
        equal(tiles[1][1], L.DashLevel) equal(tiles[1][2], nil) equal(tiles[4][2], nil)
    end)

    test("Quest help from Questie: goal, mobs to kill and who drops the items", function()
        local ui = Load()
        local L = ui.L
        local quests = {[5] = {objectivesText = {"Bring 8 murloc eyes to Gryan Stoutmantle."},
            objectives = {{{101, "Murloc"}}, nil, {{9001}}}}}
        local npcs = {[101] = "Murloc Coastrunner", [102] = "Murloc Warrior"}
        local items = {[9001] = {name = "Murloc Eye", npcDrops = {101, 102, 103}}}
        local source = {field = function(id, name) return quests[id] and quests[id][name] end,
            npc = function(id, name) return name == "name" and npcs[id] or nil end,
            item = function(id, name) return items[id] and items[id][name] end}
        local text = ui.ZoneAtlas.QuestHelp(source, 5)
        equal(text, L.QuestHelpGoal:format("Bring 8 murloc eyes to Gryan Stoutmantle.") .. "\n"
            .. L.QuestHelpKill:format("Murloc Coastrunner") .. "\n" .. L.QuestHelpDrop:format("Murloc Eye", "Murloc Coastrunner, Murloc Warrior"))
        equal(ui.ZoneAtlas.QuestHelp(source, 6), nil)
        equal(ui.ZoneAtlas.QuestHelp(nil, 5), nil)
    end)

    test("Rested XP, route danger, reputation and zone goals", function()
        local ui = Load()
        local L, Comfort = ui.L, ui.Comfort
        -- Rested: share of a level; the inn hint only below the 150 % cap.
        equal(Comfort.RestedShare(500, 1000), .5)
        equal(Comfort.InnHint(500, 1000), L.InnRestedHint:format(50))
        equal(Comfort.InnHint(1500, 1000), nil)
        equal(Comfort.InnHint(nil, 1000), L.InnRestedHint:format(0))
        -- Danger: elite/group quests, or three levels above you.
        equal(Comfort.DangerText({elite = true, level = 20}, 20), L.DangerEliteNote)
        equal(Comfort.DangerText({level = 24}, 20), L.DangerHigh:format(4))
        equal(Comfort.DangerText({level = 22}, 20), nil)
        equal(Comfort.DangerText({level = 30, readyToTurnIn = true}, 20), nil)
        -- Reputation per faction, highest first.
        local rewards = {[1] = {{72, 250}}, [2] = {{72, 100}, {47, 500}}, [3] = {{47, -50}}}
        local list = Comfort.Reputation({{id = 1}, {id = 2}, {id = 3}}, function(id) return rewards[id] end,
            function(id) return ({[72] = "Stormwind", [47] = "Ironforge"})[id] end)
        equal(#list, 2) equal(list[1].name, "Ironforge") equal(list[1].value, 500) equal(list[2].value, 350) equal(list[2].quests, 2)
        equal(Comfort.DescribeReputation(list)[2], L.ReputationLine:format("Stormwind", 350, 2))
        -- Zone goal: progress from the atlas zone; reached when nothing is open.
        local zones = {{id = 40, name = "Westfall", completed = 34, total = 52, inLog = 2, available = {{id = 1}, {id = 2}}}}
        local progress = Comfort.ZoneGoal({id = 40}, zones)
        equal(progress.open, 4) equal(progress.reached, false)
        equal(Comfort.DescribeZoneGoal(progress), L.ZoneGoalLine:format("Westfall", 34, 52, 4))
        zones[1].inLog, zones[1].available = 0, {}
        equal(Comfort.ZoneGoal({id = 40}, zones).reached, true)
        equal(Comfort.ZoneGoal({id = 41}, zones), nil) equal(Comfort.ZoneGoal(nil, zones), nil)
    end)

    test("Zone advice: pickup verdicts, zone value and when switching pays off (Stranglethorn-style example)", function()
        local ui = Load()
        local L, Advice = ui.L, ui.ZoneAdvice
        -- XP shrinks for quests far below you; estimates without Questie data.
        equal(Advice.LevelFactor(40, 44), 1) equal(Advice.LevelFactor(37, 44), .6) equal(Advice.LevelFactor(30, 44), .1)
        equal(Advice.EstimateXP(40, 44), 2600)
        -- Verdicts.
        local ctx = {level = 44}
        equal((Advice.Pickup({id = 1, level = 44, xp = 3000}, ctx)), "take")
        local verdict, score, reason = Advice.Pickup({id = 2, level = 44, xp = 3000, chain = true}, ctx)
        equal(verdict, "take") equal(score, 3450) equal(reason, "chain")
        equal((Advice.Pickup({id = 3, level = 48}, ctx)), "later")
        equal((Advice.Pickup({id = 4, level = 35}, ctx)), "skip")
        equal((Advice.Pickup({id = 5, level = 44, tag = "dungeon"}, ctx)), "skip")
        equal((Advice.Pickup({id = 6, level = 44, tag = "group"}, ctx)), "group")
        equal((Advice.Pickup({id = 6, level = 44, tag = "group"}, {level = 44, grouped = true})), "take")
        -- Only as many "take" as there are free log slots; the rest is "if room".
        local list = Advice.PickupList({{id = 1, level = 44, xp = 3000}, {id = 2, level = 44, xp = 2000}, {id = 3, level = 44, xp = 1000},
            {id = 4, level = 35}}, {level = 44, free = 2})
        equal(list[1].quest.id, 1) equal(list[2].verdict, "take") equal(list[3].verdict, "room") equal(list[4].verdict, "skip")
        equal(Advice.VerdictText("room"), L.Pickup_room)
        -- Stranglethorn: 4 green leftovers. Tanaris: 14 fitting quests and two log quests there.
        local function Quests(count, level, xp)
            local quests = {}
            for index = 1, count do quests[index] = {id = level * 100 + index, level = level, xp = xp} end
            return quests
        end
        local here = {id = 33, name = "Stranglethorn", continent = "EK", fitting = 4, pickups = Quests(4, 38, 1200)}
        local tanaris = {id = 440, name = "Tanaris", continent = "Kalimdor", fitting = 14, pickups = Quests(14, 45, 3200)}
        local hinterlands = {id = 47, name = "Hinterlands", continent = "EK", fitting = 3, pickups = Quests(3, 44, 3000)}
        local result = Advice.Compare({here, tanaris, hinterlands}, {level = 44, current = 33, continent = "EK",
            logXP = {[440] = {xp = 6000, quests = 2}}})
        equal(result.current.quests, 4) equal(result.best.zone.name, "Tanaris") equal(result.best.take, 14)
        equal(result.best.xp, 14 * 3200 + 6000) equal(result.switch, true)
        equal(result.best.minutes, 16 * 6 + 15, "two log quests, 14 pickups, other continent")
        local there, hereText = Advice.Describe(result)
        equal(there, L.AdviceThere:format("Tanaris", 14, 50800)) equal(hereText, L.AdviceHere:format("Stranglethorn", 4, 4800))
        -- A good zone here: no switch.
        here.pickups = Quests(12, 44, 3000)
        equal(Advice.Compare({here, tanaris}, {level = 44, current = 33, continent = "EK"}).switch, false)
        -- Too few quests elsewhere: no switch either.
        here.pickups = Quests(2, 38, 1200)
        equal(Advice.Compare({here, hinterlands}, {level = 44, current = 33, continent = "EK"}).switch, false)
        -- First stop: the densest group of quest givers.
        local stop = Advice.FirstStop({{title = "A", mapID = 1, x = .5, y = .5}, {title = "B", mapID = 1, x = .52, y = .51},
            {title = "C", mapID = 1, x = .53, y = .49}, {title = "D", mapID = 1, x = .1, y = .9}})
        equal(stop.count, 3) equal(stop.mapID, 1)
        equal(Advice.FirstStop({}), nil)
    end)

    test("Zone facts: level ranges, faction, new Forever zones by name and dungeons for your level", function()
        local ui, env = Load()
        local Facts, Advice = ui.ZoneFacts, ui.ZoneAdvice
        -- Known zones by area ID; new Forever zones by English or German name.
        equal(Facts.Zone({id = 440}).min, 40) equal(Facts.Zone({id = 440}).faction, nil)
        equal(Facts.Zone({id = 11}).faction, "Alliance")
        equal(Facts.Zone({id = 99999, name = "Flusslande"}).min, 35)
        equal(Facts.Zone({id = 99999, name = "Riverglades"}).max, 45)
        equal(Facts.Zone({id = 99999, name = "Nowhere"}), nil)
        -- Capitals have no leveling range; rows start at the zone's own range, not its lowest quest.
        equal(Facts.Zone({id = 1637}).city, true) equal(Facts.Zone({id = 1637}).faction, "Horde")
        equal(Facts.StartLevel({id = 1637, minLevel = 12}), nil)
        equal(Facts.StartLevel({id = 440, minLevel = 38}), 40)
        equal(Facts.StartLevel({id = 4242, minLevel = 17}), 17)
        equal(Facts.Hostile({id = 1519}, "Horde"), true)
        -- Hostile: starting and early zones of the other faction only.
        equal(Facts.Hostile({id = 11}, "Horde"), true) equal(Facts.Hostile({id = 11}, "Alliance"), false)
        equal(Facts.Hostile({id = 440}, "Horde"), false)
        -- Zones that fit but have no quests in Questie's data.
        local zones = {{id = 440, name = "Tanaris", fitting = 9, available = {{}}}, {id = 357, name = "Feralas", fitting = 0, available = {}},
            {id = 7001, name = "Flusslande", fitting = 0, available = {}}}
        local uncovered = Facts.Uncovered(zones, 42, "Alliance")
        local names = {}
        for _, entry in ipairs(uncovered) do names[#names + 1] = entry.name end
        assert(table.concat(names, ","):find("Flusslande", 1, true)) assert(table.concat(names, ","):find("Feralas", 1, true))
        assert(not table.concat(names, ","):find("Tanaris", 1, true), "zones with quests are covered")
        -- The advice leaves out the other faction's zones.
        local wetlands = {id = 11, name = "Wetlands", continent = "EK", fitting = 9, pickups = {}}
        for index = 1, 9 do wetlands.pickups[index] = {id = index, level = 25, xp = 2000} end
        local result = Advice.Compare({wetlands}, {level = 25, hostile = function(zone) return Facts.Hostile(zone, "Horde") end})
        equal(result.best, nil)
        equal(Advice.Compare({wetlands}, {level = 25}).best.zone.name, "Wetlands")
        -- Dungeons for your level, faction-specific levels, German names of new dungeons.
        local fitting = Facts.DungeonsFor(44, "Alliance")
        local list = Facts.DescribeDungeons(fitting)
        assert(list:find("Zul'Farrak (44)", 1, true)) assert(list:find("Uldaman (42)", 1, true))
        assert(Facts.DescribeDungeons(Facts.DungeonsFor(44, "Horde")):find("Zul'Farrak (45)", 1, true))
        equal(#Facts.NewDungeons(43, 45, "Alliance"), 0, "Zul'Farrak and Sunken Temple fit already at 43")
        equal(Facts.DescribeDungeons(Facts.NewDungeons(45, 46, "Alliance")), "Alcaz Prison (48), Maraudon (48)")
        env.GetLocale = function() return "deDE" end
        assert(Facts.DescribeDungeons(Facts.DungeonsFor(46, "Alliance")):find("Gefängnis von Alcaz", 1, true))
        env.GetLocale = function() return "enUS" end
        -- Difficulty falls back to the zone range when Questie has no quest levels.
        equal(ui.ZoneAtlas.Difficulty({id = 7001, name = "Flusslande"}, 40), "green")
        equal(ui.ZoneAtlas.Difficulty({id = 7001, name = "Flusslande"}, 30), "red")
    end)

    test("World map opens only maps it can draw: a dungeon without art falls back to its zone", function()
        local ui, env = Load()
        local Client = ui.Client
        local opened, notices = {}, {}
        local layers = {[1446] = {{layerWidth = 1002}}, [1414] = {{layerWidth = 1002}}}
        local parents = {[1176] = 1446, [1446] = 1414, [9999] = nil}
        local unknown = {[7777] = true}
        layers[7777] = {{layerWidth = 1}}
        env.C_Map = {GetMapArtLayers = function(id) return layers[id] or {} end,
            GetMapInfo = function(id) if unknown[id] then return nil end return {parentMapID = parents[id]} end,
            OpenWorldMap = function(id) opened[#opened + 1] = id end}
        ui.SettingsController.settings = {toastNotices = false}
        env.print = function(text) notices[#notices + 1] = text end
        equal(Client.ShowableMap(1446), 1446)
        equal(Client.ShowableMap(1176), 1446, "Zul'Farrak has no art: Tanaris instead")
        equal(Client.ShowableMap(9999), nil)
        equal(Client.ShowableMap(7777), nil, "a map without map info is never opened")
        equal(Client.OpenMap(1176), 1446) equal(opened[1], 1446)
        equal(Client.OpenMap(9999), nil) equal(#opened, 1)
        equal(notices[#notices], "FQN | " .. ui.L.MapUnavailable)
        -- Without the layer API every map counts as drawable.
        env.C_Map = {OpenWorldMap = function(id) opened[#opened + 1] = id end}
        equal(Client.OpenMap(5), 5)
    end)
end
