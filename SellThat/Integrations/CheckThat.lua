-- CheckThat, the in-game test runner. Every CheckThat call lives here, existence-checked and in pcall, so SellThat
-- behaves the same with CheckThat missing, old or idle. Facts go out through ns.CheckThat.Report(key, value);
-- entries register at PLAYER_LOGIN (or at once when CheckThat loads after login). Entries never write, never
-- return a character name, and return scalars of at most 120 characters.
local _, ns = ...
local A, R, F, E = ns.Adapter, ns.Rules, ns.Flips, ns.Engine

local KEY = "checkthat"
local CT = { ADDON = "SellThat", ORDER = {}, entries = {}, COMMANDS = { "/st", "/sellthat" } }
ns.CheckThat = CT

local function api()
    local t = A.Resolve("CheckThat")
    return type(t) == "table" and t or nil
end

function CT.Detect() return api() ~= nil end

local function activePlan()
    if not ns.Integrations.Active(KEY) then return false end
    local t = api()
    if not t or type(t.ActiveRun) ~= "function" then return false end
    local ok, title = pcall(t.ActiveRun, CT.ADDON)
    if not ok then ns.Integrations.Fail(KEY, "ActiveRun: " .. tostring(title)); return false end
    return title
end

function CT.FoundationActive()
    return activePlan() == "SellThat foundation plan"
end

-- Keep names and balances out of the bounded log. GetTime is relative to this client session.
function CT.Probe(event, detail)
    if activePlan() ~= "SellThat live probes" then return end
    local now = A.Clock()
    if type(now) ~= "number" then return end
    local line = ("%s %.3f"):format(event, now)
    if detail then line = line .. " " .. detail end
    ns.Log.Record("probe", line)
end

function CT.ProbePost(req)
    if req.info.api == "PostItem" then
        CT.Probe("PostItem", ("%d %s %s"):format(req.made, tostring(req.info.buyout), table.concat(req.ids, ",")))
    end
end

function CT.ProbeSale(id, mail)
    CT.Probe("sale", ("%s %s %s"):format(tostring(mail.buyout), tostring(id), tostring(mail.invoiceCount)))
end

for _, event in ipairs({ "MERCHANT_SHOW", "MERCHANT_CLOSED", "LOOT_OPENED", "LOOT_CLOSED", "CHAT_MSG_MONEY", "MAIL_SHOW", "MAIL_CLOSED" }) do
    A.OnEvent(event, function() CT.Probe(event) end)
end

function CT.CanReport()
    local t = api()
    return ns.Integrations.Active(KEY) and t ~= nil and type(t.Report) == "function"
end

function CT.Report(key, value)
    if not ns.Integrations.Active(KEY) then return end
    local t = api()
    if not t or type(t.Report) ~= "function" then return end
    local ok, err = pcall(t.Report, CT.ADDON, key, value)
    if not ok then ns.Integrations.Fail(KEY, "Report: " .. tostring(err)) end
end

