local _, addon = ...
-- Companion helpers (pure): "where is ...?", the pre-flight check, chapters of your journey,
-- personal records and the guild race. Wiring in Core/NavigatorCompanion.lua.

local function Number(value)
    return type(value) == "number" and value == value and value > -math.huge and value < math.huge
end

---------------------------------------------------------------------------------------
-- "Where is ...?": service types, matched by the localized name or an English word, and
-- Questie's townsfolk category behind each (object = a mailbox or meeting stone).
local Find = {TYPES = {
    {key = "innkeeper", questie = "Innkeeper", words = {"inn", "innkeeper", "gasthaus", "wirt"}},
    {key = "flight", questie = "Flight Master", words = {"flight", "flightmaster", "taxi", "flug", "greif", "windreiter"}},
    {key = "mailbox", questie = "Mailbox", object = true, words = {"mail", "mailbox", "post", "briefkasten"}},
    {key = "repair", questie = "Repair", words = {"repair", "reparatur", "reparieren", "schmied"}},
    {key = "bank", questie = "Banker", words = {"bank", "banker"}},
    {key = "auction", questie = "Auctioneer", words = {"auction", "ah", "auktion", "auktionshaus"}},
    {key = "trainer", questie = "Class Trainer", words = {"trainer", "lehrer", "klassenlehrer"}},
    {key = "weapon", questie = "Weapon Master", words = {"weapon", "weaponmaster", "waffenmeister", "waffen"}},
    {key = "stable", questie = "Stable Master", words = {"stable", "stall", "stallmeister"}},
    {key = "spirit", questie = "Spirit Healer", words = {"spirit", "geistheiler", "engel"}},
    {key = "stone", questie = "Meeting Stones", object = true, words = {"stone", "meeting", "versammlungsstein", "stein"}},
    -- Vendors from Questie's vendor lists (already for your faction and level).
    {key = "food", vendor = "Food", words = {"food", "essen", "nahrung"}},
    {key = "drink", vendor = "Drink", words = {"drink", "water", "trinken", "wasser", "getränke"}},
    {key = "ammo", vendor = "Ammo", words = {"ammo", "arrows", "bullets", "munition", "pfeile", "kugeln"}},
    {key = "reagents", vendor = "Reagents", words = {"reagents", "reagent", "reagenzien"}},
    {key = "poisons", vendor = "Poisons", words = {"poisons", "poison", "gifte", "gift"}},
    {key = "bags", vendor = "Bags", words = {"bags", "bag", "taschen", "tasche"}},
    {key = "potions", vendor = "Potions", words = {"potions", "potion", "tränke", "trank"}},
    {key = "tradegoods", vendor = "Trade Goods", words = {"tradegoods", "trade", "handwerkswaren", "handwerk"}},
}}
addon.Find = Find

