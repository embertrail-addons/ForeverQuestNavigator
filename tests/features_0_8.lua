-- Tests for the navi (flights, hearthstone, learned flight times) and helping group mates.
return function(test, equal, near, mockUI, loadAddon)
    local function Load()
        local frames, createFrame, createFont = mockUI()
        local env = setmetatable({ CreateFrame = createFrame, CreateFont = createFont, UIParent = {},
            GetLocale = function() return "enUS" end, InCombatLockdown = function() return false end,
            GameTooltip = { SetOwner = function() end, SetText = function() end, AddLine = function() end, Show = function() end,
                Hide = function() end, IsOwned = function() return false end } }, { __index = _G })
        return loadAddon(env, false), env, frames
    end
    local A, B = {id = "A", name = "Crossroads", x = 100, y = 0}, {id = "B", name = "Ratchet", x = 4900, y = 0}

    test("Navi walks short ways and flies when the flight master is on the way and it saves enough", function()
        local ui = Load()
        local Route = ui.RoutePlanner
        local player = {x = 0, y = 0}
        equal(Route.Plan({player = player, target = {x = 500, y = 0}, nodes = {A, B}, pace = 7}).kind, "direct")
        local plan = Route.Plan({player = player, target = {x = 5000, y = 0}, nodes = {A, B}, pace = 7})
        equal(plan.kind, "flight") equal(plan.key, "A>B") equal(plan.origin.id, "A") equal(plan.landing.id, "B")
        equal(#plan.steps, 3) equal(plan.steps[1].kind, "walk") equal(plan.steps[2].kind, "fly") equal(plan.steps[3].kind, "walk")
        near(plan.seconds, 100 / 7 + 15 + 4800 * 1.25 / 30 + 100 / 7, 1e-6)
        near(plan.directSeconds, 5000 / 7, 1e-6)
        equal(Route.Describe(plan, ui.L), ui.L.NaviToFlight:format("Crossroads", "Ratchet", 5))
        -- Flight masters far from both ends: walking stays faster.
        local far = {{id = "C", name = "C", x = 2500, y = 3000}, {id = "D", name = "D", x = 2600, y = 3000}}
        equal(Route.Plan({player = player, target = {x = 5000, y = 0}, nodes = far, pace = 7}).kind, "direct")
        -- Not enough saving: a fast mount makes the detour pointless.
        equal(Route.Plan({player = player, target = {x = 1200, y = 0}, nodes = {A, {id = "E", name = "E", x = 1150, y = 0}}, pace = 14}).kind, "direct")
        equal(Route.Describe(Route.Plan({player = player, target = {x = 500, y = 0}, nodes = {}}), ui.L), nil)
    end)

    test("Navi uses a ready hearthstone and keeps the way you follow unless another is clearly faster", function()
        local ui = Load()
        local Route = ui.RoutePlanner
        local player, target = {x = 0, y = 0}, {x = 5000, y = 0}
        local plan = Route.Plan({player = player, target = target, nodes = {A, B}, pace = 7, hearth = {x = 5050, y = 0, name = "Inn"}})
        equal(plan.kind, "hearth") equal(plan.steps[1].kind, "hearth")
        equal(Route.Describe(plan, ui.L), ui.L.NaviHearth:format(1))
        -- Hearth to an inn with a flight master, then fly on.
        local inn = {id = "I", name = "Inn town", x = -6000, y = 0}
        local far = {x = -6000, y = 6000}
        local landing = {id = "L", name = "Landing", x = -6000, y = 5900}
        plan = Route.Plan({player = player, target = far, nodes = {A, inn, landing}, pace = 7, hearth = {x = -6050, y = 0}})
        equal(plan.kind, "flight") equal(plan.steps[1].kind, "hearth") equal(plan.origin.id, "I")
        equal(Route.Describe(plan, ui.L):find("Landing", 1, true) ~= nil, true)
        -- Two almost equal landings: the one you follow stays.
        local B2 = {id = "B2", name = "Ratchet docks", x = 5000, y = 120}
        equal(Route.Plan({player = player, target = target, nodes = {A, B, B2}, pace = 7}).key, "A>B")
        equal(Route.Plan({player = player, target = target, nodes = {A, B, B2}, pace = 7, prefer = "A>B2"}).key, "A>B2")
    end)

    test("Navi learns flight times and the detour factor from your flights", function()
        local ui = Load()
        local Route, store = ui.RoutePlanner, {}
        local seconds, learned = Route.FlightSeconds(A, B, store)
        near(seconds, 15 + 4800 * 1.25 / 30, 1e-6) equal(learned, false)
        equal(Route.Learn(store, A, B, 180), true)
        equal(store.flights["A>B"], 180) near(store.factor, (180 - 15) * 30 / 4800 + 0, 1e-9)
        seconds, learned = Route.FlightSeconds(A, B, store)
        equal(seconds, 180) equal(learned, true)
        equal(Route.Learn(store, A, B, 5), false) equal(Route.Learn(store, A, A, 100), false)
        -- An unknown flight point on the way or near the target is worth picking up.
        local player, target = {x = 0, y = 0}, {x = 5000, y = 0}
        equal(Route.PickUp(player, target, {{id = 9, name = "Camp", x = 2500, y = 200}}).id, 9)
        equal(Route.PickUp(player, target, {{id = 8, name = "Off", x = 2500, y = 900}}), nil)
        equal(Route.PickUp(player, target, {{id = 7, name = "Near", x = 5100, y = 150}}).id, 7)
    end)

    test("Group help lists mates' open quests you lack, current first, and what your help counts for", function()
        local ui = Load()
        local Help, L = ui.GroupHelp, ui.L
        local peers = {
            Anna = {state = {target = 20, quests = {{id = 10, done = 1, total = 3}, {id = 20, done = 0, total = 8}, {id = 30, done = 2, total = 2}}}},
            Ben = {state = {quests = {{id = 40, done = 0, total = 1}, {id = 50, done = 0, total = 1}}}},
        }
        local list = Help.MateQuests(peers, {[50] = true})
        equal(#list, 3) equal(list[1].id, 20) equal(list[1].current, true) equal(list[2].id, 10) equal(list[3].member, "Ben")
        equal(Help.Find(peers, "Anna", 30).done, 2) equal(Help.Find(peers, "Cleo", 30), nil)
        local tips = Help.Tips({{{1}}, {}, {{2}}}, "Anna", L)
        equal(#tips, 2) equal(tips[1], L.HelpKill:format("Anna")) equal(tips[2], L.HelpItem:format("Anna"))
        equal(Help.Tips({nil, {{5}}}, "Anna", L)[1], L.HelpObject:format("Anna"))
        equal(Help.CanTake({completed = true}), "done")
        local state, detail = Help.CanTake({requiredLevel = 20, level = 18})
        equal(state, "level") equal(Help.TakeText(state, detail, L), L.HelpTakeLevel:format(20))
        state, detail = Help.CanTake({level = 20, missing = {id = 5, title = "First"}})
        equal(Help.TakeText(state, detail, L), L.HelpTakeNeeds:format("First"))
        equal(Help.CanTake({level = 20}), "take")
        local id, name = Help.DecodeAsk(Help.EncodeAsk(123, "Anna-Realm"))
        equal(id, 123) equal(name, "Anna-Realm")
        equal(Help.DecodeAsk("H1|x|Anna"), nil) equal(Help.DecodeAsk("H1|5|"), nil) equal(Help.DecodeAsk("T1|5|Anna"), nil)
        local point = Help.Nearest({{v = 5}, {v = 2}, {v = 9}}, nil, function(_, p) return p.v end)
        equal(point.v, 2)
    end)

    test("Group page lists mate quests, starts and stops helping and asks to share takeable quests", function()
        local ui = Load()
        local calls = {}
        local list = {
            {member = "Anna", id = 20, done = 3, total = 8, current = true, title = "Kill boars", level = 12, tips = {"Kills count."},
                take = "take", helping = false},
            {member = "Ben", id = 40, done = 0, total = 1, title = "Old one", level = 11, tips = {}, take = "done", helping = false},
        }
        local page = ui.ShowMatesPage(function() return list, true end, {
            help = function(entry) calls[#calls + 1] = "help:" .. entry.id entry.helping = true end,
            stop = function() calls[#calls + 1] = "stop" list[1].helping = false end,
            ask = function(entry) calls[#calls + 1] = "ask:" .. entry.id end,
        })
        equal(page.banner.label.text, ui.L.MatesPick) equal(page.sections[1].rows[1].chip.label.text, "3/8")
        equal(page.sections[2].rows[1].data.entry.id, 20) equal(page.sections[2].rows[2]:IsShown(), false)
        equal(page.stop:IsShown(), false)
        page.sections[1].rows[1].scripts.OnClick(page.sections[1].rows[1])
        equal(page.banner.label.text, ui.L.HelpBanner:format("Anna", "Kill boars", 3, 8))
        assert(page.help.text:find("Kills count.", 1, true)) equal(page.stop:IsShown(), true)
        equal(page.sections[1].rows[1].chip.label.text, ui.L.HelpActiveChip)
        page.sections[2].rows[1].scripts.OnClick(page.sections[2].rows[1])
        page.sections[1].rows[1].scripts.OnClick(page.sections[1].rows[1])
        equal(table.concat(calls, ","), "help:20,ask:20,stop")
        page.source = function() return {}, false end page:Refresh()
        equal(page.banner.label.text, ui.L.MatesNeedSync)
        local ask = ui.ShowShareAsk("Anna", "Kill boars", function() calls[#calls + 1] = "shared" end)
        ask.share.scripts.OnClick(ask.share)
        equal(calls[#calls], "shared")
    end)

    test("Navi wiring: stop at the flight master, flight map mark, learned flight and help ending", function()
        local ui, env = Load()
        local player = {x = .10, y = .10}
        local clock = 100
        env._G = env
        env.CreateVector2D = function(x, y) return {x = x, y = y} end
        env.Enum = {UIMapType = {Continent = 2, Zone = 3}}
        env.C_Map = {
            GetBestMapForUnit = function() return 1 end,
            GetPlayerMapPosition = function() return {x = player.x, y = player.y} end,
            GetWorldPosFromMapPos = function(_, position) return 1, {x = position.x * 10000, y = position.y * 10000} end,
            GetMapInfo = function(id) return id == 1 and {mapType = 3, parentMapID = 2} or {mapType = 2, parentMapID = 0} end,
        }
        env.C_TaxiMap = {GetTaxiNodesForMap = function(id)
            equal(id, 2)
            return {{nodeID = 1, name = "Crossroads", position = {x = .11, y = .10}, isUndiscovered = false},
                {nodeID = 2, name = "Ratchet", position = {x = .59, y = .10}, isUndiscovered = false},
                {nodeID = 3, name = "Camp", position = {x = .35, y = .11}, isUndiscovered = true}}
        end}
        env.GetTime = function() return clock end
        env.ForeverQuestNavigatorDB = {}
        local notices = {}
        ui.Notice = function(text) notices[#notices + 1] = text end
        local quest = {id = 7}
        local S = {flight = {active = false}, settings = {}, insights = {}, shownQuests = {quest},
            questMeasurements = {[7] = {yards = 5000, marker = {mapID = 1, x = .60, y = .10}}},
            tracker = {SetDetour = function() end}}
        local now = 0
        local F = {SessionTime = function() return now end, ScheduleRefresh = function() end}
        ui.NavigatorNavi.Install(S, F)
        ui.NavigatorHelp.Install(S, F)
        F.NaviUpdate()
        local detour = S.temporaryDetour
        assert(detour and detour.navi, "stop at the flight master")
        equal(detour.nodeID, 1) equal(detour.mapID, 2) equal(detour.name, ui.L.NaviFlightMaster:format("Crossroads"))
        equal(detour.status, ui.L.NaviToFlight:format("Crossroads", "Ratchet", 5))
        equal(notices[1], ui.L.NaviPickUp:format("Camp"))
        -- Flight map: the landing point is named and marked.
        env.NumTaxiNodes = function() return 2 end
        env.TaxiNodeName = function(index) return index == 1 and "Crossroads" or "Ratchet" end
        env.TaxiButton2 = env.CreateFrame("Button")
        F.NaviTaxiOpened()
        equal(notices[#notices], ui.L.NaviChooseFlight:format("Ratchet", 4))
        assert(S.insights.naviGlow and S.insights.naviGlow:IsShown())
        F.NaviTaxiClosed() equal(S.insights.naviGlow:IsShown(), false)
        -- Take-off at Crossroads, landing at Ratchet after three minutes: remembered for next time.
        player = {x = .11, y = .10}
        F.NaviFlightChanged(true)
        equal(S.temporaryDetour, nil)
        player, clock = {x = .59, y = .10}, 280
        F.NaviFlightChanged(false)
        equal(env.ForeverQuestNavigatorDB.navi.flights["1>2"], 180)
        -- Near the target the navi gives way to the plain arrow.
        S.questMeasurements[7].yards = 300
        now = 10 F.NaviUpdate() equal(S.temporaryDetour, nil)
        -- Removing the stop by hand turns the navi off for this quest only.
        S.insights.naviOff = 7 now = 15 F.NaviUpdate() equal(S.temporaryDetour, nil) equal(S.insights.navi, nil)
        S.shownQuests = {{id = 8}} S.questMeasurements[8] = S.questMeasurements[7]
        player = {x = .10, y = .10} S.questMeasurements[7].yards = 5000
        now = 16 F.NaviUpdate() equal(S.insights.naviOff, nil) assert(S.temporaryDetour and S.temporaryDetour.navi)
        -- Turned off: no navi at all.
        S.settings.naviFlights = false S.questMeasurements[7].yards = 5000 player = {x = .10, y = .10}
        now = 20 F.NaviUpdate() equal(S.temporaryDetour, nil) equal(S.insights.navi, nil)
        -- Helping ends when the mate finished the quest or left the group.
        ui.GroupSync.Reset()
        ui.GroupSync.peers.Anna = {state = {quests = {{id = 20, done = 8, total = 8}}}}
        S.insights.helping = {member = "Anna", id = 20, title = "Kill boars", at = 0}
        equal(F.HelpUpdate(), false) equal(S.insights.helping, nil)
        equal(notices[#notices], ui.L.HelpDone:format("Anna", "Kill boars"))
        S.insights.helping = {member = "Ben", id = 20, title = "Kill boars", at = 0}
        equal(F.HelpUpdate(), false) equal(notices[#notices], ui.L.HelpGone:format("Ben", "Kill boars"))
        ui.GroupSync.Reset()
    end)

    test("Main window lists the Group page under Next and the mates command exists", function()
        local ui = Load()
        ui.UI.ToolHub.Configure({}, {})
        equal(ui.UI.ToolHub.pages.mates.group.key, "next")
    end)
end
