-- The controller owns the sale snapshot. Only the stack list scrolls.
local _, ns = ...
local A, W, F, L, M = ns.Adapter, ns.Widgets, ns.Format, ns.L, ns.Merchant
local U = { rows = {}, tabs = {} }
ns.MerchantUI = U
local WIDTH, VISIBLE, ROW = 532, 5, 32
-- The companion reserves 44 units for its title and 20 around its detail
-- pane. Split the remaining fixed area between our header and footer.
local HEADER, FOOTER = 70, 160
local COLUMNS = HEADER - 18
local sources = {auto=L["Auto"], grey=L["Junk"], profit=L["Profitable"], held=L["Held"], shortcut=L["Shortcut"]}
local reasons = {
    sustained=L["Sustained AH value"],
    demand=L["Verified auction demand"], equipment=L["Gear sales off"], failed=L["Market lookup failed"],
    keep=L["Marked to keep"], offline=L["KeepThat unavailable"], busy=L["Bag slot locked"],
    quest=L["Quest check not ready"], appearance=L["Appearance check not ready"], data=L["Market data not ready"],
    set=L["Equipment set check failed"], tool=L["Tool"], supply=L["Ammo or crafting item"], uncollected=L["Appearance not collected"],
    item=L["Item data not ready"], inset=L["In an equipment set"], rebound=L["Hold for rebound"], stale=L["No current price"],
    market=L["Auction pays as much or more"], nocost=L["No recorded cost"], nogain=L["No gain on cost"],
    next=L["Check next visit"], solo=L["Not junk"],
}
-- One next step for each held reason. Only a warning leaves Sell enabled.
local steps = {
    ignored=L["Restore it in Settings, Ignored items."], kept=L["Select Undo keep to release it."],
    staged=L["Post it, or reopen the merchant in 30 seconds."],
    keep=L["KeepThat protects this item. Review its mark in KeepThat."],
    offline=L["Update KeepThat, then /reload."], keepoff=L["Turn on Enable KeepThat in Settings."],
    busy=L["Wait for the slot to unlock, then reopen the merchant."],
    quest=L["Reopen the merchant to check again."], data=L["Reopen the merchant to check again."],
    item=L["Reopen the merchant to check again."], set=L["Reopen the merchant to check again."],
    appearance=L["Reopen the merchant to check again, or click Sell."],
    failed=L["Try /reload. If this stays, update Auctionator."],
    inset=L["Click Sell only if you no longer need the set."], tool=L["Click Sell only if you no longer need this tool."],
    supply=L["Click Sell only if you no longer need it."],
    uncollected=L["Collect the appearance first, or click Sell."],
    equipment=L["Click Sell, or turn on gear sales in Settings."],
    rebound=L["Wait for a better price, or click Sell."],
    demand=L["Post it on the Auction House, or click Sell."], sustained=L["Post it on the Auction House, or click Sell."],
    stale=L["Run a full scan today, or sync the Companion and /reload."],
    market=L["Post it on the Auction House instead."],
    peak=L["Auctions paid more before. Post it, or click Sell."],
    sparse=L["Scan on more days, or click Sell."],
    nocost=L["If you looted it, click Sell."], nogain=L["Vendor pays no more than you paid. Post it instead."],
    next=L["Reopen the merchant to auto-sell it, or click Sell."],
    solo=L["Click Sell only if you do not need it."],
}
local NO_SOURCE = L["SellThat cannot find Auctionator. Enable Auctionator to scan prices and trade."]
U.steps = steps
local function hasSource()
    return ns.Integrations.Active("auctionator") or ns.Integrations.Active("outside")
end
local function pointsNeeded() return math.max(3, ns.Core.Settings().minPoints) end
local function heldKey(r)
    if r.lock == "keep" then return r.keptBy or "keep" end
    if r.lock == "offline" then return ns.Integrations.Enabled("keepthat") and "offline" or "keepoff" end
    if r.lock == "unknown" then return r.why or "item" end
    if r.lock then return r.lock end
    if r.warning == "set" then return "inset" end
    if r.warning == "cost" then return r.profit and "nogain" or "nocost" end
    return r.warning
