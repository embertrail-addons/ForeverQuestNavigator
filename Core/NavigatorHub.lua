local _, addon = ...
local L = addon.L
-- Main window glue: the input of the "Next up" page and the hub's actions.
-- Installed by Core/Bootstrap.lua with the shared navigator state S and functions F.
addon.NavigatorHub = {}

function addon.NavigatorHub.Install(S, F)
    -- Turn-in round over the ready quests (their turn-in points), with the hearthstone.
    function F.NextUpRound(entries)
        local points, first = {}, nil
        for _, entry in ipairs(entries) do
            local destination = F.GetQuestDestination(entry.id)
            local point = destination and destination.target
            points[#points + 1] = {key = entry.id, yards = entry.yards, point = point}
            first = first or point
        end
        local metric = first and addon.QuestLocation.GetDistanceMetric(C_Map, first)
        local character = ForeverQuestNavigatorCharacterDB
        local hearth = character and character.hearth
        local hearthPoint = hearth and hearth.mapID and hearth.x and {mapID = hearth.mapID, x = hearth.x, y = hearth.y} or nil
        return addon.ZoneAdvice.RoundOrder(points, metric and function(a, b) return metric(a, b) end,
            hearthPoint and {point = hearthPoint, far = 1500})
    end
    -- "How to do it" texts per quest (Questie data does not change while playing).
    local helpCache = {}
    -- Input for the "Next up" page (addon.NextUp.Build): ranked quests first, then the rest of the log.
    function F.NextUpInput()
        local quests, level = {}, addon.Client.Level()
        for _, quest in ipairs(S.navigationSnapshot and S.navigationSnapshot.ranked or {}) do quests[#quests + 1] = quest end
        for _, quest in ipairs(S.eligibleQuests or {}) do quests[#quests + 1] = quest end
        -- The rest of the log too (instance and special quests), so counts match the navigator footer.
        for _, quest in ipairs(addon.QuestLog.Read(C_QuestLog) or {}) do quests[#quests + 1] = quest end
        local objectives = function(id) return C_QuestLog.GetQuestObjectives and C_QuestLog.GetQuestObjectives(id) end
        return {quests = quests, activeID = S.shownQuests and S.shownQuests[1] and S.shownQuests[1].id,
            measurements = S.questMeasurements, offers = S.nearbyOffers, objectives = objectives, skipped = S.skippedQuestIDs,
            mates = function(id) return addon.GroupSync.Showing(S.settings) and addon.GroupSync.Describe(id) or nil end,
            tag = function(quest)
                S.insights.questKinds = S.insights.questKinds or {}
                local kind = S.insights.questKinds[quest.id]
                if kind == nil then
                    kind = addon.ZoneAtlas.QuestKind(addon.ZoneAtlas.QuestieSource(C_QuestLog), quest.id) or false
                    S.insights.questKinds[quest.id] = kind
                end
                return kind or nil
            end,
            difficulty = function(quest) return addon.QuestPrioritizer.GetDifficulty(quest, level) end,
            xp = function(quest) return S.settings.showQuestXP and addon.QuestLog.GetTurnInXP(quest) or nil end,
            shared = function(id)
                local byNpc, texts, seen = addon.TargetMarks.SharedDetails(S.insights.combatMarkers, id, S.eligibleQuests, objectives), {}, {}
                for _, list in pairs(byNpc) do
                    for _, record in ipairs(list) do
                        local text = addon.TargetMarks.SharedText(record, L)
                        if not seen[text] then seen[text] = true texts[#texts + 1] = text end
                    end
                end
                table.sort(texts)
                return texts
            end,
            round = function(entries) return F.NextUpRound(entries) end,
            target = function(entry)
                if entry.kind == "offer" then return entry.offer.marker end
                local destination = F.GetQuestDestination(entry.id)
                return destination and destination.target
            end,
            player = function(mapID)
                local position = addon.Client.MapPosition(mapID)
                local x, y = position and position.x, position and position.y
                if x and y then return {x = x, y = y} end
            end,
            item = function(entry)
                local hint = entry.kind == "quest" and not entry.quest.readyToTurnIn and addon.QuestItemHints.Find(C_QuestLog, entry.id)
                return hint and {texture = hint.texture, name = hint.name, itemID = hint.id} or nil
            end,
            rewards = function(entry)
                if entry.kind ~= "quest" then return {} end
                local info, list = addon.QuestRewards.Client(entry.id), {}
                for _, kind in ipairs({"fixed", "choices"}) do
                    for _, item in ipairs(info[kind] or {}) do
                        item.upgrade = S.settings.showRewardComparison ~= false and addon.RewardComparison.IsUpgrade(item) or nil
                        list[#list + 1] = item
                    end
                end
                return list
            end,
            note = function(entry) return entry.kind == "quest" and addon.GetQuestNoteText(entry.id) or nil end,
            hearth = function()
                if S.insights.hearthText and F.SessionTime() - (S.insights.hearthAt or 0) < 600 then return S.insights.hearthText end
            end,
            help = function(entry)
                local id = entry.id
                -- Offers: should you accept it? (verdict and reason)
                if entry.kind == "offer" then
                    local offer = entry.offer or {}
                    local verdict, _, reason = addon.ZoneAdvice.Pickup({id = id, level = offer.level, xp = offer.xp,
                        tag = offer.special and "dungeon" or offer.group and "group" or nil},
                        {level = addon.Client.Level(), grouped = IsInGroup ~= nil and IsInGroup() == true})
                    return L.PickupLine:format(addon.ZoneAdvice.VerdictText(verdict), L["PickupReason_" .. reason])
                end
                if helpCache[id] == nil then
                    local ok, text = pcall(addon.ZoneAtlas.QuestHelp, addon.ZoneAtlas.QuestieSource(C_QuestLog), id)
                    helpCache[id] = ok and text or false
                end
                -- Danger first, then how to do it, then reputation.
                local lines = {}
                local danger = entry.quest and addon.Comfort.DangerText(entry.quest, addon.Client.Level())
                if danger then lines[#lines + 1] = addon.UI.Theme.Text("warning", danger) end
                if helpCache[id] then lines[#lines + 1] = helpCache[id] end
                local reputation = F.ReputationLine and F.ReputationLine(id)
                if reputation then lines[#lines + 1] = reputation end
                return #lines > 0 and table.concat(lines, "\n") or nil
            end,
            why = function(entry)
                if entry.kind == "offer" then
                    return entry.offer.objectiveZone and L.PickupTargetShort:format(entry.offer.objectiveZone) or L.OfferTargetUnknown
                end
                return addon.DescribeQuest(entry.quest, S.questMeasurements and S.questMeasurements[entry.id], true)
            end}
    end

    -- /fqn check ui: every page and Zones view once, invisible; errors are listed.
    function F.RunUISelfTest(waited)
        if InCombatLockdown and InCombatLockdown() then addon.Notice(L.CombatMap) return end
        if S.uiCheckWaiting then return end
        -- After a reload the zone overview is empty: build it first, then continue by itself.
        local runner = not waited and F.AtlasRunner and F.AtlasRunner()
        if runner and not runner.zones and not runner.error and C_Timer and C_Timer.After
            and addon.ZoneAtlas.QuestieSource(C_QuestLog) then
            S.uiCheckWaiting = true
            addon.Notice(L.UITestBuilding)
            local tries = 0
            local function Poll()
                tries = tries + 1
                if runner.zones or runner.error or tries >= 120 then
                    S.uiCheckWaiting = nil
                    F.RunUISelfTest(true)
                    return
                end
                C_Timer.After(.5, Poll)
            end
            C_Timer.After(.5, Poll)
            return
        end
        local hub = addon.UI.ToolHub
        if not (hub and hub.groups) then return end
        local wasShown = hub.root and hub.root:IsShown()
        local previous = hub.key
        local steps = {}
        local function Step(label, run) steps[#steps + 1] = {label = label, run = run} end
        for _, group in ipairs(hub.groups) do
            for _, page in ipairs(group.pages) do
                if page.key ~= "details" then
                    Step(page.key, function()
                        if hub.root then hub.root:SetAlpha(0) end
                        hub.Open(page.key)
                    end)
                end
            end
        end
        -- Zones page: every filter, then every zone and dungeon in the detail panel.
        Step("zones:filters", function()
            F.ShowZones()
            local zonesPage = S.atlasPage
            for _, filter in ipairs({"fit", "open", "all", "dungeons"}) do
                zonesPage.filter, zonesPage.offset = filter, 0
                zonesPage:Refresh()
            end
            zonesPage.filter = "fit"
        end)
        local zones = S.atlasRunner and S.atlasRunner.zones or {}
        for _, zone in ipairs(zones) do
            Step("zones:" .. tostring(zone.name), function() S.atlasPage:ShowZone(zone, addon.Client.Level()) end)
        end
        -- Navigator in every quiet situation: the objectives its profile promises, no overlaps.
        local tracker = S.tracker
        for _, mode in ipairs({{"combat", "SetCombatView", "quietCombatView"}, {"riding", "SetMountedView", "quietRideView"},
            {"flight", "SetFlightView", "quietFlightView"}, {"instance", "SetInstanceView", "quietInstanceView"}}) do
            Step("navigator:" .. mode[1], function()
                if not (tracker and tracker[mode[2]]) then return end
                tracker[mode[2]](tracker, true)
                local ok, problem = pcall(addon.UISelfTest.CheckGoals, tracker.goalRows,
                    addon.TrackerPresentation.QuietLevel(S.settings, mode[3]), S.settings.allGoals)
                tracker[mode[2]](tracker, false)
                if not ok then error(problem, 0) end
            end)
        end
        -- Next up: every entry in the detail panel.
        local ok, built = pcall(function() return addon.NextUp.Build(F.NextUpInput()) end)
        for _, section in ipairs(ok and built or {}) do
            for _, entry in ipairs(section.entries or {}) do
                Step("next:" .. tostring(entry.title or entry.id), function()
                    addon.ShowNextUp(F.NextUpInput, {}, entry.id)
                end)
            end
        end
        local results = addon.UISelfTest.Run(steps)
        if hub.root then hub.root:SetAlpha(1) end
        if wasShown and previous then hub.Open(previous) elseif hub.root then hub.root:Hide() end
        -- Zones the world map cannot draw (their Map button falls back to the parent map).
        local undrawable = {}
        for _, zone in ipairs(zones) do
            -- Dungeons and raids never have a world map image of their own: only outdoor zones count.
            if not zone.dungeon and zone.mapID and addon.Client.ShowableMap(zone.mapID) ~= zone.mapID then undrawable[#undrawable + 1] = zone.name end
        end
        local notes = {}
        if #zones == 0 then notes[#notes + 1] = L.UITestNoZones end
        if #undrawable > 0 then notes[#notes + 1] = L.UITestMaps:format(#undrawable, table.concat(undrawable, ", ", 1, math.min(8, #undrawable))) end
        local text = addon.UISelfTest.Describe(results, notes)
        addon.ShowTextWindow("uitest", text, L.UITestTitle, L.UITestHelp)
        return results
    end

    function addon.ConfigureUXHub()
        addon.UI.ToolHub.Configure({
            next = function() addon.ShowNextUp(F.NextUpInput, {guide = F.SelectQuest, map = F.OpenQuestMap, offerMap = F.OpenOfferMap, note = function(id) addon.OpenQuestNote(id) end, menu = F.OpenQuestMenu}) end,
            search = function()
                local hub = addon.UI.ToolHub
                addon.ShowSearch(hub.searchQuery, {
                    quests = function() return addon.NextUp.Build(F.NextUpInput()) end,
                    commands = function() return addon.Commands.Visible(S.settings.simpleNavigator == true) end,
                    settings = function() return addon.SettingsController.catalog or {} end,
                }, {
                    quest = function(entry)
                        addon.ShowNextUp(F.NextUpInput, {guide = F.SelectQuest, map = F.OpenQuestMap, offerMap = F.OpenOfferMap, note = function(id) addon.OpenQuestNote(id) end, menu = F.OpenQuestMenu}, entry.id)
                    end,
                    command = function(entry) entry.run("") end,
                    setting = function(entry)
                        F.OpenSettings()
                        local window = addon.UI.QuickSettingsWindow
                        if window and window.search then window.search:SetText(entry.name) end
                    end,
                })
            end,
            finder = function() addon.OpenWorkspace("finder") end, tour = function() addon.OpenWorkspace("tour") end,
            details = function() if S.tracker and S.tracker.OpenDetails then S.tracker:OpenDetails() end end,
            notes = F.ShowNotepad, feedback = F.ShowFeedback, automatic = F.ShowPlanning, zones = function() F.ShowZones() end,
            chains = function() F.ShowChains() end, notices = function() addon.ShowNotices() end,
            advice = function() F.ShowAdvicePage() end, road = function() F.ShowRoad() end,
            log = function() F.ShowLog() end,
            mates = function() F.ShowMates() end,
            timeline = function() F.ShowTimeline() end, cockpit = function() F.ShowCockpit() end,
            heat = function() F.ShowHeat() end, whatif = function() F.ShowWhatIf() end, active = function() F.ShowActive() end,
            perf = function() addon.ShowPerfPage() end,
            pace = function() F.ShowPace() end, tonight = function() F.ShowTonight() end, splits = function() F.ShowSplits() end,
            trend = function() F.ShowTrend() end, week = function() F.ShowWeek() end, attune = function() F.ShowAttunements() end,
            guide = function() F.Guide("") end, reputation = function() F.ShowReputation() end, alts = function() F.ShowCharacters() end,
            journal = function() F.ShowJournal() end,
            today = function() F.ShowToday() end, find = function() F.ShowFind() end, classquests = function() F.ShowClassQuests() end,
            dungeonquests = function() F.ShowDungeonQuests() end, chapters = function() F.ShowChapters() end, records = function() F.ShowRecords() end,
            guildrace = function() F.ShowGuildRace() end, gathering = function() F.ShowGathering() end,
            dungeonruns = function() F.ShowDungeonRuns() end,
            access = F.ShowAccessManager, detour = function() addon.OpenDetourTools() end,
            session = F.ShowSession, history = function() addon.ShowUndoHistory(addon.Undo) end,
            changes = function()
                addon.ShowAdjustments({
                    changes = function() return addon.Undo and addon.Undo.entries or {} end,
                    feedback = function()
                        return addon.RecommendationFeedback.List(S.temporaryFeedback, addon.QuestLog.Read(C_QuestLog), S.questMeasurements, F.SessionTime())
                    end,
                    access = function()
                        return addon.TravelSupport.ListAccess(S.savedAccessPoints, C_Map, function(id, stored)
                            return type(stored) == "string" and stored or L.QuestNumber:format(id)
                        end)
                    end,
                }, {
                    undo = function() if addon.Undo then return addon.Undo:Undo() end end,
                    removeFeedback = function(entry) F.ClearTemporaryFeedback(entry.id) end,
                    clearFeedback = function() F.ClearTemporaryFeedback() end,
                    showQuest = function(id)
                        addon.ShowNextUp(F.NextUpInput, {guide = F.SelectQuest, map = F.OpenQuestMap, offerMap = F.OpenOfferMap, note = function(id) addon.OpenQuestNote(id) end, menu = F.OpenQuestMenu}, id)
                    end,
                    mapAccess = function(entry) F.OpenRouteStop({target = entry.point}) end,
                    removeAccess = function(entry)
                        local before = addon.UndoHistory.Copy(S.savedAccessPoints[entry.questID] and S.savedAccessPoints[entry.questID][entry.index])
                        addon.TravelSupport.RemoveAccess(S.savedAccessPoints, entry.questID, entry.index)
                        F.RecordAccessChange(entry.questID, entry.index, before)
                        S.passedAccessPoints[entry.questID .. ":" .. entry.index] = nil
                        S.outing = nil
                        F.ScheduleRefresh()
                    end,
                    manageAccess = function() F.ShowAccessManager() end,
                })
            end,
            settings = F.OpenSettings, profiles = F.ShowProfiles,
            share = function() addon.ShowDisplayTransfer(S.settings, addon.SettingsController.catalog) end,
            outing = function() addon.OpenExcursionFromArea(nil, S.insights.excursion ~= nil) end,
            adventure = function() addon.OpenAdventure() end,
            commands = function() addon.ShowCommandMenu(S.settings) end,
            whatsnew = function() addon.ShowReleaseNotes(S.settings, F.AddonVersion()) end,
            help = function() addon.ShowUXHelp({problem = addon.OpenProblemReport, diagnostic = F.ShowDiagnostics,
                guide = function() addon.ShowIntroduction(S.settings) end,
                commands = function() addon.ShowCommandMenu(S.settings) end,
                updates = function() addon.ShowReleaseNotes(S.settings, F.AddonVersion()) end}) end,
        }, {simple = function() return S.settings and S.settings.simpleNavigator == true end, settings = S.settings,
            goal = function() return F.GoalText() end})
    end
end
