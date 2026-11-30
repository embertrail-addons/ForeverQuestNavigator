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
    card:SetScript("OnClick", Remove)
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
function addon.UI.ShowToast(text, role)
    local card = table.remove(pool) or Create()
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

function addon.Notice(text, role)
    if not text or text == "" then return end
    Log.Add(text, role, GetServerTime and GetServerTime() or nil)
    local settings = addon.SettingsController and addon.SettingsController.settings
    if settings and settings.toastNotices == false or not (Kit and UIParent and CreateFrame) then
        print("FQN | " .. text)
        return
    end
    return addon.UI.ShowToast(text, role)
end
