local _, addon = ...
local L = addon.L
-- "Quest chains" tab of the Zones section: every chain from the zone atlas with its
-- progress, started chains first. A click shows the zone in the Zones tab.
local Kit = addon.UI.Kit
local WIDTH, HEIGHT, TOP = 600, 520, 44
local page

local function Create()
    local frame = addon.UI.CreateWindow(WIDTH, HEIGHT, L.ChainsTitle)
    frame.hubPage = "chains"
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
        row:SetScript("OnClick", function(self)
            if self.data and frame.actions and frame.actions.zone then frame.actions.zone(self.data.zone) end
        end)
        addon.UI.BindTooltip(row, function(self)
            if not self.data then return end
            local chain, steps = self.data.chain, {}
            for position, id in ipairs(chain.steps) do
                local title = frame.actions and frame.actions.title and frame.actions.title(id) or tostring(id)
                steps[position] = (position <= chain.done and "+ " or position == chain.done + 1 and "› " or "  ") .. title
            end
            local head = self.data.zone.name
            if chain.nextID then
                local nextTitle = frame.actions and frame.actions.title and frame.actions.title(chain.nextID) or tostring(chain.nextID)
                head = head .. "\n" .. L.ChainNext:format(nextTitle, chain.nextLevel or "?")
            end
            if chain.xpLeft then head = head .. "\n" .. L.ChainXPLeft:format(chain.xpLeft) end
            return chain.title, head .. "\n\n" .. table.concat(steps, "\n")
        end)
        row:EnableMouseWheel(true)
        row:SetScript("OnMouseWheel", function(_, delta) frame.offset = frame.offset - delta frame:Refresh() end)
        frame.slots[index] = {section = section, row = row}
    end
    frame:EnableMouseWheel(true)
    frame:SetScript("OnMouseWheel", function(_, delta) frame.offset = frame.offset - delta frame:Refresh() end)
    frame.count = addon.UI.CreateLabel(frame, "GameFontDisableSmall")
    frame.count:SetPoint("BOTTOMLEFT", 18, 16)
    function frame:Refresh()
        local input = self.source and self.source() or {}
        if not input.zones then
            self.summary:SetText(input.unavailable and L.AtlasNeedsQuestie or L.AtlasBuilding)
            for _, slot in ipairs(self.slots) do slot.section:Hide() slot.row:Hide() end
            self.count:SetText("")
            return
        end
        local all = addon.ZoneAtlas.AllChains(input.zones)
        local started, open = {}, {}
        for _, item in ipairs(all) do
            local entry = {id = item.chain.title .. item.zone.id, chain = item.chain, zone = item.zone,
                title = item.chain.title .. "  " .. addon.UI.Theme.Text("muted", item.zone.name),
                chip = L.AtlasChainStep:format(item.chain.done, #item.chain.steps)
                    .. (item.chain.xpLeft and " · " .. L.ChainXP:format(item.chain.xpLeft) or ""),
                chipRole = item.chain.done > 0 and "accent" or "muted", xpLeft = item.chain.xpLeft or 0,
                fraction = item.chain.done / #item.chain.steps, difficulty = addon.ZoneAtlas.Difficulty(item.zone, input.level)}
            if item.chain.done > 0 then started[#started + 1] = entry else open[#open + 1] = entry end
        end
        -- Chains not started yet: the one that pays most first.
        table.sort(open, function(a, b) if a.xpLeft ~= b.xpLeft then return a.xpLeft > b.xpLeft end return a.title < b.title end)
        local sections = {}
        if #started > 0 then sections[#sections + 1] = {title = L.ChainsStarted, entries = started} end
        if #open > 0 then sections[#sections + 1] = {title = L.ChainsOpen, entries = open} end
        self.summary:SetText(#all > 0 and L.ChainsHelpXP or L.ChainsEmpty)
        local lines = addon.NextUp.Lines(sections)
        self.offset = math.max(0, math.min(self.offset or 0, #lines - #self.slots))
        for index, slot in ipairs(self.slots) do
            local line = lines[index + self.offset]
            slot.section:SetShown(line ~= nil and line.section ~= nil)
            if line and line.section then slot.section:Set(line.section.title, #line.section.entries) end
            slot.row:Set(line and line.entry)
        end
        self.count:SetText(#lines > #self.slots and L.ListCount:format(self.offset + 1, math.min(#lines, self.offset + #self.slots), #lines) or "")
    end
    addon.UI.RefreshWhileShown(frame, 2)
    frame:HookScript("OnShow", function(self) self:Refresh() end)
    return frame
end

-- source() -> {zones, unavailable, level}; actions: zone(zone), title(questID).
function addon.ShowChains(source, actions)
    page = page or Create()
    page.source, page.actions = source, actions or {}
    page:Refresh()
    addon.UI.ToolHub.Show(page, "chains")
    return page
end
