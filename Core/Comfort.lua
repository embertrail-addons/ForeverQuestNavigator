local _, addon = ...
-- Small comfort helpers (pure, testable): arrival time, bag space before collect quests,
-- leftover quest items, a hearthstone hint at inns, today's forecast and group mates
-- on the same quest. Wired up in Core/NavigatorComfort.lua.
local Comfort = {}
addon.Comfort = Comfort

-- Secret values (restricted by the client) are never compared: that would fail and taint FQN.
local function Secret(value) return issecretvalue ~= nil and issecretvalue(value) == true end
local function Number(value)
    if type(value) ~= "number" or Secret(value) then return false end
    return value == value and value > -math.huge and value < math.huge
end
Comfort.Number = Number

-- Arrival time in seconds for `yards`. learned: yards per minute learned for this
-- character (QuestValue model); current: GetUnitSpeed (yards per second) right now.
-- A clearly faster current speed (mount, sprint) wins over the learned walking pace.
function Comfort.Seconds(yards, learned, current)
    if not (Number(yards) and yards > 0) then return end
    local perSecond = Number(learned) and learned > 0 and learned / 60 or nil
    if Number(current) and current > 0 and (not perSecond or current > perSecond * 1.25) then perSecond = current end
    if not perSecond or perSecond <= 0 then return end
    return yards / perSecond
end

-- "3 min", or nil below one minute (not worth showing next to the distance).
function Comfort.FormatSeconds(seconds)
    if not Number(seconds) or seconds < 60 then return end
    return addon.L.EtaMinutes:format(math.floor(seconds / 60 + .5))
end

-- Warns before a collect quest when bags are nearly full. goals: quest objectives
-- ({type, finished}). Returns the text or nil.
function Comfort.BagWarning(goals, free, limit)
    if not Number(free) or free > (limit or 2) then return end
    for _, goal in ipairs(type(goals) == "table" and goals or {}) do
        if goal.type == "item" and not goal.finished then return addon.L.BagsNearlyFull:format(free) end
    end
end

