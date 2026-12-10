local _, addon = ...
-- Pure helpers for the stage of the navigator, the timeline of the next half hour, the
-- cockpit, zone colours, small feedback, zen mode, the plan on the world map, tooltips,
-- quest log badges, grey items, group pings, the session heatmap, "continue tomorrow",
-- what-if, waypoints, timed and escort quests, learned quest givers and daily challenges.
-- No game API here: everything is passed in.

-- Stage: one window that adapts to what you do right now.
local Stage = {}
addon.Stage = Stage
function Stage.Phase(f)
    if f.flying then return "flight" end
    if f.city and (f.errands or 0) > 0 then return "city" end
    if f.readyToTurnIn then return "turnIn" end
    if f.arrived or f.working then return "work" end
    return "travel"
end

-- Timeline: the next stops with the time you are there. stops = {{id, title, yards,
-- work = seconds there, kind}}; travel at SPEED yards per second.
local Timeline = {SPEED = 7, WORK = 240, HORIZON = 1800, MAX = 8}
addon.Timeline = Timeline
function Timeline.Build(stops)
    local list, at = {}, 0
    for _, stop in ipairs(type(stops) == "table" and stops or {}) do
        if #list >= Timeline.MAX or (at > Timeline.HORIZON and #list > 0) then break end
        at = at + math.floor((tonumber(stop.yards) or 0) / Timeline.SPEED)
        list[#list + 1] = {id = stop.id, title = stop.title, kind = stop.kind or "quest", at = at}
        at = at + (tonumber(stop.work) or Timeline.WORK)
    end
    return list
end
-- Moves the id at index `from` to index `to`; returns a new list.
function Timeline.Move(ids, from, to)
    local list = {}
    for index, id in ipairs(ids or {}) do list[index] = id end
    if not list[from] then return list end
    to = math.max(1, math.min(#list, to))
    local id = table.remove(list, from)
    table.insert(list, to, id)
    return list
end
-- Index where a dragged tile lands: x within [left, left + width] split into `count` slots.
function Timeline.DropIndex(x, left, width, count)
    if not (x and left and width and width > 0 and count and count > 0) then return nil end
    return math.max(1, math.min(count, math.floor((x - left) / (width / count)) + 1))
end
-- Your own order as a ranking bonus: first stop strongest.
function Timeline.Bonus(ids)
    local bonus = {}
    for index, id in ipairs(ids or {}) do bonus[id] = 400 - (index - 1) * 40 end
    return bonus
end

-- Cockpit: tiles you arrange yourself, stored as "goal,pace,xp".
local Cockpit = {TILES = {"goal", "pace", "xp", "level", "group", "city", "challenge", "journal", "zone", "session"}}
Cockpit.DEFAULT = "goal,pace,xp,level,challenge,city"
addon.Cockpit = Cockpit
local known = {}
for _, key in ipairs(Cockpit.TILES) do known[key] = true end
function Cockpit.Parse(text)
    local list, seen = {}, {}
    for key in tostring(text or ""):gmatch("[^,]+") do
        key = key:match("^%s*(.-)%s*$")
        if known[key] and not seen[key] then list[#list + 1], seen[key] = key, true end
    end
    return list
end
function Cockpit.Serialize(list) return table.concat(list or {}, ",") end
function Cockpit.Toggle(list, key)
    local out, found = {}, false
    for _, entry in ipairs(list or {}) do if entry == key then found = true else out[#out + 1] = entry end end
    if not found and known[key] then out[#out + 1] = key end
    return out
end

-- Zone colours: the accent follows the landscape.
local ZoneTone = {TONES = {desert = {.86, .66, .36}, forest = {.45, .8, .45}, fire = {.92, .38, .25}, snow = {.6, .85, 1},
    swamp = {.6, .72, .38}, shadow = {.72, .56, .92}, jungle = {.3, .82, .55}, plains = {.9, .8, .45}, coast = {.4, .75, .9}}}
addon.ZoneTone = ZoneTone
ZoneTone.ZONES = {[1413] = "desert", [1446] = "desert", [1443] = "desert", [1418] = "desert", [1451] = "desert", [1441] = "desert",
    [1411] = "desert", [1440] = "forest", [1429] = "forest", [1438] = "forest", [1439] = "forest", [1421] = "forest",
    [1424] = "forest", [1442] = "forest", [1450] = "forest", [1427] = "fire", [1428] = "fire", [1419] = "fire",
    [1452] = "snow", [1426] = "snow", [1416] = "snow", [1435] = "swamp", [1445] = "swamp", [1437] = "swamp",
    [1431] = "shadow", [1420] = "shadow", [1422] = "shadow", [1423] = "shadow", [1448] = "shadow", [1434] = "jungle",
    [1449] = "jungle", [1412] = "plains", [1436] = "plains", [1433] = "plains", [1417] = "plains", [1432] = "plains",
    [1425] = "plains", [1444] = "jungle", [1447] = "coast"}
function ZoneTone.For(mapID)
    local kind = ZoneTone.ZONES[mapID]
    return kind and ZoneTone.TONES[kind] or nil, kind
end

-- Feedback: what a change of an objective means.
local Feedback = {}
addon.Feedback = Feedback
function Feedback.Kind(before, after, need)
    before, after, need = tonumber(before), tonumber(after), tonumber(need)
    if not (before and after and need) or after <= before then return nil end
    if after >= need and before < need then return "done" end
    return "step"
end

-- Zen mode: shown for QUIET seconds after a change, then faded out.
local Zen = {QUIET = 8, HIDDEN = 0}
addon.Zen = Zen
function Zen.Alpha(state, signature, now, urgent)
    if signature ~= state.signature then state.signature, state.changed = signature, now end
    if urgent or not state.changed or now - state.changed < Zen.QUIET then return 1 end
    return Zen.HIDDEN
end

-- Plan on the world map: dashes for flights and the clock time at each stop.
local MapPlan = {DASHES = 8}
addon.MapPlan = MapPlan
function MapPlan.Dashes(from, to, count)
    count = count or MapPlan.DASHES
    local list = {}
    for index = 0, count - 1 do
        local a, b = index / count, (index + .5) / count
        list[#list + 1] = {x1 = from.x + (to.x - from.x) * a, y1 = from.y + (to.y - from.y) * a,
            x2 = from.x + (to.x - from.x) * b, y2 = from.y + (to.y - from.y) * b}
    end
    return list
end
function MapPlan.Clock(now, seconds)
    local total = math.floor(((tonumber(now) or 0) + (tonumber(seconds) or 0)) / 60)
    return ("%02d:%02d"):format(math.floor(total / 60) % 24, total % 60)
end

-- Tooltips: lines for a mob and an item.
local Tips = {}
addon.Tips = Tips
-- entries = {{title, progress}}, oneIn = drop chance, item = what drops.
function Tips.UnitLines(entries, oneIn, item)
    local lines = {}
    for _, entry in ipairs(entries or {}) do
        if entry.title then lines[#lines + 1] = {kind = "counts", title = entry.title, progress = entry.progress} end
    end
    if #lines > 0 and oneIn and item then lines[#lines + 1] = {kind = "drop", oneIn = oneIn, item = item} end
    return lines
end
-- needs = {{quest, name, have, need}}; leftover = name list of quest items no quest needs.
function Tips.ItemLines(name, needs, leftovers)
    if type(name) ~= "string" then return {} end
    local lines = {}
    for _, need in ipairs(needs or {}) do
        if need.name == name then lines[#lines + 1] = {kind = "needed", quest = need.quest, have = need.have, need = need.need} end
    end
    if #lines == 0 then
        for _, leftover in ipairs(leftovers or {}) do if leftover == name then lines[1] = {kind = "leftover"} break end end
    end
    return lines
end

-- Badges in the game's quest log.
local Badges = {}
addon.Badges = Badges
function Badges.For(f)
    local parts = {}
    if f.rank == 1 then parts[#parts + 1] = "first" end
    if f.nearly then parts[#parts + 1] = "nearly" end
    return parts, f.xpPerMinute and f.xpPerMinute > 0 and math.floor(f.xpPerMinute + .5) or nil
end

-- Grey items: sell them when bags are nearly full and a town is on the way anyway.
local Grey = {FREE = 4, MIN = 3}
addon.Grey = Grey
function Grey.Plan(free, greys, value, townAhead)
    if not (townAhead and tonumber(free) and tonumber(greys)) then return nil end
    if free > Grey.FREE or greys < Grey.MIN then return nil end
    return {count = greys, value = tonumber(value) or 0}
end

-- Group ping: a meeting point for the group, "P1|mapID|x‰|y‰".
local Ping = {}
addon.Ping = Ping
function Ping.Encode(point)
    if not (point and tonumber(point.mapID) and tonumber(point.x) and tonumber(point.y)) then return nil end
    return ("P1|%d|%d|%d"):format(point.mapID, math.floor(point.x * 1000 + .5), math.floor(point.y * 1000 + .5))
end
function Ping.Decode(text)
    if type(text) ~= "string" then return nil end
    local mapID, x, y = text:match("^P1|(%d+)|(%d+)|(%d+)$")
    mapID, x, y = tonumber(mapID), tonumber(x), tonumber(y)
    if not (mapID and x and y) or x > 1000 or y > 1000 then return nil end
    return {mapID = mapID, x = x / 1000, y = y / 1000}
end

-- Heatmap: time per map square and squares where nothing happened for a long time.
local Heat = {CELLS = 12, STALL = 480, LIMIT = 400}
addon.Heat = Heat
function Heat.Add(store, mapID, x, y, seconds, progressed)
    if not (mapID and x and y) or x < 0 or x > 1 or y < 0 or y > 1 then return end
    local cell = math.min(Heat.CELLS - 1, math.floor(x * Heat.CELLS)) * Heat.CELLS + math.min(Heat.CELLS - 1, math.floor(y * Heat.CELLS))
    local map = store[mapID] or {}
    store[mapID] = map
    local entry = map[cell] or {t = 0, idle = 0, worst = 0}
    map[cell] = entry
    entry.t = entry.t + (seconds or 0)
    if progressed then entry.idle = 0 else entry.idle = entry.idle + (seconds or 0) end
    entry.worst = math.max(entry.worst, entry.idle)
end
function Heat.Cell(cell)
    return {x = (math.floor(cell / Heat.CELLS) + .5) / Heat.CELLS, y = (cell % Heat.CELLS + .5) / Heat.CELLS}
end
-- Squares of a map, hottest first: {{x, y, t, worst, share}}.
function Heat.Squares(store, mapID)
    local list, most = {}, 0
    for cell, entry in pairs(store[mapID] or {}) do
        local point = Heat.Cell(cell)
        list[#list + 1] = {x = point.x, y = point.y, t = entry.t, worst = entry.worst}
        most = math.max(most, entry.t)
    end
    table.sort(list, function(a, b) return a.t > b.t end)
    for _, square in ipairs(list) do square.share = most > 0 and square.t / most or 0 end
    return list
end
function Heat.Stalls(store)
    local list = {}
    for mapID, map in pairs(store or {}) do
        for cell, entry in pairs(map) do
            if entry.worst >= Heat.STALL then
                local point = Heat.Cell(cell)
                list[#list + 1] = {mapID = mapID, x = point.x, y = point.y, seconds = entry.worst}
            end
        end
    end
    table.sort(list, function(a, b) return a.seconds > b.seconds end)
    return list
end

-- Continue tomorrow: what you did last and what comes next.
local Resume = {AFTER = 900}
addon.Resume = Resume
function Resume.Due(snapshot, now)
    return type(snapshot) == "table" and type(snapshot.at) == "number" and now - snapshot.at >= Resume.AFTER
        and ((snapshot.turnIns or 0) > 0 or snapshot.next ~= nil) or false
end

-- What-if: staying here against the best other zones.
local WhatIf = {MAX = 4}
addon.WhatIf = WhatIf
-- advice = ZoneAdvice result; xpNeeded to the next level. Rows: {name, perHour, travel, minutes, here}.
function WhatIf.Rows(advice, xpNeeded)
    local rows = {}
    local function Row(value, here)
        if not value then return end
        local minutes = value.perHour > 0 and xpNeeded and math.ceil(xpNeeded * 60 / value.perHour + (value.travel and value.travel.minutes or 0)) or nil
        rows[#rows + 1] = {name = value.zone.name, perHour = value.perHour, travel = value.travel and value.travel.minutes or 0,
            minutes = minutes, here = here, id = value.zone.id}
    end
    Row(advice and advice.current, true)
    for _, value in ipairs(advice and advice.ranked or {}) do
        if #rows >= WhatIf.MAX then break end
        if not (advice.current and value.zone.id == advice.current.zone.id) and not value.dungeon then Row(value, false) end
    end
    return rows
end

-- Waypoints: "45 60", "45.2, 60.1 Name", "#1429 45 60 Name" (TomTom style).
local Waypoint = {}
addon.Waypoint = Waypoint
function Waypoint.Parse(text, currentMap)
    if type(text) ~= "string" then return nil end
    text = text:gsub(",", " "):match("^%s*(.-)%s*$")
    local mapID = text:match("^#(%d+)%s+")
    if mapID then text = text:gsub("^#%d+%s+", "") end
    local x, y, name = text:match("^([%d%.]+)%s+([%d%.]+)%s*(.*)$")
    x, y, mapID = tonumber(x), tonumber(y), tonumber(mapID) or currentMap
    if not (x and y and mapID) or x > 100 or y > 100 then return nil end
    return {mapID = mapID, x = x / 100, y = y / 100, name = name ~= "" and name or nil}
end

-- Timed and escort quests.
local Timed = {}
addon.Timed = Timed
function Timed.Text(seconds)
    seconds = math.max(0, math.floor(tonumber(seconds) or 0))
    return ("%d:%02d"):format(math.floor(seconds / 60), seconds % 60)
end
function Timed.Urgent(seconds) return tonumber(seconds) ~= nil and seconds <= 120 end
function Timed.Escort(texts, words)
    for _, text in ipairs(texts or {}) do
        if type(text) == "string" then
            local lower = text:lower()
            for _, word in ipairs(words or {}) do if lower:find(word, 1, true) then return true end end
        end
    end
    return false
end

-- Quest givers you met: offers without Questie.
local Givers = {LIMIT = 400, NEAR = .08}
addon.Givers = Givers
function Givers.Record(store, giver)
    if not (giver and giver.mapID and giver.x and giver.y and giver.questID) then return end
    local key = giver.questID
    if not store[key] and Givers.Count(store) >= Givers.LIMIT then return end
    store[key] = {mapID = giver.mapID, x = math.floor(giver.x * 1000) / 1000, y = math.floor(giver.y * 1000) / 1000,
        name = giver.name, title = giver.title, level = giver.level}
end
function Givers.Count(store)
    local count = 0
    for _ in pairs(store) do count = count + 1 end
    return count
end
-- Offers near you that are neither done nor in your log, nearest first.
function Givers.Near(store, point, skip, playerLevel)
    local list = {}
    for questID, giver in pairs(store or {}) do
        if giver.mapID == point.mapID and not skip(questID) and (not playerLevel or not giver.level or giver.level <= playerLevel + 2) then
            local distance = math.sqrt((giver.x - point.x) ^ 2 + (giver.y - point.y) ^ 2)
            if distance <= Givers.NEAR then list[#list + 1] = {questID = questID, name = giver.name, title = giver.title, distance = distance} end
        end
    end
    table.sort(list, function(a, b) return a.distance < b.distance end)
    return list
end

-- Daily challenges: one small optional goal per day.
local Challenges = {LIST = {"fast", "ten", "deathless", "explore"}, FAST_COUNT = 3, FAST_SECONDS = 900, TEN = 10,
    DEATHLESS = 8, EXPLORE = 2}
addon.Challenges = Challenges
function Challenges.For(day) return Challenges.LIST[(math.floor(tonumber(day) or 0) % #Challenges.LIST) + 1] end
function Challenges.Start(day) return {day = day, key = Challenges.For(day), count = 0, times = {}} end
-- event: "turnIn", "death", "zone". Returns true once when the challenge is done.
function Challenges.Track(state, event, now)
    if state.done then return false end
    local key = state.key
    if key == "fast" and event == "turnIn" then
        state.times[#state.times + 1] = now
        while state.times[1] and now - state.times[1] > Challenges.FAST_SECONDS do table.remove(state.times, 1) end
        state.count = #state.times
    elseif key == "ten" and event == "turnIn" then state.count = state.count + 1
    elseif key == "deathless" then
        if event == "death" then state.count = 0 elseif event == "turnIn" then state.count = state.count + 1 end
    elseif key == "explore" and event == "zone" then state.count = state.count + 1 end
    if state.count >= Challenges.Goal(key) then state.done = true return true end
    return false
end
function Challenges.Goal(key)
    return key == "fast" and Challenges.FAST_COUNT or key == "ten" and Challenges.TEN or key == "deathless" and Challenges.DEATHLESS
        or Challenges.EXPLORE
end
