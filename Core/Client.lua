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

-- Map position {x, y} of a unit with plain numbers, or nil.
function Client.MapPosition(mapID, unit)
    if not (C_Map and C_Map.GetPlayerMapPosition and mapID) then return nil end
    local ok, position = pcall(C_Map.GetPlayerMapPosition, mapID, unit or "player")
    if not ok or not position or Client.Secret(position) then return nil end
    local x, y = Client.Number(position.x), Client.Number(position.y)
    if not (x and y) then return nil end
    return {x = x, y = y}
end
