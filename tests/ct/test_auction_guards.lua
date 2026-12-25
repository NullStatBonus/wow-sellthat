-- One test for each check that stops a wrong cancel, posting or auction record. Each test fails when its check is removed.
local ct = ...
local SILK = 4306

-- The player's own auctions, through the API that this client has.
local function owned(ctx, list)
    ctx.fire("PLAYER_LOGIN")
    if ctx.client == "forever" then
        C_AuctionHouse.GetOwnedAuctions = function() return list end
        C_AuctionHouse.GetCancelCost = function() return 0 end
    else
        GetNumAuctionItems = function() return #list, #list end
        GetAuctionItemInfo = function(_, i)
            local a = list[i]
            return "Silk Cloth", nil, a.quantity, 1, true, 1, nil, 1, 1, a.buyoutAmount, a.bidAmount or 0, false, nil, "Me", nil,
                a.status, SILK
        end
    end
    return ctx.ns.Adapter.OwnedAuctions()
end

local function auction(id, change)
    local a = { auctionID = id, itemKey = { itemID = SILK }, quantity = 1, buyoutAmount = 1000, status = 0 }
    for k, v in pairs(change or {}) do a[k] = v end
    return a
end

ct.test("auction guard: only an open auction without a bid can be canceled", function(ctx)
    ctx.eq(#owned(ctx, { auction(1), auction(2) }), 2, "open auctions")
    ctx.eq(#owned(ctx, { auction(1, { status = 1 }), auction(2) }), 1, "one is sold")
    ctx.eq(#owned(ctx, { auction(1, { bidAmount = 500 }), auction(2) }), 1, "one has a bid")
end)

ct.test("auction guard: two possible costs give an unknown cost, not the wrong one", function(ctx)
    ctx.eq(#owned(ctx, { auction(1) }), 1)
    local ns, seen = ctx.ns, nil
    ns.Cancel.Evaluate = function(list) seen = list; return { cancel = {}, keep = {}, unknown = {} } end
    local function post(unit)
        ns.ledger:Post({ itemID = SILK, itemName = "Silk Cloth", qty = 1, buyout = 1000, basisUnit = unit, basisTotal = unit, time = 1 })
        ns.ActionRunner.CancelEval()
        return seen[1].basisUnit
    end
    ctx.eq(post(100), 100, "one match")
    ctx.eq(post(900), nil, "two matches")
end)

ct.test("auction guard: staging never takes the item the cursor holds", { clients = { "era" } }, function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local A, picks, held = ctx.ns.Adapter, 0, nil
    local shown = function() return true end
    A.env = {
        C_Container = { GetContainerItemInfo = function() return { itemID = SILK, stackCount = 2, isLocked = false } end,
            PickupContainerItem = function() picks = picks + 1 end },
        AuctionFrameAuctions = { IsVisible = shown }, AuctionsItemButton = { IsVisible = shown, Click = function() end },
        GetCursorInfo = function() if held then return "item", held end end, ClearCursor = function() end }
    held = 999
    A.StageForSale(SILK, 0, 1, 2)
    ctx.eq(picks, 0, "busy cursor")
    held = nil
    A.StageForSale(SILK, 0, 1, 2)
    ctx.ok(picks > 0, "empty cursor")
end)

ct.test("auction guard: one post through both hooked functions is recorded once", { clients = { "era" } }, function(ctx)
    ctx.fire("PLAYER_LOGIN")
    ctx.mock("GetAuctionSellItemInfo", { returns = { "Silk Cloth", 1, 1, 1, true, 0, 0, 1, 1, SILK } })
    ctx.fire("NEW_AUCTION_UPDATE")
    StartAuction(500, 1000, 3, 1, 1)
    PostAuction(500, 1000, 3, 1, 1)
    ctx.eq(#ctx.ns.Core.postings, 1)
end)

ct.test("auction guard: a purchase larger than the plan is not a vendor flip", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local C, ns = ctx.ns.Core, ctx.ns
    C.VendorSellPrice = function() return 400 end
    local function buy(qty)
        C.RememberPick({ itemID = SILK, qty = 3, route = "vendor", buyUnit = 208, sellUnit = 400, profit = 576 })
        C.RecordPurchase(SILK, qty, 208 * qty, "invoice", C.Now())
        return ns.Flips.VendorFlipQty(ns.db.lots, SILK, ns.Adapter.CharKey())
    end
    ctx.eq(buy(4), 0, "over the plan")
    ctx.eq(buy(3), 3, "the plan")
end)

ct.test("auction guard: gold spent long after a post is not its deposit", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local C, ns = ctx.ns.Core, ctx.ns
    local function post()
        C.OnPostRequested({ itemID = SILK, itemName = "Silk Cloth", qty = 1, buyout = 1000, deposit = 30 })
        C.OnPostConfirmed("created")
    end
    post()
    ctx.advance(31)
    C.OnDepositPaid(999)
    ctx.eq(ns.db.ledger.postings[1].deposit, 30)
end)

ct.test("auction guard: Sell next never offers an ignored item", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns = ctx.ns
    ns.rows = { { kind = "sell", itemID = SILK, shown = true, profit = 5 } }
    ctx.ok(ns.Core.NextSell())
    ns.db.ignored[SILK] = true
    ctx.eq(ns.Core.NextSell(), nil)
end)
