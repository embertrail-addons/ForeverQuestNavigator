local _, addon = ...
local L = addon.L
-- Quest log page (make room, bags, class quests), the "almost full" and class quest notices,
-- the reward pick at the quest giver and the group search text.
-- Installed by Core/Bootstrap.lua with the shared navigator state S and functions F.
addon.NavigatorLog = {}

function addon.NavigatorLog.Install(S, F)
    local Log = addon.LogTools

    function F.ClassQuests()
        local zones = S.atlasRunner and S.atlasRunner.zones
        local source = zones and addon.QuestieIntegration.IsReady() and addon.ZoneAtlas.QuestieSource(C_QuestLog)
        if not source then return {} end
        return Log.ClassQuests(zones, function(id) return addon.ZoneAtlas.QuestKind(source, id) end, addon.Client.Level(), 6)
    end

    -- Group search text: the dungeon with most of your quests, else a group quest of your log.
    function F.GroupSearchText()
        local fallback
        for _, quest in ipairs(S.eligibleQuests or {}) do
            if (quest.group or quest.elite) and not quest.readyToTurnIn then
                local objectives = C_QuestLog.GetQuestObjectives and C_QuestLog.GetQuestObjectives(quest.id) or {}
                local done = 0
                for _, goal in ipairs(objectives) do if goal.finished then done = done + 1 end end
                fallback = {quest = quest, done = done, total = #objectives}
                break
            end
        end
        local source = addon.QuestieIntegration.IsReady() and addon.ZoneAtlas.QuestieSource(C_QuestLog)
        return Log.GroupSearch(F.DungeonPrep and F.DungeonPrep() or {}, function(id)
            return source and source.field(id, "name") or nil
        end, fallback)
    end

    function F.LogInput()
        return {capacity = S.questCapacity, room = F.CleanupList(8), leftovers = F.LeftoverNames and F.LeftoverNames() or {},
            classQuests = F.ClassQuests(), atlasReady = S.atlasRunner ~= nil and S.atlasRunner.zones ~= nil,
            unavailable = not addon.QuestieIntegration.IsReady()}
    end

    function F.ShowLog()
        local runner = F.AtlasRunner and F.AtlasRunner()
        if runner and runner.zones == nil and not runner:Busy() then runner:Invalidate() end
        addon.ShowLogPage(F.LogInput, {
            quest = function(id) F.OpenQuestMap(id) end,
            zone = function(zone) F.ShowZones(zone.id) end,
            search = function()
                local text = F.GroupSearchText()
                addon.ShowTextWindow("group-search", text or L.LogGroupSearchNone, L.LogGroupSearch, L.LogGroupSearchHelp)
            end,
        })
    end

    -- Turn-in round on the world map: while the shown quest is ready and two or more are,
    -- their turn-in points in the round's order (up to six stops).
    function F.RoundMapRoute()
        local shownQuest = S.shownQuests and S.shownQuests[1]
        if not (shownQuest and shownQuest.readyToTurnIn) then return end
        local entries, byID = {}, {}
        for _, quest in ipairs(S.eligibleQuests or {}) do
            if quest.readyToTurnIn then
                local measured = S.questMeasurements and S.questMeasurements[quest.id]
                entries[#entries + 1] = {id = quest.id, yards = measured and measured.yards}
                byID[quest.id] = quest
            end
        end
        if #entries < 2 or not F.NextUpRound then return end
        local order = F.NextUpRound(entries)
        local route = {}
        for _, id in ipairs(order or {}) do
            local destination = F.GetQuestDestination(id)
            if destination and destination.target then
                route[#route + 1] = {target = destination.target, quest = byID[id], action = "turnin"}
                if #route >= 6 then break end
            end
        end
        return #route > 1 and route or nil
    end

    -- Called with the other comfort hints (at most every 10 seconds).
    function F.LogHints()
        S.comfort.log = S.comfort.log or {}
        local state = S.comfort.log
        local capacity = S.questCapacity
        if S.settings.logSpaceHint ~= false and Log.SpaceDue(capacity, state) then
            addon.Hint("logSpaceHint", L.LogSpaceNotice:format(capacity.used, capacity.maximum), "warning")
        end
        if S.settings.classQuestHint ~= false and S.atlasRunner and S.atlasRunner.zones then
            local list = F.ClassQuests()
            -- The first look only learns what is there; later ones name what is new.
            local first = state.classKnown == nil
            state.classKnown = state.classKnown or {}
            local fresh = Log.Fresh(list, state.classKnown)
            if not first and fresh[1] then addon.Hint("classQuestHint", L.ClassQuestNotice:format(fresh[1].title or "?", fresh[1].zone.name)) end
        end
    end

    -- At the quest giver with a choice of rewards: name the one that beats your gear most
    -- for your class (base stats only).
    function F.QuestCompleteHint()
        if S.settings.upgradeHint == false or not (GetNumQuestChoices and GetQuestItemInfo and GetQuestItemLink) then return end
        local count = GetNumQuestChoices()
        if not (type(count) == "number" and count > 1) then return end
        local choices = {}
        for index = 1, math.min(count, 6) do
            local name = GetQuestItemInfo("choice", index)
            local link = GetQuestItemLink("choice", index)
            local id = type(link) == "string" and tonumber(link:match("item:(%d+)"))
            if id then choices[#choices + 1] = {index = index, itemID = id, name = name} end
        end
        local api = {info = GetItemInfo or (C_Item and C_Item.GetItemInfo),
            stats = GetItemStats or (C_Item and C_Item.GetItemStats), equipped = GetInventoryItemLink}
        local _, class = UnitClass("player")
        local best = addon.RewardComparison.Pick(choices, api, class, addon.Client.Level())
        -- No upgrade: the most valuable choice (Core/NavigatorToolkit.lua).
        if not best then return F.RewardValueHint and F.RewardValueHint(choices) or nil end
        if F.RewardGlow then F.RewardGlow(best.index, "upgrade") end
        local values = {}
        for _, delta in ipairs(best.deltas) do values[#values + 1] = ("%+d %s"):format(delta.value, _G[delta.key] or delta.key) end
        addon.Hint("upgradeHint", L.UpgradePick:format(best.name or "?", table.concat(values, ", ")))
        return best
    end
end
