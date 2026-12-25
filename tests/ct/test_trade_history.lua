local ct = ...

ct.test("trade history joins a Find through reload, cancellation, expiry and sale", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    ctx.character({ money = 1000000 })
    local ns, id = ctx.ns, 7082
    local C = ns.Core
    local now = C.Now()
    local owner = ns.Adapter.CharKey()
    ns.state.atAH = true
    ns.db.names[id] = "Essence of Air"
    ns.Auctionator.SearchOne = function() return true, "searched" end
    local p = { itemID = id, qty = 9, buyUnit = 8722, sellUnit = 12000, nextPrice = 12000,
        lowQty = 9, profit = 24002, depositBurn = 100, route = "market", strategy = "outside", cutBp = 500 }
    C.books[id] = { price = 8722, qty = 9, nextPrice = 12000, at = ns.Adapter.Clock() }
    ns.Report.Buy({ itemID = id, buyUnit = 8722, pick = p }, 9, "buy")
    C.OnBuy({ itemID = id, qty = 9 })
    p.sellUnit = 18800
    C.RememberPick(p, now, owner, "list")
    ctx.eq(#ns.db.trades, 2, "revised plan stored separately")
    ctx.reload()
    ctx.fire("PLAYER_LOGIN")
    ns = ctx.ns
    C = ns.Core
    ctx.run("start", { plan = "SellThat" })
    C.CommitTake({ mail = { kind = "purchase", itemID = id, count = 9, bid = 78498 } })
    local first = ns.db.trades[1]
    ctx.eq(first.buys[1].via, "find", "original action survives later export")
    ctx.eq(first.target, 12000, "Find target persists")
    ctx.eq(first.buys[1].total, 78498, "purchase links to the plan at the click")
    ctx.eq(ns.db.trades[2].buys, nil, "later plan untouched")
    local function post()
        C.OnPosted({ itemID = id, itemName = "Essence of Air", qty = 9, buyout = 80325, hours = 24, deposit = 720 })
    end
    post()
    C.CommitTake({ mail = { kind = "cancelled", itemID = id, count = 9 } })
    post()
    C.CommitTake({ mail = { kind = "expired", itemID = id, count = 9 } })
    post()
    C.CommitTake({ mail = { kind = "sale", itemName = "Essence of Air", count = 9,
        bid = 80325, buyout = 80325, consignment = 4016 } })
    local results = ns.Trades.Results(ns.db.trades, ns.db.ledger.postings, ns.db.lots, { [owner] = true }, 0, C.Today())
    local r = results.rows.outside
    ctx.eq(#results.details[1].events, 3, "repost chain")
    ctx.eq(r.expected, 24002, "projection at decision")
    ctx.eq(r.actual, -3629, "invoice cut and both lost deposits")
    ctx.eq(r.winRate, 0, "negative net")
    ctx.eq(r.soldRate, 10000, "all nine sold once")
    ctx.eq(r.held, 0, "lot retired")
    ctx.ok(table.concat(ns.Slash.Run("history 7082"), " "):find("Cancelled", 1, true), "history shows cancellation")
    ctx.ok(table.concat(ctx.reports(), ";"):find("ledger.flipMatched=", 1, true), "CheckThat fact after reload")
    ctx.slash("/st")
    local v = ns.View.report
    v:SetPage("fin")
    v:FullHistory(true)
    local found, via, sample
    for _, e in ipairs(v.finList.entries) do
        if e.text and e.text:find("Find ×1", 1, true) then via = true end
        if e.text and e.text:find("Small sample", 1, true) then sample = true end
        if e.text == "Plan vs. actual" and e.cols[3] == ctx.ns.Format.Coins(-3629) then found = true end
    end
    ctx.ok(found, "scorecard visible in Finance")
    ctx.ok(via and sample, "attribution and small sample warning rendered")
    ctx.eq(ctx.entry("failures"), "none", "clean integration")
end)

ct.test("trade history ignores AFK time and schedules market checks without CheckThat", { checkThat = "missing" }, function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns, id = ctx.ns, 4306
    local C = ns.Core
    local t, afk = 172800, false
    C.Now = function() return t end
    ns.Adapter.AFK = function() return afk end
    C.Activity()
    t = t + 20
    C.Activity()
    afk = true
    ctx.fire("PLAYER_FLAGS_CHANGED", "player")
    t, afk = t + 30, false
    C.Activity()
    local p = { itemID = id, qty = 1, buyUnit = 1000, sellUnit = 2000, cutBp = 500, route = "market", strategy = "own" }
    C.Signal(p)
    local s = ns.db.trades[1]
    ctx.eq(#ns.db.trades.sessions, 2, "AFK interrupts the session")
    ctx.eq(ns.db.trades.sessions[1].last - ns.db.trades.sessions[1].first, 20, "active seconds")
    ctx.eq(#C.HotWatchlist(), 0, "no early follow-up")
    ns.db.names[id] = "Silk Cloth"
    ns.state.atAH = true
    ns.Adapter.CanLiveCheck = function() return true end
    if ctx.client == "forever" then
        C_AuctionHouse.HasFullCommoditySearchResults = function() return true end
        C_AuctionHouse.GetNumCommoditySearchResults = function() return 1 end
        C_AuctionHouse.GetCommoditySearchResultInfo = function() return { quantity = 20, unitPrice = 2100 } end
        C_AuctionHouse.SendSearchQuery = function(key) ctx.fire("COMMODITY_SEARCH_RESULTS_UPDATED", key.itemID) end
    else
        GetNumAuctionItems = function() return 1, 1 end
        GetAuctionItemInfo = function() return "Silk Cloth", nil, 1, 1, true, 1, nil, 2100, 1, 2100, 0, false, nil, "Seller", nil, 0, id end
        QueryAuctionItems = function() ctx.fire("AUCTION_ITEM_LIST_UPDATE") end
    end
    if ctx.client == "forever" then
        t = s.time + 3600
        ctx.ok(C.VerifyAvailability("buy"), "automatic check uses spare search slots")
        ctx.advance(1)
        ctx.eq(s.checks[1].price, 2100, "automatic follow-up without a purchase price")
        ctx.eq(C.verifiedVisit[id], nil, "no buy threshold for a follow-up")
    end
    for _, h in ipairs(ctx.client == "forever" and { 6, 24, 48 } or { 1, 6, 24, 48 }) do
        t = s.time + h * 3600
        ctx.eq(C.HotWatchlist()[1], id, "check due")
        ctx.ok(C.QuickScan(), "scan runs")
        ctx.advance(1)
        ctx.eq(s.checks[h].price, 2100, "observed live quote")
        ctx.eq(s.checks[h].time, t, "actual time")
    end
end)

ct.test("trade history separates export, manual and uncertain purchases", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns, id = ctx.ns, 4306
    local C = ns.Core
    local p = { itemID = id, qty = 1, buyUnit = 1000, sellUnit = 2000, cutBp = 500, route = "market", strategy = "own" }
    for _, via in ipairs({ "auto", "list", "manual", "uncertain" }) do
        C.RememberPick(p, nil, nil, via == "manual" and "find" or via)
        if via == "manual" then C.RecordPurchase(id, 1, 1000, "manual")
        elseif via == "uncertain" then C.RecordPurchase(id, 1, 1000, "invoice")
        else
            C.OnBuy({ itemID = id, qty = 1 })
            C.CommitTake({ mail = { kind = "purchase", itemID = id, count = 1, bid = 1000 } })
        end
    end
    local r = C.TradeResults({ [ns.Adapter.CharKey()] = true }, 0, C.Today())
    ctx.same(r.via, { auto = 1, list = 1, manual = 1, uncertain = 1 }, "source of each purchase")
end)
