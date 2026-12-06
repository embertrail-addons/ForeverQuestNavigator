local _, addon = ...
local L = addon.L
-- "Quest log" tab of the Now section: quests you could drop to make room (Forever's log holds
-- 40), quest items you no longer need, and class quests for your level.
local page

-- Row data for a quest you could drop.
function addon.LogRoomRow(entry)
    local quest = entry.quest
    return {id = quest.id, kind = "quest", title = quest.title or L.QuestNumber:format(quest.id), level = quest.level,
        chip = table.concat(entry.reasons, ", "), chipRole = entry.score >= 3 and "warning" or "muted"}
end

local function Create()
    local frame = addon.UI.ListPage({key = "log", title = L.LogTitle, height = 600, rows = {7, 4, 5},
        click = function(self, data)
            if not self.actions then return end
            if data.kind == "quest" and self.actions.quest then self.actions.quest(data.id)
            elseif data.zone and self.actions.zone then self.actions.zone(data.zone) end
        end})
    frame.search = addon.UI.Kit.Button(frame, L.LogGroupSearch, 190, function()
        if frame.actions and frame.actions.search then frame.actions.search() end
    end)
    frame.search:SetPoint("BOTTOMRIGHT", -16, 14)
    addon.UI.BindTooltip(frame.search, function() return L.LogGroupSearch, L.LogGroupSearchHelp end)
    function frame:Refresh()
        local input = self.source and self.source() or {}
        local capacity = input.capacity
        self.banner.label:SetText(capacity and L.LogBanner:format(capacity.used, capacity.maximum, capacity.free) or L.HubLog)
        self.help:SetText(L.LogHelp)
        local room = {}
        for index, entry in ipairs(input.room or {}) do room[index] = addon.LogRoomRow(entry) end
        if #room == 0 then room[1] = {id = "none", title = addon.UI.Theme.Text("muted", L.LogRoomNone)} end
        self:Fill(1, L.LogRoom, room, nil, true)
        local bags = {}
        for index, name in ipairs(input.leftovers or {}) do bags[index] = {id = name, title = name, chip = L.LogBagsChip, chipRole = "muted"} end
        self:Fill(2, L.LogBags, bags)
        local class = {}
        for index, quest in ipairs(input.classQuests or {}) do
            class[index] = {id = quest.id, title = quest.title, level = quest.level, zone = quest.zone, chip = quest.zone.name, chipRole = "accent"}
        end
        if #class == 0 then
            local text = input.unavailable and L.AtlasNeedsQuestie or not input.atlasReady and L.AtlasBuilding or L.LogClassNone
            class[1] = {id = "none", title = addon.UI.Theme.Text("muted", text)}
        end
        self:Fill(3, L.LogClass, class, nil, true)
    end
    addon.UI.RefreshWhileShown(frame, 3)
    return frame
end

-- source() -> {capacity, room = {{quest, score, reasons}}, leftovers = {names}, classQuests, atlasReady,
-- unavailable}; actions: quest(id), zone(zone), search().
function addon.ShowLogPage(source, actions)
    page = page or Create()
    addon.UI.LogPage = page
    page.source, page.actions = source, actions or {}
    page:Refresh()
    addon.UI.ToolHub.Show(page, "log")
    return page
end
