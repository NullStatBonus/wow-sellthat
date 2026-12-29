-- The default Finance page. Full history stays available from the balance drawer.
local _, ns = ...
local A, L, W, B = ns.Adapter, ns.L, ns.Widgets, ns.Libraries
local F = {}
ns.FinanceOverview = F
local groups = {
    {id="vendor",title=L["Vendors"],color={.42,.86,.75}},
    {id="ah",title=L["Auction House"],color={.74,.67,1}},
}
local sources = {{id="both",title=L["Both"],color={1,.83,.5}},groups[1],groups[2]}
F.sources=sources
-- The shared chevron marks a row that opens a page. An older active LTT gets the game's arrow in the text.
local function link(title)
    if B.Glyphs() then return title end
    return title.." |TInterface\\Buttons\\UI-SpellbookIcon-NextPage-Up:16:16|t"
end
local titles = { daily=L["Daily values"], flow=L["Cash flow"], flips=L["Flip results"], balance=L["On hand"] }
local money, signed = ns.Format.Coins, ns.Rows.SignedExact
local function visible(v,k) return v.channel=="both" or v.channel==k end
local function net(r) return (r.received>0 or r.paid>0) and L["Net %s"]:format(signed(r.net)) or L["No activity"] end
local function place(control,parent,x,y,w)
    W.Rect(control.frame,parent,x,y)
    return assert(control.Refresh(w))
end

local function movement(id,name,r)
    return {id=id,name=name,income=money(r.received),cost=money(r.paid),net=signed(r.net)}
end

