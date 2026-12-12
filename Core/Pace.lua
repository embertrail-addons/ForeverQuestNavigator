local _, addon = ...
-- How you level: XP from kills and from turn-ins kept apart per level (saved per character),
-- a level forecast along the quests you are doing, and one clear instruction for the next
-- step (accept quests here, switch zone or continent, find new quests). Pure functions.

local function Number(value)
    return type(value) == "number" and value == value and value > -math.huge and value < math.huge
end

---------------------------------------------------------------------------------------------
-- XP memory: data = {levels = {[level] = {all, quest, seconds, turnIns}}}; kill XP is
-- all - quest (kills, exploration and the rest). Only the last KEEP levels are kept.
local Pace = {KEEP = 6, WEIGHT = .8, CONFIDENT_SECONDS = 1200, MIN_SECONDS = 300, RUN = 400}
addon.XPPace = Pace

function Pace.New(data)
    data = type(data) == "table" and data or {}
    local levels = {}
    for level, entry in pairs(type(data.levels) == "table" and data.levels or {}) do
        if Number(level) and type(entry) == "table" then
            local clean = {}
            for _, key in ipairs({"all", "quest", "seconds", "turnIns"}) do
                clean[key] = Number(entry[key]) and entry[key] >= 0 and entry[key] or 0
            end
            levels[level] = clean
        end
    end
    data.levels = levels
    return data
end

local function Entry(data, level)
    if not (type(data) == "table" and Number(level) and level > 0) then return nil end
    data.levels = data.levels or {}
    local entry = data.levels[level]
    if not entry then
        entry = {all = 0, quest = 0, seconds = 0, turnIns = 0}
        data.levels[level] = entry
        for old in pairs(data.levels) do
            if old <= level - Pace.KEEP then data.levels[old] = nil end
        end
    end
    return entry
end

function Pace.AddXP(data, level, delta)
    local entry = Entry(data, level)
    if entry and Number(delta) and delta > 0 then entry.all = entry.all + delta end
end

function Pace.AddQuest(data, level, xp)
    local entry = Entry(data, level)
    if not entry then return end
    entry.turnIns = entry.turnIns + 1
    if Number(xp) and xp > 0 then entry.quest = entry.quest + xp end
end

function Pace.AddTime(data, level, seconds)
    local entry = Entry(data, level)
    if entry and Number(seconds) and seconds > 0 then entry.seconds = entry.seconds + math.min(seconds, 5) end
end

-- XP of a mob of your level (classic formula); kill XP of lower levels is scaled up with it.
function Pace.MobXP(level) return 45 + 5 * level end

-- Your rates at `level`: {killPerMinute, questXP, minutesPerQuest, killShare, perHour,
-- rough}. Recent levels count more; without five minutes of data the rates are a guess.
function Pace.Rates(data, level)
    local kill, quest, seconds, turnIns = 0, 0, 0, 0
    for old, entry in pairs(type(data) == "table" and data.levels or {}) do
        if old <= level and old > level - Pace.KEEP then
            local weight = Pace.WEIGHT ^ (level - old)
            local scale = Pace.MobXP(level) / Pace.MobXP(old)
            kill = kill + math.max(0, entry.all - entry.quest) * scale * weight
            quest = quest + entry.quest * scale * weight
            seconds = seconds + entry.seconds * weight
            turnIns = turnIns + entry.turnIns * weight
        end
    end
    if seconds < Pace.MIN_SECONDS then
        return {killPerMinute = Pace.MobXP(level) * 1.2, minutesPerQuest = 8, rough = true}
    end
    local minutes = seconds / 60
    local rates = {killPerMinute = kill / minutes,
        questXP = turnIns >= 1 and quest / turnIns or nil,
        minutesPerQuest = turnIns >= 1 and math.max(3, math.min(30, minutes / turnIns)) or 8,
        killShare = kill + quest > 0 and kill / (kill + quest) or nil,
        perHour = math.floor((kill + quest) / minutes * 60 + .5),
        rough = seconds < Pace.CONFIDENT_SECONDS or turnIns < 3}
    return rates
