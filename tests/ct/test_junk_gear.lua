-- Junk by appearance, quest and market for gray and white gear.
local ct = ...
local V = require("merchant_visit")
local advance, setup, capture, recordDemand, junkHistory = V.advance, V.setup, V.capture, V.recordDemand, V.junkHistory

-- One Junk and one common piece of gear, both collected and without a price history.
local function gear(ctx)
    return setup(ctx,true,false,function()
        ctx.ns.db.settings.junkGear = true
        ctx.ns.db.settings.junkGreyGear = true
        ctx.ns.Adapter.ItemClass = function() return 4,1,"INVTYPE_CHEST" end
        C_Container.GetContainerNumSlots = function(b) return b == 0 and 2 or 0 end
        local info = C_Container.GetContainerItemInfo
        C_Container.GetContainerItemInfo = function(b,slot)
            local row = info(b,slot)
            if row then row.quality = slot-1 end
            return row
        end
    end)
end

ct.test("appearance gear opt-in permits thin and missing markets",function(ctx)
    local m,_,sold = gear(ctx)
    junkHistory(ctx.ns,60001,9999999,30)
    advance(ctx)
    ctx.eq(#sold,2)
    ctx.eq(sold[1],60001,"one extreme listing is insufficient")
    ctx.eq(sold[2],60002,"no market observations")
    ctx.eq(m.visit.autoCount,2)
end)

local function rebound(ctx,id)
    local ns = ctx.ns
    local hint = ns.Rules.SuggestPrice({current=43,trend=67,basisUnit=22,vendorUnit=22,qty=1,goal=5000,cutBp=500})
    ctx.eq(hint.reason,"below 85% of trend")
    ns.rows = {{kind="sell",itemID=id,suggest=hint}}
end

ct.test("appearance gear opt-in does not treat a rebound posting hint as demand",function(ctx)
    local m,_,sold = gear(ctx)
    rebound(ctx,60002)
    advance(ctx)
    ctx.eq(#sold,2)
    ctx.eq(sold[2],60002,"collected common gear with no verified market")
    ctx.eq(m.visit.autoCount,2)
end)

ct.test("merchant keeps the rebound lock outside opted-in collected gear",function(ctx)
    local m,_,sold = setup(ctx,false,false)
    ctx.ns.db.settings.junkGear = true
    rebound(ctx,60003)
    advance(ctx)
    ctx.eq(m.visit.groups.held[1].itemID,60003)
    ctx.eq(m.visit.groups.held[1].warning,"rebound")
    ctx.eq(m.visit.groups.held[1].lock,nil,"a rebound hint no longer locks the stack")
    ctx.eq(#sold,0)
end)

ct.test("appearance gear still requires opt-in, confirmed collection and quest clearance",function(ctx)
    local m,_,sold = gear(ctx)
    ctx.ns.db.settings.junkGear = false
    ctx.ns.db.settings.junkGreyGear = false
    rebound(ctx,60002)
    advance(ctx)
    ctx.eq(#sold,0)
    ctx.eq(m.visit.groups.held[2].warning,"rebound")
    ctx.fire("MERCHANT_CLOSED")
    ctx.ns.db.settings.junkGear = true
    C_TransmogCollection.PlayerHasTransmogItemModifiedAppearance = function(id) if id==60001 then return false end end
    ctx.fire("MERCHANT_SHOW")
    advance(ctx)
    ctx.eq(#sold,0)
    ctx.eq(m.visit.groups.held[1].warning,"uncollected","an uncollected appearance warns with either option")
    ctx.eq(m.visit.groups.held[2].warning,"appearance")
    ctx.fire("MERCHANT_CLOSED")
    C_TransmogCollection.PlayerHasTransmogItemModifiedAppearance = function() return true end
    C_Container.GetContainerItemQuestInfo = function() return {questID=42,isActive=false,isQuestItem=false} end
    ctx.fire("MERCHANT_SHOW")
    advance(ctx)
    ctx.eq(#sold,0)
end)

ct.test("appearance gear opt-in preserves sustained market and recorded demand protection",function(ctx)
    local m,_,sold = gear(ctx)
    junkHistory(ctx.ns,60001,900)
    recordDemand(ctx.ns,60002)
    rebound(ctx,60002)
    advance(ctx)
    ctx.eq(#sold,0)
    ctx.eq(m.visit.groups.held[1].warning,"sustained")
    ctx.eq(m.visit.groups.held[2].warning,"demand")
end)

ct.test("appearance gear rechecks collection before the next automatic sale",function(ctx)
    local m,_,sold = gear(ctx)
    local use = C_Container.UseContainerItem
    C_Container.UseContainerItem = function(b,slot)
        use(b,slot)
        C_TransmogCollection.PlayerHasTransmogItemModifiedAppearance = function() return nil end
    end
    advance(ctx)
    ctx.eq(#sold,1)
    ctx.eq(sold[1],60001)
    ctx.eq(m.visit.autoCount,1)
    ctx.eq(m.visit.groups.held[1].warning,"appearance")
end)

ct.test("Junk respects separate opt-ins and counts mixed windowless sales",function(ctx)
    local _,_,sold = setup(ctx,true,true)
    local ns, lines = ctx.ns, capture(ctx)
    local s = ns.db.settings
    ctx.eq(s.junkWhites,true,"a new profile includes white items")
    ctx.eq(s.junkGear,false)
    s.junkWhites, s.merchantWindow = true, false
    ns.Adapter.ItemClass = function(id)
        if id == 60003 then return 15,0,"" end
        if id == 60004 then return 2,0,"INVTYPE_WEAPON" end
        if id == 60005 then return 4,0,"INVTYPE_BODY" end
        return 15,0,""
    end
    junkHistory(ns,60001,9999999,30)
    junkHistory(ns,60004,80)
    advance(ctx)
    ctx.eq(#sold,2,"large single listings do not block cleanup")
    ctx.eq(sold[2],60003,"miscellaneous white opted in")
    ctx.eq(lines[3],"|cff8ee6c2[SellThat]|r Junk · 2 stacks · 2 items · coins(200)")
end)

ct.test("Junk sells non-equipment stacks without a transmog lookup",function(ctx)
    local A = ctx.ns.Adapter
    local itemClass = A.ItemClass
    local m = setup(ctx,true,false)
    local ids, counts = {11403,11409,11410}, {2,2,4}
    local prices = {[11403]=1592,[11409]=503,[11410]=578}
    local paid = {3184,1006,2312}
    local purse,lookups = 1000,0
    A.Money = function() return purse end
    A.ItemClass = itemClass
    A.ItemInfo = function(id) return "Item "..id,prices[id] end
    C_Item.GetItemInfoInstant = function(id)
        return id,"Miscellaneous","Junk","INVTYPE_NON_EQUIP_IGNORE",133723,15,0
    end
    C_TransmogCollection.GetItemInfo = function() lookups=lookups+1 end
    C_Container.GetContainerNumSlots = function(b) return b==0 and 3 or 0 end
    C_Container.GetContainerItemID = function(_,slot) return ids[slot] end
    C_Container.GetContainerItemInfo = function(_,slot)
        if ids[slot] then return {itemID=ids[slot],stackCount=counts[slot],quality=0,isLocked=false,isBound=false} end
    end
    C_Container.UseContainerItem = function(_,slot)
        ids[slot],purse = nil,purse+paid[slot]
        ctx.fire("BAG_UPDATE_DELAYED")
    end
    advance(ctx)
    ctx.eq(lookups,0)
    ctx.eq(m.visit.autoCount,3)
    ctx.eq(m.visit.autoPayout,6502)
end)

ct.test("Junk distinguishes non-equipment from missing slots and wearable miscellaneous items",function(ctx)
    local A = ctx.ns.Adapter
    local itemClass = A.ItemClass
    local m,_,sold = setup(ctx,true,false)
    A.ItemClass = itemClass
    ctx.ns.db.settings.junkWhites = true
    C_Item.GetItemInfoInstant = function(id)
        local location = ({[60002]="INVTYPE_BODY",[60003]="INVTYPE_NON_EQUIP_IGNORE",
            [60004]="INVTYPE_NON_EQUIP_IGNORE",[60005]="INVTYPE_NON_EQUIP_IGNORE"})[id]
        return id,"","",location,1,id==60004 and 2 or 15,0
    end
    C_Container.GetContainerItemQuestInfo = function(_,slot)
        return {isQuestItem=false,isActive=false,questID=slot==5 and 42 or nil}
    end
    C_TransmogCollection.GetItemInfo = function() return nil end
    advance(ctx)
    ctx.eq(#sold,1)
    ctx.eq(sold[1],60003,"only opted-in miscellaneous white Junk")
    ctx.eq(#m.visit.groups.held,3)
    ctx.eq(m.visit.groups.held[1].lock,"unknown","a missing equip slot stays unknown")
    for i = 2, 3 do
        ctx.eq(m.visit.groups.held[i].warning,"equipment","white wearables stay behind the white gear option")
    end
end)

ct.test("Junk refuses quest starters and failed checks on either quality",function(ctx)
    local m,_,sold = setup(ctx,true,false)
    local ns = ctx.ns
    ns.db.settings.junkWhites = true
    ns.Adapter.ItemClass = function() return 15,0,"" end
    C_Container.GetContainerItemQuestInfo = function(_,slot)
        if slot == 2 then return nil end
        if slot == 4 then return {isQuestItem=true,isActive=true} end
        if slot == 5 then return {isQuestItem=false,isActive=false} end
        return {isQuestItem=false,questID=42,isActive=false}
    end
    ITEM_STARTS_QUEST = "This Item Begins a Quest"
    C_TooltipInfo = C_TooltipInfo or {}
    C_TooltipInfo.GetBagItem = function() return {lines={{leftText="Item"},{leftText=ITEM_STARTS_QUEST}}} end
    advance(ctx)
    ctx.eq(#sold,0)
    ctx.eq(#m.visit.groups.profit,0)
    m.Select("held")
    ctx.eq(#m.Selection(m.visit),0,"no manual or bulk bypass")
    ctx.eq(#m.visit.groups.held,1,"unresolved quest check stays locked")
end)

ct.test("Junk rechecks quest status after Sell All confirmation",function(ctx)
    local m,u,sold = setup(ctx,false,false)
    advance(ctx)
    ctx.ns.Widgets.Control(u.all).buttons[1]:Click()
    ctx.eq(#m.visit.pending,2)
    C_Container.GetContainerItemQuestInfo = function() return {questID=42,isActive=false,isQuestItem=false} end
    u.confirmation.confirm:Click()
    advance(ctx)
    ctx.eq(#sold,0)
end)

ct.test("Junk holds sustained markets and sells only confirmed collected gear",function(ctx)
    local m,_,sold = setup(ctx,true,true)
    local ns = ctx.ns
    ns.db.settings.junkGear = true
    ns.db.settings.junkGreyGear = true
    junkHistory(ns,60001,900)
    junkHistory(ns,60004,80)
    junkHistory(ns,60005,80)
    C_TransmogCollection.PlayerHasTransmogItemModifiedAppearance = function(id) return id == 60004 end
    advance(ctx)
    ctx.eq(#sold,1)
    ctx.eq(sold[1],60004)
    ctx.eq(m.visit.groups.held[1].warning,"sustained")
    ctx.eq(m.visit.groups.held[3].warning,"uncollected")
    ctx.eq(m.visit.ledger[1].received,100)
end)

ct.test("Junk protects white supplies and keeps equipment out of ordinary whites",function(ctx)
    local m,_,sold = setup(ctx,true,true)
    local ns = ctx.ns
    ns.db.settings.junkWhites = true
    local info = C_Container.GetContainerItemInfo
    C_Container.GetContainerItemInfo = function(bag,slot)
        local row = info(bag,slot)
        if row then row.quality = 1 end
        return row
    end
    ns.Adapter.ItemClass = function(id)
        if id == 60004 then return 15,0,"INVTYPE_BODY" end
        if id == 60005 then return 4,1,"INVTYPE_CHEST" end
        return 7,0,""
    end
    advance(ctx)
    ctx.eq(#sold,0)
    ctx.eq(#m.visit.groups.profit,1,"existing manual sale still available")
    ns.db.settings.junkWhites,ns.db.settings.junkGear=false,true
    junkHistory(ns,60004,80)
    junkHistory(ns,60005,80)
    C_TransmogCollection.GetItemInfo = function(id) if id==60004 then return 12,id end error("lookup failed") end
    ctx.fire("MERCHANT_CLOSED")
    ctx.fire("MERCHANT_SHOW")
    advance(ctx)
    ctx.eq(#sold,1,"unknown appearance held")
    ctx.eq(sold[1],60004,"collected white clothing independent of ordinary whites")
end)
