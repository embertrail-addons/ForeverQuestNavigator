local _, addon = ...
addon.QuestItemHints = {}
-- Two sources: the client's quest-log item (special quest items, rare in Classic data), and
-- as fallback the items Questie lists for the quest (handed out or required) that are in the
-- bags AND have a "Use:" effect. Collected objective items without a use effect never count.
function addon.QuestItemHints.Read(api, id, specialItem, itemCount, range)
    if not (api and api.GetLogIndexForQuestID and specialItem and itemCount) then return end
    local ok, index = pcall(api.GetLogIndexForQuestID, id)
    if not ok or type(index) ~= "number" or index < 1 then return end
    local readable, link, texture, _, showComplete = pcall(specialItem, index)
    local itemID = readable and type(link) == "string" and tonumber(link:match("item:(%d+)"))
    if not itemID then return end
    if api.IsComplete and api.IsComplete(id) and not showComplete then return end
    local counted, count = pcall(itemCount, itemID)
    if not counted or type(count) ~= "number" or count < 1 or count ~= count or count == math.huge then return end
    local inRange
    if range then
        local success, value = pcall(range, index)
        if success and (value == true or value == 1) then inRange = true
        elseif success and (value == false or value == 0) then inRange = false end
    end
    return {id = itemID, name = link:match("%[([^%]]+)%]") or tostring(itemID), link = link,
        texture = texture, count = count, logIndex = index, questID = id, inRange = inRange}
end
-- Bag fallback. lookups: db (Questie quest fields), count(id), spell(id) -> use spell or nil,
-- info(id) -> name, link; icon(id) -> texture; range(id) -> true/false/nil.
-- Candidate items never change for a quest; the navigator asks four times per second.
local candidateCache = setmetatable({}, {__mode = "k"})
local function Candidates(db, id)
    local byQuest = candidateCache[db]
    if not byQuest then byQuest = {} candidateCache[db] = byQuest end
    if byQuest[id] then return byQuest[id] end
    local candidates, seen = {}, {}
    local function Add(itemID) if type(itemID) == "number" and itemID > 0 and not seen[itemID] then seen[itemID] = true candidates[#candidates + 1] = itemID end end
    local function Field(name)
        if type(db[name]) ~= "function" then return end
        local ok, value = pcall(db[name], id)
        if ok then return value end
    end
    Add(Field("sourceItemId"))
    local required = Field("requiredSourceItems")
    for _, itemID in ipairs(type(required) == "table" and required or {}) do Add(itemID) end
    byQuest[id] = candidates
    return candidates
end

function addon.QuestItemHints.ReadBag(id, lookups)
    local db = lookups.db
    if not db then return end
    local candidates = Candidates(db, id)
    for _, itemID in ipairs(candidates) do
        local counted, count = pcall(lookups.count, itemID)
        local usable, spell = pcall(lookups.spell, itemID)
        if counted and type(count) == "number" and count >= 1 and count < math.huge and usable and spell then
            local name, link = lookups.info and lookups.info(itemID)
            local inRange
            if lookups.range then
                local ok, value = pcall(lookups.range, itemID)
                if ok and (value == true or value == 1) then inRange = true elseif ok and (value == false or value == 0) then inRange = false end
            end
            -- Until the client has loaded the item, the generic label replaces a bare item number.
            return {id = itemID, name = name or addon.L.QuestItemAction, link = link or ("item:" .. itemID),
                texture = lookups.icon and lookups.icon(itemID), count = count, questID = id, inRange = inRange, bagItem = true}
        end
    end
end

-- Quest-log item first, then the bag fallback with the game's own lookups.
function addon.QuestItemHints.Find(api, id)
    local hint = addon.QuestItemHints.Read(api, id, GetQuestLogSpecialItemInfo, GetItemCount, IsQuestLogSpecialItemInRange)
    if hint then return hint end
    local item = C_Item or {}
    return addon.QuestItemHints.ReadBag(id, {
        db = LibQuestieDB and LibQuestieDB.Quest,
        count = GetItemCount or item.GetItemCount,
        spell = GetItemSpell or item.GetItemSpell,
        info = function(itemID)
            local name, link
            if GetItemInfo then name, link = GetItemInfo(itemID) end
            if not name and item.GetItemNameByID then name = item.GetItemNameByID(itemID) end
            -- Not loaded yet: ask the client; the button refreshes and shows the name shortly after.
            if not name and item.RequestLoadItemDataByID then pcall(item.RequestLoadItemDataByID, itemID) end
            return name, link
        end,
        icon = function(itemID) return (GetItemIcon and GetItemIcon(itemID)) or (item.GetItemIconByID and item.GetItemIconByID(itemID)) end,
        range = IsItemInRange and function(itemID) return IsItemInRange(itemID, "target") end or nil,
    })
end

function addon.QuestItemHints.Cooldown(hint, read, now)
    if hint and hint.bagItem then
        -- Bag items use the item cooldown, not the quest-log slot.
        read = (C_Container and C_Container.GetItemCooldown) or GetItemCooldown
        if not read then return 0, 0, 0 end
        local ok, start, duration = pcall(read, hint.id)
        if not ok or type(start) ~= "number" or type(duration) ~= "number" or start ~= start or duration ~= duration
            or start < 0 or duration < 0 or start == math.huge or duration == math.huge then return 0, 0, 0 end
        return start, duration, math.max(0, start + duration - (now or 0))
    end
    if not (hint and read) then return 0, 0, 0 end
    local ok, start, duration = pcall(read, hint.logIndex)
    if not ok or type(start) ~= "number" or type(duration) ~= "number" or start ~= start or duration ~= duration
        or start < 0 or duration < 0 or start == math.huge or duration == math.huge then return 0, 0, 0 end
    return start, duration, math.max(0, start + duration - (now or 0))
end

-- short: leave out "range unknown" (the item tooltip says it); cooldown and range stay.
function addon.QuestItemHints.Describe(hint, remaining, short)
    if not hint then return end
    local L = addon.L
    local state = (remaining or 0) > 0 and L.JourneyItemCooldown:format(math.ceil(remaining))
        or hint.inRange == true and L.JourneyItemReady or hint.inRange == false and L.QuestItemOutOfRange
        or not short and L.JourneyItemRangeUnknown or nil
    return L.JourneyUseItem:format(hint.name, hint.count) .. (state and (" · " .. state) or "")
end
