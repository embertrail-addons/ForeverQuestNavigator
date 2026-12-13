local _, addon = ...
-- Working together with other addons, only when they are loaded:
--   Questie: collapse its quest tracker while FQN's navigator is shown (setting
--            collapseQuestieTracker), and restore it afterwards.
--   TomTom:  send a quest target to TomTom as an arrow waypoint.
local Integrations = {}
addon.Integrations = Integrations

local function QuestieTracker()
    if not (QuestieLoader and QuestieLoader.ImportModule) then return end
    local ok, tracker = pcall(QuestieLoader.ImportModule, QuestieLoader, "QuestieTracker")
    if ok and type(tracker) == "table" and tracker.Collapse and tracker.Expand then return tracker end
end

-- Collapses Questie's tracker while the navigator is visible; expands it again only if
-- FQN collapsed it.
function Integrations.SyncQuestieTracker()
    local settings, navigator = Integrations.settings, Integrations.navigator
    local tracker = QuestieTracker()
    if not (settings and tracker) then return end
    local wanted = settings.collapseQuestieTracker == true and navigator ~= nil and navigator:IsShown()
    if wanted and not Integrations.collapsed then
        pcall(tracker.Collapse, tracker) Integrations.collapsed = true
    elseif not wanted and Integrations.collapsed then
        pcall(tracker.Expand, tracker) Integrations.collapsed = nil
    end
end

function Integrations.Start(settings, navigator)
    Integrations.settings, Integrations.navigator = settings, navigator
    if navigator and navigator.HookScript and not Integrations.hooked then
        Integrations.hooked = true
        navigator:HookScript("OnShow", Integrations.SyncQuestieTracker)
        navigator:HookScript("OnHide", Integrations.SyncQuestieTracker)
    end
    Integrations.SyncQuestieTracker()
end

function Integrations.HasTomTom()
    -- FQN's own stand-in (setting tomtomBridge) is not TomTom.
    return type(TomTom) == "table" and type(TomTom.AddWaypoint) == "function" and not TomTom.fqnBridge
end

-- target: {mapID, x, y} with x/y 0..1.
function Integrations.TomTom(target, title)
    if not (Integrations.HasTomTom() and target and target.mapID and target.x and target.y) then return false end
    local ok = pcall(TomTom.AddWaypoint, TomTom, target.mapID, target.x, target.y, {title = title, from = "Forever Quest Navigator"})
    if ok then addon.Notice(addon.L.TomTomSent:format(title or "")) end
    return ok
end
