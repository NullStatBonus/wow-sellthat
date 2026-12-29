-- The one report widget (G5.3): Opportunities and Finance pages, mounted by the standalone window and by the
-- auction house tab (UI/View.lua moves the same widget between them). Every size and position comes from
-- Model/Layout.lua (docs/ux-layout.md): R is the report's own rectangle, all coordinates below are inside it.
-- Actions only hand work to Auctionator or the Blizzard UI; the player clicks Post and Buy there. Nothing here
-- posts, buys or bids.
local _, ns = ...
local A, L, Fmt, W, Lay = ns.Adapter, ns.L, ns.Format, ns.Widgets, ns.Layout
local Report = {}
ns.Report = Report

local T = ns.Theme
local C = T.COLORS
local SKY, AMBER, GRAY, CORAL, LIGHT, GOLD, GREEN = C.info, C.warning, C.muted, C.error, C.text, C.heading, C.success
-- Chart lines keep one color in every theme, like LTT's own charts.
Report.COLORS = { high = SKY, medium = AMBER, low = GRAY, loss = CORAL, text = LIGHT, gold = GOLD, gain = GREEN,
    series = { r = 0.40, g = 0.78, b = 0.96 } }

local function settings() return ns.Core.Settings() end
local alpha = ns.Theme.Alpha

---- Actions (player clicks only) ----------------------------------------------------------------------

-- The bag stack of an item (all its slots), or nil.
function Report.Stack(itemID)
    for _, s in ipairs(A.BagStacks()) do if s.itemID == itemID then return s end end
end

