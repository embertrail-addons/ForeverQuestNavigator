local _, addon = ...
-- Helpers of 0.9.0 (pure, no game calls): the hint budget, quest bundles, the return
-- planner, the bag forecast, what group mates still need, the progress ring, the news tour
-- and the list of extras that are switched on.

---------------------------------------------------------------------------------------------
-- Hint budget: unasked hints and questions never come in combat or at a turn-in and at most
-- one every GAP seconds; the rest waits (up to MAX, dropped after STALE seconds).
local Budget = {GAP = 90, STALE = 300, MAX = 3}
addon.HintBudget = Budget
function Budget.New() return {queue = {}} end
-- ctx = {muted, busy, urgent}. Returns "show", "queue" or "drop".
function Budget.Decide(state, now, ctx)
    ctx = ctx or {}
    if ctx.muted then return "drop" end
    if ctx.busy then return "queue" end
    if ctx.urgent or not state.last or now - state.last >= Budget.GAP then state.last = now return "show" end
    return "queue"
end
-- Remembers a hint for later; the same key replaces its older entry.
function Budget.Queue(state, key, now, show)
    for _, item in ipairs(state.queue) do
        if item.key == key then item.at, item.show = now, show return end
    end
    state.queue[#state.queue + 1] = {key = key, at = now, show = show}
    while #state.queue > Budget.MAX do table.remove(state.queue, 1) end
end
-- The next waiting hint that may be shown now, or nil. muted(key) drops entries.
function Budget.Next(state, now, busy, muted)
    while state.queue[1] and (now - state.queue[1].at > Budget.STALE or (muted and muted(state.queue[1].key))) do
        table.remove(state.queue, 1)
    end
    if busy or not state.queue[1] or (state.last and now - state.last < Budget.GAP) then return nil end
    state.last = now
    return table.remove(state.queue, 1)
end

---------------------------------------------------------------------------------------------
-- Quest bundles: open quests whose current target lies within RADIUS yards of the shown
-- quest's target form one stop ("Camp: 3 quests, 14 left").
local Bundles = {RADIUS = 120, MIN = 2}
addon.Bundles = Bundles
-- quests = {{id, title, readyToTurnIn}}, points[id] = {mapID, x, y}, distance(a, b) -> yards.
-- Returns the quests of the bundle (the shown one first) or nil.
function Bundles.Around(activeID, quests, points, distance)
    local center = points[activeID]
    if not center then return nil end
    local members, first = {}, nil
    for _, quest in ipairs(quests or {}) do
        local point = points[quest.id]
        if point and not quest.readyToTurnIn and point.mapID == center.mapID then
            local yards = quest.id == activeID and 0 or distance(center, point)
            if type(yards) == "number" and yards <= Bundles.RADIUS then
                if quest.id == activeID then first = quest else members[#members + 1] = quest end
            end
        end
    end
    if not first then return nil end
    table.insert(members, 1, first)
    if #members < Bundles.MIN then return nil end
    return members
end
-- Open units of objectives: goals = list of {numFulfilled, numRequired, finished}.
function Bundles.Left(goals)
    local left = 0
    for _, goal in ipairs(goals or {}) do
        local need, have = tonumber(goal.numRequired), tonumber(goal.numFulfilled)
        if not goal.finished then left = left + ((need and have and need > have) and (need - have) or 1) end
    end
    return left
end

---------------------------------------------------------------------------------------------
-- Return planner: with at least MIN_READY quests to turn in, when to head back.
local Return = {MIN_READY = 3, NEAR = 250}
addon.ReturnPlan = Return
-- input = {ready, hearth (seconds until the hearthstone is ready, 0 = ready, nil = none),
-- open = {{title, yards}}}. Returns {kind = "first"|"wait"|"now", ready, near, minutes} or nil.
function Return.Plan(input)
    input = input or {}
    local ready = tonumber(input.ready) or 0
    if ready < Return.MIN_READY then return nil end
    local near = {}
    for _, quest in ipairs(input.open or {}) do
        if type(quest.yards) == "number" and quest.yards <= Return.NEAR then near[#near + 1] = quest end
    end
    table.sort(near, function(a, b) return a.yards < b.yards end)
    if #near > 0 then return {kind = "first", ready = ready, near = near} end
    if type(input.hearth) == "number" and input.hearth > 0 then
        return {kind = "wait", ready = ready, minutes = math.max(1, math.ceil(input.hearth / 60))}
    end
    return {kind = "now", ready = ready, hearth = input.hearth ~= nil}
end

---------------------------------------------------------------------------------------------
-- Bag forecast: slots filled per minute of questing (time at rest does not count, selling
-- resets nothing but is not counted as use).
local Bags = {MIN_MINUTES = 10, KEEP = 120, WARN = 30}
addon.BagForecast = Bags
-- state = {used, minutes, free, at}; free = free slots now; resting = in a city or inn.
function Bags.Add(state, free, now, resting)
    if type(free) ~= "number" or type(now) ~= "number" then return end
    if state.free and state.at and not resting then
        local minutes = (now - state.at) / 60
        if minutes > 0 and minutes < 10 then
            state.minutes = (state.minutes or 0) + minutes
            if free < state.free then state.used = (state.used or 0) + (state.free - free) end
            -- Keep the last two hours of questing.
            if state.minutes > Bags.KEEP then
                local scale = Bags.KEEP / state.minutes
                state.minutes, state.used = Bags.KEEP, (state.used or 0) * scale
            end
        end
    end
    state.free, state.at = free, now
end
-- Minutes of questing until the bags are full, or nil while unknown.
function Bags.Minutes(state, free)
    free = free or state.free
    if type(free) ~= "number" or (state.minutes or 0) < Bags.MIN_MINUTES or (state.used or 0) <= 0 then return nil end
    return math.floor(free / (state.used / state.minutes) + .5)
end

---------------------------------------------------------------------------------------------
-- What group mates still need of a quest: "Anna 1/3, Bob 0/3" from the synced peers.
local Need = {}
addon.GroupNeed = Need
function Need.Text(peers, questID)
    local entries = {}
    for name, peer in pairs(peers or {}) do
        for _, quest in ipairs(peer.state and peer.state.quests or {}) do
            if quest.id == questID and quest.total > 0 and quest.done < quest.total then
                entries[#entries + 1] = ("%s %d/%d"):format(name, quest.done, quest.total)
            end
        end
    end
    table.sort(entries)
    return #entries > 0 and table.concat(entries, ", ") or nil
end

---------------------------------------------------------------------------------------------
-- Progress ring around the arrow: SEGMENTS dots, lit by the share of the quest done.
local Ring = {SEGMENTS = 12}
addon.Ring = Ring
-- Share of a quest done from its objectives (0..1), or nil without counters.
function Ring.Fraction(goals)
    local done, total = 0, 0
    for _, goal in ipairs(goals or {}) do
        local need, have = tonumber(goal.numRequired), tonumber(goal.numFulfilled)
        if need and need > 0 then
            total = total + 1
            done = done + (goal.finished and 1 or math.min(1, (have or 0) / need))
        elseif goal.finished ~= nil then
            total, done = total + 1, done + (goal.finished and 1 or 0)
        end
    end
    if total == 0 then return nil end
    return done / total
end
function Ring.Lit(fraction)
    if type(fraction) ~= "number" then return 0 end
    return math.max(0, math.min(Ring.SEGMENTS, math.floor(fraction * Ring.SEGMENTS + .5)))
end
-- Offset of dot index (1 = top, clockwise) on a circle of the given radius.
function Ring.Point(index, radius)
    local angle = (index - 1) / Ring.SEGMENTS * 2 * math.pi
    return math.sin(angle) * radius, math.cos(angle) * radius
end

---------------------------------------------------------------------------------------------
-- News tour: a few cards on the first start of a version, each with "Try it" and "Turn off".
local Tour = {VERSION = "0.11.0", CARDS = {
    {key = "items", setting = "questStartItems"},
    {key = "gathering", setting = "gathering", page = "gathering"},
    {key = "runs", setting = "dungeonRuns", page = "dungeonruns"},
    {key = "gold", setting = "goldRate", page = "today"},
    {key = "reputation", page = "reputation"},
    {key = "vendors", page = "find"},
}}
addon.NewsTour = Tour
-- Only after the introduction (which comes first for new players) and once per version.
function Tour.Due(settings)
    return settings ~= nil and settings.introSeen == true and settings.newsTour ~= false and settings.tourVersion ~= Tour.VERSION
end

---------------------------------------------------------------------------------------------
-- "What is on": switched-on extras of the settings catalog, the new ones first.
local Active = {}
addon.ActiveList = Active
-- Settings added per version (the newest are marked "New").
Active.ADDED = {
    ["0.10.0"] = {"lookahead", "groupMatch", "followLeader", "smartKeyQuests", "focusMode", "splits", "levelCard", "levelPhoto",
        "safeLevels", "learnPaths", "ghostPath", "breakHint", "mountPlan", "dailyTip", "safetyNet", "carefulMode", "preflight",
        "chapters", "records", "guildRace", "ghostGuide", "deathRecap", "classCheck", "mailHint", "autoSellGrey", "autoRepair",
        "rewardValue", "questSummary", "streamerBar", "brokerFeed", "endgame", "wayCommand", "tomtomBridge"},
    ["0.11.0"] = {"questStartItems", "failedQuests", "gathering", "dungeonRuns", "goldRate"},
    ["0.9.0"] = {"hintBudget", "questBundles", "returnPlanner", "departureSupplies", "bagForecast", "groupNeed",
        "navigatorWheel", "hoverDetails", "progressRing", "newsTour", "levelPace", "nextStep"},
    ["0.8.0"] = {"learnedWays", "minimapTrail", "routeDanger", "deathSpots", "flashOnAttack", "cityVisit", "bankItems",
        "paceHints", "altRoute", "chainChapters", "journal", "zoneMastery", "groupReady", "situationStage",
        "microFeedback", "mapPlan", "tooltipHints", "logBadges", "greyItems", "groupPing", "mapClicks", "sessionHeat",
        "resumeHint", "timedQuests", "learnGivers", "dailyChallenge"},
}
-- Never listed: basics that are not "extras" (language, window size, ...).
Active.SKIP = {simpleNavigator = true, showDirectionArrow = true, rememberNavigation = true, showUpdateNotes = true,
    toastNotices = true, allowTrackerResize = true, lockTrackerPosition = true, lockNavigationPosition = true}
-- catalog = {{key, name, kind, category}}, settings; returns {fresh = {...}, on = {...}} of
-- catalog entries that are switched on, each list sorted by name.
function Active.List(catalog, settings, newest)
    local fresh, on, isNew = {}, {}, {}
    for _, key in ipairs(Active.ADDED[newest or Tour.VERSION] or {}) do isNew[key] = true end
    for _, entry in ipairs(catalog or {}) do
        if entry.kind == "boolean" and not Active.SKIP[entry.key] and settings[entry.key] == true then
            if isNew[entry.key] then fresh[#fresh + 1] = entry else on[#on + 1] = entry end
        end
    end
    local function ByName(a, b) return tostring(a.name) < tostring(b.name) end
    table.sort(fresh, ByName) table.sort(on, ByName)
    return {fresh = fresh, on = on}
end

---------------------------------------------------------------------------------------------
-- /fqn check perf: rows = {{name, mean, worst, budget}} in ms (worst -1 = the job failed);
-- memory in KB. Returns the report text.
local Perf = {}
addon.PerfCheck = Perf
function Perf.Describe(rows, memory)
    local L, lines, slow = addon.L, {}, 0
    for _, row in ipairs(rows or {}) do
        local verdict
        if row.worst < 0 then verdict = L.PerfFailed
        elseif row.mean > row.budget then verdict, slow = L.PerfSlow, slow + 1
        else verdict = L.PerfOk end
        lines[#lines + 1] = L.PerfRow:format(row.name, row.mean, math.max(0, row.worst), row.budget, verdict)
    end
    table.insert(lines, 1, slow == 0 and L.PerfAllOk or L.PerfSomeSlow:format(slow))
    if type(memory) == "number" then lines[#lines + 1] = "" lines[#lines + 1] = L.PerfMemory:format(memory / 1024) end
    return table.concat(lines, "\n"), slow
end
