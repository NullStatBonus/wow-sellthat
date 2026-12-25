-- One merchant visit with five fixed stacks, shared by the test_merchant_* files. H.world in helpers.lua takes any items.
local H = require("helpers")
local V = {}

function V.advance(ctx)
    -- Long enough for the one-second late-data recheck.
    for _ = 1, 20 do ctx.advance(0.1) end
end

function V.tab(u,id)
    for index,item in ipairs(u.tabs) do
        if item.id==id then return u.strip.buttons[index] end
    end
end

function V.setup(ctx, auto, loaded, beforeShow)
    ctx.fire("PLAYER_LOGIN")
    local ns = ctx.ns
    local A, s = ns.Adapter, ns.db.settings
    local host = CreateFrame("Frame", "MerchantFrame", UIParent)
    host:SetSize(330,454)
    host:SetPoint("TOPLEFT",UIParent,"TOPLEFT",15,-85)
    host:Show()
    local slots = {60001,60002,60003,60004,60005}
    local purse, sold = 1000, {}
    A.Money = function() return purse end
    A.CharKey = function() return "Buyer" end
    A.IsAddOnLoaded = function(name) return name == "KeepThat" and loaded end
    KeepThat_ShouldKeep = function(id) return id == 60002 end
    H.market(ctx, {[60003]=80,[60004]=200})
    H.history(ctx, {60003,60004,60005}, 80, 10)
    A.ItemClass = function(id) return id == 60004 and 2 or id == 60005 and 4 or 7, 0, "" end
    A.ItemInfo = function(id) return "Item "..id,100 end
    if C_TooltipInfo then C_TooltipInfo.GetBagItem = function() return {lines={{leftText="Item"}}} end end
    -- No item here has an on-use spell; the fake client otherwise answers with a default name.
    C_Item.GetItemSpell = function() return nil end
    C_Item.IsItemDataCachedByID = function() return true end
    -- These cases predate the gray gear option and use it off, so gray gear stays in Held.
    -- tests/ct/test_junk.lua covers the new default.
    ctx.eq(s.junkGreyGear,true)
    s.junkGreyGear = false
    C_TransmogCollection = C_TransmogCollection or {}
    C_TransmogCollection.GetItemInfo = function(id) return id, id end
    C_TransmogCollection.PlayerHasTransmogItemModifiedAppearance = function() return true end
    C_Container.GetContainerNumSlots = function(b) return b == 0 and 5 or 0 end
    C_Container.GetContainerItemID = function(_, slot) return slots[slot] end
    C_Container.GetContainerItemInfo = function(_, slot)
        local id = slots[slot]
        if id then return {itemID=id,stackCount=1,isLocked=false,isBound=false,quality=slot==3 and 1 or 0} end
    end
    C_Container.UseContainerItem = function(_, slot)
        sold[#sold+1] = slots[slot]
        slots[slot], purse = nil, purse+100
        ctx.fire("BAG_UPDATE_DELAYED")
    end
    ns.Flips.AddLot(ns.db.lots,{itemID=60003,owner="Buyer",qty=1,unit=50,route="vendor",time=ns.Core.Now()})
    ctx.eq(s.autoSellGreys,false)
    ctx.eq(s.confirmSellAll,true)
    s.autoSellGreys = auto
    if beforeShow then beforeShow(host) end
    ctx.fire("MERCHANT_SHOW")
    return ns.Merchant, ns.MerchantUI, sold
end

function V.capture(ctx)
    local lines = {}
    DEFAULT_CHAT_FRAME = { AddMessage=function(_,message)
        if message:match("coins%(%d+%)$") then lines[#lines+1] = message end
    end }
    C_CurrencyInfo = C_CurrencyInfo or {}
    C_CurrencyInfo.GetCoinTextureString = function(n) return "coins("..n..")" end
    return lines
end

function V.recordDemand(ns, id)
    for i=1,3 do
        local time = ns.Core.Now() - i * 86400
        ns.ledger:Post({market=ns.Core.marketKey,itemID=id,itemName="Fang",qty=1,buyout=700,time=time})
        ns.ledger:Sale({itemName="Fang",qty=1,bid=700,buyout=700,consignment=35,time=time})
    end
end

function V.junkHistory(ns, id, price, size)
    local today = ns.Core.Today()
    for day = today-4, today do
        local row = ns.db.junkDepth[day] or {}
        ns.db.junkDepth[day] = row
        row[id] = size and {price,size} or {price,2, price,2, price,1}
    end
end

return V
