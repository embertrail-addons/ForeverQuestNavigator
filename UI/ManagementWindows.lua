local _, addon = ...
local L = addon.L
local dashboard, accessWindow, preview

local Panel = addon.UI.CreateWindow
local Button = addon.UI.CreateWindowButton

local recapNotice
-- Small standalone notice after returning: last session recap or start a new one.
function addon.ShowSessionRecapNotice(text, actions)
    if not recapNotice then
        recapNotice = Panel(440, 190, L.RecapWelcome, {hub = false})
        recapNotice.body = addon.UI.CreateLabel(recapNotice, "GameFontHighlightSmall")
        recapNotice.body:SetPoint("TOPLEFT", 16, -44) recapNotice.body:SetPoint("TOPRIGHT", -16, -44)
        recapNotice.body:SetJustifyH("LEFT") recapNotice.body:SetMaxLines(6)
        recapNotice.open = Button(recapNotice, L.RecapOpen, 196, function()
            recapNotice:Hide() if recapNotice.actions.open then recapNotice.actions.open() end
        end)
        recapNotice.open:SetPoint("BOTTOMLEFT", 16, 14)
        recapNotice.reset = Button(recapNotice, L.RecapNewSession, 196, function()
            recapNotice:Hide() if recapNotice.actions.reset then recapNotice.actions.reset() end
        end)
        recapNotice.reset:SetPoint("BOTTOMRIGHT", -16, 14)
    end
    recapNotice.actions = actions or {}
    recapNotice.body:SetText(text)
    recapNotice:Show()
    return recapNotice
end

