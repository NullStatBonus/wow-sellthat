local ct = ...

-- Provider links lead directly to a single live status and its controls.
local function integrations(ctx)
    local ns, S = ctx.ns, ctx.ns.Settings
    ctx.ok(S.Open("integrations"))
    ctx.eq(S.page,"integrations/auctionator")
    return function(key, state, expected)
        ctx.ok(S.Open("integrations/"..key))
        local status = S.controls.providerStatus
        ctx.ok(status and status.frame:IsVisible(),key.." page status")
        ctx.eq(status.message:GetText(),"Status · "..state)
        ctx.eq(S.controls.statusDetail.text:GetText(),expected)
        ctx.eq(ns.Log.failures.settings, nil)
    end
end

ct.test("settings audit strategies extend a short window only on approval and Undo restores the batch", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local S, s = ctx.ns.Settings, ctx.ns.db.settings
    ctx.ok(S.Open("home"))
    ctx.ok(S.SetText("windowDays","3"))
    for i, days in ipairs({3,5,7}) do
        S.SetMode("fixed")
        local budget = s.budgetCopper
        S.controls.deck.buttons[i]:Click()
        if days > 3 then
            ctx.eq(s.minPoints,3)
            ctx.eq(s.budgetCopper,budget)
            ctx.ok(S.confirmation.frame:IsVisible())
            S.confirmation.cancel:Click()
            ctx.eq(s.windowDays,3)
            ctx.eq(s.budgetCopper,budget)
            S.controls.deck.buttons[i]:Click()
            S.confirmation.confirm:Click()
        end
        ctx.eq(s.windowDays,days)
        ctx.eq(s.minPoints,days)
        ctx.eq(s.budgetCopper,nil)
        ctx.ok(S.Undo())
        ctx.eq(s.windowDays,3)
        ctx.eq(s.minPoints,3)
        ctx.eq(s.minProfit,1000)
        ctx.eq(s.minMarginBp,1000)
        ctx.eq(s.budgetBp,500)
        ctx.eq(s.budgetCopper,budget)
    end
end)

ct.test("settings audit manual, direct, slash and saved profile days stay possible", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns, S = ctx.ns, ctx.ns.Settings
    local s = ns.db.settings
    ctx.slash("/st set window 3")
    ctx.eq(s.windowDays,3)
    ctx.slash("/st set minpoints 7")
    ctx.eq(s.minPoints,3)
    ctx.slash("/st set window 1")
    ctx.eq(s.windowDays,3)
    ctx.ok(not S.SetValue("minPoints",7))
    ctx.ok(not S.SetText("windowDays","1"))
    ctx.ok(S.SetText("windowDays","10"))
    ctx.slash("/st set minpoints 7")
    ctx.ok(not S.Undo(),"restoring the old three-day window would invalidate the slash edit")
    s.windowDays = 3 -- simulate a profile saved by a previous release
    ctx.reload()
    ctx.fire("PLAYER_LOGIN")
    ctx.eq(ctx.ns.db.settings.windowDays,7)
    ctx.eq(ctx.ns.db.settings.minPoints,7)
end)

ct.test("settings audit outside history reports stale age and refresh advice", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns = ctx.ns
    local check = integrations(ctx)
    local now, age = ns.Core.Now(), 48*3600
    local feed = {items={[4306]={}}, generatedAt=now-age}
    ns.OutsideData.Attach(feed)
    ns.Integrations.Start()
    check("outside","Stale", (ns.OutsideData.CompanionCovers()
        and "Outside price data is old (%s). Run SellThat Companion and /reload to refresh."
        or "Outside price data is old (%s). The SellThat Companion cannot refresh Classic Era data."):format(ns.Format.Since(age)))
    feed.generatedAt = now
    check("outside","Available", ("Loaded 1 item for %s."):format(ns.OutsideData.MarketLabel() or "unknown"))
    ns.Settings.SetValue("outsideData",false)
    check("outside","Turned off","Outside price data is off.")
    ns.OutsideData.Attach(nil)
    ns.Settings.SetValue("outsideData",true)
    check("outside","Not installed",ns.OutsideData.CompanionCovers()
        and "Run SellThat Companion and /reload to load outside price history."
        or "The SellThat Companion has no price data for Classic Era.")
end)

ct.test("settings audit KeepThat page predicts each kind of sale hold", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns = ctx.ns
    local check, K = integrations(ctx), ns.KeepThat
    ns.Adapter.IsAddOnLoaded = function() return false end
    check("keepthat","Not installed","Neither merchant sales nor auctions use KeepThat checks.")
    ctx.eq(K.MerchantLock(4306),nil)
    ctx.eq(K.AuctionLock(4306),nil)
    ns.Adapter.IsAddOnLoaded = function(name) return name == "KeepThat" end
    KeepThat_ShouldKeep = function(id) return id==4306 end
    ns.Integrations.Start()
    check("keepthat","Available","Merchant sales and auctions require clearance from KeepThat.")
    ctx.eq(K.MerchantLock(4306),"keep")
    ctx.eq(K.AuctionLock(4306),"keep")
    ctx.eq(K.MerchantLock(2589),nil)
    ctx.eq(K.AuctionLock(2589),nil)
    ns.Settings.SetValue("keepThat",false)
    check("keepthat","Turned off","Merchant sales are on hold while KeepThat is loaded. Auctions skip KeepThat checks.")
    ctx.eq(K.MerchantLock(4306),"offline")
    ctx.eq(K.AuctionLock(4306),nil)
    ns.Settings.SetValue("keepThat",true)
    KeepThat_ShouldKeep = nil
    check("keepthat","Unavailable","Merchant sales and auctions are on hold until KeepThat can check items.")
    KeepThat_ShouldKeep = function() error("provider offline") end
    ctx.eq(K.MerchantLock(4306),"offline")
    ctx.eq(K.AuctionLock(4306),"offline")
    check("keepthat","Failed","Merchant sales and auctions are on hold until KeepThat can check items.")
end)

