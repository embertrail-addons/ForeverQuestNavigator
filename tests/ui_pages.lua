-- Pages of the main window, target marks, the design kit and the zone atlas.
return function(test, equal, near, mockUI, loadAddon, noOp)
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
        local notes = ui.ShowReleaseNotes({showUpdateNotes = true}, "0.5.1")
        assert(notes.text.text:find("|cff%x%x%x%x%x%x0%.5%.1|r"), "the version line is coloured")
        assert(notes.text.text:find("Forever Quest Navigator 0.5.1", 1, true))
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
        equal(page.plan:IsShown(), false)
        -- Dungeons: sections by fit, sorted by recommended level; dungeons Questie does not know
        -- come from the zone facts (Ragefire Chasm, 12, is first here).
        equal(page.detail.title.text, "Ragefire Chasm")
        local function DungeonRow(name)
            for _, slot in ipairs(page.slots) do
                if slot.row.data and slot.row.data.zone and slot.row.data.zone.name == name then return slot.row end
            end
        end
        assert(page.slots[1].section.label.text:find(L.DungeonsNow, 1, true), "Ragefire (12) fits level 13")
        equal(DungeonRow("The Deadmines").chip.label.text, L.DungeonLevelChip:format(16))
        page.selectedID = 1581 page:Refresh()
        equal(page.detail.title.text, "The Deadmines")
        equal(page.tiles[1].caption.text, L.DungeonRecommended) equal(page.tiles[1].value.text, "16")
        equal(page.detail.groupLine:IsShown(), false)
        local dungeonSource = page.source
        page.source = function()
            local input = dungeonSource()
            local mines
            for _, zone in ipairs(input.zones) do if zone.dungeon then mines = zone end end
            input.dungeonGroup = function() return {{zone = mines, members = {{name = "Anna", count = 2}}}} end
            input.level = 15
            return input
        end
        page:Refresh()
        assert(page.slots[1].section.label.text:find(L.DungeonsNow, 1, true))
        assert(DungeonRow("The Deadmines").label.text:find(L.DungeonGroupShort:format(1), 1, true))
        equal(page.tiles[3].value.text, "1") equal(page.detail.groupLine.text, L.DungeonGroupLine:format("Anna 2"))
        page.source = dungeonSource
        -- "Where next": verdict, here against there, the plan with Guide me, and the ranking.
        local guided, opened
        local tanaris = {id = 440, name = "Tanaris", continent = "Kalimdor", minLevel = 40}
        local rivers = {id = 7001, name = "Riverglades", continent = "Eastern Kingdoms", minLevel = 36}
        local result = {switch = true, here = rivers, readyHere = 2, firstStop = {mapID = 1446, x = .5, y = .3, count = 9},
            current = {zone = rivers, quests = 4, xp = 4800, perHour = 12000},
            best = {zone = tanaris, quests = 16, xp = 50800, perHour = 27000, travel = {minutes = 16, kind = "ship"}},
            ranked = {{zone = tanaris, quests = 16, xp = 50800, perHour = 27000}, {zone = rivers, quests = 4, xp = 4800, perHour = 12000}},
            uncovered = {{name = "Feralas", min = 40, max = 50}}}
        local advicePage = ui.ShowAdvicePage(function() return {result = result, level = 44} end,
            {guide = function(value) guided = value.firstStop.count end, zone = function(zone) opened = zone.name end})
        equal(advicePage.banner.label.text, L.AdviceSwitchYes)
        equal(advicePage.tiles[1].caption.text, L.AdviceHereTile:format("Riverglades"))
        equal(advicePage.tiles[2].value.text, L.AdviceTileValue:format(16, "50800", "27000"))
        equal(advicePage.steps[1].text, "1.  " .. L.AdviceFinishHere:format(2))
        equal(advicePage.steps[2].text, "2.  " .. L.AdviceStepShip:format("Tanaris", 16))
        equal(advicePage.steps[3].text, "3.  " .. L.AdviceFirstStop:format(9))
        advicePage.guide:Click() equal(guided, 9)
        equal(advicePage.rows[1].chip.label.text, L.AdviceRowChip:format("27000"))
        advicePage.rows[2].scripts.OnClick(advicePage.rows[2]) equal(opened, "Riverglades")
        assert(advicePage.uncovered.text:find("Feralas (40-50)", 1, true))
        result.switch = false advicePage:Refresh()
        equal(advicePage.banner.label.text, L.AdviceSwitchNo) equal(advicePage.guide:IsShown(), false) equal(advicePage.steps[1].text, "")
        advicePage.source = function() return {unavailable = true} end advicePage:Refresh()
        equal(advicePage.banner.label.text, L.AtlasNeedsQuestie) equal(advicePage.tiles[1]:IsShown(), false)
        -- While building (or without Questie) the page says so.
        page.source = function() return {unavailable = true} end page:Refresh()
        equal(page.status.text, L.AtlasNeedsQuestie) equal(page.detail.title:IsShown(), false)
        page.source = function() return {} end page:Refresh() equal(page.status.text, L.AtlasBuilding)
        -- Zone advice: recommendation on top, a chip on the zone, verdicts at its quests.
        page.filters[1].scripts.OnClick(page.filters[1])
        local westfall
        for _, zone in ipairs(runner.zones) do if zone.name == "Westfall" then westfall = zone end end
        local advice = {switch = true, best = {zone = westfall, take = 3, xp = 4000}}
        page.source = function() return {zones = runner.zones, level = 13, maxLevel = 60, advice = advice,
            pickups = function() return ui.ZoneAdvice.PickupList({{id = 1, level = 13, xp = 900}, {id = 2, level = 4}}, {level = 13}) end} end
        page:Refresh()
        assert(page.plan.label.text:find(L.AdviceRecommended, 1, true)) assert(page.plan.label.text:find("Westfall", 1, true))
        equal(page.slots[2].row.chip.label.text, L.AdviceChip)
        equal(page.questRows[1].chip.label.text, L.Pickup_take) equal(page.questRows[2].chip.label.text, L.Pickup_skip)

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
end
