-- The fixed geometry of docs/ux-layout.md in the fake client, at the Era and Forever reference host sizes and in the
-- standalone window: row cells that never overlap, the detail pane whose scroll extent grows with its text, row
-- frames pooled at visible rows plus 2 at most while scrolling every step, and the sell bar's widths and anchor.
-- ct.test
local ct = ...
local H = require("helpers")

local FIRST = 30001
local SILK = 4306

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

-- The auction house at the reference size of its client (Era 832 x 447, Forever 800 x 538), the SellThat tab chosen.
local function openAH(ctx)
    local f = H.ahWindow(ctx)
    local era = ctx.client == "era"
    f:SetSize(era and 832 or 800, era and 447 or 538)
    ctx.fire("AUCTION_HOUSE_SHOW")
    H.settle(ctx, ctx.ns)
    local tab = _G[(era and "AuctionFrameTab" or "AuctionHouseFrameTab") .. "8"]
    tab:Click()
    ctx.ns.View.report:SetPage("sell")
    return f, ctx.ns.View.report, tab
end

local function left(region) local _, _, _, x = region:GetPoint(); return x end
local function top(region) local _, _, _, _, y = region:GetPoint(); return -y end

local function itemRow(v)
    for _, row in ipairs(v.oppList.rows) do
        if row.entry and row.entry.kind == "row" and row:IsVisible() then return row end
    end
end

