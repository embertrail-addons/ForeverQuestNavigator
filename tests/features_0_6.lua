-- Tests for 0.6: UI self-test, travel times, road to 60, locked quests, turn-in round,
-- safe route order, group value, Forever dungeons from the facts, perf page and zone keys.
return function(test, equal, near, mockUI, loadAddon)
    local function Load()
        local frames, createFrame, createFont = mockUI()
        local env = setmetatable({ CreateFrame = createFrame, CreateFont = createFont, UIParent = {},
            GetLocale = function() return "enUS" end, InCombatLockdown = function() return false end }, { __index = _G })
        return loadAddon(env, false), env, frames
    end

    test("UI self-test runs steps protected and lists only the failures", function()
        local ui = Load()
        local results = ui.UISelfTest.Run({
            {label = "ok", run = function() end},
            {label = "broken", run = function() error("Interface/AddOns/ForeverQuestNavigator/UI/X.lua:3: boom\nstack") end},
        })
        equal(#results, 2) equal(results[1].ok, true) equal(results[2].ok, false)
        equal(results[2].error, "UI/X.lua:3: boom")
        local text, failed = ui.UISelfTest.Describe(results, {"note"})
        equal(failed, 1)
        equal(text:match("^[^\n]*"), ui.L.UITestSummary:format(1, 1))
        equal(text:find("-- broken: UI/X.lua:3: boom", 1, true) ~= nil, true)
        equal(text:sub(-4), "note")
    end)

    test("Travel minutes: here, ship to another continent, flight, walk at your pace", function()
        local A = Load().ZoneAdvice
        equal(A.TravelMinutes({here = true}), 0)
        local minutes, kind = A.TravelMinutes({sameContinent = false})
        equal(minutes, A.SHIP_MINUTES + 8) equal(kind, "ship")
        equal(A.TravelMinutes({sameContinent = false, flight = "Gadgetzan"}), A.SHIP_MINUTES + 3)
        minutes, kind = A.TravelMinutes({sameContinent = true, yards = 9000, flight = "Booty Bay"})
        equal(minutes, 6) equal(kind, "flight")
        minutes, kind = A.TravelMinutes({sameContinent = true, yards = 2100})
        equal(minutes, 5) equal(kind, "walk")
        equal(A.TravelMinutes({sameContinent = true, yards = 2100, pace = 700}), 3)
        equal(A.TravelMinutes({sameContinent = true, yards = 0/0}), 6)
    end)

    test("Zone value adds travel details and a bonus for quests of FQN group mates", function()
        local A = Load().ZoneAdvice
        local zone = {id = 5, name = "Tanaris", pickups = {}}
        local alone = A.ZoneValue(zone, {level = 44, current = 1, travel = function() return 6, "flight", "Gadgetzan" end})
        equal(alone.travel.minutes, 6) equal(alone.travel.kind, "flight") equal(alone.travel.node, "Gadgetzan")
        equal(alone.group, 0) equal(alone.xp, 0)
        local grouped = A.ZoneValue(zone, {level = 44, current = 1, group = {[5] = 2}, travel = function() return 6, "flight" end})
        equal(grouped.group, 2)
        equal(grouped.xp, math.floor(2 * A.EstimateXP(44, 44) * .5))
        equal(A.ZoneValue(zone, {level = 44, current = 5}).travel.kind, "here")
    end)

    test("XP between levels uses the Classic table and subtracts what you have", function()
        local F = Load().ZoneFacts
        equal(F.XPBetween(1, 0, 3), 1300)
        equal(F.XPBetween(10, 1000, 12), 15400)
        equal(F.XPBetween(12, 0, 12), 0)
        equal(F.XPBetween(59, 0, 70), 209800)
    end)

    test("Road to 60 lists blocks of levels with zones, dungeons and hours", function()
        local ui = Load()
        local zones = {
            {id = 440, name = "Tanaris", total = 30, completed = 5},
            {id = 357, name = "Feralas", total = 20, completed = 0},
            {id = 1637, name = "Orgrimmar", total = 50, completed = 0},
        }
        local road = ui.ZoneAdvice.Roadmap(zones, {level = 40, xp = 0, maxLevel = 48, perHour = 50000, faction = "Horde"})
        equal(#road, 2) equal(road[1].from, 40) equal(road[1].to, 44) equal(road[2].to, 48)
        for _, block in ipairs(road) do
            for _, zone in ipairs(block.zones) do equal(zone.name ~= "Orgrimmar", true) end
            equal(#block.zones <= 2, true)
        end
        near(road[1].hours, ui.ZoneFacts.XPBetween(40, 0, 44) / 50000, 1e-9)
        equal(#ui.ZoneAdvice.Roadmap(zones, {maxLevel = 60}), 0)
        local row = ui.RoadRow({from = 40, to = 44, zones = {zones[1]}, dungeons = {}, hours = 2.4})
        equal(row.title, ui.L.RoadBlock:format(40, 44) .. "  Tanaris")
        equal(row.chip, ui.L.RoadHours:format(2)) equal(row.zone, zones[1])
        equal(ui.RoadRow({from = 1, to = 5}).title:find(ui.L.RoadNoZone, 1, true) ~= nil, true)
    end)

    test("Turn-in round goes nearest first and leaves the hearthstone stop for last", function()
        local A = Load().ZoneAdvice
        local function D(a, b) return math.abs(a - b) end
        local order, hearth = A.RoundOrder({
            {key = "far", yards = 300, point = 300},
            {key = "near", yards = 50, point = 50},
            {key = "home", yards = 4000, point = 4000},
            {key = "mid", yards = 120, point = 120},
        }, D, {point = 4100, far = 1500})
        equal(table.concat(order, ","), "near,mid,far,home") equal(hearth, "home")
        order, hearth = A.RoundOrder({{key = "a", yards = 9}, {key = "b", yards = 3}})
        equal(table.concat(order, ","), "b,a") equal(hearth, nil)
    end)

    test("Missing pre-quest: a group needs all, a single needs one", function()
        local Atlas = Load().ZoneAtlas
        local done = {[2] = true}
        local fields = {[10] = {preQuestGroup = {1, 2}}, [11] = {preQuestSingle = {3, 2}}, [12] = {preQuestSingle = {3, 4}},
            [1] = {name = "First"}, [3] = {name = "Third"}}
        local source = {field = function(id, name) return fields[id] and fields[id][name] end, completed = function(id) return done[id] end}
        equal(Atlas.MissingPreQuest(source, 10).title, "First")
        equal(Atlas.MissingPreQuest(source, 11), nil)
        equal(Atlas.MissingPreQuest(source, 12).id, 3)
        equal(Atlas.MissingPreQuest({}, 10), nil)
    end)

    test("Safe route order moves a risky stop to the end when the detour is small", function()
        local Tour = Load().TourPlan
        local plan = {stops = {{id = 1}, {id = 2}, {id = 3}}}
        local measurements = {[1] = {marker = 0, yards = 10}, [2] = {marker = 20, yards = 20}, [3] = {marker = 30, yards = 30}}
        local function D(a, b) return math.abs(a - b) end
        local plain = Tour.Preview(plan, measurements, D)
        local safe = Tour.Preview(plan, measurements, D, function(id) return id == 1 end)
        local function Ids(result)
            local ids = {}
            for _, stop in ipairs(result.stops or result) do ids[#ids + 1] = stop.id end
            return table.concat(ids, ",")
        end
        equal(Ids(plain), "1,2,3")
        equal(Ids(safe) ~= "1,2,3", true)
        equal(Ids(safe):sub(-1), "1")
    end)

    test("Forever dungeons Questie does not know are added from the facts", function()
        local F = Load().ZoneFacts
        local list = F.MissingDungeons({}, "Horde")
        equal(#list, #F.dungeons)
        equal(list[1].factOnly, true) equal(list[1].id, -1) equal(type(list[1].recommended), "number")
        local known = F.MissingDungeons({{id = 99, name = F.dungeons[1].name, dungeon = true}}, "Horde")
        equal(#known, #F.dungeons - 1)
        equal(F.StartLevel({id = 1637, name = "Orgrimmar"}), nil)
        equal(F.StartLevel({id = 99999, name = "Riverglades"}), 35)
        equal(F.StartLevel({id = 99998, name = "Nowhere", minLevel = 12}), 12)
    end)

    test("Zone keys from Questie find the new zones by ID on every client language", function()
        local F = Load().ZoneFacts
        equal(#F.Resolve(nil), 0)
        local known = F.Resolve(function(key)
            if key == "THE_RIVERGLADES" then return 9001 end
            if key == "HALL_OF_THANES" then return 9002 end
            if key == "BROKEN" then error("x") end
        end)
        equal(table.concat(known, ","), "Riverglades,Hall of Thanes")
        equal(F.Zone({id = 9001, name = "Les Glades"}).max, 45)
        equal(F.Zone({id = 99997, name = "Mont Hyjal"}).min, 55)
        equal(#F.MissingDungeons({{id = 9002, name = "Salle des thanes", dungeon = true}}, "Horde"), #F.dungeons - 1)
    end)

    test("Perf rows are sorted slowest first and skip empty sections", function()
        local rows = Load().PerfRows({
            render = {total = 10, count = 5, maximum = 4},
            read = {total = 30, count = 10, maximum = 6},
            idle = {total = 0, count = 0},
        })
        equal(#rows, 2) equal(rows[1].name, "read") near(rows[1].mean, 3, 1e-9) equal(rows[2].maximum, 4)
    end)
end
