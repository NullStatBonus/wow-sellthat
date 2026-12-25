local H = require("tests.harness")
local ns = {}
H.load("Model/Rules.lua", ns)
H.load("Model/Sniper.lua", ns)
local S, eq = ns.Sniper, H.eq

local T = 100
local function flat(n, c)
    local obs = {}
    for i = 1, n do obs[#obs + 1] = { day = T - i, copper = c } end
    return obs
end

local crashObs = {}
for i = 3, 10 do crashObs[#crashObs + 1] = { day = T - i, copper = 10000 } end
crashObs[#crashObs + 1] = { day = T - 2, copper = 7500 }
crashObs[#crashObs + 1] = { day = T - 1, copper = 7000 }
crashObs[#crashObs + 1] = { day = T, copper = 6000 }

local res = S.Evaluate({
    -- Live buyout snipe: 5000c vs 10000c trend -> huge deal!
    { auctionID = 1, itemID = 10, itemName = "Black Lotus", qty = 1, buyoutTotal = 5000, timeLeft = "LONG" },
    -- Falling market item: blocked even at 5000c!
    { auctionID = 2, itemID = 20, itemName = "Crashing Mat", qty = 1, buyoutTotal = 5000, timeLeft = "LONG" },
    -- Ending-soon bid snipe: SHORT timeLeft, 4000c next bid vs 10000c trend, no buyout
    { auctionID = 3, itemID = 30, itemName = "Ending Soon BoE", qty = 1, minNextBid = 4000, timeLeft = "SHORT" },
    -- Over position limit: only 6000c per item
    { auctionID = 4, itemID = 10, itemName = "Big Stack", qty = 2, buyoutTotal = 10000, timeLeft = "LONG" },
}, {
    today = T,
    house = "faction",
    budget = 30000,
    books = { [10] = { price = 5000, qty = 1, nextPrice = 10000 }, [30] = { price = 10000 } },
    prices = { [10] = flat(10, 10000), [20] = crashObs, [30] = flat(10, 10000) },
    outsideSpeed = { [10] = 500, [20] = 500, [30] = 500 },
    orderbook = { [10] = { vwap15 = 9800, depth20 = 2, bait = true } },
    settings = { minProfit = 1000, minMarginBp = 3000, windowDays = 14, minPoints = 5 },
})

eq(#res.deals, 1, "only the in-budget non-falling buyout snipe qualifies")
eq(res.deals[1].itemID, 10, "Black Lotus sniped")
eq(res.deals[1].profit, 4310, "exact post-cut profit capped at order-book vwap15 (9800 - 490 - 5000)")
eq(res.deals[1].bait, true, "orderbook bait flag surfaced")
eq(#res.bidSnipes, 1, "one ending-soon bid snipe found")
eq(res.bidSnipes[1].itemID, 30, "Ending Soon BoE bid sniped")
eq(res.bidSnipes[1].profit, 5500, "bid snipe profit exact")

-- Order-book depth20 wall blocks non-bait buyout snipe, while guaranteed vendor flip passes even in a falling market
local res2 = S.Evaluate({
    { auctionID = 5, itemID = 10, itemName = "Walled Mat", qty = 1, buyoutTotal = 5000, timeLeft = "LONG" },
    { auctionID = 6, itemID = 20, itemName = "Below Vendor", qty = 1, buyoutTotal = 1000, timeLeft = "LONG" },
}, {
    today = T,
    house = "faction",
    budget = 30000,
    prices = { [10] = flat(10, 10000), [20] = crashObs },
    outsideSpeed = { [10] = 500 },
    vendor = { [20] = 2500 },
    orderBook = { [10] = { vwap15 = 9800, depth20 = 40, bait = false } },
    settings = { minProfit = 1000, minMarginBp = 3000, windowDays = 14, minPoints = 5 },
})
eq(#res2.deals, 1, "walled market item blocked while below-vendor item passes in falling market")
eq(res2.deals[1].itemID, 20, "below-vendor deal passes")

-- Bait listing with a heavy depth20 wall is still blocked, and Forever browse rows with nil qty/timeLeft never fabricate bid snipes.
local res3 = S.Evaluate({
    { auctionID = 7, itemID = 10, itemName = "Bait Wall", qty = 1, buyoutTotal = 5000, timeLeft = "LONG" },
    { index = 8, itemID = 30, itemName = "Forever Browse Row", qty = nil, unitPrice = 4000, minNextBid = nil, timeLeft = nil },
}, {
    today = T,
    house = "faction",
    budget = 30000,
    prices = { [10] = flat(10, 10000), [30] = flat(10, 10000) },
    outsideSpeed = { [10] = 500, [30] = 500 },
    books = { [10] = { price = 5000, qty = 1, nextPrice = 10000 }, [30] = { price = 4000, qty = 1, nextPrice = 10000 } },
    orderBook = { [10] = { vwap15 = 9800, depth20 = 40, bait = true } },
    settings = { minProfit = 1000, minMarginBp = 3000, windowDays = 14, minPoints = 5 },
})
eq(#res3.bidSnipes, 0, "browse row with nil timeLeft/minNextBid produces no fake bid snipe")
eq(#res3.deals, 1, "bait wall blocked while real browse buyout passes")
eq(res3.deals[1].preview, true, "aggregate price is a preview only")
eq(res3.deals[1].itemID, 30, "only item 30 passes")
eq(res2.deals[1].route, "vendor", "vendor route used")

-- Small zero-risk vendor buyout snipe passes without market margin/profit thresholds.
local res3 = S.Evaluate({
    { auctionID = 7, itemID = 21, itemName = "Cheap BoE", qty = 1, buyoutTotal = 15000, timeLeft = "LONG" },
}, {
    today = T,
    house = "faction",
    prices = {},
    vendor = { [21] = 15300 },
    settings = { minProfit = 5000, minMarginBp = 2000, windowDays = 14, minPoints = 5 },
})
eq(#res3.deals, 1, "low-margin 3s vendor buyout snipe passes under strict market thresholds")
eq(res3.deals[1].route, "vendor", "snipe uses vendor route")
eq(res3.deals[1].profit, 300, "exact 3s vendor snipe profit")

-- Ending-soon bid below NPC vendor sell price qualifies as a zero-risk vendor bid snipe.
local res4 = S.Evaluate({
    { auctionID = 8, itemID = 22, itemName = "Ending Soon Axe", qty = 1, minNextBid = 10000, timeLeft = "SHORT" },
}, {
    today = T,
    house = "faction",
    prices = {},
    vendor = { [22] = 15000 },
    settings = { minProfit = 5000, minMarginBp = 2000, windowDays = 14, minPoints = 5 },
})
eq(#res4.bidSnipes, 1, "ending-soon bid below vendor price qualifies")
eq(res4.bidSnipes[1].route, "vendor", "ending-soon bid snipe tagged vendor route")
eq(res4.bidSnipes[1].profit, 5000, "exact 50s guaranteed vendor bid profit")

local stack = { { itemID = 10, qty = 2, buyoutTotal = 10000, minNextBid = 8000, timeLeft = "SHORT" } }
local ctx = { today = T, house = "faction", prices = { [10] = flat(10, 10000) }, budget = 100000,
    settings = { minProfit = 1000, minMarginBp = 2000 } }
local function counts(n, why)
    local live = S.Evaluate(stack, ctx)
    eq(#live.deals, n, why .. " buyout")
    eq(#live.bidSnipes, n, why .. " bid")
    return live
end
counts(0, "price history alone cannot justify a live resale")
ctx.books = { [10] = { price = 5000, qty = 2, nextPrice = 10000 } }
ctx.outsideSpeed = { [10] = 2000 }
counts(0, "one unit of demand cannot cover two")
ctx.outsideSpeed[10] = 4000
ctx.heldByItem = { [10] = 1 }
counts(0, "held unit consumes remaining capacity")
ctx.vendor = { [10] = 6000 }
local fallback = counts(1, "vendor can exit the full stack")
eq(fallback.deals[1].qty, 2, "never shrink a live stack")
eq(fallback.bidSnipes[1].route, "vendor", "bid fallback")
ctx.heldByItem = nil
ctx.vendor[10] = 1000
ctx.listedQty = { [10] = 8 }
local live = counts(1, "two units fit")
for _, d in ipairs({live.deals[1], live.bidSnipes[1]}) do
    eq(d.depositBurn > 0, true, "estimated relist cost")
    eq(d.marginBp, math.floor(d.profit * 10000 / (d.totalCost or d.totalBid)), "margin uses net profit")
end

ctx.books[10].nextPrice = 5050
counts(0, "next ask cannot cover targets after fees")
ctx.books = nil
counts(0, "no market exit without live depth")

H.done()
