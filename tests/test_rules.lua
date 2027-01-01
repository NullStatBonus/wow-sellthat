-- Checks Rules.lua against the independent oracle (tools/oracle.py → tests/fixtures/rule_vectors.lua) and
-- against the spec's scenarios and invariants. RULES=<path> tests another copy (a prototype's).
package.path = "tests/?.lua;" .. package.path
local H = require("harness")
local eq = H.eq

local path = os.getenv("RULES") or "shared/Model/Rules.lua"
local ns = {}
assert(loadfile(path))("SellThat", ns)
local R = ns.Rules
local V = dofile("tests/fixtures/rule_vectors.lua")

eq(R.DEFAULTS.remindHours, V.remindHours, "full scan interval")

local function obs(list)
    local out = {}
    for i, o in ipairs(list) do out[i] = { day = o[1], copper = o[2] } end
    return out
end

for i, v in ipairs(V.cut) do eq(R.CutCeil(v.sale, v.bp), v.want, "cut #" .. i) end
for i, v in ipairs(V.deposit) do
    local d, est = R.DepositEstimate({ vendorUnit = v.vendor, qty = v.qty, hours = v.hours, house = v.house, minDeposit = v.min })
    eq(d, v.want, "deposit #" .. i)
    eq(est, true, "deposit estimated flag #" .. i)
end
for i, v in ipairs(V.median) do eq(R.Median(v.values), v.want, "median #" .. i) end
for i, v in ipairs(V.current) do
    local c, why = R.Current(obs(v.obs), v.today, v.max)
    eq(c, v.want, "current #" .. i)
    eq(why, v.why, "current reason/age #" .. i)
end
for i, v in ipairs(V.trend) do
    local t, why = R.Trend(obs(v.obs), v.today, v.window, v.min)
    eq(t, v.want, "trend #" .. i)
    eq(why, v.why, "trend reason/points #" .. i)
end
local function same(p, w, tag)
    for _, k in ipairs({ "netUnit", "cutUnit", "profit", "basisTotal", "marginBp", "vendorIsBetter" }) do
        if w[k] ~= nil or k ~= "vendorIsBetter" then eq(p[k], w[k], tag .. " " .. k) end
    end
end
for i, v in ipairs(V.sell) do
    local p = assert(R.SellProjection({ expectedUnit = v.expected, basisUnit = v.basis, basisSource = v.source, qty = v.qty, cutBp = v.bp }))
    same(p, v.want, "sell #" .. i)
end
for i, v in ipairs(V.flip) do
    local p = assert(R.FlipProjection({ buyUnit = v.buy, buyAge = 0, sellUnit = v.sell, qty = v.qty, cutBp = v.bp, depositBurn = v.burn }))
    same(p, v.want, "flip #" .. i)
end
for i, v in ipairs(V.qualify) do
    local ok = R.Qualifies({ profit = v.profit, basisTotal = v.basis }, { minProfit = v.minProfit, minMarginBp = v.minBp })
    eq(ok, v.want, "qualify #" .. i)
end

for i, v in ipairs(V.mul) do
    local m, why = R.Mul(v.unit, v.qty)
    eq(m, v.want, "mul #" .. i); eq(m == nil and why or nil, v.why, "mul reason #" .. i)
end
for i, v in ipairs(V.unitCeil) do
    local u, why = R.UnitCeil(v.total, v.qty)
    eq(u, v.want, "unitCeil #" .. i); eq(u == nil and why or nil, v.why, "unitCeil reason #" .. i)
end
for i, v in ipairs(V.share) do
    local x, why = R.Share(v.copper, v.bp)
    eq(x, v.want, "share #" .. i); eq(x == nil and why or nil, v.why, "share reason #" .. i)
end
for i, v in ipairs(V.expected) do
    local x, why, ignored = R.ExpectedUnit(v.current, v.trend, v.currentDay, v.purchaseDay)
    eq(x, v.want, "expected #" .. i); eq(why, v.why, "expected provisional/reason #" .. i)
    eq(ignored, v.ignored, "expected currentIgnored #" .. i)
end

for i, v in ipairs(V.posting) do
    local p, why = R.PostingProjection({ buyoutTotal = v.buyout, basisUnit = v.basis, qty = v.qty, cutBp = v.bp })
    if v.want == nil then
        eq(p, nil, "posting unknown #" .. i); eq(why, v.why, "posting reason #" .. i)
    else
        eq(p and p.cut, v.want.cut, "posting cut #" .. i); eq(p and p.net, v.want.net, "posting net #" .. i)
        eq(p and p.profit, v.want.profit, "posting profit #" .. i)
    end
end
for i, v in ipairs(V.realized) do
    local r, why = R.RealizedSale({ bid = v.bid, consignment = v.consignment, basisUnit = v.basis, qty = v.qty })
    if v.want == nil then
        eq(r, nil, "realized unknown #" .. i); eq(why, v.why, "realized reason #" .. i)
    else
        eq(r and r.net, v.want.net, "realized net #" .. i); eq(r and r.profit, v.want.profit, "realized profit #" .. i)
    end
