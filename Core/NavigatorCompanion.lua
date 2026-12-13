local _, addon = ...
local L = addon.L
-- Companion features (logic in Core/Companion.lua): "where is ...?" to the nearest
-- innkeeper, flight master, mailbox and more, class quests and dungeons as pages that lead to
-- the quest givers, the check before a flight, the careful mode, the Today page, chapters of
-- your journey, personal records and the guild race (opt-in).
-- Installed by Core/Bootstrap.lua with the shared state S and functions F.
addon.NavigatorCompanion = {}

function addon.NavigatorCompanion.Install(S, F)
    local state = {told = {}, accepted = {}, ready = {}, careful = {}}
    local function On(key) return S.settings[key] ~= false end
    local function Now() return F.SessionTime() end
    local function Clock() return GetServerTime and GetServerTime() or nil end
    local function Character()
        local character = ForeverQuestNavigatorCharacterDB
        return type(character) == "table" and character or nil
    end
    local function Store(key)
        local character = Character()
        if not character then return nil end
        if type(character[key]) ~= "table" then character[key] = {} end
        return character[key]
    end
    local function Account(key)
        local db = ForeverQuestNavigatorDB
        if type(db) ~= "table" then return nil end
        if type(db[key]) ~= "table" then db[key] = {} end
        return db[key]
    end
    local function Source() return addon.ZoneAtlas.QuestieSource(C_QuestLog) end
    local function PlayerPoint()
        local mapID = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
        local own = mapID and addon.Client.MapPosition(mapID)
        return own and {mapID = mapID, x = own.x, y = own.y} or nil
    end
    local function SetDetour(point, name)
        local detour = addon.TemporaryDetour.New(point.mapID, point.x, point.y, name)
        if detour then S.temporaryDetour, S.detourMeasurement = detour, nil if F.ScheduleRefresh then F.ScheduleRefresh() end end
        return detour ~= nil
    end
    local function Zones() return S.atlasRunner and S.atlasRunner.zones or nil end
    local function Duration(seconds) return addon.Splits.Clock(seconds) end

    ---------------------------------------------------------------------------------------
    -- "Where is ...?": the nearest service of a kind from Questie's townsfolk lists.
    local function Label(key) return L["Find_" .. key] end
    local function Friendly(source, id)
        local ok, friendly = pcall(source.npc, id, "friendlyToFaction")
        if not ok or type(friendly) ~= "string" or friendly == "" then return true end
        local faction = UnitFactionGroup and UnitFactionGroup("player")
        local letter = faction == "Horde" and "H" or (faction == "Alliance" and "A" or nil)
        return not letter or friendly:find(letter, 1, true) ~= nil
    end
    function F.FindCandidates(kind)
        local source = Source()
        if not (source and source.townsfolk) then return nil end
        local ok, ids
        if kind.vendor then ok, ids = pcall(source.vendors or function() end, kind.vendor)
        else ok, ids = pcall(source.townsfolk, kind.questie) end
        if not ok or type(ids) ~= "table" then return {} end
        local list, maps = {}, {}
        local function MapOf(area)
            if maps[area] == nil then
                local okMap, mapID = pcall(source.uiMap, area)
                maps[area] = okMap and mapID or false
            end
            return maps[area] or nil
        end
        for index, id in ipairs(ids) do
            if index > 600 or #list > 3000 then break end
            if kind.object or Friendly(source, id) then
                local fine, spawns
                if kind.object then fine, spawns = pcall(source.object or function() end, id, "spawns")
                else fine, spawns = pcall(source.npc, id, "spawns") end
                for area, points in pairs(fine and type(spawns) == "table" and spawns or {}) do
                    local mapID = type(area) == "number" and MapOf(area)
                    for _, point in ipairs(mapID and type(points) == "table" and points or {}) do
                        if type(point) == "table" and type(point[1]) == "number" and type(point[2]) == "number" and point[1] > 0 then
                            list[#list + 1] = {id = id, point = {mapID = mapID, x = point[1] / 100, y = point[2] / 100}}
                        end
                    end
                end
            end
        end
        return list
    end
    function F.FindPlace(text)
        text = (text or ""):gsub("^%s*nearest%s*", "")
        local kind = addon.Find.Match(text, Label)
        if not kind then F.ShowFind() return nil end
        local candidates = F.FindCandidates(kind)
        if not candidates then addon.Notice(L.FindNoQuestie, "warning") return nil end
        local here = PlayerPoint()
        local metric = here and addon.QuestLocation.GetDistanceMetric(C_Map, here)
        local best, yards = addon.Find.Nearest(candidates, here, metric and function(a, b) return metric(a, b) end)
        if not best then addon.Notice(L.FindNone:format(Label(kind.key)), "warning") return nil end
        local name = Label(kind.key)
        if not kind.object then
            local source = Source()
            local ok, npc = pcall(source.npc, best.id, "name")
            if ok and type(npc) == "string" then name = npc end
        end
        SetDetour(best.point, name)
        addon.Notice(L.FindGoing:format(Label(kind.key), name, math.floor((yards or 0) + .5)), "success")
        return best, yards
    end
    function F.ShowFind()
        return addon.ShowReport("find", L.FindTitle, function()
            local blocks = {{kind = "text", text = L.FindHelp, muted = true}}
            if not Source() then blocks[#blocks + 1] = {kind = "text", text = L.FindNoQuestie} return {blocks = blocks} end
            for _, kind in ipairs(addon.Find.TYPES) do
                blocks[#blocks + 1] = {kind = "row", title = Label(kind.key), detail = "/fqn nearest " .. kind.words[1],
                    run = function() F.FindPlace(kind.words[1]) end, tooltip = L.FindRowHelp}
            end
            return {blocks = blocks}
        end)
    end

    ---------------------------------------------------------------------------------------
    -- Class quests and dungeons as pages.
    function F.ShowClassQuests()
        return addon.ShowReport("classquests", L.ClassQuestsTitle, function()
            local blocks = {{kind = "text", text = L.ClassQuestsHelp, muted = true}}
            local source, zones = Source(), Zones()
            if not (source and zones) then blocks[#blocks + 1] = {kind = "text", text = L.AtlasWaiting or L.FindNoQuestie} return {blocks = blocks} end
            local function Kind(id) return addon.ZoneAtlas.QuestKind(source, id) end
            local inLog = {}
            for _, quest in ipairs(S.eligibleQuests or {}) do if Kind(quest.id) == "class" then inLog[#inLog + 1] = quest end end
            if #inLog > 0 then
                blocks[#blocks + 1] = {kind = "section", text = L.ClassQuestsInLog, count = #inLog}
                for _, quest in ipairs(inLog) do
                    blocks[#blocks + 1] = {kind = "row", title = quest.title or L.QuestNumber:format(quest.id), chip = L.AttuneInLog, chipRole = "accent",
                        run = function() F.GoToQuest(quest.id) end, tooltip = L.AttuneSelectHelp}
                end
            end
            local list = addon.LogTools.ClassQuests(zones, Kind, addon.Client.Level(), 30)
            blocks[#blocks + 1] = {kind = "section", text = L.ClassQuestsOpen, count = #list}
            for _, entry in ipairs(list) do
                local giver = F.QuestGiver and F.QuestGiver(entry.id)
                blocks[#blocks + 1] = {kind = "row", title = entry.title or L.QuestNumber:format(entry.id),
                    detail = (giver and giver.name and (giver.name .. " · ") or "") .. (entry.zone and entry.zone.name or ""),
                    chip = entry.level and L.SplitsLevel:format(entry.level) or nil, icon = "Interface\\GossipFrame\\AvailableQuestIcon",
                    run = function() F.GoToQuest(entry.id) end, tooltip = L.AttuneGoHelp}
            end
            if #list == 0 then blocks[#blocks + 1] = {kind = "text", text = L.ClassQuestsNone} end
            return {blocks = blocks}
        end)
    end
    local function DungeonText(zone)
        local names = {}
        for _, quest in ipairs(zone.logList or {}) do names[#names + 1] = quest.title or tostring(quest.id) end
        return L.DungeonChat:format(zone.name, table.concat(names, ", "))
    end
    -- Quests per dungeon (the atlas' dungeon filter is F.ShowDungeons in NavigatorPlanning).
    function F.ShowDungeonQuests()
        return addon.ShowReport("dungeonquests", L.DungeonsTitle, function()
            local blocks = {{kind = "text", text = L.DungeonsHelp, muted = true}}
            local source, zones = Source(), Zones()
            if not (source and zones) then blocks[#blocks + 1] = {kind = "text", text = L.AtlasWaiting or L.FindNoQuestie} return {blocks = blocks} end
            local level = addon.Client.Level() or 0
            local members = {}
            for _, entry in ipairs(F.DungeonPrep and F.DungeonPrep() or {}) do members[entry.zone.id] = entry.members end
            local shown, actions = 0, {}
            local list = {}
            for _, zone in ipairs(zones) do
                local fits = zone.minLevel and zone.minLevel <= level + 6 and (zone.maxLevel or zone.minLevel) >= level - 3
                if zone.dungeon and (#(zone.logList or {}) > 0 or (fits and #(zone.available or {}) > 0)) then list[#list + 1] = zone end
            end
            table.sort(list, function(a, b)
                if #a.logList ~= #b.logList then return #a.logList > #b.logList end
                return (a.minLevel or 99) < (b.minLevel or 99)
            end)
            for _, zone in ipairs(list) do
                if shown >= 8 then break end
                shown = shown + 1
                local range = zone.minLevel and (zone.maxLevel and zone.maxLevel ~= zone.minLevel and ("%d–%d"):format(zone.minLevel, zone.maxLevel) or tostring(zone.minLevel)) or "?"
                blocks[#blocks + 1] = {kind = "section", text = zone.name, count = L.DungeonLevels:format(range)}
                for _, quest in ipairs(zone.logList or {}) do
                    blocks[#blocks + 1] = {kind = "row", title = quest.title or L.QuestNumber:format(quest.id), chip = L.AttuneInLog, chipRole = "accent",
                        run = function() F.GoToQuest(quest.id) end, tooltip = L.AttuneSelectHelp}
                end
                for index, quest in ipairs(zone.available or {}) do
                    if index > 6 then break end
                    local giver = F.QuestGiver and F.QuestGiver(quest.id)
                    blocks[#blocks + 1] = {kind = "row", title = quest.title or L.QuestNumber:format(quest.id), detail = giver and giver.name or nil,
                        chip = L.DungeonPickup, icon = "Interface\\GossipFrame\\AvailableQuestIcon",
                        run = function() F.GoToQuest(quest.id) end, tooltip = L.AttuneGoHelp}
                end
                local group = {}
                for _, member in ipairs(members[zone.id] or {}) do group[#group + 1] = member.name .. " " .. member.count end
                if #group > 0 then blocks[#blocks + 1] = {kind = "text", text = L.DungeonGroup:format(table.concat(group, ", ")), muted = true} end
                local door = zone.entrance or (source.entrance and select(2, pcall(source.entrance, zone.id)))
                local buttons = {}
                if type(door) == "table" and door.mapID then
                    buttons[#buttons + 1] = {label = L.DungeonEntrance, run = function()
                        SetDetour(door, zone.name) addon.Notice(L.DungeonGoing:format(zone.name), "success")
                    end}
                end
                if #(zone.logList or {}) > 0 and SendChatMessage and IsInGroup and IsInGroup() then
                    buttons[#buttons + 1] = {label = L.DungeonPost, run = function() SendChatMessage(DungeonText(zone), "PARTY") end}
                end
                if #buttons > 0 then blocks[#blocks + 1] = {kind = "buttons", buttons = buttons} end
            end
            if shown == 0 then blocks[#blocks + 1] = {kind = "text", text = L.DungeonsNone} end
            return {blocks = blocks, actions = actions}
        end)
    end

    ---------------------------------------------------------------------------------------
    -- Before a flight: bags, gear, hearthstone.
    local function Durability()
        if not GetInventoryItemDurability then return nil end
        local lowest
        for slot = 1, 18 do
            local ok, current, maximum = pcall(GetInventoryItemDurability, slot)
            if ok and type(current) == "number" and type(maximum) == "number" and maximum > 0 then lowest = math.min(lowest or 1, current / maximum) end
        end
        return lowest
    end
    local function HearthCooldown()
        local cooldown = (C_Container and C_Container.GetItemCooldown) or GetItemCooldown
        if not cooldown then return nil end
        local ok, start, duration = pcall(cooldown, 6948)
        if not (ok and type(start) == "number" and type(duration) == "number" and start > 0 and GetTime) then return 0 end
        return math.max(0, start + duration - GetTime())
    end
    function F.PreflightIssues()
        local free = addon.BagCheck and F.BagAPI and addon.BagCheck.Free(F.BagAPI()) or nil
        return addon.Preflight.Check({free = free, durability = Durability(), hearthCooldown = HearthCooldown()})
    end
    local function IssueText(issue) return L["Preflight_" .. issue.kind]:format(issue.value) end
    function F.PreflightLine()
        local parts = {}
        for _, issue in ipairs(F.PreflightIssues()) do parts[#parts + 1] = IssueText(issue) end
        return #parts > 0 and L.PreflightLine:format(table.concat(parts, ", ")) or nil
    end
    local function Preflight()
        if not On("preflight") then return end
        local line = F.PreflightLine()
        if line then addon.Hint("preflight", line, "warning") end
    end

    ---------------------------------------------------------------------------------------
    -- Careful mode: an elite or a much higher target, an elite or group quest chosen.
    function F.CarefulLine()
        if S.settings.carefulMode ~= true then return nil end
        local level = addon.Client.Level()
        local target = addon.Client.Value(UnitLevel, "target")
        local hostile = addon.Client.Flag(UnitCanAttack, "player", "target") == true
        local class = addon.Client.Text(UnitClassification, "target")
        if hostile and level and ((target and (target < 0 or target >= level + 3)) or class == "elite" or class == "worldboss" or class == "rareelite") then
            return L.CarefulTarget:format(target and target > 0 and target or "??")
        end
        local quest = S.shownQuests and S.shownQuests[1]
        if quest and (quest.elite or quest.group) and not quest.readyToTurnIn and not state.careful[quest.id] then
            state.careful[quest.id] = true
            addon.Hint("carefulMode", L.CarefulQuest:format(quest.title or "?"), "warning")
        end
        return nil
    end

    ---------------------------------------------------------------------------------------
    -- Chapters and records.
    local function Zone() return GetRealZoneText and GetRealZoneText() or nil end
    local function EnterZone()
        local store, zone = Store("chapters"), Zone()
        if not (store and zone and zone ~= "") then return end
        local closed = addon.Chapters.Enter(store, zone, addon.Client.Level(), Clock() or 0)
        if closed and On("chapters") then
            addon.Hint("chapters", L.ChapterClosed:format(closed.number, closed.zone, Duration(closed.seconds), closed.quests,
                closed.from or 0, closed.to or 0), "success")
            if closed.seconds >= 1800 and closed.quests > 0 then
                local perHour = math.floor(closed.quests / closed.seconds * 3600 * 10 + .5) / 10
                if addon.Records.Offer(Store("records"), "perHour", perHour, Clock()) and On("records") then
                    addon.Hint("records", L.RecordPerHour:format(perHour), "success")
                end
            end
        end
    end
    local function TurnedIn(questID)
        local store = Store("chapters")
        if store then
            if not store.current then addon.Chapters.Start(store, Zone() or "?", addon.Client.Level(), Clock() or 0) end
            addon.Chapters.Count(store, "quest", addon.Client.Level())
        end
        local records = Store("records")
        if not records then return end
        local started = questID and state.accepted[questID]
        if started then
            local seconds = Now() - started
            state.accepted[questID] = nil
            if seconds >= 20 and addon.Records.Offer(records, "quickest", seconds, Clock()) and On("records") then
                addon.Hint("records", L.RecordQuickest:format(Duration(seconds)), "success")
            end
        end
        state.streak = (state.streak or 0) + 1
        if addon.Records.Offer(records, "streak", state.streak, Clock()) and On("records") and not state.streakTold then
            state.streakTold = true
            addon.Hint("records", L.RecordStreak:format(state.streak), "success")
        end
    end
    local function Died()
        state.streak, state.streakTold = 0, nil
        local store = Store("chapters")
        if store then addon.Chapters.Count(store, "death") end
    end
    function F.ShowChapters()
        return addon.ShowReport("chapters", L.ChaptersTitle, function()
            local store = Store("chapters") or {}
            local blocks = {{kind = "text", text = L.ChaptersHelp, muted = true}}
            local current = store.current
            if current then
                blocks[#blocks + 1] = {kind = "section", text = L.ChapterNow}
                blocks[#blocks + 1] = {kind = "row", title = current.zone, detail = L.ChapterDetail:format(Duration((Clock() or current.start) - current.start),
                    current.quests, current.from or 0, current.to or 0), chip = L.GuideNow, chipRole = "accent"}
            end
            local list = store.list or {}
            if #list > 0 then blocks[#blocks + 1] = {kind = "section", text = L.ChaptersDone, count = #list} end
            local longest = 0
            for _, chapter in ipairs(list) do longest = math.max(longest, chapter.seconds or 0) end
            for index = #list, 1, -1 do
                local chapter = list[index]
                blocks[#blocks + 1] = {kind = "row", title = L.ChapterTitle:format(chapter.number or index, chapter.zone),
                    detail = L.ChapterDetail:format(Duration(chapter.seconds or 0), chapter.quests or 0, chapter.from or 0, chapter.to or 0),
                    chip = (chapter.deaths or 0) > 0 and L.ChapterDeaths:format(chapter.deaths) or nil, chipRole = "warning",
                    fraction = longest > 0 and (chapter.seconds or 0) / longest or nil}
            end
            if not current and #list == 0 then blocks[#blocks + 1] = {kind = "text", text = L.ChaptersNone} end
            return {blocks = blocks}
        end)
    end
    function F.ShowRecords()
        return addon.ShowReport("records", L.RecordsTitle, function()
            local store = Store("records") or {}
            local blocks = {{kind = "text", text = L.RecordsHelp, muted = true}}
            local function Row(kind, value)
                local entry = store[kind]
                local when = entry and entry.at and date and date("%d.%m.%Y", entry.at) or nil
                blocks[#blocks + 1] = {kind = "row", title = L["Record_" .. kind], detail = when, chip = entry and value(entry.value) or "–",
                    chipRole = entry and "success" or "muted"}
            end
            Row("quickest", function(value) return Duration(value) end)
            Row("perHour", function(value) return L.RecordPerHourValue:format(value) end)
            Row("streak", function(value) return L.RecordStreakValue:format(value) end)
            blocks[#blocks + 1] = {kind = "text", text = L.RecordsStreakNow:format(state.streak or 0), muted = true}
            return {blocks = blocks}
        end)
    end

    ---------------------------------------------------------------------------------------
    -- Guild race (opt-in): your level-ups to FQN users of your guild and a board.
    local function Class()
        if not UnitClass then return nil end
        local _, class = UnitClass("player") -- not "UnitClass and UnitClass()": "and" keeps only the first value
        return class
    end
    local function SendRace(level, seconds)
        if S.settings.guildRace ~= true or not (IsInGuild and IsInGuild()) or not (C_ChatInfo and C_ChatInfo.SendAddonMessage) then return false end
        return pcall(C_ChatInfo.SendAddonMessage, addon.GuildRace.PREFIX, addon.GuildRace.Encode(level, seconds or 0, Class()), "GUILD")
    end
    local function ReceiveRace(text, sender)
        if S.settings.guildRace ~= true then return end
        local entry = addon.GuildRace.Decode(text)
        local name = Ambiguate and type(sender) == "string" and Ambiguate(sender, "none") or sender
        local me = UnitName and UnitName("player")
        if not (entry and type(name) == "string") or name == me then return end
        local store = Account("guildRace")
        if not store then return end
        local old = store[name]
        store[name] = {level = entry.level, seconds = entry.seconds > 0 and entry.seconds or (old and old.level == entry.level and old.seconds) or 0,
            class = entry.class, at = Clock()}
        if entry.seconds > 0 and (not old or old.level < entry.level) then
            local best = Account("levelSplits") and Account("levelSplits")[entry.level - 1]
            local faster = type(best) == "table" and type(best.seconds) == "number" and entry.seconds < best.seconds
            addon.Hint("guildRace", (faster and L.RaceFaster or L.RaceLevel):format(name, entry.level, Duration(entry.seconds),
                faster and Duration(best.seconds) or nil), faster and "success" or nil)
        end
    end
    function F.ShowGuildRace()
        return addon.ShowReport("guildrace", L.RaceTitle, function()
            local blocks = {{kind = "text", text = L.RaceHelp, muted = true}}
            if S.settings.guildRace ~= true then
                blocks[#blocks + 1] = {kind = "text", text = L.RaceOff}
                return {blocks = blocks, actions = {{label = L.RaceSwitchOn, run = function()
                    F.SetSettingValue("guildRace", true) SendRace(addon.Client.Level() or 1, 0) F.ShowGuildRace()
                end}}}
            end
            local list = addon.GuildRace.Board(Account("guildRace"))
            local me = UnitName and UnitName("player")
            local top = list[1] and list[1].level or 1
            local mine = addon.Client.Level() or 1
            table.insert(list, 1, {name = me or "?", level = mine, me = true})
            table.sort(list, function(a, b) if a.level ~= b.level then return a.level > b.level end return (a.me and 0 or 1) < (b.me and 0 or 1) end)
            for index, entry in ipairs(list) do
                blocks[#blocks + 1] = {kind = "row", title = ("%d. %s"):format(index, entry.name),
                    detail = entry.seconds and entry.seconds > 0 and L.RaceLast:format(Duration(entry.seconds)) or nil,
                    chip = L.SplitsLevel:format(entry.level), chipRole = entry.me and "accent" or "muted",
                    fraction = math.min(1, entry.level / math.max(top, mine, 1))}
            end
            if #list == 1 then blocks[#blocks + 1] = {kind = "text", text = L.RaceEmpty, muted = true} end
            return {blocks = blocks}
        end)
    end
    -- Settings change through the game's Options control when there is one.
    function F.SetSettingValue(key, value)
        for _, entry in ipairs(addon.SettingsController and addon.SettingsController.catalog or {}) do
            if entry.key == key and entry.control and entry.control.SetValue then entry.control:SetValue(value) return end
        end
        S.settings[key] = value
    end

    ---------------------------------------------------------------------------------------
    -- Today: one page with what matters now; every row opens its page.
    function F.ShowToday()
        return addon.ShowReport("today", L.TodayTitle, function()
            local level, xp, maximum, rested = addon.Client.Level(), addon.Client.XP(), addon.Client.XPMax(), addon.Client.Rested()
            local known = level and xp and maximum and maximum > 0
            local hub = addon.UI.ToolHub
            local goal = hub and hub.options and hub.options.goal and hub.options.goal()
            local records = Store("records") or {}
            local blocks = {{kind = "tiles", tiles = {
                {L.PaceTileLevel, known and L.LevelProgress:format(level, math.floor(xp / maximum * 100)) or "–"},
                {L.PaceTileRested, known and rested and rested > 0 and ("%d %%"):format(math.floor(rested / maximum * 100)) or "–"},
                {L.TodayTileStreak, tostring(state.streak or 0)},
                {L.TodayTileRecord, records.quickest and Duration(records.quickest.value) or "–"}}}}
            local function Row(text, page, role, chip)
                if not text or text == "" then return end
                blocks[#blocks + 1] = {kind = "row", title = text, chip = chip, chipRole = role,
                    run = page and function() if hub then hub.Open(page) end end or nil, tooltip = page and L.TodayOpen or nil}
            end
            blocks[#blocks + 1] = {kind = "section", text = L.TodayNow}
            Row(goal, nil, "accent")
            Row(F.PaceLine and F.PaceLine(), "pace")
            Row(F.SplitShort and F.SplitShort(), "splits")
            Row(F.PreflightLine(), nil, "warning", L.TodayCheck)
            Row(F.AttuneLine and F.AttuneLine(), "attune")
            Row(F.EndgameLine and F.EndgameLine(), "pace")
            Row(F.GoldLine and F.GoldLine(), "pace")
            local leftovers = F.LeftoverNames and F.LeftoverNames() or {}
            if #leftovers > 0 then Row(L.LeftoverItems:format(table.concat(leftovers, ", ")), nil, "muted") end
            blocks[#blocks + 1] = {kind = "section", text = L.TodayMore}
            local zones = Zones()
            if zones and Source() then
                local count = #addon.LogTools.ClassQuests(zones, function(id) return addon.ZoneAtlas.QuestKind(Source(), id) end, level, 30)
                if count > 0 then Row(L.TodayClassQuests:format(count), "classquests") end
            end
            local dungeons = 0
            for _, entry in ipairs(F.DungeonPrep and F.DungeonPrep() or {}) do if entry.mine > 0 then dungeons = dungeons + 1 end end
            if dungeons > 0 then Row(L.TodayDungeons:format(dungeons), "dungeonquests") end
            local chapters = Store("chapters")
            if chapters and chapters.current then
                Row(L.TodayChapter:format(#(chapters.list or {}) + 1, chapters.current.zone, chapters.current.quests), "chapters")
            end
            Row(F.TrendLine and F.TrendLine(), "trend")
            return {live = true, blocks = blocks, actions = {{label = L.FindTitle, run = function() F.ShowFind() end},
                {label = L.HubPace, run = function() if hub then hub.Open("pace") end end}}}
        end)
    end

    ---------------------------------------------------------------------------------------
    -- Spoken "quest done" with the voice navigation.
    local function ReadyCheck()
        for _, quest in ipairs(S.eligibleQuests or {}) do
            if quest.readyToTurnIn and state.ready[quest.id] == false and S.settings.voiceNavigation == true and F.SpeakText then
                F.SpeakText(L.VoiceQuestDone:format(quest.title or ""))
            end
            state.ready[quest.id] = quest.readyToTurnIn == true
        end
    end

    function F.CompanionStatus()
        return F.CarefulLine()
    end
    function F.CompanionTick()
        local now = Now()
        if state.tickAt and now - state.tickAt < 1 then return end
        state.tickAt = now
        ReadyCheck()
        if state.raceDue and now >= state.raceDue.at then
            local due = state.raceDue
            state.raceDue = nil
            local seconds
            local character = Character()
            for _, entry in ipairs(character and type(character.levelLog) == "table" and character.levelLog.entries or {}) do
                if entry.level == due.level - 1 and type(entry.seconds) == "number" then seconds = entry.seconds end
            end
            SendRace(due.level, seconds)
        end
    end
    function F.CompanionFrame() return state.events end
    function F.StartCompanion()
        if state.events or not CreateFrame then return end
        local events = CreateFrame("Frame")
        state.events = events
        for _, event in ipairs({"PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA", "QUEST_ACCEPTED", "QUEST_TURNED_IN",
            "PLAYER_DEAD", "PLAYER_LEVEL_UP", "TAXIMAP_OPENED", "CHAT_MSG_ADDON"}) do
            pcall(events.RegisterEvent, events, event)
        end
        if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then pcall(C_ChatInfo.RegisterAddonMessagePrefix, addon.GuildRace.PREFIX) end
        events:SetScript("OnEvent", addon.ErrorLog.Wrap("companion", function(_, event, a, b, c, d)
            if event == "ZONE_CHANGED_NEW_AREA" or event == "PLAYER_ENTERING_WORLD" then EnterZone()
            elseif event == "QUEST_ACCEPTED" then
                -- Classic: (logIndex, questID); newer clients: (questID).
                local id = type(b) == "number" and b or a
                if type(id) == "number" then state.accepted[id] = Now() end
            elseif event == "QUEST_TURNED_IN" then TurnedIn(a)
            elseif event == "PLAYER_DEAD" then Died()
            elseif event == "PLAYER_LEVEL_UP" then
                local store = Store("chapters")
                if store then addon.Chapters.Count(store, "level", a) end
                if type(a) == "number" then state.raceDue = {level = a, at = Now() + 3} end
            elseif event == "TAXIMAP_OPENED" then Preflight()
            elseif event == "PLAYER_LOGIN" then SendRace(addon.Client.Level() or 1, 0)
            elseif event == "CHAT_MSG_ADDON" and a == addon.GuildRace.PREFIX and c == "GUILD" then ReceiveRace(b, d) end
        end))
    end
end
