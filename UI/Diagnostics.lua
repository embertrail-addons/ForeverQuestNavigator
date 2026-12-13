local _, addon = ...
local dialogs = {}

-- action (optional): {label, run(text)} adds a button under the text (import windows).
function addon.ShowTextWindow(key, text, title, hintText, action)
    -- Pages to read (journal, city visit, ...) open as a report page in the main window.
    if not action and addon.Report and addon.Report.TEXT_PAGES[key] and addon.ShowReport then
        return addon.ShowReport(key, title, function() return addon.Report.FromText(text, hintText) end)
    end
    local dialog = dialogs[key]
    if not dialog then
        dialog = addon.UI.CreateWindow(570, 420, title, {hub = false})
        local heading = dialog.heading
        local hint = addon.UI.CreateLabel(dialog, "GameFontHighlightSmall")
        hint:SetPoint("TOPLEFT", 16, -40)
        hint:SetPoint("TOPRIGHT", -16, -40)
        hint:SetJustifyH("LEFT")
        local scroll = CreateFrame("ScrollFrame", nil, dialog, "UIPanelScrollFrameTemplate")
        scroll:SetPoint("TOPLEFT", hint, "BOTTOMLEFT", 0, -12)
        scroll:SetPoint("BOTTOMRIGHT", -36, action and 50 or 16)
        local edit = CreateFrame("EditBox", nil, scroll)
        edit:SetMultiLine(true)
        edit:SetAutoFocus(false)
        edit:SetFontObject("ChatFontNormal")
        edit:SetWidth(510)
        edit:SetScript("OnEscapePressed", function() dialog:Hide() end)
        scroll:SetScrollChild(edit)
        dialog.edit, dialog.scroll, dialog.heading, dialog.hint = edit, scroll, heading, hint
        if action then
            dialog.action = addon.UI.CreateUtilityButton(dialog, action.label, 200, function()
                if dialog.run then dialog.run(dialog.edit:GetText()) end
            end)
            dialog.action:SetPoint("BOTTOMLEFT", 16, 14)
        end
        dialogs[key] = dialog
    end
    dialog.heading:SetText(title)
    dialog.hint:SetText(hintText)
    dialog:Show()
    if dialog.Raise then dialog:Raise() end
    dialog.run = action and action.run
    dialog.edit:SetText(text)
    dialog.edit:SetFocus()
    if not action then dialog.edit:HighlightText() end
    dialog.scroll:SetVerticalScroll(0)
end

function addon.ShowDiagnosticReport(text)
    addon.ShowTextWindow("diagnostic", text, addon.L.DebugTitle, addon.L.DebugCopyHint)
end

function addon.ShowPositionReport(text)
    addon.ShowTextWindow("position", text, addon.L.PositionReportTitle, addon.L.PositionReportHint)
end
