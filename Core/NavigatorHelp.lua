local _, addon = ...
local L = addon.L
-- Helping a group mate with a quest you do not have: the Group page lists their quests, the
-- arrow leads to the quest's targets from Questie, and you can ask the mate to share it.
-- Installed by Core/Bootstrap.lua with the shared state S and functions F.
addon.NavigatorHelp = {}

function addon.NavigatorHelp.Install(S, F)
    local Help, Sync = addon.GroupHelp, addon.GroupSync

    local function Quest(id, field)
        local db = LibQuestieDB and LibQuestieDB.Quest
        if not (db and type(db[field]) == "function") then return end
        local ok, value = pcall(db[field], id)
        if ok then return value end
    end

    local function Mine()
        local mine = {}
        for _, quest in ipairs(addon.QuestLog.Read(C_QuestLog) or {}) do mine[quest.id] = true end
        return mine
    end

    local function Completed(id)
        local check = C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted or IsQuestFlaggedCompleted
        if not check then return false end
        local ok, done = pcall(check, id)
        return ok and done == true
    end

    -- Mate quests for the Group page with title, level, what your help counts for and
    -- whether you can take the quest too. Second result: group sync is on.
    function F.MateHelpList()
        if not Sync.Showing(S.settings) then return {}, false end
        local list = Help.MateQuests(Sync.peers, Mine())
        local level = addon.Client.Level()
        local source = addon.ZoneAtlas.QuestieSource(C_QuestLog)
        local helping = S.insights.helping
        for _, entry in ipairs(list) do
            entry.title = Quest(entry.id, "name") or L.QuestNumber:format(entry.id)
            entry.level = Quest(entry.id, "questLevel")
            entry.tips = Help.Tips(Quest(entry.id, "objectives"), entry.member, L)
            local missing
            if source then
                local ok, pre = pcall(addon.ZoneAtlas.MissingPreQuest, source, entry.id)
                missing = ok and pre or nil
            end
            entry.take, entry.takeDetail = Help.CanTake({completed = Completed(entry.id), requiredLevel = Quest(entry.id, "requiredLevel"),
                level = level, missing = missing})
            entry.helping = helping ~= nil and helping.member == entry.member and helping.id == entry.id
        end
        return list, true
    end

    -- Questie's targets of a quest (mobs, objects, item droppers) on every map, cached per quest.
    local function Markers(id)
        local cache = S.insights.helpMarkers
        if cache and cache.id == id then return cache.markers end
        local markers = {}
        if addon.QuestieIntegration.IsReady() and addon.DemoData.Goals then
            local ok, _, list = pcall(function()
                return addon.DemoData.Goals(LibQuestieDB, id, QuestieLoader:ImportModule("ZoneDB"), QuestieLoader:ImportModule("Phasing"))
            end)
            if ok and type(list) == "table" then markers = list end
        end
        S.insights.helpMarkers = {id = id, markers = markers}
        return markers
    end

    function F.StopHelp()
        S.insights.helping, S.insights.helpMarkers = nil, nil
        if S.temporaryDetour and S.temporaryDetour.helping then
            S.temporaryDetour, S.detourMeasurement = nil, nil
            if S.tracker then S.tracker:SetDetour(nil) end
        end
        F.ScheduleRefresh()
    end

    function F.StartHelp(entry)
        S.insights.helping = {member = entry.member, id = entry.id, title = entry.title, done = entry.done, total = entry.total, at = 0}
        S.insights.helpMarkers = nil
        if S.temporaryDetour and (S.temporaryDetour.navi or S.temporaryDetour.helping) then
            S.temporaryDetour, S.detourMeasurement = nil, nil
        end
        addon.Notice(L.HelpStarted:format(entry.member, entry.title))
        F.HelpUpdate()
        F.ScheduleRefresh()
    end

    -- While helping (every 3 s): stop when the mate is done or gone, else point the arrow at the
    -- nearest target of the quest. A stop you set yourself keeps priority.
    function F.HelpUpdate()
        local helping = S.insights.helping
        if not helping then return false end
        local quest = Help.Find(Sync.peers, helping.member, helping.id)
        if not quest or (quest.total > 0 and quest.done >= quest.total) then
            addon.Notice((quest and L.HelpDone or L.HelpGone):format(helping.member, helping.title), quest and "success" or nil)
            F.StopHelp()
            return false
        end
        helping.done, helping.total = quest.done, quest.total
        local detour = S.temporaryDetour
        if detour and not detour.helping and not detour.navi then return true end
        local status = L.HelpStatus:format(helping.member, quest.done, quest.total)
        local now = F.SessionTime()
        if detour and detour.helping and now < helping.at + 3 then detour.status = status return true end
        helping.at = now
        local player = F.PlayerWorld()
        local best
        if player then
            best = Help.Nearest(Markers(helping.id), player, function(_, marker)
                local world = addon.QuestLocation.GetMarkerWorldPosition(C_Map, marker)
                return world and world.continent == player.continent and addon.RoutePlanner.Distance(player, world) or nil
            end)
        end
        if best and not (detour and detour.helping and detour.mapID == best.mapID and detour.x == best.x and detour.y == best.y) then
            local point = addon.TemporaryDetour.New(best.mapID, best.x, best.y, L.HelpTarget:format(helping.member, helping.title))
            if point then
                point.helping = true
                S.temporaryDetour, S.detourMeasurement = point, nil
            end
        end
        if S.temporaryDetour and S.temporaryDetour.helping then S.temporaryDetour.status = status end
        return true
    end

    -- Asks the mate to share the quest; their FQN shows a button, they click it themselves.
    function F.AskShare(entry)
        local channel = IsInRaid and IsInRaid() and "RAID" or IsInGroup and IsInGroup() and "PARTY" or nil
        if not (channel and S.settings.groupSync and C_ChatInfo and C_ChatInfo.SendAddonMessage) then
            addon.Notice(L.TourShareNoGroup)
            return false
        end
        local ok = pcall(C_ChatInfo.SendAddonMessage, Sync.PREFIX, Help.EncodeAsk(entry.id, entry.member), channel)
        addon.Notice(ok and L.HelpAsked:format(entry.member, entry.title) or L.TourShareFailed)
        return ok
    end

    -- A mate asks you to share a quest: only when it is meant for you and the quest is in your log.
    function F.ReceiveAsk(sender, text)
        local id, name = Help.DecodeAsk(text)
        local own = UnitName and UnitName("player")
        if not (id and own and F.GroupMembers()[sender]) then return end
        if name ~= own and name:match("^[^-]+") ~= own then return end
        local title
        for _, quest in ipairs(addon.QuestLog.Read(C_QuestLog) or {}) do if quest.id == id then title = quest.title end end
        if not title then return end
        addon.NoticeQueue.Push("shareAsk", 35, function()
            return addon.ShowShareAsk(sender, title, function() addon.QuestShare.Share(id) end)
        end)
    end

    function F.ShowMates()
        addon.ShowMatesPage(F.MateHelpList, {
            help = F.StartHelp, stop = F.StopHelp, ask = F.AskShare, route = F.GroupRoute,
        })
    end
end
