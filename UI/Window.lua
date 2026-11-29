local _, addon = ...
-- Shared window chrome for every FQN panel: themed backdrop, title, close button,
-- dragging, ESC to close and (by default) embedding into the tools window.
local windowSerial = 0

-- options.hub = false keeps the window standalone (e.g. copy/text windows).
function addon.UI.CreateWindow(width, height, title, options)
    options = options or {}
    windowSerial = windowSerial + 1
    local name = "ForeverQuestNavigatorPanel" .. windowSerial
    local frame = CreateFrame("Frame", name, UIParent, "BackdropTemplate")
    if type(UISpecialFrames) == "table" then table.insert(UISpecialFrames, name) end
    frame:SetSize(width, height)
    frame:SetPoint("CENTER")
    frame:SetFrameStrata("DIALOG")
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
    frame:SetBackdrop({ bgFile = "Interface/Buttons/WHITE8X8", edgeFile = "Interface/Buttons/WHITE8X8", edgeSize = 1 })
    addon.UI.Theme.WatchFrame(frame)
    frame.heading = addon.UI.CreateLabel(frame, "GameFontNormal")
    frame.heading:SetPoint("TOPLEFT", 16, -14)
    frame.heading:SetPoint("TOPRIGHT", -45, -14)
    frame.heading:SetJustifyH("LEFT")
    frame.heading:SetText(title)
    local close = addon.UI.MakeButton(frame)
    close:SetSize(25, 24)
    close:SetPoint("TOPRIGHT", -8, -8)
    close:SetText("×")
    close:SetScript("OnClick", function() frame:Hide() end)
    addon.UI.ExpandHitArea(close, 3)
    frame.closeButton = close
    frame:Hide()
    if options.hub ~= false and addon.UI.ToolHub then addon.UI.ToolHub.Attach(frame, title) end
    return frame
end

function addon.UI.CreateWindowButton(parent, text, width, action)
    local button = addon.UI.MakeButton(parent)
    button:SetSize(width, 24)
    button:SetText(text)
    button:SetScript("OnClick", action)
    addon.UI.ExpandHitArea(button, 2)
    -- Secondary style of the design kit: a faint fill with a hairline frame.
    if button.background then addon.UI.Theme.Bind(button.background, "button", .55) end
    if addon.UI.Kit then addon.UI.Kit.Outline(button, "separator") end
    return button
end

-- Calls frame:Refresh() every `interval` seconds; OnUpdate only runs while shown.
function addon.UI.RefreshWhileShown(frame, interval)
    interval = interval or 1
    frame:SetScript("OnUpdate", function(self, elapsed)
        self.elapsed = (self.elapsed or 0) + elapsed
        if self.elapsed >= interval then self.elapsed = 0 self:Refresh() end
    end)
end

-- Turns a fixed set of rows into a mouse-wheel scrolled list with ^ / v buttons and
-- an "a-b of n" label. window.offset is the first shown entry (0-based).
-- Call scroller:Clamp(count) before filling rows and scroller:Update(count) afterwards.
function addon.UI.AttachScroller(window, rows, refresh, bottom)
    window.offset = window.offset or 0
    local function Scroll(delta)
        window.offset = (window.offset or 0) + delta
        refresh()
    end
    window:EnableMouseWheel(true)
    window:SetScript("OnMouseWheel", function(_, delta) Scroll(-delta) end)
    for _, row in ipairs(rows) do
        if row.EnableMouseWheel then row:EnableMouseWheel(true) end
        row:SetScript("OnMouseWheel", function(_, delta) Scroll(-delta) end)
    end
    local scroller = {}
    scroller.up = addon.UI.CreateWindowButton(window, "^", 26, function() Scroll(-(#rows - 1)) end)
    scroller.up:SetPoint("BOTTOMRIGHT", -50, bottom or 14)
    scroller.down = addon.UI.CreateWindowButton(window, "v", 26, function() Scroll(#rows - 1) end)
    scroller.down:SetPoint("BOTTOMRIGHT", -18, bottom or 14)
    scroller.label = addon.UI.CreateLabel(window, "GameFontDisableSmall")
    scroller.label:SetPoint("RIGHT", scroller.up, "LEFT", -10, 0)
    function scroller:Clamp(count)
        window.offset = math.max(0, math.min(window.offset or 0, count - #rows))
        return window.offset
    end
    function scroller:Update(count)
        local scrolls = count > #rows
        self.up:SetShown(scrolls) self.down:SetShown(scrolls)
        self.up:SetEnabled(window.offset > 0) self.down:SetEnabled(window.offset + #rows < count)
        self.label:SetText(scrolls and addon.L.ListCount:format(window.offset + 1, math.min(count, window.offset + #rows), count) or "")
    end
    function scroller:Scroll(delta) Scroll(delta) end
    window.scroller = scroller
    return scroller
end

-- Same scrolling for lists that already own previous/next buttons: they keep their
-- place but become ^ / v, and the mouse wheel scrolls one row at a time.
function addon.UI.ScrollPaging(window, rows, refresh)
    window.offset = window.offset or 0
    local function Scroll(delta)
        window.offset = (window.offset or 0) + delta
        refresh()
    end
    window:EnableMouseWheel(true)
    window:SetScript("OnMouseWheel", function(_, delta) Scroll(-delta) end)
    for _, row in ipairs(rows) do
        if row.EnableMouseWheel then row:EnableMouseWheel(true) end
        row:SetScript("OnMouseWheel", function(_, delta) Scroll(-delta) end)
    end
    window.previous:SetText("^") window.previous:SetScript("OnClick", function() Scroll(-(#rows - 1)) end)
    window.next:SetText("v") window.next:SetScript("OnClick", function() Scroll(#rows - 1) end)
    local paging = {}
    function paging:Clamp(count)
        window.offset = math.max(0, math.min(window.offset or 0, count - #rows))
        return window.offset
    end
    -- Returns the "a-b of n" text when the list scrolls, else nil.
    function paging:Update(count)
        local scrolls = count > #rows
        window.previous:SetShown(scrolls) window.next:SetShown(scrolls)
        window.previous:SetEnabled(window.offset > 0) window.next:SetEnabled(window.offset + #rows < count)
        return scrolls and addon.L.ListCount:format(window.offset + 1, math.min(count, window.offset + #rows), count) or nil
    end
    function paging:Reset() window.offset = 0 end
    return paging
end

-- Compatibility names used across the UI files.
addon.UI.CreateUtilityPanel = addon.UI.CreateWindow
addon.UI.CreateUtilityButton = addon.UI.CreateWindowButton
