-- Optional integrations (Auctionator, KeepThat, CheckThat): each detects its addon, starts in pcall, and on any
-- failure turns itself off for the session and says why. Nothing here may raise an error.
local _, ns = ...
local I = { entries = {}, order = {} }
ns.Integrations = I

function I.Register(key, spec)
    if not I.entries[key] then I.order[#I.order + 1] = key end
    I.entries[key] = { key = key, spec = spec }
end

local function detected(e)
    local ok, found = pcall(e.spec.detect)
    return ok and found and true or false
end

function I.Enabled(key)
    local e = I.entries[key]
    if not e or not e.spec.setting then return true end
    local s = ns.db and ns.db.settings
    if not s then return true end
    return s[e.spec.setting] ~= false
end

function I.Available(key)
    local e = I.entries[key]
    return e ~= nil and detected(e)
end

function I.Fail(key, why)
    local e = I.entries[key]
    if not e or e.state == "failed" then return end
    e.state, e.reason = "failed", tostring(why)
    ns.Log.Failure(key, why)
    if e.spec.stop then pcall(e.spec.stop) end
end

local function startOne(e)
    if e.state or not I.Enabled(e.key) or not detected(e) then return end
    e.state = "working"
    local ok, result, why = pcall(e.spec.start or function() end)
    if not ok then I.Fail(e.key, result)
    elseif result == false then I.Fail(e.key, why or "it could not integrate")
    else ns.Log.Record(e.key, "started") end
end

-- Starts every detected, enabled integration not yet started; safe to call again (late-loading addons).
function I.Start()
    for _, key in ipairs(I.order) do startOne(I.entries[key]) end
end

function I.SetEnabled(key, on)
    local e = I.entries[key]
    if not (e and e.spec.setting and ns.db and ns.db.settings) then return false end
    ns.db.settings[e.spec.setting] = on and true or false
    if on then
        startOne(e)
    elseif e.state == "working" then
        if e.spec.stop then pcall(e.spec.stop) end
        e.state = nil
    end
    return true
end

function I.Active(key)
    local e = I.entries[key]
    if not (e ~= nil and I.Enabled(key) and e.state == "working") then return false end
    if e.spec.dynamic and not detected(e) then return false end
    return true
end

-- "off", "working", "not detected" or "failed: <why>".
function I.Status(key)
    local e = I.entries[key]
    if not e then return "not detected" end
    if not I.Enabled(key) then return "off" end
    if e.state == "failed" then return "failed: " .. e.reason end
    if e.state == "working" then
        if e.spec.dynamic and not detected(e) then return "not detected" end
        return "working"
    end
    return detected(e) and "not started" or "not detected"
end
