-- The sell bar (graft from p04): below the auction house window and its tab strip, with no clicks after opening it,
-- the best eligible bag stack and one button, Sell next. The scan reminder shares the bar (once per visit,
-- dismissible) in a second band. Geometry is docs/ux-layout.md "Sell next bar": width B of the host, 40 high plus a
-- 28-high band for the reminder or the fallback launcher; anchored 4 below the lowest visible tab (the envelope of the
-- host and its tab buttons), above the envelope when the lower edge would leave the screen, and not at all (the
-- standalone entry stays) when neither edge fits. Nothing is posted for the player.
local _, ns = ...
local A, L, Fmt, W = ns.Adapter, ns.L, ns.Format, ns.Widgets
local Bar = { MAIN_H = 40, BAND_H = 28 }
ns.SellBar = Bar

local function build(host)
    local f,surface=ns.Libraries.Call("NewPanel",host,nil,ns.Theme.PaintedStyle())
    if not f or not surface then return end
    f:Hide()
    Bar.surface=surface
    f:SetSize(host:GetWidth() or 600,Bar.MAIN_H)
    f:SetFrameStrata("HIGH")
    Bar.icon = f:CreateTexture(nil, "ARTWORK")
    Bar.icon:SetSize(28, 28)
    W.icons[Bar.icon] = true
    Bar.name = W.Text(f, "GameFontHighlight")
    Bar.qty = W.Text(f, "GameFontHighlight", "RIGHT")
    Bar.profit = W.Text(f, "GameFontHighlight", "RIGHT")
    Bar.margin = W.Text(f, "GameFontHighlightSmall", "RIGHT")
    Bar.conf = W.Text(f, "GameFontHighlightSmall")
    Bar.source = W.Text(f, "GameFontHighlightSmall")
    Bar.badges = W.Text(f, "GameFontHighlightSmall")
    Bar.reason = W.Text(f, "GameFontHighlightSmall")
    Bar.notice = W.Text(f, "GameFontHighlightSmall")
    for _, fs in ipairs({ Bar.name, Bar.qty, Bar.profit, Bar.margin, Bar.conf, Bar.source, Bar.badges, Bar.reason }) do
        if fs.SetWordWrap then fs:SetWordWrap(false) end
    end
    Bar.review = W.Button(f, L["Review"], 80, function() ns.View.Review() end, 24)
    Bar.sell = W.Button(f, L["Sell next"], 96, function() Bar.Press() end, 24)
    Bar.scan = W.Button(f, L["Open scan tab"], 120, function() Bar.Scan() end, 22)
    Bar.dismiss=assert(ns.Libraries.Call("NewCloseButton",f,{
        onClose=function() ns.state.dismissed=true; Bar.Refresh() end,
        closeStyle=ns.Libraries.CloseStyle(),
    }),"dismiss")
    Bar.fallback = W.Button(f, L["SellThat"], 128, function() ns.View.Toggle() end, 22)
    return f
end

-- Rectangle helper: (x, y, w, h) inside the bar.
local function at(region, x, y, w, h)
    region:ClearAllPoints()
    region:SetPoint("TOPLEFT", Bar.frame, "TOPLEFT", x, -y)
    if w then region:SetWidth(w) end
    if h then region:SetHeight(h) end
end

-- Positions every field for the bar width B. main: the item fields; band: the second band (notice, scan, dismiss,
-- fallback launcher); launcher: show the SellThat button; noticeH: measured height of the wrapped notice.
function Bar.Layout(B, main, band, launcher, scanBtn, noticeH)
    at(Bar.icon, 8, 6); Bar.icon:SetSize(28, 28)
    at(Bar.name, 44, 2, math.max(0, B - 444), 18)
    at(Bar.qty, B - 396, 2, 40, 18)
    at(Bar.profit, B - 352, 2, 156, 18)
    at(Bar.review, B - 188, 8)
    at(Bar.margin, 296, 20, 84, 18)
    at(Bar.conf, 44, 20, 84, 18)
    at(Bar.source, 132, 20, 160, 18)
    at(Bar.badges, 384, 20, math.max(0, B - 576), 18)
    at(Bar.reason, 44, 20, math.max(0, B - 152), 18)
    at(Bar.sell, B - 104, 8); W.Size(Bar.sell,96, 24)
    local y = main and 42 or 2
    local extra = launcher and 0 or 132 -- with no fallback the notice takes its 132 and the scan buttons shift right
    at(Bar.notice, 8, y, math.max(40, B - 300 + extra), noticeH)
    Bar.notice:SetWordWrap(true)
    at(Bar.scan, B - 288 + extra, y); W.Size(Bar.scan,120, 22)
    at(Bar.dismiss, B - 164 + extra, y - 1); Bar.dismiss:SetSize(24, 24)
    at(Bar.fallback, B - 136, y); Bar.fallback:SetSize(128, 22)
    local h = (main and Bar.MAIN_H or 0) + (band and (y - (main and Bar.MAIN_H or 0) + math.max(22, noticeH) + 4) or 0)
    Bar.frame:SetHeight(math.max(1, h))
    return h