ct.test("settings audit CheckThat failure and opt-out never promise active diagnostics", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns = ctx.ns
    local check = integrations(ctx)
    check("checkthat","Available","Diagnostic reporting is active.")
    local report = CheckThat.Report
    CheckThat.Report = nil
    check("checkthat","Unavailable","Diagnostic reporting is unavailable.")
    CheckThat.Report = report
    ns.Integrations.Fail("checkthat","offline")
    check("checkthat","Failed","Diagnostic reporting is unavailable.")
    ns.Settings.SetValue("checkThat",false)
    check("checkthat","Turned off","CheckThat is off. Diagnostic reporting is paused.")
end)

ct.test("settings audit lists only integrations that SellThat can read", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns, S = ctx.ns, ctx.ns.Settings
    local supported = {auctionator=true, keepthat=true, checkthat=true, outside=true}
    local valid, seen = {}, 0
    for _, page in ipairs(S.PAGES) do
        valid[page.id] = true
        local child = page.id:match("^integrations/(.+)$")
        if child or page.intKey then
            seen = seen + 1
            ctx.ok(supported[child], page.id.." has no provider")
            ctx.eq(page.intKey, child)
            ctx.ok(ns.Integrations.entries[child], page.id.." is not registered")
        end
    end
    ctx.eq(seen, 4)
    for alias, target in pairs(S.ALIAS) do
        ctx.ok(valid[target], alias.." leads to a missing page")
        local child = target:match("^integrations/(.+)$")
        ctx.ok(not child or supported[child], alias.." leads to a page without a provider")
    end
    -- A page that does not exist changes nothing and names the pages.
    for _, name in ipairs({"removedprovider", "integrations removedprovider"}) do
        S.Open("about")
        ctx.slash("/st settings "..name)
        ctx.eq(S.page, "about")
        ctx.ok(ctx.said()[#ctx.said()]:find("Unknown page. Pages: home, vendors", 1, true))
        ctx.eq(ns.Log.failures.settings, nil)
    end
end)

ct.test("settings audit restore all confirms the current account list once", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns, S = ctx.ns, ctx.ns.Settings
    local C = ns.Core
    C.Ignore(4306,"Silk Cloth")
    C.Ignore(2589,"Linen Cloth")
    ctx.ok(S.Open("ignored"))
    local function restore() S.controls.ignoredClear.buttons[1]:Click() end
    restore()
    ctx.eq(#C.IgnoredList(),2)
    ctx.ok(S.confirmation.frame:IsVisible())
    ctx.ok(S.confirmation.status.message:GetText():find("Ignored items (2)",1,true))
    S.confirmation.cancel:Click()
    ctx.ok(C.IsIgnored(4306) and C.IsIgnored(2589))
    restore()
    C.Unignore(2589)
    C.Ignore(12360,"Arcanite Bar")
    S.confirmation.confirm:Click()
    ctx.ok(C.IsIgnored(4306) and C.IsIgnored(12360),"changed set must not be restored")
    S.confirmation.cancel:Click()
    restore()
    S.Open("home")
    ctx.ok(not S.confirmation.frame:IsShown())
    S.Open("ignored")
    restore()
    S.confirmation.confirm:Click()
    ctx.eq(#C.IgnoredList(),0)
    ctx.eq(S.controls.ignoredClear,nil)
    ctx.eq(#ctx.sent(),0)
end)

ct.test("settings audit short Finance filters and junk disclosure stay compact", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    ctx.slash("/st")
    local v=ctx.ns.View.report
    v:SetPage("fin")
    ctx.ok(v.summary.scope.frame:GetWidth()<=176)
    ctx.ok(v.summary.period.frame:GetWidth()<=156)
    local S=ctx.ns.Settings
    S.Open("vendors")
    ctx.ok(S.controls.grayDisclosure.buttons[1]:GetWidth()<=220)
end)

ct.test("settings audit debug recording pauses and resumes without losing events",function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns=ctx.ns
    local S=ns.Settings
    ctx.ok(S.Open("advanced"))
    ctx.ok(S.shared.tabs)
    ctx.click(S.shared.tabs.buttons[3])
    local control=S.controls.debugRecording
    ctx.ok(control and control.options.get())
    control.options.set(false)
    local n=#ns.db.log
    ns.Log.Record("core","login")
    ctx.eq(#ns.db.log,n)
    control.options.set(true)
    ns.Log.Record("core","login")
    ctx.ok(#ns.db.log>0)
    ctx.ok(S.controls.showDebug and S.controls.clearDebug)
end)
