-- Shared helpers for p12's ct tests (ct.test files require this). The Auctionator mock is the shared fixture
-- (tests/fixtures/auctionator.lua, G4.3); the auction house windows are built the way Blizzard builds them (p09).
local H = {}
local here = debug.getinfo(1, "S").source:match("^@(.*)/[^/]+$")
H.fixture = assert(loadfile(here .. "/../fixtures/auctionator.lua"))()

-- Days of flat history for item ids (enough price days for Medium confidence).
function H.history(ctx, ids, unit, days)
    local today = ctx.ns.Core.Today()
    for _, id in ipairs(ids) do
        local flat = {}
        for d = days or 10, 1, -1 do flat[#flat + 1] = today - d; flat[#flat + 1] = unit end
        ctx.ns.db.prices[id] = flat
    end
end

-- Explicit live depth for tests of actionable resale plans.
function H.tiers(ctx, prices, qty, nextPrice)
    for id, price in pairs(prices) do
        ctx.ns.Core.books[id] = { price = price, qty = qty, nextPrice = nextPrice, at = ctx.ns.Adapter.Clock() }
    end
end

-- Auctionator with today's prices for the given ids, a scan universe and the scan-done callback.
-- opts.vendor = copper | function(id): the vendor SELL price the client's item info reports (GetItemInfo field 11).
-- opts.merchantBuy: what Auctionator's GetVendorPriceByItemID returns (a merchant buy price; SellThat never reads it).
function H.market(ctx, prices, opts)
    opts = opts or {}
    local vendor = opts.vendor or 10
    local function info(id) return id == 4306 and "Silk Cloth" or "Item " .. id, nil, 1, 1, 0, "", "", 1, "", 134400, type(vendor) == "function" and vendor(id) or vendor end
    if C_Item then C_Item.GetItemInfo = info end
    if GetItemInfo then GetItemInfo = info end
    local ages, universe = {}, {}
    for id in pairs(prices) do ages[id] = opts.age or 0; universe[#universe + 1] = id end
    table.sort(universe)
    local au = H.fixture({ prices = prices, ages = ages, universe = universe, dbUpdate = opts.dbUpdate, merchantBuy = opts.merchantBuy, onVendor = opts.onVendor })
    ctx.ns.Integrations.Start()
    return au
end

function H.legacyWindow(names)
    local f = CreateFrame("Frame", "AuctionFrame", UIParent)
    f:SetSize(832, 447)
    f:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 0, -100)
    f:Show()
    f.numTabs = 0
    local clicked = {}
    -- Blizzard's click selects through PanelTemplates_SetTab, which enables the tab it leaves. A disabled tab ignores Click().
    AuctionFrameTab_OnClick = function(self) clicked[#clicked + 1] = self:GetID(); PanelTemplates_SetTab(f, self:GetID()) end
    for i, text in ipairs(names) do
        local b = CreateFrame("Button", "AuctionFrameTab" .. i, f)
        b:SetID(i)
        b:SetText(text)
        b:SetScript("OnClick", function(self) AuctionFrameTab_OnClick(self) end)
        f.numTabs = i
    end
    f.selectedTab = 1
    return f, clicked
end

function H.modernWindow(names)
    local f = CreateFrame("Frame", "AuctionHouseFrame", UIParent)
    f:SetSize(900, 600)
    f:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 0, -100)
    f:Show()
    f.Tabs = {}
    for i, text in ipairs(names) do
        local b = CreateFrame("Button", "AuctionHouseFrameTab" .. i, f)
        b:SetID(i); b:SetText(text)
        b:SetScript("OnClick", function() PanelTemplates_SetTab(f, i) end)
        f.Tabs[i] = b
    end
    f.numTabs = #names
    f.selectedTab = 1
    function f:SetDisplayMode() self.mode = (self.mode or 0) + 1 end
    return f
end

-- The auction house window of the running client with Auctionator's tabs after Blizzard's.
function H.ahWindow(ctx)
    if ctx.client == "era" then
        return H.legacyWindow({ "Browse", "Bids", "Auctions", "Shopping", "Selling", "Cancelling", "Auctionator" })
    end
    return H.modernWindow({ "Buy", "Sell", "Auctions", "Shopping", "Selling", "Cancelling", "Auctionator" })
end

-- The addon menu asks this at login. An addon that runs proves that addons are on.
H.CLIENT = { gameRules = { UserAddonsDisabled = false } }

-- What SellThat does when the client or an optional addon lacks a name. The labels are in scenarios.json ("expectedAbsent").
function H.loginFallbacks(ctx)
    local ns = ctx.ns
    ctx.eq(ns.Integrations.Status("auctionator"), "not detected", "no price addon")
    ctx.eq(ns.OutsideData.Data(), nil, "no companion data")
    ctx.eq(ns.Adapter.Resolve((ctx.client == "era" and "AuctionFrame" or "AuctionHouseFrame") .. "Tab4"), nil, "no auction tab yet")
    if ctx.client == "era" then ctx.eq(ns.Minimap.compartmentRegistered, false, "minimap button only") end
    ctx.character({ bags = { [0] = { slots = { [1] = { id = 25, count = 1 } } }, [4] = { id = 4496, slots = { [1] = { id = 25, count = 2 } } } } })
    ctx.eq(ns.Adapter.ContainerItemID(0, 2), nil, "empty bag slot")
    local stacks = ns.Adapter.BagStacks(true)
    ctx.eq(stacks[1] and stacks[1].qty, 3, "first and last bag read")
    ctx.character({ bags = false })
    local hooks = ctx.entry("hooks")
    local posts, money = hooks:match("^posts:([^;]*)"), hooks:match(";money:(.*)$")
    if ctx.client == "era" then
        ctx.ok(posts:find("StartAuction", 1, true) and not posts:find("PostItem", 1, true), "old auction API hooked")
    else
        ctx.ok(posts:find("PostItem", 1, true) and not money:find("PlaceAuctionBid", 1, true), "new auction API hooked")
        ctx.ok(hooks:find("mask:ContainerFrame:UpdateItems", 1, true), "bag frames hooked")
    end
end

function H.auctionFallbacks(ctx)
    ctx.eq(ctx.ns.AHTab.kind, ctx.client == "era" and "legacy" or "modern", "auction window kind")
    ctx.ok(ctx.entry("ahtab"):match("^%a*tab%a*;conflicts=0$"), "own auction tab")
    ctx.eq(ctx.ns.Adapter.Resolve(ctx.ns.AHTab.frame:GetName() .. "Tab4"), ctx.ns.AHTab.button, "the free number 4 is SellThat's tab")
end

-- Opens the auction house: Blizzard's own window when its UI code is loaded (ct test --ui-source), else the copy above.
function H.openAH(ctx)
    ctx.state({ auctions = { open = true, rows = {} } })
    if not (ctx.client == "era" and AuctionFrame or AuctionHouseFrame) then
        H.ahWindow(ctx)
        ctx.fire("AUCTION_HOUSE_SHOW")
    end
end

-- One mail taken and collected: the take hook, then the inbox without that mail (MAIL_INBOX_UPDATE).
function H.collect(ctx, mail, kind)
    local A = ctx.ns.Adapter
    local inbox = { mail }
    A.InboxMail = function(i) return inbox[i] end
    A.InboxCount = function() return #inbox end
    ctx.ns.Core.OnMailTaken(kind, mail.index or 1)
    table.remove(inbox, mail.index or 1)
    ctx.fire("MAIL_INBOX_UPDATE")
end

function H.settle(ctx, ns)
    for _ = 1, 400 do
        ctx.advance(0.1)
        if not ns.Core.sweeping then break end
    end
    ctx.advance(2)
end

function H.said(ctx, text)
    return table.concat(ctx.said(), "\n"):find(text, 1, true) ~= nil
end

function H.page(ctx,v,index)
    if not v.pageMenu:IsVisible() then
        local nav=v.navigation
        ctx.ok(nav.Reveal(v.navRows[index].id), "navigation at "..v.width)
        for _,b in ipairs(nav.buttons) do
            if b:IsVisible() and b.boundRow.id==v.navRows[index].id then b:Click(); return end
        end
        error("unreachable navigation row")

    else
        local c=ctx.ns.Widgets.Control(v.pageMenu)
        c.buttons[1]:Click()
        c.menu.buttons[index]:Click()
    end
end

function H.click(ctx,host)
    ctx.ns.Widgets.Control(host).buttons[1]:Click()
end

-- A merchant visit over synthetic bags: one stack per item, in one backpack or spread over opts.bags = { slots per
-- bag, from bag 0 }. An item is { id, quality, class, subclass, loc, vendor, count, name }. The world keeps what the
-- game answers in tables the test changes: quotes[id] = { price, age } (Auctionator), appearance[id] ("missing" or "error"),
-- quest[id], kept[id] (KeepThat), cached[id] = false. world.put() fills the bags again for another visit.
function H.world(ctx, items, opts)
    opts = opts or {}
    ctx.fire("PLAYER_LOGIN")
    local ns = ctx.ns
    local A, s = ns.Adapter, ns.db.settings
    local host = CreateFrame("Frame", "MerchantFrame", UIParent)
    host:SetSize(330, 454)
    host:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 15, -85)
    host:Show()
    local sizes = opts.bags or { #items }
    local world = { slots = {}, sold = {}, chat = {}, purse = 1000, quotes = {}, appearance = {}, quest = {},
        kept = {}, cached = {}, ns = ns, settings = s }
    local byID = {}
    for i, item in ipairs(items) do item.id = item.id or 70000 + i; byID[item.id] = item end
    local function key(bag, slot) return bag * 1000 + slot end
    function world.put()
        local n = 0
        for bag, size in ipairs(sizes) do
            for slot = 1, size do
                n = n + 1
                world.slots[key(bag - 1, slot)] = items[n]
            end
        end
    end
    world.put()
    A.Money = function() return world.purse end
    A.CharKey = function() return "Buyer" end
    A.IsAddOnLoaded = function(name) return name == "KeepThat" end
    KeepThat_ShouldKeep = function(id) return world.kept[id] == true end
    H.market(ctx, {})
    Auctionator.API.v1.GetAuctionPriceByItemID = function(_, id) return world.quotes[id] and world.quotes[id][1] end
    Auctionator.API.v1.GetAuctionAgeByItemID = function(_, id) return world.quotes[id] and world.quotes[id][2] end
    A.ItemClass = function(id)
        local i = byID[id]
        return i.class or 15, i.subclass or 0, i.loc or ""
    end
    A.ItemInfo = function(id)
        id = tonumber(id) or A.ItemIDFromLink(id)
        if not byID[id] or world.cached[id] == false then return nil end
        return byID[id].name or "Item " .. id, byID[id].vendor or 100
    end
    A.CachedItemName = function(id) if byID[id] and world.cached[id] ~= false then return "Item " .. id end end
    C_Item.IsItemDataCachedByID = function(id) return world.cached[id] ~= false end
    C_Item.GetItemSpell = function() return nil end
    C_EquipmentSet = nil
    if C_TooltipInfo then C_TooltipInfo.GetBagItem = function() return { lines = { { leftText = "Item" } } } end end
    C_TransmogCollection = C_TransmogCollection or {}
    C_TransmogCollection.GetItemInfo = function(id)
        id = tonumber(id) or A.ItemIDFromLink(id)
        if world.appearance[id] == "error" then error("lookup failed") end
        return id, id
    end
    C_TransmogCollection.AccountCanCollectSource = function() return true, true end
    C_TransmogCollection.PlayerHasTransmogItemModifiedAppearance = function(source)
        return world.appearance[source] ~= "missing"
    end
    C_Container.GetContainerNumSlots = function(bag) return sizes[bag + 1] or 0 end
    local function at(bag, slot) return world.slots[key(bag, slot)] end
    C_Container.GetContainerItemID = function(bag, slot) local i = at(bag, slot); return i and i.id end
    C_Container.GetContainerItemInfo = function(bag, slot)
        local i = at(bag, slot)
        if i then
            return { itemID = i.id, stackCount = i.count or 1, isLocked = false, isBound = false, quality = i.quality }
        end
    end
    C_Container.GetContainerItemQuestInfo = function(bag, slot)
        local i = at(bag, slot)
        return { isQuestItem = false, isActive = false, questID = i and world.quest[i.id] and 42 or nil }
    end
    C_Container.UseContainerItem = function(bag, slot)
        local i = at(bag, slot)
        world.sold[#world.sold + 1] = i.id
        world.slots[key(bag, slot)] = nil
        world.purse = world.purse + (i.vendor or 100) * (i.count or 1)
        ctx.fire("BAG_UPDATE_DELAYED")
    end
    DEFAULT_CHAT_FRAME = { AddMessage = function(_, message) world.chat[#world.chat + 1] = message end }
    function world.advance(seconds)
        for _ = 1, math.floor((seconds or 6) / 0.1) do ctx.advance(0.1) end
    end
    function world.run(seconds)
        ctx.fire("MERCHANT_SHOW")
        world.advance(seconds)
        return ns.Merchant.visit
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

function H.near(ctx, got, want, slack, message)
    ctx.ok(type(got) == "number" and math.abs(got - want) <= slack, ("%s: got %s, want %s"):format(message, tostring(got), want))
end

-- The visible text regions below a frame, top to bottom.
function H.texts(frame)
    local found = {}
    local function scan(f)
        for _, r in ipairs({ f:GetRegions() }) do
            local text = r.GetText and r:IsVisible() and r:GetText()
            if text and text ~= "" then found[#found + 1] = r end
        end
        for _, c in ipairs({ f:GetChildren() }) do if c:IsVisible() then scan(c) end end
    end
    scan(frame)
    table.sort(found, function(a, b) return (a:GetTop() or 0) > (b:GetTop() or 0) end)
    return found
end

function H.shows(frame, text)
    for _, r in ipairs(H.texts(frame)) do if r:GetText() == text then return r end end
end

-- Opens the Report window tab of Settings, Appearance.
function H.reportTab(S)
    S.Open("appearance")
    S.shared.tabs.buttons[3]:Click()
end

-- Clicks the visible button with this title.
function H.press(frame, title)
    for _, r in ipairs(H.texts(frame)) do
        if r:GetText() == title and r:GetParent().Click then r:GetParent():Click(); return true end
    end
    error("no button: " .. title, 2)
end

return H
