local _, addon = ...
-- Zone atlas: every zone with quests, how many the character can take now, how many are
-- in the log or done, quest chains with their progress, and a level plan across zones.
-- Data comes from Questie (zone index, quest fields, availability); the work is split
-- into small steps in a coroutine so building the atlas never stalls a frame.
local Atlas = {}
addon.ZoneAtlas = Atlas

Atlas.CONTINENTS = {1, 2, 9}  -- Eastern Kingdoms, Kalimdor, Dungeons (Questie categories)
Atlas.STEP = 60               -- quests per resume

-- Questie adapter. Returns nil while Questie is not ready.
-- source: zones() -> {[category] = {[areaID] = name}}, quests(areaID) -> {[questID] = true},
-- field(questID, name), doable(questID), completed(questID), npc(npcID, name), uiMap(areaID),
-- continent(category) -> name.
function Atlas.QuestieSource(questAPI)
    if not (addon.QuestieIntegration and addon.QuestieIntegration.IsReady and addon.QuestieIntegration.IsReady()) then return end
    -- Built once per session: Questie's zone index does not change while playing.
    if Atlas.cachedSource and Atlas.cachedAPI == questAPI then return Atlas.cachedSource end
    local ok, source = pcall(function()
        local journey = QuestieLoader:ImportModule("QuestieJourney")
        local zoneDB = QuestieLoader:ImportModule("ZoneDB")
        local questDB = QuestieLoader:ImportModule("QuestieDB")
        local l10n = QuestieLoader:ImportModule("l10n")
        local zoneMap, zones = journey and journey.zoneMap, journey and journey.zones
        if not (zoneMap and zones) then
            local data = QuestieLoader:ImportModule("JourneyData")
            zoneMap, zones = data.Build(false)
        end
        if not (zoneMap and zones and questDB and questDB.QueryQuestSingle) then return end
        return {
            zones = function() return zones end,
            quests = function(areaID) return zoneMap[areaID] end,
            field = function(id, name) return questDB.QueryQuestSingle(id, name) end,
            doable = function(id) return questDB.IsDoable(id) == true end,
            completed = function(id)
                return questAPI and questAPI.IsQuestFlaggedCompleted and questAPI.IsQuestFlaggedCompleted(id) == true
            end,
            npc = function(id, name) return questDB.QueryNPCSingle and questDB.QueryNPCSingle(id, name) end,
            object = function(id, name) return questDB.QueryObjectSingle and questDB.QueryObjectSingle(id, name) end,
            -- Questie's townsfolk lists ("Innkeeper", "Flight Master", "Mailbox", "Class Trainer", ...): NPC or object ids.
            townsfolk = function(key)
                local found, module = pcall(QuestieLoader.ImportModule, QuestieLoader, "Townsfolk")
                local list = found and type(module) == "table" and type(module.townsfolk) == "table" and module.townsfolk[key]
                if type(list) == "table" then return list end
                local db = type(Questie) == "table" and Questie.db and Questie.db.char
                return db and type(db.townsfolk) == "table" and db.townsfolk[key] or nil
            end,
            item = function(id, name) return questDB.QueryItemSingle and questDB.QueryItemSingle(id, name) end,
            -- Questie's vendor lists ("Food", "Drink", "Ammo", "Reagents", ...): NPC ids for your faction and level.
            vendors = function(key)
                local db = type(Questie) == "table" and Questie.db and Questie.db.char
                local list = db and type(db.vendorList) == "table" and db.vendorList[key]
                return type(list) == "table" and list or nil
            end,
            -- Area ID of a zone by Questie's fixed English key (ZoneDB.zoneIDs.TANARIS = 440).
            zoneKey = function(key)
                local ids = zoneDB and zoneDB.zoneIDs
                return type(ids) == "table" and ids[key] or nil
            end,
            -- Questie's XP estimate for a quest (also for quests not in the log).
            xp = function(id)
                local module = QuestieLoader:ImportModule("QuestXP")
                if not (module and module.GetQuestLogRewardXP) then return nil end
                local fine, value = pcall(module.GetQuestLogRewardXP, module, id, false)
                return fine and value or nil
            end,
            uiMap = function(areaID) return zoneDB and zoneDB.GetUiMapIdByAreaId and zoneDB:GetUiMapIdByAreaId(areaID) end,
            continent = function(category)
                local name = l10n and l10n.continentLookup and l10n.continentLookup[category]
                if not name then return nil end
                local translated, text = pcall(l10n, name)
                return translated and type(text) == "string" and text or name
            end,
            dungeon = function(areaID) return zoneDB and zoneDB.IsDungeonZone and zoneDB.IsDungeonZone(areaID) == true end,
            -- Entrance of a dungeon as {mapID, x, y} (x/y 0..1) from Questie's dungeon data.
            entrance = function(areaID)
                local locations = zoneDB and zoneDB.GetDungeonLocation and zoneDB:GetDungeonLocation(areaID)
                local first = type(locations) == "table" and locations[1]
                if type(first) ~= "table" or type(first[2]) ~= "number" or type(first[3]) ~= "number" then return end
                local mapID = zoneDB:GetUiMapIdByAreaId(first[1])
                return mapID and {mapID = mapID, x = first[2] / 100, y = first[3] / 100} or nil
            end,
        }
    end)
    if ok and source then
        Atlas.cachedSource, Atlas.cachedAPI = source, questAPI
        if addon.ZoneFacts then Atlas.resolvedFacts = addon.ZoneFacts.Resolve(source.zoneKey) end
        return source
    end
