local _, addon = ...
-- Navi: the fastest way to a target on the same continent. Walk directly, or walk to a known
-- flight master, fly to the flight point nearest the target and walk the rest; a ready
-- hearthstone can replace the first walk. Pure: positions are world coordinates {x, y} in
-- yards of one continent; flight times come from own flights or an estimate.
local Route = {}
addon.RoutePlanner = Route

-- Taxis fly about 30 yards per second on a winding path; boarding and landing take a moment.
Route.TAXI_YARDS_PER_SECOND, Route.TAXI_DETOUR, Route.BOARDING = 30, 1.25, 15
Route.HEARTH_SECONDS = 25
-- A flight must save at least a minute and 15 % of the direct way to be worth the detour.
Route.MIN_SAVING, Route.MIN_SHARE, Route.MIN_YARDS = 60, .15, 800
-- The way you are already following keeps a small bonus so the advice does not flip back and forth.
Route.STICKY_SECONDS = 20
Route.CANDIDATES = 3

local function Number(value) return type(value) == "number" and value == value and value > -math.huge and value < math.huge end
local function Distance(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2) end
Route.Distance = Distance

function Route.Key(fromID, toID) return tostring(fromID) .. ">" .. tostring(toID) end

-- Seconds for a flight between two nodes: what you measured before, else the straight
-- distance with the detour factor learned from your flights. Second result: measured.
function Route.FlightSeconds(from, to, store)
    local learned = store and store.flights and store.flights[Route.Key(from.id, to.id)]
    if Number(learned) and learned > 0 then return learned, true end
    local factor = store and Number(store.factor) and store.factor or Route.TAXI_DETOUR
    return Route.BOARDING + Distance(from, to) * factor / Route.TAXI_YARDS_PER_SECOND, false
end

-- Records a finished flight (seconds from take-off to landing) and refines the detour factor.
function Route.Learn(store, from, to, seconds)
    if not (store and from and to and Number(seconds)) or seconds < 10 or seconds > 1800 or from.id == to.id then return false end
    store.flights = store.flights or {}
    store.flights[Route.Key(from.id, to.id)] = math.floor(seconds + .5)
    local straight = Distance(from, to)
    if straight > 200 then
        local factor = math.max(1, math.min(3, (seconds - Route.BOARDING) * Route.TAXI_YARDS_PER_SECOND / straight))
        store.factor = Number(store.factor) and (store.factor * .7 + factor * .3) or factor
    end
    return true
end

