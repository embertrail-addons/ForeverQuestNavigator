local _, addon = ...
-- Pure helpers for the way there: learned ways (where you really walked), the trail on
-- the minimap, danger on the way (high-level zones, places you died), spoken directions
-- and the pace of a quest (time left, learned drop rates). No frames, no game state:
-- callers pass everything in. Wired by Core/NavigatorWays.lua.

local function Distance(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2) end

---------------------------------------------------------------------------------------
-- Learned ways: cells of 15 yards you walked through, linked to the cells you came from.
-- The arrow follows them when your own way to the target is clearly longer than the
-- straight line (a pass, a bridge, a cave entrance, a ramp).
local Ways = {CELL = 15, LIMIT = 25000, NEAR = 4, MAX_EXPAND = 5000, LEAD = 45, DETOUR = 1.25, MAX_DETOUR = 5}
addon.Ways = Ways

function Ways.New() return {cells = {}, count = 0} end

function Ways.Key(continent, cx, cy) return continent .. ":" .. cx .. ":" .. cy end

local parsed = {} -- at most LIMIT cells
local function Parse(key)
    local cell = parsed[key]
    if not cell then
        local continent, cx, cy = key:match("^(-?%d+):(-?%d+):(-?%d+)$")
        cell = {continent = tonumber(continent), cx = tonumber(cx), cy = tonumber(cy)}
        parsed[key] = cell
    end
    return cell
end
Ways.Parse = Parse

local function CellOf(point)
    return math.floor(point.x / Ways.CELL), math.floor(point.y / Ways.CELL)
end

local function Center(cell) return {x = (cell.cx + .5) * Ways.CELL, y = (cell.cy + .5) * Ways.CELL} end
Ways.Center = Center

-- point = {continent, x, y} in world yards; last = what the previous call returned.
-- Steps of at most two cells are linked (a teleport, a flight or a loading screen is not).
function Ways.Record(store, point, last)
    if not (store and type(store.cells) == "table" and point and point.continent) then return last end
    local cx, cy = CellOf(point)
    if last and last.continent == point.continent and last.cx == cx and last.cy == cy then return last end
    local key = Ways.Key(point.continent, cx, cy)
    local current = {continent = point.continent, cx = cx, cy = cy, key = key}
    if not (last and last.continent == point.continent and math.abs(last.cx - cx) <= 2 and math.abs(last.cy - cy) <= 2) then
        return current
    end
    local cells = store.cells
    for _, entry in ipairs({key, last.key}) do
        if not cells[entry] then
            if (store.count or 0) >= Ways.LIMIT then return current end
            cells[entry] = {}
            store.count = (store.count or 0) + 1
        end
    end
    cells[key][last.key] = true
    cells[last.key][key] = true
    return current
end

-- Nearest walked cell within NEAR cells of a point.
local function Nearest(cells, continent, point)
    local cx, cy = CellOf(point)
    local best, bestDistance
    for dx = -Ways.NEAR, Ways.NEAR do
        for dy = -Ways.NEAR, Ways.NEAR do
            local key = Ways.Key(continent, cx + dx, cy + dy)
            if cells[key] then
                local distance = Distance(Center(Parse(key)), point)
                if not bestDistance or distance < bestDistance then best, bestDistance = key, distance end
            end
        end
    end
    return best, bestDistance
end

