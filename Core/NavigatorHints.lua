local _, addon = ...
local L = addon.L
local integration = addon.QuestieIntegration
-- Hints and small actions of the navigator: offer rescans, hearthstone and turn-in
-- collector hints, quest sounds, profiles, bag access, learned values and the time tour.
-- Installed by Core/Bootstrap.lua with the shared navigator state S and functions F.
addon.NavigatorHints = {}

function addon.NavigatorHints.Install(S, F)
    function F.OfferRescanDue()
        local now, last = F.SessionTime(), S.insights.offersAt
        if not last then return true end
        if now - last < 5 then return false end
        if now - last >= 30 then return true end
        local mapID = C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
        local position = mapID and addon.Client.MapPosition(mapID)
        local x, y = position and position.x, position and position.y
        local previous = S.insights.offersPosition
        if not (x and y) then return true end
        local moved = not previous or previous.mapID ~= mapID or math.abs(previous.x - x) + math.abs(previous.y - y) > .01
        if moved then S.insights.offersPosition = {mapID = mapID, x = x, y = y} end
        return moved
    end

    -- Hearthstone: the bind point is recorded where the player binds (HEARTHSTONE_BOUND).
    function F.RecordHearth()
        local character = ForeverQuestNavigatorCharacterDB
        local mapID = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
        local position = mapID and addon.Client.MapPosition(mapID)
        if not (character and position) then return end
        local x, y = position.x, position.y
        character.hearth = {mapID = mapID, x = x, y = y, name = GetBindLocation and GetBindLocation() or nil}
    end

    local function HearthReady()
        local id = addon.HearthHint.ITEM
        if not (GetItemCount and GetItemCount(id) > 0) then return false end
        local cooldown = C_Container and C_Container.GetItemCooldown or GetItemCooldown
        local start, duration = cooldown and cooldown(id)
        return not (start and duration and start > 0 and duration > 1.5)
    end

    -- Every few seconds: turn-in collector and hearthstone suggestion (chat, once per situation).
    function F.QuestHints()
        local now = F.SessionTime()
        if (S.insights.hintsAt or 0) > now or not (S.eligibleQuests and S.questMeasurements) then return end
        S.insights.hintsAt = now + 10
        if addon.TargetMarks.Hidden() then return end
        local function Distance(a, b)
            local metric = a and addon.QuestLocation.GetDistanceMetric(C_Map, a)
            return metric and metric(a, b)
        end
        S.insights.collector = S.insights.collector or {}
        local text = addon.TurnInCollector.Check(S.insights.collector, S.eligibleQuests, S.questMeasurements, Distance, L,
            S.valueModel and S.valueModel.speed)
        if text then addon.Hint("turnInCollector", text, "success") end
        local hearth = ForeverQuestNavigatorCharacterDB and ForeverQuestNavigatorCharacterDB.hearth
        if not (hearth and integration.IsReady()) then return end
        S.insights.hearthTurnIns = S.insights.hearthTurnIns or {}
        local turnIns = {}
        for _, quest in ipairs(S.eligibleQuests) do
            if quest.readyToTurnIn then
                local cached = S.insights.hearthTurnIns[quest.id]
                if cached == nil then
                    cached = addon.QuestieRoutes.GetOutdoorTurnInMarker(C_Map, Enum and Enum.UIMapType, {[hearth.mapID] = true}, quest.id) or false
                    S.insights.hearthTurnIns[quest.id] = cached
                end
                if cached then turnIns[#turnIns + 1] = {quest = quest, marker = cached} end
            end
        end
        local measured = addon.TemporaryDetour.Measure(C_Map, hearth)
        S.insights.hearthHint = S.insights.hearthHint or {}
        text = addon.HearthHint.Suggest(S.insights.hearthHint, hearth, turnIns, measured and measured.yards, HearthReady(), Distance, L)
        if text then addon.Hint("hearthHint", text) S.insights.hearthText, S.insights.hearthAt = text, F.SessionTime() end
    end

    -- Soft sounds: an objective of the shown quest finished, or the recommendation changed by itself.
    function F.PlayQuestSound(quest)
        local finished = 0
        for _, goal in ipairs(C_QuestLog.GetQuestObjectives and C_QuestLog.GetQuestObjectives(quest.id) or {}) do
            if goal.finished then finished = finished + 1 end
        end
        S.insights.sound = S.insights.sound or {}
        local kind = addon.QuestSounds.Check(S.insights.sound, quest.id, finished, S.manualQuestID == quest.id)
        if not kind or S.settings.questSounds ~= true or not PlaySound or not SOUNDKIT then return end
        local sound = kind == "objective" and SOUNDKIT.IG_QUEST_LIST_COMPLETE or SOUNDKIT.MAP_PING
        if sound then PlaySound(sound, "SFX") end
    end

    -- Per-character profile switch; turning it off restores the account appearance.
    function F.ToggleProfile()
        local character = ForeverQuestNavigatorCharacterDB
        if not character then return end
        if character.ownProfile then
            for _, key in ipairs(addon.CharacterProfile.KEYS) do
                if S.accountProfile then S.settings[key] = S.accountProfile[key] end
            end
            character.ownProfile, S.accountProfile = false, nil
            print("FQN | " .. L.ProfileAccount)
        else
            character.ownProfile, character.profile = true, nil
            S.accountProfile = addon.CharacterProfile.Apply(S.settings, character)
            print("FQN | " .. L.ProfileCharacter)
        end
        addon.UI.Theme.Apply(S.settings.highContrast, S.settings.theme, S.settings.reducedColors)
        F.ScheduleRefresh()
    end

    -- Bag access for the tour bag check (Classic Era 1.15 uses C_Container).
    function F.BagAPI()
        local container = C_Container or {}
        return {
            free = function(bag)
                local read = container.GetContainerNumFreeSlots or GetContainerNumFreeSlots
                return read and (read(bag)) or 0
            end,
            slots = function(bag)
                local read = container.GetContainerNumSlots or GetContainerNumSlots
                return read and read(bag) or 0
            end,
            item = function(bag, slot)
                if container.GetContainerItemInfo then
                    local info = container.GetContainerItemInfo(bag, slot)
                    return info and {quality = info.quality, link = info.hyperlink}
                end
                if GetContainerItemInfo then
                    local _, _, _, quality, _, _, link = GetContainerItemInfo(bag, slot)
                    return link and {quality = quality, link = link}
                end
            end,
        }
    end

    -- "/fqn learn": what FQN has learned for this character; "/fqn learn reset" clears it.
    function F.Learned(text)
        if not S.valueModel then return end
        if text and text:find("reset") then addon.QuestValue.Reset(S.valueModel) print("FQN | " .. L.LearnReset) F.ScheduleRefresh() return end
        local p = S.valueModel.prefer
        print("FQN | " .. L.LearnSummary:format(math.floor(S.valueModel.speed + .5), S.valueModel.unitMinutes, p.kill, p.collect, p.other))
    end

    -- "/fqn time 45": time-limited tour for the given minutes (uses the adventure budget planner).
    function F.TimeTour(text)
        if text and text:match("^%s*off%s*$") then
            S.insights.timeBudget = nil
            print("FQN | " .. L.TimePlanStopped)
            return
        end
        local minutes = tonumber(text and text:match("%d+"))
        if not minutes then print("FQN | " .. L.TimeTourUsage) return end
        S.insights.tourMinutes = math.max(5, math.min(240, math.floor(minutes)))
        -- The same minutes start the session timer: near the end FQN suggests the turn-ins
        -- and logging out at an inn.
        local budget = F.StartTimeBudget(S.insights.tourMinutes)
        if budget then print("FQN | " .. L.TimePlanStarted:format(budget.minutes)) end
        addon.OpenExcursionFromArea(nil, false)
    end
end
