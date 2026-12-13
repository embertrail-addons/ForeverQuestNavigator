local _, addon = ...
local L = addon.L
-- Comfort hints of the navigator (helpers in Core/Comfort.lua): arrival time, bag space,
-- leftover quest items, hearthstone at inns, today's forecast, group mates nearby.
-- Installed by Core/Bootstrap.lua with the shared navigator state S and functions F.
addon.NavigatorComfort = {}

function addon.NavigatorComfort.Install(S, F)
    local Comfort = addon.Comfort

    -- Seconds to walk `yards` with the learned pace (mount speed while mounted).
    function F.ArrivalSeconds(yards)
        if S.settings and S.settings.showArrivalTime == false then return end
        return Comfort.Seconds(yards, S.valueModel and S.valueModel.speed, addon.Client.Speed())
    end
    addon.ArrivalSeconds = F.ArrivalSeconds

    -- Group mates on the shown quest: synced FQN members first, then the client's own check.
    local function Units()
        local units = {}
        if IsInRaid and IsInRaid() then
            for index = 1, (GetNumGroupMembers and GetNumGroupMembers() or 0) do
                local unit = "raid" .. index
                if addon.Client.Flag(UnitIsUnit, unit, "player") ~= true then units[#units + 1] = unit end
            end
        elseif IsInGroup and IsInGroup() then
            for index = 1, 4 do units[#units + 1] = "party" .. index end
        end
        return units
    end
    function F.MatesNote(quest)
        if not (quest and IsInGroup and IsInGroup() and UnitName and UnitExists) then return end
        local playerMap = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
        local own = playerMap and addon.Client.MapPosition(playerMap)
        -- Plain map-size distance: moving positions must not fill the marker world cache.
        local width, height
        if own and C_Map.GetMapWorldSize then width, height = C_Map.GetMapWorldSize(playerMap) end
        local Number = Comfort.Number
        local sized = own ~= nil and not (issecretvalue and issecretvalue(own)) and Number(own.x) and Number(own.y)
            and Number(width) and Number(height) and width > 0 and height > 0
        local mates = Comfort.Mates({
            units = Units(),
            name = function(unit) return addon.Client.Flag(UnitExists, unit) == true and addon.Client.Text(UnitName, unit) or nil end,
            onQuest = function(unit, questID)
                local name = addon.Client.Text(UnitName, unit)
                local peer = name and addon.GroupSync.peers[name]
                for _, entry in ipairs(peer and peer.state.quests or {}) do if entry.id == questID then return true end end
                if not (C_QuestLog and C_QuestLog.IsUnitOnQuest) then return end
                local fine, value = pcall(C_QuestLog.IsUnitOnQuest, unit, questID)
                if fine and type(value) == "boolean" and not (issecretvalue and issecretvalue(value)) then return value end
            end,
            distance = function(unit)
                local position = sized and addon.Client.MapPosition(playerMap, unit)
                if not position then return end
                local x, y = position.x, position.y
                if x == 0 and y == 0 then return end
                return math.sqrt(((x - own.x) * width) ^ 2 + ((y - own.y) * height) ^ 2)
            end,
        }, quest.id, 3)
        return Comfort.DescribeMates(mates)
    end

    -- /fqn check: FQN's own features after an update.
    function F.RunFeatureCheck()
        local Client, version = addon.Client, F.AddonVersion()
        local mapID = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
        local key = GetBindingKey and GetBindingKey("CLICK ForeverQuestNavigatorSmartAction:LeftButton")
        local zones = S.atlasRunner and S.atlasRunner.zones
        local speed = S.valueModel and Client.Number(S.valueModel.speed)
        local text = addon.SelfTest.Features({version = version, questie = addon.QuestieIntegration.IsReady() == true,
            zones = zones and #zones or nil, mapLayer = addon.AtlasMapLayer ~= nil and addon.AtlasMapLayer.driver ~= nil,
            smartKey = key, speed = speed and math.floor(speed + .5) or nil,
            level = Client.Level() ~= nil, xp = Client.XP() ~= nil, facing = Client.Facing() ~= nil,
            position = mapID ~= nil and Client.MapPosition(mapID) ~= nil,
            errors = addon.ErrorLog.CountFor(version), groupSync = S.settings.groupSync == true,
            foreverIDs = addon.QuestieIntegration.IsReady() and addon.ZoneAtlas.QuestieSource(C_QuestLog) and addon.ZoneAtlas.resolvedFacts or nil})
        addon.ShowTextWindow("featurecheck", text, L.CheckTitle, L.CheckHelp)
        return text
    end

    -- Reputation rewards of a quest from Questie and faction names from the client.
    local function RepRewards(questID)
        local source = addon.ZoneAtlas.QuestieSource(C_QuestLog)
        local ok, rewards = pcall(function() return source and source.field(questID, "reputationReward") end)
        return ok and type(rewards) == "table" and rewards or nil
    end
    -- What the client knows about the factions: by ID (GetFactionInfoByID) or from the visible
    -- reputation list (collapsed headers hide their children; then the built-in names help).
    local function FactionList()
        local byID, byName = {}, {}
        if not (GetNumFactions and GetFactionInfo) then return byID, byName end
        local watchedName = GetWatchedFactionInfo and addon.Client.Text(GetWatchedFactionInfo)
        for index = 1, GetNumFactions() or 0 do
            local ok, name, _, rank, _, _, value, _, _, header, _, hasRep, _, _, factionID = pcall(GetFactionInfo, index)
            if ok and type(name) == "string" and (not header or hasRep) and type(value) == "number" then
                local info = {name = name, rank = rank, value = value, watched = name == watchedName}
                byName[name] = info
                if type(factionID) == "number" then byID[factionID] = info end
            end
        end
        return byID, byName
    end
    local function Standing(id, byID, byName)
        if GetFactionInfoByID then
            local ok, name, _, rank, _, _, value = pcall(GetFactionInfoByID, id)
            if ok and type(name) == "string" and type(value) == "number" and type(rank) == "number" then
                local watchedName = GetWatchedFactionInfo and addon.Client.Text(GetWatchedFactionInfo)
                return {name = name, rank = rank, value = value, watched = name == watchedName}
            end
        end
        if byID and byID[id] then return byID[id] end
        local fallback = addon.FactionNames.Get(id, GetLocale and GetLocale())
        local alternative = addon.FactionNames[id] and addon.FactionNames[id][1]
        return byName and (byName[fallback or ""] or byName[alternative or ""]) or nil
    end
    local function FactionName(id)
        local known = Standing(id, FactionList())
        return known and known.name or addon.FactionNames.Get(id, GetLocale and GetLocale()) or nil
    end
    local RANKS = {"Hated", "Hostile", "Unfriendly", "Neutral", "Friendly", "Honored", "Revered", "Exalted"}
    local function RankName(rank) return _G["FACTION_STANDING_LABEL" .. tostring(rank)] or RANKS[rank] or tostring(rank) end
    function F.ReputationLine(questID)
        local list = Comfort.Reputation({{id = questID}}, RepRewards, FactionName)
        local parts = {}
        for _, entry in ipairs(list) do parts[#parts + 1] = ("+%d %s"):format(entry.value, entry.name) end
        return #parts > 0 and L.ReputationQuest:format(table.concat(parts, ", ")) or nil
    end
    function F.ShowReputation()
        return addon.ShowReport("reputation", L.ReputationTitle, function()
            local byID, byName = FactionList()
            local open = addon.RepQuests(S.atlasRunner and S.atlasRunner.zones, RepRewards, 3)
            local plan, exalted = addon.RepPlan.Build(S.eligibleQuests, RepRewards, open, function(id) return Standing(id, byID, byName) end)
            local function Name(entry)
                local names = {}
                for index, id in ipairs(entry.ids) do
                    local other = index == 1 and entry or entry.others[index - 1]
                    names[index] = other.name or addon.FactionNames.Get(id, GetLocale and GetLocale()) or L.RepUnknownFaction:format(id)
                end
                return table.concat(names, ", ")
            end
            local blocks = {{kind = "text", text = L.RepPlanHelp, muted = true}}
            local function QuestRow(quest, inLog)
                local giver = not inLog and F.QuestGiver and F.QuestGiver(quest.id)
                local detail = inLog and (quest.ready and L.RepInLogReady or L.RepInLog)
                    or ((giver and giver.name and (giver.name .. " · ") or "") .. (quest.zone or ""))
                blocks[#blocks + 1] = {kind = "row", title = quest.title or L.QuestNumber:format(quest.id), detail = detail,
                    chip = "+" .. quest.value, chipRole = "success", tooltip = L.AttuneGoHelp,
                    icon = inLog and (quest.ready and "Interface\\GossipFrame\\ActiveQuestIcon" or "Interface\\GossipFrame\\IncompleteQuestIcon")
                        or "Interface\\GossipFrame\\AvailableQuestIcon",
                    run = function() if F.GoToQuest then F.GoToQuest(quest.id) end end}
            end
            for index, entry in ipairs(plan) do
                if index > 6 then
                    blocks[#blocks + 1] = {kind = "text", text = L.RepMore:format(#plan - 6), muted = true}
                    break
                end
                local nextRank = RankName(entry.rank + 1)
                blocks[#blocks + 1] = {kind = "section", text = Name(entry)}
                blocks[#blocks + 1] = {kind = "row", title = RankName(entry.rank) .. (entry.watched and (" · " .. L.RepWatched) or ""),
                    detail = entry.unmet and L.RepUnmet or L.RepProgress:format(entry.current, entry.size, entry.toNext, nextRank),
                    fraction = entry.size > 0 and entry.current / entry.size or nil, chip = entry.logGain + entry.openGain > 0
                        and ("+" .. (entry.logGain + entry.openGain)) or nil, chipRole = "success"}
                if entry.logGain > 0 then
                    local reached = entry.reachLog > entry.rank
                    blocks[#blocks + 1] = {kind = "text", text = reached and L.RepLogReach:format(entry.logGain, RankName(entry.reachLog))
                        or L.RepLogShort:format(entry.logGain, entry.ceiling - entry.afterLog, nextRank)}
                end
                if entry.openGain > 0 then
                    local reached = entry.reachAll > entry.rank
                    blocks[#blocks + 1] = {kind = "text", text = reached and L.RepOpenReach:format(entry.openCount, entry.openGain, RankName(entry.reachAll))
                        or L.RepOpenShort:format(entry.openCount, entry.openGain, entry.ceiling - entry.afterAll, nextRank), muted = true}
                end
                for _, quest in ipairs(entry.logQuests) do QuestRow(quest, true) end
                for _, quest in ipairs(entry.openQuests) do QuestRow(quest, false) end
            end
            if #plan == 0 then blocks[#blocks + 1] = {kind = "text", text = L.ReputationNone} end
            if #exalted > 0 then
                local names = {}
                for _, entry in ipairs(exalted) do names[#names + 1] = Name(entry) end
                blocks[#blocks + 1] = {kind = "text", text = L.RepExaltedList:format(table.concat(names, ", ")), muted = true}
            end
            return {blocks = blocks}
        end)
    end

    -- Zone goal: finish one zone (per character), progress in the navigator footer.
    function F.ZoneGoalProgress()
        local character = ForeverQuestNavigatorCharacterDB
        return Comfort.ZoneGoal(character and character.zoneGoal, S.atlasRunner and S.atlasRunner.zones)
    end
    function F.ZoneGoalText() return Comfort.DescribeZoneGoal(F.ZoneGoalProgress()) end
    -- Sets the goal, or clears it when it is that zone already. zone = atlas zone.
    function F.ToggleZoneGoal(zone)
        local character = ForeverQuestNavigatorCharacterDB
        if not (character and zone) then return end
        if character.zoneGoal and character.zoneGoal.id == zone.id then
            character.zoneGoal = nil
            addon.Notice(L.ZoneGoalCleared)
        else
            character.zoneGoal = {id = zone.id, name = zone.name}
            addon.Notice(L.ZoneGoalSet:format(zone.name))
        end
        F.ScheduleRefresh()
    end
    function F.IsZoneGoal(zone)
        local character = ForeverQuestNavigatorCharacterDB
        return character ~= nil and character.zoneGoal ~= nil and zone ~= nil and character.zoneGoal.id == zone.id
    end
    -- /fqn zonegoal: the current zone; /fqn zonegoal off clears it.
    function F.ZoneGoalCommand(text)
        local character = ForeverQuestNavigatorCharacterDB
        if not character then return end
        if text and text:lower():match("^%s*off") then
            character.zoneGoal = nil addon.Notice(L.ZoneGoalCleared) F.ScheduleRefresh() return
        end
        local name = GetRealZoneText and GetRealZoneText()
        for _, zone in ipairs(S.atlasRunner and S.atlasRunner.zones or {}) do
            if zone.name == name and not zone.dungeon then
                if not F.IsZoneGoal(zone) then F.ToggleZoneGoal(zone) end
                return
            end
        end
        addon.Notice(L.ZoneGoalUnknown)
    end
    -- After each atlas build: a reached goal gets a card and is cleared.
    function F.CheckZoneGoal()
        local progress = F.ZoneGoalProgress()
        if progress and progress.reached then
            addon.Notice(L.ZoneGoalReached:format(progress.name), "success")
            ForeverQuestNavigatorCharacterDB.zoneGoal = nil
        end
    end

    -- Numbers for the dashboard row of "Next up": level, today, turn-ins, group, week.
    function F.DashboardFacts()
        local Client = addon.Client
        local facts = {level = Client.Level(), ready = 0, shared = 0}
        local xp, maximum = Client.XP(), Client.XPMax()
        if xp and maximum and maximum > 0 then facts.percent = math.floor(xp / maximum * 100) end
        local rested = Comfort.RestedShare(Client.Rested(), maximum)
        if rested and rested > 0 then facts.rested = math.floor(rested * 100 + .5) end
        local inLog = {}
        for _, quest in ipairs(S.eligibleQuests or {}) do
            inLog[quest.id] = true
            if quest.readyToTurnIn then facts.ready = facts.ready + 1 end
        end
        for id in pairs(addon.GroupSync.Showing(S.settings) and addon.GroupSync.Counts() or {}) do
            if inLog[id] then facts.shared = facts.shared + 1 end
        end
        local session = S.session
        if session and facts.level and xp and maximum then
            local data = session.data
            local known = data.completed - data.unknownRewards
            local character = ForeverQuestNavigatorCharacterDB
            facts.today = Comfort.Today(session:Summary(F.SessionTime()), character and character.sessionHistory,
                facts.level, xp, maximum, known > 0 and data.questXP / known or nil)
        end
        local character = ForeverQuestNavigatorCharacterDB
        local clock = GetServerTime and GetServerTime()
        facts.week = Comfort.Week(character and character.sessionHistory, character and character.milestones and character.milestones.days,
            addon.Milestones.Day(clock)).quests
        return facts
    end
    addon.DashboardFacts = F.DashboardFacts

    -- Today's forecast for the session page.
    function F.TodayText()
        local session = S.session
        if not (session and UnitLevel and UnitXP and UnitXPMax) then return end
        local data = session.data
        local known = data.completed - data.unknownRewards
        local average = known > 0 and data.questXP / known or nil
        local character = ForeverQuestNavigatorCharacterDB
        local forecast = Comfort.Today(session:Summary(F.SessionTime()), character and character.sessionHistory,
            addon.Client.Level(), addon.Client.XP(), addon.Client.XPMax(), average)
        return Comfort.DescribeToday(forecast)
    end
    addon.TodayForecastText = F.TodayText

    local function QuestTexts()
        local texts = {}
        for _, quest in ipairs(S.eligibleQuests or {}) do
            texts[#texts + 1] = quest.title
            for _, goal in ipairs(C_QuestLog.GetQuestObjectives and C_QuestLog.GetQuestObjectives(quest.id) or {}) do
                texts[#texts + 1] = goal.text
            end
        end
        return texts
    end

    -- Quest items in the bags that no quest of your log needs any more.
    function F.LeftoverNames()
        if not (S.eligibleQuests and GetItemInfoInstant and GetItemInfo) then return {} end
        local container = C_Container or {}
        local slots = container.GetContainerNumSlots or GetContainerNumSlots
        local info = container.GetContainerItemInfo
        if not (slots and info) then return {} end
        local items = {}
        for bag = 0, 4 do
            for slot = 1, (slots(bag) or 0) do
                local item = info(bag, slot)
                local id = type(item) == "table" and item.itemID
                if id then
                    local classID = select(6, GetItemInfoInstant(id))
                    if classID == 12 then
                        local quest = container.GetContainerItemQuestInfo and container.GetContainerItemQuestInfo(bag, slot)
                        items[#items + 1] = {name = GetItemInfo(id), quest = true,
                            starts = type(quest) == "table" and quest.questID or nil}
                    end
                end
            end
        end
        return Comfort.Leftovers(items, QuestTexts())
    end
    -- Quest items left in the bags after turn-ins (named once per session).
    function F.CheckLeftovers()
        if S.settings.leftoverItems == false then return end
        S.comfort.leftoverSeen = S.comfort.leftoverSeen or {}
        local fresh = {}
        for _, name in ipairs(F.LeftoverNames()) do
            if not S.comfort.leftoverSeen[name] then S.comfort.leftoverSeen[name] = true fresh[#fresh + 1] = name end
        end
        if #fresh > 0 then addon.Hint("leftoverItems", L.LeftoverItems:format(table.concat(fresh, ", "))) end
        return fresh
    end

    -- Bag space before collect quests, hearthstone at inns. At most every 10 seconds.
    function F.ComfortHints()
        local now = F.SessionTime()
        if (S.comfort.comfortAt or 0) > now or not S.settings then return end
        S.comfort.comfortAt = now + 10
        -- A few seconds after a turn-in the bags are settled: name leftover quest items.
        if S.comfort.leftoverDue and S.comfort.leftoverDue <= now then S.comfort.leftoverDue = nil F.CheckLeftovers() end
        local quest = S.shownQuests and S.shownQuests[1]
        if S.settings.bagWarning ~= false and quest and not quest.readyToTurnIn then
            local free = addon.BagCheck.Free(F.BagAPI())
            S.comfort.bagWarned = S.comfort.bagWarned or {}
            local text = Comfort.BagWarning(C_QuestLog.GetQuestObjectives and C_QuestLog.GetQuestObjectives(quest.id), free)
            if text and not S.comfort.bagWarned[quest.id] then addon.Hint("bagWarning", text, "warning") S.comfort.bagWarned[quest.id] = true
            elseif not text and free > 2 then S.comfort.bagWarned[quest.id] = nil end
        end
        if S.settings.hearthHint ~= false and IsResting and IsResting() and GetRealZoneText then
            local zoneName = GetRealZoneText()
            S.comfort.hearthZones = S.comfort.hearthZones or {}
            if zoneName and not S.comfort.hearthZones[zoneName] then
                local count
                for _, zone in ipairs(S.atlasRunner and S.atlasRunner.zones or {}) do
                    if zone.name == zoneName then count = zone.fitting + zone.inLog break end
                end
                local text = Comfort.HearthHint(zoneName, GetBindLocation and GetBindLocation(), true, count)
                if count then S.comfort.hearthZones[zoneName] = true end
                if text then addon.Hint("hearthHint", text) end
            end
        end
        -- Leaving a city or inn (resting ends): check food, drink and ammunition once.
        local resting = IsResting ~= nil and IsResting() == true
        if S.comfort.wasResting and not resting and S.settings.suppliesHint ~= false
            and not (IsInInstance and IsInInstance()) and not (UnitOnTaxi and UnitOnTaxi("player")) then
            local text = Comfort.Supplies(F.SupplyCounts())
            if text then addon.Hint("suppliesHint", text, "warning") end
        end
        S.comfort.wasResting = resting
        -- At an inn: logging out here keeps collecting rested XP (once per stay).
        if resting and S.settings.hearthHint ~= false and not S.comfort.innHinted then
            S.comfort.innHinted = true
            local text = Comfort.InnHint(addon.Client.Rested(), addon.Client.XPMax())
            if text then addon.Hint("hearthHint", text) end
        elseif not resting then S.comfort.innHinted = nil end
        F.TimerHints()
        F.EventQuestHints()
        if F.DungeonLevelCard then F.DungeonLevelCard() end
        -- Quest log just became full: name the quests you could most easily give up.
        local full = S.questCapacity and S.questCapacity.full == true
        if full and not S.comfort.logWasFull and S.settings.cleanupHint ~= false then
            local lines = Comfort.DescribeCleanup(F.CleanupList())
            if #lines > 0 then addon.Hint("cleanupHint", L.CleanupNotice:format(table.concat(lines, ", "))) end
        end
        S.comfort.logWasFull = full
        if F.LogHints then F.LogHints() end
        local character = ForeverQuestNavigatorCharacterDB
        if character then
            character.levelLog = character.levelLog or {}
            addon.LevelLog.Tick(character.levelLog, now)
        end
        -- Alt overview: refresh this character's line at most once a minute.
        if (S.comfort.characterAt or 0) <= now then S.comfort.characterAt = now + 60 F.RecordCharacter() end
        -- In a group with shared dungeon quests: point at the preparation once per group.
        local grouped = IsInGroup ~= nil and IsInGroup() == true
        if grouped and not S.comfort.dungeonPrepNoticed then
            for _, entry in ipairs(F.DungeonPrep()) do
                if #entry.members > 0 then
                    S.comfort.dungeonPrepNoticed = true
                    addon.Hint("dungeonPrep", L.DungeonPrepNotice:format(entry.zone.name))
                    break
                end
            end
        elseif not grouped then S.comfort.dungeonPrepNoticed = nil end
    end

    -- Dungeon preparation: dungeon quests of you and your group, and what can still be picked up.
    function F.DungeonPrep()
        local dungeons, mine = {}, {}
        for _, zone in ipairs(S.atlasRunner and S.atlasRunner.zones or {}) do
            if zone.dungeon then
                dungeons[#dungeons + 1] = zone
                for _, quest in ipairs(zone.logList or {}) do mine[#mine + 1] = quest.id end
            end
        end
        local members = {}
        for name, peer in pairs(addon.GroupSync.peers or {}) do
            local set = {}
            for _, quest in ipairs(peer.state.quests or {}) do set[quest.id] = true end
            members[name] = set
        end
        -- Members without FQN: the client can tell whether they have one of your dungeon quests.
        if C_QuestLog and C_QuestLog.IsUnitOnQuest and UnitName then
            for _, unit in ipairs(Units()) do
                local name = addon.Client.Flag(UnitExists, unit) == true and addon.Client.Text(UnitName, unit)
                if name and not members[name] then
                    local set
                    for _, id in ipairs(mine) do
                        local ok, value = pcall(C_QuestLog.IsUnitOnQuest, unit, id)
                        if ok and not addon.Client.Secret(value) and value == true then set = set or {} set[id] = true end
                    end
                    members[name] = set
                end
            end
        end
        return Comfort.DungeonPrep(dungeons, members)
    end

    -- Alt overview: this character's key facts in the account store (settings.characters).
    local function CharacterKey()
        local name = UnitName and UnitName("player")
        local realm = GetRealmName and GetRealmName()
        return name and (name .. "-" .. tostring(realm or "")) or nil
    end
    function F.RecordCharacter()
        local key = CharacterKey()
        if not (key and S.settings) then return end
        S.settings.characters = type(S.settings.characters) == "table" and S.settings.characters or {}
        local character = ForeverQuestNavigatorCharacterDB
        local goal = character and addon.DailyGoal.Current(character, addon.DailyGoal.Today(GetServerTime and GetServerTime()))
        S.settings.characters[key] = {name = UnitName("player"), class = UnitClass and UnitClass("player") or nil,
            level = addon.Client.Level(), zone = GetRealZoneText and GetRealZoneText() or nil,
            quests = S.eligibleQuests and #S.eligibleQuests or nil, hearth = GetBindLocation and GetBindLocation() or nil,
            goal = goal and goal.level or nil, updated = GetServerTime and GetServerTime() or nil}
    end
    function F.ShowCharacters()
        F.RecordCharacter()
        return addon.ShowReport("alts", L.AltTitle, function()
            local now, current = GetServerTime and GetServerTime(), CharacterKey()
            local top = GetMaxPlayerLevel and GetMaxPlayerLevel() or 60
            local blocks = {{kind = "text", text = L.AltHelp, muted = true}}
            for _, item in ipairs(Comfort.CharacterList(S.settings.characters, current)) do
                local entry = item.entry
                local details = {}
                if entry.zone then details[#details + 1] = entry.zone end
                if item.key ~= current and type(entry.updated) == "number" and type(now) == "number" then
                    local days = math.floor((now - entry.updated) / 86400)
                    details[#details + 1] = days <= 0 and L.AltToday or L.AltDaysAgo:format(days)
                end
                local tip = {}
                if type(entry.quests) == "number" then tip[#tip + 1] = L.AltQuests:format(entry.quests) end
                if entry.hearth then tip[#tip + 1] = L.AltHearth:format(entry.hearth) end
                if type(entry.goal) == "number" then tip[#tip + 1] = L.AltGoal:format(entry.goal) end
                blocks[#blocks + 1] = {kind = "row", title = ("%s (%s)"):format(entry.name, entry.class or "?"),
                    detail = table.concat(details, " · "), chip = L.AltLevel:format(entry.level or 0),
                    chipRole = item.key == current and "accent" or "muted", fraction = (entry.level or 0) / top,
                    tooltip = #tip > 0 and table.concat(tip, "\n") or nil}
            end
            if #blocks == 1 then blocks[#blocks + 1] = {kind = "text", text = L.AltNone} end
            return {blocks = blocks}
        end)
    end

    -- Weekly review: last seven days from the session history and daily turn-ins.
    function F.ShowWeek()
        local character = ForeverQuestNavigatorCharacterDB
        local clock = GetServerTime and GetServerTime()
        local week = Comfort.Week(character and character.sessionHistory, character and character.milestones and character.milestones.days,
            addon.Milestones.Day(clock))
        return addon.ShowReport("week", L.WeekTitle, function()
            local blocks = {{kind = "text", text = L.WeekHelp, muted = true}, {kind = "tiles", tiles = {
                {L.WeekTileQuests, tostring(week.quests)},
                {L.WeekTileTime, ("%d:%02d"):format(math.floor(week.seconds / 3600), math.floor(week.seconds / 60) % 60)},
                {L.WeekTileLevels, tostring(week.levels)}, {L.WeekTileXP, tostring(week.xp)}}}}
            local top = 0
            for _, entry in ipairs(week.daily) do top = math.max(top, entry.quests) end
            blocks[#blocks + 1] = {kind = "section", text = L.WeekDays}
            for _, entry in ipairs(week.daily) do
                blocks[#blocks + 1] = {kind = "row", title = date and date("%d.%m.", entry.day * 86400 + 43200) or tostring(entry.day),
                    chip = L.WeekDayQuests:format(entry.quests), chipRole = entry.quests > 0 and "accent" or "muted",
                    fraction = top > 0 and entry.quests / top or 0, muted = entry.quests == 0}
            end
            local zones = {}
            for zone, count in pairs(week.zones) do zones[#zones + 1] = {zone = zone, count = count} end
            table.sort(zones, function(a, b) if a.count ~= b.count then return a.count > b.count end return a.zone < b.zone end)
            if #zones > 0 then
                blocks[#blocks + 1] = {kind = "section", text = L.WeekZoneTitle}
                for index = 1, math.min(5, #zones) do
                    blocks[#blocks + 1] = {kind = "row", title = zones[index].zone, chip = L.WeekSessions:format(zones[index].count)}
                end
            end
            return {blocks = blocks, actions = {{label = L.HubTrend, run = function() if F.ShowTrend then F.ShowTrend() end end}}}
        end)
    end

    function F.CleanupList(limit)
        local level = addon.Client.Level()
        local grouped = IsInGroup ~= nil and IsInGroup() == true
        return Comfort.Cleanup(S.eligibleQuests, function(quest)
            local measured = S.questMeasurements and S.questMeasurements[quest.id]
            return {difficulty = addon.QuestPrioritizer.GetDifficulty(quest, level), yards = measured and measured.yards,
                xp = addon.QuestLog.GetTurnInXP(quest), pinned = S.manualQuestID == quest.id,
                groupSolo = (quest.group or quest.elite) and not grouped, nearlyDone = quest.progress and quest.progress.nearly}
        end, limit or 5)
    end
    function F.ShowCleanup() F.ShowLog() end

    -- Food and drink stacks in the bags (by the item's "Food" / "Drink" spell) and ammunition.
    function F.SupplyCounts()
        local counts, needs = {food = 0, drink = 0}, {}
        local foodName = GetSpellInfo and GetSpellInfo(433)
        local drinkName = GetSpellInfo and GetSpellInfo(430)
        local container = C_Container or {}
        local slots, info = container.GetContainerNumSlots or GetContainerNumSlots, container.GetContainerItemInfo
        if slots and info and GetItemSpell and (foodName or drinkName) then
            for bag = 0, 4 do
                for slot = 1, (slots(bag) or 0) do
                    local item = info(bag, slot)
                    local id = type(item) == "table" and item.itemID
                    local spell = id and GetItemSpell(id)
                    local stack = type(item) == "table" and addon.Client.Number(item.stackCount) or 1
                    if spell and spell == foodName then counts.food = counts.food + stack
                    elseif spell and spell == drinkName then counts.drink = counts.drink + stack end
                end
            end
        else
            counts.food, counts.drink = nil, nil
        end
        local class = UnitClass and select(2, UnitClass("player"))
        needs.drink = UnitPowerType ~= nil and addon.Client.Number(UnitPowerType("player")) == 0 and class ~= "WARRIOR" and class ~= "ROGUE"
        if class == "HUNTER" and GetInventoryItemCount then
            needs.ammo = true
            counts.ammo = addon.Client.Number(GetInventoryItemCount("player", 0))
        end
        return counts, needs
    end

    -- Timed quests: {[questID] = seconds left}.
    function F.QuestTimers()
        local timers = {}
        if not (GetQuestTimers and GetQuestIndexForTimer and GetQuestLogTitle) then return timers end
        for index, seconds in ipairs({GetQuestTimers()}) do
            local logIndex = GetQuestIndexForTimer(index)
            local questID = logIndex and select(8, GetQuestLogTitle(logIndex))
            seconds = addon.Client.Number(tonumber(seconds))
            if type(questID) == "number" and seconds then timers[questID] = seconds end
        end
        return timers
    end
    function F.TimerNote(quest)
        local seconds = quest and F.QuestTimers()[quest.id]
        local clock = seconds and Comfort.Clock(seconds)
        return clock and L.TimeLeft:format(clock) or nil
    end
    function F.TimerHints()
        S.comfort.timerStage = S.comfort.timerStage or {}
        for questID, seconds in pairs(F.QuestTimers()) do
            local stage = Comfort.TimerStage(seconds)
            if stage > (S.comfort.timerStage[questID] or 0) then
                local title
                for _, quest in ipairs(S.eligibleQuests or {}) do if quest.id == questID then title = quest.title break end end
                addon.Hint("timedQuests", L.TimerWarning:format(title or L.QuestNumber:format(questID), Comfort.Clock(seconds)), "warning", true)
            end
            S.comfort.timerStage[questID] = stage
        end
    end

    -- Escort and event quests: one hint when such a quest is newly in the log.
    function F.EventQuestHints()
        if not S.eligibleQuests then return end
        local known, first = S.comfort.knownQuestIDs, S.comfort.knownQuestIDs == nil
        S.comfort.knownQuestIDs = {}
        local source
        for _, quest in ipairs(S.eligibleQuests) do
            S.comfort.knownQuestIDs[quest.id] = true
            if not first and not known[quest.id] and addon.QuestieIntegration.IsReady() then
                source = source or addon.ZoneAtlas.QuestieSource(C_QuestLog)
                local ok, flags = pcall(source.field, quest.id, "specialFlags")
                if ok and Comfort.IsEventQuest(flags) then addon.Hint("eventQuests", L.EventQuestHint:format(quest.title or L.QuestNumber:format(quest.id))) end
            end
        end
    end

    -- After releasing the spirit: a long corpse run gets one hint about the spirit healer.
    function F.DeathHint(recovery)
        if not (recovery and recovery.active and recovery.ghost and recovery.target) then S.comfort.deathHinted = nil return end
        if S.comfort.deathHinted then return end
        local measured = addon.TemporaryDetour.Measure(C_Map, recovery.target)
        if not measured then return end
        S.comfort.deathHinted = true
        local seconds = Comfort.Seconds(measured.yards, S.valueModel and S.valueModel.speed, addon.Client.RunSpeed())
        local text = Comfort.DeathAdvice(measured.yards, seconds, addon.Client.Level())
        if text then addon.Hint("deathAdvice", text) end
    end
end
