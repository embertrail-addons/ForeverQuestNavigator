-- Tests for the calmer main window, settings categories, the quest log page, reward pick,
-- class quests, level history, dungeon runs in Where next and group hints.
return function(test, equal, near, mockUI, loadAddon)
    local function Load()
        local frames, createFrame, createFont = mockUI()
        local env = setmetatable({ CreateFrame = createFrame, CreateFont = createFont, UIParent = {},
            GetLocale = function() return "enUS" end, InCombatLockdown = function() return false end,
            GameTooltip = { SetOwner = function() end, SetText = function() end, AddLine = function() end, Show = function() end,
                Hide = function() end, IsOwned = function() return false end } }, { __index = _G })
        return loadAddon(env, false), env, frames
    end

    test("Settings filter by category, search across all and count per category", function()
        local ui = Load()
        local entries = {
            {key = "a", name = "Arrow", basic = true, category = "way", effect = "view"},
            {key = "b", name = "Bags", category = "hints", effect = "view"},
            {key = "c", name = "Colors", category = "look", effect = "view"},
            {key = "d", name = "Delta"},
        }
        equal(#ui.FilterSettings(entries, "", false, nil, "basic"), 1)
        equal(ui.FilterSettings(entries, "", false, nil, "hints")[1].key, "b")
        equal(ui.FilterSettings(entries, "", false, nil, "general")[1].key, "d")
        equal(#ui.FilterSettings(entries, "o", false, nil, "hints"), 2) -- search ignores the category
        local counts = ui.SettingsCategoryCounts(entries)
        equal(counts.basic, 1) equal(counts.way, 1) equal(counts.general, 1)
        equal(ui.SettingsCategoryOrder[1], "basic")
    end)

    test("Settings page shows categories, style cards on Look and searches everything", function()
        local ui = Load()
        local settings = {theme = "graphite", t1 = true}
        local entries = {}
        for index = 1, 14 do
            entries[index] = {key = "k" .. index, name = "Setting " .. index, help = "Help", category = index <= 12 and "window" or "look",
                effect = "view", kind = "boolean", control = {SetValue = function() end}}
        end
        local window = ui.ShowQuickSettings(entries, settings, function() end)
        equal(window.category, "basic") equal(window.rows[1]:IsShown(), false) assert(window.empty:IsShown())
        window:SelectCategory("window")
        equal(window.rows[1].entry.key, "k1") equal(window.visibleRows, 11) assert(window.next.enabled)
        equal(window.styles[1]:IsShown(), false)
        window:SelectCategory("look")
        equal(window.styles[1]:IsShown(), true) equal(window.visibleRows, 9) equal(window.rows[1].entry.key, "k13")
        window.search:SetText("Setting 3") window.search.scripts.OnTextChanged(window.search)
        equal(window.rows[1].entry.key, "k3") equal(window.styles[1]:IsShown(), false)
        assert(window.rows[1].help.text:find("Help", 1, true))
    end)

    test("Main window keeps one size and pins settings and help to the bottom", function()
        local ui = Load()
        local hub = ui.UI.ToolHub
        hub.Configure({}, {})
        local byKey = {}
        for _, group in ipairs(hub.groups) do byKey[group.key] = group end
        equal(byKey.settings.bottom, true) equal(byKey.help.bottom, true)
        equal(#byKey.settings.pages, 2) equal(byKey.settings.pages[2].key, "active") equal(byKey.help.pages[2].key, "commands")
        equal(hub.pages.log.group.key, "next") equal(hub.pages.profiles.group.key, "more")
        equal(hub.CONTENT_WIDTH, 650)
    end)

    test("List page lines up banner, help, sections and rows and fills them", function()
        local ui = Load()
        local clicked
        local page = ui.UI.ListPage({key = "x", title = "X", rows = {2, 3}, click = function(_, data) clicked = data.id end})
        equal(#page.sections, 2) equal(#page.rows, 5) assert(page.banner and page.help)
        page:Fill(1, "First", {{id = 1, title = "One"}})
        equal(page.sections[1]:IsShown(), true) equal(page.sections[1].rows[2]:IsShown(), false)
        page:Fill(2, "Second", {})
        equal(page.sections[2]:IsShown(), false)
        page:Fill(2, "Second", {}, nil, true)
        equal(page.sections[2]:IsShown(), true)
        page.sections[1].rows[1]:Click() equal(clicked, 1)
    end)

    test("Quest log: almost full once, class quests and what is new, group search text", function()
        local ui = Load()
        local Log, state = ui.LogTools, {}
        equal(Log.SpaceDue({used = 30, maximum = 40, free = 10}, state), false)
        equal(Log.SpaceDue({used = 37, maximum = 40, free = 3}, state), true)
        equal(Log.SpaceDue({used = 38, maximum = 40, free = 2}, state), false)
        equal(Log.SpaceDue({used = 40, maximum = 40, free = 0}, state), false)
        equal(Log.SpaceDue({used = 30, maximum = 40, free = 10}, state), false)
        equal(Log.SpaceDue({used = 37, maximum = 40, free = 3}, state), true)
        local zones = {{name = "Barrens", available = {{id = 1, title = "Class A", level = 20}, {id = 2, title = "Normal", level = 20},
            {id = 3, title = "Class far", level = 30}}}, {name = "Durotar", available = {{id = 4, title = "Class B", level = 18}}}}
        local classIDs = {[1] = true, [3] = true, [4] = true}
        local list = Log.ClassQuests(zones, function(id) return classIDs[id] and "class" or nil end, 20)
        equal(#list, 2) equal(list[1].title, "Class B") equal(list[2].zone.name, "Barrens")
        local known = {}
        equal(#Log.Fresh(list, known), 2) equal(#Log.Fresh(list, known), 0)
        local prep = {{zone = {name = "Wailing Caverns"}, mine = {10, 11}}, {zone = {name = "Deadmines"}, mine = {12}}}
        equal(Log.GroupSearch(prep, function(id) return "Q" .. id end), ui.L.GroupSearchDungeon:format("Wailing Caverns", 2, "Q10, Q11"))
        local fallback = Log.GroupSearch({}, function() end, {quest = {id = 5, level = 30, title = "Elite"}, done = 1, total = 3})
        assert(fallback:find("Elite", 1, true))
        equal(Log.GroupSearch({}, function() end), nil)
    end)

    test("Cleanup counts group quests without a group and keeps nearly done quests", function()
        local ui = Load()
        local quests = {{id = 1, title = "Elite"}, {id = 2, title = "Almost"}, {id = 3, title = "Fine"}}
        local facts = {[1] = {yards = 3000, groupSolo = true}, [2] = {difficulty = "gray", yards = 100, nearlyDone = true}, [3] = {yards = 100, xp = 900}}
        local list = ui.Comfort.Cleanup(quests, function(quest) return facts[quest.id] end, 5)
        equal(#list, 1) equal(list[1].quest.id, 1)
        local row = ui.LogRoomRow(list[1])
        equal(row.kind, "quest") assert(row.chip:find(ui.L.CleanupGroup, 1, true))
    end)

    test("Reward pick weighs stats for the class and skips choices that are no upgrade", function()
        local ui = Load()
        local items = {[1] = {"Sword", "INVTYPE_CHEST"}, [2] = {"Robe", "INVTYPE_CHEST"}}
        local stats = {s1 = {ITEM_MOD_STRENGTH_SHORT = 8}, s2 = {ITEM_MOD_INTELLECT_SHORT = 9}, worn = {ITEM_MOD_STRENGTH_SHORT = 2}}
        local api = {
            info = function(id)
                if id == "worn" then return "Worn", "worn" end
                local item = items[id]
                return item[1], "s" .. id, nil, nil, nil, nil, nil, nil, item[2]
            end,
            stats = function(link) return stats[link] end,
            equipped = function() return "worn" end,
        }
        local choices = {{index = 1, itemID = 1, name = "Sword"}, {index = 2, itemID = 2, name = "Robe"}}
        equal(ui.RewardComparison.Pick(choices, api, "WARRIOR").name, "Sword")
        equal(ui.RewardComparison.Pick(choices, api, "MAGE").name, "Robe")
        stats.worn = {ITEM_MOD_STRENGTH_SHORT = 20, ITEM_MOD_INTELLECT_SHORT = 20}
        equal(ui.RewardComparison.Pick(choices, api, "WARRIOR"), nil)
    end)

    test("Level log counts play time per level, caps long gaps and averages recent levels", function()
        local ui = Load()
        local Log, store = ui.LevelLog, {}
        Log.Tick(store, 100) Log.Tick(store, 110) Log.Tick(store, 500)
        equal(store.seconds, 10 + Log.MAX_GAP)
        local entry = Log.Record(store, 20, "Barrens", 1000)
        equal(entry.level, 20) equal(entry.seconds, 40) equal(store.seconds, 0)
        Log.Tick(store, 520) Log.Record(store, 21, "Stonetalon")
        equal(Log.Recent(store, 5)[1].level, 21) equal(#Log.Recent(store, 1), 1)
        near(Log.Average(store, 5), (40 + 20) / 2, 1e-9)
        equal(Log.Duration(5400), ui.L.DurationHours:format(1, 30)) equal(Log.Duration(600), ui.L.DurationMinutes:format(10))
        local row = ui.RoadHistoryRow({level = 20, seconds = 600, zone = "Barrens"})
        equal(row.chip, ui.L.DurationMinutes:format(10)) assert(row.title:find("Barrens", 1, true))
        equal(Log.Average({}, 5), nil)
    end)

    test("Day goal counts later levels from the XP table and estimates the time", function()
        local ui = Load()
        local goal = {level = 32, startLevel = 30}
        local progress = ui.DailyGoal.Progress(goal, 30, 1000, 50800, nil, 30000)
        local later = ui.ZoneFacts.XPBetween(31, 0, 32)
        assert(later > 0) equal(progress.xpLeft, 49800 + later)
        equal(progress.minutes, math.ceil((49800 + later) * 60 / 30000))
        assert(ui.DailyGoal.Describe(goal, progress):find("h", 1, true))
    end)

    test("Dungeon runs join Where next only in a group and never become the zone to switch to", function()
        local ui = Load()
        local A = ui.ZoneAdvice
        local dungeon = {id = 718, name = "Wailing Caverns", dungeon = true, logList = {{id = 1, level = 20}},
            available = {{id = 2, level = 21, fits = true}}}
        local value = A.DungeonValue(dungeon, {level = 20, faction = "Horde"})
        equal(value.dungeon, true) equal(value.quests, 2) equal(value.minutes, A.DUNGEON_MINUTES + A.TRAVEL_SAME)
        equal(A.DungeonValue(dungeon, {level = 40, faction = "Horde"}), nil)
        local zone = {id = 17, name = "Barrens", pickups = {}, fitting = 1}
        local solo = A.Compare({dungeon, zone}, {level = 20, current = 99, logXP = {[17] = {xp = 100, quests = 1}}})
        for _, entry in ipairs(solo.ranked) do equal(entry.dungeon, nil) end
        local grouped = A.Compare({dungeon, zone}, {level = 20, grouped = true, current = 99, faction = "Horde",
            logXP = {[17] = {xp = 100, quests = 1}}})
        local found = false
        for _, entry in ipairs(grouped.ranked) do if entry.dungeon then found = true end end
        equal(found, true) equal(grouped.best.zone.id, 17)
    end)

    test("Chains sum the XP of open steps and know the next step's level", function()
        local ui = Load()
        local fields = {[1] = {name = "Start", nextQuestInChain = 2, questLevel = 10}, [2] = {name = "Middle", nextQuestInChain = 3, questLevel = 11},
            [3] = {name = "End", questLevel = 12}}
        local source = {field = function(id, key) return fields[id] and fields[id][key] end,
            completed = function(id) return id == 1 end, xp = function(id) return id * 100 end}
        local chains = ui.ZoneAtlas.Chains(source, {[1] = true, [2] = true, [3] = true})
        equal(#chains, 1) equal(chains[1].done, 1) equal(chains[1].xpLeft, 500) equal(chains[1].nextLevel, 11)
        source.xp = nil
        equal(ui.ZoneAtlas.Chains(source, {[1] = true, [2] = true, [3] = true})[1].xpLeft, nil)
    end)

    test("Zone detail fills locked quests and chains as rows only above the buttons", function()
        local ui = Load()
        local page = ui.ShowAtlas(function() return {zones = {}, level = 40, maxLevel = 60} end, {})
        page.map.Draw = function() return 141 end
        local available, chains, locked = {}, {}, {}
        for index = 1, 6 do available[index] = {id = index, level = 45, title = "Quest " .. index} end
        for index = 1, 4 do chains[index] = {title = "Chain " .. index, done = 0, steps = {1, 2}} end
        for index = 1, 6 do locked[index] = {title = "Locked " .. index, reason = "needs: Pre " .. index} end
        page.input = {locked = function() return locked end}
        page:ShowZone({id = 440, mapID = 1446, name = "Tanaris", available = available, fitting = 6, inLog = 1, completed = 1,
            total = 96, soon = 0, locked = locked, chains = chains}, 46)
        local shown = 0
        for _, row in ipairs(page.extraRows) do
            if row:IsShown() then shown = shown + 1 assert(-row.point[3] + 18 <= 600 - 80, "row overlaps the buttons") end
        end
        assert(shown >= 1 and shown < 6)
        equal(page.extraRows[1].tip, "needs: Pre 1") equal(page.detail.lockedSection:IsShown(), true)
        page.map.Draw = function() return nil end page.input = {}
        page:ShowZone({id = 440, name = "Tanaris", available = {}, fitting = 0, inLog = 0, completed = 0, total = 1, soon = 0,
            locked = {}, chains = chains}, 46)
        equal(page.detail.lockedSection:IsShown(), false) equal(page.detail.chainsSection:IsShown(), true)
        equal(page.extraRows[1].chip.label.text, "0/2") equal(page.extraRows[4]:IsShown(), false)
    end)

    test("Group mates show as done or on the quest right now", function()
        local ui = Load()
        local Sync = ui.GroupSync
        Sync.Reset()
        Sync.Receive("Anna", "1|7|7:2:2,8:0:1", {Anna = true}, 1)
        equal(Sync.Describe(7), "Anna " .. ui.L.MateReady .. " " .. ui.L.MateTarget)
        equal(Sync.Describe(8), "Anna 0/1")
        Sync.Reset()
    end)
end
