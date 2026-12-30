local ct = ...
local silk = 4306

ct.test("transaction staging never uses a bag item on failed or localized tabs", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local A = ctx.ns.Adapter
    local uses, pickups, attempts = 0, 0, 0
    local stack = { itemID=silk, stackCount=2, isLocked=false }
    A.env = {
        C_Container = {
            GetContainerItemInfo=function() return stack end,
            UseContainerItem=function() uses = uses + 1 end,
            PickupContainerItem=function() pickups = pickups + 1 end,
        },
        AuctionFrameTab3={GetText=function() return "Auktionen" end, Click=function() end},
        AuctionFrameAuctions={IsVisible=function() return false end},
        AuctionsItemButton={IsVisible=function() return true end},
        GetCursorInfo=function() end, ClearCursor=function() end,
    }
    ctx.eq(A.StageForSale(silk,0,1,2),nil,"Browse still active")
    A.env.AuctionHouseFrame={SetPostItem=function() attempts = attempts+1; error("failed placement") end}
    A.env.ItemLocation={CreateFromBagAndSlot=function() return {} end}
    ctx.eq(A.StageForSale(silk,0,1,2),nil,"failed modern handoff")
    stack.isLocked=true
    A.StageForSale(silk,0,1,2)
    stack.isLocked=false
    A.StageForSale(silk,0,1,1)
    A.StageForSale(1,0,1,2)
    ctx.eq(attempts,1,"changed and locked stacks never handed off")
    ctx.eq(uses,0,"no use or equip")
    ctx.eq(pickups,0,"no pickup without sell pane")
end)

