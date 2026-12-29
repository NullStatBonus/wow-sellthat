-- Settings v4 (docs/ux-settings-v4.md, docs/mockups/settings-mockup.html): immediate save, one-step Undo across
-- pages, preset cards, zero item lists, integration enable toggles, and slash routing.
-- ct.test
local ct = ...
local H = require("helpers")

local SILK, LINEN = 4306, 2589

local function world(ctx, opts)
    opts = opts or {}
    local ns = ctx.ns
    ctx.fire("PLAYER_LOGIN")
    ctx.character({ money = opts.money or 100000000, bags = { [0] = { slots = { [1] = { id = SILK, count = 1 }, [2] = { id = LINEN, count = 1 } } } } })
    local st = ns.db.settings
    st.scanMin, st.flipQty, st.house = 1, 3, "faction"
    local au = H.market(ctx, { [SILK] = 40000, [LINEN] = 40000 }, { dbUpdate = true })
    H.history(ctx, { SILK }, 40000, 1)
    H.history(ctx, { LINEN }, 40000, 5)
    au.scanDone(); H.settle(ctx, ns)
    return au
end

ct.test("settings v4: preset cards save immediately and Undo restores all four values and budget mode", function(ctx)
    world(ctx)
    local ns, S = ctx.ns, ctx.ns.Settings
    ctx.eq(S.Open("home"), "native", "opens in native chrome")
    ctx.eq(S.CanUndo(), false, "Undo hidden on fresh open")
    ctx.ok(#S.controls.deck.buttons==3, "three preset cards on Home")
    ctx.ok(S.controls.vendorsEnabled and S.controls.auctionsEnabled, "both feature switches")
    ctx.ok(not S.controls.merchantWindow and not S.controls.sellBar, "no detailed controls on Home")
    S.frame:SetSize(940,620)
    S.Redraw()
    local starter, strict = S.controls.deck.buttons[1], S.controls.deck.buttons[3]
    local _, _, _, _, firstY = starter:GetPoint(1)
    local _, _, _, _, lastY = strict:GetPoint(1)
    ctx.eq(firstY, lastY, "all three cards in one row")
    ctx.ok(-lastY + strict:GetHeight() < S.frame:GetHeight() - 60, "all presets above the fold")
    ctx.ok(S.controls.strategyActions.frame:GetBottom() > S.frame:GetBottom() + 20, "the strategy fits without scrolling")
    ctx.eq(S.pane, nil, "zero item panes in Settings")

    -- Switch to Fixed budget, then apply Strict preset, then Undo restores Fixed budget
    ctx.ok(S.SetMode("fixed"), "switch to fixed budget")
    ctx.ok(ns.db.settings.budgetCopper ~= nil, "fixed budget saved immediately")
    ctx.ok(S.SelectPreset("strict"), "select Strict preset")
    ctx.eq(ns.db.settings.minPoints, 7, "Strict: 7 days")
    ctx.eq(ns.db.settings.minProfit, 10000, "Strict: 1g profit")
    ctx.eq(ns.db.settings.minMarginBp, 3000, "Strict: 30s per 1g")
    ctx.eq(ns.db.settings.budgetBp, 500, "Strict: 5% budget")
    ctx.eq(ns.db.settings.budgetCopper, nil, "Strict clears fixed budget")
    ctx.eq(S.CanUndo(), true, "Undo enabled after preset change")

    -- Navigation preserves Undo
    S.Open("advanced")
    ctx.eq(S.CanUndo(), true, "navigation preserves Undo")
    ctx.ok(S.Undo(), "Undo restores previous settings")
    ctx.ok(ns.db.settings.budgetCopper ~= nil, "Undo restores fixed budget mode")
    ctx.eq(S.CanUndo(), false, "Undo hidden after use")

    -- Closing clears Undo while keeping saved edits
    S.SelectPreset("balanced")
    ctx.eq(S.CanUndo(), true, "Undo ready")
    S.Close()
    ctx.eq(S.CanUndo(), false, "Close clears Undo")
    ctx.eq(ns.db.settings.minPoints, 5, "Close keeps saved Balanced preset")
end)

ct.test("settings v4: validation rejects lookback < minPoints and preserves previous value and Undo", function(ctx)
    world(ctx)
    local ns, S = ctx.ns, ctx.ns.Settings
    S.Open("advanced")
    S.SelectPreset("strict") -- minPoints = 7
    ctx.eq(S.CanUndo(), true, "Undo active")
    local ok = S.Edit("windowDays", "5")
    ctx.eq(ok, false, "lookback shorter than minPoints rejected")
    ctx.eq(ns.db.settings.windowDays, 14, "previous lookback kept")
    ctx.eq(S.CanUndo(), true, "rejected edit preserves existing Undo")
    ctx.ok(S.Edit("windowDays", "10"), "valid lookback accepted")
    ctx.eq(ns.db.settings.windowDays, 10, "lookback saved")
end)

ct.test("settings v4: routes and integration toggles work cleanly", function(ctx)
    world(ctx)
    local ns, S = ctx.ns, ctx.ns.Settings
    ctx.slash("/st settings integrations auctionator")
    ctx.eq(S.shared.surface.icon:GetTexture(), "Interface\\AddOns\\SellThat\\Media\\icon.tga")
    ctx.eq(S.page, "integrations/auctionator", "/st settings integrations auctionator opens child page")
    ctx.ok(S.controls.auctionSettings and not S.controls.scanRemind, "integration links to auction settings")
    S.controls.auctionSettings.buttons[1]:Click()
    ctx.eq(S.page, "auctions")
    ctx.ok(S.controls.sellBar and S.controls.remindHours, "selling and reminder controls")
    ctx.ok(S.controls.autoList ~= nil and S.controls.staging ~= nil and S.controls.ahTab ~= nil and S.controls.scanRemind ~= nil, "all four Auctionator switches present")

    ctx.slash("/st settings vendors")
    for _,title in ipairs({"Junk sales","Merchant review","Sale protection"}) do ctx.ok(H.shows(S.body,title),title) end
    ctx.ok(S.controls.merchantWindow and S.controls.grayDisclosure and not S.controls.greySales)
    S.controls.grayDisclosure.buttons[1]:Click()
    ctx.ok(S.controls.greySales and S.controls.greyAdvantage)
    ctx.ok(S.controls.junkGear and S.controls.junkWhites and S.controls.junkListings and S.controls.junkMargin)
    ctx.eq(S.SetText("junkDays","15"),false,"minimum days must fit inside the window")
    ctx.eq(S.SetText("junkListings","0"),false,"reject zero listings")
    ctx.eq(S.SetText("junkShare","101"),false,"reject invalid percentages")
    ctx.ok(S.SetText("junkShare","80"))
    ctx.eq(ns.db.settings.junkShare,80)
    ctx.ok(S.Undo())
    ctx.eq(ns.db.settings.junkShare,60)
    S.controls.grayDisclosure.buttons[1]:Click()
    ctx.eq(S.controls.greySales, nil)
    S.Open("home", "greyWindow")
    ctx.ok(S.controls.greyWindow, "deep link expands protection")
    ctx.slash("/st settings appearance")
    ctx.ok(not S.controls.minimap and not S.controls.report, "the Theme tab has only the look")
    S.shared.tabs.buttons[2]:Click()
    ctx.ok(S.controls.report, "the report window has its own tab")
    S.Open("appearance", "minimap")
    ctx.eq(S.page, "home", "display check boxes are on Home")
    ctx.ok(S.controls.minimap and S.controls.mask and S.controls.tooltip)
    ctx.slash("/st settings auction house")
    ctx.eq(S.page, "auctions")
    -- Toggling KeepThat off disables KeepThat integration and updates status
    ctx.slash("/st settings integrations keepthat")
    ctx.eq(S.page, "integrations/keepthat", "KeepThat child page opens")
    local keep = S.controls.keepThat.control
    ctx.ok(keep:IsVisible() and not S.controls.checkThat)
    ctx.click(keep)
    ctx.eq(ns.Integrations.Enabled("keepthat"), false, "KeepThat disabled")
    ctx.eq(ns.Integrations.Status("keepthat"), "off", "KeepThat status reads off")

    -- Toggling CheckThat off disables CheckThat integration
    ctx.slash("/st settings integrations checkthat")
    local check = S.controls.checkThat.control
    ctx.ok(check:IsVisible() and not S.controls.keepThat)
    ctx.click(check)
    ctx.eq(ns.Integrations.Enabled("checkthat"), false, "CheckThat disabled")
    ctx.eq(ns.Integrations.Status("checkthat"), "off", "CheckThat status reads off")

    -- Preserved aliases
    local p, f = S.Resolve("sell")
    ctx.eq(p, "advanced", "sell alias -> advanced")
    ctx.eq(f, "minPoints", "sell alias focuses minPoints")
    local p2, f2 = S.Resolve("budget")
    ctx.eq(p2, "advanced", "budget alias -> advanced")
    ctx.eq(f2, "budgetMode", "budget alias focuses budgetMode")
    local p3 = S.Resolve("finance")
    ctx.eq(p3, "home", "finance alias -> home")

    -- Show in report opens the Sell report window
    S.Open("home")
    ctx.ok(H.shows(S.body,"Features") and H.shows(S.body,"Strategy"),"Features and Strategy")
    S.controls.strategyActions.buttons[1]:Click()
    ctx.eq(ns.Window.IsShown(), true, "Show in report opens the standalone window when outside AH")
    ctx.eq(ns.View.Report().page, "sell", "and selects the Sell page")

    -- Dropdown buttons on Advanced show their current label and open/select choices when clicked
    S.Open("advanced")
    ctx.eq(#S.shared.tabs.buttons,3,"Buying rules, Scan options and Debug")
    ctx.ok(not S.controls.house and not S.controls.flipQty)
    ctx.eq(S.controls.checkThat, nil, "CheckThat belongs only in Integrations")
    ctx.eq(S.controls.keepThat, nil, "KeepThat belongs only in Integrations")
    ctx.ok(not check:IsVisible() and not keep:IsVisible(), "previous integration rows are hidden")
    ctx.eq(ns.db.settings.checkThat, false)
    ctx.eq(ns.db.settings.keepThat, false)
    ctx.eq(S.controls.budgetMode.control.title:GetText(), "Share of carried gold")
    S.controls.budgetMode.control:Click()
    S.body.fields.budgetMode.menu.buttons[2]:Click()
    ctx.ok(ns.db.settings.budgetCopper ~= nil, "select fixed mode")
    ctx.eq(S.controls.budgetMode.control.title:GetText(), "Fixed amount")
    S.shared.tabs.buttons[2]:Click()
    ctx.ok(S.controls.flipQty.frame:IsVisible() and not S.controls.budgetMode)
    ctx.eq(S.controls.house.control.title:GetText(), "Faction house (5%)")
    S.controls.house.control:Click()
    S.body.fields.house.menu.buttons[3]:Click()
    ctx.eq(ns.db.settings.house, "neutral")
    local scan = S.controls.flipQty.frame
    S.Open("budget")
    ctx.ok(S.controls.budgetMode and not scan:IsVisible())
    S.Open("advanced","requireSupply")
    ctx.ok(S.controls.requireSupply and not S.controls.minPoints)
    S.shared.tabs.buttons[1]:Click()
    ctx.ok(S.controls.minPoints and not S.controls.requireSupply)
end)

ct.test("Profiles page under Advanced switches profiles, clears Undo, and preserves prices", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns = ctx.ns
    local S = ns.Settings
    ns.db.prices[4306] = "20796:500"
    S.Open("profiles")
    ctx.eq(S.page, "profiles", "profiles opens top-level profiles page")
    S.Open("advanced/profiles")
    ctx.eq(S.page, "profiles", "legacy advanced/profiles alias routes to profiles")
    ctx.eq(ns.Core.ActiveProfile(), "Default", "starts on Default")

    S.SetValue("minProfit", 9000)
    ctx.eq(S.CanUndo(), true, "edit creates an undo entry")

    ctx.eq(ns.Core.SaveAsProfile("TestSnapshot"), "TestSnapshot", "SaveAsProfile snapshots current settings")
    S.ProfileChanged()
    ctx.eq(ns.db.settings.minProfit, 9000, "snapshot preserves current minProfit")

    ctx.eq(ns.Core.SwitchProfile("BankAlt"), "BankAlt", "switches to new profile")
    S.ProfileChanged()
    ctx.eq(S.CanUndo(), false, "switching profile clears Undo so old values never leak")
    ctx.eq(ns.db.settings.minProfit, 1000, "new profile starts with Starter minProfit")
    ctx.eq(ns.db.prices[4306], "20796:500", "price history stays account-wide across profile switch")

    ctx.eq(ns.Core.CopyProfile("Default"), true, "copy from Default works")
    S.ProfileChanged()
    ctx.eq(ns.db.settings.minProfit, 9000, "copied value lands in BankAlt")

    ctx.eq(ns.Core.ResetProfile(), true, "reset restores Starter defaults")
    S.ProfileChanged()
    ctx.eq(ns.db.settings.minProfit, 1000, "reset minProfit matches Starter")
end)

ct.test("settings fails closed then recovers in one compact shell",function(ctx)
    world(ctx)
    local ns,S=ctx.ns,ctx.ns.Settings
    local get=ns.Libraries.Get
    ns.Libraries.Get=function() return nil end
    ctx.eq(S.Open("home"),false)
    ctx.ok(not S.frame and not S.shared)
    ns.Libraries.Get=get
    ctx.ok(S.Open("vendors"))
    ctx.ok(S.controls.grayDisclosure and not S.controls.greySales)
    local shell=S.shared
    S.frame:SetSize(340,340)
    S.Open("auctions")
    ctx.ok(shell.picker.frame:IsVisible() and S.controls.remindHours)
    S.Open("home")
    ctx.ok(S.shared==shell and S.controls.deck.frame:IsVisible() and not S.controls.grayDisclosure)
    for _,width in ipairs({340,940}) do
        S.frame:SetSize(width,520)
        shell.Refresh()
        local report,advanced=unpack(S.controls.strategyActions.buttons)
        if width==940 then ctx.eq(report:GetHeight(),30,"LTT action height") end
        ctx.ok(advanced:GetTop()==report:GetTop() or advanced:GetTop()<report:GetBottom(),"wrap below first action")
        if width==940 then ctx.eq(advanced:GetTop(),report:GetTop(),"actions share a line") end
    end
end)
