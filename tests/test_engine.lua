package.path = "tests/?.lua;" .. package.path
local H = require("harness")
local eq = H.eq
local ns = { L = setmetatable({}, { __index = function(_, k) return k end }) }
H.load("Model/Rules.lua", ns)
H.load("Model/Engine.lua", ns)
H.load("Model/Format.lua", ns)
local E, Fmt = ns.Engine, ns.Format
local T = 20000
local function obs(prices, last) local o = {} for i, p in ipairs(prices) do o[i] = { day = (last or T) - #prices + i, copper = p } end return o end
local S = { minProfit = 10000, minMarginBp = 3000, maxAgeDays = 1, windowDays = 14, minPoints = 3 }

-- Bought items sell on their purchase price and are flagged.
local rows = E.Opportunities({ today = T, house = "faction",
    bags = { { itemID = 1, qty = 4, vendorUnit = 5, purchaseUnit = 5000 } },
    prices = { [1] = obs({ 10000, 10000, 10000 }) } }, S)
eq(rows[1].bought, true, "bought flag")
eq(rows[1].profit, 18000, "(9500-5000) x 4")
eq(rows[1].basisSource, "purchase", "basis source")

-- A bought item below its cost shows a loss, never qualifies.
rows = E.Opportunities({ today = T, house = "faction",
    bags = { { itemID = 1, qty = 1, vendorUnit = 5, purchaseUnit = 9900 } },
    prices = { [1] = obs({ 10000, 10000, 10000 }) } }, S)
eq(rows[1].profit, -400, "loss shown")
eq(rows[1].qualifies, false, "loss never qualifies")

-- Bought today, priced today: the current price is ignored, the trend alone (10000) is the expected unit.
rows = E.Opportunities({ today = T, house = "faction",
    bags = { { itemID = 1, qty = 2, vendorUnit = 5, purchaseUnit = 3000, purchaseDay = T } },
    prices = { [1] = obs({ 10000, 10000, 10000, 3000 }) } }, S)
eq(rows[1].currentIgnored, true, "same-day price ignored")
eq(rows[1].expectedUnit, 10000, "trend alone")
eq(rows[1].profit, 13000, "(9500-3000) x 2")
eq(rows[1].provisional, false, "a trend is not provisional")

-- A price from the day after the purchase is used as usual.
rows = E.Opportunities({ today = T, house = "faction",
    bags = { { itemID = 1, qty = 2, vendorUnit = 5, purchaseUnit = 3000, purchaseDay = T - 1 } },
    prices = { [1] = obs({ 10000, 10000, 10000, 8000 }) } }, S)
eq(rows[1].currentIgnored, false, "newer price used")
eq(rows[1].expectedUnit, 8000, "min of current and trend")

-- Bought today with no trend: no number, and the row says why.
rows = E.Opportunities({ today = T, house = "faction",
    bags = { { itemID = 1, qty = 2, vendorUnit = 5, purchaseUnit = 3000, purchaseDay = T } },
    prices = { [1] = obs({ 9000 }) } }, S)
eq(rows[1].profit, nil, "no projection")
eq(rows[1].reason, "no price since purchase", "reason")
eq(rows[1].currentIgnored, true, "flagged")

-- A purchase day without a recorded purchase changes nothing (vendor basis).
rows = E.Opportunities({ today = T, house = "faction",
    bags = { { itemID = 1, qty = 1, vendorUnit = 5, purchaseDay = T } },
    prices = { [1] = obs({ 9000 }) } }, S)
eq(rows[1].currentIgnored, false, "vendor basis: current used")
eq(rows[1].provisional, true, "current only is provisional")

-- Flip rows carry what the budget needs; a flip with no trend has no number and says why.
rows = E.Opportunities({ today = T, house = "faction", bags = {},
    prices = { [1] = obs({ 10000, 10000, 10000, 5000 }), [2] = obs({ 5000 }) },
    outsideSpeed = { [1] = 2000 },
    scan = { [1] = { available = 2 }, [2] = {} }, vendor = { [1] = 10 } }, S)
eq(rows[1].itemID, 1, "flip with a number first")
eq(rows[1].buyUnit, 5000, "buy unit")
eq(rows[1].sellUnit, 10000, "sell unit")
eq(rows[1].basisTotal, 10000, "basis total")
eq(rows[2].profit, nil, "no trend, no profit")
eq(rows[2].provisional, true, "provisional")
eq(rows[2].reason, "needs more days of prices", "reason")

-- Unverified demand (no own sales and no outside velocity) sets unverifiedDemand = true; BatchQty returns 1.
local uvRows = E.Opportunities({ today = T, house = "faction", bags = {},
    prices = { [1] = obs({ 10000, 10000, 10000, 5000 }) },
    scan = { [1] = { available = ns.Rules.BatchQty({ listedQty = 10, soldPerDayMilli = nil }) } }, vendor = { [1] = 10 } },
    { minProfit = 1000, minMarginBp = 1000, maxAgeDays = 1, windowDays = 14, minPoints = 3 })
eq(uvRows[1].unverifiedDemand, true, "unverified demand flagged")
eq(uvRows[1].qty, 1, "unverified demand capped to 1 unit")
eq(uvRows[1].basisTotal, 5000, "basis total for 1 unit")

-- Purchased bag item still flags vendorIsBetter when vendoring today nets more than AH after cut.
local pvRows = E.Opportunities({ today = T, house = "faction",
    bags = { { itemID = 1, qty = 1, vendorUnit = 9600, purchaseUnit = 5000 } },
    prices = { [1] = obs({ 10000, 10000, 10000 }) } }, S)
eq(pvRows[1].vendorIsBetter, true, "purchased item compared against vendor exit")
eq(pvRows[1].reason, "vendor pays more", "vendor beats 9500 net AH")

-- Confirmed order-book reset raises SuggestPrice hint to vwap15 while keeping expectedUnit capped at trend.
local rstRows = E.Opportunities({ today = T, house = "faction",
    bags = { { itemID = 1, qty = 1, vendorUnit = 100 } },
    prices = { [1] = obs({ 1000, 1000, 1000, 1000, 1000, 2000 }) },
    orderBook = { [1] = { vwap15 = 1950, depth20 = 10, bait = false } } }, { minProfit = 100, minMarginBp = 0, maxAgeDays = 1, windowDays = 14, minPoints = 5 })
eq(rstRows[1].expectedUnit, 1000, "projection remains capped at trend")
eq(rstRows[1].suggest.unit, 1950, "posting hint follows confirmed reset vwap15")

-- Auto-ignore chronic losers from LedgerRoC.
local lsRows = E.Opportunities({ today = T, house = "faction", bags = {},
    prices = { [1] = obs({ 10000, 10000, 10000, 5000 }) },
    outsideSpeed = { [1] = 2000 }, loserItems = { [1] = true },
    scan = { [1] = { available = 1 } }, vendor = { [1] = 10 } }, { minProfit = 1000, minMarginBp = 1000, maxAgeDays = 1, windowDays = 14, minPoints = 3 })
eq(lsRows[1].qualifies, false, "negative realized return blocked")
eq(lsRows[1].reason, "negative realized return", "loser reason")

-- A flip whose vendor price beats the resale is a vendor flip (author decision 2026-12-08; this replaces "vendor
-- pays more, not suggested"): bought below the vendor price, the exit is known, with no cut.
local S0 = { minProfit = 0, minMarginBp = 0, maxAgeDays = 1, windowDays = 14, minPoints = 3 }
rows = E.Opportunities({ today = T, house = "faction", bags = {},
    prices = { [1] = obs({ 1000, 1000, 1000, 500 }) }, scan = { [1] = { available = 1 } }, vendor = { [1] = 5000 } }, S0)
eq(rows[1].qualifies, true, "bought below the vendor price")
eq(rows[1].route, "vendor", "tagged vendor")
eq(rows[1].sellUnit, 5000, "the vendor price is the exit")
eq(rows[1].profit, 4500, "no cut on a vendor sale")

-- Market route: the spike day is not in the trend, 70% of the trend, volatile items never.
rows = E.Opportunities({ today = T, house = "faction", bags = {}, vendor = {},
    prices = { [1] = obs({ 1000, 1000, 1000, 1000, 1000, 1000, 1000, 1000, 1000, 1000, 8000, 600 }),
        [2] = obs({ 1000, 1000, 1000, 1000, 1000, 1000, 1000, 1000, 1000, 1000, 1000, 701 }),
        [3] = obs({ 1000, 1000, 1000, 1000, 1000, 1000, 1000, 1000, 1000, 1000, 1000, 700 }) },
    scan = { [1] = { available = 1 }, [2] = { available = 1 }, [3] = { available = 1 } } }, { minProfit = 0, minMarginBp = 0, maxAgeDays = 1, windowDays = 14, minPoints = 5 })
local by = {}
for _, r in ipairs(rows) do by[r.itemID] = r end
eq(by[1].sellUnit, 1000, "a spike day does not raise the trend")
eq(by[1].route, "market", "market route")
eq(by[3].qualifies, true, "70% of 1000 is 700")
eq(by[2].reason, "above 70% of trend", "701 is above 70%")
-- 3 days of prices under a 5-day requirement: unknown, never a trend.
rows = E.Opportunities({ today = T, house = "faction", bags = { { itemID = 1, qty = 1, vendorUnit = 5 } },
    prices = { [1] = obs({ 1000, 1000, 1000 }) } }, { minProfit = 0, minMarginBp = 0, maxAgeDays = 1, windowDays = 14, minPoints = 5 })
eq(rows[1].trendUnit, nil, "three days under a five-day requirement: no trend")
eq(rows[1].provisional, true, "the sale price is the current price only")
-- A volatile item: the sale uses min(current, trend) and is flagged, and it is never a market buy.
local wild = obs({ 100, 2000, 100, 2000, 100, 2000, 100, 2000, 1500 })
rows = E.Opportunities({ today = T, house = "faction", vendor = {}, bags = { { itemID = 1, qty = 1, vendorUnit = 5 } },
    prices = { [1] = wild, [2] = wild }, scan = { [2] = { available = 1 } } }, S0)
by = {}
for _, r in ipairs(rows) do by[r.itemID .. r.kind] = r end
eq(by["1sell"].volatile, true, "flagged volatile")
eq(by["1sell"].expectedUnit, math.min(1500, by["1sell"].trendUnit), "sell at min(current, trend)")
eq(by["2flip"].qualifies, false, "volatile is never a market buy")

-- Scan reminder.
local NOW = T * 86400 + 5000
eq(E.ScanDue(nil, NOW, 24), true, "never scanned")
eq(select(2, E.ScanDue({}, NOW, 24)), "never", "reason never")
eq(E.ScanDue({ time = NOW - 3600 }, NOW, 24), false, "fresh")
eq(E.ScanDue({ time = NOW - 25 * 3600 }, NOW, 24), true, "old")
eq(E.ScanDue({ day = T }, NOW, 24), false, "scanned today by day only")
eq(E.ScanDue({ day = T }, NOW, 6), true, "day only cannot prove a 6-hour scan")
eq(E.ScanDue({ day = T - 1 }, NOW, 24), true, "yesterday")

-- Format
eq(Fmt.Money(120503), "12g 5s 3c", "money exact")
eq(Fmt.Money(120599, "projected"), "12g 5s", "projected drops copper")
eq(Fmt.Money(-199, "projected"), "-2s", "loss rounds away from zero")
eq(Fmt.Money(nil), "unknown", "unknown")
eq(Fmt.Percent(3050), "30.5%", "percent")
eq(Fmt.Percent(nil), "n/a", "no percent")
eq(Fmt.Age(0), "today", "age")
local R = ns.Rules
-- Suggested price (Rules.SuggestPrice) on a sell row: one copper under the lowest price, held on a crash.
local function flat(n, c, last) local p = {} for i = 1, n do p[i] = c end p[#p + 1] = last return p end
local G = { minProfit = 100, minMarginBp = 0, maxAgeDays = 1, windowDays = 14, minPoints = 3 }
rows = E.Opportunities({ today = T, house = "faction", bags = { { itemID = 1, qty = 2, vendorUnit = 5 }, { itemID = 2, qty = 1, vendorUnit = 5 } },
    prices = { [1] = obs(flat(8, 1000, 900)), [2] = obs(flat(8, 1000, 500)) } }, G)
by = {}
for _, r in ipairs(rows) do by[r.itemID] = r end
eq(by[1].suggest.action, "post", "a price near the trend is matched")
eq(by[1].suggest.unit, 899, "one copper under the lowest price")
eq(by[1].suggest.total, 1798, "the stack total comes from Rules")
eq(by[1].suggest.floorUnit, 58, "floor: vendor 5 plus half of the 100 goal, plus the cut")
eq(by[2].suggest.action, "hold", "a crash below 85% of the trend is held")
eq(by[2].suggest.reason, "below 85% of trend", "hold reason")
-- A bait listing (Rules.SkipBait) is skipped for the projection and the suggestion.
local function bait(depth, last, day)
    local p = obs(flat(8, 1400, last or 200))
    return E.Opportunities({ today = day or T, house = "faction", bags = { { itemID = 1, qty = 2, vendorUnit = 5 } },
        prices = { [1] = p }, depth = { [1] = depth } }, G)[1]
end
local b = bait({ 200, 1, 1450, 18 })
eq(b.suggest.action, "post", "a bait does not hold the stack"); eq(b.suggest.unit, 1400, "the normal price caps the suggestion")
eq(b.baitUnit, 200, "the row names the bait"); eq(b.baitUnits, 1, "and its units"); eq(b.currentUnit, 1450, "the next listing is compared")
eq(b.profit, bait(nil, 1450).profit, "the projection equals the market without the bait")
eq(bait({ 200, 3, 1450, 18 }).suggest.action, "hold", "real supply still holds"); eq(bait(nil).baitUnit, nil, "no search, no bait")
eq(bait({ 200, 1, 1450, 18 }, 200, T + 1).baitUnit, nil, "yesterday's price is never a bait")
rows = E.Opportunities({ today = T, house = "faction", bags = { { itemID = 1, qty = 1, vendorUnit = 5 } },
    prices = { [1] = obs({ 1000, 1000 }) } }, G)
eq(rows[1].suggest, nil, "no trend, no suggestion"); eq(rows[1].suggestReason, nil, "unknown is left unset")
rows = E.Opportunities({ today = T, house = "faction",
    bags = { { itemID = 1, qty = 2, vendorUnit = 5, purchaseUnit = 3000, purchaseDay = T } },
    prices = { [1] = obs({ 10000, 10000, 10000, 3000 }) } }, S)
eq(rows[1].suggest, nil, "a price from before a purchase is not matched")

-- Sale-speed gate (Rules.SaleSpeed) on the market route; respects preset minPoints (e.g. Starter 3 days) and
-- still gates items below minPoints when there is no own data; the vendor route needs no buyer.
local Z = { minProfit = 0, minMarginBp = 0, maxAgeDays = 1, windowDays = 14, minPoints = 3 }
local function flip(history, extra, cfg)
    local snap = { today = T, house = "faction", bags = {}, vendor = {}, prices = { [1] = history }, scan = { [1] = { available = 1 } } }
    for k, v in pairs(extra or {}) do snap[k] = v end
    return E.Opportunities(snap, cfg or Z)[1]
end
local r = flip(obs(flat(3, 1000, 600)))
eq(r.qualifies, true, "Starter 3 price days pass SaleSpeed"); eq(r.speed.source, "days", "speed from price days"); eq(r.speed.soldPerDayMilli, nil, "speed unknown, not 0")
local Z10 = { minProfit = 0, minMarginBp = 0, maxAgeDays = 1, windowDays = 14, minPoints = 10 }
local Z30 = { minProfit = 0, minMarginBp = 0, maxAgeDays = 1, windowDays = 30, minPoints = 10 }
-- 11 days in 30d window (10 kept after outlier cut -> trend exists) with only 9 in the last 14d -> SaleSpeed hides.
local gapObs = { { day = T - 20, copper = 1000 }, { day = T - 19, copper = 1000 } }
for i = 8, 1, -1 do gapObs[#gapObs + 1] = { day = T - i, copper = 1000 } end
gapObs[#gapObs + 1] = { day = T, copper = 600 }
r = flip(gapObs, nil, Z30)
eq(r.qualifies, false, "nine price days in 14d with minPoints 10: hidden"); eq(r.reason, "few price days", "gate reason")
r = flip(obs(flat(10, 1000, 600)), nil, Z10)
eq(r.qualifies, true, "ten price days pass with minPoints 10"); eq(r.speed.source, "days", "speed from price days"); eq(r.speed.soldPerDayMilli, nil, "speed unknown, not 0")
r = flip(obs(flat(10, 1000, 600)), { sales = { [1] = { sold = 1, ended = 3 } } }, Z10)
eq(r.qualifies, false, "own data: under 0.1 sold a day is hidden"); eq(r.reason, "slow seller", "slow seller reason"); eq(r.speed.soldPerDayMilli, 71, "own speed")
r = flip(gapObs, { sales = { [1] = { sold = 2, ended = 3 } } }, Z30)
eq(r.qualifies, true, "own data of 0.14 a day passes with few price days"); eq(r.speed.source, "own", "own source")
-- Outside market velocity (ST-002): gates when no own data; own data still overrides outside velocity.
r = flip(gapObs, { outsideSpeed = { [1] = 250 }, listedQty = { [1] = 1 } }, Z30)
eq(r.qualifies, true, "outside speed 0.25/day passes with few price days")
eq(r.speed.source, "outside", "outside speed source")
eq(r.speed.soldPerDayMilli, 250, "outside speed milli")
eq(r.listedQty, 1, "listedQty carried onto flip row")
r = flip(obs(flat(10, 1000, 600)), { outsideSpeed = { [1] = 50 } }, Z10)
eq(r.qualifies, false, "slow outside speed hides even with 10 price days")
eq(r.reason, "slow seller", "slow seller reason from outside speed")
r = flip(gapObs, { sales = { [1] = { sold = 2, ended = 3 } }, outsideSpeed = { [1] = 0 } }, Z30)
eq(r.qualifies, true, "own speed overrides slow outside speed"); eq(r.speed.source, "own", "own wins over outside")
r = flip(obs(flat(10, 1000, 600)), { sales = { [1] = { sold = 0, ended = 2 } } }, Z10)
eq(r.qualifies, true, "two outcomes are too few to measure: the price days decide")
r = flip(obs({ 1000, 1000, 1000, 500 }), { vendor = { [1] = 1200 } })
eq(r.route, "vendor", "vendor flip"); eq(r.qualifies, true, "a vendor flip is not gated"); eq(r.speed, nil, "no speed for a vendor flip")

-- Profit per gold at risk: cost plus the deposit of a repost (none on the vendor route; unknown without a vendor price).
r = flip(obs(flat(9, 1000, 600)), { vendor = { [1] = 200 } })
local dep = R.DepositEstimate({ vendorUnit = 200, qty = 1, hours = 24, house = "faction" })
eq(r.riskBp, R.ProfitPerRisk({ profit = r.profit, cost = r.basisTotal, deposit = dep }), "risk counts the deposit")
eq(flip(obs(flat(9, 1000, 600))).riskBp, nil, "no vendor price: the deposit and the score are unknown")
r = flip(obs({ 1000, 1000, 1000, 500 }), { vendor = { [1] = 1200 } })
eq(r.riskBp, R.ProfitPerRisk({ profit = r.profit, cost = r.basisTotal, deposit = 0 }), "a vendor flip has no deposit at risk")

-- Sprint 2 (ST-003, ST-004, ST-006): falling-market guard, RoC/day, and deposit-burn trap rejection.
do
    -- 8 days at 10000 followed by 3 consecutive depressed days (< 8000): trend is still 10000, but regime is falling.
    local crashHist = obs({ 10000, 10000, 10000, 10000, 10000, 10000, 10000, 10000, 7500, 7000, 6000 })
    local rf = flip(crashHist, { outsideSpeed = { [1] = 500 }, vendor = { [1] = 100 } }, Z)
    eq(rf.regime, "falling", "3-day crash detected as falling regime")
    eq(rf.qualifies, false, "falling market blocks market Buy")
    eq(rf.reason, "falling market", "falling market reason")
    -- Velocity-adjusted RoC/day computed when speed and deposit are known.
    local rv = flip(obs(flat(9, 10000, 6000)), { outsideSpeed = { [1] = 500 }, vendor = { [1] = 200 } }, Z)
    eq(rv.qualifies, true, "1-day dip still qualifies")
    eq(rv.rocDayBp ~= nil and rv.rocDayBp > 0, true, "rocDayBp computed from outside velocity")
    -- Deposit-trap item: 1 stack of 20 sold out of 10 ended postings (10% posting rate, NOT 100% from 20 units!).
    local rt = flip(obs(flat(9, 10000, 6000)), { sales = { [1] = { sold = 20, soldPosts = 1, ended = 10 } }, vendor = { [1] = 1500 } }, Z)
    eq(rt.depositBurn ~= nil and rt.depositBurn >= rt.profit, true, "deposit burn uses soldPosts (1/10), not sold units (20)")
    eq(rt.qualifies, false, "deposit-trap item blocked")
    eq(rt.reason, "deposit burn exceeds profit", "deposit burn reason")
    -- Zero sold postings out of 3 ended: CheckDepositBurn rejects even with a small deposit.
    local ok0, why0 = E.CheckDepositBurn({ route = "market" }, { sold = 0, soldPosts = 0, ended = 3 }, 100, 5000)
    eq(ok0, false, "zero sold postings rejected by deposit burn guard")
    eq(why0, "deposit burn exceeds profit", "zero sold postings reason")
    -- Supply-wall guard (0.10.0): single mispriced item passes; 16 listed without velocity is blocked; high velocity passes.
    local rThin = flip(obs(flat(10, 10000, 6000)), { listedQty = { [1] = 1 }, vendor = { [1] = 100 } }, Z)
    eq(rThin.qualifies, true, "single mispriced item passes supply-wall guard")
    local rWall = flip(obs(flat(10, 10000, 6000)), { listedQty = { [1] = 16 }, vendor = { [1] = 100 } }, Z)
    eq(rWall.qualifies, false, "16 units listed with unknown speed blocked as supply wall")
    eq(rWall.reason, "supply wall", "supply wall reason")
    local rFast = flip(obs(flat(10, 10000, 6000)), { listedQty = { [1] = 16 }, outsideSpeed = { [1] = 10000 }, vendor = { [1] = 100 } }, Z)
    eq(rFast.qualifies, true, "16 units listed with 10/day velocity passes (under 5-day supply cap)")

    -- Regression: EZ-Thro Tru-Trigger (item 260808) real-world failure case — MUST be rejected in BOTH modes!
    -- Case A: Local-only 5 days (7099, 8050, 6900, 6049, 2848): monotonic slide blocked as falling market!
    local ezLocal = {
        { day = T - 11, copper = 7099 }, { day = T - 3, copper = 8050 }, { day = T - 2, copper = 6900 },
        { day = T - 1, copper = 6049 }, { day = T, copper = 2848 },
    }
    local ezA = flip(ezLocal, {}, Z)
    eq(ezA.qualifies, false, "EZ-Thro local-only 4-day slide rejected")
    eq(ezA.reason, "falling market", "EZ-Thro local-only rejected as falling market")
    -- Case A with requireSupply=true and flat history: unknown supply fails closed!
    local ezReq = flip(obs(flat(10, 10000, 6000)), {}, { minProfit = 0, minMarginBp = 0, maxAgeDays = 1, windowDays = 14, minPoints = 3, requireSupply = true })
    eq(ezReq.qualifies, false, "unknown supply fails closed when requireSupply=true")
    eq(ezReq.reason, "unknown supply", "unknown supply reason")
    -- Case B: Merged Companion data (recent 2000c floor + q=165, spd=1426): rejected on supply wall / recent floor!
    local ezMerged = {
        { day = T - 13, copper = 6145 }, { day = T - 12, copper = 12902 }, { day = T - 11, copper = 7099 },
        { day = T - 10, copper = 5400 }, { day = T - 9, copper = 4839 }, { day = T - 8, copper = 6499 },
        { day = T - 7, copper = 5000 }, { day = T - 6, copper = 4140 }, { day = T - 5, copper = 2000 },
        { day = T - 4, copper = 2000 }, { day = T - 3, copper = 8050 }, { day = T - 2, copper = 6900 },
        { day = T - 1, copper = 6049 }, { day = T, copper = 2848 },
    }
    local ezB = flip(ezMerged, { listedQty = { [1] = 165 }, outsideSpeed = { [1] = 1426 } }, Z)
    eq(ezB.qualifies, false, "EZ-Thro merged with Companion rejected")
    -- Recent prior floor: even if listedQty=1 and non-descending, buying at 2848 when day T-5 was 2000 is blocked!
    local ezFloor = flip({
        { day = T - 10, copper = 10000 }, { day = T - 9, copper = 10000 }, { day = T - 8, copper = 10000 },
        { day = T - 7, copper = 10000 }, { day = T - 5, copper = 2000 }, { day = T - 2, copper = 10000 },
        { day = T - 1, copper = 10000 }, { day = T, copper = 2848 },
    }, { listedQty = { [1] = 1 }, outsideSpeed = { [1] = 500 } }, Z)
    eq(ezFloor.qualifies, false, "buying above recent 7-day floor rejected")
    eq(ezFloor.reason, "above recent low", "above recent low reason")

    -- OrderBook guard (0.12.0): vwap15 caps sell price, depth20 wall blocks Buy, bait bypasses wall, and Sell avoids bait.
    local obCap = flip(obs(flat(10, 10000, 6000)), { listedQty = { [1] = 3 }, orderBook = { [1] = { vwap15 = 7000, depth20 = 3, bait = false } } }, Z)
    eq(obCap.qualifies, true, "thin order book passes")
    eq(obCap.sellUnit, 7000, "vwap15 conservatively caps projected sell price below trend")
    local obWall = flip(obs(flat(10, 10000, 6000)), { listedQty = { [1] = 3 }, orderBook = { [1] = { vwap15 = 8000, depth20 = 25, bait = false } } }, Z)
    eq(obWall.qualifies, false, "thick depth20 wall blocks Buy")
    eq(obWall.reason, "order book wall", "order book wall reason")
    local obBaitWall = flip(obs(flat(10, 10000, 5000)), { listedQty = { [1] = 3 }, orderBook = { [1] = { vwap15 = 9500, depth20 = 50, bait = true } } }, Z)
    eq(obBaitWall.qualifies, false, "bait flag does not bypass thick depth20 wall")
    eq(obBaitWall.reason, "order book wall", "bait wall reason")
    local obBait = flip(obs(flat(10, 10000, 5000)), { listedQty = { [1] = 3 }, orderBook = { [1] = { vwap15 = 9500, depth20 = 2, bait = true } } }, Z)
    eq(obBait.qualifies, true, "isolated bait snipe with thin depth20 passes")
    eq(obBait.sellUnit, 9500, "bait snipe caps resale at vwap15")
    -- Sell row: bait listing at 4000 with vwap15 = 9800 suggests 9799 instead of holding/undercutting bait!
    local sellBait = E.Opportunities({
        today = T, house = "faction",
        bags = { { itemID = 1, qty = 1, vendorUnit = 100 } },
        prices = { [1] = obs(flat(10, 10000, 4000)) },
        orderBook = { [1] = { vwap15 = 9800, depth20 = 20, bait = true } },
    }, Z)[1]
    eq(sellBait.suggest and sellBait.suggest.action, "post", "sell avoids bait crash hold using vwap15")
    eq(sellBait.suggest and sellBait.suggest.unit, 9799, "sell undercuts vwap15 (9800), not 1-unit bait (4000)")

    -- Rising-trend momentum buy (opt-in via allowRising = true, requires observed upside headroom).
    local Zr = { minProfit = 0, minMarginBp = 0, maxAgeDays = 1, windowDays = 14, minPoints = 5, allowRising = true }
    local riseObs = {
        { day = T - 6, copper = 10000 }, { day = T - 5, copper = 10500 }, { day = T - 4, copper = 11000 },
        { day = T - 3, copper = 11500 }, { day = T - 2, copper = 13000 }, { day = T - 1, copper = 18000 },
        { day = T, copper = 15000 },
    }
    local rRiseOff = flip(riseObs, { listedQty = { [1] = 10 }, outsideSpeed = { [1] = 5000 } }, Z)
    eq(rRiseOff.qualifies, false, "rising-trend momentum is opt-in (off by default)")
    local rRise = flip(riseObs, { listedQty = { [1] = 10 }, outsideSpeed = { [1] = 5000 } }, Zr)
    eq(rRise.qualifies, true, "steady liquid tight-supply uptrend qualifies when opted in")
    eq(rRise.route, "rising", "momentum route is rising")
    eq(rRise.speculative, true, "momentum buy is honestly tagged speculative")
    eq(rRise.risingGainBp ~= nil and rRise.risingGainBp >= 1500, true, "risingGainBp recorded")
    local rOversup = flip(riseObs, { listedQty = { [1] = 50 }, outsideSpeed = { [1] = 5000 } }, Zr)
    eq(rOversup.qualifies, false, "oversupplied rising item rejected")
    local rBurnRise = flip(riseObs, { listedQty = { [1] = 3 }, outsideSpeed = { [1] = 5000 },
        sales = { [1] = { sold = 20, soldPosts = 1, ended = 10 } }, vendor = { [1] = 2000 } }, Zr)
    eq(rBurnRise.qualifies, false, "deposit-burn guard rejects low posting sell-through rising flip")
    eq(rBurnRise.reason, "deposit burn exceeds profit", "rising deposit burn reason")
end

-- ScanDue with nil now does not crash.
do
    local due, why = E.ScanDue({ time = 1000 }, nil, 24)
    eq(due, false, "unknown clock does not crash or falsely fire")
    eq(why, "unknown", "reason is unknown")
    local due2, why2 = E.ScanDue(nil, nil, 24)
    eq(due2, true, "missing scan still reports never")
    eq(why2, "never", "reason is never")
end

-- Zero-risk vendor flips qualify via Rules.QualifiesVendor (1c default floor, no margin gate) even under strict market goals.
do
    local strict = { minProfit = 10000, minMarginBp = 3000, windowDays = 14, maxAgeDays = 1, minPoints = 5 }
    local rSmall = flip(obs({ 15000 }), { vendor = { [1] = 15001 } }, strict)
    eq(rSmall.route, "vendor", "below-vendor item takes vendor route")
    eq(rSmall.qualifies, true, "1c vendor gain qualifies without 30% margin or 1g market profit")
    eq(rSmall.profit, 1, "exact 1c vendor profit")
    local rCustom = flip(obs({ 15000 }), { vendor = { [1] = 15099 } },
        { minProfit = 10000, minMarginBp = 3000, vendorMinProfit = 100, windowDays = 14, maxAgeDays = 1, minPoints = 5 })
    eq(rCustom.route, "vendor", "99c below-vendor takes vendor route")
    eq(rCustom.qualifies, false, "99c vendor gain rejected below custom 1s floor")
    eq(rCustom.reason, "below minimum profit", "below minimum profit reason")
    -- Market flip that is ALSO below vendor price attaches row.vendorFlip so Buy to Vendor includes ALL profitable items.
    local rBoth = flip(obs(flat(10, 50000, 10000)), { listedQty = { [1] = 2 }, vendor = { [1] = 15000 } }, strict)
    eq(rBoth.route, "market", "high-trend item keeps market route for Buy to Resell")
    eq(rBoth.vendorFlip ~= nil and rBoth.vendorFlip.qualifies, true, "also attaches qualifying vendorFlip for Buy to Vendor")
    eq(rBoth.vendorFlip.profit, 5000, "vendorFlip records exact 50s vendor profit")

    -- Regression: rising-route fallback to vendor clears speculative and risingGainBp badges.
    local riseFallObs = {
        { day = T - 6, copper = 1000 }, { day = T - 5, copper = 1050 }, { day = T - 4, copper = 1100 },
        { day = T - 3, copper = 1150 }, { day = T - 2, copper = 1300 }, { day = T - 1, copper = 1400 },
        { day = T, copper = 1500 },
    }
    local rFall = flip(riseFallObs, {
        listedQty = { [1] = 3 },
        outsideSpeed = { [1] = 5000 },
        sales = { [1] = { sold = 20, soldPosts = 1, ended = 10 } },
        vendor = { [1] = 1800 },
    }, { minProfit = 10000, minMarginBp = 3000, windowDays = 14, maxAgeDays = 1, minPoints = 7 })
    eq(rFall.route, "vendor", "failed rising flip falls back to vendor when below vendor price")
    eq(rFall.qualifies, true, "fallback vendor flip qualifies")
    eq(rFall.speculative, nil, "fallback vendor flip clears speculative flag")
    eq(rFall.risingGainBp, nil, "fallback vendor flip clears risingGainBp")
end

H.done()