-- The first-line cells of a bound row, left to right: { key, region }.
local function cellsOf(row, wide)
    local list = { { "name", row.name }, { "qty", row.qty } }
    if wide then list[#list + 1] = { "basis", row.unit }; list[#list + 1] = { "sale", row.sale } end
    list[#list + 1] = { "profit", row.profit }
    list[#list + 1] = { "margin", row.margin }
    if wide then list[#list + 1] = { "trend", row.spark.frame } end
    list[#list + 1] = { "action", row.action }
    return list
end

local function noOverlap(ctx, v, label, wide)
    ctx.eq(v.wide, wide, label .. ": wide mode")
    local row = itemRow(v)
    ctx.ok(row ~= nil, label .. ": a bound item row")
    local cells = ctx.ns.Layout.Cells(v.C, wide)
    local edge = -1
    for _, c in ipairs(cellsOf(row, wide)) do
        local key, region = c[1], c[2]
        local l = left(region)
        local r = l + region:GetWidth()
        ctx.ok(l >= edge, ("%s: %s starts at %d, the cell before ends at %d"):format(label, key, l, edge))
        edge = r
        if key == "action" then
            ctx.eq(l, v.C - 62, label .. ": the action button sits at C - 62")
        else
            ctx.eq(l, cells[key].x + 2, label .. ": " .. key .. " starts 2 in from its cell")
            ctx.eq(region:GetWidth(), cells[key].w - 4, label .. ": " .. key .. " is its cell less 4")
        end
    end
    ctx.ok(edge <= v.C, label .. ": the last cell ends inside the row")
    ctx.eq(row:GetWidth(), v.C, label .. ": the row is C wide")
    -- the second line
    local s2 = ctx.ns.Layout.Second(v.C)
    ctx.eq(left(row.conf), s2.conf.x, label .. ": confidence at 34")
    ctx.eq(left(row.age), s2.age.x, label .. ": age at 122")
    ctx.eq(left(row.badges), s2.badges.x, label .. ": badges at 302")
    ctx.eq(row.badges:GetWidth(), s2.badges.w, label .. ": badges stay inside the evidence slot")
    ctx.ok(left(row.conf) + row.conf:GetWidth() <= left(row.age) and left(row.age) + row.age:GetWidth() <= left(row.badges),
        label .. ": the evidence cells do not overlap")
end

ct.test("adjacent row cells never overlap at the Era and Forever host widths", function(ctx)
    ctx.ns.Adapter.ScreenSize = function() return nil end -- compact fallback without screen dimensions
    market(ctx, 40)
    local _, v = openAH(ctx)
    local era = ctx.client == "era"
    ctx.eq(v.width .. "x" .. v.height, era and "804x339" or "784x502", "R at the reference size")
    ctx.eq(v.C, era and 381 or 370, "C")
    noOverlap(ctx, v, era and "Era" or "Forever", false)
    ctx.eq(v.geo.list[4], era and 165 or 328, "list height")
    ctx.eq(v.geo.detail[4], era and 185 or 348, "detail height")
    -- the header strip uses the same cell edges as the rows
    local cells = ctx.ns.Layout.Cells(v.C, false)
    ctx.eq(left(v.head.qty), v.geo.header[1] + cells.qty.x + 2, "the Qty heading sits over its cells")
    ctx.eq(left(v.head.profit), v.geo.header[1] + cells.profit.x, "and Profit")
    ctx.eq(v.head.profit:GetWidth(), cells.profit.w, "the Profit heading owns its whole cell, the arrow in its last 12")
    -- below 708 the same report is compact
    ctx.slash("/st")
    ctx.eq(ctx.ns.Window.IsShown(), true, "the window takes the report")
    ctx.eq(v.width .. "x" .. v.height, "570x334", "standalone R")
    v:SetPage("sell")
    ctx.eq(v.C, 526, "standalone C")
    noOverlap(ctx, v, "Standalone", false)
    ctx.ok(v.geo.list[4]>100,"compact list keeps space")
    ctx.eq(left(v.frame),0)
    ctx.eq(top(v.frame),0)
    ctx.eq(ctx.entry("failures"), "none", "nothing failed")
end)

ct.test("the standalone window uses shared chrome and its full viewport", function(ctx)
    ctx.ns.Adapter.ScreenSize = function() return nil end -- compact fallback without screen dimensions
    ctx.fire("PLAYER_LOGIN")
    ctx.slash("/st")
    local W = ctx.ns.Window
    ctx.eq(W.frame:GetWidth() .. "x" .. W.frame:GetHeight(), "620x400", "620 x 400")
    ctx.ok(W.shared.close:IsVisible())
    local v=ctx.ns.View.report
    ctx.eq(v.frame:GetParent(),W.shared.body)
    ctx.eq(v.frame:GetWidth(),W.shared.body:GetWidth())
    ctx.eq(v.frame:GetHeight(),W.shared.body:GetHeight())
end)

ct.test("the standalone window scales to the available screen", function(ctx)
    ctx.ns.Adapter.ScreenSize = function() return 1920,1080 end
    ctx.fire("PLAYER_LOGIN")
    ctx.slash("/st")
    local f = ctx.ns.Window.frame
    ctx.eq(f:GetWidth(),820,"width cap")
    ctx.eq(f:GetHeight(),756,"70 percent height")
end)

ct.test("Today cards compare routes and stack without losing actions", function(ctx)
    market(ctx, 5)
    local _, v = openAH(ctx)
    v:SetPage("today")
    local h = v.today
    ctx.ok(h.area and h.area.body == h.body and h.area.frame == h.scroll)
    for _, size in ipairs({ { v.width, v.height }, { 1600, 900 }, { 500, 340 }, { 604, 356 }, { 820, 520 } }) do
        v:Layout(size[1], size[2])
        local stacked = size[1] == 500 or size[1] == 604
        ctx.eq(h.rows, h.cards, "trading cards")
        ctx.eq(h:GetWidth(), v.contentWidth - 24, "uses available width")
        for i, card in ipairs(h.cards) do
            ctx.eq(card:GetWidth(), h.cards[1]:GetWidth(), "equal widths")
            ctx.ok(left(card) + card:GetWidth() <= h.body:GetWidth(), "inside viewport")
            ctx.ok(top(card.reason) + card.reason:GetHeight() <= top(card.open), "reason clears action")
            ctx.ok(top(card.open) + card.open:GetHeight() <= card:GetHeight(), "review stays in card")
            ctx.ok(left(card.open) + card.open:GetWidth() <= card:GetWidth(), "button fits")
            if i > 1 then
                local prev = h.cards[i - 1]
                if stacked then ctx.eq(top(card), top(prev) + prev:GetHeight() + 8, "stacked")
                else
                    ctx.eq(left(card), left(prev) + prev:GetWidth() + 10, "columns")
                    for _, key in ipairs({"label","total","item","net","reason","open"}) do
                        ctx.eq(top(card[key]),top(prev[key]),key.." aligns across cards")
                    end
                end
            end
        end
        ctx.ok(top(h.fundsRule)>top(h.cards[3])+h.cards[3]:GetHeight())
        ctx.ok(top(h.fundsRule)<top(h.funds[1]) and h.fundsRule:GetHeight()==1)
        local last = h.funds[4]
        ctx.ok(top(last) + last:GetHeight() <= h.body:GetHeight(), "last result reachable")
        ctx.ok(h.cards[1].priority and not h.cards[3].priority, "sell first")
        ctx.ok(v.navRows[2].detail:find("|cff74dba0+",1,true),"positive queue in green")
        ctx.ok(not h.cards[1].total:GetText():find("|cff",1,true),"plain queue summary on Today")
        ctx.ok(h.next:GetText():find("Silk Cloth", 1, true), "next pick named")
        ctx.ok(v.navRows[5].detail:find(last.value:GetText(), 1, true), "realized result matches Finance")
        v:SetPage("today", true)
        ctx.ok(not h.scroll:IsShown() and h.rows == h.changes, "Live Changes retains its list")
        v:SetPage("today")
        ctx.ok(h.scroll:IsShown() and h.rows == h.cards, "cards restored")
    end
end)

ct.test("Today cards highlight the vendor pick and retain reasons when empty", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    ctx.slash("/st")
    local ns = ctx.ns
    local v = ns.View.report
    local h = v.today
    local edges,call={},ns.Libraries.Call
    ns.Libraries.Call=function(name,...)
        if name=="ApplySurface" then edges[(...)]=select(5,...) end
        return call(name,...)
    end
    ns.db.names[14047] = "Runecloth"
    ns.vendorPlan = { picks = { { itemID = 14047, qty = 1, profit = 200 } } }
    v:Redraw()
    ctx.ok(h.cards[2].priority, "vendor is next")
    ctx.ok(edges[h.cards[2].surface]>0)
    ctx.ok(edges[h.cards[1].surface]>0,"quiet outline for empty choices")
    ctx.eq(edges[h.funds[1].surface],0)
    ctx.eq(h.cards[2].net:GetText(), "Projected +" .. ctx.ns.Format.Coins(200,"projected"), "one pick")
    ctx.eq(ctx.ns.Widgets.Control(h.cards[1].open).GetText(), "See why", "empty route remains available")
    ctx.ok(h.cards[1].reason:GetText() ~= "", "reason retained")
    ns.Settings.SetValue("bgAlpha", 0)
    v:Redraw()
    ctx.ok(not h.cards[2].surface.fill:IsShown() and not h.fundsRule.surface.fill:IsShown(), "no chrome")
    ctx.eq(edges[h.cards[2].surface],0)
    ns.Settings.SetValue("bgAlpha", 80)
    ns.vendorPlan.picks = {}
    v:Redraw()
    ns.Libraries.Call=call
    ctx.ok(h.action:IsShown() and not h.cards[2].priority, "empty day")
    ctx.eq(edges[h.cards[2].surface],.8,"quiet outlines follow background opacity")
    ctx.eq(ctx.entry("failures"), "none", "callbacks")
end)

-- Level 9: from level 10, CheckThat 1.9.0 also counts text and nested scroll contents in a scroll range. No client has
-- confirmed that yet (NullStatBonus/wow-checkthat#1266). Return to the default level when it is measured.
ct.test("the detail pane's scroll extent grows with its text and shrinks with it", { level = 9 }, function(ctx)
    market(ctx, 5)
    local _, v = openAH(ctx)
    v:Select(v.selected)
    ctx.ok(v.drawer and v.drawer.body == v.detailChild)
    local view = v.drawer.scroll:GetHeight()
    v.detailID, v.hasDetailChart = nil, false
    for _, fs in ipairs(v.detailTexts) do fs:SetText("") end
    v.detailHead:SetText("Silk Cloth")
    v.detailPrices:SetText("")
    v.detailBody:SetText("A short line.")
    v.drawer.Refresh()
    ctx.eq(v.detailChild:GetHeight(), view, "short text: the scroll child is as tall as its viewport")
    ctx.eq(v.drawer.scroll:GetVerticalScrollRange(), 0, "and there is nothing to scroll")
    -- Simulate a font that measures only visible lines when a fixed height is set.
    local measure = v.detailBody.GetStringHeight
    v.detailBody.GetStringHeight = function(fs)
        local limit = fs:GetHeight()
        return limit > 0 and math.min(limit, measure(fs)) or measure(fs) + 0.5
    end
    v.detailBody:SetText(("A longer sentence of evidence. "):rep(60))
    v.drawer.Refresh()
    v.detailBody.GetStringHeight = measure
    ctx.advance(0.1) -- the client answers a new scroll range in the next frame
    ctx.ok(v.detailBody:GetHeight() > measure(v.detailBody), "fractional final line fits")
    local grown = v.detailChild:GetHeight()
    ctx.ok(top(v.detailBody) + v.detailBody:GetHeight() <= grown, "last line reachable")
    ctx.ok(grown > view, "long text: the scroll child grows to " .. grown .. " past the viewport " .. view)
    ctx.eq(v.drawer.scroll:GetVerticalScrollRange(), grown - view, "the scroll range is the excess")
    ctx.ok(grown >= v.detailBody:GetHeight(), "the child holds the whole text")
    v.detailBody:SetText("A short line.")
    v.drawer.Refresh()
    ctx.eq(v.detailChild:GetHeight(), view, "short again: the extent shrinks back")
    -- a resize rewraps the text and the extent follows
    local originalWidth = v.width
    v:Layout(590, v.height)
    v.detailBody:SetText(("Evidence that wraps. "):rep(40))
    v.drawer.Refresh()
    local wide = v.detailChild:GetHeight()
    v:Layout(500, v.height)
    v.detailBody:SetText(("Evidence that wraps. "):rep(40))
    v.drawer.Refresh()
    ctx.ok(v.detailChild:GetHeight() >= wide, "a narrower report wraps more: " .. v.detailChild:GetHeight() .. " >= " .. wide)
    -- the real text of a row, with its own extent
    v:Layout(originalWidth, v.height)
    v:Redraw()
    ctx.ok(v.detailChild:GetHeight() >= view, "the real detail fits its pane")
    ctx.eq(v.detailChild:GetHeight(), v.detailExtent, "the extent is the one measured")
    ctx.eq(ctx.entry("failures"), "none", "nothing failed")
end)

ct.test("row frames stay at visible rows plus 2 over every scroll step, at each host size", function(ctx)
    market(ctx, 120)
    local _, v = openAH(ctx)
    v:SetPage("buy")
    local list = v.oppList
    local visible = math.floor(list.h / 40)
    ctx.eq(list.visible, visible, "visible rows = list height over 40")
    local steps, most = 0, 0
    ctx.advance(0.1) -- the client answers a new scroll range in the next frame
    for p = 0, list.shared.scroll:GetVerticalScrollRange(), 44 do -- 40 px rows: each step moves the row edge by 4 px
        list:ScrollToPixel(p)
        steps = steps + 1
        local shown = 0
        for _, row in ipairs(list.rows) do if row.entry and row:IsVisible() then shown = shown + 1 end end
        most = math.max(most, shown)
        ctx.ok(shown <= visible + 2, ("at pixel %d: %d rows shown, visible %d + 2"):format(p, shown, visible))
    end
    ctx.ok(steps > 100, "scrolled in steps of 44: " .. steps)
    ctx.ok(#list.rows <= visible + 2, "row frames " .. #list.rows .. " <= visible " .. visible .. " + 2")
    -- the whole list is reachable: the last entry ends at the bottom of the viewport
    list:ScrollToPixel(list.shared.scroll:GetVerticalScrollRange())
    local last = list.entries[#list.entries]
    local shownLast
    for _, row in ipairs(list.rows) do if row.entry == last and row:IsVisible() then shownLast = true end end
    ctx.eq(shownLast, true, "the last entry is shown at the end")
    -- the standalone window too
    ctx.slash("/st")
    v:SetPage("buy")
    local vis2 = math.floor(v.oppList.h / 40)
    ctx.advance(0.1)
    for p = 0, v.oppList.shared.scroll:GetVerticalScrollRange(), 44 do
        v.oppList:ScrollToPixel(p)
        local shown = 0
        for _, row in ipairs(v.oppList.rows) do if row.entry and row:IsVisible() then shown = shown + 1 end end
        ctx.ok(shown <= vis2 + 2, ("standalone at pixel %d: %d rows, visible %d + 2"):format(p, shown, vis2))
    end
    ctx.ok(list.shared.Anchor())
    io.write(("MEASURE geometry: client=%s visible=%d rows=%d most shown=%d steps=%d mode=%s\n"):format(ctx.client,
        visible, #list.rows, most, steps, "shared"))
end)

ct.test("the sell bar takes the host width, caps its name, and sits 4 below the lowest tab", function(ctx)
    market(ctx, 5)
    local f = H.ahWindow(ctx)
    local era = ctx.client == "era"
    f:SetSize(era and 832 or 800, era and 447 or 538)
    f:ClearAllPoints()
    f:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 100, -100)
    UIParent:SetHeight(1080)
    -- tabs 24 high hang 22 below the frame (a seam of 2 up)
    local tabs = era and f.numTabs or #f.Tabs
    for i = 1, tabs do
        local b = era and _G["AuctionFrameTab" .. i] or f.Tabs[i]
        b:SetSize(88, 24)
        b:SetPoint("TOPLEFT", f, "BOTTOMLEFT", 8 + (i - 1) * 86, 2)
    end
    ctx.eq(ctx.ns.db.settings.sellBar, true, "new profiles show the compact bar")
    ctx.ns.db.scan, ctx.ns.db.settings.scanMin = {}, 100 -- no full scan on record: the reminder shows in the second band
    ctx.fire("AUCTION_HOUSE_SHOW")
    H.settle(ctx, ctx.ns)
    local Bar = ctx.ns.SellBar
    local B = f:GetWidth()
    ctx.eq(ctx.ns.SellBar.frame:GetWidth() or B, B, "the bar is as wide as the host")
    ctx.eq(Bar.side, "below", "below the tab strip")
    local tabBottom = f:GetBottom() + 2 - 24
    ctx.eq(ctx.ns.SellBar.frame:GetTop(), tabBottom - 4, "4 below the lowest visible tab, not 2 below the host body")
    ctx.eq(Bar.name:GetWidth(), B - 444, "the name is capped at B - 444")
    ctx.eq(left(Bar.qty), B - 396, "quantity")
    ctx.eq(left(Bar.profit), B - 352, "projected profit")
    ctx.eq(left(Bar.margin), 296, "margin in the evidence line")
    ctx.eq(left(Bar.sell), B - 104, "Sell next at B - 104")
    ctx.eq(Bar.badges:GetWidth(), B - 576, "evidence ends before Review")
    ctx.ok(left(Bar.name) + Bar.name:GetWidth() <= left(Bar.qty), "the name ends before the quantity")
    ctx.ok(left(Bar.badges) + Bar.badges:GetWidth() <= left(Bar.review), "the evidence ends before Review")
    ctx.eq(ctx.ns.SellBar.frame:GetHeight(), 68, "40 high plus the 28-high band while the scan reminder shows")
    ctx.eq(top(Bar.notice), 42, "the notice sits in the second band at y 42")
    ctx.eq(Bar.notice:GetWidth(), B - 300 + 132, "with no fallback launcher it takes another 132")
    ctx.eq(left(Bar.scan), B - 288 + 132, "and the scan button shifts right")
    -- no room below: above the strip. No room either way: the bar steps aside.
    f:ClearAllPoints()
    f:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", 100, 10)
    Bar.Refresh()
    ctx.eq(Bar.side, "above", "the lower edge would leave the screen: above the host")
    ctx.ok(ctx.ns.SellBar.frame:GetBottom() >= f:GetTop() + 4 - 0.01, "4 above the host")
    UIParent:SetHeight(f:GetHeight() + 40)
    Bar.Refresh()
    ctx.eq(ctx.ns.SellBar.frame:IsShown(), false, "neither edge fits: the bar steps aside")
    UIParent:SetHeight(1080)
    f:ClearAllPoints(); f:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 100, -100)
    Bar.Refresh()
    ctx.eq(ctx.ns.SellBar.frame:IsShown(), true, "and returns when the host frees an edge")
    ctx.eq(ctx.entry("failures"), "none", "nothing failed")
end)

ct.test("report quality filter calls quality zero Junk",function(ctx)
    market(ctx,5)
    local _,v = openAH(ctx)
    local c = ctx.ns.Widgets.Control(v.qualityBtn)
    c.buttons[1]:Click()
    c.menu.buttons[2]:Click()
    ctx.eq(v.qualities[0],true)
    ctx.eq(c.buttons[1].title:GetText(),ctx.ns.L["Junk"])
    ctx.eq(ctx.ns.Adapter.QualityName(0),ctx.ns.L["Junk"])
end)


ct.test("item inspection keeps evidence separate and disclosures reachable", function(ctx)
    market(ctx, 5)
    local _, v = openAH(ctx)
    for _, width in ipairs({500, 940}) do
        v:Layout(width, 460)
        v:Redraw()
        v:Select(v.selected)
        ctx.ok(v.detailMarket:IsVisible())
        ctx.ok(top(v.detailMarket) >= top(v.detailPrices) + v.detailPrices:GetHeight() + 8)
        for _, row in ipairs(v.detailSections) do
            ctx.ok(row.control.frame:IsVisible(), row.key)
            ctx.eq(row.text:IsShown(), false)
            local h = v.detailExtent
            row.control.buttons[1]:Click()
            ctx.ok(row.text:IsVisible())
            ctx.ok(v.detailExtent > h)
            ctx.ok(top(row.text) + row.text:GetHeight() <= top(v.detailDeposit))
            row.control.buttons[1]:Click()
            ctx.eq(v.detailExtent, h)
        end
    end
    ctx.eq(ctx.entry("failures"), "none")
end)
