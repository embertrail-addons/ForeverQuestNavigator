local _, addon = ...
-- Optional small status under the minimap (setting minimapStatus): the quest FQN guides
-- you to and the distance with arrival time, also while the navigator is closed.
local Status = {}
addon.MinimapStatus = Status

local function Ensure()
    if Status.frame or not (Minimap and CreateFrame) then return Status.frame end
    local frame = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
    frame:SetSize(160, 32)
    frame:SetPoint("TOP", Minimap, "BOTTOM", 0, -18)
    if frame.SetFrameStrata then frame:SetFrameStrata("LOW") end
    frame.background = frame:CreateTexture(nil, "BACKGROUND")
    frame.background:SetAllPoints()
    addon.UI.Theme.Bind(frame.background, "surface", .85)
    frame.edge = frame:CreateTexture(nil, "BORDER")
    frame.edge:SetPoint("TOPLEFT") frame.edge:SetPoint("BOTTOMLEFT") frame.edge:SetWidth(2)
    addon.UI.Theme.Bind(frame.edge, "accent", 1)
    frame.title = addon.UI.CreateLabel(frame, "GameFontHighlightSmall")
    frame.title:SetPoint("TOPLEFT", 8, -4) frame.title:SetPoint("TOPRIGHT", -6, -4)
    frame.title:SetJustifyH("LEFT") frame.title:SetMaxLines(1)
    -- Phase symbol of the shown quest and its open objective (Core/NavigatorStage.lua).
    frame.icon = frame:CreateTexture(nil, "ARTWORK")
    frame.icon:SetSize(14, 14) frame.icon:SetPoint("TOPLEFT", 6, -4)
    frame.icon:Hide()
    frame.line = addon.UI.CreateLabel(frame, "GameFontDisableSmall")
    frame.line:SetPoint("TOPLEFT", frame.title, "BOTTOMLEFT", 0, -2) frame.line:SetPoint("RIGHT", -6, 0)
    frame.line:SetJustifyH("LEFT") frame.line:SetMaxLines(1)
    frame.distance = addon.UI.CreateLabel(frame, "GameFontNormalSmall")
    frame.distance:SetPoint("BOTTOMLEFT", 8, 4)
    addon.UI.Theme.Bind(frame.distance, "accent", nil, "text")
    frame:Hide()
    Status.frame = frame
    return frame
end

function Status.Start(settings) Status.settings = settings end

-- icon: phase symbol (texture path) or nil; line: the open objective or nil.
function Status.SetStage(icon, line)
    Status.icon, Status.line = icon, line
    local frame = Status.frame
    if not frame then return end
    frame.icon:SetShown(icon ~= nil)
    if icon then frame.icon:SetTexture(icon) end
    frame.title:SetPoint("TOPLEFT", icon and 24 or 8, -4)
    frame.line:SetText(line or "")
    frame:SetHeight(line and 46 or 32)
end

-- title: quest title or nil (hides); distance: "180 yd · 2 min".
function Status.Set(title, distance)
    local wanted = Status.settings and Status.settings.minimapStatus == true and title ~= nil
    if not wanted then if Status.frame then Status.frame:Hide() end return end
    local frame = Ensure()
    if not frame then return end
    if frame.title:GetText() ~= title then frame.title:SetText(title) end
    if Status.icon ~= frame.shownIcon or Status.line ~= frame.shownLine then
        frame.shownIcon, frame.shownLine = Status.icon, Status.line
        Status.SetStage(Status.icon, Status.line)
    end
    if frame.distance:GetText() ~= (distance or "") then frame.distance:SetText(distance or "") end
    frame:Show()
end