end

local function Number(value) return type(value) == "number" and value == value and value or nil end

-- Quest chains within one zone: start at quests without a predecessor in the zone and
-- follow nextQuestInChain. Returns {{title, steps = {ids}, done, nextID, xpLeft, nextLevel}}
-- with 2+ steps; xpLeft sums Questie's XP of the open steps (nil without estimates).
function Atlas.Chains(source, ids)
    local inZone, hasPrevious = {}, {}
    for id in pairs(ids) do inZone[id] = true end
    for id in pairs(ids) do
        local nextID = Number(source.field(id, "nextQuestInChain"))
        if nextID and nextID > 0 and inZone[nextID] then hasPrevious[nextID] = true end
    end
    local chains = {}
    local starts = {}
    for id in pairs(ids) do if not hasPrevious[id] then starts[#starts + 1] = id end end
    table.sort(starts)
    for _, start in ipairs(starts) do
        local steps, seen, current = {}, {}, start
        while current and inZone[current] and not seen[current] and #steps < 15 do
            seen[current] = true
            steps[#steps + 1] = current
            local nextID = Number(source.field(current, "nextQuestInChain"))
            current = nextID and nextID > 0 and nextID or nil
        end
        if #steps >= 2 then
            local done, nextID, xpLeft = 0, nil, 0
            for _, id in ipairs(steps) do
                if source.completed(id) then done = done + 1
                else
                    nextID = nextID or id
                    local xp = source.xp and Number(source.xp(id))
                    if xp and xp > 0 then xpLeft = xpLeft + xp end
                end
            end
            chains[#chains + 1] = {title = source.field(start, "name") or tostring(start), steps = steps, done = done, nextID = nextID,
                xpLeft = xpLeft > 0 and math.floor(xpLeft) or nil, nextLevel = nextID and Number(source.field(nextID, "questLevel")) or nil}
        end
    end
    table.sort(chains, function(a, b)
        local openA, openB = a.done < #a.steps and a.done > 0, b.done < #b.steps and b.done > 0
        if openA ~= openB then return openA end
        return a.title < b.title
    end)
    return chains
end

-- One zone. log[id] = true for quests in the quest log.
function Atlas.Zone(source, areaID, name, category, level, log)
    local ids = source.quests(areaID) or {}
    local zone = {id = areaID, name = name, category = category, total = 0, completed = 0, inLog = 0,
        available = {}, fitting = 0, soon = 0, dungeon = source.dungeon and source.dungeon(areaID) or category == 9,
        logList = {}, locked = {}}
    local minimum, maximum
    for id in pairs(ids) do
        local questLevel, required = Number(source.field(id, "questLevel")), Number(source.field(id, "requiredLevel"))
        zone.total = zone.total + 1
        if questLevel and questLevel > 0 then
            minimum, maximum = math.min(minimum or questLevel, questLevel), math.max(maximum or questLevel, questLevel)
        end
        if source.completed(id) then zone.completed = zone.completed + 1
        elseif log[id] then
            zone.inLog = zone.inLog + 1
            zone.logList[#zone.logList + 1] = {id = id, title = source.field(id, "name"), level = questLevel}
        elseif source.doable(id) then
            local fits = questLevel and level and questLevel >= level - 4 and questLevel <= level + 3
            zone.available[#zone.available + 1] = {id = id, level = questLevel, title = source.field(id, "name"), fits = fits == true}
            if fits then zone.fitting = zone.fitting + 1 end
        elseif required and level and required > level and required <= level + 2 then
            zone.soon = zone.soon + 1
        elseif #zone.locked < 12 and questLevel and level and (not required or required <= level)
            and questLevel >= level - 4 and questLevel <= level + 3 then
            -- Fits your level but Questie says not doable yet: usually a missing pre-quest.
            zone.locked[#zone.locked + 1] = {id = id, level = questLevel, title = source.field(id, "name")}
        end
    end
    table.sort(zone.available, function(a, b)
        if a.fits ~= b.fits then return a.fits end
        if (a.level or 0) ~= (b.level or 0) then return (a.level or 0) < (b.level or 0) end
        return (a.title or "") < (b.title or "")
    end)
    zone.minLevel, zone.maxLevel = minimum, maximum
    zone.chains = Atlas.Chains(source, ids)
    if zone.dungeon then zone.ids = ids end
    zone.mapID = source.uiMap and source.uiMap(areaID)
    if zone.dungeon and source.entrance then zone.entrance = source.entrance(areaID) end
    return zone
end

-- Coroutine body: builds every zone of the listed continents. Yields between zones.
function Atlas.Build(source, level, log)
    local zones = {}
    local all = source.zones() or {}
    for _, category in ipairs(Atlas.CONTINENTS) do
        local list = {}
        for areaID, name in pairs(all[category] or {}) do list[#list + 1] = {id = areaID, name = name} end
        table.sort(list, function(a, b) return a.name < b.name end)
        for _, entry in ipairs(list) do
            local zone = Atlas.Zone(source, entry.id, entry.name, category, level, log or {})
            if zone.total > 0 then
                zone.continent = source.continent and source.continent(category) or tostring(category)
                zones[#zones + 1] = zone
            end
            if coroutine.running() then coroutine.yield() end
        end
    end
    return zones
end

-- Rough difficulty of a zone for the player, for the row dot.
function Atlas.Difficulty(zone, level)
    local minimum, maximum = zone.minLevel, zone.maxLevel
    -- No quest levels from Questie (new zones): the zone's own level range.
    if not minimum and addon.ZoneFacts then
        local facts = addon.ZoneFacts.Zone(zone)
        if facts then minimum, maximum = facts.min, facts.max end
    end
    if not (minimum and level) then return "gray" end
    if level < minimum - 2 then return "red" end
    if level < minimum then return "orange" end
    if level > (maximum or minimum) + 3 then return "gray" end
    return "green"
end

-- filter: "fit" (fitting quests now), "open" (any available), "all", "dungeons".
function Atlas.Filter(zones, filter, level)
    local result = {}
    for _, zone in ipairs(zones or {}) do
        local keep
        if filter == "dungeons" then keep = zone.dungeon
        elseif zone.dungeon then keep = false
        elseif filter == "fit" then keep = zone.fitting > 0
        elseif filter == "open" then keep = #zone.available > 0
        else keep = true end
        if keep then result[#result + 1] = zone end
    end
    table.sort(result, function(a, b)
        if filter == "all" then
            if (a.minLevel or 99) ~= (b.minLevel or 99) then return (a.minLevel or 99) < (b.minLevel or 99) end
            return a.name < b.name
        end
        if a.fitting ~= b.fitting then return a.fitting > b.fitting end
        if #a.available ~= #b.available then return #a.available > #b.available end
        return a.name < b.name
    end)
    return result
end

-- Level plan: zones with fitting quests in level order up to target, at most `limit` steps.
function Atlas.LevelPlan(zones, level, target, limit)
    if not (level and target and target > level) then return {} end
    local candidates = {}
    for _, zone in ipairs(zones or {}) do
        if not zone.dungeon and #zone.available > 0 and zone.minLevel and zone.minLevel <= target
            and (zone.maxLevel or zone.minLevel) >= level - 2 then
            local count = 0
            for _, quest in ipairs(zone.available) do
                if quest.level and quest.level >= level - 4 and quest.level <= target + 2 then count = count + 1 end
            end
            if count >= 3 then candidates[#candidates + 1] = {zone = zone, count = count} end
        end
    end
    table.sort(candidates, function(a, b)
        local mid = function(entry) return (entry.zone.minLevel + (entry.zone.maxLevel or entry.zone.minLevel)) / 2 end
        if mid(a) ~= mid(b) then return mid(a) < mid(b) end
        return a.count > b.count
    end)
    local plan = {}
    for index = 1, math.min(limit or 4, #candidates) do plan[index] = candidates[index] end
    return plan
end

-- Zones finished since the last build: available quests went from some to none while
-- more quests were completed and none is left in the log.
function Atlas.Finished(previous, current)
    local before, finished = {}, {}
    for _, zone in ipairs(previous or {}) do before[zone.id] = zone end
    for _, zone in ipairs(current or {}) do
        local old = before[zone.id]
        if old and #old.available > 0 and #zone.available == 0 and zone.inLog == 0 and zone.completed > old.completed then
            finished[#finished + 1] = zone
        end
    end
    return finished
end

-- Class or profession quest ("class", "profession" or nil) from Questie's quest fields.
function Atlas.QuestKind(source, questID)
    if not source then return end
    local classes = source.field(questID, "requiredClasses")
    if type(classes) == "number" and classes > 0 then return "class" end
    local skill = source.field(questID, "requiredSkill")
    if type(skill) == "table" and type(skill[1]) == "number" and skill[1] > 0 then return "profession" end
end

-- Zones that just became nearly done: more than two available quests before, one or two now.
function Atlas.NearlyDone(previous, current)
    local before, result = {}, {}
    for _, zone in ipairs(previous or {}) do before[zone.id] = zone end
    for _, zone in ipairs(current or {}) do
        local old = before[zone.id]
        if old and not zone.dungeon and #old.available > 2 and #zone.available >= 1 and #zone.available <= 2 then
            result[#result + 1] = zone
        end
    end
    return result
end

-- All quest chains of all zones, started ones first, then by how far along they are.
-- Returns {{chain, zone}} without finished chains unless includeDone.
function Atlas.AllChains(zones, includeDone)
    local list = {}
    for _, zone in ipairs(zones or {}) do
        for _, chain in ipairs(zone.chains or {}) do
            if includeDone or chain.done < #chain.steps then list[#list + 1] = {chain = chain, zone = zone} end
        end
    end
    table.sort(list, function(a, b)
        local startedA, startedB = a.chain.done > 0, b.chain.done > 0
        if startedA ~= startedB then return startedA end
        local fa, fb = a.chain.done / #a.chain.steps, b.chain.done / #b.chain.steps
        if fa ~= fb then return fa > fb end
        return (a.chain.title or "") < (b.chain.title or "")
    end)
    return list
end

-- Quest givers of the zone's available quests (fitting ones first), as map points:
-- {{questID, title, mapID, x, y}} with x/y 0..1. Uses the NPC spawns inside this zone.
function Atlas.Givers(source, zone, limit)
    local givers = {}
    local mapID = zone.mapID
    if not (source and source.npc and (mapID or zone.dungeon)) then return givers end
    for _, quest in ipairs(zone.available or {}) do
        local startedBy = source.field(quest.id, "startedBy")
        for _, npcID in ipairs(type(startedBy) == "table" and type(startedBy[1]) == "table" and startedBy[1] or {}) do
            local spawns = source.npc(npcID, "spawns")
            local points = type(spawns) == "table" and spawns[zone.id]
            local giverMap = mapID
            -- Dungeon quests are given outside: take the first spawn in another zone.
            if type(points) ~= "table" and type(spawns) == "table" and source.uiMap then
                for area, list in pairs(spawns) do
                    local other = source.uiMap(area)
                    if other and type(list) == "table" and list[1] then points, giverMap = list, other break end
                end
            end
            local point = type(points) == "table" and points[1]
            local x, y = point and Number(point[1]), point and Number(point[2])
            if x and y and x > 0 and y > 0 and giverMap then
                local ok, name = pcall(source.npc, npcID, "name")
                givers[#givers + 1] = {questID = quest.id, title = quest.title, mapID = giverMap, x = x / 100, y = y / 100,
                    npc = ok and type(name) == "string" and name or nil}
                break
            end
        end
        if #givers >= (limit or 12) then break end
    end
    return givers
end

-- Why a quest is not available yet: the first pre-quest you have not completed (Questie's
-- preQuestSingle - one of them - and preQuestGroup - all of them). Returns the pre-quest's
-- {id, title} or nil when Questie names none (reputation, profession, class ...).
function Atlas.MissingPreQuest(source, questID)
    if not (source and source.field) then return end
    for _, field in ipairs({"preQuestGroup", "preQuestSingle"}) do
        local list = source.field(questID, field)
        if type(list) == "table" then
            local anyDone = false
            for _, id in ipairs(list) do if type(id) == "number" and source.completed(id) then anyDone = true end end
            if not (field == "preQuestSingle" and anyDone) then
                for _, id in ipairs(list) do
                    if type(id) == "number" and not source.completed(id) then return {id = id, title = source.field(id, "name")} end
                end
            end
        end
    end
end

-- "How to do it" for a quest from Questie: the objective summary, mobs to kill and who
-- drops the needed items. Returns up to three lines joined with newlines, or nil.
local function Shorten(text, length)
    text = tostring(text or ""):gsub("%s+", " ")
    if #text > length then text = text:sub(1, length - 3):gsub("%s*%S*$", "") .. "..." end
    return text
end
local function Ids(list)
    local ids = {}
    for _, entry in ipairs(type(list) == "table" and list or {}) do
        local id = type(entry) == "table" and entry[1] or entry
        if type(id) == "number" then ids[#ids + 1] = id end
    end
    return ids
end
function Atlas.QuestHelp(source, questID)
    if not (source and source.field and questID) then return end
    local L = addon.L
    local lines = {}
    local summary = source.field(questID, "objectivesText")
    local first = type(summary) == "table" and summary[1] or type(summary) == "string" and summary or nil
    if type(first) == "string" and first ~= "" then lines[#lines + 1] = L.QuestHelpGoal:format(Shorten(first, 110)) end
    local objectives = source.field(questID, "objectives")
    objectives = type(objectives) == "table" and objectives or {}
    local names = {}
    for _, npcID in ipairs(Ids(objectives[1])) do
        local name = source.npc and source.npc(npcID, "name")
        if type(name) == "string" and #names < 3 then names[#names + 1] = name end
    end
    if #names > 0 then lines[#lines + 1] = L.QuestHelpKill:format(table.concat(names, ", ")) end
    for _, itemID in ipairs(Ids(objectives[3])) do
        if #lines >= 3 then break end
        local itemName = source.item and source.item(itemID, "name")
        local droppers = {}
        for _, npcID in ipairs(Ids(source.item and source.item(itemID, "npcDrops"))) do
            local name = source.npc and source.npc(npcID, "name")
            if type(name) == "string" and #droppers < 2 then droppers[#droppers + 1] = name end
        end
        if type(itemName) == "string" and #droppers > 0 then
            lines[#lines + 1] = L.QuestHelpDrop:format(itemName, table.concat(droppers, ", "))
        end
    end
    if #lines == 0 then return end
    return table.concat(lines, "\n")
end

-- Runner: rebuilds on demand in small steps. context() returns source, level, log.
-- onDone(zones, previous) is called after each complete build.
function Atlas.Runner(context, onDone)
    local runner = {zones = nil, dirty = true}
    function runner:Invalidate() self.dirty = true end
    function runner:Step(budget)
        if not self.thread then
            if not self.dirty then return false end
            local source, level, log = context()
            if not source then return false end
            self.dirty = false
            self.thread = coroutine.create(function() return Atlas.Build(source, level, log) end)
        end
        for _ = 1, budget or 1 do
            local ok, result = coroutine.resume(self.thread)
            if not ok then self.thread = nil self.error = result return false end
            if coroutine.status(self.thread) == "dead" then
                local previous = self.zones
                self.thread, self.zones, self.level = nil, result, select(2, context())
                if onDone then onDone(result, previous) end
                return true
            end
        end
        return true
    end
    function runner:Busy() return self.thread ~= nil end
    return runner
end