end
local function nextStep(r)
    if r and r.hold then return r.hold.text end
    local key = r and heldKey(r)
    if key == "stale" and not hasSource() then return NO_SOURCE end
    if key == "stale" and not ns.OutsideData.CompanionCovers() then return L["Run a full scan today."] end
    return key and steps[key]
end
local function keepStatus()
    if not ns.KeepThat.Detect() then return L["No KeepThat"] end
    if not ns.Integrations.Enabled("keepthat") then return L["KeepThat off"] end
    return ns.KeepThat.CanCheck() and L["KeepThat active"] or reasons.offline
end
local function reason(r)
    if r.hold then return r.hold.short end
    if r.lock == "offline" and not ns.Integrations.Enabled("keepthat") then return L["KeepThat off"] end
    if r.warning == "peak" and not r.lock then
        return L["AH high %s · %s"]:format(F.Coins(r.high, "compact"), F.Age(r.peakAge))
    end
    if r.warning == "sparse" and not r.lock then return L["Price days: %d of %d"]:format(#r.points, pointsNeeded()) end
    local key = heldKey(r)
    if key == "ignored" or key == "kept" or key == "staged" then key = "keep" end
    if key == "keepoff" then key = "offline" end
    return reasons[key] or ""
end
local function lockedReason(v, r)
    if not r or not r.lock then return end
    if r.hold then return r.hold.text end
    if r.lock == "keep" and not (v.kept[r.itemID] or ns.Core.IsIgnored(r.itemID) or ns.Core.IsStaged(r.itemID)) then
        return L["KeepThat protects this item. Review its mark in KeepThat."]
    end
    return reason(r)
end
local T = ns.Theme
local function tint(fs, group)
    if group then T.Set(fs, group) else T.Reset(fs) end
end
local function money(n) return n and F.Coins(n) or "—" end
local function text(parent, x, y, width, font, group)
    local fs = W.Text(parent, font, nil, group)
    W.Rect(fs, parent, x, y, width, 18)
    if fs.SetWordWrap then fs:SetWordWrap(false) end
    return fs
end
local soldColumns = {{146,36},{184,72},{258,105},{365,111}}
local function difference(delta)
    if delta == nil then return "—" end
    local amount = F.Coins(delta,"compact")
    return delta > 0 and L["+%s"]:format(amount) or amount
end
local function column(cell, parent, j, ledger, y)
    local pos = ledger and soldColumns[j]
    W.Rect(cell,parent,pos and pos[1] or 134+(j-1)*67,y,pos and pos[2] or 65,18)
end

local function buildRow(row)
    local hit=row
    local icon = hit:CreateTexture(nil, "ARTWORK")
    W.Rect(icon, hit, 0, 3, 26, 26)
    W.icons[icon] = true
    row.icon = icon
    row.name = text(hit, 32, 7, 99)
    row.values = {}
    for j = 1, 4 do row.values[j] = text(hit, 134 + (j-1)*67, 7, 65, nil, j == 3 and "success" or nil) end
    row.reason = text(hit, 134, 7, 198, "GameFontNormalSmall")
    hit:SetScript("OnEnter", function()
        local r = row.data
        if r then A.ShowItemTooltip(hit, r.itemID, sources[r.source], r.judged and M.JudgedReasons[r.judged]) end
    end)
    hit:SetScript("OnLeave", A.HideTooltip)
    row.sell = W.Button(row,L["Sell"],74,function()
        local v=M.visit
        if v and row.entry.visit==v and not v.job and not v.pending and row.entry.tab==v.tab
            and v.tab~="sold" and not row.data.lock then M.Sell(row.data) end
    end)
    W.Rect(row.sell,row,402,5,74,22)
end

local function inspect(entry)
    local v=M.visit
    if v~=entry.visit or v.job or entry.tab~=v.tab or v.tab=="sold" then return end
    v.pending,v.notice=nil,nil
    if v.detail==entry.data then v.detail=nil else v.detail=entry.data end
    U.Draw(v)
end

local function bindRow(row,entry)
    local v,r=entry.visit,entry.data
    local ledger,held=v.tab=="sold",v.tab=="held"
    row.data=r
    row.icon:SetTexture(ns.View.ItemIcon(r.itemID))
    row.icon:SetAlpha(T.Alpha("iconAlpha"))
    row.name:SetWidth(ledger and 111 or 99)
    row.name:SetText(ledger and r.name or L["%s x%d"]:format(r.name or ns.View.ItemLabel(r.itemID),r.count))
    T.Set(row.name, r.judged and "warning" or r.quality==0 and "muted" or "text")
    row.reason:SetShown(held)
    row.reason:SetText(reason(r))
    local values={money(r.net),money(r.payout),money(r.profit),money(held and r.payout or r.high)}
    if ledger then
        values={tostring(r.count),r.source=="player" and L["Player"] or r.judged and L["Check"] or L["SellThat"],
            F.Coins(r.received,"compact"),difference(r.delta)}
    elseif r.judged then
        values[1]=L["Check"]
    end
    -- A judged stack says so in words and in amber, before and after the sale.
    local mark=r.judged and (ledger and 2 or 1)
    for j,cell in ipairs(row.values) do
        cell:SetShown(not held or j==4)
        cell:SetText(values[j])
        column(cell,row,j,ledger,7)
        tint(cell, mark==j and "warning" or nil)
    end
    row.sell:SetShown(not ledger)
    W.SetText(row.sell,r.lock and L["Locked"] or L["Sell"])
    W.Disable(row.sell,lockedReason(v,r) or v.pending and L["Confirm or cancel Sell All first."] or nil)
end

local function settings()
    ns.Settings.Open("vendors", "merchantWindow")
end

local function tabs(v)
    local g=v.groups
    local titles={grey=L["Junk (%d)"]:format(#g.grey),profit=L["Profitable (%d)"]:format(#g.profit),
        held=L["Held (%d)"]:format(#g.held),sold=L["Sold"]}
    local n=0
    for _,id in ipairs({"grey","profit","held","sold"}) do
        if v.tabs[id] then
            n=n+1
            U.tabs[n]={id=id,title=titles[id],tip=v.tab==id and L["This tab is selected."] or nil}
        end
    end
    for i=n+1,#U.tabs do U.tabs[i]=nil end
    return U.tabs
end

local function mount(panel)
    local f,body=panel.frame,panel.header
    U.body=body
    U.status=text(body,0,0,508)
    U.progress=assert(ns.Libraries.Widget("NewProgress","Render Clear SetOpacity",panel.content),"merchant scan")
    W.Rect(U.progress.frame,panel.content,0,0)
    U.list=W.List.New(panel.content,buildRow,bindRow,inspect,function() return U.selected end)
    U.rows=U.list.rows
    U.scroll=U.list.shared.scroll
    panel.content:HookScript("OnSizeChanged",function(_,width,height)
        if U.panel==panel and U.list and #U.list.entries>0 then
            U.list:Place(0,0,width,height)
            U.list:SetEntries(U.list.entries)
        end
    end)
    U.strip=assert(ns.Libraries.Widget("NewControl","Refresh SetOpacity",body,{
        kind="tabs", tabStyle="underline", width=body:GetWidth(), choices=tabs(M.visit),
        get=function() return M.visit and M.visit.tab end, set=M.Select, scope=function() return M.visit end,
    }),"merchant tabs")
    W.Rect(U.strip.frame,body,0,18)
    text(body, 0, COLUMNS, 136, "GameFontNormalSmall"):SetText(L["Item"])
    U.headers = {}
    for j=1,4 do U.headers[j] = text(body, 134+(j-1)*67, COLUMNS, 65, "GameFontNormalSmall") end
    U.empty=text(panel.content,0,0,476)
    body=panel.detail
    U.footer = body
    U.detail = A.CreateFrame("Frame", nil, body)
    U.info = text(U.detail, 0, 0, 508)
    U.history = text(U.detail, 0, 21, 508)
    U.chart = W.Chart.New(U.detail, 360, 46, "line")
    U.keep = W.Button(U.detail, "", 130, function()
        local v = M.visit
        if not v or not v.detail then return end
        local id = v.detail.itemID
        v.kept[id] = not v.kept[id]
        M.Refresh()
    end)
    U.check = text(body, 0, 0, 508, "GameFontNormalSmall", "warning")
    U.bagNote = A.CreateFrame("Frame", nil, body)
    text(U.bagNote, 0, 0, 508, "GameFontNormalSmall"):SetText(L["Locks apply only to SellThat. Quest items are not listed and never sell."])
    text(U.bagNote, 0, 15, 508):SetText(L["You can still sell held and protected items directly from your bags."])
    U.scope = text(body, 0, 0, 508, "GameFontNormalSmall")
    U.total = text(body, 0, 0, 390, "GameFontNormalSmall")
    U.compare = A.CreateFrame("Frame",nil,body)
    U.compare:EnableMouse(true)
    U.delta = text(U.compare,0,0,141,"GameFontNormalSmall")
    U.compare:SetScript("OnEnter",function(self)
        A.ShowTooltip(self,{L["Vendor proceeds minus estimated auction proceeds after fees."],
            L["Compared %d of %d stacks."]:format(self.priced,self.total)})
    end)
    U.compare:SetScript("OnLeave", A.HideTooltip)
    U.confirmation = ns.Libraries.Widget("NewConfirmation","Open Close Refresh",f,{style=T.Style()})
    U.all = W.Button(body, "", 130, function()
        if not U.confirmation or not U.confirmation.frame:IsShown() then M.Sell() end
    end)
    U.receipt = text(body, 0, 0, 405)
    U.buyback = W.Button(body, L["Buyback"], 98, function()
        if A.MerchantOpen() then A.Method(A.Resolve("MerchantFrameTab2"), "Click") end
    end)
    U.panel,U.frame=panel,f
end

-- LTT gives this window a fixed blue-black fill. Put a panel behind it that follows the theme and the player's color.
local function backdrop(panel)
    local back,surface=ns.Libraries.Call("NewPanel",panel.frame,nil,T.PaintedStyle())
    assert(back and surface,"merchant panel")
    back:SetAllPoints(panel.frame)
    back:SetFrameLevel(math.max(0,panel.frame:GetFrameLevel()-1))
    back:Show()
    U.surface=surface
end

local function build(host)
    U.surface=nil
    local panel = ns.Libraries.Companion(host, {
        title=L["SellThat · Vendor"], style=T.PaintedStyle(), width=WIDTH, height=64+HEADER+FOOTER+VISIBLE*ROW,
        background=0, headerHeight=HEADER, detailHeight=FOOTER, onClose=M.Close,
        settings={title=L["Settings"],run=settings},
        controls=ns.Libraries.Glyphs() and {settings=settings} or nil,
    })
    if not panel then return end
    if not pcall(function() backdrop(panel); mount(panel) end) then
        pcall(panel.Close)
        U.body,U.progress,U.list,U.confirmation=nil,nil,nil,nil
        U.strip,U.tabs,U.rows=nil,{},{}
    end
end

function U.Hide()
    U.tab, U.open, U.failed = nil, nil, nil
    if U.confirmation then U.confirmation.Close() end
    if U.panel then U.panel.Close() end
end

local function drawDetail(v, r, y, s)
    -- Keep the Held note and actions outside the scroll child. Reserve
    -- 98 units for details with or without the note, leaving room for the receipt.
    local held = v.tab == "held"
    local height = held and 24 or 46
    W.Rect(U.detail, U.footer, 0, y, 508, held and 64 or 98)
    W.Rect(U.history, U.detail, 0, held and 18 or 21, 508, 18)
    U.chart:Resize(360, height)
    W.Rect(U.chart.frame, U.detail, 5, held and 37 or 47)
    W.Rect(U.keep, U.detail, 378, held and 39 or 55, 130, 24)
    U.info:SetText(L["Listing %s · AH net %s · Vendor %s · Cost %s · Profit %s"]:format(
        money(r.ask), money(r.net), money(r.payout), money(r.cost), money(r.profit)))
    -- Junk has its own evidence rules, so it shows no required count.
    U.history:SetText(r.junk and L["%s · %d price days · High %s (%s) · Vendor line in gold"]:format(F.Age(r.age), #r.points, money(r.high), F.Age(r.peakAge))
        or L["%s · Price days: %d of %d · High %s (%s) · Vendor line in gold"]:format(F.Age(r.age), #r.points, pointsNeeded(), money(r.high), F.Age(r.peakAge)))
    W.SetText(U.keep,v.kept[r.itemID] and L["Undo keep"] or L["Keep this visit"])
    local pts = {}
    for i, p in ipairs(r.points) do pts[i] = {day=-p.age, value=p.net} end
    U.chart:Draw(ns.Plot.Layout(pts, 360, height, false, {trend=r.payout}), ns.Report.COLORS.series, T.Alpha("iconAlpha"))
end

-- The request owns this exact visit and selection. Dispatch still checks each live slot.
local function confirmBatch(v,summary)
    local dialog,batch=U.confirmation,v.pending
    if not dialog then return end
    if dialog.frame:IsShown() then return true end
    local lines,units,judged={},0,0
    for i,r in ipairs(batch) do
        units=units+r.count
        if r.judged then judged=judged+1 end
        if i<=5 then
            local parts={r.name,L["x%d"]:format(r.count)}
            if r.judged then parts[3]=table.concat({T.Hex("warning"),L["Check"],"|r"}) end
            lines[i]=table.concat(parts,"  ")
        end
    end
    if #batch>5 then lines[#lines+1]="…" end
    -- Judged stacks sort last and can fall below the list, so the count always shows.
    if judged>0 then lines[#lines+1]=table.concat({T.Hex("warning"),M.CheckText(judged),"|r"}) end
    lines[#lines+1]=F.ItemCount(units)
    local function current() return M.visit==v and v.pending==batch and not v.job end
    local active
    active=dialog.Open({
        title=L["Sell All"],summary=table.concat(lines,"\n"),label=sources[v.tab],
        reason=summary,confirmTitle=L["Confirm sale"],cancelTitle=L["Cancel"],
        canConfirm=function() return current() and A.MerchantOpen(),L["Unavailable"] end,
        confirm=function() if active and current() then M.Confirm(batch) end end,
        cancel=function()
            if current() then v.pending=nil; if U.frame:IsVisible() then U.Draw(v) end end
        end,
    })
    return active
end

function U.Draw(v)
    local host = A.Resolve("MerchantFrame")
    if not host then return end
    if not U.frame and U.failed~=v then build(host) end
    local panel,s=U.panel,ns.Core.Settings()
    if not panel then
        if U.failed~=v then U.failed=v; A.Print(L["Unavailable"]) end
        return
    end
    U.failed=nil
    if U.confirmation and not v.pending then U.confirmation.Close() end
    if not U.open then panel.Open(); U.open=true end
    W.Surface(U.surface)
    W.ApplyAppearance(T.Alpha("textAlpha"),T.Alpha("iconAlpha"))
    panel.detail:SetShown(not v.job)
    U.body:SetShown(not v.job)
    U.list.frame:SetShown(not v.job)
    U.empty:Hide()
    if v.job then
        local pct=math.floor(v.progress*100)
        local msg=v.job=="sell" and (v.progress==0 and L["Waiting for payment. No sale recorded yet."]
            or L["Selling · %d%%"]:format(pct)) or L["Checking prices and protections · %d%%"]:format(pct)
        W.Opacity(U.progress)
        U.progress.Render(panel.content:GetWidth(),msg,pct,100,T.Alpha("bgAlpha"))
        return
    end
    U.progress.Clear()
    local scan = ns.db.scan
    local age = scan.time and ns.Core.Now() and F.Since(ns.Core.Now()-scan.time) or F.Age(scan.day and ns.Core.Today() and ns.Core.Today()-scan.day)
    local keep = keepStatus()
    if v.offline and ns.Integrations.Enabled("keepthat") then keep = reasons.offline end
    local warning = M.SweepText()
    tint(U.status, warning and "warning" or nil)
    U.status:SetText(warning or v.notice or v.tab ~= "sold" and nextStep(v.detail)
        or v.solo and L["Self-Found character · %s"]:format(keep) or not hasSource() and NO_SOURCE or L["Auctionator full scan %s · %s"]:format(age,keep))
    local g = v.groups
    tabs(v)
    U.strip.Refresh(U.body:GetWidth())
    W.Opacity(U.strip)
    local items, held, ledger = g[v.tab], v.tab == "held", v.tab == "sold"
    local labels = {held and L["Reason"] or L["AH net"],L["Vendor"],L["Profit"],held and L["Vendor"] or L["%dd high"]:format(s.merchantDays)}
    if ledger then labels = {L["Qty"],L["Source"],L["Received"],L["vs. AH"]} end
    for j, h in ipairs(U.headers) do
        h:SetShown(labels[j] ~= nil and (not held or j==1 or j==4))
        if labels[j] then
            h:SetText(labels[j])
            column(h,U.body,j,ledger,COLUMNS)
        end
    end
    local y,compared,delta=0,0,0
    U.empty:SetShown(#items==0)
    U.list.frame:SetShown(#items>0)
    if #items==0 then
        U.empty:SetText(ledger and L["No confirmed sales this visit."]
            or v.tab=="profit" and v.tabs.held and #g.held>0 and L["No verified profit yet. Open Held to see why."]
            or L["No stacks in this group."])
    end
    U.selected=nil
    local entries={}
    for i,r in ipairs(items) do
        local id=ledger and i or (tostring(r.bag)..":"..tostring(r.slot or i)..":"..r.itemID)
        entries[i]={key=id,h=ROW,data=r,visit=v,tab=v.tab}
        if v.detail==r then U.selected=id end
        if ledger and r.delta~=nil then compared,delta=compared+1,delta+r.delta end
    end
    U.list:Place(0,0,panel.content:GetWidth(),panel.content:GetHeight())
    local offset=U.tab~=v.tab and 0 or nil
    if not offset and #entries<#U.list.entries then offset=U.list:CurrentPixel() end
    U.list:SetEntries(entries,offset)
    U.tab=v.tab
    U.detail:SetShown(v.detail~=nil)
    if v.detail then drawDetail(v,v.detail,y,s); y=y+U.detail:GetHeight() end
    U.bagNote:SetShown(held)
    if held then
        W.Rect(U.bagNote,U.footer,0,y,508,34)
        y = y + 34
    end
    local batch, payout, profit = M.Selection(v)
    local n, skipped = #batch, #items-#batch
    U.scope:SetShown(n > 0 or ledger)
    if n > 0 or ledger then
        local seen, unique, units = {}, 0, 0
        for _, r in ipairs(ledger and items or batch) do
            units = units + r.count
            if not seen[r.itemID] then
                seen[r.itemID] = true
                unique = unique + 1
            end
        end
        W.Rect(U.scope, U.footer, 0, y, 508, 16)
        U.scope:SetText(ledger and L["%s sold · %s · %d unique"]:format(F.StackCount(#items),F.ItemCount(units),unique) or L["%d sellable stacks · %d unique items"]:format(n, unique))
        y = y + 16
    end
    local check=0
    if ledger then
        for _, r in ipairs(items) do if r.judged then check=check+1 end end
    end
    U.check:SetShown(check>0)
    if check>0 then
        U.check:SetText(M.CheckText(check))
        W.Rect(U.check,U.footer,0,y,508,16)
        y = y + 16
    end
    local line = v.tab=="profit" and L["Payout %s · Profit %s"]:format(money(payout),money(profit))
        or L["Payout %s · %d locked"]:format(money(payout),skipped)
    local modal
    if v.pending then
        line=L["Sell %d stacks for %s? %d locked."]:format(n,money(payout),skipped)
        local batch=v.pending
        local ok,shown=pcall(confirmBatch,v,line)
        modal=ok and shown
        if not modal and v.pending==batch then
            v.pending=nil
            if U.confirmation then pcall(U.confirmation.Close) end
            U.status:SetText(L["Unavailable"])
        end
    end
    U.compare:SetShown(ledger)
    if ledger then
        U.compare.priced, U.compare.total = compared, #items
        W.Rect(U.compare,U.footer,365,y+3,141,19)
        U.delta:SetText(difference(compared > 0 and delta or nil))
    end
    W.Rect(U.total,U.footer,0,y+3,v.pending and 280 or 360,19)
    U.total:SetText(ledger and L["Visit total %s"]:format(money(v.received)) or line)
    W.Rect(U.all,U.footer,378,y,130,24)
    U.all:SetShown(n>0 and not modal)
    W.SetText(U.all,L["Sell All"])
    y=y+24
    U.receipt:SetShown(not ledger and s.merchantTotals)
    U.buyback:SetShown(v.sold>0)
    if s.merchantTotals or v.sold>0 then
        W.Rect(U.receipt,U.footer,0,y,405,20)
        U.receipt:SetText(L["Sold %d · Received %s · Auto-sold %d Junk stacks for %s"]:format(v.sold,money(v.received),v.autoCount,money(v.autoPayout)))
        W.Rect(U.buyback,U.footer,410,y,98,21)
        y=y+24
    end
end
