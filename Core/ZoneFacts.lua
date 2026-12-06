local _, addon = ...
-- Game facts per zone and dungeon for WoW Forever: level range of the zone, its faction
-- (Alliance, Horde or contested) and the recommended level of each dungeon. Used where
-- Questie has no or few quests (new Forever zones), for a hostile-zone hint and for
-- "dungeons that fit your level now".
-- Zones are keyed by area ID (the same IDs as Questie's zone index and the zone atlas);
-- Forever's own zones and dungeons without a known area ID are matched by English name.
-- Level ranges and factions: the WoW Forever zone lists of Mobalytics, Icy Veins and mmonster
-- (Nov 2026); where they differ, the wider range is used.
local Facts = {}
addon.ZoneFacts = Facts

local A, H, N = "Alliance", "Horde", nil
-- [areaID] = {min, max, faction}
Facts.zones = {
    [12] = {1, 10, A}, [141] = {1, 10, A}, [1] = {1, 10, A}, [85] = {1, 10, H}, [14] = {1, 10, H}, [215] = {1, 10, H},
    [148] = {10, 20, A}, [38] = {10, 20, A}, [40] = {10, 20, A}, [17] = {10, 25, H}, [130] = {10, 20, H},
    [44] = {15, 25, A}, [406] = {15, 27, N}, [331] = {18, 30, N}, [10] = {18, 30, A}, [11] = {20, 30, A},
    [267] = {20, 30, N}, [400] = {25, 35, N}, [36] = {30, 40, N}, [405] = {30, 40, N}, [45] = {30, 40, N},
    [33] = {30, 45, N}, [3] = {35, 45, N}, [8] = {35, 45, N}, [15] = {35, 45, N}, [357] = {40, 50, N},
    [440] = {40, 50, N}, [47] = {40, 50, N}, [51] = {43, 50, N}, [16] = {45, 55, N}, [4] = {45, 55, N},
    [490] = {48, 55, N}, [1377] = {55, 60, N}, [41] = {50, 60, N}, [618] = {55, 60, N}, [28] = {51, 58, N},
    [139] = {53, 60, N}, [361] = {48, 55, N}, [46] = {50, 58, N},
}
-- Capital cities (area ID -> faction): no leveling range; their quests span all levels
-- (class, profession, follow-ups), which made the quest span read like "12-60".
Facts.cities = {[1637] = H, [1638] = H, [1497] = H, [1519] = A, [1537] = A, [1657] = A}

-- Forever zones without a known area ID: {name, min, max, names = other client names}.
-- Riverglades is "Flusslande" on German clients (quests from level 33, sub-zones 36-44).
Facts.extra = {
    {name = "Riverglades", min = 35, max = 45, names = {"Flusslande"}, keys = {"RIVERGLADES", "THE_RIVERGLADES"}},
    {name = "Mount Hyjal", min = 55, max = 60, names = {"Hyjal", "Berg Hyjal", "Mont Hyjal", "Monte Hyjal", "Хиджал"},
        keys = {"MOUNT_HYJAL", "HYJAL"}},
    {name = "Zephras Isle", min = 1, max = 12, names = {"Die Insel Zephras", "Insel Zephras"}, keys = {"ZEPHRAS_ISLE", "ISLE_OF_ZEPHRAS"}},
}
-- Dungeons: {area (or nil), name (English), level = recommended level, or {Alliance = x, Horde = y}}
Facts.dungeons = {
    {area = 2437, name = "Ragefire Chasm", level = 12}, {name = "Hall of Thanes", de = "Halle der Thanen", level = 13},
    {name = "Ruins of Lordaeron", de = "Ruinen von Lordaeron", level = 16}, {area = 1581, name = "The Deadmines", level = 16},
    {area = 718, name = "Wailing Caverns", level = 21}, {area = 717, name = "The Stockade", level = 24},
    {area = 719, name = "Blackfathom Deeps", level = 25}, {area = 491, name = "Razorfen Kraul", level = 29},
    {area = 721, name = "Gnomeregan", level = 30}, {name = "Excavation Site: Wetlands", de = "Ausgrabungsstätte: Sumpfland", level = {Alliance = 29, Horde = 31}},
    {name = "City of Dalaran", de = "Dalaran", level = 32}, {area = 796, name = "Scarlet Monastery", level = 33},
    {area = 722, name = "Razorfen Downs", level = 38}, {name = "The Drowned City", de = "Versunkene Stadt", level = 40},
    {name = "Krol'Dok Stronghold", de = "Feste Krol'dok", level = {Alliance = 40, Horde = 42}}, {area = 1337, name = "Uldaman", level = 42},
    {area = 1176, name = "Zul'Farrak", level = {Alliance = 44, Horde = 45}}, {area = 1477, name = "Sunken Temple", level = 45},
    {name = "Alcaz Prison", de = "Gefängnis von Alcaz", level = 48}, {area = 2100, name = "Maraudon", level = 48},
    {area = 1584, name = "Blackrock Depths", level = {Alliance = 56, Horde = 55}},
    {area = 2557, name = "Dire Maul", level = {Alliance = 54, Horde = 56}}, {name = "Blackmaw Hold", de = "Schwarzschlundfeste", level = 57},
    {area = 2057, name = "Scholomance", level = 58}, {area = 2017, name = "Stratholme", level = 58},
    {area = 1583, name = "Blackrock Spire", level = 58}, {name = "Shaper's Terrace", de = "Terrasse des Formers", level = 59},
}

local function Number(value) return type(value) == "number" and value == value end

local function Matches(extra, name, id)
    if extra.area and extra.area == id then return true end
    if extra.name == name then return true end
    for _, other in ipairs(extra.names or {}) do if other == name then return true end end
    return false
end

-- {min, max, faction} of an atlas zone (by area ID, else by English name), or nil.
function Facts.Zone(zone)
    if not zone then return end
    local known = Facts.zones[zone.id]
    if known then return {min = known[1], max = known[2], faction = known[3]} end
    local city = Facts.cities[zone.id]
    if city then return {city = true, faction = city} end
    for _, extra in ipairs(Facts.extra) do
        if Matches(extra, zone.name, zone.id) then return {min = extra.min, max = extra.max} end
    end
end

-- First level of a zone for list rows: its own range where known, else the lowest
-- quest level; nil for capital cities.
function Facts.StartLevel(zone)
    local facts = Facts.Zone(zone)
    if facts and facts.city then return nil end
    if facts and facts.min then return facts.min end
    return zone and zone.minLevel
end

-- The zone belongs to the other faction (only starting and early zones do).
function Facts.Hostile(zone, faction)
    local facts = Facts.Zone(zone)
    return facts ~= nil and facts.faction ~= nil and faction ~= nil and facts.faction ~= faction
end

-- A level range fits: you are inside it, or at most two levels below its start.
function Facts.Fits(min, max, level)
    return Number(level) and Number(min) and Number(max) and level >= min - 2 and level <= max
end

-- Zones that fit your level but where Questie knows no doable quests: missing from the
-- atlas, or present with no quests. Returns {{name, min, max}} by range.
function Facts.Uncovered(zones, level, faction)
    local byID, byName = {}, {}
    for _, zone in ipairs(zones or {}) do byID[zone.id], byName[zone.name] = zone, zone end
    local list = {}
    local function Add(name, zone, min, max, zoneFaction)
        if not Facts.Fits(min, max, level) or (zoneFaction and faction and zoneFaction ~= faction) then return end
        if zone and ((zone.fitting or 0) > 0 or #(zone.available or {}) > 0) then return end
        list[#list + 1] = {name = zone and zone.name or name, min = min, max = max}
    end
    for areaID, entry in pairs(Facts.zones) do
        local zone = byID[areaID]
        if zone then Add(zone.name, zone, entry[1], entry[2], entry[3]) end
    end
    for _, extra in ipairs(Facts.extra) do
        local zone = byName[extra.name]
        for _, other in ipairs(extra.names or {}) do zone = zone or byName[other] end
        Add(extra.name, zone, extra.min, extra.max)
    end
    table.sort(list, function(a, b) if a.min ~= b.min then return a.min < b.min end return a.name < b.name end)
    return list
end

local function DungeonLevel(dungeon, faction)
    if type(dungeon.level) == "table" then return dungeon.level[faction or "Alliance"] or dungeon.level.Alliance end
    return dungeon.level
end

-- Dungeons whose recommended level is within three levels below to two above yours.
-- names(area) -> localized name (optional). Returns {{name, level, area}} by level.
function Facts.DungeonsFor(level, faction, names)
    local list = {}
    if not Number(level) then return list end
    for _, dungeon in ipairs(Facts.dungeons) do
        local recommended = DungeonLevel(dungeon, faction)
        if recommended >= level - 3 and recommended <= level + 2 then
            local german = dungeon.de and GetLocale and GetLocale() == "deDE" and dungeon.de or nil
            local name = dungeon.area and names and names(dungeon.area) or german or dungeon.name
            list[#list + 1] = {name = name, level = recommended, area = dungeon.area}
        end
    end
    table.sort(list, function(a, b) if a.level ~= b.level then return a.level < b.level end return a.name < b.name end)
    return list
end

-- Questie keeps zones under fixed English keys (ZoneDB.zoneIDs.TANARIS = 440). Resolving the
-- keys of Forever's new zones and dungeons gives their area IDs, so they are found on every
-- client language, not only by English or German name. zoneKey(key) -> area ID or nil.
-- Returns the names of the entries now known by ID.
Facts.DUNGEON_KEYS = {["Hall of Thanes"] = {"HALL_OF_THANES"}, ["Ruins of Lordaeron"] = {"RUINS_OF_LORDAERON"},
    ["Excavation Site: Wetlands"] = {"EXCAVATION_SITE_WETLANDS", "EXCAVATION_SITE"}, ["City of Dalaran"] = {"CITY_OF_DALARAN", "DALARAN"},
    ["The Drowned City"] = {"THE_DROWNED_CITY", "DROWNED_CITY"}, ["Krol'Dok Stronghold"] = {"KROLDOK_STRONGHOLD", "KROL_DOK_STRONGHOLD"},
    ["Alcaz Prison"] = {"ALCAZ_PRISON"}, ["Blackmaw Hold"] = {"BLACKMAW_HOLD"}, ["Shaper's Terrace"] = {"SHAPERS_TERRACE"}}
function Facts.Resolve(zoneKey)
    local known = {}
    if type(zoneKey) ~= "function" then return known end
    local function Find(keys)
        for _, key in ipairs(keys or {}) do
            local ok, id = pcall(zoneKey, key)
            if ok and type(id) == "number" and id > 0 then return id end
        end
    end
    for _, extra in ipairs(Facts.extra) do
        extra.area = extra.area or Find(extra.keys)
        if extra.area then known[#known + 1] = extra.name end
    end
    for _, dungeon in ipairs(Facts.dungeons) do
        if not dungeon.area then
            dungeon.area = Find(Facts.DUNGEON_KEYS[dungeon.name])
            if dungeon.area then known[#known + 1] = dungeon.name end
        end
    end
    return known
end

-- Recommended level of an atlas dungeon zone (by area ID, else English or German name), or nil.
function Facts.Dungeon(zone, faction)
    if not zone then return end
    if zone.factOnly then return zone.recommended end
    for _, dungeon in ipairs(Facts.dungeons) do
        if (dungeon.area and dungeon.area == zone.id) or dungeon.name == zone.name or (dungeon.de and dungeon.de == zone.name) then
            return DungeonLevel(dungeon, faction)
        end
    end
end

-- Where a dungeon stands for you: "now" (fits), "later" (above), "past" (below) or nil.
function Facts.DungeonFit(recommended, level)
    if not (Number(recommended) and Number(level)) then return nil end
    if recommended > level + 2 then return "later" end
    if recommended < level - 3 then return "past" end
    return "now"
end

-- Dungeons of the facts table that the atlas (Questie) does not know, as atlas-like zones
-- for the dungeon list: {id (negative), name, dungeon, factOnly, recommended level}.
function Facts.MissingDungeons(zones, faction)
    local known = {}
    for _, zone in ipairs(zones or {}) do
        if zone.dungeon then known[zone.id] = true known[zone.name] = true end
    end
    local list = {}
    for index, dungeon in ipairs(Facts.dungeons) do
        local german = dungeon.de and GetLocale and GetLocale() == "deDE" and dungeon.de or nil
        local name = german or dungeon.name
        if not (dungeon.area and known[dungeon.area]) and not known[dungeon.name] and not (dungeon.de and known[dungeon.de]) then
            list[#list + 1] = {id = -index, name = name, dungeon = true, factOnly = true, total = 0, completed = 0, inLog = 0,
                fitting = 0, soon = 0, available = {}, logList = {}, locked = {}, chains = {}, recommended = DungeonLevel(dungeon, faction)}
        end
    end
    return list
end

-- Dungeons that newly fit at `level` compared with `previous`.
function Facts.NewDungeons(previous, level, faction, names)
    local before = {}
    for _, dungeon in ipairs(Facts.DungeonsFor(previous, faction, names)) do before[dungeon.name] = true end
    local fresh = {}
    for _, dungeon in ipairs(Facts.DungeonsFor(level, faction, names)) do
        if not before[dungeon.name] then fresh[#fresh + 1] = dungeon end
    end
    return fresh
end

function Facts.DescribeDungeons(list)
    local parts = {}
    for _, dungeon in ipairs(list or {}) do parts[#parts + 1] = ("%s (%d)"):format(dungeon.name, dungeon.level) end
    return table.concat(parts, ", ")
end

-- XP needed from each level to the next (Classic values; level 60 is the cap).
Facts.XP_TO_LEVEL = {400, 900, 1400, 2100, 2800, 3600, 4500, 5400, 6500, 7600, 8800, 10100, 11400, 12900, 14400, 16000,
    17700, 19400, 21300, 23200, 25200, 27300, 29400, 31700, 34000, 36400, 38900, 41400, 44300, 47400, 50800, 54500, 58600,
    62800, 67100, 71600, 76100, 80800, 85700, 90700, 95800, 101000, 106300, 111800, 117500, 123200, 129100, 135100,
    141200, 147500, 153900, 160400, 167100, 173900, 180800, 187900, 195000, 202300, 209800}

-- XP from `level` (with `xp` already earned in it) up to `target`.
function Facts.XPBetween(level, xp, target)
    if not (Number(level) and Number(target)) or target <= level then return 0 end
    local total = 0
    for current = level, math.min(target, 60) - 1 do total = total + (Facts.XP_TO_LEVEL[current] or 0) end
    return math.max(0, total - (Number(xp) and xp or 0))
end
