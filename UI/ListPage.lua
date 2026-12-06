local _, addon = ...
-- Shared layout for list pages of the main window: an optional accent banner, a help line,
-- a section heading with a count and clickable rows. Every page built with it lines up the
-- same way, so only the content differs.
-- options = {key (hub page), title, width = 600, height = 560, rows = 9, banner = true,
--   help = true, sections = 1 (each its own heading and rows), click = function(frame, data)}
-- The page sets frame.Refresh and fills frame.banner.label, frame.help, frame.sections[n].
local Kit = addon.UI.Kit
local TOP = 44

function addon.UI.ListPage(options)
    local width, height = options.width or 600, options.height or 560
    local frame = addon.UI.CreateWindow(width, height, options.title)
    frame.hubPage = options.key
    local y = TOP
    if options.banner ~= false then
        local banner = CreateFrame("Frame", nil, frame)
        banner:SetPoint("TOPLEFT", 16, -y) banner:SetSize(width - 32, 28)
        Kit.Outline(banner, "accent")
        banner.label = addon.UI.CreateLabel(banner, "GameFontNormal")
        banner.label:SetPoint("LEFT", 10, 0) banner.label:SetPoint("RIGHT", -10, 0) banner.label:SetJustifyH("LEFT")
        addon.UI.Theme.Bind(banner.label, "accent", nil, "text")
        frame.banner = banner
        y = y + 36
    end
    if options.help ~= false then
        frame.help = addon.UI.CreateLabel(frame, "GameFontDisableSmall")
        frame.help:SetPoint("TOPLEFT", 18, -y) frame.help:SetPoint("TOPRIGHT", -18, -y)
        frame.help:SetJustifyH("LEFT") frame.help:SetMaxLines(2)
        y = y + 28
    end
    frame.sections, frame.rows = {}, {}
    local counts = type(options.rows) == "table" and options.rows or {options.rows or 9}
    for sectionIndex, count in ipairs(counts) do
        local section = Kit.Section(frame)
        section:SetPoint("TOPLEFT", 16, -y) section:SetWidth(width - 32)
        section.rows = {}
        y = y + Kit.SECTION_HEIGHT + 2
        for index = 1, count do
            local row = Kit.Row(frame)
            row:SetPoint("TOPLEFT", 16, -(y + (index - 1) * Kit.ROW_HEIGHT))
            row:SetWidth(width - 32)
            row:SetScript("OnClick", function(self)
                if self.data and options.click then options.click(frame, self.data, self) end
            end)
            section.rows[index] = row
            frame.rows[#frame.rows + 1] = row
        end
        y = y + count * Kit.ROW_HEIGHT + 10
        frame.sections[sectionIndex] = section
    end
    frame.section = frame.sections[1]
    -- Fills a section: heading (hidden without entries unless `always`) and up to its rows.
    function frame:Fill(index, title, entries, map, always)
        local section = self.sections[index]
        entries = entries or {}
        section:SetShown(always or #entries > 0)
        section:Set(title, #entries)
        for rowIndex, row in ipairs(section.rows) do
            local entry = entries[rowIndex]
            row:Set(entry and (map and map(entry) or entry) or nil)
        end
    end
    frame:HookScript("OnShow", function(self) if self.Refresh then self:Refresh() end end)
    return frame
end
