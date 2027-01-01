-- Optional CheckThat browser pilot. This folder stays outside make test-ct.
local ct = ...
local here = debug.getinfo(1, "S").source:match("^@(.+)[/\\][^/\\]+$")
local H = assert(loadfile(here .. "/../ct/helpers.lua"))()
local target = 20007

local function market(ctx)
    local ns = ctx.ns
    ctx.character({ money = 100000000, bags = { [0] = { slots = { [1] = { id = 20002, count = 5 } } } } })
    ns.db.settings.scanMin, ns.db.settings.flipQty, ns.db.settings.house = 1, 3, "faction"
    local ids, prices = {}, {}
    for id = 20001, 28000 do
        ids[#ids + 1] = id
        prices[id] = id <= 20300 and 5000 or 9000
    end
    ns.OutsideData.Speed = function() return 5000 end
    H.tiers(ctx, prices, 1, 10000)
    local au = H.market(ctx, prices, { dbUpdate = true })
    H.history(ctx, ids, 10000, 30)
    au.scanDone()
    H.settle(ctx, ns)
    ctx.ok(au.reads.price >= 8000 and #ns.plan.picks > 50, "scan populates a long resale list")
end

-- The synthetic host has seven tabs. Use the first anchor and spacing from
-- Blizzard_AuctionUI.xml and Blizzard_AuctionHouseFrame.xml. SellThat places tab eight.
local function auctionHouse(ctx)
    local frame = H.ahWindow(ctx)
    local era = ctx.client == "era"
    local base = frame:GetName() .. "Tab"
    for i = 1, 7 do
        local b = _G[base .. i]
        b:SetSize(100, 32)
        if i > 1 then
            b:SetPoint("LEFT", _G[base .. (i - 1)], "RIGHT", era and -8 or -15, 0)
        elseif era then
            b:SetPoint("TOPLEFT", frame, "BOTTOMLEFT", 15, 12)
        else
            b:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 20, -28)
        end
    end
    ctx.fire("AUCTION_HOUSE_SHOW")
    H.settle(ctx, ctx.ns)
    return _G[base .. "8"]
end

local function targetRow(list)
    for _, row in ipairs(list.rows) do
        if row:IsVisible() and row.entry and row.entry.itemID == target then return row end
    end
end

ct.test("Auction house browser journey", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    market(ctx)
    local ns = ctx.ns
    local details, loaded = ns.Adapter.ItemDetails, false
    ns.Adapter.ItemDetails = function(id)
        if id ~= target then return details(id) end
        if loaded then return "Silk Market Sample", 2, 134400 end
    end
    local tab = auctionHouse(ctx)
    local capture = ctx.capture or function() return false end
    if ctx.capture then
        local x, y, w, h = tab:GetRect()
        ctx.ok(x and y and w > 0 and h > 0, "SellThat tab has a hit area")
    end
    local driven = capture("auction-house-open")
    if not driven then ctx.click(tab) end
    ctx.ok(SellThatAHPanel:IsVisible(), "auction panel opens")
    local view = ns.View.report
    driven = driven or capture("sellthat-open")
    if not driven then ctx.click(view.navigation.buttons[3]) end
    ctx.eq(view.page, "buy", "Buy to Resell opens")
    local list = view.oppList
    driven = driven or capture("resale-list")
    if not driven then ctx.scroll(list.shared.scroll, -5) end
    ctx.ok(list:CurrentPixel() > 0, "wheel scrolls the resale list")
    ctx.ok(#list.rows <= list.visible + 2, "row pool stays bounded")
    -- CT changes the offset without firing OnVerticalScroll. Paint that same offset.
    list:ScrollToPixel(list:CurrentPixel())
    local row = targetRow(list)
    ctx.ok(row and row.name:GetText() == "Item 20007", "pending item is visible")
    if not driven and not capture("resale-scrolled") then ctx.click(row:GetParent()) end
    ctx.eq(view.detailID, target, "row selects the pending item")
    ctx.ok(view:DetailText():find("Item 20007", 1, true), "detail identifies the pending item")
    capture("item-selected")

    local redraws, refreshes, refresh = ns.View.redraws, 0, ns.Core.Refresh
    ns.Core.Refresh = function(...) refreshes = refreshes + 1; return refresh(...) end
    loaded = true
    ctx.fire("GET_ITEM_INFO_RECEIVED", target, true)
    ctx.advance(1) -- includes the model's one-second refresh debounce
    ctx.eq(ns.View.redraws, redraws + 1, "one delayed redraw")
    ctx.eq(refreshes, 0, "no model refresh")
    row = targetRow(list)
    ctx.ok(row and row.name:GetText() == "Silk Market Sample", "row shows the received name")
    ctx.eq(view.detailID, target, "selection survives the update")
    ctx.ok(view:DetailText():find("Silk Market Sample", 1, true), "detail shows the received name")
    capture("item-loaded")
end)

ct.test("Buy works while the scan is still read browser journey", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    market(ctx)
    local ns, C = ctx.ns, ctx.ns.Core
    local capture = ctx.capture or function() return false end
    for id = 27001, 27005 do ns.db.vendorSell[id], ns.db.names[id] = 12000, "Vendor deal " .. (id - 27000) end
    ns.Adapter.CachedSellPrice = function(id) return ns.db.vendorSell[id] end
    C.VerifyAvailability = function() return false end -- no live answers in this scene
    local searches, during = {}, nil
    ns.Auctionator.SearchOne = function(id) searches[#searches + 1], during = id, C.sweeping; return true, "searched" end
    ctx.click(auctionHouse(ctx))
    local view = ns.View.report
    ctx.click(view.navigation.buttons[4])
    ctx.eq(view.page, "vendor", "Buy to Vendor opens")
    C.Sweep("callback")
    for _ = 1, 50 do if C.dealsReady then break end ctx.advance(.02) end
    ctx.ok(C.dealsReady and C.sweeping, "the scan is still read")
    view:DrawProgress()
    local row
    for _, r in ipairs(view.oppList.rows) do if r:IsVisible() and r.entry and r.entry.action == "buy" then row = row or r end end
    ctx.ok(row and row.entry.enabled, "a deal can be bought")
    if not capture("buy-while-reading") then H.click(ctx, row.action) end
    ctx.eq(#searches, 1, "one click, one search")
    ctx.ok(searches[1] >= 27001 and searches[1] <= 27005, "for a vendor deal")
    ctx.eq(during, true, "before the scan is read to its end")
    capture("buy-clicked")
end)
