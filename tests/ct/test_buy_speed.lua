-- From a finished scan to a working Buy button (#48): one pass per scan, vendor deals first, and single items after it.
local ct = ...
local H = require("helpers")

local FIRST, COUNT = 9300001, 900 -- three parts of at most 400 items
local DEAL, RISES, LEARNS = FIRST + 850, FIRST + 851, FIRST + 852

-- COUNT items at 50s that sell for 50s. DEAL costs 2s and RISES 2s; a vendor pays 4s for both. Counts the full passes.
local function setup(ctx, opts)
    ctx.fire("PLAYER_LOGIN")
    ctx.character({ money = 100000000 })
    local ns, C, s = ctx.ns, ctx.ns.Core, ctx.ns.db.settings
    s.house, s.scanMin, s.minPoints, s.autoList, s.keepThat = "faction", 1, 3, false, false
    local ids, prices = {}, {}
    for id = FIRST, FIRST + COUNT - 1 do
        ids[#ids + 1], prices[id] = id, 5000
        ns.db.vendorSell[id] = id ~= LEARNS and 10 or nil
    end
    prices[DEAL], prices[RISES], prices[LEARNS] = 200, 200, 200
    ns.db.vendorSell[DEAL], ns.db.vendorSell[RISES] = 400, 400
    local live = {} -- what the client knows: nil until it loads
    ns.Adapter.CachedSellPrice = function(id) return live[id] end
    H.history(ctx, ids, 5000, 5)
    local au = H.market(ctx, prices, opts or {})
    C.LOOK_CHUNK = 400 -- a first part of several frames, as with a real auction house
    local world = { passes = 0, prices = prices, live = live, au = au, rated = {} }
    local sweep, flipRows = C.EndSweep, C.FlipRows
    C.EndSweep = function(...) world.passes = world.passes + 1; return sweep(...) end
    C.FlipRows = function(list, ...)
        for _, id in ipairs(list) do world.rated[id] = (world.rated[id] or 0) + 1 end
        return flipRows(list, ...)
    end
    return ns, C, world
end

local function buys(ns)
    local out = {}
    for _, p in ipairs(ns.vendorPlan and ns.vendorPlan.picks or {}) do out[p.itemID] = p end
    return out
end

local function ratedCount(world)
    local n = 0
    for _ in pairs(world.rated) do n = n + 1 end
    return n
end

-- A live result for one item, as the client of this test reports it.
local function reply(ctx, id, price, qty)
    if ctx.client == "era" then
        GetNumAuctionItems = function() return 1, 1 end
        GetAuctionItemInfo = function()
            return "Item", nil, qty, 1, true, 1, "", 1, 1, price * qty, 0, nil, nil, "Seller", "Seller", 0, id, true
        end
        if AuctionFrame then AuctionFrame:Hide() end
        if AuctionFrameBrowse then AuctionFrameBrowse:UnregisterAllEvents() end -- the game's own page needs a whole listing
        ctx.fire("AUCTION_ITEM_LIST_UPDATE")
    else
        C_AuctionHouse.HasFullCommoditySearchResults = function() return true end
        C_AuctionHouse.GetNumCommoditySearchResults = function() return 1 end
        C_AuctionHouse.GetCommoditySearchResultInfo = function() return { quantity = qty, unitPrice = price } end
        ctx.fire("COMMODITY_SEARCH_RESULTS_UPDATED", id)
    end
end

ct.test("buy speed: vendor deals are ready to buy before the pass ends", function(ctx)
    local ns, C, world = setup(ctx)
    C.Sweep("callback")
    ctx.eq(C.BuyWaits(), true, "no list yet")
    for _ = 1, 50 do if C.dealsReady then break end ctx.advance(0.02) end
    ctx.ok(C.dealsReady and C.sweeping and world.passes == 0, "the pass still runs")
    ctx.eq(C.BuyWaits(), false, "Buy works")
    ctx.ok(buys(ns)[DEAL] and buys(ns)[RISES], "both vendor deals are listed")
    ctx.ok((C.scanned or 0) < 50, "before the other items are rated, got " .. tostring(C.scanned))
    H.settle(ctx, ns)
    ctx.eq(world.passes, 1, "one pass")
    ctx.ok(buys(ns)[DEAL], "the deal stays after the pass")
    for id = FIRST, FIRST + COUNT - 1 do
        if world.rated[id] ~= 1 then ctx.eq(world.rated[id], 1, "each item is rated once: " .. id); break end
    end
end)

ct.test("buy speed: a live price changes only its own item", function(ctx)
    local ns, C, world = setup(ctx)
    ctx.fire("AUCTION_HOUSE_SHOW")
    H.settle(ctx, ns)
    ctx.ok(buys(ns)[DEAL] and buys(ns)[RISES], "listed")
    world.passes, world.rated = 0, {}
    if ctx.client == "era" then world.prices[RISES] = 450 end -- a page of the list stores nothing itself
    reply(ctx, RISES, 450, 3)
    ctx.advance(3)
    ctx.ok(not buys(ns)[RISES], "the item above the vendor price leaves the list")
    ctx.ok(buys(ns)[DEAL], "the other deal stays")
    ctx.eq(world.passes, 0, "no full pass")
    ctx.eq(ratedCount(world), 1, "one item rated")
end)

ct.test("buy speed: a live price during the pass wins over the pass", function(ctx)
    local ns, C = setup(ctx)
    ctx.fire("AUCTION_HOUSE_SHOW")
    H.settle(ctx, ns)
    C.Sweep("callback")
    for _ = 1, 50 do if C.dealsReady then break end ctx.advance(0.02) end
    ctx.ok(C.sweeping and buys(ns)[RISES], "the pass runs and the deal is listed")
    C.Observe(RISES, C.Today(), 450)
    C.UpdateItems({ RISES })
    ctx.ok(C.sweeping and not buys(ns)[RISES], "the list changes at once")
    H.settle(ctx, ns)
    ctx.ok(not buys(ns)[RISES], "the end of the pass does not bring the old price back")
    ctx.ok(buys(ns)[DEAL], "the other deal stays")
end)

ct.test("buy speed: learned vendor prices add their deals without a pass", function(ctx)
    local ns, C, world = setup(ctx)
    C.Sweep("callback"); H.settle(ctx, ns)
    ctx.ok(not buys(ns)[LEARNS], "its vendor price is unknown")
    world.passes, world.rated = 0, {}
    for id = FIRST, FIRST + COUNT - 1 do if id ~= DEAL and id ~= RISES then ns.db.vendorSell[id], C.seenVendor[id] = nil, nil; world.live[id] = 10 end end
    world.live[LEARNS] = 400
    C.LearnVendorPrices()
    ctx.advance(10)
    ctx.ok(not C.vendorLearn.running and C.vendorLearn.total > 500, "all prices learned")
    ctx.ok(buys(ns)[LEARNS], "the new deal is listed")
    ctx.eq(world.passes, 0, "no full pass")
    ctx.eq(ratedCount(world), 1, "one item rated")
    world.prices[LEARNS] = nil
end)

ct.test("buy speed: opening the auction house again reads nothing twice", function(ctx)
    local ns, C, world = setup(ctx, { dbUpdate = true })
    ctx.fire("AUCTION_HOUSE_SHOW"); H.settle(ctx, ns)
    ctx.eq(world.passes, 1, "the first visit reads all")
    ctx.fire("AUCTION_HOUSE_CLOSED")
    ctx.fire("AUCTION_HOUSE_SHOW"); H.settle(ctx, ns)
    ctx.eq(world.passes, 1, "no new scan, no new pass")
    ctx.ok(buys(ns)[DEAL], "the deals are there")
    world.prices[RISES] = 450
    world.au.scanDone(); H.settle(ctx, ns)
    ctx.eq(world.passes, 2, "a new scan is read")
    ctx.ok(not buys(ns)[RISES], "with its new price")
end)

ct.test("buy speed: a shopping search is not a full scan", function(ctx)
    local ns, C, world = setup(ctx)
    local receiver
    Auctionator.EventBus = { Register = function(_, r) receiver = r end }
    Auctionator.FullScan = { Events = { ScanStart = "s", ScanProgress = "p", ScanComplete = "c", ScanFailed = "f" } }
    Auctionator.IncrementalScan = { Events = { ScanStart = "bs", ScanProgress = "bp", ScanComplete = "bc", ScanFailed = "bf", PricesProcessed = "pp" } }
    ns.Integrations.entries.auctionator.state = nil
    ns.Integrations.Start()
    ctx.ok(receiver and ns.Auctionator.HasCallback(), "SellThat listens to the events")
    ctx.fire("AUCTION_HOUSE_SHOW"); H.settle(ctx, ns)
    world.passes, world.rated = 0, {}
    world.prices[RISES] = 450
    reply(ctx, RISES, 450, 3)
    receiver:ReceiveEvent("pp")
    ctx.advance(3)
    ctx.eq(world.passes, 0, "a search starts no pass")
    ctx.ok(not buys(ns)[RISES], "its item is current")
    ctx.ok(ratedCount(world) <= 1, "no other item is rated")
    receiver:ReceiveEvent("bs")
    world.prices[RISES] = 200
    reply(ctx, RISES, 200, 3)
    ctx.advance(3)
    ctx.eq(world.passes, 0, "a full browse scan waits for its end")
    receiver:ReceiveEvent("bc"); receiver:ReceiveEvent("pp")
    H.settle(ctx, ns)
    ctx.eq(world.passes, 1, "then one pass")
    world.rated = {}
    receiver:ReceiveEvent("pp") -- the next search
    ctx.advance(1)
    ctx.eq(ratedCount(world), 0, "the items of the full scan are not rated again")
    receiver:ReceiveEvent("c")
    H.settle(ctx, ns)
    ctx.eq(world.passes, 2, "a full scan is one pass")
    receiver:ReceiveEvent("bs"); receiver:ReceiveEvent("pp")
    ctx.eq(C.browseScan, nil, "a search that replaces a full scan does not block later updates")
end)

ct.test("buy speed: Quick Scan starts with the open page's deals and shows each result", function(ctx)
    local ns, C = setup(ctx)
    ctx.fire("AUCTION_HOUSE_SHOW"); H.settle(ctx, ns)
    ctx.character({ bags = { [0] = { slots = { [1] = { id = 2589, count = 5 } } } } })
    ns.db.names[DEAL], ns.db.names[RISES], ns.db.names[2589] = "Deal", "Rises", "Linen Cloth"
    ctx.slash("/st")
    ns.View.report:SetPage("vendor")
    C.StopQuickScan()
    local asked = {}
    ns.Adapter.CanLiveCheck = function() return true end
    ns.Adapter.HasLiveCheck = function() return true end
    ns.Adapter.CheckItemLive = function(id) asked[#asked + 1] = id; return true end
    ctx.ok(C.QuickScan(), "started")
    ctx.ok(asked[1] == DEAL or asked[1] == RISES, "a deal first, got " .. tostring(asked[1]))
    ctx.ok(C.quickScan.idList[3] == 2589, "then the bags")
    C.quickScan.before[RISES] = C.quickScan.before[RISES] or {}
    if ctx.client ~= "era" then
        reply(ctx, RISES, 450, 3)
        ns.Adapter.CanLiveCheck = function() return false end -- the auction house is slow: the scan goes on
        ctx.advance(0.4)
        ctx.ok(C.quickScan and C.quickScan.running, "the scan goes on")
        ctx.ok(not buys(ns)[RISES], "the result already shows")
    end
end)

-- Runs the pass until its deals are listed.
local function untilReady(ctx, C)
    for _ = 1, 50 do if C.dealsReady then break end ctx.advance(0.02) end
    ctx.ok(C.dealsReady and C.sweeping, "the deals are listed and the pass goes on")
end

ct.test("buy speed: a click on Buy searches the item while the pass goes on", function(ctx)
    H.ahWindow(ctx)
    local ns, C = setup(ctx)
    local searched = {}
    Auctionator.API.v1.MultiSearchExact = function(_, names) searched[#searched + 1] = names[1] end
    for id = FIRST, FIRST + COUNT - 1 do ns.db.names[id] = "Item " .. id end
    ctx.fire("AUCTION_HOUSE_SHOW")
    untilReady(ctx, C)
    C.VerifyAvailability = function() return false end
    ctx.slash("/st")
    local view = ns.View.report
    view.host = "ah"
    view:SetPage("vendor")
    local row
    for _, e in ipairs(view.entries) do if e.kind == "row" and e.itemID == DEAL then row = e end end
    ctx.ok(row and row.enabled, "its button works")
    ctx.ok(C.sweeping, "the pass still runs")
    ctx.ok(ns.Auctionator.SearchOne(row.itemID, 1), "the search starts")
    ctx.eq(searched[1], "Item " .. DEAL, "for that item")
end)

ct.test("buy speed: a newer scan replaces the running pass at once", function(ctx)
    local ns, C, world = setup(ctx, { dbUpdate = true })
    ctx.fire("AUCTION_HOUSE_SHOW")
    untilReady(ctx, C)
    ctx.ok(buys(ns)[RISES], "listed at the old price")
    world.prices[RISES] = 450
    world.au.scanDone()
    ctx.eq(C.BuyWaits(), true, "the old list cannot be bought")
    untilReady(ctx, C)
    ctx.ok(not buys(ns)[RISES], "the old deal is gone with the first part")
    ctx.ok(buys(ns)[DEAL], "the other deal stays")
    H.settle(ctx, ns)
    ctx.eq(world.passes, 1, "the old pass never ends: one result")
end)

ct.test("buy speed: a full scan beats an older live price, even when it repeats a price", function(ctx)
    local ns, C, world = setup(ctx, { dbUpdate = true })
    world.prices[RISES] = 450
    ctx.fire("AUCTION_HOUSE_SHOW"); H.settle(ctx, ns)
    ctx.ok(not buys(ns)[RISES], "above the vendor price")
    if ctx.client == "era" then
        ns.db.names[RISES] = "Rises"
        CanSendAuctionQuery = function() return true end
        QueryAuctionItems = function() reply(ctx, RISES, 200, 1) end
    else
        C_AuctionHouse.IsThrottledMessageSystemReady = function() return true end
        C_AuctionHouse.SendSearchQuery = function() reply(ctx, RISES, 200, 1) end
    end
    ctx.ok(C.QuickScan(nil, nil, nil, RISES), "one item checked")
    ctx.advance(0.5)
    ctx.ok(buys(ns)[RISES], "a cheap live listing shows within half a second")
    ctx.advance(3)
    C.StampScan(); world.au.scanDone(); H.settle(ctx, ns)
    ctx.ok(not buys(ns)[RISES], "the next full scan says 450 again: no deal")
end)

-- Runs fn right after an update of all items has rated RISES, while that update goes on.
local function duringUpdate(C, fn)
    local flipRows, ids, done = C.FlipRows, {}, false
    C.FlipRows = function(list, ...)
        local a, b, c = flipRows(list, ...)
        for _, id in ipairs(list) do
            if id == RISES and not done then done = true; fn() end
        end
        return a, b, c
    end
    for id = FIRST, FIRST + COUNT - 1 do ids[#ids + 1] = id end
    C.UpdateItems(ids)
end

ct.test("buy speed: overlapping updates keep the newest price", function(ctx)
    local ns, C, world = setup(ctx)
    C.Sweep("callback"); H.settle(ctx, ns)
    world.passes = 0
    local hit
    duringUpdate(C, function()
        hit = C.rating
        C.Observe(RISES, C.Today(), 450)
        C.UpdateItems({ RISES })
    end)
    ctx.advance(3)
    ctx.eq(hit, true, "a newer price arrives while the update goes on")
    ctx.eq(C.rating, nil, "finished")
    ctx.ok(not buys(ns)[RISES] and buys(ns)[DEAL], "the newest price decides")
    ctx.eq(world.passes, 0, "no full pass")
end)

ct.test("buy speed: a pass keeps a newer live price until a scan stores another", function(ctx)
    local ns, C, world = setup(ctx, { dbUpdate = true })
    world.prices[RISES] = 450
    ctx.fire("AUCTION_HOUSE_SHOW"); H.settle(ctx, ns)
    ns.db.names[RISES] = "Rises"
    local price = 200
    CanSendAuctionQuery = function() return true end
    QueryAuctionItems = function() reply(ctx, RISES, price, 1) end
    if ctx.client ~= "era" then
        C_AuctionHouse.IsThrottledMessageSystemReady = function() return true end
        C_AuctionHouse.SendSearchQuery = QueryAuctionItems
    end
    C.QuickScan(nil, nil, nil, RISES)
    ctx.advance(3)
    world.prices[RISES] = 460 -- Auctionator's stored price, read first after the live result
    C.Sweep("command"); H.settle(ctx, ns)
    ctx.ok(buys(ns)[RISES], "a pass does not put the stored price over the live one")
    world.au.scanDone(); H.settle(ctx, ns)
    ctx.ok(not buys(ns)[RISES], "a finished scan does")
end)

ct.test("buy speed: a scan price beats listings seen at a higher price", function(ctx)
    local ns, C, world = setup(ctx, { dbUpdate = true })
    ctx.fire("AUCTION_HOUSE_SHOW"); H.settle(ctx, ns)
    ns.db.names[RISES] = "Rises"
    CanSendAuctionQuery = function() return true end
    QueryAuctionItems = function() reply(ctx, RISES, 450, 1) end
    if ctx.client ~= "era" then
        C_AuctionHouse.IsThrottledMessageSystemReady = function() return true end
        C_AuctionHouse.SendSearchQuery = QueryAuctionItems
    end
    C.QuickScan(nil, nil, nil, RISES)
    ctx.advance(3)
    ctx.ok(not buys(ns)[RISES], "no deal at the live price")
    world.au.scanDone(); H.settle(ctx, ns) -- the scan finds it at 200 again
    ctx.ok(buys(ns)[RISES], "the deal is back with the scan")
end)

ct.test("buy speed: an older update never replaces a newer pass", function(ctx)
    local ns, C, world = setup(ctx, { dbUpdate = true })
    ctx.fire("AUCTION_HOUSE_SHOW"); H.settle(ctx, ns)
    C.LOOK_CHUNK = 1600 -- the new pass lists its deals before the older update ends
    local hit
    duringUpdate(C, function()
        hit = C.rating
        world.prices[RISES] = 450
        world.au.scanDone()
    end)
    H.settle(ctx, ns); ctx.advance(3)
    ctx.eq(hit, true, "a scan ends while the update goes on")
    ctx.ok(C.rating == nil and next(C.waiting) == nil, "nothing is left")
    ctx.ok(not buys(ns)[RISES] and buys(ns)[DEAL], "the new scan decides")
end)

ct.test("buy speed: a lower learned vendor price removes a false deal", function(ctx)
    local ns, C, world = setup(ctx)
    C.Sweep("callback"); H.settle(ctx, ns)
    ctx.ok(buys(ns)[RISES], "a deal by the old vendor price")
    ns.db.vendorSell[RISES], C.seenVendor[RISES] = nil, nil
    world.live[RISES] = 150
    C.LearnVendorPrices()
    ctx.advance(3)
    ctx.ok(not buys(ns)[RISES], "a vendor pays less than it costs")
    ctx.ok(buys(ns)[DEAL], "the other deal stays")
end)
