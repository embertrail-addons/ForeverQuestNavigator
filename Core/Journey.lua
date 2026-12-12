local _, addon = ...
-- Pure helpers for levelling as a journey: split times per level, the level card, your own
-- safe level range, walking paths learned from your movement (and the ghost's path), rested
-- XP while you are away, a good moment for a break, trainer costs, the riding savings plan,
-- route codes, the journal by day, the week's trend and a tip of the day from your numbers.
-- Wired by Core/NavigatorJourney.lua; everything here is testable without the client.

local function Number(value)
    return type(value) == "number" and value == value and value > -math.huge and value < math.huge
end

---------------------------------------------------------------------------------------
-- Split times: your best time per level over all characters (like a speedrun).
local Splits = {}
addon.Splits = Splits

-- "52:10" or "1:02:10".
function Splits.Clock(seconds)
    seconds = math.max(0, math.floor(seconds or 0))
    local hours, minutes = math.floor(seconds / 3600), math.floor(seconds / 60) % 60
    if hours > 0 then return ("%d:%02d:%02d"):format(hours, minutes, seconds % 60) end
    return ("%d:%02d"):format(minutes, seconds % 60)
end
-- "-4:30" (faster) or "+1:05" (slower).
function Splits.Signed(delta)
    return (delta < 0 and "-" or "+") .. Splits.Clock(math.abs(delta))
end
-- Remembers a finished level. Returns the previous best ({seconds, name} or nil) and
-- whether this one is the new best.
function Splits.Record(store, level, seconds, name)
    if type(store) ~= "table" or not Number(level) or not Number(seconds) or seconds <= 0 then return nil, false end
    local previous = type(store[level]) == "table" and store[level] or nil
    local best = not previous or seconds < previous.seconds
    if best then store[level] = {seconds = math.floor(seconds), name = name} end
    return previous, best
end
-- The line while levelling: "Level 31: 12:10 · best 56:40 (Thrall)".
function Splits.Live(store, level, seconds)
    local L = addon.L
    if not (Number(level) and Number(seconds)) then return nil end
    local best = type(store) == "table" and type(store[level]) == "table" and store[level] or nil
    local text = L.SplitLive:format(level, Splits.Clock(seconds))
    if best then text = text .. " · " .. L.SplitBest:format(Splits.Clock(best.seconds), best.name or "?") end
    return text
end
-- After the level: "52:10 (-4:30)" or "52:10 (best time!)".
function Splits.Result(seconds, previous, best)
    local L = addon.L
    local text = Splits.Clock(seconds)
    if previous and best then return text .. " " .. L.SplitNewBest:format(Splits.Signed(seconds - previous.seconds)) end
    if previous then return text .. " (" .. Splits.Signed(seconds - previous.seconds) .. ")" end
    return text
end
-- The splits page: one line per level, newest first.
function Splits.Page(store, mine)
    local L, lines, levels = addon.L, {}, {}
    for level in pairs(type(store) == "table" and store or {}) do if Number(level) then levels[#levels + 1] = level end end
    table.sort(levels, function(a, b) return a > b end)
    for _, level in ipairs(levels) do
        local best, own = store[level], mine and mine[level]
        local line = L.SplitPageLine:format(level, Splits.Clock(best.seconds), best.name or "?")
        if Number(own) then line = line .. " · " .. L.SplitPageMine:format(Splits.Clock(own)) end
        lines[#lines + 1] = line
    end
    return lines
end

-- The level card: "Level 31 in 52:10 (-4:30) · 9 quests · 1 death · ~9800 XP/h · Barrens".
function Splits.Card(input)
    local L = addon.L
    local parts = {L.CardLevel:format(input.level, input.split or Splits.Clock(input.seconds))}
    if Number(input.quests) then parts[#parts + 1] = L.CardQuests:format(input.quests) end
    if Number(input.deaths) and input.deaths > 0 then parts[#parts + 1] = L.CardDeaths:format(input.deaths) end
    if Number(input.perHour) and input.perHour > 0 then parts[#parts + 1] = L.CardRate:format(math.floor(input.perHour + .5)) end
    if type(input.zone) == "string" and input.zone ~= "" then parts[#parts + 1] = input.zone end
    return table.concat(parts, " · ")
end

---------------------------------------------------------------------------------------
-- Your safe level range: fights and deaths per level difference of the target.
local Safety = {MIN_FIGHTS = 5, MIN_RISKY = 3, MAX_RATE = .05, RANGE = 5}
addon.Safety = Safety

function Safety.Add(store, difference, died)
    if type(store) ~= "table" or not Number(difference) then return end
    difference = math.max(-Safety.RANGE, math.min(Safety.RANGE, math.floor(difference)))
    local entry = type(store[difference]) == "table" and store[difference] or {fights = 0, deaths = 0}
    store[difference] = entry
    entry.fights = entry.fights + 1
    if died then entry.deaths = entry.deaths + 1 end
end
-- {safe = highest difference (from 0 up) with few deaths, risky = first difference with
-- many, fights = fights at the safe one} or nil without enough fights.
function Safety.Window(store)
    if type(store) ~= "table" then return nil end
    local safe, risky, fights
    for difference = 0, Safety.RANGE do
        local entry = store[difference]
        local count = type(entry) == "table" and entry.fights or 0
        local rate = count > 0 and entry.deaths / count or 0
        if count >= Safety.MIN_FIGHTS and rate <= Safety.MAX_RATE then safe, fights = difference, count
        elseif count >= Safety.MIN_RISKY and rate > Safety.MAX_RATE then risky = difference break
        else break end
    end
    if not safe and not risky then return nil end
    return {safe = safe, risky = risky, fights = fights}
end
function Safety.Describe(window)
    local L = addon.L
    if not window then return nil end
    local parts = {}
    if window.safe then parts[#parts + 1] = L.SafeUpTo:format(window.safe, window.fights) end
    if window.risky then parts[#parts + 1] = L.RiskyFrom:format(window.risky) end
    return table.concat(parts, " · ")
end
-- Ranking: quests at or above your risky difference come later.
function Safety.Penalty(window, questLevel, level)
    if not (window and window.risky and Number(questLevel) and Number(level)) then return nil end
    return questLevel - level >= window.risky and 60 or nil
end

---------------------------------------------------------------------------------------
-- Walking paths: map cells you walked through (per map). A known way around a mountain
-- is found over them, and a straight arrow that leads nowhere is noticed.
local Paths = {GRID = 100, LIMIT = 6000, SNAP = 3, NODES = 3000, DETOUR = 1.35, MIN_YARDS = 80}
addon.Paths = Paths

local function Key(cx, cy) return cx * 1000 + cy end
-- A small binary heap on f, so the search stays fast on big maps.
local function Push(heap, node)
    heap[#heap + 1] = node
    local index = #heap
    while index > 1 do
        local parent = math.floor(index / 2)
        if heap[parent].f <= heap[index].f then break end
        heap[parent], heap[index] = heap[index], heap[parent]
        index = parent
    end
end
local function Pop(heap)
    local top, last = heap[1], table.remove(heap)
    if #heap == 0 then return top end
    heap[1] = last
    local index = 1
    while true do
        local left, right, smallest = index * 2, index * 2 + 1, index
        if heap[left] and heap[left].f < heap[smallest].f then smallest = left end
        if heap[right] and heap[right].f < heap[smallest].f then smallest = right end
        if smallest == index then break end
        heap[smallest], heap[index] = heap[index], heap[smallest]
        index = smallest
    end
    return top
end
local function Cell(point) return math.floor(point.x * Paths.GRID), math.floor(point.y * Paths.GRID) end

-- store = {count, cells = {[key] = true}}.
function Paths.Learn(store, point)
    if type(store) ~= "table" or not (point and Number(point.x) and Number(point.y)) then return false end
    if point.x < 0 or point.x > 1 or point.y < 0 or point.y > 1 then return false end
    store.cells = type(store.cells) == "table" and store.cells or {}
    local key = Key(Cell(point))
    if store.cells[key] then return false end
    if (store.count or 0) >= Paths.LIMIT then return false end
    store.cells[key], store.count = true, (store.count or 0) + 1
    return true
end
local function Snap(cells, cx, cy)
    if cells[Key(cx, cy)] then return cx, cy end
    local best, bx, by
    for dx = -Paths.SNAP, Paths.SNAP do
        for dy = -Paths.SNAP, Paths.SNAP do
            local d = dx * dx + dy * dy
            if cells[Key(cx + dx, cy + dy)] and (not best or d < best) then best, bx, by = d, cx + dx, cy + dy end
        end
    end
    return bx, by
end
-- A known way from `from` to `to` (map points of the same map): a list of points from
-- start to target over walked cells, or nil.
function Paths.Route(store, from, to)
    local cells = type(store) == "table" and store.cells
    if not (cells and from and to) then return nil end
    local sx, sy = Snap(cells, Cell(from))
    local tx, ty = Snap(cells, Cell(to))
    if not (sx and tx) then return nil end
    local start, goal = Key(sx, sy), Key(tx, ty)
    local function H(cx, cy) return math.sqrt((cx - tx) ^ 2 + (cy - ty) ^ 2) end
    local open, cost, previous, done = {{key = start, x = sx, y = sy, f = H(sx, sy)}}, {[start] = 0}, {}, {}
    local visited = 0
    while open[1] do
        local node = Pop(open)
        if node.key == goal then
            local points, key = {}, goal
            while key do
                table.insert(points, 1, {x = (math.floor(key / 1000) + .5) / Paths.GRID, y = (key % 1000 + .5) / Paths.GRID})
                key = previous[key]
            end
            points[1] = {x = from.x, y = from.y}
            points[#points + 1] = {x = to.x, y = to.y}
            return points
        end
        if not done[node.key] then
            done[node.key] = true
            visited = visited + 1
            if visited > Paths.NODES then return nil end
            -- Neighbours up to two cells away: a sample every two seconds may skip a cell.
            for dx = -2, 2 do
                for dy = -2, 2 do
                    local nx, ny = node.x + dx, node.y + dy
                    local key = Key(nx, ny)
                    if (dx ~= 0 or dy ~= 0) and cells[key] and not done[key] then
                        local step = math.sqrt(dx * dx + dy * dy)
                        local total = cost[node.key] + step
                        if not cost[key] or total < cost[key] then
                            cost[key], previous[key] = total, node.key
                            Push(open, {key = key, x = nx, y = ny, f = total + H(nx, ny)})
                        end
                    end
                end
            end
        end
    end
    return nil
end
function Paths.Length(points, distance)
    local total = 0
    for index = 2, #(points or {}) do
        local yards = distance(points[index - 1], points[index])
        if not Number(yards) then return nil end
        total = total + yards
    end
    return total
end
-- Stuck: moving for 8 seconds while the target came less than 5 yards closer.
-- samples = {{at, yards, moving}} (newest last).
function Paths.Stuck(samples, now)
    local first
    for _, sample in ipairs(samples or {}) do
        if now - sample.at <= 8 then
            if not sample.moving then return false end
            first = first or sample
        end
    end
    local last = samples and samples[#samples]
    if not (first and last) or last.at - first.at < 7 or not Number(first.yards) or not Number(last.yards) then return false end
    return last.yards > 60 and first.yards - last.yards < 5
end

-- The ghost: your movement per map, and the path of another character of your faction.
local GhostPath = {LIMIT = 400, STEP = .008}
addon.GhostPath = GhostPath

function GhostPath.Add(list, point)
    if type(list) ~= "table" or not (point and Number(point.x) and Number(point.y)) then return false end
    local count = #list
    if count >= 2 then
        local dx, dy = point.x - list[count - 1], point.y - list[count]
        if dx * dx + dy * dy < GhostPath.STEP * GhostPath.STEP then return false end
    end
    list[count + 1], list[count + 2] = math.floor(point.x * 10000) / 10000, math.floor(point.y * 10000) / 10000
    while #list > GhostPath.LIMIT * 2 do table.remove(list, 1) table.remove(list, 1) end
    return true
end
-- store = {[key] = {name, faction, maps = {[mapID] = {x1, y1, x2, y2 ...}}}}.
function GhostPath.Pick(store, me, mapID)
    local best, name
    for key, record in pairs(type(store) == "table" and store or {}) do
        if key ~= me.key and type(record) == "table" and record.faction == me.faction then
            local list = type(record.maps) == "table" and record.maps[mapID]
            if type(list) == "table" and #list >= 4 and (not best or #list > #best) then best, name = list, record.name or key end
        end
    end
    if not best then return nil end
    local points = {}
    for index = 1, #best - 1, 2 do points[#points + 1] = {x = best[index], y = best[index + 1]} end
    return points, name
end

---------------------------------------------------------------------------------------
-- Rested XP while you are away: 5 % of a level per 8 hours in an inn (a quarter outside),
-- up to one and a half levels. A "bubble" is a twentieth of the level.
local Rested = {}
addon.Rested = Rested

function Rested.Bubbles(xpMax, rested, hours, inn)
    if not (Number(xpMax) and xpMax > 0 and Number(hours)) then return nil end
    local gain = xpMax * .05 * (hours / 8) * (inn and 1 or .25)
    local total = math.min((Number(rested) and rested or 0) + gain, xpMax * 1.5)
    return math.floor(total / (xpMax / 20) * 10 + .5) / 10
end

-- Rest spots (inns and cities) you visited: {{mapID, x, y, name}}.
local RestSpots = {LIMIT = 40}
addon.RestSpots = RestSpots
function RestSpots.Add(list, spot)
    if type(list) ~= "table" or not (spot and spot.mapID and Number(spot.x) and Number(spot.y)) then return false end
    for _, known in ipairs(list) do
        if known.mapID == spot.mapID and math.abs(known.x - spot.x) < .03 and math.abs(known.y - spot.y) < .03 then return false end
    end
    list[#list + 1] = {mapID = spot.mapID, x = spot.x, y = spot.y, name = spot.name}
    while #list > RestSpots.LIMIT do table.remove(list, 1) end
    return true
end
function RestSpots.Nearest(list, player, distance)
    local best, yards
    for _, spot in ipairs(type(list) == "table" and list or {}) do
        local d = distance(player, spot)
        if Number(d) and (not yards or d < yards) then best, yards = spot, d end
    end
    return best, yards
end

-- The end of the evening: "go" when the time left only just covers the way to the inn.
function RestSpots.Evening(left, travel)
    if not (Number(left) and Number(travel)) then return nil end
    if left <= travel + 2 then return "go" end
    return "quest"
end

---------------------------------------------------------------------------------------
-- A good moment for a break: after 90 minutes of play, right after a turn-in.
local Break = {AFTER = 90 * 60, GAP = 10 * 60}
addon.Break = Break
-- state = {since, last} (clock seconds). Returns true when a break is due now.
function Break.Update(state, clock)
    if not Number(clock) then return false end
    if not state.last or clock - state.last > Break.GAP then state.since = clock end
    state.last = clock
    return clock - state.since >= Break.AFTER
end

---------------------------------------------------------------------------------------
-- Trainer costs, learned from the trainer window: {[required level] = copper}.
local Trainer = {}
addon.TrainerCosts = Trainer
function Trainer.Learn(store, services)
    if type(store) ~= "table" then return end
    local sums = {}
    for _, service in ipairs(services or {}) do
        if Number(service.level) and Number(service.cost) and service.cost > 0 and service.category ~= "used" then
            sums[service.level] = (sums[service.level] or 0) + service.cost
        end
    end
    for level, cost in pairs(sums) do store[level] = cost end
end
-- The next level with known new ranks after `level` (or at it): level, copper.
function Trainer.Next(store, level)
    local best
    for known in pairs(type(store) == "table" and store or {}) do
        if Number(known) and known >= level and (not best or known < best) then best = known end
    end
    return best, best and store[best]
end

-- "1.2 g", "45 s".
function Trainer.Money(copper)
    local L = addon.L
    if not Number(copper) then return "?" end
    if copper >= 10000 then return L.MoneyGold:format(math.floor(copper / 1000) / 10) end
    return L.MoneySilver:format(math.max(1, math.floor(copper / 100)))
end

---------------------------------------------------------------------------------------
-- Riding savings plan: money plus what your bags sell for against the riding price.
local Mount = {LEVEL = 40, PRICE = 900000}
addon.MountPlan = Mount
-- input = {money, bags, level, price, perLevel (copper you usually earn per level)}.
function Mount.Plan(input)
    if not (Number(input.level) and Number(input.money)) or input.level >= Mount.LEVEL then return nil end
    local price = Number(input.price) and input.price or Mount.PRICE
    local have = input.money + (Number(input.bags) and input.bags or 0)
    local missing = math.max(0, price - have)
    local levels = Mount.LEVEL - input.level
    local plan = {missing = missing, levels = levels, perLevel = math.ceil(missing / levels)}
    if Number(input.perLevel) and input.perLevel > 0 then plan.onTrack = input.perLevel >= plan.perLevel end
    return plan
end
function Mount.Describe(plan)
    local L = addon.L
    if not plan then return nil end
    if plan.missing <= 0 then return L.MountReady end
    local text = L.MountPlanLine:format(Trainer.Money(plan.missing), Trainer.Money(plan.perLevel))
    if plan.onTrack == true then text = text .. " " .. L.MountOnTrack
    elseif plan.onTrack == false then text = text .. " " .. L.MountBehind end
    return text
end

---------------------------------------------------------------------------------------
-- Route code: the order of your quests as short text, e.g. "FQN1:R:123.456.789".
local RouteCode = {PREFIX = "FQN1:R:", LIMIT = 40}
addon.RouteCode = RouteCode
function RouteCode.Export(ids)
    local parts = {}
    for index, id in ipairs(ids or {}) do
        if index > RouteCode.LIMIT then break end
        if Number(id) then parts[#parts + 1] = tostring(math.floor(id)) end
    end
    return RouteCode.PREFIX .. table.concat(parts, ".")
end
-- Returns the ids you have in the code's order and how many you do not have (or nil).
function RouteCode.Import(text, have)
    if type(text) ~= "string" then return nil end
    local body = text:match("FQN1:R:([%d%.]+)")
    if not body then return nil end
    local ids, missing, seen = {}, 0, {}
    for value in body:gmatch("%d+") do
        local id = tonumber(value)
        if id and not seen[id] then
            seen[id] = true
            if have[id] then ids[#ids + 1] = id else missing = missing + 1 end
        end
    end
    return ids, missing
end

---------------------------------------------------------------------------------------
-- The journal by day: "Day 3 (12.12.): Barrens · 11 quests · level 17–19 · 1 death".
local Days = {}
addon.JournalDays = Days
-- events = journal events {kind, at, args}; quests(clock) = quests turned in that day.
function Days.Lines(events, quests, label, limit)
    local L, days, order = addon.L, {}, {}
    for _, event in ipairs(events or {}) do
        if Number(event.at) and event.at > 0 then
            local day = math.floor(event.at / 86400)
            local entry = days[day]
            if not entry then entry = {day = day, deaths = 0, at = event.at} days[day] = entry order[#order + 1] = day end
            local args = event.args or {}
            if event.kind == "level" and Number(args.level) then
                entry.from = math.min(entry.from or args.level - 1, args.level - 1)
                entry.to = math.max(entry.to or args.level, args.level)
            elseif event.kind == "death" then entry.deaths = entry.deaths + 1 end
            if type(args.zone) == "string" and args.zone ~= "" then entry.zone = entry.zone or args.zone end
        end
    end
    table.sort(order)
    local lines = {}
    for index = #order, math.max(1, #order - (limit or 7) + 1), -1 do
        local entry = days[order[index]]
        local parts = {L.JournalDay:format(index, label(entry.at))}
        if entry.zone then parts[#parts + 1] = entry.zone end
        local count = quests and quests(entry.at)
        if Number(count) and count > 0 then parts[#parts + 1] = L.CardQuests:format(count) end
        if entry.from then parts[#parts + 1] = L.JournalDayLevels:format(entry.from, entry.to) end
        if entry.deaths > 0 then parts[#parts + 1] = L.CardDeaths:format(entry.deaths) end
        lines[#lines + 1] = table.concat(parts, " · ")
    end
    return lines
end

---------------------------------------------------------------------------------------
-- The week's trend: totals per week (weeks start on Monday) and a comparison.
local Trend = {KEEP = 8, KINDS = {"quest", "town", "flight", "dead", "idle"}}
addon.Trend = Trend

function Trend.Week(clock) return Number(clock) and math.floor((math.floor(clock / 86400) + 3) / 7) or nil end
-- delta = {seconds, xp, quest, town, flight, dead, idle, deaths}.
function Trend.Add(store, week, delta)
    if type(store) ~= "table" or not Number(week) then return end
    local entry = type(store[week]) == "table" and store[week] or {}
    store[week] = entry
    for key, value in pairs(delta) do if Number(value) then entry[key] = (entry[key] or 0) + value end end
    local weeks = {}
    for known in pairs(store) do if Number(known) then weeks[#weeks + 1] = known end end
    table.sort(weeks)
    for index = 1, #weeks - Trend.KEEP do store[weeks[index]] = nil end
end
local function Share(entry, kind)
    local total = 0
    for _, name in ipairs(Trend.KINDS) do total = total + (entry[name] or 0) end
    return total > 0 and (entry[kind] or 0) / total or 0
end
local function Rate(entry) return (entry.seconds or 0) >= 600 and (entry.xp or 0) / entry.seconds * 3600 or nil end
-- {rate, change (percent or nil), town, lastTown, sink (kind with the biggest share besides
-- questing), sinkShare} or nil.
function Trend.Compare(store, week)
    local this = type(store) == "table" and store[week]
    if type(this) ~= "table" or (this.seconds or 0) < 600 then return nil end
    local last = store[week - 1]
    local result = {rate = Rate(this), town = Share(this, "town")}
    if type(last) == "table" and Rate(last) and result.rate then
        result.change = math.floor((result.rate / Rate(last) - 1) * 100 + .5)
        result.lastTown = Share(last, "town")
    end
    for _, kind in ipairs({"town", "flight", "idle", "dead"}) do
        local share = Share(this, kind)
        if not result.sinkShare or share > result.sinkShare then result.sink, result.sinkShare = kind, share end
    end
    return result
end
function Trend.Describe(result)
    local L = addon.L
    if not result then return nil end
    local parts = {}
    if result.rate then parts[#parts + 1] = L.TrendRate:format(math.floor(result.rate + .5)) end
    if result.change then parts[#parts + 1] = L.TrendChange:format((result.change >= 0 and "+" or "") .. result.change) end
    if result.lastTown then
        parts[#parts + 1] = L.TrendTown:format(math.floor(result.lastTown * 100 + .5), math.floor(result.town * 100 + .5))
    end
    if result.sink and result.sinkShare >= .1 then
        parts[#parts + 1] = L.TrendSink:format(L["TimeUse_" .. result.sink] or result.sink, math.floor(result.sinkShare * 100 + .5))
    end
    return #parts > 0 and table.concat(parts, " · ") or nil
end

-- A tip of the day from your own numbers: the kind (or nil without data).
function Trend.Tip(entry, safety)
    if type(entry) ~= "table" or (entry.seconds or 0) < 1800 then return nil end
    if Share(entry, "town") > .25 then return "town", math.floor(Share(entry, "town") * 100 + .5) end
    if Share(entry, "idle") > .15 then return "idle", math.floor(Share(entry, "idle") * 100 + .5) end
    local hours = entry.seconds / 3600
    if (entry.deaths or 0) / hours >= 1 then
        return "deaths", math.floor((entry.deaths or 0) / hours * 10 + .5) / 10, safety and safety.safe or 0
    end
    if Share(entry, "flight") > .2 then return "flight", math.floor(Share(entry, "flight") * 100 + .5) end
    return "good", math.floor(Share(entry, "quest") * 100 + .5)
end
