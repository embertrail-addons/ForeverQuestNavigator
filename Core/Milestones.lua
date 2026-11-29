local _, addon = ...
-- Small milestones per character: quests turned in per day (10, 25, 50, 100), zones
-- finished and the streak of days with at least one turn-in. Stored in the character
-- data (milestones = {days = {[day] = count}, zones = {[areaID] = true}, zoneCount = n}).
local Milestones = {}
addon.Milestones = Milestones
Milestones.DAILY = {10, 25, 50, 100}

-- Day number from a server time (seconds).
function Milestones.Day(clock) return type(clock) == "number" and math.floor(clock / 86400) or nil end

-- Counts a turn-in. Returns the daily milestone reached with it (e.g. 10), or nil.
function Milestones.TurnIn(store, day)
    if not (store and day) then return end
    store.days = store.days or {}
    store.days[day] = (store.days[day] or 0) + 1
    for old in pairs(store.days) do if old < day - 40 then store.days[old] = nil end end
    local count = store.days[day]
    for _, mark in ipairs(Milestones.DAILY) do if count == mark then return mark end end
end

-- Records a finished zone once. Returns the new number of finished zones, or nil if known.
function Milestones.Zone(store, areaID)
    if not (store and areaID) then return end
    store.zones = store.zones or {}
    if store.zones[areaID] then return end
    store.zones[areaID] = true
    store.zoneCount = (store.zoneCount or 0) + 1
    return store.zoneCount
end

-- Days in a row with a turn-in, ending today (or yesterday when nothing happened today yet).
function Milestones.Streak(store, day)
    local days = store and store.days or {}
    if not day then return 0 end
    local current = (days[day] or 0) > 0 and day or day - 1
    local streak = 0
    while (days[current] or 0) > 0 do streak, current = streak + 1, current - 1 end
    return streak
end

function Milestones.Describe(store, day)
    local L = addon.L
    return L.MilestoneLine:format(store and store.days and store.days[day] or 0, store and store.zoneCount or 0, Milestones.Streak(store, day))
end
