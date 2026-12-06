local _, addon = ...
-- Helping group mates with quests you do not have: their open quests from group sync, what
-- your help counts for, whether you can take the quest too and a request to share it.
-- Pure helpers; the navigator wires them to the game.
local Help = {}
addon.GroupHelp = Help

local function Number(value) return type(value) == "number" and value == value and value > -math.huge and value < math.huge end

-- Open quests of synced mates that are not in your log: {member, id, done, total, current}.
-- The quest a mate works on right now comes first.
function Help.MateQuests(peers, mine)
    local list = {}
    for member, peer in pairs(peers or {}) do
        local state = peer.state or {}
        for _, quest in ipairs(state.quests or {}) do
            local finished = quest.total > 0 and quest.done >= quest.total
            if not (mine and mine[quest.id]) and not finished then
                list[#list + 1] = {member = member, id = quest.id, done = quest.done, total = quest.total,
                    current = state.target == quest.id}
            end
        end
    end
    table.sort(list, function(a, b)
        if a.current ~= b.current then return a.current end
        if a.member ~= b.member then return a.member < b.member end
        return a.id < b.id
    end)
    return list
end

-- Progress of one mate quest, or nil when the mate left or no longer has it.
function Help.Find(peers, member, questID)
    local peer = peers and peers[member]
    for _, quest in ipairs(peer and peer.state and peer.state.quests or {}) do
        if quest.id == questID then return quest end
    end
end

-- What your help counts for, from Questie's objectives {npcs, objects, items}.
function Help.Tips(objectives, member, L)
    local tips = {}
    if type(objectives) ~= "table" then return tips end
    if type(objectives[1]) == "table" and #objectives[1] > 0 then tips[#tips + 1] = L.HelpKill:format(member) end
    if type(objectives[3]) == "table" and #objectives[3] > 0 then tips[#tips + 1] = L.HelpItem:format(member) end
    if type(objectives[2]) == "table" and #objectives[2] > 0 then tips[#tips + 1] = L.HelpObject:format(member) end
    return tips
end

-- Can you take the quest too? info = {completed, requiredLevel, level (yours), missing (pre-quest
-- {id, title})}. Returns "done", "level", "needs" or "take" and the detail for the text.
function Help.CanTake(info)
    if info.completed then return "done" end
    if Number(info.requiredLevel) and Number(info.level) and info.level < info.requiredLevel then return "level", info.requiredLevel end
    if info.missing then return "needs", info.missing end
    return "take"
end

function Help.TakeText(state, detail, L)
    if state == "done" then return L.HelpTakeDone end
    if state == "level" then return L.HelpTakeLevel:format(detail) end
    if state == "needs" then return L.HelpTakeNeeds:format(detail.title or L.QuestNumber:format(detail.id)) end
    return L.HelpTakeYes
end

-- Share request to one member: "H1|<questID>|<name>". Only that member reacts.
function Help.EncodeAsk(questID, name) return ("H1|%d|%s"):format(questID, name) end
function Help.DecodeAsk(message)
    if type(message) ~= "string" or #message > 120 then return end
    local id, name = message:match("^H1|(%d+)|([^|]+)$")
    id = tonumber(id)
    if not id or id <= 0 or id > 1000000 then return end
    return id, name
end

-- The nearest point among `points` by `distance(a, b)`; nil when none is measurable.
function Help.Nearest(points, from, distance)
    local best, bestYards
    for _, point in ipairs(points or {}) do
        local yards = distance(from, point)
        if yards and (not bestYards or yards < bestYards) then best, bestYards = point, yards end
    end
    return best, bestYards
end