end
local pp = R.PostingProjection({ buyoutTotal = 10001, basisUnit = 5, qty = 20, cutBp = 500 })
eq(pp.cut, 501, "spec: posting cut"); eq(pp.profit, 9400, "spec: posting profit")

-- Unknown is never 0.
for _, bad in ipairs({ 0, -1, 1.5, "10", true, 0 / 0, math.huge, 2 ^ 53 }) do
    eq(R.Price(bad), nil, "price " .. tostring(bad) .. " is unknown")
end
eq(R.Price(nil), nil, "nil price")
eq((R.SellProjection({ expectedUnit = nil, basisUnit = 1, qty = 1, cutBp = 500 })), nil, "no projection without a price")
eq((R.SellProjection({ expectedUnit = 100, basisUnit = nil, qty = 1, cutBp = 500 })), nil, "no projection without a basis")
eq((R.Basis(nil, nil)), nil, "unknown vendor price is an unknown basis")
eq((R.Basis(nil, 0)), 0, "vendor price 0 is a basis of 0")
eq(select(2, R.Basis(250, 100)), "purchase", "a recorded purchase wins")

-- House rate.
eq(R.CutRateBp("faction"), 500, "faction rate")
eq(R.CutRateBp("neutral"), 1500, "neutral rate")
local bp, worst = R.CutRateBp(nil)
eq(bp, 1500, "unknown house uses the worst case")
eq(worst, true, "unknown house is flagged")

-- Expected price and flips.
eq(R.ExpectedUnit(500, 400), 400, "min of current and trend")
-- Spec scenarios: current price before a purchase.
local x, prov, ign = R.ExpectedUnit(300, 1000, 100, 100)
eq(x, 1000, "spec: bought today, priced today: trend alone"); eq(prov, false, "not provisional"); eq(ign, true, "current ignored")
x, prov, ign = R.ExpectedUnit(300, nil, 100, 100)
eq(x, nil, "spec: bought today, no trend"); eq(prov, "no price since purchase", "reason"); eq(ign, true, "flagged")
x, prov, ign = R.ExpectedUnit(300, 1000, 101, 100)
eq(x, 300, "spec: a newer price is used"); eq(ign, false, "not ignored")
-- Spec scenarios: helpers.
eq(R.Mul(10000, 5), 50000, "spec: stack total")
eq(select(2, R.Mul(2 ^ 52, 2)), "too large", "spec: overflow")
eq(R.UnitCeil(10, 3), 4, "spec: unit cost rounds up")
eq((R.UnitCeil(10, 0)), nil, "spec: no items, no unit cost")
eq(R.Share(999, 1000), 99, "spec: share rounds down")
eq(R.Share(1000000, 20000), 1000000, "spec: rate above all of it")
eq(R.Share(100, 2 ^ 53), 100, "spec: very large rate")
eq(R.Share(100, -2 ^ 53), 0, "spec: very large negative rate")
eq(select(2, R.PostingProjection({ buyoutTotal = 1, basisUnit = 2 ^ 52, qty = 4, cutBp = 500 })), "too large", "spec: posting basis too large")
eq(select(2, R.RealizedSale({ bid = 0, consignment = 0, basisUnit = 2 ^ 52, qty = 4 })), "too large", "spec: realized basis too large")
eq(R.SellProjection({ expectedUnit = 2 * 10 ^ 12, basisUnit = 10 ^ 12, basisSource = "purchase", qty = 1, cutBp = 0 }).marginBp, 10000, "spec: large amounts margin")
eq(R.Qualifies({ profit = 10 ^ 12, basisTotal = 10 ^ 12 }, { minProfit = 0, minMarginBp = 3000 }), true, "spec: large amounts qualify")
eq(R.SellProjection({ expectedUnit = 2 ^ 52 + 5000, basisUnit = 5000, basisSource = "purchase", qty = 1, cutBp = 0 }).marginBp, nil, "spec: margin out of range")
eq(select(2, R.ExpectedUnit(500, nil)), true, "current only is provisional")
eq((R.ExpectedUnit(nil, 400)), nil, "no current price, no expectation")
eq((R.FlipProjection({ buyUnit = 100, buyAge = 1, sellUnit = 1000, qty = 1, cutBp = 500 })), nil, "flip needs a price from today")
eq((R.FlipProjection({ buyUnit = 100, buyAge = 0, sellUnit = 1000, trendProvisional = true, qty = 1, cutBp = 500 })), nil, "flip needs a real trend")

