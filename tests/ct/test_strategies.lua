-- The default strategies in the fake client (docs/ah-strategies.md): no vendor flips from Auctionator's merchant price, the sale-speed gate, steady bulk sellers first, and the suggested price on a Sell row.
local ct = ...
local H = require("helpers")

local function setup(ctx, money)
    ctx.fire("PLAYER_LOGIN")
    ctx.character({ money = money or 100000000 })
    local s = ctx.ns.db.settings
    s.house, s.scanMin, s.flipQty, s.minPoints, s.minProfit, s.minMarginBp, s.budgetBp = "faction", 1, 3, 3, 100, 0, 10000
end

local function rowFor(ctx, id)
    for _, r in ipairs(ctx.ns.Core.flips or {}) do if r.itemID == id then return r end end
end

ct.test("Auctionator's vendor cache holds merchant buy prices: SellThat never reads it and never flips from it", function(ctx)
    setup(ctx)
    ctx.ns.db.settings.minPoints = 1
    -- Bauxite: listed at 2s 94c, a black market merchant sells it for 20g, so Auctionator's vendor cache says 200000
    local au = H.market(ctx, { [1000] = 294 }, { vendor = function() return nil end, merchantBuy = 200000 })
    ctx.ns.Core.Sweep()
    ctx.eq(au.reads.vendor, 0, "SellThat never calls GetVendorPriceByItemID")
    ctx.eq(rowFor(ctx, 1000), nil, "no flip row, and so no vendor-route row, from the merchant price")
    for _, r in ipairs(ctx.ns.Core.flips or {}) do ctx.ok(r.route ~= "vendor" and not r.qualifies, "no vendor-route flip qualifies") end
    ctx.eq(#ctx.ns.plan.picks, 0, "nothing is planned")
    -- a vendor price from the client's item info does not make the sweep a vendor flipper either: it never asks for it
    ctx.ns.Core.Sweep()
    ctx.eq(au.reads.vendor, 0, "still no read after a second sweep")
end)

ct.test("the sale-speed gate: preset price days, or your own sales", function(ctx)
    setup(ctx)
    local A, B, C = 1001, 1002, 1003
    local today, ledger = ctx.ns.Core.Today(), ctx.ns.ledger
    -- Under Starter (minPoints = 3), 3 price days pass without waiting for 10 days.
    H.history(ctx, { A }, 10000, 9) -- nine days and today: ten price days
    H.history(ctx, { B, C }, 10000, 8) -- eight days and today: nine price days
    H.market(ctx, { [A] = 5000, [B] = 5000, [C] = 5000 })
    ctx.ns.Core.Sweep()
    ctx.ok(rowFor(ctx, B) ~= nil, "Starter preset (3 days) passes with 9 price days")

    -- With minPoints = 10 (and 2 older days outside the 14d window so trends exist), 9 days in 14d is hidden unless own sales pass.
    ctx.ns.db.settings.minPoints, ctx.ns.db.settings.windowDays = 10, 30
    for _, id in ipairs({ A, B, C }) do
        ctx.ns.Core.Observe(id, today - 20, 10000)
        ctx.ns.Core.Observe(id, today - 19, 10000)
    end
    local when = (today - 1) * 86400 + 100
    ledger:Post({ itemID = C, itemName = "Own C", qty = 2, buyout = 900, basisUnit = 1, deposit = 5, house = "faction", time = when })
    ledger:Sale({ mailKey = "c1", itemName = "Own C", bid = 900, buyout = 900, consignment = 45, qty = 2, time = when })
    for _ = 1, 2 do ledger:Expire(ledger:Post({ itemID = C, itemName = "Own C", qty = 1, buyout = 800, basisUnit = 1, deposit = 5, house = "faction", time = when }), when) end
    ctx.ns.Core.Sweep()
    local a, b, c = rowFor(ctx, A), rowFor(ctx, B), rowFor(ctx, C)
    ctx.ok(a ~= nil, "ten price days pass")
    ctx.eq(a.speed.source, "days", "the speed is unknown, from price days")
    ctx.eq(a.speed.soldPerDayMilli, nil, "unknown speed is nil, never 0")
    ctx.eq(b, nil, "nine price days and no sales data: hidden")
    ctx.ok(c ~= nil, "own sales of 2 units in 3 auctions pass with nine price days")
    ctx.eq(c.speed.source, "own", "own source")
    ctx.eq(c.speed.soldPerDayMilli, 142, "0.14 sold per day")
    ctx.eq(ctx.ns.Rows.Speed(c), "Sale speed: 0.14 sold per day, from your own auctions.", "the row says so")
    ctx.eq(ctx.ns.Rows.Speed(a), "Unverified demand: no sales velocity yet. Capped at 1 unit to protect your gold.", "unverified demand stands out clearly")
    -- 1 unit sold in 3 auctions is under 0.1 a day: hidden even with plenty of price days
    ledger.s.postings[1].qty = 1
    ctx.ns.Core.Sweep()
    ctx.eq(rowFor(ctx, C), nil, "under 0.1 sold a day: hidden")
end)

ct.test("Buy picks without a known vendor price are unscored and go to the largest profit", function(ctx)
    setup(ctx)
    ctx.ns.OutsideData.Speed = function() return 5000 end
    local X, Y, Z = 2001, 2002, 2000
    H.history(ctx, { X, Y, Z }, 10000, 10)
    H.tiers(ctx, { [X] = 5000, [Y] = 4000, [Z] = 5000 }, 1, 10000)
    H.market(ctx, { [X] = 5000, [Y] = 4000, [Z] = 5000 }, { vendor = function() return nil end }) -- the client has no sell price cached
    ctx.ns.Core.Sweep()
    local x, y, z = rowFor(ctx, X), rowFor(ctx, Y), rowFor(ctx, Z)
    ctx.ok(y.profit > x.profit, "Y has the larger profit")
    ctx.eq(x.riskBp, nil, "the deposit is unknown without a vendor price: no score, never 0")
    ctx.eq(z.riskBp, nil, "same for Z")
    local ids = {}
    for _, p in ipairs(ctx.ns.plan.picks) do ids[#ids + 1] = p.itemID end
    ctx.eq(table.concat(ids, ","), "2002,2000,2001", "unscored picks go by profit, then item ID")
end)

ct.test("a Sell row shows the suggested price in the sell bar and the detail, and holds on a crash", function(ctx)
    local SILK = 4306
    ctx.fire("PLAYER_LOGIN")
    ctx.ns.db.settings.house, ctx.ns.db.settings.scanMin = "faction", 1
    H.history(ctx, { SILK }, 10000)
    H.market(ctx, { [SILK] = 10000 })
    ctx.character({ money = 1000000, bags = { [0] = { slots = { [1] = { id = SILK, count = 20 } } } } })
    ctx.ns.Core.Sweep()
    local c = ctx.ns.SellBar.Content()
    ctx.ok(c.row ~= nil and c.row.suggest ~= nil, "the sell row has a suggestion")
    ctx.eq(c.row.suggest.unit, 9999, "one copper under the lowest price")
    ctx.ok(c.badges:find("Suggested price " .. ctx.ns.Format.Coins(9999) .. " each", 1, true), "the sell bar shows it: " .. tostring(c.badges))
    local e = { row = c.row, qty = 20, profit = "x", margin = "y", level = "medium", confText = "Medium" }
    local text = ctx.ns.Rows.Detail(e, { settings = ctx.ns.db.settings, house = "faction" }, { name = "Silk", quality = "Common", obs = {}, dateText = tostring })
    ctx.ok(text:find("SellThat does not post.", 1, true), "the detail shows it and says nothing is posted")
    -- a crash: the lowest price is under 85% of the trend; held back from NextSell and placed in the Hold group
    H.market(ctx, { [SILK] = 5000 })
    ctx.ns.Core.Sweep()
    c = ctx.ns.SellBar.Content()
    ctx.eq(c.row, nil, "a crashed stack is held back from automatic Sell next")
    local held
    for _, r in ipairs(ctx.ns.rows or {}) do if r.kind == "sell" and r.itemID == SILK then held = r end end
    ctx.ok(held ~= nil and held.suggest ~= nil, "the row still exists with a suggestion")
    ctx.eq(held.suggest.action, "hold", "a crash is held")
    ctx.eq(ctx.ns.Rows.SellGroup(held), "hold", "placed in the dedicated Hold group")
    local reason = ctx.ns.Rows.Reason(held, ctx.ns.db.settings)
    ctx.ok(reason:find("Hold:", 1, true) ~= nil, "the Hold reason explains the dip: " .. tostring(reason))
end)
