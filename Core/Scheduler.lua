local _, addon = ...
-- One clock for FQN's background polls (smart key, auto-fade, world map badges ...)
-- instead of an OnUpdate frame each. Jobs run at their interval, highest priority first,
-- within a small time budget per frame; a job that does not fit waits for the next frame.
-- Every job is measured (/fqn perf: "tick:<name>") and errors land in /fqn problem.
-- Animations (flash, fade-in, notice cards) keep their own short-lived OnUpdate.
local Scheduler = {jobs = {}, BUDGET_MS = 2}
addon.Scheduler = Scheduler

local function Clock()
    if debugprofilestop then return debugprofilestop() end
    return (os and os.clock and os.clock() or 0) * 1000
end

-- name: unique; interval: seconds; fn(elapsed); options.when() -> run only while true;
-- options.priority: higher runs first (default 0). Re-registering a name replaces the job.
function Scheduler.Every(name, interval, fn, options)
    options = options or {}
    local job = {name = name, interval = interval, fn = fn, when = options.when, priority = options.priority or 0, wait = 0}
    for index, existing in ipairs(Scheduler.jobs) do
        if existing.name == name then Scheduler.jobs[index] = job Scheduler.Start() return job end
    end
    Scheduler.jobs[#Scheduler.jobs + 1] = job
    table.sort(Scheduler.jobs, function(a, b) return a.priority > b.priority end)
    Scheduler.Start()
    return job
end

function Scheduler.Cancel(name)
    for index, job in ipairs(Scheduler.jobs) do
        if job.name == name then table.remove(Scheduler.jobs, index) return true end
    end
    return false
end

-- Advances all jobs by `elapsed` seconds and runs the due ones within the budget.
-- Returns the number of jobs run.
function Scheduler.Step(elapsed)
    local started, ran = Clock(), 0
    for _, job in ipairs(Scheduler.jobs) do
        job.wait = job.wait + (elapsed or 0)
        if job.wait >= job.interval and (not job.when or job.when()) then
            if ran > 0 and Clock() - started > Scheduler.BUDGET_MS then break end
            local waited = job.wait
            job.wait = 0
            local measure = addon.Performance and addon.Performance:Begin()
            if addon.ErrorLog then addon.ErrorLog.Call("tick:" .. job.name, job.fn, waited) else job.fn(waited) end
            if measure then addon.Performance:Finish("tick:" .. job.name, measure) end
            ran = ran + 1
        end
    end
    return ran
end

function Scheduler.Start()
    if Scheduler.frame or not CreateFrame then return end
    Scheduler.frame = CreateFrame("Frame")
    Scheduler.frame:SetScript("OnUpdate", function(_, elapsed) Scheduler.Step(elapsed) end)
end
