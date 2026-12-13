local _, addon = ...
local L = addon.L
-- The stage of the navigator and the plan around it: situation card, small feedback, zen
-- mode, zone colours, timeline and cockpit, plan on the world map, tooltips and quest log
-- badges, grey items, group pings and waypoints, the session heatmap, "continue tomorrow",
-- what-if, timed and escort quests, quest givers you met and daily challenges.
-- Installed by Core/Bootstrap.lua with the shared state S and functions F.
addon.NavigatorStage = {}

function addon.NavigatorStage.Install(S, F)
    local flight = S.flight
    local state = {told = {}, zen = {}, clocks = {}, progressed = false, sessionTurnIns = 0}
    local Timeline, Timed = addon.Timeline, addon.Timed
    local function Now() return F.SessionTime() end
    local function Clock() return GetServerTime and GetServerTime() or 0 end
    local function Character()
        local character = ForeverQuestNavigatorCharacterDB
        return type(character) == "table" and character or nil
    end
    local function Account(key)
        local db = ForeverQuestNavigatorDB
        if type(db) ~= "table" then return nil end
        if type(db[key]) ~= "table" then db[key] = {} end
        return db[key]
    end
    local function MapID() return C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player") end
    local function MapPoint()
        local mapID = MapID()
        local position = mapID and addon.Client.MapPosition(mapID, "player")
        return position and {mapID = mapID, x = position.x, y = position.y} or nil
    end
    local function ZoneName(mapID)
        local info = mapID and C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(mapID)
        return info and info.name or ""
    end
    local function Objectives(questID)
        local goals = C_QuestLog and C_QuestLog.GetQuestObjectives and C_QuestLog.GetQuestObjectives(questID)
        return type(goals) == "table" and goals or {}
    end
    local function DaySeconds()
        local now = date and date("*t")
        return type(now) == "table" and (now.hour * 3600 + now.min * 60 + now.sec) or 0
    end
    local function Print(text) print("FQN | " .. text) end
    local function Minutes(seconds) return seconds and L.CockpitMinutes:format(math.max(1, math.floor(seconds / 60 + .5))) or "—" end

    ---------------------------------------------------------------------------------------
    -- Timed and escort quests.
    local function TimeLeft(questID)
        if C_QuestLog and C_QuestLog.GetTimeAllowed then
            local ok, total, elapsed = pcall(C_QuestLog.GetTimeAllowed, questID)
            if ok and addon.Client.Number(total) and addon.Client.Number(elapsed) and total > 0 then return math.max(0, total - elapsed) end
        end
        if GetQuestTimers and GetQuestIndexForTimer and GetQuestLogTitle then
            local timers = {GetQuestTimers()}
            for index, seconds in ipairs(timers) do
                local logIndex = GetQuestIndexForTimer(index)
                local id = logIndex and select(8, GetQuestLogTitle(logIndex))
                if id == questID then return tonumber(seconds) end
            end
        end
        return nil
    end
    local function CheckEscort(active)
        if not active or state.told["escort:" .. active.id] or S.settings.timedQuests == false then return end
        local texts = {active.title}
        for _, goal in ipairs(Objectives(active.id)) do texts[#texts + 1] = goal.text end
        local words = {}
        for word in L.EscortWords:gmatch("[^,]+") do words[#words + 1] = word end
        state.told["escort:" .. active.id] = true
        if Timed.Escort(texts, words) then addon.Hint("timedQuests", L.EscortHint:format(active.title or "")) end
    end

    ---------------------------------------------------------------------------------------
    -- Stage: the card above the navigator, feedback and zen mode.
    -- Stage of the shown quest for the navigator: a phase symbol at the title, a chip word
    -- (the person at a turn-in, a countdown), the clock time next to the distance and, in a
    -- capital, a status line with the errands.
    local ICONS = {travel = "Interface\\Icons\\Ability_Rogue_Sprint", work = "Interface\\Icons\\Ability_DualWield",
        turnIn = "Interface\\GossipFrame\\ActiveQuestIcon", city = "Interface\\Icons\\INV_Misc_Bag_10",
        timer = "Interface\\Icons\\INV_Misc_PocketWatch_01"}
    local function StageModel(active, info)
        local mapID = MapID()
        local zone = mapID and F.ZoneOf and F.ZoneOf(mapID)
        local facts = zone and F.ZoneFactsOf and F.ZoneFactsOf(zone)
        local errands, ErrandText = {}, nil
        if facts and facts.city and F.ChronicleErrands then errands, ErrandText = F.ChronicleErrands(zone) end
        local phase = addon.Stage.Phase({flying = flight.active, city = facts and facts.city, errands = #errands,
            readyToTurnIn = active.readyToTurnIn, arrived = info.arrived, working = info.working})
        if phase == "flight" then return nil end
        local model = {phase = phase, icon = ICONS[phase]}
        if phase == "city" then
            local names = {}
            for index = 1, math.min(3, #errands) do names[index] = ErrandText(errands[index]) end
            model.line = L.StageCityLine:format(#errands, table.concat(names, ", "))
        elseif phase == "turnIn" then
            local destination = F.GetQuestDestination and F.GetQuestDestination(active.id)
            local name = destination and (destination.turnInName or destination.name)
            -- The person gets a line of its own under the title; the chip keeps "Turn in".
            if name then model.person = L.StageTurnInAt:format(name) end
        elseif phase == "travel" and info.yards then
            model.clock = addon.MapPlan.Clock(DaySeconds(), info.yards / Timeline.SPEED)
        end
        local left = S.settings.timedQuests ~= false and TimeLeft(active.id)
        if left then model.icon, model.chip, model.urgent = ICONS.timer, L.TimedLeft:format(Timed.Text(left)), Timed.Urgent(left) end
        return model
    end
    local function ProgressSignature(active)
        local parts = {active and active.id or 0, tostring(active and active.readyToTurnIn)}
        for _, goal in ipairs(active and Objectives(active.id) or {}) do parts[#parts + 1] = tostring(goal.numFulfilled) end
        return table.concat(parts, ":")
    end
    -- info = {arrived, working, yards, urgent}; called by Core/NavigatorMotion.lua.
    function F.StageUpdate(active, info)
        local now = Now()
        if state.stageAt and now - state.stageAt < .5 then return end
        state.stageAt = now
        local tracker = S.tracker
        if not tracker then return end
        local model = active and (S.settings.situationStage ~= false or S.settings.zenMode) and StageModel(active, info or {}) or nil
        if S.settings.zenMode then
            local over = tracker.IsMouseOver and tracker:IsMouseOver()
            local alpha = addon.Zen.Alpha(state.zen, ProgressSignature(active) .. ":" .. tostring(info and info.arrived), now,
                over or (model and model.urgent) or (info and info.urgent))
            if alpha ~= state.zenAlpha then
                state.zenAlpha = alpha
                tracker:SetAlpha(alpha)
            end
        elseif state.zenAlpha then
            state.zenAlpha = nil
            tracker:SetAlpha(1)
        end
        -- The hint budget holds hints back while you stand at a turn-in.
        if addon.HintBudget then addon.HintBudget.phase = active and active.readyToTurnIn and info and info.arrived and "turnIn" or nil end
        if S.settings.situationStage == false then model = nil end
        state.stageLine = model and model.line or nil
        if tracker.SetStage then tracker:SetStage(model) end
        if addon.MinimapStatus and addon.MinimapStatus.SetStage then
            local line
            for _, goal in ipairs(active and Objectives(active.id) or {}) do
                if not goal.finished and goal.text and goal.text ~= "" then line = goal.text break end
            end
            addon.MinimapStatus.SetStage(model and model.icon, line)
        end
        if active then CheckEscort(active) end
    end
    -- An objective moved: a glow, a check mark when it is done.
    function F.StageProgress(questID, index)
        state.progressed = true
        if S.settings.microFeedback == false then return end
        local goals = Objectives(questID)
        local goal = goals[index]
        local kind = "step"
        if goal and goal.finished then
            kind = "complete"
            for _, other in ipairs(goals) do if not other.finished then kind = "done" break end end
        end
        if S.tracker and S.tracker.Pulse then S.tracker:Pulse(kind) end
    end

    -- Zone colours: the accent follows the landscape (palettes for colour vision come first).
    function F.StageZoneColor()
        local Theme = addon.UI.Theme
        local mapID = MapID()
        local zone = mapID and F.ZoneOf and F.ZoneOf(mapID) or mapID
        local tone = S.settings.zoneColors == true and (addon.activePalette or "default") == "default" and addon.ZoneTone.For(zone) or nil
        local key = tone and table.concat(tone, ",") or "off"
        if key == state.toneKey then return end
        local wasOn = state.toneKey ~= nil and state.toneKey ~= "off"
        state.toneKey = key
        if tone then Theme.ACCENTS.zone = tone Theme.SetAccent("zone")
        elseif wasOn then Theme.SetAccent(S.settings.accentColor) end
    end

    ---------------------------------------------------------------------------------------
    -- Timeline of the next half hour, your own order and the clock times on the map.
    function F.TimelineData()
        local ranked = S.navigationSnapshot and S.navigationSnapshot.ranked or S.shownQuests or {}
        local byID, seen, stops = {}, {}, {}
        for _, quest in ipairs(ranked) do byID[quest.id] = quest end
        local previous = 0
        local function Add(quest)
            if not quest or seen[quest.id] then return end
            seen[quest.id] = true
            local measured = S.questMeasurements and S.questMeasurements[quest.id]
            local yards = measured and measured.yards or previous
            stops[#stops + 1] = {id = quest.id, title = quest.title or L.QuestNumber:format(quest.id), yards = math.abs(yards - previous),
                work = quest.readyToTurnIn and 30 or (F.ChronicleLeft and F.ChronicleLeft(quest.id)), kind = quest.readyToTurnIn and "turnIn" or "quest"}
            previous = yards
        end
        for _, id in ipairs(S.timelineOrder or {}) do Add(byID[id]) end
        for _, quest in ipairs(ranked) do Add(quest) end
        local list = Timeline.Build(stops)
        local base = DaySeconds()
        state.clocks = {}
        for _, stop in ipairs(list) do
            stop.clock = addon.MapPlan.Clock(base, stop.at)
            if stop.kind == "turnIn" then stop.title = L.TimelineTurnIn:format(stop.title) end
            state.clocks[stop.id] = stop.clock
        end
        return {stops = list, custom = S.timelineOrder ~= nil}
    end
    local timelineActions = {
        move = function(from, to)
            local ids = {}
            for _, stop in ipairs(F.TimelineData().stops) do ids[#ids + 1] = stop.id end
            S.timelineOrder = Timeline.Move(ids, from, to)
            F.ScheduleRefresh()
        end,
        reset = function() S.timelineOrder = nil F.ScheduleRefresh() end,
        guide = function(id) F.SelectQuest(id) end,
    }
    function F.ShowTimeline() addon.ShowTimelinePage(F.TimelineData, timelineActions) end
    function F.TimelineBonus() return S.timelineOrder and Timeline.Bonus(S.timelineOrder) or nil end
    addon.CanvasMarkers.ClockFor = function(questID) return S.settings.mapPlan ~= false and state.clocks[questID] or nil end
    addon.CanvasMarkers.FlightLeg = function()
        if S.settings.mapPlan == false then return nil end
        local plan = S.insights.navi and S.insights.navi.plan
        if not (plan and plan.kind == "flight" and plan.steps) then return nil end
        for _, step in ipairs(plan.steps) do
            if step.kind == "fly" or step.kind == "flight" then
                local a, b = step.from, step.to
                if a and b and a.mapID and b.mapID then
                    return {from = {mapID = a.mapID, x = a.mapX, y = a.mapY}, to = {mapID = b.mapID, x = b.mapX, y = b.mapY}}
                end
            end
        end
        return nil
    end

    ---------------------------------------------------------------------------------------
    -- Daily challenge.
    local function Challenge()
        local character = Character()
        if not character then return nil end
        local day = math.floor(Clock() / 86400)
        if type(character.challenge) ~= "table" or character.challenge.day ~= day then
            character.challenge = addon.Challenges.Start(day)
            character.challenge.today = 0
        end
        return character.challenge
    end
    local function ChallengeText(challenge) return L["Challenge_" .. challenge.key]:format(addon.Challenges.Goal(challenge.key)) end
    function F.StageEvent(kind)
        if kind == "turnIn" then state.progressed, state.sessionTurnIns = true, state.sessionTurnIns + 1 end
        local challenge = Challenge()
        if not challenge then return end
        if kind == "turnIn" then challenge.today = (challenge.today or 0) + 1 end
        if S.settings.dailyChallenge ~= false and addon.Challenges.Track(challenge, kind, Clock()) then
            addon.Hint("dailyChallenge", L.ChallengeDone:format(ChallengeText(challenge)))
            if F.ChronicleJournal then F.ChronicleJournal("challenge", {text = ChallengeText(challenge)}) end
        end
    end
    function F.ChallengeLine()
        local challenge = Challenge()
        if not challenge then return "" end
        return (challenge.done and L.ChallengeLineDone or L.ChallengeLine):format(ChallengeText(challenge),
            math.min(challenge.count, addon.Challenges.Goal(challenge.key)), addon.Challenges.Goal(challenge.key))
    end
    function F.ShowChallenge() Print(F.ChallengeLine()) end

    ---------------------------------------------------------------------------------------
    -- Cockpit: tiles you arrange yourself.
    local function CockpitList()
        local db = ForeverQuestNavigatorDB
        return addon.Cockpit.Parse(type(db) == "table" and db.cockpit or addon.Cockpit.DEFAULT)
    end
    local function SaveCockpit(list)
        if type(ForeverQuestNavigatorDB) == "table" then ForeverQuestNavigatorDB.cockpit = addon.Cockpit.Serialize(list) end
    end
    local TILES = {}
    TILES.goal = function()
        local challenge = Challenge()
        return tostring(challenge and challenge.today or 0), L.CockpitToday
    end
    TILES.pace = function()
        local active = S.shownQuests and S.shownQuests[1]
        local left = active and F.ChronicleLeft and F.ChronicleLeft(active.id)
        return left and Minutes(left) or "—", active and active.title or ""
    end
    TILES.xp = function()
        local rate = F.XPPerHour and F.XPPerHour()
        return rate and L.CockpitPerHour:format(math.floor(rate)) or "—", ""
    end
    TILES.level = function()
        local rate = F.XPPerHour and F.XPPerHour()
        local xp, maximum, level = addon.Client.XP(), addon.Client.XPMax(), addon.Client.Level()
        local needed = xp and maximum and maximum - xp
        return rate and rate > 0 and needed and Minutes(needed * 3600 / rate) or "—", level and L.CockpitToLevel:format(level + 1) or ""
    end
    TILES.group = function()
        local count, ready = 0, 0
        for _, peer in pairs(addon.GroupSync.peers or {}) do
            count = count + 1
            for _, quest in ipairs(peer.state and peer.state.quests or {}) do if quest.total > 0 and quest.done >= quest.total then ready = ready + 1 end end
        end
        return tostring(count), L.CockpitGroupReady:format(ready)
    end
    TILES.city = function()
        local ready = 0
        for _, quest in ipairs(S.eligibleQuests or {}) do if quest.readyToTurnIn then ready = ready + 1 end end
        return tostring(ready), L.CockpitTurnIns
    end
    TILES.challenge = function()
        local challenge = Challenge()
        if not challenge then return "—", "" end
        return ("%d/%d"):format(math.min(challenge.count, addon.Challenges.Goal(challenge.key)), addon.Challenges.Goal(challenge.key)), ChallengeText(challenge)
    end
    TILES.journal = function()
        local character = Character()
        local stats = character and character.journal and character.journal.stats or {}
        return tostring(stats.mastered or 0), L.CockpitJournal:format(stats.close or 0, stats.deaths or 0)
    end
    TILES.zone = function()
        local character, mapID = Character(), MapID()
        local zone = mapID and F.ZoneOf and F.ZoneOf(mapID) or mapID
        local seconds = character and character.zoneTime and zone and character.zoneTime[zone]
        return seconds and Minutes(seconds) or "—", ZoneName(zone)
    end
    TILES.session = function()
        return Minutes(Now() - (state.sessionStart or Now())), L.CockpitSessionQuests:format(state.sessionTurnIns)
    end
    function F.CockpitData()
        local tiles = {}
        local list = CockpitList()
        for _, key in ipairs(list) do
            local ok, value, detail = pcall(TILES[key])
            tiles[#tiles + 1] = {key = key, caption = L["Cockpit_" .. key], value = ok and value or "—", detail = ok and detail or ""}
        end
        return {tiles = tiles, enabled = list}
    end
    local cockpitActions = {
        move = function(from, to) SaveCockpit(Timeline.Move(CockpitList(), from, to)) end,
        toggle = function(key) SaveCockpit(addon.Cockpit.Toggle(CockpitList(), key)) end,
    }
    function F.ShowCockpit() addon.ShowCockpitPage(F.CockpitData, cockpitActions) end

    ---------------------------------------------------------------------------------------
    -- Heatmap of the session.
    local function HeatMaps()
        local character = Character()
        if not character then return nil end
        if type(character.heat) ~= "table" then character.heat = {maps = {}, at = Clock()} end
        return character.heat.maps
    end
    function F.HeatData()
        local character = Character()
        if not character then return {} end
        local maps = HeatMaps()
        if not next(maps) and type(character.lastHeat) == "table" then maps = character.lastHeat.maps or {} end
        local mapID, totals = MapID(), {}
        for id, cells in pairs(maps) do
            local total = 0
            for _, entry in pairs(cells) do total = total + entry.t end
            totals[#totals + 1] = {mapID = id, t = total}
        end
        table.sort(totals, function(a, b) return a.t > b.t end)
        if not maps[mapID] then mapID = totals[1] and totals[1].mapID end
        if not mapID then return {} end
        local lines = {}
        for index = 1, math.min(4, #totals) do lines[#lines + 1] = L.HeatZone:format(ZoneName(totals[index].mapID), Minutes(totals[index].t)) end
        local stalls = addon.Heat.Stalls(maps)
        lines[#lines + 1] = ""
        for index = 1, math.min(3, #stalls) do
            local stall = stalls[index]
            lines[#lines + 1] = L.HeatStall:format(Minutes(stall.seconds), ZoneName(stall.mapID), stall.x * 100, stall.y * 100)
        end
        lines[#lines + 1] = #stalls > 0 and L.HeatTip or L.HeatGood
        local point = MapPoint()
        return {mapID = mapID, squares = addon.Heat.Squares(maps, mapID), text = table.concat(lines, "\n"),
            player = point and point.mapID == mapID and point or nil}
    end
    function F.ShowHeat() addon.ShowHeatPage(F.HeatData) end

    ---------------------------------------------------------------------------------------
    -- What-if: stay here or change zones.
    function F.WhatIfData()
        local advice = F.ZoneAdvice and F.ZoneAdvice()
        local xp, maximum = addon.Client.XP(), addon.Client.XPMax()
        local rows = addon.WhatIf.Rows(advice, xp and maximum and maximum - xp or nil)
        local here, best
        for _, row in ipairs(rows) do
            if row.here then here = row elseif not best or row.perHour > best.perHour then best = row end
        end
        if best then best.best = true end
        local verdict
        if here and best and here.perHour > 0 and best.perHour > here.perHour * 1.2 then
            verdict = L.WhatIfSwitch:format(best.name, math.floor((best.perHour / here.perHour - 1) * 100 + .5))
        elseif here then verdict = L.WhatIfStayVerdict end
        return {rows = rows, verdict = verdict}
    end
    function F.ShowWhatIf() addon.ShowWhatIfPage(F.WhatIfData) end

    ---------------------------------------------------------------------------------------
    -- Waypoints and group pings.
    local function SetWaypoint(point, name, extra)
        local detour = addon.TemporaryDetour.New(point.mapID, point.x, point.y, name)
        if not detour then return false end
        for key, value in pairs(extra or {}) do detour[key] = value end
        S.temporaryDetour, S.detourMeasurement = detour, nil
        F.ScheduleRefresh()
        return true
    end
    function F.Waypoint(text)
        local point = addon.Waypoint.Parse(text, MapID())
        if not point then Print(L.WaypointUsage) return nil end
        local name = point.name or L.WaypointName:format(point.x * 100, point.y * 100)
        if SetWaypoint(point, name) then Print(L.WaypointSet:format(name)) return point end
        return nil
    end
    local function GroupChannel()
        if IsInRaid and IsInRaid() then return "RAID" end
        if IsInGroup and IsInGroup() then return "PARTY" end
        return nil
    end
    function F.GroupPing(point)
        point = point or MapPoint()
        local channel = GroupChannel()
        if not (point and channel and S.settings.groupSync) then Print(L.PingNeedsGroup) return false end
        local text = addon.Ping.Encode(point)
        local api = C_ChatInfo
        local ok = text and api and api.SendAddonMessage and pcall(api.SendAddonMessage, addon.GroupSync.PREFIX, text, channel)
        if ok then Print(L.PingSent) end
        return ok == true
    end
    function F.ReceivePing(text, sender)
        if not (S.settings.groupSync and S.settings.groupPing ~= false) then return false end
        local name = Ambiguate and type(sender) == "string" and Ambiguate(sender, "none") or sender
        local members = F.GroupMembers and F.GroupMembers() or {}
        local point = members[name] and addon.Ping.Decode(text)
        if point and SetWaypoint(point, L.PingTarget:format(name), {ping = true}) then
            addon.Notice(L.PingReceived:format(name))
            return true
        end
        return false
    end
    local function HookMap()
        local map = WorldMapFrame
        local container = map and map.ScrollContainer
        if state.mapHooked or not (container and container.HookScript) then return end
        state.mapHooked = true
        container:HookScript("OnMouseUp", addon.ErrorLog.Wrap("mapclick", function(self, button)
            if button ~= "LeftButton" or S.settings.mapClicks == false then return end
            local alt, ctrl = IsAltKeyDown and IsAltKeyDown(), IsControlKeyDown and IsControlKeyDown()
            if not (alt or ctrl) or not self.GetNormalizedCursorPosition then return end
            local x, y = self:GetNormalizedCursorPosition()
            local mapID = map.GetMapID and map:GetMapID()
            if not (x and y and mapID) or x < 0 or x > 1 or y < 0 or y > 1 then return end
            local point = {mapID = mapID, x = x, y = y}
            if alt then F.GroupPing(point) else SetWaypoint(point, L.WaypointName:format(x * 100, y * 100)) end
        end))
    end

    ---------------------------------------------------------------------------------------
    -- Tooltips and quest log badges.
    local function UnitTip(tooltip)
        if S.settings.tooltipHints == false or not (tooltip and tooltip.GetUnit and tooltip.AddLine) then return end
        -- Tooltip names can be secret values in instances: only plain strings are used.
        local ok, name = pcall(tooltip.GetUnit, tooltip)
        if not ok or type(name) ~= "string" or addon.Client.Secret(name) then return end
        local entry = addon.NameplateMarks and addon.NameplateMarks.EntryFor(name)
        if not entry then return end
        local entries = {entry}
        for _, also in ipairs(entry.also or {}) do entries[#entries + 1] = also end
        local oneIn, item
        for index, goal in ipairs(Objectives(entry.questID)) do
            if goal.type == "item" and not goal.finished then
                oneIn = addon.Pace.OneIn(ForeverQuestNavigatorDB and ForeverQuestNavigatorDB.drops or {}, entry.questID .. ":" .. index)
                item = entry.item or goal.text
                break
            end
        end
        for _, line in ipairs(addon.Tips.UnitLines(entries, oneIn, item)) do
            if line.kind == "counts" then tooltip:AddLine(L.TipCounts:format(line.title, line.progress or ""), .4, .8, 1)
            else tooltip:AddLine(L.TipDrop:format(line.oneIn), .7, .7, .7) end
        end
        -- Group mates (FQN group sync) who still need this mob for the same quest.
        local need = F.GroupNeedLine and F.GroupNeedLine(entry.questID)
        if need then tooltip:AddLine(need, 1, .82, .3) end
        if tooltip.Show then tooltip:Show() end
    end
    local function ItemTip(tooltip)
        if S.settings.tooltipHints == false or not (tooltip and tooltip.GetItem and tooltip.AddLine) then return end
        local ok, name = pcall(tooltip.GetItem, tooltip)
        if not ok or type(name) ~= "string" or name == "" or addon.Client.Secret(name) then return end
        local leftovers = state.leftovers
        if not state.leftoversAt or Now() - state.leftoversAt > 10 then
            state.leftoversAt = Now()
            local ok, list = pcall(function() return F.LeftoverNames and F.LeftoverNames() or {} end)
            leftovers = ok and list or {}
            state.leftovers = leftovers
        end
        for _, line in ipairs(addon.Tips.ItemLines(name, F.ChronicleItemNeeds and F.ChronicleItemNeeds() or {}, leftovers)) do
            if line.kind == "needed" then tooltip:AddLine(L.TipNeeded:format(line.quest or "", line.have or 0, line.need or 0), .4, .8, 1)
            else tooltip:AddLine(L.TipLeftover, .6, 1, .6) end
        end
        if tooltip.Show then tooltip:Show() end
    end
    local function HookTooltips()
        if state.tipsHooked then return end
        state.tipsHooked = true
        local processor, types = TooltipDataProcessor, Enum and Enum.TooltipDataType
        if processor and processor.AddTooltipPostCall and types and types.Unit and types.Item then
            processor.AddTooltipPostCall(types.Unit, addon.ErrorLog.Wrap("tipunit", function(tooltip) if tooltip == GameTooltip then UnitTip(tooltip) end end))
            processor.AddTooltipPostCall(types.Item, addon.ErrorLog.Wrap("tipitem", function(tooltip) if tooltip == GameTooltip then ItemTip(tooltip) end end))
        elseif GameTooltip and GameTooltip.HookScript then
            GameTooltip:HookScript("OnTooltipSetUnit", addon.ErrorLog.Wrap("tipunit", UnitTip))
            GameTooltip:HookScript("OnTooltipSetItem", addon.ErrorLog.Wrap("tipitem", ItemTip))
        end
    end
    F.UnitTip, F.ItemTip = UnitTip, ItemTip
    function F.QuestLogBadges()
        if S.settings.logBadges == false or not (GetQuestLogTitle and QUESTS_DISPLAYED) then return end
        local rank = {}
        for index, quest in ipairs(S.navigationSnapshot and S.navigationSnapshot.ranked or {}) do rank[quest.id] = index end
        local paceLeft = F.PaceLeftAll and F.PaceLeftAll() or {}
        for index = 1, QUESTS_DISPLAYED do
            local button = _G["QuestLogTitle" .. index]
            if button and button.GetID and button.CreateFontString then
                local ok, _, _, _, isHeader, _, _, _, questID = pcall(GetQuestLogTitle, button:GetID())
                local text = ""
                if ok and not isHeader and questID then
                    local quest = {id = questID}
                    local xp = addon.QuestLog.GetTurnInXP(quest)
                    local left = paceLeft[questID]
                    local measured = S.questMeasurements and S.questMeasurements[questID]
                    local seconds = (left or Timeline.WORK) + (measured and measured.yards or 0) / Timeline.SPEED
                    local parts, perMinute = addon.Badges.For({rank = rank[questID], nearly = left ~= nil and left <= 180,
                        xpPerMinute = xp and xp / math.max(1, seconds / 60)})
                    local words = {}
                    for _, part in ipairs(parts) do words[#words + 1] = L["Badge_" .. part] end
                    if perMinute then words[#words + 1] = L.BadgeXP:format(perMinute) end
                    text = table.concat(words, " · ")
                end
                if not button.fqnBadge then
                    button.fqnBadge = button:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
                    button.fqnBadge:SetPoint("RIGHT", button, "RIGHT", -2, 0)
                    button.fqnBadge:SetTextColor(.55, .8, 1)
                end
                button.fqnBadge:SetText(text)
            end
        end
    end

    ---------------------------------------------------------------------------------------
    -- Grey items when bags are nearly full and a town is ahead anyway.
    local function GreyCheck(active)
        local container = C_Container
        if S.settings.greyItems == false or not (container and container.GetContainerNumSlots and container.GetContainerItemInfo) then return end
        local free, greys, value = 0, 0, 0
        for bag = 0, 4 do
            local slots = container.GetContainerNumSlots(bag) or 0
            free = free + (container.GetContainerNumFreeSlots and tonumber((container.GetContainerNumFreeSlots(bag))) or 0)
            for slot = 1, slots do
                local info = container.GetContainerItemInfo(bag, slot)
                if type(info) == "table" and info.quality == 0 and not info.hasNoValue then
                    greys = greys + 1
                    local price = GetItemInfo and info.hyperlink and select(11, GetItemInfo(info.hyperlink))
                    value = value + (tonumber(price) or 0) * (info.stackCount or 1)
                end
            end
        end
        local mapID = MapID()
        local facts = mapID and F.ZoneFactsOf and F.ZoneFactsOf(F.ZoneOf and F.ZoneOf(mapID) or mapID)
        local plan = addon.Grey.Plan(free, greys, value, (active and active.readyToTurnIn) or (facts and facts.city))
        if plan and (not state.greyAt or Now() - state.greyAt > 900) then
            state.greyAt = Now()
            local money = GetCoinTextureString and GetCoinTextureString(plan.value) or tostring(plan.value)
            addon.Notice(L.GreySell:format(plan.count, money))
        end
    end

    ---------------------------------------------------------------------------------------
    -- Quest givers you met: offers without Questie.
    local function SeenQuest()
        local questID = GetQuestID and GetQuestID()
        local point = MapPoint()
        if not (questID and questID > 0 and point) then return end
        local store = Account("givers")
        if not store then return end
        addon.Givers.Record(store, {mapID = point.mapID, x = point.x, y = point.y, questID = questID,
            name = addon.Client.Text(UnitName, "npc"), title = GetTitleText and GetTitleText() or nil, level = addon.Client.Level()})
    end
    local function GiverLine()
        if S.settings.learnGivers == false or QuestieLoader then return nil end
        local point = MapPoint()
        local store = ForeverQuestNavigatorDB and ForeverQuestNavigatorDB.givers
        if not (point and type(store) == "table") then return nil end
        local inLog = {}
        for _, quest in ipairs(S.eligibleQuests or {}) do inLog[quest.id] = true end
        local done = C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted
        local list = addon.Givers.Near(store, point, function(id) return inLog[id] or (done and done(id)) == true end, addon.Client.Level())
        local first = list[1]
        return first and L.GiverNear:format(first.title or L.QuestNumber:format(first.questID), first.name or "?") or nil
    end
    function F.StageStatus()
        if flight.active then return nil end
        local now = Now()
        if not state.giverAt or now - state.giverAt >= 15 then state.giverAt, state.giverLine = now, GiverLine() end
        if state.stageLine and state.giverLine then return state.stageLine .. "\n" .. state.giverLine end
        return state.stageLine or state.giverLine
    end

    ---------------------------------------------------------------------------------------
    -- Continue tomorrow.
    local function SaveResume()
        local character = Character()
        if not character then return end
        local ready, titles, questID = 0, {}, nil
        for _, quest in ipairs(S.eligibleQuests or {}) do if quest.readyToTurnIn then ready = ready + 1 end end
        for _, quest in ipairs(S.shownQuests or {}) do
            if #titles < 2 and not quest.readyToTurnIn then titles[#titles + 1] = quest.title questID = questID or quest.id end
        end
        local mapID = MapID()
        character.resume = {at = Clock(), zone = ZoneName(mapID and F.ZoneOf and F.ZoneOf(mapID) or mapID), level = addon.Client.Level(),
            turnIns = ready, next = titles[1] and table.concat(titles, ", ") or nil, questID = questID}
    end
    F.SaveResume = SaveResume
    function F.ResumeText(snapshot)
        local lines = {L.ResumeLast:format(snapshot.zone or "", snapshot.level or 0)}
        if (snapshot.turnIns or 0) > 0 then lines[#lines + 1] = L.ResumeTurnIns:format(snapshot.turnIns) end
        if snapshot.next then lines[#lines + 1] = L.ResumeNext:format(snapshot.next) end
        return table.concat(lines, "\n")
    end
    local function CheckResume()
        local character = Character()
        local snapshot = character and character.resume
        if S.settings.resumeHint == false or not addon.Resume.Due(snapshot, Clock()) then return end
        addon.ShowFieldAsk(L.ResumeTitle, F.ResumeText(snapshot), L.ResumeContinue, function()
            for _, quest in ipairs(S.eligibleQuests or {}) do
                if quest.id == snapshot.questID then F.SelectQuest(quest.id) return end
            end
        end)
    end

    ---------------------------------------------------------------------------------------
    -- Every update of the navigator (Core/NavigatorMotion.lua).
    function F.StageTick(active)
        local now = Now()
        state.sessionStart = state.sessionStart or now
        if not state.resumeChecked and now - state.sessionStart >= 5 then
            state.resumeChecked = true
            CheckResume()
            local challenge = Challenge()
            if challenge and S.settings.dailyChallenge ~= false and not challenge.announced then
                challenge.announced = true
                addon.Notice(L.ChallengeToday:format(ChallengeText(challenge)))
            end
        end
        if state.tickAt and now - state.tickAt < 5 then return end
        local step = state.tickAt and math.min(10, now - state.tickAt) or 0
        state.tickAt = now
        if state.resumeChecked and (not state.resumeAt or now - state.resumeAt >= 60) then state.resumeAt = now SaveResume() end
        if not state.clocksAt or now - state.clocksAt >= 15 then state.clocksAt = now F.TimelineData() end
        local instance = IsInInstance and IsInInstance()
        if not flight.active and not instance and S.settings.sessionHeat ~= false then
            local point, maps = MapPoint(), HeatMaps()
            if point and maps then addon.Heat.Add(maps, point.mapID, point.x, point.y, step, state.progressed) end
            state.progressed = false
        end
        if not state.greyCheckAt or now - state.greyCheckAt >= 30 then
            state.greyCheckAt = now
            if not (InCombatLockdown and InCombatLockdown()) then GreyCheck(active) end
        end
    end

    -- Started at ADDON_LOADED (Core/Bootstrap.lua).
    function F.StartStage()
        local character = Character()
        if character and type(character.heat) == "table" and next(character.heat.maps or {}) then
            character.lastHeat, character.heat = character.heat, nil
        end
        HookTooltips()
        if hooksecurefunc and QuestLog_Update then hooksecurefunc("QuestLog_Update", addon.ErrorLog.Wrap("badges", F.QuestLogBadges)) end
        local events = not state.events and CreateFrame and CreateFrame("Frame")
        state.events = state.events or events
        if not (events and events.RegisterEvent) then return end
        for _, event in ipairs({"QUEST_DETAIL", "ZONE_CHANGED_NEW_AREA", "PLAYER_LOGOUT", "CHAT_MSG_ADDON", "ADDON_LOADED", "PLAYER_ENTERING_WORLD"}) do
            -- An event this client does not know must not stop the start (it raises an error).
            pcall(events.RegisterEvent, events, event)
        end
        events:SetScript("OnEvent", addon.ErrorLog.Wrap("stage", function(_, event, a, b, c, d)
            if event == "QUEST_DETAIL" then SeenQuest()
            elseif event == "ZONE_CHANGED_NEW_AREA" or event == "PLAYER_ENTERING_WORLD" then F.StageZoneColor() HookMap()
            elseif event == "PLAYER_LOGOUT" then SaveResume()
            elseif event == "ADDON_LOADED" then HookMap()
            elseif event == "CHAT_MSG_ADDON" and a == addon.GroupSync.PREFIX and (c == "PARTY" or c == "RAID")
                and type(b) == "string" and b:sub(1, 3) == "P1|" then F.ReceivePing(b, d)
            end
        end))
        HookMap()
    end
end
