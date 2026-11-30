local _, addon = ...
local L = addon.L
-- Comfort hints of the navigator (helpers in Core/Comfort.lua): arrival time, bag space,
-- leftover quest items, hearthstone at inns, today's forecast, group mates nearby.
-- Installed by Core/Bootstrap.lua with the shared navigator state S and functions F.
addon.NavigatorComfort = {}

function addon.NavigatorComfort.Install(S, F)
    local Comfort = addon.Comfort

    -- Seconds to walk `yards` with the learned pace (mount speed while mounted).
    function F.ArrivalSeconds(yards)
        if S.settings and S.settings.showArrivalTime == false then return end
        local current
        if GetUnitSpeed then local ok, speed = pcall(GetUnitSpeed, "player") current = ok and Comfort.Number(speed) and speed or nil end
        return Comfort.Seconds(yards, S.valueModel and S.valueModel.speed, current)
    end
    addon.ArrivalSeconds = F.ArrivalSeconds

    -- Group mates on the shown quest: synced FQN members first, then the client's own check.
    local function Units()
        local units = {}
        if IsInRaid and IsInRaid() then
            for index = 1, (GetNumGroupMembers and GetNumGroupMembers() or 0) do
                local unit = "raid" .. index
                if not (UnitIsUnit and UnitIsUnit(unit, "player")) then units[#units + 1] = unit end
            end
        elseif IsInGroup and IsInGroup() then
            for index = 1, 4 do units[#units + 1] = "party" .. index end
        end
        return units
    end
    function F.MatesNote(quest)
        if not (quest and IsInGroup and IsInGroup() and UnitName and UnitExists) then return end
        local playerMap = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
        local own = playerMap and C_Map.GetPlayerMapPosition and C_Map.GetPlayerMapPosition(playerMap, "player")
        -- Plain map-size distance: moving positions must not fill the marker world cache.
        local width, height
        if own and C_Map.GetMapWorldSize then width, height = C_Map.GetMapWorldSize(playerMap) end
        local Number = Comfort.Number
        local sized = own ~= nil and not (issecretvalue and issecretvalue(own)) and Number(own.x) and Number(own.y)
            and Number(width) and Number(height) and width > 0 and height > 0
        local mates = Comfort.Mates({
            units = Units(),
            name = function(unit) return UnitExists(unit) and UnitName(unit) or nil end,
            onQuest = function(unit, questID)
                local name = UnitName(unit)
                local peer = name and addon.GroupSync.peers[name]
                for _, entry in ipairs(peer and peer.state.quests or {}) do if entry.id == questID then return true end end
                if not (C_QuestLog and C_QuestLog.IsUnitOnQuest) then return end
                local fine, value = pcall(C_QuestLog.IsUnitOnQuest, unit, questID)
                if fine and type(value) == "boolean" and not (issecretvalue and issecretvalue(value)) then return value end
            end,
            distance = function(unit)
                local position = sized and C_Map.GetPlayerMapPosition(playerMap, unit)
                if not position or (issecretvalue and issecretvalue(position)) then return end
                local x, y = position.x, position.y
                if not (Number(x) and Number(y)) or (x == 0 and y == 0) then return end
                return math.sqrt(((x - own.x) * width) ^ 2 + ((y - own.y) * height) ^ 2)
            end,
        }, quest.id, 3)
        return Comfort.DescribeMates(mates)
    end

    -- Today's forecast for the session page.
    function F.TodayText()
        local session = S.session
        if not (session and UnitLevel and UnitXP and UnitXPMax) then return end
        local data = session.data
        local known = data.completed - data.unknownRewards
        local average = known > 0 and data.questXP / known or nil
        local character = ForeverQuestNavigatorCharacterDB
        local forecast = Comfort.Today(session:Summary(F.SessionTime()), character and character.sessionHistory,
            UnitLevel("player"), UnitXP("player"), UnitXPMax("player"), average)
        return Comfort.DescribeToday(forecast)
    end
    addon.TodayForecastText = F.TodayText

    local function QuestTexts()
        local texts = {}
        for _, quest in ipairs(S.eligibleQuests or {}) do
            texts[#texts + 1] = quest.title
            for _, goal in ipairs(C_QuestLog.GetQuestObjectives and C_QuestLog.GetQuestObjectives(quest.id) or {}) do
                texts[#texts + 1] = goal.text
            end
        end
        return texts
    end

    -- Quest items left in the bags after turn-ins (named once per session).
    function F.CheckLeftovers()
        if S.settings.leftoverItems == false or not (S.eligibleQuests and GetItemInfoInstant and GetItemInfo) then return end
        local container = C_Container or {}
        local slots = container.GetContainerNumSlots or GetContainerNumSlots
        local info = container.GetContainerItemInfo
        if not (slots and info) then return end
        local items = {}
        for bag = 0, 4 do
            for slot = 1, (slots(bag) or 0) do
                local item = info(bag, slot)
                local id = type(item) == "table" and item.itemID
                if id then
                    local classID = select(6, GetItemInfoInstant(id))
                    if classID == 12 then
                        local quest = container.GetContainerItemQuestInfo and container.GetContainerItemQuestInfo(bag, slot)
                        items[#items + 1] = {name = GetItemInfo(id), quest = true,
                            starts = type(quest) == "table" and quest.questID or nil}
                    end
                end
            end
        end
        S.insights.leftoverSeen = S.insights.leftoverSeen or {}
        local fresh = {}
        for _, name in ipairs(Comfort.Leftovers(items, QuestTexts())) do
            if not S.insights.leftoverSeen[name] then S.insights.leftoverSeen[name] = true fresh[#fresh + 1] = name end
        end
        if #fresh > 0 then addon.Notice(L.LeftoverItems:format(table.concat(fresh, ", "))) end
        return fresh
    end

    -- Bag space before collect quests, hearthstone at inns. At most every 10 seconds.
    function F.ComfortHints()
        local now = F.SessionTime()
        if (S.insights.comfortAt or 0) > now or not S.settings then return end
        S.insights.comfortAt = now + 10
        -- A few seconds after a turn-in the bags are settled: name leftover quest items.
        if S.insights.leftoverDue and S.insights.leftoverDue <= now then S.insights.leftoverDue = nil F.CheckLeftovers() end
        local quest = S.shownQuests and S.shownQuests[1]
        if S.settings.bagWarning ~= false and quest and not quest.readyToTurnIn then
            local free = addon.BagCheck.Free(F.BagAPI())
            S.insights.bagWarned = S.insights.bagWarned or {}
            local text = Comfort.BagWarning(C_QuestLog.GetQuestObjectives and C_QuestLog.GetQuestObjectives(quest.id), free)
            if text and not S.insights.bagWarned[quest.id] then addon.Notice(text, "warning") S.insights.bagWarned[quest.id] = true
            elseif not text and free > 2 then S.insights.bagWarned[quest.id] = nil end
        end
        if S.settings.hearthHint ~= false and IsResting and IsResting() and GetRealZoneText then
            local zoneName = GetRealZoneText()
            S.insights.hearthZones = S.insights.hearthZones or {}
            if zoneName and not S.insights.hearthZones[zoneName] then
                local count
                for _, zone in ipairs(S.atlasRunner and S.atlasRunner.zones or {}) do
                    if zone.name == zoneName then count = zone.fitting + zone.inLog break end
                end
                local text = Comfort.HearthHint(zoneName, GetBindLocation and GetBindLocation(), true, count)
                if count then S.insights.hearthZones[zoneName] = true end
                if text then addon.Notice(text) end
            end
        end
    end
end
