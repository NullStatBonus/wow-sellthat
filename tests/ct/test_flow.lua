-- The flip loop end to end in the fake client: scan, budget, list, purchase, post, sale.
local ct = ...
local H = require("helpers")

local SILK, LINEN = 4306, 2589
local lists

local function auctionator(prices, ages)
    lists = {}
    Auctionator = { API = { v1 = {
        GetAuctionPriceByItemID = function(_, id) return prices[id] end,
        GetAuctionAgeByItemID = function(_, id) return ages[id] end,
        GetVendorPriceByItemID = function() return 10 end,
        ConvertToSearchString = function(_, term) return term.searchString .. "|" .. tostring(term.quantity) end,
        CreateShoppingList = function(_, name, searches) lists[name] = searches end,
    } }, Database = { db = { [tostring(SILK)] = {}, [tostring(LINEN)] = {} } } }
end

-- Ten days of history at 100 silver, so a trend exists with enough price days for Medium confidence; today's
-- price is the buy price.
local function history(ctx, id)
    local today = ctx.ns.Core.Today()
    local flat = {}
    for d = 10, 1, -1 do flat[#flat + 1] = today - d; flat[#flat + 1] = 10000 end
    ctx.ns.db.prices[id] = flat
end

local function setup(ctx, money, buy)
    ctx.fire("PLAYER_LOGIN")
    ctx.character({ money = money })
    auctionator({ [SILK] = buy or 5000, [LINEN] = 9000 }, { [SILK] = 0, [LINEN] = 0 })
    ctx.ns.Integrations.Start()
    ctx.ns.db.settings.scanMin, ctx.ns.db.settings.flipQty = 1, 3
    ctx.ns.db.settings.minPoints, ctx.ns.db.settings.minProfit, ctx.ns.db.settings.minMarginBp, ctx.ns.db.settings.budgetBp = 3, 3000, 3000, 1000 -- an account saved before the Starter profile
    ctx.ns.OutsideData.Speed = function(id) if id == SILK then return 6000 end end
    ctx.ns.OutsideData.ListedQty = function(id) if id == SILK then return 3 end end
    require("helpers").tiers(ctx, { [SILK] = buy or 5000 }, 3, 10000)
    history(ctx, SILK)
    history(ctx, LINEN)
end

ct.test("a scan becomes a plan within budget and an Auctionator list", function(ctx)
    setup(ctx, 1000000)
    ctx.run("start", { plan = "SellThat" })
    ctx.eq(ctx.ns.Core.Sweep(), true, "sweep ran")
    local plan = ctx.ns.plan
    ctx.eq(#plan.picks, 1, "one flip qualifies (linen's margin is too low)")
    ctx.eq(plan.picks[1].itemID, SILK, "silk")
    ctx.eq(plan.picks[1].qty, 3, "quantity from the setting")
    ctx.eq(plan.budget, 100000, "10% of 100g")
    ctx.eq(#lists["SellThat: Flips"], 1, "list written after the scan")
    ctx.ok(lists["SellThat: Flips"][1]:find("|3", 1, true), "the search carries the quantity")
    ctx.eq(ctx.ns.state.listCount, 1, "list count kept")
    local saved = ctx.ns.db.trades[1]
    ctx.eq(saved.action, "auto", "saved list origin")
    ctx.eq(saved.buyUnit, 5000, "saved price")
    ctx.eq(saved.lowQty, 3, "competing quantity")
    ctx.eq(saved.nextPrice, 10000, "next offer")
    ctx.eq(saved.profit, plan.picks[1].profit, "original projected return")
    ctx.eq(saved.cutUnit, ctx.ns.Rules.CutCeil(saved.target, saved.cutBp), "original fee")
    local reports = table.concat(ctx.reports(), ";")
    ctx.ok(reports:find("list.searches=1", 1, true), "fact for the list")
    ctx.ok(reports:find("sweep.fresh=2", 1, true), "fact for the sweep")
end)

ct.test("the plan never spends more than the budget", function(ctx)
    setup(ctx, 100000) -- 20% of the 10000 scan budget cannot cover one silk
    ctx.ns.Core.Sweep()
    ctx.eq(#ctx.ns.plan.picks, 0, "nothing fits")
    ctx.eq(ctx.ns.plan.spent, 0, "nothing spent")
    ctx.slash("/st set budgetcopper 8g")
    ctx.eq(ctx.ns.plan.budget, 80000, "explicit budget replaces the share")
    ctx.eq(#ctx.ns.plan.picks, 1, "now one fits")
    ctx.eq(ctx.ns.plan.picks[1].qty, 3, "three silk at 5000 fit the 16000 cap")
    ctx.slash("/st set minprofit 1s")
    ctx.slash("/st set budgetcopper 30000c")
    ctx.eq(#ctx.ns.plan.picks, 0, "buying one leaves two cheaper competitors")
    ctx.ok(ctx.ns.plan.spent <= 6000, "never above the budget")
    ctx.slash("/st set budgetcopper off")
    ctx.eq(ctx.ns.db.settings.budgetCopper, nil, "explicit budget cleared")
end)

ct.test("unknown gold suggests no flips", function(ctx)
    setup(ctx, 1000000)
    ctx.mock("GetMoney", { returns = { "x" } })
    ctx.ns.Core.Sweep()
    ctx.eq(#ctx.ns.plan.picks, 0, "no budget, no picks")
    ctx.eq(ctx.ns.plan.reason, "unknown gold", "reason kept")
end)

ct.test("a bought flip reaches the bags, is posted and sold: the loop closes", function(ctx)
    setup(ctx, 1000000)
    ctx.ns.Core.Sweep() -- plans silk and writes the list
    local mail
    local inbox = {}
    ctx.ns.Adapter.InboxMail = function(i) return inbox[i] end
    ctx.ns.Adapter.InboxCount = function() return #inbox end
    -- 1. the purchase invoice: 3 silk for 150 silver in all, the item taken from the mail.
    mail = { index = 1, kind = "purchase", itemName = "Silk Cloth", bid = 15000, buyout = 15000, itemID = SILK, count = 3, items = 1 }
    inbox[1] = mail
    ctx.ns.Core.OnMailTaken("item", 1)
    ctx.ns.Core.OnMailTaken("item", 1) -- the same take again before the inbox changed
    ctx.eq(#ctx.ns.db.lots, 0, "nothing booked before the inbox shows the take")
    inbox[1] = nil
    ctx.fire("MAIL_INBOX_UPDATE")
    ctx.eq(#ctx.ns.db.lots, 1, "one lot, counted once")
    ctx.eq(ctx.ns.db.lots[1].unit, 5000, "unit cost")
    ctx.eq(ctx.ns.db.lots[1].flip, true, "tagged as a flip: it was on the plan")
    -- 2. the items reach the bags: a sell opportunity with the purchase as the basis.
    ctx.character({ bags = { [0] = { slots = { [1] = { id = SILK, count = 3 } } } } })
    ctx.ns.db.settings.house = "faction"
    auctionator({ [SILK] = 10000, [LINEN] = 9000 }, { [SILK] = 0, [LINEN] = 0 }) -- the next scan: the market recovered
    ctx.ns.Integrations.Start()
    local notice
    local show = ctx.ns.Notices.Show
    ctx.ns.Notices.Show = function(...) notice = { ... }; return show(...) end
    ctx.ns.Core.Sweep()
    local row
    for _, r in ipairs(ctx.ns.rows) do if r.kind == "sell" and r.itemID == SILK then row = r end end
    ctx.eq(row.bought, true, "bought flag")
    ctx.eq(row.basisSource, "purchase", "basis is what was paid")
    ctx.eq(row.depositBurn, 270, "estimated relist cost from market sales")
    ctx.eq(row.profit, 13230, "(9500 - 5000) x 3 less estimated relisting")
    ctx.eq(notice and notice[1], "flip_arrived", "the player is told")
    ctx.eq(notice[4], "From your flips. Open the auction house to sell it.")
    -- 3. the player posts the stack for 300 silver.
    ctx.ns.Core.OnPosted({ itemID = SILK, itemName = "Silk Cloth", qty = 3, stacks = 1, buyout = 30000, hours = 24, deposit = 20 })
    ctx.eq(ctx.ns.Flips.Basis(ctx.ns.db.lots, SILK, ctx.ns.Adapter.CharKey()), nil, "lot reserved by the posting")
    local s = ctx.ns.ledger:Summary()
    ctx.eq(s.open, 1, "one open posting")
    ctx.eq(s.flip.open, 1, "it closes a flip")
    -- 4. the sale invoice: 300 silver, cut 15 silver.
    mail = { index = 1, kind = "sale", itemName = "Silk Cloth", bid = 30000, buyout = 30000, consignment = 1500, deposit = 20, count = 3, money = 28520 }
    inbox[1] = mail
    ctx.ns.Core.OnMailTaken("money", 1)
    inbox[1] = nil
    ctx.fire("MAIL_INBOX_UPDATE")
    ctx.eq(ctx.ns.db.lots[1] and ctx.ns.db.lots[1].qty or 0, 0, "lot used up by the sale")
    s = ctx.ns.ledger:Summary()
    ctx.eq(s.flip.matched, 1, "flip matched")
    ctx.eq(s.flip.projected, 13500, "projected 30000 - 1500 - 15000")
    ctx.eq(s.flip.realized, 13500, "realized from the invoice")
    local mine = ctx.ns.Finance.Flips(ctx.ns.ledger, { ctx.ns.Adapter.CharKey() }, ctx.ns.Core.Today(), ctx.ns.Core.Today())
    ctx.eq(mine.flip.matched, 1, "the finance view's filter finds the flip for this character and today")
    ctx.eq(mine.flip.realized, 13500, "with the realized profit")
    local ns = ctx.ns
    ctx.eq(ns.db.ledger.postings[1].strategy, "outside", "market evidence follows the lot through sale")
    ctx.slash("/st")
    local v = ns.View.report
    ctx.eq(v:Realized7d({ns.Adapter.CharKey()}, ns.Core.Today()), 13500, "seven-day card counts actual flip results")
    H.page(ctx,v,5)
    v:FullHistory(true)
    local found
    for _, e in ipairs(v.finList.entries) do
        if e.text == "Market sales" and e.cols[1] == "1" then found = true end
    end
    ctx.ok(found, "Finance groups the sale by strategy")
    H.page(ctx,v,1)
    ctx.eq(v.page, "today", "Today stays accessible from Finance")
end)

ct.test("a purchase can be recorded by hand", function(ctx)
    setup(ctx, 1000000)
    local out = ctx.ns.Slash.Run("bought " .. SILK .. " 4 3g")
    ctx.eq(ctx.ns.db.lots[1].unit, 7500, "3g for 4 is 75 silver each")
    ctx.ok(out[1]:find("Recorded 4"), "confirmation")
    ctx.eq(ctx.ns.Slash.Run("bought nonsense")[1]:find("Use:") ~= nil, true, "bad input explained")
end)

ct.test("without Auctionator nothing breaks and nothing is invented", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    ctx.eq(ctx.ns.Core.Sweep(), false, "no sweep without prices")
    ctx.eq(#ctx.ns.plan.picks, 0, "no flips")
    local out = ctx.ns.Slash.Run("list")
    ctx.ok(out[1]:find("not written"), "list says why")
    ctx.slash("/st")
    ctx.eq(ctx.ns.Window.IsShown(), true, "window opens")
end)