function addon.ShowSessionDashboard(getSession, now, suggest, goal)
    if not dashboard then
        local Kit = addon.UI.Kit
        local WIDTH, INNER = 570, 538
        dashboard = Panel(WIDTH, 590, L.SessionTitle)
        dashboard.cards, dashboard.rows, dashboard.tiles = {}, {}, {}
        -- Key numbers as tiles, three per line.
        local labels = { L.StatTime, L.StatXP, L.StatTurnIns, L.StatQuestXP, L.StatLevels, L.StatUnknownRewards }
        local tileWidth = (INNER - 12) / 3
        for index, text in ipairs(labels) do
            local tile = Kit.Tile(dashboard)
            tile:SetWidth(tileWidth)
            tile:SetPoint("TOPLEFT", 16 + ((index - 1) % 3) * (tileWidth + 6), -48 - math.floor((index - 1) / 3) * 44)
            tile:Set(text, "—")
            dashboard.tiles[index], dashboard.cards[index] = tile, tile.value
        end
        local function Section(text, y)
            local section = Kit.Section(dashboard)
            section:SetPoint("TOPLEFT", 16, -y) section:SetWidth(INNER) section:Set(text)
            return section
        end
        dashboard.recentSection = Section(L.SessionRecent, 142)
        dashboard.offset = 0
        for index = 1, 5 do
            local row = CreateFrame("Button", nil, dashboard)
            row:SetPoint("TOPLEFT", 16, -168 - (index - 1) * 24)
            row:SetPoint("TOPRIGHT", -16, -168 - (index - 1) * 24)
            row:SetHeight(22)
            addon.UI.AddRowHighlight(row)
            row.line = Kit.Divider(row)
            row.line:SetPoint("BOTTOMLEFT", 0, 0) row.line:SetPoint("BOTTOMRIGHT", 0, 0)
            row.label = addon.UI.CreateLabel(row, "GameFontHighlightSmall")
            row.label:SetPoint("LEFT", 6, 0)
            row.label:SetPoint("RIGHT", -100, 0)
            row.label:SetMaxLines(1)
            row.label:SetJustifyH("LEFT")
            row.reward = addon.UI.CreateLabel(row, "GameFontHighlightSmall")
            row.reward:SetPoint("RIGHT", -6, 0)
            addon.UI.Theme.Bind(row.reward, "xp", nil, "text")
            addon.UI.BindTooltip(row, function(self) return self.label:GetText(), self.reward:GetText() end)
            row:EnableMouseWheel(true)
            row:SetScript("OnMouseWheel", function(_, delta)
                dashboard.offset = math.max(0, dashboard.offset - delta)
                dashboard:Refresh()
            end)
            dashboard.rows[index] = row
        end
        -- XP per 15 minutes over the last two hours, as small bars beside the recent list's caption.
        dashboard.bars = {}
        for index = 1, 8 do
            local bar = dashboard:CreateTexture(nil, "ARTWORK")
            bar:SetWidth(10)
            bar:SetPoint("BOTTOMLEFT", dashboard, "TOPLEFT", 16 + INNER - 8 * 13 + (index - 1) * 13, -160)
            addon.UI.Theme.Bind(bar, index == 8 and "accent" or "xp", index == 8 and 1 or .7)
            dashboard.bars[index] = bar
        end
        dashboard.milestones = addon.UI.CreateLabel(dashboard, "GameFontDisableSmall")
        dashboard.milestones:SetPoint("TOPLEFT", 18, -290) dashboard.milestones:SetPoint("TOPRIGHT", -18, -290)
        dashboard.milestones:SetJustifyH("LEFT")
        dashboard.recapSection = Section(L.RecapTitle, 312)
        dashboard.recapTitle = dashboard.recapSection.label
        dashboard.recap = addon.UI.CreateLabel(dashboard, "GameFontHighlightSmall")
        dashboard.recap:SetPoint("TOPLEFT", 18, -340) dashboard.recap:SetPoint("TOPRIGHT", -18, -340)
        dashboard.recap:SetJustifyH("LEFT") dashboard.recap:SetMaxLines(7)
        -- Today's level goal with a progress bar (only when a goal is set: /fqn goal <level>).
        dashboard.goalSection = Section(L.GoalTitle, 452)
        dashboard.goalTitle = dashboard.goalSection.label
        dashboard.goal = addon.UI.CreateLabel(dashboard, "GameFontHighlightSmall")
        dashboard.goal:SetPoint("TOPLEFT", 18, -480) dashboard.goal:SetPoint("TOPRIGHT", -18, -480)
        dashboard.goal:SetJustifyH("LEFT") dashboard.goal:SetMaxLines(2)
        dashboard.goalTrack = dashboard:CreateTexture(nil, "ARTWORK")
        dashboard.goalTrack:SetPoint("TOPLEFT", 18, -508) dashboard.goalTrack:SetSize(INNER - 4, 5)
        addon.UI.Theme.Bind(dashboard.goalTrack, "surface", 1)
        dashboard.goalFill = dashboard:CreateTexture(nil, "OVERLAY")
        dashboard.goalFill:SetPoint("TOPLEFT", dashboard.goalTrack, "TOPLEFT") dashboard.goalFill:SetHeight(5)
        addon.UI.Theme.Bind(dashboard.goalFill, "accent", 1)
        dashboard.copy = Button(dashboard, L.CopySummary, 160, function()
            dashboard:Refresh()
            addon.ShowTextWindow("session-copy", dashboard.copyText, L.CopySummary, L.DebugCopyHint)
        end)
        dashboard.copy:SetPoint("BOTTOMLEFT", 16, 14)
        dashboard.history = Button(dashboard, L.HistoryTitle, 160, function() addon.Commands.Dispatch("session history") end)
        dashboard.history:SetPoint("LEFT", dashboard.copy, "RIGHT", 8, 0)
        dashboard.setGoal = Button(dashboard, L.SessionSetGoal, 180, function()
            local level = UnitLevel and UnitLevel("player")
            if level then addon.Commands.Dispatch("goal " .. (level + 1)) dashboard:Refresh() end
        end)
        dashboard.setGoal:SetPoint("LEFT", dashboard.history, "RIGHT", 8, 0)
        local hint = addon.UI.CreateLabel(dashboard, "GameFontDisableSmall")
        hint:SetPoint("BOTTOMRIGHT", -16, 46)
        hint:SetText(L.LiveSessionHint)
        function dashboard:Refresh()
            local session = self.getSession()
            local current = self.now()
            local data, seconds = session.data, session:Elapsed(current)
            local values = { ("%02d:%02d:%02d"):format(math.floor(seconds / 3600), math.floor(seconds / 60) % 60, seconds % 60),
                data.lowerBound and L.AtLeast:format(data.xp) or tostring(data.xp), tostring(data.completed),
                tostring(data.questXP), tostring(data.levels), tostring(data.unknownRewards) }
            for index, value in ipairs(values) do self.cards[index]:SetText(value) end
            self.copyText = session:Describe(current)
            local goalText, progress = nil, nil
            if self.goalSource then goalText, progress = self.goalSource() end
            -- Today's forecast from this session's XP rate and the typical play time.
            local today = addon.TodayForecastText and addon.TodayForecastText()
            self.goal:SetText((goalText or L.GoalHint) .. (today and ("\n" .. today) or ""))
            self.goalTrack:SetShown(progress ~= nil) self.goalFill:SetShown(progress ~= nil)
            if progress then self.goalFill:SetWidth(math.max(1, (INNER - 4) * progress.fraction)) end
            if goalText then self.copyText = self.copyText .. "\n" .. goalText end
            if session.Recap then
                local recap = session:Recap(current, self.suggest and self.suggest())
                self.recap:SetText(recap)
                self.copyText = self.copyText .. "\n\n" .. recap
            end
            self.recentSection:Set(L.SessionRecent, #data.recent > 0 and #data.recent or nil)
            local clock = GetServerTime and GetServerTime() or nil
            local buckets = addon.Session.Buckets(data.recent, clock, 900, 8)
            local top = 1
            for _, value in ipairs(buckets) do top = math.max(top, value) end
            for index, bar in ipairs(self.bars) do
                bar:SetHeight(math.max(1, 14 * buckets[index] / top)) bar:SetShown(buckets[index] > 0)
            end
            local character = ForeverQuestNavigatorCharacterDB
            self.milestones:SetText(addon.Milestones.Describe(character and character.milestones, addon.Milestones.Day(clock)))
            self.offset = math.min(self.offset, math.max(0, #data.recent - 5))
            for index, row in ipairs(self.rows) do
                local entry = data.recent[index + self.offset]
                row:SetShown(type(entry) == "table")
                if type(entry) == "table" then
                    row.label:SetText(entry.title or L.QuestNumber:format(entry.id))
                    row.reward:SetText(entry.xp and L.SessionReward:format(entry.xp) or L.UnknownXP)
                end
            end
        end
        addon.UI.RefreshWhileShown(dashboard, 1)
    end
    dashboard.getSession, dashboard.now, dashboard.suggest, dashboard.goalSource = getSession, now, suggest, goal
    dashboard:Refresh()
    addon.UI.ShowUtilityPanel(dashboard)
end

function addon.ShowAccessManager(actions)
    if not accessWindow then
        accessWindow = Panel(650, 570, L.AccessManager)
        accessWindow.offset, accessWindow.rows, accessWindow.filterMode = 0, {}, "all"
        accessWindow.empty = addon.UI.CreateLabel(accessWindow, "GameFontHighlightSmall")
        accessWindow.empty:SetPoint("TOPLEFT", 16, -105)
        accessWindow.empty:SetPoint("TOPRIGHT", -16, -105)
        accessWindow.empty:SetJustifyH("LEFT")
        accessWindow.empty:SetText(L.NoSavedAccess)
        for index = 1, 5 do
            local row = CreateFrame("Frame", nil, accessWindow)
            row:SetPoint("TOPLEFT", 16, -110 - (index - 1) * 76)
            row:SetPoint("TOPRIGHT", -16, -110 - (index - 1) * 76)
            row:SetHeight(72)
            row.label = addon.UI.CreateLabel(row, "GameFontHighlightSmall")
            row.label:SetPoint("TOPLEFT")
            row.label:SetPoint("TOPRIGHT", -175, 0)
            row.label:SetJustifyH("LEFT")
            row.label:SetMaxLines(1)
            row.position = addon.UI.CreateLabel(row, "GameFontDisableSmall")
            row.position:SetPoint("TOPLEFT", 0, -21)
            row.position:SetPoint("TOPRIGHT", -175, -21)
            row.position:SetJustifyH("LEFT")
            row.position:SetMaxLines(1)
            row:EnableMouse(true)
            addon.UI.BindTooltip(row, function(self)
                return self.label:GetText(), (self.position:GetText() or "") .. "\n" .. (self.edit:GetText() or "")
            end)
            row.edit = CreateFrame("EditBox", nil, row, "InputBoxTemplate")
            row.edit:SetSize(275, 24)
            row.edit:SetPoint("BOTTOMLEFT", 5, 0)
            row.edit:SetAutoFocus(false)
            row.edit:SetMaxLetters(60)
            row.edit:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
            row.map = Button(row, L.Map, 76, function() accessWindow.actions.map(row.entry) end)
            row.map:SetPoint("TOPRIGHT")
            row.remove = Button(row, L.DeleteAccess, 76, function()
                accessWindow.actions.remove(row.entry)
                accessWindow:Refresh()
            end)
            row.remove:SetPoint("TOPRIGHT", -84, 0)
            local function Rename()
                if accessWindow.actions.rename(row.entry, row.edit:GetText()) then
                    row.edit:ClearFocus()
                    accessWindow:Refresh()
                end
            end
            row.save = Button(row, L.SaveShort, 90, Rename)
            row.save:SetPoint("BOTTOMRIGHT", -70, 0)
            row.route = Button(row, L.EditAccessRoute, 62, function() if accessWindow.actions.route then accessWindow.actions.route(row.entry) end end)
            row.route:SetPoint("BOTTOMRIGHT")
            row.edit:SetScript("OnEnterPressed", Rename)
            accessWindow.rows[index] = row
        end
        accessWindow.previous = Button(accessWindow, "^", 35, function() end)
        accessWindow.previous:SetPoint("BOTTOMLEFT", 16, 16)
        accessWindow.next = Button(accessWindow, "v", 35, function() end)
        accessWindow.next:SetPoint("BOTTOMLEFT", 59, 16)
        accessWindow.count = addon.UI.CreateLabel(accessWindow, "GameFontHighlightSmall")
        accessWindow.count:SetPoint("BOTTOMRIGHT", -16, 20)
        local paging = addon.UI.ScrollPaging(accessWindow, accessWindow.rows, function() accessWindow:Refresh() end)
        function accessWindow:Refresh()
            local all = self.actions.list()
            local entries = self.actions.filter(all, self.search:GetText(), self.filterMode)
            local offset = paging:Clamp(#entries)
            self.empty:SetShown(#entries == 0)
            self.empty:SetText(#all == 0 and L.NoSavedAccess or L.NoAccessMatches)
            local count = paging:Update(#entries)
            self.count:SetText(L.AccessShowing:format(#entries, #all) .. (count and (" · " .. count) or ""))
            for index, row in ipairs(self.rows) do
                local entry = entries[offset + index]
                row.entry = entry
                row:SetShown(entry ~= nil)
                if entry then
                    row.label:SetText(entry.title)
                    row.position:SetText(entry.zone .. (" (%.1f, %.1f)"):format(entry.point.x * 100, entry.point.y * 100))
                    if (entry.stepCount or 1) > 1 then row.position:SetText(row.position:GetText() .. " · " .. L.AccessStepCount:format(entry.stepCount, 8)) end
                    row.edit:SetText(entry.name or L.SavedAccess)
                end
            end
        end
        local label = addon.UI.CreateLabel(accessWindow, "GameFontDisableSmall")
        label:SetPoint("TOPLEFT", 16, -40)
        label:SetText(L.SearchAccess)
        accessWindow.search = CreateFrame("EditBox", nil, accessWindow, "InputBoxTemplate")
        accessWindow.search:SetSize(400, 24)
        accessWindow.search:SetPoint("TOPLEFT", 24, -61)
        accessWindow.search:SetAutoFocus(false)
        accessWindow.search:SetMaxLetters(100)
        accessWindow.search:SetText("")
        accessWindow.search:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
        accessWindow.search:SetScript("OnTextChanged", function()
            if not accessWindow.actions then return end
            accessWindow.offset = 0
            accessWindow:Refresh()
        end)
        accessWindow.filter = Button(accessWindow, L.FilterAll, 185, function()
            local modes = { "all", "current", "completed" }
            for index, mode in ipairs(modes) do
                if mode == accessWindow.filterMode then accessWindow.filterMode = modes[index % 3 + 1] break end
            end
            accessWindow.filter:SetText(({ all = L.FilterAll, current = L.FilterCurrent, completed = L.FilterCompleted })[accessWindow.filterMode])
            accessWindow.offset = 0
            accessWindow:Refresh()
        end)
        accessWindow.filter:SetPoint("TOPRIGHT", -16, -61)
    end
    accessWindow.actions = actions
    accessWindow:Refresh()
    addon.UI.ShowUtilityPanel(accessWindow)
end

function addon.RefreshAccessManager()
    if accessWindow and accessWindow:IsShown() then accessWindow:Refresh() end
end

function addon.ShowAppearancePreview(settings, catalog)
    if not preview then
        preview = Panel(520, 430, L.AppearancePreview)
        local backdrop = preview:CreateTexture(nil, "BACKGROUND")
        backdrop:SetPoint("TOPLEFT", 16, -170)
        backdrop:SetPoint("BOTTOMRIGHT", -16, 66)
        preview.sampleBackdrop = backdrop
        preview.sample = addon.UI.CreateLabel(preview, "GameFontNormal")
        preview.sample:SetPoint("TOPLEFT", backdrop, "TOPLEFT", 12, -14)
        preview.sample:SetPoint("TOPRIGHT", backdrop, "TOPRIGHT", -12, -14)
        preview.sample:SetMaxLines(1)
        preview.sample:SetText(L.PreviewQuest)
        preview.goal = addon.UI.CreateLabel(preview, "GameFontNormalSmall")
        preview.goal:SetPoint("TOPLEFT", preview.sample, "BOTTOMLEFT", 0, -6)
        preview.goal:SetPoint("TOPRIGHT", preview.sample, "BOTTOMRIGHT", 0, -6)
        preview.goal:SetText(L.NavigatorCurrentGoal)
        preview.detail = addon.UI.CreateLabel(preview, "GameFontHighlightSmall")
        preview.detail:SetPoint("TOPLEFT", preview.goal, "BOTTOMLEFT", 0, -6)
        preview.detail:SetPoint("TOPRIGHT", preview.goal, "BOTTOMRIGHT", 0, -6)
        preview.detail:SetMaxLines(1)
        preview.detail:SetText(L.PreviewProgress)
        preview.bar = preview:CreateTexture(nil, "ARTWORK")
        preview.bar:SetPoint("TOPLEFT", preview.detail, "BOTTOMLEFT", 0, -3)
        preview.xp = addon.UI.CreateLabel(preview, "GameFontHighlightSmall")
        preview.xp:SetPoint("TOPLEFT", preview.detail, "BOTTOMLEFT", 0, -10)
        preview.xp:SetPoint("TOPRIGHT", preview.detail, "BOTTOMRIGHT", 0, -10)
        preview.xp:SetMaxLines(2)
        preview.xp:SetText(L.PreviewXP)
        addon.UI.Theme.Bind(preview.xp, "xp", nil, "text")
        preview.designButtons = {}
        for index, id in ipairs({"graphite", "parchment", "midnight"}) do
            local design = id
            local button = Button(preview, L["Design_" .. id], 150, function()
                for _, entry in ipairs(preview.catalog or {}) do
                    if entry.key == "theme" then entry.control:SetValue(design) break end
                end
                addon.RefreshAppearancePreview()
            end)
            button:SetPoint("TOPLEFT", 22 + (index - 1) * 157, -133)
            preview.designButtons[index] = button
        end
        preview.resetDesign = Button(preview, L.DesignReset, 160, function()
            for _, entry in ipairs(preview.catalog or {}) do
                if entry.key == "theme" then entry.control:SetValue("graphite")
                elseif entry.key == "highContrast" or entry.key == "reducedColors" then entry.control:SetValue(false) end
            end
            addon.RefreshAppearancePreview()
        end)
        preview.resetDesign:SetPoint("TOPLEFT", 22, -169)
        preview.controls = {}
        for index, definition in ipairs({{"fontPercent", L.FontSize, 10, 80, 140},
            {"trackerWidth", L.NavigatorWidth, 10, 330, 640}, {"opacityPercent", L.Opacity, 5, 0, 100}}) do
            local spec = definition
            local label = addon.UI.CreateLabel(preview, "GameFontHighlightSmall")
            label:SetPoint("TOPLEFT", 22, -48 - (index - 1) * 29)
            local function Change(direction)
                for _, entry in ipairs(preview.catalog or {}) do
                    if entry.key == spec[1] then
                        entry.control:SetValue(math.max(spec[4], math.min(spec[5], preview.settings[spec[1]] + spec[3] * direction)))
                        addon.RefreshAppearancePreview() return
                    end
                end
            end
            local minus = Button(preview, "-", 32, function() Change(-1) end)
            minus:SetPoint("TOPRIGHT", -64, -43 - (index - 1) * 29)
            local plus = Button(preview, "+", 32, function() Change(1) end)
            plus:SetPoint("TOPRIGHT", -22, -43 - (index - 1) * 29)
            preview.controls[#preview.controls + 1] = {spec = spec, label = label, minus = minus, plus = plus}
        end
        preview.help = addon.UI.CreateLabel(preview, "GameFontDisableSmall")
        preview.help:SetPoint("TOPLEFT", 22, -132) preview.help:SetPoint("TOPRIGHT", -22, -132)
        preview.help:SetMaxLines(2) preview.help:SetText(L.PreviewLiveHelp)
        preview.restore = Button(preview, L.PreviewRestore, 230, function()
            addon.AppearanceProfiles.Restore(preview.snapshot or {}, preview.settings, preview.catalog)
            addon.RefreshAppearancePreview()
        end)
        preview.restore:SetPoint("BOTTOMLEFT", 16, 20)
        preview.keep = Button(preview, L.PreviewKeep, 230, function() preview:Hide() end)
        preview.keep:SetPoint("BOTTOMRIGHT", -16, 20)
    end
    if not preview:IsShown() then preview.snapshot = addon.AppearanceProfiles.Snapshot(settings) end
    preview.settings = settings
    preview.catalog = catalog or addon.SettingsController.catalog
    addon.UI.ShowUtilityPanel(preview)
    addon.RefreshAppearancePreview()
end

function addon.RefreshAppearancePreview()
    if not (preview and preview:IsShown()) then return end
    local settings = preview.settings
    preview:SetWidth(math.max(520, (settings.trackerWidth or 352) + 32))
    preview.sampleBackdrop:ClearAllPoints()
    preview.sampleBackdrop:SetPoint("TOPLEFT", 16, -205)
    preview.sampleBackdrop:SetSize(settings.trackerWidth or 352, 150)
    for _, row in ipairs(preview.controls) do
        row.label:SetText(row.spec[2] .. ": " .. tostring(settings[row.spec[1]]) .. (row.spec[1] ~= "trackerWidth" and "%" or ""))
        local enabled = preview.catalog ~= nil
        row.minus:SetEnabled(enabled and settings[row.spec[1]] > row.spec[4])
        row.plus:SetEnabled(enabled and settings[row.spec[1]] < row.spec[5])
    end
    local br, bg, bb = addon.UI.Theme.Color("active")
    preview.sampleBackdrop:SetColorTexture(br, bg, bb, settings.opacityPercent / 100)
    local r, g, b = addon.UI.Theme.Color("heading")
    preview.bar:SetSize(((settings.trackerWidth or 352) - 24) * .4, 2)
    preview.bar:SetColorTexture(r, g, b, .45)
    preview.sample:SetFontObject(addon.UI.GetFont("GameFontNormal"))
    preview.detail:SetFontObject(addon.UI.GetFont("GameFontHighlightSmall"))
    preview.xp:SetFontObject(addon.UI.GetFont("GameFontHighlightSmall"))
    preview.xp:SetShown(settings.detailMode ~= "compact" and settings.showQuestXP)
end