end

-- input = {need, rested, rates, steps = {{title, xp, minutes, killXP}}} in the order you
-- will do them. Kill XP accrues while you work (doubled while rested XP lasts): the known XP
-- of the kills a step still needs (killXP) or your usual kill XP per minute, whichever is
-- more; turn-in XP comes at the end of each step. Returns {minutes, count, last, extra,
-- rough} or nil.
function Pace.Forecast(input)
    local rates = input and input.rates
    if not (rates and Number(input.need) and input.need > 0) then return nil end
    local need, rested = input.need, Number(input.rested) and input.rested or 0
    local perMinute = rates.killPerMinute or 0
    local function Kill(minutes, known)
        local raw = math.max(perMinute * minutes, Number(known) and known or 0)
        local bonus = math.min(raw, rested)
        rested = rested - bonus
        return raw + bonus
    end
    local minutes, gained, count, last = 0, 0, 0, nil
    for _, step in ipairs(input.steps or {}) do
        local work = Number(step.minutes) and math.max(0, step.minutes) or 0
        local killed = Kill(work, step.killXP)
        if gained + killed >= need and killed > 0 then
            return {minutes = minutes + work * (need - gained) / killed, count = count, last = last, rough = rates.rough}
        end
        gained, minutes = gained + killed, minutes + work
        gained, count, last = gained + (Number(step.xp) and step.xp or 0), count + 1, step.title
        if gained >= need then return {minutes = minutes, count = count, last = last, rough = rates.rough} end
    end
    -- Your quests do not reach it: the rest at your usual pace.
    local rate = perMinute + (rates.questXP or Pace.MobXP(input.level or 1) * 10) / (rates.minutesPerQuest or 8)
    if rate <= 0 then return nil end
    local extra = (need - gained) / rate
    return {minutes = minutes + extra, count = count, last = last, extra = extra, rough = rates.rough}
end

function Pace.Duration(minutes)
    local L = addon.L
    minutes = math.max(1, math.floor(minutes + .5))
    if minutes < 60 then return L.PaceMinutes:format(minutes) end
    return L.PaceHours:format(math.floor(minutes / 60), minutes % 60)
end

-- "Level 46 in ~35 min · after 3 turn-ins" and friends.
function Pace.Describe(forecast, nextLevel)
    local L = addon.L
    if not forecast then return nil end
    local time = Pace.Duration(forecast.minutes)
    local text
    if forecast.extra and forecast.extra >= 1 then text = L.PaceLevelMore:format(nextLevel, time)
    elseif forecast.count == 0 then text = L.PaceLevelKills:format(nextLevel, time)
    elseif forecast.count == 1 then text = L.PaceLevelOne:format(nextLevel, time, forecast.last or "?")
    else text = L.PaceLevelQuests:format(nextLevel, time, forecast.count) end
    if forecast.rough then text = text .. L.PaceRough end
    return text
end

-- For /fqn pace: where your XP comes from.
function Pace.DescribeRates(rates)
    local L = addon.L
    if not rates or rates.rough and not rates.perHour then return L.PaceNoData end
    local kill = math.floor((rates.killShare or 0) * 100 + .5)
    return L.PaceShare:format(kill, 100 - kill, rates.perHour or 0, math.floor(rates.minutesPerQuest + .5))
end

---------------------------------------------------------------------------------------------
-- The next step. ctx = {returning (a return plan is shown), open (quests not ready), free
-- (log slots), take = {count, name, yards, stop}, switch = {name, here, there, minutes,
-- kind, node, otherContinent, stop}, best = {name, stop}}. Returns a decision or nil.
local Next = {NEAR = 700, FEW = 3, CONTINENT_RATIO = 1.6, HOLD = 30, DUNGEON_RATIO = 1.3, SOON = 4, SOON_MINUTES = 25}
addon.NextStep = Next

