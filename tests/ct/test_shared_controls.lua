local ct = ...
local H=require("helpers")

ct.test("shared controls expose one target, independent opacity and no stale click",function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local W,count=ctx.ns.Widgets,0
    local host=W.Button(UIParent,"",82,function() count=count+1 end)
    local c=W.Control(host)
    ctx.eq(c.frame,host)
    local action=c.buttons[1]
    ctx.eq(action.buttonStyle,"steel")
    W.SetText(host,"Sell")
    W.Size(host,112,24)
    ctx.eq(c.GetText(),"Sell")
    ctx.eq(c.frame:GetWidth(),112)
    ctx.eq(c.frame:GetHeight(),24)
    action:Click()
    ctx.eq(count,1)
    ctx.ok(c.Focus())
    local s=ctx.ns.db.settings
    ctx.ns.Settings.SetValue("textAlpha",50)
    for _,bg in ipairs({100,50,0}) do
        ctx.ns.Settings.SetValue("bgAlpha",bg)
        W.ApplyAppearance(.5,1)
        ctx.ok(math.abs(action.fill:GetAlpha()-bg/100)<.01)
        ctx.ok(math.abs(action.title:GetAlpha()-.5)<.01)
        ctx.ok(action.focusRing[1]:IsShown())
        ctx.eq(action.focusRing[1]:GetAlpha(),1)
    end
    W.Disable(host,"Marked to keep")
    ctx.eq(action.reason,"Marked to keep")
    ctx.ok(not action:IsEnabled() and not c.Focus())
    action:Click()
    ctx.eq(count,1)
    W.Disable(host,nil)
    ctx.click(action)
    ctx.eq(count,2)
    host:Hide()
    action:Click()
    ctx.eq(count,2)
end)

ct.test("shared controls use stable quality IDs with one menu and one indicator",function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local selected={}
    local menu=ctx.ns.Widgets.MultiDropdown(UIParent,120,function()
        return {{0,"Junk"},{1,"Common"}}
    end,function(key) return selected[key] end,function(key) selected[key]=not selected[key] end,
    function() selected={} end,function() return "Quality" end,"All")
    local c=ctx.ns.Widgets.Control(menu)
    local trigger=c.buttons[1]
    ctx.ns.Widgets.ApplyAppearance(1,1)
    for _=1,5 do ctx.ns.Widgets.Sync(menu) end
    ctx.eq(trigger.fill:GetAlpha(),ctx.ns.Theme.Alpha("bgAlpha"))
    ctx.eq(trigger.indicator,c.arrow)
    trigger:Click()
    ctx.ok(c.menu.frame:IsVisible())
    trigger:Click()
    ctx.eq(c.menu.frame:IsShown(),false)
    trigger:Click()
    c.menu.buttons[2]:Click()
    ctx.eq(selected[0],true)
    trigger:Click()
    c.menu.buttons[1]:Click()
    ctx.eq(next(selected),nil)
    ctx.eq(trigger.indicator,c.arrow)
end)

ct.test("incomplete shared button stays inert with no second target",function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns=ctx.ns
    local lib=ns.Libraries.Get("LibThatThat-1.0")
    local create,partial,changed=lib.NewControl,nil,false
    lib.NewControl=function(...)
        partial=create(...)
        partial.SetDisabled=nil
        return partial
    end
    ctx.ok(not pcall(ns.Widgets.Button,UIParent,"Sell",82,function() changed=true end))
    ctx.ok(not partial.frame:IsShown())
    partial.buttons[1]:Click()
    ctx.eq(changed,false)
end)

