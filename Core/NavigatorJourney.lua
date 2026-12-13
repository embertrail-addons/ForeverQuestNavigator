local _, addon = ...
local L = addon.L
-- Levelling as a journey in the running addon (logic in Core/Journey.lua): split times and
-- the level card, your safe level range from your own fights, walking paths and the
-- ghost's path, the end of the evening at an inn with rested XP, a good moment for a break,
-- trainer costs, the riding savings plan, route codes, the week's trend and a tip of the day.
-- Installed by Core/Bootstrap.lua with the shared state S and functions F.
addon.NavigatorJourney = {}

function addon.NavigatorJourney.Install(S, F)
    local state = {samples = {}, breaks = {}, told = {}}
    local function Now() return F.SessionTime() end
    local function Clock() return GetServerTime and GetServerTime() or nil end
    local function Character()
        local character = ForeverQuestNavigatorCharacterDB
        if type(character) ~= "table" then return nil end
        for _, key in ipairs({"safety", "trainerCosts", "moneyLevel", "levelDeaths", "weeks", "restSpots"}) do
            if type(character[key]) ~= "table" then character[key] = {} end
        end
        return character
    end
    local function Account(key)
        local db = ForeverQuestNavigatorDB
        if type(db) ~= "table" then return nil end
        if type(db[key]) ~= "table" then db[key] = {} end
        return db[key]
    end
    local function Me()
        local name = UnitName and UnitName("player") or "?"
        local realm = GetRealmName and GetRealmName() or ""
        return {key = name .. "-" .. realm, name = name, faction = UnitFactionGroup and UnitFactionGroup("player")}
    end
    local function PlayerPoint()
        local mapID = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
        local own = mapID and addon.Client.MapPosition(mapID)
        return own and {mapID = mapID, x = own.x, y = own.y} or nil
    end
    local function Distance(a, b)
        local metric = a and addon.QuestLocation.GetDistanceMetric(C_Map, a)
        if not metric then return nil end
        return metric({mapID = a.mapID, x = a.x, y = a.y}, {mapID = a.mapID, x = b.x, y = b.y})
    end
    local function Money() return GetMoney and addon.Client.Number(GetMoney()) or nil end
    local Money_ = addon.TrainerCosts.Money

    ---------------------------------------------------------------------------------------
    -- Split times, the level card and the photo.
    function F.SplitText()
        if S.settings.splits == false then return nil end
        local character = ForeverQuestNavigatorCharacterDB
        local log = type(character) == "table" and character.levelLog
        if type(log) ~= "table" then return nil end
        return addon.Splits.Live(Account("levelSplits"), addon.Client.Level(), log.seconds)
    end
    function F.SplitShort()
        if S.settings.splits == false then return nil end
        local character = ForeverQuestNavigatorCharacterDB
        local log = type(character) == "table" and character.levelLog
        local store, level = Account("levelSplits"), addon.Client.Level()
        local best = store and level and type(store[level]) == "table" and store[level]
        if not (best and type(log) == "table" and addon.Client.Number(log.seconds)) then return nil end
        return L.SplitShort:format(addon.Splits.Clock(log.seconds), addon.Splits.Clock(best.seconds))
    end
    local function PerLevel(store, level)
        local total, count = 0, 0
        for old = level - 5, level - 1 do
            if addon.Client.Number(store[old]) then total, count = total + store[old], count + 1 end
        end
        return count > 0 and total / count or nil
    end
    -- From Core/Bootstrap.lua after the level log recorded the finished level.
    function F.JourneyLevelUp(level, entry)
        local character = Character()
        if not (character and type(level) == "number") then return end
        local finished = level - 1
        local seconds = entry and entry.seconds
        local split
        if S.settings.splits ~= false and type(seconds) == "number" and seconds > 0 then
            local previous, best = addon.Splits.Record(Account("levelSplits"), finished, seconds, Me().name)
            split = addon.Splits.Result(seconds, previous, best)
        end
        if S.settings.levelCard ~= false and type(seconds) == "number" and seconds > 0 then
            local pace = character.xpPace and character.xpPace.levels and character.xpPace.levels[finished]
            local text = addon.Splits.Card({level = level, seconds = seconds, split = split, quests = pace and pace.turnIns,
                deaths = character.levelDeaths[finished] or 0, perHour = pace and pace.all > 0 and pace.all / seconds * 3600 or nil,
                zone = entry.zone})
            -- Trainer: what the new ranks cost and whether your money is enough.
            local cost = character.trainerCosts[level]
            local money = Money()
            if cost and money then
                text = text .. "\n" .. (money >= cost and L.CardTrainer:format(Money_(cost)) or L.CardTrainerShort:format(Money_(cost), Money_(cost - money)))
            end
            addon.Hint("levelCard", text, "success")
        end
        if S.settings.levelPhoto == true and Screenshot and C_Timer and C_Timer.After then
            C_Timer.After(1.5, function() pcall(Screenshot) end)
        end
        if level % 5 == 0 then
            local line = F.MountLine and F.MountLine()
            if line then addon.Hint("mountPlan", line) end
        end
    end
    function F.ShowSplits()
        local character = ForeverQuestNavigatorCharacterDB
        local mine = {}
        for _, entry in ipairs(type(character) == "table" and type(character.levelLog) == "table" and character.levelLog.entries or {}) do
            if entry.level and entry.seconds and entry.seconds > 0 and not mine[entry.level] then mine[entry.level] = entry.seconds end
        end
        return addon.ShowReport("splits", L.SplitsTitle, function()
            local store = Account("levelSplits")
            local blocks = {{kind = "text", text = L.SplitsHint, muted = true}}
            local live = F.SplitText()
            if live then blocks[#blocks + 1] = {kind = "text", text = live} end
            local levels = {}
            for level, best in pairs(type(store) == "table" and store or {}) do
                if type(level) == "number" and type(best) == "table" and type(best.seconds) == "number" then levels[#levels + 1] = level end
            end
            table.sort(levels, function(a, b) return a > b end)
            if #levels > 0 then blocks[#blocks + 1] = {kind = "section", text = L.SplitsBest, count = #levels} end
            local slowest = 0
            for _, level in ipairs(levels) do slowest = math.max(slowest, store[level].seconds, mine[level] or 0) end
            for _, level in ipairs(levels) do
                local best, own = store[level], mine[level]
                local chip, role
                if own then
                    local gap = own - best.seconds
                    chip = gap <= 0 and L.SplitsYours or ("+" .. addon.Splits.Clock(gap))
                    role = gap <= 0 and "success" or "muted"
                end
                blocks[#blocks + 1] = {kind = "row", title = L.SplitsLevel:format(level),
                    detail = L.SplitsBy:format(addon.Splits.Clock(best.seconds), best.name or "?"), chip = chip, chipRole = role,
                    fraction = slowest > 0 and (own or best.seconds) / slowest or nil,
                    tooltip = own and L.SplitPageMine:format(addon.Splits.Clock(own)) or nil}
            end
            if #levels == 0 and not live then blocks[#blocks + 1] = {kind = "text", text = L.SplitsEmpty} end
            return {blocks = blocks, live = true}
        end)
    end

    ---------------------------------------------------------------------------------------
    -- Fights: your safe level range.
    local function StartFight()
        if state.fight and state.fight.difference then return end
        state.fight = state.fight or {}
        local target, level = addon.Client.Value(UnitLevel, "target"), addon.Client.Level()
        if addon.Client.Flag(UnitCanAttack, "player", "target") ~= true or not (target and level) then return end
        state.fight.difference = target < 0 and addon.Safety.RANGE or target - level
    end
    local function EndFight(died)
        local fight = state.fight
        state.fight = nil
        local character = Character()
        if fight and fight.difference and character and S.settings.safeLevels ~= false then
            addon.Safety.Add(character.safety, fight.difference, died)
        end
    end
    function F.SafeWindow()
        if S.settings.safeLevels == false then return nil end
        local character = ForeverQuestNavigatorCharacterDB
        return type(character) == "table" and addon.Safety.Window(character.safety) or nil
    end

    ---------------------------------------------------------------------------------------
    -- Walking paths, the ghost's path, and an arrow that leads nowhere.
    local function Learn(point)
        if not point or (S.flight and S.flight.active) or not ((addon.Client.Speed() or 0) > 0) then return end
        if S.settings.learnPaths ~= false then
            local paths = Account("paths")
            if paths then
                paths[point.mapID] = type(paths[point.mapID]) == "table" and paths[point.mapID] or {}
                addon.Paths.Learn(paths[point.mapID], point)
            end
        end
        local ghosts, me = Account("ghostPaths"), Me()
        if ghosts then
            local record = type(ghosts[me.key]) == "table" and ghosts[me.key] or {maps = {}}
            ghosts[me.key], record.name, record.faction = record, me.name, me.faction
            record.maps = type(record.maps) == "table" and record.maps or {}
            record.maps[point.mapID] = type(record.maps[point.mapID]) == "table" and record.maps[point.mapID] or {}
            addon.GhostPath.Add(record.maps[point.mapID], point)
        end
    end
    addon.CanvasMarkers.GhostPath = function(mapID)
        if S.settings.ghostPath == false then return nil end
        return addon.GhostPath.Pick(Account("ghostPaths"), Me(), mapID)
    end
    local function PathLine(active, now)
        if S.settings.learnPaths == false or not active or active.readyToTurnIn then return nil end
        local measured = S.questMeasurements and S.questMeasurements[active.id]
        local target = measured and measured.marker
        local player = PlayerPoint()
        if not (target and player and target.mapID == player.mapID and addon.Client.Number(measured.yards)) then return nil end
        local samples = state.samples
        local last = samples[#samples]
        if not last or now - last.at >= 1 then samples[#samples + 1] = {at = now, yards = measured.yards, moving = (addon.Client.Speed() or 0) > 0} end
        while #samples > 12 do table.remove(samples, 1) end
        local stuck = addon.Paths.Stuck(samples, now)
        local key = active.id .. ":" .. math.floor(now / 10)
        if state.routeKey ~= key then
            state.routeKey = key
            local paths = Account("paths")
            local route = paths and addon.Paths.Route(paths[player.mapID], player, target)
            state.route = route and addon.Paths.Length(route, function(a, b) return Distance({mapID = player.mapID, x = a.x, y = a.y}, b) end)
        end
        local length = state.route
        if stuck then return length and L.PathStuckKnown:format(math.floor(length + .5)) or L.PathStuck end
        if length and measured.yards >= addon.Paths.MIN_YARDS and length > measured.yards * addon.Paths.DETOUR then
            return L.PathLonger:format(math.floor(length + .5), math.floor(measured.yards + .5))
        end
        return nil
    end

    ---------------------------------------------------------------------------------------
    -- The end of the evening: /fqn until 30 ends at an inn.
    local function NearestInn()
        local character, player = Character(), PlayerPoint()
        if not (character and player) then return nil end
        local spots = {}
        for _, spot in ipairs(character.restSpots) do if spot.mapID == player.mapID then spots[#spots + 1] = spot end end
        local spot, yards = addon.RestSpots.Nearest(spots, player, Distance)
        return spot, yards and math.max(1, math.ceil(yards / 7 / 60))
    end
    local function EveningLine()
        local budget = S.insights.timeBudget
        if not (state.evening and budget and budget.untilTime) then return nil end
        local spot, minutes = NearestInn()
        if not spot then return nil end
        local left = (budget.untilTime - Now()) / 60
        if addon.RestSpots.Evening(left, minutes) == "go" then
            if not state.told.evening then
                state.told.evening = true
                local detour = addon.TemporaryDetour.New(spot.mapID, spot.x, spot.y, spot.name or L.EveningInn)
                if detour then S.temporaryDetour, S.detourMeasurement = detour, nil if F.ScheduleRefresh then F.ScheduleRefresh() end end
            end
            return L.EveningGo:format(spot.name or L.EveningInn, minutes)
        end
        return nil
    end
    function F.Evening(text)
        local minutes = tonumber((text or ""):match("(%d+)"))
        if not minutes then print("FQN | " .. L.EveningUsage) return end
        if not F.StartTimeBudget(minutes) then return end
        state.evening, state.told.evening = true, nil
        local spot, travel = NearestInn()
        print("FQN | " .. (spot and L.EveningPlan:format(minutes, spot.name or L.EveningInn, travel) or L.EveningPlanNoInn:format(minutes)))
    end
    local function RestedLine()
        local maximum = addon.Client.XPMax()
        if not (IsResting and IsResting() and maximum) then return nil end
        return L.RestedForecast:format(addon.Rested.Bubbles(maximum, addon.Client.Rested(), 12, true) or 0)
    end
    local function Resting()
        if not (IsResting and IsResting()) then return end
        local character, player = Character(), PlayerPoint()
        if character and player then
            local name = (GetSubZoneText and GetSubZoneText() ~= "" and GetSubZoneText()) or (GetRealZoneText and GetRealZoneText()) or nil
            addon.RestSpots.Add(character.restSpots, {mapID = player.mapID, x = player.x, y = player.y, name = name})
        end
        if state.evening and S.insights.timeBudget then
            state.evening = nil
            local line = RestedLine()
            if line then addon.Hint("breakHint", L.EveningDone .. " " .. line, "success") end
        end
    end

    ---------------------------------------------------------------------------------------
    -- Trainer costs and the riding savings plan.
    local function LearnTrainer()
        if (IsTradeskillTrainer and IsTradeskillTrainer()) or not (GetNumTrainerServices and GetTrainerServiceInfo) then return end
        local character = Character()
        if not character then return end
        local services = {}
        for index = 1, GetNumTrainerServices() or 0 do
            local _, _, category = GetTrainerServiceInfo(index)
            services[#services + 1] = {category = category, cost = GetTrainerServiceCost and GetTrainerServiceCost(index),
                level = GetTrainerServiceLevelReq and GetTrainerServiceLevelReq(index)}
        end
        addon.TrainerCosts.Learn(character.trainerCosts, services)
    end
    local function BagValue()
        local container = C_Container or {}
        local slots = container.GetContainerNumSlots or GetContainerNumSlots
        if not (slots and GetItemInfo) then return 0 end
        local total = 0
        for bag = 0, 4 do
            for slot = 1, slots(bag) or 0 do
                local link, count
                if container.GetContainerItemInfo then
                    local info = container.GetContainerItemInfo(bag, slot)
                    link, count = info and info.hyperlink, info and info.stackCount
                elseif GetContainerItemLink then link, count = GetContainerItemLink(bag, slot), 1 end
                local price = link and select(11, GetItemInfo(link))
                if type(price) == "number" then total = total + price * (count or 1) end
            end
        end
        return total
    end
    function F.MountLine()
        local character = Character()
        if S.settings.mountPlan == false or not character then return nil end
        local level = addon.Client.Level()
        local plan = addon.MountPlan.Plan({money = Money(), bags = BagValue(), level = level,
            price = character.mountPrice and character.mountPrice * 10000, perLevel = level and PerLevel(character.moneyLevel, level)})
        return addon.MountPlan.Describe(plan)
    end
    function F.TrainerLine()
        local character, level = Character(), addon.Client.Level()
        if not (character and level) then return nil end
        local next, cost = addon.TrainerCosts.Next(character.trainerCosts, level + 1)
        return next and L.TrainerNext:format(next, Money_(cost)) or nil
    end
    function F.MountPrice(text)
        local character = Character()
        local value = tonumber((text or ""):match("(%d+)"))
        if not (character and value) then print("FQN | " .. L.MountUsage) return end
        character.mountPrice = value
        print("FQN | " .. (F.MountLine() or L.MountReady))
    end
    local function MoneyChanged()
        local money, character, level = Money(), Character(), addon.Client.Level()
        if money and state.money and character and level and money > state.money then
            character.moneyLevel[level] = (character.moneyLevel[level] or 0) + money - state.money
            for old in pairs(character.moneyLevel) do if type(old) == "number" and old < level - 8 then character.moneyLevel[old] = nil end end
        end
        state.money = money
    end

    ---------------------------------------------------------------------------------------
    -- Route code.
    function F.RouteCode(text)
        local code = (text or ""):match("(FQN1:R:[%d%.]+)")
        if not code then
            local ids = {}
            for _, quest in ipairs(S.navigationSnapshot and S.navigationSnapshot.ranked or {}) do ids[#ids + 1] = quest.id end
            addon.ShowTextWindow("routeCode", addon.RouteCode.Export(ids), L.RouteCodeTitle, L.RouteCodeHint)
            return
        end
        local have = {}
        for _, quest in ipairs(S.eligibleQuests or {}) do have[quest.id] = true end
        local ids, missing = addon.RouteCode.Import(code, have)
        if not ids or #ids == 0 then print("FQN | " .. L.RouteCodeNone) return end
        S.timelineOrder = ids
        if F.ScheduleRefresh then F.ScheduleRefresh() end
        print("FQN | " .. L.RouteCodeLoaded:format(#ids, missing))
    end

    ---------------------------------------------------------------------------------------
    -- The week's trend and the tip of the day.
    local function Week()
        local character, clock = Character(), Clock()
        return character and clock and character.weeks, addon.Trend.Week(clock)
    end
    local function CollectWeek()
        local session = S.session
        if not (session and session.data and session.Summary) then return end
        local summary = session:Summary(Now())
        local use = session.data.timeUse or {}
        local snapshot = {session = session, xp = summary.xp or 0, quests = summary.quests or 0, deaths = session.data.deaths or 0}
        for _, kind in ipairs(addon.Trend.KINDS) do snapshot[kind] = use[kind] or 0 end
        local last = state.week
        state.week = snapshot
        if not last or last.session ~= session then return end
        local delta, seconds = {}, 0
        for key, value in pairs(snapshot) do
            if key ~= "session" and value > (last[key] or 0) then delta[key] = value - last[key] end
        end
        for _, kind in ipairs(addon.Trend.KINDS) do seconds = seconds + (delta[kind] or 0) end
        delta.seconds = seconds
        local store, week = Week()
        if store and week and next(delta) then addon.Trend.Add(store, week, delta) end
    end
    function F.TrendLine()
        local store, week = Week()
        return store and addon.Trend.Describe(addon.Trend.Compare(store, week)) or nil
    end
    local function DailyTip(now)
        if S.settings.dailyTip == false or now < 120 then return end
        local character, clock = Character(), Clock()
        if not (character and clock) then return end
        local day = addon.Milestones.Day(clock)
        if character.tipDay == day then return end
        local store, week = Week()
        local entry = store and ((store[week] and (store[week].seconds or 0) >= 1800 and store[week]) or store[week - 1])
        local kind, a, b = addon.Trend.Tip(entry, F.SafeWindow())
        if not kind then return end
        character.tipDay = day
        addon.Hint("dailyTip", L["Tip_" .. kind]:format(a, b))
    end
    function F.ShowTrend()
        return addon.ShowReport("trend", L.TrendTitle, function()
            local store, week = Week()
            local result = store and addon.Trend.Compare(store, week)
            local blocks = {}
            if result then
                blocks[#blocks + 1] = {kind = "tiles", tiles = {
                    {L.TrendTileRate, result.rate and tostring(math.floor(result.rate + .5)) or "–"},
                    {L.TrendTileChange, result.change and ((result.change >= 0 and "+" or "") .. result.change .. " %") or "–"},
                    {L.TrendTileTown, result.town and (math.floor(result.town * 100 + .5) .. " %") or "–"},
                    {L.TrendTileSink, result.sink and (L["TimeUse_" .. result.sink] or result.sink) or "–"}}}
            end
            blocks[#blocks + 1] = {kind = "text", text = F.TrendLine() or L.TrendNone}
            local kind, a, b = addon.Trend.Tip(store and store[week], F.SafeWindow())
            if kind then
                blocks[#blocks + 1] = {kind = "section", text = L.TrendTip}
                blocks[#blocks + 1] = {kind = "text", text = L["Tip_" .. kind]:format(a, b)}
            end
            return {blocks = blocks, actions = {{label = L.HubWeek, run = function() if F.ShowWeek then F.ShowWeek() end end}}}
        end)
    end

    -- Extra lines for /fqn pace.
    function F.JourneyLines()
        local lines = {}
        for _, line in ipairs({F.SplitText() or false, addon.Safety.Describe(F.SafeWindow()) or false, F.TrainerLine() or false,
            F.MountLine() or false, RestedLine() or false, F.TrendLine() or false}) do
            if line then lines[#lines + 1] = line end
        end
        return lines
    end

    ---------------------------------------------------------------------------------------
    -- Status line (the evening first, then the way).
    function F.JourneyStatus(active)
        return EveningLine() or PathLine(active, Now())
    end

    -- Tick (from F.CalmTick, once a second).
    function F.JourneyTick()
        local now = Now()
        if state.fight and not state.fight.difference and InCombatLockdown and InCombatLockdown() then StartFight() end
        if state.slowAt and now - state.slowAt < 2 then return end
        state.slowAt = now
        Learn(PlayerPoint())
        local afk = UnitIsAFK and UnitIsAFK("player")
        local clock = Clock()
        if not afk and clock then state.due = addon.Break.Update(state.breaks, clock) end
        if not state.weekAt or now - state.weekAt >= 30 then state.weekAt = now CollectWeek() end
        DailyTip(now)
    end
    local function TurnedIn()
        if S.settings.breakHint == false or not state.due then return end
        local minutes = math.floor((state.breaks.last - state.breaks.since) / 60)
        state.breaks.since, state.due = state.breaks.last, false
        addon.Hint("breakHint", L.BreakNow:format(addon.LevelLog.Duration(minutes * 60)))
    end

    function F.JourneyFrame() return state.events end
    function F.StartJourney()
        state.money = Money()
        local events = not state.events and CreateFrame and CreateFrame("Frame")
        state.events = state.events or events
        if not (events and events.RegisterEvent) then return end
        for _, event in ipairs({"PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "PLAYER_DEAD", "PLAYER_TARGET_CHANGED",
            "TRAINER_SHOW", "PLAYER_MONEY", "PLAYER_UPDATE_RESTING", "QUEST_TURNED_IN"}) do
            -- An event this client does not know must not stop the start (it raises an error).
            pcall(events.RegisterEvent, events, event)
        end
        events:SetScript("OnEvent", addon.ErrorLog.Wrap("journey", function(_, event)
            if event == "PLAYER_REGEN_DISABLED" then state.fight = nil StartFight()
            elseif event == "PLAYER_TARGET_CHANGED" and state.fight then StartFight()
            elseif event == "PLAYER_REGEN_ENABLED" then EndFight(false)
            elseif event == "PLAYER_DEAD" then
                EndFight(true)
                local character, level = Character(), addon.Client.Level()
                if character and level then character.levelDeaths[level] = (character.levelDeaths[level] or 0) + 1 end
            elseif event == "TRAINER_SHOW" then LearnTrainer()
            elseif event == "PLAYER_MONEY" then MoneyChanged()
            elseif event == "PLAYER_UPDATE_RESTING" then Resting()
            elseif event == "QUEST_TURNED_IN" then TurnedIn() end
        end))
    end
end
