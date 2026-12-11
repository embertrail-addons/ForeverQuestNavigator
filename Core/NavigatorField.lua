local _, addon = ...
local L = addon.L
-- What FQN learns in the field and group help on the way: spawn memory, crowded camps,
-- the session time plan, where to bind the hearthstone, gathering tracking, respawn
-- countdown, the shared group route, who the group waits for and the arrow's colour.
-- Installed by Core/Bootstrap.lua with the shared state S and functions F.
addon.NavigatorField = {}

function addon.NavigatorField.Install(S, F)
    local flight = S.flight
    local mergeCache, zoneCache = {}, {}

    -- Account-wide stores: spawn points are the same for every character.
    local function Spawns()
        local db = ForeverQuestNavigatorDB
        if type(db) ~= "table" then return nil end
        if type(db.spawns) ~= "table" or type(db.spawns.quests) ~= "table" then db.spawns = addon.SpawnMemory.New() end
        return db.spawns
    end

    local function Field()
        S.insights.field = S.insights.field or {crowd = {}, progressAt = {}, told = {}}
        return S.insights.field
    end

    local function ZoneOf(mapID)
        if not mapID then return nil end
        if zoneCache[mapID] == nil then
            local zone = Enum and Enum.UIMapType and addon.QuestLocation.FindParentMap(C_Map, mapID, Enum.UIMapType.Zone)
            zoneCache[mapID] = zone or mapID
        end
        return zoneCache[mapID]
    end

    F.ZoneOf = ZoneOf

    local function PlayerPoint()
        local mapID = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
        local own = mapID and addon.Client.MapPosition(mapID)
        return own and {mapID = mapID, x = own.x, y = own.y} or nil
    end

    -- An objective made progress (NavigatorMotion): remember where you stand.
    function F.FieldProgress(questID, index)
        local field = Field()
        field.progressAt[questID] = F.SessionTime()
        if S.settings.spawnMemory == false or flight.active or (IsInInstance and IsInInstance()) then return end
        local store, point = Spawns(), PlayerPoint()
        if store and point then
            addon.SpawnMemory.Record(store, questID, index, point, GetServerTime and GetServerTime() or 0)
            if F.GuildShareSpawn then F.GuildShareSpawn(questID, index, point) end
        end
    end

    -- Quest markers with the learned points (cached; unchanged lists when nothing is learned).
    function F.FieldMarkers(markers)
        if S.settings.spawnMemory == false then return markers end
        return addon.SpawnMemory.Merge(markers, Spawns(), mergeCache)
    end

    -- Learned points of quests that left the log are dropped once per session.
    function F.FieldPrune(quests)
        local field = Field()
        if field.pruned or not quests or #quests == 0 then return end
        field.pruned = true
        local keep = {}
        for _, quest in ipairs(quests) do keep[quest.id] = true end
        addon.SpawnMemory.Prune(Spawns(), keep)
    end

    -- Session time plan (/fqn time 45 also starts the timer; /fqn time off stops it).
    function F.StartTimeBudget(minutes)
        S.insights.timeBudget = addon.TimeBudget.Start(minutes, F.SessionTime())
        Field().budgetPhase = nil
        return S.insights.timeBudget
    end

    local function ReadyCount()
        local count = 0
        for _, quest in ipairs(S.eligibleQuests or {}) do if quest.readyToTurnIn then count = count + 1 end end
        return count
    end

    local function CheckBudget(field, now)
        local budget = S.insights.timeBudget
        if not budget then return end
        local phase, left = addon.TimeBudget.Phase(budget, now, ReadyCount())
        if phase ~= field.budgetPhase then
            field.budgetPhase = phase
            if phase == "wrapup" then addon.Notice(L.TimeWrapUp:format(math.max(1, math.ceil(left / 60)), ReadyCount()))
            elseif phase == "over" then addon.Notice(L.TimeOver) S.insights.timeBudget = nil end
        end
    end

    -- Crowded camp: several other players at the objective and no progress for 90 s.
    local function CheckCrowd(field, now, active, measured)
        if S.settings.busyCamps == false or not active or active.readyToTurnIn then return end
        local progressAt = field.progressAt[active.id]
        local crowded = addon.CrowdCheck.Check(field.crowd, {questID = active.id, players = addon.NameplateMarks.OtherPlayers(),
            yards = measured and measured.yards, progressed = progressAt and now - progressAt < 30, now = now})
        if crowded then
            addon.Ask("busyCamps", L.CrowdTitle, L.CrowdText:format(active.title or L.QuestNumber:format(active.id)), L.AnotherCamp,
                function() F.SwitchCamp(active.id) F.ScheduleRefresh() end)
        end
    end

    -- Hearthstone in another zone than the one you quest in now, and little left there.
    local function CheckBind(field)
        if S.settings.bindHint == false then return end
        local hearth = ForeverQuestNavigatorCharacterDB and ForeverQuestNavigatorCharacterDB.hearth
        local zone = S.playerZoneID and ZoneOf(S.playerZoneID)
        if not (hearth and hearth.mapID and zone) or field.told["bind:" .. zone] then return end
        local hearthZone = ZoneOf(hearth.mapID)
        local here, there = 0, 0
        for _, quest in ipairs(S.eligibleQuests or {}) do
            local measured = S.questMeasurements and S.questMeasurements[quest.id]
            local markers = S.questMarkers and S.questMarkers[quest.id]
            local marker = measured and measured.marker or markers and markers[1]
            local questZone = marker and ZoneOf(marker.mapID)
            if questZone and not quest.readyToTurnIn then
                if questZone == zone then here = here + 1 elseif questZone == hearthZone then there = there + 1 end
            end
        end
        if addon.BindAdvice.Check({zone = zone, hearthZone = hearthZone, here = here, there = there}) then
            field.told["bind:" .. zone] = true
            local info = C_Map.GetMapInfo and C_Map.GetMapInfo(zone)
            addon.Hint("bindHint", L.BindHint:format(hearth.name or L.HearthUnknown, info and info.name or ""))
        end
    end

    -- Gathering tracking (Find Minerals / Find Herbs) is off although you know it.
    local function Known(spell)
        if IsPlayerSpell then return IsPlayerSpell(spell) == true end
        return IsSpellKnown and IsSpellKnown(spell) == true or false
    end
    local function TrackingActive(spell)
        if C_Minimap and C_Minimap.GetNumTrackingTypes and C_Minimap.GetTrackingInfo then
            local okCount, count = pcall(C_Minimap.GetNumTrackingTypes)
            if not (okCount and type(count) == "number") then return nil end
            for index = 1, count do
                local ok, info, _, active, _, _, spellID = pcall(C_Minimap.GetTrackingInfo, index)
                if ok and type(info) == "table" then active, spellID = info.active, info.spellID end
                if ok and spellID == spell then return active == true end
            end
            return false
        end
        if GetTrackingTexture and GetSpellTexture then
            local texture = GetTrackingTexture()
            return texture ~= nil and texture == GetSpellTexture(spell)
        end
        return nil
    end
    local function CheckGathering(field)
        if S.settings.gatheringHint == false or field.told.gathering then return end
        local missing = addon.Gathering.Missing({known = Known, active = TrackingActive})
        field.told.gathering = true
        if #missing > 0 then
            local names = {}
            for _, key in ipairs(missing) do names[#names + 1] = L["Gathering_" .. key] end
            addon.Hint("gatheringHint", L.GatheringHint:format(table.concat(names, ", ")))
        end
    end

    -- Flight point chosen on the taxi map (hooked TakeTaxiNode): remember the zone you fly to.
    function F.FieldTaxiTaken(index)
        local field = Field()
        field.destination = nil
        if not (GetTaxiMapID and C_TaxiMap and C_TaxiMap.GetAllTaxiNodes and C_Map and C_Map.GetMapInfoAtPosition) then return end
        local okMap, taxiMap = pcall(GetTaxiMapID)
        if not (okMap and type(taxiMap) == "number" and taxiMap > 0) then return end
        local okNodes, nodes = pcall(C_TaxiMap.GetAllTaxiNodes, taxiMap)
        for _, node in ipairs(okNodes and type(nodes) == "table" and nodes or {}) do
            local marker = node.slotIndex == index and addon.QuestLocation.GetFlightMarker(taxiMap, node)
            if marker then
                local okInfo, info = pcall(C_Map.GetMapInfoAtPosition, taxiMap, marker.x, marker.y)
                local zone = okInfo and type(info) == "table" and info.mapID and ZoneOf(info.mapID)
                if zone then field.destination = {zone = zone, name = marker.name, at = F.SessionTime()} end
                return
            end
        end
    end

    local function QuestZones(questID)
        local zones = {}
        local measured = S.questMeasurements and S.questMeasurements[questID]
        local zone = measured and measured.marker and ZoneOf(measured.marker.mapID)
        if zone then zones[zone] = true end
        for _, marker in ipairs(S.questMarkers and S.questMarkers[questID] or {}) do
            zone = ZoneOf(marker.mapID)
            if zone then zones[zone] = true end
        end
        return zones
    end

    -- The best quest of a zone unless the quest you fly for is there. inFlight: suggested at
    -- take-off for the flight's destination (shown during the flight already).
    local function SuggestFor(zone, previousQuestID, ranked, inFlight)
        if S.manualQuestID or (S.workspace and S.workspace:Current()) or addon.ExcursionPlan.Current(S.insights.excursion)
            or (IsInInstance and IsInInstance()) then return end
        local list = {}
        for _, quest in ipairs(ranked or {}) do list[#list + 1] = {id = quest.id, zones = QuestZones(quest.id)} end
        local choice = addon.LandingPick.Choose({zone = zone, ranked = list,
            previousZones = previousQuestID and QuestZones(previousQuestID)})
        local info = C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(zone)
        local zoneName = info and info.name or ""
        if choice == "none" then
            addon.Hint("flightSuggest", (inFlight and L.FlightNoQuest or L.LandedNoQuest):format(zoneName))
        elseif type(choice) == "number" then
            local title
            for _, quest in ipairs(ranked) do if quest.id == choice then title = quest.title break end end
            S.insights.landingPick = {id = choice, zone = zone}
            if inFlight then flight.questID = choice end
            addon.Hint("flightSuggest", (inFlight and L.FlightSuggest or L.LandedSuggest):format(zoneName, title or L.QuestNumber:format(choice)))
        end
    end

    -- Take-off and landing (NavigatorMotion). At take-off with a known destination the
    -- suggestion comes right away; otherwise after landing.
    function F.FieldLanded(flying, previousQuestID)
        local field = Field()
        if not flying then
            field.landed = {questID = previousQuestID, at = F.SessionTime()}
            return
        end
        S.insights.landingPick, field.landed = nil, nil
        local destination = field.destination
        field.destination = nil
        if destination and F.SessionTime() - destination.at <= addon.LandingPick.WAIT then
            local snapshot = S.navigationSnapshot
            local shown = S.shownQuests and S.shownQuests[1]
            SuggestFor(destination.zone, shown and shown.id, snapshot and snapshot.ranked, true)
        end
    end

    -- After planning: landed somewhere else than the quest you flew for? Suggest the best
    -- quest of the landing zone (shown until you pick another or leave the zone).
    function F.FieldLanding(ranked)
        local field = Field()
        local zone = S.playerZoneID and ZoneOf(S.playerZoneID)
        local pick = S.insights.landingPick
        if pick then
            local stillOpen
            for _, quest in ipairs(ranked or {}) do if quest.id == pick.id then stillOpen = not quest.readyToTurnIn break end end
            if zone ~= pick.zone or not stillOpen then S.insights.landingPick = nil end
        end
        local landed = field.landed
        if not landed or flight.active then return end
        if F.SessionTime() - landed.at > addon.LandingPick.WAIT then field.landed = nil return end
        local here = PlayerPoint()
        -- The quest markers are rebuilt for the new zone by the refresh after landing.
        if not (zone and here and ZoneOf(here.mapID) == zone) then return end
        field.landed = nil
        SuggestFor(zone, landed.questID, ranked, false)
    end

    if hooksecurefunc and TakeTaxiNode then
        hooksecurefunc("TakeTaxiNode", function(index) pcall(F.FieldTaxiTaken, index) end)
    end

    -- Runs with the navigator's motion updates, at most every 5 seconds.
    function F.FieldUpdate(active, measured)
        local now = F.SessionTime()
        local field = Field()
        if field.at and now - field.at < 5 then return end
        field.at, field.startAt = now, field.startAt or now
        if flight.active or (IsInInstance and IsInInstance()) then return end
        CheckBudget(field, now)
        if not (InCombatLockdown and InCombatLockdown()) then
            CheckCrowd(field, now, active, measured)
            if not field.bindAt or now - field.bindAt >= 60 then field.bindAt = now CheckBind(field) end
            if now - field.startAt >= 120 then CheckGathering(field) end
        end
    end

    -- Group mates on your map in yards (party only, outdoors).
    local function Mates()
        local mates = {}
        local mapID = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
        local width, height
        if mapID and C_Map.GetMapWorldSize then width, height = C_Map.GetMapWorldSize(mapID) end
        local function Yards(point)
            if not (point and addon.Client.Number(width) and addon.Client.Number(height) and width > 0 and height > 0) then return nil end
            return {x = point.x * width, y = point.y * height}
        end
        for index = 1, 4 do
            local unit = "party" .. index
            if addon.Client.Flag(UnitExists, unit) == true then
                mates[#mates + 1] = {name = addon.Client.NameRealm(unit), dead = addon.Client.Flag(UnitIsDeadOrGhost, unit) == true,
                    flying = addon.Client.Flag(UnitOnTaxi, unit) == true,
                    point = Yards(mapID and addon.Client.MapPosition(mapID, unit))}
            end
        end
        return mates, Yards(mapID and addon.Client.MapPosition(mapID))
    end

    -- Extra status line: who the group waits for, the respawn countdown, the time plan.
    function F.FieldStatus(active, working)
        local lines = {}
        if S.settings.groupWaitHint ~= false and IsInGroup and IsInGroup() and not (IsInRaid and IsInRaid())
            and not (IsInInstance and IsInInstance()) and not flight.active then
            local mates, me = Mates()
            local wait = addon.GroupWait.Check(me, mates)
            if wait and wait.name then
                lines[#lines + 1] = wait.reason == "dead" and L.WaitDead:format(wait.name)
                    or wait.reason == "flying" and L.WaitFlying:format(wait.name)
                    or L.WaitFar:format(wait.name, math.floor(wait.yards or 0))
            end
        end
        if working and active and not active.readyToTurnIn and F.TargetMarkEntries then
            for _, entry in ipairs(F.TargetMarkEntries() or {}) do
                local seconds = entry.kind ~= "turnIn" and entry.name and addon.NameplateMarks.RespawnSeconds(entry.name)
                if seconds then
                    lines[#lines + 1] = L.RespawnCountdown:format(entry.name, math.floor(seconds / 60), math.floor(seconds % 60))
                    break
                end
            end
        end
        local budget = S.insights.timeBudget
        local phase, left = addon.TimeBudget.Phase(budget, F.SessionTime(), ReadyCount())
        if phase == "wrapup" then lines[#lines + 1] = L.TimeLeftWrapUp:format(math.max(1, math.ceil(left / 60))) end
        return #lines > 0 and table.concat(lines, "\n") or nil
    end

    -- Situation flags and the other loaded addons for the problem report (/fqn problem).
    function F.Situation()
        return {combat = InCombatLockdown and InCombatLockdown() == true, mounted = IsMounted and IsMounted() == true,
            flying = flight.active == true, instance = IsInInstance and IsInInstance() == true,
            group = IsInGroup and IsInGroup() == true}
    end
    function F.OtherAddons()
        local names = {}
        local count = C_AddOns and C_AddOns.GetNumAddOns and C_AddOns.GetNumAddOns() or 0
        for index = 1, count do
            local ok, name = pcall(C_AddOns.GetAddOnInfo, index)
            if ok and type(name) == "string" and name ~= "ForeverQuestNavigator" and C_AddOns.IsAddOnLoaded(index) then
                names[#names + 1] = name
            end
        end
        table.sort(names)
        return names
    end

    -- Arrow colour: blue at a flight master stop, green at the target, yellow on the way.
    function F.ArrowTone(arrived, working)
        if S.settings.arrowColors == false then return nil end
        if S.temporaryDetour and S.temporaryDetour.navi then return "navi" end
        if arrived or working then return "here" end
        return "travel"
    end

    -- Group route: the quests you share with FQN mates in walking order, adopted here and
    -- offered to the group (they confirm before anything changes).
    function F.GroupRoute()
        if not (S.settings and S.settings.groupSync) then print("FQN | " .. L.TourShareNeedsSync) return false end
        local channel = IsInRaid and IsInRaid() and "RAID" or IsInGroup and IsInGroup() and "PARTY" or nil
        if not channel then print("FQN | " .. L.TourShareNoGroup) return false end
        local player = F.PlayerWorld and F.PlayerWorld()
        local stops = addon.GroupRoute.Build(S.eligibleQuests, addon.GroupSync.peers, function(questID)
            local measured = S.questMeasurements and S.questMeasurements[questID]
            local marker = measured and measured.marker
            return marker and addon.QuestLocation.GetMarkerWorldPosition(C_Map, marker) or nil
        end, player)
        if #stops == 0 then print("FQN | " .. L.GroupRouteEmpty) return false end
        if F.AdoptTour then F.AdoptTour(stops) end
        local ok = addon.GroupSync.ShareTour(C_ChatInfo, channel, stops)
        print("FQN | " .. (ok and L.GroupRouteShared:format(#stops) or L.TourShareFailed))
        return ok
    end
end