end

-- The envelope of the host and its visible tab buttons (host-scale coordinates): bottom, top, and the host's own
-- bottom and top.
local function envelope(host)
    local hb, ht = A.Method(host, "GetBottom"), A.Method(host, "GetTop")
    if type(hb) ~= "number" or type(ht) ~= "number" then return nil end
    local eb, et = hb, ht
    local function take(b)
        if type(b) ~= "table" or A.Method(b, "IsShown") == false or A.Method(b, "IsVisible") == false then return end
        local bb, bt = A.Method(b, "GetBottom"), A.Method(b, "GetTop")
        if type(bb) == "number" and type(bt) == "number" then eb, et = math.min(eb, bb), math.max(et, bt) end
    end
    for _, t in ipairs(ns.AHTab.List()) do take(t.button) end
    take(ns.AHTab.button)
    return eb, et, hb, ht
end

-- Anchors the bar 4 below the envelope, else 4 above it, else nowhere. Returns "below", "above" or nil.
function Bar.Anchor(f, host, barH)
    f:ClearAllPoints()
    local eb, et, hb, ht = envelope(host)
    if not eb then f:SetPoint("TOPLEFT", host, "BOTTOMLEFT", 0, -4); return "below" end
    local screen = A.ScreenHeight()
    local hostScale, uiScale = A.Method(host, "GetEffectiveScale"), A.Method(A.Resolve("UIParent"), "GetEffectiveScale")
    if screen and type(hostScale) == "number" and hostScale > 0 and type(uiScale) == "number" then screen = screen * uiScale / hostScale end
    if not screen or eb - 4 - barH >= 0 then
        f:SetPoint("TOPLEFT", host, "BOTTOMLEFT", 0, -(hb - eb) - 4)
        return "below"
    end
    if et + 4 + barH <= screen then
        f:SetPoint("BOTTOMLEFT", host, "TOPLEFT", 0, (et - ht) + 4)
        return "above"
    end
    return nil
end

