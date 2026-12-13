-- Tests for the toolkit: guides, safety and the death recap, classic gaps, merchant comfort,
-- reward value, the quest window summary, the level cap and attunements, and their wiring.
return function(test, equal, near, mockUI, loadAddon)
    local function Load()
        local frames, createFrame, createFont = mockUI()
        local env = setmetatable({ CreateFrame = createFrame, CreateFont = createFont, UIParent = {},
            GetLocale = function() return "enUS" end, InCombatLockdown = function() return false end,
            GameTooltip = { SetOwner = function() end, SetText = function() end, AddLine = function() end, Show = function() end,
                Hide = function() end, IsOwned = function() return false end } }, { __index = _G })
        return loadAddon(env, false), env, frames, createFrame
    end

    test("Toolkit: guides, safety, death recap, ranks, skills, mail, merchant, rewards, summary, level cap, attunements", function()
        local ui = Load()
        local L = ui.L
        -- Guide from the fastest character: next quests not done and not in the log.
        local records = {Me = {faction = "Horde", quests = {{id = 1}}}, Alt = {name = "Alt", faction = "Horde", quests = {{id = 1}, {id = 2}, {id = 3}, {id = 2}, {id = 4}}},
            Other = {faction = "Alliance", quests = {{id = 9}, {id = 9}, {id = 9}, {id = 9}, {id = 9}, {id = 9}}}}
        local ids, name = ui.GhostGuide.Next(records, {key = "Me", faction = "Horde"}, function(id) return id == 1 end, function(id) return id == 3 end, 5)
        equal(name, "Alt") equal(table.concat(ids, ","), "2,4")
        -- Text guides.
        local steps = ui.TextGuide.Parse("[QA123 Wolves] at the camp\n[G 45.6,32.1 Durotar]\nTalk to the guard\n[N notes]\n[QC123][QT123 Wolves]\n-- comment\n")
        equal(#steps, 5)
        equal(steps[1].kind, "accept") equal(steps[1].id, 123) equal(steps[1].text, "Wolves")
        equal(steps[2].kind, "goto") near(steps[2].x, .456) equal(steps[2].zone, "Durotar")
        equal(steps[3].kind, "note") equal(steps[4].kind, "complete") equal(steps[5].kind, "turnIn")
        local guide = {steps = steps}
        local inLog, ready, reached = false, false, false
        local world = {done = function() return false end, inLog = function() return inLog end, ready = function() return ready end, near = function() return reached end}
        equal(ui.TextGuide.Advance(guide, world, 0).kind, "accept")
        inLog = true equal(ui.TextGuide.Advance(guide, world, 0).kind, "goto")
        reached = true equal(ui.TextGuide.Advance(guide, world, 1).kind, "note")
        equal(ui.TextGuide.Advance(guide, world, 5).kind, "note")
        equal(ui.TextGuide.Advance(guide, world, 10).kind, "complete")
        ready = true equal(ui.TextGuide.Advance(guide, world, 11).kind, "turnIn")
        -- Safety net.
        equal(ui.SafetyNet.Check({inCombat = true, health = .3, attackers = 2}), "escape")
        equal(ui.SafetyNet.Check({inCombat = true, health = .9, attackers = 3}), "adds")
        equal(ui.SafetyNet.Check({inCombat = true, health = .9, attackers = 2}), nil)
        equal(ui.SafetyNet.Check({inCombat = false, health = .1, attackers = 5}), nil)
        equal(ui.SafetyNet.Runner(true, .2), true) equal(ui.SafetyNet.Runner(false, .2), false) equal(ui.SafetyNet.Runner(true, .5), false)
        local function D(a, b) return math.abs(a.x - b.x) * 1000 end
        local point, yards = ui.SafetyNet.SafePoint({{point = {x = .1}}, {point = {x = .18}}, {point = {x = .19}, combat = true}}, {x = .2}, D)
        near(point.x, .1) near(yards, 100)
        -- Death recap.
        local hits = {}
        ui.DeathRecap.Add(hits, 0, 50, 1) ui.DeathRecap.Add(hits, 15, 100, 1) ui.DeathRecap.Add(hits, 18, 300, 4) ui.DeathRecap.Add(hits, 20, 0, 1)
        equal(#hits, 2)
        local summary = ui.DeathRecap.Summary(hits, 20)
        equal(summary.total, 400) equal(summary.biggest, 300) equal(summary.school, "fire") equal(summary.seconds, 5) equal(summary.hits, 2)
        equal(ui.DeathRecap.Tip(summary, 3, 1000), "adds") equal(ui.DeathRecap.Tip(summary, 1, 1000, 4), "level")
        equal(ui.DeathRecap.Tip(summary, 1, 900), "hard") equal(ui.DeathRecap.Tip(summary, 1, 5000), "slow")
        -- Classic gaps.
        equal(ui.ClassicGaps.Rank("Rank 3"), 3) equal(ui.ClassicGaps.Rank("Rang 12"), 12) equal(ui.ClassicGaps.Rank(""), nil)
        local old = ui.ClassicGaps.OldRanks({{name = "Frostbolt", rank = 3}, {name = "Frostbolt", rank = 3}, {name = "Fireball", rank = 5}},
            {{name = "Frostbolt", rank = 3}, {name = "Frostbolt", rank = 4}, {name = "Fireball", rank = 5}})
        equal(#old, 1) equal(old[1].name, "Frostbolt") equal(old[1].best, 4)
        local skills = ui.ClassicGaps.WeaponSkills({{name = "Swords", rank = 112, max = 155}, {name = "Maces", rank = 20, max = 155},
            {name = "Mining", rank = 50, max = 155, abandonable = true}, {name = "Daggers", rank = 150, max = 155}}, 31, {Swords = true, Mining = true, Daggers = true})
        equal(#skills, 1) equal(skills[1].name, "Swords")
        equal(ui.ClassicGaps.MailExpiry({{days = 2, items = true}, {days = 1}, {days = 5, money = true}}), 2)
        -- Merchant and reward value.
        local greys, total = ui.Vendor.Greys({{quality = 0, price = 10, count = 3}, {quality = 1, price = 99}, {quality = 0, price = 5, locked = true}, {quality = 0, price = 0}})
        equal(#greys, 1) equal(total, 30)
        local many = {} for i = 1, 20 do many[i] = {quality = 0, price = 1} end
        equal(#ui.Vendor.Greys(many), 12)
        local best, value = ui.Vendor.BestValue({{index = 1, vendor = 500}, {index = 2, vendor = 100, auction = 2000}, {index = 3}})
        equal(best.index, 2) equal(value, 2000)
        -- Quest window summary.
        equal(ui.QuestSummary.Line({xp = 1200, minutes = 6.2, level = 34, player = 30, objective = "Kill 8   wolves"}),
            table.concat({L.SummaryXP:format(1200), L.SummaryMinutes:format(6), L.SummaryHigh:format(34), "Kill 8 wolves"}, " · "))
        equal(ui.QuestSummary.Line({}), nil)
        -- Level cap.
        local store = {}
        ui.Endgame.Add(store, 1800, 50000, {Argent = 300}) ui.Endgame.Add(store, 1800, -10, {Argent = 150, Thorium = 50})
        equal(store.money, 50000) equal(store.reps.Argent, 450)
        equal(ui.Endgame.Describe(store), L.EndgameGold:format(ui.TrainerCosts.Money(50000)) .. " · " .. L.EndgameRep:format("Argent", 450))
        equal(ui.Endgame.RepDelta({A = 10, B = 5}, {A = 30, B = 5, C = 1}).A, 20)
        -- Attunements: chain over pre-quests, progress.
        local pre = {[10] = {8, 9}, [9] = {7}, [7] = {10}}
        local chain = ui.Attunements.Chain(10, function(id) return pre[id] end)
        equal(table.concat(chain, ","), "8,7,9,10")
        local progress = ui.Attunements.Progress(chain, function(id) return id == 8 or id == 7 end)
        equal(progress.done, 2) equal(progress.total, 4) equal(progress.next, 9)
    end)

    test("Toolkit wiring: status lines, escape arrow, death recap, ranks, merchant, taxi key, guide import, broker and level cap", function()
        local ui, env = Load()
        local L = ui.L
        env.ForeverQuestNavigatorDB = {alts = {["Alt-Realm"] = {name = "Alt", faction = "Horde", quests = {{id = 5, zone = 7}, {id = 6, zone = 7}}}}}
        env.ForeverQuestNavigatorCharacterDB = {}
        env.UnitName = function() return "Me" end
        env.GetRealmName = function() return "Realm" end
        env.UnitFactionGroup = function() return "Horde" end
        env.UnitLevel = function() return 30 end
        local health, combat = 1000, false
        env.UnitHealth = function() return health end
        env.UnitHealthMax = function() return 1000 end
        env.InCombatLockdown = function() return combat end
        env.GetTime = function() return 100 end
        local x = .5
        env.C_Map = {GetBestMapForUnit = function() return 5 end, GetPlayerMapPosition = function() return {x = x, y = .5} end}
        ui.QuestLocation.GetDistanceMetric = function() return function(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2) * 1000 end end
        local attackers = 0
        ui.NameplateMarks.Attackers = function() return attackers end
        local hints = {}
        ui.Hint = function(kind, text) hints[#hints + 1] = {kind = kind, text = text} end
        local now = 0
        local S = {settings = {}, insights = {}, eligibleQuests = {}, questCapacity = {free = 5}, playerZoneID = 7}
        local F = {SessionTime = function() return now end, ScheduleRefresh = function() end}
        ui.NavigatorToolkit.Install(S, F)
        F.StartToolkit()
        local frame = F.ToolkitFrame()
        -- The ghost's next pickup in this zone.
        equal(F.ToolkitStatus(), L.GhostGuideLine:format("Alt", L.QuestNumber:format(5)))
        -- Trail out of combat, then a fight at low health with two enemies: escape arrow back.
        F.ToolkitTick() x = .6 now = 2 F.ToolkitTick()
        combat, attackers, health = true, 2, 200
        local line = F.ToolkitStatus()
        equal(line, L.EscapeLine:format(2, 100))
        equal(S.temporaryDetour ~= nil, true)
        -- Death recap from UNIT_COMBAT.
        frame.scripts.OnEvent(frame, "UNIT_COMBAT", "player", "WOUND", nil, 400, 4)
        frame.scripts.OnEvent(frame, "UNIT_COMBAT", "player", "WOUND", nil, 300, 1)
        F.ToolkitTick()
        frame.scripts.OnEvent(frame, "PLAYER_DEAD")
        equal(hints[#hints].kind, "deathRecap")
        assert(hints[#hints].text:find(L.RecapLine:format(2, 700, 1, 400, L.School_fire), 1, true))
        combat, attackers, health = false, 0, 1000
        -- Old ranks on the bars.
        env.GetActionInfo = function(slot) if slot == 1 then return "spell", 116 end end
        env.GetSpellInfo = function() return "Frostbolt" end
        env.GetSpellSubtext = function() return "Rank 3" end
        env.GetNumSpellTabs = function() return 1 end
        env.GetSpellTabInfo = function() return "Frost", nil, 0, 2 end
        env.GetSpellBookItemName = function(index) return "Frostbolt", "Rank " .. (index + 2) end
        frame.scripts.OnEvent(frame, "TRAINER_CLOSED")
        equal(hints[#hints].text, L.OldRanks:format(L.OldRankItem:format("Frostbolt", 3, 4)))
        -- Talent points once per level.
        env.UnitCharacterPoints = function() return 2 end
        local count = #hints
        frame.scripts.OnEvent(frame, "CHARACTER_POINTS_CHANGED")
        frame.scripts.OnEvent(frame, "CHARACTER_POINTS_CHANGED")
        equal(#hints, count + 1) equal(hints[#hints].text, L.TalentPoints:format(2))
        -- Merchant: greys sold and repaired only when switched on.
        local sold, repaired = {}, false
        env.C_Container = {GetContainerNumSlots = function(bag) return bag == 0 and 2 or 0 end,
            GetContainerItemInfo = function(_, slot) return {hyperlink = "item:" .. slot, quality = slot == 1 and 0 or 2, stackCount = 2} end,
            UseContainerItem = function(bag, slot) sold[#sold + 1] = bag .. ":" .. slot end}
        env.GetItemInfo = function() return "x", nil, nil, nil, nil, nil, nil, nil, nil, nil, 25 end
        env.CanMerchantRepair = function() return true end
        env.GetRepairAllCost = function() return 500, true end
        env.GetMoney = function() return 1000 end
        env.RepairAllItems = function() repaired = true end
        frame.scripts.OnEvent(frame, "MERCHANT_SHOW")
        equal(#sold, 0) equal(repaired, false)
        S.settings.autoSellGrey, S.settings.autoRepair = true, true
        frame.scripts.OnEvent(frame, "MERCHANT_SHOW")
        equal(table.concat(sold, ","), "0:1") equal(repaired, true)
        -- One key flies to the suggested flight point.
        local flown
        env.TaxiFrame = {IsShown = function() return true end}
        env.TakeTaxiNode = function(index) flown = index end
        ui.SmartKey.taxiIndex = 4
        equal(ui.SmartKey.Dialog(), "taxi")
        ui.SmartKey.RunDialog("taxi") equal(flown, 4)
        frame.scripts.OnEvent(frame, "TAXIMAP_CLOSED") equal(ui.SmartKey.taxiIndex, nil)
        -- Guide import, then the status line follows it.
        local window
        ui.ShowTextWindow = function(key, text, title, hint, action) window = {key = key, action = action} end
        F.Guide("guide import")
        window.action.run("[QA77 Raptors]\n[QT77]")
        equal(#env.ForeverQuestNavigatorCharacterDB.textGuide.steps, 2)
        equal(F.ToolkitStatus(), L.GuidePrefix:format(1, 2) .. L.GuideAccept:format("Raptors"))
        F.Guide("guide off") equal(env.ForeverQuestNavigatorCharacterDB.textGuide, nil)
        -- Data broker feed with a library present.
        local object
        env.LibStub = function() return {NewDataObject = function(_, _, data) object = data return data end} end
        F.PaceLine = function() return "Level 31 in ~25 min" end
        now = 10 F.ToolkitTick()
        equal(object.text, "Level 31 in ~25 min")
        -- Level cap: gold per hour.
        env.UnitLevel = function() return 60 end
        env.GetServerTime = function() return 5000000 end
        env.GetNumFactions = function() return 0 end
        local money = 10000
        env.GetMoney = function() return money end
        now = 100 F.ToolkitTick()
        money = 40000 now = 700 F.ToolkitTick()
        equal(F.EndgameLine(), L.EndgameGold:format(ui.TrainerCosts.Money(180000)))
    end)

    test("Unknown events of this client do not stop the start of the new modules", function()
        local ui, env = Load()
        local create = env.CreateFrame
        local registered = {}
        env.CreateFrame = function(...)
            local frame = create(...)
            frame.RegisterEvent = function(_, event)
                if event == "LEARNED_SPELL_IN_TAB" or event == "PLAYER_UPDATE_RESTING" then error("Attempt to register unknown event") end
                registered[event] = true
            end
            return frame
        end
        local S, F = {settings = {}, insights = {}}, {SessionTime = function() return 0 end}
        ui.NavigatorJourney.Install(S, F)
        ui.NavigatorToolkit.Install(S, F)
        F.StartJourney()
        F.StartToolkit()
        equal(registered.LEARNED_SPELL_IN_SKILL_LINE, true) equal(registered.QUEST_DETAIL, true) equal(registered.QUEST_TURNED_IN, true)
        assert(F.ToolkitFrame().scripts.OnEvent) assert(F.JourneyFrame().scripts.OnEvent)
    end)

    test("Report pages: tiles, sections, rows with a click, buttons, copy as text, old text windows as pages", function()
        local ui = Load()
        local L = ui.L
        local clicked, copied = 0, nil
        local spec = {blocks = {{kind = "text", text = "Hello", muted = true}, {kind = "tiles", tiles = {{"XP", "100"}, {"Time", "1:00"}}},
            {kind = "section", text = "Steps", count = 2}, {kind = "row", title = "One", detail = "Giver", chip = "next", fraction = .5,
            run = function() clicked = clicked + 1 end}, {kind = "row", title = "Two", muted = true},
            {kind = "buttons", buttons = {{label = "Go", run = function() clicked = clicked + 10 end}}}},
            actions = {{label = "Act", run = function() clicked = clicked + 100 end}}}
        equal(ui.Report.Text(spec), "Hello\nXP: 100 · Time: 1:00\n\nSteps · 2\nOne – Giver [next]\nTwo")
        local page = ui.ShowReport("demo", "Demo", function() return spec end)
        equal(page:IsShown(), true) equal(page.pools.row.used, 2) equal(page.pools.tiles.used, 1)
        page.pools.row[1]:Click() equal(clicked, 1)
        page.pools.row[2]:Click() equal(clicked, 1)
        page.pools.buttons[1].buttons[1]:Click() equal(clicked, 11)
        page.actionBar.buttons[1]:Click() equal(clicked, 111)
        ui.ShowTextWindow = function(key, text) copied = text end
        page.copy:Click() equal(copied, ui.Report.Text(spec))
        -- A broken page shows a line instead of an error.
        page = ui.ShowReport("broken", "Broken", function() error("boom") end)
        equal(page.spec.blocks[1].text, L.ReportError)
        -- Old text: paragraphs, a caption line ending with ":".
        local blocks = ui.Report.FromText("Intro line\n\nZones:\nBarrens\nAshenvale", "hint").blocks
        equal(blocks[1].text, "hint") equal(blocks[2].text, "Intro line") equal(blocks[3].kind, "section") equal(blocks[3].text, "Zones")
        equal(blocks[4].text, "Barrens\nAshenvale")
        -- Quest givers: first valid spawn, the dungeon entrance when the giver stands inside.
        local point = ui.Attunements.GiverPoint({[20] = {{0, 0}, {50, 25}}, [10] = {{-1, 5}}}, function(area) return area == 20 and 1413 or nil end)
        equal(point.mapID, 1413) near(point.x, .5) near(point.y, .25)
        point = ui.Attunements.GiverPoint({[30] = {{40, 40}}}, function() return nil end, function() return {mapID = 5, x = .1, y = .2} end)
        equal(point.mapID, 5) equal(point.dungeon, true)
        equal(ui.Attunements.GiverPoint(nil, function() end), nil)
    end)

    test("Attunement page: chain steps, click leads to the giver or selects the quest in the log", function()
        local ui, env = Load()
        local L = ui.L
        env.ForeverQuestNavigatorDB = {} env.ForeverQuestNavigatorCharacterDB = {}
        env.UnitName = function() return "Me" end env.GetRealmName = function() return "Realm" end
        env.UnitFactionGroup = function() return "Horde" end env.UnitLevel = function() return 58 end
        local done = {[100] = true}
        env.C_QuestLog = {IsQuestFlaggedCompleted = function(id) return done[id] == true end}
        local names = {[7848] = "Attunement to the Core", [100] = "First", [101] = "Second"}
        local pre = {[7848] = {101}, [101] = {100}}
        local source = {field = function(id, name)
                if name == "name" then return names[id] end
                if name == "preQuestSingle" then return pre[id] end
                if name == "startedBy" then return {{id + 1000}} end
            end,
            npc = function(id, name)
                if name == "name" then return "Giver " .. id end
                if name == "spawns" then return {[1] = {{40, 60}}} end
            end,
            uiMap = function() return 1428 end}
        ui.ZoneAtlas.QuestieSource = function() return source end
        local notices = {}
        ui.Notice = function(text) notices[#notices + 1] = text end
        local selected
        local S = {settings = {}, insights = {}, eligibleQuests = {}}
        local F = {SessionTime = function() return 0 end, ScheduleRefresh = function() end, SelectQuest = function(id) selected = id end}
        ui.NavigatorToolkit.Install(S, F)
        local page = F.ShowAttunements()
        local text = ui.Report.Text(page.spec)
        assert(text:find(L.Attune_mc .. " · " .. L.AttuneCount:format(1, 3), 1, true), text)
        assert(text:find("Second – Giver 1101 [" .. L.AttuneStepNext .. "]", 1, true), text)
        -- Click on the next step: the arrow to its giver.
        local row = page.pools.row[1]
        equal(row.entry.title, "Second") row:Click()
        equal(S.temporaryDetour.mapID, 1428) near(S.temporaryDetour.x, .4)
        equal(notices[#notices], L.AttuneGoing:format("Giver 1101", "Second"))
        -- All steps on request.
        page.pools.row[2]:Click()
        text = ui.Report.Text(ui.Report.Page("attune").spec)
        assert(text:find("1. First [" .. L.AttuneStepDone .. "]", 1, true), text)
        assert(text:find("3. Attunement to the Core – Giver 8848", 1, true), text)
        -- In the log: selecting the quest instead.
        S.eligibleQuests = {{id = 101}}
        equal(F.GoToQuest(101), true) equal(selected, 101)
        -- Without a place.
        source.npc = function(id, name) if name == "name" then return "Ghost" end end
        equal(F.GoToQuest(7848), false) equal(notices[#notices], L.AttuneNoPoint:format("Attunement to the Core"))
    end)
end
