-- Optional private replay. Both dependencies come from sibling addon folders.
local ct = ...
local silk = 4306

local function settle(ctx)
    for _ = 1, 160 do
        ctx.advance(.25)
        local c = ctx.ns.Core
        if not (c.sweeping or c.rebuilding or c.quickScan) then return end
    end
    error("Market work did not finish")
end

local function market(ctx)
    local ns, rows, scan = ctx.ns, {}, {}
    if ctx.client == "era" then
        -- Two single-item lots. Never apply a Forever export to an Era market.
        local name = ns.Core.ItemName(silk)
        for _, price in ipairs({5000, 10000}) do
            rows[#rows+1] = {itemID=silk, name=name, owner="Seller", count=1, buyoutPrice=price}
        end
        scan[tostring(silk)] = {{price=5000, available=1}, {price=10000, available=1}}
        return rows, scan, 5000, 1
    end

    -- One simulated price tier per listed item. A snapshot cannot show individual lots.
    local outside, day = ns.OutsideData, ns.Core.Today()
    ctx.ok(ns.Integrations.Active("outside"), "Companion attached")
    ctx.eq(outside.GeneratedAt(), SellThat_OutsideData.generatedAt, "staged export selected")
    ctx.eq(ns.Core.lastSweep.scanned, outside.ItemCount(), "Companion login sweep")
    for id in pairs(outside.Data().items) do
        local price, qty = outside.FreshPrice(id, day), outside.ListedQty(id, day)
        if price and qty then
            scan[tostring(id)] = {{price=price, available=qty}}
            rows[#rows+1] = {itemID=id, unitPrice=price, quantity=qty}
        end
    end
    table.sort(rows, function(a,b) return a.itemID < b.itemID end)
    ctx.ok(scan[tostring(silk)], "snapshot needs a current Silk Cloth price and supply")
    ctx.ok(outside.Speed(silk, day) and #outside.PriceObs(silk) > 1, "Companion speed and history")
    return rows, scan, outside.FreshPrice(silk, day), outside.ListedQty(silk, day)
end

ct.test("Installed Auctionator market replay", {failOnError=true}, function(ctx)
    local ns, au = ctx.ns, Auctionator
    local C = ns.Core
    ctx.ok(au and au.API and au.API.v1, "installed Auctionator required")
    if ctx.client == "forever" then
        local data = SellThat_OutsideData
        ctx.ok(data and data.schema == 1 and data.market and data.market.flavor == "forever",
            "use a single-market Forever Companion export")
        ctx.ok(data.market.faction == "alliance" or data.market.faction == "horde", "expected a faction market")
        ctx.mock("GetServerTime", {returns={data.generatedAt}})
        ctx.character({player={faction=data.market.faction == "horde" and "Horde" or "Alliance"}})
    end
    ctx.character({money=100000000})
    ctx.fire("PLAYER_LOGIN")
    ctx.fire("PLAYER_ENTERING_WORLD", true, false)
    settle(ctx)
    ctx.eq(ctx.entry("integration", "auctionator"), "working")
    ctx.eq(ns.Auctionator.Price(silk), nil, "no saved Auctionator prices")
    local rows, scan, price, qty = market(ctx)
    local before = C.lastSweep
    -- Feed normalized scan inputs, then announce their completion through
    -- Auctionator's own bus. This exercises RegisterForDBUpdate and API.v1.
    local bus = au.EventBus
    local events = au.IncrementalScan and au.IncrementalScan.Events or au.Search.Events
    local source, processed = {}, false
    bus:RegisterSource(source, "SellThat replay")
    au.Database:ProcessScan(scan, function()
        bus:Fire(source, events.PricesProcessed)
        processed = true
    end)
    for _ = 1, 40 do if processed then break end; ctx.advance(.25) end
    bus:UnregisterSource(source)
    ctx.ok(processed, "Auctionator processed the scan")
    settle(ctx)
    ctx.ok(ns.Auctionator.hasDBUpdate and C.lastSweep ~= before, "database callback ran a new sweep")
    local ids, limited = ns.Auctionator.Universe()
    ctx.ok(not limited, "use an export within the SellThat scan limit")
    ctx.eq(#ids, ctx.client == "era" and 1 or #rows, "unique Auctionator items")
    local quote, age = ns.Auctionator.Price(silk)
    ctx.eq(quote, price, "Auctionator price")
    ctx.eq(age, 0, "Auctionator age")
    ctx.eq(select(2, ns.Prices.Last(ns.db.prices[silk])), price, "callback stored the price")
    ns.db.settings.autoList = false
    ctx.state({auctions={open=true, rows=rows}})
    settle(ctx)
    ctx.advance(2) -- include the automatic vendor-price learner
    ctx.ok(C.AtAH() and C.ToggleWatch(silk), "priority item at auction house")
    local host = ns.Adapter.AHFrame()
    if host then
        ctx.ok(type(AuctionCategories) == "table" and #AuctionCategories > 0, "Blizzard auction categories")
        local tabs = au.State.TabFrameRef and au.State.TabFrameRef.Tabs
        ctx.ok(tabs and #tabs >= 4, "Auctionator mounted its tabs")
        for i, tab in ipairs(au.Tabs.State.knownTabs) do
            ctx.ok(tabs[i] == _G["AuctionatorTabs_" .. tab.name] and tabs[i]:IsVisible(), tab.name)
        end
        ctx.ok(au.State.FullScanFrameRef:CanInitiate(), "Auctionator scan ready")
        ctx.eq(ns.AHTab.conflicts, 0, "no tab collisions")
        ctx.ok(ns.AHTab.button and ns.AHTab.button:IsVisible(), "SellThat tab available")
    else
        ctx.ok(ns.Window.Show(true), "standalone report on toolkits without an auction window")
    end
    ctx.eq(C.books[silk], nil, "a database quote alone provides no live book")
    local driven = ctx.capture and ctx.capture("market-ready")
    if host and not driven then ctx.click(ns.AHTab.button) end
    if host then ctx.ok(ns.AHTab.IsShown(), "auction tab opened SellThat") end
    local view = ns.View.report
    if not driven then ctx.click(view.quickScanButton.shared.buttons[1]) end
    settle(ctx)
    ctx.ok(view.message:GetText():find("Quick scan done", 1, true), "report finishes the scan")
    ctx.eq(C.liveMinPrice[silk], price, "simulated search price")
    ctx.eq(C.liveMinQty[silk], qty, "simulated cheapest quantity")
    ctx.eq(C.books[silk].nextPrice, ctx.client == "era" and 10000 or nil, "no invented resale tier")
    if ctx.capture then ctx.capture("market-checked") end

    -- Withdraw the listing without changing either price source.
    ctx.state({auctions={open=true, rows={}}})
    ctx.ok(C.QuickScan(nil, nil, nil, silk))
    settle(ctx)
    ctx.eq(ns.db.gone[silk], C.Today(), "empty reply hides the stale listing")
    ctx.eq(C.books[silk], nil)
    ctx.eq(ns.Auctionator.Price(silk), price, "saved price remains available")
    ctx.eq(ctx.entry("failures"), "none", "no SellThat errors")
    ctx.eq(GetMoney(), 100000000, "no spending")
end)
