-- Performance of the Junk rules over thousands of listings. Everything here counts calls; nothing reads wall time.
local ct = ...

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