function Next.Decide(ctx)
    if not ctx or ctx.returning then return nil end
    local switch = ctx.switch
    if switch then
        local ratio = (switch.here or 0) > 0 and switch.there / switch.here or math.huge
        if not switch.otherContinent or ratio >= Next.CONTINENT_RATIO then
            -- Quests that open here at the next level beat leaving now.
            local soon = ctx.soon
            if soon and soon.count >= Next.SOON and Number(soon.minutes) and soon.minutes <= Next.SOON_MINUTES then
                return {kind = "wait", name = switch.name, count = soon.count, minutes = soon.minutes, level = soon.level}
            end
            -- A chain close to its big reward is finished first.
            local chain = ctx.chain
            if chain then
                return {kind = "chain", name = chain.title, id = chain.id, steps = chain.steps, xp = chain.xp, after = switch.name}
            end
            return {kind = "switch", name = switch.name, here = switch.here, there = switch.there, minutes = switch.minutes,
                travel = switch.kind, node = switch.node, stop = switch.stop, finish = ctx.finish, alternatives = switch.alternatives}
        end
    end
    local dungeon = ctx.dungeon
    if dungeon and (dungeon.here or 0) > 0 and dungeon.there >= dungeon.here * Next.DUNGEON_RATIO then
        return {kind = "dungeon", name = dungeon.name, here = dungeon.here, there = dungeon.there}
    end
    local take, free = ctx.take, ctx.free or 0
    local near = take and take.count > 0 and ((take.yards or math.huge) <= Next.NEAR or (ctx.open or 0) < Next.FEW or (take.withOpen or 0) > 0)
    if near and free > 0 then
        return {kind = "take", count = math.min(take.count, free), name = take.name, yards = take.yards, stop = take.stop,
            withOpen = take.withOpen}
    end
    -- Log full but better quests wait: drop the one that gives the least.
    if near and free == 0 and ctx.drop and ctx.drop[1] then
        return {kind = "drop", name = ctx.drop[1].title, id = ctx.drop[1].id, count = take.count}
    end
    if (ctx.open or 0) == 0 and ctx.best then return {kind = "find", name = ctx.best.name, stop = ctx.best.stop} end
    return nil
end

function Next.Key(decision)
    return decision and (decision.kind .. ":" .. tostring(decision.name)) or nil
end

-- Keeps an instruction for HOLD seconds before another one replaces it (no flicker);
-- going away (nil) is immediate. state = {key, decision, at}.
function Next.Stable(state, decision, now)
    local key = Next.Key(decision)
    if decision == nil then state.key, state.decision, state.at = nil, nil, nil return nil end
    if key == state.key then state.decision = decision return decision end
    if state.decision and state.at and now - state.at < Next.HOLD then return state.decision end
    state.key, state.decision, state.at = key, decision, now
    return decision
end

function Next.Text(decision)
    local L = addon.L
    if not decision then return nil end
    local text
    if decision.kind == "switch" then
        text = L.NextSwitch:format(decision.name, decision.here or 0, decision.there or 0)
        local finish = decision.finish
        if finish and finish.count > 0 then text = L.NextFinishFirst:format(finish.count, math.max(1, math.floor(finish.minutes + .5))) .. text end
        if decision.travel == "ship" then text = text .. L.NextTravelShip:format(decision.minutes or 0)
        elseif decision.travel == "flight" and decision.node then text = text .. L.NextTravelFlight:format(decision.node, decision.minutes or 0)
        elseif decision.minutes and decision.minutes > 0 then text = text .. L.NextTravelWalk:format(decision.minutes) end
    elseif decision.kind == "take" then
        local where = decision.name or (decision.yards and L.NextNear:format(math.floor(decision.yards / 10 + .5) * 10)) or L.NextHere
        text = decision.count == 1 and L.NextTakeOne:format(where) or L.NextTake:format(decision.count, where)
        if (decision.withOpen or 0) > 0 then text = text .. L.NextWithOpen:format(decision.withOpen) end
    elseif decision.kind == "drop" then
        text = L.NextDrop:format(decision.name, decision.count)
    elseif decision.kind == "dungeon" then
        text = L.NextDungeon:format(decision.name, decision.there, decision.here)
    elseif decision.kind == "wait" then
        text = L.NextWait:format(math.max(1, math.floor(decision.minutes + .5)), decision.level or 0, decision.count)
    elseif decision.kind == "chain" then
        text = L.NextChain:format(decision.name, decision.steps, decision.xp, decision.after)
    else
        text = L.NextFind:format(decision.name)
    end
    return L.NextPrefix .. text
