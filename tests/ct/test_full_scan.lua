-- Full scan button and EventBus contract, separate from incremental DB updates.
local ct = ...
local H = require("helpers")

local function setup(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns = ctx.ns
    local market = H.fixture({ prices = {}, dbUpdate = true })
    local frame = { starts = 0, ready = true }
    local events = { ScanStart = "start", ScanProgress = "progress", ScanComplete = "done", ScanFailed = "failed" }
    Auctionator.State = { FullScanFrameRef = frame }
    Auctionator.FullScan = { Events = events }
    Auctionator.EventBus = { Register = function(_, listener, names)
        frame.listener = listener
        frame.names = {}
        for _, name in ipairs(names) do frame.names[name] = true end
    end }
    function frame:send(event, fraction)
        if self.names[event] then self.listener:ReceiveEvent(event, fraction) end
        if event == "done" then market.scanDone() end
    end
    function frame:CanInitiate() return self.ready end
    function frame:InitiateScan()
        self.starts = self.starts + 1
        self:send("start")
        self:send("progress", 0.1)
    end
    ns.Integrations.Start()
    ns.db.scan = { time = ns.Core.Now() - 36 * 3600 }
    H.ahWindow(ctx)
    ctx.fire("AUCTION_HOUSE_SHOW")
    H.settle(ctx, ns)
    ctx.eq(ns.AHTab.Open(), true, "player selects SellThat")
    return ns, ns.View.report, frame
end

ct.test("compact full scan starts once, follows real progress and releases its row", function(ctx)
    local ns, v, frame = setup(ctx)
    ctx.eq(v.scanBanner:GetHeight(), 28, "single compact row")
    ctx.ok(v.scanBannerText:GetText():find("36 hours ago"), "age")
    ctx.eq(ns.SellBar.Content().reminder, false, "no second reminder")
    ctx.eq(frame.starts, 0, "no automatic start")
    ctx.ok(v.scanBannerBtn:IsVisible(), "one action")
    H.click(ctx,v.scanBannerBtn)
    ctx.eq(frame.starts, 1, "one click starts Auctionator")
    ctx.ok(ns.AHTab.IsShown(), "no tab switch")
    local p = v.scanBanner.progress
    ctx.ok(p.label:GetText():find("10%%"), "initial progress")
    ctx.ok(p.frame:IsVisible() and p.frame:GetHeight() <= v.scanBanner:GetHeight())
    ctx.ok(not v.scanBannerText:IsShown() and not v.scanFill, "one progress indicator")
    ctx.eq(v.scanBannerBtn:IsShown(), false, "no duplicate action")
    ns.Auctionator.RunFullScan()
    ctx.eq(frame.starts, 1, "repeat ignored")
    frame:send("progress", 0.63)
    ctx.advance(0.2)
    ctx.ok(p.label:GetText():find("63%%"), "event drives progress")
    ctx.ok(p.fill:IsVisible() and math.abs(p.fill:GetWidth() - p.frame:GetWidth() * .63) < 0.001)
    ns.Settings.SetValue("bgAlpha", 0)
    v:DrawScanBanner()
    ctx.ok(p.label:IsVisible() and not p.track:IsShown() and not p.fill:IsShown())
    ns.Settings.SetValue("bgAlpha", 100)
    v:SetPage("fin")
    ctx.ok(v.scanBanner:IsVisible() and p.fill:IsVisible(), "progress follows navigation")
    frame:send("progress", 1)
    ctx.advance(0.2)
    ctx.ok(p.label:GetText():find("99%%"), "still waiting for completion")
    local now = ns.Core.Now()
    frame:send("done")
    ctx.eq(ns.db.scan.time, now, "full scan confirmed even for unchanged prices")
    ctx.advance(4.7)
    ctx.ok(not p.frame:IsShown() and v.scanBannerText:IsVisible())
    ctx.ok(v.scanBannerText:GetText():find("100%%"), "brief success")
    ctx.advance(0.6)
    ctx.eq(v.scanBanner:IsShown(), false, "confirmation expires after five seconds")
    ctx.eq(v.fin:GetHeight(), v.height, "space returned")
end)

ct.test("compact full scan keeps text only when the shared meter does not fit", function(ctx)
    local ns, v, frame = setup(ctx)
    local lib = ns.Libraries.Get("LibThatThat-1.0")
    local create = lib.NewProgress
    lib.NewProgress = function(parent)
        local p = create(parent)
        local render = p.Render
        p.Render = function(...) render(...); return 29 end
        return p
    end
    H.click(ctx,v.scanBannerBtn)
    ctx.ok(v.scanBannerText:IsVisible() and v.scanBannerText:GetText():find("10%%"))
    ctx.ok(not v.scanFill and not v.scanBanner.progress.frame:IsShown())
    lib.NewProgress = create
    v:DrawScanBanner()
    ctx.ok(not v.scanFill and not v.scanBannerText:IsVisible())
    local p = v.scanBanner.progress
    ctx.ok(p.frame:IsVisible())
    ns.db.settings.scanRemind = false
    v:DrawScanBanner()
    ctx.ok(not p.frame:IsShown())
    ctx.eq(frame.starts,1)
end)

ct.test("compact full scan standalone needs no interaction, respects settings and unknown age", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns = ctx.ns
    H.market(ctx, {})
    ns.Window.Show(true)
    local v = ns.View.report
    for _, page in ipairs({ "sell", "buy", "vendor", "fin", "today" }) do
        v:SetPage(page)
        ctx.eq(v.page, page, "available page")
        ctx.ok(v.scanBanner:IsVisible(), "passive reminder without a prior AH visit")
        ctx.eq(v.scanBannerBtn:IsShown(), false, "no scan action")
    end
    ns.db.scan = { time = ns.Core.Now() - 7200 }
    v:Redraw()
    ctx.eq(v.scanBanner:IsShown(), false, "fresh")
    local height = v.today:GetHeight()
    ns.db.settings.remindHours = 1
    v:Redraw()
    ctx.eq(v.today:GetHeight(), height - v.scanBanner:GetHeight() - 6, "custom threshold reserves a banner and its gap")
    ns.db.settings.scanRemind = false
    v:Redraw()
    ctx.eq(v.today:GetHeight(), height, "disabled")
end)

ct.test("compact full scan handles cooldown, failure and missing scan controls", function(ctx)
    local ns, v, frame = setup(ctx)
    local old = ns.db.scan.time
    frame.ready = false
    H.click(ctx,v.scanBannerBtn)
    ctx.eq(frame.starts, 0, "cooldown")
    ctx.ok(v.scanBannerText:GetText():find("busy"), "retry guidance")
    frame.ready = true
    H.click(ctx,v.scanBannerBtn)
    frame:send("failed")
    ctx.advance(0.2)
    ctx.ok(not v.scanBanner.progress.frame:IsShown() and v.scanBannerText:IsVisible())
    ctx.ok(v.scanBannerText:GetText():find("failed"), "failure guidance")
    ctx.ok(v.scanBannerBtn:IsVisible(), "retry")
    Auctionator.State = nil
    H.click(ctx,v.scanBannerBtn)
    ctx.eq(v.scanBannerText:GetText(), "Run Full Scan in Auctionator.", "manual fallback")
    ctx.eq(ns.db.scan.time, old, "no false stamp")
end)

ct.test("compact full scan reminder works independently of sell controls", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns = ctx.ns
    H.market(ctx, {})
    ns.db.settings.sellBar = false
    ns.db.scan = { time = ns.Core.Now() - 5 * 3600 }
    H.ahWindow(ctx)
    ctx.fire("AUCTION_HOUSE_SHOW")
    H.settle(ctx, ns)
    local b = ns.SellBar
    ctx.ok(b.scan:IsVisible() and b.notice:IsVisible(), "overdue on entry")
    ctx.eq(b.sell:IsVisible(), false, "sell controls hidden")
    ns.Slash.Run("set remindhours 8")
    ctx.eq(b.frame:IsShown(), false, "fresh at eight hours")
    ns.Slash.Run("set remindhours 4")
    ctx.ok(b.dismiss:IsVisible(), "due again")
    b.dismiss:Click()
    ctx.eq(b.frame:IsShown(), false, "dismissed")
    ctx.fire("AUCTION_HOUSE_CLOSED")
    ctx.fire("AUCTION_HOUSE_SHOW")
    H.settle(ctx, ns)
    ctx.ok(b.scan:IsVisible(), "new visit")
    ns.AHTab.Open()
    ctx.eq(b.frame:IsShown(), false, "no duplicate on report tab")
end)
