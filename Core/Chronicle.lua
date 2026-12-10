local _, addon = ...
-- Pure helpers for planning and the story of a character: the city visit, the level goal,
-- quest items in the bank, group quests, turn-in readiness, guild knowledge, the route of
-- an earlier character (with the ghost comparison), the adventure journal, chain chapters,
-- zone mastery, colour palettes and settings as text. Wired by Core/NavigatorChronicle.lua.

---------------------------------------------------------------------------------------
-- City visit: everything to do in a capital, in a sensible order.
local Errands = {REPAIR = 60}
addon.Errands = Errands

-- Class trainer due: new ranks come at even levels.
function Errands.TrainerDue(level, trainedLevel)
    if type(level) ~= "number" or level < 2 then return false end
    trainedLevel = trainedLevel or 0
    return trainedLevel < level and (level % 2 == 0 or level - trainedLevel >= 2)
end

-- input: {level, trainedLevel, turnIns = {{title, yards}}, durability (percent),
-- bank = {{name, count, quest}}, professions = {{name, rank, max}}}.
-- Returns {{kind, text args...}} in walking order: turn-ins (nearest first), trainer,
-- profession trainers, bank, repair.
function Errands.City(input)
    local list = {}
    local turnIns = {}
    for _, entry in ipairs(input.turnIns or {}) do turnIns[#turnIns + 1] = entry end
    table.sort(turnIns, function(a, b) return (a.yards or math.huge) < (b.yards or math.huge) end)
    for _, entry in ipairs(turnIns) do list[#list + 1] = {kind = "turnIn", name = entry.title} end
    if Errands.TrainerDue(input.level, input.trainedLevel) then list[#list + 1] = {kind = "trainer"} end
    for _, skill in ipairs(input.professions or {}) do
        if type(skill.rank) == "number" and type(skill.max) == "number" and skill.max < 300 and skill.rank >= skill.max - 5 then
            list[#list + 1] = {kind = "profession", name = skill.name}
        end
    end
    for _, item in ipairs(input.bank or {}) do list[#list + 1] = {kind = "bank", name = item.name, count = item.count} end
    if type(input.durability) == "number" and input.durability < Errands.REPAIR then list[#list + 1] = {kind = "repair"} end
    return list
end

-- Level goal: can you reach `target` in `minutes`? input: {xpNeeded, xpPerHour, rested,
-- minutes}. Rested XP doubles kill XP only (about a third of what you earn questing).
-- Returns {minutes = needed, verdict = "easy"|"tight"|"no"|"unknown"}.
function Errands.Goal(input)
    local needed = input.xpNeeded
    if type(needed) ~= "number" or needed <= 0 then return {minutes = 0, verdict = "easy"} end
    local rate = input.xpPerHour
    if type(rate) ~= "number" or rate <= 0 then return {verdict = "unknown"} end
    local bonus = math.min(type(input.rested) == "number" and input.rested or 0, needed / 3)
    local minutes = math.ceil((needed - bonus) / rate * 60)
    local budget = input.minutes
    local verdict = not budget and "unknown" or minutes <= budget * .8 and "easy" or minutes <= budget and "tight" or "no"
    return {minutes = minutes, verdict = verdict}
end

-- Quest items in the bank. objectives: {{quest, name, have, need}} (item objectives
-- only); bank: {[item name] = count}. Returns {{name, count, quest}}.
function Errands.BankNeeds(objectives, bank)
    local list = {}
    for _, goal in ipairs(objectives or {}) do
        local stored = bank and goal.name and bank[goal.name]
        local missing = (goal.need or 0) - (goal.have or 0)
        if stored and stored > 0 and missing > 0 then
            list[#list + 1] = {name = goal.name, count = math.min(stored, missing), quest = goal.quest}
        end
    end
    return list
end

-- A quest that is hard alone: elite, a group quest, or 3+ levels above you.
function Errands.HardAlone(quest, level, groupSize)
    if not quest or (groupSize or 1) > 1 then return false end
    if quest.elite or quest.group then return true end
    return type(quest.level) == "number" and type(level) == "number" and quest.level >= level + 3
end

---------------------------------------------------------------------------------------
-- Turn-in readiness of a shared quest: who is done and who still needs objectives.
local Readiness = {}
addon.Readiness = Readiness

-- peers: {[name] = {state = {quests = {{id, done, total}}}}}. Returns {ready = {names},
-- missing = {{name, left}}} for the quest, or nil when no mate has it.
function Readiness.Check(questID, peers)
    local ready, missing, any = {}, {}, false
    for name, peer in pairs(peers or {}) do
        for _, quest in ipairs(peer.state and peer.state.quests or {}) do
            if quest.id == questID then
                any = true
                if quest.total == 0 or quest.done >= quest.total then ready[#ready + 1] = name
                else missing[#missing + 1] = {name = name, left = quest.total - quest.done} end
            end
        end
    end
    if not any then return nil end
    table.sort(ready)
    table.sort(missing, function(a, b) return a.name < b.name end)
    return {ready = ready, missing = missing}
end

---------------------------------------------------------------------------------------
-- Guild knowledge: learned spawn spots and respawn times shared in the guild (opt-in).
-- Format: "G1|S|<questID>|<index>|<mapID>|<x per mille>|<y per mille>" or
-- "G1|R|<seconds>|<mob name>". Strict parser; anything else is dropped.
local Guild = {PREFIX = "FQN1", MAX_BYTES = 250, INTERVAL = 10}
addon.GuildKnowledge = Guild

local function Whole(text, low, high)
    local value = tonumber(text)
    if not value or value % 1 ~= 0 or value < low or value > high then return nil end
    return value
end

function Guild.EncodeSpawn(questID, index, point)
    return ("G1|S|%d|%d|%d|%d|%d"):format(questID, index, point.mapID,
        math.floor(point.x * 1000 + .5), math.floor(point.y * 1000 + .5))
end
function Guild.EncodeRespawn(name, seconds)
    local text = ("G1|R|%d|%s"):format(math.floor(seconds + .5), name)
    return #text <= Guild.MAX_BYTES and text or nil
end

function Guild.Decode(message)
    if type(message) ~= "string" or #message > Guild.MAX_BYTES then return nil end
    local quest, index, mapID, x, y = message:match("^G1|S|(%d+)|(%d+)|(%d+)|(%d+)|(%d+)$")
    if quest then
        quest, index, mapID = Whole(quest, 1, 10000000), Whole(index, 1, 20), Whole(mapID, 1, 100000)
        x, y = Whole(x, 0, 1000), Whole(y, 0, 1000)
        if not (quest and index and mapID and x and y) then return nil end
        return {kind = "spawn", questID = quest, index = index, point = {mapID = mapID, x = x / 1000, y = y / 1000}}
    end
    local seconds, name = message:match("^G1|R|(%d+)|([^|]+)$")
    seconds = Whole(seconds, 30, 1200)
    if seconds and name and #name <= 60 and not name:find("[%c]") then return {kind = "respawn", name = name, seconds = seconds} end
    return nil
end

---------------------------------------------------------------------------------------
-- Route of an earlier character: what it turned in, in which order, with how much time
-- spent in each zone. The ghost compares your time with the fastest one.
local Ghost = {LIMIT = 600, MIN_DIFF = 60}
addon.Ghost = Ghost

-- record = {faction, class, name, quests = {{id, zone, zoneSeconds}}}.
function Ghost.Add(record, questID, zone, zoneSeconds)
    record.quests = record.quests or {}
    record.quests[#record.quests + 1] = {id = questID, zone = zone, zoneSeconds = math.floor(zoneSeconds or 0)}
    while #record.quests > Ghost.LIMIT do table.remove(record.quests, 1) end
end

-- The other character of your faction that was fastest at this quest in this zone.
-- Returns {name, class, seconds = theirs - yours (negative: they were faster)} or nil.
function Ghost.Compare(records, me, questID, zoneSeconds)
    local best
    for key, record in pairs(records or {}) do
        if key ~= me.key and record.faction == me.faction then
            for _, entry in ipairs(record.quests or {}) do
                if entry.id == questID and (not best or entry.zoneSeconds < best.zoneSeconds) then
                    best = {name = record.name or key, class = record.class, zoneSeconds = entry.zoneSeconds}
                end
            end
        end
    end
    if not best then return nil end
    local difference = best.zoneSeconds - math.floor(zoneSeconds or 0)
    if math.abs(difference) < Ghost.MIN_DIFF then difference = 0 end
    return {name = best.name, class = best.class, seconds = difference}
end

-- What the earlier character did after `questID` (its next quest you have in the log).
function Ghost.Next(records, me, questID, inLog)
    for key, record in pairs(records or {}) do
        if key ~= me.key and record.faction == me.faction then
            local quests = record.quests or {}
            for index, entry in ipairs(quests) do
                if entry.id == questID then
                    for later = index + 1, math.min(#quests, index + 4) do
                        if inLog[quests[later].id] then return quests[later].id, record.name or key end
                    end
                end
            end
        end
    end
end

-- The earlier character's order as a ranking hint: {[questID] = position} of the quests
-- you have, from the alt with the most of them.
function Ghost.Order(records, me, inLog)
    local best, bestCount
    for key, record in pairs(records or {}) do
        if key ~= me.key and record.faction == me.faction then
            local order, count = {}, 0
            for _, entry in ipairs(record.quests or {}) do
                if inLog[entry.id] and not order[entry.id] then count = count + 1 order[entry.id] = count end
            end
            if count > 0 and (not bestCount or count > bestCount) then best, bestCount = order, count end
        end
    end
    return best
end

---------------------------------------------------------------------------------------
-- Adventure journal: a short chronicle per character.
local Journal = {LIMIT = 300, CLOSE_CALL = .15}
addon.Journal = Journal

function Journal.New() return {events = {}, stats = {}} end

-- kind: "level", "zone", "master", "chain", "close", "death", "best". args: values for the text.
function Journal.Add(journal, kind, at, args)
    journal.events = journal.events or {}
    journal.events[#journal.events + 1] = {kind = kind, at = at, args = args or {}}
    while #journal.events > Journal.LIMIT do table.remove(journal.events, 1) end
    local stats = journal.stats or {}
    journal.stats = stats
    if kind == "level" and type(args and args.seconds) == "number" and args.seconds > 0
        and (not stats.fastest or args.seconds < stats.fastest.seconds) then
        stats.fastest = {level = args.level, seconds = args.seconds}
    elseif kind == "chain" and type(args and args.steps) == "number" and (not stats.longest or args.steps > stats.longest.steps) then
        stats.longest = {name = args.name, steps = args.steps}
    elseif kind == "close" then stats.close = (stats.close or 0) + 1
    elseif kind == "death" then stats.deaths = (stats.deaths or 0) + 1
    elseif kind == "master" then stats.mastered = (stats.mastered or 0) + 1 end
end

-- A close call: health went under CLOSE_CALL of the maximum in a fight you survived.
function Journal.CloseCall(lowest, maximum, dead)
    return not dead and type(lowest) == "number" and type(maximum) == "number" and maximum > 0 and lowest > 0
        and lowest / maximum < Journal.CLOSE_CALL
end

---------------------------------------------------------------------------------------
-- Chain chapter of a quest: walk back over the pre-quests, then forward.
local Chapter = {MAX = 15}
addon.Chapter = Chapter

-- field(id, name) reads Questie fields ("preQuestSingle", "nextQuestInChain", "name").
-- Returns {index, total, name = title of the first quest} for chains of 3+ quests, or nil.
function Chapter.Of(field, questID)
    if not (field and questID) then return nil end
    local first, seen, steps = questID, {[questID] = true}, 0
    while steps < Chapter.MAX do
        local before = field(first, "preQuestSingle")
        local previous = type(before) == "table" and before[1] or type(before) == "number" and before or nil
        if not previous or previous <= 0 or seen[previous] then break end
        local nextOfPrevious = field(previous, "nextQuestInChain")
        if nextOfPrevious ~= first then break end
        seen[previous], first, steps = true, previous, steps + 1
    end
    local index, total, current = nil, 0, first
    local walked = {}
    while current and current > 0 and not walked[current] and total < Chapter.MAX do
        walked[current] = true
        total = total + 1
        if current == questID then index = total end
        local nextID = field(current, "nextQuestInChain")
        current = type(nextID) == "number" and nextID or nil
    end
    if not index or total < 3 then return nil end
    return {index = index, total = total, name = field(first, "name")}
end

---------------------------------------------------------------------------------------
-- Zone mastery: a finished zone with your time and quests, and personal bests.
local Mastery = {}
addon.Mastery = Mastery

-- bests: {[zoneID] = {seconds, name}} across characters. Returns true when `seconds` is
-- a new best (and records it).
function Mastery.Best(bests, zoneID, seconds, name)
    if type(seconds) ~= "number" or seconds <= 0 then return false end
    local best = bests[zoneID]
    if best and best.seconds <= seconds then return false end
    bests[zoneID] = {seconds = math.floor(seconds), name = name}
    return true
end

---------------------------------------------------------------------------------------
-- Colour palettes for colour vision deficiencies: arrow tones and progress colours.
local Palettes = {
    order = {"default", "redGreen", "blueYellow", "contrast"},
    default = {navi = {.35, .7, 1}, here = {.35, .85, .4}, travel = {1, .8, .25}, good = {.35, .85, .4}, bad = {.95, .3, .25}},
    -- Deuteranopia and protanopia: blue and orange instead of green and red.
    redGreen = {navi = {.6, .45, 1}, here = {.25, .6, 1}, travel = {1, .62, .1}, good = {.25, .6, 1}, bad = {1, .62, .1}},
    -- Tritanopia: red and teal instead of blue and yellow.
    blueYellow = {navi = {.9, .3, .55}, here = {.2, .8, .8}, travel = {1, .35, .3}, good = {.2, .8, .8}, bad = {1, .35, .3}},
    contrast = {navi = {1, 1, 1}, here = {.3, 1, .3}, travel = {1, 1, 0}, good = {.3, 1, .3}, bad = {1, .2, .2}},
}
addon.Palettes = Palettes
function Palettes.Get(name) return Palettes[name] and name ~= "order" and name ~= "Get" and Palettes[name] or Palettes.default end

---------------------------------------------------------------------------------------
-- Settings as text to share: "FQN-S1;key=b1;key=n120;key=sText". Only known keys and
-- plain values (true/false, numbers, short strings) are read back.
local Code = {PREFIX = "FQN-S1", MAX = 4000}
addon.SettingsCode = Code

local function Escape(text) return (text:gsub("[%%;=]", function(c) return ("%%%02X"):format(c:byte()) end)) end
local function Unescape(text) return (text:gsub("%%(%x%x)", function(hex) return string.char(tonumber(hex, 16)) end)) end

-- keys: list of setting names to include (no positions, no character data).
function Code.Export(settings, keys)
    local parts = {Code.PREFIX}
    local sorted = {}
    for _, key in ipairs(keys) do sorted[#sorted + 1] = key end
    table.sort(sorted)
    for _, key in ipairs(sorted) do
        local value = settings[key]
        if type(value) == "boolean" then parts[#parts + 1] = key .. "=b" .. (value and "1" or "0")
        elseif type(value) == "number" and value == value and math.abs(value) < 1e9 then parts[#parts + 1] = key .. "=n" .. tostring(value)
        elseif type(value) == "string" and #value <= 40 then parts[#parts + 1] = key .. "=s" .. Escape(value) end
    end
    return table.concat(parts, ";")
end

-- Returns {[key] = value} for allowed keys whose type matches the current value, or nil
-- and a reason ("format").
function Code.Import(text, allowed, current)
    if type(text) ~= "string" or #text > Code.MAX then return nil, "format" end
    text = text:gsub("^%s+", ""):gsub("%s+$", "")
    local parts = {}
    for part in (text .. ";"):gmatch("([^;]*);") do parts[#parts + 1] = part end
    if parts[1] ~= Code.PREFIX then return nil, "format" end
    local values, allow = {}, {}
    for _, key in ipairs(allowed) do allow[key] = true end
    for index = 2, #parts do
        local key, kind, raw = parts[index]:match("^([%w_]+)=([bns])(.*)$")
        if key and allow[key] then
            local value
            if kind == "b" and (raw == "1" or raw == "0") then value = raw == "1"
            elseif kind == "n" then value = tonumber(raw)
            elseif kind == "s" then value = Unescape(raw) end
            if value ~= nil and (current[key] == nil or type(current[key]) == type(value)) then values[key] = value end
        end
    end
    return values
end
