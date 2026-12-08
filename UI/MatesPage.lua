local _, addon = ...
local L = addon.L
-- "Group" tab of Next: open quests of FQN group mates that you do not have. Click a quest to
-- help (the arrow leads to its targets); quests you could take too can be asked for.
local Kit = addon.UI.Kit
local page

local TAKE_ROLES = {take = "success", needs = "warning", level = "warning", done = "muted"}

-- Row of a mate quest: title, mate, live progress; the quest you help with is selected.
function addon.MateRow(entry)
    local who = entry.member .. (entry.current and (" " .. L.MateTarget) or "")
    return {id = entry.member .. ":" .. entry.id, entry = entry, level = entry.level, difficulty = "green",
        title = entry.title .. "  " .. addon.UI.Theme.Text("muted", who),
        chip = entry.helping and L.HelpActiveChip or (entry.total > 0 and ("%d/%d"):format(entry.done, entry.total) or nil),
        chipRole = entry.helping and "success" or "muted", selected = entry.helping == true,
        fraction = entry.total > 0 and entry.done / entry.total or nil}
end

-- Row of a quest you could take too: a click asks the mate to share it.
function addon.MateTakeRow(entry)
    local chip = entry.take == "take" and L.HelpTakeChip or entry.take == "level" and L.HelpLevelChip:format(entry.takeDetail)
        or entry.take == "needs" and L.HelpNeedsChip or L.HelpDoneChip
    return {id = "take:" .. entry.member .. ":" .. entry.id, entry = entry, take = true, level = entry.level,
        title = entry.title .. "  " .. addon.UI.Theme.Text("muted", entry.member),
        chip = chip, chipRole = TAKE_ROLES[entry.take] or "muted", difficulty = entry.take == "take" and "green" or "gray"}
end

local function Create()
    local frame = addon.UI.ListPage({key = "mates", title = L.MatesTitle, rows = {8, 5},
        click = function(self, data)
            local actions = self.actions
            if not actions then return end
            if data.take then
                if data.entry.take == "take" and actions.ask then actions.ask(data.entry) end
            elseif data.entry.helping then actions.stop()
            else actions.help(data.entry) end
            self:Refresh()
        end})
    frame.stop = Kit.Button(frame, L.HelpStop, 200, function()
        if frame.actions then frame.actions.stop() end
        frame:Refresh()
    end)
    frame.stop:SetPoint("BOTTOMLEFT", 16, 16)
    -- Group route: shared quests in walking order, for everyone (each mate confirms).
    frame.route = Kit.Button(frame, L.GroupRouteButton, 200, function()
        if frame.actions and frame.actions.route then frame.actions.route() end
    end)
    frame.route:SetPoint("BOTTOMRIGHT", -16, 16)
    function frame:Refresh()
        local list, on = {}, false
        if self.source then list, on = self.source() end
        local helping
        for _, entry in ipairs(list) do if entry.helping then helping = entry end end
        if not on then self.banner.label:SetText(L.MatesNeedSync)
        elseif helping then self.banner.label:SetText(L.HelpBanner:format(helping.member, helping.title, helping.done, helping.total))
        elseif #list == 0 then self.banner.label:SetText(L.MatesNone)
        else self.banner.label:SetText(L.MatesPick) end
        local help = L.MatesHelp
        if helping then
            help = table.concat(helping.tips or {}, " ")
            help = (help ~= "" and (help .. " ") or "") .. addon.GroupHelp.TakeText(helping.take, helping.takeDetail, L)
        end
        self.help:SetText(help)
        self:Fill(1, L.MatesSection, list, addon.MateRow, on)
        local takeable = {}
        for _, entry in ipairs(list) do if entry.take ~= "done" then takeable[#takeable + 1] = entry end end
        self:Fill(2, L.MatesTakeSection, takeable, addon.MateTakeRow)
        self.stop:SetShown(helping ~= nil)
        self.route:SetShown(on and self.actions ~= nil and self.actions.route ~= nil)
    end
    addon.UI.RefreshWhileShown(frame, 2)
    return frame
end

-- source() -> list, syncOn; actions: help(entry), stop(), ask(entry).
function addon.ShowMatesPage(source, actions)
    page = page or Create()
    page.source, page.actions = source, actions
    addon.UI.MatesPage = page
    page:Refresh()
    addon.UI.ToolHub.Show(page, "mates")
    return page
end