-- What the bar says now: the item fields, or the reason there is none; the reminder.
function Bar.Content()
    local s = ns.Core.Settings()
    local r = s.sellBar and ns.Core.NextSell() or nil
    local c = { row = r, reminder = s.scanRemind ~= false and ns.state.reminder ~= nil
        and not ns.state.dismissed and not ns.AHTab.IsShown() and ns.Integrations.Active("auctionator") }
    if c.reminder then
        c.note = ns.state.reminder == "never" and L["SellThat has no full scan on record. Run a full scan in Auctionator."]
            or L["The last full scan is old. Run a full scan in Auctionator."]
    end
    if not s.sellBar then return c end
    if not r then
        c.title = L["Nothing to sell right now"]
        c.review = ns.Integrations.Active("auctionator")
        c.meta = c.review and L["No bag item meets your goals yet. Select Review to see why."]
            or L["SellThat cannot find Auctionator. Enable Auctionator to scan prices and trade."]
        return c
    end
    c.title = ns.View.ItemLabel(r.itemID)
    c.qty = L["x%d"]:format(r.qty)
    c.profit = L["Projected %s"]:format(ns.Rows.Signed(r.profit))
    c.margin = L["Margin %s"]:format(Fmt.Percent(r.marginBp))
    c.conf = ns.Rows.Level(r.conf and r.conf.level)
    c.source = L["Auctionator %s"]:format(Fmt.Age(r.age))
    local badges = ns.Rows.Badges(r)
    local suggest = ns.Rows.Suggest(r) -- the suggested price (or Hold) leads the evidence line; nothing is posted
    if suggest then table.insert(badges, 1, suggest) end
    local stack = ns.Report.Stack(r.itemID)
    badges[#badges + 1] = stack and stack.spots[1] and ns.Rows.StackBadge(stack.spots[1].count, r.qty) or nil
    c.badges = table.concat(badges, "  ·  ")
    c.canSell = not ns.Core.IsStaged(r.itemID) and s.staging ~= false
    return c
end

function Bar.Refresh()
    if ns.db and ns.db.settings.auctionsEnabled == false then return end
    if not Bar.frame then return end
    if not Bar.frame:IsShown() then
        if not (Bar.noRoom and Bar.host and Bar.host:IsShown()) then return end
        Bar.frame:Show()
    end
    local host = Bar.host
    W.Surface(Bar.surface)
    local main = ns.db.settings.sellBar
    local state = ns.AHTab and ns.AHTab.state
    local launcher = state == "button" or state == "none"
    local c = Bar.Content()
    Bar.current = c.row
    local ta = ns.Theme.Alpha("textAlpha")
    local text = Bar.message or c.note or ""
    local band = launcher or c.reminder or (main and text ~= "")
    for _, fs in ipairs({ Bar.name, Bar.qty, Bar.profit, Bar.margin, Bar.conf, Bar.source, Bar.badges, Bar.reason, Bar.notice }) do fs:SetAlpha(ta) end
    Bar.name:SetText(main and c.title or ""); Bar.qty:SetText(main and c.qty or ""); Bar.profit:SetText(main and c.profit or "")
    Bar.margin:SetText(main and c.margin or ""); Bar.conf:SetText(main and c.conf or ""); Bar.source:SetText(main and c.source or "")
    Bar.badges:SetText(main and c.badges or ""); Bar.reason:SetText(main and c.meta or "")
    Bar.notice:SetText(text)
    local B = host:GetWidth() or 600
    local nw = math.max(40, B - 300 + (launcher and 0 or 132))
    local _, th = W.Measure(text, "GameFontHighlightSmall", nw)
    local h = Bar.Layout(B, main, band, launcher, c.reminder, th and math.max(22, math.ceil(th)) or 22)
    local side = Bar.Anchor(Bar.frame, host, h)
    Bar.side = side
    -- neither edge has room (or nothing to show): the bar steps aside; the standalone entry stays. It tries again at the
    -- next refresh, so moving or resizing the host frees an edge.
    if not side or h == 0 then Bar.noRoom = true; Bar.frame:Hide(); return end
    Bar.noRoom = false
    local barShown = main and true or false
    for _, w in ipairs({ Bar.icon, Bar.name, Bar.qty, Bar.profit, Bar.margin, Bar.conf, Bar.source, Bar.badges, Bar.reason, Bar.sell }) do
        w:SetShown(barShown)
    end
    Bar.badges:SetShown(barShown and c.row ~= nil); Bar.conf:SetShown(barShown and c.row ~= nil); Bar.source:SetShown(barShown and c.row ~= nil)
    Bar.reason:SetShown(barShown and c.row == nil)
    Bar.review:SetShown(barShown and c.row ~= nil)
    if c.row and barShown then Bar.icon:SetTexture(ns.View.ItemIcon(c.row.itemID)); Bar.icon:SetAlpha(ns.Theme.Alpha("iconAlpha")) else Bar.icon:Hide() end
    W.SetText(Bar.sell,c.row and L["Sell next"] or L["Review"])
    if c.canSell or c.review then W.Disable(Bar.sell,nil) else W.Disable(Bar.sell,L["Unavailable"]) end
    Bar.notice:SetShown(band and text ~= "")
    Bar.scan:SetShown(c.reminder)
    Bar.dismiss:SetShown(c.reminder)
    Bar.fallback:SetShown(band and launcher)
end

-- The player's click on Sell next.
function Bar.Press()
    local r = Bar.current
    if not r then return ns.View.Review() end -- nothing eligible: open Sell at the first blocking group
    Bar.message = ns.Report.Sell(r)
    A.Print(Bar.message)
    Bar.Refresh()
    if ns.View and ns.View.report and ns.View.report:IsShown() then ns.View.report:Redraw() end
end

function Bar.Scan()
    -- Auctionator's own scan tab, when it can be found and clicked; the scan itself is the player's click
    if ns.Auctionator.OpenScan() then
        Bar.message = L["Select Full Scan in Auctionator."]
    else
        Bar.message = L["Open the Auctionator tab in the auction house window, then select Full Scan."]
    end
    Bar.Refresh()
end

-- The reminder and fallback launcher can each appear without selling controls.
function Bar.Open()
    if ns.db and ns.db.settings.auctionsEnabled == false then return end
    local host = A.AHFrame()
    if not host then return end
    local state = ns.AHTab and ns.AHTab.state
    if not ns.db.settings.sellBar and not ns.state.reminder and not (state == "button" or state == "none") then return end
    Bar.host = host
    if not Bar.frame then
        local ok,frame=pcall(build,host)
        if not ok or not frame then A.Print(L["Unavailable"]); return end
        Bar.frame=frame
    end
    Bar.message = nil
    Bar.frame:Show()
    Bar.Refresh()
end

function Bar.Close()
    Bar.noRoom = false
    if Bar.frame then Bar.frame:Hide() end
    Bar.message = nil
end

A.OnEvent("PLAYER_LOGIN", function() ns.Core.OnRefresh(Bar.Refresh) end)
