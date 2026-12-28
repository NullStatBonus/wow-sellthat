-- Host bindings preserve SellThat IDs and trading callbacks. LTT owns input, pooling and paint.
local _, ns = ...
local A, L, Lay, T = ns.Adapter, ns.L, ns.Layout, ns.Theme
local W = {}
local menus = setmetatable({}, {__mode="k"})
local controls = setmetatable({}, {__mode="k"})
ns.Widgets = W

-- Only SellThat owns these labels and icons. Shared controls paint their own states.
W.texts = setmetatable({}, { __mode = "k" })
W.icons = setmetatable({}, { __mode = "k" })

-- LTT exposes the surface separately from selection, focus and content.
function W.Surface(surface, color, outlined)
    local c = color or T.Surface()
    surface.fill:SetColorTexture(c.r, c.g, c.b, 1)
    local bg = T.Alpha("bgAlpha")
    return ns.Libraries.Call("ApplySurface",surface,bg,T.Alpha("textAlpha"),T.Alpha("iconAlpha"),outlined == false and 0 or bg)
end

function W.Opacity(view)
    local bg = T.Alpha("bgAlpha")
    return view.SetOpacity(bg,T.Alpha("textAlpha"),T.Alpha("iconAlpha"),bg)
end

function W.ApplyAppearance(textAlpha, iconAlpha)
    local ta = type(textAlpha) == "number" and textAlpha or 1
    local ia = type(iconAlpha) == "number" and iconAlpha or 1
    local bg=T.Get("bgAlpha")
    if W._lastBG == bg and W._lastTA == ta and W._lastIA == ia then return end
    W._lastBG,W._lastTA,W._lastIA=bg,ta,ia
    for _,c in pairs(controls) do W.Opacity(c) end
    for fs in pairs(W.texts) do
        if type(fs) == "table" and type(fs.SetAlpha) == "function" then fs:SetAlpha(ta) end
    end
    for ic in pairs(W.icons) do
        if type(ic) == "table" and not ic._chartAlpha and type(ic.SetAlpha) == "function" then ic:SetAlpha(ia) end
    end
end

-- group names a theme color (Theme.COLORS) for text that no draw colors.
function W.Text(parent, font, justify, group)
    local fs = parent:CreateFontString(nil, "ARTWORK", font or "GameFontHighlightSmall")
    T.Text(fs, font or "GameFontHighlightSmall", group)
    fs:SetJustifyH(justify or "LEFT")
    if W._lastTA and type(fs.SetAlpha) == "function" then fs:SetAlpha(W._lastTA) end
    W.texts[fs] = true
    return fs
end

-- Places a region at (x, y, w, h) of its parent's top left corner (the layout sheet's rectangle form).
function W.Rect(region, parent, x, y, w, h)
    region:ClearAllPoints()
    region:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -y)
    if w and h then W.Size(region,w,h); return end
    if w then region:SetWidth(w) end
    if h then region:SetHeight(h) end
end

-- Measured size of text in a font object at a width (0 = unbounded): width, height; nil without a frame.
function W.Measure(text, font, width)
    if not W.measureFrame then
        W.measureFrame = A.CreateFrame("Frame", nil, nil)
        if W.measureFrame and type(W.measureFrame.Hide) == "function" then W.measureFrame:Hide() end
        W.measureFonts = {}
    end
    local fs = W.measureFonts[font]
    if not fs then
        fs = W.measureFrame:CreateFontString(nil, "ARTWORK", font)
        W.measureFonts[font] = fs
    end
    fs:SetWidth(width or 0)
    fs:SetText(text or "")
    return fs:GetStringWidth(), fs:GetStringHeight()
end

-- Keep binding state outside shared frames. Anchors always use the public root.
function W.Control(frame) return controls[frame] end

function W.Button(parent, text, width, onClick, height, tip)
    local view
    view = assert(ns.Libraries.Widget("NewControl","SetText GetText Resize SetDisabled Focus SetOpacity",parent,{
        kind="button",title=text,width=width,tip=tip,
        run=function()
            if not view or not view.frame:IsVisible() then return end
            local ok,err=pcall(onClick,view.frame)
            if not ok then ns.Log.Failure("ui",err) end
        end,
    }),"button")
    controls[view.frame]=view
    view.Resize(width,height or 22)
    W.Opacity(view)
    return view.frame
end

