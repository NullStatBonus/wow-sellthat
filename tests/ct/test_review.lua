-- Review findings (docs/review-codex.md section 1) in the fake client, both clients: one scenario per finding.
-- ct.test
local ct = ...
local H = require("helpers")
local SILK = 4306

local function inbox(ctx)
    local box = {}
    ctx.ns.Adapter.InboxMail = function(i) return box[i] end
    ctx.ns.Adapter.InboxCount = function() return #box end
    return box
end

local function sale(n) return { kind = "sale", itemName = "Silk Cloth", bid = 1000, buyout = 1000, consignment = 50, deposit = 10, money = 960, count = n } end

ct.test("two identical sales collected one after the other at index 1 are two receipts", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local box = inbox(ctx)
    box[1], box[2] = sale(1), sale(1)
    ctx.ns.Core.OnMailTaken("money", 1)
    table.remove(box, 1); ctx.fire("MAIL_INBOX_UPDATE")
    ctx.ns.Core.OnMailTaken("money", 1) -- the second, identical mail moved to index 1
    table.remove(box, 1); ctx.fire("MAIL_INBOX_UPDATE")
    ctx.eq(ctx.ns.db.ledger.receipts.total, 2, "two collected mails, two receipts")
end)

ct.test("a refused take books nothing; the retry after a reload books the mail once", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local box = inbox(ctx)
    box[1] = sale(1)
    ctx.ns.Core.OnMailTaken("money", 1)
    ctx.fire("MAIL_FAILED")
    ctx.fire("MAIL_INBOX_UPDATE")
    ctx.eq(ctx.ns.db.ledger.receipts.total, 0, "refused: nothing booked")
    ctx.reload()
    ctx.fire("PLAYER_LOGIN")
    box = inbox(ctx)
    box[1] = sale(1)
    ctx.ns.Core.OnMailTaken("money", 1)
    ctx.ns.Core.OnMailTaken("money", 1) -- hooked twice before the inbox changed
    table.remove(box, 1); ctx.fire("MAIL_INBOX_UPDATE")
    ctx.fire("MAIL_INBOX_UPDATE")
    ctx.eq(ctx.ns.db.ledger.receipts.total, 1, "one receipt for the collected mail")
    -- a take that the inbox never shows is dropped after the time limit
    box[1] = sale(1)
    ctx.ns.Core.OnMailTaken("money", 1)
    ctx.advance(40)
    ctx.fire("MAIL_INBOX_UPDATE")
    ctx.eq(ctx.ns.db.ledger.receipts.total, 1, "an unconfirmed take is not booked")
    ctx.eq(#ctx.ns.Core.takes, 0, "and not kept")
end)

ct.test("two takes before one inbox update: the index shift is followed", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local box = inbox(ctx)
    box[1], box[2], box[3] = sale(1), { kind = "expired", itemName = "Wool Cloth", count = 2, items = 1 }, sale(1)
    ctx.ns.ledger:Post({ itemID = 2592, itemName = "Wool Cloth", qty = 2, buyout = 500, basisUnit = 1, deposit = 5, depositSource = "client", house = "faction", time = 1, owner = ctx.ns.Adapter.CharKey() })
    ctx.ns.Core.OnMailTaken("money", 1)
    ctx.ns.Core.OnMailTaken("item", 2)
    table.remove(box, 1); table.remove(box, 1)
    ctx.fire("MAIL_INBOX_UPDATE")
    ctx.eq(ctx.ns.db.ledger.receipts.total, 1, "the sale")
    ctx.eq(ctx.ns.ledger:Summary().matched, 1, "and the expiry")
end)

ct.test("a refused post books nothing; a partial multisell books only the stacks made", { clients = { "era" } }, function(ctx)
    ctx.fire("PLAYER_LOGIN")
    -- Supply the vendor price without decoding the item database in the confirmation handler.
    ctx.ns.Adapter.ItemInfo = function(id) if id == SILK then return "Silk Cloth", 150 end end
    ctx.mock("GetAuctionSellItemInfo", { returns = { "Silk Cloth", 1, 5, 1, true, 0, 0, 5, 5, SILK } })
    ctx.fire("NEW_AUCTION_UPDATE")
    ctx.ns.Flips.AddLot(ctx.ns.db.lots, { itemID = SILK, qty = 25, unit = 700, time = 1, owner = ctx.ns.Adapter.CharKey() })
    StartAuction(500, 1000, 3, 5, 1)
    ctx.fire("AUCTION_HOUSE_POST_ERROR")
    ctx.eq(#ctx.ns.db.ledger.postings, 0, "no posting")
    ctx.eq(ctx.ns.db.lots[1].reserved or 0, 0, "the basis stays")
    ctx.advance(2)
    StartAuction(500, 1000, 3, 5, 5)
    ctx.fire("AUCTION_MULTISELL_UPDATE", 1, 5)
    ctx.fire("AUCTION_HOUSE_AUCTION_CREATED", 1) -- another confirmation of the same stack is not a second stack
    ctx.fire("AUCTION_MULTISELL_UPDATE", 2, 5)
    ctx.fire("AUCTION_MULTISELL_FAILURE")
    ctx.eq(#ctx.ns.db.ledger.postings, 2, "two stacks made, two postings")
    ctx.eq(ctx.ns.db.lots[1].reserved, 10, "only their units are reserved")
    -- a short sell-slot tuple: no item ID, nothing booked, nothing raised
    ctx.mock("GetAuctionSellItemInfo", { returns = { "Silk Cloth", 1, 5 } })
    ctx.fire("NEW_AUCTION_UPDATE")
    ctx.advance(2)
    StartAuction(500, 1000, 3, 5, 1)
    ctx.fire("AUCTION_HOUSE_AUCTION_CREATED", 1)
    ctx.eq(#ctx.ns.db.ledger.postings, 2, "unknown item: not booked")
end)

ct.test("on Classic Era the deposit the purse paid replaces the estimate, and expiry loses exactly that", { clients = { "era" }, state = { money = 100000 } }, function(ctx)
    ctx.fire("PLAYER_LOGIN")
    C_Item.GetItemInfo = function() return "Silk Cloth", nil, 1, 1, 0, "", "", 1, "", 134400, 461 end -- the client's vendor sell price
    ctx.fire("AUCTION_HOUSE_SHOW")
    ctx.mock("GetAuctionSellItemInfo", { returns = { "Silk Cloth", 1, 5, 1, true, 0, 0, 5, 5, SILK } })
    ctx.fire("NEW_AUCTION_UPDATE")
    local bal = ctx.ns.db.money.chars[ctx.ns.Adapter.CharKey()].bal
    StartAuction(500, 1000, 3, 5, 1)
    ctx.fire("AUCTION_HOUSE_AUCTION_CREATED", 1)
    ctx.eq(ctx.ns.db.ledger.postings[1].depositSource, "estimate", "estimated at first")
    ctx.character({ money = bal - 75 })
    local p = ctx.ns.db.ledger.postings[1]
    ctx.eq(p.deposit, 75, "the purse paid 75c")
    ctx.eq(p.depositSource, "money", "from the gold change")
    ctx.fire("AUCTION_HOUSE_CLOSED")
    H.collect(ctx, { index = 1, kind = "expired", itemName = "Silk Cloth", count = 5, items = 1 }, "item")
    ctx.eq(p.realized, -75, "the loss is what was paid")
end)

ct.test("another character's return never expires this character's posting", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local other = ctx.ns.ledger:Post({ itemID = SILK, itemName = "Silk Cloth", qty = 5, buyout = 1000, basisUnit = 1, deposit = 5, depositSource = "client", house = "faction", time = 1, owner = "Other-Realm" })
    H.collect(ctx, { index = 1, kind = "expired", itemName = "Silk Cloth", count = 5, items = 1 }, "item")
    ctx.eq(ctx.ns.ledger:Find(other).status, "open", "the other character's posting stays open")
end)

ct.test("a purchase keeps the day it was bought, not the day its mail was opened", { clients = { "era" } }, function(ctx)
    local t = 100 * 86400 + 3600
    ctx.mock("GetServerTime", { returns = { t } })
    ctx.fire("PLAYER_LOGIN")
    ctx.mock("GetAuctionItemInfo", { returns = { "Silk Cloth", 1, 3, 1, true, 0, nil, 1, 1, 900, 0, nil, nil, "x", nil, 0, SILK } })
    PlaceAuctionBid("list", 1, 900)
    ctx.mock("GetServerTime", { returns = { t + 86400 } })
    H.collect(ctx, { index = 1, kind = "purchase", itemName = "Silk Cloth", bid = 900, buyout = 900, itemID = SILK, count = 3, items = 1 }, "item")
    ctx.eq(ctx.ns.db.lots[1].time, t, "the buy time")
    H.collect(ctx, { index = 1, kind = "purchase", itemName = "Silk Cloth", bid = 900, buyout = 900, itemID = SILK, count = 3, items = 1 }, "item")
    ctx.eq(ctx.ns.db.lots[2].time, nil, "a buy never seen: time unknown, not the mail day")
end)

ct.test("the invoice's own quantity is used; a money-only sale keeps an unknown quantity", { clients = { "forever" } }, function(ctx)
    ctx.fire("PLAYER_LOGIN")
    ctx.character({ mail = { { sender = "Auction House", subject = "Auction successful: Silk Cloth", money = 9000 } } })
    ctx.mock("GetInboxInvoiceInfo", { returns = { "seller", "Silk Cloth", "Buyer", 10000, 10000, 60, 500, 0, 0, 0, 20 } })
    ctx.eq(ctx.ns.Adapter.InboxMail(1).count, 20, "the invoice count")
    ctx.mock("GetInboxInvoiceInfo", { returns = { "seller", "Silk Cloth", "Buyer", 10000, 10000, 60, 500 } })
    ctx.eq(ctx.ns.Adapter.InboxMail(1).count, nil, "no count: unknown, not the header's attachment count")
end)

ct.test("an unknown auction house never inherits the previous visit's cut", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    ctx.mock("UnitFactionGroup", { returns = { "Alliance" } })
    ctx.fire("AUCTION_HOUSE_SHOW")
    ctx.eq(ctx.ns.Core.House(), "faction", "faction house")
    ctx.fire("AUCTION_HOUSE_CLOSED")
    ctx.eq(ctx.ns.Core.House(), nil, "cleared on close")
    ctx.mock("UnitFactionGroup", { returns = { nil } })
    ctx.fire("AUCTION_HOUSE_SHOW")
    ctx.eq(ctx.ns.Core.House(), nil, "unknown: worst case, not the last visit's 5%")
end)

ct.test("a PLAYER_MONEY that reads no change keeps the buy evidence for the debit", { state = { money = 100000 } }, function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns = ctx.ns
    local bal = ns.db.money.chars[ns.Adapter.CharKey()].bal
    ctx.fire("AUCTION_HOUSE_SHOW")
    ns.MoneyWatch.Evidence("buy")
    ctx.fire("PLAYER_MONEY") -- the old balance
    ctx.character({ money = bal - 900 })
    local today = ns.Core.Today()
    local s = ns.Finance.Sources(ns.db.money, { ns.Adapter.CharKey() }, today, today)
    local by = {}
    for _, r in ipairs(s.rows) do by[r.source] = r end
    ctx.eq(by.ahBuy.paid, 900, "the purchase")
    ctx.eq(by.other.paid, 0, "not Other")
end)

ct.test("a scan universe cut at the limit is partial, and exactly the limit is full", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local db = {}
    for i = 1, 8001 do db[tostring(i)] = {} end
    Auctionator = { API = { v1 = { GetAuctionPriceByItemID = function() return nil end, GetAuctionAgeByItemID = function() return 0 end } }, Database = { db = db } }
    ctx.ns.Integrations.Start()
    local ids, cut = ctx.ns.Auctionator.Universe()
    ctx.eq(#ids, 8000, "limit")
    ctx.eq(cut, true, "8,001 keys: cut")
    db["8001"] = nil
    ids, cut = ctx.ns.Auctionator.Universe()
    ctx.eq(cut, false, "8,000 keys: complete")
    db["8001"] = {}
    H.settle(ctx, ctx.ns); ctx.ns.Core.Sweep(); H.settle(ctx, ctx.ns)
    ctx.eq(ctx.ns.Core.coverage, "partial", "not labeled full")
end)

ct.test("a purse change re-plans the flips without a model refresh; only written searches are planned", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns = ctx.ns
    ctx.character({ money = 2000000 })
    H.history(ctx, { SILK }, 10000)
    H.market(ctx, { [SILK] = 5000 })
    H.tiers(ctx, { [SILK] = 5000 }, 5, 10000)
    -- Ten sales/day at a 25% share support five units over two days.
    ns.OutsideData.Speed = function(id) if id == SILK then return 10000 end end
    ns.OutsideData.ListedQty = function(id) if id == SILK then return 10 end end
    ns.db.settings.flipQty = 10
    ns.db.settings.minPoints, ns.db.settings.minProfit, ns.db.settings.minMarginBp, ns.db.settings.budgetBp = 3, 3000, 3000, 1000 -- an account saved before the Starter profile
    ns.Core.Sweep(); H.settle(ctx, ns)
    local before = ns.plan.picks[1] and ns.plan.picks[1].qty
    ctx.eq(before, 5, "two days of personal volume")
    local n, refresh = 0, ns.Core.Refresh
    ns.Core.Refresh = function() n = n + 1; return refresh() end
    ctx.character({ money = 800000 })
    ctx.advance(2)
    ctx.eq(n, 0, "no model refresh")
    ctx.eq(#ns.plan.picks, 0, "three affordable units cannot clear five cheap listings")
    ns.Core.Refresh = refresh
    -- an export whose name is not loaded writes nothing for it, and marks nothing
    ns.db.flipPlan = {}
    local itemName = ns.Core.ItemName
    ns.Core.ItemName = function() return nil end
    ns.Core.ExportList()
    ns.Core.ItemName = itemName
    ctx.eq(next(ns.db.flipPlan), nil, "a pick left out of the export is not planned")
    -- a mark older than a week does not make an ordinary purchase a flip
    ns.db.flipPlan[SILK] = { t = ns.Core.Now() - 8 * 86400, qty = 5, owner = ns.Adapter.CharKey() }
    ns.Core.RecordPurchase(SILK, 1, 100, "invoice", ns.Core.Now())
    ctx.eq(ns.db.lots[#ns.db.lots].flip, nil, "weeks later: not a flip")
end)

ct.test("a bag refresh does not re-rate cached flips", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns = ctx.ns
    ctx.character({ money = 1000000 })
    local ids, prices = {}, {}
    for i = 1, 50 do ids[i] = 30000 + i; prices[30000 + i] = 5000 end
    ns.db.settings.flipQty = 10
    H.history(ctx, ids, 10000)
    H.market(ctx, prices)
    ns.Core.Sweep(); H.settle(ctx, ns)
    ctx.ok(#ns.Core.flips > 0, "cached flips")
    local calls, stats = 0, ns.Confidence.Stats
    ns.Confidence.Stats = function(...) calls = calls + 1; return stats(...) end
    ctx.character({ bags = { [0] = { slots = { [1] = { id = SILK, count = 1 } } } } })
    ns.Core.Refresh()
    ns.Confidence.Stats = stats
    ctx.ok(calls <= 1, "only the bag row is rated")
end)

ct.test("a sweep asked for while the trim runs waits for it", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns = ctx.ns
    H.market(ctx, { [SILK] = 5000 })
    ns.Core.trimming = true
    ctx.eq(ns.Core.Sweep(), true, "accepted")
    ctx.eq(ns.Core.sweeping, nil, "but not started while the trim writes")
    ns.Core.trimming = false
    ns.db.agedDay = nil
    ns.Core.TrimPrices()
    H.settle(ctx, ns)
    ctx.eq(ns.Core.sweepAfterTrim, false, "it ran after the trim")
end)
