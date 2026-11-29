local _, addon = ...
-- "Next action" key binding: one key that does the most useful thing for the shown quest.
--   1. use the quest item (when one is to be used and not on cooldown)
--   2. target and mark the next quest mob (same as the mark-next key)
--   3. target and mark the turn-in NPC
--   4. otherwise open the map at the target
-- It is a secure button whose action is set out of combat only; in combat it keeps the
-- last action (an item or a mark still works there).
local Smart = {}
addon.SmartKey = Smart
Smart.NAME = "ForeverQuestNavigatorSmartAction"

local function Combat() return InCombatLockdown and InCombatLockdown() end

-- What the key would do now: "item", "mark", "turnIn" or "map" (pure, for tests and tooltips).
function Smart.Choose(hint, entries, remaining)
    if hint and (remaining or 0) <= 0 then return "item" end
    local mob, turnIn
    for _, entry in ipairs(entries or {}) do
        if entry.kind == "turnIn" then turnIn = turnIn or entry else mob = mob or entry end
    end
    if mob then return "mark" end
    if turnIn then return "turnIn" end
    return "map"
end

-- source() -> hint, entries; openMap() opens the map at the shown quest's target.
function Smart.Start(source, openMap)
    if Smart.button or not CreateFrame then return Smart.button end
    local button = CreateFrame("Button", Smart.NAME, UIParent, "SecureActionButtonTemplate")
    button:RegisterForClicks("AnyUp", "AnyDown")
    button:SetAttribute("useOnKeyDown", false)
    button:Hide()
    -- The map needs no protected call: it runs after the (empty) secure action.
    button:SetScript("PostClick", function(_, _, down)
        if down then return end
        if Smart.mode == "map" and openMap then openMap() end
    end)
    Smart.button = button
    local driver = CreateFrame("Frame")
    driver:SetScript("OnUpdate", function(self, elapsed)
        self.elapsed = (self.elapsed or 0) + (elapsed or 0)
        if self.elapsed < 1 then return end
        self.elapsed = 0
        Smart.Update(source)
    end)
    Smart.driver = driver
    return button
end

function Smart.Update(source)
    local button = Smart.button
    if not button or Combat() then return end
    local hint, entries = source()
    local remaining = 0
    if hint then
        local _, _, left = addon.QuestItemHints.Cooldown(hint, GetQuestLogSpecialItemCooldown, GetTime and GetTime() or 0)
        remaining = left or 0
    end
    local mode = Smart.Choose(hint, entries, remaining)
    local key = mode .. ":" .. tostring(hint and hint.id)
    if key == Smart.key then return end
    Smart.key, Smart.mode = key, mode
    local marks = addon.NameplateMarks
    if mode == "item" then
        button:SetAttribute("type", "item") button:SetAttribute("item", "item:" .. hint.id)
        button:SetAttribute("clickbutton", nil)
    elseif mode == "mark" or mode == "turnIn" then
        local target = _G[mode == "mark" and marks.KEY_NEXT or marks.KEY_TURN_IN]
        button:SetAttribute("type", target and "click" or nil) button:SetAttribute("clickbutton", target)
        button:SetAttribute("item", nil)
    else
        button:SetAttribute("type", nil) button:SetAttribute("item", nil) button:SetAttribute("clickbutton", nil)
    end
end

-- Auto-fade: in cities and inns (resting) and on flights the navigator and the screen bar
-- fade to a faint outline; the mouse over them brings them back at once. Setting autoFade.
function Smart.StartFade(settings, frames)
    if Smart.fader or not CreateFrame then return end
    local fader = CreateFrame("Frame")
    fader:SetScript("OnUpdate", function(self, elapsed)
        self.elapsed = (self.elapsed or 0) + (elapsed or 0)
        if self.elapsed < .3 then return end
        self.elapsed = 0
        local quiet = settings.autoFade == true and ((IsResting and IsResting()) or (UnitOnTaxi and UnitOnTaxi("player"))) or false
        for _, frame in ipairs(frames()) do
            if frame and frame.SetAlpha then
                local over = frame.IsMouseOver and frame:IsMouseOver()
                frame:SetAlpha(quiet and not over and .25 or 1)
            end
        end
    end)
    Smart.fader = fader
end