local function details(t,body,width,key,drawer)
    local v,data,rows = t.view,t.data,{}
    t.first.title=key=="daily" and L["Date"] or L["Source"]
    local tableView, total = t.cash
    local day = type(key)=="number" and key or nil
    if key=="daily" then
        for i=#data.flow.days,1,-1 do
            local r=data.flow.days[i]
            rows[#rows+1]=movement(r.day,ns.View.DateText(r.day),r[v.channel])
        end
        total=movement("total",L["Total"],data.flow[v.channel])
    elseif key=="flips" then
        tableView=t.flips
        for _,p in ipairs(data.postings.done) do
            if visible(v,p.route=="vendor" and "vendor" or "ah") then
                local name=p.itemName or L["Item %d"]:format(p.itemID or 0)
                rows[#rows+1]={id=p.id,name=name,date=ns.View.DateText(p.day),
                    expected=signed(p.projected),actual=signed(p.realized),tip=name}
            end
        end
    elseif key=="balance" then
        tableView=t.balances
        local last=data.balances[#data.balances]
        if last then
            for _,c in ipairs(last.chars) do
                local char=ns.db.money.chars[c.key]
                rows[#rows+1]={id=c.key,name=char.name or c.key,date=ns.View.DateText(c.day),amount=money(c.value)}
            end
            total={name=L["Total"],amount=money(last.value)}
        end
    else
        local sources=day and ns.Finance.Sources(ns.db.money,t.keys,day,day) or data.sources
        for _,r in ipairs(sources.rows) do
            local group=ns.Finance.Channel(r.source)
            if group and visible(v,group) and (r.received>0 or r.paid>0) then
                rows[#rows+1]=movement(r.source,ns.Rows.SourceName(r.source),r)
            end
        end
        local summary=day and t.days[day] or data.flow
        if summary then total=movement("total",L["Total"],summary[v.channel]) end
    end
    for _,grid in ipairs({t.cash,t.flips,t.balances}) do grid.frame:SetShown(grid==tableView) end
    local available=drawer.scroll:GetHeight()
    local more=key=="balance" or key=="flips" or day~=nil
    t.more.frame:SetShown(more)
    local footer=0
    if more then
        t.moreOptions.title=link(day and titles.daily or L["All gold sources"])
        footer=6+t.more.Refresh(width)
    end
    -- Keep the column headings and total fixed. On exceptionally short
    -- screens let the drawer scroll the entire table instead of nesting bars.
    local full=math.max(108,28*(#rows+1+(total and 1 or 0)))
    local h=available-footer<108 and full or math.min(available-footer,full)
    W.Rect(tableView.frame,body,0,0)
    local offset
    if t.previous~=key then offset=key=="daily" and t.dailyOffset or 0 end
    assert(tableView.Render(rows,width,h,total,offset))
    t.previous=key
    if more then W.Rect(t.more.frame,body,0,h+6) end
    return h+footer
end

-- Both Finance surfaces share the exact same daily observations and channel IDs.
function F.Charts(t,root,body,open,all)
    local v=t.view
    t.cards={}
    for _,g in ipairs(all and sources or groups) do
        t.cards[g.id]=assert(B.Widget("NewSummaryCard","Render",root,{id=g.id,title=g.title,color=g.color,
            selected=function() return v.channel end,select=function(key) v:SelectChannel(key or "both") end}))
    end
    t.chart=assert(B.Widget("NewChart","Render Clear",body,{kind="bars",series=groups,
        visible=function(id) return visible(v,id) end,
        selected=function() return v.selDay end,
        inspectGap=function(day) open(day) end,
        legend=true,tick=ns.View.DateText,amount=signed,empty=L["No activity"],
        gapTip=function(day) return ns.View.GapTip({from=day,to=day})[1] end,
        tip=function(day,row)
            local lines={ns.View.DateText(day)}
            for _,g in ipairs(groups) do
                if visible(v,g.id) then lines[#lines+1]=g.title.."  "..signed(row.values[g.id]) end
            end
            lines[#lines+1]=net(row.flow[v.channel])
            return table.concat(lines,"\n")
        end,select=open}))
end

function F.RenderCard(card,width,total,detail,rows,opacity)
    W.Opacity(card)
    return assert(card.Render(width,net(total),detail,rows,opacity))
end

local function construct(t)
    local v,root = t.view,t.overview
    local function make(name,methods,parent,opts)
        return assert(B.Widget(name,methods,parent,opts),name)
    end
    local function control(parent,opts)
        return make("NewControl","Refresh Clear Focus",parent,opts)
    end
    t.area=make("NewScrollArea","Refresh",root)
    local body=t.area.body
    local function open(key)
        local title=titles[key] or ns.View.DateText(key)
        local launcher=t[key=="flips" and "flipsLink" or key] or t.daily
        if t.previous=="daily" then t.dailyOffset=t.cash.scroll:GetVerticalScroll() end
        t.drawer.Close()
        local function restore()
            root:Show()
            launcher.Focus()
        end
        local ran,ok,why=pcall(t.drawer.Open,key,title,restore)
        if ran and ok then
            if type(key)=="number" then v.selDay=key end
            root:Hide()
            return
        end
        restore()
        ns.Log.Failure("ui",ran and why or ok)
    end
    t.open=open
    local function menu(key,list,default)
        local opts={kind="dropdown",get=function() return v[key] or default end,
            set=function(id) v[key]=id; v.selDay,t.dailyOffset=nil,nil; v:Redraw() end}
        local function sync()
            opts.choices={}
            for _,c in ipairs(list(v)) do opts.choices[#opts.choices+1]={id=c[1],title=c[2]} end
        end
        sync()
        local c=control(root,opts)
        c.sync=sync
        return c
    end
    t.scope=menu("scope",v.ScopeChoices,"char")
    t.period=menu("range",v.RangeChoices,"d7")
    t.net=W.Text(body,"GameFontNormalLarge")
    t.received=W.Text(body,"GameFontHighlight","RIGHT")
    t.paid=W.Text(body,"GameFontHighlight","RIGHT")
    t.caption=W.Text(body,"GameFontNormal")
    t.caption:SetText(L["Daily net gold"])
    F.Charts(t,body,body,open,true)
    t.chevrons={}
    for key,title in pairs(titles) do
        t[key=="flips" and "flipsLink" or key]=control(body,{kind="row",title=link(title),tip=title,run=function() open(key) end})
        t.chevrons[key]=W.Chevron(t[key=="flips" and "flipsLink" or key])
    end
    -- The detail page occupies the same content rectangle as the overview.
    t.drawer=make("NewDrawer","Open Close Refresh",t.frame,{back=L["Back"],
        closed=function() root:Show(); t.previous=nil end,
        render=function(...) return details(t,...) end})
    local panel=t.drawer.body
    local function grid(cols,empty,selectRow,selected)
        return make("NewDataTable","Render",panel,{alternating=true,columns=cols,empty=empty,select=selectRow,selected=selected})
    end
    t.first={id="name",title=L["Source"],weight=1.45}
    t.cash=grid({t.first,{id="income",title=L["Received"],numeric=true},
        {id="cost",title=L["Paid"],numeric=true},{id="net",title=L["Net"],numeric=true}},
        L["No activity"],function(id) if type(id)=="number" then open(id) end end,function() return v.selDay end)
    t.flips=grid({{id="name",title=L["Item"],weight=1.6},{id="date",title=L["Date"]},
        {id="expected",title=L["Projected"],numeric=true},{id="actual",title=L["Realized"],numeric=true}},
        L["No flips finished in this period."],function(id) v.selPost=id; v:FullHistory(true) end,function() return v.selPost end)
    t.balances=grid({{id="name",title=L["Character"]},{id="date",title=L["Date"]},
        {id="amount",title=L["On hand"],numeric=true}},L["No gold records in this range."])
    t.moreOptions={kind="row",title=link(L["All gold sources"]),run=function()
        if type(t.previous)=="number" then open("daily") else v:FullHistory(true) end
    end}
    t.more=control(panel,t.moreOptions)
    t.chevrons.more=W.Chevron(t.more)
end

function F.New(v)
    if not B or not B.Widget then return end
    local t={view=v,frame=A.CreateFrame("Frame",nil,v.fin)}
    t.frame:Hide()
    t.overview=A.CreateFrame("Frame",nil,t.frame)
    t.overview:SetAllPoints(t.frame)
    local ok,why=pcall(construct,t)
    if not ok then t.frame:Hide(); v.financeFallback=why; return end
    return t
end

function F.Series(data)
    if data.chart then return end
    local days,chart={},{}
    for _,r in ipairs(data.flow.days) do days[r.day]=r end
    -- Bound long histories by recording one empty bucket for gaps over 90 days.
    local function gap(first,last)
        if last-first>90 then last=first end
        for day=first,last do chart[#chart+1]={id=day,time=day,values={}} end
    end
    local previous=data.from-1
    for _,r in ipairs(data.flow.days) do
        gap(previous+1,r.day-1)
        chart[#chart+1]={id=r.day,time=r.day,flow=r,joined=not r.gap,values={both=r.both.net,vendor=r.vendor.net,ah=r.ah.net}}
        previous=r.day
    end
    gap(previous+1,data.to)
    data.chart,data.byDay,data.sparks=chart,days,{}
    for _,g in ipairs(sources) do
        data.sparks[g.id]=B.Call("SampleSeries",chart,g.id,30) or chart
    end
end

function F.Draw(t,data,keys)
    local v,root=t.view,t.overview
    local w,h=v.contentWidth-16,math.max(100,v.bodyHeight-40)
    W.Rect(t.frame,v.fin,8,32,w,h)
    t.scope.sync()
    local period=math.min(156,math.floor((w-6)/2))
    local scope=math.min(176,w-period-6)
    local top=math.max(place(t.scope,root,0,0,scope),place(t.period,root,scope+6,0,period))+4
    local body,width=t.area.body,w-28
    local total=data.flow[v.channel]
    local opacity=ns.Theme.Alpha("iconAlpha")
    F.Series(data)
    t.data,t.keys,t.days=data,keys,data.byDay
    local stacked=width<372
    local cw=stacked and width or math.floor((width-12)/3)
    local tallest,y=0,0
    for i,g in ipairs(sources) do
        local card=t.cards[g.id]
        W.Rect(card.frame,body,stacked and 0 or (i-1)*(cw+6),y)
        local height=F.RenderCard(card,cw,data.flow[g.id],"",data.sparks[g.id],opacity)
        if stacked then y=y+height+6 else tallest=math.max(tallest,height+6) end
    end
    y=y+tallest
    W.Rect(t.net,body,0,y,width-150,39)
    t.net:SetText(net(total))
    ns.Theme.Set(t.net, total.net<0 and "error" or "heading")
    W.Rect(t.received,body,width-150,y,150,18)
    W.Rect(t.paid,body,width-150,y+19,150,18)
    t.received:SetText(L["Received %s"]:format(money(total.received)))
    t.paid:SetText(L["Paid %s"]:format(money(total.paid)))
    y=y+46
    W.Rect(t.caption,body,0,y,width-164,28)
    y=y+place(t.daily,body,width-160,y,160)+4
    W.Rect(t.chart.frame,body,0,y)
    local chartHeight=math.max(90,math.min(320,h-top-y-112))
    assert(t.chart.Render(data.chart,width,chartHeight,opacity))
    if opacity>0 then y=y+chartHeight+8 end
    for _,row in ipairs({t.flow,t.flipsLink,t.balance}) do y=y+place(row,body,0,y,width)+5 end
    W.Rect(t.area.frame,root,0,top)
    assert(t.area.Refresh(w,math.max(48,h-top),y))
    if t.drawer.frame:IsShown() then t.drawer.Refresh() end
end
