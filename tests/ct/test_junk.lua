-- Junk eligibility, holds, judged sales and late data, on both clients.
local ct = ...
local H = require("helpers")

local function advance(ctx, seconds)
    for _ = 1, math.floor((seconds or 6) / 0.1) do ctx.advance(0.1) end
end

local VENDOR = 100

local function gray(o) o = o or {}; o.quality = 0; return o end
local function armor(quality, o)
    o = o or {}; o.quality, o.class, o.subclass, o.loc = quality, 4, 1, "INVTYPE_CHEST"; return o
end
local function cloth(o) o = o or {}; o.quality, o.class, o.subclass = 1, 7, o.subclass or 5; return o end

-- items: one stack per slot. Item IDs default to 70000 + slot. quotes[id] = { price, age } is Auctionator.
local function setup(ctx, items, opts)
    opts = opts or {}
    ctx.fire("PLAYER_LOGIN")
    local ns = ctx.ns
    local A, s = ns.Adapter, ns.db.settings
    local host = CreateFrame("Frame", "MerchantFrame", UIParent)
    host:SetSize(330,454)
    host:SetPoint("TOPLEFT",UIParent,"TOPLEFT",15,-85)
    host:Show()
    local world = { slots = {}, sold = {}, purse = 1000, quotes = {}, chat = {}, appearance = {}, spells = {},
        cached = {}, busy = {} }
    for slot, item in ipairs(items) do
        item.id = item.id or 70000 + slot
        world.slots[slot] = item
    end
    local byID = {}
    for _, item in ipairs(items) do byID[item.id] = item end
    A.Money = function() return world.purse end
    A.CharKey = function() return "Buyer" end
    A.IsAddOnLoaded = function(name) return name == "KeepThat" end
    KeepThat_ShouldKeep = function() return false end
    H.market(ctx, {})
    Auctionator.API.v1.GetAuctionPriceByItemID = function(_, id) return world.quotes[id] and world.quotes[id][1] end
    Auctionator.API.v1.GetAuctionAgeByItemID = function(_, id) return world.quotes[id] and world.quotes[id][2] end
    A.ItemClass = function(id)
        local i = byID[id]
        return i.class or 15, i.subclass or 0, i.loc or ""
    end
    A.ItemInfo = function(id)
        if world.cached[id] == false then return nil end
        return "Item " .. id, byID[id].vendor or VENDOR
    end
    A.CachedItemName = function(id) if world.cached[id] ~= false then return "Item " .. id end end
    C_Item.IsItemDataCachedByID = function(id) return world.cached[id] ~= false end
    C_Item.GetItemSpell = function(id) return world.spells[id] end
    C_EquipmentSet = nil
    if C_TooltipInfo then C_TooltipInfo.GetBagItem = function() return {lines={{leftText="Item"}}} end end
    C_TransmogCollection = C_TransmogCollection or {}
    C_TransmogCollection.GetItemInfo = function(id)
        id = tonumber(id) or A.ItemIDFromLink(id)
        local a = world.appearance[id]
        if a == "error" then error("lookup failed") end
        if a == "nosource" then return nil end
        return id, id
    end
    C_TransmogCollection.AccountCanCollectSource = function(source) return true, world.appearance[source] ~= "cannot" end
    C_TransmogCollection.PlayerHasTransmogItemModifiedAppearance = function(source)
        local a = world.appearance[source]
        return a == nil or a == "collected"
    end
    C_Container.GetContainerNumSlots = function(b) return b == 0 and #items or 0 end
    C_Container.GetContainerItemID = function(_, slot) return world.slots[slot] and world.slots[slot].id end
    C_Container.GetContainerItemInfo = function(_, slot)
        local i = world.slots[slot]
        if i then
            return {itemID=i.id, stackCount=i.count or 1, isLocked=world.busy[i.id] == true, isBound=false, quality=i.quality}
        end
    end
    C_Container.UseContainerItem = function(_, slot)
        local i = world.slots[slot]
        world.sold[#world.sold+1] = i.id
        world.slots[slot], world.purse = nil, world.purse + (i.vendor or VENDOR) * (i.count or 1)
        ctx.fire("BAG_UPDATE_DELAYED")
    end
    DEFAULT_CHAT_FRAME = { AddMessage=function(_, message) world.chat[#world.chat+1] = message end }
    s.autoSellGreys = opts.auto ~= false
    for k, v in pairs(opts.settings or {}) do s[k] = v end
    world.ns, world.settings = ns, s
    function world.show()
        ctx.fire("MERCHANT_SHOW")
    end
    function world.run(seconds)
        world.show()
        advance(ctx, seconds)
        return ns.Merchant.visit
    end
    function world.again(seconds)
        ctx.fire("MERCHANT_CLOSED")
        return world.run(seconds)
    end
    function world.row(id)
        for _, tab in ipairs({"grey","profit","held"}) do
            for _, r in ipairs(ns.Merchant.visit.groups[tab]) do
                if r.itemID == id then return r, tab end
            end
        end
    end
    function world.said(text)
        local n = 0
        for _, line in ipairs(world.chat) do
            if line:find(text, 1, true) then n = n + 1 end
        end
        return n
    end
    return world
end

local function days(ns, list)
    local today, flat = ns.Core.Today(), {}
    for _, o in ipairs(list) do flat[#flat+1], flat[#flat+2] = today - o[1], o[2] end
    return flat
end

local function has(list, id)
    for _, v in ipairs(list) do if v == id then return true end end
    return false
end

ct.test("junk118 tools never sell with white gear on", function(ctx)
    local w = setup(ctx, {
        {id=2901, quality=1, class=2, subclass=0, loc="INVTYPE_WEAPON"},
        {id=7005, quality=1, class=2, subclass=0, loc="INVTYPE_WEAPON"},
        {id=5956, quality=1, class=2, subclass=0, loc="INVTYPE_WEAPON"},
        {id=6256, quality=1, class=2, subclass=20, loc="INVTYPE_2HWEAPON"},
        {id=70100, quality=1, class=2, subclass=14, loc="INVTYPE_WEAPON"},
        {id=70101, quality=1, class=4, subclass=0, loc="INVTYPE_TRINKET"},
        {id=70102, quality=1, class=4, subclass=1, loc="INVTYPE_CHEST"},
    }, {settings={junkGear=true}})
    w.spells[70101] = "Use: something"
    w.run()
    ctx.eq(#w.sold, 1, "only the plain collected armor sells")
    ctx.eq(w.sold[1], 70102)
    for _, id in ipairs({2901, 7005, 5956, 6256, 70100, 70101}) do
        local r = w.row(id)
        ctx.eq(r.warning, "tool", "kept tool " .. id)
        ctx.eq(r.lock, nil, "manual Sell stays possible")
    end
end)

ct.test("junk118 equipment sets protect gray and white gear", function(ctx)
    local w = setup(ctx, { armor(0), armor(1), armor(0) }, {settings={junkGear=true}})
    C_EquipmentSet = { GetEquipmentSetIDs=function() return {1} end,
        GetItemIDs=function() return {[5]=70001, [6]=70002} end }
    w.run()
    ctx.eq(#w.sold, 1)
    ctx.eq(w.sold[1], 70003)
    ctx.eq(w.row(70001).warning, "set")
    ctx.eq(w.row(70002).warning, "set")
    C_EquipmentSet.GetItemIDs = function() error("unavailable") end
    w.slots[3] = armor(0, {id=70003})
    w.again()
    ctx.eq(#w.sold, 1, "a failing set check holds")
    ctx.eq(w.row(70003).why, "set")
end)

ct.test("junk118 gray gear follows each appearance answer", function(ctx)
    local w = setup(ctx, { armor(0), armor(0), armor(0), armor(0), armor(0) })
    w.appearance[70002] = "nosource"
    w.appearance[70003] = "cannot"
    w.appearance[70004] = "missing"
    w.appearance[70005] = "error"
    local v = w.run()
    ctx.eq(w.settings.junkGear, false)
    ctx.eq(#w.sold, 4)
    ctx.eq(w.sold[4], 70005, "the unconfirmed appearance sells last")
    ctx.eq(w.row(70004).warning, "uncollected")
    ctx.eq(w.row(70004).lock, nil, "manual Sell works")
    ctx.eq(v.ledger[1].judged, "appearance")
    w.settings.junkGreyGear = false
    w.slots[1] = armor(0, {id=70001})
    w.again()
    ctx.eq(#w.sold, 4)
    ctx.eq(w.row(70001).warning, "equipment")
end)

ct.test("junk118 white gear needs a confirmed or missing appearance", function(ctx)
    local w = setup(ctx, { armor(1), armor(1), armor(1), armor(1) }, {settings={junkGear=true}})
    w.appearance[70002] = "nosource"
    w.appearance[70003] = "missing"
    w.appearance[70004] = "error"
    w.run()
    ctx.eq(#w.sold, 2)
    ctx.eq(w.row(70003).warning, "uncollected")
    ctx.eq(w.row(70004).warning, "appearance")
    ctx.eq(w.row(70004).lock, nil)
end)

ct.test("junk118 trade goods need proof of no auction value", function(ctx)
    local w = setup(ctx, { cloth(), cloth(), cloth(), cloth(), cloth(), cloth() })
    w.quotes[70001] = {105, 7} -- nets 99 after the cut
    w.ns.db.prices[70001] = days(w.ns, {{6, 105}}) -- the proof needs a second price day
    w.quotes[70002] = {105, 8}
    w.quotes[70004] = {105, 0}
    w.ns.db.prices[70004] = days(w.ns, {{1, 500}})
    w.quotes[70005] = {107, 0} -- nets one copper above the merchant
    w.ns.db.prices[70006] = days(w.ns, {{0, 100}, {1, 100}, {2, 100}, {3, 100}, {4, 999999}, {5, 100}})
    w.run()
    ctx.ok(has(w.sold, 70001), "a 7 day old quote counts")
    ctx.ok(has(w.sold, 70006), "one spike four days ago does not hold junk")
    ctx.eq(#w.sold, 2, "8 day quote, no quote, a higher second source and a higher net all stay")
    ctx.eq(w.row(70003).judged, nil)
end)

ct.test("junk118 net equal to vendor sells and a lowball today does not", function(ctx)
    local w = setup(ctx, { cloth({vendor=95}), cloth({vendor=94}), cloth() })
    w.quotes[70001] = {100, 0}
    w.quotes[70002] = {100, 0}
    w.quotes[70003] = {50, 0}
    w.ns.db.prices[70001] = days(w.ns, {{1, 100}})
    w.ns.db.prices[70002] = days(w.ns, {{1, 100}})
    w.ns.db.prices[70003] = days(w.ns, {{1, 500}, {2, 500}, {3, 500}})
    w.run()
    ctx.eq(#w.sold, 1)
    ctx.eq(w.sold[1], 70001)
end)

ct.test("junk118 a failed source proves nothing", function(ctx)
    local w = setup(ctx, { cloth() })
    w.ns.db.prices[70001] = days(w.ns, {{0, 50}})
    Auctionator.API.v1.GetAuctionPriceByItemID = function() error("price source unavailable") end
    w.run()
    ctx.eq(#w.sold, 0)
end)

ct.test("junk118 only an exact Companion market proves no value", function(ctx)
    local w = setup(ctx, { cloth() })
    local ns = w.ns
    local key = ns.Core.marketKey
    local bucket = {market={key="Elsewhere-Alliance", faction="Alliance"},
        items={[70001]={p=ns.Prices.Encode({{day=ns.Core.Today()-1, copper=50}, {day=ns.Core.Today(), copper=50}})}}}
    ns.OutsideData.Attach({markets={["Elsewhere-Alliance"]=bucket}})
    ns.OutsideData.SetMarket(key, "Alliance")
    ns.Integrations.Start()
    ctx.ok(ns.OutsideData.Detect(), "the faction fallback bucket loads")
    w.run()
    ctx.eq(#w.sold, 0)
    ctx.eq(ns.OutsideData.ProofObs(70001), nil)
    bucket.market.key = key
    ns.OutsideData.Attach({markets={[key]=bucket}})
    ns.OutsideData.SetMarket(key, "Alliance")
    ctx.eq(#ns.OutsideData.ProofObs(70001), 2, "the exact bucket is a source")
    w.again()
    ctx.eq(#w.sold, 1)
end)

ct.test("junk118 excluded white items and purchases stay out", function(ctx)
    local items = {}
    for _, class in ipairs({0, 1, 6, 9, 11, 12, 13}) do items[#items+1] = {quality=1, class=class} end
    items[#items+1] = {quality=1, class=15, subclass=2}
    items[#items+1] = cloth({loc="INVTYPE_BAG"})
    items[#items+1] = cloth() -- purchased
    items[#items+1] = {quality=1, class=15, subclass=0} -- Miscellaneous Junk, no proof needed
    local w = setup(ctx, items)
    for _, i in ipairs(items) do w.quotes[i.id], w.ns.db.prices[i.id] = {50, 0}, days(w.ns, {{1, 50}}) end
    w.ns.Flips.AddLot(w.ns.db.lots, {itemID=70010, owner="Other", qty=1, unit=50, time=w.ns.Core.Now()})
    w.run()
    ctx.eq(#w.sold, 1)
    ctx.eq(w.sold[1], 70011)
end)

ct.test("junk118 a rebound hint never holds Junk and only warns elsewhere", function(ctx)
    local w = setup(ctx, { gray(), cloth() })
    local hint = w.ns.Rules.SuggestPrice({current=43,trend=67,basisUnit=22,vendorUnit=22,qty=1,goal=5000,cutBp=500})
    ctx.eq(hint.reason, "below 85% of trend")
    w.ns.rows = {{kind="sell", itemID=70001, suggest=hint}, {kind="sell", itemID=70002, suggest=hint}}
    w.quotes[70002] = {500, 0}
    w.run()
    ctx.eq(#w.sold, 1)
    ctx.eq(w.sold[1], 70001)
    local r = w.row(70002)
    ctx.eq(r.warning, "rebound")
    ctx.eq(r.lock, nil)
    w.ns.Merchant.Select("held")
    w.ns.rows = {{kind="sell", itemID=70002, suggest=hint}} -- the addon rebuilds its own rows after a sale
    w.ns.Merchant.Sell(w.row(70002))
    advance(ctx)
    ctx.eq(#w.sold, 2, "manual Sell from Held works")
end)

local function market(ns, id, ages, price, listings)
    local today = ns.Core.Today()
    for _, age in ipairs(ages) do
        local row = ns.db.junkDepth[today-age] or {}
        ns.db.junkDepth[today-age] = row
        local rows = {}
        for i = 1, listings or 3 do rows[#rows+1], rows[#rows+2] = price, 2 end
        row[id] = rows
    end
end

ct.test("junk118 market holds end with their evidence", function(ctx)
    local w = setup(ctx, { gray(), gray(), gray(), gray(), gray() })
    market(w.ns, 70001, {7,8,9,10,11,12,13}, 900)
    market(w.ns, 70002, {8,9,10,11,12,13}, 900)
    market(w.ns, 70003, {1,2,3,4,5,6,7}, 900)
    market(w.ns, 70003, {0}, 90)
    market(w.ns, 70004, {0,1,2,3,4}, 900, 201)
    market(w.ns, 70005, {0,1,2,3,4}, 900)
    w.ns.db.junkDepth[w.ns.Core.Today()-5] = w.ns.db.junkDepth[w.ns.Core.Today()-5] or {}
    w.ns.db.junkDepth[w.ns.Core.Today()-5][70005] = {1}
    w.run()
    ctx.eq(w.row(70001).warning, "sustained", "7 days old still holds")
    ctx.eq(w.row(70004).warning, "sustained", "201 listings are assessed")
    ctx.eq(w.row(70005).warning, "sustained", "a malformed day is ignored")
    ctx.ok(has(w.sold, 70002), "8 days old does not hold")
    ctx.ok(has(w.sold, 70003), "the newest sample is under vendor")
    ctx.eq(#w.sold, 2)
end)

ct.test("junk118 late data sells in the same batch", function(ctx)
    local w = setup(ctx, { gray(), gray(), gray() })
    w.cached[70001] = false
    w.busy[70002] = true
    w.show()
    advance(ctx, 0.5)
    ctx.eq(#w.sold, 0, "the batch waits for the late stacks")
    w.cached[70001], w.busy[70002] = nil, nil
    advance(ctx, 3)
    ctx.eq(#w.sold, 3)
    ctx.eq(w.sold[1], 70001)
    ctx.eq(w.ns.Merchant.visit.autoCount, 3)
end)

ct.test("junk118 a visit without late data has no delay", function(ctx)
    local w = setup(ctx, { gray() })
    w.show()
    advance(ctx, 0.5)
    ctx.eq(#w.sold, 1)
end)

local function judgedItems(n)
    local items = {}
    for i = 1, n do items[i] = cloth() end
    items[n+1] = gray()
    return items
end

local function quoteAll(w, n)
    for i = 1, n do w.quotes[70000+i], w.ns.db.prices[70000+i] = {50, 0}, days(w.ns, {{1, 50}}) end
end

ct.test("junk118 judged stacks sell last and at most twelve", function(ctx)
    local w = setup(ctx, judgedItems(14))
    quoteAll(w, 14)
    local v = w.run(12)
    ctx.eq(#w.sold, 13)
    ctx.eq(w.sold[1], 70015, "ordinary Junk goes first")
    ctx.eq(v.autoJudged, 12)
    ctx.ok(v.tabs.grey, "the Junk tab keeps the rest")
    ctx.eq(#v.groups.grey, 2)
    ctx.eq(v.groups.grey[1].judged, "value")
    ctx.eq(v.tab, "sold", "judged sales open on Sold")
    ctx.ok(v.judgedLeft)
    local u = w.ns.MerchantUI
    ctx.eq(u.check:IsShown(), true)
    ctx.eq(u.check:GetText(), "Check 12 sales. Use Buyback to undo a sale.")
    local row = u.rows[1]
    ctx.eq(row.values[2]:GetText(), "Check")
    local r, g, b = row.name:GetTextColor()
    ctx.eq(math.floor(r*100), 100); ctx.eq(math.floor(g*100), 50); ctx.eq(math.floor(b*100), 0)
    ctx.eq(w.said("Sold because auctions pay no more than this merchant."), 12)
    ctx.eq(w.said("Check 12 sales. Use Buyback to undo a sale."), 1)
    ctx.eq(w.said("|cffff8000"), 13, "color and words")
    w.ns.Merchant.Select("grey")
    ctx.eq(u.rows[1].values[1]:GetText(), "Check", "marked before the sale")
    local open, shown = u.confirmation.Open
    u.confirmation.Open = function(q) shown = q.summary; return open(q) end
    w.ns.Widgets.Control(u.all).buttons[1]:Click()
    ctx.eq(#v.pending, 2)
    ctx.ok(shown:find("Check 2 sales", 1, true), "the confirmation marks judged stacks")
    u.confirmation.confirm:Click()
    advance(ctx)
    ctx.eq(#w.sold, 15, "a deliberate sale takes the rest")
end)

ct.test("junk118 one judged sale uses the singular", function(ctx)
    local w = setup(ctx, { cloth() })
    quoteAll(w, 1)
    w.run()
    ctx.eq(w.said("Check 1 sale. Use Buyback to undo a sale."), 1)
    ctx.eq(w.ns.MerchantUI.check:GetText(), "Check 1 sale. Use Buyback to undo a sale.")
end)

ct.test("junk118 judged stacks need chat or the Sold tab", function(ctx)
    local w = setup(ctx, judgedItems(1), {settings={merchantChat=false, merchantLedger=false}})
    quoteAll(w, 1)
    local v = w.run()
    ctx.eq(#w.sold, 1)
    ctx.eq(w.sold[1], 70002)
    ctx.eq(v.groups.grey[1].itemID, 70001)
end)

ct.test("junk118 chat alone reports judged sales", function(ctx)
    local w = setup(ctx, judgedItems(1), {settings={merchantWindow=false}})
    quoteAll(w, 1)
    w.run()
    ctx.eq(#w.sold, 2)
    ctx.eq(w.said("Check 1 sale."), 1)
end)

ct.test("junk118 settings for existing and new profiles", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local D = ctx.ns.Defaults
    local old = D.FillSettings({autoSellGreys=true, junkGear=false})
    ctx.eq(old.junkWhites, false)
    ctx.eq(old.junkGreyGear, true)
    ctx.eq(D.FillSettings({junkWhites=true}).junkWhites, true)
    local new = D.FillSettings(nil)
    ctx.eq(new.junkWhites, true)
    ctx.eq(new.junkGreyGear, true)
    for _, key in ipairs({"junkgreygear", "junkwhites", "junkgear"}) do
        ctx.ok(ctx.ns.Slash.Run("set " .. key .. " off")[1]:find(key, 1, true), key)
    end
    ctx.eq(ctx.ns.db.settings.junkGreyGear, false)
end)

ct.test("junk118 quest, KeepThat, ignored and demand still block", function(ctx)
    local w = setup(ctx, { gray(), armor(0), gray(), cloth(), gray() })
    local ns = w.ns
    quoteAll(w, 4)
    C_Container.GetContainerItemQuestInfo = function(_, slot)
        return {isQuestItem=false, isActive=false, questID=slot == 1 and 42 or nil}
    end
    KeepThat_ShouldKeep = function(id) return id == 70002 end
    ns.db.ignored[70003] = true
    for i = 0, 2 do
        ns.ledger.s.postings[#ns.ledger.s.postings+1] = {id=900+i, itemID=70004, status="sold", receipt=true,
            owner="Buyer", market=ns.Core.marketKey, day=ns.Core.Today() - math.min(i, 1), salePrice=2000,
            consignment=100, qty=1}
    end
    w.run()
    ctx.eq(#w.sold, 1)
    ctx.eq(w.sold[1], 70005)
    ctx.eq(w.row(70002).lock, "keep")
    ctx.eq(w.row(70003).lock, "keep")
    ctx.eq(w.row(70004).warning, "demand")
end)

ct.test("junk118 one log line per visit counts reasons and appearances", function(ctx)
    local w = setup(ctx, { armor(0), armor(0), armor(0), cloth(), gray() })
    w.appearance[70001] = "missing"
    w.appearance[70002] = "error"
    w.appearance[70003] = "nosource"
    w.quotes[70004] = {50, 0}
    w.ns.db.prices[70004] = days(w.ns, {{1, 50}})
    C_Container.GetContainerItemQuestInfo = function(_, slot)
        if slot == 5 then return nil end
        return {isQuestItem=false, isActive=false}
    end
    w.run()
    local line = w.ns.Merchant.lastSummary
    ctx.eq(line, "visit held_quest=1 held_uncollected=1 none=1 collected=0 uncollected=1 unknown=1 judged=2")
    ctx.ok(not line:find("70001", 1, true))
    local n = 0
    for _, l in ipairs(w.ns.Log.Lines()) do if l:find("[merchant] visit", 1, true) then n = n + 1 end end
    ctx.eq(n, 1)
    w.ns.LogWindow.Copy()
end)

ct.test("junk118 Sell All leaves tools, sets and uncollected gear for a single Sell", function(ctx)
    local w = setup(ctx, {
        armor(0,{id=70001}),
        {id=2901, quality=1, class=2, subclass=0, loc="INVTYPE_WEAPON"},
        armor(0,{id=70003}),
        armor(0,{id=70004}),
    }, {auto=false, settings={junkGear=true}})
    w.appearance[70001] = "missing"
    w.settings.minPoints = 3
    C_EquipmentSet = { GetEquipmentSetIDs=function() return {1} end, GetItemIDs=function() return {70003} end }
    w.run()
    local m = w.ns.Merchant
    m.Select("held")
    for _, id in ipairs({70001, 2901, 70003}) do
        local r, tab = w.row(id)
        ctx.eq(tab, "held"); ctx.eq(r.lock, nil)
    end
    ctx.eq(#m.Selection(m.visit), 0, "nothing here belongs in a bulk sale")
    m.Sell()
    advance(ctx)
    ctx.eq(#w.sold, 0)
    m.Sell(w.row(70001))
    advance(ctx)
    ctx.eq(#w.sold, 1); ctx.eq(w.sold[1], 70001)
end)

-- Weak or old evidence.
ct.test("evidence119 a valuable white item is held, a cheap one sells", function(ctx)
    local w = setup(ctx, {
        {quality=1, vendor=25, count=5},
        {quality=1, vendor=22},
        {quality=1, vendor=25},
        armor(1, {vendor=25}),
        gray({vendor=25}),
    }, {settings={junkGear=true}})
    w.quotes[70001] = {200000, 0}
    w.quotes[70002] = {43, 0} -- under the 500 copper Junk minimum
    w.quotes[70003] = {200000, 0}
    w.ns.db.prices[70003] = days(w.ns, {{1, 26}}) -- another source disagrees
    w.quotes[70004] = {200000, 0}
    w.quotes[70005] = {200000, 0}
    local v = w.run()
    ctx.eq(#w.sold, 3)
    ctx.ok(has(w.sold, 70002), "a cheap listing does not hold white junk")
    ctx.ok(has(w.sold, 70003), "one source's odd listing is not enough")
    ctx.ok(has(w.sold, 70005), "gray items are not tested")
    for _, id in ipairs({70001, 70004}) do
        local r = w.row(id)
        ctx.eq(r and r.warning, "sustained", "held " .. id)
        ctx.eq(r and r.lock, nil, "manual Sell stays possible")
    end
    w.ns.Merchant.Select("held")
    v.detail = w.row(70001)
    w.ns.MerchantUI.Draw(v)
    ctx.eq(w.ns.MerchantUI.status:GetText(), "Post it on the Auction House, or click Sell.")
    w.ns.Merchant.Sell(w.row(70001))
    advance(ctx)
    ctx.ok(has(w.sold, 70001), "a deliberate Sell works")
end)

ct.test("evidence119 an unknown house does not overstate the auction", function(ctx)
    local w = setup(ctx, { {quality=1, vendor=25} })
    w.quotes[70001] = {600, 0} -- clears the minimum at 5% and not at 15%
    w.settings.house, w.ns.state.house = "auto", "faction"
    w.run()
    ctx.eq(#w.sold, 0, "faction house holds")
    w.ns.state.house = nil
    w.again()
    ctx.eq(#w.sold, 1, "unknown house uses the neutral cut")
end)

ct.test("evidence119 one price day proves nothing about a trade good", function(ctx)
    local w = setup(ctx, { cloth() })
    w.quotes[70001] = {1, 0}
    w.run()
    ctx.eq(#w.sold, 0, "one listing on one day")
    w.ns.db.prices[70001] = days(w.ns, {{1, 1}})
    w.again()
    ctx.eq(#w.sold, 1, "two price days")
end)

ct.test("evidence119 an unanswered appearance is asked once more", function(ctx)
    local w = setup(ctx, { armor(0), armor(0) })
    w.appearance[70001], w.appearance[70002] = "error", "error"
    w.show()
    advance(ctx, 0.5)
    ctx.eq(#w.sold, 0, "the batch waits for the answer")
    w.appearance[70001], w.appearance[70002] = nil, "missing"
    advance(ctx, 3)
    ctx.eq(#w.sold, 1)
    ctx.eq(w.sold[1], 70001)
    ctx.eq(w.ns.Merchant.visit.autoJudged, 0, "an answered appearance is not Check")
    ctx.eq(w.row(70002).warning, "uncollected")
end)

ct.test("evidence119 a stale price never tells Classic Era to sync the Companion", function(ctx)
    local w = setup(ctx, { {quality=2, class=7} })
    local v = w.run()
    ctx.eq(w.row(70001).warning, "stale")
    w.ns.Merchant.Select("held")
    v.detail = w.row(70001)
    w.ns.MerchantUI.Draw(v)
    local text = w.ns.MerchantUI.status:GetText()
    if ctx.client == "era" then ctx.eq(text, "Run a full scan today.")
    else ctx.eq(text, "Run a full scan today, or sync the Companion and /reload.") end
end)
