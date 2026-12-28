-- Targeted Watchlist Micro-Scans (ST-009): dual-client live query execution, live price refresh, and Top-30 hot list.
local ct = ...
local H = require("helpers")

local function setup(ctx)
    ctx.fire("PLAYER_LOGIN")
    ctx.character({ money = 100000000 })
    local s = ctx.ns.db.settings
    s.house, s.scanMin, s.flipQty, s.minPoints, s.minProfit, s.minMarginBp, s.budgetBp = "faction", 1, 3, 3, 100, 0, 10000
end

ct.test("QuickScan queries hot watchlist items, updates live prices, and flags instant deals", function(ctx)
    setup(ctx)
    local A_ID, B_ID = 4306, 2589
    H.history(ctx, { A_ID, B_ID }, 10000, 10)
    H.market(ctx, { [A_ID] = 10000, [B_ID] = 10000 })
    ctx.ns.Core.ToggleWatch(A_ID)
    ctx.ns.Core.ToggleWatch(B_ID)
    ctx.ns.db.names[A_ID] = "Silk Cloth"
    ctx.ns.db.names[B_ID] = "Linen Cloth"

    -- Outside AH: QuickScan refuses cleanly
    local okOut, whyOut = ctx.ns.Core.QuickScan()
    ctx.eq(okOut, false, "QuickScan refuses outside AH")
    ctx.eq(whyOut, "not at ah", "reason is not at ah")

    -- Open AH
    ctx.fire("AUCTION_HOUSE_SHOW")

    -- Capture live queries on whichever AH API this client exposes
    local queried = {}
    if _G.C_AuctionHouse and type(_G.C_AuctionHouse.SendSearchQuery) == "function" then
        local origReady = _G.C_AuctionHouse.IsThrottledMessageSystemReady
        local origSend = _G.C_AuctionHouse.SendSearchQuery
        local origNum = _G.C_AuctionHouse.GetNumCommoditySearchResults
        local origInfo = _G.C_AuctionHouse.GetCommoditySearchResultInfo

        _G.C_AuctionHouse.IsThrottledMessageSystemReady = function() return true end
        _G.C_AuctionHouse.HasFullCommoditySearchResults = function() return true end
        _G.C_AuctionHouse.GetNumCommoditySearchResults = function(id) return id == A_ID and 1 or 0 end
        _G.C_AuctionHouse.GetCommoditySearchResultInfo = function(id, idx)
            if id == A_ID and idx == 1 then return { quantity = 5, unitPrice = 5000 } end
            return nil
        end
        _G.C_AuctionHouse.SendSearchQuery = function(itemKey)
            queried[#queried + 1] = itemKey.itemID
            ctx.fire("COMMODITY_SEARCH_RESULTS_UPDATED", itemKey.itemID)
        end

        local doneStats
        local ok, total = ctx.ns.Core.QuickScan(function(stats) doneStats = stats end)
        ctx.eq(ok, true, "QuickScan starts at modern AH")
        ctx.eq(total, 2, "QuickScan queued both hot watchlist items")
        ctx.advance(2)
        ctx.eq(#queried, 2, "two C_AuctionHouse.SendSearchQuery calls sent")
        ctx.ok(doneStats ~= nil, "onDone callback fired")
        ctx.eq(doneStats.scanned, 2, "scanned 2 items")
        ctx.eq(doneStats.updated, 1, "1 item updated with live price")
        ctx.eq(doneStats.gone, 1, "1 item marked gone (0 listings)")
        ctx.eq(ctx.ns.Core.liveMinPrice[A_ID], 5000, "liveMinPrice updated to 5000c")
        ctx.eq(doneStats.deals, 0, "a price drop without a second tier is not a deal")

        _G.C_AuctionHouse.IsThrottledMessageSystemReady = origReady
        _G.C_AuctionHouse.SendSearchQuery = origSend
        _G.C_AuctionHouse.GetNumCommoditySearchResults = origNum
        _G.C_AuctionHouse.GetCommoditySearchResultInfo = origInfo
    else
        local origCan = _G.CanSendAuctionQuery
        local origQuery = _G.QueryAuctionItems
        local origNum = _G.GetNumAuctionItems
        local origInfo = _G.GetAuctionItemInfo
        local activeItem

        _G.CanSendAuctionQuery = function() return true, false end
        _G.GetNumAuctionItems = function(kind)
            if kind == "list" and activeItem == A_ID then return 1, 1 end
            return 0, 0
        end
        _G.GetAuctionItemInfo = function(kind, idx)
            if kind == "list" and idx == 1 and activeItem == A_ID then
                -- name, texture, count, quality, canUse, level, levelColHeader, minBid, minInc, buyout, bidAmt, highBidder, bidderFullName, owner, ownerFullName, saleStatus, itemID
                return "Silk Cloth", nil, 5, 1, true, 1, nil, 25000, 100, 25000, 0, false, nil, "Seller", nil, 0, A_ID
            end
        end
        _G.QueryAuctionItems = function(name)
            activeItem = (name == "Silk Cloth") and A_ID or B_ID
            queried[#queried + 1] = activeItem
            ctx.fire("AUCTION_ITEM_LIST_UPDATE")
        end

        local doneStats
        local ok, total = ctx.ns.Core.QuickScan(function(stats) doneStats = stats end)
        ctx.eq(ok, true, "QuickScan starts at legacy AH")
        ctx.eq(total, 2, "QuickScan queued both hot watchlist items")
        ctx.advance(2)
        ctx.eq(#queried, 2, "two QueryAuctionItems calls sent")
        ctx.ok(doneStats ~= nil, "onDone callback fired")
        ctx.eq(doneStats.scanned, 2, "scanned 2 items")
        ctx.eq(doneStats.updated, 1, "1 item updated with live price")
        ctx.eq(doneStats.gone, 1, "1 item marked gone (0 listings)")
        ctx.eq(ctx.ns.Core.liveMinPrice[A_ID], 5000, "legacy stack buyout 25000/5 normalized via Rules.UnitCeil to 5000c")
        ctx.eq(doneStats.deals, 0, "a price drop without a second tier is not a deal")

        _G.CanSendAuctionQuery = origCan
        _G.QueryAuctionItems = origQuery
        _G.GetNumAuctionItems = origNum
        _G.GetAuctionItemInfo = origInfo
    end

    ctx.fire("AUCTION_HOUSE_CLOSED")
    ctx.eq(ctx.ns.Core.QuickScanStatus(), nil, "no active quick scan after AH close")
end)

ct.test("Live Changes shows vendor deals without reloading the market", function(ctx)
    setup(ctx)
    local ns, id = ctx.ns, 9260
    local C, A = ns.Core, ns.Adapter
    local s = ns.db.settings
    s.minProfit, s.flipQty = 5000, 1
    ns.db.vendorSell[id], ns.db.names[id] = 400, "Volatile Rum"
    H.history(ctx, { id }, 415, 7)
    H.market(ctx, { [id] = 415 }, { vendor = 400 })
    ns.state.atAH = true
    C.Sweep(); H.settle(ctx, ns)
    ctx.eq(C.vendorRadar[1], id, "a quote just over vendor enters rotation")
    ctx.slash("/st")
    local v = ns.View.report
    H.click(ctx,v.liveButton)
    ctx.eq(v.today.title:GetText(), "Live Changes", "opens changes")
    local sent, ready, price, scans = 0, false, 208, 0
    C.Sweep = function() scans = scans + 1; return true end
    A.CanLiveCheck = function() return ready end
    if ctx.client == "forever" then
        C_AuctionHouse.HasFullCommoditySearchResults = function() return true end
        C_AuctionHouse.GetNumCommoditySearchResults = function() return price and 1 or 0 end
        C_AuctionHouse.GetCommoditySearchResultInfo = function() return { quantity = 3, unitPrice = price } end
        C_AuctionHouse.SendSearchQuery = function(key)
            sent = sent + 1
            ctx.fire("COMMODITY_SEARCH_RESULTS_UPDATED", key.itemID)
        end
    else
        GetNumAuctionItems = function() return price and 1 or 0, price and 1 or 0 end
        GetAuctionItemInfo = function() return "Volatile Rum", nil, 1, 1, true, 1, nil, price, 1, price, 0, false, nil, "Seller", nil, 0, id end
        QueryAuctionItems = function() sent = sent + 1; ctx.fire("AUCTION_ITEM_LIST_UPDATE") end
    end
    H.click(ctx,v.today.action)
    ctx.eq(sent, 0, "respects server throttle")
    ctx.eq(v.progress.label:GetText(), "Live 0/1", "progress visible during throttle")
    ready = true
    ctx.advance(1.5)
    ctx.eq(sent, 1, "checked vendor candidate")
    ctx.eq(scans, 0, "no full sweep")
    ctx.eq(C.changes[1].old, 415, "previous price")
    ctx.eq(C.changes[1].price, 208, "latest quote")
    ctx.eq(C.changes[1].kind, "new", "newly profitable")
    ctx.eq(ns.vendorPlan.picks[1].profit, ctx.client == "forever" and 576 or 192, "one purchase at the live price")
    ctx.ok(ctx.ns.Widgets.Control(v.today.rows[1].open).GetText():find("Find", 1, true), "can find the new deal")
    price = nil
    ctx.advance(15)
    ctx.eq(C.changes[1].kind, "gone", "next cycle finds no listings")
    ctx.eq(#ns.vendorPlan.picks, 0, "gone deal removed")
    ctx.eq(#C.changes, 1, "only the latest change for an item")
    price = 390
    ctx.advance(15)
    ctx.eq(C.changes[1].kind, "new", "returned listing is eligible again")
    ctx.eq(ns.vendorPlan.picks[1].profit, ctx.client == "forever" and 30 or 10, "returned listing uses the current price")
    price = 401
    ctx.advance(15)
    ctx.eq(C.changes[1].kind, "lost", "vendor opportunity expired")
    price = 400
    ctx.advance(15)
    ctx.eq(C.changes[1].kind, "drop", "cheaper but still unprofitable")
    ctx.eq(v.today.rows[1].open:IsShown(), false, "price drop alone is not a buy signal")
    H.page(ctx,v,1)
    ctx.eq(v.today.title:GetText(), "Today's trading plan", "can return to the dashboard")
    ctx.slash("/st")
    ctx.advance(16)
    ctx.eq(sent, 5, "hidden report pauses radar")
    ctx.fire("AUCTION_HOUSE_CLOSED")
    ctx.eq(C.radar, nil, "close cancels timer")
    ctx.eq(#C.changes, 0, "close clears changes")
end)

ct.test("QuickScan header distinguishes replies from sent queries and clears on stop", function(ctx)
    setup(ctx)
    local ns = ctx.ns
    ns.state.atAH = true
    ns.Core.ToggleWatch(4306)
    ns.db.names[4306] = "Silk Cloth"
    ns.Adapter.CheckItemLive = function() return true end
    ns.Adapter.CanLiveCheck = function() return true end
    ctx.slash("/st")
    local v = ns.View.report
    H.click(ctx,v.quickScanButton)
    local p = v.progress
    ctx.eq(p.label:GetText(), "Quick Scan 0/1", "no response yet")
    ctx.ok(p.frame:IsVisible() and p.track:IsVisible() and not p.fill:IsShown())
    ctx.ok(not v.progressText and not v.message:IsVisible(), "one progress label")
    local _,_,_,left=p.frame:GetPoint()
    local _,_,_,right=v.quickScanButton:GetPoint()
    ctx.ok(p.frame:GetHeight()<=32 and left+p.frame:GetWidth() < right)
    ctx.advance(3)
    ctx.eq(#ns.Core.changes, 0, "timeout is not a disappearance")
    ctx.eq(p.frame:IsVisible(), false, "ends after timeout")
    ctx.ok(v.message:IsVisible())
    H.click(ctx,v.quickScanButton)
    ctx.ok(p.frame:IsVisible(), "restart reuses the same controller")
    H.click(ctx,v.quickScanButton)
    ctx.eq(p.frame:IsVisible(), false, "stop clears indicator")
    ctx.eq(v.progressLabel,nil)
    ctx.eq(v.message:GetText(), "Quick scan stopped.")
    ns.Core.sweeping, ns.Core.scanned = true, 400
    v:DrawProgress()
    ctx.eq(p.label:GetText(), "Refreshing · 400 checked", "unknown total uses a count")
    ctx.ok(not p.track:IsShown() and not p.fill:IsShown())
    ns.Core.sweeping = false
end)

ct.test("QuickScan header reuses the meter across progress, opacity, resize and Finance history", function(ctx)
    setup(ctx)
    local ns = ctx.ns
    ctx.slash("/st")
    local v, C = ns.View.report, ns.Core
    C.verifying = {running=true, pos=2, queue={1,2,3,4}}
    v:DrawProgress()
    local p = v.progress
    local width = p.frame:GetWidth()
    ctx.eq(p.fill:GetWidth(),width / 4)
    local update, calls = p.Update, 0
    p.Update = function(...) calls=calls+1; return update(...) end
    C.verifying.pos=3
    v:DrawProgress()
    ctx.eq(calls,1)
    ctx.eq(p.label:GetText(),"Checking 2/4")
    ctx.eq(p.fill:GetWidth(),width / 2)
    ns.Settings.SetValue("bgAlpha", 0)
    v:DrawProgress()
    ctx.ok(p.label:IsVisible() and not p.fill:IsShown() and not p.track:IsShown())
    ns.Settings.SetValue("bgAlpha", 50)
    v:Layout(940,500)
    ctx.eq(v.progress,p)
    ctx.eq(p.frame:GetWidth(),v.message:GetWidth())
    ctx.ok(p.frame:GetWidth()~=width and p.fill:IsVisible())
    ctx.ok(math.abs(p.fill:GetAlpha() - 0.5) < 1/255, "track opacity within one byte")
    ctx.eq(p.fill:GetWidth(),p.frame:GetWidth()/2)
    v.page, v.summary, v.fullHistory="fin",true,true
    v:DrawProgress()
    ctx.ok(not p.frame:IsShown() and not v.message:IsVisible(),"Back owns the slot")
    v.fullHistory=false
    C.verifying=nil
    C.vendorLearn={running=true,pos=6,total=8}
    v:DrawProgress()
    ctx.eq(p.label:GetText(),"Vendor prices 5/8")
    C.vendorLearn=nil
    C.rebuilding=true
    v:DrawProgress()
    ctx.eq(p.label:GetText(),"Refreshing list…")
    ctx.ok(not p.track:IsShown() and not p.fill:IsShown())
    C.rebuilding=false
    v:DrawProgress()
    ctx.ok(not p.frame:IsShown() and v.message:IsVisible())
end)

ct.test("QuickScan header falls back on 14, incomplete providers and narrow widths", function(ctx)
    setup(ctx)
    local ns = ctx.ns
    ctx.slash("/st")
    local v = ns.View.report
    local stub,major = ns.Adapter.Resolve("LibStub"),"LibThatThat-1.0"
    local lib = ns.Libraries.Get(major)
    local create = lib.NewProgress
    ns.Core.vendorLearn={running=true,pos=2,total=4}
    stub.minors[major]=14
    v:DrawProgress()
    ctx.ok(not v.progress and v.message:IsVisible())
    ctx.eq(v.message:GetText(),"Vendor prices 1/4")
    stub.minors[major]=17
    lib.NewProgress=nil
    v:DrawProgress()
    ctx.ok(not v.progress and v.message:IsVisible())
    local partial
    lib.NewProgress=function(parent)
        partial=create(parent)
        partial.Update=nil
        return partial
    end
    v:DrawProgress()
    ctx.ok(not partial.frame:IsShown() and v.message:IsVisible())
    lib.NewProgress=create
    v:DrawProgress()
    ctx.ok(v.progress.frame:IsVisible() and not v.message:IsVisible())
    v:Layout(340,350)
    ctx.ok(v.message:GetWidth()>=60 and v.headerExtra>0 and v.progress.frame:IsVisible())
    v:Layout(620,350)
    ctx.ok(v.progress.frame:IsVisible() and not v.message:IsVisible())
    ns.Core.vendorLearn=nil
    v:DrawProgress()
    ctx.ok(v.message:IsVisible() and not v.progress.frame:IsVisible())
end)

ct.test("resale picks require clearing cheap units and covering fees at the next price", function(ctx)
    setup(ctx)
    local ns, id = ctx.ns, 7082
    local C, s = ns.Core, ns.db.settings
    s.flipQty, s.minProfit, s.minMarginBp = 9, 5000, 2000
    ns.db.names[id] = "Essence of Air"
    ns.OutsideData.Speed = function() return 157122 end
    ns.OutsideData.ListedQty = function() return 49 end
    H.history(ctx, {id}, 18800, 10)
    H.market(ctx, { [id] = 8722 }, { vendor = 0 })
    ns.state.atAH = true
    C.ToggleWatch(id)
    C.Sweep(); H.settle(ctx, ns)
    ctx.eq(#ns.plan.picks, 0, "historical target without live depth is not a pick")
    local nextPrice, tier, complete, own = 8925, 9, true, false
    ns.Adapter.CanLiveCheck = function() return true end
    if ctx.client == "forever" then
        C_AuctionHouse.HasFullCommoditySearchResults = function() return complete end
        C_AuctionHouse.GetNumCommoditySearchResults = function() return 3 end
        C_AuctionHouse.GetCommoditySearchResultInfo = function(_, i)
            if i == 1 then return { quantity = 40, unitPrice = nextPrice, containsOwnerItem = own } end
            return { quantity = i == 2 and 4 or tier - 4, unitPrice = 8722 }
        end
        C_AuctionHouse.SendSearchQuery = function(key) ctx.fire("COMMODITY_SEARCH_RESULTS_UPDATED", key.itemID) end
    else
        GetNumAuctionItems = function() return 3, complete and 3 or 60 end
        GetAuctionItemInfo = function(_, i)
            local qty = i == 1 and 40 or i == 2 and 4 or tier - 4
            local total = ns.Rules.Mul(i == 1 and nextPrice or 8722, qty)
            return "Essence of Air", nil, qty, 1, true, 1, nil, total, 1, total, 0, false, nil, own and ns.Adapter.PlayerName() or "Seller", nil, 0, id
        end
        QueryAuctionItems = function() ctx.fire("AUCTION_ITEM_LIST_UPDATE") end
    end
    local function check()
        ctx.ok(C.QuickScan(), "live scan started")
        ctx.advance(1)
    end
    check()
    local samples = ns.db.junkDepth[C.Today()]
    ctx.eq(#samples[id], 6, "three buyout listings with individual quantities")
    ctx.eq(samples[id][2], 40)
    ctx.eq(C.books[id].qty, 9, "all units at 87s22c counted")
    ctx.eq(C.books[id].nextPrice, 8925, "dozens remain at 89s25c")
    ctx.eq(#ns.plan.picks, 0, "next price loses money after fees")
    ctx.ok(C.flips[1].recovery, "requires a rebound")
    C.SetBuyMode("speculative")
    ctx.eq(#ns.specPlan.picks, 0, "known loss excluded from shopping lists")
    C.SetBuyMode("all")
    nextPrice = 10000
    check()
    ctx.eq(#ns.plan.picks, 0, "one gold is under the margin goal")
    nextPrice = 12000
    check()
    ctx.eq(ns.plan.picks[1].qty, 9, "profitable price after clearing all nine")
    ctx.eq(C.flips[1].sellUnit, 12000, "next offer caps the trend")
    ctx.eq(ns.plan.picks[1].depositBurn, 100, "estimated lost deposit")
    ctx.eq(ns.plan.picks[1].profit, 24002, "profit after 5 percent cut and relisting")
    tier = 10
    if ctx.client == "forever" then
        C_AuctionHouse.GetBrowseResults = function() return { { itemKey = { itemID = id }, totalQuantity = 50, minPrice = 8722 } } end
        ctx.fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
    else
        ctx.fire("AUCTION_ITEM_LIST_UPDATE")
    end
    ctx.eq(#ns.plan.picks, 0, "same minimum with more stock invalidates the pick immediately")
    tier = 9
    check()
    ns.Auctionator.SearchOne = function() return true, "searched" end
    ns.Report.Buy(C.flips[1], 9, "buy")
    ctx.ok(ns.db.flipPlan[id], "Find remembers the stack")
    tier = 10
    if ctx.client == "forever" then ctx.fire("COMMODITY_SEARCH_RESULTS_UPDATED", id)
    else ctx.fire("AUCTION_ITEM_LIST_UPDATE") end
    ctx.eq(ns.db.flipPlan[id], nil, "changed Find stack cancels the match")
    local sample = samples[id]
    ctx.eq(#sample,6,"same-day search replaced instead of accumulating")
    ctx.eq(sample[1],12000)
    tier, own = 9, true
    check()
    ctx.eq(samples[id],sample,"exclude own listings")
    ctx.eq(C.books[id], nil, "player auctions cannot set the exit")
    own, complete = false, false
    check()
    ctx.eq(samples[id],sample,"exclude partial searches")
    ctx.eq(#ns.plan.picks, 0, "incomplete search cannot prove the next price")
    complete, tier = true, 10
    check()
    ctx.eq(#ns.plan.picks, 0, "one more cheap unit prevents an immediate flip")
    tier = 9
    check()
    local row = C.flips[1]
    ctx.ok(row.pick, "pick active before expiry")
    ctx.advance(121)
    ctx.eq(#ns.plan.picks, 0, "pick expired")
    ctx.eq(ns.Report.Buy(row, 9, "buy"), "Listings changed. Run Quick Scan before buying.", "expired Find blocked")
end)

ct.test("QuickScan includes distinct bag items beyond the priority limit", function(ctx)
    setup(ctx)
    local ns, slots = ctx.ns, {}
    for i = 1, 31 do
        ns.db.names[40000 + i] = "Item " .. i
        slots[i] = { id = 40000 + i, count = 2 }
    end
    slots[32] = { id = 40001, count = 3 }
    ctx.character({ bags = { [0] = { size = 32, slots = slots } } })
    H.market(ctx, {})
    ns.db.names[4306] = "Silk Cloth"
    ns.Core.ToggleWatch(40001)
    ns.Core.ToggleWatch(4306)
    ctx.fire("AUCTION_HOUSE_SHOW")
    local before = ns.db.scan.time
    local ok, total = ns.Core.QuickScan()
    ctx.ok(ok, "scan started")
    ctx.eq(total, 32, "31 bag items plus one other pin")
    ctx.eq(ns.Core.quickScan.idList[32], 4306, "bags first")
    ns.Core.StopQuickScan()
    local _, count = ns.Core.QuickScan(nil, nil, nil, 4306)
    ctx.eq(count, 1, "explicit scan stays targeted")
    ctx.eq(ns.db.scan.time, before, "no full scan stamp")
end)
