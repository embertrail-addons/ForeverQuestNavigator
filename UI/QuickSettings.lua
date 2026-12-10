local _, addon = ...
local L = addon.L
local window
-- Settings page: categories on the left, their options on the right, one search across all.
-- "Essentials" lists the common options; the style cards sit on top of "Look".
local WIDTH, HEIGHT = 650, 600
local NAV_WIDTH, NAV_STEP, TOP = 136, 30, 84
local LEFT = 18 + NAV_WIDTH + 12
local ROW_WIDTH = WIDTH - LEFT - 18
local ROWS, ROW_HEIGHT, ROW_GAP = 11, 38, 4
local STYLES = 58

local function Fold(text)
    return (text:gsub("[A-Z]", function(letter) return string.char(letter:byte() + 32) end)
        :gsub("Ä", "ä"):gsub("Ö", "ö"):gsub("Ü", "ü"):gsub("ẞ", "ß"))
end
-- query: search text (searches every setting); otherwise `category` picks the list ("basic" =
-- the essentials). Without a category the old rule applies: essentials, or all with `advanced`.
-- scope: "view" or "logic" narrows to presentation or recommendation settings.
function addon.FilterSettings(entries, query, advanced, scope, category)
    local result = {}
    query = Fold(query or "")
    for _, entry in ipairs(entries) do
        local text = Fold(entry.name .. " " .. (entry.help or "") .. " " .. entry.key .. " " .. (entry.section or ""))
        local listed
        if query ~= "" then listed = text:find(query, 1, true) ~= nil
        elseif category == "basic" then listed = entry.basic == true
        elseif category then listed = (entry.category or "general") == category
        else listed = advanced or entry.basic end
        if listed and (not scope or scope == "all" or entry.effect == scope) then result[#result + 1] = entry end
    end
    return result
end
-- Number of settings per category, for the counts in the list.
function addon.SettingsCategoryCounts(entries)
    local counts = {}
    for _, entry in ipairs(entries or {}) do
        local id = entry.category or "general"
        counts[id] = (counts[id] or 0) + 1
        if entry.basic then counts.basic = (counts.basic or 0) + 1 end
    end
    return counts
end
local function Display(entry, value)
    if entry.key == "repeatablePolicy" then return L["RepeatableShort_" .. value] end
    if entry.key == "theme" then return addon.UI.Theme.Swatch(value) .. " " .. L["Design_" .. value] end
    if entry.key == "language" then
        if value == "auto" then return L.AutoShort end
        for _, language in ipairs(addon.Languages) do if language.code == value then return language.name end end
        return "English"
    end
    if entry.key == "detailMode" then return value == "compact" and L.DetailCompact or L.DetailDetailed end
    if entry.key == "navigatorView" then return L["NavigatorView_" .. value] end
    if entry.key == "opacityPercent" or entry.key == "fontPercent" or entry.key == "hubScale" then return tostring(value) .. "%" end
    if entry.key == "questieOfferRadius" then return tostring(value) .. " yd" end
    return tostring(value)
end

local function CreateRow(index)
    local row = addon.UI.CreateUtilityButton(window, "", ROW_WIDTH, function() end)
    row:SetHeight(ROW_HEIGHT)
    row.textLabel:ClearAllPoints() row.textLabel:SetPoint("TOPLEFT", 8, -5) row.textLabel:SetPoint("TOPRIGHT", -168, -5)
    row.textLabel:SetJustifyH("LEFT") row.textLabel:SetMaxLines(1) row.textLabel:SetHeight(14)
    addon.UI.SingleLine(row.textLabel)
    -- Short help under the name (one line, cut with "..."), so the meaning shows without hovering.
    row.help = addon.UI.CreateLabel(row, "GameFontDisableSmall")
    row.help:SetPoint("TOPLEFT", row.textLabel, "BOTTOMLEFT", 0, -3)
    row.help:SetPoint("TOPRIGHT", row.textLabel, "BOTTOMRIGHT", 0, -3)
    row.help:SetJustifyH("LEFT") row.help:SetMaxLines(1) row.help:SetHeight(13)
    addon.UI.SingleLine(row.help)
    row:EnableMouseWheel(true)
    row:SetScript("OnMouseWheel", function(_, delta) window:Scroll(-delta) end)
    row.value = addon.UI.CreateLabel(row, "GameFontNormalSmall")
    row.value:SetPoint("RIGHT", -40, 0) row.value:SetWidth(66) row.value:SetJustifyH("CENTER")
    row.minus = addon.UI.CreateUtilityButton(row, "-", 28, function() window:Change(row.entry, -1) end)
    row.minus:SetPoint("RIGHT", -112, 0)
    row.plus = addon.UI.CreateUtilityButton(row, "+", 28, function() window:Change(row.entry, 1) end)
    row.plus:SetPoint("RIGHT", -6, 0)
    row.toggle = CreateFrame("CheckButton", nil, row, "UICheckButtonTemplate")
    row.toggle:SetSize(26, 26) row.toggle:SetPoint("RIGHT", -10, 0)
    row.toggle:SetScript("OnClick", function() window:Change(row.entry, 1) end)
    row.choose = addon.UI.CreateUtilityButton(row, "", 150, function() window:Choose(row.entry) end)
    row.choose:SetPoint("RIGHT", -6, 0)
    row.choose.textLabel:ClearAllPoints() row.choose.textLabel:SetPoint("LEFT", 5, 0) row.choose.textLabel:SetPoint("RIGHT", -5, 0)
    row.choose.textLabel:SetJustifyH("CENTER") row.choose.textLabel:SetMaxLines(2)
    row:SetScript("OnClick", function(self)
        if self.entry and self.entry.choices then window:Choose(self.entry)
        elseif self.entry and self.entry.kind == "boolean" then window:Change(self.entry, 1) end
    end)
    for _, owner in ipairs({row, row.toggle, row.choose}) do
        addon.UI.BindTooltip(owner, function()
            return row.entry and row.entry.name, row.entry and (row.entry.help or "") .. "\n" .. L["SettingEffect_" .. (row.entry.effect or "view")]
        end)
    end
    return row
end

local function Create()
    window = addon.UI.CreateUtilityPanel(WIDTH, HEIGHT, L.QuickSettings)
    addon.UI.QuickSettingsWindow = window
    window.hubPage = "settings"
    window.category = "basic"
    -- Search across every setting.
    window.search = CreateFrame("EditBox", nil, window, "InputBoxTemplate")
    window.search:SetSize(WIDTH - 36 - 180, 24) window.search:SetPoint("TOPLEFT", 23, -50)
    window.search:SetAutoFocus(false) window.search:SetMaxLetters(80)
    window.search:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    addon.UI.BindTooltip(window.search, function() return L.SearchSettings, L.SearchSettingsHelp end)
    window.search:SetScript("OnTextChanged", function() window.offset = 0 if window.catalog then window:Refresh() end end)
    window.search:SetScript("OnEditFocusGained", function() window.placeholder:Hide() end)
    window.search:SetScript("OnEditFocusLost", function() window:Refresh() end)
    window.placeholder = addon.UI.CreateLabel(window.search, "GameFontDisableSmall")
    window.placeholder:SetPoint("LEFT", 6, 0) window.placeholder:SetText(L.SearchSettings)
    window.search:SetText("")
    window.clearQuery = addon.UI.CreateUtilityButton(window, "×", 18, function() window.search:SetText("") window.offset = 0 window:Refresh() end)
    window.clearQuery:SetPoint("LEFT", window.search, "RIGHT", 4, 0)
    addon.UI.BindTooltip(window.clearQuery, function() return L.ClearSearch end)
    window.examples = addon.UI.CreateUtilityButton(window, L.SettingsExamples, 160, function()
        addon.ShowAppearancePreview(window.settings, window.catalog)
    end)
    window.examples:SetPoint("TOPRIGHT", -18, -48)
    -- Category list.
    window.categories = {}
    for index, id in ipairs(addon.SettingsCategoryOrder) do
        local button = addon.UI.CreateUtilityButton(window, L["SettingsCat_" .. id], NAV_WIDTH, function()
            window.category, window.offset = id, 0
            window.search:SetText("") window:Refresh()
        end)
        button:SetSize(NAV_WIDTH, 26) button:SetPoint("TOPLEFT", 18, -TOP - (index - 1) * NAV_STEP)
        button.selection = button:CreateTexture(nil, "ARTWORK")
        button.selection:SetPoint("TOPLEFT") button.selection:SetPoint("BOTTOMLEFT") button.selection:SetWidth(2)
        addon.UI.Theme.Bind(button.selection, "accent", 1)
        addon.UI.Kit.NavItem(button)
        button.count = addon.UI.CreateLabel(button, "GameFontDisableSmall")
        button.count:SetPoint("RIGHT", -8, 0)
        button.categoryID = id
        window.categories[index] = button
    end
    window.categoryLine = addon.UI.Kit.Divider(window)
    window.categoryLine:SetWidth(1) window.categoryLine:SetPoint("TOPLEFT", LEFT - 6, -TOP)
    window.categoryLine:SetPoint("BOTTOMLEFT", LEFT - 6, 50)
    -- Style cards (shown on "Look"): a whole look in one click, with undo.
    window.styles = {}
    local profileCount = #addon.AppearanceProfiles.order
    local cardWidth = (ROW_WIDTH - (profileCount - 1) * 8) / profileCount
    for index, id in ipairs(addon.AppearanceProfiles.order) do
        local card = addon.UI.CreateUtilityButton(window, L["Profile_" .. id], cardWidth, function()
            addon.AppearanceProfiles.Apply(id, window.settings, window.catalog, addon.Undo)
            if addon.RefreshAppearancePreview then addon.RefreshAppearancePreview() end
            window:Refresh()
        end)
        card:SetPoint("TOPLEFT", LEFT + (index - 1) * (cardWidth + 8), -TOP)
        card.styleID = id
        card.help = addon.UI.CreateLabel(window, "GameFontDisableSmall")
        card.help:SetPoint("TOPLEFT", card, "BOTTOMLEFT", 2, -3) card.help:SetWidth(cardWidth - 4)
        card.help:SetJustifyH("LEFT") card.help:SetMaxLines(1)
        card.help:SetText(L["StyleHelp_" .. id])
        addon.UI.BindTooltip(card, function() return L["Profile_" .. id], L["StyleHelp_" .. id] end)
        window.styles[index] = card
    end
    window.rows = {}
    for index = 1, ROWS do window.rows[index] = CreateRow(index) end
    window:EnableMouseWheel(true)
    window:SetScript("OnMouseWheel", function(_, delta) window:Scroll(-delta) end)
    window.previous = addon.UI.CreateUtilityButton(window, "^", 26, function() window:Scroll(-window.visibleRows + 1) end)
    window.previous:SetPoint("BOTTOMRIGHT", -50, 16)
    window.next = addon.UI.CreateUtilityButton(window, "v", 26, function() window:Scroll(window.visibleRows - 1) end)
    window.next:SetPoint("BOTTOMRIGHT", -18, 16)
    window.pageLabel = addon.UI.CreateLabel(window, "GameFontDisableSmall")
    window.pageLabel:SetPoint("RIGHT", window.previous, "LEFT", -10, 0)
    window.native = addon.UI.CreateUtilityButton(window, L.AllSettings, 230, function() window:Hide() window.advancedAction() end)
    window.native:SetPoint("BOTTOMLEFT", 18, 14)
    if addon.UI.StyleLink then addon.UI.StyleLink(window.native) end
    window.empty = addon.UI.CreateLabel(window, "GameFontHighlightSmall")
    window.empty:SetPoint("TOPLEFT", LEFT, -TOP - 30) window.empty:SetWidth(ROW_WIDTH)
    window.empty:SetJustifyH("CENTER") window.empty:SetText(L.NoSettingsMatch)
    window.clear = addon.UI.CreateUtilityButton(window, L.ClearSearch, 220, function() window.search:SetText("") window.offset = 0 window:Refresh() end)
    window.clear:SetPoint("TOP", window.empty, "BOTTOM", 0, -12)

    function window:Scroll(delta)
        self.offset = (self.offset or 0) + delta
        self:Refresh()
    end
    function window:SelectCategory(id)
        self.category, self.offset = id, 0
        self.search:SetText("") self:Refresh()
    end
    function window:Choose(entry)
        if not entry or not entry.choices then return end
        if not (MenuUtil and MenuUtil.CreateContextMenu) then self:Change(entry, 1) return end
        MenuUtil.CreateContextMenu(self, function(_, menu)
            menu:CreateTitle(entry.name)
            for _, choice in ipairs(entry.choices) do
                local value = choice
                local prefix = self.settings[entry.key] == value and "[x] " or ""
                menu:CreateButton(prefix .. Display(entry, value), function() entry.control:SetValue(value) self:Refresh() end)
            end
        end)
    end
    function window:Change(entry, delta)
        if not entry then return end
        local value = self.settings[entry.key]
        if entry.kind == "boolean" then value = not value
        elseif entry.minimum then value = math.max(entry.minimum, math.min(entry.maximum, (tonumber(value) or entry.minimum) + delta * entry.step))
        else return end
        entry.control:SetValue(value) self:Refresh()
    end
    function window:Refresh()
        local query = self.search:GetText() or ""
        local searching = query ~= ""
        local entries = addon.FilterSettings(self.catalog, query, true, self.filterScope, self.category)
        local counts = addon.SettingsCategoryCounts(self.catalog)
        for _, button in ipairs(self.categories) do
            local id = button.categoryID
            button:SetSelected(not searching and id == self.category)
            button.count:SetText(counts[id] and tostring(counts[id]) or "")
            button:SetShown(id == "basic" or (counts[id] or 0) > 0)
        end
        -- Style cards on top of "Look"; the active style (all its values set) is marked.
        local styles = not searching and self.category == "look"
        for _, card in ipairs(self.styles) do
            card:SetShown(styles) card.help:SetShown(styles)
            local active = #addon.AppearanceProfiles.Changes(card.styleID, self.settings, self.catalog) == 0
            card:SetText((active and "> " or "") .. L["Profile_" .. card.styleID])
        end
        local top = TOP + (styles and STYLES or 0)
        self.visibleRows = styles and ROWS - 2 or ROWS
        self.offset = math.max(0, math.min(self.offset or 0, #entries - self.visibleRows))
        self.placeholder:SetShown(query == "" and not (self.search.HasFocus and self.search:HasFocus()))
        local labels = {}
        for _, id in ipairs(addon.SettingsCategoryOrder) do labels[id] = L["SettingsCat_" .. id] end
        for index, row in ipairs(self.rows) do
            local entry = index <= self.visibleRows and entries[self.offset + index] or nil
            row.entry = entry row:SetShown(entry ~= nil)
            row:ClearAllPoints() row:SetPoint("TOPLEFT", LEFT, -top - (index - 1) * (ROW_HEIGHT + ROW_GAP))
            if entry then
                local value = self.settings[entry.key]
                row:SetText(entry.name)
                -- Search results name their category in front of the help text.
                local help = entry.help or ""
                if searching then help = addon.UI.Theme.Text("muted", (labels[entry.category or "general"] or "") .. " · ") .. help end
                row.help:SetText(help)
                row.toggle:SetShown(entry.kind == "boolean") row.toggle:SetChecked(value == true)
                row.choose:SetShown(entry.choices ~= nil)
                row.choose:SetText(Display(entry, value) .. " v")
                row.value:SetText(Display(entry, value)) row.value:SetShown(entry.minimum ~= nil)
                row.minus:SetShown(entry.minimum ~= nil) row.plus:SetShown(entry.minimum ~= nil)
                if entry.minimum then row.minus:SetEnabled(value > entry.minimum) row.plus:SetEnabled(value < entry.maximum) end
            end
        end
        local scrolls = #entries > self.visibleRows
        self.previous:SetEnabled(self.offset > 0) self.next:SetEnabled(self.offset + self.visibleRows < #entries)
        self.clearQuery:SetShown(searching)
        self.previous:SetShown(scrolls) self.next:SetShown(scrolls)
        self.empty:SetShown(#entries == 0) self.clear:SetShown(#entries == 0 and searching)
        self.pageLabel:SetText(scrolls and L.SettingsCount:format(self.offset + 1, math.min(#entries, self.offset + self.visibleRows), #entries) or "")
    end
end

function addon.ShowQuickSettings(catalog, settings, advancedAction)
    if not window then Create() end
    window.catalog, window.settings, window.advancedAction = catalog, settings, advancedAction
    window.offset = window.offset or 0
    window:Refresh() addon.UI.ShowUtilityPanel(window)
    return window
end
