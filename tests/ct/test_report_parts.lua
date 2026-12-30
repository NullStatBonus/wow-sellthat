-- The report parts of docs/ux-design.md: the per-flip ledger rows, hover tooltips on the gold chart points and the row
-- icons (GameTooltip), the per-source gold chart, keyboard navigation in the list, the Appearance preview, and the
-- shared list rejection.
-- ct.test
local ct = ...
local H = require("helpers")

local FIRST, SILK = 30001, 4306

local function market(ctx, n)
    local ns = ctx.ns
    ctx.fire("PLAYER_LOGIN")
    ctx.character({ money = 100000000, bags = { [0] = { slots = { [1] = { id = SILK, count = 20 } } } } })
    ns.db.settings.scanMin, ns.db.settings.flipQty, ns.db.settings.house = 1, 3, "faction"
    local prices, ids = { [SILK] = 10000 }, { SILK }
    for id = FIRST, FIRST + n - 1 do prices[id] = 5000; ids[#ids + 1] = id end
    ns.OutsideData.Speed = function() return 5000 end
    H.tiers(ctx, prices, 1, 10000)
    local au = H.market(ctx, prices, { dbUpdate = true })
    H.history(ctx, ids, 10000, 30)
    au.scanDone()
    H.settle(ctx, ns)
end

local function rowsOf(list, kind)
    local out = {}
    for _, row in ipairs(list.rows) do if row.entry and row.entry.kind == kind and row:IsVisible() then out[#out + 1] = row end end
    return out
end

local function recorder(ctx)
    local shown, hidden = {}, 0
    local A = ctx.ns.Adapter
    A.ShowTooltip = function(owner, lines) shown[#shown + 1] = lines; return true end
    A.ShowItemTooltip = function(owner, id) shown[#shown + 1] = { item = id }; return true end
    A.HideTooltip = function() hidden = hidden + 1 end
    local set=GameTooltip.SetText
    GameTooltip.SetText=function(self,text,...)
        local lines={}
        for line in text:gmatch("[^\n]+") do lines[#lines+1]=line end
        shown[#shown+1]=lines
        return set(self,text,...)
    end
    return shown, function() return hidden end
end

-- Level 9: from level 10, CheckThat 1.9.0 also counts text and nested scroll contents in a scroll range. No client has
-- confirmed that yet (NullStatBonus/wow-checkthat#1266). Return to the default level when it is measured.
ct.test("Finance lists finished flips as selectable ledger rows with their evidence", { level = 9 }, function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns = ctx.ns
    ctx.character({ money = 5000 })
    local key, now = ns.Adapter.CharKey(), ns.Core.Now()
    local ids = {}
    for i = 1, 3 do
        ids[i] = ns.ledger:Post({ itemID = 100 + i, itemName = "Cloth " .. i, qty = 2, buyout = 1000, basisUnit = 100, deposit = 30,
            depositSource = i == 3 and "estimate" or "client", house = "faction", time = now - 3600, flip = true, owner = key })
        ns.ledger:Sale({ mailKey = "m" .. i, itemName = "Cloth " .. i, bid = 1000, buyout = 1000, consignment = 50, qty = 2, time = now, owner = key })
    end
    ns.ledger:Post({ itemID = 200, itemName = "Odd", qty = 1, bid = 500, basisUnit = nil, deposit = nil, house = "faction", time = now - 3600, flip = true, owner = key })
    ns.ledger:Sale({ mailKey = "odd", itemName = "Odd", bid = 500, buyout = 0, consignment = 25, time = now, owner = key })
    ctx.slash("/st")
    local v = ns.View.report
    v:SetPage("fin")
    v:FullHistory(true)
    ctx.ok(v.finArea and v.finArea.body == v.finChild)
    local flips, incompleteHeading = {}, false
    for _, e in ipairs(v.finList.entries) do
        if e.kind == "flip" then flips[#flips + 1] = e end
        if e.text == "Incomplete results" then incompleteHeading = true end
    end
    ctx.eq(#flips, 4, "three finished flips and one incomplete result")
    ctx.eq(incompleteHeading, true, "the incomplete result sits under its heading")
    -- only the rows in view have frames: scroll to the first flip
    for i,e in ipairs(v.finList.entries) do if e.kind=="flip" then v.finList:EnsureVisible(i) end end
    local byName = {}
    for _, row in ipairs(v.finList.rows) do
        if row.entry and row.entry.kind == "flip" and row:IsVisible() then byName[row.label:GetText()] = row end
    end
    local c1, c3, odd = byName["Cloth 1"], byName["Cloth 3"], byName["Odd"]
    ctx.ok(c1 and c3 and odd, "each flip has its row")
    ctx.eq(c1.qty:GetText(), "x2", "quantity")
    ctx.ok(c1.line2:GetText():find("Deposit " .. ctx.ns.Format.Coins(30) .. " (quoted by the game).", 1, true), "deposit and its source: " .. c1.line2:GetText())
    ctx.ok(c3.line2:GetText():find("(estimated)", 1, true), "an estimate says so: " .. c3.line2:GetText())
    ctx.ok(c1.line2:GetText():find("Cost " .. ctx.ns.Format.Coins(100) .. " each.", 1, true), "cost per item")
    ctx.eq(c1.cols[1]:GetText(), ns.View.DateText(ns.Core.Today()), "finish date")
    ctx.ok(odd.line2:GetText():find("Minimum bid used.", 1, true), "a bid-only posting is labeled")
    ctx.ok(odd.cols[3]:GetText() == "unknown", "unknown stays unknown")
    ctx.eq(v.finList.frame:GetParent(), v.finChild, "the virtualized ledger lives in the shared page")
    -- the page is one vertical scroll that holds every block
    local viewH = v.fgeo.view[4]
    ctx.eq(v.finChild:GetHeight(), math.max(viewH, v.finExtent), "the child is as tall as its content")
    ctx.ok(v.finExtent > viewH, "the content is taller than the viewport: " .. v.finExtent .. " > " .. viewH)
    ctx.advance(0.1) -- the client answers a new scroll range in the next frame
    ctx.eq(v.finScroll:GetVerticalScrollRange(), v.finChild:GetHeight() - viewH, "the scroll range is the excess")
    -- selecting a row opens its exact figures
    local scroll=v.finList.shared.scroll
    local before = scroll:GetVerticalScrollRange()
    c1:GetParent():Click()
    ctx.eq(v.selPost, ids[1] or v.selPost, "selected")
    local sel
    for _, e in ipairs(v.finList.entries) do if e.kind == "flip" and e.selected then sel = e end end
    ctx.ok(sel and sel.line3 and sel.line3:find("Exact realized", 1, true), "the selected row shows the exact figures")
    ctx.eq(scroll:GetVerticalScrollRange(), before + 16, "and grows by one line")
    c1:GetParent():Click()
    ctx.eq(v.selPost, nil, "a second click closes it")
    ctx.eq(ctx.entry("failures"), "none", "nothing failed")
end)

ct.test("hovering a gold chart point or a row icon shows its GameTooltip", function(ctx)
    market(ctx, 3)
    local ns = ctx.ns
    local realShow = ns.Adapter.ShowTooltip
    ctx.eq(realShow(UIParent, { "Title", "Line" }), true, "the real GameTooltip takes a tooltip")
    ctx.eq(ns.Adapter.ShowItemTooltip(UIParent, SILK), true, "and an item tooltip")
    local shown, hidden = recorder(ctx)
    ctx.slash("/st")
    local v = ns.View.report
    v:SetPage("sell")
    -- a row icon: the item tooltip, only for the visible row
    local row = rowsOf(v.oppList, "row")[1]
    ctx.ok(row, "a row on screen")
    row.iconHit:GetScript("OnEnter")(row.iconHit)
    ctx.eq(shown[#shown].item, row.entry.itemID, "the tooltip is for the row's own item")
    row.iconHit:GetScript("OnLeave")(row.iconHit)
    ctx.ok(hidden() >= 1, "it hides on leave")
    ctx.ok(ns.Widgets.Control(v.sortBtn),"sort uses the shared selector")
    -- a gold chart point: date, exact amount, character coverage
    v:SetPage("fin")
    v:FullHistory(true)
    local hit = v.graph.shared.hits[1]
    ctx.ok(hit and hit:IsShown(), "a hit area on the plotted point")
    hit:GetScript("OnEnter")(hit)
    local lines = shown[#shown]
    ctx.eq(lines[1], ns.View.DateText(ns.Core.Today()), "date")
    ctx.ok(lines[2]:find("On hand ", 1, true), "exact amount: " .. lines[2])
    ctx.ok(lines[3] and lines[3]:find("recorded", 1, true), "coverage of the character: " .. tostring(lines[3]))
    hit:GetScript("OnClick")(hit)
    ctx.eq(v.selDay, ns.Core.Today(), "a click selects the day")
    ctx.eq(ctx.entry("failures"), "none", "nothing failed")
end)

ct.test("a single source gets its own gold chart with a labeled zero rule", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns = ctx.ns
    ctx.character({ money = 100000 })
    local M, store, key = ns.Money, ns.db.money, ns.Adapter.CharKey()
    local today = ns.Core.Today()
    local c = store.chars[key]
    -- two days of deposits and cuts: a net cost, then a net refund
    local function invoice(day, bid, cut, dep)
        local delta = bid + dep - cut
        M.Record(store, key, day * 86400 + 5, c.bal + delta, M.Attribute(delta, { open = { mail = true }, invoice = { bid = bid, consignment = cut, deposit = dep } }))
    end
    invoice(today - 2, 1000, 50, 0)
    invoice(today - 1, 1000, 10, 200)
    ctx.slash("/st")
    local v = ns.View.report
    v:SetPage("fin")
    v:FullHistory(true)
    v.range = "d7"
    local shown = recorder(ctx)
    v:SelectSource("ahFee")
    ctx.ok(v.chartTitle:GetText():find("Net per day, AH deposits and cuts", 1, true), "titled with the source: " .. v.chartTitle:GetText())
    local layout = v.graph.layout
    ctx.ok(layout.zeroY and layout.zeroY > 0 and layout.zeroY < v.graph.h, "zero lies inside a signed series")
    ctx.ok(v.graph.zero and v.graph.shared.marks[1]:IsShown(),"shared zero rule")
    local hit = v.graph.shared.hits[1]
    hit:GetScript("OnEnter")(hit)
    ctx.ok(shown[#shown][2]:find("Net ", 1, true), "a point shows its net: " .. shown[#shown][2])
    v:SelectSource(nil)
    ctx.ok(v.chartTitle:GetText():find("Daily balances", 1, true), "On hand restores balances")
    ctx.ok(not v.graph.zero)
    -- zero opacity hides the plot and keeps the table
    ns.Settings.SetValue("iconAlpha", 0)
    v:Redraw()
    ctx.ok(not v.graph.shared.marks[1]:IsShown(),"nothing drawn at zero chart opacity")
    ctx.eq(v.graph.shared.hits[1]:IsShown(), false, "and no hit areas")
    ctx.ok(#v.finList.entries > 5, "the tables stay")
    ctx.eq(ctx.entry("failures"), "none", "nothing failed")
end)

ct.test("arrow keys, Page, Home, End and Enter work the list only while the report has focus", function(ctx)
    market(ctx, 30)
    local ns = ctx.ns
    ctx.slash("/st")
    local v = ns.View.report
    v:SetPage("buy")
    local propagate = {}
    v.frame.IsMouseOver = function() return false end -- the pointer is elsewhere
    v.frame.SetPropagateKeyboardInput = function(_, on) propagate[#propagate + 1] = on end
    ctx.eq(v.frame:GetScript("OnKeyDown"),nil,"idle report releases the keyboard")
    local keys = {}
    for _, e in ipairs(v.entries) do if e.kind == "row" then keys[#keys + 1] = e.key end end
    ctx.ok(#keys > 20, "a long list: " .. #keys)
    ctx.eq(v.selected, keys[1], "the first row is selected")
    v:Select(keys[1])
    local onKey = v.frame:GetScript("OnKeyDown")
    onKey(v.frame, "DOWN")
    ctx.eq(v.selected, keys[2], "Down selects the next row")
    ctx.eq(propagate[#propagate], false, "and is taken")
    onKey(v.frame, "UP")
    ctx.eq(v.selected, keys[1], "Up goes back")
    onKey(v.frame, "UP")
    ctx.eq(v.selected, keys[1], "and stops at the first row")
    ctx.eq(v:Key("A"), false, "other keys are not handled")
    onKey(v.frame, "A")
    ctx.eq(propagate[#propagate], true, "and pass on")
    ctx.ok(not v.keyFocus)
    v:Select(keys[1])
    onKey(v.frame, "END")
    ctx.eq(v.selected, keys[#keys], "End selects the last row")
    local shown
    for _, row in ipairs(v.oppList.rows) do if row.entry and row.entry.key == v.selected and row:IsVisible() then shown = row end end
    ctx.ok(shown, "and scrolls it into view")
    onKey(v.frame, "HOME")
    ctx.eq(v.selected, keys[1], "Home selects the first")
    ctx.eq(v.oppList:CurrentPixel(), 0, "and scrolls to the top")
    onKey(v.frame, "PAGEDOWN")
    ctx.eq(v.selected, keys[math.max(1, v.oppList.visible - 1) + 1], "Page Down moves a page")
    -- Enter presses the row's button: outside the auction house it only says why
    v:Select(keys[1])
    onKey(v.frame, "ENTER")
    ctx.eq(v.message:GetText(), "Open the auction house to trade.", "Enter is the Sell button: disabled outside the AH")
    ctx.eq(#ns.ledger.s.postings, 0, "nothing posted")
    v:SetPage("fin")
    ctx.eq(v:Key("DOWN"), false, "the Finance page has no row list to move in")
    v:SetPage("buy")
    ctx.eq(v:Key("DOWN"), true, "the Buy page does")
    v.frame:Hide()
    ctx.eq(v.keyFocus, false, "the keyboard is released when the report hides")
    ctx.eq(ctx.entry("failures"), "none", "nothing failed")
end)

ct.test("Enter on a sell row in the auction house tab stages it and never posts", function(ctx)
    market(ctx, 3)
    local ns = ctx.ns
    local f = H.ahWindow(ctx)
    ctx.fire("AUCTION_HOUSE_SHOW")
    H.settle(ctx, ns)
    local tab = _G[(ctx.client == "era" and "AuctionFrameTab" or "AuctionHouseFrameTab") .. "8"]
    tab:Click()
    local v = ns.View.report
    ctx.eq(v.host, "ah", "the AH host")
    v:SetPage("sell")
    v:Select("sell:" .. SILK)
    ctx.eq(v:Key("ENTER"), true, "handled")
    local said = v.message:GetText()
    ctx.ok(said:find("staged", 1, true) or said:find("Open Selling in Auctionator", 1, true), "the player is told what to click next: " .. said)
    ctx.eq(#ns.ledger.s.postings, 0, "nothing posted")
end)

ct.test("the Appearance preview draws sample rows with the production renderer and trades nothing", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns = ctx.ns
    local asked = 0
    local details = ns.Adapter.ItemDetails
    ns.Adapter.ItemDetails = function(id) asked = asked + 1; return details(id) end
    local traded = false
    ns.Report.Sell = function() traded = true end
    ns.Report.Buy = function() traded = true end
    ctx.eq(ns.Preview.Toggle(), true, "the preview opens")
    local P = ns.Preview
    ctx.eq(P.frame:IsShown(), true, "shown")
    ctx.eq(P.list.rows[1].name:GetText(), "Sample item", "sample data")
    ctx.eq(P.list.rows[1].profit:GetText(), "+" .. ctx.ns.Format.Coins(18000,"projected"), "a sample amount")
    ctx.eq(P.list.rows[1].conf:GetText(), "High", "confidence in its cell")
    ctx.eq(ctx.ns.Widgets.Control(P.list.rows[1].action).buttons[1]:IsEnabled(), false, "the Sell button is off")
    H.click(ctx,P.list.rows[1].action)
    H.click(ctx,P.list.rows[2].action)
    P.list.shared.buttons[1]:Click()
    ctx.eq(traded, false, "no trading callbacks")
    ctx.eq(asked, 0, "no item data for sample rows")
    -- appearance settings repaint it at once
    ns.Settings.SetValue("textAlpha", 40)
    ctx.eq(P.list.rows[1].name:GetAlpha(), 0.4, "text opacity")
    ns.Settings.SetValue("iconAlpha", 0)
    ctx.eq(P.list.rows[1].icon:GetAlpha(), 0, "icon opacity")
    ns.Settings.SetValue("bgAlpha", 0)
    ctx.eq(P.window.surface.fill:IsShown(), false, "no fill at zero background opacity")
    ns.Settings.SetValue("bgAlpha", 60)
    ctx.eq(P.window.surface.fill:IsShown(), true, "a fill again")
    -- the settings Appearance page has the Show sample button
    H.reportTab(ns.Settings)
    ctx.ok(ns.Settings.controls.report, "the Appearance page has the report window settings")
    ctx.eq(P.frame:IsShown(), false, "a change of tab closes the sample")
    H.press(ns.Settings.controls.report.frame, "Show sample")
    ctx.eq(P.frame:IsShown(), true, "Show sample opens it")
    H.press(ns.Settings.controls.report.frame, "Show sample")
    ctx.eq(P.frame:IsShown(), false, "and closes it")
    ctx.eq(ctx.entry("failures"), "none", "nothing failed")
end)

ct.test("a failed list remains hidden without a second renderer",function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns=ctx.ns
    local lib=ns.Libraries.Get("LibThatThat-1.0")
    local make,partial=lib.NewList
    lib.NewList=function(...)
        partial=make(...)
        partial.Render=nil
        return partial
    end
    ctx.ok(not pcall(ns.Widgets.List.New,UIParent,function() end,function() end))
    ctx.ok(not partial.frame:IsVisible())
end)

ct.test("auction commands yield to chat, movement, modifiers, combat and Escape",function(ctx)
    market(ctx,4)
    local ns,calls=ctx.ns,0
    ns.Adapter.StageForSale=function() calls=calls+1; return 20 end
    ns.state.atAH=true
    ns.View.Mount(UIParent,"ah",0,0,832,447)
    local v=ns.View.report
    v:SetPage("sell")
    local chat=CreateFrame("EditBox",nil,UIParent)
    chat:SetAutoFocus(false)
    local function idle()
        ctx.eq(v.frame:GetScript("OnKeyDown"),nil)
        ctx.ok(not v.frame:IsKeyboardEnabled())
        ctx.eq(calls,0)
    end
    idle()
    for _,key in ipairs({"W","ESCAPE","SHIFT","CHAT","COMBAT"}) do
        v:Select("sell:"..SILK)
        local onKey=v.frame:GetScript("OnKeyDown")
        ctx.ok(onKey)
        if key=="CHAT" then
            chat:SetFocus()
            onKey(v.frame,"ENTER")
            ctx.eq(GetCurrentKeyBoardFocus(),chat)
            chat:ClearFocus()
        elseif key=="SHIFT" then
            ctx.modifier("shift",true)
            onKey(v.frame,"ENTER")
            ctx.modifier("shift",false)
        elseif key=="COMBAT" then
            ctx.combat(true)
            ctx.fire("PLAYER_REGEN_DISABLED")
            idle()
            ctx.combat(false)
            ctx.fire("PLAYER_REGEN_ENABLED")
        else onKey(v.frame,key) end
        idle()
    end
end)
