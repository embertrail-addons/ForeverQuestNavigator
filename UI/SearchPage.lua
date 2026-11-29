local _, addon = ...
local L = addon.L
-- Results of the sidebar search: quests (log and nearby), commands and settings in one
-- list, built from the design kit. A click opens the quest, runs the command or shows
-- the setting in the settings page.
local Kit = addon.UI.Kit
local WIDTH, HEIGHT, TOP = 560, 460, 44
local page

local function Fold(text) return (tostring(text or "")):lower() end

-- sources: quests() -> NextUp sections, commands() -> command entries, settings() -> catalog entries.
-- Returns sections of {title, entries = {{kind, id, title, chip, chipRole, level, difficulty, icon, entry}}}.
function addon.SearchResults(query, sources)
    local needle = Fold(query):gsub("^%s+", ""):gsub("%s+$", "")
    local sections = {}
    if #needle < 2 then return sections end
    local quests, commands, settings = {}, {}, {}
    for _, section in ipairs(sources.quests and sources.quests() or {}) do
        for _, entry in ipairs(section.entries) do
            if Fold(entry.title):find(needle, 1, true) then
                quests[#quests + 1] = {kind = "quest", id = entry.id, title = entry.title, level = entry.level,
                    difficulty = entry.difficulty, chip = entry.chip, chipRole = entry.chipRole, icon = entry.icon, entry = entry}
            end
        end
    end
    for _, command in ipairs(sources.commands and sources.commands() or {}) do
        local label = addon.Commands.Label(command)
        if Fold(label .. " " .. command.key):find(needle, 1, true) then
            commands[#commands + 1] = {kind = "command", id = command.key, title = label, chip = "/fqn " .. command.key,
                chipRole = "muted", entry = command}
        end
    end
    for _, setting in ipairs(sources.settings and sources.settings() or {}) do
        if Fold(setting.name .. " " .. (setting.help or "")):find(needle, 1, true) then
            settings[#settings + 1] = {kind = "setting", id = setting.key, title = setting.name, chip = setting.section,
                chipRole = "muted", entry = setting}
        end
    end
    if #quests > 0 then sections[#sections + 1] = {title = L.SearchQuests, entries = quests} end
    if #commands > 0 then sections[#sections + 1] = {title = L.SearchCommands, entries = commands} end
    if #settings > 0 then sections[#sections + 1] = {title = L.SearchSettingsSection, entries = settings} end
    return sections
end

local function Create()
    local frame = addon.UI.CreateWindow(WIDTH, HEIGHT, L.HubSearchTitle)
    frame.hubPage = "search"
    frame.offset = 0
    frame.summary = addon.UI.CreateLabel(frame, "GameFontDisableSmall")
    frame.summary:SetPoint("TOPLEFT", 18, -TOP) frame.summary:SetPoint("TOPRIGHT", -18, -TOP)
    frame.summary:SetJustifyH("LEFT")
    local slots = math.floor((HEIGHT - TOP - 60) / Kit.ROW_HEIGHT)
    frame.slots = {}
    for index = 1, slots do
        local y = -(TOP + 22 + (index - 1) * Kit.ROW_HEIGHT)
        local section = Kit.Section(frame)
        section:SetPoint("TOPLEFT", 16, y) section:SetWidth(WIDTH - 32) section:SetHeight(Kit.ROW_HEIGHT) section:Hide()
        local row = Kit.Row(frame)
        row:SetPoint("TOPLEFT", 16, y) row:SetWidth(WIDTH - 32)
        row:SetScript("OnClick", function(self) if self.data then frame:Open(self.data) end end)
        row:EnableMouseWheel(true)
        row:SetScript("OnMouseWheel", function(_, delta) frame.offset = frame.offset - delta frame:Refresh() end)
        frame.slots[index] = {section = section, row = row}
    end
    frame:EnableMouseWheel(true)
    frame:SetScript("OnMouseWheel", function(_, delta) frame.offset = frame.offset - delta frame:Refresh() end)
    frame.count = addon.UI.CreateLabel(frame, "GameFontDisableSmall")
    frame.count:SetPoint("BOTTOMLEFT", 18, 16)
    function frame:Open(result)
        if self.actions and self.actions[result.kind] then self.actions[result.kind](result.entry or result) end
    end
    function frame:Refresh()
        local sections = addon.SearchResults(self.query, self.sources or {})
        local lines = addon.NextUp.Lines(sections)
        local total = #lines - #sections
        self.summary:SetText(total > 0 and L.SearchFound:format(total, self.query or "") or L.SearchNothing:format(self.query or ""))
        self.offset = math.max(0, math.min(self.offset or 0, #lines - #self.slots))
        for index, slot in ipairs(self.slots) do
            local line = lines[index + self.offset]
            slot.section:SetShown(line ~= nil and line.section ~= nil)
            if line and line.section then slot.section:Set(line.section.title, #line.section.entries) end
            slot.row:Set(line and line.entry)
        end
        self.count:SetText(#lines > #self.slots and L.ListCount:format(self.offset + 1, math.min(#lines, self.offset + #self.slots), #lines) or "")
    end
    return frame
end

-- actions: quest(entry), command(entry), setting(entry).
function addon.ShowSearch(query, sources, actions)
    page = page or Create()
    if page.query ~= query then page.offset = 0 end
    page.query, page.sources, page.actions = query, sources, actions
    page:Refresh()
    addon.UI.ToolHub.Show(page, "search")
    return page
end
