local _, addon = ...
local L = addon.L
local integration = addon.QuestieIntegration
-- Quest log button and menu, the Questie tracker menu and connection, opening quest and
-- offer maps, route stops, target reports and switching camps.
-- Installed by Core/Bootstrap.lua with the shared navigator state S, functions F and
-- shared tables.
addon.NavigatorQuestie = {}

function addon.NavigatorQuestie.Install(S, F, shared)
    local function AddQuestLogButton()
        if S.questLogButton or not (QuestMapFrame and QuestMapFrame.DetailsFrame and hooksecurefunc
            and QuestMapFrame_ShowQuestDetails) then return end
        S.questLogDetails = QuestMapFrame.DetailsFrame
        local back = S.questLogDetails.BackFrame and S.questLogDetails.BackFrame.BackButton
        S.questLogButton = CreateFrame("Button", nil, S.questLogDetails.BackFrame or S.questLogDetails, "UIPanelButtonTemplate")
        S.questLogButton:SetSize(165, 22)
        if back then
            S.questLogButton:SetPoint("LEFT", back, "RIGHT", 7, 0)
        else
            S.questLogButton:SetPoint("TOPRIGHT", -25, -14)
        end
        S.questLogButton:SetScript("OnClick", function()
            local id = S.questLogDetails.questID
            if id == S.manualQuestID then
                F.SelectQuest(nil)
            elseif F.CanPinQuest(id) then
                F.SelectQuest(id)
            end
        end)
        hooksecurefunc("QuestMapFrame_ShowQuestDetails", F.UpdateQuestLogButton)
        F.UpdateQuestLogButton()
    end

    local function AddQuestLogMenu()
        if not (Menu and Menu.ModifyMenu) then return end
        Menu.ModifyMenu("MENU_QUEST_MAP_LOG_TITLE", function(owner, menu)
            local id = owner and owner.questID
            if type(id) ~= "number" or id <= 0 or not (C_QuestLog and C_QuestLog.IsOnQuest
                and C_QuestLog.IsOnQuest(id)) then return end
            if id == S.manualQuestID then
                menu:CreateButton(L.ClearActiveQuest, function() F.SelectQuest(nil) end)
            elseif F.CanPinQuest(id) then
                menu:CreateButton(L.SetActiveQuest, function()
                    if F.CanPinQuest(id) then F.SelectQuest(id) end
                end)
            end
        end)
    end

    local function AddQuestieTrackerMenu()
        if S.questieTrackerMenuHooked or not (integration.IsReady() and hooksecurefunc) then return end
        local ok, menu = pcall(QuestieLoader.ImportModule, QuestieLoader, "TrackerMenu")
        if not (ok and menu and type(menu.addShowInQuestLogOption) == "function") then return end
        hooksecurefunc(menu, "addShowInQuestLogOption", function(entries, quest)
            local id = quest and quest.Id
            if not F.CanPinQuest(id) then return end
            entries[#entries + 1] = {
                text = id == S.manualQuestID and L.ClearActiveQuest or L.SetActiveQuest,
                func = function()
                    if id == S.manualQuestID then
                        F.SelectQuest(nil)
                    elseif F.CanPinQuest(id) then
                        F.SelectQuest(id)
                    end
                end,
            }
        end)
        S.questieTrackerMenuHooked = true
    end

    local function ConnectQuestie()
        AddQuestieTrackerMenu()
        local api = Questie and Questie.API
        if api and api.RegisterOnReady and not S.questieReadyRegistered then
            S.questieReadyRegistered = pcall(api.RegisterOnReady, function()
                AddQuestieTrackerMenu()
                F.UpdateQuestieTicker()
                F.ScheduleRefresh()
            end)
        end
    end

    local GetQuestDestination = function(questID)
        local measurement = S.questMeasurements and S.questMeasurements[questID]
        local markers = S.questMarkers and S.questMarkers[questID]
        local marker = measurement and measurement.marker or markers and markers[1]
        if not measurement and S.avoidedObjectives[questID] then
            marker = nil
            for _, candidate in ipairs(markers or {}) do
                if not S.avoidedObjectives[questID][candidate.objectiveIndex] then marker = candidate break end
            end
            if not marker then return end
        end
        if not (C_Map and markers) then return end
        local cached = S.questDestinations[questID]
        if cached and cached.marker == marker then return cached end
        local mapType = Enum and Enum.UIMapType
        local ready = C_QuestLog and C_QuestLog.IsComplete and C_QuestLog.IsComplete(questID)
        local mapID, target, turnInName, questieTrigger
        if marker and ((S.objectiveMarkers and S.objectiveMarkers[questID]) or marker.objective or marker.outdoorTurnIn or marker.personalCorrection) then
            mapID = marker.mapID
            turnInName = marker.turnInName
        elseif integration.IsReady() then
            if ready and S.questTargetMaps and mapType then
                local turnIn, _, name = addon.QuestieRoutes.GetOutdoorTurnInMarker(C_Map, mapType, S.questTargetMaps, questID)
                mapID = turnIn and turnIn.mapID
                target = turnIn
                turnInName = name
            elseif not ready then
                local ambiguous, trigger
                mapID, ambiguous, trigger = addon.QuestieRoutes.GetObjectiveMap(C_Map, mapType, questID)
                if ambiguous and marker then mapID = marker.mapID end
                if trigger and addon.QuestLocation.IsOutdoorMap(C_Map, mapType, trigger.mapID, S.questTargetMaps) then
                    local objective = addon.QuestLog.GetNextObjective(C_QuestLog, questID)
                    if not objective or objective.type == "event" then questieTrigger = trigger end
                end
            end
        end
        mapID = mapID or addon.QuestLocation.GetDestinationMap(C_Map, mapType, questID, marker)
            or (marker and marker.mapID) or markers.mapID
        if not mapID then return end
        if marker then target = addon.QuestLocation.ProjectMarker(C_Map, marker, mapID) or marker end
        local zoneID, zoneName = addon.QuestLocation.GetZone(C_Map, mapType, target and target.mapID or mapID)
        local destination = {
            mapID = mapID, zoneID = zoneID, zoneName = zoneName, marker = marker, target = target,
            turnInName = turnInName, questieTrigger = questieTrigger,
        }
        S.questDestinations[questID] = destination
        return destination
    end

    local function OpenQuestMap(questID)
        if not (C_Map and C_Map.OpenWorldMap) then return end
        if InCombatLockdown and InCombatLockdown() then
            print(L.CombatMap)
            return
        end
        local destination = GetQuestDestination(questID)
        if not destination then return end
        local target = destination.target
        local mapID = target and target.mapID or destination.mapID
        local accepted = C_QuestLog and C_QuestLog.IsOnQuest and C_QuestLog.IsOnQuest(questID)
        local mapOpened = accepted and not (QuestMapFrame and QuestMapFrame.DetailsFrame)
        if mapOpened then addon.Client.OpenMap(mapID) end
        if not (accepted and addon.OpenQuestDetails(questID, mapID)) then
            if accepted and C_QuestLog.SetSelectedQuest then C_QuestLog.SetSelectedQuest(questID) end
            if not mapOpened then addon.Client.OpenMap(mapID) end
        end
        S.markedQuestID = questID
        addon.ShowQuestMapMarker(target, F.ClearMapMarker, F.CurrentMapRoute(questID))
        if EventRegistry and EventRegistry.TriggerEvent then
            EventRegistry:TriggerEvent("MapCanvas.PingQuestID", questID)
        end
    end

    local function OpenOfferMap(id)
        local offer
        for _, candidate in ipairs(S.nearbyOffers or {}) do
            if candidate.id == id then offer = candidate break end
        end
        if not (offer and offer.marker and C_Map and C_Map.OpenWorldMap) then return end
        if InCombatLockdown and InCombatLockdown() then print(L.CombatMap) return end
        S.markedQuestID = nil
        addon.Client.OpenMap(offer.marker.mapID)
        addon.ShowQuestMapMarker(offer.marker, F.ClearMapMarker, {{target = offer.marker, quest = offer, single = true}})
    end

    local function OpenRouteStop(stop)
        if not stop or not stop.target then return end
        if stop.quest and C_QuestLog.IsOnQuest(stop.quest.id) and stop.action ~= "accept" then
            local destination = GetQuestDestination(stop.quest.id)
            local target = destination and destination.target
            if target and target.mapID == stop.target.mapID and target.x == stop.target.x and target.y == stop.target.y then
                OpenQuestMap(stop.quest.id)
                return
            end
        end
        if InCombatLockdown and InCombatLockdown() then print(L.CombatMap) return end
        if not (C_Map and C_Map.OpenWorldMap) then return end
        S.markedQuestID = nil
        addon.Client.OpenMap(stop.target.mapID)
        addon.ShowQuestMapMarker(stop.target, F.ClearMapMarker)
    end

    local function ShowTargetReport(questID, isOffer)
        local measured = S.questMeasurements and S.questMeasurements[questID]
        if isOffer then
            for _, offer in ipairs(S.nearbyOffers or {}) do if offer.id == questID then measured = offer break end end
        end
        local function Point(point)
            if not addon.TravelSupport.ValidPoint(point) then return "unknown" end
            return ("map=%d x=%.6f y=%.6f objective=%s access=%s"):format(point.mapID, point.x, point.y,
                tostring(point.objectiveIndex or "unknown"), tostring(point.accessPoint == true))
        end
        local playerMap = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
        local position = playerMap and addon.Client.MapPosition(playerMap)
        local player = position and { mapID = playerMap, x = position.x, y = position.y }
        local text = table.concat({ "FQN target position feedback", "reportedQuest=" .. tostring(questID),
            "kind=" .. (isOffer and "quest offer" or "accepted quest"),
            "navigationTarget: " .. Point(measured and measured.marker),
            "objectiveTarget: " .. Point(measured and (measured.objectiveMarker or measured.marker)),
            "playerPosition: " .. Point(player), "", L.ReportDescription, "", F.BuildDiagnostics() }, "\n")
        addon.ShowPositionReport(text)
    end

    local function SwitchCamp(questID)
        local quest
        for _, candidate in ipairs(S.eligibleQuests or {}) do if candidate.id == questID then quest = candidate break end end
        local current = quest and S.questMeasurements and S.questMeasurements[questID]
        local alternative = quest and addon.CampAlternatives.Switch(C_Map, quest, current, S.questMarkers[questID], S.campAvoidance, F.SessionTime())
        if not alternative then print(L.NoAlternativeCamp) return end
        local held = S.heldQuest
        F.SelectQuest(questID)
        if held and held.id == questID then S.heldQuest = held end
        S.objectiveLock = {questID = questID, index = alternative.objectiveIndex}
        S.previousObjectives[questID], S.outing = nil, nil
    end

    F.AddQuestLogButton = AddQuestLogButton
    F.AddQuestLogMenu = AddQuestLogMenu
    F.ConnectQuestie = ConnectQuestie
    F.GetQuestDestination = GetQuestDestination
    F.OpenOfferMap = OpenOfferMap
    F.OpenQuestMap = OpenQuestMap
    F.OpenRouteStop = OpenRouteStop
    F.ShowTargetReport = ShowTargetReport
    F.SwitchCamp = SwitchCamp
end