ct.test("shared controls commit money atomically and discard stale drafts", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns = ctx.ns
    local S, s = ns.Settings, ns.db.settings
    s.minProfit, s.minMarginBp, s.budgetBp = 18025,2000,10
    S.Open("advanced","minProfit")
    ctx.ok(S.shared, tostring(S.fallbackReason))
    local row = S.body.fields.minProfit
    ctx.ok(row and not row.reset)
    local function edit(text)
        ctx.ok(row.Focus("silver"))
        local input=GetCurrentKeyBoardFocus()
        input:SetText(text)
        input:GetScript("OnTextChanged")(input,true)
        return row.Commit()
    end
    ctx.ok(edit("42"))
    ctx.eq(s.minProfit,14225)
    ctx.ok(S.Undo())
    ctx.eq(s.minProfit,18025)
    ctx.eq(s.minMarginBp,2000)
    ctx.eq(s.budgetBp,10)
    for _,text in ipairs({"100","","-1","0.5","9007199254740992"}) do
        ctx.ok(not edit(text))
        ctx.eq(s.minProfit,18025)
        ctx.eq(S.CanUndo(),false)
    end
    S.frame:SetSize(940,620)
    S.Open("home")
    ctx.eq(S.page,"home")
    local field=S.body.fields.vendorsEnabled
    local auctions=S.controls.auctionsEnabled.frame
    H.near(ctx,field.frame:GetLeft(),auctions:GetLeft(),.01,"feature switches share one left edge")
    H.near(ctx,field.frame:GetBottom()-auctions:GetTop(),8,.01,"the form sets the gap")
    field.labelButton:Click()
    ctx.eq(s.vendorsEnabled,false)
    field.control:Click()
    ctx.eq(s.vendorsEnabled,true)
    S.Close()
    ctx.eq(S.CanUndo(),false)
    ctx.eq(ctx.entry("failures"),"none")
end)

ct.test("shared controls Finance summary, filters, drawer and exact rows", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns=ctx.ns
    ctx.character({money=100000})
    ns.Money.Record(ns.db.money,ns.Adapter.CharKey(),ns.Core.Now(),109000,{
        {"vendorSale",7000},{"vendorBuy",-1200},{"repair",-300},{"ahSale",5000},
        {"ahBuy",-2000},{"ahFee",-500},{"ahFee",200},{"loot",800},
    })
    ctx.slash("/st")
    local v=ns.View.report
    v:SetPage("fin")
    local t=v.summary
    ctx.ok(t,tostring(v.financeFallback))
    ctx.ok(t.frame:IsVisible())
    local function bar(scroll)
        -- Some fake clients omit the scrollbar supplied by the XML template.
        scroll.ScrollBar=scroll.ScrollBar or ns.Adapter.CreateFrame("Frame",nil,scroll)
        return scroll.ScrollBar
    end
    local outer,inner=bar(t.drawer.scroll),bar(t.cash.scroll)
    local period=t.period.buttons[1]
    ctx.eq(period.indicator,t.period.arrow)
    ctx.ok(period.indicator:IsShown())
    ctx.eq(period.title:GetText(),"Last 7 days")
    period:Click()
    t.period.menu.buttons[3]:Click()
    ctx.eq(period.title:GetText(),"Last 30 days")
    ctx.eq(v.range,"d30")
    ctx.eq(t.flow.buttons[1].title:GetText(),"Cash flow")
    ctx.eq(t.chevrons.flow.name,"chevron-right")
    ctx.ok(t.chevrons.flow.frame:IsVisible())
    t.flow.buttons[1]:Click()
    ctx.eq(outer:IsShown(),false)
    ctx.eq(inner:IsShown(),false)
    t.drawer.back:Click()
    ctx.ok(t.flow.frame:IsKeyboardEnabled())
    t.flow.Blur()
    ctx.eq(v.history:IsShown(),false)
    ctx.ok(v.quickScanButton:IsShown())
    ctx.eq(t.net:GetText(),"Net +"..ctx.ns.Format.Coins(8200))
    t.cards.vendor.frame:Click()
    ctx.eq(v.channel,"vendor")
    ns.Settings.SetValue("bgAlpha", 0)
    v:Redraw()
    ctx.ok(t.cards.vendor.frame.mark:IsShown())
    ctx.eq(t.cards.vendor.frame.mark:GetAlpha(),1)
    ctx.eq(t.cards.vendor.frame.fill:GetAlpha(),0)
    ctx.eq(t.net:GetText(),"Net +"..ctx.ns.Format.Coins(5500))
    t.cards.vendor.frame:Click()
    ctx.eq(v.channel,"both")
    t.cards.ah.frame:Click()
    ctx.eq(t.net:GetText(),"Net +"..ctx.ns.Format.Coins(2700))
    t.cards.both.frame:Click()
    t.daily.buttons[1]:Click()
    ctx.ok(t.drawer.frame:IsVisible())
    ctx.eq(t.overview:IsVisible(),false)
    ctx.eq(t.drawer.frame:GetParent(),t.frame)
    ctx.eq(t.frame:GetWidth(),v.contentWidth-16)
    ctx.ok(v.overview:IsVisible())
    ctx.eq(t.channels,nil)
    ctx.eq(t.cash.totals[4]:GetText(),"+"..ctx.ns.Format.Coins(8200))
    t.cash.buttons[1]:Click()
    ctx.eq(t.previous,ns.Core.Today())
    t.drawer.back:Click()
    ctx.eq(t.drawer.frame:IsShown(),false)
    ctx.ok(t.overview:IsVisible())
    ctx.eq(v.range,"d30")
    t.balance.buttons[1]:Click()
    ctx.ok(t.balances.frame:IsVisible())
    t.more.buttons[1]:Click()
    ctx.ok(v.history:IsVisible())
    H.click(ctx,v.back)
    ctx.ok(t.frame:IsVisible())
    ctx.eq(ctx.entry("failures"),"none")
end)

