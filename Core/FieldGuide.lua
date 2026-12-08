local _, addon = ...
-- Pure helpers for what FQN learns in the field and for group play: where quest mobs really
-- are, crowded camps, a time plan for the session, where to bind the hearthstone, gathering
-- tracking, a shared group route and who the group is waiting for.
-- Game APIs are passed in, so everything here is testable without the client.

local function Number(value)
    return type(value) == "number" and value == value and value > -math.huge and value < math.huge
end

---------------------------------------------------------------------------------------
-- Spawn memory: where an objective really made progress. Points within RADIUS (map units,
-- about 30-50 yards) merge; each objective keeps the LIMIT most confirmed points.
local Memory = {RADIUS = .012, LIMIT = 6, BONUS = 40}
addon.SpawnMemory = Memory

function Memory.New() return {quests = {}, version = 0} end

function Memory.Record(store, questID, index, point, now)
    if not (type(store) == "table" and type(store.quests) == "table" and Number(questID) and Number(index)
        and type(point) == "table" and Number(point.mapID) and Number(point.x) and Number(point.y)) then return false end
    if point.x <= 0 or point.y <= 0 or point.x >= 1 or point.y >= 1 then return false end
    local quest = store.quests[questID] or {}
    store.quests[questID] = quest
    local list = quest[index] or {}
    quest[index] = list
    local merged
    for _, known in ipairs(list) do
        if known.mapID == point.mapID and math.abs(known.x - point.x) <= Memory.RADIUS and math.abs(known.y - point.y) <= Memory.RADIUS then
            local n = math.min(known.n, 20)
            known.x, known.y = (known.x * n + point.x) / (n + 1), (known.y * n + point.y) / (n + 1)
            known.n, known.at, merged = known.n + 1, now or 0, true
            break
        end
    end
    if not merged then list[#list + 1] = {mapID = point.mapID, x = point.x, y = point.y, n = 1, at = now or 0} end
    if #list > Memory.LIMIT then
        table.sort(list, function(a, b) if a.n ~= b.n then return a.n > b.n end return a.at > b.at end)
        list[#list] = nil
    end
    store.version = (store.version or 0) + 1
    return true
end

-- Quest markers plus the learned points (flag learned, count seen). Cached until the markers
-- or the memory change, so caches keyed by marker lists keep working.
function Memory.Merge(markersByQuest, store, cache)
    if not (type(store) == "table" and type(store.quests) == "table" and next(store.quests) and markersByQuest) then return markersByQuest end
    cache = cache or {}
    if cache.source == markersByQuest and cache.version == store.version then return cache.result end
    local result = {}
    for questID, list in pairs(markersByQuest) do
        local learned = store.quests[questID]
        if learned and next(learned) then
            local copy, template = {}, {}
            for i, marker in ipairs(list) do
                copy[i] = marker
                if marker.objectiveIndex and not template[marker.objectiveIndex] then template[marker.objectiveIndex] = marker end
            end
            for index, points in pairs(learned) do
                -- Only objectives the quest still has targets for (open objectives).
                local like = template[index]
                for _, point in ipairs(like and points or {}) do
                    copy[#copy + 1] = {mapID = point.mapID, x = point.x, y = point.y, objectiveIndex = index,
                        learned = true, seen = point.n, objective = true, targetKind = like.targetKind,
                        npcID = like.npcID, spawnKey = like.spawnKey, notCombatSource = like.notCombatSource}
                end
            end
            result[questID] = copy
        else
            result[questID] = list
        end
    end
    cache.source, cache.version, cache.result = markersByQuest, store.version, result
    return result
end

-- Drops what belongs to quests no longer in the log (keeps the memory small).
function Memory.Prune(store, keep)
    if not (type(store) == "table" and type(store.quests) == "table" and type(keep) == "table") then return 0 end
    local removed = 0
    for questID in pairs(store.quests) do
        if not keep[questID] then store.quests[questID], removed = nil, removed + 1 end
    end
    if removed > 0 then store.version = (store.version or 0) + 1 end
    return removed
end

---------------------------------------------------------------------------------------
-- Crowded camp: several other players near the objective and no progress for a while.
local Crowd = {PLAYERS = 3, YARDS = 80, QUIET = 90, REPEAT = 600}
addon.CrowdCheck = Crowd

-- state: {since, questID, warned = {[questID] = time}}; input: questID, players, yards, progressed, now.
function Crowd.Check(state, input)
    if type(state) ~= "table" or type(input) ~= "table" then return false end
    state.warned = state.warned or {}
    local now = input.now or 0
    local near = input.questID and Number(input.yards) and input.yards <= Crowd.YARDS
    if not near or input.progressed or (input.players or 0) < Crowd.PLAYERS or state.questID ~= input.questID then
        state.questID, state.since = input.questID, near and (input.players or 0) >= Crowd.PLAYERS and not input.progressed and now or nil
        return false
    end
    state.since = state.since or now
    local last = state.warned[input.questID]
    if now - state.since >= Crowd.QUIET and not (last and now - last < Crowd.REPEAT) then
        state.warned[input.questID] = now
        return true
    end
    return false
end

---------------------------------------------------------------------------------------
-- Time plan for the session: "I have 45 minutes". Near the end FQN suggests the turn-ins and
-- logging out at an inn for rested XP.
local Budget = {TURN_IN = 60, RETURN = 180}
addon.TimeBudget = Budget

function Budget.Start(minutes, now)
    minutes = tonumber(minutes)
    if not minutes then return nil end
    minutes = math.max(5, math.min(240, math.floor(minutes)))
    return {untilTime = (now or 0) + minutes * 60, minutes = minutes}
end

-- "work" (time left), "wrapup" (go turn in and to the inn) or "over"; plus seconds left.
function Budget.Phase(budget, now, ready)
    if type(budget) ~= "table" or not Number(budget.untilTime) then return nil end
    local left = budget.untilTime - (now or 0)
    if left <= 0 then return "over", 0 end
    local needed = Budget.RETURN + Budget.TURN_IN * math.max(0, ready or 0)
    if left <= needed then return "wrapup", left end
    return "work", left
end

---------------------------------------------------------------------------------------
-- Where to bind the hearthstone: you quest in another zone than your inn, and the inn's zone
-- has little left for you.
local Bind = {HERE = 4, THERE = 1}
addon.BindAdvice = Bind

function Bind.Check(input)
    if type(input) ~= "table" or not (input.zone and input.hearthZone) or input.zone == input.hearthZone then return false end
    if input.city then return false end
    return (input.here or 0) >= Bind.HERE and (input.there or 0) <= Bind.THERE
end

---------------------------------------------------------------------------------------
-- Gathering: you know a gathering skill whose tracking is off.
local Gathering = {SPELLS = {{key = "mining", spell = 2580}, {key = "herbalism", spell = 2383}}}
addon.Gathering = Gathering

-- api: known(spellID) -> bool, active(spellID) -> bool|nil (nil = unknown). Returns the
-- keys of known gathering skills when none of them is tracked (only one tracking can be
-- active at a time, so one active gathering tracking is enough).
function Gathering.Missing(api)
    local missing = {}
    for _, entry in ipairs(Gathering.SPELLS) do
        if api.known(entry.spell) then
            local active = api.active(entry.spell)
            if active ~= false then return {} end
            missing[#missing + 1] = entry.key
        end
    end
    return missing
end

---------------------------------------------------------------------------------------
-- Group route: the quests you share with FQN group mates, in a short walking order.
local Route = {MAX = 12}
addon.GroupRoute = Route

-- mine: quests from the log; peers: GroupSync peers; position(questID) -> {x, y} world point
-- of the quest's current target or nil; start: your world position.
function Route.Build(mine, peers, position, start)
    local shared = {}
    for _, peer in pairs(peers or {}) do
        for _, quest in ipairs(peer.state and peer.state.quests or {}) do
            if quest.total == 0 or quest.done < quest.total then shared[quest.id] = (shared[quest.id] or 0) + 1 end
        end
    end
    local open = {}
    for _, quest in ipairs(mine or {}) do
        if shared[quest.id] then
            local point = position(quest.id)
            if point then open[#open + 1] = {id = quest.id, stage = quest.readyToTurnIn and "turnIn" or "objective",
                point = point, mates = shared[quest.id]} end
        end
    end
    local stops, here = {}, start
    while #open > 0 and #stops < Route.MAX do
        local best, bestDistance
        for index, stop in ipairs(open) do
            local distance = here and math.sqrt((stop.point.x - here.x) ^ 2 + (stop.point.y - here.y) ^ 2) or 0
            -- Objectives before turn-ins at a similar distance.
            if stop.stage == "turnIn" then distance = distance + 300 end
            if not bestDistance or distance < bestDistance or (distance == bestDistance and stop.id < open[best].id) then
                best, bestDistance = index, distance
            end
        end
        local stop = table.remove(open, best)
        stops[#stops + 1] = stop
        here = stop.point
    end
    return stops
end

---------------------------------------------------------------------------------------
-- Who the group waits for: dead, on a flight or far behind.
local Wait = {YARDS = 250}
addon.GroupWait = Wait

---------------------------------------------------------------------------------------
-- After a flight: which quest to suggest in the zone you landed in.
local Landing = {WAIT = 30}
addon.LandingPick = Landing

-- input: zone, previousZones = {[zone] = true} of the quest you flew for,
-- ranked = {{id, zones = {[zone] = true}}} in planning order. Returns "stay" when the
-- quest you flew for is here, the id of the best quest in the landing zone, or "none".
function Landing.Choose(input)
    if not input.zone then return nil end
    if input.previousZones and input.previousZones[input.zone] then return "stay" end
    for _, quest in ipairs(input.ranked or {}) do
        if quest.zones and quest.zones[input.zone] then return quest.id end
    end
    return "none"
end

-- mates: {{name, dead, flying, point = {x, y} or nil}}; me: world point. Returns the most
-- important entry {name, reason = "dead"|"flying"|"far", yards} or nil.
function Wait.Check(me, mates)
    local found
    local rank = {dead = 3, flying = 2, far = 1}
    for _, mate in ipairs(mates or {}) do
        local reason, yards
        if mate.dead then reason = "dead"
        elseif mate.flying then reason = "flying"
        elseif me and mate.point then
            yards = math.sqrt((mate.point.x - me.x) ^ 2 + (mate.point.y - me.y) ^ 2)
            if yards >= Wait.YARDS then reason = "far" end
        end
        if reason and (not found or rank[reason] > rank[found.reason]
            or (reason == found.reason and (yards or 0) > (found.yards or 0))) then
            found = {name = mate.name, reason = reason, yards = yards}
        end
    end
    return found
end
