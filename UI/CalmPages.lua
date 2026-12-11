local _, addon = ...
local L = addon.L
-- "What is on" (settings group of the main window): every switched-on extra, the new ones
-- first; a click switches one off, a click in the lower list switches it back on. And the
-- news tour: a few cards on the first start of a version, each with "Try it" and "Turn off".
local Kit = addon.UI.Kit
local PER_PAGE = 9

local page
local function CreateActive()
    local frame = addon.UI.ListPage({key = "active", title = L.ActiveTitle, height = 610, rows = {4, PER_PAGE, 3},
        click = function(self, data)
            if not (data.entry and self.actions) then return end
            if data.mode == "off" then self.actions.off(data.entry) else self.actions.on(data.entry) end
            self:Refresh()
        end})
    frame.offset = 0
    frame.previous = Kit.Button(frame, L.ActivePrevious, 120, function() frame.offset = math.max(0, frame.offset - PER_PAGE) frame:Refresh() end)
    frame.previous:SetPoint("BOTTOMLEFT", 16, 14)
    frame.nextPage = Kit.Button(frame, L.ActiveNext, 120, function() frame.offset = frame.offset + PER_PAGE frame:Refresh() end)
    frame.nextPage:SetPoint("BOTTOMRIGHT", -16, 14)
    local function Row(entry, mode, chip, role)
        return {id = entry.key, entry = entry, mode = mode, title = entry.name, chip = chip, chipRole = role}
    end
    function frame:Refresh()
        local data = self.source and self.source() or {fresh = {}, on = {}, muted = {}}
        self.banner.label:SetText(L.ActiveBanner:format(#data.fresh + #data.on))
        self.help:SetText(L.ActiveHelp)
        local fresh = {}
        for index, entry in ipairs(data.fresh) do fresh[index] = Row(entry, "off", L.ActiveNew, "success") end
        self:Fill(1, L.ActiveFresh, fresh)
        local total = #data.on
        if self.offset >= total then self.offset = math.max(0, total - PER_PAGE) end
        local on = {}
        for index = self.offset + 1, math.min(total, self.offset + PER_PAGE) do on[#on + 1] = Row(data.on[index], "off", L.ActiveOn, "accent") end
        self:Fill(2, total > PER_PAGE and L.ActiveOnPage:format(self.offset + 1, math.min(total, self.offset + PER_PAGE), total) or L.ActiveOnTitle, on, nil, true)
        local muted = {}
        for index, entry in ipairs(data.muted or {}) do muted[index] = Row(entry, "on", L.ActiveBackOn, "muted") end
        self:Fill(3, L.ActiveMuted, muted)
        self.previous:SetShown(self.offset > 0)
        self.nextPage:SetShown(self.offset + PER_PAGE < total)
    end
    return frame
end
-- source() -> {fresh, on, muted} (Core/NavigatorCalm.lua F.ActiveData); actions: off(entry), on(entry).
function addon.ShowActivePage(source, actions)
    page = page or CreateActive()
    addon.UI.ActivePage = page
    page.source, page.actions = source, actions or {}
    page:Refresh()
    addon.UI.ToolHub.Show(page, "active")
    return page
end

-- News tour -----------------------------------------------------------------------------------
local tour
local function CreateTour()
    local frame = addon.UI.CreateUtilityPanel(440, 210, L.TourTitle, {hub = false})
    frame.counter = addon.UI.CreateLabel(frame, "GameFontDisableSmall")
    frame.counter:SetPoint("TOPRIGHT", -40, -16)
    frame.heading2 = addon.UI.CreateLabel(frame, "GameFontNormal")
    frame.heading2:SetPoint("TOPLEFT", 16, -44) frame.heading2:SetPoint("TOPRIGHT", -16, -44)
    frame.heading2:SetJustifyH("LEFT")
    frame.body = addon.UI.CreateLabel(frame, "GameFontHighlightSmall")
    frame.body:SetPoint("TOPLEFT", 16, -66) frame.body:SetPoint("TOPRIGHT", -16, -66)
    frame.body:SetJustifyH("LEFT") frame.body:SetMaxLines(5)
    local function Card() return frame.cards and frame.cards[frame.index] end
    frame.try = Kit.Button(frame, L.TourTry, 130, function() local card = Card() if card then frame.actions.try(card) end end, "primary")
    frame.try:SetPoint("BOTTOMLEFT", 16, 14)
    frame.off = Kit.Button(frame, L.TourOff, 130, function()
        local card = Card()
        if card then frame.actions.off(card) end
        frame:Step()
    end)
    frame.off:SetPoint("BOTTOM", 0, 14)
    frame.nextCard = Kit.Button(frame, L.TourNext, 130, function() frame:Step() end)
    frame.nextCard:SetPoint("BOTTOMRIGHT", -16, 14)
    function frame:Show1()
        local card = Card()
        self.counter:SetText(("%d/%d"):format(self.index, #self.cards))
        self.heading2:SetText(L["Tour_" .. card.key .. "Title"])
        self.body:SetText(L["Tour_" .. card.key .. "Text"])
        self.nextCard:SetText(self.index < #self.cards and L.TourNext or L.TourDone)
    end
    function frame:Step()
        if self.index >= #self.cards then self:Hide() return end
        self.index = self.index + 1
        self:Show1()
    end
    -- Closing the tour (also with Escape) counts as seen.
    frame:HookScript("OnHide", function(self) if self.actions and self.actions.done then self.actions.done() end end)
    return frame
end
-- cards = addon.NewsTour.CARDS; actions: try(card), off(card), done().
function addon.ShowNewsTour(cards, actions)
    if not cards or #cards == 0 then return nil end
    tour = tour or CreateTour()
    tour.cards, tour.actions, tour.index = cards, actions or {}, 1
    tour:Show1()
    tour:Show()
    return tour
end
