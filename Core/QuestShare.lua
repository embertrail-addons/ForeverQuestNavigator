local _, addon = ...
-- Share a quest from the log with the group (the game's own "Share quest"). Only works for
-- quests in the log that the game marks as shareable; nothing is accepted for anyone.
local Share = {}
addon.QuestShare = Share

function Share.Possible()
    return (IsInGroup and IsInGroup()) == true and (QuestLogPushQuest ~= nil)
end

local function LogIndex(questID)
    if C_QuestLog and C_QuestLog.GetLogIndexForQuestID then
        local ok, index = pcall(C_QuestLog.GetLogIndexForQuestID, questID)
        if ok and type(index) == "number" then return index end
    end
    if GetQuestLogIndexByID then
        local ok, index = pcall(GetQuestLogIndexByID, questID)
        if ok and type(index) == "number" and index > 0 then return index end
    end
end

-- Returns true when the share request went out.
function Share.Share(questID)
    local L = addon.L
    local index = Share.Possible() and LogIndex(questID)
    if not index then addon.Notice(L.ShareQuestUnavailable) return false end
    if SelectQuestLogEntry then pcall(SelectQuestLogEntry, index) end
    if GetQuestLogPushable and not GetQuestLogPushable() then addon.Notice(L.ShareQuestUnavailable) return false end
    local ok = pcall(QuestLogPushQuest)
    if not ok then addon.Notice(L.ShareQuestUnavailable) return false end
    local title = C_QuestLog and C_QuestLog.GetTitleForQuestID and C_QuestLog.GetTitleForQuestID(questID)
    addon.Notice(L.ShareQuestDone:format(title or L.QuestNumber:format(questID)), "success")
    return true
end