-- LTT draws the Settings gear in a title bar. This one is for an older active copy without the shared glyphs.
function W.Gear(parent)
    local view=assert(ns.Libraries.Widget("NewControl","SetOpacity",parent,{
        kind="icon",icon="Interface\\Icons\\Trade_Engineering",title=L["Settings"],width=24,
        run=function() ns.Settings.Open() end,
    }))
    controls[view.frame]=view
    W.Opacity(view)
    return view
end

-- Marks a row that opens another page. Returns nil when the active LTT has no glyphs.
function W.Chevron(control)
    local g=ns.Libraries.Glyphs() and ns.Libraries.Call("NewGlyph",control.frame,"chevron-right",12)
    if not g then return end
    g.frame:SetPoint("RIGHT",-6,0)
    g.frame:SetFrameLevel(control.frame:GetFrameLevel()+2)
    W.icons[g.frame]=true
    return g
end

function W.SetText(frame,text)
    local control=controls[frame]
    if control.GetText()~=text then control.SetText(text) end
end

function W.Disable(frame,reason) controls[frame].SetDisabled(reason) end

function W.Size(frame,w,h)
    local control=controls[frame]
    if control then
        if control.Resize then control.Resize(w,h) else control.Refresh(w) end
    else frame:SetSize(w,h) end
end

