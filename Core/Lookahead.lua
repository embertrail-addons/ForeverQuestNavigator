local _, addon = ...
-- Looking ahead while leveling (pure helpers; the game side is Core/NavigatorLookahead.lua):
-- quest chains worth finishing, small detours on the way, elite targets before you go, the
-- steps after a flight, a level goal for the week, quests to share with your FQN group and
-- the group leader's target.

local function Number(value)
    return type(value) == "number" and value == value and value > -math.huge and value < math.huge
end

---------------------------------------------------------------------------------------------
-- Quest chains: from a quest in your log, the follow-ups still to come and their XP.
local Chains = {LIMIT = 10, MAX_STEPS = 3, FACTOR = 2}
addon.Chains = Chains

-- nextOf(id) -> id of the follow-up or nil; xpOf(id) -> XP or nil. Returns {steps, xp}.
function Chains.Remaining(id, nextOf, xpOf)
    local steps, xp, seen, current = 0, 0, {[id] = true}, id
    for _ = 1, Chains.LIMIT do
        local following = nextOf(current)
        if not (Number(following) and following > 0) or seen[following] then break end
        seen[following] = true
        steps = steps + 1
        local value = xpOf(following)
        if Number(value) then xp = xp + value end
        current = following
    end
    return {steps = steps, xp = xp}
end

-- The chain most worth finishing: at most MAX_STEPS follow-ups that together give at least
-- FACTOR times your usual turn-in. quests = {{id, title, xp}}. Returns {id, title, steps, xp}.
function Chains.Pick(quests, nextOf, xpOf, usualXP)
    local best
    local floor = Chains.FACTOR * (Number(usualXP) and usualXP or 0)
    for _, quest in ipairs(quests or {}) do
        local rest = Chains.Remaining(quest.id, nextOf, xpOf)
        if rest.steps >= 1 and rest.steps <= Chains.MAX_STEPS then
            local total = rest.xp + (Number(quest.xp) and quest.xp or 0)
            if total >= floor and (not best or total > best.xp) then
                best = {id = quest.id, title = quest.title, steps = rest.steps, xp = total}
            end
        end
    end
    return best
end

---------------------------------------------------------------------------------------------
-- Detours: an objective of another quest close to your way. candidates = {{id, title,
-- marker, left}}; distance(a, b) -> yards. Returns {id, title, extra, left} for the cheapest
-- detour of at most MAX_EXTRA yards that lies before the target.
local Detour = {MAX_EXTRA = 80}
addon.Detour = Detour

function Detour.Best(player, target, candidates, distance)
    if not (player and target) then return nil end
    local direct = distance(player, target)
    if not Number(direct) or direct < 100 then return nil end
    local best
    for _, candidate in ipairs(candidates or {}) do
        local toIt = distance(player, candidate.marker)
        local onward = toIt and distance(candidate.marker, target)
        if Number(toIt) and Number(onward) and toIt < direct then
            local extra = toIt + onward - direct
            if extra <= Detour.MAX_EXTRA and (not best or extra < best.extra) then
                best = {id = candidate.id, title = candidate.title, extra = math.max(0, math.floor(extra / 10 + .5) * 10), left = candidate.left}
            end
        end
    end
    return best
end

---------------------------------------------------------------------------------------------
-- Elite targets: alone and not clearly above the quest's level.
function addon.EliteRisk(quest, grouped, level)
    if not quest or quest.readyToTurnIn or grouped then return false end
    if not (quest.elite or quest.group) then return false end
    return not (Number(level) and Number(quest.level) and level >= quest.level + 3)
end