local function Nearest(nodes, point, count)
    local list = {}
    for _, node in ipairs(nodes or {}) do list[#list + 1] = {node = node, yards = Distance(point, node)} end
    table.sort(list, function(a, b) if a.yards ~= b.yards then return a.yards < b.yards end return tostring(a.node.id) < tostring(b.node.id) end)
    local result = {}
    for index = 1, math.min(count, #list) do result[index] = list[index] end
    return result
end
Route.Nearest = Nearest

-- t = {player, target, nodes = {{id, name, x, y}}, pace (yards per second), store (learned flights),
--   hearth = {x, y, name} when the hearthstone is ready, prefer = key of the way you follow}.
-- Returns {kind = "direct"|"flight"|"hearth", key, seconds, directSeconds, origin, landing,
--   steps = {{kind = "walk"|"hearth"|"fly", to, from, seconds, yards, learned}}}.
function Route.Plan(t)
    local pace = Number(t.pace) and t.pace > 0 and t.pace or 7
    local directYards = Distance(t.player, t.target)
    local direct = {kind = "direct", key = "direct", seconds = directYards / pace,
        steps = {{kind = "walk", to = t.target, yards = directYards, seconds = directYards / pace}}}
    direct.directSeconds = direct.seconds
    if directYards < Route.MIN_YARDS then return direct end
    local candidates = {direct}
    -- Ways to reach a flight master: walk to one of the nearest, or hearth to the inn first.
    local starts = {}
    for _, entry in ipairs(Nearest(t.nodes, t.player, Route.CANDIDATES)) do
        starts[#starts + 1] = {node = entry.node, seconds = entry.yards / pace,
            steps = {{kind = "walk", to = entry.node, yards = entry.yards, seconds = entry.yards / pace}}}
    end
    if t.hearth and Number(t.hearth.x) and Number(t.hearth.y) then
        local walk = Distance(t.hearth, t.target)
        candidates[#candidates + 1] = {kind = "hearth", key = "hearth", seconds = Route.HEARTH_SECONDS + walk / pace,
            steps = {{kind = "hearth", to = t.hearth, seconds = Route.HEARTH_SECONDS},
                {kind = "walk", to = t.target, yards = walk, seconds = walk / pace}}}
        local inn = Nearest(t.nodes, t.hearth, 1)[1]
        if inn and inn.yards <= 400 then
            starts[#starts + 1] = {node = inn.node, hearth = true, seconds = Route.HEARTH_SECONDS + inn.yards / pace,
                steps = {{kind = "hearth", to = t.hearth, seconds = Route.HEARTH_SECONDS},
                    {kind = "walk", to = inn.node, yards = inn.yards, seconds = inn.yards / pace}}}
        end
    end
    for _, start in ipairs(starts) do
        for _, landing in ipairs(Nearest(t.nodes, t.target, Route.CANDIDATES)) do
            if landing.node.id ~= start.node.id then
                local fly, learned = Route.FlightSeconds(start.node, landing.node, t.store)
                local walk = landing.yards / pace
                local steps = {}
                for index, step in ipairs(start.steps) do steps[index] = step end
                steps[#steps + 1] = {kind = "fly", from = start.node, to = landing.node, seconds = fly, learned = learned}
                steps[#steps + 1] = {kind = "walk", to = t.target, yards = landing.yards, seconds = walk}
                candidates[#candidates + 1] = {kind = "flight", key = (start.hearth and "h" or "") .. Route.Key(start.node.id, landing.node.id),
                    seconds = start.seconds + fly + walk, origin = start.node, landing = landing.node, steps = steps}
            end
        end
    end
    local best, bestScore
    for _, candidate in ipairs(candidates) do
        local score = candidate.seconds - (candidate.key == t.prefer and Route.STICKY_SECONDS or 0)
        -- Anything but the direct way has to save enough to be worth it.
        local saving = direct.seconds - candidate.seconds
        local worth = candidate == direct or (saving >= Route.MIN_SAVING and saving >= direct.seconds * Route.MIN_SHARE)
        if worth and (not bestScore or score < bestScore) then best, bestScore = candidate, score end
    end
    best.directSeconds = direct.seconds
    return best
end

-- An unknown flight point close to the target or right on the direct way: worth picking up.
function Route.PickUp(player, target, unknown, limit)
    limit = limit or 300
    local length = Distance(player, target)
    local best, bestYards
    for _, node in ipairs(unknown or {}) do
        local yards = Distance(node, target)
        if length > 0 and yards > limit then
            -- Distance from the straight line player -> target, only between both ends.
            local dx, dy = target.x - player.x, target.y - player.y
            local along = ((node.x - player.x) * dx + (node.y - player.y) * dy) / (length * length)
            if along > 0 and along < 1 then
                yards = math.abs((node.x - player.x) * dy - (node.y - player.y) * dx) / length
            end
        end
        if yards <= limit and (not bestYards or yards < bestYards) then best, bestYards = node, yards end
    end
    return best
end

-- Status line for the first step of a plan; minutes are rounded up.
function Route.Describe(plan, L)
    if not plan or plan.kind == "direct" then return end
    local minutes = math.max(1, math.ceil(plan.seconds / 60))
    local first = plan.steps[1]
    local fly
    for _, step in ipairs(plan.steps) do if step.kind == "fly" then fly = step end end
    if first.kind == "hearth" then
        if fly then return L.NaviHearthFly:format(fly.to.name or "?", minutes) end
        return L.NaviHearth:format(minutes)
    end
    if fly then return L.NaviToFlight:format(fly.from.name or "?", fly.to.name or "?", minutes) end
end
