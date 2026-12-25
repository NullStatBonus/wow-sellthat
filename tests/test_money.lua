-- Gold by source (G3): attribution rules, and the property that the sources of each day add up to that day's
-- change in GetMoney exactly, over random event sequences (contexts, evidence, gaps, day changes, compaction).
package.path = "tests/?.lua;" .. package.path
local H = require("harness")
local eq = H.eq
local ns = { L = setmetatable({}, { __index = function(_, k) return k end }) }
for _, f in ipairs({ "Model/Rules.lua", "Model/Money.lua", "Model/Finance.lua", "Model/Ledger.lua", "Model/Audit.lua" }) do H.load(f, ns) end
local M, Fin, Audit = ns.Money, ns.Finance, ns.Audit

local function src(parts)
    local out = {}
    for _, p in ipairs(parts) do out[#out + 1] = p[1] .. "=" .. p[2] end
    return table.concat(out, ",")
end

-- Attribution: one context the game shows, else Other.
eq(src(M.Attribute(500, { open = { merchant = true } })), "vendorSale=500", "merchant gain is a vendor sale")
eq(src(M.Attribute(-500, { open = { merchant = true } })), "vendorBuy=-500", "merchant loss is a vendor purchase")
eq(src(M.Attribute(-500, { open = { merchant = true }, repair = true })), "repair=-500", "a repair the player asked for")
eq(src(M.Attribute(500, { open = { merchant = true }, repair = true })), "vendorSale=500", "repair evidence never explains a gain")
eq(src(M.Attribute(90, { open = { loot = true } })), "loot=90", "coin from a loot window")
eq(src(M.Attribute(-90, { open = { loot = true } })), "other=-90", "a loss with loot open is unknown")
eq(src(M.Attribute(800, { quest = true })), "quest=800", "quest turned in this frame")
eq(src(M.Attribute(-60, { open = { ah = true }, post = true })), "ahFee=-60", "deposit at posting")
eq(src(M.Attribute(-6000, { open = { ah = true }, buy = true })), "ahBuy=-6000", "a bid or buyout")
eq(src(M.Attribute(-60, { open = { ah = true }, post = true, buy = true })), "other=-60", "two actions at once: unknown")
eq(src(M.Attribute(-60, { open = { ah = true } })), "other=-60", "AH open with no action: unknown")
eq(src(M.Attribute(4810, { open = { mail = true }, invoice = { bid = 5000, consignment = 250, deposit = 60 } })),
    "ahSale=5000,ahFee=-250,ahFee=60", "a seller invoice that reconciles: sale, cut, returned deposit")
eq(src(M.Attribute(4000, { open = { mail = true }, invoice = { bid = 5000, consignment = 250, deposit = 60 } })),
    "other=4000", "an invoice that does not reconcile: unknown")
eq(src(M.Attribute(100, { open = { mail = true } })), "mail=100", "ordinary mail money")
eq(src(M.Attribute(100, { open = { trade = true } })), "mail=100", "trade")
eq(src(M.Attribute(-100, { open = { taxi = true } })), "flight=-100", "flight")
eq(src(M.Attribute(-100, { open = { trainer = true } })), "training=-100", "training")
eq(src(M.Attribute(100, { open = { mail = true, merchant = true } })), "other=100", "overlapping windows: unknown")
eq(src(M.Attribute(100, {})), "other=100", "no context: unknown")
eq(#M.Attribute(0, { open = { merchant = true } }), 0, "no change, no part")

-- Coverage: the first balance is not income; a gap at login is recorded apart.
local DAY = 86400
local s = M.New({})
eq(M.Observe(s, "A-R", "A", "R", 100 * DAY, 5000), 0, "first read starts coverage")
M.Record(s, "A-R", 100 * DAY + 10, 5500, M.Attribute(500, { open = { merchant = true } }))
eq(M.Observe(s, "A-R", "A", "R", 100 * DAY + 20, 7500), 2000, "money changed while not watched: a gap")
local d = s.chars["A-R"].days[100]
eq(d.u, 2000, "gap kept apart")
eq(d.i.vendorSale, 500, "the sale")
local net, change = M.DayNet(d)
eq(net, 500, "sources net")
eq(change, 500, "the day's observed change without the gap")

-- Property test: random sequences of money events, logins and days.
math.randomseed(12)
local CTXS = { { open = { merchant = true } }, { open = { merchant = true }, repair = true }, { open = { loot = true } },
    { quest = true }, { open = { ah = true }, post = true }, { open = { ah = true }, buy = true }, { open = { ah = true } },
    { open = { mail = true } }, { open = { trade = true } }, { open = { taxi = true } }, { open = { trainer = true } }, {},
    { open = { mail = true, trade = true } }, { open = { merchant = true }, quest = true } }
for run = 1, 200 do
    local store = M.New({})
    local key, t, bal = "C" .. run .. "-R", 20000 * DAY + math.random(0, DAY), math.random(0, 10000000)
    M.Observe(store, key, "C", "R", t, bal)
    local start, deltas, gaps = bal, 0, 0
    for _ = 1, math.random(20, 120) do
        t = t + math.random(1, 9) * 3600
        local roll = math.random()
        if roll < 0.08 then -- a login: perhaps money moved while away
            local nb = math.max(0, bal + math.random(-5000, 5000))
            gaps = gaps + (nb - bal)
            bal = nb
            M.Observe(store, key, nil, nil, t, bal)
        else
            local delta = math.random(-200000, 200000)
            if bal + delta < 0 then delta = -bal end
            local ctx = CTXS[math.random(#CTXS)]
            if roll > 0.9 then
                local bid, cut, dep = math.random(1, 100000), math.random(0, 5000), math.random(0, 3000)
                ctx = { open = { mail = true }, invoice = { bid = bid, consignment = cut, deposit = dep } }
                if math.random() < 0.7 then delta = bid + dep - cut end
            end
            bal = bal + delta
            deltas = deltas + delta
            M.Record(store, key, t, bal, M.Attribute(delta, ctx))
        end
        if math.random() < 0.05 then M.Compact(store, ns.Rules.Day(t)) end
    end
    local c = store.chars[key]
    local sumNet, sumGap = 0, 0
    for _, day in pairs(c.days) do
        local n, ch = M.DayNet(day)
        eq(n, ch, "run " .. run .. ": sources of a day add up to the day's change in GetMoney")
        sumNet, sumGap = sumNet + n, sumGap + day.u
    end
    eq(sumNet, deltas, "run " .. run .. ": all sources add up to every recorded GetMoney change")
    eq(sumGap, gaps, "run " .. run .. ": gaps are apart")
    eq(c.bal, bal, "run " .. run .. ": last balance")
    eq(c.bal - start, sumNet + sumGap, "run " .. run .. ": purse change explained exactly")
    local job = Audit.Start({ money = store, ledger = ns.Ledger.New({}).s, lots = {}, today = ns.Rules.Day(t) })
    local steps = 0
    repeat steps = steps + 1 until Audit.Step(job, 25)
    eq(#job.problems, 0, "run " .. run .. ": audit finds nothing: " .. tostring(job.problems[1]))
    H.n = H.n + 1
    assert(steps >= 1 and job.checks > 0, "audit ran")
end

-- A late notification moves the original receipt exactly once, even across midnight.
do
    local store = M.New({})
    M.Observe(store, "K", "K", "R", 10 * DAY - 2, 10)
    M.Record(store, "K", 10 * DAY - 1, 20, M.Attribute(10, {}))
    local c = store.chars.K
    M.Record(store, "K", 10 * DAY - 1, 25, M.Attribute(5, {}))
    M.Record(store, "K", 10 * DAY, 25, {})
    eq(M.ConfirmLoot(c, c.ev[1]), false, "cannot revise an earlier gain")
    eq(M.ConfirmLoot(c, c.ev[2]), true, "latest gain confirmed")
    eq(M.ConfirmLoot(c, c.ev[2]), false, "confirmation used once")
    eq(c.days[9].i.loot, 5, "credit original day")
    eq(c.days[9].i.other, 10, "keep prior income")
    eq(c.days[10].i.loot, nil, "no new income")
    eq(Fin.Sources(store, { "K" }, 9, 10).total.net, 15, "net unchanged")
    local audit = Audit.Start({ money = store, ledger = ns.Ledger.New({}).s, lots = {}, today = 10 })
    repeat until Audit.Step(audit, 3)
    eq(#audit.problems, 0, "raw and daily totals agree after confirmation")
end

-- Compaction: raw events go after 7 days; daily totals stay (no replay needed).
local cs = M.New({})
M.Observe(cs, "K-R", "K", "R", 200 * DAY, 0)
for i = 1, 20 do M.Record(cs, "K-R", 200 * DAY + i * DAY / 2, i * 100, M.Attribute(100, { open = { loot = true } })) end
local before = Fin.Sources(cs, { "K-R" }, 0, 300).total.net
M.Compact(cs, 210)
eq(#cs.chars["K-R"].ev < 20, true, "old raw events dropped")
eq(Fin.Sources(cs, { "K-R" }, 0, 300).total.net, before, "totals unchanged by compaction")
local job = Audit.Start({ money = cs, ledger = ns.Ledger.New({}).s, lots = {}, today = 210 })
repeat until Audit.Step(job, 3)
eq(#job.problems, 0, "audit after compaction")
-- The audit finds a planted mismatch.
cs.chars["K-R"].days[205].i.loot = cs.chars["K-R"].days[205].i.loot + 1
job = Audit.Start({ money = cs, ledger = ns.Ledger.New({}).s, lots = {}, today = 210 })
repeat until Audit.Step(job, 3)
eq(#job.problems >= 1, true, "a changed day total is found")

-- Finance: balances carry the last known close; a realm point only on a day with a record.
local fs = M.New({})
M.Observe(fs, "A-R", "A", "R", 10 * DAY, 1000)
M.Observe(fs, "B-R", "B", "R", 12 * DAY, 500)
M.Record(fs, "A-R", 13 * DAY, 1500, M.Attribute(500, { quest = true }))
local pts = Fin.Balances(fs, Fin.Keys(fs, "R"), 9, 14)
eq(#pts, 3, "days 10, 12 and 13")
eq(pts[1].value, 1000, "day 10: only A, B not yet covered")
eq(#pts[1].chars, 1, "B left out before its first record")
eq(pts[2].value, 1500, "day 12: A carried")
eq(pts[2].chars[1].carried, true, "A is last known")
eq(pts[3].value, 2000, "day 13")
local srcs = Fin.Sources(fs, Fin.Keys(fs, "R"), 9, 14)
eq(srcs.total.net, 500, "quest money")
eq(srcs.rows[1].source, "quest", "display order starts with quest rewards")
eq(srcs.first, 10, "coverage starts day 10")
-- a source that both received and paid on one day, and on one day of two characters, counts that day once
do
    local ds = M.New({})
    M.Observe(ds, "A-R", "A", "R", 10 * DAY, 1000)
    M.Observe(ds, "B-R", "B", "R", 10 * DAY, 1000)
    local da, db = ds.chars["A-R"].days, ds.chars["B-R"].days
    for _, d in ipairs({ da, db }) do d[10] = d[10] or {} ; d[10].u = d[10].u or 0; d[10].i = { loot = 5 }; d[10].p = { loot = 3 } end
    local loot
    for _, r in ipairs(Fin.Sources(ds, { "A-R", "B-R" }, 9, 11).rows) do if r.source == "loot" then loot = r end end
    eq(loot.received, 10, "received kept"); eq(loot.paid, 6, "paid kept")
    eq(loot.days, 1, "one day with movement, not four")
end
eq(#Fin.SourceSeries(fs, { "A-R" }, "quest", 9, 14), 2, "per day series of a source (days with records)")
local a, b = Fin.Window("d7", 100, nil)
eq(b - a, 6, "last 7 days inclusive")
-- Downsample keeps endpoints and extremes, at most 120 points.
local long = {}
for i = 1, 365 do long[i] = { day = i, value = (i == 200) and 999999 or (i == 50 and -5 or i) } end
local ds = Fin.Downsample(long, 120)
H.n = H.n + 1
assert(#ds <= 120, "at most 120 points: " .. #ds)
eq(ds[1].day, 1, "first kept")
eq(ds[#ds].day, 365, "last kept")
local hasMax, hasMin = false, false
for i, p in ipairs(ds) do
    if p.value == 999999 then hasMax = true end
    if p.value == -5 then hasMin = true end
    if i > 1 then H.n = H.n + 1; assert(p.day > ds[i - 1].day, "time order") end
end
eq(hasMax and hasMin, true, "extremes kept")
do
    local results = Fin.Trading({ done = {
        { strategy = "own", projected = 600, realized = 500 },
        { strategy = "own", projected = 200, realized = -20 },
        { route = "vendor", projected = 5, realized = 5 },
        { projected = 9, realized = 7 },
    } }, {
        { owner = "A", qty = 3, reserved = 2, unit = 200, time = 10 * 86400 },
        { owner = "A", qty = 1, unit = 90, time = 26 * 86400 },
        { owner = "A", qty = 1, unit = 50 },
        { owner = "B", qty = 2, unit = 999, time = 10 * 86400 },
    }, { A = true }, 40)
    eq(results.strategies.own.realized, 480, "realized includes known expired deposits")
    eq(results.strategies.own.projected, 800, "matched projection")
    eq(results.strategies.vendor.count, 1, "vendor results separate")
    eq(results.strategies.unknown.realized, 7, "legacy purchases stay unattributed")
    eq(results.ages[30].cost, 600, "reserved units counted once in the correct scope")
    eq(results.ages[14].cost, 90, "14-day boundary")
    eq(results.ages.unknown.qty, 1, "unknown acquisition day stays separate")
end

-- Twin view compares observed receipts and spending without inferring profit.
do
    local store = M.New({})
    M.Observe(store, "A", "A", "R", 10 * DAY, 1000)
    M.Observe(store, "B", "B", "R", 10 * DAY, 1000)
    M.Record(store, "A", 10 * DAY, 1300, {{"vendorSale",400},{"vendorBuy",-50},{"repair",-50}})
    M.Record(store, "B", 10 * DAY, 1150, {{"ahSale",200},{"ahFee",-10},{"ahFee",5},{"ahBuy",-55},{"loot",10}})
    M.Observe(store, "A", "A", "R", 12 * DAY, 2000)
    M.Record(store, "A", 12 * DAY, 1600, {{"ahBuy",-400}})
    local flow = Fin.CashFlow(store, {"A","B"}, 10, 12)
    eq(#flow.days, 2, "absent days stay absent")
    eq(flow.days[2].gap, true, "offline gap retained")
    eq(flow.days[1].both.net, 440, "same-day receipts exclude loot")
    eq(flow.vendor.net, 300, "merchant purchases and repairs are outflows")
    eq(flow.ah.received, 205, "refunds are receipts")
    eq(flow.ah.net, -260, "bid costs and fees count once")
    eq(flow.both.net, 40, "offline gain is excluded")
    eq(Fin.CashFlow(store, {"A"}, 12, 12).both.net, -400, "character and date filter")
end

H.done()
