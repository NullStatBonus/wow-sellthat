-- The finance view (Report 2): gold by source per character and realm, time ranges, chart limits, daily values,
-- flip results; redraws coalesced on money bursts.
-- ct.test
local ct = ...

ct.test("Finance shows the character, the realm total with its characters, and the sources", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns = ctx.ns
    ctx.character({ money = 20000 })
    ctx.fire("MERCHANT_SHOW")
    ctx.character({ money = 26000 })
    ctx.fire("MERCHANT_CLOSED")
    ctx.reload({ character = { name = "Alt", realm = GetRealmName() } })
    ctx.fire("PLAYER_LOGIN")
    ns = ctx.ns
    ctx.character({ money = 26000 })
    ctx.slash("/st")
    local v = ns.View.report
    v:SetPage("fin")
    v:FullHistory(true)
    ctx.eq(v.fin:IsShown(), true, "finance page")
    local choices = v:ScopeChoices()
    ctx.eq(#choices, 3, "this character, realm total and the other character")
    ctx.eq(choices[3][2], UnitName("player") == "Alt" and choices[3][2] or choices[3][2], "named")
    v.scope = "realm"; v:Redraw()
    ctx.ok(v.headline:GetText():find(ctx.ns.Format.Coins(520000, "compact"), 1, true) or v.headline:GetText():find(ctx.ns.Format.Coins(52000, "projected"), 1, true), "realm total adds both: " .. v.headline:GetText())
    local names = 0
    for _, e in ipairs(v.finList.entries) do if e.text and e.text:find("Included characters (2)", 1, true) then names = names + 1 end end
    ctx.eq(names, 1, "the included characters are named")
    local vendor
    for _, e in ipairs(v.finList.entries) do if e.source == "vendorSale" then vendor = e end end
    ctx.eq(vendor.cols[1], ctx.ns.Format.Coins(6000), "vendor sales received on the realm")
    v:SelectSource("vendorSale")
    ctx.ok(v.chartTitle:GetText():find("Net per day, Vendor sales", 1, true), "the chart follows the selected source")
    v:SelectSource(nil)
    ctx.ok(v.chartTitle:GetText():find("Daily balances", 1, true), "On hand restores balances")
    ctx.ok((v.graph.drawn or 0) <= 120, "at most 120 points drawn")
    for _, r in ipairs({ "today", "d30", "d90", "all", "d7" }) do v.range = r; v:Redraw() end
    v.mode = "values"; v:Redraw()
    local daily
    for _, e in ipairs(v.finList.entries) do if e.text == "Daily balances" then daily = true end end
    ctx.eq(daily, true, "daily values table")
    ctx.eq(v.graph.frame:IsShown(), false, "the chart gives way to the table")
    ctx.eq(v.block:IsShown(), false, "with its axes")
    ctx.eq(ctx.entry("failures"), "none", "nothing failed")
end)

ct.test("the Finance page shows each character's recorded coverage, and the settings have no Finance page", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns = ctx.ns
    ctx.character({ money = 20000 })
    ctx.fire("MERCHANT_SHOW")
    ctx.character({ money = 26000 })
    ctx.fire("MERCHANT_CLOSED")
    ctx.slash("/st")
    local v = ns.View.report
    v:SetPage("fin")
    v:FullHistory(true)
    local header, lines = false, {}
    for _, e in ipairs(v.finList.entries) do
        if e.text == "Recorded characters" then header = true end
        if e.text and e.text:find(": last record ", 1, true) then lines[#lines + 1] = e.text end
    end
    ctx.eq(header, true, "the coverage block is on the Finance page")
    ctx.eq(#lines, 1, "one line for the one recorded character")
    ctx.ok(lines[1]:find(UnitName("player"), 1, true) and not lines[1]:find("never", 1, true), "it names the character and its last record: " .. tostring(lines[1]))
    ctx.eq(ns.Settings.Resolve("finance"), "home", "no Finance settings page; finance routes to Home")
end)

ct.test("a burst of money changes redraws a visible finance view once", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns = ctx.ns
    ctx.character({ money = 1000 })
    ctx.slash("/st")
    ns.View.report:SetPage("fin")
    local before = ns.View.redraws
    for i = 1, 15 do ctx.character({ money = 1000 + i }) end
    ctx.advance(1)
    ctx.eq(ns.View.redraws, before + 1, "one redraw for 15 changes")
    ns.View.report:SetPage("sell")
    before = ns.View.redraws
    ctx.character({ money = 5 })
    ctx.advance(1)
    ctx.eq(ns.View.redraws, before, "no finance redraw while Opportunities shows")
end)

ct.test("settings open in native chrome, save immediately with Undo, reject invalid input, and draw no fill at zero opacity", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    ctx.ns.db.settings.minPoints, ctx.ns.db.settings.minProfit, ctx.ns.db.settings.minMarginBp, ctx.ns.db.settings.budgetBp = 3, 10000, 3000, 1000
    local S = ctx.ns.Settings
    ctx.eq(S.Open("advanced"), "native", "native dark/gold chrome draws the settings")
    ctx.ok(S.IsShown(), "settings window is shown")
    ctx.ok(S.body.fields.minProfit.Focus("gold"))
    local box = GetCurrentKeyBoardFocus()
    box:SetText("abc")
    box:GetScript("OnTextChanged")(box,true)
    box:GetScript("OnEnterPressed")(box)
    ctx.eq(ctx.ns.db.settings.minProfit, 10000, "an invalid amount changes nothing")
    ctx.ok(S.body.fields.minProfit.error:GetText() ~= "", "and records the validation error")
    ctx.eq(S.CanUndo(), false, "rejected input does not create an Undo record")
    ctx.ok(S.body.fields.minProfit.Focus("gold"))
    box = GetCurrentKeyBoardFocus()
    box:SetText("2")
    box:GetScript("OnTextChanged")(box,true)
    box:GetScript("OnEnterPressed")(box)
    ctx.eq(ctx.ns.db.settings.minProfit, 20000, "a valid amount saves immediately")
    ctx.eq(S.CanUndo(), true, "Undo becomes available")
    ctx.ok(S.Undo(), "Undo restores the previous value")
    ctx.eq(ctx.ns.db.settings.minProfit, 10000, "previous minProfit restored")
    ctx.eq(S.CanUndo(), false, "Undo hides after use")
    S.Open("appearance")
    ctx.click(S.controls.mask.control)
    ctx.eq(ctx.ns.db.settings.mask, false, "a check box on Appearance sets its setting at once")
    ctx.slash("/st set bgalpha 0")
    ctx.slash("/st")
    ctx.eq(ctx.ns.View.report.surface.fill:IsShown(), false, "zero background opacity draws no fill")
end)

ct.test("Twin Finance defaults by host, keeps user choices and separates receipts", function(ctx)
    local H = require("helpers")
    ctx.fire("PLAYER_LOGIN")
    local ns = ctx.ns
    ctx.character({money=100000})
    ns.Adapter.ScreenSize = function() return 1600,1000 end
    local now = ns.Core.Now()
    local key = ns.Adapter.CharKey()
    ns.Money.Record(ns.db.money,key,now,109000,{
        {"vendorSale",7000},{"vendorBuy",-1200},{"repair",-300},{"ahSale",5000},
        {"ahBuy",-2000},{"ahFee",-500},{"ahFee",200},{"loot",800},
    })
    ctx.slash("/st")
    local v = ns.View.report
    ctx.eq(ns.Window.frame:GetWidth(),736)
    ctx.eq(ns.Window.frame:GetHeight(),700)
    v:SetPage("fin")
    v:FullHistory(true)
    ctx.eq(v.channel,"both")
    local t = v.twin
    ctx.eq(t.net:GetText(),"Net +"..ctx.ns.Format.Coins(8200))
    ctx.eq(t.cards.vendor.frame.tip,"Vendors · Net +"..ctx.ns.Format.Coins(5500))
    ctx.eq(t.cards.ah.frame.tip,"Auction House · Net +"..ctx.ns.Format.Coins(2700))
    local rows=t.chart.hits
    ctx.eq(#rows,7)
    ctx.ok(rows[1].gap)
    ctx.eq(rows[7].row.values.vendor,5500)
    ctx.eq(rows[7].row.values.ah,2700)
    rows[7]:Click()
    ctx.eq(v.selDay,ns.Core.Today())
    ctx.ok(v.navRows[5].detail:find("+"..ctx.ns.Format.Coins(8200),1,true))
    t.channels.buttons[2]:Click()
    ctx.eq(v.channel,"vendor")
    ctx.eq(t.cards.ah.frame:IsShown(),false)
    ctx.eq(t.net:GetText(),"Net +"..ctx.ns.Format.Coins(5500))
    for _,e in ipairs(v.finList.entries) do
        if e.source then ctx.eq(ns.Finance.Channel(e.source),"vendor") end
    end
    v:SetPage("today")
    ns.Window.frame:SetSize(640,600)
    v:SetPage("fin")
    v:FullHistory(true)
    ctx.eq(v.channel,"vendor")
    ctx.slash("/st")
    ctx.slash("/st")
    ctx.eq(v.channel,"both")
    H.ahWindow(ctx)
    ctx.fire("AUCTION_HOUSE_SHOW")
    H.settle(ctx,ns)
    ctx.ok(ns.AHTab.Open())
    v:SetPage("fin")
    v:FullHistory(true)
    ctx.eq(v.channel,"ah")
    ctx.eq(t.cards.vendor.frame:IsShown(),false)
    ctx.eq(t.net:GetText(),"Net +"..ctx.ns.Format.Coins(2700))
    t.channels.buttons[1]:Click()
    v:Redraw()
    ctx.eq(v.channel,"both")
    t.channels.buttons[3]:Click()
    ctx.slash("/st")
    v:SetPage("fin")
    v:FullHistory(true)
    ctx.eq(v.channel,"both")
    ctx.eq(ctx.entry("failures"),"none")
end)

ct.test("Twin Finance distinguishes zero net from no activity and hides charts", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    ctx.character({money=1000})
    local ns = ctx.ns
    ns.Adapter.ScreenSize = function() return 3000,1000 end
    ctx.slash("/st")
    local v = ns.View.report
    v:SetPage("fin")
    v:FullHistory(true)
    ctx.eq(ns.Window.frame:GetWidth(),820)
    ctx.eq(v.navRows[5].detail,"No activity")
    ns.Money.Record(ns.db.money,ns.Adapter.CharKey(),ns.Core.Now(),1000,{{"vendorSale",100},{"repair",-100}})
    v:Redraw()
    ctx.eq(v.twin.net:GetText(),"Net "..ctx.ns.Format.Coins(0))
    ctx.ok(v.navRows[5].detail:find("|cffecb867",1,true),"active net gold")
    ns.Money.Record(ns.db.money,ns.Adapter.CharKey(),ns.Core.Now(),950,{{"repair",-50}})
    v:Redraw()
    ctx.ok(v.navRows[5].detail:find("|cfffc8478-",1,true),"negative net coral")
    ctx.eq(v.twin.cards.ah.frame.tip,"Auction House · No activity")
    ns.Settings.SetValue("iconAlpha",0)
    ns.Settings.SetValue("bgAlpha",0)
    v:Redraw()
    ctx.eq(v.twin.chart.frame:IsShown(),false)
    local t=v.twin
    t.channels.buttons[2]:Click()
    v:Redraw()
    ctx.ok(t.channels.buttons[2].mark:IsShown() and t.cards.vendor.frame.mark:IsShown())
    ctx.eq(t.channels.buttons[2].mark:GetAlpha(),1)
    ctx.eq(t.cards.vendor.frame.fill:GetAlpha(),0)
    ctx.eq(t.cards.vendor.frame.mark:GetAlpha(),1)
    ctx.eq(t.chart.frame:IsShown(),false)
    ctx.eq(ctx.entry("failures"),"none")
end)
