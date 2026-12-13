local _, addon = ...
-- Discovery helpers (pure): items that start a quest, failed quests, gathering spots,
-- dungeon runs, gold per hour while levelling and the vendor for missing supplies.
-- Wiring in Core/NavigatorDiscovery.lua.

local function Number(value)
    return type(value) == "number" and value == value and value > -math.huge and value < math.huge
end

---------------------------------------------------------------------------------------
-- Items that start a quest: items = {{itemID, link}}, startQuest(itemID) -> questID or nil,
-- known(questID) -> true when done or in the log. Each item once.
local StartItems = {}
addon.StartItems = StartItems
function StartItems.Find(items, startQuest, known)
    local list, seen = {}, {}
    for _, item in ipairs(items or {}) do
        local id = type(item) == "table" and item.itemID
        if Number(id) and not seen[id] then
            seen[id] = true
            local ok, quest = pcall(startQuest, id)
            if ok and Number(quest) and quest > 0 and not known(quest) then
                list[#list + 1] = {itemID = id, link = item.link, questID = quest}
            end
        end
    end
    return list
end

---------------------------------------------------------------------------------------
-- Failed quests: the ones that failed since the last look. before = {[questID] = true}.
-- Returns the new ones and the set to keep for next time.
local Failed = {}
addon.FailedQuests = Failed
function Failed.New(before, quests)
    local now, fresh = {}, {}
    before = before or {}
    for _, quest in ipairs(quests or {}) do
        if type(quest) == "table" and quest.failed and Number(quest.id) then
            now[quest.id] = true
            if not before[quest.id] then fresh[#fresh + 1] = quest end
        end
    end
    return fresh, now
end

---------------------------------------------------------------------------------------
-- Gathering spots: store = {herb = {{mapID, x, y, n, at}}, ore = {...}}. Spots closer than
-- RADIUS (map units) are one spot; the oldest rarely used spot goes when a kind is full.
local Gather = {RADIUS = .006, LIMIT = 300, KINDS = {"herb", "ore"}}
addon.GatherSpots = Gather
local function IsKind(kind) return kind == "herb" or kind == "ore" end
function Gather.Add(store, kind, point, at)
    if type(store) ~= "table" or not IsKind(kind) or type(point) ~= "table" then return nil end
    if not (Number(point.mapID) and Number(point.x) and Number(point.y)) then return nil end
    store[kind] = type(store[kind]) == "table" and store[kind] or {}
    local list = store[kind]
    for _, spot in ipairs(list) do
        if spot.mapID == point.mapID and math.abs(spot.x - point.x) <= Gather.RADIUS and math.abs(spot.y - point.y) <= Gather.RADIUS then
            spot.n = spot.n + 1
            spot.x, spot.y = spot.x + (point.x - spot.x) / spot.n, spot.y + (point.y - spot.y) / spot.n
            spot.at = at or spot.at
            return spot
        end
    end
    local spot = {mapID = point.mapID, x = point.x, y = point.y, n = 1, at = at or 0}
    list[#list + 1] = spot
    if #list > Gather.LIMIT then
        local worst = 1
        for index, entry in ipairs(list) do
            local other = list[worst]
            if entry.n < other.n or (entry.n == other.n and (entry.at or 0) < (other.at or 0)) then worst = index end
        end
        table.remove(list, worst)
    end
    return spot
end
-- Spots on one map: {{x, y, kind, n}}.
function Gather.OnMap(store, mapID)
    local list = {}
    for _, kind in ipairs(Gather.KINDS) do
        for _, spot in ipairs(type(store) == "table" and type(store[kind]) == "table" and store[kind] or {}) do
            if spot.mapID == mapID then list[#list + 1] = {x = spot.x, y = spot.y, kind = kind, n = spot.n} end
        end
    end
    return list
end
-- Per map: {{mapID, herb, ore, total}}, most spots first.
function Gather.Summary(store)
    local byMap, list = {}, {}
    for _, kind in ipairs(Gather.KINDS) do
        for _, spot in ipairs(type(store) == "table" and type(store[kind]) == "table" and store[kind] or {}) do
            local entry = byMap[spot.mapID]
            if not entry then entry = {mapID = spot.mapID, herb = 0, ore = 0, total = 0} byMap[spot.mapID] = entry list[#list + 1] = entry end
            entry[kind], entry.total = entry[kind] + 1, entry.total + 1
        end
    end
    table.sort(list, function(a, b) if a.total ~= b.total then return a.total > b.total end return a.mapID < b.mapID end)
    return list
end
-- The most used spot of a map (and kind, when given).
function Gather.Best(store, mapID, kind)
    local best, bestKind
    for _, name in ipairs(Gather.KINDS) do
        if not kind or kind == name then
            for _, spot in ipairs(type(store) == "table" and type(store[name]) == "table" and store[name] or {}) do
                if spot.mapID == mapID and (not best or spot.n > best.n) then best, bestKind = spot, name end
            end
        end
    end
    return best, bestKind
end

---------------------------------------------------------------------------------------
-- Dungeon runs: store = {list, best = {[name] = seconds}}. A run shorter than MIN_SECONDS
-- without a quest is not kept.
local Run = {MIN_SECONDS = 300, LIMIT = 40}
addon.DungeonRuns = Run
function Run.Start(name, level, now)
    return {name = name, from = level, to = level, start = now, quests = 0, deaths = 0, items = 0}
end
function Run.Count(run, kind, value)
    if type(run) ~= "table" then return end
    if kind == "quest" then run.quests = run.quests + 1
    elseif kind == "death" then run.deaths = run.deaths + 1
    elseif kind == "item" then run.items = run.items + 1
    elseif kind == "level" and Number(value) then run.to = math.max(run.to or value, value) end
end
-- Returns the finished run (or nil) and true when it beat an earlier best time of that dungeon.
function Run.Finish(store, run, now)
    if type(store) ~= "table" or type(run) ~= "table" or not Number(now) then return nil end
    run.seconds = now - run.start
    if run.seconds < Run.MIN_SECONDS and run.quests == 0 then return nil end
    store.list = type(store.list) == "table" and store.list or {}
    store.best = type(store.best) == "table" and store.best or {}
    store.list[#store.list + 1] = run
    while #store.list > Run.LIMIT do table.remove(store.list, 1) end
    local old = store.best[run.name]
    local record = false
    if not old or run.seconds < old then
        record = old ~= nil
        store.best[run.name] = run.seconds
    end
    return run, record
end

---------------------------------------------------------------------------------------
-- Gold per hour while levelling, per band of ten levels: store = {[band] = {seconds, copper}}.
local Gold = {MIN_SECONDS = 600}
addon.GoldRate = Gold
function Gold.Band(level) return Number(level) and math.floor((math.max(1, level) - 1) / 10) or nil end
function Gold.Add(store, band, seconds, copper)
    if type(store) ~= "table" or not Number(band) then return end
    local entry = type(store[band]) == "table" and store[band] or {seconds = 0, copper = 0}
    store[band] = entry
    if Number(seconds) and seconds > 0 then entry.seconds = entry.seconds + seconds end
    if Number(copper) and copper > 0 then entry.copper = entry.copper + copper end
end
-- Copper per hour of the band, or nil while there is too little time.
function Gold.PerHour(store, band)
    local entry = type(store) == "table" and Number(band) and store[band]
    if type(entry) ~= "table" or (entry.seconds or 0) < Gold.MIN_SECONDS then return nil end
    return math.floor((entry.copper or 0) / entry.seconds * 3600)
end

---------------------------------------------------------------------------------------
-- The vendor kind for the first missing supply ("food", "drink", "ammo", "reagents", "poisons"),
-- with the same limits as the supplies hint.
function addon.SupplyVendor(counts, needs, limits)
    counts, needs, limits = counts or {}, needs or {}, limits or {food = 10, drink = 10, ammo = 400}
    if Number(counts.food) and counts.food < (limits.food or 10) then return "food" end
    if needs.drink and Number(counts.drink) and counts.drink < (limits.drink or 10) then return "drink" end
    if needs.ammo and Number(counts.ammo) and counts.ammo < (limits.ammo or 400) then return "ammo" end
    if needs.reagent and Number(counts.reagent) and counts.reagent < 1 then return "reagents" end
    if needs.poison then return "poisons" end
    return nil
end

---------------------------------------------------------------------------------------
-- Quests you can take now for reputation: zones = atlas zones (available = {{id, title, level, fits}}),
-- rewards(questID) -> {{factionID, value}}. Returns {{id = factionID, value, quests = {{id, title, level, zone, value}}}},
-- most reputation first; each faction keeps its best `limit` quests.
function addon.RepQuests(zones, rewards, limit)
    local byFaction, list = {}, {}
    for _, zone in ipairs(zones or {}) do
        for _, quest in ipairs(type(zone) == "table" and zone.available or {}) do
            if quest.fits then
                local ok, gains = pcall(rewards, quest.id)
                for _, reward in ipairs(ok and type(gains) == "table" and gains or {}) do
                    local faction, value = type(reward) == "table" and reward[1], type(reward) == "table" and reward[2]
                    if Number(faction) and Number(value) and value > 0 then
                        local entry = byFaction[faction]
                        if not entry then entry = {id = faction, value = 0, quests = {}} byFaction[faction] = entry list[#list + 1] = entry end
                        entry.value = entry.value + value
                        entry.quests[#entry.quests + 1] = {id = quest.id, title = quest.title, level = quest.level, zone = zone.name, value = value}
                    end
                end
            end
        end
    end
    for _, entry in ipairs(list) do
        table.sort(entry.quests, function(a, b) if a.value ~= b.value then return a.value > b.value end return a.id < b.id end)
        while #entry.quests > (limit or 4) do table.remove(entry.quests) end
    end
    table.sort(list, function(a, b) if a.value ~= b.value then return a.value > b.value end return a.id < b.id end)
    return list
end