-- Sell: recheck the stack at the click, then stage one stack (Auctionator's Selling tab or the Blizzard sell slot).
-- Every entry uses the same snapshot. A displayed row also identifies the slot shown on screen.
function Report.Sell(row, e)
    if not ns.Core.AtAH() then return L["Open the auction house to trade."] end
    local found = Report.Stack(row.itemID)
    local spot, prior, shown = found and found.spots[1], row.spot, e and e.stage
    if not spot or spot.locked or not prior or found.qty ~= row.qty
        or spot.bag ~= prior.bag or spot.slot ~= prior.slot or spot.count ~= prior.count
        or shown and (spot.bag ~= shown.bag or spot.slot ~= shown.slot or spot.count ~= shown.qty) then
        ns.Core.Refresh()
        return L["The stack changed. Select the stack again."]
    end
    if ns.Core.IsStaged(row.itemID) then return L["This stack is already staged. Check the price in Selling."] end
    local current, age = ns.Rules.Current(ns.Core.PriceObs(row.itemID), ns.Core.Today(), settings().maxAgeDays)
    if settings().staging == false or ns.byItem[row.itemID] ~= row or ns.Core.IsIgnored(row.itemID)
        or not current or current ~= row.currentUnit or age ~= row.age then
        ns.Core.Refresh()
        return L["No bag stack is ready to stage."]
    end
    local lock = ns.KeepThat.AuctionLock(row.itemID)
    if lock then
        ns.Core.Refresh()
        return lock == "keep" and L["SellThat excludes this item from sale."] or L["Protection unknown. Check the item before selling."]
    end
    local hold = ns.OtherAddons.Hold(row.itemID)
    if hold then
        ns.Core.Refresh()
        return hold.text
    end
    local staged = A.StageForSale(row.itemID, spot.bag, spot.slot, spot.count)
    if staged then
        ns.Core.reviewPost = nil
        ns.Core.staged[row.itemID] = { at = A.Clock() or 0, itemID = row.itemID, qty = staged, before = found.qty }
        ns.Log.Record("sell", "staged")
        -- Recompute suggested price for the actual staged stack quantity (not total bag qty across multiple slots).
        local sug = row.suggest
        if sug and sug.action == "post" and staged ~= row.qty then
            local s = ns.Core.Settings()
            local cutBp = ns.Rules.CutRateBp(ns.Core.House(s))
            local obs = ns.Core.PriceObs(row.itemID)
            local cur = obs and ns.Rules.Current(obs, ns.Core.Today(), s.maxAgeDays)
            sug = cur and ns.Rules.SuggestPrice({ current = cur, trend = row.trendUnit, basisUnit = row.basisUnit,
                qty = staged, goal = s.minProfit, vendorUnit = A.CachedSellPrice(row.itemID), cutBp = cutBp }) or nil
        end
        local filled = sug and sug.action == "post"
            and ((ns.Auctionator and ns.Auctionator.SetSellPrice and ns.Auctionator.SetSellPrice(sug.unit))
                or A.SetSellPrice(sug.unit, sug.total))
        if filled then
            return L["%s x%d is staged at %s. Review and click Post."]:format(
                ns.Core.ItemName(row.itemID) or L["The item"], staged, Fmt.Coins(sug.unit))
        end
        return L["%s x%d is staged in the auction house. Check Auctionator's price, then click Post."]:format(ns.Core.ItemName(row.itemID) or L["The item"], staged)
    end
    return L["Open Selling in Auctionator. Select the stack in your bags."]
end

function Report.Buy(row, displayedQty, page)
    if ns.Core.Activity then ns.Core.Activity() end
    if not ns.Core.AtAH() then return L["Open the auction house to trade."] end
    local qty = displayedQty or (row.pick and row.pick.qty) or (row.vendorPick and row.vendorPick.qty) or row.qty
    local pick = page == "vendor" and row.vendorPick or row.pick or row.specPick
    if page == "vendor" then
        ns.Core.EnsurePlan()
        pick = ns.Core.vendorPicked and ns.Core.vendorPicked[row.itemID]
        if not pick or pick.qty ~= qty or pick.buyUnit ~= row.buyUnit then
            return L["Listings changed. Run Quick Scan before buying."]
        end
    end
    if page ~= "vendor" and (row.recovery or row.clearQty) and not pick then
        return L["Listings changed. Run Quick Scan before buying."]
    end
    if pick and pick.nextPrice and pick ~= row.specPick then
        local available, price = ns.Core.LiveExit(row.itemID, pick.buyUnit)
        if available ~= qty or qty ~= pick.qty or price ~= pick.nextPrice then
            return L["Listings changed. Run Quick Scan before buying."]
        end
    end
    local search = ns.Core.NoteSearch and ns.Core.NoteSearch(row.itemID, row.buyUnit, pick)
    local found, mode = ns.Auctionator.SearchOne(row.itemID, qty)
    if found then
        if search and search.changed then return L["Listings changed. Run Quick Scan before buying."] end
        if pick and pick.qty == qty then
            ns.Core.RememberPick(pick)
            if search then search.mark = ns.db.flipPlan[row.itemID] end
        end
    end
    if found and mode == "searched" then
        return L["Check the live price in Auctionator. Planned quantity %d."]:format(qty), "success"
    end
    if found then
        return L["Open SellThat: Pick in Auctionator Shopping. Check the price, then buy there."], "success"
    end
    return L["Auctionator is not available. Search for the item yourself."]
end

-- The font object to measure each column of a row with (first-line cells).
local VALUE_FONT = { qty = "GameFontHighlight", profit = "GameFontHighlight", basis = "GameFontHighlightSmall",
    sale = "GameFontHighlightSmall", margin = "GameFontHighlightSmall" }

local function noWrap(fs, height)
    if fs.SetWordWrap then fs:SetWordWrap(false) end
    fs:SetHeight(height)
end

local function put(fs, row, x, y, w, h)
    fs:ClearAllPoints()
    fs:SetPoint("TOPLEFT", row, "TOPLEFT", x, -y)
    if w then fs:SetWidth(w) end
    if h then fs:SetHeight(h) end
end

---- Opportunity rows ----------------------------------------------------------------------------------

local function buildOpp(row, list)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(28, 28)
    W.icons[row.icon] = true
    -- the icon's own hit area shows the item tooltip; a click on it still selects the row
    row.iconHit = A.CreateFrame("Frame", nil, row)
    A.Method(row.iconHit,"EnableMouseMotion",true)
    A.Method(row.iconHit,"SetPropagateMouseClicks",true)
    row.iconHit:SetSize(28, 28)
    row.iconHit:SetScript("OnEnter", function(self)
        local e = row.entry
        if e and e.kind == "row" and not e.sample then A.ShowItemTooltip(self, e.itemID) end
    end)
    row.iconHit:SetScript("OnLeave", function() A.HideTooltip() end)
    row.name = W.Text(row, "GameFontHighlight")
    row.qty = W.Text(row, "GameFontHighlight", "RIGHT")
    row.unit = W.Text(row, "GameFontHighlightSmall", "RIGHT")
    row.sale = W.Text(row, "GameFontHighlightSmall", "RIGHT")
    row.profit = W.Text(row, "GameFontHighlight", "RIGHT")
    row.margin = W.Text(row, "GameFontHighlightSmall", "RIGHT")
    row.conf = W.Text(row, "GameFontHighlightSmall")
    row.age = W.Text(row, "GameFontHighlightSmall")
    row.badges = W.Text(row, "GameFontHighlightSmall")
    row.budget = W.Text(row, "GameFontHighlightSmall")
    for _, fs in ipairs({ row.name, row.qty, row.unit, row.sale, row.profit, row.margin, row.conf, row.age, row.badges }) do noWrap(fs, 18) end
    row.spark = W.Chart.New(row, 64, 18, "spark")
    row.action = W.Button(row, L["Sell"], 60, function(self)
        local e = row.entry
        if e then list.view:Act(e) end
    end, 24)
    row.write = W.Button(row, L["Write shopping list"], 148, function() list.view:WriteList() end, 24)
    -- a link of a note to the settings field behind it; the plus or minus of a disclosure
    row.link = W.Button(row, L["Change price days"], 150, function() if row.entry and row.entry.link then Report.Link(row.entry.link) end end, 24)
    row.disclosure = assert(ns.Libraries.Widget("NewControl","Refresh",row,{
        kind="disclosure",title=" ",
        get=function() return row.entry.open==true end,
        set=function() if row.entry.toggle then list.view:Toggle(row.entry.toggle) end end,
    }),"disclosure")
end

Report.LINK_FIELD = { days = "minPoints", goals = "minProfit", budget = "budgetMode" }
local LINKS = { days = L["Change price days"], goals = L["Edit sell goals"], budget = L["Edit buying budget"] }

-- Positions the cells for width C and wide or compact (once per cells table change).
local function placeOpp(row, view)
    local key = tostring(view.cells) .. ":" .. view.C .. (view.wide and "w" or "c")
    if row.placed == key then return end
    row.placed = key
    local cells, C = view.cells, view.C
    row.icon:ClearAllPoints(); row.icon:SetPoint("TOPLEFT", row, "TOPLEFT", 2, -6)
    row.iconHit:ClearAllPoints(); row.iconHit:SetPoint("TOPLEFT", row, "TOPLEFT", 2, -6)
    for _, k in ipairs({ "name", "qty", "profit", "margin" }) do
        local x, y, w, h = Lay.Text(cells[k])
        put(row[k], row, x, y, w, h)
    end
    local nx, ny, nw = Lay.Text(cells.name)
    row.nameX, row.nameW = nx, nw
    local ax, ay, aw, ah = Lay.Action(C)
    row.action:ClearAllPoints(); row.action:SetPoint("TOPLEFT", row, "TOPLEFT", ax, -ay); W.Size(row.action,aw, ah)
    local s2 = Lay.Second(C)
    put(row.conf, row, s2.conf.x, 21, s2.conf.w, 16)
    put(row.age, row, s2.age.x, 21, s2.age.w, 16)
    put(row.badges, row, s2.badges.x, 21, s2.badges.w, 16)
    row.badgesWide = math.max(0, C - s2.badges.x - 4)
    if view.wide then
        for _, k in ipairs({ "basis", "sale" }) do
            local x, y, w, h = Lay.Text(cells[k])
            put(row[k == "basis" and "unit" or "sale"], row, x, y, w, h)
        end
        row.spark.frame:ClearAllPoints()
        row.spark.frame:SetPoint("TOPLEFT", row, "TOPLEFT", cells.trend.x + 2, -2)
    end
    row.write:ClearAllPoints(); row.write:SetPoint("TOPLEFT", row, "TOPLEFT", C - 148, -26)
    put(row.budget, row, 0, 24, C - 152, 28)
end

-- Explain the same block for the row, its detail and the keyboard action.
-- Check the quote again on activation. The report can outlive a scan.
local function tradeReason(e, atAH, obs)
    local r = e.row
    if e.sample then return L["Sample item"] end
    if r.hoard then return L["KeepThat protects this item. Review its mark in KeepThat."] end
    if r.hold then return r.hold.text end
    if r.protectionUnknown then return L["Protection unknown. Check the item before selling."] end
    if r.reason == "stale" then return L["The quote changed. Run Quick Scan."] end
    if r.kind == "sell" and ns.Core.IsStaged(r.itemID) then
        return L["This stack is already staged. Check the price in Selling."], "success"
    end
    if r.kind == "sell" and settings().staging == false and not e.reason then return L["Enable staging in Settings."] end
    if not e.action then return end
    if not atAH then return L["Open the auction house to trade."] end
    if not e.enabled or (e.action == "buy" and ns.Core.sweeping) then
        return L["SellThat is reading prices. Wait for the report to update."]
    end
    local quote, age = ns.Rules.Current(obs or ns.Core.PriceObs(e.itemID), ns.Core.Today(), settings().maxAgeDays)
    local expected = e.action == "buy" and r.buyUnit or r.currentUnit
    if not quote or quote ~= expected or age ~= (e.action == "buy" and 0 or r.age) then
        return L["The quote changed. Run Quick Scan."]
    end
end

local function bindOpp(row, e)
    local view = row.list.view
    placeOpp(row, view)
    local C, cells = view.C, view.cells
    local texts = { row.name, row.qty, row.unit, row.sale, row.profit, row.margin, row.conf, row.age, row.badges, row.budget }
    local ta = alpha("textAlpha")
    for _, fs in ipairs(texts) do fs:SetText("") end
    row.icon:Hide(); row.iconHit:Hide(); row.action:Hide(); row.write:Hide(); row.link:Hide(); row.disclosure.frame:Hide()


    row.spark:Clear(); row.spark.frame:Hide()
    if row.name.SetWordWrap then row.name:SetWordWrap(false) end

    if e.kind ~= "row" then
        -- a section heading (with the budget line of the buys), a note or a state message: one wide entry
        local header = e.kind == "header" or e.kind == "disclosure"
        row.name:SetFontObject(header and "GameFontNormal" or "GameFontHighlightSmall")
        if e.kind == "disclosure" then
            row.disclosure.frame:Show()
            W.Rect(row.disclosure.frame,row,0,0)
            row.disclosure.Refresh(34)
            put(row.name,row,36,2,C-38,18)
        elseif header then
            put(row.name, row, 2, 2, C - 4, 18)
            if e.budget then
                row.budget:SetText(e.right or "")
                put(row.budget, row, 2, 24, C - 8, 28)
            end
        else
            row.name:SetWordWrap(true)
            local linkW = e.link and 158 or 0
            put(row.name, row, 8, 4, C - 16 - linkW, math.max(16, (e.h or 24) - 8))
            if e.link then
                W.SetText(row.link,LINKS[e.link] or "")
                row.link:ClearAllPoints(); row.link:SetPoint("TOPRIGHT", row, "TOPRIGHT", -4, -math.max(0, ((e.h or 24) - 24) / 2))
                row.link:Show()
            end
        end
        if header then
            local hc = e.group == "hold" and AMBER or e.group == "vendor" and SKY or GOLD
            row.name:SetTextColor(hc.r, hc.g, hc.b)

        else
            row.name:SetTextColor(LIGHT.r, LIGHT.g, LIGHT.b)
        end
        row.name:SetText(e.text or "")
        row.name:SetAlpha(ta)
        row.budget:SetAlpha(ta)
        return
    end


    if row.name.SetWordWrap then row.name:SetWordWrap(false) end
    row.name:SetFontObject("GameFontHighlight")
    put(row.name, row, row.nameX, 2, row.nameW, 18)
    local name, quality
    if e.sample then
        name = L["Sample item"]
        row.icon:SetTexture("Interface\\Icons\\INV_Misc_Gem_01")
    else
        if e.enabled and e.action == "buy" and ns.Core.Signal then
            ns.Core.Signal(view.page == "vendor" and e.row.vendorPick or e.row.pick or e.row.specPick)
        end
        name, quality = ns.View.ItemLabel(e.itemID)
        row.icon:SetTexture(ns.View.ItemIcon(e.itemID))
    end
    row.icon:SetAlpha(alpha("iconAlpha"))
    row.icon:Show(); row.iconHit:Show()
    row.name:SetText(name)
    local r, g, b = A.QualityColor(quality)
    if r then row.name:SetTextColor(r, g, b) else row.name:SetTextColor(LIGHT.r, LIGHT.g, LIGHT.b) end
    row.qty:SetText(e.qtyText or L["x%d"]:format(e.qty))
    row.profit:SetFontObject(view.page == "vendor" and "GameFontHighlightSmall" or "GameFontHighlight")
    row.profit:SetText(e.profit)
    local pc = (e.row.profit and e.row.profit < 0) and CORAL
        or ((e.hidden or e.recovery or e.row.currentIgnored) and GRAY)
        or (e.row.profit and e.row.profit > 0 and GREEN)
        or LIGHT
    row.profit:SetTextColor(pc.r, pc.g, pc.b)
    row.margin:SetShown(cells.margin.w>0)
    row.margin:SetText(e.margin)
    local mc = (e.row.profit and e.row.profit < 0) and CORAL
        or ((e.hidden or e.recovery or e.row.currentIgnored) and GRAY)
        or (e.row.profit and e.row.profit > 0 and GREEN)
        or GRAY
    row.margin:SetTextColor(mc.r, mc.g, mc.b)
    row.conf:SetText(e.confText or "")
    row.age:SetText(e.ageText or "")
    row.badges:SetText(e.badgeText or "")
    -- a hidden row has no action: its reason may run on to the edge
    local badges=e.action and Lay.Second(C).badges.w or row.badgesWide
    row.badges:SetShown(badges>0)
    row.badges:SetWidth(badges)
    local lc = e.hidden and GRAY or Report.COLORS[e.level] or GRAY
    row.conf:SetTextColor(lc.r, lc.g, lc.b)
    row.age:SetTextColor(GRAY.r, GRAY.g, GRAY.b)
    if e.unverifiedDemand or e.recovery or e.row.currentIgnored then
        row.badges:SetTextColor(CORAL.r, CORAL.g, CORAL.b)
        row.conf:SetTextColor(CORAL.r, CORAL.g, CORAL.b)
    else
        row.badges:SetTextColor(GRAY.r, GRAY.g, GRAY.b)
    end
    local obs
    if view.wide and not e.sample then
        row.unit:SetText(e.unit or ""); row.sale:SetText(e.sale or "")
        row.spark.frame:Show()
        obs = ns.Core.PriceObs(e.itemID)
        local pts = ns.Plot.Spark(obs, ns.Core.Today() or 0, settings().windowDays)
        local layout = ns.Plot.Layout(pts, 64, 18)
        local key = e.itemID .. ":" .. #pts .. ":" .. #layout.gaps .. ":" .. (pts[#pts] and pts[#pts].day .. ":" .. pts[#pts].value or "")
        row.spark:Draw(layout, Report.COLORS.series, alpha("iconAlpha"), key)
    end
    if e.action then
        W.SetText(row.action,e.action == "sell" and L["Sell"] or L["Find"])
        row.action:Show()
        W.Disable(row.action,tradeReason(e, view.atAH, obs))
    end
    -- FontString:SetTextColor can reset alpha. Apply opacity after all colors.
    for _, fs in ipairs(texts) do fs:SetAlpha(ta) end
end

-- The production row renderer, for the Appearance preview (UI/Preview.lua).
Report.BuildOpp, Report.BindOpp = buildOpp, function(row, e) return bindOpp(row, e) end

---- Finance rows --------------------------------------------------------------------------------------

local function buildFin(row, list)
    row.label = W.Text(row, "GameFontHighlightSmall")
    row.qty = W.Text(row, "GameFontHighlightSmall", "RIGHT")
    row.cols = {}
    for i = 1, 3 do row.cols[i] = W.Text(row, "GameFontHighlightSmall", "RIGHT") end
    row.line2 = W.Text(row, "GameFontHighlightSmall")
    row.line3 = W.Text(row, "GameFontHighlightSmall")
end

local function bindFin(row, e, g)
    local slots = Lay.Slots(g.F, g.money)
    local ta = alpha("textAlpha")
    local lineFont = e.kind == "header" and "GameFontNormal"
        or ((e.total or e.kind == "flip" or e.kind == "perf") and "GameFontHighlight" or "GameFontHighlightSmall")
    row.label:SetFontObject(lineFont)
    for _, fs in ipairs({ row.label, row.qty, row.line2, row.line3, row.cols[1], row.cols[2], row.cols[3] }) do fs:SetAlpha(ta); fs:SetText("") end
    if row.ignoreBtn then row.ignoreBtn:Hide() end
    if e.kind == "note" then
        row.label:SetWordWrap(true)
        put(row.label, row, 4, 4, g.F - 8, math.max(16, (e.h or 24) - 8))
        row.label:SetText(e.text or "")
        row.label:SetTextColor(GRAY.r, GRAY.g, GRAY.b)
        for _, c in ipairs(row.cols) do c:SetText("") end
        return
    end
    if row.label.SetWordWrap then row.label:SetWordWrap(false) end
    local labelW = slots[1][2] - 8 - (e.kind == "flip" and 44 or 0)
    put(row.label, row, 4, 2, labelW, 18)
    row.label:SetText(e.text or "")
    row.label:SetTextColor(LIGHT.r, LIGHT.g, LIGHT.b)
    if e.kind == "flip" then
        put(row.qty, row, slots[1][2] - 48, 2, 44, 18)
        row.qty:SetText(e.qtyText or "")
        put(row.line2, row, 4, 21, g.F - 8, 16)
        row.line2:SetText(e.line2 or "")
        row.line2:SetTextColor(GRAY.r, GRAY.g, GRAY.b)
        if e.line3 then
            put(row.line3, row, 4, 37, g.F - 8, 16)
            row.line3:SetText(e.line3)
            row.line3:SetTextColor(LIGHT.r, LIGHT.g, LIGHT.b)
        end
    elseif e.kind == "perf" then
        put(row.line2, row, 4, 21, g.F - (e.canIgnore and 68 or 8), 16)
        row.line2:SetText(e.line2 or "")
        row.line2:SetTextColor(GRAY.r, GRAY.g, GRAY.b)
        if e.canIgnore then
            row.ignoreBtn = row.ignoreBtn or W.Button(row, L["Ignore"], 56, function()
                local entry = row.entry
                if entry and entry.itemID then row.list.view:IgnoreItem(entry.itemID) end
            end)
            row.ignoreBtn:ClearAllPoints()
            row.ignoreBtn:SetPoint("TOPRIGHT", row, "TOPRIGHT", -4, -19)
            row.ignoreBtn:SetHeight(18)
            row.ignoreBtn:Show()
        end
    end
    for i, fs in ipairs(row.cols) do
        local s = slots[i + 1]
        put(fs, row, s[1] + 4, 2, s[2] - 8, 18)
        fs:SetFontObject(lineFont)
        local text = e.cols and e.cols[i] or ""
        fs:SetText(text)
        local neg = type(text) == "string" and text:sub(1, 1) == "-"
        local c = neg and CORAL or LIGHT
        fs:SetTextColor(c.r, c.g, c.b)
    end
end

local function newFinBody(view,parent)
    local list=W.List.New(parent,buildFin,function(row,e) bindFin(row,e,view.ledgerGeo) end,
        function(e)
            if e.kind=="flip" then view:SelectPosting(e.id)
            elseif e.kind=="day" then view:SelectDay(e.day)
            elseif e.source then view:SelectSource(e.source~="balance" and e.source or nil) end
        end,function() return view.selectedFinance end)
    list.view=view
    return list
end

---- The widget ----------------------------------------------------------------------------------------

local View = {}
View.__index = View

local function inset(parent,style)
    local frame,surface=ns.Libraries.Call("NewPanel",parent,nil,style)
    assert(frame and surface,"panel")
    frame.surface=surface
    return frame
end

local function scrollArea(parent)
    local area=assert(ns.Libraries.Widget("NewScrollArea","Refresh",parent),"scroll area")
    return area.frame,area.body,area
end

local function scrollExtent(area, scroll, child, width, height, extent)
    assert(area.Refresh(width+28,height,extent))
end

function Report.New()
    local v = setmetatable({ page = "today", open = {}, sels = {}, scrolls = {}, width = 604, height = 356, scope = nil, range = "d7", mode = "chart", C = 568,
        cells = Lay.Cells(568, false), wide = false }, View)
    local f = inset(A.Resolve("UIParent"),T.PaintedStyle())
    f:Hide()
    v.frame,v.surface=f,f.surface
    v.quickScanButton = W.Button(f, L["Quick Scan"], 90, function()
        if ns.Core.QuickScanStatus and ns.Core.QuickScanStatus() then
            ns.Core.StopQuickScan()
            v:Say(L["Quick scan stopped."])
            return
        end
        local finished = false
        local ok, info = ns.Core.QuickScan(function(stats)
            finished = true
            v:Say(L["Quick scan done: %d/%d checked, %d updated, %d deals."]:format(
                stats.scanned, stats.total, stats.updated, stats.deals))
        end)
        if not ok then
            if info == "not at ah" then v:Say(L["Open the auction house to run a quick scan."])
            elseif info == "empty" then v:Say(L["No bag or priority items to scan."])
            elseif info == "no live api" then v:Say(L["Live auction house queries are not available on this client."])
            else v:Say(L["A quick scan is already running."]) end
        elseif not finished then
            v:Say(L["Quick scanning %d items."]:format(info))
        end
    end, 24, L["Check unbound bag items first, then up to 30 priority items."])
    v.liveButton = W.Button(f, L["Live Changes"], 116, function()
        v.radarPage = 1
        v:SetPage("today", true)
    end, 24)
    -- The gear of the auction house tab, which has no title bar of its own.
    local bar = ns.Libraries.Glyphs() and ns.Libraries.Call("NewTitleControls", f, { settings = function() ns.Settings.Open() end })
    v.oldGear = not bar and W.Gear(f) or nil
    v.setButton = bar and bar.buttons.settings or v.oldGear.frame
    if bar then W.icons[v.setButton.glyph.frame] = true end
    v.message = W.Text(f, "GameFontHighlightSmall")
    local elapsed = 0
    f:SetScript("OnUpdate", function(_, dt)
        elapsed = elapsed + dt
        if elapsed < 0.1 then return end
        elapsed = 0
        local scan = ns.Core.fullScan
        if scan ~= v.lastFullScan or v.lastScanError ~= ns.Core.scanError then
            v:Redraw()
        elseif scan and scan.percent ~= v.lastPercent then
            v:DrawScanBanner()
        end
        v:DrawProgress()
    end)

    local home = A.CreateFrame("Frame", nil, f)
    v.today = home
    home.title = W.Text(home, "GameFontNormalLarge")
    home.status = W.Text(home)
    home.gold = W.Text(home, "GameFontHighlight", "RIGHT")
    home.action = W.Button(home, L["Review"], 140, function() v:TodayAction() end, 26)
    home.next = W.Text(home, "GameFontHighlight")
    home.prev = W.Button(home, L["Previous"], 100, function() v.radarPage = v.radarPage - 1; v:Redraw() end)
    home.more = W.Button(home, L["Next"], 100, function() v.radarPage = v.radarPage + 1; v:Redraw() end)
    home.scroll, home.body, home.area = scrollArea(home, "SellThatTodayScroll")
    home.cards, home.changes, home.funds = {}, {}, {}
    home.rows = home.cards
    local function panel() return inset(home.body) end
    home.fundsRule = panel()
    local pages = { "sell", "vendor", "buy" }
    for i, title in ipairs({ L["1. Sell Your Bags"], L["2. Buy to Vendor"], L["3. Buy to Resell"] }) do
        local page = pages[i]
        local card = panel()
        card.label = W.Text(card, "GameFontNormal")
        card.label:SetText(title)
        card.total = W.Text(card, "GameFontHighlightSmall")
        card.item = W.Text(card, "GameFontHighlight")
        card.net = W.Text(card, "GameFontHighlight")
        card.reason = W.Text(card, "GameFontHighlightSmall")
        card.open = W.Button(card, L["Review"], 100, function() v:TodayReview(page, card.itemID) end)
        home.cards[i] = card

        local row = { label = W.Text(home, "GameFontNormal"), item = W.Text(home, "GameFontHighlight"),
            net = W.Text(home, "GameFontHighlight", "RIGHT") }
        row.open = W.Button(home, L["Find"], 100, function()
            local id = row.itemID
            local vendor = ns.Core.vendorPicked and ns.Core.vendorPicked[id]
            local pick = vendor or ns.Core.picked and ns.Core.picked[id]
            if pick and not ns.Core.sweeping then
                v:Say(Report.Buy({ itemID = id, buyUnit = pick.buyUnit, vendorPick = vendor, pick = pick },
                    pick.qty, vendor and "vendor" or "buy"))
            end
        end)
        home.changes[i] = row
    end
    for i, label in ipairs({ L["On hand"], L["Buy budget"], L["Cost of holdings"], L["Net gold (7d)"] }) do
        local box = panel()
        box.label = W.Text(box, "GameFontNormalSmall")
        box.label:SetText(label)
        box.value = W.Text(box, "GameFontHighlight")
        home.funds[i] = box
    end
    home.spec = W.Button(home, L["Speculative"], 140, function() v:TodayReview("speculative") end)
    -- Keep the same five destinations even when a queue is empty.
    v.overview = A.CreateFrame("Frame", nil, f)
    v.navigation = assert(ns.Libraries.Widget("NewList","Render SetOpacity",v.overview,{
        navigation=true,
        selected=function() return v.showRadar and "live" or v.page end,
        select=function(id) v:SetPage(id) end,
    }),"navigation")
    W.Rect(v.navigation.frame,v.overview,0,0)
    local pagesMenu = { { "today", L["Today"] }, { "sell", L["Sell"] },
        { "buy", L["Buy to Resell"] }, { "vendor", L["Buy to Vendor"] }, { "fin", L["Finance"] }, { "live", L["Live Changes"] } }
    v.pageMenu = W.Dropdown(f, 140, function() return pagesMenu end,
        function() return v.showRadar and "live" or v.page end, function(page)
            if page == "live" then v.radarPage = 1; v:SetPage("today", true) else v:SetPage(page) end
        end)

    -- Opportunities
    local o = A.CreateFrame("Frame", nil, f)
    v.opp = o

    v.scanBanner=inset(f)
    v.scanBannerText = W.Text(v.scanBanner, "GameFontHighlightSmall")
    if v.scanBannerText.SetWordWrap then v.scanBannerText:SetWordWrap(false) end
    v.scanBannerBtn = W.Button(v.scanBanner, L["Run full scan"], 120, function()
        if v.host == "ah" then ns.Auctionator.RunFullScan(); v:Redraw() end
    end)
    v.scanBanner:Hide()

    -- Guided action stepper (Sell: Stage next; Buy: Visual Budget Meter + Write shopping list)
    v.stepper=inset(o)
    v.stepperText = W.Text(v.stepper, "GameFontHighlightSmall")
    if v.stepperText.SetWordWrap then v.stepperText:SetWordWrap(false) end
    v.stepperBtn = W.Button(v.stepper, L["Stage next"], 132, function() v:StepAction() end, 22)
    -- Search, item-category, multi-select quality, and buy-strategy filter strip
    v.search, v.category, v.qualities, v.buyMode, v.vendorMode, v.sortBy, v.expRange = "", "all", {}, "all", "ah", "profit", 30
    v.filterBar = A.CreateFrame("Frame", nil, o)
    v.searchControl=assert(ns.Libraries.Widget("NewControl","Refresh Focus Discard",v.filterBar,{
        kind="search",tip=L["Search items..."],
        get=function() return v.search or "" end,
        set=function(txt)
            if txt~=v.search then
                v.search=txt
                local token=(v._searchToken or 0)+1
                v._searchToken=token
                if not A.After(.15,function() if token==v._searchToken then v:Redraw() end end) then v:Redraw() end
            end
            return true
        end,
    }),"item search")
    v.searchBox=v.searchControl.frame
    v.categoryBtn = W.Dropdown(v.filterBar, 132, function()
        return {
            { "all", L["All categories"] },
            { "trade", L["Trade Goods"] },
            { "consumable", L["Consumables"] },
            { "gear", L["Gear"] },
            { "recipe", L["Recipes"] },
            { "other", L["Other"] },
        }
    end, function() return v.category or "all" end, function(val)
        v.category = val or "all"
        v:Redraw()
    end)
    local QUALITY_CHOICES = {
        { 0, L["Junk"] },
        { 1, L["Common"] },
        { 2, L["Uncommon"] },
        { 3, L["Rare"] },
        { 4, L["Epic"] },
    }
    v.qualityBtn = W.MultiDropdown(v.filterBar, 112, function() return QUALITY_CHOICES end,
        function(q) return v.qualities[q] == true end,
        function(q)
            if v.qualities[q] then v.qualities[q] = nil else v.qualities[q] = true end
            v:Redraw()
        end,
        function()
            v.qualities = {}
            v:Redraw()
        end,
        function()
            local picked, names = 0, {}
            for _, c in ipairs(QUALITY_CHOICES) do
                if v.qualities[c[1]] then picked = picked + 1; names[#names + 1] = c[2] end
            end
            if picked == 0 then return L["All qualities"] end
            if picked == 1 then return names[1] end
            return L["%d qualities"]:format(picked)
        end,
        L["All qualities"])
    v.sortBtn = W.Dropdown(v.filterBar, 92, function()
        local list = {
            { "profit", L["Sort: Profit"] },
            { "margin", L["Sort: Margin"] },
            { "price", L["Sort: Price"] },
            { "name", L["Sort: Name"] },
        }
        if v.page == "buy" then
            list[#list + 1] = { "risk", L["Sort: RoC/Risk"] }
        end
        return list
    end, function() return v.sortBy or "profit" end, function(val)
        v.sortBy = val or "profit"
        v:Redraw()
    end)
    v.buyModeBtn = W.Dropdown(v.filterBar, 92, function()
        return {
            { "all", L["Picks"] },
            { "speculative", L["Speculative"] },
            { "watchlist", L["Watchlist"] },
        }
    end, function() return v.buyMode or "all" end, function(val)
        v.buyMode = val or "all"
        if ns.Core and ns.Core.SetBuyMode then ns.Core.SetBuyMode(v.buyMode) end
        v:VerifyPage()
        v:Redraw()
    end)
    v.vendorModeBtn = W.Dropdown(v.filterBar, 96, function()
        return {
            { "ah", L["AH -> Vendor"] },
            { "npc", L["NPC -> AH"] },
        }
    end, function() return v.vendorMode or "ah" end, function(val)
        v.vendorMode = val or "ah"
        v:VerifyPage()
        v:Redraw()
    end)
    v.clearFilterBtn = W.Button(v.filterBar, L["Clear"], 54, function()
        v:ClearFilters()
    end, 20)
    v.clearFilterBtn:Hide()

    v.status = W.Text(o, "GameFontHighlightSmall")
    v.head = {}
    for _, key in ipairs({ "item", "qty", "basis", "sale", "margin", "trend" }) do v.head[key] = W.Text(o, "GameFontNormalSmall", "RIGHT") end
    v.head.item:SetJustifyH("LEFT"); v.head.trend:SetJustifyH("CENTER")
    v.head.item:SetText(L["Item"]); v.head.qty:SetText(L["Qty"]); v.head.basis:SetText(L["Basis/item"])
    v.head.sale:SetText(L["Sale/item"]); v.head.margin:SetText(L["Margin"]); v.head.trend:SetText(L["Trend"])
    v.head.profit = W.Text(o, "GameFontNormalSmall", "RIGHT")
    v.head.profit:SetText(L["Profit"])
    v.oppList=W.List.New(o,buildOpp,bindOpp,function(e)
        if e.toggle then v:Toggle(e.toggle) elseif e.key then v:Select(e.key) end
    end,function() return v.selected end)
    v.oppList.view = v
    v.drawerHost=A.CreateFrame("Frame",nil,o)
    v.drawerOptions={
        sideWidth=240,minListWidth=360,minHeight=100,back=L["Back"],
        closed=function(id) v.inspected=nil; v.dismissed=id end,
        render=function(_,width,key,drawer)
            v:FitDetail(width,drawer.scroll:GetHeight())
            return v.detailExtent
        end,
    }
    v.drawer=assert(ns.Libraries.Widget("NewDrawer","Open Close Refresh AvailableWidth",v.drawerHost,v.drawerOptions),"drawer")
    v.detailChild=v.drawer.body
    v.detailHead = W.Text(v.detailChild, "GameFontHighlight")
    v.detailReason = W.Text(v.detailChild, "GameFontNormal")
    v.detailLegend = W.Text(v.detailChild, "GameFontHighlightSmall")
    v.detailRanges = {}
    for i, days in ipairs({ 7, 14, 30, 90 }) do
        v.detailRanges[i] = W.Button(v.detailChild, L["%dd"]:format(days), 38, function() v:SetExpRange(days) end, 20)
        v.detailRanges[i].days = days
    end
    local function itemButton(label, method)
        return W.Button(v.detailChild, label, 56, function()
            if v.detailID then method(v, v.detailID) end
        end, 22)
    end
    v.detailWatch = itemButton(L["Pin"], View.ToggleWatchItem)
    v.detailIgnore = itemButton(L["Ignore"], View.IgnoreItem)
    v.detailGone = itemButton(L["Gone"], View.MarkGoneItem)
    v.detailFeedback = W.Text(v.detailChild, "GameFontNormal")
    local function bodyText()
        return W.Text(v.detailChild, "GameFontHighlight", nil, "text")
    end
    v.detailPrices, v.detailBody = bodyText(), bodyText()
    v.detailMarket = W.Text(v.detailChild, "GameFontNormal")
    v.detailMarket:SetText(L["Market evidence"])
    v.detailFacts, v.detailDeposit = bodyText(), bodyText()
    v.detailMetrics = {}
    v.detailSections = {}
    local function disclosure(key, title)
        local row = {key=key, text=bodyText()}
        row.control = assert(ns.Libraries.Widget("NewControl","Refresh",v.detailChild,{
            kind="disclosure", title=title,
            get=function() return row.open == true end,
            set=function(open) row.open=open; v.drawer.Refresh(); return true end,
        }),"detail disclosure")
        v.detailSections[#v.detailSections+1] = row
    end
    disclosure("daily", L["Daily prices"])
    disclosure("source", L["Sources and confidence"])
    v.detailTexts = { v.detailReason, v.detailHead, v.detailFeedback, v.detailPrices, v.detailBody, v.detailLegend,
        v.detailFacts, v.detailSections[1].text, v.detailSections[2].text, v.detailDeposit }
    for _, fs in ipairs(v.detailTexts) do
        if fs.SetWordWrap then fs:SetWordWrap(true) end
        if fs.SetNonSpaceWrap then fs:SetNonSpaceWrap(true) end
        if fs.SetJustifyV then fs:SetJustifyV("TOP") end
    end
    v.itemCue = ns.Libraries.Widget("NewItemCue","Bind",v.detailChild,{
        run=function(id,action)
            if tostring(v.detailID)~=id or not v.opp:IsVisible() then return end
            if action=="watch" then v:ToggleWatchItem(v.detailID)
            elseif action=="ignore" then v:IgnoreItem(v.detailID) end
        end,
    })
    v.detailStatus = ns.Libraries.Widget("NewStatus","Render",v.detailChild)
    v.detailSpark = W.Chart.New(v.detailChild, 64, 18, "line")
    v.detailSpark:SetGapTip(function(g) return ns.View.GapTip(g) end)

    -- Finance: filter strip, then one vertical scroll for the headline, plot, source totals and flips
    v.fin = A.CreateFrame("Frame", nil, f)
    local fi = A.CreateFrame("Frame", nil, v.fin)
    v.history = fi
    fi:SetAllPoints(v.fin)
    v.summary = ns.FinanceOverview and ns.FinanceOverview.New(v)
    if v.summary then
        v.back = W.Button(fi, L["Back"], 86, function() v:FullHistory(false) end)
        W.Rect(v.back,fi,154,4,86,24)
    end
    v.scopeButton = W.Dropdown(fi, 176, function() return v:ScopeChoices() end, function() return v.scope or "char" end,
        function(x) v.scope = x; v.selDay = nil; v:Redraw() end)
    v.rangeButton = W.Dropdown(fi, 156, function() return v:RangeChoices() end, function() return v.range end,
        function(x) v.range = x; v.selDay = nil; v:Redraw() end)
    v.chartButton = W.Button(fi, L["Chart"], 72, function() v.mode = "chart"; v:Redraw() end, 24)
    v.valuesButton = W.Button(fi, L["Daily values"], 120, function() v.mode = "values"; v:Redraw() end, 24)
    v.finScroll, v.finChild, v.finArea = scrollArea(fi, "SellThatFinanceScroll")
    local c = v.finChild
    v.onHand = W.Button(c, L["On hand"], 100, function() v:SelectSource(nil) end, 24)
    v.headline = W.Text(c, "GameFontHighlight", "RIGHT")
    v.coverage = W.Text(c, "GameFontHighlightSmall")
    v.chartTitle = W.Text(c, "GameFontNormal")
    v.block = A.CreateFrame("Frame", nil, c)
    v.graph = W.Chart.New(v.block,400,116)
    v.graph.selected=function() return v.selDay end
    v.graph.inspectGap=function(day) v:SelectDay(day) end
    v.graph.tick,v.graph.amount=ns.View.DateText,ns.Rows.SignedExact
    v.graph:SetTips(function(dot) return v:PointTip(dot) end, function(dot) if not v.source then v:SelectDay(dot.day) end end)
    v.graph:SetGapTip(function(g) return ns.View.GapTip(g) end)
    v.twin = ns.Twin.New(v, fi, c)
    v.finList = newFinBody(v, c)
    -- An idle report never installs a keyboard receiver.
    f:SetScript("OnHide", function() v:KeyboardOff() end)
    f:EnableKeyboard(false)
    v:Layout(604, 356)
    return v
end

-- SellThat owns trade commands. Arm them only on deliberate item selection.
function View:KeyboardOn()
    if not self.selected or not self.opp:IsVisible() or A.InCombat() or A.Call("GetCurrentKeyBoardFocus") then return end
    self.oppList.shared.Blur()
    self.keyFocus=true
    self.frame:SetScript("OnKeyDown",function(f,key)
        if A.InCombat() then return end
        if not self.keyFocus or A.Call("GetCurrentKeyBoardFocus") or A.ShiftDown()
            or A.Call("IsControlKeyDown") or A.Call("IsAltKeyDown")
            or ns.Settings.IsShown() or ns.LogWindow.frame and ns.LogWindow.frame:IsVisible() then
            f:SetPropagateKeyboardInput(true)
            self:KeyboardOff()
            return
        end
        if key=="ESCAPE" then
            f:SetPropagateKeyboardInput(false)
            self:KeyboardOff()
            self.drawer.Close()
            return
        end
        local handled=self:Key(key)
        f:SetPropagateKeyboardInput(not handled)
        if not handled or key=="ENTER" or key=="SPACE" then self:KeyboardOff() end
    end)
    self.frame:EnableKeyboard(true)
    self.frame:SetPropagateKeyboardInput(true)
end

function View:KeyboardOff()
    self.keyFocus=false
    self.frame:SetScript("OnKeyDown",nil)
    self.frame:EnableKeyboard(false)
    self.oppList.shared.Blur()
end

---- Layout --------------------------------------------------------------------------------------------

local function rect(region, parent, r)
    W.Rect(region, parent, r[1], r[2], r[3], r[4])
end

-- Sizes every part for the host's content area R of w x h (both hosts call it; a resize calls it again).
function View:Layout(w, h)
    self.width, self.height = w, h
    self.frame:SetSize(w, h)
    local side = Lay.Sidebar(w)
    self.contentWidth = w - side
    self.overview:SetShown(side > 0)
    self.pageMenu:SetShown(side == 0)
    local left = side > 0 and 8 or 152
    local tight = w < 540
    W.Rect(self.pageMenu, self.frame, 8, 4, math.min(140,w-208), 24)
    -- The standalone window has the gear in its title bar (UI/Window.lua), so the other buttons use its place.
    local titled = self.host == "window"
    self.setButton:SetShown(not titled)
    if self.oldGear then W.Rect(self.setButton, self.frame, w - 32, 2) end
    local right = titled and w - 8 or self.oldGear and w - 40 or w - 32
    self.liveButton:SetShown(not tight)
    W.Rect(self.liveButton, self.frame, right - 116, 4, 116, 24)
    local scanX = right - (tight and 90 or 214)
    W.Rect(self.quickScanButton, self.frame, scanX, 4, 90, 24)
    local msgW = scanX - 8 - left
    -- The second row starts at the same window width in both hosts: a progress bar does not fit in 60 to 91.
    self.headerExtra=msgW < 60 + right - (w - 40) and 26 or 0
    if self.headerExtra>0 then left,msgW=8,w-16 end
    W.Rect(self.message,self.frame,left,4+self.headerExtra,msgW,24)
    self:LayoutBody()
    self:Redraw()
end

function View:LayoutBody()
    local side = self.width - self.contentWidth
    local offset = (self.bannerShown and Lay.BANNER_H + 6 or 0) + self.headerExtra
    local h = self.height - offset
    self.bodyHeight = h
    if side > 0 then
        W.Rect(self.overview, self.frame, 0, 32 + offset, side, h - 32)
    end
    self:LayoutToday()
    for _, p in ipairs({ self.opp, self.fin }) do
        p:ClearAllPoints(); p:SetPoint("TOPLEFT", self.frame, "TOPLEFT", side, -offset); p:SetSize(self.contentWidth, h)
    end
    self:LayoutOpp()
    self:LayoutFin()
end

function View:LayoutToday()
    local home = self.today
    local side = self.width - self.contentWidth
    local offset = self.height - self.bodyHeight
    local width, height = self.contentWidth - 24, self.bodyHeight - 44
    home.rows = self.showRadar and home.changes or home.cards
    home.scroll:SetShown(not self.showRadar)
    home.gold:SetShown(self.showRadar or false)
    for _, row in ipairs(home.changes) do
        row.label:Hide(); row.item:Hide(); row.net:Hide(); row.open:Hide()
    end
    W.Rect(home, self.frame, side + 12, 36 + offset, width, height)
    W.Rect(home.title, home, 0, 0, width - 192, 26)
    W.Rect(home.gold, home, width - 192, 0, 192, 26)
    W.Rect(home.status, home, 0, 28, width, 20)
    if not self.showRadar then
        W.Rect(home.spec, home, width - 140, 0, 140, 24)
        return
    end
    W.Rect(home.prev, home, 0, height - 26, 100, 24)
    W.Rect(home.more, home, width - 100, height - 26, 100, 24)
    W.Rect(home.next, home, 0, 52, width - 152, 30)
    W.Rect(home.action, home, width - 140, 54, 140, 26)
    local gap = math.floor((height - 112) / 3)
    for i, row in ipairs(home.rows) do
        local y = 84 + (i - 1) * gap + math.floor((gap - 36) / 2)
        if width < 454 then
            W.Rect(row.label,home,0,y,width-190,18)
            W.Rect(row.net,home,width-190,y,96,18)
            W.Rect(row.item,home,0,y+18,width-96,18)
        else
            W.Rect(row.label,home,0,y,145,18)
            W.Rect(row.item,home,146,y,width-338,18)
            W.Rect(row.net,home,width-190,y,96,18)
        end
        W.Rect(row.open, home, width - 90, y + 6, 90, 24)
    end
end

-- The Opportunities page rectangles (sidebar excluded).
function View:LayoutOpp()
    local w, h = self.contentWidth, self.bodyHeight
    local o = self.opp
    local g = Lay.Opp(w, h)
    self.geo = g
    self.C = g.C
    self.cells = Lay.Cells(self.C, self.wide)
    -- Guided action stepper
    rect(self.stepper, o, g.stepper)
    local sw, sh = g.stepper[3], g.stepper[4]
    local btnW = (self.page == "buy" or self.page == "vendor") and 144 or 104
    self.stepperBtn:ClearAllPoints()
    self.stepperBtn:SetPoint("TOPRIGHT", self.stepper, "TOPRIGHT", -6, -math.max(1, math.floor((sh - 22) / 2)))
    W.Size(self.stepperBtn,btnW, 22)
    W.Rect(self.stepperText, self.stepper, 8, math.floor((sh - 16) / 2), math.max(40, sw - btnW - 20), 16)
    -- Search, category, quality, and buy-strategy filter strip
    if g.filter then
        rect(self.filterBar, o, g.filter)
        local fw = g.filter[3]
        local showBuyMode = self.page == "buy"
        local showVendorMode = self.page == "vendor"
        local showMode = showBuyMode or showVendorMode
        local stacked=fw<530
        local cols=stacked and 3 or showMode and 6 or 5
        local last=stacked and 0 or 46
        local step=math.floor((fw-last-4)/(stacked and cols or cols-1))
        local width=step-4
        local function place(frame,index)
            local x=(index%cols)*step+4
            local y=math.floor(index/cols)*30
            W.Rect(frame,self.filterBar,x,y,index==cols-1 and last>0 and last-4 or width,24)
        end
        W.Rect(self.searchBox,self.filterBar,4,0)
        self.searchControl.Refresh(width)
        place(self.categoryBtn,1)
        place(self.qualityBtn,2)
        place(self.sortBtn,3)
        self.buyModeBtn:SetShown(showBuyMode)
        self.vendorModeBtn:SetShown(showVendorMode)
        if showMode then place(showBuyMode and self.buyModeBtn or self.vendorModeBtn,4) end
        place(self.clearFilterBtn,showMode and 5 or 4)
    end

    rect(self.status, o, g.status)
    self.status:SetHeight(16)
    self:LayoutHeader()
    self.oppList:Place(g.list[1], -g.list[2], g.list[3], math.max(24,h-g.list[2]-8))
    local top=g.header[2]
    W.Rect(self.drawerHost,o,8,top,w-16,math.max(100,h-top-8))
    self.drawerOptions.sideWidth=g.split and g.detail[3] or 240
    self.drawerOptions.minListWidth=g.split and 300 or 624
    g.pane[3]=math.max(160,(g.split and g.detail[3] or w-16)-46)
    if self.drawer.frame:IsVisible() then self.drawer.Refresh() end
end

-- The column header strip: the same cell edges as the list rows.
function View:LayoutHeader()
    local g, cells, o = self.geo, self.cells, self.opp
    local hx, hy = g.header[1], g.header[2]
    local function at(fs, key, x0, w0)
        local c = cells[key]
        fs:ClearAllPoints()
        fs:SetPoint("TOPLEFT", o, "TOPLEFT", hx + (x0 or c.x) + 2, -hy)
        fs:SetSize(math.max(0, (w0 or c.w) - 4), 20)
    end
    at(self.head.item, "icon", cells.icon.x, cells.icon.w + cells.name.w)
    at(self.head.qty, "qty")
    at(self.head.margin, "margin")
    self.head.margin:SetShown(cells.margin.w>0)
    if self.wide then
        at(self.head.basis, "basis"); at(self.head.sale, "sale"); at(self.head.trend, "trend")
        for _, k in ipairs({ "basis", "sale", "trend" }) do self.head[k]:Show() end
    else
        for _, k in ipairs({ "basis", "sale", "trend" }) do self.head[k]:Hide() end
    end
    local p = cells.profit
    self.head.profit:ClearAllPoints()
    self.head.profit:SetPoint("TOPLEFT", o, "TOPLEFT", hx + p.x, -hy)
    self.head.profit:SetSize(p.w, 20)
end

-- The detail pane: text blocks stacked by their measured heights; the scroll child is never shorter than
-- its viewport and grows with the text (the scroll extent follows the content, also after a resize).
function View:FitDetail(width,height)
    local g = self.geo
    if not g then return end
    local V, viewH = width or g.pane[3], height or g.pane[4]
    local gap = 9
    local y = 0
    local function block(fs, width, minH)
        fs:ClearAllPoints()
        fs:SetPoint("TOPLEFT", self.detailChild, "TOPLEFT", 0, -y)
        -- Remove the previous selection's height limit before measuring wrapped lines.
        fs:SetSize(width, 0)
        local text = fs:GetText()
        local th = (text and text ~= "") and fs:GetStringHeight() or 0
        if th == 0 then fs:SetHeight(1); return 0 end
        local height = math.max(minH, math.ceil(th) + 2)
        fs:SetHeight(height)
        y = y + height + gap
        return height
    end
    local metricCount = 0
    local function metrics(data)
        if not self.detailID then return end
        for _, pair in ipairs(data or {}) do
            metricCount = metricCount + 1
            local row = self.detailMetrics[metricCount]
            if not row then
                row = {label=W.Text(self.detailChild), value=W.Text(self.detailChild, "GameFontHighlight", "RIGHT")}
                self.detailMetrics[metricCount] = row
            end
            row.label:SetText(pair[1])
            row.value:SetText(pair[2])
            T.Set(row.label, "muted")
            local c = pair[3] and (pair[3] < 0 and CORAL or pair[3] > 0 and GREEN) or LIGHT
            row.value:SetTextColor(c.r, c.g, c.b)
            row.label:Show()
            row.value:Show()
            local left = math.floor(V * .48)
            row.label:SetSize(left, 0)
            row.value:SetSize(V - left - 8, 0)
            local h = math.ceil(math.max(14, row.label:GetStringHeight(), row.value:GetStringHeight())) + 2
            W.Rect(row.label, self.detailChild, 0, y, left, h)
            W.Rect(row.value, self.detailChild, left + 8, y, V - left - 8, h)
            y = y + h + 5
        end
    end
    local cue=self.itemCue
    local shown=cue and self.detailID and V>=180 and self.detailHead:GetText()~=""
    if shown then
        local id=self.detailID
        W.Rect(cue.frame,self.detailChild,0,y)
        local height=cue.Bind({id=tostring(id),title=self.detailTitle,
            icon=ns.View.ItemIcon(id),badge=self.detailReason:GetText(),
            actions={{id="watch",title=W.Control(self.detailWatch).GetText()},{id="ignore",title=L["Ignore"]}}},V)
        shown=height~=nil
        if height then y=y+height+gap end
    end
    if cue then cue.frame:SetShown(not not shown) end
    if self.detailID then self.detailHead:SetText(shown and self.detailStack or self.detailHeading) end
    self.detailReason:SetShown(not shown)
    if not shown then block(self.detailReason, V, 18) end
    block(self.detailHead, V, 18)
    local status, text = self.detailStatus, self.detailID and self.detailFeedback:GetText()
    local height = status and text and text ~= "" and status.Render(V, self.detailTone, L["Item"], text)
    if status then status.frame:SetShown(not not height) end
    self.detailFeedback:SetShown(not height and not not self.detailID)
    if height then
        W.Rect(status.frame, self.detailChild, 0, y)
        y = y + height + gap
    elseif self.detailID then
        block(self.detailFeedback, V, 16)
    end
    metrics(self.detailSummary)
    block(self.detailPrices, V, 16)
    block(self.detailBody, V, 16)
    local active = self.detailID ~= nil
    for i, b in ipairs({ self.detailWatch, self.detailIgnore, self.detailGone }) do
        b:SetShown(active and (i ~= 3 or self.detailFlip))
        W.Rect(b, self.detailChild, (i - 1) * 58, y, 56, 22)
    end
    self.detailMarket:SetShown(active)
    if active then
        y = y + 22 + gap
        block(self.detailMarket, V, 18)
    end
    self.detailSpark.frame:SetShown(self.hasDetailChart or false)
    if self.hasDetailChart then
        W.Rect(self.detailSpark.frame, self.detailChild, 0, y, V, 52)
        y = y + 56
    end
    for i, b in ipairs(self.detailRanges) do
        b:SetShown(active)
        W.Disable(b,b.days == self.expRange and L["This range is selected."] or nil)
        W.Rect(b, self.detailChild, (i - 1) * 42, y, 40, 20)
    end
    if active then y = y + 24 end
    block(self.detailLegend, V, 16)
    metrics(self.detailEvidence)
    for i = metricCount + 1, #self.detailMetrics do
        self.detailMetrics[i].label:Hide()
        self.detailMetrics[i].value:Hide()
    end
    block(self.detailFacts, V, 16)
    for _, row in ipairs(self.detailSections) do
        local available = active and (row.text:GetText() or "") ~= ""
        row.control.frame:SetShown(available)
        row.text:SetShown(available and row.open == true)
        if available then
            W.Rect(row.control.frame, self.detailChild, 0, y)
            y = y + row.control.Refresh(V) + gap
            if row.open then block(row.text, V, 16) end
        end
    end
    block(self.detailDeposit, V, 16)
    self.detailExtent = Lay.Extent(viewH, math.max(0, y - gap))
end

-- The Finance page: filter strip below the toolbar, then one vertical scroll for headline, plot, totals and flips.
function View:LayoutFin()
    local w, h = self.contentWidth, self.bodyHeight
    local g = Lay.Fin(w, h)
    self.fgeo,self.ledgerGeo=g,Lay.Fin(w-28,h)
    local fi = self.history
    rect(self.scopeButton, fi, g.scope); W.Size(self.scopeButton,g.scope[3], g.scope[4])
    rect(self.rangeButton, fi, g.range); W.Size(self.rangeButton,g.range[3], g.range[4])
    rect(self.chartButton, fi, g.chart); W.Size(self.chartButton,g.chart[3], g.chart[4])
    rect(self.valuesButton, fi, g.values); W.Size(self.valuesButton,g.values[3], g.values[4])
    self.finScroll:ClearAllPoints()
    self.finScroll:SetPoint("TOPLEFT", fi, "TOPLEFT", g.view[1], -g.view[2])
    self.finScroll:SetSize(g.view[3], g.view[4])
    local c = self.finChild
    c:SetWidth(g.F)
    local offset = ns.Twin.Layout(self.twin, fi, c, g)
    g.flowChart, g.flowValues = g.flowChart + offset, g.flowValues + offset
    W.Rect(self.onHand, c, 0, offset, 100, 24)
    W.Rect(self.headline, c, 104, offset, g.F - 104, 24)
    W.Rect(self.coverage, c, g.coverage[1], g.coverage[2] + offset, g.F, 16)
    W.Rect(self.chartTitle, c, g.title[1], g.title[2] + offset, g.F, 20)
    W.Rect(self.block, c, g.block[1], g.block[2] + offset, g.F, g.block[4])
    self.block:SetSize(g.F, g.block[4])
    self.graph:Resize(g.F,g.block[4])
    W.Rect(self.graph.frame,self.block,0,0)
end

function View:Say(text)
    self.message:SetText(text or "")
    if text then A.Print(text, true) end
end

function View:VerifyPage()
    if ns.Core and ns.Core.VerifyAvailability then
        local page = self.page
        if page == "vendor" and self.vendorMode == "npc" then page = nil end
        ns.Core.VerifyAvailability(page)
    end
end

-- Switches page. Each list keeps its selected item and scroll position while the other page shows.
function View:SetPage(page, radar)
    local wasRadar = self.showRadar
    self.showRadar = radar or false
    if self.contentWidth and self.showRadar ~= wasRadar then self:LayoutToday() end
    if ns.Core.Activity and ns.Core.AtAH() then ns.Core.Activity() end
    if page ~= self.page then
        self.drawer.Close()
        self.dismissed = nil -- Back hides the inspector only on the current page.
        self:KeyboardOff()
        if self.page == "fin" and self.summary then self.summary.drawer.Close(); self.fullHistory=false end
        if self.page ~= "fin" and self.page ~= "today" then self.sels[self.page], self.scrolls[self.page] = self.selected, self.oppList:CurrentPixel() end
        if self.page == "buy" then self.buySort = self.sortBy end
        self.sortBy = page == "buy" and (self.buySort or "risk") or "profit"
        self.page = page
        if page ~= "fin" and page ~= "today" then self.selected, self.restore = self.sels[page], self.scrolls[page] or 0 end
        if page == "vendor" and ns.Core and ns.Core.LearnVendorPrices and not (ns.Core.vendorLearn and ns.Core.vendorLearn.running) then
            ns.Core.LearnVendorPrices(function() self:Redraw() end)
        end
        self:VerifyPage()
    end
    self:Redraw()
end

-- Opens or closes a disclosure ("waiting" or "other"). It never changes a setting.
function View:Toggle(name)
    self.open[name] = not self.open[name]
    self:Redraw()
end

-- A link button of a note: Advanced, at the Custom field behind the note.
function Report.Link(kind)
    ns.Settings.Open("advanced", Report.LINK_FIELD[kind])
end

function View:Select(key)
    if not key then return end
    self.selected=key
    self.dismissed=nil
    self.openDetail=true
    self:Redraw()
    self:KeyboardOn()
end

function View:SetExpRange(days)
    self.expRange = days
    self:Redraw()
end

function View:IgnoreItem(itemID)
    local name = ns.Core.ItemName(itemID) or L["Item %d"]:format(itemID)
    ns.Core.Ignore(itemID, name)
    self:Say(L["Ignored %s. Restore it under Settings > Ignored items."]:format(name))
    self:Redraw()
end

function View:ToggleWatchItem(itemID)
    local name = ns.Core.ItemName(itemID) or L["Item %d"]:format(itemID)
    local pinned, why = ns.Core.ToggleWatch(itemID)
    if why then
        self:Say(L["Watchlist is full (max %d items)."]:format(ns.Watchlist and ns.Watchlist.MAX or 20))
        return
    end
    self:Say((pinned and L["Pinned %s to your watchlist."] or L["Removed %s from your watchlist."]):format(name))
    self:Redraw()
end

function View:MarkGoneItem(itemID)
    local name = ns.Core.ItemName(itemID) or L["Item %d"]:format(itemID)
    if ns.Core and ns.Core.MarkGone then ns.Core.MarkGone(itemID) end
    self:Say(L["Hidden %s until the next full scan."]:format(name))
    self:Redraw()
end

function View:ClearFilters()
    self._searchToken = (self._searchToken or 0) + 1
    self.search, self.category, self.qualities, self.buyMode, self.sortBy = "", "all", {}, "all", self.page == "buy" and "risk" or "profit"
    self.searchControl.Discard()
    W.Sync(self.categoryBtn)
    W.Sync(self.qualityBtn)
    W.Sync(self.sortBtn)
    W.Sync(self.buyModeBtn)
    W.Sync(self.vendorModeBtn)
    if ns.Core and ns.Core.SetBuyMode then ns.Core.SetBuyMode("all") end
    self:VerifyPage()
    self:Redraw()
end

function View:FullHistory(open)
    if self.summary then self.summary.drawer.Close() end
    self.fullHistory = open
    self:Redraw()
end

function View:ResetFinance(host)
    if host then self.fullHistory = false end
    if self.summary then self.summary.drawer.Close() end
    self.channel = host == "ah" and "ah" or "both"
    self.source, self.selDay, self.selPost = nil, nil, nil
    self.finScroll:SetVerticalScroll(0)
end

function View:SelectChannel(group)
    self:ResetFinance()
    self.channel = group
    self:Redraw()
end

function View:SelectSource(src)
    self.source = src
    self:Redraw()
    if self.page == "fin" and self.mode == "chart" then
        self.finScroll:SetVerticalScroll(self.twin.height)
    end
end

function View:SelectDay(day)
    self.selDay = (self.selDay ~= day) and day or nil
    self:Redraw()
end

function View:SelectPosting(id)
    self.selPost = (self.selPost ~= id) and id or nil
    self:Redraw()
end

function View:IsShown() return self.frame:IsVisible() and true or false end

-- The player's Sell or Buy (the row button, or Enter on the selected row).
function View:Act(e)
    if not (e and e.row) then return end
    local reason = tradeReason(e, self.atAH)
    self.selected = e.key
    if reason or not e.action then
        self:Say(reason or e.line2)
    elseif e.action == "sell" then
        self:Say(Report.Sell(e.row, e))
    else
        local message, tone = Report.Buy(e.row, e.qty, self.page)
        self.findResult = { row = e.row, text = message, tone = tone or "warning" }
        self:Say(message)
    end
    self:Redraw()
    if ns.SellBar then ns.SellBar.Refresh() end
end

function View:WriteList()
    if not ns.Core.AtAH() then self:Say(L["Open the auction house to trade."]); return end
    local n, missing, listName
    if self.page == "vendor" and ns.Core.ExportVendorList then
        n, missing, listName = ns.Core.ExportVendorList()
    else
        n, missing, listName = ns.Core.ExportList(nil, self.buyMode == "speculative")
    end
    if not n then self:Say(L["The list was not written: Auctionator is not available or there is nothing to buy."]); return end
    if listName == L["SellThat: Speculative"] then
        self:Say(L["SellThat: Speculative has %d searches. Missing names %d."]:format(n, missing))
        return
    end
    local msg = listName == L["SellThat: Vendor"]
        and L["This replaces the SellThat: Vendor shopping list. %d searches written, %d items wait for their names."]
        or (listName == L["SellThat: Watchlist"]
            and L["This replaces the SellThat: Watchlist shopping list. %d searches written, %d items wait for their names."]
            or L["This replaces the SellThat: Flips shopping list. %d searches written, %d items wait for their names."])
    self:Say(msg:format(n, missing))
end

function View:LearnVendor()
    if not (ns.Core and ns.Core.LearnVendorPrices) then return end
    local ok, total = ns.Core.LearnVendorPrices(function(learned, checked)
        self:Say(L["Learned %d vendor sell prices from %d AH items."]:format(learned or 0, checked or 0))
        self:Redraw()
    end)
    if not ok then
        self:Say(L["Vendor price scan is already running."])
    elseif total == 0 then
        self:Say(L["All scanned AH items already have known vendor prices."])
    else
        self:Say(L["Learning vendor prices for %d AH items (cheapest first)..."]:format(total))
    end
    self:Redraw()
end

-- Guided Action Stepper button click: Sell stages the next unstaged ready stack; Buy writes the shopping list;
-- Vendor writes SellThat: Vendor when deals exist, or learns live vendor sell prices when none are known yet.
function View:StepAction()
    if self.page == "buy" then return self:WriteList() end
    if self.page == "vendor" then
        if self.vendorMode == "npc" then
            ns.Core.Sweep("command")
            self:Redraw()
            return
        end
        local ov = self.lastOverview
        if ov and ov.vendorCount > 0 and self.atAH then return self:WriteList() end
        return self:LearnVendor()
    end
    if not self.atAH then self:Say(L["Open the auction house to trade."]); return end
    local r = ns.Core.NextUnstagedSell()
    if not r then
        if self.nextPage then self:SetPage(self.nextPage) end
        return
    end
    self:Say(Report.Sell(r))
    self:Redraw()
    if ns.SellBar then ns.SellBar.Refresh() end
end

---- Keyboard ------------------------------------------------------------------------------------------

-- Moves the selection by the arrow keys, Page and Home/End; Enter or Space presses the selected row's button. Only
-- while the pointer is over the report or a row was clicked (so movement keys keep working in the world), and only
-- for the keys handled here. Without keyboard support in the client the mouse is the way (the standard fallback).
function View:Key(key)
    if self.page == "fin" or self.page == "today" or not self.frame:IsVisible() then return false end
    local rows = {}
    for i, e in ipairs(self.entries or {}) do if e.kind == "row" then rows[#rows + 1] = i end end
    if #rows == 0 then return false end
    local cur = 0
    for n, i in ipairs(rows) do if self.entries[i].key == self.selected then cur = n end end
    local step = math.max(1, self.oppList.visible - 1)
    local target
    if key == "UP" then target = math.max(1, cur - 1)
    elseif key == "DOWN" then target = math.min(#rows, cur + 1)
    elseif key == "PAGEUP" then target = math.max(1, cur - step)
    elseif key == "PAGEDOWN" then target = math.min(#rows, cur + step)
    elseif key == "HOME" then target = 1
    elseif key == "END" then target = #rows
    elseif key == "ENTER" or (key == "SPACE" and self.keyFocus) then
        if cur > 0 then self:Act(self.entries[rows[cur]]) end
        return cur > 0
    else
        return false
    end
    if target == cur then return true end
    local nextKey = self.entries[rows[target]].key
    self.selected = nextKey
    if target == 1 then self.oppList:ScrollToPixel(0) else self.oppList:EnsureVisible(rows[target]) end -- the first row shows its heading
    self:Redraw()
    return true
end

function View:OppContext()
    local C = ns.Core
    local npcPicks, npcSkipped
    if self.page == "vendor" and self.vendorMode == "npc" and C.VendorArbRestock then
        npcPicks, npcSkipped = C.VendorArbRestock(false)
    end
    local plan = self.page == "buy" and self.buyMode == "speculative" and ns.specPlan or ns.plan
    return { rows = ns.rows, plan = plan, vendorPlan = ns.vendorPlan, npcPicks = npcPicks, npcSkipped = npcSkipped,
        settings = settings(), scan = ns.db.scan, now = C.Now(), today = C.Today(),
        sweeping = C.sweeping, hasAuctionator = ns.Integrations.Active("auctionator") or ns.Integrations.Active("outside"), atAH = C.AtAH() and self.host == "ah",
        page = self.page, open = self.open, scanWaiting = C.flipsWaiting, noSupply = C.flipsNoSupply, house = C.House(), coverage = C.coverage,
        scanBanner = self.bannerShown, stacks = self:BagStackMap(),
        ignored = ns.db and ns.db.ignored, gone = C.GoneMap and C.GoneMap() or nil, watchlist = ns.db and ns.db.watchlist,
        search = self.search, category = self.category, qualities = self.qualities, buyMode = self.buyMode, vendorMode = self.vendorMode, sortBy = self.sortBy,
        itemName = function(id)
            if (C.watch and C.watch[id]) or (C.picked and C.picked[id]) then return C.ItemName(id) end
            return C.CachedItemName and C.CachedItemName(id) or (ns.db and ns.db.names and ns.db.names[id])
        end,
        itemClass = function(id) return A.ItemClass(id) end,
        itemQuality = function(id) return A.ItemQuality(id) end,
        lastDay = function(id) local obs = C.PriceObs(id); local o = obs[#obs]; return o and o.day end }
end

-- The bag stacks by item, for the stack each Sell button stages (nothing while the report is not at the auction house).
function View:BagStackMap()
    if not (ns.Core.AtAH() and self.host == "ah") then return nil end
    local map = {}
    for _, s in ipairs(A.BagStacks()) do map[s.itemID] = s end
    return map
end

-- Wide mode: usable width of 708 or more and the measured headings, values and buttons fit their cells. Only the
-- longest few strings of each column are measured.
function View:FitsWide(entries, C)
    local cells = Lay.Cells(C, true)
    local function fits(text, font, cell, extra)
        local tw = W.Measure(text, font, 0)
        return tw == nil or tw + (extra or 0) <= cell.w - 4
    end
    if not (fits(L["Basis/item"], "GameFontNormalSmall", cells.basis) and fits(L["Sale/item"], "GameFontNormalSmall", cells.sale)
        and fits(L["Profit"], "GameFontNormalSmall", cells.profit, 12) and fits(L["Margin"], "GameFontNormalSmall", cells.margin)
        and fits(L["Trend"], "GameFontNormalSmall", cells.trend) and fits(L["Qty"], "GameFontNormalSmall", cells.qty)
        and fits(L["Sell"], "GameFontNormal", cells.action, 12) and fits(L["Buy"], "GameFontNormal", cells.action, 12)) then
        return false
    end
    local key = { qty = "qtyText", profit = "profit", basis = "unit", sale = "sale", margin = "margin" }
    local best = {}
    for _, e in ipairs(entries) do
        if e.kind == "row" then
            for col, field in pairs(key) do
                local text = col == "qty" and (e.qtyText or L["x%d"]:format(e.qty)) or e[field]
                if type(text) == "string" and #text > #(best[col] or "") then best[col] = text end
            end
        end
    end
    for col, text in pairs(best) do
        if not fits(text, VALUE_FONT[col], cells[col], col == "profit" and 12 or 0) then return false end
    end
    return true
end

-- Heights of wrapped entries: a note or a state message grows with its text plus 8 units.
function View:Measure(entries)
    for _, e in ipairs(entries) do
        if (e.kind == "note" or e.kind == "notice") and not e.h then
            local _, th = W.Measure(e.text, "GameFontHighlightSmall", self.C - 16 - (e.link and 158 or 0))
            e.h = th and math.max(Lay.SECTION_H, math.ceil(th) + 8) or Lay.SECTION_H
        end
    end
end

function View:Realized7d(keys, today)
    if not (ns.Finance and ns.db and ns.db.money and ns.ledger) then return nil end
    local store = ns.db.money
    local key = table.concat({ table.concat(keys, ","), today, ns.View.rev, tostring(store) }, "|")
    local c = self.realized7Cache
    if c and c.key == key then return c.net end
    local from, to = ns.Finance.Window("d7", today, ns.Finance.FirstDay(store, keys))
    local flips = ns.Finance.Flips(ns.ledger, keys, from, to).flip
    local net = flips.matched > 0 and flips.realized or nil
    self.realized7Cache = { key = key, net = net }
    return net
end

-- Today and the navigation rows share one set of queue summaries.
function View:DrawOverview()
    local ov = ns.Rows.Overview(ns.rows, ns.plan, ns.db and ns.db.ignored, ns.vendorPlan)
    local finKeys = self:ScopeKeys()
    local today = ns.Core.Today() or 0
    if self.channel == "both" then ov.flipNet = self:Realized7d(finKeys, today) end
    local key = table.concat({ table.concat(finKeys, ","), today, ns.View.rev, tostring(ns.db.money) }, "|")
    if self.cashKey ~= key then
        self.week = ns.Finance.CashFlow(ns.db.money, finKeys, today - 6, today)
        self.cashKey = key
    end
    local week = self.week[self.channel or "both"]
    local active = week.received > 0 or week.paid > 0
    W.Sync(self.pageMenu)
    ov.netText = active and ns.Rows.SignedExact(week.net) or L["No activity"]
    local nav=self.navigation
    W.Opacity(nav)
    do
        local rows={
            {id="today",title=L["Today"],detail=L["Today's trading plan"]},
            {id="sell",title=L["Sell"],detail=L["%s · %d ready · %d hold"]:format(ns.Rows.Signed(ov.sellProfit), ov.sellReady, ov.sellHold)},
            {id="buy",title=L["Buy to Resell"],detail=L["%s · %d in budget"]:format(ns.Rows.Signed(ov.buyProfit), ov.buyCount)},
            {id="vendor",title=L["Buy to Vendor"],detail=L["%s · %d deals"]:format(ns.Rows.Signed(ov.vendorProfit), ov.vendorCount)},
            {id="fin",title=L["Finance"],detail=active and L["%s net (7d)"]:format(ov.netText) or ov.netText,
                tip=ov.flipNet and L["%s  ·  %s"]:format(L["Flip net (7d)"],ns.Rows.SignedExact(ov.flipNet))},
        }
        -- Only the sidebar carries financial color. Today has its own projected amount.
        local function tint(index, color)
            local row = rows[index]
            row.plainDetail = row.detail
            if color then row.detail = "|cff"..color..row.detail.."|r" end
        end
        tint(2, ov.sellProfit > 0 and "74dba0")
        tint(3, ov.buyProfit > 0 and "74dba0")
        tint(4, ov.vendorProfit > 0 and "74dba0")
        tint(5, active and (week.net < 0 and "fc8478" or "ecb867"))
        self.navRows=rows
        if self.overview:IsShown() then nav.Render(rows,self.overview:GetWidth(),self.overview:GetHeight()) end
    end
    return ov
end

function View:TodayReview(page, itemID)
    if page == "buy" or page == "speculative" then
        self.buySort = "risk"
        self.buyMode = page == "buy" and "all" or "speculative"
        ns.Core.SetBuyMode(self.buyMode)
        page = "buy"
    elseif page == "vendor" then
        self.vendorMode = "ah"
    end
    self.search, self.category, self.qualities = "", "all", {}
    self.searchControl.Discard()
    self.reviewItem = itemID
    self:SetPage(page)
end

function View:TodayAction()
    if self.showRadar then
        if not ns.Core.SetRadar(not ns.Core.radar) then
            self:Say(ns.Core.AtAH() and L["Live auction house queries are not available on this client."] or L["Open the auction house to run a quick scan."])
        end
        self:Redraw()
        return
    end
    self:TodayReview("fin")
end

-- Share the existing label's slot. Render only on start, resize or opacity
-- change. A progress tick must not lay out the rest of the report.
local function clearProgress(slot, attempted)
    if not (slot.progressWidth or attempted) then return end
    if not pcall(slot.progress.Clear) then slot.progress.frame:Hide() end
    slot.progressWidth = nil
end

local function sharedProgress(slot, anchor, height, text, current, total)
    local width = anchor:GetWidth()
    if not text or width < 60 then clearProgress(slot); return end
    local lib = ns.Libraries.Provider(17, "NewProgress")
    local factory = lib and lib.NewProgress
    if factory ~= slot.progressFactory then
        clearProgress(slot)
        slot.progressFactory = factory
        slot.progress = ns.Libraries.Widget("NewProgress", "Render Update Clear", anchor:GetParent())
        if slot.progress then slot.progress.frame:SetPoint("LEFT", anchor, "LEFT") end
    end
    local p = slot.progress
    if not p then return end
    W.Opacity(p)
    local opacity = alpha("bgAlpha")
    if width == slot.progressWidth and opacity == slot.progressOpacity then
        local ok, updated = pcall(p.Update, text, current, total)
        if ok and updated then return true end
    else
        local ok, h = pcall(p.Render, width, text, current, total, opacity)
        if ok and type(h) == "number" and h > 0 and h <= height then
            slot.progressWidth, slot.progressOpacity = width, opacity
            return true
        end
    end
    clearProgress(slot, true)
end

function View:DrawScanBanner()
    local C, s = ns.Core, settings()
    local now, scan = C.Now(), ns.db.scan or {}
    local job = C.fullScan
    self.lastFullScan, self.lastScanError = job, C.scanError
    self.lastPercent = job and job.percent
    local due, why = ns.Engine.ScanDue(scan, now, s.remindHours)
    local canRun = self.host == "ah" and C.AtAH()
    local visible = s.scanRemind ~= false and ns.Integrations.Active("auctionator") and (due or job ~= nil)
    if visible ~= self.bannerShown then
        self.bannerShown = visible
        self:LayoutBody()
    end
    self.scanBanner:SetShown(visible)
    if not visible then clearProgress(self.scanBanner); return end

    local done = job and job.percent == 100
    local color = done and GREEN or AMBER
    local w = self.width - 16
    local action = canRun and not job
    W.Rect(self.scanBanner, self.frame, 8, 32+self.headerExtra, w, Lay.BANNER_H)
    W.Rect(self.scanBannerText, self.scanBanner, 8, 4, w - (action and 140 or 16), 20)
    self.scanBannerBtn:SetShown(action)
    if action then W.Rect(self.scanBannerBtn, self.scanBanner, w - 124, 3, 120, 22) end
    W.Surface(self.scanBanner.surface,T.Tint(done and "success" or "warning"))
    local text
    if job then
        text = done and L["Auctionator full scan complete · 100%"] or L["Auctionator full scan · %d%%"]:format(job.percent)
        if not done and sharedProgress(self.scanBanner, self.scanBannerText, Lay.BANNER_H, text, job.percent, 100) then
            self.scanBannerText:Hide()
            return
        end
    elseif canRun and C.scanError then
        text = C.scanError
    else
        local age = scan.time and Fmt.Since(now - scan.time) or scan.day and Fmt.Age(C.Today() - scan.day)
        if canRun then
            text = why == "never" and L["No Auctionator full scan on record."] or L["Auctionator full scan %s"]:format(age)
        else
            text = age and L["Full scan %s · Scan at the auction house."]:format(age)
                or L["No full scan yet. Scan at the auction house."]
        end
    end
    clearProgress(self.scanBanner)
    self.scanBannerText:Show()
    self.scanBannerText:SetText(text)
    self.scanBannerText:SetTextColor(color.r, color.g, color.b)
    self.scanBannerText:SetAlpha(alpha("textAlpha"))
end

-- Only the header changes on a progress tick. Never rebind the list on a timer.
function View:DrawProgress()
    local C = ns.Core
    local q, check, learn = C.quickScan, C.verifying, C.vendorLearn
    local label, done, total
    if q and q.running then
        done, total = q.updated + q.gone, q.total
        label = q.radar and L["Live %d/%d"]:format(done, total) or L["Quick Scan %d/%d"]:format(done, total)
    elseif check and check.running then
        done, total = check.pos - 1, #check.queue
        label = L["Checking %d/%d"]:format(done, total)
    elseif C.sweeping then
        done = C.scanned or 0
        label = L["Refreshing · %d checked"]:format(done)
    elseif C.rebuilding then
        label = L["Refreshing list…"]
    elseif learn and learn.running then
        done, total = math.min(learn.pos - 1, learn.total), learn.total
        label = L["Vendor prices %d/%d"]:format(done, total)
    end
    if not label and not self.progressLabel then return end
    W.SetText(self.quickScanButton,q and L["Stop"] or L["Quick Scan"])
    self.progressLabel = label
    local history = self.page == "fin" and self.summary and self.fullHistory
    self.message:SetShown(not label and not history)
    if history then label = nil end
    if sharedProgress(self, self.message, 32, label, done or 0, total) then label = nil end
    if label then self.message:SetText(label); self.message:Show() end
end

function View:DrawRadar()
    local h, C = self.today, ns.Core
    local changes = C.changes
    local n = #changes
    local pages = math.max(1, math.ceil(n / 3))
    self.radarPage = math.min(self.radarPage or 1, pages)
    h.title:SetText(L["Live Changes"])
    h.gold:SetText(L["Changes %d · %d/%d"]:format(n, self.radarPage, pages))
    h.status:SetText(C.radar and L["Monitoring while SellThat is visible."] or L["Start monitoring to check vendor prices and priority items."])
    h.action:Show()
    W.SetText(h.action,C.radar and L["Stop monitoring"] or L["Start monitoring"])
    W.Disable(h.action,nil)
    h.next:SetWidth(h:GetWidth() - 152)
    h.next:SetText(n == 0 and L["No price changes yet."] or L["Previous price → latest price · profit per pick"])
    h.spec:Hide()
    h.prev:SetShown(self.radarPage > 1)
    h.more:SetShown(self.radarPage < pages)
    for i, row in ipairs(h.rows) do
        local e = changes[(self.radarPage - 1) * 3 + i]
        row.itemID = e and e.id
        row.label:SetShown(e ~= nil)
        row.item:SetShown(e ~= nil)
        row.net:SetShown(e ~= nil)
        row.open:Hide()
        if e then
            local pick = C.vendorPicked and C.vendorPicked[e.id] or C.picked and C.picked[e.id]
            if C.Signal and C.AtAH() then C.Signal(pick) end
            local name = ns.View.ItemLabel(e.id)
            row.item:SetText(L["%s → %s"]:format(Fmt.Coins(e.old), e.price and Fmt.Coins(e.price) or L["Gone"]))
            row.label:SetText(name)
            row.net:SetText(e.kind == "gone" and L["Gone"] or e.kind == "lost" and L["Deal ended"]
                or e.kind == "new" and L["New deal"] or e.kind == "drop" and L["Price down"] or L["Price up"])
            local tint = (e.kind == "new" or e.kind == "drop") and GREEN or GRAY
            row.net:SetTextColor(tint.r, tint.g, tint.b)
            W.SetText(row.open,pick and L["Find %s"]:format(ns.Rows.Signed(pick.profit)) or L["Find"])
            row.open:SetShown(pick ~= nil and C.AtAH())
            W.Disable(row.open,C.sweeping and L["SellThat is reading prices. Wait for the report to update."] or nil)
        end
    end
end

function View:DrawToday()
    local h, C = self.today, ns.Core
    if self.showRadar then return self:DrawRadar() end
    h.prev:Hide()
    h.more:Hide()
    local sell = C.NextUnstagedSell()
    local vendor = ns.vendorPlan and ns.vendorPlan.picks[1]
    local buy = ns.plan and ns.plan.picks[1]
    if C.Signal and C.AtAH() then C.Signal(buy); C.Signal(vendor) end
    h.title:SetText(L["Today's trading plan"])
    local ctx = { now = C.Now(), today = C.Today(), scan = ns.db.scan, house = C.House(), coverage = C.coverage,
        scanBanner = self.bannerShown, atAH = C.AtAH() and self.host == "ah", sweeping = C.sweeping,
        hasAuctionator = ns.Integrations.Active("auctionator") or ns.Integrations.Active("outside") }
    h.status:SetText(ns.Rows.Notice(ctx) or ns.Rows.Status(ctx))
    local first = sell or vendor or buy

    -- Cards use the theme's row color. On the player's own report color, lift them slightly instead.
    local surface = T.Get("surface")
    local function matte(r, g, b)
        return { r=surface.r+(1-surface.r)*r/255, g=surface.g+(1-surface.g)*g/255, b=surface.b+(1-surface.b)*b/255 }
    end
    local active, empty = T.COLORS.row, T.COLORS.surface
    if surface then active, empty = matte(19,20,24), matte(13,14,17) end
    W.Surface(h.fundsRule.surface,T.COLORS.edge,false)
    local function show(i, r, summary)
        local row = h.cards[i]
        local priority = r and r == first
        row.priority=priority
        local rim = row.surface.SetEdgeColor
        if rim then
            local edge = priority and T.COLORS.selection or T.COLORS.edge
            rim(edge.r, edge.g, edge.b)
        end
        W.Surface(row.surface,r and active or empty,rim~=nil or priority==true)
        row.total:SetText(L["Queue: %s"]:format(summary.plainDetail))
        row.total:SetTextColor(GRAY.r, GRAY.g, GRAY.b)
        T.Set(row.item, r and "text" or "muted")
        row.label:SetTextColor(r and GOLD.r or GRAY.r, r and GOLD.g or GRAY.g, r and GOLD.b or GRAY.b)
        row.reason:SetTextColor(GRAY.r, GRAY.g, GRAY.b)
        row.reason:SetText(i == 1 and not r and C.NextSell() and L["All ready stacks are staged."] or r and (i == 1 and L["Meets your profit goals"] or i == 3 and L["Check the live stack before buying."]
            or L["The vendor pays more than the auction price."])
            or (i == 1 and L["No sales meet your goals."] or L["No purchases meet your goals."]))
        W.SetText(row.open,r and L["Review"] or L["See why"])
        row.itemID = r and r.itemID
        row.item:SetText(r and L["%s x%d"]:format(ns.View.ItemLabel(r.itemID), r.qty) or L["No picks"])
        if i == 2 and r and r.unitProfit and r.qty > 1 then
            row.net:SetText(L["Each / stack: %s"]:format(ns.Rows.VendorProfit(r)))
        else
            row.net:SetText(r and L["Projected %s"]:format(i == 2 and ns.Rows.VendorProfit(r) or ns.Rows.Signed(r.profit)) or "")
        end
        row.net:SetTextColor(GREEN.r, GREEN.g, GREEN.b)
    end
    show(1, sell, self.navRows[2])
    show(2, vendor, self.navRows[4])
    show(3, buy, self.navRows[3])
    local qty, cost = ns.Flips.Outstanding(ns.db.lots, { [A.CharKey() or ""] = true })
    h.funds[1].value:SetText(Fmt.Coins(A.Money()))
    h.funds[2].value:SetText(Fmt.Coins(ns.plan and ns.plan.budget))
    h.funds[3].value:SetText(L["%d held · %s"]:format(qty, Fmt.Coins(cost)))
    h.funds[4].value:SetText(self.lastOverview and self.lastOverview.netText or L["No activity"])
    h.spec:SetShown(ns.plan and (ns.plan.specCount or 0) > 0 or false)
    h.action:SetShown(not first)
    W.SetText(h.action,L["Flip results"])
    h.next:SetText(first and
        L["Next up: %s x%d · %s"]:format(ns.View.ItemLabel(first.itemID), first.qty, ns.Rows.Signed(first.profit))
        or L["No picks"])
    W.Disable(h.action,ctx.sweeping and L["SellThat is reading prices. Wait for the report to update."] or nil)
    self:FitToday()
end

-- All columns share the tallest measured card. Narrow windows scroll one stack.
function View:FitToday()
    local h = self.today
    local width, height = h:GetWidth(), h:GetHeight()
    local function text(fs, parent, x, y, w, minimum)
        W.Rect(fs, parent, x, y, w, 0)
        local size = math.max(minimum, math.ceil(fs:GetStringHeight()) + 2)
        fs:SetHeight(size)
        return y + size
    end
    local y = text(h.title, h, 0, 0, width - (h.spec:IsShown() and 148 or 0), 26)
    y = text(h.status, h, 0, y, width, 18)
    W.Rect(h.action, h, width - 140, y, 140, 26)
    y = text(h.next, h, 0, y, width - (h.action:IsShown() and 148 or 0), 26) + 6
    local w, viewport = width - 24, math.max(1, height - y)
    W.Rect(h.scroll, h, 0, y, w, viewport)
    local stacked = w < 3 * 176 + 20
    local cw = stacked and w or math.floor((w - 20) / 3)
    local roomy = not stacked and viewport >= 300
    local gap, pad = roomy and 12 or 5, stacked and 12 or 14
    -- Share each baseline, even when a translated reason or a price wraps.
    local function line(items, key, x, top, inner, minimum)
        local bottom = top
        for _, item in ipairs(items) do
            local label = item[key]
            label:SetJustifyV("TOP")
            bottom = math.max(bottom, text(label, item, x, top, inner, minimum))
        end
        return bottom
    end
    local inner = cw - pad * 2
    local bottom = line(h.cards, "label", pad, 12, inner, 18)
    bottom = line(h.cards, "total", pad, bottom + gap, inner, 16)
    bottom = line(h.cards, "item", pad, bottom + gap, inner, 18)
    bottom = line(h.cards, "net", pad, bottom + gap, inner, 16)
    bottom = line(h.cards, "reason", pad, bottom + gap, inner, 16)
    local cardH = bottom + gap + 36
    for i, card in ipairs(h.cards) do
        local offset = i - 1
        W.Rect(card, h.body, stacked and 0 or offset * (cw + 10), stacked and offset * (cardH + 8) or 0, cw, cardH)
        local labelWidth = W.Measure(W.Control(card.open).GetText(), "GameFontHighlight")
        W.Rect(card.open, card, pad, cardH - 36, math.min(inner, math.max(82, math.ceil(labelWidth) + 24)), 24)
    end
    local top = (cardH + 8) * (stacked and 3 or 1)
    W.Rect(h.fundsRule, h.body, 0, top, w, 1)
    top = top + 8
    local cols = stacked and 2 or 4
    local fw = math.floor((w + 8) / cols) - 8
    local labels = line(h.funds, "label", 8, 6, fw - 16, 16)
    local fh = math.max(48, line(h.funds, "value", 8, labels + 4, fw - 16, 18) + 6)
    for i, box in ipairs(h.funds) do
        ns.Libraries.Call("ApplySurface",box.surface,0,1,1,0)
        W.Rect(box, h.body, ((i - 1) % cols) * (fw + 8), top + math.floor((i - 1) / cols) * (fh + 8), fw, fh)
    end
    scrollExtent(h.area, h.scroll, h.body, w, viewport, math.max(viewport, top + (stacked and 2 * fh + 8 or fh)))
end

function View:DrawOpp()
    local ctx = self:OppContext()
    self.head.profit:SetText(ctx.page == "vendor" and ctx.vendorMode ~= "npc" and L["Each / stack"] or L["Profit"])
    self.lastCtx = ctx
    local entries, info = ns.Rows.Opportunities(ctx)
    W.Sync(self.categoryBtn)
    W.Sync(self.qualityBtn)
    W.Sync(self.sortBtn)
    W.Sync(self.buyModeBtn)
    W.Sync(self.vendorModeBtn)
    if self.clearFilterBtn then
        if (self.search and self.search ~= "") or (self.category and self.category ~= "all") or (self.qualities and next(self.qualities) ~= nil) or (self.sortBy and self.sortBy ~= (self.page == "buy" and "risk" or "profit")) or (self.page == "buy" and self.buyMode and self.buyMode ~= "all") then
            self.clearFilterBtn:Show()
        else
            self.clearFilterBtn:Hide()
        end
    end
    self.info = info
    self.atAH = ctx.atAH
    if info.notice then table.insert(entries, 1, { kind = "notice", text = info.notice }) end
    -- geometry that depends on the entries and the game state
    local wide = self.C >= Lay.WIDE_MIN and Lay.IsWide(self.C, self:FitsWide(entries, self.C))
    if wide ~= self.wide or self.stepPage ~= self.page then
        self.wide, self.stepPage = wide, self.page
        self.cells = Lay.Cells(self.C, wide)
        self:LayoutOpp()
    end
    self:Measure(entries)
    self.entries = entries

    local ta = alpha("textAlpha")
    local ov = self.lastOverview or self:DrawOverview()

    -- Paint Guided Action Stepper (Sell: Stage next; Buy: Visual Budget Meter + Write shopping list)
    W.Surface(self.stepper.surface)
    self.stepperText:Show()
    clearProgress(self.stepper)
    self.nextPage = nil
    self.stepperText:SetAlpha(ta)
    if self.page == "sell" then
        W.SetText(self.stepperBtn,L["Stage next"])
        local nextR = ns.Core.NextUnstagedSell()
        if not ctx.atAH then
            self.stepperText:SetText(L["Open the auction house to trade."])
            self.stepperText:SetTextColor(GRAY.r, GRAY.g, GRAY.b)
            W.Disable(self.stepperBtn,L["Open the auction house to trade."])
        elseif nextR then
            local nm = ns.View.ItemLabel(nextR.itemID)
            self.stepperText:SetText(L["Next up: %s x%d · %s"]:format(nm or L["The item"], nextR.qty, ns.Rows.Signed(nextR.profit)))
            self.stepperText:SetTextColor(GREEN.r, GREEN.g, GREEN.b)
            W.Disable(self.stepperBtn,settings().staging == false and L["Enable staging in Settings."] or nil)
        else
            self.stepperText:SetText(ov.sellReady > 0 and L["All ready stacks are staged."] or L["No bag stack is ready to stage."])
            self.stepperText:SetTextColor(LIGHT.r, LIGHT.g, LIGHT.b)
            self.nextPage = ov.vendorCount > 0 and "vendor" or ov.buyCount > 0 and "buy" or "fin"
            W.SetText(self.stepperBtn,self.nextPage == "vendor" and L["AH -> Vendor"] or self.nextPage == "buy" and L["Picks"] or L["Flip results"])
            W.Disable(self.stepperBtn,nil)
        end
    elseif self.page == "vendor" and self.vendorMode == "npc" then
        W.SetText(self.stepperBtn,L["Scan"])
        W.Disable(self.stepperBtn,nil)
        self.stepperText:SetText(L["NPC restock: %d recipes · Est. %s"]:format(info.total or 0, ns.Rows.Signed(info.npcProfit or 0)))
        self.stepperText:SetTextColor(GREEN.r, GREEN.g, GREEN.b)
    elseif self.page == "vendor" then
        local learning = ns.Core and ns.Core.vendorLearn and ns.Core.vendorLearn.running
        if ov.vendorCount > 0 and ctx.atAH then
            W.SetText(self.stepperBtn,L["Write vendor list"])
            W.Disable(self.stepperBtn,nil)
        elseif learning then
            W.SetText(self.stepperBtn,L["Learning..."])
            W.Disable(self.stepperBtn,L["SellThat is reading prices. Wait for the report to update."])
        else
            W.SetText(self.stepperBtn,L["Learn vendor prices"])
            W.Disable(self.stepperBtn,nil)
        end
        local bText = ov.vendorBudget and Fmt.Coins(ov.vendorBudget, "projected") or L["unknown"]
        local sText = Fmt.Coins(ov.vendorSpent or 0, "projected")
        self.stepperText:SetText(L["Budget: %s / %s · Est. %s"]:format(sText, bText, ns.Rows.Signed(ov.vendorProfit)))
        self.stepperText:SetTextColor(LIGHT.r, LIGHT.g, LIGHT.b)
        if sharedProgress(self.stepper,self.stepperText,32,self.stepperText:GetText(),ov.vendorSpent or 0,ov.vendorBudget) then
            self.stepperText:Hide()
        end
    else
        W.SetText(self.stepperBtn,L["Write shopping list"])
        W.Disable(self.stepperBtn,not ctx.atAH and L["Open the auction house to trade."]
            or ctx.sweeping and L["SellThat is reading prices. Wait for the report to update."]
            or (info.picks or 0) == 0 and L["No purchase is ready. Review the reasons below."] or nil)
        local bText = info.budget and Fmt.Coins(info.budget, "projected") or L["unknown"]
        local sText = Fmt.Coins(info.spent or 0, "projected")
        self.stepperText:SetText(L["Budget: %s / %s · Est. %s"]:format(sText, bText, ns.Rows.Signed(info.buyProfit)))
        self.stepperText:SetTextColor(LIGHT.r, LIGHT.g, LIGHT.b)
        if sharedProgress(self.stepper,self.stepperText,32,self.stepperText:GetText(),info.spent or 0,info.budget) then
            self.stepperText:Hide()
        end
    end

    self.status:SetText(info.status)
    self.status:SetAlpha(ta)
    local sel, first, focus
    for i, e in ipairs(entries) do
        if e.kind == "row" then
            first = first or e
            if self.reviewItem then
                if e.itemID == self.reviewItem then sel, focus = e, i; break end
            elseif e.key == self.selected then sel = e; break end
        end
    end
    self.reviewItem = nil
    sel = sel or first
    self.selected = sel and sel.key
    self.oppList:SetEntries(entries)
    if self.restore then self.oppList:ScrollToPixel(self.restore); self.restore = nil end
    if focus then self.oppList:EnsureVisible(focus) end
    if self.reviewing then
        self.reviewing = false
        if info.blockIndex then self.oppList:EnsureVisible(info.blockIndex) else self.oppList:ScrollToPixel(0) end
    end
    self.detailID = sel and sel.itemID
    self.detailFlip = sel and sel.row.kind == "flip"
    if sel then
        local name, quality = ns.View.ItemLabel(sel.itemID)
        local unit, _, _, time, source = ns.Flips.Basis(ns.db.lots, sel.itemID, A.CharKey())
        local itemStats = ns.ledger and ns.ledger.ItemStats and ns.ledger:ItemStats(sel.itemID) or nil
        local obs = ns.Core.PriceObs(sel.itemID)
        local full, parts = ns.Rows.Detail(sel, ctx, { name = name, quality = A.QualityName(quality),
            lot = unit and { unit = unit, time = time, source = source } or nil, itemStats = itemStats,
            obs = obs, dateText = ns.View.DateText })
        local last = obs[#obs]
        if sel.row.reason == "stale" and last and ctx.today and last.day <= ctx.today then
            parts.prices = L["Last price per item: %s (%s)"]:format(Fmt.Coins(last.copper), Fmt.Age(ctx.today - last.day))
                .. (parts.prices ~= "" and "\n" .. parts.prices or "")
        end
        local reason, tone = tradeReason(sel, ctx.atAH, obs)
        local found = self.findResult
        if not reason and found and found.row == sel.row then reason, tone = found.text, found.tone end
        if not reason and #obs == 0 then reason = L["No trend history yet."] end
        self.detailTone = tone or (reason and "warning" or "info")
        self.detailFeedback:SetText(reason or (sel.action == "sell" and L["Sell stages one stack. Review the price before posting."]
            or sel.action == "buy" and L["Find opens Auctionator search. Review the listings before buying."] or ""))
        W.SetText(self.detailWatch,ns.Core.IsWatched(sel.itemID) and L["Unpin"] or L["Pin"])
        self.detailReason:SetText(parts.reason)
        local pref = settings().priceReference
        if pref == "median" or pref == "outside" then
            local reference
            if pref == "median" then
                reference = ns.Rules.Trend(ns.Core.PriceObs(sel.itemID), ns.Core.Today(), settings().windowDays, settings().minPoints)
            else
                reference = ns.OutsideData.FreshPrice(sel.itemID, ns.Core.Today())
            end
            local title = pref == "median" and L["Recent median"] or L["Companion estimate"]
            parts.notes = title .. "  " .. Fmt.Coins(reference) .. "\n\n" .. parts.notes
        end
        self.detailFull = full
        self.detailTitle = name or L["Item %d"]:format(sel.itemID)
        self.detailHeading, self.detailStack = parts.head, parts.stack
        self.detailHead:SetText(parts.head)
        self.detailPrices:SetText(parts.prices)
        self.detailBody:SetText(parts.notes)
        self.detailSummary, self.detailEvidence = parts.summary, parts.evidence
        self.detailFacts:SetText(parts.facts)
        self.detailDeposit:SetText(parts.deposit)
        for _, row in ipairs(self.detailSections) do
            if self.detailKey ~= sel.key then row.open = false end
            row.text:SetText(parts[row.key])
        end
        self.detailKey=sel.key
        local rangeDays = self.expRange
        local pts = ns.Plot.Spark(obs, ctx.today or 0, rangeDays)
        local sw, sh = self.geo.pane[3], 52
        self.detailSpark:Resize(sw, sh)
        local zoneOpts = ns.Rows.ChartZone(sel.row)
        local layout = ns.Plot.Layout(pts, sw, sh, false, zoneOpts)
        local legend = zoneOpts and (zoneOpts.zoneKind == "buy"
            and L["Price limit %s"]:format(Fmt.Coins(zoneOpts.zoneCopper))
            or zoneOpts.zoneKind == "hold"
            and L["%dd · Trend %s · <85%% hold"]:format(rangeDays, Fmt.Coins(zoneOpts.trend))
            or L["%dd · Target %s · rising trend"]:format(rangeDays, Fmt.Coins(zoneOpts.trend)))
            or L["No trend history yet."]
        if #pts > 0 then
            legend = L["Range %s – %s  ·  %s"]:format(Fmt.Coins(layout.observedLow), Fmt.Coins(layout.observedHigh), legend)
        end
        self.detailLegend:SetText(legend)
        self.hasDetailChart = #pts > 0
        self.detailSpark:Draw(layout, SKY, alpha("iconAlpha"),
            "d" .. rangeDays .. ":" .. sel.itemID .. ":" .. #pts .. ":" .. #layout.gaps .. ":" .. sw .. ":" .. (pts[#pts] and pts[#pts].value or "") .. ":" .. tostring(zoneOpts and zoneOpts.zoneKind or "") .. ":" .. (sel.row.maxBuy or ""))
    else
        self.detailKey, self.detailFull = nil, nil
        for _, fs in ipairs(self.detailTexts) do fs:SetText("") end
        self.hasDetailChart = false
        self.detailSpark:Clear()
    end
    for _, fs in ipairs(self.detailTexts) do fs:SetAlpha(ta) end
    if self.inspected and self.inspected~=self.detailKey then self.drawer.Close() end
    if self.detailKey and (self.openDetail or focus or self.geo.split and self.dismissed~=self.detailKey) and not self.inspected then
        local id=self.detailKey
        local opened=self.drawer.Open(id,L["Item"],function()
            if self.selected==id and self.opp:IsVisible() and not A.InCombat() and not A.Call("GetCurrentKeyBoardFocus") then
                self.oppList.shared.Focus(id)
            end
        end)
        if opened then self.inspected=id end
    elseif self.inspected then self.drawer.Refresh() end
    self.openDetail=nil
end

-- The text of the whole detail pane (tests and the debug report).
function View:DetailText()
    return table.concat({ self.detailFull or "", self.detailFeedback:GetText() or "",
        self.detailLegend:GetText() or "" }, "\n")
end

function View:ScopeChoices()
    local out = { { "char", L["This character"] }, { "realm", L["Realm total"] } }
    local store = ns.db.money
    for _, key in ipairs(ns.Finance.Keys(store, A.RealmName())) do
        if key ~= A.CharKey() then out[#out + 1] = { key, store.chars[key].name or key } end
    end
    return out
end

function View:RangeChoices()
    return { { "today", L["Today"] }, { "d7", L["Last 7 days"] }, { "d30", L["Last 30 days"] }, { "d90", L["Last 90 days"] },
        { "all", L["All recorded days"] } }
end

function View:ScopeKeys()
    local store = ns.db.money
    if self.scope == "realm" then return ns.Finance.Keys(store, A.RealmName()), L["Realm total"] end
    local key = (self.scope == nil or self.scope == "char") and A.CharKey() or self.scope
    if key and store.chars[key] then return { key }, store.chars[key].name or key end
    return {}, L["This character"]
end

-- The tooltip of a plotted point: date, exact amount, and the coverage of the characters behind it.
function View:PointTip(dot)
    local p = dot.point or {}
    local lines = { ns.View.DateText(dot.day) }
    if self.source then
        lines[#lines + 1] = L["Net %s"]:format(Fmt.Coins(dot.value))
        return lines
    end
    lines[#lines + 1] = L["On hand %s"]:format(Fmt.Coins(dot.value))
    for _, c in ipairs(p.chars or {}) do
        local store = ns.db.money.chars[c.key]
        lines[#lines + 1] = (c.carried and L["%s: %s, last known %s"] or L["%s: %s, recorded %s"]):format(
            store and store.name or L["unknown"], Fmt.Coins(c.value), ns.View.DateText(c.day))
    end
    return lines
end

-- The history behind the Finance page (balances, sources, flips, postings), kept for the scope, range, day and data
-- revision it was built for: a redraw from a selection, a resize or a scroll does not scan or sort the history again.
function View:FinData(keys, today)
    local Fin, store = ns.Finance, ns.db.money
    local key = table.concat({ table.concat(keys, ","), tostring(self.range), today, ns.View.rev, tostring(store), tostring(ns.ledger) }, "|")
    local c = self.finCache
    if c and c.key == key then return c end
    local from, to = Fin.Window(self.range, today, Fin.FirstDay(store, keys))
    c = { key = key, from = from, to = to, series = {}, balances = Fin.Balances(store, keys, from, to),
        flow = Fin.CashFlow(store, keys, from, to),
        sources = Fin.Sources(store, keys, from, to), flips = Fin.Flips(ns.ledger, keys, from, to),
        postings = Fin.Postings(ns.ledger, keys, from, to),
        performance = Fin.Performance(ns.ledger, keys, from, to) }
    self.finCache = c
    return c
end

function View:DrawFin()
    local Fin, store = ns.Finance, ns.db.money
    local g = self.fgeo
    local today = ns.Core.Today() or 0
    local keys, label = self:ScopeKeys()
    local data = self:FinData(keys, today)
    local from, to, balances, sources = data.from, data.to, data.balances, data.sources
    if self.summary and not self.fullHistory then
        local t = self.summary
        self.history:Hide()
        t.frame:Show()
        local ok,why = pcall(ns.FinanceOverview.Draw,t,data,keys)
        if ok then return end
        t.frame:Hide()
        self.financeFallback, self.summary = why, nil
        self.back:Hide()
    end
    if self.summary then self.summary.frame:Hide() end
    self.history:Show()
    W.Sync(self.scopeButton); W.Sync(self.rangeButton)
    local channel = self.channel or "both"
    local combined = channel == "both"
    if ns.Twin.Draw(self.twin, data, channel, self.mode) then
        self:LayoutFin()
        g = self.fgeo
    end
    self.onHand:SetShown(combined)
    self.headline:SetShown(combined)
    self.coverage:SetShown(combined)
    self.chartTitle:SetShown(combined or self.source ~= nil)
    local last = balances[#balances]
    if last then
        self.headline:SetText(L["On hand at end of range: %s"]:format(Fmt.Coins(last.value)))
        self.coverage:SetText(L["Game money  ·  last record %s  ·  %s to %s"]:format(ns.View.DateText(last.day),
            ns.View.DateText(from), ns.View.DateText(to)))
    else
        self.headline:SetText(L["SellThat has no gold record for this character."])
        self.coverage:SetText(L["Log in with a character to include its gold."])
    end
    local rangeText
    for _, c in ipairs(self:RangeChoices()) do if c[1] == self.range then rangeText = c[2] end end
    local points, zero
    if self.source then
        data.series[self.source] = data.series[self.source] or Fin.SourceSeries(store, keys, self.source, from, to)
        points, zero = data.series[self.source], true
        self.chartTitle:SetText(L["Net per day, %s  ·  %s  ·  %s"]:format(ns.Rows.SourceName(self.source), label, rangeText))
    else
        points = {}
        for i, p in ipairs(balances) do points[i] = { day = p.day, value = p.value, chars = p.chars } end
        self.chartTitle:SetText(L["Daily balances  ·  %s  ·  %s"]:format(label, rangeText))
    end
    points = Fin.Downsample(points, Fin.MAX_POINTS)
    local chartMode = self.mode == "chart" and (combined or self.source ~= nil)
    if chartMode then
        local layout = ns.Plot.Layout(points, self.graph.w, self.graph.h, zero)
        local key = table.concat({ self.range, label, tostring(self.source), #points,
            points[#points] and (points[#points].day .. ":" .. points[#points].value) or "", self.graph.w, #layout.gaps }, "|")
        self.block:Show()
        self.graph.frame:Show()
        self.graph.zero=zero
        self.graph:Draw(layout, SKY, alpha("iconAlpha"), key)
    else
        self.graph:Clear(); self.graph.frame:Hide(); self.block:Hide()
    end
    local names = {}
    for _, k in ipairs(keys) do names[k] = store.chars[k].name end
    -- the purchases still held by these characters; old lots without a character are counted apart
    local owners = {}
    for _, k in ipairs(keys) do owners[k] = true end
    local qty, cost, legacy = ns.Flips.Outstanding(ns.db.lots, owners)
    local coverage = {}
    for _, key in ipairs(ns.Finance.Keys(store, nil)) do
        local c, last = store.chars[key], nil
        for day in pairs(c.days) do if not last or day > last then last = day end end
        coverage[#coverage + 1] = { name = c.name or key, last = last }
    end
    local netWorth = (combined and self.scope == "realm" and ns.Core and ns.Core.RealmNetWorth)
        and ns.Core.RealmNetWorth(last and last.value or 0) or nil
    local entries = ns.Rows.Finance({ channel = channel, flow = data.flow, coverage = coverage, from = from, to = to, sources = sources, balances = balances,
        flips = data.flips, postings = data.postings, performance = data.performance, netWorth = netWorth,
        trading = combined and ns.Finance.Trading(data.postings, ns.db.lots, owners, today),
        results = combined and ns.Trades and ns.Core.TradeResults(owners, from, to),
        isIgnored = ns.Core and ns.Core.IsIgnored or nil,
        lots = { qty = qty, cost = cost, legacy = legacy }, names = names, dateText = ns.View.DateText, mode = self.mode,
        selected = self.source, selDay = self.selDay, selPost = self.selPost })
    local start = chartMode and g.flowChart or g.flowValues
    if not combined and not chartMode then start=self.twin.height end
    self.selectedFinance=nil
    local total,ids=0,{}
    for _,entry in ipairs(entries) do
        if entry.kind=="note" and not entry.h then
            local _,th=W.Measure(entry.text,"GameFontHighlightSmall",self.ledgerGeo.F-8)
            entry.h=math.max(24,math.ceil(th or 16)+8)
        end
        entry.h=entry.h or 24
        local key=entry.kind..":"..tostring(entry.id or entry.day or entry.source or entry.itemID or entry.text)
        ids[key]=(ids[key] or 0)+1
        entry.key=key..":"..ids[key]
        if entry.selected then self.selectedFinance=entry.key end
        total=total+entry.h
    end
    local h=math.max(24,math.min(g.view[4],total))
    self.finList:Place(0,-start,g.F,h)
    self.finList:SetEntries(entries)
    self.finExtent=start+h+16
    scrollExtent(self.finArea,self.finScroll,self.finChild,g.F,g.view[4],Lay.Extent(g.view[4],self.finExtent))
end

-- Redraws the visible page (nothing when hidden: hidden views allocate no plot work).
function View:Redraw()
    if not (ns.db and self.frame:IsVisible()) then return end
    W.Surface(self.surface)
    self:DrawScanBanner()
    self:DrawProgress()
    local history = self.page=="fin" and self.summary and self.fullHistory
    local scanX = self.width - (self.width < 540 and 192 or 314)
    local backX = self.width==self.contentWidth and math.min(154,self.width-192) or 8
    self.quickScanButton:SetShown(not history or scanX>=backX+90)
    self.message:SetShown(not history and not (self.progressLabel and self.progress and self.progress.frame:IsShown()))
    if history then
        W.Rect(self.back,self.history,backX,4-(self.height-self.bodyHeight),86,24)
    end
    W.SetText(self.liveButton,ns.Core.radar and L["Live Changes •"] or L["Live Changes"])
    W.ApplyAppearance(alpha("textAlpha"), alpha("iconAlpha"))
    self.today:SetShown(self.page == "today")
    self.fin:SetShown(self.page == "fin")
    self.opp:SetShown(self.page ~= "today" and self.page ~= "fin")
    local okOv, ov = pcall(self.DrawOverview, self)
    if not okOv then ns.Log.Failure("report",ov) end
    self.lastOverview = okOv and ov or nil
    local ok, err = pcall(self.page == "today" and self.DrawToday or self.page == "fin" and self.DrawFin or self.DrawOpp, self)
    if not ok then ns.Log.Failure("report", err) end
    self:LogDrawn()
end

-- Evidence (G4.6): one line each time the host, the row count or the size of the drawn report changes.
function View:LogDrawn()
    local n = 0
    if self.page == "today" then n = #self.today.rows
    elseif self.page == "fin" then n = #(self.finList.entries or {})
    else for _, e in ipairs(self.entries or {}) do if e.kind == "row" then n = n + 1 end end end
    local line = ("drawn host=%s rows=%d w=%d h=%d"):format(tostring(self.host), n, math.floor((self.width or 0) + 0.5),
        math.floor((self.height or 0) + 0.5))
    if line ~= self.drawnLine then
        self.drawnLine = line
        ns.Log.Record("report", line)
    end
end

-- Items on the visible rows of the Opportunities page.
function View:VisibleItems()
    if not (self.frame:IsVisible() and self.page ~= "fin") then return {} end
    if self.page == "today" then
        local ids = {}
        for _, row in ipairs(self.today.rows) do if row.itemID then ids[row.itemID] = true end end
        return ids
    end
    return self.oppList:VisibleItems({})
end
