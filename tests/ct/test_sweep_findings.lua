-- Sweep findings in the fake client: one scan is one price day, the scan stamp needs a real rise in fresh prices,
-- a read of an unchanged price writes nothing, the risk score exists, flipQty is a plan quantity only, and a fixed
-- budget never exceeds the gold carried.
local ct = ...
local H = require("helpers")

local ID = 4306

local function setup(ctx, ids, opts)
    ctx.fire("PLAYER_LOGIN")
    ctx.character({ money = (opts and opts.money) or 100000000 })
    local s = ctx.ns.db.settings
    s.house, s.scanMin, s.flipQty, s.minPoints, s.minProfit, s.minMarginBp, s.budgetBp = "faction", 1, 1, 3, 100, 0, 10000
    local prices, ages, universe = {}, {}, {}
    for _, id in ipairs(ids) do prices[id] = 5000; ages[id] = 0; universe[#universe + 1] = id end
    local au = H.fixture({ prices = prices, ages = ages, universe = universe, dbUpdate = true })
    ctx.ns.Integrations.Start()
    return au, prices, ages
end

local function clock(ctx, t)
    local now = { t = t }
    ctx.ns.Core.Now = function() return now.t end
    return now
end

local function days(ctx, id) return #ctx.ns.Prices.Decode(ctx.ns.db.prices[id]) end

ct.test("one scan read on two days of the clock stays one price day", function(ctx)
    local au, prices, ages = setup(ctx, { ID })
    local now = clock(ctx, 20000 * 86400 + 3600) -- UTC day 20000
    ctx.ns.Core.Sweep(); H.settle(ctx, ctx.ns)
    ctx.eq(days(ctx, ID), 1, "the first read is one price day")
    -- Auctionator counts from local midnight: the same scan, a day older there, is not a new price day
    ages[ID] = 1
    ctx.ns.Core.Sweep(); H.settle(ctx, ctx.ns)
    ctx.eq(days(ctx, ID), 1, "the same price one day older adds no price day")
    -- UTC rolls over before the local day: the age stays 0, the day of the clock moves
    ages[ID] = 0
    ctx.ns.Core.Sweep(); H.settle(ctx, ctx.ns)
    now.t = now.t + 86400
    ctx.ns.Core.Sweep(); H.settle(ctx, ctx.ns)
    ctx.eq(days(ctx, ID), 1, "an unchanged read on the next UTC day adds no price day")
    -- a changed price is a new read
    prices[ID] = 5200
    ctx.ns.Core.Sweep(); H.settle(ctx, ctx.ns)
    ctx.eq(days(ctx, ID), 2, "a new price is a new price day")
end)

ct.test("a price equal to the newest stored cell is not written again", function(ctx)
    setup(ctx, { ID })
    local ns = ctx.ns
    ns.Core.Sweep(); H.settle(ctx, ns)
    local adds, add = 0, ns.Prices.Add
    ns.Prices.Add = function(...) adds = adds + 1; return add(...) end
    ns.Core.Observe(ID, ns.Core.Today(), 5000)
    ctx.eq(adds, 0, "the same day and price rewrites nothing")
    ns.Core.Observe(ID, ns.Core.Today(), 5001)
    ctx.eq(adds, 1, "a new price is written")
end)

ct.test("a scan that finishes during a sweep starts it again with the new price", function(ctx)
    local ids = {}
    for id = 9000001, 9000900 do ids[#ids + 1] = id end -- three chunks of at most 400
    local au, prices = setup(ctx, ids)
    local ns, C = ctx.ns, ctx.ns.Core
    H.history(ctx, ids, 10000, 10)
    -- priced[pass][id]: how often a pass priced the item. A pass ends in EndSweep.
    local ended, priced, first = 0, {}, nil
    local flipRows, endSweep = C.FlipRows, C.EndSweep
    C.FlipRows = function(list, ...)
        if C.sweeping then
            local pass = priced[ended + 1] or {}
            priced[ended + 1] = pass
            for _, id in ipairs(list) do pass[id] = (pass[id] or 0) + 1; first = first or id end
        end
        return flipRows(list, ...)
    end
    C.EndSweep = function(...) ended = ended + 1; return endSweep(...) end
    local calls = {}
    local function done(name) return function() calls[#calls + 1] = name .. " after pass " .. ended .. (C.sweeping and ", busy" or "") end end

    C.Sweep("command", done("first"))
    ctx.eq(C.sweeping, true, "the first pass yields after one chunk")
    for _ = 1, 20 do if first then break end ctx.advance(0.02) end
    ctx.ok(first ~= nil and ended == 0 and C.sweeping, "an item is already priced")
    prices[first] = 4000
    au.scanDone()
    au.scanDone()
    C.Sweep("command", done("second"))
    ctx.eq(ended, 0, "no old pass ended")
    H.settle(ctx, ns)

    ctx.eq(ended, 2, "the new pass, then the one the command asked for")
    ctx.eq(C.sweeping, false, "finished")
    for _, id in ipairs(ids) do if not priced[1][id] then ctx.ok(false, "not priced: " .. id) end end
    ctx.same(calls, { "first after pass 2", "second after pass 2" }, "each completion once, at the end")
    local stored = ns.Prices.Decode(ns.db.prices[first])
    ctx.eq(stored[#stored].copper, 4000, "the new price is stored")
    local row
    for _, f in ipairs(C.flips) do if f.itemID == first then row = f end end
    ctx.eq(row and row.buyUnit, 4000, "the flip row has the new price")
end)

ct.test("a database update with no new scan does not stamp a full scan", function(ctx)
    local ids = { 3001, 3002, 3003, 3004, 3005 }
    local au, prices, ages = setup(ctx, ids)
    local ns = ctx.ns
    ns.db.settings.scanMin = 3
    local now = clock(ctx, 20000 * 86400 + 3600)
    au.scanDone(); H.settle(ctx, ns)
    local first = ns.db.scan.time
    ctx.ok(first ~= nil, "the first scan is stamped with its time")
    ctx.eq(ns.db.scan.fresh, 5, "with the fresh count it saw")
    -- one posted item changes Auctionator's database: no new full scan
    now.t = now.t + 3600
    prices[3001] = 5100
    au.scanDone(); H.settle(ctx, ns)
    ctx.eq(ns.db.scan.time, first, "one changed price is not a full scan")
    -- opening the auction house after the clock's day changed: the same scan, no stamp for the new day
    now.t = now.t + 86400
    ns.Core.Sweep("ahopen"); H.settle(ctx, ns)
    ctx.eq(ns.db.scan.day, 20000, "the AH open stamps no day without a scan")
    ctx.eq(ns.db.scan.time, first, "and no time")
end)

ct.test("the risk score exists for qualifying rows and the vendor price is the sell price, never the merchant price", function(ctx)
    setup(ctx, {})
    local ns = ctx.ns
    H.history(ctx, { 2001, 2002 }, 10000, 10)
    ns.OutsideData.Speed = function() return 5000 end
    local au = H.market(ctx, { [2001] = 5000, [2002] = 5000 }, { vendor = function(id) return id == 2001 and 40 or nil end, merchantBuy = 900000 })
    ns.Core.Sweep(); H.settle(ctx, ns)
    local a, b
    for _, r in ipairs(ns.Core.flips) do if r.itemID == 2001 then a = r elseif r.itemID == 2002 then b = r end end
    ctx.ok(a and a.riskBp ~= nil, "a cached vendor price gives a deposit and a score")
    ctx.eq(a.vendorUnit, 40, "the sell price from the item info")
    ctx.eq(b.riskBp, nil, "an item the client has not cached stays unscored, never 0")
    ctx.eq(au.reads.vendor, 0, "Auctionator's merchant price is never read")
    ctx.ok(ns.Core.riskOrder[1].itemID == 2001, "the scored row ranks first")
end)

ct.test("flipQty is a plan quantity: a row qualifies on one unit", function(ctx)
    setup(ctx, {})
    local ns = ctx.ns
    local s = ns.db.settings
    s.flipQty, s.minProfit = 3, 10000 -- one unit earns about 45s; three units would earn 1g 35s
    H.history(ctx, { 2001 }, 10000, 10)
    H.market(ctx, { [2001] = 5000 })
    ns.Core.Sweep(); H.settle(ctx, ns)
    ctx.eq(#ns.Core.flips, 0, "no depth is assumed: one unit does not reach the goal")
    ctx.eq(#ns.plan.picks, 0, "nothing is planned")
    s.minProfit = 4000
    ns.Core.Sweep(); H.settle(ctx, ns)
    ctx.eq(ns.Core.flips[1].qty, 1, "the row is one unit")
    ctx.eq(ns.Core.flips[1].unverifiedDemand, true, "unverified demand is flagged")
    ctx.eq(#ns.plan.picks, 0, "unverified demand is excluded by default")
    ctx.slash("/st")
    local v = ns.View.report
    ctx.ok(v.today.spec:IsVisible(), "speculation is discoverable on Today")
    H.click(ctx,v.today.spec)
    ctx.eq(v.page, "buy", "opens resale page")
    ctx.eq(v.buyMode, "speculative", "explicit opt-in")
    ctx.eq(ns.specPlan.budget, 10000000, "speculative budget capped at 10%")
    ctx.eq(ns.specPlan.picks[1].qty, 1, "unverified demand caps plan quantity to 1 unit")
    ctx.eq(ns.specPlan.picks[1].profit, ns.Core.flips[1].profit, "its profit is for the capped quantity")
    ctx.eq(#ns.plan.picks, 0, "automatic list stays separate")
    v:ClearFilters()
    ctx.eq(ns.specPlan, nil, "clear returns to recommended trades")
end)

ct.test("a fixed budget never exceeds the gold carried and the plan says so", function(ctx)
    setup(ctx, {}, { money = 15000 })
    local ns = ctx.ns
    H.history(ctx, { 2001 }, 10000, 10)
    H.market(ctx, { [2001] = 5000 })
    ns.db.settings.budgetCopper = 200000
    ns.Core.Sweep(); H.settle(ctx, ns)
    ctx.eq(ns.plan.budget, 15000, "the purse is below the fixed budget")
    ctx.eq(ns.plan.budgetNote, "purse", "and the plan says so")
    ctx.ok(ns.plan.spent <= 15000, "never spends more than the purse")
    ctx.mock("GetMoney", { returns = { "x" } })
    ns.Core.Plan()
    ctx.eq(ns.plan.budget, 200000, "unknown gold: the fixed amount stands")
    ctx.eq(ns.plan.budgetNote, "unknown", "and the plan says the gold is unknown")
end)

ct.test("scan summary reports records checked, priced today, and opportunities found", function(ctx)
    local _, _, ages = setup(ctx, {})
    local ns = ctx.ns
    local got
    ns.Core.Sweep("command", function(_, stats) got = stats end); H.settle(ctx, ns)
    ctx.eq(got.scanned, 0, "empty universe scans 0 records")
    ctx.eq(ns.Core.ScanSummary(got), "Scanned 0 records. Run a full scan in Auctionator.", "empty summary")

    local _, prices2, ages2 = setup(ctx, { 4001, 4002 })
    ages2[4001], ages2[4002] = 2, 3
    ns.Core.Sweep("command", function(_, stats) got = stats end); H.settle(ctx, ns)
    ctx.eq(got.scanned, 2, "stale records are still counted as scanned")
    ctx.eq(got.fresh, 0, "none priced today")
    ctx.eq(ns.Core.ScanSummary(got), "Scanned 2 records (0 today). Run a full scan in Auctionator.", "stale summary")

    H.history(ctx, { 4001 }, 10000, 10)
    prices2[4001], ages2[4001] = 5000, 0
    ns.Core.Sweep("command", function(_, stats) got = stats end); H.settle(ctx, ns)
    ctx.eq(got.scanned, 2, "both records scanned")
    ctx.eq(got.fresh, 1, "one priced today")
    ctx.eq(got.flips, 1, "one qualifying flip found")
    ctx.eq(ns.Core.ScanSummary(got), "Scanned 2 records (1 today, 1 found).", "fresh summary")

    prices2[4002], ages2[4002] = 5000, 0 -- 4002 has only 1 price day -> waiting on price days
    ns.Core.Sweep("command", function(_, stats) got = stats end); H.settle(ctx, ns)
    ctx.eq(got.waiting, 1, "item with fewer than minPoints days is counted as waiting")
    ctx.eq(ns.Core.ScanSummary(got), "Scanned 2 records (2 today, 1 found, 1 waiting on price days).", "summary shows waiting count")
end)

ct.test("outside fresh price is not shadowed by an older Auctionator price", function(ctx)
    local _, prices, ages = setup(ctx, { 4501 })
    local ns = ctx.ns
    local now = clock(ctx, 20796 * 86400 + 3600) -- UTC day 20796
    prices[4501], ages[4501] = 10000, 2 -- Auctionator has a 2-day-old price
    ns.OutsideData.Attach({
        schema = 1,
        generatedAt = now.t - 60,
        market = { label = "Test" },
        sources = { { code = "u", credit = "Data by Example", items = 1 } },
        items = {
            -- 0x5133=20787..20795 (9 days at 10000=0x2710), 20796 (5000=0x1388)
            [4501] = { p = "5133:2710,2710,2710,2710,2710,2710,2710,2710,2710,1388", s = "u", q = 5 }, -- a listed count, which Buy needs
        },
    })
    ns.Integrations.Start()
    local got
    ns.Core.Sweep("command", function(_, stats) got = stats end); H.settle(ctx, ns)
    ctx.eq(got.fresh, 1, "outside fresh price counts as priced today despite older Auctionator price")
    ctx.eq(got.flips, 1, "qualifying flip is found from outside fresh price")
end)

ct.test("vendor payout covers two invoices even when only one was planned", { state = { money = 100000 } }, function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns, id = ctx.ns, 9260
    local C, A = ns.Core, ns.Adapter
    local bags = { { itemID = id, qty = 7 } }
    A.BagStacks = function() return bags, true end
    C.VendorSellPrice = function(itemID) if itemID == id then return 400 end end
    C.RememberPick({ itemID = id, qty = 3, route = "vendor", buyUnit = 208, sellUnit = 400, profit = 576 })
    C.RecordPurchase(id, 3, 624, "invoice", C.Now())
    C.RecordPurchase(id, 4, 832, "invoice", C.Now())
    ctx.eq(ns.Flips.VendorFlipQty(ns.db.lots, id, A.CharKey()), 3, "only planned units enter the sell queue")
    ctx.fire("MERCHANT_SHOW")
    bags = {}
    ctx.character({ money = A.Money() + 2800 })
    ctx.fire("BAG_UPDATE_DELAYED")
    ctx.fire("BAG_UPDATE_DELAYED")
    local qty, profit = 0, 0
    for _, p in ipairs(ns.db.ledger.postings) do
        qty, profit = qty + p.qty, profit + p.realized
    end
    ctx.eq(qty, 7, "both invoice quantities sold once")
    ctx.eq(profit, 1344, "both costs deducted")
    local results = ns.Trades.Results(ns.db.trades, ns.db.ledger.postings, ns.db.lots, { [A.CharKey()] = true }, 0, C.Today())
    ctx.eq(results.rows.vendor.net, 576, "only the planned purchase earns strategy credit")
    ctx.eq(results.rows.vendor.held, 0, "no vendor inventory left")
end)

ct.test("vendor payout must match the bag change", { state = { money = 100000 } }, function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns, id = ctx.ns, 9260
    local C, A = ns.Core, ns.Adapter
    local bags = { { itemID = id, qty = 3 } }
    A.BagStacks = function() return bags, true end
    C.VendorSellPrice = function() return 400 end
    C.RememberPick({ itemID = id, qty = 3, route = "vendor", buyUnit = 208, sellUnit = 400, profit = 576 })
    C.RecordPurchase(id, 3, 624, "invoice", C.Now())
    ctx.fire("MERCHANT_SHOW")
    bags = {}
    ctx.character({ money = A.Money() + 100 })
    ctx.fire("BAG_UPDATE_DELAYED")
    ctx.eq(#ns.db.ledger.postings, 0, "unrelated income cannot prove a vendor sale")
    local r = C.TradeResults({ [A.CharKey()] = true }, 0, C.Today())
    ctx.eq(r.rows.vendor.missing, 3, "unexplained drop visible")
    ctx.eq(r.rows.vendor.net, nil, "no claim of profit")
end)

ct.test("availability follows the selected plan and preserves manual searches", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns = ctx.ns
    local C, A = ns.Core, ns.Adapter
    ns.state.atAH, C.planDirty = true, false
    ns.plan = { picks = { { itemID = 10, buyUnit = 123 }, { itemID = 11, buyUnit = 500 } } }
    ns.specPlan = { picks = { { itemID = 12, buyUnit = 200 } } }
    ns.vendorPlan = { picks = { { itemID = 13, buyUnit = 25 } } }
    local pending, checked = {}, {}
    A.Has = function() return true end
    A.CanLiveCheck = function() return true end
    A.After = function(_, fn) pending[#pending+1] = fn; return true end
    A.CheckItemLive = function(id) checked[#checked+1] = id; return true end
    C.NoteSearch(99, 100)
    C.VerifyAvailability("buy")
    table.remove(pending, 1)()
    ctx.eq(#checked, 0, "the player's own search goes first")
    C.lastSearched.at = C.lastSearched.at - 3
    table.remove(pending, 1)()
    ns.state.buyMode = "speculative"
    C.VerifyAvailability("buy")
    while #pending > 0 do table.remove(pending, 1)() end
    C.VerifyAvailability("vendor")
    table.remove(pending, 1)()
    ctx.eq(table.concat(checked, ","), "10,12,13", "switching stops old checks and includes small vendor deals")
    ctx.eq(C.lastSearched.itemID, 99, "manual Find stays active")
    ctx.eq(C.VerifyAvailability("vendor"), false, "same quote checked once per visit")
end)

ct.test("vendor stock limits profit to the lowest price tier", function(ctx)
    setup(ctx, {})
    local ns, id = ctx.ns, 9260
    ns.db.settings.flipQty = 10
    ns.db.vendorSell[id] = 400
    H.history(ctx, { id }, 208, 5)
    H.market(ctx, { [id] = 208 }, { vendor = 400 })
    ns.Core.liveQty[id], ns.Core.liveMinPrice[id], ns.Core.liveMinQty[id] = 70, 208, 3
    ns.Core.books[id] = {price=208, total=70, qty=3, at=ns.Adapter.Clock()}
    ns.Core.Sweep(); H.settle(ctx, ns)
    local pick = ns.vendorPlan.picks[1]
    ctx.eq(pick.qty, 3, "other prices do not count")
    ctx.eq(pick.cost, 624, "cost of available units")
    ctx.eq(pick.profit, 576, "vendor profit for available units")
end)

ct.test("vendor tab keeps its list during a background sweep", function(ctx)
    setup(ctx, {})
    local ns, id = ctx.ns, 9260
    local C = ns.Core
    local prices = { [id] = 208 }
    for i = 30000, 30410 do prices[i] = 5000; ns.db.vendorSell[i] = 10 end
    ns.db.vendorSell[id] = 400
    H.history(ctx, { id }, 208, 5)
    H.market(ctx, prices, { vendor = function(k) return k == id and 400 or 10 end })
    C.Sweep(); H.settle(ctx, ns)
    ctx.slash("/st")
    local view = ns.View.report
    view:SetPage("vendor")
    local function visible()
        for _, e in ipairs(view.entries) do if e.kind == "row" then return true end end
        return false
    end
    ctx.ok(visible(), "deal is initially visible")
    prices[id] = 300
    C.Sweep()
    while not C.dealsReady do ctx.advance(0.02) end
    local running = C.sweeping
    C.Refresh() -- bag or item data arrives between sweep chunks
    view:Redraw()
    local retained = visible()
    ctx.ok(running, "refresh landed in the middle of a real sweep")
    ctx.ok(retained, "the published list stays visible")
    H.settle(ctx, ns)
    prices[id] = 450
    C.Sweep(); H.settle(ctx, ns)
    view:Redraw()
    ctx.eq(visible(), false, "completed sweep removes a deal that became unprofitable")
end)

ct.test("Classic Era list updates change their items without a sweep", { clients = { "era" } }, function(ctx)
    setup(ctx, {})
    local C = ctx.ns.Core
    local id
    GetNumAuctionItems = function() return 1, 1 end
    GetAuctionItemInfo = function()
        return "Item", nil, 5, 1, true, 1, nil, 1, 1, 25000, 0, false, nil, "Seller", nil, 0, id
    end
    local calls, updates, update = 0, {}, C.UpdateItems
    C.Sweep = function() calls = calls + 1; return true end
    C.UpdateItems = function(ids) for _, k in ipairs(ids) do updates[k] = (updates[k] or 0) + 1 end return update(ids) end
    for i = 2001, 2005 do
        id = i
        ctx.fire("AUCTION_ITEM_LIST_UPDATE")
        ctx.advance(0.05)
    end
    ctx.advance(0.5)
    ctx.eq(calls, 0, "no sweep")
    for i = 2001, 2005 do ctx.eq(updates[i], 1, "one update for item " .. i) end
    ctx.eq(C.liveQty[2005], 5, "last response included")
end)

-- Classic Era has no automatic tab price checks.
ct.test("tab price checks show each result without a sweep", { clients = { "forever" } }, function(ctx)
    setup(ctx, {})
    local C = ctx.ns.Core
    local ah = C_AuctionHouse
    ah.HasFullCommoditySearchResults = function() return true end
    ah.GetNumCommoditySearchResults = function() return 1 end
    ah.GetCommoditySearchResultInfo = function() return { quantity = 5, unitPrice = 5000 } end
    local calls, updates, update = 0, {}, C.UpdateItems
    C.Sweep = function() calls = calls + 1; return true end
    C.UpdateItems = function(ids) for _, k in ipairs(ids) do updates[k] = (updates[k] or 0) + 1 end return update(ids) end
    C.verifying = { running = true }
    for id = 2001, 2005 do
        ctx.fire("COMMODITY_SEARCH_RESULTS_UPDATED", id)
        ctx.advance(0.45)
        ctx.eq(updates[id], 1, "the result counts while the checks go on")
    end
    C.verifying.running = false
    ctx.advance(1.2)
    ctx.eq(calls, 0, "no sweep")
    ctx.eq(C.liveQty[2005], 5, "last response included")
end)

ct.test("vendor stock prices one purchase in Today, rows and shopping lists", function(ctx)
    setup(ctx, {})
    local ns, id = ctx.ns, 9260
    local C = ns.Core
    ns.db.settings.flipQty = 100
    ns.db.vendorSell[id], ns.db.names[id] = 400, "Rum"
    H.history(ctx, {id}, 300, 5)
    local au = H.market(ctx, {[id]=300}, {vendor=400})
    C.liveQty[id] = 80
    C.Sweep(); H.settle(ctx,ns)
    ctx.eq(ns.vendorPlan.picks[1].qty,1,"total volume does not establish a stack")
    local lots = {}
    local function quote(sizes)
        lots = sizes
        if ctx.client=="forever" then
            C_AuctionHouse.HasFullItemSearchResults=function() return true end
            C_AuctionHouse.GetNumItemSearchResults=function() return #lots end
            C_AuctionHouse.GetItemSearchResultInfo=function(_,i) return {quantity=lots[i],buyoutAmount=300*lots[i]} end
            ctx.fire("ITEM_SEARCH_RESULTS_UPDATED",{itemID=id})
        else
            GetNumAuctionItems=function() return #lots,#lots end
            GetAuctionItemInfo=function(_,i)
                return "Rum",nil,lots[i],1,true,1,nil,1,1,300*lots[i],0,false,nil,"Seller",nil,0,id
            end
            CanSendAuctionQuery=function() return true end
            QueryAuctionItems=function() ctx.fire("AUCTION_ITEM_LIST_UPDATE") end
            ctx.ok(ns.Adapter.CheckItemLive(id,"Rum"))
        end
        C.Sweep(); H.settle(ctx,ns)
    end
    local singles={}
    for i=1,20 do singles[i]=1 end
    quote(singles)
    ctx.eq(ns.vendorPlan.picks[1].qty,1)
    ctx.eq(ns.vendorPlan.picks[1].profit,100)
    quote({12,12})
    ctx.eq(ns.vendorPlan.picks[1].qty,12)
    quote({40,7,20,12})
    local p=ns.vendorPlan.picks[1]
    ctx.eq(p.qty,20)
    ctx.eq(p.profit,2000)
    ctx.eq(ns.vendorPlan.spent,6000)
    ctx.slash("/st")
    local v=ns.View.report
    ctx.eq(v.today.cards[2].net:GetText(),"Each / stack: "..ctx.ns.Format.Coins(100,"compact").." / "..ctx.ns.Format.Coins(2000,"compact"))
    v:SetPage("vendor")
    local rows=ns.Rows.Buy(v:OppContext())
    local found
    for _,r in ipairs(rows) do if r.itemID==id then found=r end end
    ctx.eq(found.profit,ctx.ns.Format.Coins(100,"compact").." / "..ctx.ns.Format.Coins(2000,"compact"))
    ctx.eq(found.qty,20)
    ctx.eq(C.ExportVendorList(),1)
    ctx.ok(au.lists["SellThat: Vendor"][1]:find("|20",1,true))
    ctx.character({money=3000})
    C.Plan()
    ctx.eq(ns.vendorPlan.picks[1].qty,7,"affordable whole lot")
    quote({40})
    ctx.eq(#ns.vendorPlan.picks,0,"no partial purchase of a fixed auction")
    if ctx.client=="forever" then
        ctx.character({money=100000})
        C_AuctionHouse.HasFullCommoditySearchResults=function() return true end
        C_AuctionHouse.GetNumCommoditySearchResults=function() return 1 end
        C_AuctionHouse.GetCommoditySearchResultInfo=function() return {quantity=80,unitPrice=300} end
        ctx.fire("COMMODITY_SEARCH_RESULTS_UPDATED",id)
        C.Sweep(); H.settle(ctx,ns)
        ctx.eq(ns.vendorPlan.picks[1].qty,20,"commodity cap")
        ctx.advance(121)
        C.EnsurePlan()
        ctx.eq(ns.vendorPlan.picks[1].qty,1,"expired tier")
    end
end)
