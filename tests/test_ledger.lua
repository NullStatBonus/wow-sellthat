package.path = "tests/?.lua;" .. package.path
local H = require("harness")
local eq = H.eq
local ns = { L = setmetatable({}, { __index = function(_, k) return k end }) }
H.load("Model/Rules.lua", ns)
H.load("Model/Ledger.lua", ns)

local L = ns.Ledger.New({})
-- A flip loop: buy at 100 each (x2), post for 1000, sell: realized = 1000 - 50 - 200.
local id = L:Post({ itemID = 1, itemName = "Silk", qty = 2, buyout = 1000, basisUnit = 100, deposit = 30, house = "faction", time = 1, flip = true })
eq(L:Summary().flip.open, 1, "flip posting open")
eq(L:Sale({ mailKey = "a", itemName = "Silk", bid = 1000, buyout = 1000, consignment = 50, qty = 2, time = 2 }), id, "matched")
local s = L:Summary()
eq(s.flip.matched, 1, "flip matched")
eq(s.flip.projected, 750, "flip projected 1000-50-200")
eq(s.flip.realized, 750, "flip realized")
-- A non-flip posting never enters the flip part.
L:Post({ itemID = 2, itemName = "Wool", qty = 1, buyout = 500, basisUnit = 10, deposit = 5, house = "faction", time = 3 })
L:Sale({ mailKey = "b", itemName = "Wool", bid = 500, buyout = 500, consignment = 25, time = 4 })
s = L:Summary()
eq(s.matched, 2, "two matched")
eq(s.flip.matched, 1, "flip part unchanged")
-- Quantity mismatch is not a match.
L:Post({ itemID = 3, itemName = "Cloth", qty = 5, buyout = 900, basisUnit = 1, deposit = 5, house = "faction", time = 5 })
eq(L:Sale({ mailKey = "c", itemName = "Cloth", bid = 900, buyout = 900, consignment = 45, qty = 4, time = 6 }), nil, "qty differs")
eq(L:Summary().unmatched.count, 1, "shown apart")
-- Unknown basis and unknown deposit are left out of the totals, never counted as 0.
local n = L:Post({ itemID = 4, itemName = "Odd", qty = 1, buyout = 900, basisUnit = nil, deposit = nil, house = nil, time = 7 })
eq(L:Sale({ mailKey = "d", itemName = "Odd", bid = 900, buyout = 900, consignment = 135, time = 8 }), n, "matched without basis")
local m = L:Post({ itemID = 5, itemName = "Odd2", qty = 1, buyout = 900, basisUnit = 5, deposit = nil, time = 9 })
L:Expire(m)
s = L:Summary()
eq(s.noNumber, 2, "no basis and no deposit are counted apart")
eq(s.matched, 2, "totals only over complete postings")
eq(#L:Recent(2), 2, "recent")
-- Expiring a sold posting changes nothing.
L:Expire(id)
eq(L:Summary().flip.realized, 750, "sold posting stays sold")
-- Bid-only posting.
local o = L:Post({ itemID = 6, itemName = "Bid", qty = 1, bid = 400, basisUnit = 0, deposit = 1, house = "faction", time = 10 })
eq(L:Sale({ mailKey = "e", itemName = "Bid", bid = 400, consignment = 20, time = 11 }), o, "bid-only posting matched on the bid")

-- p12: owner and finish day. The finance view filters finished postings by character and finish date.
local DAY = 86400
local F2 = ns.Ledger.New({})
local a = F2:Post({ itemID = 1, itemName = "Silk", qty = 1, buyout = 1000, basisUnit = 100, deposit = 10, house = "faction", time = 5 * DAY, flip = true, owner = "A-R" })
local b = F2:Post({ itemID = 1, itemName = "Silk", qty = 1, buyout = 1000, basisUnit = 100, deposit = 10, house = "faction", time = 5 * DAY, owner = "B-R" })
F2:Post({ itemID = 2, itemName = "Wool", qty = 1, buyout = 500, basisUnit = 10, deposit = 5, house = "faction", time = 5 * DAY, owner = "A-R" })
eq(F2:Sale({ mailKey = "1", itemName = "Silk", bid = 1000, buyout = 1000, consignment = 50, qty = 1, time = 6 * DAY, owner = "B-R" }), b, "an invoice matches its own character's posting")
eq(F2:Sale({ mailKey = "2", itemName = "Silk", bid = 1000, buyout = 1000, consignment = 50, qty = 1, time = 8 * DAY, owner = "A-R" }), a, "and the other's")
F2:Sale({ mailKey = "3", itemName = "Iron", bid = 300, consignment = 15, time = 8 * DAY, owner = "A-R" })
local onlyA = F2:Summary({ owners = { ["A-R"] = true }, from = 7, to = 9 })
eq(onlyA.matched, 1, "A finished one posting on day 8")
eq(onlyA.flip.matched, 1, "it was a flip")
eq(onlyA.open, 1, "A's open posting is counted whatever the dates (Open now)")
eq(onlyA.unmatched.count, 1, "A's unmatched sale on day 8")
eq(onlyA.unmatched.net, 285, "its exact net")
local early = F2:Summary({ owners = { ["A-R"] = true }, from = 1, to = 7 })
eq(early.matched, 0, "nothing of A finished before day 8")
eq(early.unmatched.count, 0, "no unmatched sale before day 8")
local all = F2:Summary()
eq(all.matched, 2, "unfiltered: both")
eq(all.unmatched.count, 1, "unfiltered unmatched")
-- A record from before p12 (no owner) cannot be placed: left out of a filtered total and counted as limited.
local old = ns.Ledger.New({ postings = { { id = 1, itemName = "X", qty = 1, buyout = 10, status = "sold", projected = 5, realized = 5 } }, nextId = 2 })
local f = old:Summary({ owners = { ["A-R"] = true } })
eq(f.limited, 1, "limited record counted apart")
eq(f.matched, 0, "never in a filtered total")
eq(old:Summary().matched, 1, "still in the all-time total")
F2:Prune(8 + 400)
eq(#F2.s.unmatchedDays, 0, "dated unmatched entries are pruned after a year")
eq(F2:Summary().unmatched.count, 1, "the all-time count stays")
-- Own sales speed (SpeedIndex): sold units and ended auctions per item in the last 14 days, any character.
do
    local SL = ns.Ledger.New({})
    local function done(item, qty, sold, day, owner)
        local pid = SL:Post({ itemID = item, itemName = "I" .. item .. qty .. day, qty = qty, buyout = 100 + day, basisUnit = 1, deposit = 5, house = "faction", time = 1, owner = owner })
        if sold then SL:Sale({ itemName = "I" .. item .. qty .. day, bid = 100 + day, buyout = 100 + day, consignment = 5, qty = qty, time = day * 86400 + 5, owner = owner })
        else SL:Expire(pid, day * 86400 + 5) end
    end
    done(7, 3, true, 100, "A-R"); done(7, 2, true, 95, "B-R"); done(7, 5, false, 86, "A-R") -- day 86 is outside [87, 100]
    done(7, 1, false, 88, "A-R"); done(8, 4, false, 99)
    SL:Post({ itemID = 9, itemName = "Open", qty = 1, buyout = 50, basisUnit = 1, deposit = 5, house = "faction", time = 1 }) -- still open
    local ix = SL:SpeedIndex(100)
    eq(ix[7].sold, 5, "units sold in the window, any character"); eq(ix[7].ended, 3, "sold and expired auctions in the window")
    eq(ix[8].sold, 0, "an item that only expired sold 0 units"); eq(ix[8].ended, 1, "and one auction ended")
    eq(ix[9], nil, "an open posting is not data"); eq(ix[10], nil, "an unknown item has no data, never 0")
    eq(SL:SpeedIndex(102)[7].ended, 2, "the window moves with the day")
    eq(next(SL:SpeedIndex(nil)), nil, "an unknown day gives no data")
end

-- Bid-won sale on an auction that was posted with both bid and buyout still matches.
do
    local BL = ns.Ledger.New({})
    local pid = BL:Post({ itemID = 42, itemName = "BidWin", qty = 1, bid = 8000, buyout = 10000, basisUnit = 1000, deposit = 50, house = "faction", time = 10 })
    local mid = BL:Sale({ itemName = "BidWin", qty = 1, bid = 8000, buyout = 0, consignment = 400, time = 20 })
    eq(mid, pid, "bid-won sale matches buyout-posted auction by bid price")
    eq(BL:Find(pid).status, "sold", "posting marked sold")
end

-- ItemStats: per-item posting counts, summed realized copper, and average sale time in hours.
do
    local IL = ns.Ledger.New({})
    local p1 = IL:Post({ itemID = 2589, itemName = "Linen Cloth", qty = 20, buyout = 2000, basisUnit = 10, deposit = 50, depositSource = "client", house = "faction", time = 1000 })
    IL:Sale({ itemName = "Linen Cloth", qty = 20, bid = 2000, buyout = 2000, consignment = 100, time = 1000 + 6 * 3600 })
    local p2 = IL:Post({ itemID = 2589, itemName = "Linen Cloth", qty = 10, buyout = 1000, basisUnit = 10, deposit = 40, depositSource = "client", house = "faction", time = 2000 })
    IL:Expire(p2, 2000 + 24 * 3600)
    local st = IL:ItemStats(2589)
    eq(st ~= nil, true, "item stats present for posted item")
    eq(st.posts, 2, "two postings")
    eq(st.sold, 1, "one sold")
    eq(st.expired, 1, "one expired")
    eq(st.avgSaleHours, 6, "average sale duration in hours")
    eq(st.medianPostToSaleHours, 6, "median post-to-sale duration in hours")
    eq(st.medianHoldHours, nil, "acquisition hold time nil when acquiredTime not recorded")
    eq(st.complete, true, "all closed postings measured")
    eq(st.winRateBp, 5000, "win rate 50%")
    eq(st.depositBurn, 40, "expired deposit burn tracked")
    eq(st.realized, 1700 - 40, "realized sums sold profit and expired deposit loss")
    eq(IL:ItemStats(99999), nil, "unposted item returns nil")
end

-- ItemPerformance (ST-010 + Codex P2 fixes): acquisition hold time, no double-counted relist basis,
-- unmeasured expiry completeness, and SpeedIndex soldPosts vs sold units.
do
    local PL = ns.Ledger.New({})
    -- Fast winner: acquired at 100000, posted at 100000, sold 4h later -> holdDays = 1 -> RoC/day = 9000 bp.
    PL:Post({ itemID = 10, itemName = "Swift Herb", qty = 1, buyout = 2000, basisUnit = 1000, acquiredTime = 100000,
        deposit = 50, depositSource = "client", house = "faction", time = 100000, owner = "A" })
    PL:Sale({ itemName = "Swift Herb", qty = 1, bid = 2000, buyout = 2000, consignment = 100, time = 100000 + 4 * 3600, owner = "A" })
    -- Relisted item: acquired at 100000 for 1000c, expired once (50c deposit loss), relisted at day 14 and sold 4h later.
    -- Basis must be counted ONCE (1000c, not 2000c), deposit burn 50c, hold time = 14d + 4h (15 holdDays), NOT 4h!
    local exp1 = PL:Post({ itemID = 20, itemName = "Relisted BoE", qty = 1, buyout = 2000, basisUnit = 1000, acquiredTime = 100000,
        deposit = 50, depositSource = "client", house = "faction", time = 100000, owner = "A" })
    PL:Expire(exp1, 100000 + 86400)
    PL:Post({ itemID = 20, itemName = "Relisted BoE", qty = 1, buyout = 2000, basisUnit = 1000, acquiredTime = 100000,
        deposit = 50, depositSource = "client", house = "faction", time = 100000 + 14 * 86400, owner = "A" })
    PL:Sale({ itemName = "Relisted BoE", qty = 1, bid = 2000, buyout = 2000, consignment = 100, time = 100000 + 14 * 86400 + 4 * 3600, owner = "A" })
    -- Capital trap: item 30 expired twice, burning 400 deposit each time.
    local e1 = PL:Post({ itemID = 30, itemName = "Deposit Trap", qty = 1, buyout = 5000, basisUnit = 2000,
        deposit = 400, depositSource = "client", house = "faction", time = 100000, owner = "A" })
    PL:Expire(e1, 100000 + 86400)
    local e2 = PL:Post({ itemID = 30, itemName = "Deposit Trap", qty = 1, buyout = 5000, basisUnit = 2000,
        deposit = 400, depositSource = "client", house = "faction", time = 200000, owner = "A" })
    PL:Expire(e2, 200000 + 86400)
    -- Incomplete item: one profitable sale + one expiry with estimated (unmeasured) deposit -> must NOT rank as winner or report 0 burn!
    PL:Post({ itemID = 40, itemName = "Unmeasured Exp", qty = 1, buyout = 2000, basisUnit = 1000, acquiredTime = 100000,
        deposit = 50, depositSource = "client", house = "faction", time = 100000, owner = "A" })
    PL:Sale({ itemName = "Unmeasured Exp", qty = 1, bid = 2000, buyout = 2000, consignment = 100, time = 100000 + 3600, owner = "A" })
    local eu = PL:Post({ itemID = 40, itemName = "Unmeasured Exp", qty = 1, buyout = 2000, basisUnit = 1000,
        deposit = 50, depositSource = "estimate", house = "faction", time = 100000, owner = "A" })
    PL:Expire(eu, 100000 + 86400)

    local perf = PL:ItemPerformance({ owners = { A = true } })
    eq(#perf.items, 4, "four items in performance summary")
    eq(#perf.winners, 2, "only complete profitable items rank as winners (item 40 excluded)")
    eq(#perf.traps, 1, "one complete capital trap")
    eq(perf.winners[1].itemID, 10, "Swift Herb ranks first")
    eq(perf.winners[1].rocPerDayBp, 9000, "swift herb RoC/day is 9000 bp")
    eq(perf.winners[2].itemID, 20, "Relisted BoE ranks second")
    eq(perf.winners[2].basisTotal, 1000, "relist basis counted once (1000, not 2000)")
    eq(perf.winners[2].depositBurn, 50, "expiry deposit burn tracked separately")
    eq(perf.winners[2].roiBp, 8095, "ROI = floor(850 * 10000 / 1050) = 8095 bp")
    eq(perf.winners[2].medianPostToSaleHours, 4, "post-to-sale duration is 4h")
    eq(perf.winners[2].medianHoldHours, 14 * 24 + 4, "capital hold duration measured from acquisition (340h)")
    eq(perf.winners[2].rocPerDayBp, 539, "RoC/day uses 15 hold days: floor(8095 / 15) = 539 bp")
    -- Check incomplete item 40
    local it40
    for _, r in ipairs(perf.items) do if r.itemID == 40 then it40 = r end end
    eq(it40.complete, false, "item 40 marked incomplete")
    eq(it40.depositBurn, nil, "unmeasured expiry leaves depositBurn nil, never 0")
    eq(it40.realized, nil, "incomplete realized left nil")
    eq(it40.realizedKnown, 900, "known realized subtotal preserved separately")
    -- SpeedIndex tracks soldPosts separately from sold units.
    local si = PL:SpeedIndex(ns.Rules.Day(100000 + 14 * 86400 + 4 * 3600))
    eq(si[20].sold, 1, "item 20 sold 1 unit")
    eq(si[20].soldPosts, 1, "item 20 sold 1 posting")
    eq(si[20].ended, 2, "item 20 had 2 ended postings")
end

-- Realized AH-to-Vendor flip profit (Ledger:VendorSale): exact profit, Summary.vendorFlip, SpeedIndex exclusion, Prune rollup.
do
    local vsStore = {}
    local VL = ns.Ledger.New(vsStore)
    local t1 = 100 * 86400 + 3600
    local id = VL:VendorSale({
        itemID = 9001,
        itemName = "Cheap BoE Axe",
        qty = 2,
        basisUnit = 15000,
        vendorUnit = 15400,
        time = t1,
        acquiredTime = t1 - 600,
        owner = "BankAlt",
    })
    eq(id ~= nil, true, "VendorSale recorded")
    local sum = VL:Summary({ owners = { BankAlt = true } })
    eq(sum.flip.matched, 1, "vendor flip counted in matched flips")
    eq(sum.flip.realized, 800, "exact 8s realized profit (2 * (15400 - 15000))")
    eq(sum.vendorFlip.count, 1, "vendorFlip count is 1")
    eq(sum.vendorFlip.realized, 800, "vendorFlip realized is 800c")
    eq(vsStore.receipts.matched, 0, "merchant sale does not alter mail invoice receipt count")
    local si = VL:SpeedIndex(ns.Rules.Day(t1))
    eq(si[9001], nil, "merchant vendor sale excluded from AH SpeedIndex")
    -- Prune folds old vendor flip into closed while keeping vendorFlip summary totals intact.
    VL:Prune(ns.Rules.Day(t1) + ns.Ledger.DETAIL_DAYS + 5)
    local sumAfter = VL:Summary({ owners = { BankAlt = true } })
    eq(sumAfter.vendorFlip.count, 1, "pruned closed rollup keeps vendorFlip count")
    eq(sumAfter.vendorFlip.realized, 800, "pruned closed rollup keeps vendorFlip realized")

    -- Regression: Audit passes with 0 failures on Ledger:VendorSale postings (before and after Prune).
    local aNs = {
        L = setmetatable({}, { __index = function(_, k) return k end }),
        Rules = ns.Rules,
        Ledger = ns.Ledger,
    }
    H.load("Model/Audit.lua", aNs)
    local aStore = {}
    local AL = ns.Ledger.New(aStore)
    AL:VendorSale({ itemID = 9002, itemName = "Vendor Axe", qty = 2, basisUnit = 15000, vendorUnit = 15400, time = t1, owner = "BankAlt" })
    local job1 = aNs.Audit.Start({ ledger = aStore, money = {}, prices = {} })
    while not aNs.Audit.Step(job1, 100) do end
    eq(#job1.problems, 0, "Audit passes with 0 problems on active VendorSale posting")
    AL:Prune(ns.Rules.Day(t1) + ns.Ledger.DETAIL_DAYS + 5)
    local job2 = aNs.Audit.Start({ ledger = aStore, money = {}, prices = {} })
    while not aNs.Audit.Step(job2, 100) do end
    eq(#job2.problems, 0, "Audit passes with 0 problems after pruning VendorSale posting")
end

do
    local ledger = ns.Ledger.New({})
    for i = 1, 3 do
        ledger:Post({ itemID = 99, itemName = "Cloth", qty = 1, buyout = 1100, basisUnit = 1000,
            acquiredTime = 0, time = 20, flip = true, house = "faction" })
        ledger:Sale({ mailKey = "cloth" .. i, itemName = "Cloth", bid = 1100, buyout = 1100,
            consignment = 50, qty = 1, time = 2 * 86400 })
        eq(ledger:ResaleRates()[99], i == 3 and 250 or nil, "learn only after three timed resales")
    end
    ledger:VendorSale({ itemID = 99, qty = 10, vendorUnit = 9000, basisUnit = 10, time = 3 * 86400 })
    eq(ledger:ResaleRates()[99], 250, "vendor sales cannot inflate resale rank")
end

do
    local ledger = ns.Ledger.New({})
    local opts = {greySales=3,greySaleDays=2,greyWindow=14,greyAdvantage=500}
    local function demand() return ledger:GreyDemand(7073,6,100,"here","me",opts) end
    local function receipt(day,cut,market,owner)
        local id = ledger:Post({itemID=7073,itemName="Fang",qty=2,buyout=1100,market=market,owner=owner})
        eq(ledger:Sale({itemName="Fang",qty=2,bid=1100,buyout=1100,consignment=cut,time=day*86400,owner=owner}),id)
    end
    receipt(100,88,"here","alt")
    local posts = ledger.s.postings
    posts[2] = posts[1]
    receipt(87,88,nil,"me")
    receipt(87,89,"here","me")
    receipt(99,88,"away","me")
    receipt(99,88,nil,"alt")
    receipt(86,88,"here","me")
    receipt(101,88,"here","me")
    eq(demand(),false,"exclude duplicates, units, low net, other markets, expired and future receipts")
    receipt(100,88,"here","me")
    eq(demand(),true,"exact threshold across two days")
    opts.greyWindow=13
    receipt(100,88,"here","me")
    eq(demand(),false,"three sales in one day")
    opts.greySaleDays=1
    eq(demand(),true,"adjustable days")
    opts.greyAdvantage=501
    eq(demand(),false,"minimum applies to every unit")
    opts.greyAdvantage=nil
    eq(demand(),nil,"invalid settings")
end

H.done()
