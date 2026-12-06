local _, addon = ...
-- Data for the "Next up" page of the main window: what the player can do now, in three
-- sections (ready to turn in, in the quest log, accept nearby), each entry with what the
-- page shows in its row and in the detail panel. Pure logic; UI/NextUpPage.lua draws it.
local NextUp = {}
addon.NextUp = NextUp
NextUp.ICON_ACCEPT, NextUp.ICON_TURN_IN = "Interface\\GossipFrame\\AvailableQuestIcon", "Interface\\GossipFrame\\ActiveQuestIcon"

-- input: quests (ranked quest-log quests, best first), activeID, measurements[questID] = {yards},
-- offers (nearby offers with id, title, level, yards, xp), playerLevel, and lookups
--   xp(quest) -> number or nil, difficulty(quest) -> "green"/..., objectives(questID) -> goals,
--   why(quest) -> text, shared(questID) -> {"Murloc Eyes · Drop 3/8", ...}
function NextUp.Build(input)
    local L = addon.L
    local ready, log, offers, group = {}, {}, {}, {}
    local seen = {}
    for _, quest in ipairs(input.quests or {}) do
        if not seen[quest.id] and not quest.disabled and not (input.skipped and input.skipped[quest.id]) then
            seen[quest.id] = true
            local goals = input.objectives and input.objectives(quest.id) or {}
            local done, total, open = 0, 0, nil
            local fulfilled, required = 0, 0
            for _, goal in ipairs(goals) do
                if goal.text and goal.text ~= "" then
                    total = total + 1
                    if goal.finished then done = done + 1
                    elseif not open then open = goal end
                    local need = type(goal.numRequired) == "number" and goal.numRequired > 0 and goal.numRequired or 1
                    local have = goal.finished and need or (type(goal.numFulfilled) == "number" and math.min(goal.numFulfilled, need) or 0)
                    fulfilled, required = fulfilled + have, required + need
                end
            end
            local measured = input.measurements and input.measurements[quest.id]
            local entry = {kind = "quest", id = quest.id, quest = quest, title = quest.title or L.QuestNumber:format(quest.id),
                level = quest.level, difficulty = input.difficulty and input.difficulty(quest),
                yards = measured and measured.yards, xp = input.xp and input.xp(quest),
                goals = total > 0 and (done .. "/" .. total) or nil, active = quest.id == input.activeID,
                shared = input.shared and input.shared(quest.id) or nil,
                fraction = not quest.readyToTurnIn and required > 0 and fulfilled / required or nil,
                mates = input.mates and input.mates(quest.id) or nil,
                tag = input.tag and input.tag(quest) or nil}
            if quest.readyToTurnIn then
                local yards = entry.yards
                entry.chip = type(yards) == "number" and yards == yards and yards >= 0 and yards < math.huge
                    and (yards >= 1000 and ("%.1fk yd"):format(yards / 1000) or ("%.0f yd"):format(yards)) or nil
                entry.chipRole, entry.icon = "success", NextUp.ICON_TURN_IN
                ready[#ready + 1] = entry
            else
                local progress = open and addon.TargetMarks.Progress(open)
                if quest.failed then entry.chip, entry.chipRole = L.NextUpFailed, "difficulty_red"
                elseif progress then entry.chip, entry.chipRole = progress, "muted" end
                -- Quests group members also have come first, in their own section.
                if entry.mates then group[#group + 1] = entry else log[#log + 1] = entry end
            end
        end
    end
    for _, offer in ipairs(input.offers or {}) do
        if offer.id and not seen[offer.id] then
            seen[offer.id] = true
            offers[#offers + 1] = {kind = "offer", id = offer.id, offer = offer, title = offer.title or L.QuestNumber:format(offer.id),
                level = offer.level, difficulty = input.difficulty and input.difficulty(offer), yards = offer.yards, xp = offer.xp,
                chip = offer.xp and L.QuestXPReward:format(offer.xp) or nil, chipRole = "xp",
                recommended = offer.recommended, icon = NextUp.ICON_ACCEPT}
        end
    end
    -- Turn-in round: the best walking order, numbered; one stop may be "by hearthstone".
    if #ready > 1 and input.round then
        local order, byHearth = input.round(ready)
        if order then
            local byID = {}
            for _, entry in ipairs(ready) do byID[entry.id] = entry end
            local ordered = {}
            for position, id in ipairs(order) do
                local entry = byID[id]
                if entry then
                    entry.title = position .. ". " .. entry.title
                    if id == byHearth then entry.chip, entry.chipRole = L.RoundHearth, "xp" end
                    ordered[#ordered + 1] = entry
                end
            end
            if #ordered == #ready then ready = ordered end
        end
    end
    local sections = {}
    if #ready > 0 then sections[#sections + 1] = {title = L.NextUpReady, entries = ready} end
    if #group > 0 then sections[#sections + 1] = {title = L.NextUpGroup, entries = group} end
    if #log > 0 then sections[#sections + 1] = {title = L.NextUpLog, entries = log} end
    if #offers > 0 then sections[#sections + 1] = {title = L.NextUpOffers, entries = offers} end
    return sections
end

-- Flat list of lines for a scrolled list: {section = s} headers followed by {entry = e} rows.
function NextUp.Lines(sections)
    local lines = {}
    for _, section in ipairs(sections) do
        lines[#lines + 1] = {section = section}
        for _, entry in ipairs(section.entries) do lines[#lines + 1] = {entry = entry} end
    end
    return lines
end

-- The entry to show in the detail panel: the selected one if it still exists, else the
-- quest the navigator shows, else the first entry.
function NextUp.Pick(sections, selectedID, activeID)
    local first, active
    for _, section in ipairs(sections) do
        for _, entry in ipairs(section.entries) do
            if entry.id == selectedID then return entry end
            first = first or entry
            if entry.id == activeID then active = active or entry end
        end
    end
    return active or first
end
