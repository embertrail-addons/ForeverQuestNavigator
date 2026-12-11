local _, addon = ...
local L = addon.L
-- Zone switch advice and pickup verdicts in the game (logic in Core/ZoneAdvice.lua):
-- enriches the zone atlas with Questie XP, tags and chains, compares this zone with the
-- others, plans the switch (finish here, first stop there) and tells you at good moments.
-- Installed by Core/Bootstrap.lua with the shared navigator state S and functions F.
addon.NavigatorAdvice = {}

function addon.NavigatorAdvice.Install(S, F)
    local Advice = addon.ZoneAdvice
    local facts = {} -- [questID .. ":" .. level] = {xp, tag, chain}; Questie data per session
    local cached -- last comparison: {key, result}

    local function QuestFacts(source, quest, level)
        local key = quest.id .. ":" .. tostring(level)
        local known = facts[key]
        if known then return known end
        local xp = source and source.xp and source.xp(quest.id)
        local tagID = addon.QuestieIntegration.GetQuestTagID(quest.id)
        local tag = tagID == 1 and "group" or (tagID == 41 or tagID == 62 or tagID == 81 or tagID == 85 or tagID == 88 or tagID == 89) and "dungeon" or nil
        local ok, nextQuest = pcall(function() return source and source.field(quest.id, "nextQuestInChain") end)
        known = {id = quest.id, level = quest.level, title = quest.title,
            xp = addon.Client.Number(xp) and xp > 0 and xp or nil, tag = tag,
            chain = ok and type(nextQuest) == "number" and nextQuest > 0 or nil}
        facts[key] = known
        return known
    end

    -- Quests of a zone for the pickup verdicts (only those that are doable now).
    function F.ZonePickups(zone, source, level)
        local list = {}
        for _, quest in ipairs(zone and zone.available or {}) do list[#list + 1] = QuestFacts(source, quest, level) end
        return list
    end

    local function ZoneOf(zones, mapID)
        for _, zone in ipairs(zones or {}) do if zone.mapID == mapID and not zone.dungeon then return zone end end
    end

    -- XP of your log quests per zone (by the map of their first target).
    local function LogXP(zones, level)
        local byZone = {}
        for _, quest in ipairs(S.eligibleQuests or {}) do
            local markers = S.questMarkers and S.questMarkers[quest.id]
            local zone = markers and markers[1] and ZoneOf(zones, markers[1].mapID)
            if zone then
                local xp = addon.QuestLog.GetTurnInXP(quest) or Advice.EstimateXP(quest.level, level)
                local entry = byZone[zone.id] or {xp = 0, quests = 0}
                entry.xp, entry.quests = entry.xp + xp, entry.quests + 1
                byZone[zone.id] = entry
            end
        end
        return byZone
    end

    -- Quests of your FQN group mates per zone (Questie's zoneOrSort of each quest).
    function F.GroupZones(zones)
        local byArea, counts = {}, nil
        for _, zone in ipairs(zones or {}) do byArea[zone.id] = zone end
        local source
        for _, peer in pairs(addon.GroupSync.peers or {}) do
            for _, quest in ipairs(peer.state and peer.state.quests or {}) do
                source = source or addon.ZoneAtlas.QuestieSource(C_QuestLog)
                local ok, area = pcall(function() return source and source.field(quest.id, "zoneOrSort") end)
                if ok and type(area) == "number" and byArea[area] then
                    counts = counts or {}
                    counts[area] = (counts[area] or 0) + 1
                end
            end
        end
        return counts
    end

    -- The comparison, cached until zones, level, log or zone change.
    function F.ZoneAdvice()
        local zones = S.atlasRunner and S.atlasRunner.zones
        local level = addon.Client.Level()
        if not (zones and level) then return end
        local here = ZoneOf(zones, S.playerZoneID)
        local grouped = IsInGroup ~= nil and IsInGroup() == true
        -- Stable signature of the log (ids and ready state); the quest table is new each refresh.
        local signature, ready = 0, 0
        for _, quest in ipairs(S.eligibleQuests or {}) do
            signature = (signature * 31 + quest.id) % 2147483647
            if quest.readyToTurnIn then ready = ready + 1 end
        end
        local mates = 0
        for _ in pairs(addon.GroupSync.peers or {}) do mates = mates + 1 end
        local key = tostring(zones) .. ":" .. level .. ":" .. signature .. ":" .. ready .. ":" .. tostring(here and here.id) .. ":" .. tostring(grouped) .. ":" .. mates
        if cached and cached.key == key then return cached.result end
        local source = addon.ZoneAtlas.QuestieSource(C_QuestLog)
        for _, zone in ipairs(zones) do
            if not zone.dungeon and (zone.fitting > 0 or (here and zone.id == here.id)) then zone.pickups = F.ZonePickups(zone, source, level) end
        end
        local faction = UnitFactionGroup and UnitFactionGroup("player")
        local result = Advice.Compare(zones, {level = level, grouped = grouped, current = here and here.id,
            continent = here and here.continent, logXP = LogXP(zones, level), travel = F.TravelTo(here, faction),
            group = F.GroupZones(zones), faction = faction,
            hostile = function(zone) return addon.ZoneFacts.Hostile(zone, faction) end})
        result.here = here
        -- Zones that fit your level but where Questie knows no quests (e.g. new Forever zones).
        result.uncovered = addon.ZoneFacts.Uncovered(zones, level, faction)
        if result.best then
            local givers = {}
            local take = {}
            for _, entry in ipairs(Advice.PickupList(result.best.zone.pickups, {level = level, grouped = grouped})) do
                if entry.verdict == "take" then take[entry.quest.id] = true end
            end
            for _, giver in ipairs(addon.ZoneAtlas.Givers(source, result.best.zone, 40)) do
                if take[giver.questID] then givers[#givers + 1] = giver end
            end
            result.firstStop = Advice.FirstStop(givers)
        end
        -- Finish here first: turn-ins waiting in this zone.
        result.readyHere = 0
        for _, quest in ipairs(S.eligibleQuests or {}) do
            local markers = S.questMarkers and S.questMarkers[quest.id]
            if quest.readyToTurnIn and markers and markers[1] and here and markers[1].mapID == here.mapID then result.readyHere = result.readyHere + 1 end
        end
        cached = {key = key, result = result}
        return result
    end

    -- Travel to a zone: walk, a known flight point there, or ship/zeppelin to another continent.
    -- Returns a function(zone) -> minutes, kind, flight point name.
    function F.TravelTo(here, faction)
        local playerMap = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
        local own = playerMap and addon.Client.MapPosition(playerMap)
        local world
        if own and C_Map.GetWorldPosFromMapPos and CreateVector2D then
            local ok, continent, point = pcall(C_Map.GetWorldPosFromMapPos, playerMap, CreateVector2D(own.x, own.y))
            if ok and point and addon.Client.Number(point.x) and addon.Client.Number(point.y) then world = {continent = continent, x = point.x, y = point.y} end
        end
        local factions = Enum and Enum.FlightPathFaction
        local mine = factions and faction and factions[faction]
        local pace = S.valueModel and addon.Client.Number(S.valueModel.speed)
        return function(zone)
            if here and zone.id == here.id then return 0, "here" end
            local center = zone.mapID and addon.QuestLocation.GetMarkerWorldPosition(C_Map, {mapID = zone.mapID, x = .5, y = .5})
            local yards
            if world and center and center.continent == world.continent then
                yards = math.sqrt((center.x - world.x) ^ 2 + (center.y - world.y) ^ 2)
            end
            local flight
            if C_TaxiMap and C_TaxiMap.GetTaxiNodesForMap and zone.mapID then
                local ok, nodes = pcall(C_TaxiMap.GetTaxiNodesForMap, zone.mapID)
                for _, node in ipairs(ok and nodes or {}) do
                    local usable = not factions or node.faction == factions.Neutral or node.faction == mine
                    if node.isUndiscovered == false and usable and type(node.name) == "string" then flight = node.name break end
                end
            end
            local same = here == nil or zone.continent == here.continent
            local minutes, kind = Advice.TravelMinutes({sameContinent = same, yards = yards, flight = flight, pace = pace})
            return minutes, kind, flight
        end
    end

    -- Your XP per hour: this session's rate, else the median of earlier sessions.
    function F.XPPerHour()
        local rate = S.session and S.session:Summary(F.SessionTime()).xpPerHour
        if rate then return rate end
        local character = ForeverQuestNavigatorCharacterDB
        local rates = {}
        for _, entry in ipairs(character and character.sessionHistory or {}) do
            if addon.Client.Number(entry.xpPerHour) and entry.xpPerHour > 0 then rates[#rates + 1] = entry.xpPerHour end
        end
        table.sort(rates)
        return rates[math.floor((#rates + 1) / 2)]
    end

    -- Road to 60: blocks of four levels with zones, dungeons and hours.
    function F.ShowRoad()
        local runner = F.AtlasRunner()
        if runner.zones == nil and not runner:Busy() then runner:Invalidate() end
        addon.ShowRoadPage(function()
            local zones = S.atlasRunner and S.atlasRunner.zones
            local level = addon.Client.Level()
            local maxLevel = GetMaxPlayerLevel and GetMaxPlayerLevel() or 60
            local perHour = F.XPPerHour()
            if not (zones and level) then return {unavailable = not addon.QuestieIntegration.IsReady()} end
            local road = Advice.Roadmap(zones, {level = level, xp = addon.Client.XP(), maxLevel = maxLevel, perHour = perHour,
                faction = UnitFactionGroup and UnitFactionGroup("player")})
            local character = ForeverQuestNavigatorCharacterDB
            local history = character and character.levelLog
            return {road = road, level = level, maxLevel = maxLevel, perHour = perHour,
                history = addon.LevelLog.Recent(history, 5), average = addon.LevelLog.Average(history, 5)}
        end, {zone = function(zone) F.ShowZones(zone.id) end})
    end

    -- Pickup verdicts for one zone, "take" limited to free log slots.
    function F.PickupAdvice(zone)
        local level = addon.Client.Level()
        local source = addon.ZoneAtlas.QuestieSource(C_QuestLog)
        local capacity = S.questCapacity
        return Advice.PickupList(F.ZonePickups(zone, source, level), {level = level,
            grouped = IsInGroup ~= nil and IsInGroup() == true, free = capacity and capacity.free})
    end

    -- Short line for the navigator footer when switching clearly pays off.
    function F.AdviceShort()
        -- With "Next step" on, the instruction in the status line says it (with the way).
        if S.settings.zoneAdvice == false or S.settings.nextStep ~= false then return end
        local result = F.ZoneAdvice()
        if result and result.switch then return L.AdviceShort:format(result.best.zone.name) end
    end

    -- Card at good moments (after turn-ins, level-up, zone nearly done), once per zone and level.
    function F.AdviceCard()
        if S.settings.zoneAdvice == false or S.settings.nextStep ~= false then return end
        local result = F.ZoneAdvice()
        if not (result and result.switch) then return end
        local key = tostring(result.here and result.here.id) .. ":" .. tostring(addon.Client.Level())
        S.comfort.adviceShown = S.comfort.adviceShown or {}
        if S.comfort.adviceShown[key] then return end
        S.comfort.adviceShown[key] = true
        local there, here = Advice.Describe(result)
        addon.Hint("zoneAdvice", L.AdviceCard:format(there, here or "", L.AdviceWhere))
    end

    -- Dungeons whose recommended level fits you now, with the atlas names where known.
    function F.FittingDungeons(level)
        local zones = S.atlasRunner and S.atlasRunner.zones or {}
        local function Name(area)
            for _, zone in ipairs(zones) do if zone.id == area then return zone.name end end
        end
        return addon.ZoneFacts.DungeonsFor(level or addon.Client.Level(), UnitFactionGroup and UnitFactionGroup("player"), Name), Name
    end
    -- Level-up: dungeons that newly fit get one card (setting "Suggest better zones").
    function F.DungeonLevelCard()
        local level = addon.Client.Level()
        if not level then return end
        local previous = S.comfort.dungeonLevel
        S.comfort.dungeonLevel = level
        if not previous or level <= previous or S.settings.zoneAdvice == false then return end
        local _, Name = F.FittingDungeons(level)
        local fresh = addon.ZoneFacts.NewDungeons(previous, level, UnitFactionGroup and UnitFactionGroup("player"), Name)
        if #fresh > 0 then addon.Hint("zoneAdvice", L.DungeonNewFit:format(addon.ZoneFacts.DescribeDungeons(fresh))) end
    end

    -- The world map draws a line to the recommended zone (setting "Suggest better zones").
    if addon.AtlasMapLayer then
        addon.AtlasMapLayer.advice = function()
            if S.settings.zoneAdvice == false then return nil end
            return F.ZoneAdvice()
        end
    end

    -- /fqn where and the Zones section's "Where next" tab: the comparison as a page.
    function F.ShowAdvicePage()
        local runner = F.AtlasRunner()
        if runner.zones == nil and not runner:Busy() then runner:Invalidate() end
        addon.ShowAdvicePage(function()
            return {result = F.ZoneAdvice(), level = addon.Client.Level(), unavailable = not addon.QuestieIntegration.IsReady()}
        end, {
            guide = function(result)
                local stop = result.firstStop
                if stop then F.GuideToPoint(stop.mapID, stop.x, stop.y, L.AdviceFirstStop:format(stop.count)) end
            end,
            zone = function(zone) F.ShowZones(zone.id) end,
        })
    end
end
