-- The scoring contract every prototype must meet (docs/prototype-contract.md). Run from the repository root:
--   ADDON_DIR=SellThat luajit tests/acceptance/test_contract.lua
-- Loads only Model/Rules.lua, Model/Engine.lua and Model/Ledger.lua: they must be pure Lua.
package.path = "tests/?.lua;" .. package.path
local H = require("harness")
local eq = H.eq

local ns = {}
H.load("Model/Rules.lua", ns)
H.load("Model/Engine.lua", ns)
H.load("Model/Ledger.lua", ns)
local E, Ledger = ns.Engine, ns.Ledger
assert(type(E) == "table" and type(E.Opportunities) == "function", "ns.Engine.Opportunities missing")
assert(type(Ledger) == "table" and type(Ledger.New) == "function", "ns.Ledger.New missing")

local T = 20429
local function series(prices, lastDay)
    local out = {}
    for i, p in ipairs(prices) do out[#out + 1] = { day = (lastDay or T) - (#prices - i), copper = p } end
    return out
end
local function find(rows, itemID, kind)
    for _, r in ipairs(rows) do if r.itemID == itemID and r.kind == kind then return r end end
end
local function qualifying(rows)
    local out = {}
    for _, r in ipairs(rows) do if r.qualifies then out[#out + 1] = r end end
    return out
end
local S = { minProfit = 10000, minMarginBp = 3000, maxAgeDays = 1, windowDays = 14, minPoints = 3 }

local snap = {
    today = T,
    house = "faction",
    bags = {
        { itemID = 1, qty = 5, vendorUnit = 100 },            -- A1: clear winner
        { itemID = 2, qty = 5, vendorUnit = 100 },            -- A2: stale
        { itemID = 3, qty = 1, vendorUnit = 10000 },          -- A3: 20% margin
        { itemID = 4, qty = 1, vendorUnit = 15500 },          -- A6: vendor is better
        { itemID = 5, qty = 2, vendorUnit = 100 },            -- A7: current only (provisional)
        { itemID = 6, qty = 1, vendorUnit = nil },            -- A8: unknown vendor price
        { itemID = 7, qty = 10, vendorUnit = 50, purchaseUnit = 4000 }, -- A9: bought earlier
    },
    prices = {
        [1] = series({ 10000, 10000, 10000 }),
        [2] = series({ 10000, 10000, 10000 }, T - 3),
        [3] = series({ 13000, 13000, 13000 }),
        [4] = series({ 16000, 16000, 16000 }),
        [5] = series({ 9000 }),
        [6] = series({ 50000, 50000, 50000 }),
        [7] = series({ 7000, 7000, 7000 }),
        [8] = series({ 10000, 10000, 10000, 10000, 10000, 10000, 10000, 10000, 10000, 5000 }), -- A4: flip candidate, 3 available, ten price days (sale-speed gate)
        [9] = series({ 10000, 10000, 10000, 5000 }, T - 1),   -- A5: flip with yesterday's price
    },
    scan = { [8] = { available = 3 }, [9] = { available = 3 } },
    vendor = { [8] = 10, [9] = 10 },
}

local rows = E.Opportunities(snap, S)
assert(type(rows) == "table", "Opportunities returns a list")

-- A1: trend 10000, current 10000 → net 9500, basis 100 → profit 9400 × 5 = 47000.
local r = find(rows, 1, "sell")
eq(r and r.profit, 47000, "A1 profit")
eq(r and r.qualifies, true, "A1 qualifies")
eq(r and r.qty, 5, "A1 quantity")

-- A2: newest price is 3 days old → no numeric opportunity.
r = find(rows, 2, "sell")
eq(r == nil or (r.qualifies ~= true and r.profit == nil), true, "A2 stale price never projects")

-- A3: 13000 → net 12350, basis 10000, profit 2350 → 23.5% margin, below 30%, and below 1g.
r = find(rows, 3, "sell")
eq(r == nil or r.qualifies == false, true, "A3 below thresholds")
local loose = E.Opportunities(snap, { minProfit = 0, minMarginBp = 2000, maxAgeDays = 1, windowDays = 14, minPoints = 3 })
r = find(loose, 3, "sell")
eq(r and r.qualifies, true, "A3 qualifies at the player's 20% threshold")
eq(r and r.marginBp, 2350, "A3 margin in bp")

-- A4: flip: buy 5000 today, trend median(10000,10000,10000,5000) = 10000 → net 9500 → 4500 × 3 = 13500.
r = find(rows, 8, "flip")
eq(r and r.profit, 13500, "A4 flip profit")
eq(r and r.qualifies, true, "A4 flip qualifies")
eq(r and r.marginBp, 9000, "A4 flip margin")

-- A5: flip needs a buy price from today.
r = find(rows, 9, "flip")
eq(r == nil or (r.qualifies ~= true and r.profit == nil), true, "A5 no flip from yesterday's price")

-- A6: 16000 → net 15200 < vendor 15500: never an AH opportunity.
r = find(rows, 4, "sell")
eq(r == nil or r.qualifies == false, true, "A6 vendor is better")

-- A7: one point only → expected = current 9000, provisional; net 8550 − 100 = 8450 × 2 = 16900.
r = find(rows, 5, "sell")
eq(r and r.provisional, true, "A7 provisional")
eq(r and r.profit, 16900, "A7 provisional profit")

-- A8: unknown vendor price → unknown basis → no numeric projection.
r = find(rows, 6, "sell")
eq(r == nil or (r.qualifies ~= true and r.profit == nil), true, "A8 unknown basis never projects")

-- A9: purchase basis 4000 wins over vendor 50: 7000 → 6650 − 4000 = 2650 × 10 = 26500, margin 6625 bp.
r = find(rows, 7, "sell")
eq(r and r.profit, 26500, "A9 profit from purchase basis")
eq(r and r.marginBp, 6625, "A9 margin")

-- A10: unknown house → worst case 15%: item 1 → 10000 − 1500 = 8500 − 100 = 8400 × 5 = 42000.
local unk = {}
for k, v in pairs(snap) do unk[k] = v end
unk.house = nil
r = find(E.Opportunities(unk, S), 1, "sell")
eq(r and r.profit, 42000, "A10 worst-case cut")
eq(r and r.worstCaseHouse, true, "A10 flagged")

-- A11: every qualifying row really meets both thresholds (no row qualifies by mistake).
for _, q in ipairs(qualifying(rows)) do
    H.n = H.n + 1
    assert(q.profit >= S.minProfit, "qualifying row under minimum profit: " .. q.itemID)
end

-- Ledger -------------------------------------------------------------------------------------------
local L = Ledger.New({})
-- L1: post 1 × "Silk Cloth" buyout 16000, basis 155, deposit 93 → projected 16000 − 800 − 155 = 15045.
local id = L:Post({ itemID = 1, itemName = "Silk Cloth", qty = 1, buyout = 16000, basisUnit = 155, deposit = 93, house = "faction", time = 1000 })
eq(L:Summary().open, 1, "L1 one open posting")
local m = L:Sale({ mailKey = "m1", itemName = "Silk Cloth", bid = 16000, buyout = 16000, consignment = 800, time = 2000 })
eq(m, id, "L1 sale matched the posting")
local s = L:Summary()
eq(s.matched, 1, "L1 matched")
eq(s.projected, 15045, "L1 projected")
eq(s.realized, 15045, "L1 realized")
eq(s.open, 0, "L1 nothing open")

-- L2: the same mail again changes nothing.
L:Sale({ mailKey = "m1", itemName = "Silk Cloth", bid = 16000, buyout = 16000, consignment = 800, time = 2001 })
s = L:Summary()
eq(s.matched, 1, "L2 duplicate ignored (matched)")
eq(s.realized, 15045, "L2 duplicate ignored (realized)")

-- L3: expiry loses the deposit; projected stays as stored.
local id2 = L:Post({ itemID = 1, itemName = "Silk Cloth", qty = 1, buyout = 20000, basisUnit = 155, deposit = 93, house = "faction", time = 3000 })
L:Expire(id2)
s = L:Summary()
eq(s.matched, 2, "L3 expiry is matched")
eq(s.projected, 15045 + (20000 - 1000 - 155), "L3 projected keeps the posting projection")
eq(s.realized, 15045 - 93, "L3 realized loses the deposit")

-- L4: a sale with no posting is shown apart, never mixed in.
L:Sale({ mailKey = "m2", itemName = "Runecloth", bid = 5000, buyout = 5000, consignment = 250, time = 4000 })
s = L:Summary()
eq(s.matched, 2, "L4 unmatched sale not matched")
eq(s.realized, 15045 - 93, "L4 realized unchanged")
eq(s.unmatched and s.unmatched.count, 1, "L4 one unmatched sale")
eq(s.unmatched and s.unmatched.net, 4750, "L4 unmatched net")

-- L5: two open postings of the same item and buyout: the oldest is matched first.
local a = L:Post({ itemID = 7, itemName = "Mageweave", qty = 1, buyout = 3000, basisUnit = 10, deposit = 5, house = "faction", time = 5000 })
L:Post({ itemID = 7, itemName = "Mageweave", qty = 1, buyout = 3000, basisUnit = 20, deposit = 5, house = "faction", time = 6000 })
eq(L:Sale({ mailKey = "m3", itemName = "Mageweave", bid = 3000, buyout = 3000, consignment = 150, time = 7000 }), a, "L5 oldest first")

H.done(H.ROOT)
