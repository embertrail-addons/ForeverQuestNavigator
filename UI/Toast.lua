local _, addon = ...
-- Short notices as small cards at the top of the screen instead of chat lines: an accent
-- bar, the text, a fade in and out after a few seconds. Up to three are stacked; a click
-- closes one. With the setting toastNotices off (or before the UI exists) the text goes
-- to the chat as before.
local Kit = addon.UI.Kit
local WIDTH, SECONDS, MAX = 340, 7, 3
local cards, pool = {}, {}

local function Layout()
    for index, card in ipairs(cards) do
        card:ClearAllPoints()
        card:SetPoint("TOP", UIParent, "TOP", 0, -118 - (index - 1) * (card:GetHeight() + 6))
    end
end

local function Remove(card)
    for index, other in ipairs(cards) do
        if other == card then table.remove(cards, index) break end
    end
    card:Hide()
    pool[#pool + 1] = card
    Layout()
end

local function Create()
    local card = CreateFrame("Button", nil, UIParent, "BackdropTemplate")
    card:SetWidth(WIDTH)
    card:SetFrameStrata("HIGH")
    card:SetBackdrop({ bgFile = "Interface/Buttons/WHITE8X8", edgeFile = "Interface/Buttons/WHITE8X8", edgeSize = 1 })
    addon.UI.Theme.WatchFrame(card, function() return .94 end)
    card.bar = card:CreateTexture(nil, "ARTWORK")
    card.bar:SetPoint("TOPLEFT", 1, -1) card.bar:SetPoint("BOTTOMLEFT", 1, 1) card.bar:SetWidth(3)
    card.logo = card:CreateTexture(nil, "ARTWORK")
    card.logo:SetSize(16, 16) card.logo:SetPoint("TOPLEFT", 12, -9)
    card.logo:SetTexture("Interface\\AddOns\\ForeverQuestNavigator\\Media\\icon")
    card.text = addon.UI.CreateLabel(card, "GameFontHighlightSmall")
    card.text:SetPoint("TOPLEFT", 36, -10) card.text:SetWidth(WIDTH - 48)
    card.text:SetJustifyH("LEFT") card.text:SetMaxLines(4)
    card:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    -- Left click closes; right click on a hint also stops this kind of hint for good.
    card:SetScript("OnClick", function(self, button)
        local kind = self.kind
        Remove(self)
        if button == "RightButton" and kind and addon.MuteHint then addon.MuteHint(kind) end
    end)
    addon.UI.BindTooltip(card, function()
        if card.kind then return addon.L.HintMuteTitle, addon.L.HintMuteHelp:format(addon.HintLabel(card.kind)) end
    end)
    card:SetScript("OnUpdate", function(self, elapsed)
        self.age = (self.age or 0) + (elapsed or 0)
        local alpha = 1
        if self.age < .15 then alpha = self.age / .15
        elseif self.age > SECONDS - .5 then alpha = math.max(0, (SECONDS - self.age) / .5) end
        if self.SetAlpha then self:SetAlpha(alpha) end
        if self.age >= SECONDS then Remove(self) end
    end)
    return card
end

-- role: "accent" (default), "success", "warning" or another theme role for the bar.
function addon.UI.ShowToast(text, role, kind)
    local card = table.remove(pool) or Create()
    card.kind = kind
    card.text:SetText(text)
    local r, g, b = addon.UI.Theme.Color(role or "accent")
    card.bar:SetColorTexture(r, g, b, 1)
    card:SetHeight(math.max(34, (card.text:GetStringHeight() or 12) + 20))
    card.age = 0
    if card.SetAlpha then card:SetAlpha(0) end
    table.insert(cards, 1, card)
    while #cards > MAX do Remove(cards[#cards]) end
    Layout()
    card:Show()
    return card
end
addon.UI.Toasts = cards

-- One entry point for FQN's event notices.
-- Every notice of this session, newest first (also when shown in chat), for the
-- notices page; unread ones are counted on the sidebar.
local Log = {entries = {}, unread = 0, MAX = 40}
addon.NoticeLog = Log
function Log.Add(text, role, clock)
    table.insert(Log.entries, 1, {text = text, role = role, at = clock, unread = true})
    while #Log.entries > Log.MAX do table.remove(Log.entries) end
    Log.unread = 0
    for _, entry in ipairs(Log.entries) do if entry.unread then Log.unread = Log.unread + 1 end end
    if Log.changed then Log.changed(Log.unread) end
end
function Log.MarkRead()
    for _, entry in ipairs(Log.entries) do entry.unread = false end
    Log.unread = 0
    if Log.changed then Log.changed(0) end
end

function addon.Notice(text, role, kind)
    if not text or text == "" then return end
    Log.Add(text, role, GetServerTime and GetServerTime() or nil)
    local settings = addon.SettingsController and addon.SettingsController.settings
    if settings and settings.toastNotices == false or not (Kit and UIParent and CreateFrame) then
        print("FQN | " .. text)
        return
    end
    return addon.UI.ShowToast(text, role, kind)
end

---------------------------------------------------------------------------------------------
-- Unasked hints and questions go through the hint budget (Core/Calm.lua): never in combat
-- or at a turn-in, at most one every 90 seconds, the rest waits a little. kind is the
-- setting that controls the hint (or a key of settings.mutedHints); a right click on the
-- card or "Don't ask again" switches it off.
local Budget = addon.HintBudget
Budget.state = Budget.New()
local function Settings() return addon.SettingsController and addon.SettingsController.settings end
local function Entry(kind)
    for _, entry in ipairs(addon.SettingsController and addon.SettingsController.catalog or {}) do
        if entry.key == kind and entry.kind == "boolean" then return entry end
    end
end
function Budget.Muted(kind)
    local settings = Settings()
    if not (settings and kind) then return false end
    if Entry(kind) then return settings[kind] == false end
    return type(settings.mutedHints) == "table" and settings.mutedHints[kind] == true
end
-- Set by Core/NavigatorCalm.lua: the phase of the shown quest ("turnIn" blocks hints).
function Budget.Busy()
    if InCombatLockdown and InCombatLockdown() then return true end
    return Budget.phase == "turnIn"
end
local function Now() return GetTime and GetTime() or 0 end
local function Route(kind, urgent, show)
    local settings = Settings()
    if Budget.Muted(kind) then return end
    if not settings or settings.hintBudget == false then return show() end
    local decision = Budget.Decide(Budget.state, Now(), {busy = Budget.Busy(), urgent = urgent})
    if decision == "show" then return show() end
    if decision == "queue" then Budget.Queue(Budget.state, kind, Now(), show) end
end
function addon.Hint(kind, text, role, urgent)
    if not text or text == "" then return end
    return Route(kind, urgent, function() return addon.Notice(text, role, kind) end)
end
function addon.Ask(kind, title, text, label, action)
    return Route(kind, false, function() return addon.ShowFieldAsk(title, text, label, action, kind) end)
end
-- Shows the next waiting hint when allowed (called every few seconds).
function addon.HintPump()
    local settings = Settings()
    if settings and settings.hintBudget == false then
        while Budget.state.queue[1] do table.remove(Budget.state.queue, 1).show() end
        return
    end
    local item = Budget.Next(Budget.state, Now(), Budget.Busy(), Budget.Muted)
    if item then return item.show() end
end
-- Name of a hint kind for the settings page and the mute notice.
function addon.HintLabel(kind)
    local entry = Entry(kind)
    return entry and entry.name or addon.L["HintKind_" .. tostring(kind)] or tostring(kind)
end
addon.SettingEntry = Entry
function addon.MuteHint(kind)
    local settings, entry = Settings(), Entry(kind)
    if not (settings and kind) then return end
    if entry and entry.control then entry.control:SetValue(false)
    elseif entry then settings[kind] = false
    else
        settings.mutedHints = type(settings.mutedHints) == "table" and settings.mutedHints or {}
        settings.mutedHints[kind] = true
    end
    addon.Notice(addon.L.HintMuted:format(addon.HintLabel(kind)))
end
function addon.UnmuteHint(kind)
    local settings, entry = Settings(), Entry(kind)
    if not (settings and kind) then return end
    if entry and entry.control then entry.control:SetValue(true)
    elseif entry then settings[kind] = true
    elseif type(settings.mutedHints) == "table" then settings.mutedHints[kind] = nil end
end