-- Spec scenarios.
local p = R.SellProjection({ expectedUnit = 16000, basisUnit = 15500, basisSource = "vendor", qty = 1, cutBp = 500 })
eq(p.netUnit, 15200, "spec: net after cut")
eq(p.profit, -300, "spec: better at a vendor, profit")
eq(p.vendorIsBetter, true, "spec: better at a vendor")
local even = R.SellProjection({ expectedUnit = 20, basisUnit = 19, basisSource = "vendor", qty = 1, cutBp = 500 })
eq(even.netUnit, 19, "spec: 20 copper nets 19")
eq(even.vendorIsBetter, true, "a tie goes to the vendor (no risk, no deposit)")
eq(R.SellProjection({ expectedUnit = 20, basisUnit = 19, basisSource = "purchase", qty = 1, cutBp = 500 }).vendorIsBetter, false, "purchase basis never says vendor")
eq(R.SellProjection({ expectedUnit = 100, basisUnit = 3, basisSource = "purchase", qty = 1, cutBp = 10000 }).marginBp, -10000, "margin of a total loss")
eq(R.SellProjection({ expectedUnit = 1, basisUnit = 3, basisSource = "purchase", qty = 1, cutBp = 0 }).marginBp, -6667, "negative margin rounds down")
local s = R.RealizedSale({ bid = 16000, consignment = 800, basisUnit = 155, qty = 1 })
eq(s.net, 15200, "spec: invoice net")
eq(s.profit, 15045, "spec: invoice profit")
eq(R.RealizedExpiry(93).profit, -93, "expiry loses the deposit")
eq((R.RealizedSale({ bid = 100, consignment = 200, basisUnit = 0, qty = 1 })), nil, "consignment above bid is a bad invoice")

-- Projection invariant: per-unit ceil cut is never below the cut on the total.
for i, v in ipairs(V.sell) do
    local total = R.CutCeil(v.expected * v.qty, v.bp)
    if total then H.n = H.n + 1; assert(v.want.cutUnit * v.qty >= total, "per-unit cut below total cut #" .. i) end
end

-- Robust trend and buy route: every oracle vector, then the spec scenarios.
for i, v in ipairs(V.robust) do
    local t, a, b = R.RobustTrend(obs(v.obs), v.today, v.window, v.min)
    local info = t ~= nil and a or b
    eq(t, v.want, "robust trend #" .. i)
    eq(t == nil and a or nil, v.why, "robust reason #" .. i)
    for _, k in ipairs({ "days", "kept", "spreadBp", "lo", "hi", "p25" }) do eq(info and info[k], v[k], "robust " .. k .. " #" .. i) end
end
for i, v in ipairs(V.route) do
    local r, a, b = R.BuyRoute({ buyUnit = v.buy, buyAge = v.age, trend = v.trend, spreadBp = v.spread, vendorUnit = v.vendor, cutBp = v.bp,
        minMarginBp = v.minMargin, soldPerDayMilli = v.speed, keptDays = v.kept, p25 = v.p25 })
    eq(r, v.want, "route #" .. i)
    eq(a, v.a, "route sale unit or reason #" .. i)
    eq(b, v.b, "route cut #" .. i)
end
local junk = { junkWindow=14, junkDays=5, junkUnits=5, junkListings=3, junkBand=30,
    junkMargin=20, junkShare=60, greyAdvantage=500 }
for i, v in ipairs(V.junk) do
    local history = {}
    for j, rows in ipairs(v.days) do history[101-j] = rows and {[42]=rows} or nil end
    eq(R.JunkSignal(history,42,100,v.vendor,v.bp,junk),v.want,"junk signal #" .. i)
end

do
    local history = {}
    for _, day in ipairs({86,93,94,95,96}) do history[day] = {[42]={3500,2,3500,2,3500,1}} end
    local function signal() return R.JunkSignal(history,42,100,1000,500,junk) end
    eq(signal(),"thin","ignore expired depth")
    junk.junkWindow=15
    eq(signal(),"market","include first day of configured history")
    junk.junkListings=4
    eq(signal(),"thin","require configured listing count")
    junk.junkListings, junk.junkUnits=3,6
    eq(signal(),"thin","require configured volume")
    junk.junkUnits, junk.junkMargin=5,250
    eq(signal(),"thin","require configured advantage")
    junk.junkMargin=20
    history[96][42]={1,-1}
    eq(signal(),"thin","a malformed day is skipped, leaving four good days")
    history[92] = {[42]={3500,2,3500,2,3500,1}}
    eq(signal(),"market","a malformed day is not observed and does not hide the valid days")
    history[96] = 5
    eq(signal(),"market","a malformed day table is skipped")
    junk.junkShare=0
    eq(signal(),nil,"invalid settings still give no signal")
    junk.junkShare=60
end
for i, v in ipairs(V.novalue) do
    local sources = {}
    for j, list in ipairs(v.sources) do sources[j] = list and obs(list) or false end
    local got, why = R.NoAuctionValue(sources, v.today, v.vendor, v.bp)
    eq(got, v.want, "no auction value #" .. i)
    eq(got == nil and why or nil, v.why, "no auction value reason #" .. i)
