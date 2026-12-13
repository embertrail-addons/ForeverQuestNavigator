local _, addon = ...
local L = addon.L
-- What players love in other addons, done FQN's way (logic in Core/Toolkit.lua): the guide
-- from your fastest character and imported text guides, /way, safety (escape way, adds,
-- runners, death recap), old spell ranks, weapon skills, talent points, mail, merchant
-- comfort, the reward's value, the quest window summary, the one-key flight, the streamer
-- bar, a data broker feed, gold and reputation at the level cap and attunement chains.
-- Installed by Core/Bootstrap.lua with the shared state S and functions F.
addon.NavigatorToolkit = {}

function addon.NavigatorToolkit.Install(S, F)
    local state = {told = {}, trail = {}, hits = {}, skills = {}, used = {}}
    local function Now() return F.SessionTime() end
    local function Clock() return GetServerTime and GetServerTime() or nil end
    local function On(key) return S.settings[key] ~= false end
    local function Character()
        local character = ForeverQuestNavigatorCharacterDB
        if type(character) ~= "table" then return nil end
        if type(character.endgame) ~= "table" then character.endgame = {} end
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
        local metric = a and b and addon.QuestLocation.GetDistanceMetric(C_Map, a)
        if not metric then return nil end
        -- Each point on its own map (world coordinates); nil across continents.
        return metric({mapID = a.mapID, x = a.x, y = a.y}, {mapID = b.mapID or a.mapID, x = b.x, y = b.y})
    end
    local function Done(id)
        local check = C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted or IsQuestFlaggedCompleted
        return check ~= nil and check(id) == true
    end
    local function LogSet()
        local set = {}
        for _, quest in ipairs(S.eligibleQuests or {}) do set[quest.id] = quest end
        return set
    end
    local function Source() return addon.ZoneAtlas.QuestieSource(C_QuestLog) end
    local function QuestName(id)
        local source = Source()
        if not source then return L.QuestNumber:format(id) end
        local ok, name = pcall(source.field, id, "name")
        return ok and type(name) == "string" and name or L.QuestNumber:format(id)
    end
    local function Plain(value)
        if type(value) ~= "number" or (issecretvalue and issecretvalue(value)) then return nil end
        return value
    end
    local function Health(unit)
        local health = unit == "player" and UnitHealth and Plain(UnitHealth("player")) or addon.Client.Value(UnitHealth, unit)
        local maximum = unit == "player" and UnitHealthMax and Plain(UnitHealthMax("player")) or addon.Client.Value(UnitHealthMax, unit)
        return health and maximum and maximum > 0 and health / maximum or nil, maximum
    end
    local function SetDetour(point, name)
        local detour = addon.TemporaryDetour.New(point.mapID, point.x, point.y, name)
        if detour then S.temporaryDetour, S.detourMeasurement = detour, nil if F.ScheduleRefresh then F.ScheduleRefresh() end end
        return detour ~= nil
    end
    -- Who starts a quest and where they stand (Questie): {name, point} or nil.
    function F.QuestGiver(id)
        local source = Source()
        if not (source and id) then return nil end
        local ok, by = pcall(source.field, id, "startedBy")
        local npc = ok and type(by) == "table" and type(by[1]) == "table" and by[1][1]
        if not npc then return nil end
        local fine, name = pcall(source.npc, npc, "name")
        local found, spawns = pcall(source.npc, npc, "spawns")
        local point = found and addon.Attunements.GiverPoint(spawns, function(area)
            local okMap, mapID = pcall(source.uiMap, area)
            return okMap and mapID or nil
        end, function(area)
            if not source.entrance then return nil end
            local okDoor, door = pcall(source.entrance, area)
            return okDoor and door or nil
        end)
        return {name = fine and type(name) == "string" and name or nil, point = point or nil}
    end
    -- A quest in the log is selected (FQN guides to its objectives); otherwise the arrow
    -- points to its quest giver.
    function F.GoToQuest(id)
        if LogSet()[id] and F.SelectQuest then F.SelectQuest(id) addon.Notice(L.AttuneSelected:format(QuestName(id)), "success") return true end
        local giver = F.QuestGiver(id)
        if giver and giver.point and SetDetour(giver.point, giver.name or QuestName(id)) then
            addon.Notice(L.AttuneGoing:format(giver.name or QuestName(id), QuestName(id)) .. (giver.point.dungeon and (" " .. L.AttuneInDungeon) or ""), "success")
            return true
        end
        addon.Notice(L.AttuneNoPoint:format(QuestName(id)), "warning")
        return false
    end
    local Money = function(copper) return addon.TrainerCosts.Money(copper) end

    ---------------------------------------------------------------------------------------
    -- Guides: your fastest character, and imported text guides.
    local function GhostSteps(zone, limit)
        if not On("ghostGuide") then return nil end
        local records, me = Account("alts"), Me()
        local inLog = LogSet()
        local filtered = {}
        for key, record in pairs(records or {}) do
            if type(record) == "table" and type(record.quests) == "table" then
                local quests = {}
                for _, entry in ipairs(record.quests) do if not zone or entry.zone == zone then quests[#quests + 1] = entry end end
                filtered[key] = {faction = record.faction, name = record.name, quests = quests}
            end
        end
        return addon.GhostGuide.Next(filtered, me, Done, function(id) return inLog[id] ~= nil end, limit)
    end
    local function GhostLine()
        local free = S.questCapacity and S.questCapacity.free or 0
        if free <= 0 then return nil end
        local zone = S.playerZoneID and F.ZoneOf and F.ZoneOf(S.playerZoneID) or S.playerZoneID
        local ids, name = GhostSteps(zone, 1)
        return ids and ids[1] and L.GhostGuideLine:format(name, QuestName(ids[1])) or nil
    end
    local function TextGuide()
        local character = Character()
        local guide = character and character.textGuide
        return type(guide) == "table" and type(guide.steps) == "table" and guide or nil
    end
    local function StepPoint(step)
        if step.kind ~= "goto" then return nil end
        local player = PlayerPoint()
        local here = GetRealZoneText and GetRealZoneText() or nil
        if not player or (step.zone and here and step.zone ~= here) then return nil end
        return {mapID = player.mapID, x = step.x, y = step.y}
    end
    local function StepText(step)
        if step.kind == "accept" then return L.GuideAccept:format(step.text or QuestName(step.id))
        elseif step.kind == "complete" then return L.GuideComplete:format(step.text or QuestName(step.id))
        elseif step.kind == "turnIn" then return L.GuideTurnIn:format(step.text or QuestName(step.id))
        elseif step.kind == "goto" then return L.GuideGoto:format(step.x * 100, step.y * 100, step.zone or "")
        end
        return step.text or ""
    end
    local function GuideLine(now)
        local guide = TextGuide()
        if not guide then return nil end
        local log = LogSet()
        local step = addon.TextGuide.Advance(guide, {done = Done, inLog = function(id) return log[id] ~= nil end,
            ready = function(id) return log[id] ~= nil and log[id].readyToTurnIn == true end,
            near = function(item)
                local point, player = StepPoint(item), PlayerPoint()
                local yards = point and Distance(player, point)
                return yards ~= nil and yards <= 15
            end}, now)
        if not step then
            Character().textGuide = nil
            addon.Notice(L.GuideFinished, "success")
            return nil
        end
        if state.guideIndex ~= guide.index then
            state.guideIndex = guide.index
            local point = StepPoint(step)
            if point then SetDetour(point, StepText(step))
            elseif step.id and log[step.id] and F.SelectQuest then F.SelectQuest(step.id) end
        end
        return L.GuidePrefix:format(guide.index, #guide.steps) .. StepText(step)
    end
    function F.Guide(text)
        text = (text or ""):gsub("^%s*guide%s*", "")
        local character = Character()
        if not character then return end
        if text:find("^off") then character.textGuide = nil print("FQN | " .. L.GuideCleared) return end
        if text:find("^import") then
            addon.ShowTextWindow("guideImport", "", L.GuideImportTitle, L.GuideImportHint, {label = L.GuideImportApply, run = function(body)
                local steps = addon.TextGuide.Parse(body)
                if #steps == 0 then addon.Notice(L.GuideImportEmpty, "warning") return end
                character.textGuide, state.guideIndex = {steps = steps, index = 1}, nil
                addon.Notice(L.GuideImported:format(#steps), "success")
            end})
            return
        end
        return addon.ShowReport("guide", L.GuideTitle, F.GuidePage)
    end
    function F.GuidePage()
        local blocks = {{kind = "text", text = L.GuideHint, muted = true}}
        local guide = TextGuide()
        local actions = {{label = L.GuideImportApply, run = function() F.Guide("import") end}}
        if guide then
            local current = guide.index or 1
            blocks[#blocks + 1] = {kind = "section", text = L.GuideTextTitle, count = ("%d/%d"):format(current, #guide.steps)}
            for index = current, math.min(#guide.steps, current + 14) do
                local step = guide.steps[index]
                local point = StepPoint(step)
                blocks[#blocks + 1] = {kind = "row", title = index .. ". " .. StepText(step), chip = index == current and L.GuideNow or nil,
                    chipRole = "accent", fraction = index == current and (current - 1) / math.max(1, #guide.steps) or nil,
                    run = (point and function() SetDetour(point, StepText(step)) end) or (step.id and function() F.GoToQuest(step.id) end) or nil,
                    tooltip = (point or step.id) and L.AttuneGoHelp or nil}
            end
            actions[#actions + 1] = {label = L.GuideStop, run = function() F.Guide("off") F.Guide("") end}
        end
        local ids, name = GhostSteps(nil, 10)
        if ids and ids[1] then
            blocks[#blocks + 1] = {kind = "section", text = L.GhostGuideTitle:format(name)}
            for index, id in ipairs(ids) do
                local giver = F.QuestGiver(id)
                blocks[#blocks + 1] = {kind = "row", title = index .. ". " .. QuestName(id), detail = giver and giver.name or nil,
                    icon = "Interface\\GossipFrame\\AvailableQuestIcon", run = function() F.GoToQuest(id) end, tooltip = L.AttuneGoHelp}
            end
        end
        if #blocks == 1 then blocks[#blocks + 1] = {kind = "text", text = L.GuideNone} end
        return {blocks = blocks, actions = actions}
    end

    ---------------------------------------------------------------------------------------
    -- /way without TomTom, and a small TomTom stand-in for other addons (setting).
    local function RegisterWay()
        local loaded = (C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded("TomTom")) or (IsAddOnLoaded and IsAddOnLoaded("TomTom"))
        if loaded or type(TomTom) == "table" then return end
        if On("wayCommand") and SlashCmdList and F.Waypoint then
            _G.SLASH_FQNWAY1 = "/way"
            SlashCmdList.FQNWAY = function(text) F.Waypoint(text) end
        end
        if S.settings.tomtomBridge == true then
            local shim = {fqnBridge = true}
            function shim.AddWaypoint(_, mapID, x, y, options)
                if not (mapID and x and y) then return nil end
                SetDetour({mapID = mapID, x = x, y = y}, type(options) == "table" and options.title or L.WaypointName:format(x * 100, y * 100))
                return {mapID, x, y}
            end
            function shim.RemoveWaypoint() end
            function shim.SetClosestWaypoint() end
            function shim.WaypointExists() return false end
            _G.TomTom = shim
        end
    end

    ---------------------------------------------------------------------------------------
    -- Safety: escape way, adds, runners; the death recap.
    local function Attackers() return addon.NameplateMarks.Attackers and addon.NameplateMarks.Attackers() or 0 end
    local function SafetyLine()
        if not On("safetyNet") then return nil end
        local inCombat = InCombatLockdown and InCombatLockdown() == true
        local health = Health("player")
        local attackers = Attackers()
        local careful = S.settings.carefulMode == true
        local kind = addon.SafetyNet.Check({health = health, attackers = attackers, inCombat = inCombat, careful = careful})
        if kind == "escape" then
            local here = PlayerPoint()
            local point, yards
            if here then point, yards = addon.SafetyNet.SafePoint(state.trail, here, Distance) end
            if point and health <= addon.SafetyNet.Limits(careful).CRITICAL and not state.fled then
                state.fled = true
                SetDetour(point, L.EscapeName)
            end
            return point and L.EscapeLine:format(attackers, math.floor(yards + .5)) or L.AddsLine:format(attackers)
        elseif kind == "adds" then return L.AddsLine:format(attackers) end
        if inCombat and addon.SafetyNet.Runner(addon.Client.Text(UnitCreatureType, "target") == L.CreatureHumanoid, (Health("target"))) then
            return L.RunnerLine
        end
        return nil
    end
    local function Died()
        if not On("deathRecap") then return end
        local summary = addon.DeathRecap.Summary(state.hits, GetTime and GetTime() or 0)
        if not summary then return end
        local _, maximum = Health("player")
        local target, level = addon.Client.Value(UnitLevel, "target"), addon.Client.Level()
        local tip = addon.DeathRecap.Tip(summary, state.attackers, maximum, target and level and target - level)
        addon.Hint("deathRecap", L.RecapLine:format(summary.hits, summary.total, summary.seconds, summary.biggest,
            L["School_" .. summary.school] or summary.school) .. " " .. L["RecapTip_" .. tip])
        state.hits = {}
    end

    ---------------------------------------------------------------------------------------
    -- Classic gaps: old ranks, weapon skills, talent points, mail.
    local function CheckRanks()
        if not On("classCheck") or not (GetActionInfo and GetSpellInfo and GetNumSpellTabs and GetSpellTabInfo and GetSpellBookItemName) then return end
        if InCombatLockdown and InCombatLockdown() then return end
        local bars, book = {}, {}
        for slot = 1, 120 do
            local kind, id = GetActionInfo(slot)
            if kind == "spell" and id then
                local name = GetSpellInfo(id)
                local rank = GetSpellSubtext and addon.ClassicGaps.Rank(GetSpellSubtext(id))
                if name and rank then bars[#bars + 1] = {name = name, rank = rank} end
            end
        end
        for tab = 1, GetNumSpellTabs() or 0 do
            local _, _, offset, count = GetSpellTabInfo(tab)
            for index = (offset or 0) + 1, (offset or 0) + (count or 0) do
                local name, subtext = GetSpellBookItemName(index, BOOKTYPE_SPELL or "spell")
                local rank = addon.ClassicGaps.Rank(subtext)
                if name and rank then book[#book + 1] = {name = name, rank = rank} end
            end
        end
        local list = addon.ClassicGaps.OldRanks(bars, book)
        local parts = {}
        for index, spell in ipairs(list) do
            if index > 4 then break end
            parts[#parts + 1] = L.OldRankItem:format(spell.name, spell.has, spell.best)
        end
        local key = table.concat(parts, ",")
        if #parts > 0 and key ~= state.rankKey then addon.Hint("classCheck", L.OldRanks:format(table.concat(parts, ", "))) end
        state.rankKey = key
    end
    local function ScanSkills()
        if not (GetNumSkillLines and GetSkillLineInfo) then return {} end
        local list = {}
        for index = 1, GetNumSkillLines() or 0 do
            local name, header, _, rank, _, _, max, abandonable = GetSkillLineInfo(index)
            if name then
                list[#list + 1] = {name = name, header = header, rank = rank, max = max, abandonable = abandonable}
                if not header and state.skills[name] and rank and rank > state.skills[name] then state.used[name] = true end
                state.skills[name] = rank
            end
        end
        return list
    end
    function F.WeaponSkillLines()
        local lines = {}
        if not On("classCheck") then return lines end
        for _, skill in ipairs(addon.ClassicGaps.WeaponSkills(ScanSkills(), addon.Client.Level(), state.used)) do
            lines[#lines + 1] = L.WeaponSkillLine:format(skill.name, skill.rank, skill.max)
        end
        return lines
    end
    local function SkillsChanged()
        local lines = F.WeaponSkillLines()
        local level = addon.Client.Level()
        if lines[1] and state.told.skill ~= level then
            state.told.skill = level
            addon.Hint("classCheck", lines[1])
        end
    end
    local function Talents()
        if not On("classCheck") or not UnitCharacterPoints then return end
        local points = Plain((UnitCharacterPoints("player")))
        local level = addon.Client.Level()
        if points and points > 0 and state.told.talent ~= level then
            state.told.talent = level
            addon.Hint("classCheck", L.TalentPoints:format(points))
        end
    end
    local function MailShown()
        local point = PlayerPoint()
        local boxes = Account("mailboxes")
        if point and boxes then addon.RestSpots.Add(boxes, point) end
    end
    local function MailUpdated()
        local character = Character()
        if not (character and GetInboxNumItems and GetInboxHeaderInfo) then return end
        local headers = {}
        for index = 1, math.min(GetInboxNumItems() or 0, 50) do
            local _, _, _, _, money, _, days, items = GetInboxHeaderInfo(index)
            headers[#headers + 1] = {money = (money or 0) > 0, items = items and items ~= 0 or nil, days = days}
        end
        local least = addon.ClassicGaps.MailExpiry(headers)
        character.mailExpiry = least and {days = least, at = Clock()} or nil
    end
    local function MailLine()
        if not (On("mailHint") and HasNewMail and HasNewMail()) then return nil end
        local here = PlayerPoint()
        local box, yards = addon.RestSpots.Nearest(Account("mailboxes") or {}, here, function(a, b)
            return a and b and a.mapID == b.mapID and Distance(a, b) or nil
        end)
        return box and yards and yards <= 40 and L.MailNear or nil
    end
    local function MailExpiring()
        local character, clock = Character(), Clock()
        local expiry = character and character.mailExpiry
        if not (On("mailHint") and expiry and expiry.at and clock) then return end
        local left = expiry.days - (clock - expiry.at) / 86400
        if left < 3 then addon.Hint("mailHint", L.MailExpiring:format(math.max(0, math.floor(left * 10 + .5) / 10))) end
    end

    ---------------------------------------------------------------------------------------
    -- Merchant: sell grey items and repair (both off unless switched on).
    local function Merchant()
        local container = C_Container or {}
        local use = container.UseContainerItem or UseContainerItem
        local slots = container.GetContainerNumSlots or GetContainerNumSlots
        if S.settings.autoSellGrey == true and use and slots and container.GetContainerItemInfo and GetItemInfo then
            local items = {}
            for bag = 0, 4 do
                for slot = 1, slots(bag) or 0 do
                    local info = container.GetContainerItemInfo(bag, slot)
                    if info and info.hyperlink then
                        items[#items + 1] = {bag = bag, slot = slot, quality = info.quality, count = info.stackCount, locked = info.isLocked,
                            price = select(11, GetItemInfo(info.hyperlink))}
                    end
                end
            end
            local greys, total = addon.Vendor.Greys(items)
            for _, item in ipairs(greys) do use(item.bag, item.slot) end
            if #greys > 0 then print("FQN | " .. L.VendorSold:format(#greys, Money(total))) end
        end
        if S.settings.autoRepair == true and CanMerchantRepair and CanMerchantRepair() and GetRepairAllCost and RepairAllItems then
            local cost, can = GetRepairAllCost()
            local money = GetMoney and GetMoney() or 0
            if can and cost and cost > 0 and money >= cost then
                RepairAllItems()
                print("FQN | " .. L.VendorRepaired:format(Money(cost)))
            end
        end
    end

    ---------------------------------------------------------------------------------------
    -- Rewards: glow on the pick; without an upgrade the most valuable choice.
    -- The chosen reward: a gold item border around its icon and a faint shine on its name,
    -- like Blizzard's own highlight (the old full-size glow looked shifted).
    function F.RewardGlow(index, kind)
        if state.rewardGlow then state.rewardGlow:Hide() end
        local name = index and ((_G["QuestInfoRewardsFrameQuestInfoItem" .. index] and "QuestInfoRewardsFrameQuestInfoItem" .. index)
            or (_G["QuestInfoItem" .. index] and "QuestInfoItem" .. index))
        local button = name and _G[name]
        if not (button and CreateFrame) then return end
        local icon = button.Icon or _G[name .. "IconTexture"] or button
        local glow = state.rewardGlow or CreateFrame("Frame", nil, button)
        state.rewardGlow = glow
        glow:SetParent(button) glow:ClearAllPoints() glow:SetAllPoints(button)
        if glow.SetFrameLevel and button.GetFrameLevel then glow:SetFrameLevel(button:GetFrameLevel() + 2) end
        if not glow.border then
            glow.border = glow:CreateTexture(nil, "OVERLAY")
            glow.border:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
            if glow.border.SetBlendMode then glow.border:SetBlendMode("ADD") end
            glow.shine = glow:CreateTexture(nil, "ARTWORK")
            glow.shine:SetTexture("Interface\\Buttons\\WHITE8X8")
            if glow.shine.SetBlendMode then glow.shine:SetBlendMode("ADD") end
            glow.tag = glow:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        end
        local size = (icon.GetWidth and icon:GetWidth() or 37)
        size = (size and size > 0 and size or 37) * 1.85
        glow.border:ClearAllPoints() glow.border:SetSize(size, size) glow.border:SetPoint("CENTER", icon, "CENTER", 0, 0)
        local nameFrame = _G[name .. "NameFrame"] or button.NameFrame
        glow.shine:ClearAllPoints()
        if nameFrame then glow.shine:SetPoint("TOPLEFT", nameFrame, "TOPLEFT", 12, -8) glow.shine:SetPoint("BOTTOMRIGHT", nameFrame, "BOTTOMRIGHT", -12, 8)
        else glow.shine:SetPoint("TOPLEFT", icon, "TOPRIGHT", 4, 0) glow.shine:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", -4, 2) end
        local upgrade = kind ~= "value"
        if glow.border.SetVertexColor then
            if upgrade then glow.border:SetVertexColor(.3, 1, .3, .9) else glow.border:SetVertexColor(1, .82, .1, .9) end
        end
        if glow.shine.SetVertexColor then
            if upgrade then glow.shine:SetVertexColor(.3, 1, .3, .12) else glow.shine:SetVertexColor(1, .82, .1, .12) end
        end
        -- A tiny caption over the icon: "FQN" plus why.
        glow.tag:ClearAllPoints() glow.tag:SetPoint("BOTTOMLEFT", icon, "TOPLEFT", 0, 1)
        glow.tag:SetText(upgrade and L.RewardTagUpgrade or L.RewardTagValue)
        glow:Show()
    end
    function F.RewardValueHint(choices)
        if not On("rewardValue") or not GetItemInfo then return nil end
        local api = type(Auctionator) == "table" and Auctionator.API and Auctionator.API.v1
        local list = {}
        for _, choice in ipairs(choices or {}) do
            local auction
            if api and api.GetAuctionPriceByItemID then
                local ok, value = pcall(api.GetAuctionPriceByItemID, "ForeverQuestNavigator", choice.itemID)
                auction = ok and value or nil
            end
            list[#list + 1] = {index = choice.index, name = choice.name, vendor = select(11, GetItemInfo(choice.itemID)), auction = auction}
        end
        local best, value = addon.Vendor.BestValue(list)
        if not best then return nil end
        F.RewardGlow(best.index, "value")
        addon.Hint("rewardValue", L.RewardValuePick:format(best.name or "?", Money(value), best.auction and L.RewardAuction or L.RewardVendor))
        return best
    end

    ---------------------------------------------------------------------------------------
    -- Quest window summary.
    local function SummaryFrame()
        if state.summary or not (QuestFrame and CreateFrame) then return state.summary end
        local frame = CreateFrame("Frame", nil, QuestFrame, BackdropTemplateMixin and "BackdropTemplate" or nil)
        frame:SetPoint("TOPLEFT", QuestFrame, "BOTTOMLEFT", 12, 2)
        frame:SetPoint("TOPRIGHT", QuestFrame, "BOTTOMRIGHT", -32, 2)
        frame:SetHeight(26)
        if frame.SetBackdrop then
            frame:SetBackdrop({bgFile = "Interface\\Tooltips\\UI-Tooltip-Background", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 12,
                insets = {left = 3, right = 3, top = 3, bottom = 3}})
            frame:SetBackdropColor(0, 0, 0, .8)
        end
        frame.text = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        frame.text:SetPoint("LEFT", 8, 0) frame.text:SetPoint("RIGHT", -8, 0)
        frame.text:SetJustifyH("LEFT")
        state.summary = frame
        return frame
    end
    local function QuestDetail()
        if not On("questSummary") then return end
        local id = GetQuestID and GetQuestID()
        local source = Source()
        local xp = GetRewardXP and Plain(GetRewardXP())
        if (not xp or xp == 0) and id and source and source.xp then xp = source.xp(id) end
        local level
        if id and source then
            local ok, value = pcall(source.field, id, "questLevel")
            level = ok and value or nil
        end
        local rates = F.PaceRates and F.PaceRates()
        local line = addon.QuestSummary.Line({xp = xp, minutes = rates and rates.minutesPerQuest, level = level, player = addon.Client.Level(),
            objective = GetObjectiveText and GetObjectiveText() or nil})
        local frame = line and SummaryFrame()
        if frame then frame.text:SetText(line) frame:Show() end
    end

    ---------------------------------------------------------------------------------------
    -- Streamer bar and the data broker feed.
    local function StreamerLines()
        local quest = S.shownQuests and S.shownQuests[1]
        local rates = F.PaceRates and F.PaceRates()
        local lines = {F.SplitText and F.SplitText() or (F.PaceLine and F.PaceLine()) or "FQN"}
        if quest then lines[#lines + 1] = L.StreamerQuest:format(quest.title or L.QuestNumber:format(quest.id)) end
        if rates and rates.perHour and rates.perHour > 0 then lines[#lines + 1] = L.CardRate:format(math.floor(rates.perHour + .5)) end
        return lines
    end
    local function Streamer()
        local frame = state.streamer
        if S.settings.streamerBar ~= true then if frame then frame:Hide() end return end
        if not frame and CreateFrame and UIParent then
            frame = CreateFrame("Frame", nil, UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
            frame:SetSize(260, 52)
            local point = Account("streamerPoint")
            frame:SetPoint("TOPLEFT", UIParent, "TOPLEFT", point and point.x or 40, point and point.y or -120)
            if frame.SetBackdrop then
                frame:SetBackdrop({bgFile = "Interface\\Tooltips\\UI-Tooltip-Background"})
                frame:SetBackdropColor(0, 0, 0, .55)
            end
            frame.text = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
            frame.text:SetPoint("TOPLEFT", 8, -6) frame.text:SetJustifyH("LEFT")
            frame:EnableMouse(true)
            if frame.SetMovable then frame:SetMovable(true) end
            frame:RegisterForDrag("LeftButton")
            frame:SetScript("OnDragStart", function(self) if self.StartMoving then self:StartMoving() end end)
            frame:SetScript("OnDragStop", function(self)
                if self.StopMovingOrSizing then self:StopMovingOrSizing() end
                local saved = Account("streamerPoint")
                if saved and self.GetLeft and UIParent.GetTop then saved.x, saved.y = self:GetLeft(), self:GetTop() - UIParent:GetTop() end
            end)
            state.streamer = frame
        end
        if frame then frame.text:SetText(table.concat(StreamerLines(), "\n")) frame:Show() end
    end
    local function Broker()
        local ldb = LibStub and LibStub("LibDataBroker-1.1", true)
        if not (ldb and On("brokerFeed")) or state.broker then return end
        state.broker = ldb:NewDataObject("ForeverQuestNavigator", {type = "data source", text = "FQN", label = "FQN",
            icon = "Interface\\Icons\\INV_Misc_Map_01",
            OnClick = function() if F.ShowPace then F.ShowPace() end end,
            OnTooltipShow = function(tooltip)
                tooltip:AddLine("Forever Quest Navigator")
                for _, line in ipairs(StreamerLines()) do tooltip:AddLine(line, 1, 1, 1, true) end
                local decision = F.NextStepDecision and F.NextStepDecision(false)
                if type(decision) == "table" then tooltip:AddLine(addon.NextStep.Text(decision), .8, .8, 1, true) end
            end})
    end

    ---------------------------------------------------------------------------------------
    -- Level cap: gold and reputation per hour.
    local function AtCap()
        local level = addon.Client.Level()
        local top = GetMaxPlayerLevel and GetMaxPlayerLevel() or 60
        return level ~= nil and level >= top
    end
    local function Reps()
        local list = {}
        if not (GetNumFactions and GetFactionInfo) then return list end
        for index = 1, GetNumFactions() or 0 do
            local name, _, _, _, _, value, _, _, header = GetFactionInfo(index)
            if name and not header and type(value) == "number" then list[name] = value end
        end
        return list
    end
    local function CollectEndgame(now)
        if not (On("endgame") and AtCap()) then return end
        local character, clock = Character(), Clock()
        if not character then return end
        local store = character.endgame
        if clock and (not store.since or clock - store.since > 7 * 86400) then
            character.endgame = {since = clock}
            store = character.endgame
        end
        local money, reps = GetMoney and GetMoney() or nil, Reps()
        local last = state.endgame
        state.endgame = {at = now, money = money, reps = reps}
        if not last or (UnitIsAFK and UnitIsAFK("player")) then return end
        addon.Endgame.Add(store, now - last.at, money and last.money and money - last.money or 0, addon.Endgame.RepDelta(last.reps, reps))
    end
    function F.EndgameLine()
        if not (On("endgame") and AtCap()) then return nil end
        local character = Character()
        return character and addon.Endgame.Describe(character.endgame) or nil
    end

    ---------------------------------------------------------------------------------------
    -- Attunements and keys (chains from Questie).
    local function AttuneList()
        local source, me = Source(), Me()
        if not source then return nil end
        local list = {}
        for _, entry in ipairs(addon.Attunements.LIST) do
            local final = entry.final[me.faction or "Alliance"]
            local chain = addon.Attunements.Chain(final, function(id)
                local ok, single = pcall(source.field, id, "preQuestSingle")
                local fine, group = pcall(source.field, id, "preQuestGroup")
                local pre = {}
                for _, value in ipairs(ok and type(single) == "table" and single or {}) do pre[#pre + 1] = value end
                for _, value in ipairs(fine and type(group) == "table" and group or {}) do pre[#pre + 1] = value end
                return pre
            end)
            local progress = addon.Attunements.Progress(chain, Done)
            local giver = progress.next and F.QuestGiver(progress.next)
            list[#list + 1] = {key = entry.key, chain = chain, progress = progress, nextName = progress.next and QuestName(progress.next),
                starter = giver and giver.name, giver = giver}
        end
        return list
    end
    local function AttuneText(item)
        local text = L["Attune_" .. item.key] .. ": " .. L.AttuneCount:format(item.progress.done, item.progress.total)
        if item.progress.next then
            text = text .. " – " .. L.AttuneNext:format(item.nextName) .. (item.starter and (" (" .. item.starter .. ")") or "")
        else text = text .. " – " .. L.AttuneDone end
        return text
    end
    local expanded = {}
    local function StepRow(id, index, state)
        local giver = state ~= "done" and F.QuestGiver(id) or nil
        local inLog = LogSet()[id] ~= nil
        local chip, role = nil, nil
        if state == "done" then chip, role = L.AttuneStepDone, "success"
        elseif inLog then chip, role = L.AttuneInLog, "accent"
        elseif state == "next" then chip, role = L.AttuneStepNext, "accent" end
        return {kind = "row", title = index .. ". " .. QuestName(id), detail = giver and giver.name or nil, chip = chip, chipRole = role,
            muted = state == "done", run = state ~= "done" and function() F.GoToQuest(id) end or nil,
            tooltip = state ~= "done" and (inLog and L.AttuneSelectHelp or L.AttuneGoHelp) or nil}
    end
    function F.AttunePage()
        local list = AttuneList()
        if not list then return {blocks = {{kind = "text", text = L.AttuneNoQuestie}}} end
        local blocks = {{kind = "text", text = L.AttunePageHint, muted = true}}
        local finished, first = 0, nil
        for _, item in ipairs(list) do if not item.progress.next then finished = finished + 1 elseif not first then first = item end end
        blocks[#blocks + 1] = {kind = "tiles", tiles = {{L.AttuneTileDone, ("%d/%d"):format(finished, #list)},
            {L.AttuneTileNext, first and L["Attune_" .. first.key] or L.AttuneAllDone}, {L.AttuneTileLevel, tostring(addon.Client.Level() or "–")}}}
        for _, item in ipairs(list) do
            local progress = item.progress
            blocks[#blocks + 1] = {kind = "section", text = L["Attune_" .. item.key], count = L.AttuneCount:format(progress.done, progress.total)}
            if progress.next then
                local id = progress.next
                local inLog = LogSet()[id] ~= nil
                blocks[#blocks + 1] = {kind = "row", title = item.nextName, detail = item.starter,
                    chip = inLog and L.AttuneInLog or L.AttuneStepNext, chipRole = "accent",
                    fraction = progress.total > 0 and progress.done / progress.total or nil,
                    icon = "Interface\\GossipFrame\\AvailableQuestIcon",
                    run = function() F.GoToQuest(id) end, tooltip = inLog and L.AttuneSelectHelp or L.AttuneGoHelp}
            else
                blocks[#blocks + 1] = {kind = "row", title = L.AttuneAllDone, chip = L.AttuneStepDone, chipRole = "success", fraction = 1}
            end
            if #item.chain > 1 then
                local open = expanded[item.key]
                blocks[#blocks + 1] = {kind = "row", title = open and L.AttuneHideSteps or L.AttuneShowSteps:format(#item.chain), muted = true,
                    run = function() expanded[item.key] = not open F.ShowAttunements() end}
                if open then
                    local seenNext = false
                    for index, id in ipairs(item.chain) do
                        local state = Done(id) and "done" or (not seenNext and "next" or "open")
                        if state == "next" then seenNext = true end
                        blocks[#blocks + 1] = StepRow(id, index, state)
                    end
                end
            end
        end
        local actions = {}
        if first then actions[1] = {label = L.AttuneGoNext, run = function() F.GoToQuest(first.progress.next) end} end
        return {blocks = blocks, actions = actions}
    end
    function F.ShowAttunements() return addon.ShowReport("attune", L.AttuneTitle, F.AttunePage) end
    function F.AttuneLine()
        local level = addon.Client.Level()
        if not (On("endgame") and level and level >= 55) then return nil end
        for _, item in ipairs(AttuneList() or {}) do
            if item.progress.next and item.progress.total > 0 then return AttuneText(item) end
        end
        return nil
    end

    -- Extra lines for /fqn pace.
    function F.ToolkitLines()
        local lines = {}
        for _, line in ipairs(F.WeaponSkillLines()) do lines[#lines + 1] = line end
        for _, line in ipairs({F.EndgameLine() or false, F.AttuneLine() or false}) do if line then lines[#lines + 1] = line end end
        return lines
    end

    ---------------------------------------------------------------------------------------
    -- Status line: safety first, then the guide, mail and the ghost's next pickup.
    function F.ToolkitStatus()
        return SafetyLine() or GuideLine(Now()) or MailLine() or GhostLine()
    end

    -- Tick (from F.CalmTick, once a second).
    function F.ToolkitTick()
        local now = Now()
        local inCombat = InCombatLockdown and InCombatLockdown() == true
        if inCombat then state.attackers = math.max(state.attackers or 0, Attackers()) else state.attackers, state.fled = 0, nil end
        if state.slowAt and now - state.slowAt < 2 then return end
        state.slowAt = now
        local here = PlayerPoint()
        if here then
            state.trail[#state.trail + 1] = {at = now, point = here, combat = inCombat}
            while #state.trail > 40 do table.remove(state.trail, 1) end
        end
        if not state.endgameAt or now - state.endgameAt >= 30 then state.endgameAt = now CollectEndgame(now) end
        if not state.broker then Broker() end
        if state.broker and (not state.brokerAt or now - state.brokerAt >= 5) then
            state.brokerAt = now
            state.broker.text = (F.PaceLine and F.PaceLine()) or F.EndgameLine() or "FQN"
        end
        if S.settings.streamerBar == true or state.streamer then Streamer() end
        if not state.told.mail and now >= 90 then state.told.mail = true MailExpiring() end
        if not state.told.ranks and now >= 20 then state.told.ranks = true CheckRanks() Talents() ScanSkills() end
    end

    function F.ToolkitFrame() return state.events end
    function F.StartToolkit()
        local events = not state.events and CreateFrame and CreateFrame("Frame")
        state.events = state.events or events
        if not (events and events.RegisterEvent) then return end
        -- LEARNED_SPELL_IN_TAB on older clients, LEARNED_SPELL_IN_SKILL_LINE on newer ones.
        for _, event in ipairs({"PLAYER_LOGIN", "UNIT_COMBAT", "PLAYER_DEAD", "LEARNED_SPELL_IN_TAB", "LEARNED_SPELL_IN_SKILL_LINE", "SPELLS_CHANGED",
            "TRAINER_CLOSED", "SKILL_LINES_CHANGED",
            "PLAYER_LEVEL_UP", "CHARACTER_POINTS_CHANGED", "MAIL_SHOW", "MAIL_INBOX_UPDATE", "MERCHANT_SHOW", "QUEST_DETAIL",
            "QUEST_FINISHED", "TAXIMAP_CLOSED"}) do
            -- An event this client does not know must not stop the start (it raises an error).
            pcall(events.RegisterEvent, events, event)
        end
        events:SetScript("OnEvent", addon.ErrorLog.Wrap("toolkit", function(_, event, a, b, _, d, e)
            if event == "PLAYER_LOGIN" then RegisterWay()
            elseif event == "UNIT_COMBAT" and a == "player" and b == "WOUND" then addon.DeathRecap.Add(state.hits, GetTime and GetTime() or 0, Plain(d), e)
            elseif event == "PLAYER_DEAD" then Died()
            elseif event == "LEARNED_SPELL_IN_TAB" or event == "LEARNED_SPELL_IN_SKILL_LINE" or event == "TRAINER_CLOSED" then CheckRanks()
            elseif event == "SKILL_LINES_CHANGED" then SkillsChanged()
            elseif event == "PLAYER_LEVEL_UP" or event == "CHARACTER_POINTS_CHANGED" then Talents()
            elseif event == "MAIL_SHOW" then MailShown()
            elseif event == "MAIL_INBOX_UPDATE" then MailUpdated()
            elseif event == "MERCHANT_SHOW" then Merchant()
            elseif event == "QUEST_DETAIL" then QuestDetail()
            elseif event == "QUEST_FINISHED" then
                if state.summary then state.summary:Hide() end
                if state.rewardGlow then state.rewardGlow:Hide() end
            elseif event == "TAXIMAP_CLOSED" then addon.SmartKey.taxiIndex = nil end
        end))
        if IsLoggedIn and IsLoggedIn() then RegisterWay() end
    end
end
