local _, addon = ...
local L = addon.L
-- Navi: picks the fastest way to the shown quest (walk, flight, hearthstone), points the arrow
-- at the flight master first, marks the flight point on the flight map and learns how long
-- your flights take. Installed by Core/Bootstrap.lua with the shared state S and functions F.
addon.NavigatorNavi = {}

function addon.NavigatorNavi.Install(S, F)
    local flight = S.flight
    local Route = addon.RoutePlanner
    local nodeCache = {}

    -- Learned flight times are the same for every character: kept account-wide.
    local function Store()
        local db = ForeverQuestNavigatorDB
        if type(db) ~= "table" then return nil end
        if type(db.navi) ~= "table" then db.navi = {} end
        return db.navi
    end

    local function Continent(mapID)
        if not (mapID and Enum and Enum.UIMapType and C_Map and C_Map.GetMapInfo) then return end
        return addon.QuestLocation.FindParentMap(C_Map, mapID, Enum.UIMapType.Continent)
    end

    -- Your position in world coordinates (not cached: it changes all the time) and your map.
    function F.PlayerWorld()
        local mapID = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
        local own = mapID and addon.Client.MapPosition(mapID)
        if not (own and C_Map.GetWorldPosFromMapPos and CreateVector2D) then return nil, mapID end
        local ok, continent, point = pcall(C_Map.GetWorldPosFromMapPos, mapID, CreateVector2D(own.x, own.y))
        if ok and point and addon.Client.Number(continent) and addon.Client.Number(point.x) and addon.Client.Number(point.y) then
            return {continent = continent, x = point.x, y = point.y}, mapID
        end
        return nil, mapID
    end

    -- Known and still unknown flight points of a continent in world coordinates (cached 30 s).
    function F.FlightNodes(continentMap)
        local now = F.SessionTime()
        local cached = nodeCache[continentMap]
        if cached and now - cached.at < 30 then return cached.known, cached.unknown end
        local known, unknown = {}, {}
        local factions = Enum and Enum.FlightPathFaction
        local faction = UnitFactionGroup and UnitFactionGroup("player")
        local mine = factions and faction and factions[faction]
        local ok, nodes = false, nil
        if C_TaxiMap and C_TaxiMap.GetTaxiNodesForMap then ok, nodes = pcall(C_TaxiMap.GetTaxiNodesForMap, continentMap) end
        for _, node in ipairs(ok and nodes or {}) do
            local usable = not factions or node.faction == factions.Neutral or node.faction == mine
            local position = node.position
            if usable and type(node.name) == "string" and node.name ~= "" and position
                and addon.Client.Number(position.x) and addon.Client.Number(position.y) then
                local world = addon.QuestLocation.GetMarkerWorldPosition(C_Map, {mapID = continentMap, x = position.x, y = position.y})
                if world then
                    local entry = {id = node.nodeID, name = node.name, x = world.x, y = world.y,
                        mapID = continentMap, mapX = position.x, mapY = position.y}
                    local confirmed = flight.confirmedPoints and flight.confirmedPoints[node.nodeID]
                    if node.isUndiscovered == false or confirmed then known[#known + 1] = entry
                    elseif node.isUndiscovered == true then unknown[#unknown + 1] = entry end
                end
            end
        end
        nodeCache[continentMap] = {at = now, known = known, unknown = unknown}
        return known, unknown
    end

    local function HearthReady()
        local id = addon.HearthHint and addon.HearthHint.ITEM
        if not (id and GetItemCount and GetItemCount(id) > 0) then return false end
        local cooldown = C_Container and C_Container.GetItemCooldown or GetItemCooldown
        local start, duration = cooldown and cooldown(id)
        return not (start and duration and start > 0 and duration > 1.5)
    end

    local function HearthWorld(continent)
        local hearth = ForeverQuestNavigatorCharacterDB and ForeverQuestNavigatorCharacterDB.hearth
        if not (hearth and hearth.mapID) then return end
        local world = addon.QuestLocation.GetMarkerWorldPosition(C_Map, {mapID = hearth.mapID, x = hearth.x, y = hearth.y})
        if world and world.continent == continent then return {x = world.x, y = world.y, name = hearth.name} end
    end

    -- Your measured pace is in yards per minute; running without a mount is about 7 yards a second.
    local function Pace()
        local speed = S.valueModel and addon.Client.Number(S.valueModel.speed) and S.valueModel.speed
        return speed and speed > 0 and speed / 60 or 7
    end

    local function ClearDetour()
        if S.temporaryDetour and S.temporaryDetour.navi then
            S.temporaryDetour, S.detourMeasurement = nil, nil
            if S.tracker then S.tracker:SetDetour(nil) end
        end
    end

    -- Every 3 s: the fastest way to the shown quest. A flight turns into a stop at the flight
    -- master; a stop you set yourself, an outing or helping a mate keeps priority.
    function F.NaviUpdate()
        local detour = S.temporaryDetour
        if S.settings.naviFlights == false or flight.active or (IsInInstance and IsInInstance())
            or (detour and not detour.navi) or S.insights.helping then
            if S.settings.naviFlights == false then ClearDetour() S.insights.navi = nil end
            return
        end
        local active = S.shownQuests and S.shownQuests[1]
        if S.insights.naviOff and S.insights.naviOff == (active and active.id) then
            S.insights.navi = nil
            return
        end
        S.insights.naviOff = nil
        local now, state = F.SessionTime(), S.insights.navi
        if state and state.questID == (active and active.id) and now < state.at + 3 then return end
        local measurement = active and S.questMeasurements and S.questMeasurements[active.id]
        local target = measurement and (measurement.objectiveMarker or measurement.marker)
        local plan
        if target and addon.Client.Number(measurement.yards) and measurement.yards >= Route.MIN_YARDS then
            local player, mapID = F.PlayerWorld()
            local goal = addon.QuestLocation.GetMarkerWorldPosition(C_Map, target)
            local continentMap = Continent(mapID)
            if player and goal and continentMap and goal.continent == player.continent then
                local known, unknown = F.FlightNodes(continentMap)
                local hearth = S.settings.naviHearth ~= false and HearthReady() and HearthWorld(player.continent) or nil
                plan = Route.Plan({player = player, target = goal, nodes = known, pace = Pace(), store = Store(), hearth = hearth,
                    prefer = state and state.questID == active.id and state.plan and state.plan.key or nil})
                local pickUp = Route.PickUp(player, goal, unknown)
                S.insights.naviPicked = S.insights.naviPicked or {}
                if pickUp and not S.insights.naviPicked[pickUp.id] then
                    S.insights.naviPicked[pickUp.id] = true
                    addon.Notice(L.NaviPickUp:format(pickUp.name))
                end
            end
        end
        S.insights.navi = {questID = active and active.id, at = now, plan = plan, status = Route.Describe(plan, L)}
        local first = plan and plan.kind == "flight" and plan.steps[1]
        if not (first and first.kind == "walk") then ClearDetour() return end
        local node, fly = first.to, plan.steps[2]
        if not (detour and detour.navi and detour.nodeID == node.id) then
            local point = addon.TemporaryDetour.New(node.mapID, node.mapX, node.mapY, L.NaviFlightMaster:format(node.name))
            if not point then return end
            point.navi, point.nodeID = true, node.id
            S.temporaryDetour, S.detourMeasurement = point, nil
        end
        S.temporaryDetour.status = first.yards < 40 and L.NaviAtFlight:format(fly.to.name) or S.insights.navi.status
    end

    -- Flight map opened: name the flight point to choose and mark it, if the map has buttons.
    function F.NaviTaxiOpened()
        local state = S.insights.navi
        local fly
        for _, step in ipairs(state and state.plan and state.plan.steps or {}) do if step.kind == "fly" then fly = step end end
        if not fly then return end
        addon.Notice(L.NaviChooseFlight:format(fly.to.name, math.max(1, math.ceil(fly.seconds / 60))))
        if not (NumTaxiNodes and TaxiNodeName and CreateFrame) then return end
        local ok, count = pcall(NumTaxiNodes)
        for index = 1, ok and type(count) == "number" and math.min(count, 100) or 0 do
            local named, name = pcall(TaxiNodeName, index)
            local button = _G["TaxiButton" .. index]
            if named and name == fly.to.name then addon.SmartKey.taxiIndex = index end
            if named and name == fly.to.name and button then
                local glow = S.insights.naviGlow or CreateFrame("Frame", nil, button)
                S.insights.naviGlow = glow
                glow:SetParent(button) glow:ClearAllPoints() glow:SetPoint("CENTER", button) glow:SetSize(40, 40)
                if not glow.texture then
                    glow.texture = glow:CreateTexture(nil, "OVERLAY")
                    glow.texture:SetAllPoints() glow.texture:SetTexture("Interface\\Buttons\\CheckButtonGlow")
                    if glow.texture.SetBlendMode then glow.texture:SetBlendMode("ADD") end
                end
                glow:Show()
            end
        end
    end
    function F.NaviTaxiClosed()
        addon.SmartKey.taxiIndex = nil
        if S.insights.naviGlow then S.insights.naviGlow:Hide() end
    end

    -- Take-off and landing: the flight time between the two flight points is remembered.
    function F.NaviFlightChanged(flying)
        local player, mapID = F.PlayerWorld()
        local continentMap = Continent(mapID)
        local known = continentMap and F.FlightNodes(continentMap) or {}
        local nearest = player and Route.Nearest(known, player, 1)[1]
        local node = nearest and nearest.yards <= 150 and nearest.node or nil
        local clock = GetTime and GetTime()
        if flying then
            S.insights.naviFlight = node and clock and {from = node, at = clock} or nil
            ClearDetour()
            return
        end
        local started = S.insights.naviFlight
        S.insights.naviFlight, S.insights.navi = nil, nil
        if started and node and clock then Route.Learn(Store(), started.from, node, clock - started.at) end
    end
end
