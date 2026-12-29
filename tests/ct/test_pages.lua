-- Sell and Buy to resell as pages (UI/Report.lua) in both hosts: the page buttons, per-page selection and scroll, the budget
-- changing only the buying plan, and the one trust rule keeping a Low trust row out of every recommendation surface.
-- ct.test
local ct = ...
local H = require("helpers")

local FIRST, SILK, FAKE = 30001, 4306, 39999

local function market(ctx, n, days)
    local ns = ctx.ns
    ctx.fire("PLAYER_LOGIN")
    ctx.character({ money = 100000000, bags = { [0] = { slots = { [1] = { id = SILK, count = 20 } } } } })
    local st = ns.db.settings
    st.scanMin, st.flipQty, st.house = 1, 3, "faction"
    local prices, ids = { [SILK] = 10000 }, { SILK }
    for id = FIRST, FIRST + n - 1 do prices[id] = 5000; ids[#ids + 1] = id end
    ns.OutsideData.Speed = function() return 5000 end
    H.tiers(ctx, prices, 1, 10000)
    local au = H.market(ctx, prices, { dbUpdate = true })
    H.history(ctx, ids, 10000, days or 30)
    return au
end

local function sweep(ctx, au) au.scanDone(); H.settle(ctx, ctx.ns) end
local function left(region) local _, _, _, x = region:GetPoint(); return x end
local function top(region) local _, _, _, _, y = region:GetPoint(); return -y end
local function rowsOf(v) local out = {} for _, e in ipairs(v.entries) do if e.kind == "row" then out[#out + 1] = e end end return out end
local function find(v, pred) for _, e in ipairs(v.entries) do if pred(e) then return e end end end

local function openTab(ctx)
    local f = H.ahWindow(ctx)
    local era = ctx.client == "era"
    f:SetSize(era and 832 or 800, era and 447 or 538)
    ctx.fire("AUCTION_HOUSE_SHOW")
    H.settle(ctx, ctx.ns)
    local tab = _G[(era and "AuctionFrameTab" or "AuctionHouseFrameTab") .. "8"]
    tab:Click()
    return ctx.ns.View.report
end

ct.test("both hosts show Sell, Buy to resell, Finance and Settings at the design's rectangles, with no Show hidden", function(ctx)
    local ns = ctx.ns
    local au = market(ctx, 5)
    sweep(ctx, au)
    local function check(v, label)
        local W = v.width
        ctx.eq(ctx.ns.Widgets.Control(v.liveButton).GetText(), "Live Changes", "current header action")
        ctx.eq(ctx.ns.Widgets.Control(v.quickScanButton).GetText(), "Quick Scan", "scan action")
        ctx.ok(left(v.quickScanButton) + v.quickScanButton:GetWidth() <= left(v.liveButton), "scan clears live")
        if v.host == "ah" then
            ctx.ok(v.setButton:IsVisible(), "the tab has its own gear")
            ctx.ok(math.abs(v.setButton:GetLeft() - v.liveButton:GetRight() - 4) < .01, "live clears settings")
            ctx.eq(v.setButton.glyph.name, "settings", "the shared gear")
            ctx.ok(math.abs(v.frame:GetRight() - v.setButton:GetRight() - 4) < .01, label .. ": Settings x")
            ctx.ok(math.abs(v.frame:GetTop() - v.setButton:GetTop() - 4) < .01, label .. ": Settings y")
            ctx.eq(v.setButton:GetWidth() .. "x" .. v.setButton:GetHeight(), "24x24", label .. ": Settings size")
        else
            local shared = ns.Window.shared
            local gear, close, title = shared.controls.buttons.settings, shared.close, shared.surface.accent
            ctx.ok(gear:IsVisible() and not v.setButton:IsVisible(), "one gear, in the title bar")
            ctx.eq(ns.Window.gear, nil, "no own gear")
            ctx.ok(math.abs(close:GetLeft() - gear:GetRight() - 4) < .01, "4 units left of the close button")
            ctx.ok(gear:GetBottom() >= title:GetTop(), "above the line under the title")
            ctx.eq(left(v.liveButton) + v.liveButton:GetWidth(), W - 8, "the buttons use the free place")
            gear:Click()
            ctx.ok(ns.Settings.IsShown(), "the gear opens Settings")
            ns.Settings.shared.Close()
        end
        for i,title in ipairs({"Today","Sell","Buy to Resell","Buy to Vendor","Finance"}) do
            ctx.eq(v.navRows[i].title,title,label.." navigation")
        end
        ctx.ok(v.overview:IsVisible() or v.pageMenu:IsVisible())
        ctx.eq(v.hidden, nil, label .. ": no Show hidden check box")
        ctx.eq(v.page, "today", label .. ": first visit opens Today")
        ctx.eq(v.today.title:GetText(), "Today's trading plan", "visible build marker")
        ctx.eq(v.today.rows[1].reason:GetText(), "Meets your profit goals", "task reason")
        ctx.ok(v.today.rows[3].itemID, "resale pick visible")
        ctx.ok(v.today.rows[3].open:IsVisible(), "review is available")
    end
    local v = openTab(ctx)
    ctx.eq(v.host, "ah", "the AH host")
    check(v, "AH tab")
    ctx.slash("/st")
    ctx.eq(v.host, "window", "the standalone host")
    check(v, "window")
    v:Layout(500, 360)
    ctx.ok(v.pageMenu:IsVisible() and not v.overview:IsVisible(), "compact page selector")
    ctx.ok(not v.geo.split, "compact inspector is below the list")
    v:Layout(804, 339)
    ctx.ok(v.geo.split and v.overview:IsVisible(), "sidebar and inspector return")
    v:SetPage("buy"); ctx.eq(v.overview:IsVisible(), true, "overview stays visible on Buy")
    v:SetPage("fin"); ctx.ok(v.overview:IsVisible() and not v.pageMenu:IsVisible(), "Finance keeps the sidebar")
    v:SetPage("sell"); ctx.eq(v.overview:IsVisible(), true, "overview stays visible on Sell")
    ctx.eq(ctx.entry("failures"), "none", "nothing failed")
end)

ct.test("each list remembers its selected item and scroll position across pages and hosts", function(ctx)
    local ns = ctx.ns
    local au = market(ctx, 120)
    sweep(ctx, au)
    local v = openTab(ctx)
    H.click(ctx,v.today.rows[1].open)
    ctx.eq(v.page, "sell", "Today opens the bag list")
    local sellKey = find(v, function(e) return e.kind == "row" end).key
    v:SetPage("buy")
    local buys = rowsOf(v)
    ctx.ok(#buys > 40, "a long Buy list: " .. #buys)
    local pick = buys[30].key
    v:Select(pick)
    ctx.eq(v.detailID, buys[30].itemID, "single inspector follows selection")
    ctx.eq(buys[30].h or 40, 40, "selection keeps the row height")
    ctx.ok(v.detailReason:GetText() ~= "", "the inspector explains the selection")
    ctx.ok(top(v.detailReason) < top(v.detailPrices), "reason above prices")
    H.click(ctx,v.detailRanges[4])
    ctx.eq(v.expRange, 90, "90 day chart in inspector")
    H.click(ctx,v.detailWatch)
    ctx.ok(ns.Core.IsWatched(buys[30].itemID), "pin targets inspected item")
    H.click(ctx,v.detailWatch)
    v.oppList:ScrollToPixel(600)
    local pixel = v.oppList:CurrentPixel()
    v:SetPage("sell")
    ctx.eq(v.selected, sellKey, "Sell keeps its own selection")
    v:SetPage("buy")
    ctx.eq(v.selected, pick, "Buy keeps its selection")
    ctx.eq(v.oppList:CurrentPixel(), pixel, "and its scroll position")
    ctx.slash("/st") -- the report moves to the standalone window
    ctx.eq(v.host, "window", "the same report in the other host")
    ctx.eq(v.page, "today", "/st always opens Today")
    v:SetPage("buy")
    ctx.eq(v.selected, pick, "same selection")
end)

ct.test("changing the Buy budget changes only the buying plan", function(ctx)
    local ns = ctx.ns
    local au = market(ctx, 60)
    sweep(ctx, au)
    ctx.slash("/st")
    local v = ns.View.report
    local function sellView()
        v:SetPage("sell")
        local out = {}
        for _, e in ipairs(v.entries) do out[#out + 1] = table.concat({ e.kind, e.key or "", e.text or "", e.profit or "", e.line2 or "", tostring(e.action) }, "~") end
        return table.concat(out, "\n")
    end
    local before, spent, picks = sellView(), ns.plan.spent, #ns.plan.picks
    local nextBefore = ns.Core.NextSell().itemID
    ctx.ok(picks > 3, "a real plan: " .. picks)
    ctx.ok(ns.Settings.SetText("budgetCopper", "15g"), "a fixed budget of 15g")
    H.settle(ctx, ns)
    ctx.ok(ns.plan.spent < spent and #ns.plan.picks < picks, "the plan shrinks: " .. ns.plan.spent .. " < " .. spent)
    ctx.eq(sellView(), before, "the Sell page is identical")
    ctx.eq(ns.Core.NextSell().itemID, nextBefore, "so is Sell next")
    v:SetPage("buy")
    ctx.ok(find(v, function(e) return e.kind == "disclosure" end), "the Buy page changed: the rest moved to other results")
end)

ct.test("Low trust rows never reach Sell next, marks, tooltips, the buy plan or the shopping list", function(ctx)
    local ns = ctx.ns
    local au = market(ctx, 10)
    ns.db.settings.minPoints, ns.db.settings.minProfit, ns.db.settings.minMarginBp = 3, 0, 0
    H.history(ctx, { SILK }, 10000, 1) -- the bag item has one old day (two with today's scan): fewer than 3
    sweep(ctx, au)
    local function sellRow() for _, r in ipairs(ns.rows) do if r.kind == "sell" and r.itemID == SILK then return r end end end
    local r = sellRow()
    ctx.ok(r.qualifies and r.profit, "the money passes: " .. tostring(r.profit))
    ctx.eq(r.conf.hide, "few points", "the trust rule does not")
    ctx.eq(r.shown, false, "not shown")
    ctx.eq(ns.Core.NextSell(), nil, "no Sell next")
    ctx.eq(ns.byItem[SILK], nil, "no per-item recommendation")
    ctx.eq(ns.Tooltip.Text(SILK), nil, "no tooltip line")
    local button = CreateFrame("Button", nil, UIParent)
    ns.Overlay.Apply(button, SILK)
    local tex = ns.Overlay.TextureFor(button)
    ctx.ok(tex == nil or not tex:IsShown(), "no bag mark")
    -- the report lists it, waiting, with no action
    ctx.slash("/st")
    local v = ns.View.report
    v:SetPage("sell")
    ctx.ok(find(v, function(e) return e.kind == "disclosure" and e.text == "Waiting for price days (1)" end), "listed in the disclosure")
    ctx.eq(#rowsOf(v), 0, "collapsed")
    v:Toggle("waiting")
    local e = find(v, function(x) return x.itemID == SILK end)
    ctx.ok(e and e.action == nil and e.enabled == false, "inspection only")
    -- a Low trust flip row (money passes, one price day) is not planned or listed; the same row passes at one day
    local base = ns.Core.flips[1]
    local clone = {}
    for k, val in pairs(base) do clone[k] = val end
    clone.itemID, clone.conf, clone.confKey, clone.pick, clone.shown = FAKE, nil, nil, nil, nil
    clone.keptDays, clone.confWindow = nil, nil -- discard the original item’s cached trend
    H.tiers(ctx, { [FAKE] = clone.buyUnit }, clone.clearQty, clone.nextPrice)
    H.history(ctx, { FAKE }, 5000, 1)
    table.insert(ns.Core.flips, 1, clone)
    ns.Core.riskOrder = ns.Flips.RiskOrder(ns.Core.flips) -- the buying order is built once per sweep
    ns.Core.Refresh()
    ctx.eq(clone.conf.hide, "few points", "the flip is Low trust")
    for _, p in ipairs(ns.plan.picks) do ctx.ok(p.itemID ~= FAKE, "not planned") end
    ctx.eq(ns.byItem[FAKE], nil, "no recommendation for it")
    local written, count = {}, 0
    local export = ns.Auctionator.Export
    ns.Auctionator.Export = function(plan) for _, p in ipairs(plan.picks) do written[p.itemID] = true; count = count + 1 end return export(plan) end
    ns.Core.ExportList()
    ns.Auctionator.Export = export
    ctx.ok(count > 0 and not written[FAKE], "not in the shopping list (" .. count .. " entries)")
    v:SetPage("buy")
    local others = find(v, function(x) return x.kind == "disclosure" and x.toggle == "other" end)
    ctx.ok(others, "it waits among the other scan results")
    -- control: at one required day the same rows qualify everywhere
    ns.db.settings.minPoints = 1
    H.history(ctx, { FAKE }, 5000, 10) -- the sale-speed gate asks ten price days of a flip without own sales
    ns.Core.Refresh()
    ctx.eq(sellRow().shown, true, "the bag row passes at one day")
    ctx.eq(ns.Core.NextSell() and ns.Core.NextSell().itemID, SILK, "Sell next offers it")
    ctx.ok(ns.Tooltip.Text(SILK), "and the tooltip")
    ctx.ok(ns.Core.picked[FAKE], "the flip is planned at one day")
    ctx.eq(ctx.entry("failures"), "none", "nothing failed")
end)

ct.test("Review opens Sell when nothing is eligible, and Buy counts scan items waiting for price days", function(ctx)
    local ns = ctx.ns
    local au = market(ctx, 10)
    ns.db.settings.minPoints = 3
    H.history(ctx, { SILK }, 10000, 1)
    for id = FIRST, FIRST + 9 do H.history(ctx, { id }, 5000, 1) end -- one old day each: two with today's scan
    sweep(ctx, au)
    ctx.eq(ns.Core.flipsWaiting, 11, "the sweep counted the scan items below the requirement (10 and the bag item)")
    local v = openTab(ctx)
    ctx.eq(v.host, "ah", "the tab")
    v:SetPage("buy")
    local texts = {}
    for _, e in ipairs(v.entries) do if e.kind == "note" then texts[#texts + 1] = e.text end end
    ctx.eq(texts[1], "Scan items waiting for more price days: 11. Your setting requires 3 days per item.", "the count and the setting")
    ctx.eq(find(v, function(e) return e.kind == "note" end).link, "days", "with Change price days")
    v:SetPage("fin")
    ns.db.settings.sellBar = true
    local Bar = ns.SellBar
    Bar.Open()
    Bar.Refresh()
    ctx.eq(ctx.ns.Widgets.Control(Bar.sell).GetText(), "Review", "the bar offers Review, not Sell next")
    ctx.eq(ctx.ns.Widgets.Control(Bar.sell).buttons[1]:IsEnabled(), true, "enabled")
    Bar.Press()
    ctx.eq(v.page, "sell", "Review opens Sell")
    ctx.eq(v.host, "ah", "in the tab")
    ctx.eq(ctx.entry("failures"), "none", "nothing failed")
end)

ct.test("confirmed SellThat posts review the next stack only after bags update", function(ctx)
    local ns = ctx.ns
    local au = market(ctx, 5)
    local function bags(count)
        ctx.character({ bags = { [0] = { slots = { [1] = count and { id = SILK, count = count },
            [2] = { id = FIRST, count = 10 } } } } })
    end
    bags(20)
    H.history(ctx, { FIRST }, 5000, 30) -- second stack is at trend, outside the crash hold
    sweep(ctx, au)
    local v = openTab(ctx)
    local C, bar = ns.Core, ns.SellBar
    local stages = 0
    ns.Adapter.StageForSale = function(_, _, _, count) stages = stages + 1; return count end
    local request = { itemID = SILK, qty = 20, itemName = "Silk Cloth", buyout = 200000, hours = 24 }
    ctx.eq(bar.current.itemID, SILK, "highest eligible stack")
    H.click(ctx,bar.review)
    ctx.eq(v.detailID, SILK, "Review selects the bar item")
    ctx.eq(stages, 0, "review stages nothing")
    bar.Press()
    ctx.eq(stages, 1, "one deliberate stage")
    C.OnPostRequested(request)
    C.OnPostFailed()
    ctx.eq(v.detailID, SILK, "refusal stays on the same stack")
    bar.Press()
    C.OnPostRequested(request)
    ctx.eq(v.detailID, SILK, "request is not a confirmation")
    ns.AHTab.Release()
    C.OnPostConfirmed("created")
    ctx.eq(v.detailID, SILK, "stale bags do not advance the selection")
    bags(nil)
    ctx.fire("BAG_UPDATE_DELAYED")
    ctx.advance(2)
    ctx.ok(ns.AHTab.IsShown(), "returns to SellThat after confirmation")
    ctx.eq(v.page, "sell", "Sell review")
    ctx.eq(v.detailID, FIRST, "inspector follows the remaining stack")
    ctx.eq(bar.current.itemID, FIRST, "bar agrees with inspector")
    ctx.eq(stages, 2, "no automatic staging")
    ctx.eq(#ns.ledger.s.postings, 1, "only the confirmed posting was booked")
    ctx.eq(ns.ledger:Summary().open, 1, "a post is not a sale")
    v:SetPage("fin")
    C.OnPostRequested(request)
    C.OnPostConfirmed("created")
    ctx.eq(v.page, "fin", "manual post outside SellThat does not move the player")
    bar.Press()
    C.OnPostRequested({ itemID = FIRST, qty = 10, itemName = "Item 30001", buyout = 50000, hours = 24 })
    ctx.character({ bags = { [0] = { slots = {} } } })
    C.Refresh()
    ctx.eq(v.page, "fin", "bag update alone does not take focus")
    C.OnPostConfirmed("created")
    ctx.eq(v.page, "sell", "confirmation can arrive after the bag update")
    ctx.eq(v.detailID, nil, "no stale item left to act on")
    ctx.eq(v.detailWatch:IsVisible(), false, "empty queue hides item actions")
    ctx.eq(ctx.ns.Widgets.Control(bar.sell).GetText(), "Review", "empty bar explains remaining state")
    ctx.eq(stages, 3, "no automatic trade at end of queue")
    ctx.eq(ctx.entry("failures"), "none", "nothing failed")
end)
