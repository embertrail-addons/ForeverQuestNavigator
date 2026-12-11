local _, addon = ...
-- Where to quest next and which quests to accept. Pure functions on the zone atlas:
--   Pickup(quest, ctx)        verdict for one available quest (take / group / later / skip)
--   PickupList(quests, ctx)   verdicts for a zone's quests, "take" limited to free log slots
--   ZoneValue(zone, ctx)      XP of worthwhile quests there and XP per hour incl. travel
--   Compare(zones, ctx)       this zone against the best other one; switch = true when
--                             staying clearly gives much less
--   FirstStop(givers)         densest group of quest givers (where to start)
local Advice = {MINUTES_PER_QUEST = 6, TRAVEL_SAME = 6, TRAVEL_OTHER = 15, SWITCH_RATIO = .35, MIN_QUESTS = 6}
addon.ZoneAdvice = Advice

local function Number(value) return type(value) == "number" and value == value and value > -math.huge and value < math.huge end

-- Travel time in minutes and how: t = {here, sameContinent, yards (to the zone centre),
-- flight (name of a known flight point in the zone), pace (your yards per minute)}.
-- Another continent: ship or zeppelin, then a flight or a walk. Returns minutes, kind.
Advice.SHIP_MINUTES, Advice.TAXI_YARDS_PER_MINUTE, Advice.RUN_YARDS_PER_MINUTE = 8, 1800, 420
function Advice.TravelMinutes(t)
    if not t or t.here then return 0, "here" end
    if not t.sameContinent then return Advice.SHIP_MINUTES + (t.flight and 3 or 8), "ship" end
    local yards = Number(t.yards) and t.yards or 2500
    if t.flight then return math.max(2, math.floor(yards / Advice.TAXI_YARDS_PER_MINUTE + 1.5)), "flight" end
    local pace = Number(t.pace) and t.pace > 0 and t.pace or Advice.RUN_YARDS_PER_MINUTE
    return math.max(1, math.floor(yards / pace + .5)), "walk"
end

-- Classic quest XP shrinks once the quest is 6+ levels below you.
function Advice.LevelFactor(questLevel, playerLevel)
    if not (Number(questLevel) and Number(playerLevel)) then return 1 end
    local below = playerLevel - questLevel
    if below <= 5 then return 1 end
    return ({[6] = .8, [7] = .6, [8] = .4, [9] = .2})[below] or .1
end

-- Rough XP when Questie has no estimate (about 65 XP per quest level).
function Advice.EstimateXP(questLevel, playerLevel)
    if not Number(questLevel) then return 0 end
    return math.floor(math.max(1, questLevel) * 65 * Advice.LevelFactor(questLevel, playerLevel))
end

-- quest = {id, level, xp (from Questie, may be nil), tag ("group"/"dungeon"/nil), chain (true when a
-- follow-up exists)}; ctx = {level, grouped}. Returns verdict, score, reason.
function Advice.Pickup(quest, ctx)
    local level = ctx and ctx.level
    if quest.tag == "dungeon" then return "skip", 0, "dungeon" end
    local xp = Number(quest.xp) and quest.xp or Advice.EstimateXP(quest.level, level)
    if Number(quest.level) and Number(level) then
        if quest.level >= level + 4 then return "later", 0, "hard" end
        if level - quest.level >= 8 then return "skip", 0, "gray" end
    end
    if quest.tag == "group" and not (ctx and ctx.grouped) then return "group", xp, "group" end
    local score = math.floor(xp * (quest.chain and 1.15 or 1) + .5)
    return "take", score, quest.chain and "chain" or "xp"
end