-- Small binary heap for the search.
local function Push(heap, key, cost)
    heap[#heap + 1] = {key = key, cost = cost}
    local index = #heap
    while index > 1 do
        local parent = math.floor(index / 2)
        if heap[parent].cost <= heap[index].cost then break end
        heap[parent], heap[index] = heap[index], heap[parent]
        index = parent
    end
end
local function Pop(heap)
    local top = heap[1]
    local last = table.remove(heap)
    if #heap > 0 then
        heap[1] = last
        local index = 1
        while true do
            local left, right, smallest = index * 2, index * 2 + 1, index
            if heap[left] and heap[left].cost < heap[smallest].cost then smallest = left end
            if heap[right] and heap[right].cost < heap[smallest].cost then smallest = right end
            if smallest == index then break end
            heap[index], heap[smallest] = heap[smallest], heap[index]
            index = smallest
        end
    end
    return top
end

-- Your own way from `from` to `to` (world points on one continent). avoid(cell) returns
-- extra yards for a cell (places you died). Returns {point = where the arrow should lead
-- now, length = yards of the whole way, keys = the cells} when the way is clearly longer
-- than the straight line, else nil (the straight line is fine or nothing is known).
function Ways.Steer(store, from, to, avoid)
    if not (store and store.cells and from and to and from.continent) then return nil end
    local straight = Distance(from, to)
    if straight < 60 or straight > 3000 then return nil end
    local cells = store.cells
    local start, startGap = Nearest(cells, from.continent, from)
    local goal, goalGap = Nearest(cells, from.continent, to)
    if not (start and goal) or start == goal then return nil end
    local goalCenter = Center(Parse(goal))
    local cost, previous, closed, heap, expanded = {[start] = 0}, {}, {}, {}, 0
    Push(heap, start, Distance(Center(Parse(start)), goalCenter))
    while #heap > 0 and expanded < Ways.MAX_EXPAND do
        local node = Pop(heap)
        local key = node.key
        if key == goal then break end
        if not closed[key] then
            closed[key] = true
            expanded = expanded + 1
            local here = Center(Parse(key))
            for neighbour in pairs(cells[key] or {}) do
                if not closed[neighbour] then
                    local there = Center(Parse(neighbour))
                    local step = Distance(here, there) + (avoid and avoid(Parse(neighbour)) or 0)
                    local total = cost[key] + step
                    if not cost[neighbour] or total < cost[neighbour] then
                        cost[neighbour], previous[neighbour] = total, key
                        Push(heap, neighbour, total + Distance(there, goalCenter))
                    end
                end
            end
        end
    end
    if not cost[goal] then return nil end
    local keys, key = {}, goal
    while key do table.insert(keys, 1, key) key = previous[key] end
    local length = startGap + goalGap
    for index = 2, #keys do length = length + Distance(Center(Parse(keys[index - 1])), Center(Parse(keys[index]))) end
    if length <= straight * Ways.DETOUR or length > straight * Ways.MAX_DETOUR then return nil end
    -- Lead LEAD yards ahead along the way (never the cell you stand in).
    local walked, point = startGap, Center(Parse(keys[#keys]))
    for index = 2, #keys do
        walked = walked + Distance(Center(Parse(keys[index - 1])), Center(Parse(keys[index])))
        if walked >= Ways.LEAD then point = Center(Parse(keys[index])) break end
    end
    return {point = point, length = length, keys = keys}
end

---------------------------------------------------------------------------------------
-- Trail on the minimap: up to COUNT dots every STEP yards along the way ahead.
local Trail = {COUNT = 5, STEP = 20}
addon.Trail = Trail

-- from: world point; path: list of world points to follow (the last one is the target).
-- Returns offsets {east, north} in yards from you.
function Trail.Dots(from, path)
    local dots = {}
    if not (from and path and #path > 0) then return dots end
    local here, wanted, index = {x = from.x, y = from.y}, Trail.STEP, 1
    local walked = 0
    while #dots < Trail.COUNT and path[index] do
        local there = path[index]
        local length = Distance(here, there)
        if walked + length >= wanted and length > 0 then
            local part = (wanted - walked) / length
            local point = {x = here.x + (there.x - here.x) * part, y = here.y + (there.y - here.y) * part}
            -- World x points north, world y points west.
            dots[#dots + 1] = {east = from.y - point.y, north = point.x - from.x}
            walked, here, wanted = wanted, point, wanted + Trail.STEP
        else
            walked = walked + length
            here = there
            index = index + 1
        end
    end
    return dots
end

-- Minimap pixels for a dot: diameter in yards by zoom level (outdoors / indoors).
Trail.OUTDOOR = {466.67, 400, 333.33, 266.67, 200, 133.33}
Trail.INDOOR = {300, 240, 180, 120, 80, 50}
function Trail.Pixel(dot, zoom, indoor, width, facing, rotating)
    local diameter = (indoor and Trail.INDOOR or Trail.OUTDOOR)[(zoom or 0) + 1] or Trail.OUTDOOR[1]
    local scale = (width or 140) / diameter
    local east, north = dot.east, dot.north
    if rotating and facing then
        -- The map turns with you: rotate the offset by your facing.
        local sine, cosine = math.sin(facing), math.cos(facing)
        east, north = east * cosine + north * sine, north * cosine - east * sine
    end
    local x, y = east * scale, north * scale
    if math.sqrt(x * x + y * y) > (width or 140) / 2 - 6 then return nil end
    return x, y
end

---------------------------------------------------------------------------------------
-- Danger: zones on the way far above your level and places where you died.
local Danger = {ABOVE = 4, MERGE = 25, LIMIT = 60, NEAR = 60, AVOID = 30, PENALTY = 200}
addon.Danger = Danger

-- zones: zone facts in walking order {name, min, max, city}. The first zone whose lowest
-- level is ABOVE levels over yours, or nil.
function Danger.RouteZone(zones, level)
    if type(level) ~= "number" then return nil end
    for _, zone in ipairs(zones or {}) do
        if not zone.city and type(zone.min) == "number" and zone.min >= level + Danger.ABOVE then return zone end
    end
end

-- Remembers a death; spots closer than MERGE yards are one spot.
function Danger.Record(spots, point, level, now)
    if not (spots and point and point.continent) then return end
    for _, spot in ipairs(spots) do
        if spot.continent == point.continent and Distance(spot, point) <= Danger.MERGE then
            spot.n, spot.level, spot.at = spot.n + 1, level, now
            return spot
        end
    end
    local spot = {continent = point.continent, x = point.x, y = point.y, n = 1, level = level, at = now}
    spots[#spots + 1] = spot
    while #spots > Danger.LIMIT do
        local oldest = 1
        for index, entry in ipairs(spots) do if (entry.at or 0) < (spots[oldest].at or 0) then oldest = index end end
        table.remove(spots, oldest)
    end
    return spot
end

-- The nearest spot within NEAR yards where you died at least `times` times.
function Danger.Near(spots, point, times)
    local best, bestDistance
    for _, spot in ipairs(spots or {}) do
        if point and spot.continent == point.continent and spot.n >= (times or 2) then
            local distance = Distance(spot, point)
            if distance <= Danger.NEAR and (not bestDistance or distance < bestDistance) then best, bestDistance = spot, distance end
        end
    end
    return best, bestDistance
end

-- Extra cost for learned ways close to spots where you died twice or more.
function Danger.Avoid(spots)
    local risky = {}
    for _, spot in ipairs(spots or {}) do if spot.n >= 2 then risky[#risky + 1] = spot end end
    if #risky == 0 then return nil end
    return function(cell)
        local center = Center(cell)
        for _, spot in ipairs(risky) do
            if spot.continent == cell.continent and Distance(spot, center) <= Danger.AVOID then return Danger.PENALTY end
        end
        return 0
    end
end

---------------------------------------------------------------------------------------
-- Spoken directions: what to say and when. Speaks on a new target, when the direction
-- changes and stays, at distance marks and on arrival; never more often than GAP seconds.
local Voice = {GAP = 6, HOLD = 2, MARKS = {500, 200, 100, 50}}
addon.Voice = Voice

-- right/forward: direction relative to your facing. Returns "ahead", "slightRight",
-- "right", "back", "left" or "slightLeft".
function Voice.Turn(right, forward)
    if type(right) ~= "number" or type(forward) ~= "number" then return nil end
    local angle = math.deg(math.atan2(right, forward))
    local size = math.abs(angle)
    if size <= 20 then return "ahead" end
    if size >= 150 then return "back" end
    if size <= 60 then return angle > 0 and "slightRight" or "slightLeft" end
    return angle > 0 and "right" or "left"
end

-- state: table kept by the caller. input: {target, right, forward, yards, arrived, now}.
-- Returns {turn, yards, arrived} to speak, or nil.
function Voice.Cue(state, input)
    local now = input.now or 0
    local turn = Voice.Turn(input.right, input.forward)
    local cue
    if input.target ~= state.target then
        state.target, state.mark, state.arrived = input.target, nil, nil
        state.spoken, state.turn, state.turnSince = nil, turn, now
        if input.target and (turn or input.arrived) then cue = {turn = turn, yards = input.yards, arrived = input.arrived} end
    elseif input.arrived then
        if not state.arrived then cue = {arrived = true} end
    else
        state.arrived = nil
        if turn ~= state.turn then state.turn, state.turnSince = turn, now end
        local mark
        for _, value in ipairs(Voice.MARKS) do
            if type(input.yards) == "number" and input.yards <= value then mark = value end
        end
        if mark and mark ~= state.mark then
            cue = {turn = turn, yards = input.yards, mark = mark}
        elseif turn and turn ~= state.spokenTurn and turn ~= "ahead" and now - (state.turnSince or now) >= Voice.HOLD then
            cue = {turn = turn, yards = input.yards}
        end
    end
    if not cue then return nil end
    if state.spoken and now - state.spoken < Voice.GAP and not cue.arrived then return nil end
    if cue.arrived then state.arrived = true end
    if cue.mark then state.mark = cue.mark end
    state.spoken, state.spokenTurn = now, cue.turn
    return cue
end

---------------------------------------------------------------------------------------
-- Pace: how long a quest still takes, from the times you made progress, and how often
-- quest items drop, from your kills.
local Pace = {KEEP = 6, MIN_EVENTS = 3, MAX_GAP = 600}
addon.Pace = Pace

-- Progress of an objective at time `now` (store: {[questID .. ":" .. index] = {times}}).
function Pace.Progress(store, questID, index, now)
    local key = questID .. ":" .. index
    local times = store[key] or {}
    -- A long break starts the measurement again.
    if times[#times] and now - times[#times] > Pace.MAX_GAP then times = {} end
    times[#times + 1] = now
    while #times > Pace.KEEP do table.remove(times, 1) end
    store[key] = times
end

-- Seconds per progress step of an objective, or nil while too little is known.
function Pace.StepSeconds(store, questID, index)
    local times = store[questID .. ":" .. index]
    if not times or #times < Pace.MIN_EVENTS then return nil end
    return (times[#times] - times[1]) / (#times - 1)
end

-- objectives: {{index, have, need, finished}}. Seconds left for the open objectives
-- with a known pace (sum), or nil.
function Pace.Left(store, questID, objectives)
    local total, known
    for _, goal in ipairs(objectives or {}) do
        if not goal.finished and type(goal.need) == "number" and type(goal.have) == "number" and goal.need > goal.have then
            local step = Pace.StepSeconds(store, questID, goal.index)
            if step then total, known = (total or 0) + step * (goal.need - goal.have), true end
        end
    end
    return known and total or nil
end

-- Drops: kills while working on an item objective and the items they gave.
function Pace.Kill(drops, key) drops[key] = drops[key] or {kills = 0, items = 0} drops[key].kills = drops[key].kills + 1 end
function Pace.Item(drops, key, amount)
    drops[key] = drops[key] or {kills = 0, items = 0}
    drops[key].items = drops[key].items + (amount or 1)
end
-- "1 in N" for an objective once at least 6 kills are counted; nil before.
function Pace.OneIn(drops, key)
    local entry = drops and drops[key]
    if not entry or entry.kills < 6 or entry.items <= 0 then return nil end
    return math.max(1, math.floor(entry.kills / entry.items + .5))
end
