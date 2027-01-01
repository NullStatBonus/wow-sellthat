-- The game hooks and the optional integrations, on both clients.
local ct = ...

local SILK = 4306

ct.test("the player's own post on Classic Era reaches the ledger", { clients = { "era" } }, function(ctx)
    ctx.fire("PLAYER_LOGIN")
    ctx.eq(#ctx.ns.state.hooks.posts > 0, true, "a post hook is installed")
    C_Item.GetItemInfo = function() return "Silk Cloth", nil, 1, 1, 0, "", "", 1, "", 134400, 461 end -- the client's vendor sell price
    ctx.mock("GetAuctionSellItemInfo", { returns = { "Silk Cloth", 1, 5, 1, true, 0, 0, 5, 5, SILK } })
    ctx.fire("NEW_AUCTION_UPDATE")
    ctx.ns.db.lots[1] = { itemID = SILK, qty = 10, unit = 700, time = ctx.ns.Core.Now(), flip = true }
    StartAuction(500, 1000, 3, 5, 2) -- two stacks of five, 24 hours
    ctx.eq(ctx.ns.ledger:Summary().open, 0, "nothing booked before the game confirms")
    ctx.fire("AUCTION_MULTISELL_UPDATE", 1, 2)
    ctx.fire("AUCTION_MULTISELL_UPDATE", 2, 2)
    local s = ctx.ns.ledger:Summary()
    ctx.eq(s.open, 2, "one posting per stack")
    ctx.eq(s.flip.open, 2, "the lot made them flip postings")
    local p = ctx.ns.db.ledger.postings[1]
    ctx.eq(p.basisUnit, 700, "basis is the purchase price")
    ctx.eq(p.buyout, 1000, "buyout as the player set it")
    ctx.ok(p.deposit ~= nil, "deposit estimated from the vendor price when the client gives none")
    ctx.eq(ctx.ns.db.lots[1] and ctx.ns.db.lots[1].reserved or 0, 10, "lot units reserved by the postings")
end)

ct.test("the player's own post on WoW Forever reaches the ledger", { clients = { "forever" } }, function(ctx)
    ctx.fire("PLAYER_LOGIN")
    ctx.eq(#ctx.ns.state.hooks.posts > 0, true, "a post hook is installed")
    ctx.character({ bags = { [0] = { slots = { [1] = { id = SILK, count = 8 } } } } })
    local location = ItemLocation:CreateFromBagAndSlot(0, 1)
    C_AuctionHouse.PostCommodity(location, 3, 8, 900)
    ctx.fire("AUCTION_HOUSE_AUCTION_CREATED", 1)
    local s = ctx.ns.ledger:Summary()
    ctx.eq(s.open, 1, "a commodity post is one posting")
    ctx.eq(ctx.ns.db.ledger.postings[1].buyout, 7200, "unit price times quantity, through Rules")
end)

ct.test("mail invoices are read through the guarded adapter", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    ctx.character({ mail = { { sender = "Auction House", subject = "Auction won: Silk Cloth", items = { { id = SILK, count = 4 } } },
        { sender = "Auction House", subject = "Auction expired: Silk Cloth", items = { { id = SILK, count = 4 } } },
        { sender = "Bob", subject = "hello" } } })
    ctx.mock("GetInboxInvoiceInfo", { returns = { "buyer", "Silk Cloth", "Seller", 12000, 12000, 0, 0 } })
    local m = ctx.ns.Adapter.InboxMail(1)
    ctx.eq(m.kind, "purchase", "invoice kind")
    ctx.eq(m.bid, 12000, "paid")
    ctx.eq(m.count, 4, "quantity from the attachment")
    ctx.eq(m.itemID, SILK, "item from the attachment link")
    ctx.mock("GetInboxInvoiceInfo", { returns = {} })
    local e = ctx.ns.Adapter.InboxMail(2)
    ctx.eq(e and e.kind, "expired", "an expired auction is found from the game's own subject text")
    ctx.eq(ctx.ns.Adapter.InboxMail(3), nil, "an ordinary mail is none of our business")
end)

ct.test("an expired auction loses its deposit in the ledger", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    ctx.ns.ledger:Post({ itemID = SILK, itemName = "Silk Cloth", qty = 4, buyout = 20000, basisUnit = 100, deposit = 60, house = "faction", time = 1 })
    local H = require("helpers")
    H.collect(ctx, { index = 1, kind = "expired", itemName = "Silk Cloth", count = 4, items = 1 }, "item")
    local s = ctx.ns.ledger:Summary()
    ctx.eq(s.matched, 1, "expiry matched")
    ctx.eq(s.realized, -60, "the deposit is lost")
end)

ct.test("an Auctionator error turns the integration off and nothing raises", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    Auctionator = { API = { v1 = { GetAuctionPriceByItemID = function() error("boom") end,
        GetAuctionAgeByItemID = function() return 0 end } } }
    ctx.ns.Integrations.Start()
    ctx.eq(ctx.ns.Integrations.Status("auctionator"), "working", "started")
    ctx.eq(ctx.ns.Auctionator.Price(SILK), nil, "the failing call gives nil")
    ctx.ok(ctx.ns.Integrations.Status("auctionator"):find("^failed: "), "turned off with the reason")
    ctx.eq(ctx.entry("failures"), "auctionator", "the failure is reported")
    ctx.eq(ctx.ns.Core.Sweep(), false, "no sweep after the failure")
end)

ct.test("Auctionator's RegisterForDBUpdate, when present, triggers a sweep", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local callback
    Auctionator = { API = { v1 = { RegisterForDBUpdate = function(_, fn) callback = fn end,
        GetAuctionPriceByItemID = function() return 10000 end, GetAuctionAgeByItemID = function() return 0 end } },
        Database = { db = { ["4306"] = {} } } }
    ctx.ns.Integrations.Start()
    ctx.eq(type(callback), "function", "callback registered")
    callback()
    ctx.eq(ctx.ns.db.scan.time, nil, "one fresh price is not a full scan: no scan time")
    ctx.ns.db.settings.scanMin = 1
    callback()
    ctx.eq(ctx.ns.db.scan.time ~= nil, true, "exact scan time kept")
    ctx.eq(#ctx.ns.db.prices[SILK] >= 2, true, "price recorded by the sweep")
end)

ct.test("KeepThat missing: nothing to detect, nothing raised", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    ctx.eq(ctx.entry("integration", "keepthat"), "not detected", "not detected")
    ctx.eq(ctx.ns.KeepThat.Hoard(SILK), nil, "cannot say")
end)

ct.test("the CheckThat entries return what the plan expects", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    ctx.eq(ctx.entry("budget", 1000000, 1000), 100000, "10% of 100g")
    ctx.eq(ctx.entry("budget", 999, 1000), 99, "rounded down")
    ctx.eq(ctx.entry("parseMoney", "12g 5s"), 120500, "money text")
    ctx.eq(ctx.entry("budgetDemo"), "picks:3;spent:18000;partial:2;over:0", "the guard on a fixed market")
    ctx.eq(ctx.entry("scanDue", 25), true, "a 25 hour scan is due")
    ctx.eq(ctx.entry("scanDue", 2), false, "a 2 hour scan is not")
    ctx.eq(ctx.entry("setting", "minprofit"), "10s 0c", "money setting: Starter on a new account")
    ctx.eq(ctx.entry("setting", "nonsense"), nil, "unknown key")
    ctx.eq(ctx.entry("failures"), "none", "none failed")
end)

ct.test("facts reach CheckThat only while a run is open", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    ctx.ns.CheckThat.Report("rows.qualifying", 1)
    ctx.same(ctx.reports(), {}, "no run, no fact")
    ctx.run("start", { plan = "SellThat" })
    ctx.ns.CheckThat.Report("rows.qualifying", 2)
    ctx.same(ctx.reports(), { "[SellThat] rows.qualifying=2" }, "run open, fact recorded")
end)

ct.test("entries register when CheckThat loads after SellThat", { checkThat = "late" }, function(ctx)
    ctx.fire("PLAYER_LOGIN")
    ctx.eq(ctx.ns.CheckThat.registered, #ctx.ns.CheckThat.ORDER, "every entry registered late")
end)

ct.test("everything works without CheckThat", { checkThat = "missing" }, function(ctx)
    ctx.fire("PLAYER_LOGIN")
    ctx.ns.CheckThat.Report("rows.qualifying", 1)
    ctx.ns.Core.Refresh()
    ctx.slash("/st get")
    ctx.slash("/st")
    ctx.eq(ctx.ns.Integrations.Status("checkthat"), "not detected", "not detected")
end)

ct.test("an older CheckThat without Commands still gets the entries and facts", { checkThat = { api = 3 } }, function(ctx)
    ctx.fire("PLAYER_LOGIN")
    ctx.eq(CheckThat.Commands, nil, "no Commands function")
    ctx.eq(ctx.ns.CheckThat.registered, #ctx.ns.CheckThat.ORDER, "every entry registered")
    ctx.run("start", { plan = "SellThat" })
    ctx.ns.CheckThat.Report("rows.qualifying", 2)
    ctx.same(ctx.reports(), { "[SellThat] rows.qualifying=2" }, "fact recorded")
    ctx.eq(ctx.entry("failures"), "none", "no failure")
end)

ct.test("settings survive a reload and bad values are refused", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    ctx.slash("/st set minmargin 45")
    ctx.slash("/st set budgetpercent 25")
    ctx.eq(ctx.ns.Slash.Run("set minmargin abc")[1]:find("^Wrong value%. Use ") ~= nil, true, "bad value refused")
    ctx.eq(ctx.ns.Slash.Run("set budgetpercent 150")[1]:find("^Wrong value%. Use ") ~= nil, true, "share above 100% refused")
    ctx.reload()
    ctx.fire("PLAYER_LOGIN")
    ctx.eq(ctx.ns.db.settings.minMarginBp, 4500, "margin kept")
    ctx.eq(ctx.ns.db.settings.budgetBp, 2500, "budget share kept")
end)

ct.test("gold by character: each character keeps its own daily close, the realm total carries them", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    ctx.character({ money = 5000 })
    local key = ctx.ns.Adapter.CharKey()
    local keys = ctx.ns.Finance.Keys(ctx.ns.db.money, ctx.ns.Adapter.RealmName())
    ctx.eq(#keys, 1, "one character recorded")
    local pts = ctx.ns.Finance.Balances(ctx.ns.db.money, keys, ctx.ns.Core.Today() - 1, ctx.ns.Core.Today())
    ctx.eq(pts[#pts].value, 5000, "the close")
    ctx.eq(pts[#pts].chars[1].key, key, "named")
end)

ct.test("the log and CheckThat name the trigger that started a sweep", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    -- The AH-open timer reads the scanned item's sell price, even in a trigger-only run.
    C_Item.GetItemInfo = function() return "Silk Cloth", nil, 1, 1, 0, "", "", 1, "", 134400, 461 end
    local callback
    Auctionator = { API = { v1 = { RegisterForDBUpdate = function(_, fn) callback = fn end,
        GetAuctionPriceByItemID = function() return 10000 end, GetAuctionAgeByItemID = function() return 0 end } },
        Database = { db = { ["4306"] = {} } } }
    ctx.ns.Integrations.Start()
    ctx.run("start", { plan = "SellThat" })
    local function count(text)
        local n = 0
        for _, line in ipairs(ctx.ns.db.log) do if line:match("^%d%d:%d%d:%d%d %[SellThat%] %[INFO%] (.+)$") == text then n = n + 1 end end
        return n
    end
    local function trigger() local out = {}
        for _, r in ipairs(ctx.reports()) do local v = r:match("sweep.trigger=(%a+)"); if v then out[#out + 1] = v end end
        return out
    end
    callback()
    ctx.eq(count("[sweep] started by scan-done callback"), 1, "callback logged")
    ctx.same(trigger(), { "callback" }, "fact")
    for _ = 1, 400 do ctx.advance(0.1); if not ctx.ns.Core.sweeping then break end end
    ctx.advance(2)
    ctx.ns.Core.sweeping = true -- a sweep is running: the request is coalesced
    ctx.ns.Core.Sweep("outside")
    ctx.ns.Core.sweeping, ctx.ns.Core.sweepAgain = false, false
    ctx.eq(count("[sweep] started by scan-done callback"), 1, "a coalesced request logs nothing")
    ctx.same(trigger(), { "callback" }, "and reports nothing")
    for _ = 1, 400 do ctx.advance(0.1); if not ctx.ns.Core.sweeping then break end end
    ctx.advance(2)
    ctx.ns.Core.OnAHOpen()
    ctx.eq(count("[sweep] started by AH open"), 0, "no new scan: no pass")
    ctx.ns.Core.sweptFor = nil
    ctx.ns.Core.OnAHOpen()
    ctx.eq(count("[sweep] started by AH open"), 1, "AH open logged")
    for _ = 1, 400 do ctx.advance(0.1); if not ctx.ns.Core.sweeping then break end end
    ctx.advance(2)
    ctx.ns.Slash.Run("scan")
    ctx.eq(count("[sweep] started by command"), 1, "command logged")
    local seen = trigger()
    ctx.eq(seen[#seen], "command", "the last fact is the command")
    ctx.ok(table.concat(seen, ","):find("ahopen", 1, true), "the AH open fact")
end)
