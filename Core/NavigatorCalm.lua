local _, addon = ...
local L = addon.L
-- 0.9.0 in the running addon: the hint budget pump, quest bundles and the return planner as
-- a status line, supplies and bag space before you leave a town, what group mates still need
-- in tooltips, the progress ring, the mouse wheel on the navigator, the news tour, the
-- "What is on" page and the checks /fqn check features and /fqn check perf.
-- Installed by Core/Bootstrap.lua with the shared state S and functions F.
addon.NavigatorCalm = {}

function addon.NavigatorCalm.Install(S, F)
    local state = {told = {}, cycle = nil}
    local function Now() return F.SessionTime() end
    local function Clock() return GetServerTime and GetServerTime() or nil end
    local function Character()
        local character = ForeverQuestNavigatorCharacterDB
        return type(character) == "table" and character or nil
    end
    local function Objectives(questID)
        local goals = C_QuestLog and C_QuestLog.GetQuestObjectives and C_QuestLog.GetQuestObjectives(questID)
        return type(goals) == "table" and goals or {}
    end
    local function Resting() return IsResting ~= nil and IsResting() == true end
    local function Title(quest) return quest.title or L.QuestNumber:format(quest.id) end

    ---------------------------------------------------------------------------------------
    -- Quest bundles and the return planner (status lines, one at a time).
    local function Distance(a, b)
        local metric = a and addon.QuestLocation.GetDistanceMetric(C_Map, a)
        return metric and metric(a, b)
    end
    local function BundleLine(active)
        if S.settings.questBundles == false or not active then return nil end
        local points = {}
        for id, measured in pairs(S.questMeasurements or {}) do
            if measured.marker and measured.marker.mapID then points[id] = measured.marker end
        end
        local members = addon.Bundles.Around(active.id, S.eligibleQuests or {}, points, Distance)
        if not members then return nil end
        local left, names = 0, {}
        for index, quest in ipairs(members) do
            left = left + addon.Bundles.Left(Objectives(quest.id))
            if index <= 3 then names[#names + 1] = Title(quest) end
        end
        return L.BundleLine:format(#members, left, table.concat(names, ", "))
    end
    local function HearthSeconds()
        local id = addon.HearthHint and addon.HearthHint.ITEM
        if not (id and GetItemCount and (GetItemCount(id) or 0) > 0) then return nil end
        local cooldown = C_Container and C_Container.GetItemCooldown or GetItemCooldown
        local start, duration = cooldown and cooldown(id)
        if not (start and duration and start > 0 and duration > 1.5 and GetTime) then return 0 end
        return math.max(0, start + duration - GetTime())
    end
    local function ReturnPlan()
        if S.settings.returnPlanner == false then return nil end
        local ready, open = 0, {}
        for _, quest in ipairs(S.eligibleQuests or {}) do
            if quest.readyToTurnIn then ready = ready + 1
            else
                local measured = S.questMeasurements and S.questMeasurements[quest.id]
                open[#open + 1] = {title = Title(quest), yards = measured and measured.yards}
            end
        end
        if ready < addon.ReturnPlan.MIN_READY then return nil end
        return addon.ReturnPlan.Plan({ready = ready, hearth = HearthSeconds(), open = open})
    end
    local function ReturnText(plan)
        if not plan then return nil end
        if plan.kind == "first" then return L.ReturnFirst:format(plan.ready, plan.near[1].title, #plan.near) end
        if plan.kind == "wait" then return L.ReturnWait:format(plan.ready, plan.minutes) end
        return (plan.hearth and L.ReturnNowHearth or L.ReturnTimeUp):format(plan.ready)
    end
    function F.CalmStatus() return state.line end

    ---------------------------------------------------------------------------------------
    -- Leaving a town: supplies and bag space, once per stay.
    local REAGENTS = {SHAMAN = {17030, 30}, WARLOCK = {6265, 10}, ROGUE = {5140, 22}}
    function F.DepartureCounts()
        local counts, needs = F.SupplyCounts()
        local _, class = UnitClass("player")
        local level = addon.Client.Level() or 0
        local reagent = REAGENTS[class or ""]
        if reagent and level >= reagent[2] and GetItemCount then
            needs.reagent = GetItemInfo and GetItemInfo(reagent[1]) or "?"
            counts.reagent = GetItemCount(reagent[1]) or 0
        end
        if class == "ROGUE" and level >= 20 and GetWeaponEnchantInfo then
            needs.poison = GetWeaponEnchantInfo() ~= true
        end
        return counts, needs
    end
    local function FarAway(active)
        local measured = active and S.questMeasurements and S.questMeasurements[active.id]
        return measured ~= nil and type(measured.yards) == "number" and measured.yards > 1000
    end
    local function TownChecks(active, now)
        if not Resting() then state.told.supplies, state.told.bags = nil, nil return end
        if S.settings.departureSupplies ~= false and not state.told.supplies and FarAway(active) then
            state.told.supplies = true
            local counts, needs = F.DepartureCounts()
            local limits = {food = 10, drink = 10, ammo = 400}
            local text = addon.Comfort.Supplies(counts, needs, limits, L.DepartureSupplies)
            -- With a known vendor kind: a button that sets the arrow to the nearest vendor.
            local vendor = text and addon.SupplyVendor(counts, needs, limits)
            if text and vendor and F.FindPlace and addon.Ask then
                addon.Ask("departureSupplies", L.SuppliesAskTitle, text, L.SuppliesAskButton, function() F.FindPlace(vendor) end)
            elseif text then addon.Hint("departureSupplies", text, "warning") end
        end
        local character = Character()
        local rate = character and character.bagRate
        if S.settings.bagForecast ~= false and rate and not state.told.bags then
            local minutes = addon.BagForecast.Minutes(rate)
            if minutes and minutes <= addon.BagForecast.WARN then
                state.told.bags = true
                addon.Hint("bagForecast", L.BagForecast:format(math.max(1, minutes), rate.free or 0))
            end
        end
    end

    ---------------------------------------------------------------------------------------
    -- Tick (from Core/NavigatorMotion.lua): pump waiting hints, status line, ring, town checks.
    function F.CalmTick(active)
        local now = Now()
        if state.at and now - state.at < 1 then return end
        state.at = now
        state.started = state.started or now
        -- The news tour waits until the first quiet seconds of the session have passed.
        if not state.toured and now - state.started >= 10 then state.toured = true F.QueueTour() end
        addon.HintPump()
        if F.PaceTick then F.PaceTick() end
        if F.LookaheadTick then F.LookaheadTick(active) end
        if F.JourneyTick then F.JourneyTick() end
        if F.ToolkitTick then F.ToolkitTick() end
        if F.CompanionTick then F.CompanionTick() end
        if F.DiscoveryTick then F.DiscoveryTick() end
        if S.tracker and S.tracker.SetRing then
            -- Only while a quest is under way: nothing at the start, nothing once it is ready
            -- (the quest mark already says so).
            local fraction = active and not active.readyToTurnIn and S.settings.progressRing ~= false and addon.Ring.Fraction(Objectives(active.id)) or nil
            if fraction and (fraction <= 0 or fraction >= 1) then fraction = nil end
            S.tracker:SetRing(fraction, "accent")
        end
        if not state.slowAt or now - state.slowAt >= 3 then
            state.slowAt = now
            local plan = ReturnPlan()
            local nextStep = F.NextStepLine and F.NextStepLine(plan ~= nil)
            state.line = ReturnText(plan) or nextStep or BundleLine(active)
            local due = plan and plan.kind == "now"
            if due and not state.returnDue then addon.Hint("returnPlanner", ReturnText(plan), "success") end
            state.returnDue = due
        end
        if not state.bagAt or now - state.bagAt >= 15 then
            state.bagAt = now
            local character = Character()
            if character and S.settings.bagForecast ~= false and F.BagAPI then
                character.bagRate = type(character.bagRate) == "table" and character.bagRate or {}
                addon.BagForecast.Add(character.bagRate, addon.BagCheck.Free(F.BagAPI()), Clock and Clock() or now, Resting())
            end
            TownChecks(active, now)
        end
    end

    ---------------------------------------------------------------------------------------
    -- What group mates still need (tooltip line under the quest lines).
    function F.GroupNeedLine(questID)
        if S.settings.groupNeed == false or not questID then return nil end
        local text = addon.GroupNeed.Text(addon.GroupSync and addon.GroupSync.peers, questID)
        return text and L.TipGroupNeed:format(text) or nil
    end

    ---------------------------------------------------------------------------------------
    -- Mouse wheel over the navigator's title: next / previous quest of the shown list.
    function F.CycleQuest(delta)
        if S.settings.navigatorWheel == false then return end
        local now = Now()
        if not state.cycle or now - state.cycle.at > 4 then
            local ids = {}
            for _, quest in ipairs(S.shownQuests or {}) do ids[#ids + 1] = quest.id end
            state.cycle = {ids = ids, index = 1}
        end
        local cycle = state.cycle
        cycle.at = now
        if #cycle.ids < 2 then return end
        cycle.index = (cycle.index - 1 + (delta < 0 and 1 or -1)) % #cycle.ids + 1
        F.SelectQuest(cycle.ids[cycle.index])
    end

    ---------------------------------------------------------------------------------------
    -- "What is on": every switched-on extra with a switch, new ones first.
    function F.ActiveData()
        local catalog = addon.SettingsController.catalog or {}
        local list = addon.ActiveList.List(catalog, S.settings)
        local muted = {}
        for _, entry in ipairs(state.turnedOff or {}) do
            if S.settings[entry.key] == false then muted[#muted + 1] = {key = entry.key, name = entry.name} end
        end
        for kind, on in pairs(type(S.settings.mutedHints) == "table" and S.settings.mutedHints or {}) do
            if on then muted[#muted + 1] = {key = kind, name = addon.HintLabel(kind), hint = true} end
        end
        table.sort(muted, function(a, b) return tostring(a.name) < tostring(b.name) end)
        list.muted = muted
        return list
    end
    local activeActions = {
        off = function(entry)
            state.turnedOff = state.turnedOff or {}
            state.turnedOff[#state.turnedOff + 1] = entry
            if entry.control then entry.control:SetValue(false) else S.settings[entry.key] = false end
        end,
        on = function(entry) addon.UnmuteHint(entry.key) end,
    }
    function F.ShowActive() return addon.ShowActivePage(F.ActiveData, activeActions) end

    ---------------------------------------------------------------------------------------
    -- News tour on the first start of the version.
    local tourActions = {
        try = function(card)
            if card.page == "active" then F.ShowActive()
            elseif card.page and addon.UI.ToolHub and addon.UI.ToolHub.Open then addon.UI.ToolHub.Open(card.page) end
            if card.setting then local entry = addon.SettingEntry(card.setting) if entry and entry.control then entry.control:SetValue(true) end end
        end,
        off = function(card) if card.setting then addon.MuteHint(card.setting) end end,
        done = function() S.settings.tourVersion = addon.NewsTour.VERSION end,
    }
    function F.ShowTour() return addon.ShowNewsTour(addon.NewsTour.CARDS, tourActions) end
    function F.QueueTour()
        if not addon.NewsTour.Due(S.settings) then return end
        addon.NoticeQueue.Push("tour", 60, F.ShowTour)
    end

    ---------------------------------------------------------------------------------------
    -- /fqn check features: every feature of 0.8 and 0.9 once, protected; /fqn check perf:
    -- timing of the main jobs and the addon's memory.
    function F.RunFeatureSelfTest()
        if InCombatLockdown and InCombatLockdown() then addon.Notice(L.CombatMap) return end
        local active = S.shownQuests and S.shownQuests[1]
        local hub = addon.UI.ToolHub
        local wasShown = hub and hub.root and hub.root:IsShown()
        local steps = {}
        local function Step(label, run) steps[#steps + 1] = {label = label, run = run} end
        local function Quiet(run) return function() if hub and hub.root then hub.root:SetAlpha(0) end run() end end
        local tip = {GetUnit = function() return UnitName and UnitName("player") end, GetItem = function() return "?" end,
            AddLine = function() end, Show = function() end}
        for _, page in ipairs({{"timeline", F.ShowTimeline}, {"cockpit", F.ShowCockpit}, {"heatmap", F.ShowHeat},
            {"whatif", F.ShowWhatIf}, {"journal", F.ShowJournal}, {"city", F.ShowCityVisit}, {"altroute", F.ShowAltRoute},
            {"challenge", F.ShowChallenge}, {"active", F.ShowActive},
            -- 0.10.0: report pages and the companion pages.
            {"pace", F.ShowPace}, {"tonight", F.ShowTonight}, {"splits", F.ShowSplits}, {"trend", F.ShowTrend}, {"week", F.ShowWeek},
            {"attune", F.ShowAttunements}, {"reputation", F.ShowReputation}, {"alts", F.ShowCharacters},
            {"today", F.ShowToday}, {"find", F.ShowFind}, {"classquests", F.ShowClassQuests}, {"dungeonquests", F.ShowDungeonQuests},
            {"chapters", F.ShowChapters}, {"records", F.ShowRecords}, {"guildrace", F.ShowGuildRace}, {"gathering", F.ShowGathering},
            {"dungeonruns", F.ShowDungeonRuns}}) do
            if page[2] then Step("page:" .. page[1], Quiet(page[2])) end
        end
        Step("stage", function() F.StageUpdate(active, {}) end)
        Step("stage:status", function() if F.StageStatus then F.StageStatus() end end)
        Step("tooltip:unit", function() if F.UnitTip then F.UnitTip(tip) end end)
        Step("tooltip:item", function() if F.ItemTip then F.ItemTip(tip) end end)
        Step("questlog:badges", function() if F.QuestLogBadges then F.QuestLogBadges() end end)
        Step("resume", function() if F.ResumeText then F.ResumeText() end end)
        Step("bundles", function() BundleLine(active) end)
        Step("return", function() ReturnText(ReturnPlan()) end)
        Step("supplies", function() addon.Comfort.Supplies(F.DepartureCounts()) end)
        Step("bags", function() addon.BagCheck.Free(F.BagAPI()) end)
        Step("groupneed", function() if active then F.GroupNeedLine(active.id) end end)
        Step("ring", function() if S.tracker.SetRing then S.tracker:SetRing(.5) end end)
        Step("tour", function() local frame = F.ShowTour() if frame then frame:Hide() end end)
        Step("toolkit:status", function() if F.ToolkitStatus then F.ToolkitStatus() end end)
        Step("companion:status", function() if F.CompanionStatus then F.CompanionStatus() end end)
        Step("preflight", function() if F.PreflightLine then F.PreflightLine() end end)
        Step("attune:line", function() if F.AttuneLine then F.AttuneLine() end end)
        Step("endgame:line", function() if F.EndgameLine then F.EndgameLine() end end)
        Step("gold:line", function() if F.GoldLine then F.GoldLine() end end)
        local results = addon.UISelfTest.Run(steps)
        if hub and hub.root then hub.root:SetAlpha(1) if not wasShown then hub.root:Hide() end end
        local text = addon.UISelfTest.Describe(results)
        addon.ShowTextWindow("featuretest", text, L.FeatureTestTitle, L.FeatureTestHelp)
        return results
    end
    -- Budget per run in milliseconds (one frame at 60 fps is about 16 ms).
    local PERF = {{"plan", 8}, {"stage", 2}, {"calm", 2}, {"timeline", 4}, {"heat", 2}}
    function F.RunPerfCheck()
        if InCombatLockdown and InCombatLockdown() then addon.Notice(L.CombatMap) return end
        if type(debugprofilestop) ~= "function" then addon.Notice(L.PerfCheckUnavailable) return end
        local active = S.shownQuests and S.shownQuests[1]
        local jobs = {plan = function() if F.RunRefresh then F.RunRefresh() end end,
            stage = function() state.at = nil F.StageUpdate(active, {}) end,
            calm = function() state.at, state.slowAt = nil, nil F.CalmTick(active) end,
            timeline = function() if F.TimelineData then F.TimelineData() end end,
            heat = function() if F.HeatData then F.HeatData() end end}
        local rows = {}
        for _, spec in ipairs(PERF) do
            local job, total, worst = jobs[spec[1]], 0, 0
            for _ = 1, 10 do
                local started = debugprofilestop()
                local ok = pcall(job)
                local elapsed = debugprofilestop() - started
                if not ok then elapsed = -1 end
                total, worst = total + math.max(0, elapsed), math.max(worst, elapsed)
            end
            rows[#rows + 1] = {name = spec[1], mean = total / 10, worst = worst, budget = spec[2]}
        end
        local memory
        if UpdateAddOnMemoryUsage and GetAddOnMemoryUsage then
            UpdateAddOnMemoryUsage()
            memory = GetAddOnMemoryUsage("ForeverQuestNavigator")
        end
        local text = addon.PerfCheck.Describe(rows, memory)
        addon.ShowTextWindow("perfcheck", text, L.PerfCheckTitle, L.PerfCheckHelp)
        return rows
    end

    function F.StartCalm()
        if S.tracker and S.tracker.SetWheelHandler then S.tracker:SetWheelHandler(F.CycleQuest) end
    end
end