-- Verdicts for a list of quests, best first. "take" beyond the free log slots becomes "room".
function Advice.PickupList(quests, ctx)
    local list = {}
    for _, quest in ipairs(quests or {}) do
        local verdict, score, reason = Advice.Pickup(quest, ctx)
        list[#list + 1] = {quest = quest, verdict = verdict, score = score, reason = reason}
    end
    local order = {take = 1, group = 2, later = 3, skip = 4}
    table.sort(list, function(a, b)
        if a.verdict ~= b.verdict then return order[a.verdict] < order[b.verdict] end
        if a.score ~= b.score then return a.score > b.score end
        return (a.quest.id or 0) < (b.quest.id or 0)
    end)
    local free = ctx and ctx.free
    if Number(free) then
        local taken = 0
        for _, entry in ipairs(list) do
            if entry.verdict == "take" then
                taken = taken + 1
                if taken > free then entry.verdict = "room" end
            end
        end
    end
    return list
end

-- zone = atlas zone with .pickups (quest list for Pickup) ; ctx = {level, grouped, current (zone id),
-- continent (of the player), logXP = {[zoneID] = {xp, quests}}}. Returns {zone, xp, quests,
-- minutes, perHour, take}.
function Advice.ZoneValue(zone, ctx)
    local xp, quests, take = 0, 0, 0
    for _, entry in ipairs(Advice.PickupList(zone.pickups, {level = ctx.level, grouped = ctx.grouped})) do
        if entry.verdict == "take" then xp, quests, take = xp + entry.score, quests + 1, take + 1 end
    end
    local log = ctx.logXP and ctx.logXP[zone.id]
    if log then xp, quests = xp + (log.xp or 0), quests + (log.quests or 0) end
    -- Group: quests your FQN group mates have there make the zone better for all of you.
    local group = ctx.group and ctx.group[zone.id] or 0
    if group > 0 then xp = xp + group * Advice.EstimateXP(ctx.level, ctx.level) * .5 end
    local travel, kind, node = 0, "here", nil
    if zone.id ~= ctx.current then
        if ctx.travel then travel, kind, node = ctx.travel(zone)
        else
            travel = (ctx.continent and zone.continent ~= ctx.continent) and Advice.TRAVEL_OTHER or Advice.TRAVEL_SAME
            kind = travel == Advice.TRAVEL_OTHER and "ship" or "walk"
        end
    end
    local minutes = quests * Advice.MINUTES_PER_QUEST + travel
    return {zone = zone, xp = math.floor(xp), quests = quests, take = take, minutes = minutes,
        travel = {minutes = travel, kind = kind, node = node}, group = group,
        perHour = minutes > 0 and math.floor(xp * 60 / minutes) or 0}
end

-- A dungeon run with your group: its quests in your log and the fitting ones still to pick
-- up, a third more for the mobs, and DUNGEON_MINUTES for the run. Only dungeons whose
-- recommended level is between six below and three above you. Returns a value or nil.
Advice.DUNGEON_MINUTES = 45
function Advice.DungeonValue(zone, ctx)
    local Facts = addon.ZoneFacts
    local recommended = Facts and Facts.Dungeon(zone, ctx.faction)
    if not (Number(recommended) and Number(ctx.level)) or recommended > ctx.level + 3 or recommended < ctx.level - 6 then return end
    local xp, quests = 0, 0
    for _, quest in ipairs(zone.logList or {}) do
        xp, quests = xp + Advice.EstimateXP(quest.level or recommended, ctx.level), quests + 1
    end
    for _, quest in ipairs(zone.available or {}) do
        if quest.fits then xp, quests = xp + Advice.EstimateXP(quest.level or recommended, ctx.level), quests + 1 end
    end
    if quests == 0 then return end
    xp = math.floor(xp * 1.3)
    local minutes = Advice.DUNGEON_MINUTES + Advice.TRAVEL_SAME
    return {zone = zone, xp = xp, quests = quests, take = quests, minutes = minutes, dungeon = true, recommended = recommended,
        travel = {minutes = Advice.TRAVEL_SAME, kind = "walk"}, group = 0, perHour = math.floor(xp * 60 / minutes)}
end

-- Returns {current = value or nil, best = value or nil, switch = bool, ranked = {...}}.
-- With ctx.grouped, dungeon runs are ranked too (never as the zone to switch to).
function Advice.Compare(zones, ctx)
    local ranked, current = {}, nil
    for _, zone in ipairs(zones or {}) do
        local hostile = ctx.hostile ~= nil and ctx.hostile(zone)
        if zone.dungeon and ctx.grouped and not hostile then
            local value = Advice.DungeonValue(zone, ctx)
            if value then ranked[#ranked + 1] = value end
        elseif not zone.dungeon and not hostile and (zone.id == ctx.current or (zone.fitting or 0) > 0 or (ctx.logXP and ctx.logXP[zone.id])) then
            local value = Advice.ZoneValue(zone, ctx)
            if zone.id == ctx.current then current = value end
            if value.quests > 0 then ranked[#ranked + 1] = value end
        end
    end
    table.sort(ranked, function(a, b)
        if a.perHour ~= b.perHour then return a.perHour > b.perHour end
        return a.zone.name < b.zone.name
    end)
    local best
    for _, value in ipairs(ranked) do if value.zone.id ~= ctx.current and not value.dungeon then best = value break end end
    local switch = best ~= nil and best.quests >= Advice.MIN_QUESTS
        and (current == nil or current.xp < best.xp * Advice.SWITCH_RATIO)
    return {current = current, best = best, switch = switch, ranked = ranked}
end

-- givers = {{questID, title, mapID, x, y}}: the giver with the most others within `radius`
-- (map units, default .06). Returns {mapID, x, y, count, titles} or nil.
function Advice.FirstStop(givers, radius)
    radius = radius or .06
    local best
    for _, giver in ipairs(givers or {}) do
        local near = {}
        for _, other in ipairs(givers) do
            if other.mapID == giver.mapID and (other.x - giver.x) ^ 2 + (other.y - giver.y) ^ 2 <= radius * radius then
                near[#near + 1] = other.title
            end
        end
        if not best or #near > best.count then
            best = {mapID = giver.mapID, x = giver.x, y = giver.y, count = #near, titles = near, npc = giver.npc}
        end
    end
    return best
end

-- Short texts.
function Advice.Describe(result)
    local L = addon.L
    if not (result and result.best) then return end
    local best, current = result.best, result.current
    local here = current and L.AdviceHere:format(current.zone.name, current.quests, current.xp) or nil
    local there = L.AdviceThere:format(best.zone.name, best.take, best.xp)
    return there, here
end

function Advice.VerdictText(verdict) return addon.L["Pickup_" .. verdict] end

-- The road to the level cap in blocks of `size` levels (default 4): for each block the two
-- zones whose own range covers it with the most quests left (no hostile zones, no cities),
-- the dungeons whose recommended level falls into it, and hours at `perHour` XP.
-- ctx = {level, xp, maxLevel, perHour, faction}. Returns {{from, to, zones, dungeons, hours}}.
function Advice.Roadmap(zones, ctx)
    local Facts = addon.ZoneFacts
    local road = {}
    if not (Facts and Number(ctx.level)) then return road end
    local size, cap = ctx.size or 4, ctx.maxLevel or 60
    local from = ctx.level
    while from < cap do
        local to = math.min(cap, from + size)
        local middle = (from + to) / 2
        local candidates = {}
        for _, zone in ipairs(zones or {}) do
            local facts = not zone.dungeon and Facts.Zone(zone)
            if facts and facts.min and not facts.city and not Facts.Hostile(zone, ctx.faction)
                and facts.min <= middle and facts.max >= middle then
                candidates[#candidates + 1] = {zone = zone, left = (zone.total or 0) - (zone.completed or 0)}
            end
        end
        table.sort(candidates, function(a, b) if a.left ~= b.left then return a.left > b.left end return a.zone.name < b.zone.name end)
        local picked = {}
        for index = 1, math.min(2, #candidates) do picked[index] = candidates[index].zone end
        local dungeons = {}
        for _, dungeon in ipairs(Facts.DungeonsFor(middle, ctx.faction, ctx.names)) do
            if dungeon.level >= from and dungeon.level < to then dungeons[#dungeons + 1] = dungeon end
        end
        local xp = Facts.XPBetween(from, from == ctx.level and ctx.xp or 0, to)
        road[#road + 1] = {from = from, to = to, zones = picked, dungeons = dungeons,
            hours = Number(ctx.perHour) and ctx.perHour > 0 and xp / ctx.perHour or nil}
        from = to
    end
    return road
end

-- Order for a turn-in round: start with the closest stop, then always the nearest from the
-- last one. points = {{key, yards (from you), point}}; distance(a, b) -> yards or nil.
-- hearth = {point, far = yards}: a stop farther than `far` that lies within 300 yards of your
-- hearthstone goes last and is marked (use the hearthstone for it). Returns the keys in order
-- and the key to reach by hearthstone (or nil).
function Advice.RoundOrder(points, distance, hearth)
    local left, order = {}, {}
    for _, entry in ipairs(points or {}) do left[#left + 1] = entry end
    local byHearth
    if hearth and hearth.point and distance then
        for index, entry in ipairs(left) do
            local near = entry.point and distance(entry.point, hearth.point)
            if Number(near) and near <= 300 and Number(entry.yards) and entry.yards > (hearth.far or 1500) then
                byHearth = table.remove(left, index)
                break
            end
        end
    end
    local previous
    while #left > 0 do
        local best, cost
        for index, entry in ipairs(left) do
            local yards = previous and entry.point and previous.point and distance and distance(previous.point, entry.point)
            if not Number(yards) then yards = entry.yards end
            if Number(yards) and (not cost or yards < cost) then best, cost = index, yards end
        end
        best = best or 1
        previous = table.remove(left, best)
        order[#order + 1] = previous.key
    end
    if byHearth then order[#order + 1] = byHearth.key end
    return order, byHearth and byHearth.key or nil
end