end

-- Quest givers to visit: clusters of takeable quests (map units, radius .06); a cluster that
-- lies where your open quests are wins, then the bigger one. givers = {{mapID, x, y, npc}},
-- open = {{mapID, x, y}}. Returns {mapID, x, y, count, npc, withOpen} or nil.
function Next.PickStop(givers, open, radius, openRadius)
    radius, openRadius = radius or .06, openRadius or .1
    local best, bestScore
    for _, giver in ipairs(givers or {}) do
        local count, withOpen = 0, 0
        for _, other in ipairs(givers) do
            if other.mapID == giver.mapID and (other.x - giver.x) ^ 2 + (other.y - giver.y) ^ 2 <= radius * radius then count = count + 1 end
        end
        for _, point in ipairs(open or {}) do
            if point.mapID == giver.mapID and (point.x - giver.x) ^ 2 + (point.y - giver.y) ^ 2 <= openRadius * openRadius then withOpen = withOpen + 1 end
        end
        local score = count + 2 * withOpen
        if not bestScore or score > bestScore then
            best, bestScore = {mapID = giver.mapID, x = giver.x, y = giver.y, count = count, npc = giver.npc, withOpen = withOpen}, score
        end
    end
    return best
end

---------------------------------------------------------------------------------------------
-- Quests that hardly give XP any more: far below your level (grey) or known to give less
-- than a quarter of your usual turn-in. Ready quests stay (turning in is quick). quests =
-- {{id, title, level, xp}}. Returns the list, least XP first.
local Cleanup = {GREY = 8, SHARE = .25}
addon.LogCleanup = Cleanup
function Cleanup.List(quests, level, usualXP)
    local list = {}
    if not Number(level) then return list end
    for _, quest in ipairs(quests or {}) do
        if not quest.readyToTurnIn then
            local grey = Number(quest.level) and level - quest.level >= Cleanup.GREY
            local small = Number(quest.xp) and Number(usualXP) and usualXP > 0 and quest.xp < usualXP * Cleanup.SHARE
            if grey or small then list[#list + 1] = {id = quest.id, title = quest.title, xp = Number(quest.xp) and quest.xp or 0} end
        end
    end
    table.sort(list, function(a, b)
        if a.xp ~= b.xp then return a.xp < b.xp end
        return a.id < b.id
    end)
    return list
end

---------------------------------------------------------------------------------------------
-- Tonight: what fits into `minutes`. input = Forecast input plus minutes, xp, maximum,
-- level. Steps are done in order while time is left; the rest of the time counts at your
-- usual pace. Returns {done = {titles}, xp, level (with fraction), left (minutes after the
-- quests), rough}.
function Pace.Budget(input)
    local rates = input and input.rates
    if not (rates and Number(input.minutes) and input.minutes > 0 and Number(input.maximum) and input.maximum > 0) then return nil end
    local time, gained, rested, done = input.minutes, 0, Number(input.rested) and input.rested or 0, {}
    local perMinute = rates.killPerMinute or 0
    local function Kill(minutes, known)
        local raw = math.max(perMinute * minutes, Number(known) and known or 0)
        local bonus = math.min(raw, rested)
        rested = rested - bonus
        return raw + bonus
    end
    for _, step in ipairs(input.steps or {}) do
        local work = Number(step.minutes) and math.max(0, step.minutes) or 0
        if work > time then break end
        time = time - work
        gained = gained + Kill(work, step.killXP) + (Number(step.xp) and step.xp or 0)
        done[#done + 1] = step.title
    end
    local left = time
    if left > 0 then
        local questRate = (rates.questXP or Pace.MobXP(input.level or 1) * 10) / (rates.minutesPerQuest or 8)
        gained = gained + Kill(left) + questRate * left
    end
    -- Level with a fraction; XP to the next levels approximated with the current maximum.
    local level, xp, maximum = input.level or 0, (input.xp or 0) + gained, input.maximum
    while xp >= maximum do xp, level = xp - maximum, level + 1 end
    return {done = done, xp = math.floor(gained), level = level + xp / maximum, left = math.floor(left + .5), rough = rates.rough}
end

function Pace.DescribeBudget(budget, minutes)
    local L = addon.L
    if not budget then return L.PaceNoForecast end
    local lines = {L.TonightHead:format(Pace.Duration(minutes), budget.xp, math.floor(budget.level * 10) / 10)}
    for index, title in ipairs(budget.done) do lines[#lines + 1] = index .. ". " .. title end
    if budget.left >= 5 then lines[#lines + 1] = L.TonightMore:format(Pace.Duration(budget.left)) end
    if budget.rough then lines[#lines + 1] = L.TonightRough end
    return table.concat(lines, "\n")
end

---------------------------------------------------------------------------------------------
-- Where the time went in a session: use = {quest, town, flight, dead, idle} in seconds,
-- deaths = count. Returns the share line and one tip for the biggest avoidable loss, or nil
-- below ten minutes of play.
local Lessons = {MIN = 600, TOWN = .2, FLIGHT = .15, DEAD = .05, IDLE = .1}
Pace.LESSONS = Lessons
function Pace.Lessons(use, deaths)
    local L = addon.L
    if type(use) ~= "table" then return nil end
    local total = 0
    for _, key in ipairs({"quest", "town", "flight", "dead", "idle"}) do total = total + (Number(use[key]) and use[key] or 0) end
    if total < Lessons.MIN then return nil end
    local function Share(key) return (Number(use[key]) and use[key] or 0) / total end
    local function Percent(key) return math.floor(Share(key) * 100 + .5) end
    local line = L.LessonShares:format(Percent("quest"), Percent("town"), Percent("flight"), Percent("dead"), Percent("idle"))
    local worst, over
    for _, key in ipairs({"dead", "town", "idle", "flight"}) do
        local limit = ({dead = Lessons.DEAD, town = Lessons.TOWN, idle = Lessons.IDLE, flight = Lessons.FLIGHT})[key]
        local excess = Share(key) / limit
        if excess > 1 and (not over or excess > over) then worst, over = key, excess end
    end
    if not worst then return line, L.LessonGood end
    local minutes = math.floor((Number(use[worst]) and use[worst] or 0) / 60 + .5)
    if worst == "dead" then return line, L.LessonDead:format(deaths or 0, minutes) end
    if worst == "town" then return line, L.LessonTown:format(minutes) end
    if worst == "idle" then return line, L.LessonIdle:format(minutes) end
    return line, L.LessonFlight:format(minutes)
end

-- Why the instruction: the numbers behind it, for the tooltip of the navigator.
function Next.Why(decision)
    local L = addon.L
    if not decision then return nil end
    local lines = {}
    if decision.kind == "switch" then
        lines[1] = L.WhySwitch:format(decision.here or 0, decision.there or 0, decision.minutes or 0)
        if decision.alternatives and decision.alternatives[1] then lines[#lines + 1] = L.WhyOthers:format(table.concat(decision.alternatives, ", ")) end
    elseif decision.kind == "take" then
        lines[1] = L.WhyTake:format(decision.count)
        if (decision.withOpen or 0) > 0 then lines[#lines + 1] = L.WhyTakeOpen end
    elseif decision.kind == "drop" then lines[1] = L.WhyDrop
    elseif decision.kind == "dungeon" then lines[1] = L.WhyDungeon:format(decision.there or 0, decision.here or 0)
    elseif decision.kind == "wait" then lines[1] = L.WhyWait:format(decision.name)
    elseif decision.kind == "chain" then lines[1] = L.WhyChain:format(decision.after)
    else lines[1] = L.WhyFind end
    return table.concat(lines, "\n")
end
