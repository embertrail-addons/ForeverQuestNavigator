local _, addon = ...
-- Your way so far (per character): play time per level and where you levelled. Pure
-- helpers on a saved store {seconds, lastTick, entries = {{level, seconds, zone, at}}}.
local Log = {}
addon.LevelLog = Log

local function Number(value) return type(value) == "number" and value == value and value > -math.huge and value < math.huge end

Log.MAX = 60
-- Longest gap counted between two ticks (seconds): longer gaps are loading screens or
-- a paused client and count as this much.
Log.MAX_GAP = 30

-- Adds the play time since the last tick to the current level.
function Log.Tick(store, now)
    if type(store) ~= "table" or not Number(now) then return end
    local last = Number(store.lastTick) and store.lastTick or now
    local gap = now - last
    if gap > 0 then store.seconds = (Number(store.seconds) and store.seconds or 0) + math.min(gap, Log.MAX_GAP) end
    store.lastTick = now
end

-- A level-up: remembers the time of the finished level and where it ended; starts the next.
function Log.Record(store, level, zone, clock)
    if type(store) ~= "table" or not Number(level) then return end
    store.entries = store.entries or {}
    local seconds = Number(store.seconds) and math.floor(store.seconds) or 0
    table.insert(store.entries, 1, {level = level, seconds = seconds, zone = type(zone) == "string" and zone or nil,
        at = Number(clock) and clock or nil})
    while #store.entries > Log.MAX do table.remove(store.entries) end
    store.seconds = 0
    return store.entries[1]
end

-- The last `count` level-ups, newest first.
function Log.Recent(store, count)
    local list = {}
    for index, entry in ipairs(type(store) == "table" and store.entries or {}) do
        if index > (count or 5) then break end
        list[index] = entry
    end
    return list
end

-- Average seconds per level over the last `count` level-ups with a known time (nil without).
function Log.Average(store, count)
    local total, known = 0, 0
    for _, entry in ipairs(Log.Recent(store, count or 5)) do
        if Number(entry.seconds) and entry.seconds > 0 then total, known = total + entry.seconds, known + 1 end
    end
    return known > 0 and total / known or nil
end

-- "1 h 20 min" or "35 min".
function Log.Duration(seconds)
    local L = addon.L
    if not Number(seconds) then return "?" end
    local minutes = math.floor(seconds / 60 + .5)
    if minutes >= 60 then return L.DurationHours:format(math.floor(minutes / 60), minutes % 60) end
    return L.DurationMinutes:format(minutes)
end