---------------------------------------------------------------------------------------------
-- After the flight: the next steps of the ranking. Returns "1. A · 2. B (turn in) · 3. C".
function addon.FlightPreview(ranked, limit)
    local L, parts = addon.L, {}
    for _, quest in ipairs(ranked or {}) do
        if #parts >= (limit or 3) then break end
        local title = quest.title or L.QuestNumber:format(quest.id)
        parts[#parts + 1] = (#parts + 1) .. ". " .. (quest.readyToTurnIn and L.FlightPreviewTurnIn:format(title) or title)
    end
    return #parts > 0 and L.FlightPreview:format(table.concat(parts, " · ")) or nil
end

---------------------------------------------------------------------------------------------
-- Level goal for the week: goal = {level, until (clock)}. input = {need (XP), perHour,
-- minutesPerDay, days (left, today included)}. Returns {perDay (minutes needed a day),
-- onTrack, hours (in all)}.
local Week = {}
addon.WeekGoal = Week

-- Days left until the end of Sunday, today included (date table: wday 1 = Sunday).
function Week.DaysToSunday(wday)
    if not Number(wday) then return 7 end
    return (1 - wday) % 7 + 1
end

function Week.Plan(input)
    if not (input and Number(input.need) and Number(input.perHour) and input.perHour > 0 and Number(input.days) and input.days > 0) then return nil end
    local hours = math.max(0, input.need) / input.perHour
    local perDay = math.ceil(hours * 60 / input.days)
    local usual = Number(input.minutesPerDay) and input.minutesPerDay or nil
    local onTrack
    if usual ~= nil then onTrack = usual >= perDay end
    return {perDay = perDay, hours = hours, onTrack = onTrack, usual = usual}
end

function Week.Describe(goal, plan)
    local L = addon.L
    if not (goal and plan) then return nil end
    local need = addon.XPPace.Duration(plan.perDay)
    if plan.onTrack == true then return L.WeekGoalOnTrack:format(goal.level, need) end
    if plan.onTrack == false then return L.WeekGoalBehind:format(goal.level, need, addon.XPPace.Duration(plan.usual)) end
    return L.WeekGoalNeed:format(goal.level, need)
end

-- Minutes played per day over the last `days` days from the session history.
function Week.MinutesPerDay(history, clock, days)
    days = days or 7
    if not Number(clock) then return nil end
    local seconds, any = 0, false
    for _, entry in ipairs(type(history) == "table" and history or {}) do
        if type(entry) == "table" and Number(entry.ended) and Number(entry.seconds) and clock - entry.ended <= days * 86400 then
            seconds, any = seconds + entry.seconds, true
        end
    end
    return any and math.floor(seconds / 60 / days + .5) or nil
end

---------------------------------------------------------------------------------------------
-- Group: quests your FQN mates have that you can take here, and the leader's target.
local Group = {}
addon.GroupMatch = Group

-- peers = GroupSync.peers; available = {[id] = title} (takeable for you here); mine = {[id] = true}.
-- Returns {{id, title, members = {names}}} sorted by how many mates have it.
function Group.Match(peers, available, mine)
    local byID = {}
    for name, peer in pairs(peers or {}) do
        for _, quest in ipairs(peer.state and peer.state.quests or {}) do
            if available[quest.id] and not mine[quest.id] then
                local entry = byID[quest.id] or {id = quest.id, title = available[quest.id], members = {}}
                entry.members[#entry.members + 1] = name
                byID[quest.id] = entry
            end
        end
    end
    local list = {}
    for _, entry in pairs(byID) do table.sort(entry.members) list[#list + 1] = entry end
    table.sort(list, function(a, b)
        if #a.members ~= #b.members then return #a.members > #b.members end
        return a.id < b.id
    end)
    return list
end

function Group.Describe(list)
    local L = addon.L
    if not (list and list[1]) then return nil end
    local parts = {}
    for index, entry in ipairs(list) do
        if index > 3 then break end
        parts[#parts + 1] = entry.title .. " (" .. table.concat(entry.members, ", ") .. ")"
    end
    return L.GroupMatchLine:format(#list, table.concat(parts, ", "))
end

-- isLeader(name) -> bool; eligible = {[id] = true}. Returns the leader's target when you
-- have that quest too.
function Group.LeaderTarget(peers, isLeader, eligible)
    for name, peer in pairs(peers or {}) do
        local target = peer.state and peer.state.target
        if target and eligible[target] and isLeader(name) then return target, name end
    end
    return nil
end
