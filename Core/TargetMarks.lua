local _, addon = ...
-- Who to target for the current quests: mobs to kill (skull) and NPCs to talk to for
-- accepting or turning in (star). Pure logic; the window in UI/TargetMarkWindow.lua
-- turns each entry into a secure "/targetexact" button.
local Marks = {}
addon.TargetMarks = Marks

Marks.SKULL, Marks.STAR = 8, 1
Marks.LIMIT = 12

-- Fallback without Questie: "Kobold Vermin slain: 3/10" -> "Kobold Vermin".
local KILL_WORDS = {" slain", " killed", " getötet", " besiegt", " erschlagen"}
function Marks.KillName(text)
    if type(text) ~= "string" then return end
    local name = text:gsub("%s*:?%s*%d+%s*/%s*%d+%s*$", "")
    local found
    for _, word in ipairs(KILL_WORDS) do
        if name:sub(-#word) == word then name, found = name:sub(1, -#word - 1), true break end
    end
    name = name:match("^%s*(.-)%s*$")
    if found and name ~= "" then return name end
end

-- Only the quest the navigator shows (shownID) is listed, so the window never mixes in
-- targets of other quests. input: quests, shownID, and lookups:
--   killers(questID) -> {name or {name=, item=}, ...} from Questie (may be nil); item marks
--     a mob that drops a quest item, so every possible dropper can be targeted
--   objectives(questID) -> C_QuestLog-style goals for the text fallback
--   finisher(questID) -> NPC name or nil
function Marks.Collect(input)
    local entries, seen = {}, {}
    local limit = input.limit or Marks.LIMIT
    local function Add(name, icon, kind, quest, item, progress, npcID)
        if type(name) ~= "string" or name == "" or #entries >= limit then return end
        local key = name .. "#" .. icon
        if seen[key] then return end
        seen[key] = true
        entries[#entries + 1] = {name = name, icon = icon, kind = kind, questID = quest.id, title = quest.title,
            item = item, progress = progress, npcID = npcID}
    end
    local quest
    for _, candidate in ipairs(input.quests or {}) do
        if candidate.id == input.shownID then quest = candidate break end
    end
    if not quest then return entries end
    if quest.readyToTurnIn then
        Add(input.finisher and input.finisher(quest.id), Marks.STAR, "turnIn", quest)
    elseif not (quest.disabled or quest.failed) then
        local names = input.killers and input.killers(quest.id)
        if names and #names > 0 then
            for _, source in ipairs(names) do
                if type(source) == "table" then
                    Add(source.name, Marks.SKULL, source.item and "loot" or "kill", quest, source.item, source.progress, source.npcID)
                else Add(source, Marks.SKULL, "kill", quest) end
            end
        else
            for _, goal in ipairs(input.objectives and input.objectives(quest.id) or {}) do
                if goal.type == "monster" and not goal.finished then
                    Add(Marks.KillName(goal.text), Marks.SKULL, "kill", quest, nil, Marks.Progress(goal))
                end
            end
        end
    end
    return entries
end

-- "3/8" from a quest objective, or nil when the numbers are missing.
function Marks.Progress(goal)
    local done, needed = goal and goal.numFulfilled, goal and goal.numRequired
    if type(done) == "number" and type(needed) == "number" and needed > 0 then return done .. "/" .. needed end
    local text = goal and type(goal.text) == "string" and goal.text:match("(%d+%s*/%s*%d+)%s*$")
    return text and text:gsub("%s", "") or nil
end

-- Mob names that drop an item for an open objective (for the loot reminder).
function Marks.LootNames(entries)
    local names = {}
    for _, entry in ipairs(entries or {}) do if entry.kind == "loot" then names[entry.name] = true end end
    return names
end

-- No marks in dungeons, raids, battlegrounds and arenas.
function Marks.Hidden()
    return IsInInstance and IsInInstance() == true
end

-- relations[questID] = {{objectiveIndex, npcID}, ...} (QuestieIntegration.GetCombatMarkers).
-- Returns, for questID: list of other open quests sharing a mob, and npcID -> {titles}.
function Marks.SharedQuests(relations, questID, quests)
    local mine, others, byNpc = {}, {}, {}
    for _, relation in ipairs(relations and relations[questID] or {}) do mine[relation.npcID] = true end
    for _, quest in ipairs(quests or {}) do
        if quest.id ~= questID and not quest.readyToTurnIn then
            local shared
            for _, relation in ipairs(relations[quest.id] or {}) do
                if mine[relation.npcID] then
                    shared = true
                    byNpc[relation.npcID] = byNpc[relation.npcID] or {}
                    local list = byNpc[relation.npcID]
                    if list[#list] ~= quest.title then list[#list + 1] = quest.title end
                end
            end
            if shared then others[#others + 1] = quest end
        end
    end
    return others, byNpc
end

-- Item name of an item objective ("Murloc Eye: 3/8" -> "Murloc Eye"), nil otherwise.
function Marks.GoalItem(goal)
    if not (goal and goal.type == "item" and type(goal.text) == "string") then return end
    local item = goal.text:gsub("%s*:?%s*%d+%s*/%s*%d+%s*$", "")
    if item ~= "" then return item end
end

-- What the same mobs bring for the other open quests: kill or drop, and that quest's progress.
-- objectives(questID) returns C_QuestLog-style goals. Returns
--   byNpc[npcID]          = {{questID, title, kind = "kill"|"loot", item, progress}, ...}
--   byObjective[index]    = the same records for each objective of questID that the mob serves
function Marks.SharedDetails(relations, questID, quests, objectives)
    local mine, byNpc, byObjective = {}, {}, {}
    relations = relations or {}
    for _, relation in ipairs(relations[questID] or {}) do
        mine[relation.npcID] = mine[relation.npcID] or {}
        local list = mine[relation.npcID]
        list[#list + 1] = relation.objectiveIndex
    end
    local function Add(target, key, record)
        target.keys = target.keys or {}
        if target.keys[key] then return end
        target.keys[key] = true
        target[#target + 1] = record
    end
    for _, quest in ipairs(quests or {}) do
        if quest.id ~= questID and not quest.readyToTurnIn then
            local goals
            for _, relation in ipairs(relations[quest.id] or {}) do
                local indexes = mine[relation.npcID]
                if indexes then
                    goals = goals or objectives and objectives(quest.id) or {}
                    local goal = goals[relation.objectiveIndex]
                    local item = Marks.GoalItem(goal)
                    local record = {questID = quest.id, title = quest.title, kind = item and "loot" or "kill",
                        item = item, progress = Marks.Progress(goal)}
                    local key = quest.id .. ":" .. tostring(relation.objectiveIndex)
                    byNpc[relation.npcID] = byNpc[relation.npcID] or {}
                    Add(byNpc[relation.npcID], key, record)
                    for _, index in ipairs(indexes) do
                        byObjective[index] = byObjective[index] or {}
                        Add(byObjective[index], key, record)
                    end
                end
            end
        end
    end
    for _, list in pairs(byNpc) do list.keys = nil end
    for _, list in pairs(byObjective) do list.keys = nil end
    return byNpc, byObjective
end

-- "Murloc Eyes · Drop 3/8" for one record of SharedDetails.
function Marks.SharedText(record, L)
    local text = (L["SharedKind_" .. record.kind] or "") .. (record.progress and (" " .. record.progress) or "")
    return (record.title or "") .. " · " .. text
end

-- Adds entry.also (records of SharedDetails) and entry.alsoFor (tooltip/signature text) to the
-- entries of the shown quest. memory[shownID] remembers which mobs were shared while that quest
-- is shown: once its own objective for a mob is done (for example kills 10/10) while another
-- quest still needs the same mob (drops 3/8), the mob stays listed for that other quest.
-- input: relations, shownID, quests, objectives(questID), npcName(npcID), memory, L
function Marks.Annotate(entries, input)
    local byNpc = Marks.SharedDetails(input.relations, input.shownID, input.quests, input.objectives)
    for key in pairs(input.memory) do if key ~= input.shownID then input.memory[key] = nil end end
    local remembered = input.memory[input.shownID] or {}
    input.memory[input.shownID] = remembered
    local function Describe(entry, list)
        local lines = {}
        for index, record in ipairs(list) do lines[index] = Marks.SharedText(record, input.L) end
        entry.also, entry.alsoFor = list, table.concat(lines, ", ")
    end
    local present = {}
    for _, entry in ipairs(entries) do
        local list = entry.npcID and byNpc[entry.npcID]
        if list then Describe(entry, list) remembered[entry.npcID] = true end
        if entry.npcID then present[entry.npcID] = true end
    end
    -- Remembered mobs the shown quest no longer lists: keep them for the quests still needing them.
    local byQuest = {}
    for _, quest in ipairs(input.quests or {}) do byQuest[quest.id] = quest end
    local names = {}
    for _, entry in ipairs(entries) do names[entry.name] = true end
    for npcID in pairs(remembered) do
        if not present[npcID] and #entries < (input.limit or Marks.LIMIT) then
            local list = {}
            for questID, relations in pairs(input.relations or {}) do
                local quest = byQuest[questID]
                if questID ~= input.shownID and quest and not quest.readyToTurnIn then
                    for _, relation in ipairs(relations) do
                        if relation.npcID == npcID then
                            local goal = (input.objectives(questID) or {})[relation.objectiveIndex]
                            local item = Marks.GoalItem(goal)
                            list[#list + 1] = {questID = questID, title = quest.title, kind = item and "loot" or "kill",
                                item = item, progress = Marks.Progress(goal)}
                        end
                    end
                end
            end
            local name = #list > 0 and input.npcName and input.npcName(npcID)
            if name and not names[name] then
                table.sort(list, function(a, b) return a.questID < b.questID end)
                local first = list[1]
                local entry = {name = name, icon = Marks.SKULL, kind = first.kind, questID = first.questID,
                    title = first.title, item = first.item, npcID = npcID, carried = true}
                Describe(entry, list)
                entries[#entries + 1] = entry
                names[name] = true
            elseif not name then
                remembered[npcID] = nil
            end
        end
    end
    return entries
end

-- Count of other open quests sharing mobs, per quest (ranking input).
function Marks.SharedCounts(relations, quests)
    local counts
    for _, quest in ipairs(quests or {}) do
        if not quest.readyToTurnIn then
            local others = Marks.SharedQuests(relations, quest.id, quests)
            if #others > 0 then counts = counts or {} counts[quest.id] = #others end
        end
    end
    return counts
end

-- Stable text for "did anything change" checks, so secure buttons are only rebuilt when needed.
function Marks.Signature(entries)
    local parts = {}
    for index, entry in ipairs(entries) do
        parts[index] = entry.icon .. ":" .. entry.name .. ":" .. tostring(entry.questID) .. ":" .. tostring(entry.progress)
            .. ":" .. tostring(entry.respawn) .. ":" .. tostring(entry.danger) .. ":" .. tostring(entry.alsoFor)
    end
    return table.concat(parts, "|")
end

-- Targets by exact name, then marks with /tm inside the same secure click. /tm works on
-- clients where calling SetRaidTarget from addon code is restricted (retail 12.0 and later).
-- The target is cleared first and /tm only runs with a target ([exists]): when the NPC is
-- not nearby, nothing is marked (no "can't do that" error, no wrong mark on an old target).
Marks.NAME_PREFIX = "/cleartarget\n/targetexact "
function Marks.MarkLine(icon) return "\n/tm [exists] " .. icon end
function Marks.Macro(name, icon)
    local text = Marks.NAME_PREFIX .. name
    if icon then text = text .. Marks.MarkLine(icon) end
    return text
end

-- Secure click snippet (runs in WoW's restricted environment, also in combat): each click
-- moves on to the next living candidate unit (nameplate tokens with the quest mob's name,
-- set out of combat) and marks it with /tm; without candidates it targets by exact name.
-- Attributes: fqn-name, fqn-icon, fqn-count, fqn-unit1..n, fqn-index.
Marks.CYCLE_SNIPPET = [[
if down then return end
local name, icon = self:GetAttribute("fqn-name"), self:GetAttribute("fqn-icon")
if not name then return end
local text = "/cleartarget\n/targetexact " .. name
local count = self:GetAttribute("fqn-count") or 0
local index = self:GetAttribute("fqn-index") or 0
for step = 1, count do
    index = index % count + 1
    local unit = self:GetAttribute("fqn-unit" .. index)
    if unit and UnitExists(unit) and not (UnitIsDead and UnitIsDead(unit)) then text = "/target " .. unit break end
end
self:SetAttribute("fqn-index", index)
if icon then text = text .. "\n/tm [exists] " .. icon end
self:SetAttribute("macrotext", text)
]]

-- Out of combat: store name, icon and candidate units on a cycling button.
function Marks.SetCycle(button, name, icon, units)
    button:SetAttribute("fqn-name", name)
    button:SetAttribute("fqn-icon", icon)
    local previous = button.fqnCount or 0
    units = units or {}
    for index, unit in ipairs(units) do button:SetAttribute("fqn-unit" .. index, unit) end
    for index = #units + 1, previous do button:SetAttribute("fqn-unit" .. index, nil) end
    button.fqnCount = #units
    button:SetAttribute("fqn-count", #units)
    button:SetAttribute("macrotext", name and Marks.Macro(name, icon) or "")
end

-- Wraps the button's click with the cycling snippet when the client offers secure handlers.
function Marks.WrapCycle(button, handler)
    if not (SecureHandlerWrapScript and handler) then return false end
    SecureHandlerWrapScript(button, "OnClick", handler, Marks.CYCLE_SNIPPET)
    return true
end