ct.test("shared controls compact pages preserve settings and log snapshots", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns=ctx.ns
    local S,s=ns.Settings,ns.db.settings
    s.vendorsEnabled,s.bgAlpha,s.extra=false,0,{flag=true}
    S.Open("home")
    S.frame:SetSize(340,300)
    for _,page in ipairs(S.PAGES) do
        S.Open(page.id)
        S.Redraw()
        ctx.ok(S.shared,tostring(S.fallbackReason))
        ctx.eq(S.page,page.id)
    end
    S.Close()
    ctx.eq(s.vendorsEnabled,false)
    ctx.eq(s.bgAlpha,0)
    ctx.eq(s.extra.flag,true)
    local log=ns.LogWindow
    ns.db.log={"[core] login","[profile] switched=Private"}
    log.Open()
    log.query="profile"
    log.Refresh()
    ctx.eq(log.history.edit:GetText(),ns.L["%sDetails hidden."]:format("[profile] "))
    log.Copy("visible")
    ctx.eq(GetCurrentKeyBoardFocus():GetText(),"No shareable events in this filter.")
    ctx.eq(ctx.entry("failures"),"none")
end)

ct.test("shared controls long daily values use one scrollbar and keep totals", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns=ctx.ns
    for day=29,0,-1 do
        ns.Money.Record(ns.db.money,ns.Adapter.CharKey(),ns.Core.Now()-day*86400,100000-day*100,{{"vendorSale",100}})
    end
    ctx.slash("/st")
    local v=ns.View.report
    v.range="d30"
    v:SetPage("fin")
    local t=v.summary
    for _,scroll in ipairs({t.drawer.scroll,t.cash.scroll}) do
        scroll.ScrollBar=scroll.ScrollBar or ns.Adapter.CreateFrame("Frame",nil,scroll)
    end
    t.daily.buttons[1]:Click()
    ctx.eq(t.drawer.scroll.ScrollBar:IsShown(),false)
    ctx.ok(t.cash.scroll.ScrollBar:IsShown())
    ctx.ok(t.cash.totals[4]:IsVisible())
    t.cash.scroll:SetVerticalScroll(56)
    t.drawer.Refresh()
    t.cash.buttons[1]:Click()
    ctx.eq(v.selDay,ns.Core.Today()-2)
    t.more.buttons[1]:Click()
    ctx.eq(t.cash.scroll:GetVerticalScroll(),56)
    ctx.ok(t.cash.buttons[1].mark:IsShown())
    ctx.eq(v.selDay,ns.Core.Today()-2)
    t.drawer.back:Click()
    t.flow.buttons[1]:Click()
    ctx.eq(t.cash.scroll.ScrollBar:IsShown(),false)
    ctx.eq(t.drawer.scroll.ScrollBar:IsShown(),false)
end)

ct.test("shared controls Finance navigation survives detail and resize", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    ctx.slash("/st")
    local v=ctx.ns.View.report
    v:SetPage("fin")
    local t=v.summary
    local host=ctx.ns.Window.frame
    local function resize(w,h)
        host:SetSize(w,h)
        ctx.ns.Window.shared.Refresh()
    end
    resize(420,300)
    ctx.ok(v.pageMenu:IsVisible() and not v.overview:IsVisible())
    ctx.ok(t.cards.both.frame:IsVisible())
    t.cards.vendor.frame:Click()
    t.area.frame:SetVerticalScroll(40)
    local offset=t.area.frame:GetVerticalScroll()
    t.flow.buttons[1]:Click()
    ctx.ok(t.drawer.back:IsVisible() and v.pageMenu:IsVisible())
    ctx.eq(t.cards.vendor.frame:IsVisible(),false)
    t.drawer.back:Click()
    ctx.eq(v.channel,"vendor")
    ctx.eq(t.area.frame:GetVerticalScroll(),offset)
    t.flow.buttons[1]:Click()
    resize(820,700)
    ctx.ok(t.drawer.back:IsVisible() and v.overview:IsVisible())
    ctx.eq(t.frame:GetWidth(),v.contentWidth-16)
    H.page(ctx,v,2)
    ctx.eq(v.page,"sell")
    H.page(ctx,v,5)
    ctx.ok(t.overview:IsVisible())
    ctx.eq(v.channel,"vendor")
    ctx.eq(ctx.entry("failures"),"none")
end)

