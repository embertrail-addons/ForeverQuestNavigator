local _, addon = ...
-- Remembers Lua errors raised inside FQN's own entry points (events, refresh,
-- tickers) so /fqn problem can include them without BugSack. Errors are still
-- passed to the game's error handler; FQN keeps running.
local Log = {MAX = 10}
addon.ErrorLog = Log

function Log.Attach(store) Log.store = store end

local function Entries()
    if type(Log.store) ~= "table" then Log.store = {} end
    Log.store.entries = type(Log.store.entries) == "table" and Log.store.entries or {}
    return Log.store.entries
end

-- Keeps only the first line and the first FQN file:line of the stack; no player data.
local function Clean(message)
    message = tostring(message or "unknown error"):match("^[^\n]*") or "unknown error"
    message = message:gsub("Interface[/\\]AddOns[/\\]", "")
    return message:sub(1, 240)
end

function Log.Record(where, message, stack, version, clock)
    local entries, text = Entries(), Clean(message)
    for _, entry in ipairs(entries) do
        if entry.message == text and entry.where == where then
            entry.count, entry.last = entry.count + 1, clock or entry.last
            if version and entry.version ~= version then
                entry.firstVersion = entry.firstVersion or entry.version
                entry.version = version
            end
            return entry
        end
    end
    if not Log.told and addon.Notice and addon.L and addon.L.ErrorReportHint then
        Log.told = true
        pcall(addon.Notice, addon.L.ErrorReportHint, "warning")
    end
    local origin = type(stack) == "string" and stack:match("ForeverQuestNavigator[/\\]([%w/\\_]+%.lua:%d+)") or nil
    local entry = {where = tostring(where), message = text, origin = origin, count = 1, version = version,
        first = clock, last = clock}
    table.insert(entries, 1, entry)
    while #entries > Log.MAX do table.remove(entries) end
    return entry
end

-- Number of recorded errors (with repeats) seen in `version`.
function Log.CountFor(version)
    local count = 0
    for _, entry in ipairs(Entries()) do
        if entry.version == version then count = count + (entry.count or 1) end
    end
    return count
end

-- Runs fn(...) and records an error instead of breaking the caller.
function Log.Call(where, fn, ...)
    local args, count = {...}, select("#", ...)
    local stack
    local ok, result = xpcall(function() return fn(unpack(args, 1, count)) end, function(err)
        stack = debugstack and debugstack(2) or nil
        return err
    end)
    if ok then return result end
    Log.Record(where, result, stack, Log.version, GetServerTime and GetServerTime() or nil)
    local handler = geterrorhandler and geterrorhandler()
    -- Outside the game (tests) there is no error handler: keep failing loudly.
    if not handler then error(result, 0) end
    pcall(handler, result)
end

-- ADDON_ACTION_BLOCKED / ADDON_ACTION_FORBIDDEN naming this addon: remembered with the
-- protected function so /fqn problem shows it. Returns true the first time per function.
function Log.Blocked(event, addonName, action, ownName, clock)
    if addonName ~= ownName then return end
    local where = event == "ADDON_ACTION_FORBIDDEN" and "forbidden" or "blocked"
    local message = tostring(action or "?")
    local entries = Entries()
    for _, entry in ipairs(entries) do
        if entry.where == where and entry.message == Clean(message) then
            Log.Record(where, message, nil, Log.version, clock)
            return false
        end
    end
    Log.Record(where, message, nil, Log.version, clock)
    return true
end

function Log.Wrap(where, fn)
    return function(...) return Log.Call(where, fn, ...) end
end

-- With a version, only errors seen in that version are listed one by one; errors last seen
-- in older versions (fixed since) become one line with their count.
function Log.Summary(version)
    local entries = Entries()
    if #entries == 0 then return {"errors=none"} end
    local current, older = entries, 0
    if type(version) == "string" then
        current = {}
        for _, entry in ipairs(entries) do
            if entry.version == version then current[#current + 1] = entry else older = older + 1 end
        end
    end
    local lines = {#current > 0 and ("errors=%d"):format(#current) or "errors=none"}
    if older > 0 then lines[#lines + 1] = ("olderErrors=%d (last seen in older versions; /fqn problem clear removes them)"):format(older) end
    for _, entry in ipairs(current) do
        local versions = entry.firstVersion and (entry.firstVersion .. "–" .. (entry.version or "?")) or (entry.version or "?")
        lines[#lines + 1] = ("- %s x%d [%s]%s %s"):format(entry.where, entry.count, versions,
            entry.origin and (" " .. entry.origin) or "", entry.message)
    end
    return lines
end

function Log.Clear() Entries() Log.store.entries = {} end
