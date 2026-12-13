local _, addon = ...
local L = addon.L
-- Discovery (logic in Core/Discovery.lua): items in your bags that start a quest, failed quests
-- back to their giver, gathering spots on the map, dungeon runs and gold per hour while levelling.
-- Installed by Core/Bootstrap.lua with the shared state S and functions F.
addon.NavigatorDiscovery = {}

function addon.NavigatorDiscovery.Install(S, F)
    local state = {told = {}, loot = {}}
    local function On(key) return S.settings[key] ~= false end
    local function Now() return F.SessionTime() end
    local function Clock() return GetServerTime and GetServerTime() or Now() end
    local function Store(key)
        local character = ForeverQuestNavigatorCharacterDB
        if type(character) ~= "table" then return nil end
        if type(character[key]) ~= "table" then character[key] = {} end
        return character[key]
    end
    local function Source() return addon.ZoneAtlas.QuestieSource(C_QuestLog) end
    local function Duration(seconds) return addon.Splits.Clock(seconds) end
    local function Title(id)
        local source = Source()
        local ok, name = pcall(function() return source and source.field(id, "name") end)
        return ok and type(name) == "string" and name or L.QuestNumber:format(id)
    end
    local function PlayerPoint()
        local mapID = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
        local own = mapID and addon.Client.MapPosition(mapID)
        return own and {mapID = mapID, x = own.x, y = own.y} or nil
    end
    local function SetDetour(point, name)
        local detour = point and addon.TemporaryDetour.New(point.mapID, point.x, point.y, name)
        if detour then S.temporaryDetour, S.detourMeasurement = detour, nil if F.ScheduleRefresh then F.ScheduleRefresh() end end
        return detour ~= nil
    end
    local function Shown(name) local frame = _G[name] return type(frame) == "table" and frame.IsShown and frame:IsShown() or false end

    ---------------------------------------------------------------------------------------
    -- Items that start a quest.
    local function InLog(id)
        local ok, index = pcall(function() return C_QuestLog and C_QuestLog.GetLogIndexForQuestID and C_QuestLog.GetLogIndexForQuestID(id) end)
        return ok and type(index) == "number" and index > 0
    end
    local function Done(id)
        local check = C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted or IsQuestFlaggedCompleted
        local ok, done = pcall(function() return check and check(id) end)
        return ok and done == true
    end
    local function BagItems()
        local api, items = F.BagAPI and F.BagAPI(), {}
        if not api then return items end
        for bag = 0, 4 do
            for slot = 1, api.slots(bag) or 0 do
                local item = api.item(bag, slot)
                local id = item and type(item.link) == "string" and tonumber(item.link:match("item:(%d+)"))
                if id then items[#items + 1] = {itemID = id, link = item.link} end
            end
        end
        return items
    end
    function F.StartItems()
        local source = Source()
        if not (source and source.item) then return {} end
        return addon.StartItems.Find(BagItems(), function(id) return source.item(id, "startQuest") end,
            function(id) return Done(id) or InLog(id) end)
    end
    local function ItemName(entry) return entry.link or ("item:" .. entry.itemID) end
    local function CheckStartItems()
        if not On("questStartItems") then return end
        for _, entry in ipairs(F.StartItems()) do
            if not state.told[entry.itemID] then
                state.told[entry.itemID] = true
                addon.Hint("questStartItems", L.StartItemFound:format(ItemName(entry), Title(entry.questID)), "success")
            end
        end
    end
    local function MerchantWarning()
        if not On("questStartItems") then return end
        local names = {}
        for _, entry in ipairs(F.StartItems()) do names[#names + 1] = ItemName(entry) end
        if #names > 0 then addon.Hint("questStartItems", L.StartItemMerchant:format(table.concat(names, ", ")), "warning", true) end
    end

    ---------------------------------------------------------------------------------------
    -- Failed quests: back to the giver to take it again.
    local function CheckFailed()
        local fresh, now = addon.FailedQuests.New(state.failed, S.eligibleQuests)
        local first = state.failed == nil
        state.failed = now
        if first or not On("failedQuests") then return end
        for _, quest in ipairs(fresh) do
            local giver = F.QuestGiver and F.QuestGiver(quest.id)
            local title = quest.title or Title(quest.id)
            if giver and giver.point and addon.Ask then
                addon.Ask("failedQuests", L.QuestFailedTitle, L.QuestFailedText:format(title, giver.name or "?"), L.QuestFailedButton, function()
                    SetDetour(giver.point, giver.name) addon.Notice(L.AttuneGoing:format(giver.name or "?", title), "success")
                end)
            else
                addon.Hint("failedQuests", L.QuestFailedText:format(title, giver and giver.name or "?"), "warning")
            end
        end
    end

    ---------------------------------------------------------------------------------------
    -- Gathering spots: where you picked herbs and mined ore, on the world map and a page.
    local GATHER = {herb = 2366, ore = 2575}
    local function GatherKind(spellID)
        if not (GetSpellInfo and type(spellID) == "number") then return nil end
        local name = GetSpellInfo(spellID)
        if not name then return nil end
        for kind, id in pairs(GATHER) do if GetSpellInfo(id) == name then return kind end end
        return nil
    end
    local function Gathered(spellID)
        if not On("gathering") then return end
        local kind = GatherKind(spellID)
        local point = kind and PlayerPoint()
        local store = point and Store("gathering")
        if store then addon.GatherSpots.Add(store, kind, point, Clock()) end
    end
    function F.GatherSpotsOn(mapID)
        if not On("gathering") then return nil end
        local character = ForeverQuestNavigatorCharacterDB
        local store = type(character) == "table" and character.gathering
        local list = store and addon.GatherSpots.OnMap(store, mapID)
        return list and #list > 0 and list or nil
    end
    local function MapName(mapID)
        local info = C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(mapID)
        return type(info) == "table" and info.name or tostring(mapID)
    end
    function F.ShowGathering()
        return addon.ShowReport("gathering", L.GatherTitle, function()
            local store = Store("gathering") or {}
            local blocks = {{kind = "text", text = L.GatherHelp, muted = true}}
            local list = addon.GatherSpots.Summary(store)
            local top = list[1] and list[1].total or 0
            for _, entry in ipairs(list) do
                local parts = {}
                if entry.herb > 0 then parts[#parts + 1] = L.GatherHerbs:format(entry.herb) end
                if entry.ore > 0 then parts[#parts + 1] = L.GatherOre:format(entry.ore) end
                local name = MapName(entry.mapID)
                blocks[#blocks + 1] = {kind = "row", title = name, detail = table.concat(parts, " · "), fraction = top > 0 and entry.total / top or nil,
                    tooltip = L.GatherRowHelp, run = function()
                        local spot = addon.GatherSpots.Best(store, entry.mapID)
                        if spot and SetDetour(spot, L.GatherSpot) then addon.Notice(L.GatherGoing:format(name, spot.n), "success") end
                    end}
            end
            if #list == 0 then blocks[#blocks + 1] = {kind = "text", text = L.GatherNone} end
            return {blocks = blocks}
        end)
    end

    ---------------------------------------------------------------------------------------
    -- Dungeon runs: time, quests, blue items and deaths; a card when you leave.
    local function Instance()
        if not IsInInstance then return nil end
        local inside, kind = IsInInstance()
        if not inside or kind ~= "party" then return nil end
        local name = GetInstanceInfo and GetInstanceInfo()
        return type(name) == "string" and name ~= "" and name or (GetRealZoneText and GetRealZoneText()) or nil
    end
    local function Ghost() return UnitIsDeadOrGhost and UnitIsDeadOrGhost("player") == true end
    local function FinishRun(store, run, at)
        store.current = nil
        local done, record = addon.DungeonRuns.Finish(store, run, at)
        if done and On("dungeonRuns") then
            addon.Hint("dungeonRuns", L.RunDone:format(done.name, Duration(done.seconds), done.quests, done.items, done.deaths), "success")
            if record then addon.Hint("dungeonRuns", L.RunRecord:format(done.name, Duration(done.seconds)), "success") end
        end
    end
    local function CheckInstance()
        local store = Store("dungeonRuns")
        if not store then return end
        local name, now, run = Instance(), Clock(), store.current
        if run and name ~= run.name then
            if name == nil and Ghost() then return end -- corpse run: the run goes on
            FinishRun(store, run, name and (run.last or now) or now)
            run = nil
        end
        if name and not run then store.current = addon.DungeonRuns.Start(name, addon.Client.Level(), now) end
        if store.current then store.current.last = now end
    end
    local function CountRun(kind, value)
        local store = Store("dungeonRuns")
        if store and store.current and Instance() == store.current.name then addon.DungeonRuns.Count(store.current, kind, value) end
    end
    function F.ShowDungeonRuns()
        return addon.ShowReport("dungeonruns", L.RunsTitle, function()
            local store = Store("dungeonRuns") or {}
            local blocks = {{kind = "text", text = L.RunsHelp, muted = true}}
            if store.current then
                blocks[#blocks + 1] = {kind = "row", title = store.current.name, chip = L.GuideNow, chipRole = "accent",
                    detail = L.RunDetail:format(Duration(Clock() - store.current.start), store.current.quests, store.current.items, store.current.deaths)}
            end
            local names = {}
            for name in pairs(type(store.best) == "table" and store.best or {}) do names[#names + 1] = name end
            table.sort(names)
            if #names > 0 then blocks[#blocks + 1] = {kind = "section", text = L.RunsBest, count = #names} end
            for _, name in ipairs(names) do
                blocks[#blocks + 1] = {kind = "row", title = name, chip = Duration(store.best[name]), chipRole = "success"}
            end
            local list = type(store.list) == "table" and store.list or {}
            if #list > 0 then blocks[#blocks + 1] = {kind = "section", text = L.RunsLast, count = #list} end
            for index = #list, math.max(1, #list - 14), -1 do
                local run = list[index]
                blocks[#blocks + 1] = {kind = "row", title = run.name, detail = L.RunDetail:format(Duration(run.seconds or 0), run.quests or 0, run.items or 0, run.deaths or 0),
                    chip = run.from and L.SplitsLevel:format(run.from) or nil, chipRole = "muted"}
            end
            if not store.current and #list == 0 then blocks[#blocks + 1] = {kind = "text", text = L.RunsNone} end
            return {blocks = blocks}
        end)
    end

    ---------------------------------------------------------------------------------------
    -- Gold per hour while levelling: money you gain (not at merchants, mail, trade or the
    -- auction house) plus the vendor value of looted items, over the time you play.
    local function AtCap()
        local level, cap = addon.Client.Level(), GetMaxPlayerLevel and GetMaxPlayerLevel() or 60
        return level ~= nil and level >= cap
    end
    local function Trading() return Shown("MerchantFrame") or Shown("MailFrame") or Shown("TradeFrame") or Shown("AuctionFrame") end
    local function GoldStore() return Store("goldRate") end
    local function AddGold(seconds, copper)
        local store, band = GoldStore(), addon.GoldRate.Band(addon.Client.Level())
        if store and band and not AtCap() then addon.GoldRate.Add(store, band, seconds, copper) end
    end
    local function SampleMoney()
        local money = GetMoney and GetMoney() or nil
        local last, now = state.money, Now()
        state.money = {at = now, value = money}
        if not (last and money and last.value) then return end
        local away = (UnitIsAFK and UnitIsAFK("player")) or (UnitOnTaxi and UnitOnTaxi("player"))
        local gained = money - last.value
        AddGold(away and 0 or math.min(now - last.at, 60), (gained > 0 and not Trading()) and gained or 0)
    end
    local function LootOpened()
        state.loot = {}
        if not (GetNumLootItems and GetLootSlotInfo) then return end
        for slot = 1, GetNumLootItems() do
            local _, _, quantity, _, quality = GetLootSlotInfo(slot)
            local link = GetLootSlotLink and GetLootSlotLink(slot)
            local price = link and GetItemInfo and select(11, GetItemInfo(link))
            state.loot[slot] = {value = (type(price) == "number" and price or 0) * (type(quantity) == "number" and quantity or 1),
                quality = type(quality) == "number" and quality or 0, item = link ~= nil}
        end
    end
    local function LootTaken(slot)
        local entry = state.loot[slot]
        state.loot[slot] = nil
        if not entry then return end
        if entry.value > 0 then AddGold(0, entry.value) end
        if entry.item and entry.quality >= 3 then CountRun("item") end
    end
    function F.GoldLine()
        if not On("goldRate") or AtCap() then return nil end
        local level = addon.Client.Level()
        local band = addon.GoldRate.Band(level)
        local copper = band and addon.GoldRate.PerHour(GoldStore(), band)
        if not copper then return nil end
        return L.GoldLine:format(addon.TrainerCosts.Money(copper), band * 10 + 1, band * 10 + 10)
    end

    ---------------------------------------------------------------------------------------
    function F.DiscoveryTick()
        local now = Now()
        if state.tickAt and now - state.tickAt < 5 then return end
        state.tickAt = now
        CheckFailed()
        if state.bagsDirty then state.bagsDirty = nil CheckStartItems() end
        if On("goldRate") then SampleMoney() end
        local store = Store("dungeonRuns")
        if store and store.current and Instance() == store.current.name then store.current.last = Clock() end
    end
    function F.DiscoveryFrame() return state.events end
    function F.StartDiscovery()
        if state.events or not CreateFrame then return end
        -- The world map draws the spots (UI/CanvasMarkers.lua), also without a target.
        if addon.CanvasMarkers then addon.CanvasMarkers.GatherSpots = function(mapID) return F.GatherSpotsOn(mapID) end end
        local events = CreateFrame("Frame")
        state.events = events
        for _, event in ipairs({"PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA", "BAG_UPDATE_DELAYED", "MERCHANT_SHOW",
            "UNIT_SPELLCAST_SUCCEEDED", "QUEST_TURNED_IN", "PLAYER_DEAD", "PLAYER_LEVEL_UP", "LOOT_OPENED", "LOOT_SLOT_CLEARED"}) do
            pcall(events.RegisterEvent, events, event)
        end
        events:SetScript("OnEvent", addon.ErrorLog.Wrap("discovery", function(_, event, a, _, c)
            if event == "PLAYER_ENTERING_WORLD" or event == "ZONE_CHANGED_NEW_AREA" then CheckInstance() state.bagsDirty = true
            elseif event == "BAG_UPDATE_DELAYED" then state.bagsDirty = true
            elseif event == "MERCHANT_SHOW" then MerchantWarning()
            elseif event == "UNIT_SPELLCAST_SUCCEEDED" then if a == "player" then Gathered(c) end
            elseif event == "QUEST_TURNED_IN" then CountRun("quest")
            elseif event == "PLAYER_DEAD" then CountRun("death")
            elseif event == "PLAYER_LEVEL_UP" then CountRun("level", a)
            elseif event == "LOOT_OPENED" then LootOpened()
            elseif event == "LOOT_SLOT_CLEARED" then LootTaken(a) end
        end))
    end
end