-- The type for a query: exact word or localized name first, then a prefix of either.
function Find.Match(query, label)
    query = type(query) == "string" and query:lower():gsub("^%s+", ""):gsub("%s+$", "") or ""
    if query == "" then return nil end
    for _, kind in ipairs(Find.TYPES) do
        local name = label and label(kind.key)
        if name and name:lower() == query then return kind end
        for _, word in ipairs(kind.words) do if word == query then return kind end end
    end
    for _, kind in ipairs(Find.TYPES) do
        local name = label and label(kind.key)
        if name and name:lower():sub(1, #query) == query and #query >= 3 then return kind end
        for _, word in ipairs(kind.words) do if #query >= 3 and word:sub(1, #query) == query then return kind end end
    end
    return nil
end

-- Nearest point: candidates = {{point = {mapID, x, y}, name}}; distance(here, point) -> yards or nil
-- (nil for other continents). Points on the same map count when there is no distance.
function Find.Nearest(candidates, here, distance)
    local best, bestYards
    for _, candidate in ipairs(candidates or {}) do
        local point = candidate.point
        local yards = here and point and distance and distance(here, point)
        if not Number(yards) and here and point and point.mapID == here.mapID then
            yards = math.sqrt((point.x - here.x) ^ 2 + (point.y - here.y) ^ 2) * 1000
        end
        if Number(yards) and (not bestYards or yards < bestYards) then best, bestYards = candidate, yards end
    end
    return best, bestYards
end

---------------------------------------------------------------------------------------
-- Before a long trip: full bags, worn gear, hearthstone on cooldown, a zone above your level.
-- input = {free, durability (0..1, lowest item), hearthCooldown (seconds), level, zoneMin}.
local Preflight = {BAGS = 3, DURABILITY = .3, HEARTH = 300, LEVEL_GAP = 3}
addon.Preflight = Preflight
function Preflight.Check(input)
    local issues = {}
    if type(input) ~= "table" then return issues end
    if Number(input.free) and input.free < Preflight.BAGS then issues[#issues + 1] = {kind = "bags", value = input.free} end
    if Number(input.durability) and input.durability < Preflight.DURABILITY then
        issues[#issues + 1] = {kind = "repair", value = math.floor(input.durability * 100 + .5)}
    end
    if Number(input.hearthCooldown) and input.hearthCooldown > Preflight.HEARTH then
        issues[#issues + 1] = {kind = "hearth", value = math.ceil(input.hearthCooldown / 60)}
    end
    if Number(input.level) and Number(input.zoneMin) and input.zoneMin > input.level + Preflight.LEVEL_GAP then
        issues[#issues + 1] = {kind = "level", value = input.zoneMin}
    end
    return issues
end

---------------------------------------------------------------------------------------
-- Chapters of the journey: one per zone stretch. store = {current, list}.
-- A stretch shorter than MIN_SECONDS with fewer than MIN_QUESTS is folded into the next one.
local Chapter = {MIN_SECONDS = 900, MIN_QUESTS = 3, LIMIT = 60}
addon.Chapters = Chapter
function Chapter.Start(store, zone, level, now)
    store.list = store.list or {}
    store.current = {zone = zone, from = level, to = level, start = now, seconds = 0, quests = 0, deaths = 0}
end
function Chapter.Count(store, kind, level)
    local current = store.current
    if not current then return end
    if kind == "quest" then current.quests = current.quests + 1 elseif kind == "death" then current.deaths = current.deaths + 1 end
    if Number(level) then current.to = math.max(current.to or level, level) end
end
-- Zone change: closes the chapter when it was worth one; returns the closed chapter.
function Chapter.Enter(store, zone, level, now)
    local current = store.current
    if current and current.zone == zone then return nil end
    local closed
    if current then
        current.seconds = now - current.start
        if current.seconds >= Chapter.MIN_SECONDS or current.quests >= Chapter.MIN_QUESTS then
            current.number = #(store.list or {}) + 1
            store.list = store.list or {}
            store.list[#store.list + 1] = current
            while #store.list > Chapter.LIMIT do table.remove(store.list, 1) end
            closed = current
        end
    end
    Chapter.Start(store, zone, level, now)
    return closed
end

---------------------------------------------------------------------------------------
-- Personal records: kind -> {value, at}. lower = true when a smaller value is better.
local Records = {KINDS = {quickest = true, perHour = false, streak = false}}
addon.Records = Records
function Records.Offer(store, kind, value, at)
    if not Number(value) or Records.KINDS[kind] == nil then return false end
    local lower = Records.KINDS[kind]
    local old = store[kind]
    if old and Number(old.value) and ((lower and value >= old.value) or (not lower and value <= old.value)) then return false end
    store[kind] = {value = value, at = at}
    return old ~= nil
end

---------------------------------------------------------------------------------------
-- Guild race: "R1|<level>|<seconds of the level>|<class>". Strict parser.
local Race = {PREFIX = "FQNR", MAX_BYTES = 60}
addon.GuildRace = Race
function Race.Encode(level, seconds, class)
    return ("R1|%d|%d|%s"):format(level, math.floor(seconds + .5), class or "?")
end
function Race.Decode(message)
    if type(message) ~= "string" or #message > Race.MAX_BYTES then return nil end
    local level, seconds, class = message:match("^R1|(%d+)|(%d+)|([%u?]+)$")
    level, seconds = tonumber(level), tonumber(seconds)
    if not (level and seconds and level >= 1 and level <= 80 and seconds <= 360000) then return nil end
    return {level = level, seconds = seconds, class = class}
end
-- Board: store = {[name] = {level, seconds, class, at}} sorted by level, then the faster level.
function Race.Board(store)
    local list = {}
    for name, entry in pairs(type(store) == "table" and store or {}) do
        if type(entry) == "table" and Number(entry.level) then list[#list + 1] = {name = name, level = entry.level, seconds = entry.seconds, class = entry.class} end
    end
    table.sort(list, function(a, b)
        if a.level ~= b.level then return a.level > b.level end
        -- 0 seconds: level time unknown (a login message), listed after known times.
        local sa = (a.seconds and a.seconds > 0) and a.seconds or math.huge
        local sb = (b.seconds and b.seconds > 0) and b.seconds or math.huge
        if sa ~= sb then return sa < sb end
        return a.name < b.name
    end)
    return list
end
