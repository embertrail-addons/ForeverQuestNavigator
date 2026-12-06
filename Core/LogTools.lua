local _, addon = ...
-- Quest log helpers (pure): when to warn about a nearly full log, the class quests you can
-- pick up, which of them are new, and a group search text for dungeons.
local Log = {}
addon.LogTools = Log

local function Number(value) return type(value) == "number" and value == value and value > -math.huge and value < math.huge end

-- Free slots at which "almost full" is named (Forever's log holds 40 quests).
Log.SPACE_LEFT = 3

-- True once when the free slots drop to SPACE_LEFT or fewer; a full log is left to the
-- cleanup notice. state.spaceWarned resets when more slots are free again.
function Log.SpaceDue(capacity, state)
    if not (capacity and Number(capacity.free) and Number(capacity.maximum)) then return false end
    if capacity.free > Log.SPACE_LEFT then state.spaceWarned = nil return false end
    if capacity.free == 0 or state.spaceWarned then return false end
    state.spaceWarned = true
    return true
end

-- Class quests among the available quests of the atlas zones, at most three levels above
-- you, lowest first. kind(questID) -> "class", "profession" or nil.
function Log.ClassQuests(zones, kind, level, limit)
    local list, seen = {}, {}
    for _, zone in ipairs(zones or {}) do
        for _, quest in ipairs(zone.available or {}) do
            if quest.id and not seen[quest.id] and kind(quest.id) == "class"
                and not (Number(level) and Number(quest.level) and quest.level > level + 3) then
                seen[quest.id] = true
                list[#list + 1] = {id = quest.id, title = quest.title, level = quest.level, zone = zone}
            end
        end
    end
    table.sort(list, function(a, b)
        if (a.level or 0) ~= (b.level or 0) then return (a.level or 0) < (b.level or 0) end
        return (a.title or "") < (b.title or "")
    end)
    while #list > (limit or 6) do table.remove(list) end
    return list
end

-- Entries whose id is not yet in `known` (a set); they are added to it.
function Log.Fresh(list, known)
    local fresh = {}
    for _, entry in ipairs(list or {}) do
        if entry.id and not known[entry.id] then known[entry.id] = true fresh[#fresh + 1] = entry end
    end
    return fresh
end

-- Group search text for chat. prep = {{zone, mine = {ids}, pickups}} (dungeon preparation),
-- title(id) -> quest name; fallback = a group quest of your log ({quest, done, total}).
-- The player copies and sends it; FQN sends nothing.
function Log.GroupSearch(prep, title, fallback)
    local L = addon.L
    local best
    for _, entry in ipairs(prep or {}) do
        if #(entry.mine or {}) > 0 and (not best or #entry.mine > #best.mine) then best = entry end
    end
    if best then
        local names = {}
        for index, id in ipairs(best.mine) do
            if index > 3 then break end
            names[index] = title(id) or L.QuestNumber:format(id)
        end
        return L.GroupSearchDungeon:format(best.zone.name, #best.mine, table.concat(names, ", "))
    end
    if fallback and fallback.quest then return addon.Comfort.GroupSearchText(fallback.quest, fallback.done, fallback.total) end
end
