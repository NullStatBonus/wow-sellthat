-- Unit tests for Market-Reset Feasibility Calculator (ST-022) — matches companion/src/reset.rs.
package.path = "tests/?.lua;" .. package.path
local H = require("harness")
local eq = H.eq
local ns = {}
H.load("Model/Rules.lua", ns)
H.load("Model/Reset.lua", ns)

local Reset = ns.Reset

-- Exact reset cost, ceiling break-even units, and medium risk
local listings = { { 500, 10 }, { 700, 10 }, { 1000, 5 } }
local r = Reset.Evaluate(listings, { targetUnit = 1000, house = "faction", trendUnit = 1200 })
eq(r.effectiveTarget, 1000, "target unchanged when below trend")
eq(r.unitsToBuy, 20, "20 units below target")
eq(r.resetCost, 12000, "10*500 + 10*700 = 12000c")
eq(r.netUnit, 950, "5% cut rounded up: 1000 - 50 = 950c")
eq(r.breakEvenUnits, 13, "ceil(12000 / 950) = 13")
eq(r.projectedProfit, 7000, "20 * 950 - 12000 = 7000c")
eq(r.competitorWallTiers, 1, "1 wall tier at/above target")
eq(r.competitorWallUnits, 5, "5 wall units")
eq(r.risk, "medium", "13/20 = 65% > 60% -> medium risk")

-- Conservative target cap by trend + heavy competitor wall -> high risk
local deep = { { 400, 5 }, { 600, 5 }, { 800, 10 }, { 900, 10 }, { 1000, 10 }, { 1100, 10 }, { 1200, 10 } }
local r2 = Reset.Evaluate(deep, { targetUnit = 1200, house = "faction", trendUnit = 800 })
eq(r2.effectiveTarget, 800, "target capped at trend 800")
eq(r2.unitsToBuy, 10, "10 units below 800")
eq(r2.resetCost, 5000, "5*400 + 5*600 = 5000c")
eq(r2.competitorWallTiers, 5, "5 distinct competitor price tiers")
eq(r2.risk, "high", "5 wall tiers -> high risk")

-- Unknown house conservatively assumes 15% neutral cut
local r3 = Reset.Evaluate(listings, { targetUnit = 1000, house = nil })
eq(r3.netUnit, 850, "unknown house uses 15% cut")
eq(r3.breakEvenUnits, 15, "ceil(12000 / 850) = 15")

-- Empty or no listings below target returns nil
eq(Reset.Evaluate({ { 1000, 5 } }, { targetUnit = 1000, house = "faction" }), nil, "nothing below target returns nil")

H.done()
