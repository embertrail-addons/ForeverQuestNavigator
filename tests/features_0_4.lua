-- Tests for the 0.4 features: item cooldowns, smart key, map badges, comfort hints,
-- secret client values, feature check and the helpers in Core/Comfort.lua.
return function(test, equal, near, mockUI, loadAddon, noOp)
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
end
