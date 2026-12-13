local _, addon = ...
local L = addon.L
-- The way there: learned ways the arrow follows, the trail on the minimap, danger on the
-- way (high-level zones, places you died), spoken directions, the ring around the screen
-- centre and the taskbar flash when you are attacked in the background.
-- Installed by Core/Bootstrap.lua with the shared state S and functions F.
addon.NavigatorWays = {}

function addon.NavigatorWays.Install(S, F)
    local flight = S.flight
    local state = {voice = {}, told = {}, steerAt = -10, dangerAt = -30}

    local function Account(key, make)
        local db = ForeverQuestNavigatorDB
        if type(db) ~= "table" then return nil end
        if type(db[key]) ~= "table" then db[key] = make() end
        return db[key]
    end
    local function WayStore()
        local store = Account("ways", addon.Ways.New)
        if store and type(store.cells) ~= "table" then store.cells, store.count = {}, 0 end
        return store
    end
    local function Deaths()
        local character = ForeverQuestNavigatorCharacterDB
        if type(character) ~= "table" then return nil end
        if type(character.deaths) ~= "table" then character.deaths = {} end
        return character.deaths
    end
    local function Outdoors()
        return not flight.active and not (IsInInstance and IsInInstance()) and not (IsIndoors and IsIndoors())
    end

    -- Zone facts (level range, capital) of a map, from the zone atlas.
    local function ZoneFacts(mapID)
        local zones = S.atlasRunner and S.atlasRunner.zones
        local zoneID = mapID and F.ZoneOf and F.ZoneOf(mapID) or mapID
        if not (zones and zoneID) then return nil end
        state.atlasIndex = state.atlasZones == zones and state.atlasIndex or nil
        if not state.atlasIndex then
            state.atlasIndex, state.atlasZones = {}, zones
            for _, zone in ipairs(zones) do if zone.mapID then state.atlasIndex[zone.mapID] = zone end end
        end
        local zone = state.atlasIndex[zoneID]
        local facts = zone and addon.ZoneFacts.Zone(zone)
        return facts and {name = zone.name, min = facts.min, max = facts.max, city = facts.city} or nil
    end
    F.ZoneFactsOf = ZoneFacts

    -- Zones on the straight line to the target, in walking order (sampled every 150 yards).
    local function ZonesOnTheWay(player, target, mapID)
        if not (C_Map and C_Map.GetMapPosFromWorldPos and C_Map.GetMapInfoAtPosition and CreateVector2D and Enum and Enum.UIMapType) then return {} end
        local continentMap = addon.QuestLocation.FindParentMap(C_Map, mapID, Enum.UIMapType.Continent)
        if not continentMap then return {} end
        local length = math.sqrt((target.x - player.x) ^ 2 + (target.y - player.y) ^ 2)
        local steps = math.min(20, math.floor(length / 150))
        local zones, seen = {}, {}
        for step = 1, steps do
            local part = step / steps
            local x, y = player.x + (target.x - player.x) * part, player.y + (target.y - player.y) * part
            local ok, _, position = pcall(C_Map.GetMapPosFromWorldPos, player.continent, CreateVector2D(x, y), continentMap)
            if ok and position and position.x then
                local okInfo, info = pcall(C_Map.GetMapInfoAtPosition, continentMap, position.x, position.y)
                local facts = okInfo and type(info) == "table" and info.mapID and ZoneFacts(info.mapID)
                if facts and not seen[facts.name] then seen[facts.name] = true zones[#zones + 1] = facts end
            end
        end
        return zones
    end

    -- Text to speak (or a tone when the client cannot speak).
    local function Speak(cue)
        local parts = {}
        if cue.text then parts[1] = cue.text
        elseif cue.arrived then parts[1] = L.VoiceArrived
        else
            if type(cue.yards) == "number" and cue.yards >= 30 then parts[#parts + 1] = L.VoiceYards:format(math.floor(cue.yards / 10 + .5) * 10) end
            if cue.turn then parts[#parts + 1] = L["VoiceTurn_" .. cue.turn] end
        end
        if #parts == 0 then return end
        local text = table.concat(parts, ", ")
        local voice = C_VoiceChat
        if voice and voice.SpeakText then
            if state.voiceID == nil then
                local id = 0
                local ok, voices = pcall(voice.GetTtsVoices or function() end)
                if ok and type(voices) == "table" and voices[1] and type(voices[1].voiceID) == "number" then id = voices[1].voiceID end
                if C_TTSSettings and C_TTSSettings.GetVoiceOptionID then
                    local okOption, option = pcall(C_TTSSettings.GetVoiceOptionID, 0)
                    if okOption and type(option) == "number" then id = option end
                end
                state.voiceID = id
            end
            local destination = Enum and Enum.VoiceTtsDestination and Enum.VoiceTtsDestination.LocalPlayback or 1
            if pcall(voice.SpeakText, state.voiceID, text, destination, 0, 100) then return text end
            if pcall(voice.SpeakText, state.voiceID, text, 0, 100) then return text end
        end
        -- Tones only when sounds are switched on explicitly.
        if S.settings.questSounds == true and PlaySound and SOUNDKIT then
            pcall(PlaySound, cue.arrived and (SOUNDKIT.MAP_PING or 3175) or (SOUNDKIT.IG_MINIMAP_ZOOM_IN or 891))
        end
        return text
    end

    -- Any short sentence through the same voice (e.g. "Quest done" from NavigatorCompanion).
    function F.SpeakText(text) return Speak({text = text}) end

    -- Called by NavigatorMotion with the direction the arrow would show. Returns the
    -- direction to show (your own way when it is clearly better) and extra status text.
    function F.WaysDirection(direction, active, arrived, working)
        local settings = S.settings
        local now = F.SessionTime()
        local player, mapID = F.PlayerWorld()
        local lines = {}
        if not player then
            if addon.MinimapTrail then addon.MinimapTrail.Update(nil) end
            return direction, nil
        end
        local outdoors = Outdoors()
        -- Learn: every step outdoors on foot or mounted (not on a flight).
        if outdoors and settings.learnedWays ~= false then
            local store = WayStore()
            if store then state.last = addon.Ways.Record(store, player, state.last) end
        else
            state.last = nil
        end
        local target = direction and type(direction.east) == "number" and type(direction.north) == "number"
            and {x = player.x + direction.north, y = player.y - direction.east, continent = player.continent} or nil
        -- Follow your own way: recomputed when you enter another cell or every 3 seconds.
        local steer
        if target and outdoors and not arrived and not working and settings.learnedWays ~= false then
            local cell = (state.last and state.last.key or "") .. "/" .. math.floor(target.x / 15) .. ":" .. math.floor(target.y / 15)
            if (cell ~= state.steerCell and now - state.steerAt >= 1) or now - state.steerAt >= 3 then
                state.steerCell, state.steerAt = cell, now
                state.steer = addon.Ways.Steer(WayStore(), player, target, settings.deathSpots ~= false and addon.Danger.Avoid(Deaths()) or nil)
            end
            steer = state.steer
        else
            state.steer = nil
        end
        local shown = direction
        if steer then
            shown = {east = player.y - steer.point.y, north = steer.point.x - player.x, yards = direction.yards}
            lines[#lines + 1] = L.WaysFollow:format(math.floor(steer.length + .5))
        end
        -- Trail on the minimap: along your own way, else straight to the target.
        if addon.MinimapTrail then
            local path
            if target and settings.minimapTrail ~= false and outdoors and not arrived then
                path = {}
                for index, key in ipairs(steer and steer.keys or {}) do
                    if index > 1 then path[#path + 1] = addon.Ways.Center(addon.Ways.Parse(key)) end
                end
                path[#path + 1] = target
            end
            addon.MinimapTrail.Update(path and addon.Trail.Dots(player, path), S.settings)
        end
        -- Places where you died: a warning when you come close.
        if settings.deathSpots ~= false and outdoors then
            local spot = addon.Danger.Near(Deaths(), player, 2)
            if spot and (not state.told[spot] or now - state.told[spot] > 600) then
                state.told[spot] = now
                addon.Notice(L.DeathSpotNear:format(spot.n), "warning")
            end
        end
        -- The target itself lies where you died before.
        if settings.deathSpots ~= false and target and not arrived then
            local spot = addon.Danger.Near(Deaths(), target, 1)
            if spot then lines[#lines + 1] = L.DeathSpotTarget:format(spot.n) end
        end
        -- A zone far above your level on the way to the target.
        if settings.routeDanger ~= false and target and outdoors and not arrived and not working then
            local key = (active and active.id or 0) .. ":" .. math.floor(target.x / 100) .. ":" .. math.floor(target.y / 100)
            if key ~= state.dangerKey or now - state.dangerAt >= 30 then
                state.dangerKey, state.dangerAt = key, now
                state.danger = addon.Danger.RouteZone(ZonesOnTheWay(player, target, mapID), addon.Client.Level())
                if state.danger and not state.told[key] then
                    state.told[key] = now
                    addon.Notice(L.RouteDanger:format(state.danger.name, state.danger.min, state.danger.max), "warning")
                end
            end
            if state.danger then lines[#lines + 1] = L.RouteDangerShort:format(state.danger.name, state.danger.min) end
        end
        -- Spoken directions (opt-in).
        if settings.voiceNavigation == true and not flight.active then
            local facing = addon.Client.Facing()
            local right, forward = addon.QuestLocation.GetRelativeDirection(shown, facing)
            local yards = direction and direction.yards
            if not yards and direction then yards = math.sqrt(direction.east ^ 2 + direction.north ^ 2) end
            local cue = addon.Voice.Cue(state.voice, {target = active and active.id or (S.temporaryDetour and S.temporaryDetour.name),
                right = right, forward = forward, yards = yards, arrived = arrived or working, now = now})
            if cue then state.spoken = Speak(cue) end
        end
        return shown, #lines > 0 and table.concat(lines, "\n") or nil
    end

    -- Ring around the screen centre: one arrow per open objective of the shown quest.
    function F.WaysRing(active, facing)
        if not addon.RingView then return end
        if S.settings.ringView ~= true or not active or flight.active or not facing then addon.RingView.Update(nil) return end
        local entries = {}
        local objectives = S.objectiveDistances and S.objectiveDistances[active.id]
        local measured = S.questMeasurements and S.questMeasurements[active.id]
        local current = measured and measured.marker and measured.marker.objectiveIndex
        for index, target in pairs(objectives or {}) do
            local right, forward = addon.QuestLocation.GetRelativeDirection(target, facing)
            if right then
                entries[#entries + 1] = {right = right, forward = forward, current = index == current,
                    yards = target.squared and math.sqrt(target.squared)}
            end
        end
        if #entries == 0 and S.activeDirection then
            local right, forward = addon.QuestLocation.GetRelativeDirection(S.activeDirection, facing)
            if right then entries[1] = {right = right, forward = forward, current = true} end
        end
        addon.RingView.Update(entries)
    end

    -- Deaths are remembered where they happened; fights in the background flash the taskbar.
    -- Started at ADDON_LOADED (Core/Bootstrap.lua), not while the file loads.
    function F.StartWays()
    local events = not state.events and CreateFrame and CreateFrame("Frame")
    state.events = state.events or events
    if events and events.RegisterEvent then
        events:RegisterEvent("PLAYER_DEAD")
        events:RegisterEvent("PLAYER_REGEN_DISABLED")
        events:SetScript("OnEvent", addon.ErrorLog.Wrap("ways", function(_, event)
            if event == "PLAYER_DEAD" then
                local player = F.PlayerWorld()
                if player and not (IsInInstance and IsInInstance()) then
                    addon.Danger.Record(Deaths(), player, addon.Client.Level(), GetServerTime and GetServerTime() or 0)
                end
                if F.ChronicleDeath then F.ChronicleDeath() end
            elseif event == "PLAYER_REGEN_DISABLED" and S.settings.flashOnAttack ~= false and FlashClientIcon then
                pcall(FlashClientIcon)
            end
        end))
    end
    end
end
