-- The Sold tab and receipts: each sale is counted once.
local ct = ...
local V = require("merchant_visit")
local advance, tab, setup, capture, junkHistory = V.advance, V.tab, V.setup, V.capture, V.junkHistory

ct.test("merchant side list shared receipts, shortcut and Sold rows", function(ctx)
    local m,u,sold = setup(ctx,true,true)
    local lines = capture(ctx)
    advance(ctx)
    ctx.eq(#m.visit.ledger,1)
    ctx.eq(m.visit.ledger[1].source,"auto")
    ctx.eq(#ctx.ns.ActionRunner.MerchantList().queue,1)
    ctx.ns.ActionRunner.Step()
    advance(ctx)
    ctx.eq(#lines,3)
    ctx.eq(m.visit.ledger[1].source,"shortcut")
    m.Select("held")
    local list = m.Selection(m.visit)
    m.Sell(list[1])
    advance(ctx)
    ctx.eq(#lines,5)
    ctx.eq(#sold,3)
    tab(u,"sold"):Click()
    ctx.eq(m.visit.tab,"sold")
    ctx.eq(u.bagNote:IsShown(),false)
    ctx.eq(u.rows[1].data.source,"held")
    ctx.eq(u.rows[1].sell:IsShown(),false)
    ctx.eq(u.all:IsShown(),false)
    ctx.eq(u.total:GetText(),"Visit total "..ctx.ns.Format.Coins(300))
    ctx.eq(u.scope:GetText(),"3 stacks sold · 3 items · 3 unique")
    ctx.fire("BAG_UPDATE_DELAYED")
    advance(ctx)
    ctx.eq(#m.visit.ledger,3)
    ctx.eq(#lines,5)
    ctx.fire("MERCHANT_CLOSED")
    ctx.fire("MERCHANT_SHOW")
    advance(ctx)
    ctx.eq(#m.visit.ledger,0)
    ctx.eq(m.visit.received,0)
end)

ct.test("merchant side list counts a partial grey batch once on close", function(ctx)
    local m,u,sold = setup(ctx,false,false)
    local lines = capture(ctx)
    advance(ctx)
    ctx.ns.Widgets.Control(u.all).buttons[1]:Click()
    u.confirmation.confirm:Click()
    ctx.fire("MERCHANT_CLOSED")
    advance(ctx)
    ctx.eq(#sold,1)
    ctx.eq(#lines,2)
    ctx.eq(lines[2],"|cff8ee6c2[SellThat]|r Junk sales stopped · 1 stack · 1 item · coins(100)")
    ctx.eq(m.visit,nil)
end)

ct.test("merchant side list separates repeated stacks and counts units", function(ctx)
    local m,u = setup(ctx,true,false)
    local lines = capture(ctx)
    local slots = {5,2}
    local purse = 3000
    ctx.ns.Adapter.Money = function() return purse end
    C_Container.GetContainerNumSlots = function(b) return b == 0 and 2 or 0 end
    C_Container.GetContainerItemID = function(_,slot) return slots[slot] and 60001 end
    C_Container.GetContainerItemInfo = function(_,slot)
        if slots[slot] then
            return {itemID=60001,quality=0,stackCount=slots[slot],isLocked=false,isBound=false,
                hyperlink="|cff9d9d9d|Hitem:60001:0|h[Old Fang]|h|r"}
        end
    end
    C_Container.UseContainerItem = function(_,slot)
        purse = purse + (slot == 1 and 500 or 200)
        slots[slot] = nil
        ctx.fire("BAG_UPDATE_DELAYED")
        ctx.fire("BAG_UPDATE_DELAYED")
    end
    advance(ctx)
    ctx.eq(#lines,3)
    ctx.ok(lines[1]:find("[Old Fang]|h|r ×5: coins(500)",1,true))
    ctx.eq(lines[3],"|cff8ee6c2[SellThat]|r Junk · 2 stacks · 7 items · coins(700)")
    ctx.eq(m.visit.tab,"sold")
    ctx.eq(u.scope:GetText(),"2 stacks sold · 7 items · 1 unique")
    ctx.eq(u.rows[1].data.count,2)
    ctx.eq(u.rows[2].data.count,5)
    m.Close()
    m.SettingsChanged()
    advance(ctx)
    ctx.eq(#m.visit.ledger,2)
    ctx.eq(m.visit.received,700)
    ctx.eq(#lines,3)
end)

ct.test("Sold records player and SellThat once with signed visit comparisons",function(ctx)
    local m,u = setup(ctx,false,true)
    local ns, lines = ctx.ns, capture(ctx)
    ns.db.settings.house = "faction"
    junkHistory(ns,60002,900)
    advance(ctx)
    -- A reviewed addon sale receives 100c. The quoted 80c nets 76c.
    m.Select("profit")
    m.Sell(m.Selection(m.visit)[1])
    advance(ctx)
    m.Select("sold")
    ctx.eq(#m.visit.ledger,1)
    ctx.eq(u.rows[1].values[2]:GetText(),"SellThat")
    ctx.eq(u.rows[1].values[4]:GetText(),"+"..ctx.ns.Format.Coins(24))
    ctx.eq(u.delta:GetText(),"+"..ctx.ns.Format.Coins(24))
    -- Direct bag sales include a KeepThat item and an unpriced item. Buyback rows are oldest first.
    GetNumBuybackItems = function() return 3 end
    GetBuybackItemInfo = function(i) return "Sold "..i,1,100,1 end
    GetBuybackItemLink = function(i) return "|Hitem:"..({60003,60002,60001})[i].."|h[Item]|h" end
    C_MerchantFrame = C_MerchantFrame or {}
    C_MerchantFrame.GetBuybackItemID = function(i) return ({60003,60002,60001})[i] end
    C_Container.UseContainerItem(0,2)
    C_Container.UseContainerItem(0,1)
    ctx.fire("PLAYER_MONEY")
    ctx.fire("MERCHANT_UPDATE")
    advance(ctx)
    ctx.eq(#lines,1,"player sales do not duplicate chat")
    ctx.eq(m.visit.received,300)
    ctx.eq(#m.visit.ledger,3)
    ctx.eq(m.visit.ledger[1].itemID,60001)
    ctx.eq(u.rows[1].values[2]:GetText(),"Player")
    ctx.eq(u.rows[1].values[4]:GetText(),"—")
    ctx.eq(u.rows[2].values[4]:GetText(),ctx.ns.Format.Coins(-755))
    ctx.eq(u.delta:GetText(),ctx.ns.Format.Coins(-731))
    ctx.eq(u.compare.priced,2)
    ns.db.junkDepth={}
    ctx.fire("BAG_UPDATE_DELAYED")
    ctx.fire("MERCHANT_UPDATE")
    advance(ctx)
    ctx.eq(u.delta:GetText(),ctx.ns.Format.Coins(-731),"sale comparison stays fixed")
    ctx.eq(#m.visit.ledger,3,"old buyback entries ignored")
end)

ct.test("Sold observes bound items without making them sale candidates",function(ctx)
    local m,u = setup(ctx,false,false)
    ctx.fire("MERCHANT_CLOSED")
    local info = C_Container.GetContainerItemInfo
    C_Container.GetContainerItemInfo = function(bag,slot)
        local r = info(bag,slot)
        if r and slot == 3 then r.isBound = true end
        return r
    end
    ctx.fire("MERCHANT_SHOW")
    advance(ctx)
    ctx.eq(#m.visit.groups.profit,0)
    C_Container.UseContainerItem(0,3)
    advance(ctx)
    m.Select("sold")
    ctx.eq(m.visit.received,100)
    ctx.eq(u.rows[1].values[2]:GetText(),"Player")
    ctx.eq(u.delta:GetText(),"—","bound items have no auction alternative")
    ctx.ns.Settings.SetValue("merchantLedger",false)
    advance(ctx)
    C_Container.UseContainerItem(0,1)
    advance(ctx)
    ctx.eq(#m.visit.ledger,0)
end)

ct.test("Sold reconciles delayed player sale events and ignores buybacks and unrelated gold",function(ctx)
    local m,u = setup(ctx,false,false)
    advance(ctx)
    local amount = 1000
    ctx.ns.Adapter.Money = function() return amount end
    C_Container.UseContainerItem(0,1)
    ctx.advance(0.35)
    amount = 1100
    ctx.fire("PLAYER_MONEY")
    advance(ctx)
    ctx.eq(m.visit.received,100)
    amount = 1000
    ctx.fire("PLAYER_MONEY")
    ctx.fire("MERCHANT_UPDATE")
    advance(ctx)
    amount = 1100
    ctx.fire("PLAYER_MONEY")
    advance(ctx)
    ctx.eq(#m.visit.ledger,1,"neither a purchase nor unrelated gold is a sale")
    amount = 1200
    ctx.fire("PLAYER_MONEY")
    ctx.advance(0.05)
    C_Container.UseContainerItem(0,2)
    advance(ctx)
    ctx.eq(m.visit.received,200)
    ctx.eq(#m.visit.ledger,2)
    ctx.fire("MERCHANT_CLOSED")
    ctx.fire("MERCHANT_SHOW")
    advance(ctx)
    ctx.eq(#m.visit.ledger,0)
end)

ct.test("transaction Sold and Finance agree after a delayed tracked player sale",function(ctx)
    local m = setup(ctx,false,false)
    advance(ctx)
    local ns,amount=ctx.ns,1000
    ns.Adapter.Money=function() return amount end
    ns.Core.VendorSellPrice=function() return 100 end
    C_Container.UseContainerItem(0,3)
    ctx.advance(0.4)
    ctx.eq(#ns.db.ledger.postings,0,"no proceeds before payment")
    amount=1100
    ctx.fire("PLAYER_MONEY")
    ctx.fire("BAG_UPDATE_DELAYED")
    advance(ctx)
    ctx.eq(#m.visit.ledger,1,"single Sold entry")
    ctx.eq(m.visit.ledger[1].source,"player","direct sale")
    ctx.eq(m.visit.ledger[1].received,100,"actual payout")
    ctx.eq(#ns.db.ledger.postings,1,"single Finance entry")
    ctx.eq(ns.db.ledger.postings[1].realized,50,"deduct original basis")
end)
