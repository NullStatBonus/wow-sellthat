-- Namespace and shared state. ns.L comes from Locales/enUS.lua (loaded first).
local addonName, ns = ...
ns.name = addonName
ns.L = ns.L or setmetatable({}, { __index = function(_, key) return key end })
ns.state = {}
local Log = { lines = {}, failures = {} }
ns.Log = Log

local LIMIT = 200
local function entries()
    return ns.db and ns.db.log or Log.lines
end

local function changed()
    if ns.LogWindow then pcall(ns.LogWindow.Changed) end
end

local function failure(area, text)
    Log.failures[area] = text
    Log.lastFailure = area
end

-- LibStub can upgrade the same table in place. Bind once per active constructor.
local constructor, logger
function Log.Logger()
    local lib = ns.Libraries and ns.Libraries.Provider(12, "NewLogger")
    local create = lib and lib.NewLogger
    if create ~= constructor then
        constructor, logger = create, nil
        if create then
            local ok, value = pcall(create, { addon = "SellThat", entries = entries,
                limit = LIMIT, onChange = changed, onError = failure })
            if ok and type(value) == "table" and type(value.Record) == "function"
                and type(value.Failure) == "function" and type(value.Lines) == "function"
                and type(value.HandleCommand) == "function" then logger = value end
        end
    end
    return logger
end

local function trim(lines)
    while #lines > LIMIT do table.remove(lines, 1) end
end

-- Transfer already formatted records once, preserving previous sessions.
function Log.Attach()
    local lines = ns.db.log
    if ns.db.debugRecording ~= false then
        for _, line in ipairs(Log.lines) do lines[#lines + 1] = line end
    end
    Log.lines = {}
    trim(lines)
end

function Log.Recording()
    return not ns.db or ns.db.debugRecording ~= false
end

function Log.SetRecording(on)
    ns.db.debugRecording = on == true
    changed()
    if ns.Settings then ns.Settings.Redraw() end
end

function Log.Status()
    return Log.Recording() and ns.L["Recording continuously · Last 200 events"] or ns.L["Recording paused"]
end

local function write(method, area, message)
    if not Log.Recording() then
        if method == "Failure" then failure(area, tostring(message):gsub("%c", " ")) end
        return
    end
    local active = Log.Logger()
    local text = tostring(message):gsub("%c", " ")
    if active then
        local ok, result = pcall(active[method], area, text)
        if ok and result ~= nil then return end
        -- A throwing writer could have committed. Never retry that record.
        if not ok then logger = nil; return end
    end
    if method == "Failure" then failure(area, text); text = "FAILED: " .. text end
    local lines = entries()
    lines[#lines + 1] = ("[%s] %s"):format(area, text)
    trim(lines)
    changed()
end

function Log.Record(area, message) write("Record", area, message) end
function Log.Failure(area, message) write("Failure", area, message) end

function Log.Lines(n)
    local active = Log.Logger()
    if active then
        local ok, lines = pcall(active.Lines, n)
        if ok and type(lines) == "table" then return lines end
    end
    local lines, snapshot = entries(), {}
    for i = math.max(1, #lines - (n or #lines) + 1), #lines do
        if type(lines[i]) == "string" then snapshot[#snapshot + 1] = lines[i] end
    end
    return snapshot
end
