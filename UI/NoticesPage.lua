local _, addon = ...
local L = addon.L
-- "Notices" page of the History section: every notice card of this session (supplies,
-- hearthstone, timed quest, zone done ...), newest first, so a missed card can be read
-- again. Opening the page marks them read; the sidebar shows the unread count.
local Kit = addon.UI.Kit
local WIDTH, HEIGHT, TOP = 600, 520, 44
local page
local ROLES = {success = "success", warning = "warning", danger = "difficulty_red"}

-- Rows for addon.NextUp.Lines: unread first, then earlier ones.
function addon.NoticeSections(entries, clockText)
    local fresh, older = {}, {}
    for index, entry in ipairs(entries or {}) do
        local row = {id = "notice" .. index, title = entry.text, chip = entry.at and clockText and clockText(entry.at) or nil,
            chipRole = ROLES[entry.role] or "muted", text = entry.text}
        if entry.unread then fresh[#fresh + 1] = row else older[#older + 1] = row end
    end
    local sections = {}
    if #fresh > 0 then sections[#sections + 1] = {title = L.NoticesNew, entries = fresh} end
    if #older > 0 then sections[#sections + 1] = {title = L.NoticesEarlier, entries = older} end
    return sections
end

local function Clock(at) return date and date("%H:%M", at) or nil end

local function Create()
    local frame = addon.UI.CreateWindow(WIDTH, HEIGHT, L.NoticesTitle)
    frame.hubPage = "notices"
    frame.offset = 0
    frame.summary = addon.UI.CreateLabel(frame, "GameFontDisableSmall")
    frame.summary:SetPoint("TOPLEFT", 18, -TOP) frame.summary:SetPoint("TOPRIGHT", -18, -TOP)
    frame.summary:SetJustifyH("LEFT") frame.summary:SetMaxLines(2)
    local slots = math.floor((HEIGHT - TOP - 64) / Kit.ROW_HEIGHT)
    frame.slots = {}
    for index = 1, slots do
        local y = -(TOP + 28 + (index - 1) * Kit.ROW_HEIGHT)
        local section = Kit.Section(frame)
        section:SetPoint("TOPLEFT", 16, y) section:SetWidth(WIDTH - 32) section:SetHeight(Kit.ROW_HEIGHT) section:Hide()
        local row = Kit.Row(frame)
        row:SetPoint("TOPLEFT", 16, y) row:SetWidth(WIDTH - 32)
        addon.UI.BindTooltip(row, function(self) if self.data then return L.NoticesTitle, self.data.text end end)
        row:EnableMouseWheel(true)
        row:SetScript("OnMouseWheel", function(_, delta) frame.offset = frame.offset - delta frame:Refresh() end)
        frame.slots[index] = {section = section, row = row}
    end
    frame:EnableMouseWheel(true)
    frame:SetScript("OnMouseWheel", function(_, delta) frame.offset = frame.offset - delta frame:Refresh() end)
    frame.count = addon.UI.CreateLabel(frame, "GameFontDisableSmall")
    frame.count:SetPoint("BOTTOMLEFT", 18, 16)
    function frame:Refresh()
        local entries = addon.NoticeLog and addon.NoticeLog.entries or {}
        self.summary:SetText(#entries > 0 and L.NoticesHelp or L.NoticesEmpty)
        local lines = addon.NextUp.Lines(addon.NoticeSections(entries, Clock))
        self.offset = math.max(0, math.min(self.offset or 0, #lines - #self.slots))
        for index, slot in ipairs(self.slots) do
            local line = lines[index + self.offset]
            slot.section:SetShown(line ~= nil and line.section ~= nil)
            if line and line.section then slot.section:Set(line.section.title, #line.section.entries) end
            slot.row:Set(line and line.entry)
        end
        self.count:SetText(#lines > #self.slots and L.ListCount:format(self.offset + 1, math.min(#lines, self.offset + #self.slots), #lines) or "")
    end
    -- Reading the page marks the notices read (after drawing, so "New" is still shown once).
    frame:HookScript("OnShow", function(self)
        self:Refresh()
        if addon.NoticeLog then addon.NoticeLog.MarkRead() end
    end)
    return frame
end

-- Unread count on the History entry of the sidebar.
if addon.NoticeLog then
    addon.NoticeLog.changed = function(count)
        local hub = addon.UI.ToolHub
        if hub and hub.SetBadge then hub.SetBadge("history", count) end
    end
end

function addon.ShowNotices()
    page = page or Create()
    page:Refresh()
    addon.UI.ToolHub.Show(page, "notices")
    if addon.NoticeLog then addon.NoticeLog.MarkRead() end
    return page
end
