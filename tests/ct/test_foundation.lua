local ct = ...
local H = require("helpers")

ct.test("foundation checks the AH without opening a tab, spending or changing pins", {
    scenario = "foundation", clientState = H.CLIENT,
    predicts = { "st.f1.1", "st.f1.3", "st.f1.4", "st.f2.1", "st.f2.2", "st.f3.1", "st.f3.2", "st.f4.2", "st.f4.3", "st.f5.1" },
}, function(ctx)
    ctx.fire("PLAYER_LOGIN")
    H.loginFallbacks(ctx)
    ctx.character({ money = 12345 })
    local ns, id = ctx.ns, 4306
    local market = H.market(ctx, { [id] = 5000 })
    ns.db.names[id] = "Silk Cloth"
    ns.db.watchlist[2589] = true
    ctx.run("start", { plan = "SellThat foundation plan" })
    ctx.ok(ns.CheckThat.FoundationActive(), "foundation run detected")
    ctx.eq(ns.ActionRunner.Step(), "Trading is paused during the foundation test.", "trading macro blocked")
    ns.db.settings.autoList = true
    ns.Core.AutoList("test")
    ctx.same(market.lists, {}, "no automatic shopping list")
    ctx.ok(ctx.entry("version") >= 3501, "version")
    ctx.eq(ctx.entry("integration", "auctionator"), "working", "bridge")
    ctx.ok(ctx.entry("hooks"):match("^posts:[^;]+;mail:[1-9]%d*;"), "hooks")
    H.openAH(ctx)
    H.settle(ctx, ctx.ns)
    H.auctionFallbacks(ctx)
    H.settle(ctx, ns)
    ctx.ok(table.concat(ns.db.log, "\n"):find("[ah-tab] installed ", 1, true), "installed")
    ctx.ok(ctx.entry("ahtab"):match("^%a*tab%a*;conflicts=0$"), "tab")
    ctx.ok(table.concat(ctx.reports(), "\n"):match("ah%.swept=%d+"), "sweep")
    local sent
    if ctx.client == "forever" then
        C_AuctionHouse.IsThrottledMessageSystemReady = function() return true end
        C_AuctionHouse.GetNumCommoditySearchResults = function() return 0 end
        C_AuctionHouse.SendSearchQuery = function(key)
            sent = key.itemID
            ctx.fire("COMMODITY_SEARCH_RESULTS_UPDATED", key.itemID)
        end
    else
        CanSendAuctionQuery = function() return true end
        GetNumAuctionItems = function() return 0, 0 end
        QueryAuctionItems = function(name)
            sent = name
            ctx.fire("AUCTION_ITEM_LIST_UPDATE")
        end
    end
    ctx.slash("/st qs 4306")
    ctx.advance(1)
    ctx.eq(sent, ctx.client == "forever" and id or "Silk Cloth", "one-off search")
    ctx.ok(table.concat(ns.db.log, "\n"):match("%d%d:%d%d:%d%d %[SellThat%] %[INFO%] %[quickscan%] done scanned=1/1 updated=%d+ gone=%d+ deals=%d+ elapsed="), "scan")
    ctx.same(ns.db.watchlist, { [2589] = true }, "pins unchanged")
    ctx.eq(ns.Adapter.Money(), 12345, "gold unchanged")
    ctx.eq(#ns.db.buys, 0, "no purchases")
    ctx.eq(ns.db.gone[id], nil, "test response did not hide item")
    ctx.eq(ns.db.trades.sessions, nil, "no test trading time")
    ctx.same(market.lists, {}, "sweep did not export")
    local purse = ctx.entry("money")
    ctx.reload()
    ctx.fire("PLAYER_LOGIN")
    ctx.ok(purse:match("^days:[1-9]%d*;raw:%d+$"), "purse")
    ctx.eq(ctx.entry("money"), purse, "purse survived reload")
    ctx.slash("/st audit")
    ctx.advance(1)
    ctx.eq(table.concat(ctx.reports(), "\n"):find("audit.problems=0", 1, true) ~= nil, true, "audit")
    ctx.eq(ctx.entry("failures"), "none", "clean")
    ctx.run("end")
    ctx.eq(ctx.ns.CheckThat.FoundationActive(), false, "foundation guard released")
end)
