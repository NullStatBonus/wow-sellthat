-- Code review fixes in the report and the auction house surfaces: Finance rows and history cache, Sell staging
-- confirmed from the sell slot, Open scan tab on both hosts, /st bought with a hyperlink, the owner of lots,
-- a tab number taken by a later tab, and the keyboard under combat lockdown.
-- ct.test
local ct = ...
local H = require("helpers")

local SILK = 4306

local function setup(ctx, bags)
    ctx.fire("PLAYER_LOGIN")
    ctx.ns.db.settings.house, ctx.ns.db.settings.scanMin = "faction", 1
    H.history(ctx, { SILK }, 10000)
    H.market(ctx, { [SILK] = 10000 }, { age = 0 })
    ctx.character({ money = 1000000, bags = bags })
end

ct.test("Finance with 365 recorded days binds only the rows in view and keeps its history until the data changes", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns = ctx.ns
    ctx.character({ money = 10000 })
    local store = ns.db.money.chars[ns.Adapter.CharKey()]
    local today = ns.Core.Today()
    for d = 1, 365 do store.days[today - d] = { o = d, c = d + 1, u = 0, i = {}, p = {} } end
    ns.View.MoneyChanged() -- the record was written outside the money watch
    ctx.slash("/st")
    local v = ns.View.report
    v.range, v.mode = "all", "values"
    v:SetPage("fin")
    v:FullHistory(true)
    ctx.ok(#v.finList.entries > 365, "an entry for every day: " .. #v.finList.entries)
    local limit = math.ceil(v.fgeo.view[4] / 24) + 2
    ctx.ok(#v.finList.rows <= limit, ("frames %d, at most %d (visible rows + 2)"):format(#v.finList.rows, limit))
    -- scroll the whole page: no frame is created, and the last entry gets its turn
    local created, create = 0, ns.Adapter.CreateFrame
    ns.Adapter.CreateFrame = function(...) created = created + 1; return create(...) end
    for i=1,#v.finList.entries do v.finList:EnsureVisible(i) end
    ns.Adapter.CreateFrame = create
    ctx.ok(created <= limit, "a whole scroll creates at most the visible rows + 2 frames: " .. created)
    ctx.ok(#v.finList.rows <= limit, "the pool stays bounded: " .. #v.finList.rows)
    local bound = 0
    for _, row in ipairs(v.finList.rows) do if row.entry then bound = bound + 1 end end
    ctx.ok(bound > 0, "the end of the list is bound")
    v.finList:ScrollToPixel(0)

    -- history is computed once per scope, range and data revision
    local calls = 0
    for _, name in ipairs({ "Balances", "Sources", "Flips", "Postings" }) do
        local original = ns.Finance[name]
        ns.Finance[name] = function(...) calls = calls + 1; return original(...) end
    end
    v:Redraw()
    calls = 0
    v:SelectDay(today - 3)
    v:SelectSource("quest")
    v:SelectSource(nil)
    v:Redraw()
    ctx.eq(calls <= 1, true, "a selection or a redraw of the same scope scans no history: " .. calls)
    local before = calls
    ctx.slash("/st") -- close the report
    ctx.character({ money = 12000 })
    ctx.advance(1)
    ctx.eq(calls, before, "a purse update while the finance page is hidden recomputes nothing")
    ctx.slash("/st")
    v:SetPage("fin")
    v:FullHistory(true)
    ctx.advance(1)
    ctx.ok(calls > before, "the new revision is computed when the page shows again")
    before = calls
    v:Redraw(); v:Redraw()
    ctx.eq(calls, before, "and once")
end)

ct.test("Finance counts only the selected character's purchases and names the old lots with no character", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns = ctx.ns
    ctx.character({ money = 10000 })
    local me = ns.Adapter.CharKey()
    ns.Flips.AddLot(ns.db.lots, { itemID = SILK, qty = 2, unit = 100, time = ns.Core.Now(), owner = me })
    ns.Flips.AddLot(ns.db.lots, { itemID = SILK, qty = 5, unit = 100, time = ns.Core.Now(), owner = "Other-Realm" })
    ns.Flips.AddLot(ns.db.lots, { itemID = SILK, qty = 3, unit = 100, time = ns.Core.Now() })
    ctx.slash("/st")
    local v = ns.View.report
    v:SetPage("fin")
    v:FullHistory(true)
    local unsold, note
    for _, e in ipairs(v.finList.entries) do
        if e.text == "Bought and unsold" then unsold = e end
        if e.kind == "note" and e.text:find("without a character", 1, true) then note = e end
    end
    ctx.eq(unsold.cols[1], "2", "this character's two items, not the other character's or the old lots")
    ctx.eq(unsold.cols[3], ctx.ns.Format.Coins(200), "and their exact cost")
    ctx.ok(note and note.text:find("3 items", 1, true), "the old lots are named apart")
    local owners = {}
    local basis = ns.Flips.Basis
    ns.Flips.Basis = function(lots, id, owner) owners[#owners + 1] = owner; return basis(lots, id, owner) end
    v:SetPage("sell")
    v:Redraw()
    ns.Flips.Basis = basis
    for _, o in ipairs(owners) do ctx.eq(o, me, "the detail asks for this character's lots") end
end)

ct.test("Sell stages one stack, says its quantity and shows success only when the sell slot confirms it", function(ctx)
    setup(ctx, { [0] = { slots = { [1] = { id = SILK, count = 20 }, [2] = { id = SILK, count = 20 } } } })
    local ns = ctx.ns
    ns.Core.Sweep()
    ctx.fire("AUCTION_HOUSE_SHOW")
    H.settle(ctx, ns)
    local row = ns.Core.NextSell()
    ctx.eq(row.qty, 40, "the row counts both stacks")
    local placements, held = 0, nil
    if ctx.client == "era" then
        AuctionFrameAuctions = { IsVisible=function() return true end }
        AuctionsItemButton = { IsVisible=function() return true end, Click=function() placements = placements + 1 end }
        GetCursorInfo = function() return held, SILK end
        ClearCursor = function() held = nil end
        C_Container.PickupContainerItem = function() held = "item" end
    else
        local f = AuctionHouseFrame or H.modernWindow({ "Buy", "Sell", "Auctions" })
        f.SetPostItem = function() placements = placements + 1 end
        ItemLocation = { CreateFromBagAndSlot=function() return {} end }
    end
    local function slot(count)
        if ctx.client == "era" then
            ctx.mock("GetAuctionSellItemInfo", { returns = { "Silk Cloth", 1, count, 1, true, 0, 0, count, count, SILK } })
        else
            local f = AuctionHouseFrame or H.modernWindow({ "Buy", "Sell", "Auctions" })
            f.CommoditiesSellFrame = { GetItem = function() return { slot = true } end }
            ctx.mock("C_Item.GetItemID", { returns = { SILK } })
            ctx.mock("C_Item.GetStackCount", { returns = { count } })
        end
    end
    slot(5)
    local msg = ns.Report.Sell(row)
    ctx.ok(msg:find("Open Selling in Auctionator", 1, true), "a sell slot with another quantity is not staging: " .. msg)
    ctx.eq(ns.Core.IsStaged(SILK), false, "not marked as staged")
    slot(20)
    msg = ns.Report.Sell(row)
    ctx.ok(msg:find("x20", 1, true), "the message says the 20 the slot holds: " .. msg)
    ctx.eq(msg:find("x40", 1, true), nil, "not 40")
    ctx.eq(ns.Core.IsStaged(SILK), true, "staged")
    ctx.eq(placements, 2, "both requests used the native placement action")
    ctx.eq(#ns.ledger.s.postings, 0, "nothing posted")
end)

ct.test("Open scan tab finds the tab in either host and clicks it once", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local clicks = 0
    local function count() clicks = clicks + 1 end
    if ctx.client == "era" then
        local f = H.legacyWindow({ "Browse", "Bids", "Auctions" })
        local b = CreateFrame("Button", "AuctionFrameTab4", f)
        b:SetID(4); b:SetText("Scan")
        b:SetScript("OnClick", count)
    else
        -- the modern window: its tabs are in AuctionHouseFrame.Tabs and have no global names
        local f = CreateFrame("Frame", "AuctionHouseFrame", UIParent)
        f.Tabs = {}
        for i, text in ipairs({ "Buy", "Sell", "Scan" }) do
            local b = CreateFrame("Button", nil, f)
            b:SetID(i); b:SetText(text)
            b:SetScript("OnClick", i == 3 and count or function() end)
            f.Tabs[i] = b
        end
        f.numTabs = 3
    end
    ctx.eq(ctx.ns.Auctionator.OpenScan(), true, "found")
    ctx.eq(clicks, 1, "clicked once")
    ctx.eq(ctx.ns.Adapter.ClickAHTab("Nothing like this"), false, "no match, no click")
    ctx.eq(clicks, 1, "still one")
    ctx.ns.SellBar.Scan()
    ctx.eq(ctx.ns.SellBar.message, "Select Full Scan in Auctionator.", "found: the player selects Full Scan")
    ctx.eq(clicks, 2, "one click more")
    ctx.ns.Adapter.ClickAHTab = function() return false end
    ctx.ns.SellBar.Scan()
    ctx.eq(ctx.ns.SellBar.message, "Open the Auctionator tab in the auction house window, then select Full Scan.", "not found: the manual instruction")
end)

ct.test("/st bought reads a whole item link with spaces in its name and records a manual cost", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local got
    ctx.ns.Core.RecordPurchase = function(...) got = { ... }; return true end
    local link = "|cff1eff00|Hitem:4306::::::::60:::::::|h[Silk Cloth]|h|r"
    ctx.slash("/st bought " .. link .. " 20 5g")
    ctx.ok(got ~= nil, "recorded")
    ctx.eq(got[1], SILK, "item")
    ctx.eq(got[2], 20, "count")
    ctx.eq(got[3], 50000, "total")
    ctx.eq(got[4], "manual", "a cost entered by hand is labeled manual")
    got = nil
    ctx.slash("/st bought |Hitem:4306::::::::60:::::::|h[Silk Cloth]|h 3 1g")
    ctx.ok(got and got[1] == SILK and got[2] == 3 and got[3] == 10000, "a link without color")
    got = nil
    ctx.slash("/st bought 4306 4 2g")
    ctx.ok(got and got[1] == SILK and got[2] == 4 and got[3] == 20000, "a plain item number")
    got = nil
    ctx.slash("/st bought [Silk Cloth] 20 5g")
    ctx.eq(got, nil, "a bare name is no item")
end)

ct.test("a later tab that takes our tab number is repaired, or the button replaces the tab", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local f = H.ahWindow(ctx)
    ctx.fire("AUCTION_HOUSE_SHOW"); ctx.advance(0.1)
    local T = ctx.ns.AHTab
    ctx.eq(T.state, "paneltabs", "installed as a tab")
    local first = T.id
    local function later(n)
        local base = ctx.client == "era" and "AuctionFrameTab" or "AuctionHouseFrameTab"
        local b = CreateFrame("Button", base .. n, f)
        b:SetID(first)
        if f.Tabs then f.Tabs[#f.Tabs + 1] = b end
        f.numTabs = n
    end
    later(first + 1)
    ctx.eq(T.Verify(), 1, "the clash is real")
    ctx.fire("AUCTION_HOUSE_SHOW"); ctx.advance(0.1)
    ctx.eq(T.conflicts, 0, "no number shared after the next visit")
    ctx.ok(T.id ~= first, "moved to a free number: " .. tostring(T.id))
    ctx.eq(T.button:GetID(), T.id, "the button carries the new number")
    ctx.eq(T.state, "paneltabs", "still a tab")
    -- the number cannot be changed: the launcher button takes over
    later(T.id + 1)
    local button = T.button
    button.SetID = function() error("protected") end
    ctx.fire("AUCTION_HOUSE_SHOW"); ctx.advance(0.1)
    ctx.eq(T.state, "button", "ownership cannot be established: the launcher button")
    ctx.eq(button:IsShown(), false, "the tab is hidden")
    ctx.ok(ctx.ns.AHTab.button ~= nil, "the button exists")
end)

ct.test("the report keeps the keyboard and its propagation out of combat lockdown", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns = ctx.ns
    ctx.slash("/st")
    local v = ns.View.report
    local list=v.oppList.shared.frame
    ctx.eq(list:GetScript("OnKeyDown"),nil,"idle list never intercepts chat")
    InCombatLockdown = function() return true end
    ctx.fire("PLAYER_REGEN_DISABLED")
    v:KeyboardOn()
    ctx.eq(v.keyFocus,false)
    ctx.eq(list:GetScript("OnKeyDown"),nil,"disabled in combat")
    InCombatLockdown = function() return false end
    ctx.fire("PLAYER_REGEN_ENABLED")
    ctx.eq(list:GetScript("OnKeyDown"),nil,"regeneration is not user intent")
end)
