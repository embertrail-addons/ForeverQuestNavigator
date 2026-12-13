local _, addon = ...
-- "Next action" key binding: one key that does the most useful thing for the shown quest.
--   1. use the quest item (when one is to be used and not on cooldown)
--   2. target and mark the next quest mob (same as the mark-next key)
--   3. target and mark the turn-in NPC
--   4. with a quest giver's window open: accept, continue or take a reward without a choice
--      (setting smartKeyQuests; only on your key press, never on its own)
--   5. otherwise follow the "Next step" (arrow to the quest giver) or open the map
-- It is a secure button whose action is set out of combat only; in combat it keeps the
-- last action (an item or a mark still works there).
local Smart = {}
addon.SmartKey = Smart
Smart.NAME = "ForeverQuestNavigatorSmartAction"

local function Combat() return InCombatLockdown and InCombatLockdown() end

-- What the key would do now: "quest", "item", "mark", "turnIn", "guide" or "map" (pure, for
-- tests and tooltips). extra = {dialog = kind of an open quest window, guide = true when the
-- next step points somewhere}.
function Smart.Choose(hint, entries, remaining, extra)
    extra = extra or {}
    if extra.dialog then return "quest" end
    if hint and (remaining or 0) <= 0 then return "item" end
    local mob, turnIn
    for _, entry in ipairs(entries or {}) do
        if entry.kind == "turnIn" then turnIn = turnIn or entry else mob = mob or entry end
    end
    if mob then return "mark" end
    if turnIn then return "turnIn" end
    if extra.guide then return "guide" end
    return "map"
end

-- The open quest window and what a key press does there: "accept", "complete" (continue to
-- the reward), "reward" (only without a choice), "gossip" (first quest offered or ready).
function Smart.Dialog()
    local function Shown(frame) return frame ~= nil and frame.IsShown ~= nil and frame:IsShown() == true end
    -- Flight map open with FQN's suggested flight point: one key flies there.
    if Shown(TaxiFrame) and Smart.taxiIndex then return "taxi" end
    if Shown(QuestFrame) then
        if Shown(QuestFrameAcceptButton) then return "accept" end
        if Shown(QuestFrameCompleteButton) and (not QuestFrameCompleteButton.IsEnabled or QuestFrameCompleteButton:IsEnabled()) then return "complete" end
        if Shown(QuestFrameCompleteQuestButton) and GetNumQuestChoices and (GetNumQuestChoices() or 0) <= 1 then return "reward" end
        return nil
    end
    local gossip = C_GossipInfo
    if Shown(GossipFrame) and gossip then
        local active = gossip.GetActiveQuests and gossip.GetActiveQuests() or {}
        for _, quest in ipairs(active) do if quest.isComplete then return "gossip" end end
        local available = gossip.GetAvailableQuests and gossip.GetAvailableQuests() or {}
        if available[1] then return "gossip" end
    end
    return nil
end

function Smart.RunDialog(kind)
    if kind == "taxi" and TakeTaxiNode and Smart.taxiIndex then TakeTaxiNode(Smart.taxiIndex)
    elseif kind == "accept" and AcceptQuest then AcceptQuest()
    elseif kind == "complete" and CompleteQuest then CompleteQuest()
    elseif kind == "reward" and GetQuestReward then GetQuestReward(GetNumQuestChoices and GetNumQuestChoices() == 1 and 1 or nil)
    elseif kind == "gossip" and C_GossipInfo then
        for _, quest in ipairs(C_GossipInfo.GetActiveQuests and C_GossipInfo.GetActiveQuests() or {}) do
            if quest.isComplete and C_GossipInfo.SelectActiveQuest then C_GossipInfo.SelectActiveQuest(quest.questID) return end
        end
        local available = C_GossipInfo.GetAvailableQuests and C_GossipInfo.GetAvailableQuests() or {}
        if available[1] and C_GossipInfo.SelectAvailableQuest then C_GossipInfo.SelectAvailableQuest(available[1].questID) end
    end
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
        if Smart.mode == "map" and openMap then openMap()
        elseif Smart.mode == "quest" then Smart.RunDialog(Smart.dialog)
        elseif Smart.mode == "guide" and Smart.guide then Smart.guide() end
    end)
    Smart.button = button
    Smart.driver = addon.Scheduler.Every("smartkey", 1, function() Smart.Update(source) end, {priority = 2})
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
    local extra = Smart.extra and Smart.extra() or nil
    local mode = Smart.Choose(hint, entries, remaining, extra)
    Smart.dialog = extra and extra.dialog or nil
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
    if Smart.fader then return end
    Smart.fader = addon.Scheduler.Every("autofade", .3, function()
        local quiet = settings.autoFade == true and ((IsResting and IsResting()) or (UnitOnTaxi and UnitOnTaxi("player"))) or false
        for _, frame in ipairs(frames()) do
            if frame and frame.SetAlpha then
                local over = frame.IsMouseOver and frame:IsMouseOver()
                frame:SetAlpha(quiet and not over and .25 or 1)
            end
        end
    end, {priority = 1})
end