-- Quest items in the bags that no quest in the log needs. items: {{name, quest = true,
-- starts = questID or nil}}, texts: objective texts and quest item names of the log.
-- Items that start a quest are kept. Returns the names (sorted, unique).
function Comfort.Leftovers(items, texts)
    local found, seen = {}, {}
    for _, item in ipairs(type(items) == "table" and items or {}) do
        local name = type(item.name) == "string" and item.name or nil
        if name and item.quest and not item.starts and not seen[name] then
            local needed = false
            for _, text in ipairs(texts or {}) do
                if type(text) == "string" and text:find(name, 1, true) then needed = true break end
            end
            if not needed then found[#found + 1] = name end
            seen[name] = true
        end
    end
    table.sort(found)
    return found
end

-- Hearthstone hint at an inn: resting in a zone that is not the bound zone and that
-- still has at least `minimum` quests for you. Returns the text or nil.
function Comfort.HearthHint(zone, bound, resting, quests, minimum)
    if not (resting and type(zone) == "string" and zone ~= "" and Number(quests)) then return end
    if quests < (minimum or 4) or zone == bound then return end
    return addon.L.HearthHere:format(zone, quests, type(bound) == "string" and bound ~= "" and bound or "?")
end

-- Typical play time per session from the history (median of the last sessions, at least
-- 30 minutes) or one hour.
function Comfort.TypicalSeconds(history)
    local list = {}
    for _, entry in ipairs(type(history) == "table" and history or {}) do
        if type(entry) == "table" and Number(entry.seconds) and entry.seconds >= 600 then list[#list + 1] = entry.seconds end
    end
    if #list == 0 then return 3600 end
    table.sort(list)
    return math.max(1800, list[math.floor((#list + 1) / 2)])
end

-- Today's forecast: with the XP rate of this session and the remaining typical play time,
-- how many turn-ins and which level are realistic. Returns {minutes, quests, level} or nil.
function Comfort.Today(summary, history, level, xp, xpMax, averageXP)
    if not (summary and Number(summary.xpPerHour) and summary.xpPerHour > 0 and Number(level) and Number(xp)
        and Number(xpMax) and xpMax > 0) then return end
    local left = Comfort.TypicalSeconds(history) - (summary.seconds or 0)
    if left < 600 then left = 1800 end
    local gain = summary.xpPerHour * left / 3600
    local reached = level + (xp + gain) / xpMax
    local quests = Number(averageXP) and averageXP > 0 and math.floor(gain / averageXP) or nil
    return {minutes = math.floor(left / 60 + .5), quests = quests, level = math.floor(reached * 10) / 10}
end

function Comfort.DescribeToday(forecast)
    local L = addon.L
    if not forecast then return nil end
    if forecast.quests then return L.TodayForecast:format(forecast.minutes, forecast.quests, forecast.level) end
    return L.TodayForecastLevel:format(forecast.minutes, forecast.level)
end

-- Group mates on the same quest with their distance. read = {units = {...},
-- name(unit), onQuest(unit, questID) -> true/false/nil, distance(unit) -> yards or nil}.
-- Returns {{name, yards}, ...} nearest first, at most `limit`.
function Comfort.Mates(read, questID, limit)
    local mates = {}
    if not (read and questID) then return mates end
    for _, unit in ipairs(read.units or {}) do
        local name = read.name(unit)
        if type(name) == "string" and name ~= "" and read.onQuest(unit, questID) == true then
            local yards = read.distance(unit)
            mates[#mates + 1] = {name = name, yards = Number(yards) and yards or nil}
        end
    end
    table.sort(mates, function(a, b)
        if (a.yards ~= nil) ~= (b.yards ~= nil) then return a.yards ~= nil end
        if a.yards and b.yards and a.yards ~= b.yards then return a.yards < b.yards end
        return a.name < b.name
    end)
    while #mates > (limit or 3) do table.remove(mates) end
    return mates
end

function Comfort.DescribeMates(mates)
    local parts = {}
    for _, mate in ipairs(mates or {}) do
        parts[#parts + 1] = mate.yards and ("%s %s"):format(mate.name, addon.UI.PlainDistance(addon.UI.FormatDistance({yards = mate.yards})))
            or mate.name
    end
    return #parts > 0 and addon.L.MatesNearby:format(table.concat(parts, ", ")) or nil
end

-- Supplies before leaving town. counts = {food, drink, ammo}; needs = {drink = true for
-- mana users, ammo = true for hunters}. Returns the text or nil.
-- needs.reagent = name of a class reagent (counts.reagent = how many), needs.poison = the
-- weapon has no poison; format (optional) wraps the list (default L.SuppliesLow).
function Comfort.Supplies(counts, needs, limits, format)
    local L = addon.L
    limits = limits or {food = 5, drink = 5, ammo = 200}
    counts, needs = counts or {}, needs or {}
    local parts = {}
    if Number(counts.food) and counts.food < limits.food then parts[#parts + 1] = L.SupplyFood:format(counts.food) end
    if needs.drink and Number(counts.drink) and counts.drink < limits.drink then parts[#parts + 1] = L.SupplyDrink:format(counts.drink) end
    if needs.ammo and Number(counts.ammo) and counts.ammo < limits.ammo then parts[#parts + 1] = L.SupplyAmmo:format(counts.ammo) end
    if needs.reagent and Number(counts.reagent) and counts.reagent < 1 then parts[#parts + 1] = L.SupplyReagent:format(needs.reagent) end
    if needs.poison then parts[#parts + 1] = L.SupplyPoison end
    if #parts == 0 then return end
    return (format or L.SuppliesLow):format(table.concat(parts, ", "))
end

-- "12:05" for a remaining time in seconds.
function Comfort.Clock(seconds)
    if not Number(seconds) or seconds < 0 then return end
    seconds = math.floor(seconds)
    return ("%d:%02d"):format(math.floor(seconds / 60), seconds % 60)
end

-- Warning stage of a timed quest: 2 below one minute, 1 below five minutes, else 0.
function Comfort.TimerStage(seconds)
    if not Number(seconds) then return 0 end
    if seconds <= 60 then return 2 end
    if seconds <= 300 then return 1 end
    return 0
end

-- Questie's special flag 2 marks quests that need an event, mostly escorts.
function Comfort.IsEventQuest(specialFlags)
    return Number(specialFlags) and specialFlags >= 0 and math.floor(specialFlags / 2) % 2 == 1
end

-- After death: is the corpse run long? seconds = expected run time. Returns text or nil.
function Comfort.DeathAdvice(yards, seconds, level)
    local L = addon.L
    if not (Number(yards) and Number(seconds)) or seconds < 90 then return end
    local minutes = math.floor(seconds / 60 + .5)
    if Number(level) and level < 10 then return L.DeathAdviceLow:format(minutes) end
    return L.DeathAdvice:format(minutes)
end

-- Quest log cleanup: which quests you could most easily abandon when the log is full.
-- quests: log quests; facts(quest) -> {difficulty, yards, xp, pinned}. Ready-to-turn-in and
-- pinned quests are never suggested. Returns up to `limit` {quest, score, reasons}.
function Comfort.Cleanup(quests, facts, limit)
    local L, list = addon.L, {}
    for _, quest in ipairs(quests or {}) do
        local fact = facts(quest) or {}
        if not quest.readyToTurnIn and not fact.pinned then
            local score, reasons = 0, {}
            if fact.difficulty == "gray" then score = score + 3 reasons[#reasons + 1] = L.CleanupGray end
            if fact.difficulty == "red" then score = score + 1 reasons[#reasons + 1] = L.CleanupTooHard end
            if not Number(fact.yards) then score = score + 1 reasons[#reasons + 1] = L.CleanupNoTarget
            elseif fact.yards > 2000 then score = score + 1 reasons[#reasons + 1] = L.CleanupFar end
            if Number(fact.xp) and fact.xp < 200 then score = score + 1 reasons[#reasons + 1] = L.CleanupLowXP end
            if fact.groupSolo then score = score + 1 reasons[#reasons + 1] = L.CleanupGroup end
            if fact.nearlyDone then score = score - 2 end
            if score >= 2 then list[#list + 1] = {quest = quest, score = score, reasons = reasons} end
        end
    end
    table.sort(list, function(a, b)
        if a.score ~= b.score then return a.score > b.score end
        return (a.quest.id or 0) < (b.quest.id or 0)
    end)
    while #list > (limit or 3) do table.remove(list) end
    return list
end

function Comfort.DescribeCleanup(list)
    local lines = {}
    for _, entry in ipairs(list or {}) do
        lines[#lines + 1] = ("%s (%s)"):format(entry.quest.title or addon.L.QuestNumber:format(entry.quest.id), table.concat(entry.reasons, ", "))
    end
    return lines
end

-- Draft for a group search in chat: "LFG: [30] Title (1/3 done)". The player sends it.
function Comfort.GroupSearchText(quest, done, total)
    local L = addon.L
    if not quest then return end
    local title = ("[%s] %s"):format(tostring(quest.level or "?"), quest.title or L.QuestNumber:format(quest.id))
    if Number(done) and Number(total) and total > 0 then return L.GroupSearchProgress:format(title, done, total) end
    return L.GroupSearchPlain:format(title)
end

-- Dungeon preparation. dungeons: atlas zones with dungeon = true (ids, logList, available);
-- members: {[name] = {[questID] = true}}. Returns {{zone, mine, members = {{name, count}}, pickups}}
-- for dungeons where you or a member have quests, most quests first.
function Comfort.DungeonPrep(dungeons, members)
    local result = {}
    for _, zone in ipairs(dungeons or {}) do
        local entry = {zone = zone, mine = #(zone.logList or {}), members = {}, pickups = zone.available or {}}
        local total = entry.mine
        for name, quests in pairs(members or {}) do
            local count = 0
            for id in pairs(zone.ids or {}) do if quests[id] then count = count + 1 end end
            if count > 0 then entry.members[#entry.members + 1] = {name = name, count = count} total = total + count end
        end
        table.sort(entry.members, function(a, b) if a.count ~= b.count then return a.count > b.count end return a.name < b.name end)
        entry.total = total
        if total > 0 then result[#result + 1] = entry end
    end
    table.sort(result, function(a, b) if a.total ~= b.total then return a.total > b.total end return a.zone.name < b.zone.name end)
    return result
end

function Comfort.DescribeDungeonPrep(list)
    local L, lines = addon.L, {}
    for _, entry in ipairs(list or {}) do
        local parts = {L.DungeonPrepYou:format(entry.mine)}
        for _, member in ipairs(entry.members) do parts[#parts + 1] = ("%s %d"):format(member.name, member.count) end
        lines[#lines + 1] = entry.zone.name .. ": " .. table.concat(parts, " · ")
        local names = {}
        for index, quest in ipairs(entry.pickups) do
            if index > 3 then break end
            names[#names + 1] = quest.title or L.QuestNumber:format(quest.id)
        end
        if #names > 0 then
            lines[#lines + 1] = "   " .. L.DungeonPrepPickups:format(#entry.pickups, table.concat(names, ", "))
        end
    end
    return lines
end

-- Alt overview: one line per character from the account store
-- {[key] = {name, class, level, zone, quests, hearth, goal, updated}}, current first, then by level.
-- Characters of the account: this one first, then by level and name.
function Comfort.CharacterList(store, current)
    local list = {}
    for key, entry in pairs(type(store) == "table" and store or {}) do
        if type(entry) == "table" and type(entry.name) == "string" then list[#list + 1] = {key = key, entry = entry} end
    end
    table.sort(list, function(a, b)
        if (a.key == current) ~= (b.key == current) then return a.key == current end
        if (a.entry.level or 0) ~= (b.entry.level or 0) then return (a.entry.level or 0) > (b.entry.level or 0) end
        return a.entry.name < b.entry.name
    end)
    return list
end

function Comfort.DescribeCharacters(store, now, current)
    local L, list = addon.L, Comfort.CharacterList(store, current)
    local lines = {}
    for _, item in ipairs(list) do
        local entry = item.entry
        local parts = {("%s (%s)"):format(entry.name, entry.class or "?"), L.AltLevel:format(entry.level or 0)}
        if entry.zone then parts[#parts + 1] = entry.zone end
        if Number(entry.quests) then parts[#parts + 1] = L.AltQuests:format(entry.quests) end
        if entry.hearth then parts[#parts + 1] = L.AltHearth:format(entry.hearth) end
        if Number(entry.goal) then parts[#parts + 1] = L.AltGoal:format(entry.goal) end
        if item.key ~= current and Number(entry.updated) and Number(now) then
            local days = math.floor((now - entry.updated) / 86400)
            parts[#parts + 1] = days <= 0 and L.AltToday or L.AltDaysAgo:format(days)
        end
        lines[#lines + 1] = table.concat(parts, " · ")
    end
    return lines
end

-- Weekly review from the session history and the daily turn-in counts.
-- history: {{ended, seconds, quests, xp, levels, zone}}; days: {[day number] = turn-ins}.
function Comfort.Week(history, days, today)
    local week = {quests = 0, seconds = 0, xp = 0, levels = 0, zones = {}, daily = {}}
    if not Number(today) then return week end
    for offset = 6, 0, -1 do
        local day = today - offset
        week.daily[#week.daily + 1] = {day = day, quests = type(days) == "table" and Number(days[day]) and days[day] or 0}
        week.quests = week.quests + week.daily[#week.daily].quests
    end
    for _, entry in ipairs(type(history) == "table" and history or {}) do
        if type(entry) == "table" and Number(entry.ended) and math.floor(entry.ended / 86400) > today - 7 then
            week.seconds = week.seconds + (Number(entry.seconds) and entry.seconds or 0)
            week.xp = week.xp + (Number(entry.xp) and entry.xp or 0)
            week.levels = week.levels + (Number(entry.levels) and entry.levels or 0)
            if type(entry.zone) == "string" then week.zones[entry.zone] = (week.zones[entry.zone] or 0) + 1 end
        end
    end
    return week
end

function Comfort.DescribeWeek(week)
    local L = addon.L
    local lines = {L.WeekTotals:format(week.quests, math.floor(week.seconds / 3600), math.floor(week.seconds / 60) % 60,
        week.levels, week.xp)}
    local parts, top = {}, 0
    for _, entry in ipairs(week.daily) do top = math.max(top, entry.quests) end
    for _, entry in ipairs(week.daily) do
        local label = date and date("%d.%m.", entry.day * 86400 + 43200) or tostring(entry.day)
        local bar = top > 0 and string.rep("||", math.floor(entry.quests / top * 12 + .5)) or ""
        parts[#parts + 1] = ("%s  %s %d"):format(label, bar, entry.quests)
    end
    lines[#lines + 1] = ""
    for _, line in ipairs(parts) do lines[#lines + 1] = line end
    local zones = {}
    for zone, count in pairs(week.zones) do zones[#zones + 1] = {zone = zone, count = count} end
    table.sort(zones, function(a, b) if a.count ~= b.count then return a.count > b.count end return a.zone < b.zone end)
    if #zones > 0 then
        local names = {}
        for index = 1, math.min(3, #zones) do names[index] = zones[index].zone end
        lines[#lines + 1] = ""
        lines[#lines + 1] = L.WeekZones:format(table.concat(names, ", "))
    end
    return table.concat(lines, "\n")
end

-- Rested XP as a share of the current level (0..1.5), or nil.
function Comfort.RestedShare(rested, xpMax)
    if not (Number(rested) and Number(xpMax) and xpMax > 0) then return end
    return math.max(0, rested / xpMax)
end

-- At an inn with rested XP below the cap (1.5 levels): logging out here keeps gaining it.
function Comfort.InnHint(rested, xpMax)
    local share = Comfort.RestedShare(rested or 0, xpMax)
    if not share or share >= 1.5 then return end
    return addon.L.InnRestedHint:format(math.floor(share * 100 + .5))
end

-- Danger of a quest for the player: "elite" (elite or group quest), "high" (3+ levels
-- above you) or nil.
function Comfort.Danger(quest, level)
    if not quest or quest.readyToTurnIn then return end
    if quest.elite or quest.group then return "elite" end
    if Number(quest.level) and Number(level) and quest.level >= level + 3 then return "high", quest.level - level end
end

function Comfort.DangerText(quest, level)
    local kind, levels = Comfort.Danger(quest, level)
    if kind == "elite" then return addon.L.DangerEliteNote end
    if kind == "high" then return addon.L.DangerHigh:format(levels) end
end

-- Reputation from quests: rewards(questID) -> {{factionID, value}}, name(factionID) -> text.
-- Returns {{name, value, quests}} by value, highest first.
function Comfort.Reputation(quests, rewards, name)
    local byFaction, list = {}, {}
    for _, quest in ipairs(quests or {}) do
        for _, reward in ipairs(rewards(quest.id) or {}) do
            local faction, value = type(reward) == "table" and reward[1], type(reward) == "table" and reward[2]
            if Number(faction) and Number(value) and value > 0 then
                local entry = byFaction[faction]
                if not entry then
                    entry = {id = faction, name = name(faction) or tostring(faction), value = 0, quests = 0}
                    byFaction[faction] = entry
                    list[#list + 1] = entry
                end
                entry.value, entry.quests = entry.value + value, entry.quests + 1
            end
        end
    end
    table.sort(list, function(a, b) if a.value ~= b.value then return a.value > b.value end return a.name < b.name end)
    return list
end

function Comfort.DescribeReputation(list)
    local lines = {}
    for _, entry in ipairs(list or {}) do lines[#lines + 1] = addon.L.ReputationLine:format(entry.name, entry.value, entry.quests) end
    return lines
end

-- Zone goal ("finish Westfall"): goal = {id, name}; zones = atlas zones. Returns
-- {name, done, total, open, reached} or nil when the zone is not in the atlas yet.
function Comfort.ZoneGoal(goal, zones)
    if type(goal) ~= "table" or not goal.id then return end
    for _, zone in ipairs(zones or {}) do
        if zone.id == goal.id then
            local open = #(zone.available or {}) + (zone.inLog or 0)
            return {name = zone.name, done = zone.completed or 0, total = zone.total or 0, open = open, reached = open == 0}
        end
    end
end

function Comfort.DescribeZoneGoal(progress)
    if not progress then return end
    return addon.L.ZoneGoalLine:format(progress.name, progress.done, progress.total, progress.open)
end