local function add(name, fn)
    CT.ORDER[#CT.ORDER + 1] = name
    CT.entries[name] = fn
end

local function cut(s) return (tostring(s):sub(1, 120)) end

-- "0.0.5" is 5: major*10000 + minor*100 + patch.
function CT.VersionNumber(v)
    local major, minor, patch = tostring(v):match("^v?(%d+)%.(%d+)%.(%d+)")
    if not major then return nil end
    return tonumber(major) * 10000 + tonumber(minor) * 100 + tonumber(patch)
end

add("version", function() return CT.VersionNumber(A.Version()) end)

-- The value /st get prints for a setting key, or nothing for an unknown key.
add("setting", function(key)
    local k = type(key) == "string" and ns.Slash.KEYS[key:lower()]
    if k then return cut(ns.Defaults.Text(k, ns.db.settings[k])) end
end)

-- The scan budget in copper for a gold amount and a share in basis points (the guard's own arithmetic).
add("budget", function(gold, bp) return F.Budget(tonumber(gold), tonumber(bp)) end)

-- Copper for money text such as "12g 5s"; nothing when it does not parse.
add("parseMoney", function(text) return F.ParseMoney(tostring(text)) end)

-- Three price-only opportunities. The one-unit demand cap reduces two batches.
-- "picks:3;spent:18000;partial:2;over:0" proves the plan never spends more than the budget.
add("budgetDemo", function()
    local T = 20000
    -- Ten steady days (the sale-speed gate needs a price on 10 of 14 days), then today's price: the dip day is an
    -- outlier, so it is not in the trend (3 kept days needed).
    local function obs(last)
        local o = {}
        for d = 10, 1, -1 do o[#o + 1] = { day = T - d, copper = 10000 } end
        o[#o + 1] = { day = T, copper = last }
        return o
    end
    local rows = E.Opportunities({ today = T, house = "faction", bags = {},
        prices = { [1] = obs(5000), [2] = obs(6000), [3] = obs(7000) },
        scan = { [1] = { available = 3 }, [2] = { available = 10 }, [3] = { available = 1 } }, vendor = {} },
        { minProfit = 0, minMarginBp = 0, maxAgeDays = 1, windowDays = 14, minPoints = 3 })
    local plan = F.Plan(rows, 70000, { minProfit = 1000, minMarginBp = 3000 })
    local partial = 0
    for _, p in ipairs(plan.picks) do if p.partial then partial = partial + 1 end end
    return cut(("picks:%d;spent:%d;partial:%d;over:%d"):format(#plan.picks, plan.spent, partial, plan.spent > 70000 and 1 or 0))
end)

-- Whether the scan reminder is due for a scan that is `hours` old (nothing when hours is unknown).
add("scanDue", function(hours)
    hours = tonumber(hours)
    if not hours then return end
    local now = 1000000
    return (E.ScanDue({ time = now - hours * 3600 }, now, ns.db.settings.remindHours))
end)

-- G3 on a fixed sequence: 40 money changes over 3 days through Money.Attribute and Money.Record, with every
-- context; "days:3;mismatch:0;other:N" proves the sources of each day add up to the purse change.
add("goldBySource", function()
    local M = ns.Money
    local store = M.New({})
    local t, bal = 1700000000, 100000
    M.Observe(store, "Demo-Realm", "Demo", "Realm", t, bal)
    local ctxs = { { open = { merchant = true } }, { open = { merchant = true }, repair = true }, { open = { loot = true } },
        { quest = true }, { open = { ah = true }, post = true }, { open = { ah = true }, buy = true },
        { open = { mail = true }, invoice = { bid = 5000, consignment = 250, deposit = 60 } }, { open = { taxi = true } },
        {}, { open = { mail = true, trade = true } } }
    local deltas = { 1234, -500, 77, 9000, -60, -3000, 4810, -120, 15, -999 }
    for i = 1, 40 do
        local k = (i - 1) % #ctxs + 1
        bal = bal + deltas[k]
        t = t + 6000
        M.Record(store, "Demo-Realm", t, bal, M.Attribute(deltas[k], ctxs[k]))
    end
    local days, bad, other = 0, 0, 0
    for _, d in pairs(store.chars["Demo-Realm"].days) do
        days = days + 1
        local net, change = M.DayNet(d)
        if net ~= change then bad = bad + 1 end
        other = other + (d.i.other or 0) + (d.p.other or 0)
    end
    return cut(("days:%d;mismatch:%d;other:%d"):format(days, bad, other))
end)

-- The AH tab: "<state>;conflicts=<n>" (paneltabs, tabsystem, button or none).
add("ahtab", function() return cut(("%s;conflicts=%d"):format(ns.AHTab.state, ns.AHTab.conflicts or 0)) end)

-- This character's money record: "days:<n>;raw:<n>" (no amounts, no names).
add("money", function()
    local c = ns.db.money.chars[A.CharKey() or ""]
    if not c then return "none" end
    local days = 0
    for _ in pairs(c.days) do days = days + 1 end
    return cut(("days:%d;raw:%d"):format(days, #c.ev))
end)

add("integration", function(key)
    if type(key) == "string" then return cut(ns.Integrations.Status(key)) end
end)

-- "posts:StartAuction;mail:3;tooltip:postcall;mask:ContainerFrame_Update": the game hooks SellThat holds.
add("hooks", function()
    local h = ns.state.hooks or {}
    return cut(("posts:%s;mail:%d;tooltip:%s;mask:%s;money:%s"):format(table.concat(h.posts or {}, "+"), h.mail or 0,
        tostring(ns.Tooltip.path), table.concat(ns.state.maskHooks or {}, "+"), table.concat(ns.state.moneyHooks or {}, "+")))
end)

add("failures", function()
    local out = {}
    for area in pairs(ns.Log.failures or {}) do out[#out + 1] = area end
    table.sort(out)
    return #out > 0 and cut(table.concat(out, ",")) or "none"
end)

local function wrap(name, fn)
    return function(...)
        local ok, a = pcall(fn, ...)
        if ok then return a end -- one value: CheckThat records every return, so a second (nil) made "12,nil"
        ns.Log.Failure(KEY, ("entry %s: %s"):format(name, tostring(a)))
        return ("error: " .. tostring(a)):sub(1, 100)
    end
end

function CT.RegisterEntries()
    if CT.registered or not ns.Integrations.Active(KEY) then return CT.registered or 0 end
    local t = api()
    if not t or type(t.Entry) ~= "function" then return 0 end
    CT.registered = 0
    for _, name in ipairs(CT.ORDER) do
        local ok, stored = pcall(t.Entry, CT.ADDON, name, wrap(name, CT.entries[name]))
        if not ok then ns.Integrations.Fail(KEY, "Entry: " .. tostring(stored)); return CT.registered end
        if stored then CT.registered = CT.registered + 1 end
    end
    if type(t.Commands) == "function" then
        local ok, err = pcall(t.Commands, CT.ADDON, CT.COMMANDS)
        if not ok then ns.Integrations.Fail(KEY, "Commands: " .. tostring(err)) end
    end
    ns.Log.Record(KEY, ("entries registered: %d"):format(CT.registered))
    return CT.registered
end

ns.Integrations.Register(KEY, {
    setting = "checkThat",
    detect = CT.Detect,
    start = function()
        if A.LoggedIn() then CT.RegisterEntries() else A.OnEvent("PLAYER_LOGIN", function() CT.RegisterEntries() end) end
    end,
})
