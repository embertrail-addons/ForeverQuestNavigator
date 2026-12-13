-- Tests for discovery: quest start items, failed quests, gathering spots (with the map dots),
-- dungeon runs, gold per hour, vendors in "where is", reputation quests and the supplies button.
return function(test, equal, near, mockUI, loadAddon)
    local function Load(extra)
        local frames, createFrame, createFont = mockUI()
        local env = setmetatable({ CreateFrame = createFrame, CreateFont = createFont, UIParent = {},
            GetLocale = function() return "enUS" end, InCombatLockdown = function() return false end,
            GameTooltip = { SetOwner = function() end, SetText = function() end, AddLine = function() end, Show = function() end,
                Hide = function() end, IsOwned = function() return false end } }, { __index = _G })
        for key, value in pairs(extra or {}) do env[key] = value end
        return loadAddon(env, false), env, frames
    end

    test("Discovery logic: start items, failed quests, gathering, runs, gold, vendors, reputation quests", function()
        local ui = Load()
        local L = ui.L
        -- Items that start a quest: each once, not when done or in the log.
        local found = ui.StartItems.Find({{itemID = 1, link = "[Letter]"}, {itemID = 1}, {itemID = 2}, {itemID = 3}, {itemID = "x"}},
            function(id) if id == 1 then return 100 elseif id == 2 then return 200 end end, function(quest) return quest == 200 end)
        equal(#found, 1) equal(found[1].questID, 100) equal(found[1].link, "[Letter]")
        -- Failed quests: only new ones.
        local fresh, now = ui.FailedQuests.New(nil, {{id = 1, failed = true}, {id = 2}})
        equal(#fresh, 1) equal(now[1], true)
        fresh = ui.FailedQuests.New(now, {{id = 1, failed = true}, {id = 3, failed = true}})
        equal(#fresh, 1) equal(fresh[1].id, 3)
        -- Gathering spots merge when close, stay apart otherwise.
        local store = {}
        ui.GatherSpots.Add(store, "herb", {mapID = 5, x = .5, y = .5}, 1)
        local spot = ui.GatherSpots.Add(store, "herb", {mapID = 5, x = .504, y = .5}, 2)
        equal(#store.herb, 1) equal(spot.n, 2) near(spot.x, .502)
        ui.GatherSpots.Add(store, "herb", {mapID = 5, x = .6, y = .5}, 3)
        ui.GatherSpots.Add(store, "ore", {mapID = 6, x = .1, y = .1}, 4)
        equal(ui.GatherSpots.Add(store, "fish", {mapID = 5, x = .1, y = .1}), nil)
        equal(#ui.GatherSpots.OnMap(store, 5), 2)
        local summary = ui.GatherSpots.Summary(store)
        equal(summary[1].mapID, 5) equal(summary[1].herb, 2) equal(summary[2].ore, 1)
        equal(ui.GatherSpots.Best(store, 5).n, 2)
        local limit = ui.GatherSpots.LIMIT
        ui.GatherSpots.LIMIT = 3
        ui.GatherSpots.Add(store, "herb", {mapID = 7, x = .9, y = .9}, 9)
        equal(#store.herb, 3) equal(store.herb[1].n, 2) -- the rarely used old spot went
        ui.GatherSpots.LIMIT = limit
        -- Dungeon runs.
        local runs = {}
        local run = ui.DungeonRuns.Start("Deadmines", 18, 100)
        ui.DungeonRuns.Count(run, "quest") ui.DungeonRuns.Count(run, "item") ui.DungeonRuns.Count(run, "death") ui.DungeonRuns.Count(run, "level", 19)
        local done, record = ui.DungeonRuns.Finish(runs, run, 2500)
        equal(done.seconds, 2400) equal(record, false) equal(runs.best.Deadmines, 2400) equal(done.to, 19)
        done, record = ui.DungeonRuns.Finish(runs, ui.DungeonRuns.Start("Deadmines", 19, 0), 1800)
        equal(record, true) equal(runs.best.Deadmines, 1800)
        equal(ui.DungeonRuns.Finish(runs, ui.DungeonRuns.Start("Deadmines", 19, 0), 60), nil) -- too short, no quest
        -- Gold per hour.
        local gold = {}
        equal(ui.GoldRate.Band(1), 0) equal(ui.GoldRate.Band(10), 0) equal(ui.GoldRate.Band(11), 1)
        ui.GoldRate.Add(gold, 1, 300, 5000)
        equal(ui.GoldRate.PerHour(gold, 1), nil)
        ui.GoldRate.Add(gold, 1, 900, 7000) ui.GoldRate.Add(gold, 1, 0, -50)
        equal(ui.GoldRate.PerHour(gold, 1), 36000)
        -- Supplies: the vendor kind.
        equal(ui.SupplyVendor({food = 2}, {}), "food")
        equal(ui.SupplyVendor({food = 20, drink = 1}, {drink = true}), "drink")
        equal(ui.SupplyVendor({food = 20, ammo = 50}, {ammo = true}), "ammo")
        equal(ui.SupplyVendor({food = 20}, {poison = true}), "poisons")
        equal(ui.SupplyVendor({food = 20}, {}), nil)
        -- Vendors in "where is".
        local function Label(key) return L["Find_" .. key] end
        equal(ui.Find.Match("food", Label).vendor, "Food") equal(ui.Find.Match("wasser", Label).key, "drink")
        equal(ui.Find.Match("munition", Label).key, "ammo") equal(ui.Find.Match("reagents", Label).key, "reagents")
        -- Reputation quests you can take.
        local zones = {{name = "Ashenvale", available = {{id = 1, title = "A", fits = true}, {id = 2, title = "B", fits = true}, {id = 3, title = "C", fits = false}}},
            {name = "Felwood", available = {{id = 4, title = "D", fits = true}}}}
        local rewards = {[1] = {{529, 250}}, [2] = {{529, 50}, {69, 75}}, [3] = {{529, 999}}, [4] = {{69, 500}}}
        local list = ui.RepQuests(zones, function(id) return rewards[id] end, 1)
        equal(#list, 2) equal(list[1].id, 69) equal(list[1].value, 575) equal(#list[1].quests, 1) equal(list[1].quests[1].id, 4)
        equal(list[2].value, 300) equal(list[2].quests[1].zone, "Ashenvale")
    end)

    test("Gathering dots on the world map, also without a target", function()
        local ui = Load()
        local canvas = {width = 1000, height = 500, scale = 1, made = {}}
        function canvas:GetWidth() return self.width end
        function canvas:GetHeight() return self.height end
        function canvas:GetEffectiveScale() return self.scale end
        local function Region()
            return setmetatable({shown = true, scripts = {}}, {__index = function(_, key)
                local methods = {Hide = function(s) s.shown = false end, Show = function(s) s.shown = true end,
                    SetShown = function(s, value) s.shown = value end, SetScript = function(s, name, value) s.scripts[name] = value end,
                    SetPoint = function(s, _, _, _, x, y) s.x, s.y = x, y end, SetSize = function(s, w) s.size = w end,
                    SetVertexColor = function(s, r) s.red = r end, CreateTexture = function() return Region() end,
                    CreateFontString = function() return Region() end}
                return methods[key] or function() end
            end})
        end
        function canvas:CreateTexture() local dot = Region() self.made[#self.made + 1] = dot return dot end
        local map = {id = 10, shown = true}
        function map:GetCanvas() return canvas end
        function map:GetMapID() return self.id end
        function map:IsShown() return self.shown end
        ui.CanvasMarkers.GatherSpots = function(mapID) if mapID == 10 then return {{x = .2, y = .4, kind = "herb", n = 1}, {x = .5, y = .5, kind = "ore", n = 4}} end end
        local renderer = ui.CanvasMarkers.New(map, {}, function() return Region() end)
        renderer:Set(nil)
        equal(renderer.gatherCount, 2) near(canvas.made[1].x, 200) near(canvas.made[1].y, -200)
        near(canvas.made[1].red, .35) near(canvas.made[2].red, 1) equal(canvas.made[2].size, 7)
        equal(renderer.watcher.shown, true)
        map.id = 11 renderer:Refresh()
        equal(renderer.gatherCount, 0) equal(canvas.made[1].shown, false)
        ui.CanvasMarkers.GatherSpots = nil
    end)

    test("Reputation plan: standing, what the quests bring, the next rank, the goblin towns as one", function()
        local ui = Load({GetLocale = function() return "deDE" end})
        local Plan = ui.RepPlan
        equal(Plan.Rank(0), 4) equal(Plan.Rank(2999), 4) equal(Plan.Rank(3000), 5) equal(Plan.Rank(-1), 3) equal(Plan.Rank(42500), 8)
        equal(ui.FactionNames.Get(21, "deDE"), "Beutebucht") equal(ui.FactionNames.Get(21, "frFR"), "Booty Bay") equal(ui.FactionNames.Get(2827), nil)
        local rewards = {[1] = {{76, 250}}, [2] = {{76, 150}, {81, 75}}, [3] = {{21, 150}, {369, 150}}, [4] = {{529, 500}}}
        local standings = {[76] = {name = "Orgrimmar", rank = 4, value = 2700}, [81] = {name = "Donnerfels", rank = 5, value = 3500, watched = true},
            [529] = {name = "Argentumdämmerung", rank = 8, value = 42100}}
        local open = {{id = 76, value = 300, count = 2, quests = {{id = 9, value = 150}, {id = 10, value = 150}}}}
        local plan, exalted = Plan.Build({{id = 1, readyToTurnIn = true}, {id = 2}, {id = 3}, {id = 4}}, function(id) return rewards[id] end, open,
            function(id) return standings[id] end)
        equal(#exalted, 1) equal(exalted[1].id, 529)
        equal(plan[1].id, 81) -- watched first
        local orgrimmar = plan[2]
        equal(orgrimmar.id, 76) equal(orgrimmar.logGain, 400) equal(orgrimmar.current, 2700) equal(orgrimmar.size, 3000) equal(orgrimmar.toNext, 300)
        equal(orgrimmar.reachLog, 5) equal(#orgrimmar.logQuests, 2) equal(orgrimmar.logQuests[1].ready, true)
        equal(orgrimmar.openGain, 300) equal(orgrimmar.openCount, 2) equal(orgrimmar.afterAll, 3400)
        local goblins = plan[3]
        equal(#goblins.ids, 2) equal(goblins.unmet, true) equal(goblins.logGain, 150) equal(goblins.reachLog, 4)
    end)

    test("Reputation page: names instead of numbers, rank, verdict and clickable quests", function()
        local ui, env = Load({GetLocale = function() return "deDE" end,
            GetNumFactions = function() return 2 end, GetWatchedFactionInfo = function() return "Orgrimmar" end,
            GetFactionInfo = function(index)
                if index == 1 then return "Horde", "", 4, 0, 0, 0, false, false, true, false, false, false, false, 67 end
                return "Orgrimmar", "", 4, 0, 3000, 2700, false, false, false, false, true, false, true, 76
            end})
        local L = ui.L
        local source = {field = function(id, field) if field == "reputationReward" then return ({[1] = {{76, 400}}, [2] = {{21, 150}, {2827, 25}}})[id] end end}
        ui.ZoneAtlas.QuestieSource = function() return source end
        local pages, went = {}, nil
        ui.ShowReport = function(key, _, build) pages[key] = build() return pages[key] end
        local S = {settings = {}, insights = {}, eligibleQuests = {{id = 1, title = "Blood", readyToTurnIn = true}, {id = 2, title = "Pirates"}},
            atlasRunner = {zones = {}}}
        local F = {GoToQuest = function(id) went = id end, ScheduleRefresh = function() end}
        ui.NavigatorComfort.Install(S, F)
        local page = F.ShowReputation()
        local text = ui.Report.Text(page)
        assert(text:find("Orgrimmar", 1, true) and text:find("Beutebucht", 1, true) and text:find(L.RepUnknownFaction:format(2827), 1, true), text)
        assert(not text:find("\n21", 1, true), text)
        assert(text:find(L.RepLogReach:format(400, _G.FACTION_STANDING_LABEL5 or "Friendly"), 1, true), text)
        assert(text:find(L.RepProgress:format(2700, 3000, 300, _G.FACTION_STANDING_LABEL5 or "Friendly"), 1, true), text)
        for _, block in ipairs(page.blocks) do if block.title == "Blood" then block.run() end end
        equal(went, 1)
        equal(F.ReputationLine(1), L.ReputationQuest:format("+400 Orgrimmar"))
        local _ = env
    end)

    test("Tracker rebuild: distances alone wait, progress, XP and a new quest do not", function()
        local ui = Load()
        local quest, other = {id = 1}, {id = 2}
        local function View(yards, done, xp, alternative)
            return {quest = quest, reason = ("Camp %d yd · %d min"):format(yards, yards / 50), routeDetails = ("%d yd"):format(yards),
                rewards = {xp}, alternatives = {alternative}, alternativeRoutes = {("%d yd"):format(yards * 2)},
                area = {zoneID = 5, objectives = 2, turnIns = 0, entries = {{quest = quest, yards = yards}}},
                targets = {index = 1, {index = 1, text = ("Owlbeast slain: %d/20"):format(done), numFulfilled = done, yards = yards}}}
        end
        local Signature = ui.TrackerPresentation.Signature
        local base = Signature(View(120, 18, "~175 XP", other))
        equal(Signature(View(80, 18, "~175 XP", other)), base)
        assert(Signature(View(120, 19, "~175 XP", other)) ~= base, "progress counts")
        assert(Signature(View(120, 18, "~190 XP", other)) ~= base, "XP counts")
        assert(Signature(View(120, 18, "~175 XP", {id = 3})) ~= base, "another quest counts")
    end)

    test("Navigator on arrival: the ring stays, no gap on the left without it, four status lines", function()
        local ui = Load()
        local navigation = ui.CreateNavigationDisplay({opacityPercent = 80})
        navigation:Show() navigation:SetQuestState(nil)
        navigation.goal:SetText("Wild owlbeast slain: 18/20")
        navigation.distance:SetText("Arrived")
        -- Walking: arrow shown, text after the arrow.
        navigation.arrow:SetDirection(1, 0)
        navigation:SetStatus("Line")
        equal(navigation.arrow:IsShown(), true) equal(navigation.status.points.TOPLEFT[2], 47)
        -- Arrived while working the camp: the ring keeps its place.
        navigation.arrow:SetRing(.9)
        navigation.arrow:SetDirection(nil)
        navigation:SetStatus("In the quest spawn area\nAbout 1 min left\nChapter 2/3\nOne more")
        equal(navigation.arrow:IsShown(), true) equal(navigation.status.points.TOPLEFT[2], 47)
        -- Without a ring: no empty space on the left.
        navigation.arrow:SetRing(nil)
        navigation:SetStatus("In the quest spawn area")
        equal(navigation.arrow:IsShown(), false) equal(navigation.status.points.TOPLEFT[2], 10)
        equal(navigation.goal.points.TOPLEFT[2], 10)
        -- Pointing again: the needle and the indent come back.
        navigation.arrow:SetDirection(0, 1)
        navigation:SetStatus("x")
        equal(navigation.arrow:IsShown(), true) equal(navigation.status.points.TOPLEFT[2], 47)
        -- The height is measured again in the next frame.
        equal(navigation.remeasure, true)
        navigation.scripts.OnUpdate(navigation, .01)
        equal(navigation.remeasure, nil)
    end)

    test("Discovery wiring: start items, merchant, failed quests, gathering, runs, gold and pages", function()
        local inside, ghost, money = nil, false, 1000
        local spells = {[2366] = "Herb Gathering", [2368] = "Herb Gathering", [2575] = "Mining", [133] = "Fireball"}
        local looted = {}
        local ui, env = Load({
            GetServerTime = function() return 5000 end, GetSpellInfo = function(id) return spells[id] end,
            IsInInstance = function() if inside then return true, "party" end return false, "none" end,
            GetInstanceInfo = function() return inside end, UnitIsDeadOrGhost = function() return ghost end,
            GetMoney = function() return money end, GetMaxPlayerLevel = function() return 60 end,
            UnitIsAFK = function() return false end, UnitOnTaxi = function() return false end,
            GetNumLootItems = function() return #looted end,
            GetLootSlotInfo = function(slot) local item = looted[slot] return nil, item.name, item.count, nil, item.quality end,
            GetLootSlotLink = function(slot) return looted[slot].link end,
            GetItemInfo = function(link) if link == "[Blue]" then return "Blue", link, 3, 20, 20, "", "", 1, "", nil, 500 end return "Grey", link, 0, 1, 1, "", "", 1, "", nil, 25 end,
            C_Map = {GetBestMapForUnit = function() return 1411 end, GetMapInfo = function() return {name = "Durotar"} end},
            C_QuestLog = {GetLogIndexForQuestID = function(id) return id == 300 and 1 or nil end, IsQuestFlaggedCompleted = function() return false end},
            ForeverQuestNavigatorCharacterDB = {}})
        local L = ui.L
        local source = {item = function(id, field) if field == "startQuest" then return ({[11] = 100, [12] = 300})[id] end end,
            field = function(id, field) if field == "name" then return "Quest " .. id end end}
        ui.ZoneAtlas.QuestieSource = function() return source end
        ui.Client.MapPosition = function() return {x = .5, y = .5} end
        ui.Client.Level = function() return 15 end
        local hints, asks, pages = {}, {}, {}
        ui.Hint = function(kind, text) hints[#hints + 1] = {kind, text} end
        ui.Ask = function(kind, title, text, label, action) asks[#asks + 1] = {kind = kind, text = text, action = action} end
        ui.Notice = function() end
        ui.ShowReport = function(key, _, build) pages[key] = ui.Report.Text(build()) return pages[key] end
        local now = 0
        local S = {settings = {}, insights = {}, eligibleQuests = {}}
        local bags = {[0] = {{link = "|Hitem:11:|h[Old Letter]|h"}, {link = "|Hitem:12:|h[Note]|h"}, {link = "|Hitem:13:|h[Rock]|h"}}}
        local F = {SessionTime = function() return now end, ScheduleRefresh = function() end,
            BagAPI = function() return {slots = function(bag) return bags[bag] and #bags[bag] or 0 end, item = function(bag, slot) return bags[bag][slot] end} end,
            QuestGiver = function(id) return {name = "Giver " .. id, point = {mapID = 1411, x = .3, y = .3}} end}
        ui.NavigatorDiscovery.Install(S, F)
        F.StartDiscovery()
        local frame = F.DiscoveryFrame()
        local function Fire(...) frame.scripts.OnEvent(frame, ...) end
        local function Tick() now = now + 6 F.DiscoveryTick() end
        -- A quest that had failed before the start: never told.
        S.eligibleQuests = {{id = 7, title = "Old failure", failed = true}}
        -- Start items: the letter (quest 100), not the note (quest 300 is in the log).
        Fire("BAG_UPDATE_DELAYED") Tick()
        equal(hints[#hints][1], "questStartItems") equal(hints[#hints][2], L.StartItemFound:format("|Hitem:11:|h[Old Letter]|h", "Quest 100"))
        local count = #hints
        Fire("BAG_UPDATE_DELAYED") Tick() equal(#hints, count) -- told once
        Fire("MERCHANT_SHOW") equal(hints[#hints][2], L.StartItemMerchant:format("|Hitem:11:|h[Old Letter]|h"))
        -- Failed quests: silent on the first look, then a card with the way to the giver.
        Tick() equal(#asks, 0)
        S.eligibleQuests = {{id = 7, title = "Old failure", failed = true}, {id = 8, title = "Escort", failed = true}}
        Tick() equal(#asks, 1) equal(asks[1].text, L.QuestFailedText:format("Escort", "Giver 8"))
        asks[1].action() equal(S.temporaryDetour.mapID, 1411) near(S.temporaryDetour.x, .3)
        -- Gathering.
        Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "guid", 2368)
        Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "guid", 133)
        Fire("UNIT_SPELLCAST_SUCCEEDED", "target", "guid", 2575)
        local character = env.ForeverQuestNavigatorCharacterDB
        equal(#character.gathering.herb, 1) equal(character.gathering.ore, nil)
        equal(#F.GatherSpotsOn(1411), 1)
        F.ShowGathering() assert(pages.gathering:find("Durotar", 1, true) and pages.gathering:find(L.GatherHerbs:format(1), 1, true), pages.gathering)
        -- A dungeon run with a quest, a blue item and a corpse run.
        inside = "Deadmines" Fire("ZONE_CHANGED_NEW_AREA")
        equal(character.dungeonRuns.current.name, "Deadmines")
        Fire("QUEST_TURNED_IN", 50)
        looted = {{name = "Blue", link = "[Blue]", count = 1, quality = 3}, {name = "Grey", link = "[Grey]", count = 2, quality = 0}}
        Fire("LOOT_OPENED") Fire("LOOT_SLOT_CLEARED", 1) Fire("LOOT_SLOT_CLEARED", 2)
        Fire("PLAYER_DEAD") ghost = true inside = nil Fire("ZONE_CHANGED_NEW_AREA")
        equal(character.dungeonRuns.current.name, "Deadmines") -- corpse run: still the same run
        ghost = false inside = "Deadmines" Fire("ZONE_CHANGED_NEW_AREA")
        local run = character.dungeonRuns.current
        equal(run.quests, 1) equal(run.items, 1) equal(run.deaths, 1)
        run.start = 5000 - 1500
        inside = nil Fire("ZONE_CHANGED_NEW_AREA")
        equal(character.dungeonRuns.current, nil)
        equal(hints[#hints][2], L.RunDone:format("Deadmines", ui.Splits.Clock(1500), 1, 1, 1))
        F.ShowDungeonRuns() assert(pages.dungeonruns:find(ui.Splits.Clock(1500), 1, true), pages.dungeonruns)
        -- Gold: loot value counted (500 + 2 x 25), money gains outside the merchant, time over 10 minutes.
        equal(character.goldRate[1].copper, 550)
        for _ = 1, 110 do money = money + 10 Tick() end
        assert(character.goldRate[1].seconds >= 600)
        _G.MerchantFrame = {IsShown = function() return true end} -- the addon reads frames through _G
        local before = character.goldRate[1].copper
        money = money + 99999 Tick()
        equal(character.goldRate[1].copper, before) -- selling at a merchant is not counted
        _G.MerchantFrame = nil
        local line = F.GoldLine()
        assert(line and line:find("11", 1, true) and line:find("20", 1, true), tostring(line))
        S.settings.goldRate = false equal(F.GoldLine(), nil)
    end)
end
