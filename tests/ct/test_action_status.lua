local ct = ...
local H = require("helpers")
local BAR, CLOTH = 12360, 4306

local function button(ctx,b)
    return ctx.ns.Widgets.Control(b).buttons[1]
end

local function market(ctx)
    local ns = ctx.ns
    ctx.fire("PLAYER_LOGIN")
    ctx.character({money=100000000, bags={[0]={slots={{id=BAR, count=20}}}}})
    ns.db.settings.house, ns.db.settings.scanMin = "faction", 1
    local prices = {[BAR]=10000,[CLOTH]=5000}
    H.history(ctx, {BAR,CLOTH}, 10000, 30)
    H.tiers(ctx, prices, 1, 10000)
    H.market(ctx, prices)
    ns.OutsideData.Speed = function() return 5000 end
    ns.Core.Sweep()
    ns.state.atAH = true
    ns.View.Mount(UIParent, "ah", 0, 0, 832, 447)
    local view = ns.View.Report()
    view:SetPage("sell")
    return ns, view
end

local function row(view)
    for _, r in ipairs(view.oppList.rows) do
        if r.entry and r.entry.itemID == view.detailID and r.action:IsVisible() then return r end
    end
end

ct.test("action status preserves prices and blocks changed quotes on shared Sell", function(ctx)
    local ns, view = market(ctx)
    local calls = 0
    ns.Adapter.StageForSale = function() calls = calls + 1; return 20 end
    local action = row(view).action
    local price = view.detailPrices:GetText()
    ctx.ok(price ~= "")
    ns.Core.Observe(BAR,ns.Core.Today(),11000)
    ctx.click(button(ctx,action))
    ctx.eq(calls, 0)
    ctx.eq(button(ctx,action):IsEnabled(), false)
    view:SetPage("fin")
    view:SetPage("sell")
    ctx.eq(view.detailID, BAR)
    ctx.eq(view.detailPrices:GetText(), price)
    local text = view.detailStatus.message
    ctx.ok(text:IsVisible() and text:GetText():find("Run Quick Scan",1,true), "warning stays visible")
    view:Key("ENTER")
    ctx.eq(calls, 0)
    ns.Core.Refresh()
    view:Redraw()
    ctx.click(button(ctx,row(view).action))
    ctx.eq(calls, 1, "one request")
    ctx.eq(button(ctx,row(view).action):IsEnabled(), false)
    ctx.ok(text:GetText():find("already staged",1,true))
    ctx.eq(#ns.ledger.s.postings,0)
end)

ct.test("action status checks Find before opening Auctionator", function(ctx)
    local ns, view = market(ctx)
    view:SetPage("buy")
    local calls = 0
    ns.Auctionator.SearchOne = function() calls = calls+1; return true, "searched" end
    ctx.click(button(ctx,row(view).action))
    ctx.eq(calls,1)
    ctx.ok(view.detailStatus.message:GetText():find("Check the live price",1,true))
    ns.Core.Observe(CLOTH,ns.Core.Today(),8000)
    ctx.click(button(ctx,row(view).action))
    ctx.eq(calls,1)
    ctx.eq(button(ctx,row(view).action):IsEnabled(),false)
    ctx.eq(#ns.db.buys,0)
end)

ct.test("action status merchant waits for payment before a receipt", function(ctx)
    local ns, calls = ctx.ns, 0
    ctx.fire("PLAYER_LOGIN")
    local f = CreateFrame("Frame", "MerchantFrame", UIParent)
    f:SetSize(330,454)
    f:SetPoint("TOPLEFT",UIParent,"TOPLEFT",15,-85)
    f:Show()
    local slots = {{id=BAR,count=1},{id=CLOTH,count=1}}
    ctx.character({money=1000,bags={[0]={slots=slots}}})
    ns.Adapter.MerchantSlot = function(bag,slot)
        return {itemID=slots[slot].id,bag=bag,slot=slot,count=1,unit=100,quality=0,name="Junk",classID=15,subclass=0,equipLoc=""}
    end
    ns.Adapter.SellBagSlot = function(_,slot)
        calls = calls + 1
        slots[slot] = nil
        return true
    end
    ctx.fire("MERCHANT_SHOW")
    ctx.advance(0.5)
    local u,v = ns.MerchantUI, ns.Merchant.visit
    ctx.click(button(ctx,u.all))
    ctx.click(u.confirmation.cancel)
    ctx.eq(calls,0)
    ctx.click(button(ctx,u.all))
    ctx.click(u.confirmation.confirm)
    ctx.eq(calls,1)
    ctx.ok(u.progress.label:GetText():find("Waiting for payment",1,true))
    ctx.eq(v.received,0)
    ctx.eq(v.sold,0)
    ctx.character({money=1100,bags={[0]={slots=slots}}})
    ctx.advance(0.15)
    ctx.eq(v.sold,1)
    ctx.eq(v.received,100)
    ctx.eq(u.progress.label:GetText(),"Selling · 50%")
end)
