package.path = "tests/?.lua;" .. package.path
local H = require("harness")
local eq = H.eq
local ns = { L = setmetatable({}, { __index = function(_, k) return k end }) }
H.load("Model/Rules.lua", ns)
H.load("Model/Engine.lua", ns)
H.load("Model/Flips.lua", ns)
local F, E, R = ns.Flips, ns.Engine, ns.Rules

-- Mul, UnitCeil, Budget, ParseMoney: money helpers built on Rules only.
eq(F.Mul(10000, 5), 50000, "Mul")
eq(F.Mul(0, 5), 0, "Mul by zero unit")
eq(F.Mul(7, 0), 0, "Mul by zero qty")
eq(F.UnitCeil(10, 3), 4, "unit cost rounds up")
eq(F.UnitCeil(9, 3), 3, "exact division")
eq(F.UnitCeil(nil, 3), nil, "unknown total")
eq(F.Budget(1000000, 1000), 100000, "10% of 100g")
eq(F.Budget(999, 1000), 99, "budget rounds down")
eq(F.Budget(1000000, 0), 0, "zero share")
eq(F.Budget(1000000, 20000), 1000000, "share capped at all of it")
eq(F.Budget(nil, 1000), nil, "unknown gold gives no budget")
eq(F.Budget(1000000, -5), 0, "a negative share is none")
eq(F.Mul(2 ^ 52, 2), nil, "too large is unknown")
eq(F.UnitCeil(10, 0), nil, "no items, no unit cost")
eq(F.ParseMoney("12g 5s 3c"), 120503, "parse g s c")
eq(F.ParseMoney("5"), 50000, "plain number is gold")
eq(F.ParseMoney("50s"), 5000, "silver")
eq(F.ParseMoney("abc"), nil, "bad text")
eq(F.ParseMoney(""), nil, "empty")
eq(F.ScanBudget({ budgetBp = 1000 }, 500000), 50000, "fraction budget")
eq(F.ScanBudget({ budgetBp = 1000, budgetCopper = 7 }, 500000), 7, "explicit budget wins")

-- Budget agrees with an independent floor division over many values.
for g = 0, 20000, 137 do
    for _, bp in ipairs({ 0, 1, 500, 1000, 3333, 9999, 10000 }) do
        eq(F.Budget(g, bp), math.floor(g * bp / 10000), "budget " .. g .. " " .. bp)
    end
end

