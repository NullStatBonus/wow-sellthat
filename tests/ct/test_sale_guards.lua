-- One test for each check that stops a wrong merchant sale or a wrong sale record. Each test fails when its check is removed.
local ct = ...
local H = require("helpers")
local ID = 70001

local function gray(n, count) return { id = ID + n, quality = 0, count = count or 1 } end
local function green(id) return { id = id or ID, quality = 2, class = 7 } end

local function auto(ctx, items)
    local w = H.world(ctx, items)
    w.settings.autoSellGreys = true
    return w
end

-- Changes what the game answers for every bag slot.
local function slotInfo(change)
    local real = C_Container.GetContainerItemInfo
    C_Container.GetContainerItemInfo = function(bag, slot)
        local info = real(bag, slot)
        if info then change(info) end
        return info
    end
end

-- One stack bought to sell to a vendor for 100, at 50 each, with five price days at `price` and the same price today.
local function bought(ctx, price)
    local w = H.world(ctx, { green() })
    local ns, today, days = w.ns, w.ns.Core.Today(), {}
    ns.Flips.AddLot(ns.db.lots, { itemID = ID, owner = "Buyer", qty = 1, unit = 50, route = "vendor", time = ns.Core.Now() })
    for i = 5, 1, -1 do days[#days + 1] = { day = today - i, copper = price } end
    ns.db.prices[ID] = ns.Prices.Encode(days)
    w.quotes[ID] = { price, 0 }
    return w, days, today
end

ct.test("sale guard control: safe gray and white Junk sells", function(ctx)
    local w = auto(ctx, { gray(0), { id = ID + 1, quality = 1 } })
    w.run()
    ctx.eq(#w.sold, 2)
    ctx.eq(w.ns.Merchant.visit.autoCount, 2)
end)

-- A bait on the auction house must not release a stack that auctions pay more for.
ct.test("sale guard: a bait listing does not release a stack to the vendor", function(ctx)
    local w, _, today = bought(ctx, 600)
    local ns = w.ns
    w.quotes[ID] = { 50, 0 }
    local function tab(depth)
        ns.db.junkDepth[today] = { [ID] = depth }
        ns.Merchant.Close()
        ctx.fire("MERCHANT_CLOSED")
        local v = w.run()
        for _, name in ipairs({ "grey", "profit", "held" }) do
            for _, r in ipairs(v.groups[name]) do if r.itemID == ID then return name, r.warning, r.net end end
        end
    end
    local name, why, net = tab({ 50, 1, 600, 18 })
    ctx.eq(name, "held"); ctx.eq(why, "market"); ctx.ok(net > 100, "the next price counts")
end)

-- What may sell

ct.test("sale guard: an item staged for auction does not sell", function(ctx)
    local w = auto(ctx, { gray(0) })
    w.ns.Core.staged[ID] = { at = w.ns.Adapter.Clock() + 5, qty = 1 }
    w.run()
    ctx.eq(#w.sold, 0)
end)

ct.test("sale guard: a failed outside price lookup holds Junk", function(ctx)
    local w = auto(ctx, { gray(0) })
    w.ns.OutsideData.GreyQuote = function() return nil, true end
    w.run()
    ctx.eq(#w.sold, 0)
end)

ct.test("sale guard: Junk without a market signal is held", function(ctx)
    local w = auto(ctx, { gray(0) })
    w.ns.Rules.JunkSignal = function() return nil end
    w.run()
    ctx.eq(#w.sold, 0)
end)

ct.test("sale guard: an item that may be a tool is held", function(ctx)
    local w = auto(ctx, { { id = ID, quality = 1 } })
    C_Item.GetItemSpell = function() error("not ready") end
    w.run()
    ctx.eq(#w.sold, 0)
end)

ct.test("sale guard: a quest class item does not sell", function(ctx)
    local w = auto(ctx, { { id = ID, quality = 0, class = 12 } })
    w.run()
    ctx.eq(#w.sold, 0)
end)

ct.test("sale guard: an item with unknown binding does not sell", function(ctx)
    local w = auto(ctx, { gray(0) })
    slotInfo(function(info) info.isBound = nil end)
    w.run()
    ctx.eq(#w.sold, 0)
end)

ct.test("sale guard: a bound item is not a candidate and does not sell", function(ctx)
    local w = auto(ctx, { gray(0) })
    slotInfo(function(info) info.isBound = true end)
    ctx.eq(w.ns.Adapter.MerchantSlot(0, 1), nil)
    w.run()
    ctx.eq(#w.sold, 0)
end)

ct.test("sale guard control: a bought item is Profit when the vendor pays more", function(ctx)
    local v = bought(ctx, 60).run()
    ctx.eq(#v.groups.profit, 1)
end)

ct.test("sale guard: a higher price today keeps an item out of Profit", function(ctx)
    local w, days, today = bought(ctx, 60)
    days[#days + 1] = { day = today, copper = 500 }
    w.ns.db.prices[ID] = w.ns.Prices.Encode(days)
    w.quotes[ID] = nil -- a quote would replace today's stored price
    w.ns.OutsideData.FreshPrice = function() return 60 end
    local v = w.run()
    ctx.eq(#v.groups.profit, 0)
    ctx.eq(v.groups.held[1].net, 425)
end)

ct.test("sale guard: an auction net equal to the vendor price is not Profit", function(ctx)
    local w = bought(ctx, 100)
    w.slots[1].vendor = 85
    local v = w.run()
    ctx.eq(#v.groups.profit, 0)
    ctx.eq(v.groups.held[1].net, 85)
end)

ct.test("sale guard: one price day is too few, whatever the setting", function(ctx)
    local w, _, today = bought(ctx, 60)
    w.settings.minPoints = 1
    w.ns.db.prices[ID] = w.ns.Prices.Encode({ { day = today - 1, copper = 60 } })
    local v = w.run()
    ctx.eq(#v.groups.profit, 0)
    ctx.eq(v.groups.held[1].warning, "sparse")
end)

ct.test("sale guard: the cost of one bought item is not used for two stacks", function(ctx)
    local w = H.world(ctx, { green(), green() })
    w.ns.Flips.AddLot(w.ns.db.lots, { itemID = ID, owner = "Buyer", qty = 1, unit = 50, route = "vendor", time = w.ns.Core.Now() })
    local v, rows = w.run(), 0
    for _, tab in ipairs({ "profit", "held" }) do
        for _, r in ipairs(v.groups[tab]) do
            rows = rows + 1
            ctx.eq(r.costUnit, nil)
        end
    end
    ctx.eq(rows, 2)
end)

ct.test("sale guard: an incomplete bag read locks every stack", function(ctx)
    local w = H.world(ctx, { gray(0) })
    local real = w.ns.Adapter.BagStacks
    w.ns.Adapter.BagStacks = function(...) return (real(...)), false end
    local v = w.run()
    ctx.eq(#v.groups.grey, 0)
    ctx.eq(v.groups.held[1].lock, "unknown")
end)

-- A sale in progress

local function direct(ctx, change)
    local w = H.world(ctx, { gray(0, 3) })
    w.ns.state.atMerchant = true
    if change then change(w) end
    return w.ns.Adapter.SellBagSlot(0, 1, ID, 3), #w.sold
end

ct.test("sale guard: the last check refuses a locked slot, a changed count and combat", function(ctx)
    local ok, sold = direct(ctx, function() slotInfo(function(info) info.isLocked = true end) end)
    ctx.eq(ok, false, "locked")
    ctx.eq(sold, 0, "locked")
    ok, sold = direct(ctx, function() slotInfo(function(info) info.stackCount = 2 end) end)
    ctx.eq(ok, false, "changed count")
    ctx.eq(sold, 0, "changed count")
    ok, sold = direct(ctx, function(w) w.ns.Adapter.InCombat = function() return true end end)
    ctx.eq(ok, false, "combat")
    ctx.eq(sold, 0, "combat")
end)

ct.test("sale guard control: the last check sells an unchanged stack", function(ctx)
    local ok, sold = direct(ctx)
    ctx.ok(ok ~= false)
    ctx.eq(sold, 1)
end)

ct.test("sale guard: a shortcut for a changed stack does not sell", function(ctx)
    local w = bought(ctx, 60)
    local r = w.run().groups.profit[1]
    ctx.eq(w.ns.Merchant.Shortcut({ itemID = ID, bag = r.bag, slot = r.slot, count = r.count + 1 }), false)
    w.advance(2)
    ctx.eq(#w.sold, 0)
end)

ct.test("sale guard: an item added to an equipment set after the review does not sell", function(ctx)
    local w = H.world(ctx, { { id = ID, quality = 1, class = 4, subclass = 1, loc = "INVTYPE_CHEST" } })
    w.settings.junkGear = false
    local v, m = w.run(), w.ns.Merchant
    m.Select("held")
    ctx.eq(v.groups.held[1].warning, "equipment")
    m.Sell()
    ctx.eq(#v.pending, 1)
    C_EquipmentSet = { GetEquipmentSetIDs = function() return { 1 } end, GetItemIDs = function() return { [5] = ID } end }
    m.Confirm(v.pending)
    w.advance(3)
    ctx.eq(#w.sold, 0)
end)

ct.test("sale guard: an old confirmation does not sell another batch", function(ctx)
    local w = H.world(ctx, { gray(0), gray(1), { id = ID + 2, quality = 2, class = 0 } })
    local v, m = w.run(), w.ns.Merchant
    m.Select("grey")
    m.Sell()
    local old = v.pending
    ctx.eq(#old, 2)
    m.Select("held")
    m.Sell()
    ctx.ok(v.pending and v.pending ~= old)
    m.Confirm(old)
    w.advance(3)
    ctx.eq(#w.sold, 0)
end)

-- Sale records

ct.test("sale guard: a wrong payout is not recorded as the sale", function(ctx)
    local w = auto(ctx, { gray(0) })
    local use = C_Container.UseContainerItem
    C_Container.UseContainerItem = function(bag, slot) use(bag, slot); w.purse = w.purse - 60 end
    w.run()
    ctx.eq(#w.sold, 1)
    ctx.eq(w.ns.Merchant.visit.autoCount, 0)
end)

ct.test("sale guard: a moved stack is not recorded as sold", function(ctx)
    local w = auto(ctx, { gray(0) })
    C_Container.GetContainerNumSlots = function(bag) return bag == 0 and 4 or 0 end
    local moved
    C_Container.UseContainerItem = function(_, slot)
        if moved then return end
        moved = true
        w.slots[3], w.slots[slot] = w.slots[slot], nil
        w.purse = w.purse + 100
        ctx.fire("BAG_UPDATE_DELAYED")
    end
    w.run()
    ctx.eq(moved, true)
    ctx.eq(w.ns.Merchant.visit.autoCount, 0)
end)

ct.test("sale guard: unrelated gold is not recorded as a player sale", function(ctx)
    local w = H.world(ctx, { gray(0), gray(1) })
    w.settings.merchantLedger = true
    w.run()
    w.slots[1], w.purse = nil, w.purse + 5000
    ctx.fire("BAG_UPDATE_DELAYED")
    ctx.fire("PLAYER_MONEY")
    w.advance(5)
    ctx.eq(#w.ns.Merchant.visit.ledger, 0)
    ctx.eq(w.ns.Merchant.visit.received, 0)
end)
