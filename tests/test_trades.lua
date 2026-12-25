-- covers: Active trading earnings
-- covers: Observed strategy rates
-- Trade history also exercises decision and follow-up evidence.
package.path = "tests/?.lua;" .. package.path
local H = require("harness")
local eq, ns = H.eq, {}
H.load("Model/Rules.lua", ns)
H.load("Model/Trades.lua", ns)
local T, db = ns.Trades, {}
local p = { itemID = 7082, qty = 9, buyUnit = 8722, sellUnit = 12000, nextPrice = 12000,
    lowQty = 9, profit = 24002, depositBurn = 100, route = "market", strategy = "outside", cutBp = 500 }
local id = T.Record(db, p, "A", "home", 100)
eq(T.Record(db, p, "A", "home", 120, "find"), id, "find promotes the displayed pick")
local s = T.Find(db, id)
eq(s.time, 100, "unchanged clock")
eq(s.acted, 120, "action time")
eq(s.cutUnit, 600, "cut per unit")
eq(s.burn, 100, "planned deposit loss")
p.sellUnit = 18800
eq(s.target, 12000, "immutable target")
eq(#T.Due(db, "B", "home", 3700), 0, "different owner")
eq(#T.Due(db, "A", "away", 3700), 0, "different market")
eq(#T.Due(db, "A", "home", 3699), 0, "too early")
T.Observe(db, "A", "home", 3700, 7082, 18000, "own")
eq(s.rejected[1], "own", "own auctions excluded")
T.Observe(db, "A", "home", 3701, 7082, 18000, "partial")
eq(s.checks[1], nil, "partial page cannot hit target")
for i, h in ipairs(T.HOURS) do
    local now = 100 + h * 3600
    eq(T.Due(db, "A", "home", now)[1], 7082, "due")
    T.Observe(db, "A", "home", now, 7082, i == 3 and 12000 or 8925)
    T.Observe(db, "A", "home", now + 1, 7082, 1)
    eq(s.checks[h].time, now, "first observation")
    eq(#T.Due(db, "A", "home", now), 0, "window complete")
end
local other = T.Record(db, p, "A", "home", 300)
T.Observe(db, "A", "home", 25500, 7082, 17000)
eq(T.Find(db, other).checks[1], nil, "no backfill")
eq(T.Find(db, other).checks[6].time, 25500, "actual time")
eq(#T.Due(db, "A", "home", 300000), 0, "expired")
local coverage = T.Results(db, {}, {}, { A = true }, 0, 4, 300000).rows.outside.coverage
eq(coverage[1].seen, 1, "missed first window")
eq(coverage[1].due, 2, "two eligible signals")
eq(coverage[6].seen, 2, "both checked")
local prev
for _, now in ipairs({ 100, 130, 290, 320 }) do prev = T.Activity(db, prev, "A", now) end
T.Activity(db, nil, "A", 350)
T.Activity(db, 350, "B", 400)
local function results(ps, lots) return T.Results(db, ps or {}, lots or {}, { A = true }, 0, 1) end
eq(results().seconds, 60, "ignore idle, reload, other character")
eq(results().hourly, nil, "no known returns")
eq(results().rows.outside.missed, 1, "unbought target reached only once")
s.buys = { { lot = 3, qty = 4, time = 200 }, { lot = 4, qty = 5, time = 201 } }
local lots = { { id = 3, owner = "A", qty = 4, unit = 8722 }, { id = 4, owner = "A", qty = 5, unit = 8722 } }
eq(results({}, lots).rows.outside.held, 78498, "all capital")
local missing = results({}, { lots[2] })
eq(missing.details[1].missing, 4, "unconfirmed lot disappeared")
eq(missing.rows.outside.held, nil, "unknown remaining basis")
lots[2].unit = nil
eq(results({}, lots).rows.outside.net, nil, "uncosted inventory")
lots[2].unit = 8722
lots[2].itemID, lots[2].reserved = 7082, 3
local gap = T.Results(db, {}, lots, { A = true }, 0, 1, 300000, "A", { [7082] = 1 })
eq(gap.gaps[7082], 1, "reserved stock excluded from bag check")
eq(gap.rows.outside.closed, 0, "transfer is not a sale")
local ps = { { owner = "A", itemID = 7082, qty = 4, lots = { {3,4} }, status = "expired", day = 0, realized = -100 },
    { owner = "A", itemID = 7082, qty = 4, lots = { {3,4} }, status = "sold", day = 0, soldTime = 350, realized = 80 } }
local partial = results(ps, { lots[2] })
eq(partial.rows.outside.held, 43610, "remaining capital")
eq(partial.rows.outside.soldRate, 4444, "unit sell through")
eq(partial.rows.outside.winRate, nil, "no win on partial")
eq(partial.hourly, -1200, "negative dated earnings")
ps[3] = { owner = "A", itemID = 7082, qty = 5, lots = { {4,5} }, status = "sold", day = 0, soldTime = 400, realized = 100 }
local t = results(ps).rows.outside
eq(t.net, 80, "relist included once")
eq(t.hold, 200, "first buy through last collection")
eq(t.winRate, 10000, "win")
eq(t.expected, 24002, "original expected profit")
eq(t.actual, 80, "actual")
ps[1].realized = nil
eq(results(ps).hourly, nil, "unknown deposit")
eq(results(ps).rows.outside.closed, 0, "exclude unknown net")
ps[1].realized = -500
eq(results(ps).rows.outside.winRate, 0, "deposit turned sale into loss")
ps[3].qty = 6
eq(results(ps).mixed, 1, "mixed sale excluded")
eq(results(ps).hourly, nil, "no mixed hourly")
for n = 1, T.LIMIT + 1 do p.itemID = n; T.Record(db, p, "A", "home", 600) end
eq(#db, T.LIMIT, "bounded")
eq(T.Find(db, id), s, "keep bought history first")
T.Prune(db, 1)
eq(#db, 0, "remove records before detailed ledger cutoff")
H.done()
