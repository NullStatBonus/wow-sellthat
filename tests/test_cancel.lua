local H = require("tests.harness")
local ns = {}
H.load("Model/Rules.lua", ns)
H.load("Model/Cancel.lua", ns)
local C, R, eq = ns.Cancel, ns.Rules, H.eq

local T = 100
local function flat(n, c, last)
    local obs = {}
    for i = 1, n do obs[#obs + 1] = { day = T - (n - i + 1), copper = c } end
    obs[#obs + 1] = { day = T, copper = last }
    return obs
end

local owned = {
    -- Item 1: undercut (my 1000, market 950, trend 1000, vendor 100 -> small deposit 60 -> profitable cancel!)
    { auctionID = 101, itemID = 1, itemName = "Swift Herb", qty = 1, unitPrice = 1000, deposit = 50 },
    -- Item 2: not undercut (my 900, market 950) -> keep
    { auctionID = 102, itemID = 2, itemName = "Lowest Ore", qty = 1, unitPrice = 900, deposit = 50 },
    -- Item 3: crash below 85% (my 1000, market 800, trend 1000) -> keep
    { auctionID = 103, itemID = 3, itemName = "Crashed Dust", qty = 1, unitPrice = 1000, deposit = 50 },
    -- Item 4: deposit cost wipes out goal (my 1000, market 950, goal 500, lostDep 200 + repostDep 200) -> keep
    { auctionID = 104, itemID = 4, itemName = "Heavy BoE", qty = 1, unitPrice = 1000, deposit = 200 },
}

local res = C.Evaluate(owned, {
    today = T,
    house = "faction",
    prices = {
        [1] = flat(10, 1000, 950),
        [2] = flat(10, 1000, 950),
        [3] = flat(10, 1000, 800),
        [4] = flat(10, 1000, 950),
    },
    vendor = { [1] = 100, [2] = 100, [3] = 100, [4] = 350 },
    basis = { [1] = { unit = 300 }, [2] = { unit = 300 }, [3] = { unit = 300 }, [4] = { unit = 300 } },
    settings = { minProfit = 400, maxAgeDays = 1, windowDays = 14, minPoints = 5 },
})

eq(#res.cancel, 1, "only the profitable undercut is queued to cancel")
eq(res.cancel[1].itemID, 1, "item 1 queued to cancel")
eq(res.cancel[1].suggestedUnit, 949, "undercuts market by 1c")
eq(#res.keep, 3, "three auctions kept")
eq(#res.unknown, 0, "no unknown auctions")

-- Farmed item with no purchase lot (basis[id] == nil) falls back to vendor sell price as cost basis
local farmed = C.Evaluate({
    { auctionID = 105, itemID = 5, itemName = "Farmed Herb", qty = 1, unitPrice = 1000, deposit = 50 },
}, {
    today = T, house = "faction",
    prices = { [5] = flat(10, 1000, 950) },
    vendor = { [5] = 100 },
    basis = {},
    settings = { minProfit = 400, maxAgeDays = 1, windowDays = 14, minPoints = 5 },
})
eq(#farmed.cancel, 1, "farmed item uses vendor sell price fallback when basis[id] is nil")

H.done()