-- Plan: three qualifying flips; budget covers the best fully, the second partly, the third not at all.
local T = 20000
local function obs(prices) local o = {} for i, p in ipairs(prices) do o[i] = { day = T - #prices + i, copper = p } end return o end
local snap = { today = T, house = "faction", bags = {}, vendor = {},
    outsideSpeed = { [1] = 5000, [2] = 5000, [3] = 500, [4] = 500 },
    prices = { [1] = obs({ 10000, 10000, 10000, 10000, 10000, 10000, 10000, 10000, 10000, 10000, 5000 }),
        [2] = obs({ 10000, 10000, 10000, 10000, 10000, 10000, 10000, 10000, 10000, 10000, 6000 }),
        [3] = obs({ 10000, 10000, 10000, 10000, 10000, 10000, 10000, 10000, 10000, 10000, 7000 }),
        [4] = obs({ 10000, 10000, 10000, 10000, 10000, 10000, 10000, 10000, 10000, 10000, 8000 }) },
    scan = { [1] = { available = 3 }, [2] = { available = 10 }, [3] = { available = 1 }, [4] = { available = 1 } } }
local S = { minProfit = 0, minMarginBp = 0, maxAgeDays = 1, windowDays = 14, minPoints = 3 }
local rows = E.Opportunities(snap, S)
local th = { minProfit = 1000, minMarginBp = 3000 }
-- Item 3 is bought at exactly 70% of its trend (the Buy rule: at most 70%); item 4 at 80% is not a buy at all.
local byId = {}
for _, r in ipairs(rows) do byId[r.itemID] = r end
eq(byId[3].qualifies, true, "70% of the trend qualifies")
eq(byId[4].qualifies, false, "80% of the trend is not a buy")
eq(byId[4].reason, "above 70% of trend", "reason")
eq(byId[4].profit, nil, "no projection without a route")
local plan = F.Plan(rows, 70000, th, false, { noPositionCap = true })
eq(plan.picks[1].itemID, 2, "best profit first")
eq(plan.picks[1].qty, 10, "full quantity")
eq(plan.picks[1].cost, 60000, "cost = buy x qty")
eq(plan.picks[2].itemID, 1, "second")
eq(plan.picks[2].partial, true, "cut to what fits")
eq(plan.picks[2].qty, 2, "10000 left buys 2 at 5000")
eq(plan.spent, 70000, "all of the budget")
eq(plan.skipped, 1, "third no longer fits")
-- Default F.Plan enforces Rules.PositionSize (20% cap): 10g budget + 1g item -> 2 units (not 10), and deducts held lots.
do
    local r10 = { kind = "flip", route = "market", itemID = 99, qualifies = true, buyUnit = 10000, sellUnit = 20000,
        cutBp = 500, qty = 10, basisTotal = 100000, profit = 90000, marginBp = 9000 }
    local pCap = F.Plan({ r10 }, 100000, { minProfit = 1000, minMarginBp = 1000 })
    eq(pCap.picks[1].qty, 2, "20% single-item concentration cap limits 10g budget to 2 units at 1g")
    local pHeld = F.Plan({ r10 }, 100000, { minProfit = 1000, minMarginBp = 1000 }, false, { heldByItem = { [99] = 1 } })
    eq(pHeld.picks[1].qty, 1, "existing held lot reduces remaining allowance to 1 unit")
    local pFull = F.Plan({ r10 }, 100000, { minProfit = 1000, minMarginBp = 1000 }, false, { heldByItem = { [99] = 2 } })
    eq(#pFull.picks, 0, "full allowance already held skips item")
end
eq(F.Plan(rows, nil, th).reason, "unknown gold", "no budget no picks")
eq(#F.Plan(rows, nil, th).picks, 0, "no picks without a budget")
eq(#F.Plan(rows, 0, th).picks, 0, "zero budget buys nothing")
for b = 0, 60000, 3000 do
    local p = F.Plan(rows, b, th)
    local sum = 0
    for _, x in ipairs(p.picks) do sum = sum + x.cost end
    eq(sum <= b and sum == p.spent, true, "spent never above budget " .. b)
end

-- Lots: cost basis, FIFO consumption, pruning.
local lots = {}
eq(F.AddLot(lots, { itemID = 9, qty = 5, unit = 100, time = 1, flip = true }), true, "lot added")
F.AddLot(lots, { itemID = 9, qty = 5, unit = 150, time = 2 })
eq(F.AddLot(lots, { itemID = 9, qty = 5, unit = 0, time = 2 }), false, "unit 0 is unknown, not a lot")
local unit, qty, flip, time = F.Basis(lots, 9)
eq(unit, 150, "highest unit is the basis")
eq(time, 2, "time of the newest lot")
eq(qty, 10, "quantity covered")
eq(flip, true, "any flip lot marks it")
local took = F.Consume(lots, 9, 7)
eq(took.qty, 7, "took 7")
eq(took.unit, 150, "unit of what was taken")
eq(took.flip, true, "took from the flip lot")
eq(lots[1].qty, 0, "oldest first")
eq(lots[2].qty, 3, "then the next")
F.Prune(lots, 3)
eq(#lots, 1, "used-up lot pruned")
F.Prune(lots, 3 + F.LOT_MAX_AGE + 1)
eq(#lots, 0, "old lot pruned")
eq(F.Basis({}, 9), nil, "no lot no basis")
-- Plan order: steady bulk sellers first (profit per gold at risk), ties by item ID, unscored rows last in their order.
do
    local function row(id, riskBp, profit) return { kind = "flip", itemID = id, qualifies = true, buyUnit = 1000, basisTotal = 1000,
        qty = 1, profit = profit or 500, marginBp = 5000, sellUnit = 2000, cutBp = 500, riskBp = riskBp } end
    local plan2 = F.Plan({ row(1, nil, 9000), row(5, 3000), row(2, 3000), row(9, 4000, 100), row(3, nil, 8000) }, 100000, { minProfit = 0, minMarginBp = 0 })
    local ids = {}
    for _, p in ipairs(plan2.picks) do ids[#ids + 1] = p.itemID end
    eq(table.concat(ids, ","), "9,2,5,1,3", "highest score first, equal scores by item ID, unscored rows last as they came")
    eq(plan2.picks[1].riskBp, 4000, "the pick carries its score")
    eq(F.RiskBetter({ riskBp = 5, itemID = 9 }, { riskBp = nil, itemID = 1 }), true, "a known score ranks above an unknown one")
    eq(F.RiskBetter({ riskBp = 5, itemID = 9 }, { riskBp = 5, itemID = 1 }), false, "equal scores: the lower item ID is first")
    eq(F.RiskBetter({ riskBp = 6, itemID = 9 }, { riskBp = 5, itemID = 1 }), true, "a higher score is first")
    -- the budget goes to the better score first, even with a smaller profit
    local plan3 = F.Plan({ row(1, 1000, 900), row(2, 2000, 100) }, 1000, { minProfit = 0, minMarginBp = 0 }, false, { noPositionCap = true })
    eq(#plan3.picks, 1, "one purchase fits"); eq(plan3.picks[1].itemID, 2, "the budget buys the better score first")
end

-- A fixed budget never exceeds the gold carried; with unknown gold it stands and says so.
do
    local a, na = F.ScanBudget({ budgetCopper = 5000 }, 3000)
    eq(a, 3000, "the purse caps a fixed budget"); eq(na, "purse", "and says so")
    local b, nb = F.ScanBudget({ budgetCopper = 5000 }, nil)
    eq(b, 5000, "unknown gold: the fixed amount stands"); eq(nb, "unknown", "and says the gold is unknown")
    local c, nc = F.ScanBudget({ budgetCopper = 5000 }, 5000)
    eq(c, 5000, "gold equal to the budget"); eq(nc, nil, "no note")
    eq(F.ScanBudget({ budgetCopper = 5000 }, 900000), 5000, "plenty of gold: the fixed amount")
    eq(F.ScanBudget({ budgetCopper = 0 }, 900000), 0, "a zero budget stays zero")
end
-- flipQty is a plan quantity only: the row qualifies on one unit and the plan prices the quantity it buys.
do
    local one = { available = 1 }
    local s1 = { today = T, house = "faction", bags = {}, vendor = {}, outsideSpeed = { [1] = 6000 }, prices = { [1] = snap.prices[1] }, scan = { [1] = one } }
    local row = E.Opportunities(s1, S)[1]
    eq(row.qty, 1, "the row is one unit")
    row.planQty = 3
    local p3 = R.FlipProjection({ buyUnit = row.buyUnit, buyAge = 0, sellUnit = row.sellUnit, trendProvisional = false, qty = 3, cutBp = row.cutBp })
    local plan4 = F.Plan({ row }, 1000000, { minProfit = 0, minMarginBp = 0 })
    eq(plan4.picks[1].qty, 3, "the plan buys the plan quantity")
    eq(plan4.picks[1].cost, p3.basisTotal, "its cost is for three units")
    eq(plan4.picks[1].profit, p3.profit, "its profit is for three units")
    eq(row.profit < p3.profit, true, "the row shows the one-unit profit")
    local plan5 = F.Plan({ row }, row.buyUnit * 2, { minProfit = 0, minMarginBp = 0 }, false, { noPositionCap = true })
    eq(plan5.picks[1].qty, 2, "cut to what the budget buys"); eq(plan5.picks[1].partial, true, "marked as cut")
end

-- Reconcile trims excess unreserved lot units for the current character when vendored, keeping reserved & other chars intact.
do
    local lots = {
        { itemID = 4306, qty = 6, unit = 100, owner = "Ada-R", flip = true },
        { itemID = 4306, qty = 4, reserved = 2, unit = 120, owner = "Ada-R", flip = true },
        { itemID = 4306, qty = 5, unit = 150, owner = "Bob-R", flip = true },
    }
    -- Ada has 8 free units (6 + 2) and 2 reserved; bags now hold only 3 -> trims 5 from oldest free lot.
    local trimmed = F.Reconcile(lots, { [4306] = 3 }, "Ada-R")
    eq(trimmed, 5, "trimmed 5 vendored units")
    eq(lots[1].qty, 1, "oldest lot reduced from 6 to 1")
    eq(lots[2].qty, 4, "second lot untouched while oldest covered the drop")
    eq(lots[2].reserved, 2, "reserved units on AH never touched")
    eq(lots[3].qty, 5, "other character lots untouched")
    -- If bags drop to 0, only the remaining 3 free units are trimmed; reserved 2 stay.
    eq(F.Reconcile(lots, {}, "Ada-R"), 3, "trims remaining free units")
    eq(lots[1].qty, 0, "oldest lot emptied")
    eq(lots[2].qty, 2, "only the 2 reserved units remain")
end

-- RiskOrder is strictly transitive for mixed velocity data (ST-004 + Codex P1) and F.Plan preserves rocDayBp.
do
    local A = { itemID = 1, kind = "flip", qualifies = true, buyUnit = 1000, sellUnit = 2000, qty = 1, cutBp = 500,
        basisTotal = 1000, profit = 900, marginBp = 9000, riskBp = 5000, rocDayBp = 500 }
    local B = { itemID = 2, kind = "flip", qualifies = true, buyUnit = 1000, sellUnit = 2000, qty = 1, cutBp = 500,
        basisTotal = 1000, profit = 900, marginBp = 9000, riskBp = 2000, rocDayBp = 2000 }
    local C = { itemID = 3, kind = "flip", qualifies = true, buyUnit = 1000, sellUnit = 2000, qty = 1, cutBp = 500,
        basisTotal = 1000, profit = 900, marginBp = 9000, riskBp = 3000, rocDayBp = nil }
    eq(F.RiskBetter(B, A), true, "B (roc 2000) beats A (roc 500)")
    eq(F.RiskBetter(A, C), true, "A (roc 500) beats C (roc nil)")
    eq(F.RiskBetter(B, C), true, "B (roc 2000) beats C (roc nil) — transitive!")
    eq(F.RiskBetter(C, B), false, "C does not beat B — antisymmetric!")
    for _, perm in ipairs({ { A, B, C }, { A, C, B }, { B, A, C }, { B, C, A }, { C, A, B }, { C, B, A } }) do
        local ord = F.RiskOrder(perm)
        eq(ord[1].itemID, 2, "B always first")
        eq(ord[2].itemID, 1, "A always second")
        eq(ord[3].itemID, 3, "C always third")
    end
    local plan = F.Plan({ A, B, C }, 10000, { minProfit = 0, minMarginBp = 0 })
    eq(plan.picks[1].itemID, 2, "plan picks B first")
    eq(plan.picks[1].rocDayBp, 2000, "plan preserves rocDayBp on pick")
    eq(plan.picks[2].itemID, 1, "plan picks A second")
    eq(plan.picks[3].itemID, 3, "plan picks C third")
    eq(plan.picks[3].rocDayBp, nil, "unmeasured velocity stays nil on pick")
    -- Reserve records oldest lot acquisition time when all reserved units are timed.
    local lots = {
        { itemID = 50, qty = 2, unit = 100, time = 1000, owner = "A" },
        { itemID = 50, qty = 3, unit = 120, time = 2000, owner = "A" },
    }
    local took = F.Reserve(lots, 50, 4, "A")
    eq(took.acquiredTime, 1000, "oldest reserved lot acquisition time recorded")
end

-- Zero-risk vendor flips rank strictly ahead of market flips in RiskOrder and keep route = "vendor" in F.Plan.
do
    local M = { itemID = 10, kind = "flip", route = "market", qualifies = true, buyUnit = 1000, sellUnit = 2000, qty = 1,
        cutBp = 500, basisTotal = 1000, profit = 900, marginBp = 9000, riskBp = 9000, rocDayBp = 5000 }
    local V1 = { itemID = 11, kind = "flip", route = "vendor", qualifies = true, buyUnit = 15000, sellUnit = 15300, qty = 1,
        cutBp = 0, basisTotal = 15000, profit = 300, marginBp = 200, riskBp = 200, rocDayBp = nil }
    local V2 = { itemID = 12, kind = "flip", route = "vendor", qualifies = true, buyUnit = 5000, sellUnit = 5800, qty = 1,
        cutBp = 0, basisTotal = 5000, profit = 800, marginBp = 1600, riskBp = 1600, rocDayBp = nil }
    eq(F.RiskBetter(V2, V1), true, "higher-profit vendor flip ranks first among vendor flips")
    eq(F.RiskBetter(V1, M), true, "vendor flip ranks strictly ahead of high-RoC market flip")
    eq(F.RiskBetter(M, V1), false, "market flip never beats vendor flip (antisymmetric)")
    local ord = F.RiskOrder({ M, V1, V2 })
    eq(ord[1].itemID, 12, "V2 first")
    eq(ord[2].itemID, 11, "V1 second")
    eq(ord[3].itemID, 10, "M third")
    local plan = F.Plan({ M, V1, V2 }, 25000, { minProfit = 10000, minMarginBp = 3000 })
    eq(plan.picks[1].itemID, 12, "plan picks V2 first")
    eq(plan.picks[1].route, "vendor", "plan tags vendor pick route")
    eq(plan.picks[2].itemID, 11, "plan picks V1 second without market margin gate")
    eq(plan.picks[3].itemID, 10, "plan picks M third")
end

do
    local r = { kind = "flip", route = "market", itemID = 42, qualifies = true, qty = 5, planQty = 1,
        buyUnit = 70000, sellUnit = 100000, cutBp = 500, profit = 23000, depositBurn = 2000 }
    local goals = { minProfit = 1000, minMarginBp = 1000 }
    local pick = F.Plan({ r }, 1000000, goals).picks[1]
    eq(pick.profit, 23000, "reduced plan retains expected relist loss once")
    eq(pick.marginBp, 3285, "net margin uses planned cost")
    r.planQty, r.vendorUnit, r.house, r.sales = 5, 3333, "faction", { soldPosts = 2, ended = 4 }
    r.speed = { source = "own", soldPerDayMilli = 10000 }
    local reduced = F.Plan({ r }, 350000, goals).picks[1]
    eq(reduced.qty, 1, "concentration cap reduces the batch")
    eq(reduced.depositBurn, 2000, "personal outcomes retained on resize")
    eq(reduced.profit, 23000, "budget resize uses net profit")
    goals.minProfit = 24000
    eq(#F.Plan({ r }, 350000, goals).picks, 0, "net profit must still meet the goal")
end

H.done()
