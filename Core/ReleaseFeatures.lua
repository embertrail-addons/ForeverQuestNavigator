local _, addon = ...

-- Transient hover state is shared by map pins and tracker rows, never selection.
local Hover = {listeners = {}, ids = {}}
addon.QuestHover = Hover
function Hover.Subscribe(callback) Hover.listeners[#Hover.listeners + 1] = callback end
function Hover.Refresh() for _, callback in ipairs(Hover.listeners) do callback(Hover.ids) end end
function Hover.Set(owner, ids) Hover.owner, Hover.ids = owner, ids or {} Hover.Refresh() end
function Hover.Clear(owner) if Hover.owner == owner then Hover.owner, Hover.ids = nil, {} Hover.Refresh() end end

local Time = {}
addon.TravelTime = Time
local function Number(value)
    return not (issecretvalue and issecretvalue(value)) and type(value) == "number"
        and value == value and value >= 0 and value < math.huge
end
function Time.Estimate(yards, mode, mounted, speed)
    if not Number(yards) then return end
    local pace = mode == "mount60" and 11.2 or mode == "mount100" and 14 or 7
    if (not mode or mode == "auto") and mounted and Number(speed) and speed >= 7 then pace = speed end
    return math.ceil(yards / pace / 5) * 5
end
function Time.Describe(yards, settings)
    if settings.showTravelTime == false then return end
    local mounted = IsMounted and IsMounted()
    local speed = addon.Client.RunSpeed()
    local seconds = Time.Estimate(yards, "auto", mounted, speed)
    if not seconds then return end
    return addon.L.TravelTimeEstimate:format(math.floor(seconds / 60), seconds % 60)
end

-- An advisory uses distinct, suitable quests in a bounded nearby cluster.
-- It never changes the active quest or recommendation ordering.
addon.ZoneSuggestion = {}
function addon.ZoneSuggestion.Find(groups, currentID, blocked, currentYards)
    if blocked or not currentID or (currentYards and currentYards <= 500) then return end
    local current
    for _, group in ipairs(groups or {}) do if group.id == currentID then current = group break end end
    local best
    for _, group in ipairs(groups or {}) do
        local count = group.clusterSuitable or 0
        local yards = group.clusterYards or group.yards
        local currentDistance = current and (current.clusterYards or current.yards)
        if group.id and group.id ~= currentID and count >= 3 and yards and yards <= 3500
            and (not currentDistance or yards + 300 < currentDistance)
            and (not best or count > best.clusterSuitable or (count == best.clusterSuitable and yards < (best.clusterYards or best.yards))) then
            best = group
        end
    end
    return best
end

local Compare = {}
addon.RewardComparison = Compare
local slots = {INVTYPE_HEAD={1}, INVTYPE_NECK={2}, INVTYPE_SHOULDER={3}, INVTYPE_CHEST={5},
    INVTYPE_ROBE={5}, INVTYPE_WAIST={6}, INVTYPE_LEGS={7}, INVTYPE_FEET={8}, INVTYPE_WRIST={9},
    INVTYPE_HAND={10}, INVTYPE_FINGER={11,12}, INVTYPE_TRINKET={13,14}, INVTYPE_CLOAK={15},
    INVTYPE_SHIELD={17}, INVTYPE_HOLDABLE={17}, INVTYPE_RANGED={18}, INVTYPE_RANGEDRIGHT={18}, INVTYPE_THROWN={18}}
local stats = {"ITEM_MOD_STRENGTH_SHORT", "ITEM_MOD_AGILITY_SHORT", "ITEM_MOD_STAMINA_SHORT",
    "ITEM_MOD_INTELLECT_SHORT", "ITEM_MOD_SPIRIT_SHORT", "RESISTANCE0_NAME"}
function Compare.Read(item, api)
    if not item.itemID or type(api.info) ~= "function" or type(api.stats) ~= "function" or type(api.equipped) ~= "function" then return {} end
    local info = {pcall(api.info, item.itemID)}
    if not info[1] or not info[2] then return {}, true end
    local equip = info[10]
    if not slots[equip] then return {} end
    if type(info[3]) ~= "string" then return {}, true end
    local ok, reward = pcall(api.stats, info[3])
    if not ok or type(reward) ~= "table" then return {}, true end
    local result, pending = {}, false
    for _, slot in ipairs(slots[equip]) do
        local success, link = pcall(api.equipped, "player", slot)
        if success then
            local baseline, known = {}, true
            if link then
                local cached = {pcall(api.info, link)}
                local read, values = pcall(api.stats, link)
                known = cached[1] and cached[2] and read and type(values) == "table"
                baseline = values
            end
            if known then
                local deltas = {}
                for _, key in ipairs(stats) do
                    local a, b = reward[key] or 0, baseline[key] or 0
                    if Number(a) and Number(b) and a ~= b then deltas[#deltas + 1] = {key = key, value = a - b} end
                end
                result[#result + 1] = {slot = slot, deltas = deltas}
            else pending = true end
        end
    end
    return result, pending
end
-- Stat weights per class for the reward pick (armor counts a little for everyone).
Compare.WEIGHTS = {
    WARRIOR = {ITEM_MOD_STRENGTH_SHORT = 1, ITEM_MOD_AGILITY_SHORT = .5, ITEM_MOD_STAMINA_SHORT = .7},
    PALADIN = {ITEM_MOD_STRENGTH_SHORT = 1, ITEM_MOD_INTELLECT_SHORT = .6, ITEM_MOD_STAMINA_SHORT = .7},
    HUNTER = {ITEM_MOD_AGILITY_SHORT = 1, ITEM_MOD_STAMINA_SHORT = .5, ITEM_MOD_INTELLECT_SHORT = .3},
    ROGUE = {ITEM_MOD_AGILITY_SHORT = 1, ITEM_MOD_STRENGTH_SHORT = .4, ITEM_MOD_STAMINA_SHORT = .5},
    PRIEST = {ITEM_MOD_INTELLECT_SHORT = 1, ITEM_MOD_SPIRIT_SHORT = .8, ITEM_MOD_STAMINA_SHORT = .4},
    SHAMAN = {ITEM_MOD_INTELLECT_SHORT = .8, ITEM_MOD_STRENGTH_SHORT = .6, ITEM_MOD_AGILITY_SHORT = .4, ITEM_MOD_STAMINA_SHORT = .5},
    MAGE = {ITEM_MOD_INTELLECT_SHORT = 1, ITEM_MOD_SPIRIT_SHORT = .6, ITEM_MOD_STAMINA_SHORT = .4},
    WARLOCK = {ITEM_MOD_INTELLECT_SHORT = .9, ITEM_MOD_STAMINA_SHORT = .8, ITEM_MOD_SPIRIT_SHORT = .4},
    DRUID = {ITEM_MOD_INTELLECT_SHORT = .7, ITEM_MOD_AGILITY_SHORT = .6, ITEM_MOD_STRENGTH_SHORT = .5, ITEM_MOD_STAMINA_SHORT = .5},
}
-- Best reward choice for the class: choices = {{index, itemID, name}}. Returns {index, name,
-- score, deltas} for the choice that beats the equipped item most, or nil when none does.
-- Can the class wear or use it? classID/subclassID from GetItemInfo (armor 4, weapon 2).
-- Mail and plate come at level 40 for hunters/shamans and warriors/paladins.
local HEAVY = {WARRIOR = true, PALADIN = true}
local NO_LEATHER = {PRIEST = true, MAGE = true, WARLOCK = true}
local SHIELD = {WARRIOR = true, PALADIN = true, SHAMAN = true}
local RANGED = {WARRIOR = true, HUNTER = true, ROGUE = true}
local WAND = {PRIEST = true, MAGE = true, WARLOCK = true}
function Compare.CanUse(classID, subclassID, class, level)
    if not (Number(classID) and Number(subclassID) and class) then return true end
    level = Number(level) and level or 60
    if classID == 4 then
        if subclassID == 2 then return not NO_LEATHER[class] end
        if subclassID == 3 then return HEAVY[class] == true or ((class == "HUNTER" or class == "SHAMAN") and level >= 40) end
        if subclassID == 4 then return HEAVY[class] == true and level >= 40 end
        if subclassID == 6 then return SHIELD[class] == true end
        return true
    end
    if classID == 2 then
        if subclassID == 2 or subclassID == 3 or subclassID == 18 or subclassID == 16 then return RANGED[class] == true end
        if subclassID == 19 then return WAND[class] == true end
    end
    return true
end
function Compare.Pick(choices, api, class, level)
    local weights, best = Compare.WEIGHTS[class] or {}, nil
    for _, item in ipairs(choices or {}) do
        local info = item.itemID and type(api.info) == "function" and {pcall(api.info, item.itemID)} or {}
        -- {pcall(GetItemInfo)}: [1] = ok, so classID is [13] and subclassID [14].
        local usable = not info[1] or Compare.CanUse(info[13], info[14], class, level)
        for _, comparison in ipairs(usable and (Compare.Read(item, api)) or {}) do
            local score = 0
            for _, delta in ipairs(comparison.deltas) do
                score = score + delta.value * (delta.key == "RESISTANCE0_NAME" and .02 or weights[delta.key] or .1)
            end
            if score > 0 and (not best or score > best.score) then
                best = {index = item.index, name = item.name, score = score, deltas = comparison.deltas}
            end
        end
    end
    return best
end
-- True when the item's base stats beat what is equipped in at least one matching slot.
function Compare.IsUpgrade(item)
    local api = {info = GetItemInfo or (C_Item and C_Item.GetItemInfo),
        stats = GetItemStats or (C_Item and C_Item.GetItemStats), equipped = GetInventoryItemLink}
    for _, comparison in ipairs((Compare.Read(item, api))) do
        local total = 0
        for _, delta in ipairs(comparison.deltas) do total = total + delta.value end
        if total > 0 then return true end
    end
    return false
end
function Compare.Describe(reward)
    local lines = {}
    local api = {info = GetItemInfo or (C_Item and C_Item.GetItemInfo),
        stats = GetItemStats or (C_Item and C_Item.GetItemStats), equipped = GetInventoryItemLink}
    for _, kind in ipairs({"fixed", "choices"}) do
        for index, item in ipairs(reward[kind] or {}) do
            if index > 6 then break end
            local comparisons, pending = Compare.Read(item, api)
            if pending then addon.QuestRewards.comparisonPending = true end
            for _, comparison in ipairs(comparisons) do
                local values = {}
                for _, delta in ipairs(comparison.deltas) do
                    values[#values + 1] = ("%+d %s"):format(delta.value, _G[delta.key] or delta.key)
                end
                lines[#lines + 1] = addon.L.RewardCompare:format(item.name or tostring(item.itemID), comparison.slot,
                    #values > 0 and table.concat(values, ", ") or addon.L.RewardCompareEqual)
            end
        end
    end
    if #lines > 0 then lines[#lines + 1] = addon.L.RewardCompareScope end
    return #lines > 0 and table.concat(lines, "\n") or nil
end