ct.test("shared controls Finance preserves gaps, exact signs and chart selections",function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns=ctx.ns
    ctx.character({money=100000})
    local today=ns.Core.Today()
    local days=ns.db.money.chars[ns.Adapter.CharKey()].days
    days[today-2]={o=100000,c=99975,u=0,i={ahSale=100},p={repair=125}}
    days[today]={o=99975,c=99975,u=0,i={vendorSale=100},p={repair=100}}
    ctx.slash("/st")
    local v=ns.View.report
    v:SetPage("fin")
    local t=v.summary
    for _,count in ipairs({7,30,90}) do
        v.range="d"..count
        v:Redraw()
        local rows=t.data.chart
        ctx.eq(#rows,count)
        ctx.eq(rows[1].id,today-count+1)
        ctx.eq(rows[count].values.vendor,0)
        ctx.eq(next(rows[count-1].values),nil)
        ctx.eq(rows[count-2].values.vendor,-125)
        ctx.eq(rows[count-2].values.ah,100)
    end
    local chart=t.chart
    local gap,hit=chart.hits[89],chart.hits[88]
    gap:Click()
    ctx.ok(t.drawer.frame:IsVisible())
    ctx.eq(v.selDay,today-1)
    t.drawer.back:Click()
    local observed
    local set=GameTooltip.SetText
    GameTooltip.SetText=function(self,value,...) observed=value; return set(self,value,...) end
    gap:GetScript("OnEnter")(gap)
    ctx.ok(observed:find("No data",1,true))
    hit:GetScript("OnEnter")(hit)
    ctx.ok(observed:find(ns.Rows.SignedExact(-125),1,true))
    ctx.ok(observed:find(ns.Rows.SignedExact(100),1,true))
    t.cards.vendor.frame:Click()
    hit:GetScript("OnEnter")(hit)
    ctx.ok(not observed:find("Auction House",1,true))
    GameTooltip.SetText=set
    ctx.eq(hit.row.values.ah,100)
    hit:Click()
    ctx.eq(t.previous,today-2)
    ctx.eq(t.cash.totals[4]:GetText(),ns.Rows.SignedExact(-125))
    t.drawer.frame:GetScript("OnKeyDown")(t.drawer.frame,"ESCAPE")
    ctx.ok(t.overview:IsVisible())
    ctx.ok(t.daily.frame:IsKeyboardEnabled())
    ctx.eq(v.channel,"vendor")
    ctx.eq(v.range,"d90")
    ctx.eq(ctx.entry("failures"),"none")
end)

ct.test("shared controls Finance restores focus and reopens after a detail render error",function(ctx)
    ctx.fire("PLAYER_LOGIN")
    ctx.slash("/st")
    local v=ctx.ns.View.report
    v:SetPage("fin")
    local t=v.summary
    local render=t.cash.Render
    t.cash.Render=function() return nil,"fixture" end
    t.flow.buttons[1]:Click()
    ctx.ok(t.overview:IsVisible() and not t.drawer.frame:IsShown())
    ctx.ok(t.flow.frame:IsKeyboardEnabled())
    ctx.ok(ctx.ns.Log.failures.ui:find("fixture",1,true))
    t.cash.Render=render
    t.flow.buttons[1]:Click()
    ctx.ok(t.drawer.frame:IsVisible())
    t.drawer.back:Click()
    ctx.ok(t.flow.frame:IsKeyboardEnabled())
end)

ct.test("shared controls use chart guides, preserve unjoined points and keep sparks passive",function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns=ctx.ns
    local parent=ns.Widgets.Button(UIParent,"Open",96,function() end)
    local spark=ns.Widgets.Chart.New(parent,64,18,"spark")
    local line=ns.Widgets.Chart.New(UIParent,260,100,"line")
    local count=0
    local function select(dot) count=count+dot.day end
    local function tip(dot) return {ns.Format.Coins(dot.value)} end
    spark:SetTips(tip,select)
    line:SetTips(tip,select)
    local color={r=.42,g=.86,b=.75}
    for _,points in ipairs({{},{{day=1,value=10}},{{day=1,value=10},{day=2,value=10}},
        {{day=1,value=10},{day=2,value=10,joined=false},{day=4,value=15}}}) do
        local layout=ns.Plot.Layout(points,260,100,false,{trend=20,zoneCopper=5,zoneKind="buy"})
        spark:Draw(layout,color,1)
        line:Draw(layout,color,1)
        ctx.eq(#spark.shared.hits,0)
        ctx.eq(spark.shared.frame:IsMouseEnabled(),false)
    end
    local hits=line.shared.hits
    ctx.eq(hits[2].row.joined,false)
    ctx.eq(hits[3].gap,true)
    ctx.eq(hits[4].row.joined,false)
    ctx.ok(line.shared.marks[1]:IsShown() and line.shared.marks[3]:IsShown())
    hits[4]:Click()
    ctx.eq(count,4)
    line:Draw(line.layout,color,0)
    ctx.eq(hits[4]:IsShown(),false)
    ctx.eq(line.shared.marks[1]:IsShown(),false)
    ctx.eq(ctx.entry("failures"),"none")
end)

ct.test("shared controls keep keyed anchors and clamp a shorter list",function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local list=ctx.ns.Widgets.List.New(UIParent,function() end,function() end)
    list:Place(0,0,240,80)
    list:SetEntries({{h=24},{h=40},{h=40}})
    list:ScrollToPixel(24)
    ctx.eq(list:CurrentPixel(),24)
    ctx.eq(list.shared.Anchor(),"#2")
    list:SetEntries({{h=40}})
    ctx.eq(list:CurrentPixel(),0)
    ctx.eq(list.shared.scroll:GetVerticalScrollRange(),0)
end)

ct.test("shared controls Ignored items tracker releases keys to chat and movement",function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local S,C=ctx.ns.Settings,ctx.ns.Core
    C.Ignore(4306,"Silk Cloth")
    S.Open("ignored")
    local tracker=S.controls.tracker
    local function idle()
        ctx.eq(tracker.frame:GetScript("OnKeyDown"),nil)
        ctx.ok(not tracker.frame:IsKeyboardEnabled())
    end
    local function focus()
        ctx.ok(tracker.Focus(1))
        ctx.ok(tracker.frame:IsKeyboardEnabled())
    end
    idle()
    local chat=ChatFrame1EditBox
    chat:Show()
    ctx.type(chat,"wasd")
    ctx.ok(chat:HasFocus() and not tracker.Focus(1))
    idle()
    chat:ClearFocus()
    focus()
    for _,letter in ipairs({"W","A","S","D"}) do
        ctx.key(tracker.frame,letter)
        ctx.ok(tracker.frame:GetPropagateKeyboardInput())
    end
    chat:Show() -- Blizzard's code hides the box when it loses focus
    ctx.type(chat,"!")
    ctx.key(tracker.frame,"ENTER")
    ctx.ok(chat:HasFocus())
    ctx.eq(chat:GetText(),"wasd!")
    ctx.eq(tracker.selected,nil)
    idle()
    chat:ClearFocus()
    chat:Hide()
    focus()
    ctx.key(tracker.frame,"ESCAPE")
    idle()
    ctx.ok(S.IsShown())
    focus()
    S.Redraw()
    idle()
    focus()
    S.Close()
    idle()
    S.Open("ignored")
    tracker=S.controls.tracker
    idle()
    focus()
    ctx.combat(true)
    ctx.fire("PLAYER_REGEN_DISABLED")
    idle()
    ctx.ok(not tracker.Focus(1))
    ctx.combat(false)
    ctx.fire("PLAYER_REGEN_ENABLED")
    focus()
    ctx.key(tracker.frame,"ENTER")
    idle()
    ctx.eq(tracker.selected,"4306")
    ctx.ok(C.IsIgnored(4306),"selecting a row must not restore the item")
    ctx.eq(#ctx.sent(),0)
end)