end
eq(R.NoAuctionValue(nil, 100, 95, 500), nil, "no sources")
eq(R.NoAuctionValue({ { {day=100, copper=100} } }, nil, 95, 500), nil, "unknown day")
eq(R.NoAuctionValue({ { {day=100, copper=1} }, { {day=100, copper=1} } }, 100, 25, 500), nil, "spec: one price day proves nothing")
for i, v in ipairs(V.clearvalue) do
    local sources = {}
    for j, list in ipairs(v.sources) do sources[j] = list and obs(list) or false end
    local got, why = R.ClearAuctionValue(sources, v.today, v.vendor, v.bp, { greyAdvantage = v.minProfit, junkMargin = v.marginPct })
    eq(got, v.want, "clear auction value #" .. i)
    eq(got == nil and why or nil, v.why, "clear auction value reason #" .. i)
end
eq(R.ClearAuctionValue(nil, 100, 25, 500, { greyAdvantage = 500, junkMargin = 20 }), nil, "no sources")
eq(R.ClearAuctionValue({ { {day=100, copper=1000} } }, 100, 25, 500, nil), nil, "no settings")
for i, v in ipairs(V.prior) do eq(R.PriorSaleRateBp(v.speed, v.listed), v.want, "prior sale rate #" .. i) end
eq(R.PriorSaleRateBp(1000, -1), nil, "an invalid listed count is unknown")
for i, v in ipairs(V.vendorDelta) do
    eq(R.VendorDelta(v.received,v.count,v.ask,v.bp),v.want,"vendor vs AH #" .. i)
end
for i, v in ipairs(V.vendorQty) do
    eq(R.VendorQty(v.tier, v.lots, v.affordable), v.want, "vendor purchase #" .. i)
end
for i, v in ipairs(V.bqty) do
    eq(R.BatchQty({ listedQty = v.listedQty, soldPerDayMilli = v.speed, depth20 = v.depth20, maxDays = v.maxDays, maxBatch = v.maxBatch }), v.want, "bqty #" .. i)
end