ct.test("transaction unrelated inbox removals leave outstanding invoices unpaid", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns = ctx.ns
    local m = {kind="sale", money=960, itemName="Silk Cloth", bid=1000, buyout=1000, deposit=10, consignment=50}
    local box = {{},m,{},m}
    ns.Adapter.InboxCount=function() return #box end
    ns.Adapter.InboxMail=function(i) return box[i] end
    ns.Core.OnMailTaken("money",2)
    ns.Core.OnMailTaken("money",4)
    table.remove(box,3)
    ctx.fire("MAIL_INBOX_UPDATE")
    table.remove(box,1)
    ctx.fire("MAIL_INBOX_UPDATE")
    ctx.eq(ns.db.ledger.receipts.total,0,"removals before and after")
    table.remove(box,1)
    ctx.fire("MAIL_INBOX_UPDATE")
    ctx.fire("MAIL_INBOX_UPDATE")
    ctx.eq(ns.db.ledger.receipts.total,1,"only one payment collected")
    m.money=0
    ctx.fire("MAIL_INBOX_UPDATE")
    ctx.eq(ns.db.ledger.receipts.total,2,"second payment cleared in place")
    box[1]={kind="purchase",itemID=silk,count=2,items=1,bid=400}
    box[2]={}
    ns.Core.OnMailTaken("item",1)
    box[2]=nil
    ctx.fire("MAIL_INBOX_UPDATE")
    ctx.eq(#ns.db.lots,0,"unrelated removal cannot create a purchase")
    ctx.fire("MAIL_CLOSED")
    ctx.eq(#ns.Core.takes,0,"abandon outstanding take on close")
end)

ct.test("transaction trusted returns release inventory and lose the deposit once", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns = ctx.ns
    AUCTION_REMOVED_MAIL_SUBJECT = "Auction cancelled: %s"
    ctx.mock("GetInboxInvoiceInfo", { returns={} })
    ns.Flips.AddLot(ns.db.lots,{itemID=silk,owner=ns.Adapter.CharKey(),qty=2,unit=50,time=ns.Core.Now()})
    for i,subject in ipairs({"Auction expired: Silk Cloth","Auction cancelled: Silk Cloth"}) do
        ns.Core.OnPosted({itemID=silk,itemName="Silk Cloth",qty=2,buyout=1000,deposit=60})
        local function mail(reply,cod)
            return {subject=subject,canReply=reply,cod=cod,items={{id=silk,count=2}}}
        end
        ctx.character({mail={mail(false,0),mail(true,0),mail(false,1)}})
        local a,b,c = ns.Adapter.InboxMail(1),ns.Adapter.InboxMail(2),ns.Adapter.InboxMail(3)
        ctx.eq(a.trusted,true,"non-replyable system mail")
        ctx.eq(b.trusted,false,"player lookalike")
        ctx.eq(c.trusted,false,"COD")
        ctx.eq(#ns.MailQueue.Build({a,b,c}).queue,1,"only genuine returns")
        ns.Core.OnMailTaken("all",2)
        ns.Core.OnMailTaken("all",1)
        ctx.eq(#ns.Core.takes,1,"one trusted take")
        ctx.character({mail={}})
        ctx.fire("MAIL_INBOX_UPDATE")
        ctx.fire("MAIL_INBOX_UPDATE")
        ctx.eq(ns.ledger:Summary().realized,-60*i,"deposit once per listing")
        ctx.eq(ns.db.lots[1].reserved or 0,0,"stock available for relisting")
    end
end)

ct.test("transaction queued posts reject the previous success channel duplicate", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns,C = ctx.ns,ctx.ns.Core
    ns.Flips.AddLot(ns.db.lots,{itemID=silk,owner=ns.Adapter.CharKey(),qty=8,unit=50,time=C.Now()})
    local info = {itemID=silk,itemName="Silk Cloth",qty=1,buyout=1000,deposit=30}
    for i,via in ipairs({"created","system"}) do
        C.OnPostRequested(info)
        C.OnPostRequested(info)
        C.OnPostConfirmed(via)
        C.OnPostConfirmed(via=="system" and "created" or "system")
        C.OnPostFailed()
        ctx.eq(#ns.db.ledger.postings,i,"only the first request succeeded")
        ctx.eq(ns.db.lots[1].reserved,i,"failed basis remains free")
    end
    C.OnPostRequested(info)
    C.OnPostRequested(info)
    C.OnPostConfirmed("created")
    C.OnPostConfirmed("created")
    ctx.eq(#ns.db.ledger.postings,4,"two legitimate identical sales")
    C.OnPostRequested(info)
    ctx.advance(31)
    C.OnPostConfirmed("created")
    ctx.eq(#ns.db.ledger.postings,4,"late confirmation ignored")
end)

ct.test("transaction vendor events preserve cost across both orders with window off",function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns,A,C = ctx.ns,ctx.ns.Adapter,ctx.ns.Core
    ns.db.settings.merchantWindow,ns.db.settings.merchantLedger=false,false
    local qty, money=5,1000
    A.Money=function() return money end
    A.BagStacks=function() return {{itemID=silk,qty=qty}},true end
    C.VendorSellPrice=function() return 400 end
    C.RecordPurchase(silk,5,1000,"invoice",C.Now())
    ctx.fire("MERCHANT_SHOW")
    qty=4
    ctx.fire("BAG_UPDATE_DELAYED")
    ctx.fire("BAG_UPDATE_DELAYED")
    ctx.advance(0.35)
    ctx.eq(#ns.db.ledger.postings,0,"no speculative gain")
    money=1400
    ctx.fire("PLAYER_MONEY")
    ctx.fire("PLAYER_MONEY")
    ctx.eq(ns.db.ledger.postings[1].realized,200,"original cost deducted once")
    money=2200
    ctx.fire("PLAYER_MONEY")
    ctx.advance(0.35)
    qty=2
    ctx.fire("BAG_UPDATE_DELAYED")
    ctx.eq(ns.db.ledger.postings[2].realized,400,"two more units")
    qty=1
    ctx.fire("BAG_UPDATE_DELAYED")
    ctx.advance(3)
    money=2600
    ctx.fire("PLAYER_MONEY")
    ctx.fire("MERCHANT_CLOSED")
    ctx.fire("MERCHANT_SHOW")
    ctx.advance(3)
    ctx.eq(#ns.db.ledger.postings,2,"no stale credit")
end)

ct.test("transaction identical legacy requests survive doubled hooks", {clients={"era"}},function(ctx)
    ctx.fire("PLAYER_LOGIN")
    ctx.mock("GetAuctionSellItemInfo",{returns={"Silk Cloth",1,1,1,true,0,0,1,1,silk}})
    ctx.fire("NEW_AUCTION_UPDATE")
    StartAuction(500,1000,3,1,1)
    StartAuction(500,1000,3,1,1)
    ctx.eq(#ctx.ns.Core.postings,2,"two direct calls")
    ctx.fire("AUCTION_HOUSE_AUCTION_CREATED",1)
    ctx.fire("AUCTION_HOUSE_AUCTION_CREATED",2)
    ctx.eq(#ctx.ns.db.ledger.postings,2,"two posted listings")
end)

ct.test("transaction partial and repeated cumulative confirmations reserve once",function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local C=ctx.ns.Core
    C.OnPostRequested({itemID=silk,itemName="Silk Cloth",qty=1,stacks=3,buyout=1000,deposit=30})
    C.OnPostConfirmed("multisell",1)
    C.OnPostConfirmed("multisell",1)
    C.OnPostConfirmed("multisell",2)
    C.OnPostFailed()
    ctx.eq(#ctx.ns.db.ledger.postings,2,"only two confirmed stacks")
end)

ct.test("transaction missing invoice detail cannot confirm payment",function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns=ctx.ns
    ns.Adapter.InboxCount=function() return 1 end
    ns.Adapter.InboxMail=function() return {kind="sale",money=50,itemName="Silk Cloth",bid=60} end
    ns.Core.OnMailTaken("money",1)
    ns.Adapter.InboxMail=function() return nil end
    ctx.fire("MAIL_INBOX_UPDATE")
    ctx.eq(ns.db.ledger.receipts.total,0,"incomplete read")
    ctx.advance(31)
    ns.Adapter.InboxCount=function() return 0 end
    ctx.fire("MAIL_INBOX_UPDATE")
    ctx.eq(ns.db.ledger.receipts.total,0,"late disappearance")
end)

-- One complete sale invoice, collected. The mail leaves the inbox after the given seconds.
local function saleGoneAfter(ctx,seconds)
    ctx.fire("PLAYER_LOGIN")
    local ns=ctx.ns
    local C,A,now=ns.Core,ns.Adapter,1000
    A.Clock=function() return now end
    local box={{kind="sale",money=960,itemName="Silk Cloth",bid=1000,buyout=1000,deposit=10,consignment=50}}
    A.InboxCount=function() return #box end
    A.InboxMail=function(i) return box[i] end
    local commits,commit=0,C.CommitTake
    C.CommitTake=function(...) commits=commits+1; return commit(...) end
    local before=ns.db.ledger.receipts.total
    C.OnMailTaken("money",1)
    ctx.eq(#C.takes,1,"one take waits")
    ctx.eq(C.takes[1].at,1000,"with the time of the click")
    box[1]=nil
    now=1000+seconds
    ctx.fire("MAIL_INBOX_UPDATE")
    ctx.eq(#C.takes,0,"no take waits")
    return commits,ns.db.ledger.receipts.total-before
end

ct.test("transaction a complete invoice confirmed at 30 seconds is booked once",function(ctx)
    local commits,receipts=saleGoneAfter(ctx,30)
    ctx.eq(commits,1,"one commit")
    ctx.eq(receipts,1,"one receipt")
end)

ct.test("transaction a complete invoice confirmed at 31 seconds is not booked",function(ctx)
    local commits,receipts=saleGoneAfter(ctx,31)
    ctx.eq(commits,0,"no commit")
    ctx.eq(receipts,0,"no receipt")
end)
