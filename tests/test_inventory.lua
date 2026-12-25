-- Unit tests for cross-character inventory & realm net worth (ST-023).
package.path = "tests/?.lua;" .. package.path
local H = require("harness")
local eq = H.eq
local ns = {}
H.load("Model/Rules.lua", ns)
H.load("Model/Inventory.lua", ns)

local Inv = ns.Inventory
local store = Inv.Ensure({})

Inv.SetBucket(store, "Main-Whitemane", "Whitemane", "Main", "bags", { [4306] = 20, [14047] = 10 }, 1000)
Inv.SetBucket(store, "BankAlt-Whitemane", "Whitemane", "BankAlt", "bank", { [4306] = 180, [99999] = 5 }, 1005)
Inv.SetBucket(store, "BankAlt-Whitemane", "Whitemane", "BankAlt", "ah", { [14047] = 40 }, 1006)
Inv.SetBucket(store, "Other-Mankrik", "Mankrik", "Other", "bags", { [4306] = 500 }, 1007)

-- Cross-alt held count scoped to realm and excluding current character
local heldAlts, breakdown = Inv.TotalHeld(store, "Whitemane", 4306, "Main-Whitemane")
eq(heldAlts, 180, "BankAlt holds 180 Silk Cloth on Whitemane (Mankrik excluded, Main excluded)")
eq(#breakdown, 1, "one alt in breakdown")
eq(breakdown[1].name, "BankAlt", "alt name")

local heldAll = Inv.TotalHeld(store, "Whitemane", 4306, nil)
eq(heldAll, 200, "200 total Silk Cloth on Whitemane across both characters")

eq(Inv.RemainingCap(180, 200), 20, "remaining cap subtracts alt holdings")
eq(Inv.RemainingCap(250, 200), 0, "remaining cap floors at 0 when over-held")

-- Realm net worth: Liquid + Active AH + Alt Inventory at conservative price; unpriced items excluded & counted
local prices = { [4306] = 1000, [14047] = 2000 }
local nw = Inv.RealmNetWorth(store, "Whitemane", 500000, function(id) return prices[id] end)
eq(nw.chars, 2, "two Whitemane characters")
eq(nw.liquid, 500000, "liquid gold")
eq(nw.ahUnits, 40, "40 units on AH")
eq(nw.ahValue, 80000, "40 * 2000c = 8g active AH value")
eq(nw.invUnits, 215, "20 + 10 + 180 + 5 = 215 inventory units")
eq(nw.invValue, 220000, "200 * 1000c + 10 * 2000c = 22g inventory value")
eq(nw.unpricedUnits, 5, "5 unpriced units counted separately, never invented")
eq(nw.total, 800000, "50g + 8g + 22g = 80g total realm net worth")

H.done()
