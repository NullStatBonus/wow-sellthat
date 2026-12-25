-- Finance compares recorded money movement. The posting ledger below owns profit.
local _, ns = ...
local A, L, W = ns.Adapter, ns.L, ns.Widgets
local Twin = {}
ns.Twin = Twin

local groups = { "vendor", "ah" }
local function money(n) return ns.Format.Coins(n) end
local function active(t) return t.received > 0 or t.paid > 0 end

local function text(parent, font, align)
    local fs = W.Text(parent, font or "GameFontHighlightSmall", align)
    fs:SetWordWrap(false)
    return fs
end

function Twin.New(view, fi, parent)
    local t={view=view,toolbar=fi,parent=parent}
    t.net = text(parent, "GameFontNormalLarge")
    t.received = text(parent, nil, "RIGHT")
    t.paid = text(parent, nil, "RIGHT")
    t.caption = text(parent, "GameFontNormal")
    t.dates = text(parent, nil, "RIGHT")
    local F, B=ns.FinanceOverview,ns.Libraries
    t.channels=assert(B.Widget("NewControl","Refresh Focus SetOpacity",fi,{
        kind="segments",choices=F.sources,minWidth=76,width=300,
        get=function() return view.channel or "both" end,
        set=function(id) view:SelectChannel(id) end}),"finance channels")
    F.Charts(t,parent,parent,function(day) view:SelectDay(day) end)
    return t
end

function Twin.Layout(t, fi, parent, g)
    local w = g.F
    t.width, t.parent = w, parent
    W.Rect(t.channels.frame,fi,8,g.view[2]-28)
    assert(t.channels.Refresh(w))
    W.Rect(t.net, parent, 0, 0, w - 160, 38)
    W.Rect(t.received, parent, w - 160, 1, 160, 17)
    W.Rect(t.paid, parent, w - 160, 18, 160, 17)
    t.height = t.height or 244
    return t.height
end

local function showNet(fs, totals)
    local color = totals.net < 0 and ns.Report.COLORS.loss or totals.net > 0 and ns.Report.COLORS.gain or ns.Report.COLORS.text
    fs:SetTextColor(color.r, color.g, color.b)
    fs:SetText(active(totals) and L["Net %s"]:format(ns.Rows.SignedExact(totals.net)) or L["No activity"])
end

local function drawShared(t,data,group,mode,opacity)
    local F=ns.FinanceOverview
    F.Series(data)
    W.Opacity(t.channels)
    assert(t.channels.Refresh(t.width))
    local both=group=="both"
    local stacked=both and t.width<328
    local width=both and not stacked and math.floor((t.width-8)/2) or t.width
    local top,height=both and 42 or 2,0
    for i,id in ipairs(groups) do
        local card=t.cards[id]
        card.frame:SetShown(both or group==id)
        if both or group==id then
            local total=data.flow[id]
            local detail=table.concat({
                L["Received %s"]:format(money(total.received)), L["Paid %s"]:format(money(total.paid)),
            },"\n")
            W.Rect(card.frame,t.parent,both and not stacked and (i-1)*(width+8) or 0,top+(stacked and height or 0))
            local h=F.RenderCard(card,width,total,detail,data.sparks[id],opacity)
            height=stacked and height+h+6 or math.max(height,h)
        end
    end
    local y=top+height+8
    local show=mode=="chart" and opacity>0 and active(data.flow[group])
    t.chart.frame:SetShown(show)
    t.caption:SetShown(show)
    t.dates:SetShown(show)
    if show then
        W.Rect(t.caption,t.parent,0,y,t.width-166,20)
        t.caption:SetText(L["Daily net gold"])
        W.Rect(t.dates,t.parent,t.width-166,y,166,20)
        t.dates:SetText(L["%s to %s"]:format(ns.View.DateText(data.from),ns.View.DateText(data.to)))
        W.Rect(t.chart.frame,t.parent,0,y+24)
        assert(t.chart.Render(data.chart,t.width,110,opacity))
        y=y+142
    else
        t.chart.Clear()
    end
    local resized=t.height~=y
    t.height=y
    return resized
end

function Twin.Draw(t, data, group, mode)
    local s = ns.Core.Settings()
    local bg, opacity = (s.bgAlpha or 80) / 100, (s.iconAlpha or 100) / 100
    local totals = data.flow[group]
    t.net:SetShown(group == "both")
    t.received:SetShown(group == "both")
    t.paid:SetShown(group == "both")
    showNet(t.net, totals)
    t.received:SetText(L["Received %s"]:format(money(totals.received)))
    t.paid:SetText(L["Paid %s"]:format(money(totals.paid)))
    return drawShared(t,data,group,mode,opacity)
end
