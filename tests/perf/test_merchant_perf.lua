-- Performance of merchant visits: full bags opened five times, and the Junk rules over thousands of
-- listings. Everything here counts work or retained tables; nothing reads wall time.
local ct = ...
local here = debug.getinfo(1, "S").source:match("^@(.*)/[^/]+$")
local H = assert(loadfile(here .. "/../ct/helpers.lua"))()

-- The backpack and four 36-slot bags: more slots than either client offers today.
local BAGS = { 16, 36, 36, 36, 36 }
-- Every count is the same from visit SETTLED on, so later visits only repeat it. One visit can cost 30 seconds
-- with Blizzard's own UI code (offline level 10 and later), and CheckThat allows 300 seconds for a file.
local SLOTS, SETTLED, CYCLES = 160, 3, 5

local KINDS = {
    function() return { quality = 0 } end, -- gray: sells
    function() return { quality = 1 } end, -- white junk: sells
    function() return { quality = 1, class = 2, subclass = 14, loc = "INVTYPE_WEAPON" } end, -- tool: held
    function() return { quality = 0, class = 4, subclass = 1, loc = "INVTYPE_CHEST" } end, -- uncollected: held
    function() return { quality = 0 } end, -- marked in KeepThat
    function() return { quality = 0 } end, -- ignored
    function() return { quality = 0, class = 4, subclass = 1, loc = "INVTYPE_CHEST" } end, -- appearance unknown: judged, 12 a visit
    function() return { quality = 1, class = 7, subclass = 5 } end, -- trade good: held
}

-- Tables and entries reachable from root. The log is a capped ring and is checked on its own.
local function retained(root, skip)
    local seen, tables, entries = {}, 0, 0
    local function walk(t)
        if seen[t] or t == skip then return end
        seen[t] = true
        tables = tables + 1
        for k, v in pairs(t) do
            entries = entries + 1
            if type(k) == "table" then walk(k) end
            if type(v) == "table" then walk(v) end
        end
    end
    walk(root)
    return tables, entries
end