-- Keep real IDs (including numeric quality zero) behind the library's string IDs.
local function sharedMenu(parent,width,choices,get,set,reset,caption,all)
    local B=ns.Libraries
    if not B or not B.Widget then return end
    local map={}
    local o={kind=reset and "multi" or "dropdown",width=width,format=caption}
    local function bind()
        local list={}
        map={}
        if reset then list[1]={id="*",title=all} end
        for _,c in ipairs(choices()) do
            local id=tostring(c[1])
            map[id]=c[1]
            list[#list+1]={id=id,title=c[2]}
        end
        o.choices=list
        return #list>0
    end
    if not bind() then return end
    o.get=function(id)
        if not reset then return tostring(get()) end
        if id~="*" then return get(map[id]) end
        for _,key in pairs(map) do if get(key) then return false end end
        return true
    end
    o.set=function(id,value)
        if reset and id=="*" then reset()
        elseif map[id]~=nil and (not reset or get(map[id])~=value) then set(map[id]) end
    end
    local c=assert(B.Widget("NewControl","Refresh Clear Focus SetOpacity",parent,o),"filter")
    controls[c.frame]=c
    menus[c.frame]=bind
    W.Opacity(c)
    c.Refresh(width)
    return c.frame
end

function W.Dropdown(parent, width, choices, get, set)
    return sharedMenu(parent,width,choices,get,set)
end

function W.MultiDropdown(parent,width,choices,isSelected,toggle,resetAll,labelFn,allLabel)
    return sharedMenu(parent,width,choices,isSelected,toggle,resetAll,labelFn,allLabel)
end

function W.Sync(frame)
    assert(menus[frame](),"filter choices")
    local c=controls[frame]
    return c.Refresh(math.max(36,frame:GetWidth()))
end

-- NewList owns scrolling, keyed anchors and selection. Its bind slot only holds
-- SellThat's variable-width item columns. Never alter the recycled LTT row.
local List = {}
List.__index = List
W.List = List

function List.New(parent, build, bind, select, selected)
    local list=setmetatable({parent=parent,rows={},entries={},data={}},List)
    local mounts={}
    list.shared=assert(ns.Libraries.Widget("NewList","Render Reveal Anchor SetOpacity",parent,{
        alternating=true,
        measure=function(item) return item.entry.h or Lay.ROW_H end,
        select=select and function(_,item) select(item.entry) end,
        selected=selected,
        bind=function(slot,item,w,h)
            local row=mounts[slot]
            if not row then
                row=A.CreateFrame("Frame",nil,slot)
                row.list,row.entry=list,item.entry
                mounts[slot]=row
                list.rows[#list.rows+1]=row
                build(row,list)
                row:SetPoint("TOPLEFT")
            end
            row.entry=item.entry
            row:SetSize(w,h)
            bind(row,item.entry)
        end,
    }),"list")
    list.frame=list.shared.frame
    return list
end

function List:Place(x,y,w,h)
    self.w,self.h=math.max(100,w),math.max(24,h)
    self.visible=math.max(1,math.floor(self.h/Lay.ROW_H))
    W.Rect(self.frame,self.parent,x,-y)
end

function List:SetEntries(entries, offset)
    local data={}
    for index,entry in ipairs(entries) do
        data[index]={id=entry.key or entry.toggle or "#" .. index,entry=entry}
    end
    self.entries,self.data=entries,data
    W.Opacity(self.shared)
    assert(self.shared.Render(data,self.w,self.h,offset))
end

function List:CurrentPixel() return self.shared.scroll:GetVerticalScroll() end
function List:ScrollToPixel(px) self.shared.Render(self.data,self.w,self.h,math.max(0,px)) end
function List:Scroll(delta) self:ScrollToPixel(self:CurrentPixel()+delta) end
function List:EnsureVisible(i)
    if self.data[i] then self.shared.Reveal(self.data[i].id) end
end
function List:VisibleItems(out)
    for _,row in ipairs(self.rows) do
        if row:IsVisible() and row.entry and row.entry.itemID then out[row.entry.itemID]=true end
    end
    return out
end

local Chart = {}
Chart.__index = Chart
W.Chart = Chart

function Chart.New(parent, w, h, kind)
    local c = setmetatable({frame=A.CreateFrame("Frame",nil,parent),w=w,h=h,kind=kind or "line"},Chart)
    c.frame:SetSize(w,h)
    return c
end

function Chart:Resize(w, h)
    if self.w == w and self.h == h then return end
    self.w, self.h = w, h
    self.frame:SetSize(w, h)
    self.sig = nil
end

-- tip(dot) gives the tooltip lines of a plotted point (dot.point is the series point); click(dot) selects it.
function Chart:SetTips(tip, click) self.tip, self.click = tip, click end

-- gapTip(gap) gives the tooltip lines of a gap marker (gap = { from, to } missing days); without it a gap is marked
-- but has no hover (row sparklines, where a hover would take the row's clicks).
function Chart:SetGapTip(tip) self.gapTip = tip end

local function drawShared(c,layout,color,alpha)
    if c.lastZero~=c.zero then
        c.secondary,c.shared,c.lastZero=c.shared,c.secondary,c.zero
        if c.secondary then c.secondary.Clear(); c.secondary.frame:Hide() end
        if c.shared then c.shared.frame:Show() end
    end
    if not c.shared then
        local B=ns.Libraries
        if not B or not B.Widget then return end
        local function tip(_,row)
            if c.tip then return table.concat(c.tip(row.dot),"\n") end
            return ns.Format.Coins(row.dot.value)
        end
        c.shared=B.Widget("NewChart","Render Clear",c.frame,{
            kind=c.kind, selected=c.selected, inspectGap=c.inspectGap,
            tick=c.tick, amount=c.amount, zero=c.zero, series={{id="price",title=ns.L["Net"],color={color.r,color.g,color.b}}},
            tip=tip,gapTip=function(_,row) return table.concat((c.gapTip or ns.View.GapTip)(row.gap),"\n") end,
            select=function(_,row) if c.click then c.click(row.dot) end end,
        })
        if not c.shared then c.sig=nil; return end
        W.Rect(c.shared.frame,c.frame,0,0)
    end
    local rows,gaps={},{}
    for _,gap in ipairs(layout.gaps) do gaps[gap.j]=gap end
    for i,d in ipairs(layout.dots) do
        local gap=gaps[i]
        if gap and gap.from<d.day and gap.from>layout.dots[i-1].day then
            rows[#rows+1]={id=gap.from,time=gap.from,values={},gap=gap}
        end
        rows[#rows+1]={id=d.day,time=d.day,values={price=d.value},dot=d,joined=not gap}
    end
    local ok,result=pcall(c.shared.Render,rows,c.w,c.h,alpha,layout.guides)
    if ok and result then return true end
    pcall(c.shared.Clear)
    c.shared.frame:Hide()
    c.sig,c.shared=nil,nil
end

function Chart:Draw(layout, color, alpha, key)
    local sig = key and (key .. "|" .. tostring(alpha) .. "|" .. tostring(self.selected and self.selected())) or nil
    if sig and sig == self.sig then return false end
    self.sig = sig
    self.layout = layout
    return drawShared(self,layout,color,alpha) or false
end

function Chart:Clear()
    if self.shared then self.shared.Clear() end
    self.sig,self.layout=nil,nil
end
