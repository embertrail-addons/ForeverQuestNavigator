-- Tests for the companion round: reward glow and armor check, "where is ...?", pre-flight,
-- careful mode, chapters, records, guild race, the Today page and the hub's forward button.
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

    test("Companion logic: armor check, find, pre-flight, careful limits, chapters, records, guild race", function()
        local ui = Load()
        local L = ui.L
        -- Armor and weapon types the class can use.
        local Compare = ui.RewardComparison
        equal(Compare.CanUse(4, 4, "WARRIOR", 39), false) equal(Compare.CanUse(4, 4, "WARRIOR", 40), true)
        equal(Compare.CanUse(4, 4, "MAGE", 60), false) equal(Compare.CanUse(4, 2, "MAGE", 20), false)
        equal(Compare.CanUse(4, 3, "HUNTER", 39), false) equal(Compare.CanUse(4, 3, "HUNTER", 40), true)
        equal(Compare.CanUse(4, 6, "ROGUE", 20), false) equal(Compare.CanUse(2, 19, "PRIEST", 10), true)
        equal(Compare.CanUse(2, 19, "WARRIOR", 10), false) equal(Compare.CanUse(nil, nil, "MAGE", 10), true)
        -- Pick skips the plate the class cannot wear yet ({pcall(GetItemInfo)}: classID at 13, subclass at 14).
        local read = Compare.Read
        Compare.Read = function(item) return {{deltas = {{key = "ITEM_MOD_STAMINA_SHORT", value = item.itemID == 1 and 9 or 2}}}} end
        local api = {info = function(id)
            if id == 1 then return "Plate", nil, 2, 30, 30, "Armor", "Plate", 1, "INVTYPE_CHEST", nil, 10, 4, 4 end
            return "Cloth", nil, 2, 30, 30, "Armor", "Cloth", 1, "INVTYPE_CHEST", nil, 10, 4, 1
        end}
        local best = Compare.Pick({{index = 1, itemID = 1, name = "Plate"}, {index = 2, itemID = 2, name = "Cloth"}}, api, "WARRIOR", 30)
        equal(best.index, 2)
        best = Compare.Pick({{index = 1, itemID = 1, name = "Plate"}, {index = 2, itemID = 2, name = "Cloth"}}, api, "WARRIOR", 40)
        equal(best.index, 1)
        Compare.Read = read
        -- "Where is ...?"
        local function Label(key) return L["Find_" .. key] end
        equal(ui.Find.Match("inn", Label).key, "innkeeper") equal(ui.Find.Match("Innkeeper", Label).key, "innkeeper")
        equal(ui.Find.Match("briefkasten", Label).key, "mailbox") equal(ui.Find.Match("flig", Label).key, "flight")
        equal(ui.Find.Match("xy", Label), nil) equal(ui.Find.Match("", Label), nil)
        local here = {mapID = 1, x = .5, y = .5}
        local candidates = {{id = 1, point = {mapID = 1, x = .9, y = .5}}, {id = 2, point = {mapID = 1, x = .55, y = .5}}, {id = 3, point = {mapID = 2, x = .5, y = .5}}}
        local nearest, yards = ui.Find.Nearest(candidates, here, function() return nil end)
        equal(nearest.id, 2) near(yards, 50)
        nearest = ui.Find.Nearest(candidates, here, function(_, point) return point.mapID == 2 and 10 or nil end)
        equal(nearest.id, 3)
        -- Pre-flight.
        local issues = ui.Preflight.Check({free = 2, durability = .2, hearthCooldown = 900, level = 20, zoneMin = 25})
        equal(#issues, 4) equal(issues[1].kind, "bags") equal(issues[2].value, 20) equal(issues[3].value, 15) equal(issues[4].value, 25)
        equal(#ui.Preflight.Check({free = 10, durability = .9, hearthCooldown = 0, level = 20, zoneMin = 22}), 0)
        -- Careful mode: earlier escape, adds from two.
        equal(ui.SafetyNet.Check({inCombat = true, health = .45, attackers = 1}), nil)
        equal(ui.SafetyNet.Check({inCombat = true, health = .45, attackers = 1, careful = true}), "escape")
        equal(ui.SafetyNet.Check({inCombat = true, health = .9, attackers = 2, careful = true}), "adds")
        equal(ui.SafetyNet.Limits(true).CRITICAL, .4)
        -- Chapters.
        local store = {}
        equal(ui.Chapters.Enter(store, "Durotar", 5, 0), nil)
        ui.Chapters.Count(store, "quest", 6) ui.Chapters.Count(store, "death")
        equal(ui.Chapters.Enter(store, "Durotar", 6, 50), nil)
        equal(ui.Chapters.Enter(store, "Barrens", 6, 100), nil) -- too short: folded
        equal(#store.list, 0)
        for _ = 1, 3 do ui.Chapters.Count(store, "quest", 12) end
        local closed = ui.Chapters.Enter(store, "Ashenvale", 12, 400)
        equal(closed.number, 1) equal(closed.zone, "Barrens") equal(closed.quests, 3) equal(closed.from, 6) equal(closed.to, 12) equal(closed.seconds, 300)
        -- Records.
        local records = {}
        equal(ui.Records.Offer(records, "quickest", 60, 1), false) -- the first value is no "new record"
        equal(ui.Records.Offer(records, "quickest", 70, 2), false)
        equal(ui.Records.Offer(records, "quickest", 40, 3), true) equal(records.quickest.value, 40)
        equal(ui.Records.Offer(records, "streak", 5, 1), false) equal(ui.Records.Offer(records, "streak", 6, 2), true)
        equal(ui.Records.Offer(records, "bogus", 1, 1), false)
        -- Guild race.
        local message = ui.GuildRace.Encode(23, 3725.4, "MAGE")
        equal(message, "R1|23|3725|MAGE")
        local entry = ui.GuildRace.Decode(message)
        equal(entry.level, 23) equal(entry.seconds, 3725) equal(entry.class, "MAGE")
        equal(ui.GuildRace.Decode("R1|99|5|MAGE"), nil) equal(ui.GuildRace.Decode("R1|5|5|mage"), nil) equal(ui.GuildRace.Decode("X"), nil)
        local board = ui.GuildRace.Board({A = {level = 20, seconds = 0}, B = {level = 20, seconds = 900}, C = {level = 30, seconds = 5000}, D = "junk"})
        equal(#board, 3) equal(board[1].name, "C") equal(board[2].name, "B") equal(board[3].name, "A")
    end)

    test("Reward glow: a border on the icon with a tag, hidden again", function()
        local ui, env, frames = Load()
        local L = ui.L
        local button = env.CreateFrame("Button", "QuestInfoRewardsFrameQuestInfoItem2")
        button.Icon = env.CreateFrame("Frame")
        _G.QuestInfoRewardsFrameQuestInfoItem2 = button -- the addon reads reward buttons through _G
        local S = {settings = {}, insights = {}, eligibleQuests = {}}
        local F = {SessionTime = function() return 0 end, ScheduleRefresh = function() end}
        ui.NavigatorToolkit.Install(S, F)
        local before = #frames
        F.RewardGlow(2, "value")
        -- The glow is one new frame on the reward button, never stretched over the whole window.
        equal(#frames, before + 1)
        local glow = frames[#frames]
        equal(glow.parent, button) equal(glow:IsShown(), true)
        equal(glow.tag.text, L.RewardTagValue)
        F.RewardGlow(2, "upgrade") -- reused, now as an upgrade
        equal(#frames, before + 1) equal(glow.tag.text, L.RewardTagUpgrade)
        F.RewardGlow(9, "upgrade") -- no such button: the old glow goes away
        equal(glow:IsShown(), false)
        _G.QuestInfoRewardsFrameQuestInfoItem2 = nil
    end)

    test("Companion wiring: find, pages, pre-flight, chapters, records, guild race, Today, voice", function()
        local zone = "Durotar"
        local clock = 1000
        local sent, spoken = {}, {}
        local ui, env = Load({
            GetRealZoneText = function() return zone end, GetServerTime = function() return clock end,
            UnitFactionGroup = function() return "Horde" end, UnitName = function() return "Me" end,
            UnitClass = function() return "Mage", "MAGE" end, IsInGuild = function() return true end,
            Ambiguate = function(name) return (name:gsub("%-.*", "")) end,
            C_ChatInfo = {RegisterAddonMessagePrefix = function() end, SendAddonMessage = function(prefix, text, channel) sent[#sent + 1] = {prefix, text, channel} end},
            ForeverQuestNavigatorCharacterDB = {}, ForeverQuestNavigatorDB = {}})
        local L = ui.L
        local source = {
            townsfolk = function(key) if key == "Innkeeper" then return {10, 11, 12} end return {} end,
            npc = function(id, field)
                if field == "friendlyToFaction" then return id == 12 and "A" or "AH" end
                if field == "spawns" then return {[14] = {{id == 10 and 80 or 52, 50}}} end
                if field == "name" then return "Inn " .. id end
            end,
            uiMap = function() return 1411 end}
        ui.ZoneAtlas.QuestieSource = function() return source end
        ui.Client.MapPosition = function() return {x = .5, y = .5} end
        env.C_Map = {GetBestMapForUnit = function() return 1411 end}
        ui.QuestLocation.GetDistanceMetric = function() return nil end
        local notices, hints, pages = {}, {}, {}
        ui.Notice = function(text) notices[#notices + 1] = text end
        ui.Hint = function(kind, text) hints[#hints + 1] = {kind, text} end
        ui.ShowReport = function(key, _, build) pages[key] = ui.Report.Text(build()) return pages[key] end
        ui.Client.Level = function() return 12 end
        local S = {settings = {voiceNavigation = true}, insights = {}, eligibleQuests = {}}
        local now = 0
        local F = {SessionTime = function() return now end, ScheduleRefresh = function() end,
            SpeakText = function(text) spoken[#spoken + 1] = text end}
        ui.NavigatorCompanion.Install(S, F)
        -- Nearest innkeeper of the own faction (12 is Alliance only).
        local best, yards = F.FindPlace("nearest inn")
        equal(best.id, 11) near(yards, 20)
        equal(S.temporaryDetour.mapID, 1411) near(S.temporaryDetour.x, .52)
        equal(notices[#notices], L.FindGoing:format(L.Find_innkeeper, "Inn 11", 20))
        -- Unknown word: the page.
        F.FindPlace("zzz")
        assert(pages.find:find(L.Find_mailbox, 1, true), pages.find)
        -- Events: chapters, records, death, level-up and the race.
        F.StartCompanion()
        local frame = F.CompanionFrame()
        local function Fire(...) frame.scripts.OnEvent(frame, ...) end
        Fire("PLAYER_ENTERING_WORLD")
        for id = 1, 3 do now = id * 100 Fire("QUEST_ACCEPTED", 1, id) now = now + 30 + id Fire("QUEST_TURNED_IN", id) end
        local character = env.ForeverQuestNavigatorCharacterDB
        equal(character.chapters.current.quests, 3) equal(character.records.quickest.value, 31)
        equal(character.records.streak.value, 3)
        Fire("PLAYER_DEAD")
        equal(character.chapters.current.deaths, 1)
        zone, clock = "Barrens", 4000
        Fire("ZONE_CHANGED_NEW_AREA")
        equal(#character.chapters.list, 1)
        local found
        for _, hint in ipairs(hints) do if hint[1] == "chapters" then found = hint[2] end end
        equal(found, L.ChapterClosed:format(1, "Durotar", ui.Splits.Clock(3000), 3, 12, 12))
        -- The perHour record (a chapter of 50 min with 3 quests): the first value is stored, not told.
        equal(character.records.perHour.value, 3.6)
        -- Pages.
        F.ShowChapters() assert(pages.chapters:find(L.ChapterTitle:format(1, "Durotar"), 1, true), pages.chapters)
        F.ShowRecords() assert(pages.records:find(L.RecordStreakValue:format(3), 1, true), pages.records)
        -- Guild race: off by default, nothing is sent.
        Fire("PLAYER_LOGIN") equal(#sent, 0)
        Fire("CHAT_MSG_ADDON", "FQNR", "R1|14|900|ROGUE", "GUILD", "Other-Realm")
        equal(next(env.ForeverQuestNavigatorDB.guildRace or {}), nil)
        F.ShowGuildRace() assert(pages.guildrace:find(L.RaceOff, 1, true), pages.guildrace)
        S.settings.guildRace = true
        Fire("PLAYER_LOGIN") equal(sent[1][2], "R1|12|0|MAGE") equal(sent[1][3], "GUILD")
        env.ForeverQuestNavigatorDB.levelSplits = {[13] = {seconds = 1200}}
        Fire("CHAT_MSG_ADDON", "FQNR", "R1|14|900|ROGUE", "GUILD", "Other-Realm")
        equal(env.ForeverQuestNavigatorDB.guildRace.Other.level, 14)
        equal(hints[#hints][2], L.RaceFaster:format("Other", 14, ui.Splits.Clock(900), ui.Splits.Clock(1200)))
        Fire("CHAT_MSG_ADDON", "FQNR", "R1|15|900|ROGUE", "WHISPER", "Other-Realm") -- only the guild channel counts
        equal(env.ForeverQuestNavigatorDB.guildRace.Other.level, 14)
        Fire("CHAT_MSG_ADDON", "FQNR", "R1|99|1|ROGUE", "GUILD", "Bad") -- invalid: ignored
        equal(env.ForeverQuestNavigatorDB.guildRace.Bad, nil)
        F.ShowGuildRace() assert(pages.guildrace:find("Other", 1, true), pages.guildrace)
        -- Level-up: the level time goes out 3 seconds later.
        character.levelLog = {entries = {{level = 12, seconds = 1500}}}
        Fire("PLAYER_LEVEL_UP", 13) now = now + 5 F.CompanionTick()
        equal(sent[#sent][2], "R1|13|1500|MAGE")
        -- Voice: "quest done" once, when a quest turns ready.
        S.eligibleQuests = {{id = 5, title = "Wolves", readyToTurnIn = false}}
        now = now + 2 F.CompanionTick()
        S.eligibleQuests[1].readyToTurnIn = true
        now = now + 2 F.CompanionTick()
        now = now + 2 F.CompanionTick()
        equal(#spoken, 1) equal(spoken[1], L.VoiceQuestDone:format("Wolves"))
        -- Careful mode: a much higher hostile target.
        equal(F.CompanionStatus(), nil)
        S.settings.carefulMode = true
        env.UnitLevel = function() return 16 end env.UnitCanAttack = function() return true end env.UnitClassification = function() return "normal" end
        ui.Client.Value = function(fn, unit) return fn(unit) end
        ui.Client.Flag = function(fn, a, b) return fn(a, b) end
        ui.Client.Text = function(fn, unit) return fn(unit) end
        equal(F.CompanionStatus(), L.CarefulTarget:format(16))
        -- Pre-flight: a worn item.
        env.GetInventoryItemDurability = function(slot) if slot == 5 then return 10, 100 end end
        equal(F.PreflightLine(), L.PreflightLine:format(L.Preflight_repair:format(10)))
        -- Class quests and dungeon quests lead to the quest givers.
        S.atlasRunner = {zones = {{id = 1581, name = "Deadmines", dungeon = true, minLevel = 17, maxLevel = 21,
            logList = {{id = 7, title = "Red Silk"}}, available = {{id = 8, title = "Collecting"}}, entrance = {mapID = 1436, x = .42, y = .71}}}}
        local went
        F.QuestGiver = function(id) return {name = "Giver " .. id} end
        F.GoToQuest = function(id) went = id end
        ui.ZoneAtlas.QuestKind = function(_, id) return (id == 21 or id == 22) and "class" or nil end
        ui.LogTools.ClassQuests = function() return {{id = 22, title = "Call of Fire", level = 10, zone = {name = "Durotar"}}} end
        S.eligibleQuests = {{id = 21, title = "Class quest"}}
        F.ShowClassQuests()
        assert(pages.classquests:find("Class quest", 1, true) and pages.classquests:find("Call of Fire", 1, true), pages.classquests)
        assert(pages.classquests:find("Giver 22", 1, true), pages.classquests)
        F.ShowDungeonQuests()
        assert(pages.dungeonquests:find("Deadmines", 1, true) and pages.dungeonquests:find("Red Silk", 1, true), pages.dungeonquests)
        assert(pages.dungeonquests:find("Giver 8", 1, true), pages.dungeonquests)
        equal(went, nil)
        -- Today: the page builds with all its rows.
        F.ShowToday()
        assert(pages.today:find(L.TodayNow, 1, true), pages.today)
        assert(pages.today:find(L.PreflightLine:format(L.Preflight_repair:format(10)), 1, true), pages.today)
    end)

end
