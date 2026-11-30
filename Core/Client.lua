local _, addon = ...
-- Safe reads of player numbers from the client. The client may hand out values as
-- "secret" (restricted) numbers; comparing or computing with them fails and taints FQN.
-- Every reader returns nil instead of a secret or unusable value, so callers only ever
-- see plain numbers.
local Client = {}
addon.Client = Client

function Client.Secret(value) return issecretvalue ~= nil and issecretvalue(value) == true end

-- A plain, finite number, or nil.
function Client.Number(value)
    if type(value) ~= "number" or Client.Secret(value) then return nil end
    if value ~= value or value == math.huge or value == -math.huge then return nil end
    return value
end

local function Read(api, ...)
    if type(api) ~= "function" then return nil end
    local ok, value = pcall(api, ...)
    if not ok then return nil end
    return Client.Number(value)
end

function Client.Level() return Read(UnitLevel, "player") end
function Client.XP() return Read(UnitXP, "player") end
function Client.XPMax() return Read(UnitXPMax, "player") end
function Client.Facing() return Read(GetPlayerFacing) end
-- Rested XP (GetXPExhaustion), or nil when none or unreadable.
function Client.Rested() return Read(GetXPExhaustion) end

-- Current speed in yards per second (GetUnitSpeed's first value), or nil.
function Client.Speed()
    if type(GetUnitSpeed) ~= "function" then return nil end
    local ok, current = pcall(GetUnitSpeed, "player")
    return ok and Client.Number(current) or nil
end

-- Run speed (GetUnitSpeed's second value), or nil.
function Client.RunSpeed()
    if type(GetUnitSpeed) ~= "function" then return nil end
    local ok, _, run = pcall(GetUnitSpeed, "player")
    return ok and Client.Number(run) or nil
end

-- Unit data (names, GUIDs, flags) is secret for many units inside instances. These
-- readers never compare, test or index with a secret value; they return nil instead.
-- Text (UnitName, UnitGUID, GetLootSourceInfo ...): a plain string or nil.
function Client.Text(api, ...)
    if type(api) ~= "function" then return nil end
    local ok, value = pcall(api, ...)
    if not ok or Client.Secret(value) or type(value) ~= "string" then return nil end
    return value
end

-- Name and realm of a unit (UnitName), each a plain string or nil.
function Client.NameRealm(unit)
    if type(UnitName) ~= "function" then return nil end
    local ok, name, realm = pcall(UnitName, unit)
    if not ok or Client.Secret(name) or type(name) ~= "string" then return nil end
    if Client.Secret(realm) or type(realm) ~= "string" or realm == "" then realm = nil end
    return name, realm
end

-- Flag (UnitIsDead, UnitCanAttack ...): true, false, or nil when unknown or secret.
function Client.Flag(api, ...)
    if type(api) ~= "function" then return nil end
    local ok, value = pcall(api, ...)
    if not ok or Client.Secret(value) then return nil end
    if value == true or value == 1 then return true end
    if value == false or value == nil or value == 0 then return false end
    return nil
end

-- Number of a unit API (GetRaidTargetIndex, UnitThreatSituation ...): a plain number or nil.
function Client.Value(api, ...)
    if type(api) ~= "function" then return nil end
    local ok, value = pcall(api, ...)
    if not ok then return nil end
    return Client.Number(value)
end

-- A map the world map can draw: the map itself when it has art layers, else its nearest
-- parent with art (a dungeon's zone, a zone's continent). Without the layer API every map
-- counts as drawable. Blizzard's map canvas fails on maps without art layers.
function Client.ShowableMap(mapID)
    if type(mapID) ~= "number" or mapID <= 0 then return nil end
    if not (C_Map and C_Map.GetMapArtLayers) then return mapID end
    local id = mapID
    for _ = 1, 6 do
        -- Both the map info and its art must exist; an unknown map breaks the world map
        -- (and its quest providers) until another map is chosen.
        local info = C_Map.GetMapInfo and C_Map.GetMapInfo(id)
        local known = info ~= nil or not C_Map.GetMapInfo
        local ok, layers = pcall(C_Map.GetMapArtLayers, id)
        if known and ok and type(layers) == "table" and layers[1] ~= nil then return id end
        id = info and info.parentMapID
        if type(id) ~= "number" or id <= 0 then return nil end
    end
end

-- Opens the world map at a drawable map (see ShowableMap). Returns the map shown, or nil
-- with a notice when there is none.
function Client.OpenMap(mapID)
    if not (C_Map and C_Map.OpenWorldMap) then return nil end
    local id = Client.ShowableMap(mapID)
    if not id then
        if addon.Notice and addon.L then addon.Notice(addon.L.MapUnavailable) end
        return nil
    end
    C_Map.OpenWorldMap(id)
    return id
end

-- Map position {x, y} of a unit with plain numbers, or nil.
function Client.MapPosition(mapID, unit)
    if not (C_Map and C_Map.GetPlayerMapPosition and mapID) then return nil end
    local ok, position = pcall(C_Map.GetPlayerMapPosition, mapID, unit or "player")
    if not ok or not position or Client.Secret(position) then return nil end
    local x, y = Client.Number(position.x), Client.Number(position.y)
    if not (x and y) then return nil end
    return {x = x, y = y}
end
