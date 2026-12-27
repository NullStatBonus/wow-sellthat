-- Ammo, reagents and profession items never sell on their own, in a batch or with the shortcut. Only a click on that
-- row sells one, except stacks bought to sell to a vendor.
-- covers: Supplies are kept
local ct = ...
local H = require("helpers")

local ARROW, THROWN, REAGENT, CLOTH, RECIPE, KIT, SPELL, GRAY, SHIRT =
    2512, 2947, 17020, 2589, 2553, 70020, 70021, 70022, 70023
local SUPPLIES = { ARROW, THROWN, REAGENT, CLOTH, RECIPE, KIT, SPELL }

local function supplies()
    return {
        { id = ARROW, quality = 1, class = 6, subclass = 2, loc = "INVTYPE_AMMO", count = 200 },
        { id = THROWN, quality = 1, class = 2, subclass = 16, loc = "INVTYPE_THROWN", count = 200 },
        { id = REAGENT, quality = 1, class = 5, subclass = 0 },
        { id = CLOTH, quality = 1, class = 7, subclass = 5, count = 20 },
        { id = RECIPE, quality = 1, class = 9, subclass = 6 },
        { id = KIT, quality = 1, class = 19, subclass = 0, loc = "INVTYPE_PROFESSION_TOOL" },
        { id = SPELL, quality = 1, class = 15, subclass = 1 },
    }
end

-- Two price days of one copper: auctions pay less than the merchant for everything.
local function worthless(w, ids)
    for _, id in ipairs(ids) do
        w.quotes[id] = { 1, 0 }
        w.ns.db.prices[id] = { w.ns.Core.Today() - 1, 1 }
    end
end

local function held(w, id)
    for _, r in ipairs(w.ns.Merchant.visit.groups.held) do if r.itemID == id then return r end end
end

ct.test("supplies: automatic Junk sales keep ammo, reagents and profession items", function(ctx)
    local items = supplies()
    items[#items + 1] = { id = GRAY, quality = 0 }
    items[#items + 1] = { id = SHIRT, quality = 1, class = 4, subclass = 1, loc = "INVTYPE_CHEST" }
    local w = H.world(ctx, items)
    w.settings.autoSellGreys, w.settings.junkWhites, w.settings.junkGear = true, true, true
    worthless(w, SUPPLIES)
    w.run(8)
    table.sort(w.sold)
    ctx.eq(table.concat(w.sold, ","), GRAY .. "," .. SHIRT, "only Junk sells")
    for _, id in ipairs(SUPPLIES) do
        local r = held(w, id)
        ctx.eq(r and r.warning, "supply", "held " .. id)
        ctx.eq(r.lock, nil, "its own Sell click stays possible")
    end
    ctx.ok(w.ns.Merchant.lastSummary:find("held_supply=7", 1, true), "the visit line counts them")
end)

ct.test("supplies: gray ammo is kept too", function(ctx)
    local w = H.world(ctx, { { id = ARROW, quality = 0, class = 6, subclass = 2, loc = "INVTYPE_AMMO" } })
    w.settings.autoSellGreys = true
    w.run(8)
    ctx.eq(#w.sold, 0)
    ctx.eq(held(w, ARROW).warning, "supply")
end)

ct.test("supplies: automatic sales without the window keep them", function(ctx)
    local w = H.world(ctx, supplies())
    w.settings.autoSellGreys, w.settings.junkGear, w.settings.merchantWindow = true, true, false
    worthless(w, SUPPLIES)
    w.run(8)
    ctx.eq(#w.sold, 0)
end)

ct.test("supplies: Sell All on Held leaves them out and one Sell click works", function(ctx)
    local w = H.world(ctx, supplies())
    w.run(8)
    local m = w.ns.Merchant
    m.Select("held")
    ctx.eq(#m.Selection(m.visit), 0)
    m.Sell()
    w.advance(5)
    ctx.eq(#w.sold, 0)
    m.visit.detail = held(w, ARROW)
    w.ns.MerchantUI.Draw(m.visit)
    ctx.eq(w.ns.MerchantUI.status:GetText(), "Click Sell only if you no longer need it.")
    m.Sell(held(w, ARROW))
    w.advance(5)
    ctx.eq(table.concat(w.sold, ","), tostring(ARROW))
end)

-- Cloth bought under the vendor price, with prices that would admit it to Profitable.
local function bought(ctx, route)
    local w = H.world(ctx, { { id = CLOTH, quality = 1, class = 7, subclass = 5 } })
    local ns, days = w.ns, {}
    ns.Flips.AddLot(ns.db.lots, { itemID = CLOTH, owner = "Buyer", qty = 1, unit = 50, route = route, time = ns.Core.Now() })
    for i = 5, 1, -1 do days[#days + 1] = { day = ns.Core.Today() - i, copper = 60 } end
    ns.db.prices[CLOTH] = ns.Prices.Encode(days)
    w.quotes[CLOTH] = { 60, 0 }
    w.run(8)
    return w
end

ct.test("supplies: materials bought for a profession are not offered as Profitable", function(ctx)
    local w = bought(ctx, nil)
    ctx.eq(#w.ns.Merchant.visit.groups.profit, 0)
    ctx.eq(held(w, CLOTH).warning, "supply")
end)

ct.test("supplies: materials bought to sell to a vendor stay in Profitable", function(ctx)
    local w = bought(ctx, "vendor")
    ctx.eq(#w.ns.Merchant.visit.groups.profit, 1)
end)
