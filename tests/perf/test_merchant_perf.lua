-- Performance of merchant visits: full bags opened five times. Everything here counts work or retained tables;
-- nothing reads wall time. The file holds one test, because CheckThat allows 300 seconds for a file.
local ct = ...
local here = debug.getinfo(1, "S").source:match("^@(.*)/[^/]+$")
local H = assert(loadfile(here .. "/../ct/helpers.lua"))()

-- The backpack and four 36-slot bags: more slots than either client offers today.
local BAGS = { 16, 36, 36, 36, 36 }
-- Every count is the same from visit SETTLED on, so later visits only repeat it. One visit can cost 30 seconds
-- with Blizzard's own UI code (offline level 10 and later).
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
        local dbTables, dbEntries, nsTables, nsEntries
        if cycle == SETTLED or cycle == CYCLES then -- only these two visits are compared
            dbTables, dbEntries = retained(SellThatDB, SellThatDB.log)
            nsTables, nsEntries = retained(ns, SellThatDB.log)
        end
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