ct.test("perf119 full bags at a merchant five times retain nothing and leave no timer", function(ctx)
    local items = {}
    for i = 1, SLOTS do items[i] = KINDS[(i - 1) % #KINDS + 1]() end
    local w = H.world(ctx, items, { bags = BAGS })
    local ns = w.ns
    w.settings.autoSellGreys = true
    for i, item in ipairs(items) do
        local kind = (i - 1) % #KINDS + 1
        if kind == 4 then w.appearance[item.id] = "missing"
        elseif kind == 5 then w.kept[item.id] = true
        elseif kind == 6 then ns.db.ignored[item.id] = true
        elseif kind == 7 then w.appearance[item.id] = "error"
        elseif kind == 8 then w.quotes[item.id], ns.db.prices[item.id] = { 500, 0 }, { ns.Core.Today() - 1, 500 } end
    end

    local scheduled, pending, frames, signals, reads = 0, 0, 0, 0, 0
    local after = ns.Adapter.After
    ns.Adapter.After = function(seconds, fn)
        scheduled, pending = scheduled + 1, pending + 1
        return after(seconds, function() pending = pending - 1; fn() end)
    end
    local create = CreateFrame
    CreateFrame = function(...) frames = frames + 1; return create(...) end
    local signal = ns.Rules.JunkSignal
    ns.Rules.JunkSignal = function(...) signals = signals + 1; return signal(...) end
    local info = C_Container.GetContainerItemInfo
    C_Container.GetContainerItemInfo = function(...) reads = reads + 1; return info(...) end

    local cycles = {}
    for cycle = 1, CYCLES do
        w.put()
        local sold, t0, f0, s0, r0 = #w.sold, scheduled, frames, signals, reads
        ctx.fire("MERCHANT_SHOW")
        local steps = 0
        repeat
            ctx.advance(0.1)
            steps = steps + 1
            local v = ns.Merchant.visit
        until (v and not v.job and #w.sold > sold) or steps >= 600
        w.advance(3)
        ctx.ok(ns.Merchant.visit and not ns.Merchant.visit.job, "the batch finished in cycle " .. cycle)
        ctx.fire("MERCHANT_CLOSED")
        w.advance(5)
        ctx.eq(pending, 0, "no timer pending after close, cycle " .. cycle)
        local idle = scheduled
        w.advance(5)
        ctx.eq(scheduled, idle, "nothing reschedules itself after close, cycle " .. cycle)
        ctx.eq(ns.Merchant.visit, nil)
        w.chat = {}
        local dbTables, dbEntries = retained(SellThatDB, SellThatDB.log)
        local nsTables, nsEntries = retained(ns, SellThatDB.log)
        cycles[cycle] = { sold = #w.sold - sold, timers = scheduled - t0, frames = frames - f0,
            signals = signals - s0, reads = reads - r0, dbTables = dbTables, dbEntries = dbEntries,
            nsTables = nsTables, nsEntries = nsEntries }
    end
    local a, b = cycles[SETTLED], cycles[CYCLES]
    for cycle = 1, CYCLES do ctx.eq(cycles[cycle].sold, 52, "40 Junk and 12 judged sales, cycle " .. cycle) end
    for _, key in ipairs({ "dbTables", "dbEntries", "nsTables", "nsEntries" }) do
        ctx.ok(b[key] <= a[key], ("%s grew from %d to %d"):format(key, a[key], b[key]))
    end
    for cycle = 2, CYCLES do ctx.eq(cycles[cycle].frames, 0, "no frame is created after the first visit, cycle " .. cycle) end
    for _, key in ipairs({ "timers", "signals", "reads" }) do ctx.eq(b[key], a[key], key .. " per visit") end
    ctx.ok(#SellThatDB.log <= 200, "the log stays capped")
end)

-- Counts the calls a Rules function makes to the public functions it is built on.
local function counted(ns, fn)
    local R, n, real = ns.Rules, {}, {}
    for _, name in ipairs({ "Price", "Median", "SellProjection" }) do
        real[name], n[name] = R[name], 0
        R[name] = function(...) n[name] = n[name] + 1; return real[name](...) end
    end
    local result = { fn() }
    for name, f in pairs(real) do R[name] = f end
    return n, unpack(result)
end

ct.test("perf119 JunkSignal reads each listing once over thousands of listings", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns = ctx.ns
    local s, today = ns.Defaults.FillSettings({}), ns.Core.Today()
    s.junkWindow = 30
    for _, listings in ipairs({ 100, 200 }) do
        local history = {}
        for age = 0, 29 do
            local rows = {}
            for i = 1, listings do rows[#rows + 1], rows[#rows + 2] = 900 + i % 7, 2 end
            history[today - age] = { [70001] = rows }
        end
        local n, verdict = counted(ns, function() return ns.Rules.JunkSignal(history, 70001, today, 100, 500, s) end)
        ctx.eq(verdict, "market", "the data is assessed, not refused")
        -- One price check per listing, one for the merchant price and at most a few per day in the projections.
        ctx.ok(n.Price >= 30 * listings and n.Price <= 30 * listings + 8 * 30 + 8, "price checks " .. n.Price)
        ctx.ok(n.Median <= 31, "one median per day and one over the days, got " .. n.Median)
        ctx.ok(n.SellProjection <= 31, "one projection per day, got " .. n.SellProjection)
    end
end)

ct.test("perf119 NoAuctionValue reads each observation once over thousands of observations", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns = ctx.ns
    local today = ns.Core.Today()
    for _, size in ipairs({ 1000, 2000 }) do
        local sources = {}
        for source = 1, 3 do
            sources[source] = {}
            for i = 1, size do sources[source][i] = { day = today - i % 8, copper = 50 } end
        end
        local n, proven = counted(ns, function() return ns.Rules.NoAuctionValue(sources, today, 100, 500) end)
        ctx.eq(proven, true)
        ctx.ok(n.Price >= 3 * size and n.Price <= 3 * size + 4, "price checks " .. n.Price)
        ctx.eq(n.Median, 1)
    end
end)
