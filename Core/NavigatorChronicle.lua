local _, addon = ...
local L = addon.L
-- Planning and the story of a character: the city visit, the level goal, quest items in
-- the bank, time left and drop rates, group quests and turn-in readiness, guild knowledge,
-- the route of an earlier character (ghost), the journal, chain chapters and zone mastery.
-- Installed by Core/Bootstrap.lua with the shared state S and functions F.
addon.NavigatorChronicle = {}

function addon.NavigatorChronicle.Install(S, F)
    local flight = S.flight
    local state = {told = {}, queue = {}, fight = nil, cache = {}}
    local Duration = function(seconds) return addon.LevelLog.Duration(seconds) end
    local function Now() return F.SessionTime() end
    local function Clock() return GetServerTime and GetServerTime() or 0 end

    local function Character()
        local character = ForeverQuestNavigatorCharacterDB
        if type(character) ~= "table" then return nil end
        for _, key in ipairs({"zoneTime", "bank", "seenZones"}) do
            if type(character[key]) ~= "table" then character[key] = {} end
        end
        if type(character.journal) ~= "table" then character.journal = addon.Journal.New() end
        return character
    end
    local function Account(key)
        local db = ForeverQuestNavigatorDB
        if type(db) ~= "table" then return nil end
        if type(db[key]) ~= "table" then db[key] = {} end
        return db[key]
    end
    local function Me()
        local name = UnitName and UnitName("player") or "?"
        local realm = GetRealmName and GetRealmName() or ""
        local class
        if UnitClass then class = select(2, UnitClass("player")) end
        return {key = name .. "-" .. realm, name = name, class = class, faction = UnitFactionGroup and UnitFactionGroup("player")}
    end
    local function Record()
        local alts, me = Account("alts"), Me()
        if not alts then return nil, me end
        local record = alts[me.key]
        if type(record) ~= "table" then record = {quests = {}} alts[me.key] = record end
        record.name, record.class, record.faction = me.name, me.class, me.faction
        return record, me
    end
    local function Zone()
        local mapID = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
        return mapID and F.ZoneOf and F.ZoneOf(mapID) or mapID
    end
    local function ZoneName(zone)
        local info = zone and C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(zone)
        return info and info.name or ""
    end
    local function Journal(kind, args)
        local character = Character()
        if character and S.settings.journal ~= false then addon.Journal.Add(character.journal, kind, Clock(), args) end
    end
    local function Objectives(questID)
        local goals = C_QuestLog and C_QuestLog.GetQuestObjectives and C_QuestLog.GetQuestObjectives(questID)
        return type(goals) == "table" and goals or {}
    end
    local function ItemName(goal)
        local text = type(goal.text) == "string" and goal.text or ""
        return text:match("^(.-):%s*%d+%s*/%s*%d+") or text:match("^%d+%s*/%s*%d+%s+(.+)$")
    end
    local function Source() return addon.ZoneAtlas.QuestieSource(C_QuestLog) end
    -- Health may be a secret value on newer clients: only plain numbers are used.
    local function Plain(value)
        if type(value) ~= "number" or (issecretvalue and issecretvalue(value)) then return nil end
        return value
    end

    ---------------------------------------------------------------------------------------
    -- Pace and drops.
    local function Drops() return Account("drops") or {} end
    function F.ChronicleProgress(questID, index)
        S.insights.pace = S.insights.pace or {}
        addon.Pace.Progress(S.insights.pace, questID, index, Now())
        local goal = Objectives(questID)[index]
        if goal and goal.type == "item" then addon.Pace.Item(Drops(), questID .. ":" .. index) end
    end
    addon.OnQuestMobKilled = function()
        local quest = S.combatQuestID or (S.shownQuests and S.shownQuests[1] and S.shownQuests[1].id)
        if not quest then return end
        for index, goal in ipairs(Objectives(quest)) do
            if goal.type == "item" and not goal.finished then addon.Pace.Kill(Drops(), quest .. ":" .. index) end
        end
    end
    local function Left(questID)
        local list = {}
        for index, goal in ipairs(Objectives(questID)) do
            list[#list + 1] = {index = index, have = goal.numFulfilled, need = goal.numRequired, finished = goal.finished}
        end
        return addon.Pace.Left(S.insights.pace or {}, questID, list)
    end
    -- Quests nearly done (known pace) for the ranking; cached 5 seconds.
    function F.PaceLeftAll()
        if S.settings.paceHints == false then return nil end
        local cache = state.cache
        if cache.paceAt and Now() - cache.paceAt < 5 then return cache.pace end
        local result
        for _, quest in ipairs(S.eligibleQuests or {}) do
            if S.insights.pace and not quest.readyToTurnIn then
                local seconds = Left(quest.id)
                if seconds then result = result or {} result[quest.id] = seconds end
            end
        end
        cache.paceAt, cache.pace = Now(), result
        return result
    end

    ---------------------------------------------------------------------------------------
    -- Chain chapter (Questie) of a quest, cached.
    local function ChapterOf(questID)
        if state.cache.chapters == nil then state.cache.chapters = {} end
        local cached = state.cache.chapters[questID]
        if cached ~= nil then return cached or nil end
        local source = Source()
        if not source then return nil end
        local ok, chapter = pcall(addon.Chapter.Of, source.field, questID)
        state.cache.chapters[questID] = ok and chapter or false
        return ok and chapter or nil
    end

    -- Extra navigator lines: time left, drop rate, chain chapter, who is ready to turn in.
    function F.ChronicleStatus(active, working)
        if not active or flight.active then return nil end
        local lines, settings = {}, S.settings
        if settings.paceHints ~= false and not active.readyToTurnIn then
            local seconds = Left(active.id)
            local parts = {}
            if seconds and seconds >= 60 then parts[#parts + 1] = L.PaceLeft:format(math.floor(seconds / 60 + .5)) end
            for index, goal in ipairs(Objectives(active.id)) do
                if goal.type == "item" and not goal.finished then
                    local oneIn = addon.Pace.OneIn(Drops(), active.id .. ":" .. index)
                    if oneIn and oneIn > 1 then parts[#parts + 1] = L.PaceDrop:format(oneIn) break end
                end
            end
            if #parts > 0 then lines[#lines + 1] = table.concat(parts, " · ") end
        end
        if settings.chainChapters ~= false and not working then
            local chapter = ChapterOf(active.id)
            if chapter then lines[#lines + 1] = L.ChainChapter:format(chapter.index, chapter.total, chapter.name or "") end
        end
        if settings.groupReady ~= false and addon.GroupSync.Showing(settings) then
            local ready = addon.Readiness.Check(active.id, addon.GroupSync.peers)
            if ready then
                local parts = {}
                if #ready.ready > 0 then parts[#parts + 1] = L.ReadyDone:format(table.concat(ready.ready, ", ")) end
                for _, entry in ipairs(ready.missing) do parts[#parts + 1] = L.ReadyMissing:format(entry.name, entry.left) end
                lines[#lines + 1] = L.ReadyLine:format(table.concat(parts, ", "))
            end
        end
        return #lines > 0 and table.concat(lines, "\n") or nil
    end

    ---------------------------------------------------------------------------------------
    -- Bank: what is stored, and quest items waiting there.
    local function ScanBank()
        local character = Character()
        if not character then return end
        local counts = {}
        local container = C_Container
        local numSlots = container and container.GetContainerNumSlots or GetContainerNumSlots
        local itemInfo = container and container.GetContainerItemInfo or GetContainerItemInfo
        if not (numSlots and itemInfo) then return end
        local bags = {BANK_CONTAINER or -1}
        local first = (NUM_BAG_SLOTS or 4) + 1
        for bag = first, first + (NUM_BANKBAGSLOTS or 6) - 1 do bags[#bags + 1] = bag end
        for _, bag in ipairs(bags) do
            local okSlots, slots = pcall(numSlots, bag)
            for slot = 1, okSlots and type(slots) == "number" and slots or 0 do
                local ok, info, count, _, _, _, _, _, _, _, itemID = pcall(itemInfo, bag, slot)
                if ok and type(info) == "table" then count, itemID = info.stackCount, info.itemID end
                local name = ok and itemID and GetItemInfo and GetItemInfo(itemID)
                if name and type(count) == "number" then counts[name] = (counts[name] or 0) + count end
            end
        end
        character.bank, character.bankAt = counts, Clock()
    end
    local function BankNeeds()
        local character = Character()
        if not character or S.settings.bankItems == false then return {} end
        local goals = {}
        for _, quest in ipairs(S.eligibleQuests or {}) do
            if not quest.readyToTurnIn then
                for _, goal in ipairs(Objectives(quest.id)) do
                    if goal.type == "item" and not goal.finished then
                        goals[#goals + 1] = {quest = quest.title, name = ItemName(goal), have = goal.numFulfilled, need = goal.numRequired}
                    end
                end
            end
        end
        return addon.Errands.BankNeeds(goals, character.bank)
    end

    ---------------------------------------------------------------------------------------
    -- City visit.
    local function Professions()
        local list = {}
        if not (GetNumSkillLines and GetSkillLineInfo) then return list end
        local section
        local okCount, count = pcall(GetNumSkillLines)
        for index = 1, okCount and type(count) == "number" and math.min(count, 60) or 0 do
            local ok, name, header, _, rank, _, _, maxRank = pcall(GetSkillLineInfo, index)
            if ok and header then section = name
            elseif ok and name and (section == TRADE_SKILLS or section == SECONDARY_SKILLS) then
                list[#list + 1] = {name = name, rank = rank, max = maxRank}
            end
        end
        return list
    end
    local function Durability()
        if not GetInventoryItemDurability then return nil end
        local lowest
        for slot = 1, 18 do
            local ok, current, maximum = pcall(GetInventoryItemDurability, slot)
            if ok and type(current) == "number" and type(maximum) == "number" and maximum > 0 then
                local percent = current / maximum * 100
                lowest = math.min(lowest or 100, percent)
            end
        end
        return lowest
    end
    local function CityErrands(cityZone)
        local character = Character() or {}
        local turnIns = {}
        for _, quest in ipairs(S.eligibleQuests or {}) do
            local destination = quest.readyToTurnIn and F.GetQuestDestination and F.GetQuestDestination(quest.id)
            if destination and destination.zoneID == cityZone then
                local measured = S.questMeasurements and S.questMeasurements[quest.id]
                turnIns[#turnIns + 1] = {title = quest.title, yards = measured and measured.yards}
            end
        end
        return addon.Errands.City({level = addon.Client.Level(), trainedLevel = character.trainedLevel, turnIns = turnIns,
            durability = Durability(), bank = BankNeeds(), professions = Professions()})
    end
    local function ErrandText(entry)
        if entry.kind == "turnIn" then return L.Errand_turnIn:format(entry.name or "") end
        if entry.kind == "profession" then return L.Errand_profession:format(entry.name or "") end
        if entry.kind == "bank" then return L.Errand_bank:format(entry.count or 0, entry.name or "") end
        return L["Errand_" .. entry.kind]
    end
    local function CityNotice(cityZone, onTheWay)
        if S.settings.cityVisit == false then return end
        local errands = CityErrands(cityZone)
        if #errands == 0 then return end
        local names = {}
        for _, entry in ipairs(errands) do names[#names + 1] = ErrandText(entry) end
        addon.Hint("cityVisit", (onTheWay and L.CityOnTheWay or L.CityVisit):format(ZoneName(cityZone), table.concat(names, ", ")))
    end
    function F.ShowCityVisit()
        local zone = Zone()
        local facts = F.ZoneFactsOf and F.ZoneFactsOf(zone)
        local lines = {}
        for index, entry in ipairs(CityErrands(zone)) do lines[#lines + 1] = ("%d. %s"):format(index, ErrandText(entry)) end
        if #lines == 0 then lines[1] = L.CityNothing end
        addon.ShowTextWindow("city", table.concat(lines, "\n"), L.CityTitle:format(facts and facts.city and ZoneName(zone) or L.CityAny), L.CityHint)
    end

    ---------------------------------------------------------------------------------------
    -- Level goal: "/fqn goal 25 60".
    function F.LevelGoal(text)
        local target, minutes = (text or ""):match("^%s*(%d+)%s*(%d*)")
        target, minutes = tonumber(target), tonumber(minutes)
        local level = addon.Client.Level()
        if not (target and level) or target <= level or target > 60 then print("FQN | " .. L.LevelGoalUsage) return end
        local summary = S.session and S.session.Summary and S.session:Summary(Now())
        local rate = summary and summary.xpPerHour
        if not rate then
            local history = ForeverQuestNavigatorCharacterDB and ForeverQuestNavigatorCharacterDB.sessionHistory
            local sum, count = 0, 0
            for _, entry in ipairs(type(history) == "table" and history or {}) do
                if type(entry.xpPerHour) == "number" then sum, count = sum + entry.xpPerHour, count + 1 end
            end
            rate = count > 0 and sum / count or nil
        end
        local needed = addon.ZoneFacts.XPBetween(level, addon.Client.XP(), target)
        local result = addon.Errands.Goal({xpNeeded = needed, xpPerHour = rate, rested = GetXPExhaustion and GetXPExhaustion() or 0, minutes = minutes})
        local verdict = result.verdict
        if verdict == "unknown" and result.minutes then
            print("FQN | " .. L.LevelGoalEstimate:format(target, Duration(result.minutes * 60)))
        elseif verdict == "unknown" then
            print("FQN | " .. L.LevelGoalUnknown:format(target, needed))
        else
            print("FQN | " .. L["LevelGoal_" .. verdict]:format(target, Duration(result.minutes * 60), minutes or 0))
        end
        if minutes and verdict ~= "no" and F.TimeTour then F.TimeTour(tostring(minutes)) end
        return result
    end

    ---------------------------------------------------------------------------------------
    -- Hard alone: a group search text for elite and group quests while you are solo.
    local function CheckHardAlone(active)
        -- Opt-in, and never for a quest that is only waiting to be turned in.
        if S.settings.hardAloneHint ~= true or not active or active.readyToTurnIn or state.told["hard:" .. active.id] then return end
        local size = GetNumGroupMembers and GetNumGroupMembers() or 0
        if not addon.Errands.HardAlone(active, addon.Client.Level(), math.max(1, size)) then return end
        state.told["hard:" .. active.id] = true
        local done, total = 0, 0
        for _, goal in ipairs(Objectives(active.id)) do total = total + 1 if goal.finished then done = done + 1 end end
        local search = addon.Comfort.GroupSearchText(active, done, total)
        addon.Ask("hardAloneHint", L.HardAloneTitle, L.HardAloneText:format(active.title or L.QuestNumber:format(active.id)), L.HardAloneCopy,
            function() addon.ShowTextWindow("groupSearch", search, L.HardAloneTitle, L.HardAloneCopyHint) end)
    end

    ---------------------------------------------------------------------------------------
    -- Guild knowledge (opt-in): learned spawn spots and respawn times.
    local function Queue(text)
        if not text or S.settings.guildKnowledge ~= true or not (IsInGuild and IsInGuild()) then return end
        if #state.queue < 10 then state.queue[#state.queue + 1] = text end
    end
    function F.GuildShareSpawn(questID, index, point)
        if point and point.mapID then Queue(addon.GuildKnowledge.EncodeSpawn(questID, index, point)) end
    end
    addon.OnRespawnLearned = function(name, seconds) Queue(addon.GuildKnowledge.EncodeRespawn(name, seconds)) end
    local function SendQueued(now)
        if #state.queue == 0 or (state.sentAt and now - state.sentAt < addon.GuildKnowledge.INTERVAL) then return end
        if InCombatLockdown and InCombatLockdown() then return end
        local text = table.remove(state.queue, 1)
        state.sentAt = now
        if C_ChatInfo and C_ChatInfo.SendAddonMessage then pcall(C_ChatInfo.SendAddonMessage, addon.GuildKnowledge.PREFIX, text, "GUILD") end
    end
    local function ReceiveGuild(message, sender)
        if S.settings.guildKnowledge ~= true then return end
        local me = UnitName and UnitName("player")
        if type(sender) ~= "string" or sender == me or sender:match("^([^%-]+)") == me then return end
        local entry = addon.GuildKnowledge.Decode(message)
        if not entry then return end
        if entry.kind == "spawn" then
            local db = ForeverQuestNavigatorDB
            local store = type(db) == "table" and db.spawns
            if type(store) == "table" and type(store.quests) == "table" then
                addon.SpawnMemory.Record(store, entry.questID, entry.index, entry.point, Clock())
            end
        else
            local learned = Account("respawn")
            if learned and learned[entry.name] == nil then learned[entry.name] = entry.seconds end
        end
    end

    ---------------------------------------------------------------------------------------
    -- Earlier characters: ghost comparison and their order as a hint.
    function F.AltOrder()
        if S.settings.altRoute == false then return nil end
        local cache = state.cache
        if cache.altAt and Now() - cache.altAt < 30 then return cache.alt end
        local inLog = {}
        for _, quest in ipairs(S.eligibleQuests or {}) do inLog[quest.id] = true end
        local _, me = Record()
        cache.altAt, cache.alt = Now(), addon.Ghost.Order(Account("alts"), me, inLog)
        return cache.alt
    end
    local function TurnedIn(questID)
        if F.StageEvent then F.StageEvent("turnIn", questID) end
        local character = Character()
        local record, me = Record()
        local zone = Zone()
        if not (character and record and questID) then return end
        local zoneSeconds = zone and character.zoneTime[zone] or 0
        addon.Ghost.Add(record, questID, zone, zoneSeconds)
        if S.settings.altRoute ~= false then
            local ghost = addon.Ghost.Compare(Account("alts"), me, questID, zoneSeconds)
            if ghost and ghost.seconds ~= 0 then
                local minutes = math.floor(math.abs(ghost.seconds) / 60 + .5)
                addon.Hint("altRoute", (ghost.seconds < 0 and L.GhostFaster or L.GhostSlower):format(ghost.name, minutes))
            end
            local inLog = {}
            for _, quest in ipairs(S.eligibleQuests or {}) do inLog[quest.id] = quest end
            local nextID, name = addon.Ghost.Next(Account("alts"), me, questID, inLog)
            if nextID and inLog[nextID] then addon.Hint("altRoute", L.AltNext:format(name, inLog[nextID].title or L.QuestNumber:format(nextID))) end
            state.cache.altAt = nil
        end
        local chapter = ChapterOf(questID)
        if chapter and chapter.index == chapter.total then Journal("chain", {name = chapter.name, steps = chapter.total}) end
    end
    function F.ShowAltRoute()
        local _, me = Record()
        local source = Source()
        local zone = Zone()
        local lines = {}
        for key, record in pairs(Account("alts") or {}) do
            if key ~= me.key and record.faction == me.faction then
                local steps = {}
                for _, entry in ipairs(record.quests or {}) do
                    if entry.zone == zone and #steps < 25 then
                        local title = source and source.field(entry.id, "name") or L.QuestNumber:format(entry.id)
                        steps[#steps + 1] = ("  %d. %s"):format(#steps + 1, title)
                    end
                end
                if #steps > 0 then lines[#lines + 1] = L.AltRouteOf:format(record.name or key) lines[#lines + 1] = table.concat(steps, "\n") end
            end
        end
        if #lines == 0 then lines[1] = L.AltRouteNone end
        addon.ShowTextWindow("altRoute", table.concat(lines, "\n"), L.AltRouteTitle:format(ZoneName(zone)), L.AltRouteHint)
    end

    ---------------------------------------------------------------------------------------
    -- Zone mastery (from the zone atlas, Core/NavigatorPlanning.lua).
    function F.ZoneMastered(zone)
        local character = Character()
        local record, me = Record()
        if not (character and record and zone) or S.settings.zoneMastery == false then return end
        local seconds = zone.mapID and character.zoneTime[zone.mapID] or 0
        local quests = 0
        for _, entry in ipairs(record.quests or {}) do if entry.zone == zone.mapID then quests = quests + 1 end end
        local best = seconds > 0 and addon.Mastery.Best(Account("zoneBests") or {}, zone.id or zone.mapID, seconds, me.name)
        Journal("master", {zone = zone.name, quests = quests, seconds = seconds, best = best or nil})
        addon.Hint("zoneMastery", L.ZoneMaster:format(zone.name, quests, Duration(seconds)) .. (best and (" " .. L.ZoneBest) or ""), "success")
    end

    ---------------------------------------------------------------------------------------
    -- Journal page.
    function F.JournalText()
        local character = Character()
        if not character then return "" end
        local journal = character.journal
        local stats = journal.stats or {}
        local lines = {}
        if stats.fastest then lines[#lines + 1] = L.JournalFastest:format(stats.fastest.level, Duration(stats.fastest.seconds)) end
        if stats.longest then lines[#lines + 1] = L.JournalLongest:format(stats.longest.name or "", stats.longest.steps) end
        lines[#lines + 1] = L.JournalCounts:format(stats.mastered or 0, stats.close or 0, stats.deaths or 0)
        lines[#lines + 1] = ""
        -- By day: zone, quests, levels and deaths.
        local days = character.milestones and character.milestones.days
        local byDay = addon.JournalDays.Lines(journal.events, function(at) return type(days) == "table" and days[addon.Milestones.Day(at)] or nil end,
            function(at) return date and date("%d.%m.", at) or "" end, 7)
        for _, line in ipairs(byDay) do lines[#lines + 1] = line end
        if #byDay > 0 then lines[#lines + 1] = "" end
        local events = journal.events or {}
        for index = #events, math.max(1, #events - 80), -1 do
            local event = events[index]
            local args = event.args or {}
            local text
            if event.kind == "level" then text = L.Journal_level:format(args.level or 0, args.zone or "", Duration(args.seconds or 0))
            elseif event.kind == "zone" then text = L.Journal_zone:format(args.zone or "")
            elseif event.kind == "master" then text = L.Journal_master:format(args.zone or "", args.quests or 0, Duration(args.seconds or 0))
            elseif event.kind == "chain" then text = L.Journal_chain:format(args.name or "", args.steps or 0)
            elseif event.kind == "close" then text = L.Journal_close:format(args.zone or "", args.percent or 0)
            elseif event.kind == "death" then text = L.Journal_death:format(args.zone or "", args.level or 0)
            elseif event.kind == "challenge" then text = L.Journal_challenge:format(args.text or "") end
            if text then
                local when = date and event.at and event.at > 0 and date("%d.%m. %H:%M", event.at) or ""
                lines[#lines + 1] = when ~= "" and (when .. "  " .. text) or text
            end
        end
        if #events == 0 then lines[#lines + 1] = L.JournalEmpty end
        return table.concat(lines, "\n")
    end
    function F.ShowJournal()
        local name = UnitName and UnitName("player") or ""
        addon.ShowTextWindow("journal", F.JournalText(), L.JournalTitle:format(name), L.JournalHint)
    end
    function F.ChronicleDeath()
        if F.StageEvent then F.StageEvent("death") end
        if state.fight then state.fight.dead = true end
        Journal("death", {zone = ZoneName(Zone()), level = addon.Client.Level()})
    end

    ---------------------------------------------------------------------------------------
    -- Settings as text.
    local function SettingKeys()
        local keys = {}
        for key, value in pairs(S.settings) do
            local kind = type(value)
            if (kind == "boolean" or kind == "number" or kind == "string") and not key:find("[XY]$") and not key:lower():find("point")
                and not key:lower():find("position") and not key:find("DefaultOn") and key ~= "hadSettings" then
                keys[#keys + 1] = key
            end
        end
        return keys
    end
    function F.ExportSettings()
        addon.ShowTextWindow("settingsExport", addon.SettingsCode.Export(S.settings, SettingKeys()), L.ExportTitle, L.ExportHint)
    end
    function F.ImportSettings()
        addon.ShowTextWindow("settingsImport", "", L.ImportTitle, L.ImportHint, {label = L.ImportApply, run = function(text)
            local values = addon.SettingsCode.Import(text, SettingKeys(), S.settings)
            if not values then addon.Notice(L.ImportFailed, "warning") return end
            local count = 0
            for key, value in pairs(values) do if S.settings[key] ~= value then S.settings[key] = value count = count + 1 end end
            addon.Notice(L.ImportDone:format(count))
        end})
    end

    ---------------------------------------------------------------------------------------
    -- Every 5 seconds from the navigator's motion updates.
    function F.ChronicleUpdate(active)
        local now = Now()
        if state.at and now - state.at < 5 then return end
        local step = state.at and math.min(10, now - state.at) or 0
        state.at = now
        local character = Character()
        if not character then return end
        character.played = (character.played or 0) + step
        local zone = Zone()
        if zone and not flight.active then character.zoneTime[zone] = (character.zoneTime[zone] or 0) + step end
        SendQueued(now)
        if flight.active or (IsInInstance and IsInInstance()) or (InCombatLockdown and InCombatLockdown()) then return end
        if active and active.id ~= state.activeID then state.activeID = active.id CheckHardAlone(active) end
        -- Quest items waiting in the bank: one notice per item and quest.
        if not state.bankAt or now - state.bankAt >= 60 then
            state.bankAt = now
            for _, entry in ipairs(BankNeeds()) do
                local key = "bank:" .. (entry.quest or "") .. ":" .. entry.name
                if not state.told[key] then state.told[key] = true addon.Hint("bankItems", L.BankHas:format(entry.count, entry.name, entry.quest or "")) end
            end
        end
        -- On the way to a capital: what to do there.
        local destination = active and F.GetQuestDestination and F.GetQuestDestination(active.id)
        local facts = destination and destination.zoneID and destination.zoneID ~= zone and F.ZoneFactsOf and F.ZoneFactsOf(destination.zoneID)
        if facts and facts.city then
            local key = "way:" .. destination.zoneID
            if not state.told[key] or now - state.told[key] > 1800 then state.told[key] = now CityNotice(destination.zoneID, true) end
        end
    end

    local function ZoneChanged()
        local character = Character()
        local zone = Zone()
        if not (character and zone) then return end
        if not character.seenZones[zone] then
            character.seenZones[zone] = true
            Journal("zone", {zone = ZoneName(zone)})
            if F.StageEvent then F.StageEvent("zone") end
        end
        local facts = F.ZoneFactsOf and F.ZoneFactsOf(zone)
        local key = "city:" .. zone
        if facts and facts.city and (not state.told[key] or Now() - state.told[key] > 1200) then
            state.told[key] = Now()
            CityNotice(zone, false)
        end
    end

    -- Shared with the stage (Core/NavigatorStage.lua).
    F.ChronicleLeft, F.ChronicleJournal = Left, Journal
    function F.ChronicleErrands(zone) return CityErrands(zone), ErrandText end
    -- Open item objectives of the log: {{quest, name, have, need}}.
    function F.ChronicleItemNeeds()
        local goals = {}
        for _, quest in ipairs(S.eligibleQuests or {}) do
            for _, goal in ipairs(Objectives(quest.id)) do
                if goal.type == "item" then
                    goals[#goals + 1] = {quest = quest.title, name = ItemName(goal), have = goal.numFulfilled, need = goal.numRequired}
                end
            end
        end
        return goals
    end

    -- Started at ADDON_LOADED (Core/Bootstrap.lua), not while the file loads.
    function F.StartChronicle()
    local events = not state.events and CreateFrame and CreateFrame("Frame")
    state.events = state.events or events
    if events and events.RegisterEvent then
        for _, event in ipairs({"QUEST_TURNED_IN", "PLAYER_LEVEL_UP", "BANKFRAME_OPENED", "TRAINER_SHOW", "PLAYER_REGEN_DISABLED",
            "PLAYER_REGEN_ENABLED", "UNIT_HEALTH", "ZONE_CHANGED_NEW_AREA", "CHAT_MSG_ADDON"}) do
            -- An event this client does not know must not stop the start (it raises an error).
            pcall(events.RegisterEvent, events, event)
        end
        events:SetScript("OnEvent", addon.ErrorLog.Wrap("chronicle", function(_, event, a, b, c, d)
            if event == "QUEST_TURNED_IN" then TurnedIn(a)
            elseif event == "PLAYER_LEVEL_UP" then
                local character = Character()
                if character then
                    local played = character.played or 0
                    Journal("level", {level = a, zone = ZoneName(Zone()), seconds = character.levelPlayed and played - character.levelPlayed or nil})
                    character.levelPlayed = played
                end
            elseif event == "BANKFRAME_OPENED" then ScanBank()
            elseif event == "TRAINER_SHOW" then
                local profession = IsTradeskillTrainer and IsTradeskillTrainer()
                local character = Character()
                if character and not profession then character.trainedLevel = addon.Client.Level() end
            elseif event == "PLAYER_REGEN_DISABLED" then
                state.fight = {lowest = UnitHealth and Plain(UnitHealth("player")), maximum = UnitHealthMax and Plain(UnitHealthMax("player"))}
            elseif event == "UNIT_HEALTH" and a == "player" and state.fight and UnitHealth then
                local health = Plain(UnitHealth("player"))
                if health and (not state.fight.lowest or health < state.fight.lowest) then state.fight.lowest = health end
            elseif event == "PLAYER_REGEN_ENABLED" and state.fight then
                local fight = state.fight
                state.fight = nil
                if addon.Journal.CloseCall(fight.lowest, fight.maximum, fight.dead or (UnitIsDeadOrGhost and UnitIsDeadOrGhost("player"))) then
                    Journal("close", {zone = ZoneName(Zone()), percent = math.floor(fight.lowest / fight.maximum * 100 + .5)})
                end
            elseif event == "ZONE_CHANGED_NEW_AREA" then ZoneChanged()
            elseif event == "CHAT_MSG_ADDON" and a == addon.GuildKnowledge.PREFIX and c == "GUILD" then ReceiveGuild(b, d)
            end
        end))
    end
    end
end