local function flat(n, c, from) local o = {} for i = (from or 0), (from or 0) + n - 1 do o[#o + 1] = { 100 - i, c } end return o end
local function cat(a, b) for _, x in ipairs(b) do a[#a + 1] = x end return a end
local t, info = R.RobustTrend(obs(cat(flat(13, 1000, 1), { { 100, 8000 } })), 100)
eq(t, 1000, "spec: one 8x spike is ignored"); eq(info.kept, 13, "spec: spike dropped"); eq(info.spreadBp, 500, "spec: floor spread 5%")
t, info = R.RobustTrend(obs(cat(flat(8, 8000, 0), flat(6, 1000, 8))), 100)
eq(t, 8000, "spec: a sustained rise is believed"); eq(info.kept, 8, "spec: eight days kept")
local why
t, why, info = R.RobustTrend(obs(flat(3, 1000)), 100)
eq(t, nil, "spec: three days are too few, unknown and never 0")
eq(why, "few points", "spec: reason few points"); eq(info.kept, 3, "spec: three days kept")
eq((R.RobustTrend(obs(cat(flat(13, 1000, 1), { { 100, 1150 } })), 100)), 1000, "spec: 1150 is on the border")
local _, i151 = R.RobustTrend(obs(cat(flat(13, 1000, 1), { { 100, 1151 } })), 100)
eq(i151.dropped, 1, "spec: 1151 is outside the 5% floor")
eq(R.DailyValues({ { day = 7, copper = 1000 }, { day = 7, copper = 1200 }, { day = 7, copper = 9000 } })[1].copper, 1200, "spec: a day's scans give their median")
eq(R.IsVolatile(3500), false, "35% is calm"); eq(R.IsVolatile(3501), true, "above 35% is volatile"); eq(R.IsVolatile(nil), nil, "unknown spread")
eq(R.BuyRoute({ buyUnit = 7000, buyAge = 0, trend = 10000, spreadBp = 500, cutBp = 500 }), "market", "spec: exactly 70%")
eq(R.BuyRoute({ buyUnit = 7001, buyAge = 0, trend = 10000, spreadBp = 500, cutBp = 500 }), nil, "spec: just above 70%")
eq(select(2, R.BuyRoute({ buyUnit = 1000, buyAge = 0, trend = 10000, spreadBp = 3501, cutBp = 500 })), "volatile", "spec: volatile never on Buy")
eq(select(2, R.BuyRoute({ buyUnit = 1000, buyAge = 1, trend = 10000, spreadBp = 500, cutBp = 500 })), "buy price not from today", "spec: yesterday")
local route, sale, cutBp = R.BuyRoute({ buyUnit = 500, buyAge = 0, vendorUnit = 800, cutBp = 500 })
eq(route, "vendor", "spec: vendor flip without a trend"); eq(sale, 800, "vendor sale unit"); eq(cutBp, 0, "vendor has no cut")

-- Suggested price, sale speed, price days and profit per gold at risk: every oracle vector, then the spec scenarios.
for i, v in ipairs(V.suggest) do
    local r, why = R.SuggestPrice({ current = v.current, trend = v.trend, basisUnit = v.basis, qty = v.qty, goal = v.goal,
        vendorUnit = v.vendor, cutBp = v.bp })
    eq(r and r.action, v.act, "suggest action #" .. i)
    eq(r == nil and why or r and r.reason, v.why, "suggest reason #" .. i)
    eq(r and r.unit, v.unit, "suggest unit #" .. i)
    eq(r and r.floorUnit, v.floor, "suggest floor #" .. i)
    eq(r and r.total, v.total, "suggest total #" .. i)
end
for i, v in ipairs(V.bait) do
    local unit, units = R.SkipBait(v.rows, v.current)
    eq(unit, v.want, "bait next price #" .. i)
    eq(units, v.units, "bait units #" .. i)
end
eq(R.SkipBait(nil, 200), nil, "no search, no bait")
for i, v in ipairs(V.speed) do
    local r, why = R.SaleSpeed({ priceDays = v.priceDays, minPriceDays = v.minDays, sold = v.sold, ended = v.ended,
        outsideSoldPerDayMilli = v.outside })
    eq(r and r.passes, v.passes, "speed passes #" .. i)
    eq(r and r.source, v.source, "speed source #" .. i)
    eq(r and r.soldPerDayMilli, v.milli, "speed milli #" .. i)
    eq(r == nil and why or r and r.reason, v.why, "speed reason #" .. i)
end
for i, v in ipairs(V.pricedays) do
    local n, why = R.PriceDays(obs(v.obs), v.today)
    eq(n, v.want, "price days #" .. i)
    eq(why, v.why, "price days reason #" .. i)
end
for i, v in ipairs(V.risk) do
    local s, why = R.ProfitPerRisk({ profit = v.profit, cost = v.cost, deposit = v.deposit })
    eq(s, v.want, "risk #" .. i)
    eq(why, v.why, "risk reason #" .. i)
end
for i, v in ipairs(V.burn) do
    local b, why = R.ExpectedDepositBurn(v.deposit, v.rate)
    eq(b, v.want, "burn #" .. i)
    eq(why, v.why, "burn reason #" .. i)
end
for i, v in ipairs(V.roc) do
    local r, why = R.RoCPerDayBp({ profit = v.profit, cost = v.cost, deposit = v.deposit, soldPerDayMilli = v.speed, qty = v.qty, historical = v.historical })
    eq(r, v.want, "roc #" .. i)
    eq(why, v.why, "roc reason #" .. i)
end
for i, v in ipairs(V.regime) do
    local st, why = R.RegimeState(obs(v.obs), v.today, v.trend)
    eq(st, v.want, "regime #" .. i)
    eq(why, v.why, "regime reason #" .. i)
end
for i, v in ipairs(V.observed) do
    local r, why = R.ObservedRateBp(v.count, v.total)
    eq(r, v.want, "observed #" .. i)
    eq(why, v.why, "observed reason #" .. i)
end

for i, v in ipairs(V.hourly) do
    local r, why = R.TradingHourly(v.net, v.seconds)
    eq(r, v.want, "hourly #" .. i)
    eq(why, v.why, "hourly reason #" .. i)
end

for i, v in ipairs(V.postrate) do
    local r, why = R.PostingSaleRateBp(v.soldPosts, v.ended)
    eq(r, v.want, "postrate #" .. i)
    eq(why, v.why, "postrate reason #" .. i)
end
for i, v in ipairs(V.ledgerroc) do
    local r, why = R.LedgerRoC({ realized = v.realized, soldBasis = v.soldBasis, depositBurn = v.depositBurn, holdSec = v.holdSec })
    eq(r and r.roiBp, v.roi, "ledgerroc roi #" .. i)
    eq(r and r.rocPerDayBp, v.roc, "ledgerroc roc #" .. i)
    eq(r == nil and why or nil, v.why, "ledgerroc reason #" .. i)
end
for i, v in ipairs(V.cancel) do
    local r, why = R.ShouldCancel({ myUnit = v.my, marketUnit = v.mkt, trend = v.trend, basisUnit = v.basis,
        qty = v.qty, goal = v.goal, vendorUnit = v.vendor, cutBp = v.bp, lostDeposit = v.lostDep, repostDeposit = v.repostDep })
    eq(r and r.action, v.act, "cancel action #" .. i)
    eq(r and r.suggestedUnit, v.unit, "cancel unit #" .. i)
    eq(r and r.suggestedTotal, v.total, "cancel total #" .. i)
    eq(r and r.netAfterDeposits, v.net, "cancel net #" .. i)
    eq(r and r.depositCost, v.depCost, "cancel depCost #" .. i)
    eq(r == nil and why or r and r.reason, v.why, "cancel reason #" .. i)
end
for i, v in ipairs(V.possize) do
    local r, why = R.PositionSize({ budget = v.budget, buyUnit = v.buyUnit, maxShareBp = v.share,
        soldPerDayMilli = v.speed, outside = v.outside, maxDaysSupply = v.days, maxQty = v.maxQty })
    eq(r and r.qty, v.qty, "possize qty #" .. i)
    eq(r and r.capCopper, v.cap, "possize cap #" .. i)
    eq(r and r.cappedBy, v.by, "possize by #" .. i)
    eq(r == nil and why or nil, v.why, "possize reason #" .. i)
end
for i, v in ipairs(V.narb) do
    local r, why = R.NeutralArb({ srcBuyUnit = v.src, destSellUnit = v.dest, qty = v.qty, transferUnit = v.xfer })
    if v.want == nil then
        eq(r, nil, "narb nil #" .. i); eq(why, v.why, "narb why #" .. i)
    else
        eq(r.neutralCutUnit, v.want.neutralCutUnit, "narb ncut #" .. i)
        eq(r.destCutUnit, v.want.destCutUnit, "narb dcut #" .. i)
        eq(r.profit, v.want.profit, "narb profit #" .. i)
        eq(r.basisTotal, v.want.basisTotal, "narb basis #" .. i)
        eq(r.marginBp, v.want.marginBp, "narb margin #" .. i)
    end
end
for i, v in ipairs(V.swall) do
    local r, why = R.SupplyWall({ listedQty = v.listedQty, soldPerDayMilli = v.speed, maxQty = v.maxQty, maxDays = v.maxDays, requireSupply = v.req })
    eq(r and r.passes, v.passes, "swall passes #" .. i)
    eq(r and r.maxUnits, v.maxUnits, "swall maxUnits #" .. i)
    eq(r == nil and why or r and r.reason, v.why, "swall reason #" .. i)
end
for i, v in ipairs(V.rlow) do
    local lo, why = R.RecentPriorLow(obs(v.obs), v.today, v.lb)
    eq(lo, v.want, "rlow #" .. i)
    eq(why, v.why, "rlow why #" .. i)
end

local function sug(a)
    a = a or {}
    return R.SuggestPrice({ current = a.current or 1000, trend = a.trend or 1100, basisUnit = a.basis or 300, qty = a.qty or 1,
        goal = a.goal or 100, vendorUnit = a.vendor, cutBp = a.bp or 500 })
end
local r = sug()
eq(r.unit, 999, "spec: undercut by one copper"); eq(r.floorUnit, 422, "spec: the floor is 422"); eq(r.total, 999, "spec: stack total")
eq(sug({ current = 2000 }).unit, 1100, "spec: never above the trend")
eq(sug({ current = 849, trend = 1000 }).action, "hold", "spec: a crash is held")
eq(sug({ current = 849, trend = 1000 }).reason, "below 85% of trend", "spec: crash reason")
eq(sug({ current = 850, trend = 1000 }).unit, 849, "spec: exactly 85% posts")
eq(sug({ current = 400, trend = 450 }).unit, 422, "spec: the floor wins")
eq(sug({ current = 400, trend = 421 }).reason, "floor above trend", "spec: floor above the trend")
eq(sug({ current = 1000, trend = 1100, vendor = 1050 }).unit, 1050, "the vendor value is a floor")
eq(sug({ current = 1000, trend = 1100, qty = 20, goal = 101 }).floorUnit, 323, "goal per stack is split per unit, rounded up")
eq(select(2, sug({ current = 0 })), "no current price", "no current price: no suggestion, never 0")
eq(select(2, sug({ bp = 10000 })), "bad rate", "a 100% cut cannot reach a goal")

eq(R.PriceDays(obs({ { 100, 5 }, { 100, 6 }, { 87, 5 }, { 86, 5 }, { 101, 5 } }), 100), 2, "spec: price days are distinct days in the last 14")
local sp = R.SaleSpeed({ priceDays = 10 })
eq(sp.passes, true, "spec: ten of fourteen days pass"); eq(sp.soldPerDayMilli, nil, "unknown speed is nil, never 0"); eq(sp.source, "days", "source is days")
sp = R.SaleSpeed({ priceDays = 9 })
eq(sp.passes, false, "spec: nine days are hidden"); eq(sp.reason, "few price days", "reason few price days")
sp = R.SaleSpeed({ priceDays = 3, minPriceDays = 3 })
eq(sp.passes, true, "spec: Starter 3 price days pass"); eq(sp.source, "days", "source is days")
sp = R.SaleSpeed({ priceDays = 2, minPriceDays = 3 })
eq(sp.passes, false, "spec: below preset minPriceDays hidden"); eq(sp.reason, "few price days", "reason few price days")
eq(select(2, R.SaleSpeed({ priceDays = 3, minPriceDays = 0 })), "bad min price days", "minPriceDays 0 rejected")
eq(select(2, R.SaleSpeed({ priceDays = 3, minPriceDays = 15 })), "bad min price days", "minPriceDays > 14 rejected")
sp = R.SaleSpeed({ priceDays = 3, sold = 2, ended = 3 })
eq(sp.soldPerDayMilli, 142, "spec: own speed 142 milli"); eq(sp.passes, true, "spec: own speed passes without price days"); eq(sp.source, "own", "source is own")
sp = R.SaleSpeed({ priceDays = 14, sold = 1, ended = 3 })
eq(sp.soldPerDayMilli, 71, "spec: 71 milli"); eq(sp.passes, false, "spec: a slow seller is hidden"); eq(sp.reason, "slow seller", "reason slow seller")
eq(R.SaleSpeed({ priceDays = 10, sold = 0, ended = 2 }).source, "days", "two outcomes are too few to measure")
sp = R.SaleSpeed({ priceDays = 3, outsideSoldPerDayMilli = 150 })
eq(sp.passes, true, "spec: outside speed passes"); eq(sp.source, "outside", "source is outside"); eq(sp.soldPerDayMilli, 150, "outside milli")
sp = R.SaleSpeed({ priceDays = 14, outsideSoldPerDayMilli = 99 })
eq(sp.passes, false, "spec: slow outside speed hidden"); eq(sp.reason, "slow seller", "outside slow seller reason")
sp = R.SaleSpeed({ priceDays = 3, sold = 2, ended = 3, outsideSoldPerDayMilli = 0 })
eq(sp.source, "own", "spec: own speed overrides outside speed"); eq(sp.passes, true, "own speed still passes")
eq(select(2, R.SaleSpeed({ priceDays = 5, outsideSoldPerDayMilli = -1 })), "bad outside data", "negative outside speed rejected")
eq(R.ProfitPerRisk({ profit = 3000, cost = 10000, deposit = 500 }), 2857, "spec: the deposit counts as risk")
eq(select(2, R.ProfitPerRisk({ profit = 3000, cost = 10000 })), "unknown deposit", "an unknown deposit is nil, never 0")
eq(R.ExpectedDepositBurn(100, 5000), 100, "spec: half sale rate burns one deposit")
eq(R.ExpectedDepositBurn(100, 1000), 900, "spec: 10% sale rate burns nine deposits")
eq(R.ExpectedDepositBurn(100, 3333), 201, "spec: deposit burn rounds up")
eq(R.RoCPerDayBp({ profit = 3000, cost = 10000, deposit = 500, soldPerDayMilli = 500, qty = 1 }), 1428, "spec: half-day turnover halves daily RoC")
eq(R.RoCPerDayBp({ profit = 3000, cost = 10000, deposit = 500, soldPerDayMilli = 5000, qty = 1 }), 2857, "spec: high velocity caps at 1x/day")
eq(R.RoCPerDayBp({ profit = 3000, cost = 10000, deposit = 500, soldPerDayMilli = 2000, qty = 1, shareBp = 2500 }), 1428, "spec: 25% competition share discounts external velocity")
-- New P0-P1 rules: SellProjection vendorUnit, SuggestPrice resetCap, PriorSaleRateBp, BreakEvenSaleRateBp, ShouldCancel anti-churn, BatchQty bait/minTierQty.
eq(R.SellProjection({ expectedUnit = 1000, basisUnit = 500, basisSource = "purchase", qty = 1, cutBp = 500, vendorUnit = 950 }).vendorIsBetter, true, "purchased lot compares net against vendorUnit")
eq(R.SellProjection({ expectedUnit = 1000, basisUnit = 500, basisSource = "purchase", qty = 1, cutBp = 500, vendorUnit = 949 }).vendorIsBetter, false, "net above vendorUnit is not vendor-better")
eq(R.SuggestPrice({ current = 2000, trend = 1100, resetCap = 1900, basisUnit = 300, qty = 1, goal = 100, cutBp = 500 }).unit, 1900, "resetCap lets posting hint follow confirmed reset")
eq(R.PriorSaleRateBp(100, 10), 500, "PriorSaleRateBp lower bound 5%")
eq(R.PriorSaleRateBp(5000, 1), 5000, "PriorSaleRateBp upper bound 50%")
eq(R.PriorSaleRateBp(2000, 10), 2000, "PriorSaleRateBp intermediate value")
eq(R.PriorSaleRateBp(99, 1), nil, "PriorSaleRateBp nil below MIN_SOLD_MILLI")
eq(R.BreakEvenSaleRateBp(100, 900), 1000, "BreakEvenSaleRateBp exact 10%")
eq(R.BreakEvenSaleRateBp(100, 200), 3334, "BreakEvenSaleRateBp rounds up")
eq(R.BreakEvenSaleRateBp(0, 500), 0, "BreakEvenSaleRateBp zero deposit")
eq(R.ShouldCancel({ myUnit = 1000, marketUnit = 950, trend = 1000, basisUnit = 300, qty = 1, goal = 100, cutBp = 500, lostDeposit = 50, repostDeposit = 50, cancelsUsed = 2, maxCancels = 2 }).reason, "cancel limit reached", "cancel limit blocks churn")
eq(R.ShouldCancel({ myUnit = 1000, marketUnit = 950, trend = 1000, basisUnit = 300, qty = 1, goal = 100, cutBp = 500, lostDeposit = 50, repostDeposit = 50, competitorDepth = 1, minDepth = 2 }).reason, "thin undercut", "thin undercut ignored")
eq(R.ShouldCancel({ myUnit = 1000, marketUnit = 995, trend = 1000, basisUnit = 300, qty = 1, goal = 100, cutBp = 500, lostDeposit = 50, repostDeposit = 50, minUndercutBp = 100 }).reason, "undercut too small", "tiny undercut ignored")
eq(R.ShouldCancel({ myUnit = 1000, marketUnit = 950, trend = 1000, basisUnit = 300, qty = 1, goal = 500, cutBp = 500, lostDeposit = 50, repostDeposit = 50, priorBurn = 10 }).reason, "deposit cost too high", "priorBurn counts toward cancel cost")
eq(R.BatchQty({ listedQty = 50, soldPerDayMilli = 10000, depth20 = 20, bait = true, minTierQty = 5 }), 2, "bait caps batch at 2")
eq(R.BatchQty({ listedQty = 50, soldPerDayMilli = 10000, depth20 = 20, minTierQty = 3 }), 3, "minTierQty caps executable batch")
local reg, regWhy = R.RegimeState(obs({ { 98, 7999 }, { 99, 7500 }, { 100, 7000 } }), 100, 10000)
eq(reg, "falling", "spec: 3 consecutive depressed days trigger falling regime"); eq(regWhy, "falling market", "falling reason")
eq(R.RegimeState(obs({ { 98, 10000 }, { 99, 10000 }, { 100, 6500 } }), 100, 10000), "normal", "spec: 1-day dip from flat stays normal")
eq(R.RegimeState(obs({ { 98, 6900 }, { 99, 6049 }, { 100, 2848 } }), 100, 6999), "falling", "spec: 3-day monotonic slide triggers falling")
for i, v in ipairs(V.obuy) do
    local r, why = R.OrderBookBuy({ buyUnit = v.buyUnit, trend = v.trend, vwap15 = v.vwap15, depth20 = v.depth20,
        bait = v.bait, soldPerDayMilli = v.speed, maxDepth = v.maxDepth, maxDays = v.maxDays })
    eq(r and r.passes, v.passes, "obuy passes #" .. i)
    eq(r and r.sellCap, v.sellCap, "obuy sellCap #" .. i)
    eq(r and r.maxUnits, v.maxUnits, "obuy maxUnits #" .. i)
    eq(r == nil and why or r and r.reason, v.why, "obuy why #" .. i)
end
for i, v in ipairs(V.rise) do
    local r, why = R.RisingTrend(obs(v.obs), v.today, { soldPerDayMilli = v.speed, listedQty = v.listedQty,
        minGainBp = v.minGain, maxDaysSupply = v.maxDays, minMarginBp = v.minMargin, cutBp = v.cutBp })
    eq(r and r.passes, v.passes, "rise passes #" .. i)
    eq(r and r.targetUnit, v.target, "rise target #" .. i)
    eq(r and r.gainBp, v.gainBp, "rise gainBp #" .. i)
    eq(r == nil and why or r and r.reason, v.why, "rise why #" .. i)
end
for i, v in ipairs(V.reset) do
    local r, why = R.ResetProjection(v.listings, { targetUnit = v.target, house = v.house, trendUnit = v.trend, wallPrice = v.wall })
    if v.want == nil then
        eq(r, nil, "reset nil #" .. i); eq(why, v.why, "reset why #" .. i)
    else
        for _, k in ipairs({ "effectiveTarget", "unitsToBuy", "resetCost", "netUnit", "cutBp", "worstCaseHouse",
            "breakEvenUnits", "projectedProfit", "competitorWallTiers", "competitorWallUnits", "risk" }) do
            eq(r and r[k], v.want[k], "reset " .. k .. " #" .. i)
        end
    end
end
for i, v in ipairs(V.qvendor) do
    local ok, why = R.QualifiesVendor({ profit = v.profit }, v.minProfit)
    eq(ok, v.ok, "qvendor ok #" .. i)
    eq(why, v.why, "qvendor why #" .. i)
end
eq(select(2, R.QualifiesVendor(nil)), "no projection", "qvendor nil projection")
eq(select(2, R.QualifiesVendor({ profit = 300 }, -1)), "bad thresholds", "qvendor negative minProfit")
eq(R.QualifiesVendor({ profit = 1, basisTotal = 15000 }), true, "spec: 1c vendor gain qualifies without margin gate")
eq(select(2, R.QualifiesVendor({ profit = 99 }, 100)), "below minimum profit", "spec: below custom vendor minimum profit")
eq(select(2, R.QualifiesVendor({ profit = 0 }, 0)), "no profit", "spec: zero profit never qualifies")

-- Display: projected amounts round down to the silver; losses round away from zero.
local g, sv, c = R.Split(123456, "projected")
eq(g * 10000 + sv * 100 + c, 123400, "projected rounds down")
g, sv, c = R.Split(123456)
eq(g * 10000 + sv * 100 + c, 123456, "exact keeps copper")
local _, _, _, neg = R.Split(-150, "projected")
eq(neg, true, "negative flagged")
g, sv, c = R.Split(-150, "projected")
eq(sv * 100 + c, 200, "a projected loss never reads smaller")

H.done(path)
