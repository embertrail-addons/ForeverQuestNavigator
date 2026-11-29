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
    frame.distance = addon.UI.CreateLabel(frame, "GameFontNormalSmall")
    frame.distance:SetPoint("BOTTOMLEFT", 8, 4)
    addon.UI.Theme.Bind(frame.distance, "accent", nil, "text")
    frame:Hide()
    Status.frame = frame
    return frame
end

function Status.Start(settings) Status.settings = settings end

-- title: quest title or nil (hides); distance: "180 yd · 2 min".
function Status.Set(title, distance)
    local wanted = Status.settings and Status.settings.minimapStatus == true and title ~= nil
    if not wanted then if Status.frame then Status.frame:Hide() end return end
    local frame = Ensure()
    if not frame then return end
    if frame.title:GetText() ~= title then frame.title:SetText(title) end
    if frame.distance:GetText() ~= (distance or "") then frame.distance:SetText(distance or "") end
    frame:Show()
end
