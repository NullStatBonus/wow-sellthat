-- Unit tests for static VendorData and limited-stock NPC vendor arbitrage (ST-018).
package.path = "tests/?.lua;" .. package.path
local H = require("harness")
local eq = H.eq
local ns = {}
H.load("Model/Rules.lua", ns)
H.load("Model/Engine.lua", ns)
H.load("Data/VendorData.lua", ns)
H.load("Model/VendorArb.lua", ns)

local VD, VA, E = ns.VendorData, ns.VendorArb, ns.Engine

-- Static vendor sell prices (true NPC sell prices, never merchant buy prices)
eq(VD.SellPrice(4306), 150, "Silk Cloth vendor sell price is 1s 50c")
eq(VD.SellPrice(12360), 5000, "Arcanite Bar vendor sell price is 50s")
eq(VD.SellPrice(999999), nil, "unknown item returns nil, never 0")

-- Limited-stock recipe catalog
local catalog = VD.LimitedList()
H.n = H.n + 1
assert(#catalog >= 20, "curated limited-stock recipe catalog loaded")
local bag = VD.LimitedItem(14468)
eq(bag ~= nil and bag.name, "Pattern: Runecloth Bag", "Runecloth Bag pattern present")
eq(bag.npcBuy, 12000, "Runecloth Bag NPC buy cost is 1g 20s")

-- VendorArb.Scan: exact 5% faction cut, 15% unknown/neutral cut, faction filter, profit sort, nil price skipped
local prices = {
    [14468] = 150000, -- Pattern: Runecloth Bag (1g 20s -> 15g; faction net 14g 25s, profit 13g 5s)
    [5642]  = 50000,  -- Recipe: Free Action Potion (18s -> 5g; faction net 4g 75s, profit 4g 57s)
    [7087]  = 80000,  -- Pattern: Crimson Silk Cloak (horde only, 12s -> 8g)
    [14526] = 21000,  -- Pattern: Mooncloth (2g -> 2g 10s; net 1g 99s 50c -> loss after 5% cut, excluded)
}
local function priceFn(id) return prices[id], prices[id] end
local S = { minProfit = 10000, minMarginBp = 3000 }

local ally = VA.Scan(catalog, priceFn, S, "faction", "Alliance")
eq(#ally, 2, "Alliance sees both-faction winners only (Crimson Silk Cloak excluded, Mooncloth loss excluded)")
-- Single provisional price without a trend is rejected (prevents one absurd listing on a dead recipe).
local provOnly = VA.Scan(catalog, function(id) return prices[id], nil end, S, "faction", "Alliance")
eq(#provOnly, 0, "provisional single-listing recipe without trend is excluded")
eq(ally[1].itemID, 14468, "highest profit first")
eq(ally[1].profit, 130500, "exact 5% cut profit: floor(150000 * 0.95) - 12000 = 130500")
eq(ally[2].itemID, 5642, "second highest profit")

local horde = VA.Scan(catalog, priceFn, S, "faction", "Horde")
eq(#horde, 3, "Horde also sees Horde-only Crimson Silk Cloak")
eq(horde[2].itemID, 7087, "Horde recipe ranked by profit between 14468 and 5642")

-- Unknown house conservatively assumes 15% neutral cut
local neutral = VA.Scan(catalog, priceFn, S, nil, "Alliance")
eq(neutral[1].profit, 115500, "unknown house uses 15% cut: floor(150000 * 0.85) - 12000 = 115500")

-- Static vendor sell price enables immediate below-vendor flip detection without item cache or history
local snap = {
    today = 100,
    house = "faction",
    scan = { [12360] = { available = 1 } },
    prices = { [12360] = { { day = 100, copper = 3000 } } }, -- 30s on AH vs 50s vendor sell!
    vendor = { [12360] = VD.SellPrice(12360) },
    sales = {},
}
local rows = E.Opportunities(snap, { minProfit = 1000, minMarginBp = 1000, maxAgeDays = 1, windowDays = 14, minPoints = 7, requireSupply = true })
eq(#rows, 1, "one row evaluated")
eq(rows[1].qualifies, true, "below-vendor listing qualifies immediately without trend or supply")
eq(rows[1].route, "vendor", "routed to vendor")
eq(rows[1].profit, 2000, "exact 20s guaranteed vendor profit with zero AH cut")

-- Restock filter hides already-held items and GroupByZone ranks zones by total profit.
local restock, skipped = VA.Restock(horde, { [14468] = 1 })
eq(skipped, 1, "one already-held recipe skipped")
eq(#restock, 2, "two restock recipes remain")
eq(restock[1].itemID, 7087, "highest remaining recipe first")
local groups = VA.GroupByZone(horde)
eq(#groups >= 2, true, "grouped into multiple zones")
eq(groups[1].totalProfit >= groups[2].totalProfit, true, "zones ordered by total profit descending")

H.done()
