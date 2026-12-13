local _, addon = ...
-- Pure helpers borrowed from what players love in other addons, done FQN's way: a guide
-- from your fastest character, imported text guides, safety (escape way, adds, runners,
-- death recap), classic gaps (old spell ranks on the bars, weapon skills, talent points,
-- mail), merchant comfort, reward value, quest window summary, gold and reputation per
-- hour at the level cap, and attunement chains. Wired by Core/NavigatorToolkit.lua.

local function Number(value)
    return type(value) == "number" and value == value and value > -math.huge and value < math.huge
end

---------------------------------------------------------------------------------------
-- Guide from your fastest character: the next quests it took that you have not done yet.
local GhostGuide = {LOOK = 12}
addon.GhostGuide = GhostGuide

-- records = alts {[key] = {faction, name, quests = {{id, zone}}}}; done(id), inLog(id).
-- Returns the next quests to pick up (ids, up to `limit`) and the character's name.
function GhostGuide.Next(records, me, done, inLog, limit)
    local best, name
    for key, record in pairs(records or {}) do
        if key ~= me.key and type(record) == "table" and record.faction == me.faction and type(record.quests) == "table"
            and (not best or #record.quests > #best) then
            best, name = record.quests, record.name or key
        end
    end
    if not best then return nil end
    local list, seen = {}, {}
    for _, entry in ipairs(best) do
        local id = entry.id
        if id and not seen[id] and not done(id) and not inLog(id) then
            seen[id] = true
            list[#list + 1] = id
            if #list >= (limit or 3) then break end
        end
    end
    return list, name
end

---------------------------------------------------------------------------------------
-- Text guides in the common Guidelime style: one step per line.
--   [QA123 Name] accept, [QC123] complete, [QT123] turn in, [G 45.6,32.1 Zone] go to,
--   anything else is a note. Returns {{kind, id, x, y, zone, text}}.
local Guide = {}
addon.TextGuide = Guide

function Guide.Parse(text)
    local steps = {}
    if type(text) ~= "string" then return steps end
    for line in (text .. "\n"):gmatch("([^\r\n]*)\r?\n") do
        local clean = line:gsub("^%s+", ""):gsub("%s+$", "")
        if clean ~= "" and not clean:match("^%[N") and not clean:match("^%[D") and not clean:match("^%-%-") then
            local added = false
            for tag, id, rest in clean:gmatch("%[(Q[ACT])(%d+)([^%]]*)%]") do
                local kind = ({QA = "accept", QC = "complete", QT = "turnIn"})[tag]
                local name = rest:gsub("^%s+", ""):gsub("%s+$", "")
                steps[#steps + 1] = {kind = kind, id = tonumber(id), text = name ~= "" and name or nil}
                added = true
            end
            local x, y, zone = clean:match("%[G%s*([%d%.]+)%s*,%s*([%d%.]+)%s*([^%]]*)%]")
            if x then
                zone = zone and zone:gsub("^%s+", ""):gsub("%s+$", "") or ""
                steps[#steps + 1] = {kind = "goto", x = tonumber(x) / 100, y = tonumber(y) / 100, zone = zone ~= "" and zone or nil}
                added = true
            end
            if not added then
                local note = clean:gsub("%[[^%]]*%]", ""):gsub("^%s+", "")
                if note ~= "" then steps[#steps + 1] = {kind = "note", text = note} end
            end
        end
    end
    return steps
end

-- Is a step done? world = {done(id), inLog(id), ready(id), near(step)}.
function Guide.Done(step, world)
    if step.kind == "accept" then return world.done(step.id) or world.inLog(step.id) end
    if step.kind == "complete" then return world.done(step.id) or world.ready(step.id) end
    if step.kind == "turnIn" then return world.done(step.id) end
    if step.kind == "goto" then return world.near(step) end
    return false
end

-- Moves on over finished steps (notes count as read once they were shown for 8 seconds).
function Guide.Advance(guide, world, now)
    local steps = guide.steps or {}
    guide.index = guide.index or 1
    while steps[guide.index] do
        local step = steps[guide.index]
        if step.kind == "note" then
            guide.noteAt = guide.noteAt or now
            if now - guide.noteAt < 8 then break end
            guide.noteAt = nil
        elseif not Guide.Done(step, world) then break end
        guide.index = guide.index + 1
    end
    return steps[guide.index]
end

---------------------------------------------------------------------------------------
-- Safety: escape way, adds and runners.
local Safety = {LOW = .35, CRITICAL = .25, ADDS = 2, RUNNER = .25,
    -- Careful mode (setting): earlier warnings, the escape way at half health.
    CAREFUL = {LOW = .5, CRITICAL = .4, ADDS = 1}}
addon.SafetyNet = Safety

-- Thresholds for the mode: {LOW, CRITICAL, ADDS}.
function Safety.Limits(careful) return careful and Safety.CAREFUL or Safety end
-- input = {health (0..1), attackers, inCombat, careful}. Returns "escape", "adds" or nil.
function Safety.Check(input)
    if not input.inCombat or not Number(input.health) then return nil end
    local limits = Safety.Limits(input.careful)
    local attackers = input.attackers or 0
    if input.health <= limits.LOW and attackers >= math.max(1, limits.ADDS) and (attackers >= 2 or input.careful) then return "escape" end
    if attackers > limits.ADDS then return "adds" end
    return nil
end
-- A humanoid target at low health tends to flee and bring friends.
function Safety.Runner(humanoid, health)
    return humanoid == true and Number(health) and health > 0 and health <= Safety.RUNNER or false
end
-- The last safe point: where you were before the fight, at least 30 yards back.
-- trail = {{at, point, combat}} (oldest first).
function Safety.SafePoint(trail, here, distance)
    for index = #(trail or {}), 1, -1 do
        local entry = trail[index]
        if not entry.combat then
            local yards = distance(here, entry.point)
            if Number(yards) and yards >= 30 then return entry.point, yards end
        end
    end
    return nil
end

---------------------------------------------------------------------------------------
-- Death recap without the combat log: damage taken (UNIT_COMBAT on yourself).
local Recap = {WINDOW = 10, SCHOOLS = {[1] = "physical", [2] = "holy", [4] = "fire", [8] = "nature", [16] = "frost", [32] = "shadow", [64] = "arcane"}}
addon.DeathRecap = Recap

function Recap.Add(list, at, amount, school)
    if type(list) ~= "table" or not (Number(at) and Number(amount)) or amount <= 0 then return end
    list[#list + 1] = {at = at, amount = amount, school = school}
    while list[1] and at - list[1].at > Recap.WINDOW do table.remove(list, 1) end
end
-- {total, seconds, biggest, school, hits} over the last WINDOW seconds, or nil.
function Recap.Summary(list, now)
    local total, first, biggest, school, hits = 0, nil, 0, nil, 0
    for _, hit in ipairs(list or {}) do
        if now - hit.at <= Recap.WINDOW then
            total, hits = total + hit.amount, hits + 1
            first = first or hit.at
            if hit.amount > biggest then biggest, school = hit.amount, hit.school end
        end
    end
    if hits == 0 then return nil end
    return {total = total, seconds = math.max(1, math.floor(now - first + .5)), biggest = biggest, school = Recap.SCHOOLS[school] or "physical", hits = hits}
end
-- The tip after a death: "adds", "hard" (one big hit), "level" or "slow".
function Recap.Tip(summary, attackers, maxHealth, levelGap)
    if (attackers or 0) >= 3 then return "adds" end
    if Number(levelGap) and levelGap >= 3 then return "level" end
    if summary and Number(maxHealth) and maxHealth > 0 and summary.biggest >= maxHealth * .3 then return "hard" end
    return "slow"
end

---------------------------------------------------------------------------------------
-- Classic gaps.
local Classic = {}
addon.ClassicGaps = Classic

-- Rank number from "Rank 3" / "Rang 3" / "Ранг 3".
function Classic.Rank(subtext)
    return type(subtext) == "string" and tonumber(subtext:match("(%d+)")) or nil
end
-- bars = {{name, rank}}, book = {{name, rank}}. Returns {{name, has, best}} (unique names).
function Classic.OldRanks(bars, book)
    local best, list, seen = {}, {}, {}
    for _, spell in ipairs(book or {}) do
        if spell.name and Number(spell.rank) and spell.rank > (best[spell.name] or 0) then best[spell.name] = spell.rank end
    end
    for _, spell in ipairs(bars or {}) do
        local top = spell.name and best[spell.name]
        if top and Number(spell.rank) and spell.rank < top and not seen[spell.name] then
            seen[spell.name] = true
            list[#list + 1] = {name = spell.name, has = spell.rank, best = top}
        end
    end
    table.sort(list, function(a, b) return a.name < b.name end)
    return list
end
-- Weapon skills: skills capped at 5 x level, not a profession. used = {[name] = true} for
-- skills that rose recently. Returns the used skills well below the cap.
function Classic.WeaponSkills(skills, level, used)
    local list = {}
    if not Number(level) then return list end
    for _, skill in ipairs(skills or {}) do
        if not skill.header and not skill.abandonable and Number(skill.rank) and skill.max == level * 5
            and used[skill.name] and skill.rank <= skill.max - 25 then
            list[#list + 1] = {name = skill.name, rank = skill.rank, max = skill.max}
        end
    end
    return list
end
-- Mail: the smallest days left of mail with items or money (nil without).
function Classic.MailExpiry(headers)
    local least
    for _, mail in ipairs(headers or {}) do
        if (mail.items or mail.money) and Number(mail.days) and (not least or mail.days < least) then least = mail.days end
    end
    return least
end

---------------------------------------------------------------------------------------
-- Merchant comfort: grey items to sell (at most 12, the buyback limit) and their value.
local Vendor = {LIMIT = 12}
addon.Vendor = Vendor
function Vendor.Greys(items)
    local list, total = {}, 0
    for _, item in ipairs(items or {}) do
        if item.quality == 0 and Number(item.price) and item.price > 0 and not item.locked then
            list[#list + 1] = item
            total = total + item.price * (item.count or 1)
            if #list >= Vendor.LIMIT then break end
        end
    end
    return list, total
end

-- Reward without an upgrade: the most valuable choice (auction price if known, else vendor).
-- choices = {{index, name, vendor, auction}}. Returns the choice and its value.
function Vendor.BestValue(choices)
    local best, value
    for _, choice in ipairs(choices or {}) do
        local worth = (Number(choice.auction) and choice.auction > 0 and choice.auction) or (Number(choice.vendor) and choice.vendor) or 0
        if worth > 0 and (not value or worth > value) then best, value = choice, worth end
    end
    return best, value
end

---------------------------------------------------------------------------------------
-- Quest window summary: "~1200 XP · ~6 min (your pace) · Kill 8 wolves".
local Summary = {OBJECTIVE = 60}
addon.QuestSummary = Summary
function Summary.Line(input)
    local L, parts = addon.L, {}
    if Number(input.xp) and input.xp > 0 then parts[#parts + 1] = L.SummaryXP:format(input.xp) end
    if Number(input.minutes) and input.minutes > 0 then parts[#parts + 1] = L.SummaryMinutes:format(math.max(1, math.floor(input.minutes + .5))) end
    if Number(input.level) and Number(input.player) and input.level - input.player >= 3 then parts[#parts + 1] = L.SummaryHigh:format(input.level) end
    if Number(input.sameZone) and input.sameZone > 0 then parts[#parts + 1] = L.SummaryNear:format(input.sameZone) end
    local objective = type(input.objective) == "string" and input.objective:gsub("%s+", " ") or ""
    if #objective > Summary.OBJECTIVE then objective = objective:sub(1, Summary.OBJECTIVE - 3) .. "..." end
    if objective ~= "" then parts[#parts + 1] = objective end
    return #parts > 0 and table.concat(parts, " · ") or nil
end

---------------------------------------------------------------------------------------
-- At the level cap: gold and reputation per hour.
local Endgame = {}
addon.Endgame = Endgame
-- store = {seconds, money, reps = {[faction] = gained}}.
function Endgame.Add(store, seconds, money, reps)
    if type(store) ~= "table" then return end
    store.seconds = (store.seconds or 0) + (Number(seconds) and seconds or 0)
    store.money = (store.money or 0) + (Number(money) and money > 0 and money or 0)
    store.reps = type(store.reps) == "table" and store.reps or {}
    for name, gained in pairs(reps or {}) do
        if Number(gained) and gained > 0 then store.reps[name] = (store.reps[name] or 0) + gained end
    end
end
function Endgame.Describe(store)
    local L = addon.L
    if type(store) ~= "table" or (store.seconds or 0) < 300 then return nil end
    local hours = store.seconds / 3600
    local parts = {L.EndgameGold:format(addon.TrainerCosts.Money(math.floor((store.money or 0) / hours)))}
    local top, gained
    for name, value in pairs(store.reps or {}) do if not gained or value > gained then top, gained = name, value end end
    if top then parts[#parts + 1] = L.EndgameRep:format(top, math.floor(gained / hours + .5)) end
    return table.concat(parts, " · ")
end
-- Reputation gains between two snapshots {[name] = value}.
function Endgame.RepDelta(before, after)
    local delta = {}
    for name, value in pairs(after or {}) do
        local old = before and before[name]
        if Number(old) and Number(value) and value > old then delta[name] = value - old end
    end
    return delta
end

---------------------------------------------------------------------------------------
-- Attunements and keys: the final quest per faction; the chain is read from Questie.
local Attune = {LIST = {
    {key = "mc", final = {Alliance = 7848, Horde = 7848}},
    {key = "onyxia", final = {Alliance = 6502, Horde = 6602}},
    {key = "bwl", final = {Alliance = 7761, Horde = 7761}},
    {key = "ubrs", final = {Alliance = 4743, Horde = 4743}},
    {key = "scholo", final = {Alliance = 5505, Horde = 5511}},
}, DEPTH = 25}
addon.Attunements = Attune

-- The chain up to `final` over pre-quests: ids in order (first step first).
-- pre(id) -> list of pre-quest ids (or nil).
function Attune.Chain(final, pre)
    local chain, seen = {}, {}
    local function Walk(id, depth)
        if seen[id] or depth > Attune.DEPTH then return end
        seen[id] = true
        for _, before in ipairs(pre(id) or {}) do Walk(before, depth + 1) end
        chain[#chain + 1] = id
    end
    Walk(final, 0)
    return chain
end
-- {done, total, next} where next is the first step not done.
function Attune.Progress(chain, done)
    local count, nextID = 0, nil
    for _, id in ipairs(chain) do
        if done(id) then count = count + 1 elseif not nextID then nextID = id end
    end
    return {done = count, total = #chain, next = nextID}
end
-- Where a quest giver stands: the first valid spawn as {mapID, x, y} (x/y 0..1).
-- spawns = Questie's {[areaID] = {{x, y}, ...}} (0..100); uiMap(areaID) -> map id or nil;
-- entrance(areaID) -> {mapID, x, y} for givers inside a dungeon (optional).
function Attune.GiverPoint(spawns, uiMap, entrance)
    if type(spawns) ~= "table" then return nil end
    local areas = {}
    for area in pairs(spawns) do if Number(area) then areas[#areas + 1] = area end end
    table.sort(areas)
    for _, area in ipairs(areas) do
        local mapID = uiMap(area)
        for _, point in ipairs(type(spawns[area]) == "table" and spawns[area] or {}) do
            local x, y = type(point) == "table" and point[1], type(point) == "table" and point[2]
            if mapID and Number(x) and Number(y) and x > 0 and y > 0 and x <= 100 and y <= 100 then return {mapID = mapID, x = x / 100, y = y / 100} end
        end
        local door = not mapID and entrance and entrance(area)
        if type(door) == "table" and door.mapID then return {mapID = door.mapID, x = door.x, y = door.y, dungeon = true} end
    end
    return nil
end
