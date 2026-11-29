local _, addon = ...
local L = addon.L
-- "Your adjustments": everything you changed about FQN's choices in one list — recent
-- changes you can undo, temporary feedback on quests and saved access points.
local Kit = addon.UI.Kit
local WIDTH, HEIGHT, TOP = 570, 470, 44
local page

-- sources: changes() -> undo entries (newest last), feedback() -> feedback entries,
-- access() -> saved access points. Returns sections with Kit row data.
function addon.AdjustmentSections(sources)
    local sections = {}
    local changes = {}
    local entries = sources.changes and sources.changes() or {}
    for index = #entries, math.max(1, #entries - 5), -1 do
        changes[#changes + 1] = {kind = "change", id = "change" .. index, title = entries[index].label,
            chip = index == #entries and L.AdjustLatest or nil, chipRole = "accent"}
    end
    if #changes > 0 then sections[#sections + 1] = {title = L.AdjustChanges, entries = changes} end
    local feedback = {}
    for _, entry in ipairs(sources.feedback and sources.feedback() or {}) do
        feedback[#feedback + 1] = {kind = "feedback", id = "feedback" .. entry.id, title = entry.quest and entry.quest.title
            or L.QuestNumber:format(entry.id), chip = L["FeedbackReason_" .. entry.kind] or entry.kind, chipRole = "warning", entry = entry}
    end
    if #feedback > 0 then sections[#sections + 1] = {title = L.AdjustFeedback, entries = feedback} end
    local access = {}
    for _, entry in ipairs(sources.access and sources.access() or {}) do
        access[#access + 1] = {kind = "access", id = "access" .. entry.questID .. ":" .. entry.index, title = entry.title,
            chip = entry.name or entry.zone, chipRole = "muted", entry = entry}
    end
    if #access > 0 then sections[#sections + 1] = {title = L.AdjustAccess, entries = access} end
    return sections
end

local function Create()
    local frame = addon.UI.CreateWindow(WIDTH, HEIGHT, L.AdjustTitle)
    frame.hubPage = "changes"
    frame.offset = 0
    frame.help = addon.UI.CreateLabel(frame, "GameFontDisableSmall")
    frame.help:SetPoint("TOPLEFT", 18, -TOP) frame.help:SetPoint("TOPRIGHT", -18, -TOP)
    frame.help:SetJustifyH("LEFT") frame.help:SetMaxLines(2) frame.help:SetText(L.AdjustHelp)
    local listTop = TOP + 34
    local slots = math.floor((HEIGHT - listTop - 80) / Kit.ROW_HEIGHT)
    frame.slots = {}
    for index = 1, slots do
        local y = -(listTop + (index - 1) * Kit.ROW_HEIGHT)
        local section = Kit.Section(frame)
        section:SetPoint("TOPLEFT", 16, y) section:SetWidth(WIDTH - 32) section:SetHeight(Kit.ROW_HEIGHT) section:Hide()
        local row = Kit.Row(frame)
        row:SetPoint("TOPLEFT", 16, y) row:SetWidth(WIDTH - 32)
        row:SetScript("OnClick", function(self, button)
            if not self.data then return end
            frame:Act(self.data, button == "RightButton" and "remove" or "open")
        end)
        addon.UI.BindTooltip(row, function(self)
            local data = self.data
            if not data then return end
            return data.title, data.kind == "change" and L.AdjustChangeHint
                or data.kind == "feedback" and L.AdjustFeedbackHint or L.AdjustAccessHint
        end)
        row:EnableMouseWheel(true)
        row:SetScript("OnMouseWheel", function(_, delta) frame.offset = frame.offset - delta frame:Refresh() end)
        frame.slots[index] = {section = section, row = row}
    end
    frame:EnableMouseWheel(true)
    frame:SetScript("OnMouseWheel", function(_, delta) frame.offset = frame.offset - delta frame:Refresh() end)
    frame.empty = addon.UI.CreateLabel(frame, "GameFontHighlightSmall")
    frame.empty:SetPoint("TOPLEFT", 18, -(listTop + 6)) frame.empty:SetWidth(WIDTH - 36)
    frame.empty:SetJustifyH("LEFT") frame.empty:SetText(L.AdjustEmpty)
    frame.status = addon.UI.CreateLabel(frame, "GameFontDisableSmall")
    frame.status:SetPoint("BOTTOMLEFT", 18, 50) frame.status:SetPoint("BOTTOMRIGHT", -18, 50)
    frame.status:SetJustifyH("LEFT")
    local third = (WIDTH - 32 - 12) / 3
    frame.undo = Kit.Button(frame, L.UndoLatest, third, function() frame:Act({kind = "change"}, "open") end, "primary")
    frame.undo:SetPoint("BOTTOMLEFT", 16, 16)
    frame.clearFeedback = Kit.Button(frame, L.AdjustClearFeedback, third, function()
        if frame.actions.clearFeedback then frame.actions.clearFeedback() end frame:Refresh()
    end)
    frame.clearFeedback:SetPoint("BOTTOMLEFT", 16 + third + 6, 16)
    frame.manageAccess = Kit.Button(frame, L.AdjustManageAccess, third, function()
        if frame.actions.manageAccess then frame.actions.manageAccess() end
    end)
    frame.manageAccess:SetPoint("BOTTOMLEFT", 16 + 2 * (third + 6), 16)

    -- open: undo the latest change / show the quest / show the access point on the map.
    -- remove: drop feedback or the access point.
    function frame:Act(data, how)
        local actions = self.actions or {}
        if data.kind == "change" then
            if actions.undo then
                local ok, label = actions.undo()
                self.status:SetText(label and ((ok and (L.UndoDone .. ": ") or "") .. label) or "")
            end
        elseif data.kind == "feedback" then
            if how == "remove" and actions.removeFeedback then actions.removeFeedback(data.entry)
            elseif actions.showQuest then actions.showQuest(data.entry.id) end
        elseif data.kind == "access" then
            if how == "remove" and actions.removeAccess then actions.removeAccess(data.entry)
            elseif actions.mapAccess then actions.mapAccess(data.entry) end
        end
        self:Refresh()
    end
    function frame:Refresh()
        local sections = addon.AdjustmentSections(self.sources or {})
        local lines = addon.NextUp.Lines(sections)
        self.offset = math.max(0, math.min(self.offset or 0, #lines - #self.slots))
        for index, slot in ipairs(self.slots) do
            local line = lines[index + self.offset]
            slot.section:SetShown(line ~= nil and line.section ~= nil)
            if line and line.section then slot.section:Set(line.section.title, #line.section.entries) end
            slot.row:Set(line and line.entry)
        end
        self.empty:SetShown(#lines == 0)
        local counts = {}
        for _, section in ipairs(sections) do counts[section.title] = #section.entries end
        self.undo:SetEnabled((counts[L.AdjustChanges] or 0) > 0)
        self.clearFeedback:SetEnabled((counts[L.AdjustFeedback] or 0) > 0)
    end
    addon.UI.RefreshWhileShown(frame, 1)
    return frame
end

-- sources: see addon.AdjustmentSections. actions: undo() -> ok, label; removeFeedback(entry),
-- clearFeedback(), showQuest(id), removeAccess(entry), mapAccess(entry), manageAccess().
function addon.ShowAdjustments(sources, actions)
    page = page or Create()
    page.sources, page.actions = sources, actions or {}
    page:Refresh()
    addon.UI.ToolHub.Show(page, "changes")
    return page
end
