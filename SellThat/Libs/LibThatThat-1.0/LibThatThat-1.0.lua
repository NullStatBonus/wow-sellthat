local stub = _G.LibStub
if type(stub) ~= "table" or type(stub.minor) ~= "number" or not (stub.minor >= 2)
    or type(stub.GetLibrary) ~= "function" or type(stub.NewLibrary) ~= "function"
    or type(stub.libs) ~= "table" or type(stub.minors) ~= "table" then
    return nil, "LibStub 2 required"
end
local lib = stub:NewLibrary("LibThatThat-1.0", 21)
if not lib then return end

-- Live state that every copy from minor 19 on shares. UI built by an older copy
-- keeps reading these tables, so only add fields and never change their meaning.
local function weak() return setmetatable({},{__mode="k"}) end
lib.buttonStyles=lib.buttonStyles or weak() -- [frame]=button style its children inherit
lib.popupColors=lib.popupColors or weak() -- [frame]=rgb for the popups its children open
lib.styles=lib.styles or weak() -- [frame]=style its children inherit: colors by group or role, fonts, media
lib.styleOwners=lib.styleOwners or weak() -- [popup]=frame whose style it follows
-- How each region got its color, so any copy can recolor it when a theme changes.
lib.styleMarks=lib.styleMarks or weak() -- [region]={group,role,r,g,b,a,glyph,now={r,g,b}}
lib.styleFonts=lib.styleFonts or weak() -- [text]={font,own={color},shadow={x,y},now={color},flat}
lib.styleButtons=lib.styleButtons or weak() -- [button]=function that paints it again
lib.stylePaint=lib.stylePaint or weak() -- [region]=function that paints a widget again
lib.styleDraw=lib.styleDraw or weak() -- [window]=function that draws its page again
lib.styleWindows=lib.styleWindows or weak() -- [window]=its surface, with the opacity and scale that a style gave it
lib.styleThemes=lib.styleThemes or weak() -- [style]={id=theme,roots={[frame]=theme id it shows},style=function that reads the choice}
lib.formLayouts=lib.formLayouts or weak() -- [frame]=layout its forms inherit
lib.focus=lib.focus or {} -- target=focused control, release=drops that focus
lib.windows=lib.windows or {} -- open window frames, front last. clicks=frame that watches the mouse
lib.layers=lib.layers or {} -- open popup frames, newest last. question=the one open decision
lib.launchers=lib.launchers or {} -- [app]=published Game Settings entry
lib.settingsClaims=lib.settingsClaims or weak() -- [getter]={source,active,lease}
lib.profileRenderers=lib.profileRenderers or weak() -- [render]=true for a shared Profiles page
lib.aceFaces=lib.aceFaces or weak() -- [button]=face lent to an Ace button
lib.notices=lib.notices or {} -- the shared notice bus. See RegisterNotices
lib.messages=lib.messages or {} -- the shared message bus between addons. See RegisterMessages
lib.sharedTheme=lib.sharedTheme or {} -- members[id]={saved,refresh}, settings=one theme and look for all who join, views[frame]=redraw
lib.tooltipShift=lib.tooltipShift or {watched={}} -- watched[tip]={{redraw}}, down=last Shift state, events=frame
-- The registry of a copy before minor 19, if one loaded first. It can vouch for its own claims.
if lib.legacyRegistry==nil then lib.legacyRegistry=lib.NewSettingsRegistry or false end
local roots,popupColors,formLayouts,focusState=lib.buttonStyles,lib.popupColors,lib.formLayouts,lib.focus
local windows,layers=lib.windows,lib.layers
local styles,styleOwners=lib.styles,lib.styleOwners

-- A style names groups or roles from docs/design-contract.json. Each paint site passes its
-- default, so an addon that sets no style sees no change.
local skin={commands={steel="standard",gold="prominent",outline="subtle"}}
local fontGroups={GameFontNormalLarge="title",GameFontHighlightLarge="page-title",GameFontNormal="heading",
    GameFontHighlight="body",GameFontHighlightSmall="small",GameFontNormalSmall="caption",
    GameFontDisableSmall="placeholder",ChatFontNormal="input"}
local fontColors={title="heading",["page-title"]="heading",heading="heading",caption="heading",
    body="text",input="text",small="muted",placeholder="muted"}
local function shade(c,to,n)
    return {c[1]+(to[1]-c[1])*n,c[2]+(to[2]-c[2])*n,c[3]+(to[3]-c[3])*n,c[4]}
end
local function light(c) return .2126*c[1]^2.2+.7152*c[2]^2.2+.0722*c[3]^2.2 end
local black,white={0,0,0},{1,1,1}
function skin.clear(a,b)
    local x,y=light(a),light(b)
    return (math.max(x,y)+.05)/(math.min(x,y)+.05)>=3
end
-- Prefer the light label on a mid tone. The game draws its shadow for light text.
function skin.ink(fill) return light(fill)>.24 and {.03,.04,.06} or {1,.97,.92} end
-- What this copy knows. Everything else is ignored, so an addon can name what a newer copy adds.
local known={}
for name in ("surface row control command edge heading text muted icon selection state focus info warning error success series currency progress"):gmatch("%S+") do
    known[name]=true
end
local function names(list,number)
    if type(list)~="table" then return end
    local copy={}
    for name,value in pairs(list) do
        if type(value)=="string" or number and type(value)=="number" then copy[name]=value
        elseif number and (name=="highlight" or name=="icon" or name=="thumb")
            or not number and (fontColors[name] or name=="glyph") then return end
    end
    return copy
end
-- Return a clean copy, or nil when a group has a bad value. Read each part, so a copy never
-- depends on the table of the addon.
function skin.copy(style)
    if type(style)=="string" then style=skin.themes[style] end
    if type(style)~="table" then return end
    local copy={}
    if skin.themed then skin.themed[copy]=skin.themed[style] end
    for name,value in pairs(style) do
        if name=="fonts" or name=="media" then
            copy[name]=names(value,name=="media")
            if not copy[name] then return end
        elseif name=="look" then
            -- Opacity and size from the player. See NewThemes.
            local look=type(value)=="table" and value or {}
            for _,key in ipairs({"opacity","textOpacity","iconOpacity","scale"}) do
                local v=rawget(look,key)
                if type(v)=="number" and v>=(key=="scale" and .25 or 0) and v<=(key=="scale" and 2.5 or 1) then
                    copy.look=copy.look or {}
                    copy.look[key]=v
                end
            end
        else
            local c=type(value)=="table" and {rawget(value,1),rawget(value,2),rawget(value,3),rawget(value,4)} or {}
            local good=true
            for i=1,4 do
                local v=c[i]
                if (v~=nil or i<4) and not (type(v)=="number" and v>=0 and v<=1) then good=false end
            end
            if good then copy[name]=c elseif known[name] then return end
        end
    end
    -- Keyboard focus stays visible: opaque, clear of the surface, and with an outline that differs.
    local surface=copy.surface or {.055,.059,.067}
    for _,name in ipairs({"focus","focus.ring.line","input.box.focus-edge"}) do
        local c=copy[name]
        if c then
            c[4]=nil
            if not skin.clear(c,surface) then copy[name]=skin.ink(surface) end
        end
    end
    if not copy.focus and not skin.clear({.635,.886,1},surface) then copy.focus=skin.ink(surface) end
    local line,outline=copy["focus.ring.line"] or copy.focus or {.635,.886,1},copy["focus.ring.outline"]
    if outline then outline[4]=nil end
    if not skin.clear(line,outline or {.03,.06,.09}) then copy["focus.ring.outline"]=skin.ink(line) end
    return copy
end
function skin.valid(style) return skin.copy(style)~=nil end
-- Built-in themes. Each uses the published colors of an open palette. Names are permanent.
skin.themes={
    {id="hearthforge",title="Hearthforge", -- Gruvbox Dark (Hard)
        colors="surface=1d2021 row=282828 control=3c3836 edge=504945 heading=fabd2f text=ebdbb2 muted=a89984 icon=bdae93 selection=fe8019 command=d79921 state=665c54 focus=fabd2f info=83a598 warning=fabd2f error=fb4934 success=b8bb26 progress=8ec07c"},
    {id="frostguard",title="Frostguard", -- Nord
        colors="surface=2e3440 row=3b4252 control=434c5e edge=4c566a heading=88c0d0 text=eceff4 muted=81a1c1 icon=d8dee9 selection=88c0d0 command=5e81ac state=4c566a focus=ebcb8b info=81a1c1 warning=ebcb8b error=bf616a success=a3be8c progress=8fbcbb"},
    {id="wildgrove",title="Wildgrove", -- Everforest Dark (Hard)
        colors="surface=1e2326 row=272e33 control=2e383c edge=414b50 heading=dbbc7f text=d3c6aa muted=9da9a0 icon=a7c080 selection=a7c080 command=83c092 state=374145 focus=e69875 info=7fbbb3 warning=dbbc7f error=e67e80 success=a7c080 progress=83c092"},
    {id="arcane-spire",title="Arcane Spire", -- Catppuccin Mocha
        colors="surface=181825 row=1e1e2e control=313244 edge=45475a heading=b4befe text=cdd6f4 muted=a6adc8 icon=bac2de selection=cba6f7 command=89b4fa state=585b70 focus=f5c2e7 info=74c7ec warning=f9e2af error=f38ba8 success=a6e3a1 progress=94e2d5"},
    {id="tidecaller",title="Tidecaller", -- Solarized Dark
        colors="surface=002b36 row=073642 control=073642 edge=586e75 heading=fdf6e3 text=eee8d5 muted=839496 icon=93a1a1 selection=2aa198 command=268bd2 state=586e75 focus=cb4b16 info=268bd2 warning=b58900 error=dc322f success=859900 progress=2aa198"},
}
for _,theme in ipairs(skin.themes) do
    theme.style={}
    for group,hex in theme.colors:gmatch("(%a+)=(%x+)") do
        local n=tonumber(hex,16)
        theme.style[group]={math.floor(n/65536)/255,math.floor(n/256)%256/255,n%256/255}
    end
    skin.themes[theme.id]=theme.style
end
function skin.of(region)
    if not next(styles) then return end
    while region do
        -- An empty style is the default look.
        if styles[region] then return next(styles[region]) and styles[region] or nil end
        -- The game blocks calls on a forbidden frame.
        if region==UIParent or type(region.GetParent)~="function"
            or region.IsForbidden and region:IsForbidden() then return end
        region=styleOwners[region] or region:GetParent()
    end
end
-- Remember how this copy colored each region, so a theme can change while a window is open.
skin.marks,skin.dressed,skin.buttons=lib.styleMarks,lib.styleFonts,lib.styleButtons
skin.redo,skin.redraw,skin.themed=lib.stylePaint,lib.styleDraw,lib.styleThemes
function skin.note(region,group,role,r,g,b,a)
    local m=skin.marks[region] or {}
    skin.marks[region]=m
    m.group,m.role,m.r,m.g,m.b,m.a,m.glyph=group,role,r,g,b,a,nil
    return m
end
-- A color read for a frame belongs to the texture that the frame paints with it next.
function skin.take(texture,frame,r,g,b)
    local p=skin.pending
    skin.pending=nil
    if p and p.region==frame and p.now[1]==r and p.now[2]==g and p.now[3]==b then
        skin.note(texture,p.group,p.role,p.r,p.g,p.b,p.a).now={r,g,b}
        return p
    end
end
function skin.put(frame,style)
    local copy=skin.copy(style)
    local before=styles[frame] and skin.themed[styles[frame]]
    if before then before.roots[frame]=nil end
    local theme=copy and skin.themed[copy]
    if theme then
        -- The choice can change after the host read this style.
        copy=theme.style()
        theme=skin.themed[copy]
        theme.roots[frame]=theme.id
    end
    styles[frame]=copy
end
-- Popups follow the frame that opened them.
function skin.under(region,root)
    while region do
        if region==root then return true end
        if styles[region] or region==UIParent or type(region.GetParent)~="function"
            or region.IsForbidden and region:IsForbidden() then return end
        region=styleOwners[region] or region:GetParent()
    end
end
local function same(now,r,g,b)
    return now and r and math.abs(now[1]-r)<.004 and math.abs(now[2]-g)<.004 and math.abs(now[3]-b)<.004
end
-- Colors that a widget works out itself come last. The window then draws its page again.
function skin.restyle(root)
    for region,m in pairs(skin.marks) do
        -- Something else colored this text since. Leave it to its widget.
        if skin.under(region,root) and (not region.GetTextColor or same(m.now,region:GetTextColor())) then
            local paint=region.SetColorTexture or region.SetTextColor
            paint(region,(m.glyph and skin.mark or skin.tone)(region,m.group,m.role,m.r,m.g,m.b,m.a))
        end
    end
    for region,d in pairs(skin.dressed) do
        if skin.under(region,root) then skin.dress(region,d.font) end
    end
    for b,run in pairs(skin.buttons) do
        if skin.under(b,root) then run(b) end
    end
    for region,run in pairs(skin.redo) do
        if skin.under(region,root) then run() end
    end
end
skin.words={text=true,heading=true,muted=true}
function skin.tone(region,group,role,r,g,b,a)
    local style=skin.of(region)
    local v=style and style[role]
    if style and not v and group and style[group] then
        v=style[group]
        -- Text sits on these fills. Keep them close to the surface.
        if group=="command" or group=="selection" and r and math.max(r,g,b)<.4 then
            v=shade(v,style.surface or {.055,.059,.067},.7)
        end
    end
    local note=r and region and (region.SetColorTexture or region.SetTextColor and region.SetFormattedText)
        and skin.note(region,group,role,r,g,b,a)
    skin.pending=r and region and not note and {region=region,group=group,role=role,r=r,g=g,b=b,a=a} or nil
    if v then r,g,b,a=v[1],v[2],v[3],v[4] or a end
    local see=r and style and style.look and (skin.words[group] and style.look.textOpacity or group=="icon" and style.look.iconOpacity)
    if see then a=(a or 1)*see end
    if note or skin.pending then (note or skin.pending).now={r,g,b} end
    if a then return r,g,b,a end
    return r,g,b
end
function skin.buttonOf(region)
    while region do
        if region.buttonStyle and skin.palettes[region.buttonStyle] then return region.buttonStyle,region.emphasis end
        region=type(region.GetParent)=="function" and region~=UIParent and region:GetParent() or nil
    end
    return "steel"
end
-- A glyph on a button face must differ from that face.
function skin.mark(region,group,role,...)
    local style=skin.of(region)
    if style and not style[role] then
        local name,emphasis=skin.buttonOf(region)
        local p=emphasis=="secondary" and skin.command(region,skin.recessed,"secondary")
            or skin.command(region,skin.palettes[name],skin.commands[name])
        if not skin.clear({skin.tone(region,group,role,...)},p.top) then
            if skin.marks[region] then skin.marks[region].glyph=true end
            return p.ink[1],p.ink[2],p.ink[3],1
        end
    end
    local r,g,b,a=skin.tone(region,group,role,...)
    if skin.marks[region] then skin.marks[region].glyph=true end
    return r,g,b,a
end
function skin.hex(region,group,role,hex)
    local r,g,b=skin.tone(region,group,role)
    return r and ("%02x%02x%02x"):format(math.floor(r*255+.5),math.floor(g*255+.5),math.floor(b*255+.5)) or hex
end
function skin.face(region,family,font,group)
    local style=skin.of(region)
    local fonts=style and style.fonts
    if not fonts then return font end
    group=group or fontGroups[font]
    local name=group and (fonts[(family or "").. ".font."..group] or fonts[group])
    return name and type(_G[name])=="table" and name or font
end
-- Game fonts carry their own color. A style that names the color wins until the widget paints.
function skin.dress(region,font)
    local style=skin.of(region)
    local color=style and style[fontColors[fontGroups[font]]]
    local d=skin.dressed[region]
    if not d and region.GetTextColor then
        d={font=font,own={region:GetTextColor()},shadow=region.GetShadowOffset and {region:GetShadowOffset()}}
        d.now=d.own
        skin.dressed[region]=d
    end
    -- The game's black text shadow blurs dark text.
    local flat=style and (color and light(color)<.18 or style.surface and light(style.surface)>.5)
    if region.SetShadowOffset then
        if flat then region:SetShadowOffset(0,0)
        elseif d and d.flat and d.shadow[1] then region:SetShadowOffset(d.shadow[1],d.shadow[2]) end
    end
    if not d then return end
    d.flat=flat
    if skin.marks[region] or not same(d.now,region:GetTextColor()) then return end
    local see=style and style.look and style.look.textOpacity
    if color or see or d.see or d.now~=d.own then
        local c=color or d.own
        region:SetTextColor(c[1],c[2],c[3],(c[4] or 1)*(see or 1))
    end
    d.now,d.see=color or d.own,see
end
function skin.media(region,group,role,path)
    local style=skin.of(region)
    local media=style and style.media
    return media and (media[role] or group and media[group]) or path
end
-- An opacity that a widget sets on its text, together with the player's text opacity.
function skin.see(region,alpha)
    local style=skin.of(region)
    local see=style and style.look and style.look.textOpacity
    return see and alpha*see or alpha
end
-- The player's opacity and size for a window. Without them the window keeps what it has.
skin.windows=lib.styleWindows
function skin.fit(f,now)
    local surface=skin.windows[f]
    if not surface then return end
    local look=styles[f] and styles[f].look or {}
    for key,region in pairs({opacity=surface.fill,iconOpacity=surface.icon}) do
        if look[key] or surface[key] then region:SetAlpha(look[key] or 1) end
        surface[key]=look[key]
    end
    if not look.scale and not surface.scale or f:GetParent()~=UIParent then return end
    -- The window can hold the slider that the player drags. Wait until the button is up.
    if now~=true and IsMouseButtonDown and IsMouseButtonDown("LeftButton") then
        if not surface.waits then
            surface.waits=true
            C_Timer.After(.1,function() surface.waits=nil; skin.fit(f) end)
        end
        return
    end
    surface.scale=look.scale
    local size=look.scale or 1
    local w,h,W,H=f:GetWidth(),f:GetHeight(),UIParent:GetWidth()-16,UIParent:GetHeight()-16
    -- The size without this limit. It returns when there is room, unless the player gave the window another one.
    local full=surface.full
    if not full or math.abs(w-full.nowW)>1 or math.abs(h-full.nowH)>1 then full={w=w,h=h} end
    surface.full=full
    local nowW,nowH=full.w,full.h
    if size>1 then
        -- A big window gets a smaller frame, so what is in it can still grow.
        local minW,minH=nowW,nowH
        if f:IsResizable() then
            minW,minH=f:GetResizeBounds()
            minW,minH=math.min(nowW,minW),math.min(nowH,minH)
        end
        size=math.max(1,math.min(size,W/minW,H/minH))
        nowW,nowH=math.min(nowW,math.max(minW,W/size)),math.min(nowH,math.max(minH,H/size))
    end
    full.nowW,full.nowH=nowW,nowH
    local resized=math.abs(w-nowW)>.01 or math.abs(h-nowH)>.01
    if math.abs(f:GetScale()-size)<.001 and not resized then return end
    local spot=f:GetCenter() and lib.CapturePosition(f,UIParent,"CENTER")
    f:SetScale(size)
    if resized then f:SetSize(nowW,nowH) end
    spot=spot and lib.FitPosition(f,UIParent,spot)
    if spot then
        f:ClearAllPoints()
        f:SetPoint(spot.point,UIParent,spot.point,spot.x,spot.y)
    end
end
-- One command color sets the face, edge and label of every button style together.
function skin.command(region,p,key)
    local style=skin.of(region)
    if not style then return p end
    local c,q=key~="disabled" and style.command,{edge=p.edge,top=p.top,bottom=p.bottom,rim=p.rim,ink=p.ink}
    if c then
        q.ink=nil
        if key=="standard" then q.top,q.bottom,q.edge=c,shade(c,black,.4),shade(c,white,.35)
        elseif key=="prominent" then q.top,q.bottom,q.edge=shade(c,white,.45),shade(c,white,.15),shade(c,white,.7)
        elseif key=="subtle" then q.top=shade(c,black,.8);q.bottom,q.edge=q.top,c
        else q.top,q.edge,q.rim=shade(c,black,.6),c,shade(c,black,.85) end
    end
    local raised=key=="standard" or key=="prominent"
    local function role(name)
        if raised and name=="fill" or not raised and (name=="top" or name=="bottom") then return end
        return style["command."..key.."."..name]
    end
    q.top=role("top") or role("fill") or q.top
    q.bottom=role("bottom") or role("fill") or q.bottom
    q.edge,q.rim,q.ink=role("edge") or q.edge,role("rim") or q.rim,role("text") or q.ink
    local function reads(ink)
        return ink and (ink[4] or 1)==1 and skin.clear(ink,q.top) and skin.clear(ink,q.bottom or q.top)
    end
    if not reads(q.ink) then
        q.ink=skin.ink(q.top)
        -- One label cannot suit both ends of a wide gradient.
        if not reads(q.ink) then q.bottom=q.top end
    end
    return q
end

local function invoke(fn, ...)
    local ok, result = pcall(fn, ...)
    if not ok then return nil, result or "callback" end
    if result == false then return nil, "rejected" end
    return true, result
end

local function labelText(value)
    return type(value) == "string" and value:find("%S") and not value:find("[%c%[%]]")
end

-- Strings are raw localized text. Only the host can vouch for a game link.
function lib.FormatChatLine(title, ...)
    local color = "8ee6c2"
    if type(title) == "table" then
        if rawget(title, "style") ~= nil then return nil, "style" end
        if rawget(title, "color") ~= nil then color = rawget(title, "color") end
        title = rawget(title, "title")
        if color ~= false and (type(color) ~= "string" or not color:match("^%x%x%x%x%x%x$")) then
            return nil, "color"
        end
    end
    if not labelText(title) then return nil, "title" end
    local parts, visible = {}, false
    for i = 1, select("#", ...) do
        local part = select(i, ...)
        if type(part) == "string" then
            if part:find("%c") then return nil, "text" end
            parts[i] = part:gsub("|", "||")
            visible = visible or part:find("%S")
        elseif type(part) == "table" then
            local link = rawget(part, "link")
            if type(link) ~= "string" or link:find("%c") then return nil, "link" end
            local bare = link:match("^|c%x%x%x%x%x%x%x%x(.-)|r$") or link
            if not bare:match("^|H%a[%w_]*:[^|]+|h%[[^|]+%]|h$") then return nil, "link" end
            parts[i], visible = link, true
        else
            return nil, "text"
        end
    end
    if not visible then return nil, "empty" end
    local header = "[" .. title:gsub("|", "||") .. "]"
    if color then header = "|cff" .. color .. header .. "|r" end
    return header .. " " .. table.concat(parts)
end

-- The display stamp is local time. A separate host clock, when supplied,
-- retains its original time base for consumers of {t, msg} evidence.
local function logStamp()
    return date("%H:%M:%S")
end

local function logLimit(n)
    return type(n) == "number" and n >= 1 and n < math.huge and n == math.floor(n)
end

local function readLogOption(option)
    if type(option) ~= "function" then return option end
    local ok, value = pcall(option)
    if ok then return value end
end

local ranks = {TRACE=1, DEBUG=2, INFO=3, WARN=4, ERROR=5, FATAL=6, OFF=7}
local function logLevel(value)
    if type(value) == "string" then
        local name = value:upper()
        if ranks[name] then return name end
    end
end

function lib.NewLogger(host)
    if type(host) ~= "table" or not labelText(host.addon) or host.addon:find("|",1,true) then
        return nil, "addon"
    end
    if type(host.entries) ~= "table" and type(host.entries) ~= "function" then return nil, "entries" end
    if host.limit ~= nil and type(host.limit) ~= "function" and not logLimit(host.limit) then return nil, "limit" end
    for _, key in ipairs({"clock", "timestamp", "onChange", "onError", "setDebug"}) do
        if host[key] ~= nil and type(host[key]) ~= "function" then return nil, key end
    end
    for _, key in ipairs({"recording", "debug"}) do
        if host[key] ~= nil and type(host[key]) ~= "boolean" and type(host[key]) ~= "function" then
            return nil, key
        end
    end
    if host.setDebug and type(host.debug) ~= "function" then return nil, "debug" end

    local log, notifying, pending = {}, false, nil
    local bound = type(host.debug) == "function"
    local minimum = (host.debug and "DEBUG" or "INFO")
    if host.level ~= nil then
        minimum = logLevel(host.level)
        if not minimum then return nil, "level" end
    end
    local capacity = host.limit or 300
    local prefix = " [" .. host.addon .. "] "
    local function notify(fn, ...)
        if not fn then return end
        notifying = true
        pcall(fn, ...)
        notifying = false
    end
    function log.Entries()
        local entries = readLogOption(host.entries)
        if type(entries) ~= "table" then return nil, "entries" end
        return entries
    end
    function log.Count()
        local list, why = log.Entries()
        if not list then return nil, why end
        return #list
    end
    function log.Lines(n)
        if n ~= nil and n ~= 0 and not logLimit(n) then return nil, "limit" end
        local list, why = log.Entries()
        if not list then return nil, why end
        local lines = {}
        for i = math.max(1, #list - (n or #list) + 1), #list do
            local item = list[i]
            if type(item) == "table" then item = rawget(item, "msg") end
            if type(item) ~= "string" then return nil, "entry" end
            lines[#lines + 1] = item
        end
        return lines
    end
    function log.GetLevel()
        if bound and ranks[minimum] <= ranks.DEBUG and readLogOption(host.debug) ~= true then return "INFO" end
        return minimum
    end
    function log.SetLevel(value)
        if notifying then return nil, "busy" end
        local name = logLevel(value)
        if not name then return nil, "level" end
        minimum = name
        return log.GetLevel()
    end
    local function allowed(name)
        if ranks[name] < ranks[minimum] then return false end
        return ranks[name] > ranks.DEBUG or not bound or readLogOption(host.debug) == true
    end
    local function recording()
        return host.recording == nil or readLogOption(host.recording) == true
    end
    function log.IsEnabled(value)
        local name = value == nil and "DEBUG" or logLevel(value)
        return name ~= nil and name ~= "OFF" and allowed(name) and recording()
    end
    function log.GetLimit()
        local n = readLogOption(capacity)
        if not logLimit(n) then return nil, "limit" end
        return n
    end
    local function update(action, entry, expected)
        if notifying then return nil, "busy" end
        local list = log.Entries()
        if not list then return nil, "entries" end
        if expected and not rawequal(list, expected) then return nil, "stale" end
        local limit = log.GetLimit()
        if not limit then return nil, "limit" end
        local count = #list
        if action == "clear" then limit, pending = 0, nil end
        local drop = count + (entry and 1 or 0) - limit
        if drop > 0 then
            for i = 1, count - drop do list[i] = list[i + drop] end
            for i = count, count - drop + 1, -1 do list[i] = nil end
        elseif not entry then
            return true
        end
        if entry then list[#list + 1] = entry end
        notify(host.onChange, action)
        return true
    end
    function log.Trim() return update("trim") end
    function log.Clear() return update("clear") end
    function log.SetLimit(n)
        if type(capacity) == "function" or not logLimit(n) then return nil, "limit" end
        local old = capacity
        capacity = n
        local ok, why = log.Trim()
        if not ok then capacity = old end
        return ok, why
    end

    local function prepare(level, area, text, ...)
        if notifying then return nil, "busy" end
        if not level or level == "OFF" then return nil, "level" end
        if not allowed(level) then return false, "disabled" end
        if not labelText(area) or area:find("|",1,true) then return nil, "area" end
        if type(text) ~= "string" then return nil, "message" end
        if select("#", ...) > 0 then
            local ok, formatted = pcall(string.format, text, ...)
            if ok then text = formatted end
        end
        if not text:find("%S") or text:find("%c") then return nil, "message" end
        if level == "ERROR" or level == "FATAL" then notify(host.onError, area, text, level) end
        if not recording() then return false, "disabled" end
        local stamp = readLogOption(host.timestamp or logStamp)
        if type(stamp) ~= "string" or not stamp:match("^[0-2]%d:[0-5]%d:[0-5]%d$")
            or stamp:sub(1,2) > "23" then return nil, "timestamp" end
        local line = stamp .. prefix .. "[" .. level .. "] [" .. area .. "] " .. text
        if host.clock then
            local t = readLogOption(host.clock)
            if type(t) ~= "number" or not (t >= 0 and t < math.huge) then return nil, "clock" end
            return {t=t, msg=line}
        end
        return line
    end
    local function write(...)
        local entry, why = prepare(...)
        if not entry then return entry, why end
        return update("append", entry)
    end
    function log.Log(level, ...) return write(logLevel(level), ...) end
    function log.Trace(...) return write("TRACE", ...) end
    function log.Debug(...) return write("DEBUG", ...) end
    function log.Info(...) return write("INFO", ...) end
    function log.Warn(...) return write("WARN", ...) end
    function log.Error(...) return write("ERROR", ...) end
    function log.Fatal(...) return write("FATAL", ...) end
    function log.Add(...) return log.Debug("Log", ...) end
    log.Record, log.Failure = log.Info, log.Error

    -- Only opt in when the host owns a switch with these evidence markers.
    function log.SetDebug(on)
        if notifying then return nil, "busy" end
        if type(on) ~= "boolean" or (bound and not host.setDebug) then return nil, "setDebug" end
        -- Sample the old recording gate before a stop, but don't publish a
        -- successful stop marker until the host confirms the state change.
        local entry, why, previous
        if not on then
            entry, why = prepare("DEBUG", "Log", "debug log turned off")
            if entry then previous = log.Entries() end
        end
        if bound then
            notifying = true
            local changed = pcall(host.setDebug, on)
            notifying = false
            if not changed or readLogOption(host.debug) ~= on then return nil, "setDebug" end
        end
        if on and ranks[minimum] > ranks.DEBUG then minimum = "DEBUG"
        elseif not bound and not on and ranks[minimum] <= ranks.DEBUG then minimum = "INFO" end
        if on then entry, why = prepare("DEBUG", "Log", "debug log turned on") end
        if entry == nil then return nil, why end
        if not entry then return on end
        if not on and not previous then return nil, "entries" end
        local ok, why = update("append", entry, previous)
        if ok == nil then return nil, why end
        return on
    end

    -- Hosts register aliases, supply localized UI and issue the sole reply.
    function log.HandleCommand(input, actions)
        if notifying then return nil, "busy" end
        if type(input) ~= "string" or input:find("%c") then return nil, "usage" end
        local cmd = input:lower():match("^%s*(.-)%s*$"):gsub("%s+", " ")
        if cmd == "debug on" or cmd == "debug off" then
            local state, why = log.SetDebug(cmd == "debug on")
            if state == nil then return nil, why end
            return true, state
        end
        if cmd ~= "log" and cmd ~= "log clear" then return nil, "usage" end
        if type(actions) ~= "table" then return nil, "actions" end
        if cmd == "log" then
            if type(actions.show) ~= "function" then return nil, "show" end
            return invoke(actions.show, log)
        end
        if type(actions.confirmClear) ~= "function" then return nil, "confirmClear" end
        local list, why = log.Entries()
        if not list then return nil, why end
        local token = {}
        pending = token
        local function cancel()
            if pending == token then pending = nil end
        end
        local ok, reason = invoke(actions.confirmClear, function()
            if pending ~= token then return nil, "stale" end
            pending = nil
            return update("clear", nil, list)
        end, cancel)
        if not ok then cancel() end
        return ok, reason
    end
    return log
end

local roles = { "fill", "edge", "accent", "text", "icon" }
local function finite(n)
    return type(n)=="number" and n==n and math.abs(n)<math.huge
end

local function level(n)
    return type(n) == "number" and n >= 0 and n <= 1
end

local function paint(targets, background, text, icon, edge)
    for i, role in ipairs(roles) do
        local target = targets[role]
        if target ~= nil and type(target) ~= "function" then
            if type(target) ~= "table" or type(target.SetAlpha) ~= "function"
                or (i <= 3 and (type(target.Hide) ~= "function" or type(target.Show) ~= "function")) then
                return nil, role
            end
        end
    end
    for i, role in ipairs(roles) do
        local target = targets[role]
        if target then
            local alpha = i == 2 and edge or i <= 3 and background or i == 4 and text or icon
            if type(target) == "function" then
                if target(alpha, i <= 3 and alpha > 0) == false then return nil, role end
            elseif i > 3 then
                target:SetAlpha(alpha)
            elseif alpha == 0 then
                target:Hide()
            else
                target:SetAlpha(alpha)
                target:Show()
            end
        end
    end
    return true
end

local function channels(background,text,icon,edge)
    return level(background) and level(text) and level(icon) and (edge==nil or level(edge))
end

function lib.ApplySurface(targets, background, text, icon, edge)
    if type(targets) ~= "table" or not channels(background,text,icon,edge) then
        return nil, "surface"
    end
    local ok, result, reason = pcall(paint, targets, background, text, icon, edge)
    if not ok then return nil, result end
    return result, reason
end

-- Keep overrides on the owning controller, independent of its parent and palette.
local function bindOpacity(view,apply)
    local bg,ink,glyph,rim
    -- WoW quantizes region alpha. An invisible glyph cannot identify an action.
    local function visible(n) return n<.5/255 and 0 or n end
    local function refresh()
        if bg then apply(bg,ink,glyph,rim) end
    end
    function view.SetOpacity(...)
        if select("#",...)==0 then
            bg,ink,glyph,rim=nil,nil,nil,nil
            apply(1,1,1,nil,true)
        else
            local background,text,icon,edge=...
            if not channels(background,text,icon,edge) then return nil,"opacity" end
            bg,ink,glyph,rim=background,visible(text),visible(icon),edge
            refresh()
        end
        return true
    end
    return refresh
end

-- Saved offsets use parent units. SetPoint expects units of the moving frame.
do
    local anchors={
        TOPLEFT={0,0}, TOP={.5,0}, TOPRIGHT={1,0},
        LEFT={0,.5}, CENTER={.5,.5}, RIGHT={1,.5},
        BOTTOMLEFT={0,1}, BOTTOM={.5,1}, BOTTOMRIGHT={1,1},
    }
    local function bounds(frame,parent,point)
        local anchor=anchors[point]
        if not anchor or not frame or not parent or frame==parent then return end
        local a,b=frame:GetEffectiveScale(),parent:GetEffectiveScale()
        if not finite(a) or not finite(b) or a<=0 or b<=0 then return end
        local k=a/b
        local w,h=parent:GetWidth()-frame:GetWidth()*k,parent:GetHeight()-frame:GetHeight()*k
        if finite(w) and finite(h) and k>0 then return anchor,k,w,h end
    end

    function lib.CapturePosition(frame,parent,point)
        point=point or "CENTER"
        local a,k,w,h=bounds(frame,parent,point)
        if not a then return nil,"bounds" end
        local x,y,l,t=frame:GetLeft(),frame:GetTop(),parent:GetLeft(),parent:GetTop()
        if not (finite(x) and finite(y) and finite(l) and finite(t)) then return nil,"position" end
        return {point=point,x=x*k-l-w*a[1],y=y*k-t+h*a[2]}
    end

    function lib.FitPosition(frame,parent,saved)
        if type(saved)~="table" or not finite(saved.x) or not finite(saved.y) then return nil,"position" end
        local a,k,w,h=bounds(frame,parent,saved.point)
        if not a then return nil,"bounds" end
        -- Keep the top left reachable even if the window exceeds the screen.
        local x=math.max(0,math.min(w,saved.x+w*a[1]))-w*a[1]
        local y=h*a[2]-math.max(0,math.min(h,h*a[2]-saved.y))
        return {point=saved.point,x=x/k,y=y/k}
    end
end

function lib.NewMove(host)
    for _, key in ipairs({"owner", "locked", "preview", "stop", "candidate", "commit", "apply", "finish"}) do
        if type(host) ~= "table" or type(host[key]) ~= "function" then return nil, key end
    end
    local active, owner, busy
    local move = {}

    local function eligible(expected)
        local token = host.owner()
        if token == nil or token == false or (expected ~= nil and not rawequal(expected, token)) then
            return nil, "owner"
        end
        if host.locked() ~= false then return nil, "locked" end
        return token
    end

    local function save()
        local point = host.candidate()
        if not point then return false end
        if not eligible(owner) then return false end
        return host.commit(point, owner)
    end

    -- Keep transitions closed through every callback, including Hide during finish.
    local function close(confirm, failure)
        local ok, reason = invoke(host.stop)
        if not ok then failure = failure or reason end
        if confirm and not failure then
            ok, reason = invoke(save)
            if not ok then failure = reason end
        end
        active, owner = nil, nil
        ok, reason = invoke(host.apply)
        if not ok then failure = failure or reason end
        ok, reason = invoke(host.finish, confirm and not failure)
        if not ok then failure = failure or reason end
        busy = false
        if failure then return nil, failure end
        return true
    end

    function move.Begin()
        if busy then return nil, "busy" end
        busy = true
        local ok, token, why = pcall(eligible, owner)
        if not ok or not token then
            local reason = why or token or "owner"
            if active then return close(false, reason) end
            busy = false
            return nil, reason
        end
        if not active then
            active, owner = {}, token
            local started, err = invoke(host.preview, active)
            if not started then return close(false, err) end
        end
        busy = false
        return active
    end

    local function complete(session, confirm)
        if busy or not active or not rawequal(session, active) then return nil, "inactive" end
        busy = true
        return close(confirm)
    end

    function move.Done(session) return complete(session, true) end
    function move.Cancel(session) return complete(session, false) end
    return move
end

local function validText(s)
    return type(s) == "string" and s:find("%S") and not s:find("%z")
end

local function validCloseStyle(style)
    return style==nil or style=="slate" or style=="blizzard" or style=="glyph"
end

local acquireCopyFrame, palettes, nativeCopy
local gallery={}
-- What a window can ask for next to its close button. See NewTitleControls.
function gallery.controls(host)
    local c=host.controls
    if c==nil then return true end
    if type(c)~="table" or c.close~=nil then return false end
    local n=0
    for _,name in ipairs({"settings","more"}) do
        if c[name]~=nil and type(c[name])~="function" then return false end
        if c[name] then n=n+1 end
    end
    if c.lock~=nil and (type(c.lock)~="table" or type(c.lock.get)~="function" or type(c.lock.set)~="function") then return false end
    return (n>0 or c.lock~=nil) and (c.titles==nil or type(c.titles)=="table")
end
function gallery.titleControls(frame,host,close,settings)
    local c,titles=host.controls,{}
    for name,text in pairs(c.titles or {}) do titles[name]=text end
    -- A side window can already have a settings button of its own.
    if settings and not c.settings then titles.settings=titles.settings or settings.title end
    return assert(lib.NewTitleControls(frame,{close=close,settings=c.settings or settings and settings.run,more=c.more,lock=c.lock,titles=titles}))
end
local function copyContent(kind,title,text,hint)
    if kind ~= "diagnostics" and kind ~= "export" and kind ~= "quick" then return nil,"kind" end
    if not validText(title) or not validText(hint)
        or type(text) ~= "string" or text:find("%z")
        or (kind == "quick" and text:find("[\r\n]")) then return nil,"content" end
    return true
end
-- Retain one controller per copy slot. Older callers supply their own AceGUI.
-- No GUI lookup, report generation or fallback output at library load time.
function lib.NewCopyWindow(gui,options)
    if options~=nil and type(options)~="table" then return nil,"options" end
    local closeStyle=options and options.closeStyle
    if not validCloseStyle(closeStyle) then return nil,"closeStyle" end
    local style=options and options.buttonStyle
    if style==nil then style="steel" end
    if not palettes[style] then return nil,"buttonStyle" end
    if options and options.rgb~=nil and not gallery.rgb(options.rgb) then return nil,"rgb" end
    if options and options.native==true then
        if gui~=nil or (options.closed~=nil and type(options.closed)~="function") then return nil,"options" end
        if options.selectTitle~=nil and not validText(options.selectTitle) then return nil,"selectTitle" end
        if options.compactActions~=nil and type(options.compactActions)~="boolean" then return nil,"compactActions" end
        if options.style~=nil and not skin.valid(options.style) then return nil,"style" end
        return nativeCopy(style,options.closed,options.selectTitle,options.compactActions,closeStyle,options.rgb,options.style)
    end
    if options and options.rgb~=nil then return nil,"rgb" end
    if type(gui) ~= "table" or type(gui.Create) ~= "function" or type(gui.Release) ~= "function" then
        return nil, "AceGUI"
    end
    local active, busy
    local copy = {}

    local function release(view)
        active = nil -- AceGUI:Release hides the frame, which fires OnClose again.
        local failure
        local function attempt(fn, ...)
            local ok, err = pcall(fn, ...)
            if not ok then failure = failure or err or "cleanup" end
        end
        for event, original in pairs(view.scripts) do
            attempt(view.edit.SetScript, view.edit, event, original or nil)
        end
        if view.edit and view.edit.ClearFocus then attempt(view.edit.ClearFocus,view.edit) end
        if view.box then
            attempt(view.box.SetText, view.box, "")
            -- AddChild inserts before layout. A failed layout can still own the box.
            local children = view.frame.children or {}
            if children[1] ~= view.box then attempt(gui.Release, gui, view.box) end
        end
        if view.frame then attempt(gui.Release, gui, view.frame) end
        if failure then return nil, failure end
        return true
    end

    function copy.Close()
        if busy then return nil, "busy" end
        if not active then return true end
        busy = true
        local ok, err = release(active)
        busy = false
        return ok, err
    end

    local function open(view, kind, title, text, hint)
        local quick = kind == "quick"
        local frame = assert(acquireCopyFrame(gui,closeStyle), "Frame")
        view.frame = frame
        frame:SetTitle(title)
        frame:SetStatusText(hint)
        if frame.Present then frame:Present(style,quick)
        else
            frame:SetWidth(quick and 440 or 640)
            frame:SetHeight(quick and 200 or 460)
        end
        frame:SetLayout("Fill")
        local function close()
            if active == view then copy.Close() end
        end
        frame:SetCallback("OnClose", close)

        local box = assert(gui:Create(quick and "EditBox" or "MultiLineEditBox"), "copy box")
        view.box = box
        box:SetLabel("")
        box:DisableButton(true)
        box:SetMaxLetters(0)
        box:SetText(text)
        assert(box:GetText() == text, "incomplete text")
        frame:AddChild(box)

        -- Ace's two edit widgets have different field names. Lease their scripts
        -- instead of permanent hooks so reused widgets never keep host data.
        local edit = assert(box.editBox or box.editbox, "edit control")
        view.edit = edit
        local function bind(event, fn)
            view.scripts[event] = edit:GetScript(event) or false
            edit:SetScript(event, fn)
        end
        bind("OnEscapePressed", close)
        if quick then bind("OnEnterPressed", close) end
        local function restore()
            if box:GetText() == text then return true end
            box:SetText(text)
            box:HighlightText()
            return box:GetText() == text
        end
        bind("OnTextChanged", function()
            if active ~= view or busy then return end
            busy = true
            local ok, restored = pcall(restore)
            busy = false
            if not ok or not restored then copy.Close() end
        end)
        box:SetFocus()
        box:HighlightText()
    end

    function copy.Show(kind, title, text, hint)
        if busy then return nil, "busy" end
        local valid,why=copyContent(kind,title,text,hint)
        if not valid then return nil,why end
        local closed, reason = copy.Close()
        if not closed then return nil, reason end
        busy = true
        active = {scripts = {}}
        local ok, err = pcall(open, active, kind, title, text, hint)
        if not ok then release(active) end
        busy = false
        if not ok then return nil, err or "open" end
        return true
    end
    return copy
end

-- The caller owns the parent, localized strings, profile and lifetime.
local function label(frame, font, text, x, y, width, family)
    local region = frame:CreateFontString(nil, "OVERLAY", skin.face(frame,family,font))
    skin.dress(region,font)
    region:SetPoint("TOPLEFT", frame, "TOPLEFT", x, -y)
    region:SetWidth(width)
    region:SetJustifyH("LEFT")
    region:SetWordWrap(true)
    region:SetText(text)
    return region
end

local function color(frame, r, g, b, alpha)
    local region = frame:CreateTexture(nil, "BACKGROUND")
    skin.take(region,frame,r,g,b)
    region:SetColorTexture(r, g, b, alpha)
    region:SetAllPoints(frame)
    return region
end

-- A provider can serve many unrelated addons. Only walk the creating frame's
-- ancestors. A root binds future commands, never other addons or existing UI.
palettes = {
    steel={edge={.56,.61,.66},top={.28,.32,.38},bottom={.11,.14,.18},ink={1,.95,.86}},
    outline={edge={.76,.60,.33},top={.065,.055,.04},bottom={.065,.055,.04},ink={1,.92,.76}},
    gold={edge={.93,.8,.53},top={.92,.79,.51},bottom={.79,.60,.31},ink={.16,.1,.025}},
}
-- List the themes that one addon offers and read its saved choice. The themes of an addon
-- stay in that addon. An unknown saved choice gives the default look and stays saved.
function lib.NewThemes(o)
    if type(o)~="table" or type(o.get)~="function" or type(o.set)~="function" then return nil,"themes" end
    local strings=o.strings
    if strings==nil then strings={} end
    if type(strings)~="table" then return nil,"strings" end
    if o.applied~=nil and type(o.applied)~="function" then return nil,"applied" end
    for _,name in ipairs({"title","help","classic","applying"}) do
        if strings[name]~=nil and not validText(strings[name]) then return nil,"strings" end
    end
    for _,theme in ipairs(skin.themes) do
        if strings[theme.id]~=nil and not validText(strings[theme.id]) then return nil,"strings" end
    end
    if o.themes~=nil and type(o.themes)~="table" then return nil,"themes" end
    if o.look~=nil and type(o.look)~="function" then return nil,"look" end
    if o.id~=nil and not validText(o.id) then return nil,"id" end
    if o.addon~=nil and not validText(o.addon) then return nil,"addon" end
    if o.saved~=nil and type(o.saved)~="table" then return nil,"saved" end
    local v={choices={{id="classic",title=strings.classic or "LTT Classic"}}}
    local known={classic=false}
    local function add(id,title,style)
        known[id]=style
        v.choices[#v.choices+1]={id=id,title=title}
    end
    if o.builtin~=false then
        for _,theme in ipairs(skin.themes) do add(theme.id,strings[theme.id] or theme.title,skin.copy(theme.style)) end
    end
    for _,theme in ipairs(o.themes or {}) do
        local style=type(theme)=="table" and skin.copy(theme.style)
        if not style or not validText(theme.id) or not validText(theme.title) or known[theme.id]~=nil
            or skin.themes[theme.id] then
            return nil,"theme"
        end
        add(theme.id,theme.title,style)
    end
    local themed,covers,waiting,turn=weak(),weak(),false,0
    local painted -- what applied() got last
    -- With an id, a saved table and a look table, the player can join the theme of all compatible addons.
    local function mine()
        local t=o.look and o.look()
        return type(t)=="table" and t or nil
    end
    -- look.shared is true for the shared theme and false after the player chose the addon's own one.
    -- Without a choice, such as on a new profile or character, an addon with the default look follows a shared theme.
    local shared=o.id and o.saved and o.look and skin.shared.Join({id=o.id,title=o.addon or o.id,saved=o.saved,
        refresh=function() v.Refresh() end,follow=function()
            local t=mine()
            if t then t.shared=true end
        end})
    local function ownTheme()
        local id=o.get()
        return id~=nil and known[id]~=nil and id or "classic"
    end
    function v.Joined()
        local t=shared and mine()
        if not t then return false end
        if t.shared~=nil then return t.shared==true end
        -- A theme or look from an older version is the player's own choice too.
        for name in pairs(skin.lookFields) do if t[name]~=nil then return false end end
        return ownTheme()=="classic" and shared.Get("changed")~=nil
    end
    function v.Selected()
        if not v.Joined() then return ownTheme() end
        local id=shared.Get("theme")
        return id~=nil and (known[id]~=nil or skin.themes[id]~=nil) and id or "classic"
    end
    -- all=true reads and changes the look of all compatible addons, false the addon's own one.
    -- Without it, use the one that shows now.
    function v.Look(all)
        if all==nil then all=v.Joined() end
        if all and not shared then return nil,"shared" end
        local t,look=mine() or {},{}
        for name in pairs(skin.lookFields) do
            local value
            if all then value=shared.Get(name) else value=t[name] end
            if value~=nil and skin.lookFields[name](value) then look[name]=name=="color" and {value[1],value[2],value[3]} or value end
        end
        if all then look.theme=shared.Get("theme") or "classic" else look.theme=ownTheme() end
        return look
    end
    -- Copy the fields that are good. The game can hide a table or a value from addons.
    local function readLook(fields,clears)
        local secret=skin.sync.secret
        if secret(fields) then return nil,"protected" end
        if type(fields)~="table" then return nil,"fields" end
        local clean={}
        for name,good in pairs(skin.lookFields) do
            local value=fields[name]
            if secret(value) then return nil,"protected" end
            if name=="color" and type(value)=="table" then
                for i=1,3 do if secret(value[i]) then return nil,"protected" end end
            end
            if value~=nil and not (clears and value==false) and not good(value) then return nil,name end
            if name=="color" and value then value={value[1],value[2],value[3]} end
            clean[name]=value
        end
        return clean
    end
    local moving -- Migrate moves old values. That is not a new choice of the player.
    function v.SetLook(fields,all)
        if all==nil then all=v.Joined() end
        local clean,why=readLook(fields,true)
        if not clean then return nil,why end
        local t=mine()
        if all and not shared then return nil,"shared" end
        if not all and not t then return nil,"look" end
        if all then
            return shared.Set(clean,not v.Joined())
        end
        -- Before the change: clearing the last own value must not let the shared theme in.
        if next(clean) and not moving and t.shared==nil then t.shared=false end
        for name,value in pairs(clean) do t[name]=value or nil end
        v.Refresh()
        skin.shared.Redraw()
        return true
    end
    -- Take over the size and opacity that the player set in an older version of the addon, once for each look table.
    function v.Migrate(old)
        local t=mine()
        if not t then return nil,"look" end
        local fields,why={},nil
        if old~=nil then fields,why=readLook(old) end
        if not fields then return nil,why end
        if t.migrated then return false,"migrated" end
        t.migrated=true
        for name in pairs(skin.lookFields) do if t[name]~=nil then fields[name]=nil end end
        moving=true
        local ok,reason=v.SetLook(fields,false)
        moving=nil
        return ok,reason
    end
    function v.Join(on)
        local t=mine()
        if not shared then return nil,"shared" end
        if not t then return nil,"look" end
        t.shared=on and true or false
        v.Refresh()
        skin.shared.Redraw()
        return true
    end
    -- What a window shows: the theme, then the player's own changes to it.
    local function showing(id)
        if not o.look then return id end
        local look,parts=v.Look(),{id}
        for _,name in ipairs({"opacity","textOpacity","iconOpacity","scale"}) do parts[#parts+1]=tostring(look[name] or "") end
        parts[#parts+1]=look.color and table.concat(look.color,",") or ""
        parts=table.concat(parts,"\n")
        return parts==id.."\n\n\n\n\n" and id or parts
    end
    -- Windows made with this style change with the theme.
    -- {look=false} leaves out opacity and size, for a panel that has its own settings for them.
    function v.Style(options)
        local plain=type(options)=="table" and options.look==false
        local id=v.Selected()
        local style=skin.copy(known[id] or skin.themes[id] or {})
        if o.look then
            local look=v.Look()
            if look.color then style.surface,style["surface.panel.fill"]=look.color,look.color end
            style.look=not plain and look or nil
            style=skin.copy(style)
        end
        skin.themed[style]={id=showing(id),roots=themed,style=function() return v.Style(options) end}
        return style
    end
    -- Show the saved theme on every window made with Style(). Lock the open ones while they change.
    function v.Refresh()
        if waiting then return true end
        local id,stale=v.Selected(),{}
        local want=showing(id)
        for frame,shown in pairs(themed) do if shown~=want then stale[#stale+1]=frame end end
        -- An addon with a look can have only panels that it draws itself.
        if #stale==0 and not (o.look and o.applied and painted~=want) then return true end
        for _,frame in ipairs(stale) do
            -- A small change of the look needs no cover, so the player sees it while the slider moves.
            local shown=themed[frame]
            if frame:IsVisible() and (type(shown)~="string" or shown:match("^[^\n]*")~=id) then
                covers[frame]=covers[frame] or lib.NewLoading(frame,{text=strings.applying or "Applying theme"})
                covers[frame].Open()
            end
        end
        waiting,turn=true,turn+1
        local mine=turn
        -- Let the game draw the popup first.
        C_Timer.After(.05,function()
            waiting=false
            C_Timer.After(.4,function()
                if turn==mine then for _,cover in pairs(covers) do cover.Close() end end
            end)
            local failed
            local function try(run)
                local ok,why=pcall(run)
                if not ok then failed=failed or why or "theme" end
            end
            try(function()
                local now=showing(v.Selected())
                for _,frame in ipairs(stale) do
                    -- The host can give a window another style while this waits.
                    if themed[frame]~=nil and themed[frame]~=now then
                        try(function()
                            -- A window that fails tries again with the next choice.
                            local from=styles[frame] and skin.themed[styles[frame]]
                            themed[frame],styles[frame]=false,(from and from.style or v.Style)()
                            skin.restyle(frame)
                            skin.fit(frame)
                            if skin.redraw[frame] then skin.redraw[frame]() end
                            themed[frame]=now
                        end)
                    end
                end
            end)
            if o.applied and not failed then
                try(function()
                    painted=showing(v.Selected())
                    o.applied(v.Style())
                end)
            end
            if failed then error(failed,0) end
        end)
        return true
    end
    function v.Select(id)
        if id==nil or known[id]==nil then return nil,"theme" end
        local ok,why=o.set(id)
        -- A theme that the player picks for this addon ends the shared one here.
        if ok~=false and mine() then mine().shared=false end
        if ok~=false then v.Refresh() end
        return ok,why
    end
    function v.SelectShared(id)
        if not shared then return nil,"shared" end
        if id~="classic" and not skin.themes[id] then return nil,"theme" end
        return shared.Set({theme=id},not v.Joined())
    end
    function v.NewSettings(parent,reflow,options) return skin.themeSettings(v,o,known,shared,parent,reflow,options) end
    function v.SettingsTab(tab)
        return gallery.settingsTab(tab,"theme","Theme",function(parent,reflow,strings)
            return v.NewSettings(parent,reflow,{strings=strings})
        end,function() return o.addon or o.id or "" end)
    end
    function v.Field()
        return {kind="choice",title=strings.title or "Theme",help=strings.help or "Changes the colors of this addon.",
            choices=v.choices,get=v.Selected,set=v.Select,validate=function(id)
                -- A saved theme that is gone already shows as Classic. Save the player's own choice.
                local saved=o.get()
                if id~="classic" or saved==nil or known[saved]~=nil then return true end
                local ok,why=o.set(id)
                return ok~=false,why
            end}
    end
    return v
end

function lib.SetStyle(root,style)
    if type(root)~="table" or root==UIParent or type(root.GetParent)~="function" then return nil,"parent" end
    if style~=nil and not skin.valid(style) then return nil,"style" end
    skin.put(root,style)
    skin.fit(root)
    return true
end

function lib.SetButtonStyle(root,style)
    if type(root)~="table" or root==UIParent or type(root.GetParent)~="function" then return nil,"parent" end
    if style~=nil and not palettes[style] then return nil,"buttonStyle" end
    roots[root]=style
    return true
end

local function inheritedStyle(frame)
    while frame and frame~=UIParent do
        if roots[frame] then return roots[frame] end
        frame=frame.GetParent and frame:GetParent()
    end
    return "steel"
end

-- Keep the click target full-sized while confining feedback to the glyph.
local function iconLine(b,layer,width,focus)
    local line=b:CreateTexture(nil,layer)
    if focus then
        line:SetColorTexture(skin.tone(line,"focus","focus.ring.line",.635,.886,1,1))
        line:SetPoint("TOP",0,-1)
    else
        line:SetColorTexture(skin.tone(line,"state","command.icon.hover",1,.82,.47,1))
        line:SetPoint("BOTTOM",0,1)
    end
    line:SetSize(width,2)
    return line
end

-- Keep focus independent of hover, selection and the button's palette.
-- Allocate only on first keyboard use. The dark keyline also works on gold.
local function ring(b,shown)
    if shown and not b.focusRing then
        b.focusRing={}
        for inset=0,1 do
            for i,side in ipairs({"TOP","BOTTOM","LEFT","RIGHT"}) do
                local t=b:CreateTexture(nil,"OVERLAY",nil,5+inset)
                if inset==0 then t:SetColorTexture(.03,.06,.09,1)
                else t:SetColorTexture(.635,.886,1,1) end
                local d=i%2==1 and inset or -inset
                if i<=2 then
                    t:SetPoint(side.."LEFT",inset,-d)
                    t:SetPoint(side.."RIGHT",-inset,-d)
                    t:SetHeight(4-2*inset)
                else
                    t:SetPoint("TOP"..side,d,-inset)
                    t:SetPoint("BOTTOM"..side,d,inset)
                    t:SetWidth(4-2*inset)
                end
                table.insert(b.focusRing,t)
            end
        end
    end
    if b.focusRing then for _,t in ipairs(b.focusRing) do t:SetShown(shown) end end
end
-- A style recolors the finished ring, so the default ring above stays as it is.
do
    local draw=ring
    function ring(b,shown)
        local first=shown and not b.focusRing
        draw(b,shown)
        if not first then return end
        local function paint()
            for i,t in ipairs(b.focusRing) do
                if i<=4 then t:SetColorTexture(skin.tone(t,nil,"focus.ring.outline",.03,.06,.09,1))
                else t:SetColorTexture(skin.tone(t,"focus","focus.ring.line",.635,.886,1,1)) end
            end
        end
        skin.redo[b.focusRing[1]]=paint
        if skin.of(b) then paint() end
    end
end

local function clearFocus()
    if focusState.release then focusState.release() end
end
local function takeFocus(b,release)
    clearFocus()
    focusState.release,focusState.target=release,b
    if not b.focusRing then
        local function lost()
            if focusState.target==b then clearFocus() end
        end
        b:HookScript("OnHide",lost)
        b:HookScript("OnDisable",lost)
        b:HookScript("OnEvent",function(_,event)
            if event=="PLAYER_REGEN_DISABLED" then lost() end
        end)
        if b.bareIcon then b.focusRing={iconLine(b,"OVERLAY",20,true)} end
    end
    b:RegisterEvent("PLAYER_REGEN_DISABLED")
    ring(b,true)
end
local function dropFocus(b,release)
    if focusState.release==release then focusState.release,focusState.target=nil,nil end
    b:UnregisterEvent("PLAYER_REGEN_DISABLED")
    ring(b,false)
end

local blockedFace={edge={.322,.357,.4},top={.141,.157,.18},ink={.702,.733,.78}}
local recessedFace={edge={.345,.435,.486},rim={.024,.043,.059},top={.051,.075,.094},ink={.792,.914,.937}}
skin.recessed,skin.palettes=recessedFace,palettes
local function paintCommand(b,style,blocked)
    local face=blocked and blockedFace or b.emphasis=="secondary" and recessedFace or palettes[style]
    -- An Ace button lends its face, which is not a frame. Its fill knows the button.
    local p=skin.command(b.GetParent and b or b.fill,face,blocked and "disabled" or face==recessedFace and "secondary" or skin.commands[style])
    b.buttonStyle=style
    b.blocked=not not blocked
    if b.primary then b.primary:SetShown(not blocked) end
    if style=="steel" then b.hover:SetColorTexture(skin.tone(b.hover,"state","command.standard.hover",.64,.85,1,.21))
    else b.hover:SetColorTexture(skin.tone(b.hover,"state","command.prominent-subtle.hover",1,.88,.64,.16)) end
    b.hover:SetShown(not blocked)
    local fill=b.fill
    if face==recessedFace then
        -- Clear the previous raised or disabled gradient on reuse.
        if fill.SetVertexColor then fill:SetVertexColor(1,1,1,1) end
        fill:SetColorTexture(unpack(p.top))
    elseif fill.SetGradient and CreateColor then
        fill:SetColorTexture(1,1,1,1)
        fill:SetGradient("VERTICAL",CreateColor(unpack(p.bottom or p.top)),CreateColor(unpack(p.top)))
    else fill:SetColorTexture(unpack(p.top)) end
    for i,edge in ipairs(b.edges) do
        local boost=i==1 and not blocked and not p.rim and style~="outline" and .18 or 0
        local rgb=i==1 and p.rim or p.edge
        edge:SetColorTexture(math.min(1,rgb[1]+boost),math.min(1,rgb[2]+boost),math.min(1,rgb[3]+boost),rgb[4] or 1)
    end
    local ink=p.ink
    if b.lightInk and (face==palettes.gold or p~=face) then
        -- The face is almost clear, so the label sits on the surface.
        local own=p~=face and skin.of(b.fill)
        ink=own and skin.ink(own.surface or {.055,.059,.067}) or palettes.steel.ink
    end
    if b.title then b.title:SetTextColor(unpack(ink)) end
    if b.title and b.GetParent and (p~=face or b.flat) then
        b.flat=p~=face and light(ink)<.18
        b.title:SetShadowOffset(b.flat and 0 or 1,b.flat and 0 or -1)
    end
end

function skin.button(b)
    -- An Ace button lends its face again when its page draws.
    if b.GetParent and b.buttonStyle then paintCommand(b,b.buttonStyle,b.blocked) end
end

local function updateCommand(b)
    local blocked=not b:IsEnabled()
    if b.blocked~=blocked then paintCommand(b,b.buttonStyle,blocked) end
end

local function borderLines(frame,borrowed)
    local lines={}
    for i,side in ipairs({"TOP","BOTTOM","LEFT","RIGHT"}) do
        local edge=frame:CreateTexture(nil,borrowed and "ARTWORK" or "BORDER",nil,2)
        if i<=2 then
            edge:SetPoint(side.."LEFT")
            edge:SetPoint(side.."RIGHT")
            edge:SetHeight(1)
        else
            edge:SetPoint("TOP"..side)
            edge:SetPoint("BOTTOM"..side)
            edge:SetWidth(1)
        end
        lines[i]=edge
    end
    return lines
end

local function commandFace(b,parent,borrowed)
    local frame=borrowed or b
    b.fill=b.fill or color(frame,1,1,1,1)
    b.edges=borderLines(frame,borrowed)
    b.hover=frame:CreateTexture(nil,"HIGHLIGHT")
    b.hover:SetAllPoints()
    if borrowed then return end
    b:SetScript("OnDisable",updateCommand)
    b:SetScript("OnEnable",updateCommand)
    if b.SetPushedTexture then
        local pushed=b:CreateTexture(nil,"BORDER")
        pushed:SetAllPoints()
        pushed:SetColorTexture(skin.tone(pushed,"state","command.any.pressed",0,0,0,.22))
        b:SetPushedTexture(pushed)
    end
    skin.buttons[b]=skin.button
    paintCommand(b,inheritedStyle(parent))
end

local function textButton(parent)
    local b=CreateFrame("Button",nil,parent)
    b.title=label(b,"GameFontHighlight","",0,0,0,"command")
    b.title:SetPoint("BOTTOMRIGHT")
    b.title:SetJustifyH("CENTER")
    b:SetFontString(b.title)
    commandFace(b,parent)
    return b
end


local function stripe(frame)
    local region = frame:CreateTexture(nil, "ARTWORK")
    region:SetColorTexture(skin.tone(region,"selection","selection.any.stripe",0.95, 0.75, 0.35, 1))
    region:SetPoint("TOPLEFT", frame, "TOPLEFT", 1, -4)
    region:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 1, 4)
    region:SetWidth(3)
    return region
end

local function atLeast(w, minimum)
    return type(w) == "number" and w >= minimum and w < math.huge
end

-- IDs are stable host keys. Selection is always read back after the host acts.
local function buttons(parent, width, entries, read, choose, cards)
    local group = {buttons={}, height=0}
    function group.Refresh()
        local selected = read()
        for id, button in pairs(group.buttons) do
            button.mark:SetShown(id == selected)
            button.selected:SetShown(id == selected)
            if id == selected then
                button.title:SetTextColor(skin.tone(button.title,"selection","choice.row.selected-text",1,.87,.6))
            else button.title:SetTextColor(skin.tone(button.title,"text","choice.row.text",1,1,1)) end
        end
    end
    for _, entry in ipairs(entries) do
        local id = entry.id
        local button = CreateFrame("Button", nil, parent)
        group.buttons[id] = button
        button:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, -group.height)
        button:SetWidth(width)
        color(button,skin.tone(button,"row","choice.row.fill",0.10, 0.10, 0.12, 1))
        button.selected = color(button,skin.tone(button,"selection","choice.row.selected",0.30, 0.22, 0.12, 1))
        button.selected:SetDrawLayer("BORDER")
        button.mark = stripe(button)
        button:SetHighlightTexture(skin.media(button,"highlight","choice.media.hover","Interface/Buttons/UI-Listbox-Highlight2"), "ADD")
        button.title = label(button, "GameFontNormal", entry.title, 12, 10, width-24,"choice")
        local height = button.title:GetStringHeight()+20
        if cards then
            button.description = label(button, "GameFontHighlightSmall", entry.description, 12, height-2, width-24,"choice")
            height = math.max(68, height+button.description:GetStringHeight()+12)
        end
        button:SetHeight(height)
        group.height = group.height+height+8
        button:SetScript("OnClick", function()
            local ok, err = pcall(choose, id)
            group.Refresh()
            if not ok then error(err, 0) end
        end)
    end
    group.Refresh()
    return group
end

local function entriesValid(entries, field)
    if type(entries) ~= "table" or #entries == 0 then return false end
    local seen = {}
    for i = 1, #entries do
        local item = entries[i]
        if type(item) ~= "table" or not validText(item.id) or seen[item.id]
            or not validText(item.title) or (field and not validText(item[field])) then return false end
        seen[item.id] = true
    end
    return true
end

function lib.NewChoices(parent, width, entries, read, choose)
    if not parent or not atLeast(width, 120) or not entriesValid(entries, "description")
        or type(read) ~= "function" or type(choose) ~= "function" then return nil, "choices" end
    return buttons(parent, width, entries, read, choose, true)
end

local function orderedPages(pages,order)
    local ordered, reserved = {}, {}
    if order=="given" then
        for i,page in ipairs(pages) do ordered[i]=page end
        return ordered,#ordered+1,reserved
    end
    for _,page in ipairs(pages) do
        local id = page.id
        if id=="home" or id=="advanced" or id=="profiles" or id=="about" then
            reserved[id] = page
        else
            ordered[#ordered+1] = page
        end
    end
    if reserved.home then table.insert(ordered,1,reserved.home) end
    local firstAddon = #ordered+1
    for _,id in ipairs({"advanced","profiles","about"}) do
        if reserved[id] then ordered[#ordered+1] = reserved[id] end
    end
    return ordered,firstAddon,reserved
end

function lib.NewSettings(parent, width, pages, order)
    if order~=nil and order~="given" then return nil,"pageOrder" end
    if not parent or not atLeast(width, 400) or not entriesValid(pages, "scope") then
        return nil, "settings"
    end
    pages = orderedPages(pages,order)
    local view = {content={}, width=width-192}
    local panes, current = {}, pages[1].id
    local nav = CreateFrame("Frame", nil, parent)
    nav:SetPoint("TOPLEFT")
    nav:SetPoint("BOTTOMLEFT")
    nav:SetWidth(160)
    color(nav,skin.tone(nav,"surface","settings.legacy.navigation",0.06, 0.06, 0.08, 1))
    for _, page in ipairs(pages) do
        local pane = CreateFrame("Frame", nil, parent)
        panes[page.id] = pane
        pane:SetPoint("TOPLEFT", parent, "TOPLEFT", 168, 0)
        pane:SetPoint("BOTTOMRIGHT")
        color(pane,skin.tone(pane,"surface","settings.legacy.page",0, 0, 0, 0.8))
        local title = label(pane, "GameFontHighlightLarge", page.title, 12, 12, view.width,"settings")
        local y = 20+title:GetStringHeight()
        local scope = label(pane, "GameFontHighlightSmall", page.scope, 12, y, view.width,"settings")
        local content = CreateFrame("Frame", nil, pane)
        content:SetPoint("TOPLEFT", pane, "TOPLEFT", 12, -y-scope:GetStringHeight()-12)
        content:SetPoint("BOTTOMRIGHT", pane, "BOTTOMRIGHT", -12, 12)
        view.content[page.id] = content
        pane:SetShown(page.id == current)
    end
    function view.Select(id)
        if not panes[id] then return nil, "page" end
        current = id
        for key, pane in pairs(panes) do pane:SetShown(key == id) end
        view.tree.Refresh()
        return true
    end
    view.tree = buttons(nav, 160, pages, function() return current end, view.Select, false)
    return view
end

-- Allocate one stack per host anchor. Render snapshots, never schedule expiry here.
local function rgb(c)
    return type(c)=="table" and level(c[1]) and level(c[2]) and level(c[3])
end

local function toastItem(item)
    return type(item)=="table" and validText(item.text or item.title)
        and (item.subtitle==nil or validText(item.subtitle))
        and (item.icon==nil or validText(item.icon) or atLeast(item.icon,1))
        and (item.accent==nil or rgb(item.accent))
end

function lib.NewToastStack(parent, width, capacity)
    if not parent or not atLeast(width, 120) or not atLeast(capacity, 1)
        or capacity%1 ~= 0 then return nil, "stack" end
    local stack = {rows={}, height=0}
    local function create(index)
        local frame = CreateFrame("Frame", nil, parent)
        frame:SetWidth(width)
        if index == 1 then frame:SetPoint("TOPLEFT")
        else frame:SetPoint("TOPLEFT", stack.rows[index-1], "BOTTOMLEFT", 0, -8) end
        frame.fill = color(frame,skin.tone(frame,"surface","toast.panel.fill",0, 0, 0, 1))
        frame.accent = stripe(frame)
        frame.icon = frame:CreateTexture(nil, "ARTWORK")
        frame.icon:SetPoint("LEFT", frame, "LEFT", 8, 0)
        frame.icon:SetSize(28, 28)
        frame.message = label(frame, "GameFontHighlight", "", 8, 8, width-16,"toast")
        frame.targets = {fill=frame.fill, text=frame.message, icon=frame.icon}
        stack.rows[index] = frame
        return frame
    end
    function stack.SetWidth(w)
        if not atLeast(w,120) then return nil,"width" end
        width=w
        for _,row in ipairs(stack.rows) do row:SetWidth(w) end
        return true
    end
    function stack.Render(items, background, text, icon, style)
        local scale=1
        local tint
        if style~=nil then
            if type(style)~="table" then return nil,"style" end
            scale,tint=style.scale or 1,style.color
            if (style.titleColor and not rgb(style.titleColor)) or (style.subtitleColor and not rgb(style.subtitleColor))
                or (style.accent and not rgb(style.accent)) then return nil,"style" end
            if not atLeast(scale,.001) or width/scale<60 or (tint~=nil and
                (type(tint)~="table" or not level(tint[1]) or not level(tint[2]) or not level(tint[3]))) then
                return nil,"style"
            end
        end
        if type(items) ~= "table" or #items > capacity or not (level(background) and level(text)
            and level(icon)) then return nil, "stack" end
        for i = 1, #items do
            local item = items[i]
            if not toastItem(item) then return nil,"item" end
        end
        local height = 0
        for i, item in ipairs(items) do
            local row = stack.rows[i] or create(i)
            if style or row.styled then
                row:SetScale(scale)
                row:SetWidth(width/scale)
                if tint then
                    skin.marks[row.fill]=nil
                    row.fill:SetColorTexture(tint[1],tint[2],tint[3],1)
                else row.fill:SetColorTexture(skin.tone(row.fill,"surface","toast.panel.fill",0,0,0,1)) end
                row.styled=style~=nil
            end
            row.icon:SetTexture(item.icon)
            row.icon:SetShown(item.icon ~= nil)
            row.accent:Hide()
            row.targets.accent = nil
            local accent=item.accent or (style and style.accent)
            if accent then
                skin.marks[row.accent]=nil
                row.accent:SetColorTexture(accent[1],accent[2],accent[3],1)
                row.targets.accent = row.accent
            end
            local x = item.icon and 44 or 8
            row.message:ClearAllPoints()
            row.message:SetPoint("TOPLEFT", row, "TOPLEFT", x, -8)
            row.message:SetWidth(width/scale-x-8)
            local opts=style or {}
            if item.subtitle or opts.titleFont or opts.titleColor or row.subtitle or skin.of(row) then
                row.subtitle=row.subtitle or label(row,"GameFontHighlightSmall","",0,0,100,"toast")
                row.message:SetFontObject(opts.titleFont or skin.face(row.message,"toast","GameFontHighlight"))
                row.message:SetTextColor(unpack(opts.titleColor or {skin.tone(row.message,"heading","toast.panel.title",1,1,1)}))
                row.subtitle:Hide()
            end
            row.message:SetText(item.text or item.title)
            local lines=row.message:GetStringHeight()
            if item.subtitle then
                local sub=row.subtitle
                sub:SetFontObject(opts.subtitleFont or skin.face(sub,"toast","GameFontHighlightSmall"))
                sub:SetTextColor(unpack(opts.subtitleColor or {skin.tone(sub,"muted","toast.panel.subtitle",.8,.8,.8)}))
                sub:SetAlpha(text)
                sub:ClearAllPoints()
                sub:SetPoint("TOPLEFT",x,-11-lines)
                sub:SetWidth(width/scale-x-8)
                sub:SetText(item.subtitle)
                sub:Show()
                lines=lines+3+sub:GetStringHeight()
            end
            local h = math.max(item.icon and 44 or 32, lines+16)
            row:SetHeight(h)
            local ok, reason = lib.ApplySurface(row.targets, background, text, icon)
            if not ok then return nil, reason end
            row:Show()
            height = height+(h+(i > 1 and 8 or 0))*scale
        end
        for i = #items+1, #stack.rows do
            local row = stack.rows[i]
            row:Hide()
            row.message:SetText("")
            if row.subtitle then row.subtitle:SetText(""); row.subtitle:Hide() end
            row.icon:SetTexture(nil)
        end
        stack.height = height
        return true
    end
    return stack
end

-- Read LibStub afresh on every About refresh and export. Embedded metadata
-- belongs to the requesting addon, never to the winning library table.
function lib.LibraryVersions(pins)
    if type(pins) ~= "table" or #pins == 0 then return nil, "pins" end
    local rows, seen = {}, {}
    for i = 1, #pins do
        local pin = pins[i]
        if type(pin) ~= "table" or not validText(pin.major) or seen[pin.major]
            or not atLeast(pin.minor, 0) or pin.minor%1 ~= 0
            or pin.major:find("%s")
            or (pin.revision ~= nil and (type(pin.revision) ~= "string" or #pin.revision ~= 40
                or not pin.revision:match("^%x+$")))
            or (pin.sha256 ~= nil and (type(pin.sha256) ~= "string" or #pin.sha256 ~= 64
                or not pin.sha256:match("^%x+$"))) then return nil, "pin" end
        seen[pin.major] = true
        local ok, provider, active
        if pin.major=="Foundry-1.0" or pin.major=="Foundry-1.0.Events" or pin.major=="Foundry-1.0.Lifecycle" then
            -- Embedded Foundry.VERSION can describe the host. Each serving module
            -- advertises its own API level independently of LibStub.
            provider=rawget(_G,"Foundry_1_0")
            local module=pin.major:match("%.(%a+)$")
            if module and type(provider)=="table" then provider=rawget(provider,module) end
            if type(provider)=="table" then ok,active=true,rawget(provider,"API_VERSION") end
        else
            ok, provider, active = pcall(stub.GetLibrary, stub, pin.major, true)
        end
        if not ok or type(provider)~="table" or not atLeast(active,0) then provider,active=nil,nil end
        local status = "missing"
        if type(active) == "number" then
            status = active == pin.minor and "matching" or active > pin.minor and "newer" or "older"
        end
        local features={}
        if pin.features~=nil then
            if type(pin.features)~="table" then return nil,"features" end
            local ids={}
            for j,feature in ipairs(pin.features) do
                if type(feature)~="table" or not validText(feature.id) or ids[feature.id]
                    or not feature.id:match("^[%w_-]+$") or not validText(feature.method)
                    or not atLeast(feature.minimum or 0,0) then return nil,"feature" end
                ids[feature.id]=true
                features[j]={id=feature.id,title=feature.title or feature.id,
                    available=active~=nil and active>=(feature.minimum or 0)
                        and type(provider[feature.method])=="function"}
            end
        end
        rows[i] = {major=pin.major, embedded=pin.minor, active=active, status=status,
            revision=pin.revision, sha256=pin.sha256,features=features}
    end
    return rows
end

function lib.VersionReport(pins)
    local rows, reason = lib.LibraryVersions(pins)
    if not rows then return nil, reason end
    local lines = {}
    for i, row in ipairs(rows) do
        lines[i] = ("%s embedded=%d active=%s status=%s source=%s sha256=%s"):format(
            row.major, row.embedded, row.active or "-", row.status,
            row.revision or "unknown", row.sha256 or "unknown")
        lines[i]=lines[i].." activeSource=unknown"
        for _,feature in ipairs(row.features) do
            lines[i]=lines[i].." "..feature.id.."="..tostring(feature.available)
        end
    end
    return table.concat(lines, "\n")
end

-- Popups follow the nearest owner that names a color. Everything else keeps its default.
gallery.rgb=rgb
function gallery.colors(o)
    if o.rgb~=nil and not rgb(o.rgb) then return "rgb" end
    if o.popupRgb~=nil and not rgb(o.popupRgb) then return "popupRgb" end
    if o.style~=nil and not skin.valid(o.style) then return "style" end
end
function gallery.popup(parent,options)
    if options~=nil and type(options)~="table" then return nil,"options" end
    if options and options.style~=nil and not skin.valid(options.style) then return nil,"style" end
    if options and options.rgb~=nil then
        if not rgb(options.rgb) then return nil,"rgb" end
        return options.rgb
    end
    local owner=parent
    while owner do
        if popupColors[owner] then return popupColors[owner] end
        owner=owner.GetParent and owner:GetParent()
    end
end

function gallery.validLayout(o)
    return o==nil or type(o)=="table"
        and (o.headings==nil or o.headings=="rule")
        and (o.actions==nil or o.actions=="flow")
        and (o.maxWidth==nil or atLeast(o.maxWidth,120))
end

function gallery.layoutFor(parent)
    while parent and parent~=UIParent do
        local layout=formLayouts[parent]
        if layout then return layout end
        parent=parent.GetParent and parent:GetParent()
    end
end

local function aboutCopy(pins,strings)
    if type(strings)~="table" or strings.copyTitle==nil and strings.onCopy==nil then return false end
    if pins and validText(strings.copyTitle) and type(strings.onCopy)=="function" then return true end
end

local function compactAbout(parent,view,strings)
    local toggle=CreateFrame("Button",nil,parent)
    toggle:SetPoint("TOPLEFT")
    toggle:SetHighlightTexture(skin.media(toggle,"highlight","about.media.hover","Interface\\QuestFrame\\UI-QuestTitleHighlight"))
    local arrow=CreateFrame("Frame",nil,toggle)
    arrow.swatches={}
    arrow:SetSize(16,16)
    arrow:SetPoint("TOPLEFT",0,-4)
    local caption=label(toggle,"GameFontHighlight","",20,4,100,"about")
    caption:SetTextColor(skin.tone(caption,"heading","about.table.heading",.98,.82,.53))
    local options={kind="button",title=strings.copyTitle,run=function()
        if parent:IsVisible() and not gallery.covered(parent) then strings.onCopy() end
    end}
    local copy=assert(lib.NewControl(parent,options))
    local frame=copy.frame
    view.toggle,view.copyControl=toggle,copy
    local title,detail=view.title,view.detail
    title:ClearAllPoints()
    title:SetPoint("TOPLEFT",toggle,"BOTTOMLEFT")
    return function(w,expanded)
        options.title=strings.copyTitle
        local bh=copy.Refresh(math.min(w-12,208))
        local bw=frame:GetWidth()
        local stacked=w-bw-14<220
        local left=stacked and w or w-bw-14
        caption:SetWidth(left-20)
        caption:SetText(strings.libraries)
        gallery.disclosure(arrow,"chevron",expanded)
        local th=math.max(24,caption:GetStringHeight()+8)
        toggle:SetSize(math.min(left,caption:GetStringWidth()+24),th)
        title:SetWidth(left)
        local h=th+title:GetStringHeight()
        frame:ClearAllPoints()
        frame:SetPoint("TOPLEFT",parent,"TOPLEFT",w-bw,stacked and -h-6 or -math.max(0,(h-bh)/2))
        h=stacked and h+6+bh or math.max(h,bh)
        detail:ClearAllPoints()
        detail:SetPoint("TOPLEFT",parent,"TOPLEFT",0,-h-8)
        detail:SetWidth(w)
        return h+(expanded and 8+detail:GetStringHeight() or 0)
    end
end

-- Opt-in summary for hosts with separate About and command tabs.
function gallery.aboutSummary(parent,width,pins,s)
    for _,key in ipairs({"heading","purpose","gettingStarted","guide","libraryHelp","library","status"}) do
        if not validText(s[key]) then return nil,key end
    end
    local form=lib.NewForm(parent,{
        {heading=s.heading},{description=s.purpose},
        {heading=s.gettingStarted},{description=s.guide},
        {heading=s.libraries},{description=s.libraryHelp},
    },nil,{headings="rule"})
    form.frame:SetPoint("TOPLEFT")
    local view={form=form,cells={}}
    local headers={s.library,s.embedded,s.active,s.status}
    if s.onCopy then
        view.copyControl=lib.NewControl(parent,{kind="button",title=s.copyTitle,run=function()
            if parent:IsVisible() and not gallery.covered(parent) then s.onCopy() end
        end})
    end
    function view.Refresh(w)
        if w~=nil and not atLeast(w,180) then return nil,"width" end
        width=w or width
        local rows,reason=lib.LibraryVersions(pins)
        if not rows then return nil,reason end
        local y=form.Refresh(width)+6
        local stacked=width<430
        local col=math.floor(width*.19)
        local widths={width-3*col,col,col,col}
        for _,cells in pairs(view.cells) do
            for _,cell in ipairs(cells) do cell:Hide() end
        end
        for i=stacked and 1 or 0,#rows do
            local row=rows[i]
            local values=row and {row.major,tostring(row.embedded),tostring(row.active or "—"),s[row.status]} or headers
            local cells=view.cells[i] or {}
            view.cells[i]=cells
            local x,h=0,0
            for j,value in ipairs(values) do
                local cell=cells[j] or label(parent,"GameFontHighlightSmall","",0,0,width,"about")
                cells[j]=cell
                cell:ClearAllPoints()
                cell:SetPoint("TOPLEFT",parent,"TOPLEFT",x,-y)
                cell:SetWidth(stacked and width or widths[j]-6)
                cell:SetText(stacked and j>1 and headers[j].."  "..value or value)
                if not row then cell:SetTextColor(skin.tone(cell,"heading","about.table.heading",.98,.82,.53))
                elseif j~=4 then cell:SetTextColor(skin.tone(cell,"text","about.table.text",.9,.92,.95))
                elseif row.status=="matching" then cell:SetTextColor(skin.tone(cell,"success","about.version.matching",.5,.88,.64))
                else cell:SetTextColor(skin.tone(cell,"warning","about.version.different",1,.75,.38)) end
                cell:Show()
                if stacked then y=y+cell:GetStringHeight()+3
                else x=x+widths[j]; h=math.max(h,cell:GetStringHeight()) end
            end
            y=y+h+8
        end
        if view.copyControl then
            local button=view.copyControl.frame
            button:ClearAllPoints()
            button:SetPoint("TOPLEFT",parent,"TOPLEFT",0,-y)
            y=y+view.copyControl.Refresh(width)
        end
        view.height=y
        return true
    end
    view.Refresh()
    return view
end

-- First pin stays visible. Hosts provide localized labels for the expandable list.
function lib.NewAbout(parent, width, pins, strings)
    if not parent or not atLeast(width, 180) or type(strings) ~= "table"
        or not lib.LibraryVersions(pins) then return nil, "about" end
    for _, key in ipairs({"libraries", "embedded", "active", "missing", "older", "newer", "matching"}) do
        if not validText(strings[key]) then return nil, key end
    end
    local compact=aboutCopy(pins,strings)
    if compact==nil then return nil,"copy" end
    if strings.heading~=nil then return gallery.aboutSummary(parent,width,pins,strings) end
    local title = label(parent, compact and "GameFontHighlightSmall" or "GameFontHighlight", "", 0, 0, width,"about")
    local detail = label(parent, "GameFontHighlightSmall", "", 0, 0, width,"about")
    local expanded = false
    local view = {title=title, detail=detail}
    local layout=compact and compactAbout(parent,view,strings)
    local toggle=view.toggle or textButton(parent)
    view.toggle=toggle
    function view.Refresh(w)
        if w~=nil then
            if not atLeast(w,180) then return nil,"width" end
            width=w
        end
        local rows, reason = lib.LibraryVersions(pins)
        if not rows then return nil, reason end
        local lines = {}
        for i, row in ipairs(rows) do
            local value = row.major.."  "..strings.embedded.." "..row.embedded
                .."  "..strings.active.." "..(row.active or "—").."  "..strings[row.status]
            if i == 1 then title:SetText(value)
            else lines[#lines+1] = value end
            if row.revision then
                lines[#lines+1] = row.major.." "..strings.embedded.." @ "..row.revision:sub(1, 12)
            end
            for _,feature in ipairs(row.features) do
                lines[#lines+1]=feature.title.." · "..(feature.available and
                    (strings.available or "Available") or (strings.unavailable or "Unavailable"))
            end
        end
        detail:SetText(table.concat(lines, "\n"))
        detail:SetShown(expanded)
        if layout then
            view.height=layout(width,expanded)
            return true
        end
        title:SetWidth(width)
        detail:SetWidth(width)
        local y = title:GetStringHeight()+8
        toggle:ClearAllPoints()
        toggle:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, -y)
        toggle:SetText((expanded and "− " or "+ ")..strings.libraries)
        local tw=gallery.commandWidth(toggle.title,width)
        toggle:SetWidth(tw)
        toggle.title:ClearAllPoints()
        toggle.title:SetPoint("CENTER")
        toggle.title:SetWidth(tw-16)
        local th=math.max(26,toggle.title:GetStringHeight()+10)
        toggle:SetHeight(th)
        detail:ClearAllPoints()
        detail:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, -y-th-8)
        view.height = y+th+8+(expanded and detail:GetStringHeight() or 0)
        return true
    end
    toggle:SetScript("OnClick", function() expanded = not expanded; view.Refresh() end)
    view.Refresh()
    return view
end

-- Bind host-owned preview, movement and reset handlers without owning policy.
local function checkActions(width, actions)
    if not atLeast(width, 96) or type(actions) ~= "table" or #actions < 1
        or width < 96*#actions-8 then return nil, "actions" end
    if not entriesValid(actions) then return nil, "action" end
    for _, action in ipairs(actions) do
        if type(action.run) ~= "function" then return nil, "action" end
    end
    return true
end

function lib.NewActions(parent, width, actions)
    if not parent then return nil, "actions" end
    local ok, reason = checkActions(width, actions)
    if not ok then return nil, reason end
    local result = {buttons={}, height=28}
    local limit = (width+8)/#actions-8
    local right = width
    for i, action in ipairs(actions) do
        local button = textButton(parent)
        button:SetText(action.title)
        button:SetSize(gallery.commandWidth(button.title,limit),result.height)
        gallery.fixedCaption(button)
        button:SetScript("OnClick", action.run)
        result.buttons[action.id] = button
    end
    for i=#actions,1,-1 do
        local button=result.buttons[actions[i].id]
        right=right-button:GetWidth()
        button:SetPoint("TOPLEFT",parent,"TOPLEFT",right,0)
        right=right-8
    end
    return result
end

-- The host owns page changes and confirms actions after they succeed.
local anchors = {
    LEFT={"RIGHT", -12, 0}, RIGHT={"LEFT", 12, 0},
    TOP={"BOTTOM", 0, 12}, BOTTOM={"TOP", 0, -12},
}
function lib.NewTutorial(parent, width, steps, strings, onStep, onClose)
    if not parent or not atLeast(width, 300) or type(steps) ~= "table" or #steps == 0
        or type(strings) ~= "table" or (onStep ~= nil and type(onStep) ~= "function")
        or (onClose ~= nil and type(onClose) ~= "function") then return nil, "tutorial" end
    for _, key in ipairs({"back", "skip", "next", "finish"}) do
        if not validText(strings[key]) then return nil, key end
    end
    local ids = {}
    for i = 1, #steps do
        local s = steps[i]
        if type(s) ~= "table" or not validText(s.id) or ids[s.id]
            or type(s.target) ~= "table" or type(s.target.GetPoint) ~= "function"
            or (s.side ~= nil and not anchors[s.side]) or not validText(s.title) or not validText(s.text)
            or (s.action ~= nil and type(s.action) ~= "boolean") then return nil, "step" end
        ids[s.id] = true
    end

    local tip = CreateFrame("Frame", nil, parent)
    tip:Hide()
    tip:SetFrameStrata("DIALOG")
    tip:SetFlattensRenderLayers(true)
    tip:SetClampedToScreen(true)
    tip:EnableMouse(true)
    tip:SetWidth(width)
    color(tip,skin.tone(tip,"surface","tutorial.panel.fill",.045, .065, .09, .98))
    stripe(tip)
    local title = label(tip, "GameFontNormal", "", 14, 12, width-28,"tutorial")
    local body = label(tip, "GameFontHighlight", "", 14, 0, width-28,"tutorial")
    local footer = CreateFrame("Frame", nil, tip)
    footer:SetPoint("BOTTOMLEFT", tip, "BOTTOMLEFT", 10, 10)
    footer:SetSize(width-20, 28)
    -- A mouse-transparent outline follows the target without changing its scripts.
    local outline = CreateFrame("Frame", nil, tip)
    for _, side in ipairs({"TOP", "BOTTOM", "LEFT", "RIGHT"}) do
        local edge = outline:CreateTexture(nil, "OVERLAY")
        edge:SetColorTexture(skin.tone(edge,"selection","tutorial.target.outline",.95, .75, .35, 1))
        if side == "TOP" or side == "BOTTOM" then
            edge:SetPoint(side.."LEFT", outline, side.."LEFT")
            edge:SetPoint(side.."RIGHT", outline, side.."RIGHT")
            edge:SetHeight(2)
        else
            edge:SetPoint("TOP"..side, outline, "TOP"..side)
            edge:SetPoint("BOTTOM"..side, outline, "BOTTOM"..side)
            edge:SetWidth(2)
        end
    end
    local tour, current = {frame=tip}, nil
    local function detach()
        tip:Hide()
        tip:ClearAllPoints()
        outline:ClearAllPoints()
    end
    local function close(done)
        if not current then return false end
        local id = steps[current].id
        current = nil
        detach()
        if onClose then onClose(done, id) end
        return true
    end
    local function show(i)
        if i > #steps then return close(true) end
        local s = steps[i]
        current = i
        detach()
        if onStep then onStep(s.id, i) end
        if current ~= i then return false end
        outline:SetPoint("TOPLEFT", s.target, "TOPLEFT", -5, 5)
        outline:SetPoint("BOTTOMRIGHT", s.target, "BOTTOMRIGHT", 5, -5)
        local side = s.side or "BOTTOM"
        local a = anchors[side]
        tip:SetPoint(a[1], s.target, side, a[2], a[3])
        title:SetText(i.." / "..#steps.."   "..s.title)
        local y = 20+title:GetStringHeight()
        body:ClearAllPoints()
        body:SetPoint("TOPLEFT", tip, "TOPLEFT", 14, -y)
        body:SetText(s.text)
        tip:SetHeight(y+body:GetStringHeight()+50)
        tour.buttons.back:SetShown(i > 1)
        tour.buttons.next:SetShown(not s.action)
        tour.buttons.next:SetText(i == #steps and strings.finish or strings.next)
        tip:Show()
        return true
    end
    function tour.Start() return show(1) end
    function tour.Back() return current and current > 1 and show(current-1) or false end
    function tour.Skip() return close(false) end
    function tour.Next()
        return current and not steps[current].action and show(current+1) or false
    end
    function tour.Advance(id)
        local s = current and steps[current]
        return s and s.id == id and show(current+1) or false
    end
    tour.buttons = lib.NewActions(footer, width-20, {
        {id="skip", title=strings.skip, run=tour.Skip},
        {id="back", title=strings.back, run=tour.Back},
        {id="next", title=strings.next, run=tour.Next},
    }).buttons
    return tour
end

-- Coordinates and sizes are in the host's effective scale. Only windows
-- registered on the same Blizzard frame share space.
local function dock(group)
    local host = group.host
    local left, right, top = host:GetLeft(), host:GetRight(), host:GetTop()
    local screenRight, screenTop = UIParent:GetRight(), UIParent:GetTop()
    if not left or not right or not top or not screenRight or not screenTop then
        for _, v in ipairs(group) do
            v.side, v.index = nil, nil
            v.frame:Hide()
        end
        return
    end
    local scale = UIParent:GetEffectiveScale()/host:GetEffectiveScale()
    local width, height = screenRight*scale, screenTop*scale
    local space = {RIGHT=math.min(width,width-right), LEFT=math.min(width,left)}
    local room, count, overflow = {RIGHT=space.RIGHT, LEFT=space.LEFT}, 0, false
    local limit = math.min(host:GetHeight(), height)
    local first, selected
    for _, v in ipairs(group) do
        v.side = nil
        local need = v.width+6
        if not v.closed and v.fit(limit) and need <= math.max(space.RIGHT, space.LEFT) then
            count = count+1
            first = first or v
            if v == group.selected then selected = v end
            v.index = count
            local side = room.RIGHT >= need and "RIGHT" or "LEFT"
            if room[side] < need then
                overflow = true
            else
                v.side = side
                v.offset = space[side]-room[side]+6
                room[side] = room[side]-need
            end
        else
            v.index = nil
        end
    end
    group.selected = selected or first
    for _, v in ipairs(group) do
        if overflow then
            v.side = nil
            if v == group.selected then
                v.side = space.RIGHT >= v.width+6 and "RIGHT" or "LEFT"
                v.offset = 6
                v.cycle:SetText(v.index.."/"..count.." >")
            end
        end
        v.cycle:SetShown(overflow and v.side ~= nil)
        v.title:SetWidth(v.titleWidth-(overflow and 64 or 0))
        local f = v.frame
        if v.side then
            local r = v.side == "RIGHT"
            local dy = math.min(height, math.max(v.height, top))-top
            local dx = r and (v.offset+math.max(0,-right)) or (-v.offset-math.max(0,left-width))
            f:ClearAllPoints()
            f:SetPoint(r and "TOPLEFT" or "TOPRIGHT", host, r and "TOPRIGHT" or "TOPLEFT",
                dx, dy)
            f:Show()
        else
            f:Hide()
        end
    end
end

local function companionGroup(host)
    lib._companions = lib._companions or {}
    local group = lib._companions[host]
    if group then return group end
    group = {host=host}
    lib._companions[host] = group
    local function refresh() dock(group) end
    -- Two opposite spans change size on movement or resolution changes.
    host:HookScript("OnSizeChanged", refresh)
    host:HookScript("OnShow", function()
        for _, v in ipairs(group) do v.closed = false end
        refresh()
    end)
    for _, pair in ipairs({{"TOPLEFT","BOTTOMRIGHT"}, {"BOTTOMRIGHT","TOPLEFT"}}) do
        local span = CreateFrame("Frame", nil, host)
        span:SetPoint(pair[1], UIParent, pair[1])
        span:SetPoint(pair[2], host, pair[2])
        span:SetScript("OnSizeChanged", refresh)
    end
    return group
end

local function settingsIcon(button,title)
    local icon=button:CreateTexture(nil,"ARTWORK")
    icon:SetTexture(skin.media(icon,"icon","companion.media.settings-icon","Interface\\Icons\\Trade_Engineering"))
    icon:SetSize(20,20)
    icon:SetPoint("CENTER")
    button:HookScript("OnEnter",function(self)
        GameTooltip:SetOwner(self,"ANCHOR_LEFT")
        GameTooltip:SetText(title)
        GameTooltip:Show()
    end)
    local function dismiss()
        if GameTooltip:IsOwned(button) then GameTooltip:Hide() end
    end
    button:HookScript("OnLeave",dismiss)
    button:HookScript("OnHide",dismiss)
end

local function companionButton(frame, title, width, x, y, run)
    local b = textButton(frame)
    b:SetPoint("TOPRIGHT", frame, "TOPRIGHT", x, -y)
    b:SetSize(width, 24)
    b:SetText(title)
    b:SetScript("OnClick", run)
    return b
end

-- One set of glyphs for the small buttons of every addon. The points lie on a grid of 24 by 24 from the
-- top left. A slash starts a new stroke, and a stroke of one point is a dot. Names are permanent.
gallery.glyphs={
    settings="", -- the gear of the game, because thin lines do not make a gear at 16 by 16
    close="6 6 18 18/18 6 6 18",
    more="5 12/12 12/19 12",
    search="16.7 10.5 15.9 13.6 13.6 15.9 10.5 16.7 7.4 15.9 5.1 13.6 4.3 10.5 5.1 7.4 7.4 5.1 10.5 4.3 13.6 5.1 15.9 7.4 16.7 10.5/15 15 20.5 20.5",
    lock="5.5 11 18.5 11 18.5 20.5 5.5 20.5 5.5 11/8.3 11 8.3 7.2 9.8 4.6 12 3.8 14.2 4.6 15.7 7.2 15.7 11",
    unlock="5.5 11 18.5 11 18.5 20.5 5.5 20.5 5.5 11/8.3 11 8.3 6.7 9.8 4.1 12 3.3 14.2 4.1 15.7 6.2",
    plus="12 5 12 19/5 12 19 12",
    minus="5 12 19 12",
    folder="3 19.5 3 5.5 9 5.5 11.2 8.2 21 8.2 21 19.5 3 19.5",
    ["folder-open"]="3 19.5 3 5.5 9 5.5 11.2 8.2 19 8.2 19 11.3/3 19.5 6.4 11.3 22.2 11.3 18.8 19.5 3 19.5",
    ["chevron-left"]="15 5.5 8.5 12 15 18.5",
    ["chevron-right"]="9 5.5 15.5 12 9 18.5",
    ["chevron-up"]="5.5 15 12 8.5 18.5 15",
    ["chevron-down"]="5.5 9 12 15.5 18.5 9",
    help="8.2 8.8 8.8 6.6 10.4 5.2 12.6 5 14.8 6.1 15.6 8.3 14.8 10.4 12.9 11.9 12 13.2 12 15/12 19",
}
function lib.NewGlyph(parent,name,size)
    if type(parent)~="table" or type(parent.CreateTexture)~="function" then return nil,"parent" end
    if type(name)~="string" or not gallery.glyphs[name] then return nil,"glyph" end
    if size==nil then size=16 end
    if not atLeast(size,8) or size>128 then return nil,"size" end
    local f=CreateFrame("Frame",nil,parent)
    f:SetSize(size,size)
    local v={frame=f}
    local lines,dots,pics,own={},{},{},nil
    local function ink(t)
        if not own and parent.buttonStyle then
            -- On a button face the glyph has the color of a label.
            local name,emphasis=skin.buttonOf(t)
            local p=not parent:IsEnabled() and skin.command(t,blockedFace,"disabled")
                or emphasis=="secondary" and skin.command(t,skin.recessed,"secondary")
                or skin.command(t,skin.palettes[name],skin.commands[name])
            skin.marks[t]=nil
            return p.ink[1],p.ink[2],p.ink[3],1
        elseif own then
            skin.marks[t]=nil
            return own[1],own[2],own[3],own[4] or 1
        end
        return skin.tone(t,"icon","glyph.any.line",1,.95,.84,1)
    end
    local function paint()
        for _,t in ipairs(lines) do t:SetColorTexture(ink(t)) end
        for _,t in ipairs(dots) do t:SetColorTexture(ink(t)) end
        for i,t in ipairs(pics) do
            local r,g,b,a=ink(t)
            -- With a mark, the next theme would paint a plain square over the picture.
            skin.marks[t]=nil
            local path=skin.media(t,"icon","glyph.media.settings","Interface\\WorldMap\\GEAR_64GREY")
            local gear=path=="Interface\\WorldMap\\GEAR_64GREY"
            t:SetTexture(path)
            -- The gear has an empty edge. It is gray, so two more layers of light give it the color of the other glyphs.
            if gear then t:SetTexCoord(6/64,58/64,6/64,58/64) else t:SetTexCoord(0,1,0,1) end
            t:SetVertexColor(r,g,b,a*(i==1 and 1 or not gear and 0 or i==2 and 1 or .5))
        end
    end
    skin.redo[f]=paint
    -- A color of the host stays. Without one, the glyph follows the theme.
    function v.SetColor(c)
        if c~=nil and not rgb(c) then return nil,"color" end
        own=c and {c[1],c[2],c[3],c[4]} or nil
        paint()
        return true
    end
    function v.Set(new)
        local strokes=type(new)=="string" and gallery.glyphs[new]
        if not strokes then return nil,"glyph" end
        v.name=new
        local unit,wide,nl,nd=size/24,math.max(1.5,size/12),0,0
        local picture=strokes==""
        for i=1,picture and 3 or 0 do
            local t=pics[i] or f:CreateTexture(nil,"ARTWORK",nil,i)
            pics[i]=t
            t:SetAllPoints()
            t:SetBlendMode(i==1 and "BLEND" or "ADD")
        end
        for stroke in strokes:gmatch("[^/]+") do
            local p={}
            for n in stroke:gmatch("%S+") do p[#p+1]=tonumber(n)*unit end
            if #p==2 then
                nd=nd+1
                local t=dots[nd] or f:CreateTexture(nil,"ARTWORK")
                dots[nd]=t
                t:ClearAllPoints()
                t:SetPoint("CENTER",f,"TOPLEFT",p[1],-p[2])
                t:SetSize(wide*1.6,wide*1.6)
            end
            local last=#p-1
            local closed=last>5 and p[1]==p[last] and p[2]==p[last+1]
            -- How far two lines must reach over their corner at point i to meet without a gap.
            local function reach(i)
                if i==1 or i==last then
                    if not closed then return 0 end
                    i=1
                end
                local before=i==1 and last-2 or i-2
                local ax,ay,bx,by=p[i]-p[before],p[i+1]-p[before+1],p[i+2]-p[i],p[i+3]-p[i+1]
                local cos=(ax*bx+ay*by)/math.sqrt((ax*ax+ay*ay)*(bx*bx+by*by))
                return wide/2*math.min(1,math.sqrt(math.max(0,1-cos)/math.max(.01,1+cos)))
            end
            for i=1,last-2,2 do
                nl=nl+1
                local t=lines[nl] or f:CreateLine(nil,"ARTWORK")
                lines[nl]=t
                local dx,dy=p[i+2]-p[i],p[i+3]-p[i+1]
                local long=math.sqrt(dx*dx+dy*dy)
                local a,b=reach(i)/long,reach(i+2)/long
                t:SetThickness(wide)
                t:SetStartPoint("TOPLEFT",f,p[i]-dx*a,-(p[i+1]-dy*a))
                t:SetEndPoint("TOPLEFT",f,p[i+2]+dx*b,-(p[i+3]+dy*b))
            end
        end
        paint()
        for i,t in ipairs(lines) do t:SetShown(i<=nl) end
        for i,t in ipairs(dots) do t:SetShown(i<=nd) end
        for _,t in ipairs(pics) do t:SetShown(picture) end
        return true
    end
    v.Set(name)
    return v
end

-- LTT types ×, < and > on some buttons. A window that asks for the shared glyphs gets those there too.
function gallery.symbol(b,name)
    local f=b:GetParent()
    -- The nearest window decides, also with no.
    while f and f.sharedGlyphs==nil do f=f~=UIParent and f.GetParent and f:GetParent() or nil end
    if not f or not f.sharedGlyphs then return end
    b:SetText("")
    if b.title then b.title:SetText("") end
    local g=assert(lib.NewGlyph(b,name,12))
    g.frame:SetPoint("CENTER")
    b.glyph=g
    local function state()
        g.SetColor(nil)
        g.frame:SetAlpha((b.buttonStyle or b:IsEnabled()) and 1 or .4)
    end
    b:HookScript("OnDisable",state)
    b:HookScript("OnEnable",state)
    state()
end

-- A button of 24 by 24 with one glyph. quiet leaves out the box, such as on a tracker.
function lib.NewGlyphButton(parent,o)
    if type(parent)~="table" or type(parent.CreateTexture)~="function" then return nil,"parent" end
    if type(o)~="table" or not validText(o.title) or type(o.run)~="function"
        or o.quiet~=nil and type(o.quiet)~="boolean" then return nil,"button" end
    if type(o.glyph)~="string" or not gallery.glyphs[o.glyph] then return nil,"glyph" end
    local button=CreateFrame("Button",nil,parent)
    button:SetSize(24,24)
    local title=o.title
    local fill=color(button,skin.tone(button,"control","titlebar.button.fill",.14,.16,.20,1))
    fill:SetShown(not o.quiet)
    for _,edge in ipairs(borderLines(button)) do
        edge:SetColorTexture(skin.tone(edge,"edge","titlebar.button.edge",.59,.46,.29,1))
        edge:SetShown(not o.quiet)
    end
    button.glyph=assert(lib.NewGlyph(button,o.glyph,16))
    button.glyph.frame:SetPoint("CENTER")
    -- The state can change the picture, such as locked and unlocked.
    function button.SetGlyph(name,text)
        if text~=nil and not validText(text) then return nil,"title" end
        local ok,why=button.glyph.Set(name)
        if ok then title=text or title end
        if GameTooltip:IsOwned(button) then GameTooltip:SetText(title) end
        return ok,why
    end
    button:SetScript("OnClick",function(...) o.run(...) end)
    button:HookScript("OnEnter",function(self)
        if button.glyph.name=="close" then fill:SetColorTexture(skin.tone(fill,"state","close.button.hover",.46,.15,.16,1))
        else fill:SetColorTexture(skin.tone(fill,"state","titlebar.button.hover",.25,.29,.36,1)) end
        fill:Show()
        GameTooltip:SetOwner(self,"ANCHOR_LEFT")
        GameTooltip:SetText(title)
        GameTooltip:Show()
    end)
    local function dismiss()
        fill:SetColorTexture(skin.tone(fill,"control","titlebar.button.fill",.14,.16,.20,1))
        fill:SetShown(not o.quiet)
        if GameTooltip:IsOwned(button) then GameTooltip:Hide() end
    end
    button:HookScript("OnLeave",dismiss)
    button:HookScript("OnHide",dismiss)
    return button
end

-- The controls of a title bar, always in the same places. From the right edge: close, settings, lock, more.
-- Only the ones that the host asks for show.
function lib.NewTitleControls(parent,o)
    if type(parent)~="table" or parent==UIParent or type(parent.CreateTexture)~="function" then return nil,"parent" end
    if type(o)~="table" or o.quiet~=nil and type(o.quiet)~="boolean" then return nil,"controls" end
    for _,name in ipairs({"close","settings","more"}) do
        if o[name]~=nil and type(o[name])~="function" then return nil,name end
    end
    if o.lock~=nil and (type(o.lock)~="table" or type(o.lock.get)~="function" or type(o.lock.set)~="function") then return nil,"lock" end
    if o.titles~=nil and type(o.titles)~="table" then return nil,"titles" end
    local function word(name,global,text)
        local own=o.titles and o.titles[name]
        if validText(own) then return own end
        global=rawget(_G,global)
        return validText(global) and global or text
    end
    local v={buttons={},width=0}
    local function add(name,glyph,title,run)
        local b=assert(lib.NewGlyphButton(parent,{glyph=glyph,title=title,run=run,quiet=o.quiet}))
        b:SetPoint("TOPRIGHT",parent,"TOPRIGHT",-4-v.width,-4)
        v.buttons[name]=b
        v.width=v.width+28
    end
    if o.close then add("close","close",word("close","CLOSE","Close"),o.close) end
    if o.settings then add("settings","settings",word("settings","SETTINGS","Settings"),o.settings) end
    if o.lock then add("lock","lock",word("lock","LOCK","Lock"),function() o.lock.set(not o.lock.get()); v.Refresh() end) end
    if o.more then add("more","more",word("more","MORE","More"),o.more) end
    if v.width==0 then return nil,"controls" end
    parent.sharedGlyphs=true
    -- The lock shows the state now. Its tooltip says what a click does.
    function v.Refresh()
        if not o.lock then return end
        local on=o.lock.get() and true or false
        v.buttons.lock.SetGlyph(on and "lock" or "unlock",on and word("unlock","UNLOCK","Unlock") or word("lock","LOCK","Lock"))
    end
    v.Refresh()
    return v
end

local function closeButton(frame, view, inset, style, watchParent)
    if style=="glyph" then
        frame.sharedGlyphs=true
        local b=assert(lib.NewGlyphButton(frame,{glyph="close",title=CLOSE,run=function() view.Close() end}))
        b:SetPoint("TOPRIGHT",frame,"TOPRIGHT",-inset,-inset)
        return b
    end
    local native = style=="blizzard"
    local button = CreateFrame("Button", nil, frame, native and "UIPanelCloseButton" or nil)
    local fill
    if not native then
        button:SetSize(24,24)
        fill=color(button,skin.tone(button,"control","close.button.fill",.14,.16,.20,1))
        for _,edge in ipairs(borderLines(button)) do edge:SetColorTexture(skin.tone(edge,"edge","close.button.edge",.59,.46,.29,1)) end
        local glyph=button:CreateFontString(nil,"OVERLAY",skin.face(button,"close","GameFontHighlightLarge","glyph"))
        glyph:SetPoint("CENTER")
        glyph:SetTextColor(skin.tone(glyph,"icon","close.button.glyph",1,.95,.84))
        button:SetFontString(glyph)
        button:SetText("×")
    end
    button:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -inset, -inset)
    button:SetScript("OnClick", function() view.Close() end)
    button:HookScript("OnEnter", function(self)
        if fill then fill:SetColorTexture(skin.tone(fill,"state","close.button.hover",.46,.15,.16,1)) end
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText(CLOSE)
        GameTooltip:Show()
    end)
    local function dismiss()
        if fill then fill:SetColorTexture(skin.tone(fill,"control","close.button.fill",.14,.16,.20,1)) end
        if GameTooltip:IsOwned(button) then GameTooltip:Hide() end
    end
    button:HookScript("OnLeave", dismiss)
    button:HookScript("OnHide", dismiss)
    if watchParent then frame:HookScript("OnHide", dismiss) end
    return button
end

function lib.NewCloseButton(parent, options)
    if type(parent) ~= "table" or parent == UIParent or type(parent.GetFrameLevel) ~= "function"
        or type(parent.HookScript) ~= "function"
        or type(options) ~= "table" or type(options.onClose) ~= "function"
        or not validCloseStyle(options.closeStyle)
        or (options.inset ~= nil and not finite(options.inset)) then return nil, "close" end
    return closeButton(parent, {Close=options.onClose}, options.inset or 4, options.closeStyle, true)
end

function lib.NewCompanionWindow(host, options)
    if type(host) ~= "table" or type(host.HookScript) ~= "function" or type(host.GetLeft) ~= "function"
        or type(host.GetHeight) ~= "function" or type(host.GetRight) ~= "function" or type(host.GetTop) ~= "function"
        or type(host.GetEffectiveScale) ~= "function" or type(options) ~= "table"
        or not validText(options.title) or not atLeast(options.width, 320)
        or not atLeast(options.height, 120) then return nil, "window" end
    if not validCloseStyle(options.closeStyle) then return nil,"closeStyle" end
    if options.buttonStyle~=nil and not palettes[options.buttonStyle] then return nil,"buttonStyle" end
    local width, height = options.width, options.height
    local inner, y, bottom = width-24, 44, height-12
    local tabs, settings, onClose = options.tabs, options.settings, options.onClose
    if (options.scroll ~= nil and type(options.scroll) ~= "boolean")
        or (options.status ~= nil and type(options.status) ~= "boolean") then return nil, "window" end
    if options.scrollStep ~= nil and (not options.scroll or not atLeast(options.scrollStep, 1)) then
        return nil, "scrollStep"
    end
    if options.background ~= nil and not level(options.background) then return nil, "background" end
    if options.rgb~=nil and not rgb(options.rgb) then return nil,"rgb" end
    if settings ~= nil and (type(settings) ~= "table" or not validText(settings.title)
        or type(settings.run) ~= "function") then return nil, "settings" end
    if onClose ~= nil and type(onClose) ~= "function" then return nil, "onClose" end
    if not gallery.controls(options) then return nil,"controls" end
    if tabs ~= nil then
        if not entriesValid(tabs) or inner < 96*#tabs-8
            or type(options.onTab) ~= "function" then return nil, "tabs" end
        y = y+36
    end
    if options.actions ~= nil then
        if not checkActions(inner, options.actions) then return nil, "actions" end
        bottom = bottom-36
    end
    if options.headerHeight ~= nil then
        if not atLeast(options.headerHeight, 1) then return nil, "header" end
        y = y+options.headerHeight
    end
    if options.detailHeight ~= nil then
        if not atLeast(options.detailHeight, 1) then return nil, "detail" end
        bottom = bottom-options.detailHeight-8
    end
    if options.onPage ~= nil and type(options.onPage) ~= "function" then return nil, "page" end
    if options.status or options.onPage then bottom = bottom-32 end
    if bottom-y < 48 then return nil, "height" end

    local style = skin.copy(options.style)
    if options.style ~= nil and not style then return nil, "style" end

    local group = companionGroup(host)
    local f = CreateFrame("Frame", nil, host)
    roots[f]=options.buttonStyle
    if style then skin.put(f,style) end
    f:Hide()
    f:SetSize(width, height)
    f:SetFrameStrata("HIGH")
    f:SetFlattensRenderLayers(true)
    f:EnableMouse(true)
    local view = {frame=f, width=width, height=height}
    local tint=options.rgb or {skin.tone(f,"surface","companion.panel.fill",.06,.08,.11)}
    local bg = color(f, tint[1], tint[2], tint[3], not options.rgb and tint[4] or 1)
    local edge = stripe(f)
    function view.SetBackground(alpha)
        return lib.ApplySurface({fill=bg, accent=edge}, alpha, 1, 1)
    end
    view.SetBackground(options.background or .96)
    function view.Refresh() dock(group) end
    function view.Close() view.closed=true; dock(group) end
    function view.Open() view.closed=false; group.selected=view; dock(group) end
    local closer=onClose and {Close=function()
        if not f:IsVisible() then return end
        view.Close()
        onClose()
    end} or view
    if options.controls then
        view.controls=gallery.titleControls(f,options,function() closer.Close() end,settings)
        view.close,view.settings=view.controls.buttons.close,view.controls.buttons.settings
    else
        f.sharedGlyphs=options.closeStyle=="glyph"
        view.close = closeButton(f, closer, 4, options.closeStyle)
    end
    if settings and not options.controls then
        view.settings=CreateFrame("Button",nil,f)
        view.settings:SetSize(24,24)
        view.settings:SetPoint("RIGHT",view.close,"LEFT",-6,0)
        view.settings:SetScript("OnClick",settings.run)
        settingsIcon(view.settings,settings.title)
    end
    local right = view.controls and view.controls.width+10 or settings and 68 or 38
    view.titleWidth = width-right-12
    view.title = label(f, "GameFontNormal", options.title, 12, 14, view.titleWidth,"companion")
    view.title:SetTextColor(skin.tone(view.title,"heading","companion.panel.title",1,.94,.81))
    view.title:SetWordWrap(false)
    view.cycle = companionButton(f, "", 60, -right, 8, function()
        local nextView
        for _, other in ipairs(group) do
            if other.index then
                nextView = nextView or other
                if other.index > view.index then nextView=other; break end
            end
        end
        if nextView then nextView.Open() end
    end)

    local function region(top, h)
        local pane = CreateFrame("Frame", nil, f)
        pane:SetPoint("TOPLEFT", f, "TOPLEFT", 12, -top)
        pane:SetSize(inner, h)
        return pane
    end
    if tabs then
        local actions = {}
        for i, tab in ipairs(tabs) do
            local id = tab.id
            actions[i] = {id=id, title=tab.title, run=function() view.Select(id) end}
        end
        view.tabs = lib.NewActions(region(40, 28), inner, actions).buttons
        for _, button in pairs(view.tabs) do button.mark = stripe(button) end
        local function selectTab(id)
            view.tab = id
            for key, button in pairs(view.tabs) do button.mark:SetShown(key == id) end
        end
        selectTab(tabs[1].id)
        function view.Select(id)
            if not view.tabs[id] or id == view.tab then return false end
            selectTab(id)
            if view.scroll then view.scroll:SetVerticalScroll(0) end
            options.onTab(id)
            return true
        end
    end
    if options.headerHeight then view.header = region(y-options.headerHeight, options.headerHeight) end
    if options.scroll then
        local scroll = CreateFrame("ScrollFrame", nil, f, "UIPanelScrollFrameTemplate")
        scroll:SetPoint("TOPLEFT", f, "TOPLEFT", 12, -y)
        scroll:SetSize(inner-26, bottom-y)
        if options.scrollStep then scroll.scrollStep = options.scrollStep end
        view.scroll = scroll
        view.content = CreateFrame("Frame", nil, scroll)
        view.content:SetSize(inner-26, bottom-y)
        scroll:SetScrollChild(view.content)
    else
        view.content = region(y, bottom-y)
    end
    -- Keep the footer outside the scrolling child. Only the list loses height.
    local fixed = height-(bottom-y)
    local function restore(offset)
        local range = math.max(0, view.content:GetHeight()-view.scroll:GetHeight())
        view.scroll:SetVerticalScroll(math.min(offset, range))
    end
    if view.scroll then
        function view.SetContentHeight(h)
            if not atLeast(h, 0) then return false end
            local offset = view.scroll:GetVerticalScroll()
            view.content:SetHeight(math.max(1, h))
            restore(offset)
            return true
        end
    end
    function view.fit(limit)
        local h = math.min(height, limit)
        if h-fixed < 48 then return false end
        if h ~= view.height then
            local offset = view.scroll and view.scroll:GetVerticalScroll()
            view.height = h
            f:SetHeight(h)
            local body = view.scroll or view.content
            body:SetHeight(h-fixed)
            if view.scroll then restore(offset) end
        end
        return true
    end

    local footer = CreateFrame("Frame", nil, f)
    footer:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT")
    footer:SetSize(width, height-bottom)
    local row = 0
    if options.detailHeight then
        view.detail = CreateFrame("Frame", nil, footer)
        view.detail:SetPoint("TOPLEFT", footer, "TOPLEFT", 12, -8)
        view.detail:SetSize(inner, options.detailHeight)
        row = 8+options.detailHeight
    end
    if options.status then
        view.status = label(footer, "GameFontHighlightSmall", "", 12, row+12,
            inner-(options.onPage and 132 or 0),"companion")
        view.status:SetWordWrap(false)
    end
    if options.onPage then
        local function turn(delta)
            if not view.SetPages(view.page+delta, view.pages) then return end
            if view.scroll then view.scroll:SetVerticalScroll(0) end
            options.onPage(view.page)
        end
        view.previous = companionButton(footer, "<", 28, -104, row+8, function() turn(-1) end)
        view.next = companionButton(footer, ">", 28, -12, row+8, function() turn(1) end)
        gallery.symbol(view.previous,"chevron-left")
        gallery.symbol(view.next,"chevron-right")
        local counter = label(footer, "GameFontHighlightSmall", "", width-104, row+13, 64,"companion")
        counter:SetJustifyH("CENTER")
        function view.SetPages(page, pages)
            if not atLeast(page, 1) or page%1 ~= 0 or not atLeast(pages, page)
                or pages%1 ~= 0 then return false end
            view.page, view.pages = page, pages
            counter:SetText(page.." / "..pages)
            view.previous:SetEnabled(page > 1)
            view.next:SetEnabled(page < pages)
            return true
        end
        view.SetPages(1, 1)
    end
    if options.actions then
        local bar = CreateFrame("Frame", nil, footer)
        bar:SetPoint("BOTTOMLEFT", footer, "BOTTOMLEFT", 12, 12)
        bar:SetSize(inner, 28)
        view.actions = lib.NewActions(bar, inner, options.actions).buttons
    end
    group[#group+1] = view
    dock(group)
    return view
end

-- Only decorate regions created for the participating host.
local gold = {0.96, 0.76, 0.39}
local cream = {1, 0.94, 0.81}
local function rule(parent, x, y, width, height)
    local line = parent:CreateTexture(nil, "ARTWORK")
    line:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -y)
    line:SetSize(width, height)
    line:SetColorTexture(skin.tone(line,"edge","surface.panel.rule",.55, .41, .21, .6))
    return line
end

function lib.NewPanel(parent, rgb, style)
    if not parent or rgb and (type(rgb) ~= "table" or not level(rgb[1]) or not level(rgb[2])
        or not level(rgb[3])) then return nil, "panel" end
    if style~=nil and not skin.valid(style) then return nil, "style" end
    local frame = CreateFrame("Frame", nil, parent)
    styleOwners[frame],skin.owner=skin.owner,nil
    if style~=nil then skin.put(frame,style) end
    -- Only a fill that LTT read from the style follows a new theme.
    if skin.tint and skin.pending then skin.pending.region=frame else skin.pending=nil end
    skin.tint=nil
    local own = rgb
    rgb = rgb or {.055, .059, .067}
    if not own then rgb = {skin.tone(frame,"surface","surface.panel.fill",unpack(rgb))} end
    local fill = color(frame, rgb[1], rgb[2], rgb[3], not own and rgb[4] or 1)
    local edges = {}
    for i, point in ipairs({"TOP","BOTTOM","LEFT","RIGHT"}) do
        local line = frame:CreateTexture(nil, "BORDER")
        line:SetColorTexture(skin.tone(line,"edge","surface.panel.edge",.53,.41,.24,.85))
        if i <= 2 then
            line:SetPoint(point.."LEFT")
            line:SetPoint(point.."RIGHT")
            line:SetHeight(1)
        else
            line:SetPoint("TOP"..point)
            line:SetPoint("BOTTOM"..point)
            line:SetWidth(1)
        end
        edges[i] = line
    end
    -- On the screen itself a panel shares its layer with other addons. Draw it
    -- in one piece and let it come forward, or their art shows through it.
    if parent==UIParent then
        frame:SetToplevel(true)
        frame:SetFlattensRenderLayers(true)
        frame:HookScript("OnShow",function(self)
            if not (InCombatLockdown() and self:IsProtected()) then self:Raise() end
        end)
    end
    return frame, {fill=fill, SetEdgeColor=function(r,g,b)
        if not level(r) or not level(g) or not level(b) then return nil,"color" end
        for _,edge in ipairs(edges) do
            skin.marks[edge]=nil
            edge:SetColorTexture(r,g,b,1)
        end
        return true
    end, edge=function(alpha, visible)
        for _, edge in ipairs(edges) do
            edge:SetAlpha(alpha)
            edge:SetShown(visible)
        end
    end}
end

local function place(frame, parent, x, y, w, h)
    frame:ClearAllPoints()
    frame:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -y)
    frame:SetSize(w, h)
end

-- Width is a budget. Only the painted button should receive clicks.
function gallery.commandWidth(font,available,padding)
    font:SetWordWrap(false)
    local natural=math.ceil(font:GetStringWidth())+(padding or 28)
    font:SetWordWrap(true)
    return math.min(available,228,math.max(80,natural))
end

-- Dialog footers trail. Form commands start at the label margin.
function gallery.commands(parent,buttons,w,y,leading)
    local first,used,height=1,0,0
    local function finish(last)
        local x=leading and 0 or w-used
        for j=first,last do
            local b=buttons[j]
            place(b,parent,x,y,b:GetWidth(),height)
            x=x+b:GetWidth()+6
        end
        y=y+height
    end
    for i,b in ipairs(buttons) do
        local font=b.title
        font:ClearAllPoints()
        font:SetPoint("CENTER")
        font:SetJustifyH("CENTER")
        local size=gallery.commandWidth(font,w,leading and 20 or nil)
        if used>0 and used+6+size>w then
            finish(i-1)
            first,used,height=i,0,0
            y=y+6
        end
        font:SetWidth(math.max(1,size-(leading and 18 or 20)))
        b:SetWidth(size)
        used=used+(used>0 and 6 or 0)+size
        height=math.max(height,30,font:GetStringHeight()+12)
    end
    finish(#buttons)
    return y,first==1 and used or w
end

local function action(parent, title, run, plain, bareIcon)
    local b = CreateFrame("Button", nil, parent)
    b.title = label(b,"GameFontHighlight",title,12,0,100,"command")
    b.title:SetPoint("BOTTOMRIGHT",b,"BOTTOMRIGHT",-10,0)
    b.title:SetWidth(0)
    b.fill = color(b,skin.tone(b,"command","command.navigation.fill",.18,.14,.08,.8))
    b.mark = stripe(b)
    if bareIcon then
        b.bareIcon=true
        b.fill:Hide()
        b.manualHover=iconLine(b,"HIGHLIGHT",12)
        b:SetHighlightTexture(b.manualHover)
        b.manualHover:Hide()
        local press=iconLine(b,"BORDER",20)
        b:SetPushedTexture(press)
        press:Hide() -- Native button state reveals it only while pressed.
    elseif not plain then
        commandFace(b,parent)
        b.title:SetJustifyH("CENTER")
    else b:SetHighlightTexture(skin.media(b,"highlight","command.media.hover","Interface\\QuestFrame\\UI-QuestTitleHighlight")) end
    b:SetScript("OnClick",run)
    function b:Update(selected, disabled)
        self:SetEnabled(not disabled)
        self.mark:SetShown(selected)
        if plain then
            self.fill:SetAlpha(selected and 1 or .32)
            if selected then self.title:SetTextColor(skin.tone(self.title,"heading","text.accent",unpack(gold)))
            else self.title:SetTextColor(skin.tone(self.title,"text","text.primary",unpack(cream))) end
            self:SetAlpha(disabled and .48 or 1)
        else updateCommand(self) end
    end
    b:Update(false,false)
    return b
end

-- read(id) returns selected, disabled. The host owns all changes.
function lib.NewChoiceCards(parent, entries, read, choose, multiple, options)
    if options~=nil and (type(options)~="table" or type(options.action)~="boolean"
        or (multiple and options.action)) then return nil,"cards" end
    local direct=options and options.action
    if not parent or not entriesValid(entries,"description") or type(read)~="function"
        or type(choose)~="function" then return nil, "cards" end
    local deck = {frame=CreateFrame("Frame",nil,parent), buttons={}}
    for i, item in ipairs(entries) do
        local b = action(deck.frame,"",nil,true)
        if direct then
            b.edges=borderLines(b)
            b.fill:SetColorTexture(skin.tone(b.fill,"row","choice.card.fill",.075,.078,.094,1))
        end
        b.title:ClearAllPoints()
        b.title:SetPoint("TOPLEFT",14,-12)
        b.help = label(b,"GameFontHighlightSmall",item.description,14,36,100,"choice")
        b.help:SetTextColor(skin.tone(b.help,"muted","choice.card.help",.78,.76,.7))
        deck.buttons[i] = b
    end
    function deck.Refresh(width)
        local columns = width >= 164 * #entries and #entries or 1
        local w = (width+8)/columns-8
        local height = 66
        for i,b in ipairs(deck.buttons) do
            local id=entries[i].id
            if direct or b.choice~=id then
                b.choice=id
                gallery.bindClick(b,function()
                    if gallery.covered(b) or not entries[i] or entries[i].id~=id then return end
                    local on, disabled=read(id)
                    if not disabled and (direct or multiple or not on) then choose(id,not on) end
                end)
            end
            b.help:SetText(entries[i].description)
            local on, disabled = read(id)
            b:Update(on,disabled)
            local marker = multiple and (on and "[x]" or "[ ]") or (on and "(*)" or "( )")
            b.title:SetWidth(w-26)
            if direct then
                b.mark:Hide()
                b.fill:SetAlpha(1)
                for _,edge in ipairs(b.edges) do
                    if on then edge:SetColorTexture(skin.tone(edge,"selection","choice.card.selected-edge",.78,.63,.29,1))
                    else edge:SetColorTexture(skin.tone(edge,"edge","choice.card.edge",.27,.29,.34,1)) end
                end
                b.title:SetTextColor(skin.tone(b.title,"heading","text.accent",unpack(gold)))
                b.title:SetText(entries[i].title)
            else b.title:SetText(marker.."  "..entries[i].title) end
            local top = 20+b.title:GetStringHeight()
            b.help:SetWidth(w-26)
            b.help:ClearAllPoints()
            b.help:SetPoint("TOPLEFT",14,-top)
            height = math.max(height,top+b.help:GetStringHeight()+14)
        end
        for i,b in ipairs(deck.buttons) do
            place(b,deck.frame,((i-1)%columns)*(w+8),math.floor((i-1)/columns)*(height+8),w,height)
        end
        local total = (#entries/columns)*(height+8)-8
        deck.frame:SetSize(width,total)
        return total
    end
    return deck
end

-- Two columns of theme names, each with a few of its colors.
function gallery.themePicker(parent,choices,colors,read,choose)
    local f=CreateFrame("Frame",nil,parent)
    local buttons={}
    for i,item in ipairs(choices) do
        local b=action(f,item.title,nil,true)
        b.edges=borderLines(b)
        b.title:ClearAllPoints()
        b.title:SetPoint("LEFT",12,0)
        b.title:SetWordWrap(false)
        b.title:SetMaxLines(1)
        for j,c in ipairs(colors(item.id)) do
            local t=b:CreateTexture(nil,"ARTWORK")
            t:SetSize(10,10)
            t:SetPoint("RIGHT",-10-(4-j)*13,0)
            t:SetColorTexture(c[1],c[2],c[3],1)
        end
        gallery.bindClick(b,function() if not gallery.covered(b) then choose(item.id) end end)
        buttons[i]=b
    end
    return {frame=f,buttons=buttons,Refresh=function(width)
        local columns=width>=400 and 2 or 1
        local w,now=(width+8)/columns-8,read()
        for i,b in ipairs(buttons) do
            local on=choices[i].id==now
            b:Update(on)
            b.title:SetWidth(w-76)
            for _,edge in ipairs(b.edges) do
                if on then edge:SetColorTexture(skin.tone(edge,"selection","choice.card.selected-edge",.78,.63,.29,1))
                else edge:SetColorTexture(skin.tone(edge,"edge","choice.card.edge",.27,.29,.34,1)) end
            end
            place(b,f,((i-1)%columns)*(w+8),math.floor((i-1)/columns)*36,w,30)
        end
        local height=math.ceil(#choices/columns)*36-6
        f:SetSize(width,height)
        return height
    end}
end
gallery.classic={{.055,.059,.067},{.98,.82,.53},{.78,.63,.29},{.27,.29,.34}}

function lib.ProfileOptions(db, noDefaultProfiles)
    local profiles = stub:GetLibrary("AceDBOptions-3.0",true)
    if not profiles or not profiles.GetOptionsTable or not db or not db.GetProfiles then
        return nil, "AceDBOptions-3.0"
    end
    return profiles:GetOptionsTable(db,noDefaultProfiles)
end

-- A reusable renderer for feature summaries, integration links and diagnostics.
function lib.NewFeaturePage(entries, pins, strings)
    local compact=aboutCopy(pins,strings)
    if compact==nil then return nil,"copy" end
    if not (compact and type(entries)=="table" and not next(entries))
        and not entriesValid(entries,"description") then return nil,"features" end
    local views = {}
    return function(body,width,view)
        local page = views[body]
        if not page then
            page = {}
            views[body] = page
            for i,item in ipairs(entries) do
                local b = action(body,item.title,function()
                    if item.run then item.run() else view.Select(item.id) end
                end)
                b.title:ClearAllPoints()
                b.title:SetPoint("TOPLEFT",12,-10)
                b.help = label(b,"GameFontHighlightSmall","",12,30,width-24,"settings")
                page[i] = b
            end
            if pins then
                local area = CreateFrame("Frame",nil,body)
                page.about = assert(lib.NewAbout(area,width,pins,strings))
                page.area = area
                page.about.toggle:HookScript("OnClick",function() view.Refresh() end)
            end
        end
        local y = 0
        for i,item in ipairs(entries) do
            local b = page[i]
            b:Update(false,item.enabled and not item.enabled())
            b.title:SetWidth(width-24)
            local state = item.status and item.status()
            b.title:SetText(item.title..(state and "   "..state or "").."   >")
            local top = b.title:GetStringHeight()+16
            b.help:SetWidth(width-24)
            b.help:SetText(item.description)
            b.help:ClearAllPoints()
            b.help:SetPoint("TOPLEFT",12,-top)
            local height = top+b.help:GetStringHeight()+12
            place(b,body,0,y,width,height)
            y = y+height+6
        end
        if page.about then
            local about = page.about
            assert(about.Refresh(width))
            if y>0 then y=y+8 end
            place(page.area,body,0,y,width,about.height)
            y=y+about.height
            if compact then return y,about.copyControl end
        end
        return y
    end
end

-- Ace pools widgets by type and keeps the first factory. Panes from before
-- minor 19 use private state, so never reuse their registrations.
local paneType = "LibThatThatSettingsPaneV6"
local rows = "LibThatThatRowsV6"

-- Ace still owns the click, validation and confirmation. Lease only the
-- appearance of execute buttons while their enclosing LTT pane is active.
local aceFaces=lib.aceFaces
local function dressCommands(pane,group,style)
    for _,widget in ipairs(group.children or {}) do
        if widget.type=="Button" and widget.text and not pane.buttons[widget] then
            local b=widget.frame
            local face=aceFaces[b]
            if not face then
                face={fill=b:CreateTexture(nil,"ARTWORK",nil,1)}
                face.fill:SetAllPoints()
                commandFace(face,nil,b)
                aceFaces[b]=face
            end
            pane.buttons[widget]=face
            face.title=widget.text
            face.original={widget.text:GetTextColor()}
            local highlight=b:GetHighlightTexture()
            if highlight then
                face.alpha=highlight:GetAlpha()
                highlight:SetAlpha(0)
            end
            for _,event in ipairs({"OnEnable","OnDisable"}) do
                local previous=b:GetScript(event)
                face[event]=previous
                b:SetScript(event,function(self,...)
                    if previous then previous(self,...) end
                    if face.title then paintCommand(face,style,not self:IsEnabled()) end
                end)
            end
            paintCommand(face,style,not b:IsEnabled())
            face.fill:Show()
            for _,edge in ipairs(face.edges) do edge:Show() end
        elseif widget.children then
            dressCommands(pane,widget,style)
        end
    end
end
local unitSlot,resetSlot=56,62
local function fieldColumns(width)
    local stacked=width<400
    local available=stacked and width or math.min(346,math.max(246,math.floor(width*.46)))
    local right=width-unitSlot-resetSlot
    return stacked,stacked and width or width-available-14,
        stacked and 0 or width-available,math.max(52,available-unitSlot-resetSlot),right
end

local function dimCaption(pane,caption)
    if not pane.restore[caption] then pane.restore[caption]=caption:GetAlpha() end
    caption:SetAlpha(0)
end

-- Keep Ace's button over the label and glyph. Its original scripts own the edit.
local function ordinaryRow(pane,row,widget,width)
    local kind=widget.type
    local option=widget:GetUserData("option")
    local glyph
    if kind=="CheckBox" and option and option.type=="toggle" and widget.image and not widget.image:GetTexture() then
        glyph=widget.checkbg
    elseif kind=="ColorPicker" then glyph=widget.colorSwatch end
    local standard=kind=="Dropdown" or kind=="Slider" or kind=="EditBox"
    local caption=glyph and widget.text or standard and widget.label
    local name=caption and caption:GetText()
    if not validText(name) then
        row.text:Hide()
        row.help:Hide()
        widget:SetWidth(width)
        return 0,6,widget.frame:GetHeight()+12
    end
    dimCaption(pane,caption)
    local stacked,tw,x,cw,right=fieldColumns(width)
    local help=option and option.desc
    if widget.desc and widget.desc:IsShown() then
        help=widget.desc:GetText()
        dimCaption(pane,widget.desc)
    end
    row.text:Show()
    row.text:SetWidth(tw)
    row.text:SetText(name)
    row.text:SetAlpha(skin.see(row.text,widget.disabled and .5 or 1))
    local bottom=8+row.text:GetStringHeight()
    row.help:Hide()
    if validText(help) then
        row.help:ClearAllPoints()
        row.help:SetPoint("TOPLEFT",8,-bottom-3)
        row.help:SetWidth(tw)
        row.help:SetText(help)
        row.help:Show()
        bottom=bottom+row.help:GetStringHeight()+3
    end
    local top=stacked and bottom+5 or 6
    if glyph then
        if not pane.anchors[glyph] then pane.anchors[glyph]={glyph:GetPoint(1)} end
        local h=math.max(bottom+8,top+32)
        widget:SetWidth(stacked and width or right)
        widget:SetHeight(h)
        glyph:ClearAllPoints()
        if stacked then glyph:SetPoint("BOTTOMLEFT",widget.frame,"BOTTOMLEFT",0,4)
        else glyph:SetPoint("RIGHT",widget.frame,"RIGHT",0,0) end
        return 0,0,h
    end
    widget:SetWidth(cw)
    return x,top,math.max(bottom+8,top+widget.frame:GetHeight()+6)
end

-- AceGUI lends one pane to many addons. Keep a set of rows for each style.
function gallery.look(pane)
    local style=skin.of(pane.frame) or false
    if pane.look==nil then pane.look=false end
    if pane.look==style then return end
    pane.looks=pane.looks or setmetatable({},{__mode="k"})
    pane.looks[pane.look or pane]={lines=pane.lines,decks=pane.decks}
    for _,line in ipairs(pane.lines) do line:Hide() end
    for _,deck in pairs(pane.decks) do deck.frame:Hide() end
    local kept=pane.looks[style or pane] or {lines={},decks={}}
    pane.look,pane.lines,pane.decks=style,kept.lines,kept.decks
end

local function layoutRows(content, children)
    local scroll = content.obj
    local pane = scroll:GetUserData(paneType)
    if not pane or pane.busy then return end
    gallery.look(pane)
    pane.busy = true
    local width = math.max(150,(content.width or content:GetWidth())-8)
    local y = 0
    for i,widget in ipairs(children) do
        local frame = widget.frame
        local row = pane.lines[i]
        if not row then
            row = CreateFrame("Frame",nil,content)
            row.text = label(row,"GameFontHighlight","",8,8,100,"settings")
            row.help = label(row,"GameFontHighlightSmall","",8,0,100,"settings")
            row.help:SetTextColor(skin.tone(row.help,"muted","settings.row.help",.76,.74,.7))
            row.line = rule(row,0,0,100,1)
            pane.lines[i] = row
        end
        row:SetParent(content)
        row:Show()
        row.line:SetWidth(width)
        row.line:SetAlpha(.32)
        local deck = pane.cards[widget]
        local h
        if deck then
            frame:Hide()
            row.text:Hide()
            row.help:Hide()
            if deck.first == widget then
                deck.frame:SetParent(row)
                deck.frame:ClearAllPoints()
                deck.frame:SetPoint("TOPLEFT",0,-6)
                deck.frame:Show()
                h = deck.Refresh(width)+12
            else
                row:Hide()
                h = 0
            end
        else
            local x,top
            x,top,h=ordinaryRow(pane,row,widget,width-16)
            frame:ClearAllPoints()
            frame:SetPoint("TOPLEFT",content,"TOPLEFT",x+8,-y-top)
            frame:Show()
        end
        place(row,content,0,y,width,math.max(1,h))
        y = y+h
    end
    pane.busy = nil
    scroll:LayoutFinished(width,y)
end

local function registerPane(gui)
    if gui:GetWidgetVersion(paneType) then return end
    gui:RegisterLayout(rows,layoutRows)
    gui:RegisterWidgetType(paneType,function()
        local frame = CreateFrame("Frame",nil,UIParent)
        local pane = {type=paneType,frame=frame,content=CreateFrame("Frame",nil,frame),
            lines={},restore={},anchors={},cards={},decks={},buttons={}}
        pane.content:SetAllPoints(frame)
        function pane:OnAcquire() self.frame:Show() end
        function pane:ReleaseChildren()
            for widget,face in pairs(self.buttons) do
                face.fill:Hide()
                face.hover:Hide()
                local b=widget.frame
                b:SetScript("OnEnable",face.OnEnable)
                b:SetScript("OnDisable",face.OnDisable)
                if face.alpha then b:GetHighlightTexture():SetAlpha(face.alpha) end
                face.OnEnable,face.OnDisable,face.alpha=nil,nil,nil
                for _,edge in ipairs(face.edges) do edge:Hide() end
                face.title:SetTextColor(unpack(face.original))
                face.title,face.original=nil,nil
                self.buttons[widget]=nil
            end
            for glyph,point in pairs(self.anchors) do
                glyph:ClearAllPoints()
                glyph:SetPoint(unpack(point))
            end
            self.anchors={}
            for caption,alpha in pairs(self.restore) do caption:SetAlpha(alpha) end
            for _,line in ipairs(self.lines) do line:Hide() line:SetParent(self.frame) end
            for _,deck in pairs(self.decks) do
                deck.frame:Hide()
                deck.first,deck.controls = nil,nil
                for _,b in ipairs(deck.buttons) do b:SetEnabled(false) end
            end
            self.restore,self.cards,self.busy = {},{},nil
            self.base.ReleaseChildren(self)
        end
        function pane:OnRelease()
            self.page,self.updateHeader = nil,nil
            self.frame:ClearAllPoints()
            self.frame:SetParent(UIParent)
        end
        -- AceConfigDialog also calls Show on its own rebuild after an edit.
        function pane:Show()
            self.updateHeader()
            local scroll = self.children[1]
            if not scroll or scroll.type~="ScrollFrame" then return end
            local items = self.page.cards
            if items then
                local controls = {}
                for _,widget in ipairs(scroll.children) do
                    local path = widget:GetUserData("path")
                    if path and widget.GetValue then
                        local id = path[#path]
                        if controls[id]~=nil then controls[id]=false else controls[id]=widget end
                    end
                end
                local usable = true
                for _,item in ipairs(items) do
                    local w = controls[item.id]
                    local option = w and w:GetUserData("option")
                    if not option or option.type~="toggle" or w.tristate then usable=false end
                end
                if usable then
                    gallery.look(self)
                    local deck = self.decks[#items]
                    if not deck then
                        local slots = {}
                        for i,item in ipairs(items) do
                            slots[i]={id=tostring(i),title=item.title,description=item.description}
                        end
                        deck = lib.NewChoiceCards(self.frame,slots,function(id)
                            if not deck.controls then return false,true end
                            local w = deck.controls[id]
                            return w:GetValue(),w.disabled
                        end,function(id,value)
                            deck.controls[id]:Fire("OnValueChanged",value)
                        end,true)
                        deck.slots = slots
                        self.decks[#items] = deck
                    end
                    deck.controls,deck.first = {},controls[items[1].id]
                    for i,item in ipairs(items) do
                        local w = controls[item.id]
                        deck.slots[i].title = item.title
                        deck.buttons[i].help:SetText(item.description)
                        deck.controls[tostring(i)] = w
                        self.cards[w] = deck
                    end
                end
            end
            dressCommands(self,scroll,inheritedStyle(self.frame))
            scroll:SetUserData(paneType,self)
            scroll:SetLayout(rows)
            scroll:DoLayout()
        end
        return gui:RegisterAsContainer(pane)
    end,1)
end

local function scrollWheel(s,delta)
    local range=math.max(0,math.floor(s:GetVerticalScrollRange()))
    local offset=math.min(s:GetVerticalScroll(),range)
    local target=math.max(0,math.min(range,offset-delta*32))
    if target~=offset then
        s:SetVerticalScroll(target)
        return
    end
    if s.page and delta~=0 and s.page(delta<0 and 1 or -1) then return end
    -- Only chain shared viewports. Drawers and host wheel handlers are boundaries.
    local parent=s:GetParent()
    while parent do
        local handler=parent:GetScript("OnMouseWheel")
        if handler then
            if handler==scrollWheel then scrollWheel(parent,delta) end
            return
        end
        parent=parent:GetParent()
    end
end

local function viewport(parent)
    local scroll = CreateFrame("ScrollFrame",nil,parent,"UIPanelScrollFrameTemplate")
    local body = CreateFrame("Frame",nil,scroll)
    scroll.scrollBarHideable=true
    scroll:SetScrollChild(body)
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel",scrollWheel)
    return scroll,body
end

-- Restore only an unfinished standard input at the same option path and scope.
local function editState(container, saved)
    for _,child in ipairs(container.children or {}) do
        if child.type=="EditBox" and child.editbox and not child.disabled then
            local path = child:GetUserData("path")
            local key = path and table.concat(path,"\0")
            if key and saved and saved.key==key then
                child:SetText(saved.text)
                child:SetFocus()
                child.editbox:SetCursorPosition(saved.cursor)
                return saved
            elseif key and not saved and child.editbox:HasFocus() then
                return {key=key,text=child:GetText(),cursor=child.editbox:GetCursorPosition()}
            end
        elseif child.children then
            local result = editState(child,saved)
            if result then return result end
        end
    end
end

-- Native top-level compositing keeps each window's paint together. Separate
-- the input levels too, including drawers and their nested controls.
-- The client can protect what a frame of another addon answers. Use `other` then.
local function readable(value,other)
    if issecretvalue and issecretvalue(value) then return other end
    return value
end
local function windowOwner(hit)
    hit=readable(hit)
    while hit and hit~=UIParent and not readable(hit:IsForbidden(),true) do
        for _,w in ipairs(windows) do
            if w==hit then return w end
        end
        hit=readable(hit:GetParent())
    end
end

local function forgetWindow(f)
    for i,w in ipairs(windows) do
        if w==f then table.remove(windows,i); break end
    end
    if #windows<2 and windows.clicks then windows.clicks:UnregisterEvent("GLOBAL_MOUSE_DOWN") end
end

-- Find what other addons show on one layer: the level of each frame and the highest level inside it.
-- A frame with a protected visibility counts as visible. One with a protected layer or level is left out.
local function visibleChildren(f,ours)
    local found={}
    for _,child in ipairs({f:GetChildren()}) do
        child=readable(child)
        if child and not ours[child] and not (child.IsForbidden and readable(child:IsForbidden(),true))
            and readable(child:IsVisible(),true) then found[#found+1]=child end
    end
    return found
end
local function topLevel(f,layer,ours)
    local level=readable(f:GetFrameLevel(),0)
    for _,child in ipairs(visibleChildren(f,ours)) do
        if readable(child:GetFrameStrata())==layer then level=math.max(level,topLevel(child,layer,ours)) end
    end
    return level
end
local function findOthers(f,layer,ours,others)
    for _,child in ipairs(visibleChildren(f,ours)) do
        if readable(child:GetFrameStrata())==layer then others[#others+1]={readable(child:GetFrameLevel(),0),topLevel(child,layer,ours)}
        else findOthers(child,layer,ours,others) end
    end
end
local function raiseWindow(f)
    if not f:IsVisible() or windows[#windows]==f then return end
    clearFocus()
    local focus=_G.GetCurrentKeyBoardFocus and GetCurrentKeyBoardFocus()
    local owner=windowOwner(focus)
    if owner and owner~=f then focus:ClearFocus() end
    forgetWindow(f)
    windows[#windows+1]=f
    f:Raise()
    -- This window goes above every other addon on its layer. The others keep
    -- their order against those addons. Use the lowest levels that do this,
    -- so they do not grow each time the player switches windows.
    local ours,others,same,layer={},{},{},f:GetFrameStrata()
    for _,w in ipairs(windows) do
        ours[w]=true
        if w:GetFrameStrata()==layer then same[#same+1]=w end
    end
    findOthers(UIParent,layer,ours,others)
    local level=-31
    for i,w in ipairs(same) do
        level=level+32
        for _,other in ipairs(others) do
            if w==f or other[1]<=w:GetFrameLevel() then level=math.max(level,other[2]+1) end
        end
        level=math.min(level,9900-32*(#same-i)) -- the client stops at 10000
        w:SetFrameLevel(level)
    end
    if #windows==2 then
        if not windows.clicks then
            windows.clicks=CreateFrame("Frame")
            windows.clicks:SetScript("OnEvent",function()
                -- A click on an exposed control need not reach its root.
                local owner=windowOwner(GetMouseFoci()[1])
                if owner then raiseWindow(owner) end
            end)
        end
        windows.clicks:RegisterEvent("GLOBAL_MOUSE_DOWN")
    end
end

local function windowRoot(f)
    f:Hide()
    f:SetFrameStrata("DIALOG")
    f:SetToplevel(true)
    f:SetFlattensRenderLayers(true)
    f:SetScript("OnShow",raiseWindow)
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:SetPoint("CENTER")
    f:EnableMouse(true)
    f:EnableMouseWheel(true)
    f:SetScript("OnMouseWheel",function() end)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart",function() raiseWindow(f); f:StartMoving() end)
    f:SetScript("OnDragStop",f.StopMovingOrSizing)
end

local function windowFrame(host,view,minimum)
    minimum=minimum or 270
    local f,surface = lib.NewPanel(host.parent or UIParent,host.rgb,host.style)
    assert(f,surface)
    view.frame,view.surface = f,surface
    skin.redraw[f]=function() if f:IsShown() then view.Refresh() end end
    roots[f]=host.buttonStyle
    popupColors[f]=host.popupRgb
    windowRoot(f)
    skin.windows[f]=surface
    f:HookScript("OnShow",skin.fit)
    f:SetResizable(true)
    f:SetResizeBounds(340,minimum)
    f:SetSize(math.max(340,math.min(host.width or 940,UIParent:GetWidth()-32)),
        math.max(minimum,math.min(host.height or 620,UIParent:GetHeight()-32)))
    -- Before the host restores a saved place, else the window moves at each login.
    skin.fit(f,true)
    local grip = CreateFrame("Button",nil,f)
    grip:SetPoint("BOTTOMRIGHT",-2,2)
    grip:SetSize(18,18)
    grip:SetNormalTexture(skin.media(grip,"icon","window.media.size-grip","Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up"))
    grip:SetScript("OnMouseDown",function() f:StartSizing("BOTTOMRIGHT") end)
    grip:SetScript("OnMouseUp",function() f:StopMovingOrSizing() end)
    return f,surface
end

-- Reserved routes never delegate to a registered group or a legacy opener.
local profiles={renderers=lib.profileRenderers}
local function profileRoute(id,path)
    if type(id)=="string" and id:lower()=="profiles" then return true end
    for _,key in ipairs(path or {}) do
        if key:lower()=="profiles" then return true end
    end
end

-- A hidden receiver can retain the Escape it consumed. Keep it mouse-only
-- through lockdown, when changing keyboard propagation is restricted.
local function keyboardFrame(f,keyDown,release)
    local function arm()
        if InCombatLockdown() then return end
        f:SetPropagateKeyboardInput(true)
        f:EnableKeyboard(true)
    end
    f:SetScript("OnKeyDown",function(self,key)
        if not InCombatLockdown() and self:IsKeyboardEnabled() then keyDown(self,key) end
    end)
    f:EnableKeyboard(false)
    f:HookScript("OnShow",function()
        f:RegisterEvent("PLAYER_REGEN_DISABLED")
        f:RegisterEvent("PLAYER_REGEN_ENABLED")
        arm()
    end)
    f:HookScript("OnHide",function()
        if f:IsVisible() then return end -- a cancellation callback reopened the frame
        f:EnableKeyboard(false)
        f:UnregisterEvent("PLAYER_REGEN_DISABLED")
        f:UnregisterEvent("PLAYER_REGEN_ENABLED")
    end)
    f:HookScript("OnEvent",function(_,event)
        if event=="PLAYER_REGEN_DISABLED" then
            if not InCombatLockdown() then f:SetPropagateKeyboardInput(true) end
            f:EnableKeyboard(false)
            if release then release() end
        elseif event=="PLAYER_REGEN_ENABLED" and f:IsVisible() then arm() end
    end)
end

local activeLayer,canFocus,escapeFrame
local function buildWindow(host, gui, registry, dialog, view, navigation, firstAddon, addonTitle)
    if gui then registerPane(gui) end
    local recover=host.recovery or (not gui and {})
    local f,surface=windowFrame(host,view)
    formLayouts[f]=view.formLayout
    local icon = f:CreateTexture(nil,"ARTWORK")
    icon:SetTexture(host.icon or skin.media(icon,"icon","settings.media.coin","Interface\\Buttons\\UI-GroupLoot-Coin-Up"))
    place(icon,f,14,12,32,32)
    surface.icon = icon
    local title = label(f,"GameFontNormalLarge",host.title,56,10,220,"settings")
    title:SetTextColor(skin.tone(title,"text","text.primary",unpack(cream)))
    local scope = label(f,"GameFontHighlightSmall","",56,33,240,"settings")
    local divider = rule(f,1,55,100,1)
    surface.accent = divider
    surface.text = function(alpha)
        title:SetAlpha(skin.see(title,alpha))
        scope:SetAlpha(skin.see(scope,alpha))
    end
    view.close = closeButton(f, view, host.closeStyle=="glyph" and 4 or 11, host.closeStyle)
    local actions = {}
    for _,key in ipairs({"undo","guide"}) do
        local a = host[key]
        if a then
            local b = action(f,a.title,a.run)
            actions[#actions+1] = {button=b,config=a}
        end
    end
    local nav, list = viewport(f)
    local heading = label(f,"GameFontNormalLarge","",0,0,100,"settings")
    local hint = label(f,"GameFontHighlightSmall","",0,0,100,"settings")
    if view.formLayout.headings=="rule" then
        heading:SetTextColor(skin.tone(heading,"text","text.primary",unpack(cream)))
        hint:SetTextColor(skin.tone(hint,"muted","settings.navigation.hint",.72,.76,.8))
    end
    local area = CreateFrame("Frame",nil,f)
    local pages,order,choices,links = {},{},{},{}
    local lastGroup
    for i,page in ipairs(navigation) do
        local id = page.id
        pages[id],order[i],choices[i] = page,id,{id=id,title=page.title}
        local b = action(list,page.title,function() view.Select(id) end,true)
        local group = page.group
        if i>=firstAddon then group = addonTitle end
        if group and (i==firstAddon or group~=lastGroup) then
            b.group = label(list,"GameFontNormalSmall",group,0,0,150,"settings")
        end
        lastGroup = group
        links[id] = b
    end
    local pane,picker,current,watching,pending
    function view.HasPage(id) return pages[id]~=nil and not pages[id].legacy end
    local back
    local function unmark()
        if view.highlight then
            view.highlight:Hide()
            view.highlight:ClearAllPoints()
            view.highlight:SetParent(area)
        end
    end
    local bodies = {}
    local recovery,failedPage,leaving
    local disposers={}
    function view.ScrollToTop()
        if current and current.scroll then current.reset=true; current.scroll:SetVerticalScroll(0) end
    end
    function view.OnLeave(fn,key)
        assert(type(fn)=="function")
        disposers[key or fn]=fn
    end
    function view.Guard(fn)
        local token=disposers
        return function(...)
            if token==disposers and f:IsShown() and not failedPage then return fn(...) end
        end
    end
    local function release()
        back=nil
        unmark()
        local oldCallbacks=disposers
        disposers={}
        leaving=true
        for _,fn in pairs(oldCallbacks) do pcall(fn) end
        leaving=nil
        failedPage=nil
        if recovery then recovery.frame:Hide(); view.status=nil end
        if pane then
            local old = pane
            pane,view.pane = nil,nil
            gui:Release(old)
        end
        if current then current.scroll:Hide() current=nil end
        view.collection=nil
    end
    local function cleanup()
        pending = nil
        if watching then registry.UnregisterCallback(view,"ConfigTableChange") watching=nil end
        release()
        if picker then picker.Clear() end
    end
    f:SetScript("OnHide",function()
        if f:IsVisible() then return end -- a late event from building the frame, after it opened
        if f:IsShown() then f:Hide() end -- parent disappeared while the root was shown
        forgetWindow(f)
        cleanup()
    end)
    function view.Close()
        if leaving then return nil,"busy" end
        local visible=f:IsVisible()
        f:Hide()
        if not visible then cleanup() end
    end
    keyboardFrame(f,function(_,key)
        local inspector=view.collection and view.collection.inspector
        local child=picker and picker.menu.frame:IsShown() and picker.menu
            or inspector and inspector.frame:IsShown() and inspector
        if not activeLayer(f,key=="ESCAPE") and not (key=="ESCAPE" and child and activeLayer(child.frame)) then
            f:SetPropagateKeyboardInput(true)
            return
        end
        local move = IsAltKeyDown() and (key=="UP" or key=="DOWN")
        f:SetPropagateKeyboardInput(key~="ESCAPE" and not move)
        if key=="ESCAPE" and child then child.Close()
        elseif key=="ESCAPE" and back then view.Back()
        elseif key=="ESCAPE" then view.Close()
        elseif move then
            for i,id in ipairs(order) do
                if id==view.id then
                    view.Select(order[(i-1+(key=="UP" and -1 or 1))%#order+1])
                    return
                end
            end
        end
    end)
    local function updateHeader()
        scope:SetText(host.scope and host.scope() or "")
        for _,a in ipairs(actions) do
            a.button:Update(false,a.config.enabled and not a.config.enabled())
        end
    end
    local measuring
    local function layout(page)
        measuring=true
        local ok,w,h = pcall(gallery.size,f)
        measuring=nil
        if not ok then error(w,0) end
        local compact = w<580 or h<410
        local x,y = compact and 16 or 206,compact and 104 or 72
        local right = 50
        for _,a in ipairs(actions) do
            local width = math.max(56,a.button.title:GetStringWidth()+25)
            right = right+width
            place(a.button,f,w-right,12,width,30)
            right = right+6
        end
        title:SetWidth(math.max(60,w-right-56))
        scope:SetWidth(math.max(60,w-right-56))
        if failedPage then
            scope:SetText("")
            for _,a in ipairs(actions) do a.button:Update(false,true) end
        else updateHeader() end
        divider:SetWidth(w-2)
        nav:SetShown(not compact)
        if compact then
            if not picker then
                picker = assert(lib.NewControl(f,{kind="dropdown",choices=choices,width=w-32,
                    get=function()return view.id end,set=function(id)view.Select(id)end}))
                view.picker=picker
            end
            local pw=math.min(228,w-32)
            place(picker.frame,f,16,60,pw,picker.Refresh(pw))
            picker.frame:Show()
        else
            if picker then picker.Clear() end
            place(nav,f,10,66,158,h-84)
            local top,selectedTop,selectedBottom = 0
            for i,p in ipairs(navigation) do
                local b = links[p.id]
                if b.group then
                    b.group:ClearAllPoints()
                    b.group:SetPoint("TOPLEFT",10,-top-10)
                    top = top+18+b.group:GetStringHeight()
                end
                local indent = i>1 and i<firstAddon and p.sub and 14 or 0
                b:Update(p==page,false)
                b.title:SetText((p==page and ">  " or "")..p.title)
                local bh = math.max(32,b.title:GetStringHeight()+12)
                place(b,list,indent,top,158-indent,bh)
                if p==page then selectedTop,selectedBottom=top,top+bh end
                top = top+bh+2
            end
            list:SetSize(158,top)
            local offset = math.min(nav:GetVerticalScroll(),selectedTop)
            nav:SetVerticalScroll(math.max(0,offset,selectedBottom-nav:GetHeight()))
        end
        local width = w-x-18
        -- The page picker already names the active page in compact mode.
        heading:SetShown(not compact)
        if not compact then
            heading:ClearAllPoints()
            heading:SetPoint("TOPLEFT",x,-y)
            heading:SetWidth(width)
            heading:SetText(page.title)
            y = y+heading:GetStringHeight()+8
        end
        hint:ClearAllPoints()
        hint:SetPoint("TOPLEFT",x,-y)
        hint:SetWidth(width)
        hint:SetText(page.help or "")
        if page.help then y = y+hint:GetStringHeight()+(page.id=="profiles" and 8 or 18) end
        place(area,f,x,y,width,math.max(50,h-y-20))
        return width
    end
    local function render(page,resize)
        unmark()
        local previous = scope:GetText()
        local w = layout(page)
        local renderPage=page.render
        if profileRoute(page.id,page.path) and not profiles.renderers[renderPage] then
            error("NewProfilesPage required")
        end
        if renderPage then
            if not bodies[page] then
                local scroll,body = viewport(area)
                bodies[page] = {scroll=scroll,body=body}
            end
            current = bodies[page]
            local s,body = current.scroll,current.body
            local offset = s:GetVerticalScroll()
            current.reset=nil
            place(s,area,0,0,w-26,area:GetHeight())
            s:Show()
            body:SetWidth(w-26)
            local height = renderPage(body,w-26,view,area:GetHeight())
            assert(atLeast(height,0),"page height")
            body:SetHeight(math.max(1,height))
            s:SetVerticalScroll(current.reset and 0 or math.max(0,math.min(offset,height-area:GetHeight())))
        else
            if not pane then
                pane = gui:Create(paneType)
                view.pane = pane
                pane.frame:SetParent(area)
                pane.frame:SetAllPoints(area)
                pane.page,pane.updateHeader = page,updateHeader
            end
            if resize then pane:DoLayout() return end
            local editing = previous==scope:GetText() and editState(pane)
            dialog:Open(host.app,pane,unpack(page.path or {page.id}))
            if editing then editState(pane,editing) end
        end
    end
    local function failed(id,reason)
        if profileRoute(id,pages[id] and pages[id].path) then return nil,"NewProfilesPage required" end
        view.Close()
        if gui and host.fallback then host.fallback(id,reason) end
        return nil,reason
    end
    local function showFailure(page,reason)
        local w=layout(page)
        recovery=recovery or assert(lib.NewStatus(area))
        recovery.frame:Hide()
        recovery.frame:SetPoint("TOPLEFT")
        local opts=recover
        local text=opts.message and opts.message(page.id,page.title,reason) or
            "Could not load "..page.title..". Try again or select another page."
        assert(recovery.Render(w,"error",host.title,text,opts.retry or "Retry",view.Retry))
        recovery.frame:Show()
        view.status=recovery
    end
    local function diagnose(page,phase,reason)
        if recover.report then pcall(recover.report,page.id,phase,reason) end
    end
    local function present(page,phase)
        if failedPage then
            if phase=="refresh" then return true end
            if phase~="resize" then release() end
        end
        local ok,reason
        if failedPage then ok,reason=pcall(showFailure,page)
        else ok,reason=pcall(render,page,phase=="resize") end
        if ok then return true end
        if not recover then error(reason,0) end
        pending=nil
        local recovering=failedPage
        pcall(release)
        failedPage=page
        diagnose(page,phase,reason)
        if not recovering then
            ok,reason=pcall(showFailure,page,reason)
            if ok then return true end
            diagnose(page,"recovery",reason)
        end
        return nil,reason
    end
    function view.Retry()
        if failedPage and f:IsShown() then return present(failedPage,"retry") end
    end
    local function selectPage(id,page,phase)
        pending = nil
        if phase~="refresh" then back=nil end
        if id~=view.id then release() end
        if not InCombatLockdown() then f:SetPropagateKeyboardInput(true) end
        view.id = id
        f:Show()
        if registry and not watching then
            registry.RegisterCallback(view,"ConfigTableChange",function(_,app)
                if app~=host.app or pending or failedPage then return end
                local token = {}
                pending = token
                C_Timer.After(0,function() if pending==token then view.Refresh() end end)
            end)
            watching=true
        end
        return present(page,phase)
    end
    function view.Select(id,phase)
        if leaving then return nil,"busy" end
        local page = pages[id]
        if not page or page.legacy then return failed(id,"legacy page") end
        local ok,result,reason = pcall(selectPage,id,page,phase or (f:IsShown() and "select" or "open"))
        if not ok then
            if recover then diagnose(page,"shell",result); return nil,result end
            return failed(id,result)
        end
        return result,reason
    end
    function view.Open(id)
        if leaving then return nil,"busy" end
        if f:IsVisible() then raiseWindow(f) end
        return view.Select(id or view.id or order[1])
    end
    function view.Refresh()
        if f:IsShown() then return view.Select(view.id,"refresh") end
    end
    -- Only index explicit host-provided links. Never enumerate options or
    -- retain an Ace widget across page changes.
    local function unavailable(target)
        if target.disabled then return target.disabled() end
    end
    local function findWidget(container,path)
        for _,child in ipairs(container.children or {}) do
            local keys=child:GetUserData("path")
            if keys and #keys==#path then
                local match=true
                for i,k in ipairs(path) do if k~=keys[i] then match=false; break end end
                if match then return child end
            end
            if child.children then
                local found=findWidget(child,path)
                if found then return found end
            end
        end
    end
    local function locate(page,target)
        if current then
            if not target.resolve then return nil,"target" end
            local row,why=target.resolve(current.body,view)
            if not row then return nil,why or "hidden" end
            return row.frame or row,row.Focus
        end
        local scroll=pane and pane.children[1]
        if not scroll or scroll.type~="ScrollFrame" then return nil,"hidden" end
        local path=target.path
        if not path then
            path={unpack(page.path or {page.id})}
            path[#path+1]=target.id
        end
        local widget=findWidget(scroll,path)
        if not widget then return nil,"hidden" end
        if widget.disabled then return nil,"disabled" end
        local deck=pane.cards[widget]
        if deck then
            for slot,control in pairs(deck.controls) do
                if control==widget then return deck.buttons[tonumber(slot)] end
            end
        end
        return widget.frame,widget.SetFocus and function() widget:SetFocus() end
    end
    function view.Back()
        if not back then return nil,"back" end
        local restore=back
        back=nil
        return restore()
    end
    function view.Reveal(id,key,restore)
        local page=pages[id]
        if not page or page.legacy or (restore and type(restore)~="function") then return nil,"target" end
        local target
        for _,item in ipairs(page.targets or {}) do if item.id==key then target=item; break end end
        if not target then return nil,"target" end
        local reason=unavailable(target)
        if reason then return nil,reason end
        if target.expand then target.expand() end
        local ok,why=view.Open(id)
        if not ok or failedPage then return nil,why or "page" end
        back=restore
        local frame,focus=locate(page,target)
        if not frame then return nil,focus end
        local scroll=current and current.scroll or pane.children[1]
        local body=current and current.body or scroll.content
        local viewportFrame=current and scroll or scroll.scrollframe
        local parent=frame
        while parent and parent~=body do parent=parent:GetParent() end
        if not parent or not frame:IsVisible() then return nil,"hidden" end
        local top,y=body:GetTop(),frame:GetTop()
        local distance=top and y and top-y*frame:GetEffectiveScale()/body:GetEffectiveScale()
        if not distance then
            -- A scroll child can lack screen coordinates during its first layout.
            local child=frame
            distance=0
            while child~=body do
                local point,relative,to,_,dy=child:GetPoint(1)
                if point~="TOPLEFT" or to~="TOPLEFT" or relative~=child:GetParent() then
                    return nil,"layout"
                end
                distance=distance-dy
                child=relative
            end
        end
        local height=viewportFrame:GetHeight()
        local range=math.max(0,body:GetHeight()-height)
        local offset=math.min(range,math.max(0,distance-8))
        if current then scroll:SetVerticalScroll(offset)
        elseif range>0 then scroll.scrollbar:SetValue(math.ceil(offset*1000/range)) end
        if not view.highlight then
            local mark=CreateFrame("Frame",nil,body)
            color(mark,skin.tone(mark,"selection","settings.row.reveal",1,.77,.3,.12))
            stripe(mark)
            view.highlight=mark
        end
        local mark=view.highlight
        mark:SetParent(body)
        mark:SetFrameLevel(frame:GetFrameLevel()+1)
        mark:SetAllPoints(frame)
        mark:Show()
        if focus then focus() end
        return true
    end
    function view.NewSearch(parent,options)
        options=options or {}
        if type(options)~="table" or (options.unavailable and type(options.unavailable)~="function") then
            return nil,"search"
        end
        local index,search={}
        for _,page in ipairs(navigation) do
            for _,item in ipairs(page.targets or {}) do
                index[#index+1]={page=page,target=item,
                    text=(item.title.." "..page.title.." "..table.concat(item.aliases or {}," ")):lower()}
            end
        end
        local function items()
            local data={}
            for i,entry in ipairs(index) do
                local t=entry.target
                data[i]={id=tostring(i),title=t.title,detail=entry.page.title,disabledReason=unavailable(t)}
            end
            return data
        end
        local function match(item,q)
            return index[tonumber(item.id)].text:find(q:lower(),1,true)
        end
        local function choose(i)
            local link=index[tonumber(i)]
            local from,origin=view.id,current
            local offset=origin and origin.scroll:GetVerticalScroll()
            local function restore()
                if from and from~=view.id then
                    if not view.Open(from) then return nil,"page" end
                else unmark() end
                if origin and origin==current then origin.scroll:SetVerticalScroll(offset) end
                if search.frame:IsVisible() then search.search:SetFocus() end
                return true
            end
            local ok,reason=view.Reveal(link.page.id,link.target.id,restore)
            if not ok then
                if back==restore then view.Back() end
                if options.unavailable then options.unavailable(reason) end
            end
        end
        local why
        search,why=lib.NewTracker(parent,{items=items,match=match,select=choose,
            empty=options.empty,searchDelay=options.searchDelay})
        return search,why
    end
    f:SetScript("OnSizeChanged",function()
        if f:IsShown() and view.id and not measuring then
            local ok,reason=pcall(present,pages[view.id],"resize")
            if not ok then
                if recover then diagnose(pages[view.id],"resize",reason)
                else failed(view.id,reason) end
            end
        end
    end)
end

function lib.NewSettingsWindow(host)
    if type(host)=="table" and not validCloseStyle(host.closeStyle) then return nil,"closeStyle" end
    if type(host)=="table" and host.buttonStyle~=nil and not palettes[host.buttonStyle] then return nil,"buttonStyle" end
    if type(host)~="table" or not validText(host.app) or not validText(host.title)
        or not entriesValid(host.pages) then return nil,"settings" end
    local tint=gallery.colors(host)
    if tint then return nil,tint end
    if host.pageOrder~=nil and host.pageOrder~="given" then return nil,"pageOrder" end
    if host.personalProfiles~=nil and type(host.personalProfiles)~="boolean" then return nil,"personalProfiles" end
    if not gallery.validLayout(host.formLayout) then return nil,"formLayout" end
    local navigation,firstAddon,reserved = orderedPages(host.pages,host.pageOrder)
    if not host.pageOrder and not reserved.home then return nil,"home" end
    local addonTitle = host.addonTitle or (reserved.profiles and reserved.profiles.group)
        or (reserved.about and reserved.about.group) or (reserved.advanced and reserved.advanced.group)
        or "Addon"
    if not validText(addonTitle) then return nil,"addonTitle" end
    for _,key in ipairs({"guide","undo"}) do
        local a = host[key]
        if a and (type(a)~="table" or not validText(a.title) or type(a.run)~="function"
            or (a.enabled and type(a.enabled)~="function")) then return nil,key end
    end
    local r=host.recovery
    if r and (type(r)~="table" or (r.message and type(r.message)~="function")
        or (r.retry and not validText(r.retry)) or (r.report and type(r.report)~="function")) then
        return nil,"recovery"
    end
    if host.fallback and type(host.fallback)~="function" then return nil,"fallback" end
    if host.native~=nil and type(host.native)~="boolean" then return nil,"native" end
    local gui,registry,dialog
    if not host.native then
        gui = stub:GetLibrary("AceGUI-3.0",true)
        registry = stub:GetLibrary("AceConfigRegistry-3.0",true)
        dialog = stub:GetLibrary("AceConfigDialog-3.0",true)
        if not gui or not gui.RegisterAsContainer or not registry or not registry.GetOptionsTable or not registry.RegisterCallback
            or not registry.UnregisterCallback or not dialog or not dialog.Open then return nil,"Ace3" end
    end
    for i,page in ipairs(navigation) do
        if page.path and type(page.path)~="table" then return nil,"path" end
        for _,key in ipairs(page.path or {}) do if not validText(key) then return nil,"path" end end
        if profileRoute(page.id,page.path) then
            page=profiles.mount(page)
            navigation[i]=page
        end
        if page.targets then
            if page.legacy or not entriesValid(page.targets) then return nil,"targets" end
            for _,target in ipairs(page.targets) do
                if (target.aliases and type(target.aliases)~="table")
                    or (page.render and type(target.resolve)~="function")
                    or (target.disabled and type(target.disabled)~="function")
                    or (target.expand and type(target.expand)~="function")
                    or (target.path and type(target.path)~="table") then return nil,"target" end
                for _,key in ipairs(target.path or {}) do if not validText(key) then return nil,"path" end end
                for _,key in ipairs(target.aliases or {}) do if not validText(key) then return nil,"alias" end end
            end
        end
        if page.render and type(page.render)~="function" then return nil,"render" end
        if host.native and (not page.render or page.legacy) then return nil,"renderer",page.id end
        if page.cards and not entriesValid(page.cards,"description") then return nil,"cards" end
        if not page.render and not page.legacy and not registry:GetOptionsTable(host.app) then
            return nil,"unregistered app"
        end
    end
    local layout=host.formLayout or {}
    local view = {pageOrder=host.pageOrder,firstPage=navigation[1].id,personalProfiles=host.personalProfiles,
        formLayout={headings=layout.headings,actions=layout.actions,maxWidth=layout.maxWidth}}
    local ok,reason = pcall(buildWindow,host,gui,registry,dialog,view,navigation,firstAddon,addonTitle)
    if not ok then
        if view.frame then view.frame:Hide() end
        return nil,reason
    end
    return view
end

do
    -- Blizzard keeps published categories for the session. Keep one native
    -- canvas per key, dropping the window and router when the host releases.
    local launchers=lib.launchers
    local function publish(s,api)
        local root
        for _,item in ipairs(s.rows) do
            local frame=CreateFrame("Frame")
            frame:Hide()
            local function run()
                if s.view then s.view.Activate(item.key) end
            end
            local button=assert(lib.NewControl(frame,{kind="button",title=item.action,width=240,run=run}))
            item.button=button
            button.frame:Hide()
            button.frame:SetPoint("TOPLEFT",16,-16)
            if root then
                assert(api.RegisterCanvasLayoutSubcategory(root,frame,item.title))
            else
                root=assert(api.RegisterCanvasLayoutCategory(frame,item.title))
            end
        end
        -- Publishing can throw after the category is visible. Never retry
        -- that final step and accidentally leave two roots in Game Settings.
        s.publishing=true
        return api.RegisterAddOnCategory(root)
    end

    function lib.NewSettingsLauncher(window,o)
        if type(window)~="table" or type(window.Open)~="function" or type(window.HasPage)~="function"
            or type(o)~="table" or not validText(o.app) or not validText(o.title) or not validText(o.action)
            or (o.open~=nil and type(o.open)~="function") then return nil,"launcher" end
        local categories=o.categories
        if categories==nil then categories={{id=window.firstPage or "home",title=o.title}} end
        if not entriesValid(categories) then return nil,"categories" end
        local ordered=orderedPages(categories,window.pageOrder)
        for i in pairs(categories) do if not ordered[i] then return nil,"categories" end end
        if not window.pageOrder and ordered[1].id~="home" then return nil,"home" end
        local s=launchers[o.app]
        if s then
            if s.busy then return nil,"busy" end
            if s.publishing then return nil,"publish" end
            if (s.window and s.window~=window) or #ordered~=#s.rows then return nil,"conflict" end
        end
        local rows,keys={},{}
        for i,page in ipairs(ordered) do
            local key=page.key or page.id
            if (page.key~=nil and not validText(page.key)) or keys[key] or not window.HasPage(page.id)
                or (page.action~=nil and not validText(page.action)) then return nil,"category",page.id end
            local title=i==1 and o.title or page.title
            local caption=page.action or o.action
            if s then
                local prior=s.rows[i]
                if prior.key~=key or prior.id~=page.id or prior.title~=title or prior.action~=caption then
                    return nil,"conflict"
                end
            end
            rows[i]={key=key,id=page.id,title=title,action=caption}
            keys[key]=rows[i]
        end
        if not s then
            local api=_G.Settings
            if type(api)~="table" or type(api.RegisterCanvasLayoutCategory)~="function"
                or (#rows>1 and type(api.RegisterCanvasLayoutSubcategory)~="function")
                or type(api.RegisterAddOnCategory)~="function" then return nil,"unavailable" end
            if InCombatLockdown() then return nil,"combat" end
            s={rows=rows,keys=keys,busy=true}
            launchers[o.app]=s
            local ok,result=pcall(publish,s,api)
            s.busy=nil
            if not ok or result==false then
                if not s.publishing then launchers[o.app]=nil end
                return nil,"publish"
            end
            s.publishing=nil
        end
        s.window,s.open=window,o.open or window.Open
        if s.view then return s.view end
        local view={}
        s.view=view
        local function activate(item)
            local game=_G.SettingsPanel
            if game and game:IsShown() then
                game:Close(true)
                if game:IsShown() then return nil,"pending" end
            end
            if s.view~=view or InCombatLockdown() then return nil,"unavailable" end
            local ok,reason=s.open(item.id)
            if ok==nil and not reason then return true end
            return ok,reason
        end
        function view.Activate(key)
            if s.busy then return nil,"busy" end
            if InCombatLockdown() then return nil,"combat" end
            local item=s.keys[key]
            if s.view~=view or not item or not item.button.frame:IsVisible() then return nil,"unavailable" end
            s.busy=true
            local ok,opened,reason=pcall(activate,item)
            s.busy=nil
            if not ok then return nil,opened end
            return opened,reason
        end
        function view.Focus(key)
            local item=s.keys[key]
            if s.view~=view or not item or s.busy then return nil,"unavailable" end
            return item.button.Focus()
        end
        function view.Release()
            if s.view~=view then return end
            s.view,s.open,s.window=nil,nil,nil
            for _,item in ipairs(s.rows) do item.button.frame:Hide() end
        end
        for _,item in ipairs(s.rows) do item.button.frame:Show() end
        return view
    end

end

do
    -- Ace has no public unregister. Reattach only to the exact getter and source
    -- we previously registered. Never replace another addon's registration.
    local claims=lib.settingsClaims
    local event="ConfigTableChange"
    local ui="LibThatThat-1.0"
    local inherited={"get","set","func","confirm","hidden","disabled","validate"}
    local named={"get","set","func","confirm","hidden","disabled","validate","values","sorting","hasAlpha"}
    local readable={get=true,name=true,desc=true,disabled=true,hidden=true,values=true,sorting=true,
        confirm=true,confirmText=true,validate=true,hasAlpha=true}
    local fields={toggle=true,multiselect=true,select=true,input=true,range=true,color=true}

    -- Follow only an explicitly requested path. Matching plugin keys across
    -- multiple plugins are ambiguous, so never choose one by iteration order.
    local function describe(tree,path)
        local option=tree
        local d={}
        for index=0,#path do
            if index>0 then
                if option.type~="group" then return nil,"path" end
                local key=path[index]
                local child
                if option.plugins then
                    for _,plugin in pairs(option.plugins) do
                        if plugin[key] then
                            if child then return nil,"ambiguous" end
                            child=plugin[key]
                        end
                    end
                end
                option=child or option.args[key]
            end
            if type(option)~="table" then return nil,"missing" end
            if option.type=="group" and type(option.name)=="string" and option.name:lower()=="profiles" then
                return nil,"profiles"
            end
            d.handler=option.handler or d.handler
            for _,key in ipairs(inherited) do if option[key]~=nil then d[key]=option[key] end end
        end
        local kind=option.type
        if fields[kind] then
            if option.tristate then return nil,"unsupported" end
            if d.confirm then return nil,"confirm" end
            d.func=nil
        else
            d.get,d.set=nil,nil
            if kind=="execute" then
                d.validate=option.validate
            elseif kind=="description" or kind=="header" or kind=="group" then
                d.func,d.validate,d.confirm=nil,nil,nil
            else return nil,"unsupported" end
        end
        d.option,d.arg,d.type=option,option.arg,kind
        d.name,d.desc,d.confirmText=option.name,option.desc,option.confirmText
        d.values,d.sorting,d.hasAlpha=option.values,option.sorting,option.hasAlpha
        d.pattern,d.min,d.max=option.pattern,option.min,option.max
        if option.dialogHidden~=nil then d.hidden=option.dialogHidden
        elseif option.guiHidden~=nil then d.hidden=option.guiHidden end
        for _,key in ipairs(named) do
            if type(d[key])=="string" then
                local method=d.handler and d.handler[d[key]]
                if type(method)~="function" then return nil,"handler" end
                d[key.."Method"],d[key]=d[key],method
            end
        end
        if fields[kind] then
            if type(d.get)~="function" then return nil,"get" end
            if type(d.set)~="function" then return nil,"set" end
        elseif kind=="execute" and type(d.func)~="function" then return nil,"func" end
        return d
    end

    -- Before minor 19, claims lived in the copy that made them, and only that copy
    -- can vouch for a released owner. Keep its lease so two copies never share an app.
    local function inherit(app,source)
        local owner=lib.legacyRegistry and lib.legacyRegistry()
        return owner and owner.Register(app,source) and {source=source,lease=owner} or nil
    end
    function lib.NewSettingsRegistry()
        local ace=stub:GetLibrary("AceConfigRegistry-3.0",true)
        for _,method in ipairs({"GetOptionsTable","RegisterOptionsTable","NotifyChange","RegisterCallback","UnregisterCallback"}) do
            if not ace or type(ace[method])~="function" then return nil,"AceConfigRegistry-3.0" end
        end
        local view,apps={},{}
        local function current(app)
            if not apps then return nil,"released" end
            if not validText(app) then return nil,"app" end
            local state=apps[app]
            if not state then return nil,"unregistered" end
            if ace:GetOptionsTable(app)~=state.getter then return nil,"conflict" end
            return state
        end
        local function changed(_,app)
            local state=current(app)
            if not state or state.delivering then return end
            state.delivering=true
            state.revision=state.revision+1
            state.tree=nil
            local pending={}
            for callback,stop in pairs(state.listeners) do pending[callback]=stop end
            for callback,stop in pairs(pending) do
                if current(app)==state and state.listeners[callback]==stop then
                    local ok,err=pcall(callback,app)
                    if not ok then geterrorhandler()(err) end
                end
            end
            state.delivering=nil
        end
        function view.Register(app,source)
            if not apps then return nil,"released" end
            if not validText(app) then return nil,"app" end
            if type(source)~="function" and (type(source)~="table" or source.type~="group"
                or type(source.args)~="table") then return nil,"options" end
            local getter=ace:GetOptionsTable(app)
            local claim=claims[getter]
            if getter then
                if not claim then
                    claim=inherit(app,source)
                    claims[getter]=claim
                end
                if not claim or not rawequal(claim.source,source) then return nil,"conflict" end
                if claim.active then
                    if apps[app] and apps[app].getter==getter then return true end
                    return nil,"conflict"
                end
            else
                local ok,err=pcall(ace.RegisterOptionsTable,ace,app,source)
                if not ok then return nil,err end
                getter=ace:GetOptionsTable(app)
                if not getter then return nil,"unregistered" end
                claim={source=source}
                claims[getter]=claim
            end
            if not next(apps) then ace.RegisterCallback(view,event,changed) end
            claim.active=true
            apps[app]={getter=getter,revision=0,listeners={}}
            return true
        end
        function view.Subscribe(app,callback)
            local state,why=current(app)
            if not state then return nil,why end
            if type(callback)~="function" then return nil,"callback" end
            local listeners=state.listeners
            if listeners[callback] then return listeners[callback] end
            local function stop()
                if listeners[callback]==stop then listeners[callback]=nil end
            end
            listeners[callback]=stop
            return stop
        end
        function view.Notify(app)
            local state,why=current(app)
            if not state then return nil,why end
            if state.sending or state.delivering then return true end
            state.sending=true
            local ok,err=pcall(ace.NotifyChange,ace,app)
            state.sending=nil
            if not ok then return nil,err end
            return true
        end
        function view.Resolve(app,path)
            local state,why=current(app)
            if not state then return nil,why end
            if type(path)~="table" or #path==0 then return nil,"path" end
            local keys={}
            for i,key in pairs(path) do
                if type(i)~="number" or i<1 or i>#path or i%1~=0
                    or not validText(key) or key:find("%c") then return nil,"path" end
                if key:lower()=="profiles" then return nil,"profiles" end
                keys[i]=key
            end
            for i=1,#path do if not keys[i] then return nil,"path" end end
            local revision=state.revision
            local function active()
                return current(app)==state and state.revision==revision
            end
            if not state.tree then
                if state.loading then return nil,"busy" end
                state.loading=true
                local ok,tree=pcall(state.getter,"dialog",ui)
                state.loading=nil
                if not ok or type(tree)~="table" or tree.type~="group" then return nil,"options" end
                if not active() then return nil,"stale" end
                state.tree=tree
            end
            local tree=state.tree
            local ok,d,reason=pcall(describe,tree,keys)
            if not ok then return nil,"options" end
            if not d then return nil,reason end
            local function info()
                local t={[0]=app,appName=app,options=tree,option=d.option,handler=d.handler,
                    arg=d.arg,type=d.type,uiType="dialog",uiName=ui}
                for i,key in ipairs(keys) do t[i]=key end
                return t
            end
            local binding={info=info(),option=d.option}
            local parent
            if #keys>1 then
                local path={unpack(keys,1,#keys-1)}
                parent,reason=view.Resolve(app,path)
                if not parent then return nil,reason end
            end
            local function call(key,...)
                if parent and key=="hidden" then
                    local ok,hidden=parent.Read(key)
                    if not ok or hidden then return true end
                end
                local value=d[key]
                if type(value)~="function" then return value end
                if d[key.."Method"] then return value(d.handler,info(),...) end
                return value(info(),...)
            end
            local function validate(...)
                if d.pattern and not string.match(...,d.pattern) then return false end
                if not d.validate then return true end
                return call("validate",...)
            end
            function binding.Read(key,...)
                if not readable[key] then return nil,"member" end
                if not active() then return nil,"stale" end
                local ok,a,b,c,e
                if key=="validate" then ok,a=pcall(validate,...)
                else ok,a,b,c,e=pcall(call,key,...) end
                if not ok then return nil,key end
                if not active() then return nil,"stale" end
                return true,a,b,c,e
            end
            local function unchanged()
                if not active() or parent and not parent.Current() then return false end
                local latest=describe(tree,keys)
                if not latest then return false end
                for k,v in pairs(d) do if not rawequal(latest[k],v) then return false end end
                for k,v in pairs(latest) do if not rawequal(d[k],v) then return false end end
                return true
            end
            binding.Current=unchanged
            local function commit(guard,key,...)
                if not active() then return nil,"stale" end
                if (key~="set" and key~="func") or not d[key] then return nil,"member" end
                if not unchanged() then return nil,"stale" end
                if call("hidden") then return nil,"hidden" end
                if call("disabled") then return nil,"disabled" end
                local value,on,b,a=...
                if d.type=="select" or d.type=="multiselect" then
                    local values=call("values")
                    if type(values)~="table" or values[value]==nil then return nil,"choice" end
                end
                if d.type=="toggle" and type(value)~="boolean"
                    or d.type=="multiselect" and type(on)~="boolean"
                    or d.type=="input" and type(value)~="string"
                    or d.type=="range" and (not finite(value) or d.min and value<d.min or d.max and value>d.max)
                    or d.type=="color" and (not level(value) or not level(on) or not level(b)
                        or a~=nil and not level(a))
                    then return nil,"value" end
                local valid=validate(...)
                if type(valid)=="string" then return nil,valid end
                if not valid then return nil,"validate" end
                if d.validate and (call("hidden") or call("disabled")) then return nil,"disabled" end
                if guard and not guard() then return nil,"stale" end
                if not unchanged() then return nil,"stale" end
                if call(key,...)==false then return nil,"rejected" end
                if active() then return view.Notify(app) end
                return true
            end
            function binding.CommitIf(guard,key,...)
                if state.committing or state.delivering then return nil,"busy" end
                state.committing=true
                local ok,result,why=pcall(commit,guard,key,...)
                state.committing=nil
                if not ok then return nil,"callback" end
                return result,why
            end
            function binding.Commit(key,...) return binding.CommitIf(nil,key,...) end
            return binding
        end
        function view.Release()
            if not apps then return end
            if next(apps) then ace.UnregisterCallback(view,event) end
            for _,state in pairs(apps) do
                claims[state.getter].active=nil
                wipe(state.listeners)
                state.tree=nil
            end
            apps=nil
        end
        return view
    end
end

-- Collection state belongs to one host. Providers own the data and localization.
local function collectionText(source,key,default)
    return source.strings and source.strings[key] or default
end

function gallery.fill(own,...)
    if own then return own[1],own[2],own[3] end
    return skin.tone(...)
end

local function collectionPanel(parent,source,owner)
    skin.pending,skin.owner=nil,owner and owner.frame
    local f,surface = gallery.tinted(parent,nil,
        gallery.fill(source.rgb,owner and owner.frame or parent,"surface","collection.panel.fill",.058,.061,.07))
    if source.background then assert(lib.ApplySurface(surface,source.background,1,1)) end
    f.surface = surface
    return f
end

local function showRowTip(self)
    if self.reason or self.tip then
        GameTooltip:SetOwner(self,"ANCHOR_RIGHT")
        local r,g,b=skin.tone(self,nil,"collection.row.tooltip",1,.94,.81,1)
        GameTooltip:SetText(self.reason or self.tip,r,g,b,1,true)
        GameTooltip:Show()
    end
end

local function rowOpacity(b,background,text,icon,edge)
    local fill=(b.edges or b.alternating or b.mark:IsShown()) and 1 or .32
    if b.buttonStyle and (b.buttonStyle=="gold" or skin.of(b)) and b.lightInk~=(background<.7) then
        b.lightInk=background<.7
        paintCommand(b,b.buttonStyle,b.blocked)
    end
    b.fill:SetAlpha(background*fill)
    if b.edges then
        for _,line in ipairs(b.edges) do line:SetAlpha(edge or background) end
    elseif not b.bareIcon and (edge or b.rim) then
        if not b.rim then
            b.rim=borderLines(b)
            for _,line in ipairs(b.rim) do line:SetColorTexture(skin.tone(line,"edge","collection.row.edge",.53,.41,.24,.85)) end
        end
        for _,line in ipairs(b.rim) do line:SetAlpha(edge or 0) end
    end
    b.title:SetAlpha(skin.see(b.title,text))
    b.info:SetAlpha(skin.see(b.info,text))
    b.icon:SetAlpha(icon)
end

local function enterRow(self)
    if self.manualHover then
        self.hovered=true
        self.manualHover:SetShown(not self.reason)
    end
    showRowTip(self)
end

local function collectionRow(parent,command,bareIcon)
    local b=action(parent,"",function(self)
        if self.run and not self.reason then self.run() end
    end,not command or bareIcon,bareIcon)
    b.icon=b:CreateTexture(nil,"ARTWORK")
    b.info=label(b,"GameFontHighlightSmall","",0,0,100,"collection")
    b.info:SetTextColor(skin.tone(b.info,"muted","collection.row.info",.8,.77,.7))
    b.swatches={}
    b:SetScript("OnEnter",enterRow)
    local function leave(self)
        if self.manualHover then self.hovered=nil;self.manualHover:Hide() end
        if GameTooltip:IsOwned(self) then GameTooltip:Hide() end
    end
    b:SetScript("OnLeave",leave)
    b:SetScript("OnHide",leave)
    function b:Bind(text,run,selected,reason)
        self.run,self.reason,self.tip=run,reason,nil
        self:Update(selected,reason~=nil)
        if self.manualHover then self.manualHover:SetShown(self.hovered==true and not reason) end
        self:EnableMouse(true)
        self.title:ClearAllPoints()
        self.title:SetJustifyH("LEFT")
        self.title:SetText(text)
        self.title:SetMaxLines(2)
        self.icon:Hide()
        self.info:Hide()
        for _,s in ipairs(self.swatches) do s:Hide() end
        self:Show()
    end
    function b:Swatch(i,rgb,x,y)
        local s=self.swatches[i] or self:CreateTexture(nil,"OVERLAY")
        self.swatches[i]=s
        s:SetColorTexture(rgb[1],rgb[2],rgb[3],1)
        place(s,self,x,y,9,9)
        s:Show()
    end
    return b
end

local function setOffset(scroll,offset,extent)
    local overflow=math.floor(extent-scroll:GetHeight())
    scroll:SetVerticalScroll(math.max(0,math.min(offset,overflow)))
    local bar=scroll.ScrollBar
    if bar then bar:SetShown(overflow>0) end
end

local function newDetail(parent,owner,source)
    local pane=collectionPanel(parent,source)
    local scroll,body=viewport(pane)
    local icon=pane:CreateTexture(nil,"ARTWORK")
    local heading=label(pane,"GameFontNormalLarge","",50,20,150,"collection")
    heading:SetTextColor(skin.tone(heading,"text","text.primary",unpack(cream)))
    heading:SetMaxLines(2)
    local crumb=label(pane,"GameFontNormalSmall","",50,5,150,"collection")
    crumb:SetMaxLines(1)
    local rows={}
    local function render(w,h,group,item,detail)
        local offset=scroll:GetVerticalScroll()
        if pane.group~=group.id or pane.item~=item.id then offset=0 end
        pane.group,pane.item=group.id,item.id
        icon:SetTexture(item.icon or skin.media(icon,"icon","collection.media.missing-icon",134400))
        place(icon,pane,9,9,34,34)
        heading:SetWidth(w-60)
        heading:SetText(item.title)
        crumb:SetWidth(w-60)
        crumb:SetText(group.title)
        local top=math.min(math.max(52,heading:GetStringHeight()+28),math.max(34,h-36))
        place(scroll,pane,6,top,w-32,math.max(32,h-top-6))
        local width=w-32
        body:SetWidth(width)
        local n,y=0,0
        local function line(text,kind,run,reason)
            n=n+1
            local b=rows[n] or collectionRow(body)
            rows[n]=b
            b:Bind(text,run,false,reason)
            b.title:SetMaxLines(0)
            b.title:SetWidth(width-24)
            b.title:SetPoint("TOPLEFT",12,-6)
            if kind=="header" then b.title:SetTextColor(skin.tone(b.title,"heading","text.accent",unpack(gold)))
            else b.title:SetTextColor(skin.tone(b.title,"text","text.primary",unpack(cream))) end
            b.fill:SetAlpha(run and .8 or 0)
            b:GetHighlightTexture():SetAlpha(run and 1 or 0)
            b:EnableMouse(run~=nil)
            local height=math.max(run and 30 or 20,b.title:GetStringHeight()+12)
            place(b,body,0,y,width,height)
            y=y+height+2
            return b
        end
        if detail.description or item.description then line(detail.description or item.description) end
        for _,key in ipairs({"required","owned","remaining"}) do
            if item[key]~=nil then
                line(collectionText(source,key,({required="Required",owned="Owned",remaining="Remaining"})[key]).."   "..item[key])
            end
        end
        for _,cat in ipairs(source.categories or {}) do
            local on,why=owner.Mark(item,cat,group)
            if on~=nil then
                local b=line("    "..(on and "[x] " or "[ ] ")..cat.label,nil,
                    function() owner.ToggleMark(cat.id) end,why)
                b:Swatch(1,cat.rgb,8,10)
            end
        end
        for _,section in ipairs(detail.sections or {}) do
            if section.title then line(section.title,"header") end
            for _,row in ipairs(section.rows) do
                line(type(row)=="string" and row or row.label.."    "..tostring(row.value))
            end
        end
        for _,a in ipairs(detail.actions or {}) do
            line(a.label,nil,function() owner.Run(a,group,item) end,a.disabledReason)
        end
        for i=n+1,#rows do rows[i]:Hide(); rows[i].run=nil end
        body:SetHeight(math.max(1,y))
        setOffset(scroll,offset,y)
    end
    pane.Render,pane.scroll=render,scroll
    return pane
end

local function collectionInspector(owner,source)
    local f=collectionPanel(UIParent,source,owner)
    windowRoot(f)
    f:SetSize(math.max(300,math.min(430,UIParent:GetWidth()-28)),
        math.max(220,math.min(530,UIParent:GetHeight()-28)))
    label(f,"GameFontNormalLarge",collectionText(source,"inspect","Inspect"),14,12,f:GetWidth()-60,"collection")
    local pane=newDetail(f,owner,source)
    place(pane,f,6,42,f:GetWidth()-12,f:GetHeight()-48)
    local view={frame=f,pane=pane}
    f:SetScript("OnHide",function()
        local focus=view.refocus and windows[#windows]==f
        view.refocus=nil
        forgetWindow(f)
        f:StopMovingOrSizing()
        if focus and canFocus(owner.search) then owner.search:SetFocus() end
    end)
    function view.Close() f:Hide() end
    view.close=closeButton(f,view,4,source.closeStyle)
    escapeFrame(f,view.Close)
    function view.Show(group,item,detail)
        if not f:IsShown() then
            view.refocus=owner.search:HasFocus()
            owner.search:ClearFocus()
        end
        f:Show()
        pane.Render(pane:GetWidth(),pane:GetHeight(),group,item,detail)
    end
    return view
end

local collectionModes={"tree","ledger","gallery"}
local function validMode(mode)
    return mode=="tree" or mode=="ledger" or mode=="gallery"
end

function gallery.covered(f)
    return layers.question and layers.question:IsVisible() and not activeLayer(f)
end
function gallery.edit(box)
    box.lttEditor=true
    box:SetAutoFocus(false)
    box:HookScript("OnEditFocusGained",function()
        if gallery.covered(box) then box:ClearFocus() end
    end)
end

-- Only delayed fields allocate timers. A retired timer cannot write to a reused view.
function gallery.delay(view,box,options,commit,revert)
    local timer,scope
    local function deliver()
        if not box:IsVisible() or (options.scope and options.scope()~=scope) then
            revert()
            return
        end
        return commit()
    end
    local function stop()
        if not timer then return false end
        timer:Cancel()
        timer=nil
        return true
    end
    function view.CancelSearch()
        if stop() then revert() end
    end
    function view.FlushSearch()
        if stop() then return deliver() end
    end
    box:HookScript("OnHide",view.CancelSearch)
    return function()
        stop()
        if not box:IsVisible() then return end
        scope=options.scope and options.scope()
        local pending
        pending=C_Timer.NewTimer(options.searchDelay,function()
            if timer~=pending then return end
            timer=nil
            deliver()
        end)
        timer=pending
    end
end

function lib.NewCollectionBrowser(parent,source)
    if not parent or type(source)~="table" or type(source.groups)~="function"
        or type(source.detail)~="function" then return nil,"collection" end
    if not validCloseStyle(source.closeStyle) then return nil,"closeStyle" end
    if source.searchDelay~=nil and not atLeast(source.searchDelay,0) then return nil,"searchDelay" end
    if source.tabStyle~=nil and source.tabStyle~="underline" then return nil,"tabStyle" end
    if source.rgb~=nil and not rgb(source.rgb) then return nil,"rgb" end
    if source.background~=nil and not level(source.background) then return nil,"background" end
    local categories=source.categories or {}
    if type(categories)~="table" then return nil,"categories" end
    for _,cat in ipairs(categories) do
        if type(cat)~="table" or not validText(cat.id) or not validText(cat.label) or type(cat.rgb)~="table"
            or not level(cat.rgb[1]) or not level(cat.rgb[2]) or not level(cat.rgb[3]) then return nil,"category" end
    end
    if #categories>0 and (type(source.getMark)~="function" or type(source.setMark)~="function") then
        return nil,"marks"
    end
    for _,key in ipairs({"getMode","setMode","children","run","matches"}) do
        if source[key]~=nil and type(source[key])~="function" then return nil,key end
    end
    local function tr(key,default) return collectionText(source,key,default) end
    local f=CreateFrame("Frame",nil,parent)
    f:SetPoint("TOPLEFT")
    f:Hide()
    local v={frame=f,mode="tree",query="",expanded={},modes={},buttons={}}
    local scroll,body=viewport(f)
    v.scroll=scroll
    local pane=newDetail(f,v,source)
    v.detail=pane
    local searchPanel=collectionPanel(f,source)
    local search=CreateFrame("EditBox",nil,searchPanel)
    gallery.edit(search)
    search:SetFontObject(skin.face(search,"collection","GameFontHighlight"))
    skin.dress(search,"GameFontHighlight")
    search:SetMaxLetters(120)
    v.search=search
    local placeholder=label(searchPanel,"GameFontDisableSmall",tr("search","Search materials"),10,9,100,"collection")
    local clear=action(f,"×",function() v.SetQuery(""); search:SetFocus() end)
    gallery.symbol(clear,"close")
    clear:SetScript("OnEnter",function()
        GameTooltip:SetOwner(clear,"ANCHOR_LEFT")
        GameTooltip:SetText(tr("clear","Clear search"))
        GameTooltip:Show()
    end)
    local function hideHint()
        if GameTooltip:IsOwned(clear) then GameTooltip:Hide() end
    end
    clear:SetScript("OnLeave",hideHint)
    clear:SetScript("OnHide",hideHint)
    local back=action(f,tr("back","Back"),function() v.Back() end)
    local inspect=action(f,tr("inspect","Inspect"),function() v.Inspect() end)
    local sort=action(f,"",function() v.Sort() end)
    local legend={}
    for i,cat in ipairs(categories) do
        local text=label(f,"GameFontHighlightSmall",cat.label,0,0,80,"collection")
        text:SetMaxLines(1)
        local swatch=f:CreateTexture(nil,"ARTWORK")
        swatch:SetColorTexture(cat.rgb[1],cat.rgb[2],cat.rgb[3],1)
        legend[i]={text=text,swatch=swatch}
    end
    local filter=action(f,"",function() v.Filter((v.filter+1)%(#categories+2)) end)
    v.filter=0
    local rows,groups,activeGroup,activeItem,selection={},{}
    local tabs={}
    local function turn(step)
        for i,g in ipairs(groups) do
            if v.group==g.id then v.SetGroup(groups[(i-1+step)%#groups+1].id); return end
        end
    end
    local previous=action(f,"<",function() turn(-1) end)
    local following=action(f,">",function() turn(1) end)
    gallery.symbol(previous,"chevron-left")
    gallery.symbol(following,"chevron-right")
    local prompt=label(f,"GameFontHighlight",tr("choose","Select an item to inspect"),0,0,180,"collection")
    local width,height,compact,listWidth,scrollTop,extent
    local offsets,focusIndex={},nil
    local function selected(group,item)
        return v.selected and group.id==v.selected[1] and item.id==v.selected[2]
    end
    local function markID(item) return item.itemID or item.id end
    function v.Mark(item,cat,group)
        return source.getMark(markID(item),cat.id,group.id)
    end
    function v.ToggleMark(id)
        if not activeItem then return end
        for _,cat in ipairs(categories) do
            if cat.id==id then
                local on,why=v.Mark(activeItem,cat,activeGroup)
                if on==nil or why then return end
                source.setMark(markID(activeItem),id,not on,activeGroup.id)
                v.Refresh()
                return true
            end
        end
    end
    function v.Run(a,group,item)
        if source.run and not a.disabledReason then
            source.run(a.id,group.id,item and markID(item))
        end
    end
    local function passes(group,item,query)
        if query~="" then
            if source.matches then
                if not source.matches(group,item,v.query) then return false end
            elseif not item.title:lower():find(query,1,true) then return false end
        end
        if v.filter==0 then return true end
        local cat=categories[v.filter]
        if cat then return v.Mark(item,cat,group) end
        for _,c in ipairs(categories) do if v.Mark(item,c,group) then return false end end
        return true
    end
    local function bind(b,r)
        local w,h=r.w,r.h-2
        place(b,body,r.x,r.y,w,h)
        gallery.scopeClick(b,r)
        b:Bind(r.text,r.run,r.selected or focusIndex==r.index,r.reason)
        b.tip=r.text
        local x=10
        if r.item then
            local item=r.item
            local gallery=v.mode=="gallery"
            local size=gallery and 38 or 23
            b.icon:SetTexture(item.icon or skin.media(b.icon,"icon","collection.media.missing-icon",134400))
            place(b.icon,b,gallery and (w-size)/2 or 8,gallery and 7 or 6,size,size)
            b.icon:Show()
            local marks=0
            for _,cat in ipairs(categories) do
                if v.Mark(item,cat,r.group) then
                    b.tip=b.tip.."\n[x] "..cat.label
                    marks=marks+1
                    b:Swatch(marks,cat.rgb,w-13*marks,8)
                end
            end
            if gallery then
                b.title:SetJustifyH("CENTER")
                b.title:SetPoint("TOPLEFT",4,-47)
                b.title:SetWidth(w-8)
                b.info:SetText(item.owned and tr("owned","Owned").." "..item.owned or "")
                b.info:SetJustifyH("CENTER")
                place(b.info,b,3,h-20,w-6,16)
                b.info:Show()
                return
            end
            x=37
            w=w-marks*13
            if v.mode=="ledger" then
                local amounts={}
                for _,key in ipairs({"required","owned","remaining"}) do
                    amounts[#amounts+1]=tostring(item[key] or "–")
                end
                local field=math.min(182,math.floor(w*.48))
                b.info:SetText(table.concat(amounts,"  /  "))
                b.info:SetJustifyH("RIGHT")
                place(b.info,b,w-field-6,0,field,h)
                b.info:Show()
                w=w-field-4
            end
        end
        if r.cat then b:Swatch(1,r.cat.rgb,8,10); x=24 end
        b.title:SetWidth(math.max(30,w-x-5))
        b.title:SetPoint("LEFT",x,0)
    end
    -- Only allocate buttons for the visible portion of the list, including tiles.
    local function paint()
        if not extent then return end
        local first=scroll:GetVerticalScroll()
        local last=first+scroll:GetHeight()
        local lo,hi=1,#rows
        while lo<=hi do
            local mid=math.floor((lo+hi)/2)
            if rows[mid].y+rows[mid].h<=first then lo=mid+1 else hi=mid-1 end
        end
        local n=0
        for i=lo,#rows do
            local r=rows[i]
            if r.y>=last then break end
            n=n+1
            local b=v.buttons[n] or collectionRow(body)
            v.buttons[n]=b
            bind(b,r)
        end
        for i=n+1,#v.buttons do
            local b=v.buttons[i]
            b:Hide()
            b.run=nil
        end
    end
    scroll:HookScript("OnVerticalScroll",paint)
    scroll:SetScript("OnMouseWheel",function(s,delta)
        setOffset(s,s:GetVerticalScroll()-delta*36,extent)
        paint()
    end)
    local function buildRows()
        rows={}
        local y=0
        local query=v.query:lower()
        local ledger=v.mode=="ledger"
        local gallery=v.mode=="gallery"
        local columns=gallery and math.max(1,math.floor(listWidth/128)) or 1
        local function add(text,h,run,reason)
            local r={text=text,h=h,x=0,w=listWidth,y=y,run=run,reason=reason,index=#rows+1}
            rows[#rows+1]=r
            y=y+h
            return r
        end
        local count=0
        activeItem,activeGroup,selection=nil,nil,nil
        for _,group in ipairs(groups) do
            local open=v.expanded[group.id]
            if open==nil then open=group.expanded or false end
            local searching=query~="" or v.filter~=0
            if searching then open=not v.folded[group.id] end
            if ledger then open=v.group==group.id end
            local items={}
            if open or (v.selected and v.selected[1]==group.id) or (searching and not ledger) then
                local children=source.children and source.children(group) or group.items or {}
                for _,item in ipairs(children) do
                    if selected(group,item) then activeGroup,activeItem=group,item end
                    if passes(group,item,query) then items[#items+1]=item end
                end
            end
            if not ledger and (not searching or #items>0) then
                local function toggle()
                    if searching then v.folded[group.id]=open else v.expanded[group.id]=not open end
                    v.Refresh()
                end
                local name=group.title..(group.skill and "  "..group.skill or "")
                add((open and "−  " or "+  ")..name,32,toggle)
            end
            if open then
                for _,a in ipairs(group.actions or {}) do
                    add(a.label,30,function() v.Run(a,group) end,a.disabledReason)
                end
                if ledger and v.sorted then
                    table.sort(items,function(a,b)
                        local x,z=a.shortage or -1,b.shortage or -1
                        if x==z then return a.title<b.title end
                        return x>z
                    end)
                end
                local start=y
                for i,item in ipairs(items) do
                    count=count+1
                    local function pick()
                        if ledger and selected(group,item) and v.inline then v.inline=false; v.Refresh()
                        else v.Select(group.id,item.id) end
                    end
                    local r=add(item.title,gallery and 104 or 38,pick)
                    r.group,r.item,r.selected=group,item,selected(group,item)
                    if gallery then
                        r.w=math.floor(listWidth/columns)-4
                        r.x=((i-1)%columns)*(r.w+4)
                        r.y=start+math.floor((i-1)/columns)*104
                        y=r.y+104
                    end
                    if r.selected then
                        selection=r
                        if ledger and v.inline then
                            for _,cat in ipairs(categories) do
                                local on,why=v.Mark(item,cat,group)
                                if on~=nil then
                                    add((on and "[x] " or "[ ] ")..cat.label,30,
                                        function() v.ToggleMark(cat.id) end,why).cat=cat
                                end
                            end
                            add(tr("details","Recipes & stock"),32,function() v.Inspect() end)
                        end
                    end
                end
            end
        end
        if count==0 and (ledger or query~="" or v.filter~=0 or #groups==0) then
            add(tr("empty","No matches"),34,nil,tr("empty","No matches"))
        end
        if v.selected and not activeItem then
            v.selected=nil
            v.drill=false
            if v.inspector then v.inspector.Close() end
        end
        return math.max(1,y)
    end
    local function focusRow(r)
        if not r then return end
        local offset=scroll:GetVerticalScroll()
        if r.y<offset then offset=r.y
        elseif r.y+r.h>offset+scroll:GetHeight() then offset=r.y+r.h-scroll:GetHeight() end
        setOffset(scroll,offset,extent)
        paint()
    end
    local function layoutTabs(visible,y)
        local n=visible and math.min(#groups,math.max(1,math.floor(width/140))) or 0
        local arrows=n>0 and n<#groups
        previous:SetShown(arrows)
        following:SetShown(arrows)
        for _,b in ipairs(tabs) do b:Hide() end
        if n==0 then return end
        local start=1
        if arrows then
            for i,g in ipairs(groups) do
                if g.id==v.group then start=math.floor((i-1)/n)*n+1 end
            end
            place(previous,f,0,y,36,28)
            place(following,f,width-36,y,36,28)
        end
        local pad=arrows and 38 or 0
        local w=(width-pad*2)/n
        for i=1,n do
            local group=groups[start+i-1]
            if not group then break end
            local b=tabs[i] or collectionRow(f)
            tabs[i]=b
            gallery.scopeClick(b,group.id)
            b:Bind(group.title,function() v.SetGroup(group.id) end,group.id==v.group)
            b.tip=group.title
            b.title:SetPoint("LEFT",8,0)
            b.title:SetWidth(w-15)
            place(b,f,pad+(i-1)*w,y,w-3,28)
        end
    end
    local function readDetail()
        local scope=source.scope and source.scope()
        local group,item,selected=activeGroup,activeItem,v.selected
        local detail=source.detail(group,item)
        if group==activeGroup and item==activeItem and selected==v.selected
            and (not source.scope or rawequal(scope,source.scope())) then return detail end
    end
    local function redraw(reveal)
        if not width then return end
        local offset=offsets[v.mode] or 0
        groups=source.groups()
        local found=false
        for _,g in ipairs(groups) do if g.id==v.group then found=true end end
        if not found then v.group=groups[1] and groups[1].id end
        local mode=source.getMode and source.getMode()
        if source.getMode and not validMode(mode) then mode="tree" end
        if validMode(mode) and mode~=v.mode then
            if v.inspector then v.inspector.Close() end
            v.mode=mode
            offset=offsets[mode] or 0
        end
        local top=34
        if v.modeTabs then
            top=math.max(top,v.modeTabs.Refresh(width)+6)
            for i,key in ipairs(collectionModes) do v.modes[key]=v.modeTabs.buttons[i] end
        else
            local tabWidth=(width+4)/3
            for i,key in ipairs(collectionModes) do
                local b=v.modes[key]
                place(b,f,(i-1)*tabWidth,0,tabWidth-4,28)
                b:Update(key==v.mode,false)
            end
        end
        local tree=v.mode=="tree"
        compact=tree and width<520
        local left=tree and not compact and math.floor(width*.41) or width
        listWidth=left-24
        extent=nil
        extent=buildRows()
        local single=compact and v.drill and activeItem~=nil
        local showList=not single
        local showDetail=tree and (not compact or single) and activeItem~=nil
        layoutTabs(v.mode=="ledger",top+34)
        prompt:SetShown(tree and not compact and not activeItem)
        if tree and not compact then place(prompt,f,left+14,top+21,width-left-24,50) end
        back:SetShown(single)
        inspect:SetShown(showDetail)
        pane:SetShown(showDetail)
        searchPanel:SetShown(showList)
        clear:SetShown(showList)
        filter:SetShown(showList and #categories>0)
        sort:SetShown(showList and v.mode=="ledger")
        scroll:SetShown(showList)
        local bottom=0
        for i,key in ipairs(legend) do
            local step=left/#legend
            bottom=20
            key.swatch:SetShown(showList)
            key.text:SetShown(showList)
            place(key.swatch,f,(i-1)*step+3,height-14,9,9)
            place(key.text,f,(i-1)*step+17,height-18,math.max(10,step-18),17)
        end
        if showList then
            local fw=#categories>0 and math.min(106,left*.35) or 0
            local sw=left-fw-45
            place(searchPanel,f,0,top,sw,30)
            place(search,searchPanel,7,0,sw-14,30)
            placeholder:SetWidth(sw-12)
            placeholder:SetShown(v.query=="")
            place(clear,f,sw+2,top,40,30)
            clear:Update(false,v.query=="")
            place(filter,f,sw+44,top,math.max(1,fw),30)
            local cat=categories[v.filter]
            filter.title:SetText(cat and cat.label or (v.filter==0 and tr("all","All") or tr("none","Unmarked")))
            filter:Update(v.filter~=0,false)
            scrollTop=top+34
            if v.mode=="ledger" then
                scrollTop=scrollTop+32
                place(sort,f,0,scrollTop,left,28)
                sort.title:SetText(tr("columns","Required / Owned / Need")..(v.sorted and "  ↓" or "  ↕"))
                sort:Update(v.sorted,false)
                scrollTop=scrollTop+30
            end
            place(scroll,f,0,scrollTop,listWidth,math.max(34,height-scrollTop-bottom))
            body:SetSize(listWidth,extent)
            setOffset(scroll,offset,extent)
            if reveal then focusRow(selection) end
            paint()
        end
        if showDetail or (v.inspector and v.inspector.frame:IsShown() and activeItem) then
            local detail=readDetail()
            if not detail then
                if v.inspector then v.inspector.Close() end
                pane:Hide()
                return
            end
            if showDetail then
                local x=compact and 0 or left+8
                local w=width-x
                place(back,f,0,top,math.min(100,w*.42),28)
                place(inspect,f,compact and w*.45 or x,top,compact and w*.55 or w,28)
                place(pane,f,x,top+32,w,math.max(76,height-top-32))
                pane.Render(w,pane:GetHeight(),activeGroup,activeItem,detail)
            end
            if v.inspector and v.inspector.frame:IsShown() then
                v.inspector.Show(activeGroup,activeItem,detail)
            end
        end
    end
    local function save()
        if scroll:IsShown() and width then offsets[v.mode]=scroll:GetVerticalScroll() end
    end
    function v.Refresh()
        save()
        focusIndex=nil
        redraw()
    end
    function v.Layout(w,h)
        assert(atLeast(w,200) and atLeast(h,1),"collection bounds")
        save()
        -- Translated mode names may wrap into multiple rows.
        local extra=v.modeTabs and math.max(0,v.modeTabs.Refresh(w)-28) or 0
        width,height=w,math.max(188+extra,h)
        f:SetSize(width,height)
        f:Show()
        redraw()
        return height
    end
    function v.SetMode(mode)
        if not validMode(mode) or mode==v.mode then return false end
        save()
        v.mode=mode
        v.drill=false
        focusIndex=nil
        if v.selected and mode=="ledger" then v.group=v.selected[1] end
        if v.inspector then v.inspector.Close() end
        if source.setMode then source.setMode(mode) end
        redraw(offsets[mode]==nil)
        if mode=="gallery" and activeItem and selection and v.mode==mode then v.Inspect() end
        return true
    end
    function v.SetQuery(text)
        if type(text)~="string" then return false end
        if v.CancelSearch then v.CancelSearch() end
        v.query=text
        if search:GetText()~=text then search:SetText(text) end
        v.folded={}
        focusIndex=nil
        offsets={}
        v.drill=false
        redraw()
        return true
    end
    function v.Filter(index)
        if type(index)~="number" or index%1~=0 or index<0 or index>#categories+1 then return false end
        v.filter=index
        return v.SetQuery(v.query)
    end
    function v.SetGroup(id)
        for _,group in ipairs(groups) do
            if group.id==id then
                v.group=id
                v.expanded[id]=true
                offsets.ledger=0
                focusIndex=nil
                redraw()
                return true
            end
        end
        return false
    end
    function v.Sort()
        v.sorted=not v.sorted
        offsets.ledger=0
        redraw()
    end
    function v.Select(group,id)
        save()
        v.group=group
        v.selected={group,id}
        v.expanded[group]=true
        v.folded[group]=nil
        v.inline=true
        v.drill=true
        focusIndex=nil
        v.refocus=search:HasFocus()
        if compact then search:ClearFocus() end
        redraw(true)
        if not activeItem then return false end
        if v.mode=="gallery" then
            if not (v.inspector and v.inspector.frame:IsShown()) then return v.Inspect() end
            raiseWindow(v.inspector.frame)
        end
        return true
    end
    function v.Back()
        v.drill=false
        redraw()
        if v.refocus and canFocus(search) then search:SetFocus() end
        v.refocus=nil
    end
    local suspended
    function v.Inspect()
        if suspended or not activeItem or not f:IsVisible() then return false end
        local detail=readDetail()
        if not detail or suspended or not f:IsVisible() then return false end
        v.inspector=v.inspector or collectionInspector(v,source)
        v.inspector.Show(activeGroup,activeItem,detail)
        raiseWindow(v.inspector.frame)
        return true
    end
    -- Hand this one-shot return to NewDrawer.Open. A page hide, newer
    -- suspension or changed scope retires it without reviving a previous item.
    function v.Suspend()
        if v.CancelSearch then v.CancelSearch() end
        local scope=source.scope and source.scope()
        local selected,mode=v.selected,v.mode
        local inspect=v.inspector and v.inspector.frame:IsShown()
        local focus=search:HasFocus() or (inspect and v.inspector.refocus)
        search:ClearFocus()
        if inspect then
            v.inspector.refocus=nil
            v.inspector.Close()
        end
        local function resume()
            if suspended~=resume then return end
            local function current()
                return suspended==resume and f:IsVisible() and activeLayer(f)
                    and (not source.scope or rawequal(scope,source.scope()))
            end
            if current() then
                save()
                redraw(inspect and selected==v.selected and mode==v.mode)
            end
            local valid=current()
            if suspended==resume then suspended=nil end
            if not valid then return end
            if inspect and selected==v.selected and mode==v.mode and selection then
                if v.Inspect() then v.inspector.refocus=focus end
            elseif focus and canFocus(search) then search:SetFocus() end
        end
        suspended=resume
        return resume
    end
    function v.Close()
        save()
        f:Hide()
    end
    f:SetScript("OnHide",function()
        suspended=nil
        if v.inspector then v.inspector.Close() end
        search:ClearFocus()
    end)
    local choices={}
    for i,key in ipairs(collectionModes) do
        local title=tr(key,({"Tree","Ledger","Gallery"})[i])
        if source.tabStyle then choices[i]={id=key,title=title}
        else v.modes[key]=action(f,title,function() v.SetMode(key) end) end
    end
    if source.tabStyle then
        v.modeTabs=assert(lib.NewControl(f,{kind="tabs",tabStyle=source.tabStyle,choices=choices,
            get=function() return v.mode end,set=v.SetMode,scope=source.scope}))
        v.modeTabs.frame:SetPoint("TOPLEFT")
    end
    v.folded={}
    local defer
    if (source.searchDelay or 0)>0 then
        defer=gallery.delay(v,search,source,function() v.SetQuery(search:GetText()) end,
            function() search:SetText(v.query) end)
    end
    search:SetScript("OnTextChanged",function(self)
        if self:GetText()==v.query then
            if v.CancelSearch then v.CancelSearch() end
        elseif defer then defer()
        else v.SetQuery(self:GetText()) end
    end)
    search:SetScript("OnEscapePressed",function(self)
        if v.CancelSearch then v.CancelSearch() end
        self:ClearFocus()
    end)
    search:SetScript("OnArrowPressed",function(_,key)
        if key=="UP" or key=="DOWN" then
            if v.FlushSearch then v.FlushSearch() end
            focusIndex=math.min(#rows,math.max(1,(focusIndex or 0)+(key=="DOWN" and 1 or -1)))
            focusRow(rows[focusIndex])
        end
    end)
    search:SetScript("OnEnterPressed",function()
        if v.FlushSearch then v.FlushSearch() end
        local r=rows[focusIndex]
        if not r then
            for _,row in ipairs(rows) do if row.item then r=row; break end end
        end
        if r and r.run and not r.reason then r.run() end
    end)
    return v
end

-- Give each settings body its own reusable controller. An unsupported page uses
-- the original opener through NewSettingsWindow's render failure path.
function lib.NewCollectionPage(source)
    local browsers={}
    return function(body,width,view,height)
        local browser=browsers[body]
        if not browser then
            browser=assert(lib.NewCollectionBrowser(body,source))
            browsers[body]=browser
        end
        view.collection=browser
        if view.OnLeave then view.OnLeave(browser.Close) end
        return browser.Layout(width,height)
    end
end

-- A field edit crosses the addon boundary only as an exact integer.
local function whole(n)
    return atLeast(n,0) and n<=9007199254740991 and n%1==0
end

function lib.MoneyParts(amount)
    if not whole(amount) then return nil,"amount" end
    return math.floor(amount/10000),math.floor(amount/100)%100,amount%100
end

function lib.MoneyCopper(goldAmount,silver,copper)
    if not whole(goldAmount) then return nil,"gold" end
    if not whole(silver) or silver>99 then return nil,"silver" end
    if not whole(copper) or copper>99 then return nil,"copper" end
    local amount=goldAmount*10000+silver*100+copper
    if not whole(amount) then return nil,"gold" end
    return amount
end

local function inputBox(parent,framed)
    -- A style cannot recolor Blizzard's box. Draw LTT's own box when it names the box colors.
    local box=CreateFrame("EditBox",nil,parent,not framed and "InputBoxTemplate" or nil)
    local edge,fill
    local function paint()
        local style=skin.of(box)
        local own=framed or style and (style.control or style.edge or style["input.box.fill"]
            or style["input.box.edge"] or style["input.box.focus-edge"]) and true
        if not own and not edge then return end
        if not edge then
            edge=color(box,skin.tone(box,"edge","input.box.edge",.34,.44,.52,1))
            fill=box:CreateTexture(nil,"BORDER")
            fill:SetColorTexture(skin.tone(fill,"control","input.box.fill",.067,.114,.161,1))
            fill:SetPoint("TOPLEFT",1,-1)
            fill:SetPoint("BOTTOMRIGHT",-1,1)
            box:HookScript("OnEditFocusGained",function() edge:SetColorTexture(skin.tone(edge,"focus","input.box.focus-edge",1,.81,.42,1)) end)
            box:HookScript("OnEditFocusLost",function() edge:SetColorTexture(skin.tone(edge,"edge","input.box.edge",.34,.44,.52,1)) end)
        end
        edge:SetShown(own)
        fill:SetShown(own)
        box:SetTextInsets(own and 5 or 0,own and 4 or 0,0,0)
        for _,name in ipairs({"Left","Middle","Right"}) do
            if not framed and box[name] and box[name].SetAlpha then box[name]:SetAlpha(own and 0 or 1) end
        end
    end
    paint()
    if not framed then skin.redo[box]=paint end
    gallery.edit(box)
    box:SetFontObject(skin.face(box,"form","GameFontHighlight"))
    skin.dress(box,"GameFontHighlight")
    return box
end

local function widgetHost(parent,options)
    return parent and type(options)=="table" and type(options.get)=="function"
        and type(options.set)=="function"
end

local function disabled(options)
    return options.disabled and options.disabled() or nil
end

-- Only the front layer and its children may accept keyboard commands.
local function popLayer(f)
    for i=#layers,1,-1 do
        if layers[i]==f then table.remove(layers,i); return end
    end
end
local function pushLayer(f)
    if f:GetFrameStrata()=="FULLSCREEN_DIALOG"
        or (not f.split and windowOwner(f)==windows[#windows] and activeLayer(f)) then clearFocus() end
    popLayer(f)
    layers[#layers+1]=f
    if f==layers.question then
        local edit=_G.GetCurrentKeyBoardFocus and GetCurrentKeyBoardFocus()
        if edit and not edit:IsForbidden() and (edit.lttEditor or windowOwner(edit)) then edit:ClearFocus() end
    end
end
-- Releasing an editor can synchronously close the host before the question shows.
function gallery.pushDecision(f)
    local ok=pcall(pushLayer,f)
    if ok and f:GetParent():IsVisible() then return true end
    popLayer(f)
    layers.question=nil
    return nil,ok and "hidden" or "failed"
end
activeLayer=function(f,escape)
    local layer
    local front=windows[#windows]
    local owner=windowOwner(f)
    for i=#layers,1,-1 do
        local popup=layers[i]
        local root=windowOwner(popup)
        if popup:IsVisible() then
            -- Fullscreen questions and menus outrank ordinary drawers even
            -- when a background refresh opens a drawer more recently.
            if popup:GetFrameStrata()=="FULLSCREEN_DIALOG" then
                layer=popup
                break
            end
            if escape and f==popup and root~=front then return false end
            if not layer and (escape or not popup.split) and
                (root==front or not root and not owner and not escape) then layer=popup end
        end
    end
    if not layer then return not owner or owner==front end
    while f and f~=UIParent do
        if f==layer then return true end
        f=f:GetParent()
    end
    return false
end
canFocus=function(f)
    return not InCombatLockdown() and f:IsVisible() and activeLayer(f)
        and not (_G.GetCurrentKeyBoardFocus and GetCurrentKeyBoardFocus())
end

-- Menus use host IDs, never display text, for dispatch.
function gallery.value(value,id)
    if type(value)=="function" then return value(id) end
    return value
end

function lib.NewActionMenu(parent,options)
    if not parent then return nil,"parent" end
    local tint,why=gallery.popup(parent,options)
    if why then return nil,why end
    -- Keep popups outside nested scroll clips. Dismiss with the owning control.
    if not (options and options.style) then skin.owner=parent end
    local f,surface=assert(lib.NewPanel(UIParent,tint,options and options.style))
    if parent~=UIParent then
        parent:HookScript("OnHide",function() if not parent:IsVisible() then f:Hide() end end)
    end
    f:SetFrameStrata("FULLSCREEN_DIALOG")
    f:Hide()
    f:EnableMouse(true)
    local scroll,body=viewport(f)
    local view={frame=f,buttons={},scroll=scroll}
    local current,items,choose,keep,width,resume,opening
    function view.Close() f:Hide() end
    local hidden
    local repaint=bindOpacity(view,function(background,text,icon,edge)
        hidden=text==0
        if hidden then view.Close() end
        lib.ApplySurface(surface,background,text,icon,edge)
        for _,b in ipairs(view.buttons) do
            rowOpacity(b,background,text,icon,edge)
            if b.heading then b.heading:SetAlpha(skin.see(b.heading,text)) end
        end
    end)
    local function clearItem()
        if not current then return end
        local b=view.buttons[current]
        ring(b,false)
        if GameTooltip:IsOwned(b) then GameTooltip:Hide() end
    end
    f:SetScript("OnHide",function()
        if f:IsVisible() then return end -- a late event from building the frame, after it opened
        popLayer(f)
        clearItem()
        items,choose,current,resume=nil,nil,nil,nil
        f:Hide()
        for _,b in ipairs(view.buttons) do b.run=nil end
    end)
    local render
    local function selectItem(i)
        local item=items and items[i]
        if not item or gallery.value(item.disabledReason,item.id) then return end
        local callback=choose
        if not keep then
            view.Close()
            callback(item.id)
        else
            local offset=scroll:GetVerticalScroll()
            callback(item.id)
            if items and items[i]==item and choose==callback then render(offset) end
        end
    end
    local function focus(i)
        clearItem()
        current=(i-1)%#items+1
        local b=view.buttons[current]
        ring(b,true)
        if resume and b.reason then showRowTip(b) end
        local offset=scroll:GetVerticalScroll()
        if b.top<offset then scroll:SetVerticalScroll(b.top)
        elseif b.bottom>offset+scroll:GetHeight() then
            scroll:SetVerticalScroll(b.bottom-scroll:GetHeight())
        end
    end
    keyboardFrame(f,function(_,key)
        if not items then return end
        if not activeLayer(f) then f:SetPropagateKeyboardInput(true); return end
        local activate=key=="ENTER" or (keep and key=="SPACE")
        f:SetPropagateKeyboardInput(key~="ESCAPE" and key~="UP" and key~="DOWN" and not activate)
        if key=="ESCAPE" then
            local restore=resume
            view.Close()
            if restore then restore() end
        elseif activate then selectItem(current)
        elseif key=="UP" then focus(current-1)
        elseif key=="DOWN" then focus(current+1) end
    end,view.Close)
    render=function(offset)
        local y=0
        for i,item in ipairs(items) do
            local b=view.buttons[i] or collectionRow(body)
            view.buttons[i]=b
            if item.section then
                b.heading=b.heading or label(body,"GameFontNormalSmall","",0,0,100,"menu")
                b.heading:SetText(item.section)
                b.heading:SetWidth(width-56)
                local h=b.heading:GetStringHeight()+8
                place(b.heading,body,8,y,width-56,h)
                b.heading:Show()
                y=y+h
            elseif b.heading then b.heading:Hide() end
            local on=item.mark and gallery.value(item.checked,item.id)
            local prefix=item.mark=="radio" and (on and "(•) " or "( ) ")
                or item.mark=="check" and (on and "[x] " or "[ ] ") or ""
            local reason=gallery.value(item.disabledReason,item.id) or nil
            gallery.scopeClick(b,opening,item.id)
            b:Bind(prefix..item.title,function() selectItem(i) end,on,reason)
            b.title:SetPoint("LEFT",10,0)
            b.title:SetWidth(width-56)
            b.title:SetMaxLines(0)
            local h=math.max(28,b.title:GetStringHeight()+10)
            b.top,b.bottom=y,y+h
            place(b,body,0,y,width-36,h)
            y=y+h+2
        end
        for i=#items+1,#view.buttons do
            local b=view.buttons[i]
            b.run=nil
            b:Hide()
            if b.heading then b.heading:Hide() end
        end
        local height=math.min(y,UIParent:GetHeight()-42,360)
        body:SetSize(width-36,y)
        place(scroll,f,5,5,width-36,height)
        f:SetSize(width,height+10)
        setOffset(scroll,offset,y)
        repaint()
    end
    function view.Open(anchor,entries,callback,w,keepOpen,restore)
        if hidden then return nil,"hidden" end
        if restore~=nil and type(restore)~="function" then return nil,"restore" end
        if not anchor or not anchor:IsVisible() or not entriesValid(entries) or type(callback)~="function"
            or (w and not atLeast(w,1)) or (keepOpen~=nil and type(keepOpen)~="boolean") then return nil,"menu" end
        for _,item in ipairs(entries) do
            if item.section~=nil and not validText(item.section) then return nil,"section" end
        end
        width=math.min(UIParent:GetWidth()-12,math.max(160,w or 220))
        opening={}
        items,choose,keep,resume=entries,callback,keepOpen,restore
        f:ClearAllPoints()
        f:SetPoint("TOPRIGHT",anchor,"BOTTOMRIGHT",0,-2)
        f:SetClampedToScreen(true)
        render(0)
        pushLayer(f)
        local first=1
        if resume then
            for i,b in ipairs(view.buttons) do
                if items[i] and b.mark:IsShown() then first=i;break end
            end
        end
        focus(first)
        if not InCombatLockdown() then f:SetPropagateKeyboardInput(true) end
        f:Show()
        f:Raise()
        return true
    end
    return view
end

local function coinArrow(parent,up,run)
    local b=CreateFrame("Button",nil,parent)
    b:SetSize(24,16)
    color(b,skin.tone(b,"control","input.stepper.fill",.10,.18,.24,1))
    b:SetHighlightTexture(skin.media(b,"highlight","form.media.hover","Interface\\QuestFrame\\UI-QuestTitleHighlight"))
    for i=0,4 do
        local line=b:CreateTexture(nil,"ARTWORK")
        line:SetColorTexture(skin.tone(line,"icon","input.stepper.arrow",1,.81,.42,1))
        line:SetSize(2*i+1,1)
        line:SetPoint("CENTER",0,(2-i)*(up and 1 or -1))
    end
    b:SetScript("OnClick",run)
    return b
end

-- Native rows for custom screens. Existing AceConfig pages retain their own dispatch.
-- Both Classic clients hide before dispatching the final swatch/cancel.
-- Defer a bare Hide by one frame so it cannot be mistaken for OK.
function lib.PickColor(original,accept,preview,options)
    local p=_G.ColorPickerFrame
    if not rgb(original) or type(accept)~="function" or not p or not p.GetColorRGB
        or not (p.SetupColorPickerAndShow or p.SetColorRGB) then return nil,"picker" end
    if lib.cancelColor then lib.cancelColor() end
    if p:IsShown() then return nil,"busy" end
    -- Opacity is the fourth part of the color. The host asks for it, so old hosts keep three.
    local clear=type(options)=="table" and options.opacity==true and type(p.GetColorAlpha)=="function"
        and p.SetupColorPickerAndShow
    local before={original[1],original[2],original[3],clear and (level(original[4]) and original[4] or 1) or nil}
    local focus=_G.GetCurrentKeyBoardFocus and GetCurrentKeyBoardFocus()
    if focus then focus:ClearFocus() end
    local ready,change,cancel,last,at
    local function owns() return p.swatchFunc==change or p.func==change end
    local function finish(value)
        if lib.cancelColor~=cancel then return end
        lib.cancelColor=nil
        if owns() then
            if p.swatchFunc==change then p.swatchFunc=nil end
            if p.func==change then p.func=nil end
            if p.cancelFunc==cancel then p.cancelFunc=nil end
            if p.opacityFunc==change then p.opacityFunc=nil end
            if p:IsShown() then p:Hide() end
        end
        if focus and focus:IsVisible() then focus:SetFocus() end
        if preview then preview(value or before,true) end
        if value then accept(value) end
    end
    cancel=function() finish(nil) end
    change=function()
        if not ready or lib.cancelColor~=cancel or not owns() then return end
        local value={p:GetColorRGB()}
        local a=clear and p:GetColorAlpha()
        -- Era's slider moves in steps. Keep the saved opacity when the player did not move it.
        if level(a) then value[4]=math.abs(a-before[4])<.0051 and before[4] or math.floor(a*100+.5)/100 end
        if not rgb(value) or clear and not level(value[4]) then return end
        if not p:IsShown() then finish(value) return end
        last,at=value,GetTime()
        if preview then preview(value,false) end
    end
    lib.cancelColor=cancel
    -- Forever confirms and hides in one step, and calls cancelFunc first for every other way out.
    lib.confirmColor=function()
        if lib.cancelColor==cancel and p.OnOkay and last and at==GetTime() then finish(last) end
    end
    local ok,why=pcall(function()
        if lib.confirmHook~=p then
            p:HookScript("OnHide",function() if lib.confirmColor then lib.confirmColor() end end)
            lib.confirmHook=p
        end
        if lib.colorHook~=p then
            p:HookScript("OnHide",function()
                local stop=lib.cancelColor
                if stop then C_Timer.After(0,function() if lib.cancelColor==stop then stop() end end) end
            end)
            lib.colorHook=p
        end
        if p.SetupColorPickerAndShow then
            p:SetupColorPickerAndShow({r=before[1],g=before[2],b=before[3],
                hasOpacity=not not clear,opacity=before[4],opacityFunc=clear and change or nil,
                swatchFunc=change,cancelFunc=cancel})
        else
            p.func,p.cancelFunc,p.hasOpacity=change,cancel,false
            p:SetColorRGB(unpack(before))
            p:Show()
        end
        ready=true
    end)
    if not ok then cancel(); return nil,why end
    return true,cancel
end

local function hint(frame,read)
    frame:HookScript("OnEnter",function(self)
        local text=read()
        if validText(text) then
            GameTooltip:SetOwner(self,"ANCHOR_RIGHT")
            local r,g,b=skin.tone(self,nil,"control.any.tooltip",1,.95,.8,1)
            GameTooltip:SetText(text,r,g,b,1,true)
            GameTooltip:Show()
        end
    end)
    local function leave(self)
        if GameTooltip:IsOwned(self) then GameTooltip:Hide() end
    end
    frame:HookScript("OnLeave",leave)
    frame:HookScript("OnHide",leave)
end

-- A size read can run OnSizeChanged, and that can change the size again. Callers skip the
-- nested event, so read until the size holds.
function gallery.size(f)
    local w,h
    for _=1,3 do
        w,h=f:GetWidth(),f:GetHeight()
        if f:GetWidth()==w and f:GetHeight()==h then break end
    end
    return w,h
end

-- Toolbars and tracker footers have a fixed line height.
function gallery.fixedCaption(b)
    b.title:SetWordWrap(false)
    hint(b,function()
        if b.title:IsTruncated() then return b.title:GetText() end
    end)
end

local function dropdownIndicator(b,o)
    local arrow=CreateFrame("Frame",nil,b)
    arrow:SetSize(12,6)
    arrow:SetPoint("CENTER",b,"RIGHT",-14,0)
    for j=0,5 do
        local line=arrow:CreateTexture(nil,"OVERLAY")
        line:SetColorTexture(skin.mark(line,"icon","dropdown.arrow.fill",1,.81,.42,1))
        line:SetSize(12-2*j,1)
        line:SetPoint("CENTER",0,3-j)
    end
    b.indicator=arrow
    -- A legacy host may supply its own indicator after construction.
    b:HookScript("OnShow",function() arrow:SetShown(o.indicator~=false and b.indicator==arrow) end)
    return arrow
end

-- Blizzard's check box, or LTT's own when a style names its colors or the host wants a switch.
function gallery.checkbox(parent,template,switch)
    local b=CreateFrame("CheckButton",nil,parent,not switch and template or nil)
    local w,h=switch and 40 or 18,switch and 20 or 18
    local function layer(depth,dw,dh)
        local t=b:CreateTexture(nil,"ARTWORK",nil,depth)
        t:SetSize(dw,dh)
        t:SetPoint("CENTER")
        return t
    end
    local edge,fill,mark,hover
    local function paint()
        local style=skin.of(b)
        local own=switch or style and (style.control or style.edge or style.selection or style["checkbox.box.fill"]
            or style["checkbox.box.edge"] or style["checkbox.mark.fill"] or style["checkbox.any.hover"]) and true
        if not own and not edge then return end
        if not edge then
            edge,fill,mark=layer(1,w,h),layer(2,w-2,h-2),layer(3,switch and 16 or 10,switch and 14 or 10)
            hover=b:CreateTexture(nil,"HIGHLIGHT")
            hover:SetAllPoints(edge)
            hover:SetColorTexture(skin.tone(hover,"state","checkbox.any.hover",.64,.85,1,.21))
        end
        for _,t in ipairs({edge,fill,mark,hover}) do t:SetShown(own) end
        b:SetAlpha(own and not b:IsEnabled() and .48 or 1)
        if not switch then
            for _,name in ipairs({"Normal","Pushed","Highlight","Checked","DisabledChecked"}) do
                local get=b["Get"..name.."Texture"]
                local t=get and get(b)
                if t then t:SetAlpha(own and 0 or 1) end
            end
        end
        if not own then return end
        local on=b:GetChecked()
        if not switch then
            edge:SetColorTexture(skin.tone(edge,"edge","checkbox.box.edge",.34,.44,.52,1))
            local box={skin.tone(fill,"control","checkbox.box.fill",.067,.114,.161,1)}
            local tick={skin.tone(mark,"selection","checkbox.mark.fill",.78,.63,.29,1)}
            if not skin.clear(tick,box) then tick=skin.ink(box) end
            fill:SetColorTexture(unpack(box))
            mark:SetColorTexture(unpack(tick))
            mark:SetShown(on)
            return
        end
        edge:SetColorTexture(skin.tone(edge,"edge","switch.track.edge",.34,.44,.52,1))
        local track
        if on then track={skin.tone(fill,nil,"switch.track.on",.18,.42,.33,1)}
        else track={skin.tone(fill,"control","switch.track.off",.067,.114,.161,1)} end
        if on and style and style.selection and not style["switch.track.on"] then track=style.selection end
        fill:SetColorTexture(unpack(track))
        -- The side shows the state. The knob always stands out from its track.
        local knob={skin.tone(mark,"text","switch.knob.fill",1,.94,.81,1)}
        if not skin.clear(knob,track) then knob=skin.ink(track) end
        mark:SetColorTexture(unpack(knob))
        mark:ClearAllPoints()
        mark:SetPoint("CENTER",on and 10 or -10,0)
    end
    local check,enable=b.SetChecked,b.SetEnabled
    function b:SetChecked(on) check(self,on);paint() end
    function b:SetEnabled(on)
        enable(self,on)
        paint()
    end
    skin.redo[b]=paint
    paint()
    return b
end

-- A key that no addon can use: what a form does after one of its fields took a new value.
function gallery.settled() end
local function field(parent,o,inline)
    if not widgetHost(parent,o) or (not inline and not validText(o.title)) then return nil,"field" end
    if o.compact~=nil and type(o.compact)~="boolean" then return nil,"compact" end
    if o.escape~=nil and type(o.escape)~="function" then return nil,"escape" end
    if o.enter~=nil and (type(o.enter)~="function" or (o.kind and o.kind~="text")) then return nil,"enter" end
    local kind=o.kind or "text"
    local money=kind=="money"
    local editable=money or kind=="number" or kind=="text"
    if kind=="choice" and not entriesValid(o.choices) then return nil,"choices" end
    if kind=="range" and (type(o.min)~="number" or type(o.max)~="number" or o.max<=o.min
        or not atLeast(o.step or 1,.000001)) then return nil,"range" end
    if not editable and kind~="range" and kind~="check" and kind~="choice" and kind~="color" then
        return nil,"kind"
    end
    if kind=="color" and o.pick~=true and type(o.pick)~="function" then return nil,"picker" end
    if o.opacity~=nil and kind=="color" and type(o.opacity)~="boolean" then return nil,"opacity" end
    if kind=="check" and o.look~=nil and o.look~="switch" and o.look~="box" then return nil,"look" end
    if o.buttonStyle~=nil and not palettes[o.buttonStyle] then return nil,"buttonStyle" end
    if o.popupRgb~=nil and not rgb(o.popupRgb) then return nil,"popupRgb" end
    local f=CreateFrame("Frame",nil,parent)
    roots[f]=o.buttonStyle
    popupColors[f]=o.popupRgb
    local view={frame=f,inputs={}}
    local controls=CreateFrame("Frame",nil,f)
    local title=label(f,"GameFontHighlight",o.title,0,6,100,"field")
    local help=label(f,"GameFontHighlightSmall","",0,24,100,"field")
    local err=label(f,"GameFontHighlightSmall","",0,0,100,"field")
    err:SetTextColor(skin.tone(err,"error","field.row.error",1,.58,.48))
    help:SetTextColor(skin.tone(help,"muted","field.row.help",.76,.74,.7))
    view.error=err
    if inline then title:Hide(); help:Hide() end
    local width,dirty,scope,rendering,busy,picker
    local function stopPicker()
        local old=picker
        picker=nil
        if old and old.cancel then old.cancel() end
    end
    local tr=function(k,default) return collectionText(o,k,default) end
    -- The game sends OnTextChanged one frame after SetText. Remember our own text so that event is not an edit.
    local shown={}
    local function put(box,text)
        box:SetText(text)
        shown[box]=box:GetText()
    end
    local function rangeValue(value)
        view.slider:SetValue(value)
        view.amount:SetText(tostring(value)..(o.unit or ""))
        if view.inputs.value and not dirty then put(view.inputs.value,tostring(value)) end
    end
    local function fail(why)
        if view.slider then
            dirty=nil
            rendering=true
            rangeValue(o.get())
            rendering=false
        end
        err:SetText(why or tr("invalid","Invalid value"))
        if width then view.Layout(width) end
        if o.reflow then o.reflow() end
        return nil,why
    end
    local function stale()
        return o.scope and not rawequal(scope,o.scope())
    end
    local function apply(value,reset)
        local owner,editing=scope,dirty
        if gallery.covered(f) or o.visible and not o.visible() then return false end
        if disabled(o) or stale() or not rawequal(owner,scope) or (editing and not dirty) then
            view.Refresh(true)
            return false
        end
        if not reset then
            if kind=="choice" then
                local allowed=false
                for _,choice in ipairs(o.choices) do
                    if choice.id==value and not choice.disabledReason then allowed=true end
                end
                if not allowed then return false end
            end
            if type(value)=="number" and (value~=value or math.abs(value)==math.huge
                or (o.min and value<o.min) or (o.max and value>o.max)) then return fail(o.invalid) end
            -- A host read can rebind or release this field before the write.
            local ok,why=true
            if o.validate then ok,why=o.validate(value) end
            local same=ok and o.get()==value
            if disabled(o) or (o.visible and not o.visible()) or stale()
                or not rawequal(owner,scope) or (editing and not dirty) then
                view.Refresh(true)
                return false
            end
            if not ok then return fail(why) end
            if same then view.Refresh(true); return true end
        end
        local hadError=validText(err:GetText())
        local accepted,why
        if reset then accepted,why=o.reset()
        else accepted,why=o.set(value) end
        if accepted==false then return fail(why) end
        view.Refresh(true)
        if hadError and o.reflow then o.reflow() elseif o[gallery.settled] then o[gallery.settled]() end
        return true
    end
    local function write(value,reset)
        if busy or rendering then return false end
        busy=true
        local ok,accepted,why=pcall(apply,value,reset)
        busy=false
        if not ok then error(accepted,0) end
        return accepted,why
    end
    if inline then view.Submit=write end
    local function commit(coin,delta)
        if not dirty and not coin then return false,"clean" end
        if view.slider then
            local n=tonumber(view.inputs.value:GetText())
            if not n then return fail(o.invalid) end
            local steps=(n-o.min)/(o.step or 1)
            if n~=o.max and math.abs(steps-math.floor(steps+.5))>1e-7 then return fail(o.invalid) end
            return write(n)
        end
        local value,why
        if money then
            local function part(key)
                local text=view.inputs[key]:GetText()
                if text:match("^%d+$") then return tonumber(text) end
            end
            value,why=lib.MoneyCopper(part("gold"),part("silver"),part("copper"))
            if value and coin then
                local n=part(coin)+delta
                if n<0 or (coin~="gold" and n>99) then return false end
                value=value+delta*({gold=10000,silver=100,copper=1})[coin]
                if not whole(value) then return fail(o.invalid) end
            end
            if not value then
                return fail(why=="gold" and tr("invalidGold","Enter a whole, nonnegative gold amount.")
                    or tr("invalidCoins","Silver and copper must each be 0–99."))
            end
        else
            value=view.inputs.value:GetText()
            if kind=="number" then
                value=tonumber(value)
                if not value or (o.integer and value%1~=0) then return fail(o.invalid) end
            end
        end
        return write(value)
    end
    function view.Commit()
        if not f:IsVisible() or not activeLayer(f) then return false end
        return commit()
    end
    if money and o.arrows then view.arrows={} end
    local keys=money and {"gold","silver","copper"} or {"value"}
    local captions={}
    if editable or (kind=="range" and o.exact) then
        local function available(box)
            return box and box:IsVisible() and activeLayer(box) and (not o.visible or o.visible())
                and not disabled(o) and not stale() and not busy and not rendering
        end
        function view.Focus(key)
            local box=view.inputs[key or keys[1]]
            if not available(box) then return nil,"focus" end
            box:SetFocus()
            box:HighlightText()
            return true
        end
        function view.Blur()
            for _,box in pairs(view.inputs) do
                if box:HasFocus() then box:ClearFocus(); return true end
            end
            return false
        end
        function view.leaveDraft()
            view.Blur()
            dirty=nil
        end
        if kind=="text" then
            function view.InsertLink(link)
                local box=view.inputs.value
                if not validText(link) or link:find("%c") or not available(box) or not box:HasFocus() then return false end
                if view.CancelSearch then view.CancelSearch() end
                box:SetText(link)
                dirty=true
                return true
            end
        end
        for i,key in ipairs(keys) do
            local box=inputBox(controls,view.arrows)
            view.inputs[key]=box
            if view.arrows then
                local function step(delta)
                    if box:IsVisible() and not disabled(o) and not stale() then commit(key,delta) end
                end
                local up=coinArrow(controls,true,function()step(1)end)
                local down=coinArrow(controls,false,function()step(-1)end)
                up:SetPoint("TOPLEFT",box,"TOPRIGHT",0,0)
                down:SetPoint("BOTTOMLEFT",box,"BOTTOMRIGHT",0,0)
                view.arrows[key]={up=up,down=down}
                box:SetScript("OnArrowPressed",function(_,keyName)
                    if keyName=="UP" then step(1) elseif keyName=="DOWN" then step(-1) end
                end)
            end
            if money then
                local coin=({"Gold","Silver","Copper"})[i]
                local icon="|TInterface\\MoneyFrame\\UI-"..coin.."Icon:12:12|t "
                captions[i]=label(controls,"GameFontHighlightSmall",icon..tr(key,coin),0,0,70,"field")
                captions[i]:SetMaxLines(1)
                captions[i]:SetTextColor(skin.tone(captions[i],nil,"money."..coin:lower()..".caption",unpack(({{1,.8,.35},{.85,.9,1},{1,.65,.45}})[i])))
            end
            box:SetScript("OnTextChanged",function(self)
                if not rendering and self:GetText()~=shown[self] then dirty=true end
            end)
            box:SetScript("OnEnterPressed",function(self)
                if o.enter then
                    if available(self) and self:HasFocus() then o.enter() end
                elseif view.Commit() then self:ClearFocus() end
            end)
            box:SetScript("OnEscapePressed",function(self)
                local cancel=o.escape and available(self) and self:HasFocus()
                view.Refresh(true)
                self:ClearFocus()
                if o.reflow then o.reflow() end
                if cancel then o.escape() end
            end)
            box:SetScript("OnTabPressed",function(self)
                if dirty and not view.Commit() then return end
                local nextIndex=i+(IsShiftKeyDown() and -1 or 1)
                self:ClearFocus()
                local nextBox=view.inputs[keys[nextIndex]]
                if nextBox then nextBox:SetFocus(); nextBox:HighlightText()
                elseif o.nextField then o.nextField(IsShiftKeyDown() and -1 or 1) end
            end)
        end
        if o.unit then view.unit=label(controls,"GameFontHighlightSmall",o.unit,0,0,48,"field") end
    end
    if kind=="check" then
        local function toggle()
            if not write(not o.get()) then view.control:SetChecked(not not o.get()) end
        end
        view.control=gallery.checkbox(controls,"UICheckButtonTemplate",o.look=="switch")
        view.labelButton=CreateFrame("Button",nil,f)
        view.control.restoreCheck=function()view.control:SetChecked(not not o.get())end
        view.control:SetScript("OnClick",toggle)
        view.labelButton:SetScript("OnClick",toggle)
    elseif kind=="range" then
        local slider=CreateFrame("Slider",nil,controls)
        slider:SetOrientation("HORIZONTAL")
        slider:SetMinMaxValues(o.min,o.max)
        slider:SetValueStep(o.step or 1)
        slider:SetObeyStepOnDrag(true)
        slider:SetThumbTexture(skin.media(slider,"thumb","field.media.slider-thumb","Interface\\Buttons\\UI-SliderBar-Button-Horizontal"))
        slider:GetThumbTexture():SetSize(22,22)
        local track=rule(slider,0,10,100,3)
        slider:SetScript("OnValueChanged",function(_,v)
            if rendering or busy then return end
            local step=o.step or 1
            local n=o.min+math.floor((v-o.min)/step+.5)*step
            write(math.max(o.min,math.min(o.max,n)))
        end)
        view.slider,view.track=slider,track
        view.amount=label(controls,"GameFontHighlight","",0,0,56,"field")
        if o.exact then view.amount:Hide() end
    elseif not editable then
        if kind=="choice" then view.menu=lib.NewActionMenu(f) end
        view.control=action(controls,"",function()
            if disabled(o) then return end
            if kind=="choice" then
                if GameTooltip:IsOwned(view.control) then GameTooltip:Hide() end
                if view.menu.frame:IsShown() then return view.menu.Close() end
                view.menu.Open(view.control,o.choices,function(id) write(id) end)
            else
                stopPicker()
                local token={}
                picker=token
                if o.pick==true then
                    local ok,stop=lib.PickColor(o.get(),function(value)
                        if token~=picker or stale() or disabled(o) or not f:IsVisible() then return end
                        picker=nil
                        local old=o.get()
                        if old[1]~=value[1] or old[2]~=value[2] or old[3]~=value[3]
                            or o.opacity and (old[4] or 1)~=value[4] then
                            if not write(value) then view.paint(o.get()) end
                        end
                    end,function(value,done)
                        if stale() then return end
                        view.paint(value)
                        if o.previewColor then o.previewColor(value,done) end
                    end,{opacity=o.opacity})
                    if ok then token.cancel=stop
                    else picker=nil; fail(tr("unavailable","Color picker unavailable")) end
                    return
                end
                -- Blizzard echoes the initial swatch during setup, before the
                -- host can return true to identify a live picker.
                local live=o.pick(o.get(),function(rgb)
                    if picker~=token or type(rgb)~="table" or not level(rgb[1]) or not level(rgb[2]) or not level(rgb[3]) then return end
                    if o.opacity then
                        if rgb[4]~=nil and not level(rgb[4]) then return end
                        rgb={rgb[1],rgb[2],rgb[3],rgb[4] or 1}
                    end
                    if stale() or disabled(o) or not f:IsVisible() then picker=nil;return end
                    if not token.live then
                        if token.answered then return end
                        token.answered=true
                    end
                    local old=o.get()
                    if old[1]~=rgb[1] or old[2]~=rgb[2] or old[3]~=rgb[3]
                        or o.opacity and (old[4] or 1)~=rgb[4] then write(rgb) end
                end)
                token.live=live==true
                if picker==token and (live==false or (not token.live and token.answered)) then picker=nil end
            end
        end)
        if kind=="color" then
            view.swatch=color(view.control,skin.tone(view.control,"control","color-picker.swatch.empty",0,0,0,1))
            if o.opacity then
                -- A clear color shows the two halves behind it, and the number says how clear it is.
                view.swatch:SetDrawLayer("BORDER")
                for i,half in ipairs({"LEFT","RIGHT"}) do
                    local back=view.control:CreateTexture(nil,"BACKGROUND",nil,1)
                    if i==1 then back:SetColorTexture(skin.tone(back,nil,"color-picker.back.dark",.12,.12,.12))
                    else back:SetColorTexture(skin.tone(back,nil,"color-picker.back.light",.85,.85,.85)) end
                    back:SetPoint("TOP"..half);back:SetPoint("BOTTOM"..half);back:SetWidth(18)
                end
                view.percent=label(controls,"GameFontHighlight","",0,0,44,"field")
                view.percent:SetJustifyH("RIGHT")
            end
            function view.paint(value)
                local alpha=o.opacity and (level(value[4]) and value[4] or 1) or 1
                skin.marks[view.swatch]=nil
                view.swatch:SetColorTexture(value[1],value[2],value[3],alpha)
                if view.percent then view.percent:SetText(math.floor(alpha*100+.5).."%") end
            end
        end
    end
    if o.reset then
        view.reset=action(controls,tr("reset","Reset"),function() write(nil,true) end)
        view.reset.title:ClearAllPoints()
        view.reset.title:SetPoint("TOPLEFT",2,0)
        view.reset.title:SetPoint("BOTTOMRIGHT",-2,0)
        view.reset.title:SetJustifyH("CENTER")
    end
    local compactWidth
    if not inline and (o.compact or (kind=="choice" and o.compact~=false)) then
        if kind=="choice" then
            compactWidth=168
            view.control.title:SetWordWrap(false)
            for _,option in ipairs(o.choices) do
                view.control.title:SetText(option.title)
                compactWidth=math.min(228,math.max(compactWidth,view.control.title:GetStringWidth()+36))
            end
            dropdownIndicator(view.control,o)
            view.control.title:SetMaxLines(1)
            view.control.title:SetJustifyH("LEFT")
            view.control.title:ClearAllPoints()
            view.control.title:SetPoint("LEFT",8,0)
            hint(view.control,function()
                if view.control.title:IsTruncated() then return view.control.title:GetText() end
            end)
        elseif kind=="number" then compactWidth=80
        elseif money then compactWidth=228 end
    end
    function view.Layout(w)
        if compactWidth and not atLeast(w,(money and 174 or 64)
            +(view.reset and resetSlot or 0)+(view.unit and unitSlot or 0)) then return nil,"width" end
        width=w
        local stacked,tw,x,inner,right=fieldColumns(w)
        if compactWidth then
            right=w-(view.reset and resetSlot or 0)-(view.unit and unitSlot or 0)
            inner=math.min(compactWidth,right)
            if kind=="choice" then view.control.title:SetWidth(inner-34) end
            stacked=stacked or right-inner<150
            x=stacked and 0 or right-inner
            tw=stacked and w or x-14
        elseif money then
            -- Three denominations need room for their own labels.
            inner=math.min(228,w-(view.reset and resetSlot or 0))
            stacked=w<inner+unitSlot+resetSlot+170
            x=stacked and 0 or right-inner
            tw=stacked and w or x-14
        end
        if inline then
            stacked,tw,x=true,w,0
            inner=w-((o.unit or view.slider) and unitSlot or 0)
        end
        title:SetWidth(tw)
        local y=title:GetStringHeight()+9
        help:ClearAllPoints()
        help:SetPoint("TOPLEFT",0,-y)
        help:SetWidth(tw)
        y=y+(validText(help:GetText()) and help:GetStringHeight()+5 or 0)
        local cy=stacked and y+4 or 5
        if inline then cy,y=0,0 end
        local h=view.arrows and 52 or money and 48 or 30
        place(controls,f,x,cy,w-x,h)
        if view.reset then place(view.reset,controls,w-x-54,h-29,54,28) end
        if editable then
            if view.unit then place(view.unit,controls,inner+6,0,48,28) end
            local step=inner/#keys
            for i,key in ipairs(keys) do
                local x=(i-1)*step+6
                if money then place(captions[i],controls,x,0,step-6,18) end
                if view.arrows then
                    place(view.inputs[key],controls,x,20,step-34,32)
                else
                    place(view.inputs[key],controls,x,h-28,step-(i==#keys and 6 or 10),26)
                end
            end
        elseif view.slider then
            local length=inner
            if o.exact then
                local unit=view.unit and math.min(48,view.unit:GetStringWidth()+4) or 0
                length=math.max(14,inner-unit-8)
                place(view.inputs.value,controls,length+10,0,46,26)
                if view.unit then place(view.unit,controls,length+60,0,unit,28) end
            else place(view.amount,controls,inner+6,0,48,28) end
            place(view.slider,controls,0,4,length,22)
            view.track:SetWidth(length)
        elseif kind=="check" then
            local cw=o.look=="switch" and 40 or 28
            place(view.control,controls,stacked and 0 or inner-cw,0,cw,28)
            if inline then view.labelButton:Hide() else place(view.labelButton,f,0,0,tw,y) end
        elseif kind=="color" then
            place(view.control,controls,stacked and 0 or inner-36,0,36,28)
            if view.percent then place(view.percent,controls,stacked and 44 or inner-88,7,44,14) end
        else place(view.control,controls,0,0,inner,28) end
        local bottom=math.max(y,cy+h)+(inline and 0 or 5)
        err:ClearAllPoints()
        err:SetPoint("TOPLEFT",0,-bottom)
        err:SetWidth(w)
        if validText(err:GetText()) then bottom=bottom+err:GetStringHeight()+4 end
        f:SetSize(w,bottom)
        return bottom
    end
    function view.Refresh(discard)
        local reason,changed=disabled(o),stale()
        if not inline then title:SetText(o.title) end
        if changed or reason or (discard and o.pick==true) then stopPicker() end
        if discard or changed or reason then
            dirty=nil
            if view.menu then view.menu.Close() end
        end
        scope=o.scope and o.scope()
        if o.scope or o.bind then
            if view.control then gallery.scopeClick(view.control,scope,nil,o) end
            if view.labelButton then gallery.scopeClick(view.labelButton,scope,nil,o) end
            if view.reset then gallery.scopeClick(view.reset,scope) end
        end
        local value=o.get()
        rendering=true
        help:SetText(type(reason)=="string" and reason or o.help or "")
        if not dirty and (not (view.slider or o.bind) or discard or changed or reason) then err:SetText("") end
        if view.reset then view.reset:Update(false,reason) end
        if editable then
            local parts=money and {lib.MoneyParts(value)} or {value}
            if money and not parts[1] then parts={} end
            for i,key in ipairs(keys) do
                local box=view.inputs[key]
                if view.arrows then
                    local pair=view.arrows[key]
                    if o.scope then
                        gallery.scopeClick(pair.up,scope)
                        gallery.scopeClick(pair.down,scope)
                    end
                    pair.up:SetEnabled(not reason)
                    pair.down:SetEnabled(not reason)
                end
                box:EnableMouse(not reason)
                if reason or changed then box:ClearFocus() end
                box:SetAlpha(reason and .48 or 1)
                local text=tostring(parts[i] or "")
                if not dirty then
                    if box:GetText()~=text then put(box,text) else shown[box]=text end
                end
            end
        elseif kind=="check" then
            view.control:SetChecked(not not value)
            view.control:SetEnabled(not reason)
            view.labelButton:SetEnabled(not reason)
            title:SetAlpha(skin.see(title,reason and .5 or 1))
        elseif view.slider then
            if o.bind then
                view.slider:SetMinMaxValues(o.min,o.max)
                view.slider:SetValueStep(o.step or 1)
            end
            view.slider:SetEnabled(not reason)
            if o.exact then
                view.inputs.value:EnableMouse(not reason)
                if reason or changed then view.inputs.value:ClearFocus() end
            end
            rangeValue(value)
        else
            local text=""
            if kind=="choice" then
                for _,c in ipairs(o.choices) do if c.id==value then text=c.title end end
                if reason then view.menu.Close() end
            elseif kind=="color" then
                view.paint(value)
            end
            view.control.title:SetText(text)
            view.control:Update(false,reason)
        end
        rendering=false
        if width then return view.Layout(width) end
    end
    f:SetScript("OnHide",function()
        stopPicker()
        if dirty then view.Refresh(true) end
        for _,box in pairs(view.inputs) do box:ClearFocus() end
        if view.menu then
            view.menu.Close()
            if GameTooltip:IsOwned(view.control) then GameTooltip:Hide() end
        end
    end)
    view.Refresh()
    return view
end

function lib.NewFieldRow(parent,o) return field(parent,o,false) end

-- One page owns the tab strip. Only its active child can retain a form, subscription or guard.
function lib.NewTabbedPage(o)
    if type(o)~="table" or not validText(o.id) or profileRoute(o.id) or not validText(o.title)
        or not entriesValid(o.tabs) or (o.scope~=nil and type(o.scope)~="function")
        or ((o.get~=nil or o.set~=nil) and (type(o.get)~="function" or type(o.set)~="function")) then
        return nil,"tabs"
    end
    local byID,states={},{}
    for _,tab in ipairs(o.tabs) do
        if tab.path~=nil and type(tab.path)~="table" then return nil,"path" end
        for _,key in ipairs(tab.path or {}) do if not validText(key) then return nil,"path" end end
        if type(tab.render)~="function" or profileRoute(tab.id,tab.path) then return nil,"tab" end
        byID[tab.id]=tab
    end
    local function render(body,width,window,available)
        local state=states[body]
        if not state then
            state={children={},id=o.tabs[1].id}
            states[body]=state
            local function leave()
                local child=state.current
                if not child then return end
                state.current=nil
                window.form=nil
                local callbacks=child.cleanup
                child.cleanup={}
                for _,fn in pairs(callbacks) do pcall(fn) end
                child.frame:Hide()
            end
            state.leave=leave
            state.close=function()
                leave()
                state.id=o.tabs[1].id
                window.tabs=nil
            end
            state.strip=assert(lib.NewControl(body,{kind="tabs",tabStyle="underline",choices=o.tabs,
                scope=o.scope,get=function() return state.id end,set=function(id)
                    if not body:IsVisible() or not state.current or not byID[id] or state.id==id then return end
                    if o.set then return o.set(id) end
                    state.id=id
                    window.Refresh()
                end}))
            state.strip.frame:SetPoint("TOPLEFT")
        end
        window.OnLeave(state.close)
        if o.get then state.id=o.get() or o.tabs[1].id end
        local tab=assert(byID[state.id],"unknown tab")
        window.tabs=state.strip
        local y=state.strip.Refresh(width)+8
        local child=state.children[state.id]
        if not child then
            child={frame=CreateFrame("Frame",nil,body),cleanup={}}
            state.children[state.id]=child
            -- A tab can grow without a new render of the page.
            child.frame:SetScript("OnSizeChanged",function(_,_,h)
                if child==state.current and state.top then body:SetHeight(state.top+h) end
            end)
            child.view={frame=window.frame,formLayout=window.formLayout,Refresh=window.Refresh,
                ScrollToTop=window.ScrollToTop,Guard=function(fn)
                    local token=child.cleanup
                    return window.Guard(function(...)
                        if child==state.current and token==child.cleanup then return fn(...) end
                    end)
                end,OnLeave=function(fn,key) child.cleanup[key or fn]=fn end}
        end
        if state.current~=child then
            state.leave()
            state.current=child
            window.ScrollToTop()
        end
        state.top=y
        child.frame:SetPoint("TOPLEFT",0,-y)
        child.frame:SetWidth(width)
        child.frame:Show()
        local h=tab.render(child.frame,width,child.view,math.max(0,(available or y)-y))
        child.frame:SetHeight(math.max(1,h))
        window.form=child.view.form
        return y+h
    end
    return {id=o.id,title=o.title,group=o.group,help=o.help,render=render}
end

-- Direct mode skips the overview while preserving provider IDs.
function lib.IntegrationPages(title,providers,options)
    if options~=nil and (type(options)~="table" or type(options.direct)~="boolean") then return nil,"providers" end
    local direct=options and options.direct
    if not validText(title) or type(providers)~="table" then return nil,"providers" end
    if #providers==0 then return {} end
    if not entriesValid(providers,"description") then return nil,"providers" end
    local pages,links={},{}
    for i,p in ipairs(providers) do
        local id="integrations/"..p.id
        links[i]={id=id,title=p.title,description=p.description,status=function()
            local state=p.status and p.status()
            local reason=disabled(p)
            if type(reason)=="string" then return state and state.." · "..reason or reason end
            return state
        end}
        pages[direct and i or i+1]={id=id,title=p.title,group=title,sub=not direct,help=p.help,
            render=p.render,path=p.path or {"integrations",p.id},legacy=p.legacy}
    end
    if not direct then pages[1]={id="integrations",title=title,group=title,render=lib.NewFeaturePage(links)} end
    return pages
end

escapeFrame=function(f,close,handle,release)
    keyboardFrame(f,function(_,key)
        if not activeLayer(f,key=="ESCAPE") then f:SetPropagateKeyboardInput(true); return end
        if handle and handle(key) then return end
        f:SetPropagateKeyboardInput(key~="ESCAPE")
        if key=="ESCAPE" then close() end
    end,release)
end

local function windowHeading(f,surface,text)
    local title=label(f,"GameFontNormal",text,14,14,200,"window")
    title:SetTextColor(skin.tone(title,"text","text.primary",unpack(cream)))
    surface.text=title
    surface.accent=rule(f,1,40,100,1)
    return title
end

-- Share the window chrome while letting Ace own the single scrolling editor.
-- Register our own container, never patch Ace's Frame or pooled edit widgets.
local function copyContainer(gui,copyType,closeStyle)
    local widget={type=copyType}
    local f,surface=windowFrame({width=640,height=460},widget)
    local content=CreateFrame("Frame",nil,f)
    local heading=windowHeading(f,surface,"")
    local hint=label(f,"GameFontHighlightSmall","",0,0,100,"copy")
    widget.content,widget.heading,widget.hint=content,heading,hint
    f:SetScript("OnMouseWheel",function(_,delta)
        local box=widget.children[1]
        if box and box.scrollFrame then scrollWheel(box.scrollFrame,delta) end
    end)
    function widget.Close() f:Hide() end
    widget.close=closeButton(f,widget,4,closeStyle)
    local all=action(f,rawget(_G,"SELECT_ALL") or "Ctrl+A",function()
        local box=widget.children[1]
        if box then box:SetFocus();box:HighlightText() end
    end)
    local done=action(f,CLOSE or "Close",widget.Close)
    widget.selectAll=all
    local function layout()
        local w,h=f:GetWidth(),f:GetHeight()
        if not w or not h then return end
        heading:SetWidth(w-62)
        local top=math.max(40,heading:GetStringHeight()+22)
        place(surface.accent,f,1,top,w-2,1)
        hint:SetWidth(w-32)
        local footer=h-46
        local bottom=footer-hint:GetStringHeight()-10
        place(hint,f,14,bottom,w-32,footer-bottom)
        local bw=math.floor((w-42)/2)
        place(all,f,14,footer,bw,30)
        place(done,f,22+bw,footer,bw,30)
        place(content,f,14,top+8,w-30,math.max(32,bottom-top-22))
    end
    widget.OnWidthSet,widget.OnHeightSet=layout,layout
    function widget:OnAcquire()
        f:ClearAllPoints()
        f:SetPoint("CENTER")
    end
    function widget:SetTitle(value) heading:SetText(value) end
    function widget:SetStatusText(value) hint:SetText(value) end
    function widget:Present(style,quick)
        paintCommand(all,style)
        paintCommand(done,style)
        f:SetResizeBounds(340,quick and 200 or 270)
        f:SetSize(math.min(quick and 440 or 640,math.max(340,UIParent:GetWidth()-32)),
            math.min(quick and 200 or 460,math.max(270,UIParent:GetHeight()-32)))
        layout()
        f:Show()
        raiseWindow(f)
    end
    function widget:OnRelease()
        heading:SetText("")
        hint:SetText("")
    end
    f:SetScript("OnHide",function()
        if f:IsVisible() then return end -- a late event from building the frame, after it opened
        forgetWindow(f)
        f:StopMovingOrSizing()
        widget:Fire("OnClose")
    end)
    escapeFrame(f,widget.Close)
    return gui:RegisterAsContainer(widget)
end

acquireCopyFrame=function(gui,closeStyle)
    -- Retain the original Create/Release contract for non-registering adapters.
    if not gui.RegisterWidgetType then return gui:Create("Frame") end
    -- Ace pools frames by type. Never reuse a different author's close template.
    -- Copies before minor 19 pooled LTT14Copy frames that use private state.
    local copyType=closeStyle=="blizzard" and "LTT19CopyBlizzard" or closeStyle=="glyph" and "LTT21CopyGlyph" or "LTT19Copy"
    if not gui:GetWidgetVersion(copyType) then
        gui:RegisterWidgetType(copyType,function() return copyContainer(gui,copyType,closeStyle) end,1)
    end
    return gui:Create(copyType)
end


-- Cover a frame while the host works. The cover takes the mouse and leaves the keyboard to the
-- game. It has no timer, so the host closes it.
function lib.NewLoading(parent,options)
    if not parent or parent==UIParent then return nil,"parent" end
    local tint,why=gallery.popup(parent,options)
    if why then return nil,why end
    options=options or {}
    if options.text~=nil and not validText(options.text) then return nil,"text" end
    local f=CreateFrame("Frame",nil,parent)
    f:Hide()
    if options.style~=nil then skin.put(f,options.style) end
    f:SetAllPoints()
    f:SetFrameStrata("FULLSCREEN_DIALOG")
    f:EnableMouse(true)
    f:EnableMouseWheel(true)
    f:SetScript("OnMouseWheel",function() end)
    color(f,skin.tone(f,nil,"loading.scrim.fill",0,0,0,.55))
    local panel=lib.NewPanel(f,tint)
    panel:SetPoint("CENTER")
    local title=label(panel,"GameFontHighlight",options.text or "Loading",16,14,100,"status")
    title:SetJustifyH("CENTER")
    local track,bar=panel:CreateTexture(nil,"BORDER",nil,1),panel:CreateTexture(nil,"ARTWORK")
    track:SetColorTexture(skin.tone(track,"control","loading.bar.track",.19,.24,.29,1))
    bar:SetColorTexture(skin.tone(bar,"progress","loading.bar.fill",.51,.9,.68,1))
    local view={frame=f}
    local clock,travel=0,0
    f:SetScript("OnUpdate",function(_,elapsed)
        clock=clock+elapsed
        bar:SetPoint("LEFT",track,"LEFT",travel*(.5-.5*math.cos(clock*4)),0)
    end)
    function view.Open(text)
        if text~=nil and not validText(text) then return nil,"text" end
        if not parent:IsVisible() then return nil,"hidden" end
        if text then title:SetText(text) end
        local w=math.max(80,math.min(240,parent:GetWidth()-24))
        title:SetWidth(w-32)
        local y=math.max(14,title:GetStringHeight())+24
        panel:SetSize(w,y+20)
        place(track,panel,16,y,w-32,4)
        bar:SetSize((w-32)*.3,4)
        travel,clock=(w-32)*.7,0
        bar:ClearAllPoints()
        bar:SetPoint("LEFT",track,"LEFT")
        -- Nothing behind the cover keeps the keyboard.
        local function inside(frame)
            while frame and frame~=parent do frame=frame.GetParent and frame:GetParent() end
            return frame~=nil
        end
        if inside(focusState.target) then clearFocus() end
        local typing=_G.GetCurrentKeyBoardFocus and GetCurrentKeyBoardFocus()
        if inside(typing) then typing:ClearFocus() end
        -- Leaving an editor can close the window.
        if not parent:IsVisible() then return nil,"hidden" end
        f:Show()
        return true
    end
    function view.Close() f:Hide() end
    -- A closed window never opens again with an old cover.
    parent:HookScript("OnHide",function() if not parent:IsVisible() then view.Close() end end)
    return view
end

-- A single line is reserved even for an unknown total. Updating the value
-- never lays out the containing window or starts a timer.
function lib.NewProgress(parent)
    if not parent then return nil,"parent" end
    local f=CreateFrame("Frame",nil,parent)
    local title=label(f,"GameFontHighlight","",0,0,100,"status")
    title:SetMaxLines(1)
    local track=f:CreateTexture(nil,"BACKGROUND")
    local fill=f:CreateTexture(nil,"ARTWORK")
    track:SetColorTexture(skin.tone(track,"control","progress.bar.track",.19,.24,.29,1))
    fill:SetColorTexture(skin.tone(fill,"progress","progress.bar.fill",.51,.9,.68,1))
    local view={frame=f,label=title,track=track,fill=fill}
    local width,alpha,height,fraction,background
    local slots={}
    local function paintBars()
        local a=background or alpha or 1
        local known=a>0 and fraction~=nil
        track:SetAlpha(a)
        fill:SetAlpha(a)
        for _,slot in ipairs(slots) do slot:SetAlpha(a) end
        track:SetShown(known)
        fill:SetShown(known and fraction>0)
        if known and fraction>0 then fill:SetWidth(width*fraction) end
    end
    function view.Update(text,current,total)
        if not width or not validText(text) or not finite(current)
            or (total~=nil and not finite(total)) then return nil,"progress" end
        for _,slot in ipairs(slots) do slot:Hide() end
        title:ClearAllPoints()
        title:SetPoint("TOPLEFT")
        title:SetMaxLines(1)
        title:SetFontObject(skin.face(title,"status","GameFontHighlight"))
        title:SetText(text)
        fraction=total and total>0 and math.min(1,current/total) or nil
        paintBars()
        return true
    end
    function view.Render(w,text,current,total,opacity)
        if opacity==nil then opacity=1 end
        if not atLeast(w,60) or not level(opacity) then return nil,"size" end
        local last,old=width,alpha
        width,alpha=w,opacity
        if not view.Update(text,current,total) then width,alpha=last,old; return nil,"progress" end
        title:SetWidth(w)
        height=math.max(16,title:GetStringHeight())+10
        f:SetSize(w,height)
        place(track,f,0,height-6,w,6)
        fill:ClearAllPoints()
        fill:SetPoint("TOPLEFT",track,"TOPLEFT")
        fill:SetHeight(6)
        f:Show()
        return height
    end
    -- A single scale per slot keeps category locations stable as outcomes change.
    function view.RenderSegments(w,text,segments,captionWidth)
        captionWidth=captionWidth or w
        if not atLeast(w,60) or not atLeast(captionWidth,24) or captionWidth>w then return nil,"size" end
        if not validText(text) or type(segments)~="table" or #segments==0 or #segments*3>w then
            return nil,"segments"
        end
        for i=1,#segments do
            local s=segments[i]
            if type(s)~="table" or not rgb(s.base) or type(s.parts)~="table"
                or (s.tip~=nil and not validText(s.tip)) then return nil,"segments" end
            local sum=0
            for j=1,#s.parts do
                local p=s.parts[j]
                if type(p)~="table" or not level(p.fraction) or not rgb(p.color) then return nil,"segments" end
                sum=sum+p.fraction
            end
            if sum>1.000001 then return nil,"segments" end
        end
        width,alpha,fraction=nil,1,nil
        local step=(w+2)/#segments
        for i,s in ipairs(segments) do
            local slot=slots[i]
            if not slot then
                slot=CreateFrame("Frame",nil,f)
                slot.base=slot:CreateTexture(nil,"BACKGROUND")
                slot.base:SetAllPoints()
                slot.parts={}
                hint(slot,function()return slot.tip end)
                slots[i]=slot
            end
            slot.tip=s.tip
            slot:EnableMouse(s.tip~=nil)
            local span=step-2
            place(slot,f,(i-1)*step,0,span,3)
            slot.base:SetColorTexture(unpack(s.base,1,3))
            local sum,start=0,0
            for j,p in ipairs(s.parts) do
                local bar=slot.parts[j] or slot:CreateTexture(nil,"ARTWORK")
                slot.parts[j]=bar
                sum=sum+p.fraction
                local finish=math.min(span,span*sum)
                if finish>start then
                    bar:SetColorTexture(unpack(p.color,1,3))
                    place(bar,slot,start,0,finish-start,3)
                    bar:Show()
                else bar:Hide() end
                start=finish
            end
            for j=#s.parts+1,#slot.parts do slot.parts[j]:Hide() end
            slot:Show()
        end
        for i=#segments+1,#slots do slots[i]:Hide() end
        title:ClearAllPoints()
        title:SetPoint("TOPLEFT",0,-6)
        title:SetFontObject(skin.face(title,"status","GameFontHighlightSmall"))
        title:SetMaxLines(0)
        title:SetWidth(captionWidth)
        title:SetText(text)
        height=math.max(16,title:GetStringHeight())+6
        f:SetSize(w,height)
        paintBars()
        f:Show()
        return height
    end
    function view.Clear()
        f:Hide()
        width,fraction=nil,nil
    end
    view.Clear()
    bindOpacity(view,function(bg,text,_,_,reset)
        background=not reset and bg or nil
        title:SetAlpha(skin.see(title,text))
        paintBars()
    end)
    return view
end

function lib.NewStatus(parent)
    if not parent then return nil,"parent" end
    local f=CreateFrame("Frame",nil,parent)
    local bar=stripe(f)
    local message=label(f,"GameFontHighlight","",12,7,100,"status")
    local run
    local button=action(f,"",function() if run then run() end end)
    local tones={info={.478,.796,1},warning={1,.596,.243},error={1,.471,.537},success={.51,.898,.675}}
    local view={frame=f,message=message,button=button}
    function view.Render(w,kind,prefix,text,caption,callback)
        if not tones[kind] or not validText(prefix) or not validText(text)
            or (caption and type(callback)~="function") then return nil,"status" end
        local rgb=tones[kind]
        bar:SetColorTexture(skin.tone(bar,kind,"status."..kind..".bar",rgb[1],rgb[2],rgb[3],1))
        message:SetWidth(w-24)
        message:SetText(prefix.." · "..text)
        local h=message:GetStringHeight()+14
        run=caption and callback
        button:SetShown(not not run)
        if run then
            button.title:SetText(caption)
            h=gallery.commands(f,{button},w-10,h)+4
        end
        f:SetSize(w,h)
        return h
    end
    return view
end

-- Keep a release tied to the action it pressed, including pooled controls.
function gallery.bindClick(b,run)
    local id={run=run}
    b.binding=id
    b:SetScript("OnMouseDown",function()
        local field=id.field
        b.dragged=nil
        b.pressed=id
        id.source=field and field.binding
        id.target=field and field.target and field.target()
    end)
    b:SetScript("OnClick",function(...)
        if b.binding~=id then return end
        local down,field=b.pressed,id.field
        b.pressed=nil
        if (not down or down==id and (not id.source or id.source.Current())
                and (not field or not field.target or rawequal(id.target,field.target())))
            and (not field or not field.scope or rawequal(id.owner,field.scope()))
            and b.binding==id and b:IsVisible() then return run(...) end
        if b.restoreCheck then b.restoreCheck() end
    end)
end

function gallery.scopeClick(b,owner,key,field)
    local old=b.binding
    if old and rawequal(old.owner,owner) and rawequal(old.key,key) then return end
    gallery.bindClick(b,old and old.run or b:GetScript("OnClick"))
    b.binding.owner,b.binding.key,b.binding.field=owner,key,field
end

function lib.NewWindow(host)
    if type(host)=="table" and not validCloseStyle(host.closeStyle) then return nil,"closeStyle" end
    if type(host)=="table" and host.buttonStyle~=nil and not palettes[host.buttonStyle] then return nil,"buttonStyle" end
    if type(host)~="table" or not validText(host.title) or type(host.render)~="function" then return nil,"window" end
    if not gallery.controls(host) then return nil,"controls" end
    local tint=gallery.colors(host)
    if tint then return nil,tint end
    if host.actions and type(host.actions)~="table" then return nil,"actions" end
    if host.compactActions~=nil and type(host.compactActions)~="boolean" then return nil,"compactActions" end
    local primary
    for _,item in ipairs(host.actions or {}) do
        if type(item)~="table" or not validText(item.title) or type(item.run)~="function" then
            return nil,"action"
        end
        if item.primary~=nil and type(item.primary)~="boolean" then return nil,"primary" end
        if item.settings~=nil and (type(item.settings)~="boolean" or (item.settings and (item.primary or item.emphasis))) then return nil,"settings" end
        if item.emphasis~=nil and (item.primary or item.emphasis~="secondary") then return nil,"emphasis" end
        if item.primary then
            if primary then return nil,"primary" end
            primary=item
        end
    end
    local decision=host.decision
    if decision~=nil and type(decision)~="boolean" then return nil,"decision" end
    local view={buttons={}}
    if host.minHeight~=nil and not atLeast(host.minHeight,120) then return nil,"minHeight" end
    local f,surface=windowFrame(host,view,host.minHeight)
    if decision then f:SetFrameStrata("FULLSCREEN_DIALOG") end
    local focus
    local title=windowHeading(f,surface,host.title)
    local scroll,body=viewport(f)
    local status=label(f,"GameFontHighlightSmall","",0,0,100,"window")
    view.scroll,view.body,view.status=scroll,body,status
    function view.Close() f:Hide() end
    if host.controls then
        view.controls=gallery.titleControls(f,host,function() view.Close() end)
        view.close=view.controls.buttons.close
    else
        f.sharedGlyphs=host.closeStyle=="glyph"
        view.close=closeButton(f,view,4,host.closeStyle)
    end
    local focused
    function view.BlurAction()
        if focused then dropFocus(view.buttons[focused],view.BlurAction); focused=nil end
    end
    function view.FocusAction(index)
        local b=view.buttons[index]
        if not b or not canFocus(b) or not b:IsEnabled() or disabled(host.actions[index]) then
            return nil,"focus"
        end
        takeFocus(b,view.BlurAction)
        focused=index
        return true
    end
    local function actionKey(key)
        if not canFocus(f) then
            view.BlurAction()
            f:SetPropagateKeyboardInput(true)
            return true
        end
        if not focused then return end
        local delta=({LEFT=-1,UP=-1,RIGHT=1,DOWN=1})[key]
        local submit=key=="ENTER" or key=="SPACE"
        if not delta and not submit and key~="ESCAPE" then return end
        f:SetPropagateKeyboardInput(false)
        if delta then
            local n=#view.buttons
            for step=1,n do
                if view.FocusAction((focused-1+step*delta)%n+1) then return true end
            end
        end
        local b=view.buttons[focused]
        view.BlurAction()
        if submit and b:IsVisible() and b:IsEnabled() then b:Click() end
        return true
    end
    for i,item in ipairs(host.actions or {}) do
        local b=action(f,item.title,nil,item.settings,item.settings)
        view.buttons[i]=b
        if item.emphasis then
            b.emphasis=item.emphasis
            paintCommand(b,b.buttonStyle)
        elseif item.primary then
            local mark=b:CreateTexture(nil,"ARTWORK")
            mark:SetPoint("TOPLEFT",5,-6)
            mark:SetPoint("BOTTOMLEFT",5,6)
            mark:SetWidth(3)
            mark:SetColorTexture(skin.tone(mark,"icon","command.primary.mark",.16,.1,.025,1))
            b.primary=mark
            paintCommand(b,"gold")
        end
        -- Keep translated words intact when a wider column can fit them.
        b.minimum=100
        b.title:SetWordWrap(false)
        for word in item.title:gmatch("%S+") do
            b.title:SetText(word)
            b.minimum=math.max(b.minimum,b.title:GetStringWidth()+28)
        end
        b.title:SetText(item.title)
        if host.compactActions~=false then
            b.preferred=math.min(228,math.max(b.minimum,math.ceil(b.title:GetStringWidth())+40))
        end
        b.title:SetWordWrap(true)
        if item.settings then
            b.minimum,b.preferred=28,28
            b.title:SetText("")
            b.title:Hide()
            settingsIcon(b,item.title)
        end
    end
    local resizing
    function view.Refresh()
        if resizing then return end
        resizing=true
        local ok,w,h=pcall(gallery.size,f)
        resizing=nil
        if not ok then error(w,0) end
        title:SetText(host.title)
        title:SetWidth(view.controls and math.max(1,w-34-view.controls.width) or w-62)
        if view.controls then view.controls.Refresh() end
        surface.accent:SetWidth(w-2)
        local bottom=h-12
        local count=#view.buttons
        if count>0 then
            -- Leave enough room for translated actions, including five in a
            -- 340-wide log. Measure each row before reserving the scroll area.
            local starts,minimum={1},0
            for i,b in ipairs(view.buttons) do
                minimum=math.max(minimum,b.minimum)
                if i>starts[#starts] and (i-starts[#starts]+1)*minimum>w-30 then
                    starts[#starts+1],minimum=i,b.minimum
                end
            end
            -- Five single-column actions still leave room for status and report
            -- at the minimum height. Keep the target at least 24 units tall.
            local compact=#starts*36+144>h
            local gap=compact and 2 or 6
            for row=#starts,1,-1 do
                local first,last=starts[row],(starts[row+1] or count+1)-1
                local step=(w-30)/(last-first+1)
                local height=compact and 24 or 30
                for i=first,last do
                    local b=view.buttons[i]
                    b:Update(false,disabled(host.actions[i]))
                    if focused==i and not b:IsEnabled() then view.BlurAction() end
                    b:SetWidth(math.min(step-6,b.preferred or step))
                    height=math.max(height,b.title:GetStringHeight()+gap+4)
                end
                bottom=bottom-height-gap
                local edge=w-24
                for i=last,first,-1 do
                    local b=view.buttons[i]
                    local width=b:GetWidth()
                    place(b,f,edge-width,bottom,width,height)
                    edge=edge-width-6
                end
            end
        end
        if host.status then
            status:SetText(host.status())
            status:SetWidth(w-44)
            local sh=math.min(status:GetStringHeight()+10,48)
            bottom=bottom-sh
            place(status,f,14,bottom,w-44,sh)
        end
        -- A compact host still needs one readable line above a wrapping footer.
        if host.minHeight and bottom<86 then
            resizing=true
            local set,err=pcall(f.SetHeight,f,math.ceil(h+86-bottom))
            resizing=nil
            if not set then error(err,0) end
            if f:GetHeight()>h then return view.Refresh() end
        end
        place(scroll,f,14,50,w-50,math.max(1,bottom-54))
        body:SetWidth(w-50)
        local extent=math.max(1,host.render(body,w-50,view,scroll:GetHeight()))
        body:SetHeight(extent)
        setOffset(scroll,scroll:GetVerticalScroll(),extent)
    end
    if decision then
        local render=view.Refresh
        function view.Refresh()
            if pcall(render) then return true end
            view.Close()
            return nil,"failed"
        end
    end
    f:SetScript("OnSizeChanged",function() if f:IsShown() then view.Refresh() end end)
    f:SetScript("OnHide",function()
        if f:IsVisible() then return end -- a late event from building the frame, after it opened
        if f:IsShown() then f:Hide() end -- do not resurrect a cleared window after Alt-Z
        if decision then
            popLayer(f)
            if layers.question==f then layers.question=nil end
        end
        view.BlurAction()
        local foreground=windows[#windows]==f
        forgetWindow(f)
        f:StopMovingOrSizing()
        local restore,previous=focus,windows[#windows]
        focus=nil
        if host.closed then host.closed(view) end
        -- A player may already be typing elsewhere, or closed may open another window.
        if foreground and restore and previous==windows[#windows] and restore:IsVisible()
            and not (_G.GetCurrentKeyBoardFocus and GetCurrentKeyBoardFocus()) then
            restore:SetFocus()
        end
    end)
    escapeFrame(f,view.Close,actionKey,view.BlurAction)
    local opening=0
    function view.Open(restoreFocus)
        if decision then
            if layers.question then return nil,"busy" end
            if not f:GetParent():IsVisible() then return nil,"hidden" end
            layers.question=f
        end
        if not f:IsShown() then focus=restoreFocus end
        opening=opening+1
        local generation=opening
        for index,b in ipairs(view.buttons) do
            local item=host.actions[index]
            local function run()
                if generation~=opening or not b:IsVisible() or not activeLayer(b) then return end
                view.BlurAction()
                if not disabled(item) and generation==opening and b:IsVisible() and activeLayer(b) then
                    item.run(view)
                end
            end
            gallery.bindClick(b,run)
        end
        if decision then
            if not view.Refresh() then layers.question=nil; return nil,"failed" end
            local shown,why=gallery.pushDecision(f)
            if not shown then return nil,why end
        else view.Refresh() end
        f:Show()
        raiseWindow(f)
        if decision then return true end
    end
    return view
end

-- A snapshot leases one reusable LTT window per host. Closing removes the
-- text from both the editor and its measurement region before notifying.
nativeCopy=function(style,closed,selectTitle,compactActions,closeStyle,tint,look)
    local controller,host={}, {buttonStyle=style,compactActions=compactActions,closeStyle=closeStyle,rgb=tint,style=skin.copy(look)}
    local window,field,content,hint,width,busy,active,failed
    local function read() return content or "" end
    function controller.IsOpen() return active~=nil end
    function controller.SelectAll()
        if not active then return nil,"closed" end
        return field.SelectAll()
    end
    if selectTitle then host.actions={{title=selectTitle,run=controller.SelectAll}} end
    function controller.Close()
        if busy then return nil,"busy" end
        failed=nil
        if active then window.Close() end
        if failed then return nil,"closed" end
        return true
    end
    function host.status() return hint or "" end
    function host.render(body,w,_,available)
        if not field then
            field=assert(lib.NewMultiline(body,{mode="history",get=read,rgb=tint}))
            field.frame:SetPoint("TOPLEFT")
        end
        width=w
        return assert(field.Refresh(w,nil,available))
    end
    local function clear()
        content,hint,active,host.title=nil,nil,nil,""
        if field then
            field.edit:SetScript("OnEscapePressed",nil)
            field.edit:SetScript("OnEnterPressed",nil)
            field.edit:ClearFocus()
            field.Refresh(width)
        end
        if window then
            window.surface.text:SetText("")
            window.status:SetText("")
            window.scroll:SetVerticalScroll(0)
        end
    end
    function host.closed()
        local notify=active and not busy
        clear()
        if notify and closed then
            busy=true
            failed=not pcall(closed)
            busy=nil
        end
    end
    local function show(k,title,text,help)
        host.title,content,hint=title,text,help
        if not window then
            host.width,host.height=k=="quick" and 440 or 640,k=="quick" and 270 or 460
            window=assert(lib.NewWindow(host))
        end
        window.Open(_G.GetCurrentKeyBoardFocus and GetCurrentKeyBoardFocus())
        local function dismiss()
            if active==dismiss then controller.Close() end
        end
        active=dismiss
        field.edit:SetScript("OnEscapePressed",dismiss)
        if k=="quick" then field.edit:SetScript("OnEnterPressed",dismiss) end
        assert(field.SelectAll())
    end
    function controller.Show(k,title,text,help)
        if busy or layers.question then return nil,"busy" end
        local ok,why=copyContent(k,title,text,help)
        if not ok then return nil,why end
        ok,why=controller.Close()
        if not ok then return nil,why end
        busy=true
        ok,why=pcall(show,k,title,text,help)
        if not ok then
            if window then window.Close() end
            clear()
        end
        busy=nil
        if not ok then return nil,why or "open" end
        return true
    end
    return controller
end

function lib.NewConfirmation(parent,options)
    if not parent then return nil,"parent" end
    local tint,why=gallery.popup(parent,options)
    if why then return nil,why end
    local f=lib.NewPanel(parent,tint,options and options.style)
    f:Hide()
    f:SetFrameStrata("FULLSCREEN_DIALOG")
    f:SetToplevel(true)
    f:SetPoint("CENTER")
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:EnableMouseWheel(true)
    f:SetScript("OnMouseWheel",function() end)
    local scroll,body=viewport(f)
    local title=label(body,"GameFontNormalLarge","",0,0,100,"confirmation")
    local detail=label(body,"GameFontHighlight","",0,0,100,"confirmation")
    local status=lib.NewStatus(body)
    local total=label(f,"GameFontHighlight","",16,0,100,"confirmation")
    total:SetTextColor(skin.tone(total,"text","text.primary",unpack(cream)))
    local view={frame=f,status=status,scroll=scroll,total=total,
        cancel=action(f,""),confirm=action(f,"")}
    local pending,pressed
    view.confirm:SetScript("OnMouseDown",function()pressed=pending and pending.id end)
    function view.Close() f:Hide() end
    parent:HookScript("OnHide",function() if not parent:IsVisible() then view.Close() end end)
    f:RegisterEvent("DISPLAY_SIZE_CHANGED")
    f:RegisterEvent("UI_SCALE_CHANGED")
    f:SetScript("OnEvent",function(_,event)
        if pending and (event=="DISPLAY_SIZE_CHANGED" or event=="UI_SCALE_CHANGED") then view.Refresh() end
    end)
    f:SetScript("OnHide",function()
        if f:IsVisible() then return end -- a late event from building the frame, after it opened
        popLayer(f)
        ring(view.cancel,false)
        view.cancel:SetScript("OnClick",nil)
        view.confirm:SetScript("OnClick",nil)
        local ticket=pending
        pending=nil
        f:Hide()
        if ticket then
            layers.question=nil
            if ticket.opened and ticket.cancel then ticket.cancel() end
        end
    end)
    escapeFrame(f,view.Close)
    local function validate(r,ticket)
        if r.reasonFirst~=nil and type(r.reasonFirst)~="boolean" then return "reasonFirst" end
        for _,field in ipairs({"title","summary","label","reason","confirmTitle","total","cancelTitle"}) do
            local value=r[field]
            local optional=field=="total" or field=="cancelTitle" or (field=="summary" and r.reasonFirst)
                or (field=="reason" and r.summary~=nil)
            if not (optional and value==nil)
                and not validText(value) then return field end
            if ticket and ticket[field]~=value then ticket.id={};ticket[field]=value end
        end
    end
    local function layout(ticket)
        local r=ticket.request
        local ready,why=true
        if ticket.check then ready,why=ticket.check() end
        if pending~=ticket then return end
        if ready==true then why=nil end
        -- A change during validation or between press and release needs a fresh review.
        local invalid=validate(r,ticket)
        if invalid then return nil,invalid end
        local w=math.max(1,math.min(420,UIParent:GetWidth()-56))
        local bw=w/2-4
        local function caption(b,text)
            b.title:SetText(text)
            b:SetWidth(bw)
            return b.title:GetStringHeight()+10
        end
        local buttons=math.max(32,caption(view.cancel,r.cancelTitle or CANCEL),caption(view.confirm,r.confirmTitle))
        local cancelWidth=gallery.commandWidth(view.cancel.title,bw)
        local confirmWidth=gallery.commandWidth(view.confirm.title,bw)
        view.cancel:SetWidth(cancelWidth)
        view.confirm:SetWidth(confirmWidth)
        buttons=math.max(buttons,view.cancel.title:GetStringHeight()+10,view.confirm.title:GetStringHeight()+10)
        total:SetText(r.total or "")
        total:SetWidth(w)
        total:SetShown(r.total~=nil)
        local fixed=r.total and total:GetStringHeight()+10 or 0
        local available=UIParent:GetHeight()-70-buttons-fixed
        if available<24 or bw<48 then return nil,"size" end
        local function measure(width)
            body:SetWidth(width)
            title:SetWidth(width)
            title:SetText(r.title)
            local y=title:GetStringHeight()+12
            local text=why or r.reason
            status.frame:SetShown(text~=nil)
            local function message()
                status.frame:ClearAllPoints()
                status.frame:SetPoint("TOPLEFT",0,-y)
                y=y+status.Render(width,ready==true and "warning" or "error",r.label,text)
            end
            local lead=r.reasonFirst and text
            if lead then message() end
            detail:SetShown(r.summary~=nil)
            if r.summary then
                if lead then y=y+12 end
                detail:ClearAllPoints()
                detail:SetPoint("TOPLEFT",0,-y)
                detail:SetWidth(width)
                detail:SetText(r.summary)
                y=y+detail:GetStringHeight()
            end
            if text and not lead then y=y+12; message() end
            return y
        end
        local extent=measure(w)
        if extent>available then extent=measure(w-28) end
        body:SetHeight(extent)
        local h=math.min(available,extent)
        place(scroll,f,16,16,body:GetWidth(),h)
        setOffset(scroll,scroll:GetVerticalScroll(),extent)
        local y=h+30
        total:ClearAllPoints()
        total:SetPoint("TOPLEFT",16,-y)
        y=y+fixed
        view.confirm:Update(false,ready~=true)
        place(view.cancel,f,16,y,cancelWidth,buttons)
        place(view.confirm,f,24+cancelWidth,y,confirmWidth,buttons)
        f:SetSize(w+32,y+buttons+16)
        return ready==true
    end
    function view.Refresh()
        local ticket=pending
        if not ticket or ticket.checking then return end
        ticket.checking=true
        local ok,ready,why=pcall(layout,ticket)
        ticket.checking=nil
        if pending~=ticket then return nil,"cancelled" end
        if not ok or why then
            view.Close()
            return nil,ok and why or "failed"
        end
        return ready
    end
    function view.Open(r)
        if layers.question then return nil,"busy" end
        if not parent:IsVisible() then return nil,"hidden" end
        if type(r)~="table" or type(r.confirm)~="function"
            or (r.cancel~=nil and type(r.cancel)~="function")
            or (r.canConfirm~=nil and type(r.canConfirm)~="function") then return nil,"request" end
        local invalid=validate(r)
        if invalid then return nil,invalid end
        -- A new opening always has a new identity, even when the host reuses r.
        local ticket={id={},request=r,check=r.canConfirm,confirm=r.confirm,cancel=r.cancel}
        layers.question=f
        local shown,reason=gallery.pushDecision(f)
        if not shown then return nil,reason end
        pending=ticket
        ring(view.cancel,true)
        gallery.bindClick(view.cancel,function()
            if pending==ticket then view.Close() end
        end)
        view.confirm:SetScript("OnClick",function()
            if pending~=ticket or not f:IsVisible() or not activeLayer(f) then return end
            local down=pressed
            pressed=nil
            if down and down~=ticket.id then return end
            local reviewed=ticket.id
            if not view.Refresh() or pending~=ticket or ticket.id~=reviewed or not activeLayer(f) then return end
            pending=nil
            f:Hide()
            -- Do not promote a second approval underneath the same click.
            local ok,err=pcall(ticket.confirm)
            layers.question=nil
            if not ok then error(err,0) end
        end)
        scroll:SetVerticalScroll(0)
        f:Show()
        local _,why=view.Refresh()
        if why then return nil,why end
        ticket.opened=true
        f:Raise()
        return true
    end
    return view
end

-- Attach a keyboard receiver only for a deliberate, visible row focus.
function gallery.rowFocus(f)
    local focus
    local function blur()
        if not focus then return end
        if GameTooltip:IsOwned(focus) then GameTooltip:Hide() end
        dropFocus(focus,blur)
        focus=nil
        f:SetScript("OnKeyDown",nil)
        f:EnableKeyboard(false)
    end
    -- Registering OnKeyDown can itself enable keyboard capture on a visible frame.
    local function keyDown(_,key)
        if not focus or InCombatLockdown() then return end
        if not canFocus(focus) then blur(); return end
        local enter=key=="ENTER" or key=="SPACE"
        f:SetPropagateKeyboardInput(not enter and key~="ESCAPE")
        if enter then
            local b=focus
            blur()
            if b.run and not b.reason then b.run() end
        elseif key=="ESCAPE" then blur() end
    end
    f:EnableKeyboard(false)
    local function acquire(b)
        if not b or not canFocus(b) then return nil,"focus" end
        if b.reason then return nil,b.reason,b.tip end
        takeFocus(b,blur)
        focus=b
        f:SetScript("OnKeyDown",keyDown)
        f:EnableKeyboard(true)
        f:SetPropagateKeyboardInput(true)
        showRowTip(b)
        return true,b.tip
    end
    return acquire,blur
end

-- The same pooled action can show text, a picker arrow or a menu on its next bind.
function gallery.disclosure(b,style,open)
    local ink=b.reason and skin.command(b,blockedFace,"disabled").ink
        or open and {skin.tone(b,"selection","action-icon.any.open",.56,.90,.78)} or skin.command(b,recessedFace,"secondary").ink
    local n=0
    local function stroke(x,y,u,v,w,c)
        n=n+1
        local t=b.swatches[n] or b:CreateLine(nil,"ARTWORK",nil,math.min(n,7))
        b.swatches[n]=t
        c=c or ink
        t:SetThickness(w)
        t:SetColorTexture(c[1],c[2],c[3],c[4] or 1)
        t:SetStartPoint("CENTER",b,x,y)
        t:SetEndPoint("CENTER",b,u,v)
        t:Show()
    end
    if style=="save" then
        local green={skin.tone(b,"success","action-icon.save.line",.43,.91,.68)}
        stroke(-6,0,-1.5,-4.5,2,green)
        stroke(-2.5,-4.5,6,5,2,green)
    elseif style=="cancel" then
        for k=-1,1,2 do stroke(-5,5*k,5,-5*k,2,{skin.tone(b,"error","action-icon.cancel.line",1,.55,.51)}) end
    elseif style=="chevron" then
        -- Overlap by half a stroke along the diagonal to keep the tip closed.
        for sign=-1,1,2 do
            if open then stroke(-5*sign,2.5,.85*sign,-3.35,2.4)
            else stroke(-2.5,-5*sign,3.35,.85*sign,2.4) end
        end
    elseif style=="more" then
        for x=-5,5,5 do
            stroke(x-1.5,0,x+1.5,0,2.2)
            stroke(x,1.5,x,-1.5,2.2)
        end
    elseif style=="folder" then
        local edge=b.reason and ink or {skin.tone(b,nil,"action-icon.folder.edge",1,.82,.47)}
        local face=b.reason and {skin.tone(b,nil,"action-icon.folder.face-disabled",.44,.47,.52)}
            or open and {skin.tone(b,nil,"action-icon.folder.face-open",1,.85,.52)}
            or {skin.tone(b,nil,"action-icon.folder.face",.85,.57,.21)}
        local paper=b.reason and ink or {skin.tone(b,nil,"action-icon.folder.paper",1,.94,.77)}
        stroke(-7,-1,6,-1,9,edge)
        stroke(-7,4,-2,4,3,edge)
        stroke(-6,-1,5,-1,7,b.reason and blockedFace.top or {skin.tone(b,nil,"action-icon.folder.inside",.56,.31,.13)})
        stroke(-4,1,4,1,2,paper)
        local lip=open and -4 or -7
        stroke(lip,-2,6,-2,6,face)
        if open then stroke(-6,-5,-4,1,2,face) end
        stroke(lip,1,6,1,1,paper)
    else
        if style~="plain" then
            for i=-6,6,12 do
                stroke(-6,i,6,i,1.5)
                stroke(i,-6,i,6,1.5)
            end
        end
        stroke(-3,0,3,0,1.8)
        if not open then stroke(0,-3,0,3,1.8) end
    end
end

-- Draft-only actions. The enclosing editor owns validation, storage and dismissal.
function lib.NewInlineActions(parent,o)
    if not parent or type(o)~="table" or not validText(o.saveTitle) or not validText(o.cancelTitle)
        or type(o.save)~="function" or type(o.cancel)~="function" then return nil,"actions" end
    local f=CreateFrame("Frame",nil,parent)
    f:SetSize(56,28)
    local view={frame=f}
    for i,key in ipairs({"save","cancel"}) do
        local b=collectionRow(f,false,true)
        b:Bind("",function()
            if f:IsVisible() and not gallery.covered(f) then o[key]() end
        end)
        b.tip=o[key.."Title"]
        local run=b:GetScript("OnClick")
        gallery.bindClick(b,run)
        b:HookScript("OnShow",function() gallery.bindClick(b,run) end)
        gallery.disclosure(b,key,false)
        place(b,f,(i-1)*28,0,28,28)
        view[key]=b
    end
    return view
end

function gallery.separator(b,shown)
    if shown and not b.separator then
        local line=b:CreateTexture(nil,"BORDER")
        line:SetPoint("BOTTOMLEFT")
        line:SetPoint("BOTTOMRIGHT")
        line:SetHeight(1)
        line:SetColorTexture(skin.tone(line,"edge","inline-actions.row.rule",.22,.22,.21,1))
        b.separator=line
    end
    if b.separator then b.separator:SetShown(shown==true) end
end

-- A filtered snapshot never changes the host's selection or executes its action.
function lib.NewTracker(parent,o)
    if not parent or type(o)~="table" or type(o.items)~="function" then return nil,"tracker" end
    if o.searchDelay~=nil and not atLeast(o.searchDelay,0) then return nil,"searchDelay" end
    local icon=o.expandIcon
    if icon==nil then icon="box" end
    if icon~="plain" and icon~="box" and icon~="chevron" and icon~="folder" then return nil,"expandIcon" end
    if (o.onDragStart==nil)~=(o.onDragStop==nil) then return nil,"drag" end
    for _,key in ipairs({"expand","page","onQuery","onDragStart","onDragStop"}) do
        if o[key]~=nil and type(o[key])~="function" then return nil,key end
    end
    if o.fit~=nil and type(o.fit)~="boolean" then return nil,"fit" end
    if o.outline~=nil and type(o.outline)~="boolean" then return nil,"outline" end
    local outlined=o.outline==true
    local compact=o.rowHeight~=nil
    local height=o.rowHeight or 46
    if not atLeast(height,16) or (o.secondary and type(o.secondary)~="function") then return nil,"row" end
    local f=CreateFrame("Frame",nil,parent)
    local scroll,body=viewport(f)
    scroll.page=o.page
    local overflow
    if o.fit and scroll.ScrollBar then
        -- A delayed template range update can show the bar after layout.
        scroll.ScrollBar:HookScript("OnShow",function(bar)if not overflow then bar:Hide() end end)
    end
    local empty=label(body,"GameFontHighlight","",8,10,100,"tracker")
    local view={frame=f,scroll=scroll,rows={},query="",filtered={}}
    local measure=label(body,"GameFontHighlightSmall","",0,0,100,"tracker")
    measure:Hide()
    local tops,releaseAnchor,cap={}
    local acquire,blur=gallery.rowFocus(f)
    local function release()
        blur()
        local close=releaseAnchor
        releaseAnchor=nil
        if close then close() end
    end
    f:SetScript("OnHide",release)
    local function target(index,part)
        local b=view.rows[index]
        if not b or not b:IsVisible() then return end
        local y=scroll:GetVerticalScroll()
        if b.bottom<=y or b.top>=y+scroll:GetHeight() then return end
        if part==true then part="secondary" end
        if part and part~="primary" then
            if part~="expand" and part~="secondary" then return end
            b=b[part]
        end
        if b and b:IsVisible() then return b end
    end
    function view.Anchor(id,part,close)
        if close~=nil and type(close)~="function" then return nil,"close" end
        for i,row in ipairs(view.rows) do
            if row.key==id then
                local b=target(i,part)
                if b and close then
                    if releaseAnchor then releaseAnchor() end
                    releaseAnchor=close
                end
                return b
            end
        end
    end
    function view.Focus(index,part)
        return acquire(target(index,part))
    end
    local function gutters(item,width)
        local left=o.expand and item.expand and 27 or 0
        local right=o.secondary and item.secondary and (o.expand and 27 or 22) or 0
        local room=width-left-right-(item.trailing and width*.3 or 0)-36
        return left,right,math.min(item.indent or 0,math.max(0,room))
    end
    local function hide(b)
        if b then b.run=nil;b:Hide() end
    end
    local function edges(side)
        if side then for _,edge in ipairs(side.edges) do edge:SetShown(outlined) end end
    end
    function view.SetOutline(enabled)
        if type(enabled)~="boolean" then return nil,"outline" end
        outlined=enabled
        for _,b in ipairs(view.rows) do edges(b.expand);edges(b.secondary) end
        return true
    end
    local function bindSide(b,part,item,x,y,w,h)
        local extra=item[part]
        local side=b[part]
        if w==0 then hide(side);return end
        if not side then
            side=collectionRow(body,true)
            b[part]=side
            side.emphasis="secondary"
            paintCommand(side,side.buttonStyle)
            side.fill:Hide()
            local press=side.GetPushedTexture and side:GetPushedTexture()
            if press then press:Hide() end
            side.manualHover=side.hover
            side.hover:Hide()
            edges(side)
        end
        if GameTooltip:IsOwned(side) then GameTooltip:Hide() end
        local mark=part=="expand" and icon or extra.icon
        gallery.scopeClick(side,item.id,part=="expand" and extra.expanded or mark)
        side:Bind(mark and "" or extra.title,function()
            if side:IsVisible() then o[part](item.id) end
        end,false,extra.disabledReason)
        side.tip=extra.tip or extra.title
        if mark then gallery.disclosure(side,mark,part=="expand" and extra.expanded)
        else
            side.title:SetPoint("CENTER")
            side.title:SetWidth(w-2)
            side.title:SetJustifyH("CENTER")
        end
        place(side,body,x,y,w-1,h)
    end
    local function allowDrag(b)
        b:RegisterForDrag("LeftButton")
        b:SetScript("OnDragStart",function()
            local key=b.key
            if o.onDragStart(key) then
                b.dragging,b.dragged=key,true
            end
        end)
        local function stop()
            local key=b.dragging
            b.dragging=nil
            if key then o.onDragStop(key) end
        end
        b:SetScript("OnDragStop",stop)
        b:HookScript("OnHide",stop)
    end
    local function paint()
        release()
        local w=body:GetWidth()
        local offset=scroll:GetVerticalScroll()
        local start=math.floor(offset/height)
        if compact then
            start=0
            while tops[start+2] and tops[start+2]<=offset do start=start+1 end
        end
        local count=math.min(#view.filtered-start,math.ceil(scroll:GetHeight()/height)+1)
        for i=1,count do
            local index=start+i
            local item=view.filtered[index]
            local b=view.rows[i] or collectionRow(body)
            if not view.rows[i] and o.onDragStart then allowDrag(b) end
            view.rows[i]=b
            b.key=item.id
            gallery.scopeClick(b,item.id)
            if GameTooltip:IsOwned(b) then GameTooltip:Hide() end
            b:Bind(item.title,function(keyboard)
                if not b:IsVisible() or (b.dragged and not keyboard) then return end
                view.selected=item.id
                view.current=item
                paint()
                if o.select then o.select(item.id) end
            end,item.id==view.selected,item.disabledReason)
            local top=compact and tops[index] or (index-1)*height
            local rh=compact and tops[index+1]-top or height-2
            b.top,b.bottom=top,top+rh
            local left,right,inset=gutters(item,w)
            local main=w-left-right-inset
            place(b,body,left+inset,top,main,rh)
            gallery.separator(b,item.separator)
            bindSide(b,"expand",item,inset,top,left,rh)
            bindSide(b,"secondary",item,w-right+1,top,right,rh)
            b.tip=item.tip or item.title..(item.detail and ("\n"..item.detail) or "")
            local tw=main-(compact and 16 or 20)
            if item.trailing then
                b.info:SetText(item.trailing)
                b.info:ClearAllPoints()
                b.info:SetPoint("RIGHT",-8,0)
                b.info:SetWidth(w*.3)
                b.info:SetJustifyH("RIGHT")
                b.info:Show()
                tw=tw-w*.3
            end
            if compact then
                b.title:SetFontObject(skin.face(b.title,"tracker","GameFontHighlightSmall"))
                b.title:SetPoint("LEFT",8,0)
                b.title:SetMaxLines(0)
                b.title:SetText(item.title..(item.detail and ("\n"..item.detail) or ""))
                b.title:SetWidth(tw)
            else
                b.title:SetPoint("TOPLEFT",10,-6)
                b.title:SetWidth(tw)
                b.title:SetMaxLines(item.detail and 1 or 2)
                if not b.detail then b.detail=label(b,"GameFontHighlightSmall","",10,24,100,"tracker") end
                b.detail:SetWidth(tw)
                b.detail:SetMaxLines(1)
                b.detail:SetText(item.detail or "")
            end
        end
        for i=math.max(count,0)+1,#view.rows do
            local b=view.rows[i]
            b.key=nil
            hide(b)
            hide(b.expand)
            hide(b.secondary)
        end
        if view.action then
            view.action:Update(false,not view.current or view.current.disabledReason)
        end
    end
    scroll:HookScript("OnVerticalScroll",paint)
    local function measureRows(matches,w)
        if not compact then return math.max(1,#matches)*height end
        tops={0}
        for i,item in ipairs(matches) do
            local left,right,inset=gutters(item,w)
            measure:SetWidth(w-16-left-right-inset-(item.trailing and w*.3 or 0))
            measure:SetText(item.title..(item.detail and ("\n"..item.detail) or ""))
            tops[i+1]=tops[i]+math.max(height,measure:GetStringHeight()+2)
        end
        return math.max(height,tops[#matches+1])
    end
    local function filter(offset)
        local matches={}
        view.current=nil
        for _,item in ipairs(view.items or {}) do
            local match
            if o.match then match=o.match(item,view.query)
            else match=(item.title.." "..(item.detail or "")):lower():find(view.query:lower(),1,true) end
            if match then
                matches[#matches+1]=item
                if item.id==view.selected then view.current=item end
            end
        end
        view.filtered=matches
        empty:SetShown(#matches==0)
        empty:SetText(o.empty or "No matches")
        if not cap then return end
        local w=f:GetWidth()
        local top,bottom=view.search and 32 or 0,view.action and 34 or 0
        local width=o.fit and w or w-28
        local extent=measureRows(matches,width)
        local h=cap
        if o.fit then
            if extent+top+bottom>cap then
                width=w-28
                extent=measureRows(matches,width)
            else h=extent+top+bottom end
            overflow=extent>h-top-bottom
            scroll:EnableMouseWheel(overflow or scroll.page~=nil)
        end
        f:SetHeight(h)
        if view.action then
            local bw=gallery.commandWidth(view.action.title,w)
            view.action.title:SetWordWrap(false)
            place(view.action,f,w-bw,h-30,bw,30)
        end
        place(scroll,f,0,top,width,h-top-bottom)
        body:SetSize(width,extent)
        empty:SetWidth(width-16)
        setOffset(scroll,offset,extent)
        paint()
    end
    if o.run then
        view.action=action(f,o.actionTitle or "Open",function()
            local item=view.current
            if item and not item.disabledReason then o.run(item.id) end
        end)
        gallery.fixedCaption(view.action)
    end
    if o.search~=false then
        view.search=inputBox(f)
        local function commit()
            view.query=view.search:GetText()
            filter(0)
            if o.onQuery then o.onQuery(view.query,view.current and view.current.id) end
        end
        local change=commit
        if (o.searchDelay or 0)>0 then
            change=gallery.delay(view,view.search,o,commit,function() view.search:SetText(view.query) end)
            view.search:SetScript("OnEnterPressed",view.FlushSearch)
        end
        -- The game sends this event one frame after SetText. Text that already is the query needs no search.
        view.search:SetScript("OnTextChanged",function(self)
            if self:GetText()~=view.query then change()
            elseif view.CancelSearch then view.CancelSearch() end
        end)
        view.search:SetScript("OnEscapePressed",function(box)
            if view.CancelSearch then view.CancelSearch() end
            box:SetText("")
            if view.FlushSearch then view.FlushSearch() end
            box:ClearFocus()
        end)
    end
    function view.FocusSearch()
        if not view.search or not canFocus(view.search) then return nil,"focus" end
        blur()
        view.search:SetFocus()
        return true
    end
    function view.Reset()
        if view.CancelSearch then view.CancelSearch() end
        view.query,view.selected="",nil
        if view.search then
            view.search:SetText("")
            view.search:ClearFocus()
        end
        filter(0)
    end
    -- A failed rebind must not leave the previous owner's actions live.
    local function reject(why)
        if view.CancelSearch then view.CancelSearch() end
        if view.search then
            view.search:SetText(view.query)
            view.search:ClearFocus()
        end
        view.items,view.filtered,view.current={},{},nil
        paint()
        return nil,why
    end
    function view.Refresh(w,h,fromTop)
        local items=o.items()
        if type(items)~="table" or (#items>0 and not entriesValid(items)) then return reject("items") end
        for _,item in ipairs(items) do
            if item.indent~=nil and not atLeast(item.indent,0) then return reject("indent") end
            if item.separator~=nil and type(item.separator)~="boolean" then return reject("separator") end
            local s=item.secondary
            if s and (type(s)~="table" or not validText(s.title)
                or s.icon~=nil and s.icon~="more" and s.icon~="chevron") then
                return reject("secondary")
            end
            local a=item.expand
            if o.expand and a~=nil and (type(a)~="table" or not validText(a.title)
                or type(a.expanded)~="boolean" or (a.disabledReason~=nil and not validText(a.disabledReason))) then
                return reject("expand")
            end
        end
        w,h=w or f:GetWidth(),h or (o.fit and cap) or f:GetHeight()
        local minimum=height+(view.search and 32 or 0)+(view.action and 34 or 0)
        if not atLeast(w,compact and 130 or 160) or not atLeast(h,compact and minimum or 120) then return reject("size") end
        view.items,cap=items,h
        if o.selected then view.selected=o.selected() end
        f:SetWidth(w)
        if view.search then place(view.search,f,6,0,w-12,26) end
        filter(fromTop and 0 or scroll:GetVerticalScroll())
        return true,f:GetHeight()
    end
    return view
end

function gallery.validDrop(drop)
    return type(drop)=="table" and type(drop.eligible)=="function" and type(drop.accept)=="function"
        and (drop.cursor==nil or type(drop.cursor)=="function")
        and (drop.label==nil or validText(drop.label))
end

-- Read the actual cursor again at activation. Hosts own all item and cursor mutations.
function gallery.drop(view,frame,o,target)
    local drop=o.itemDrop
    local function read()
        local kind,id,link=(drop.cursor or GetCursorInfo)()
        if kind~="item" or not whole(id) or id<1 or not frame:IsVisible() or disabled(o) then
            return nil,kind
        end
        local key=target and target()
        if key==false or not drop.eligible(id,link,key) then return nil,kind end
        return id,kind,link,key
    end
    local showing
    local function clear()
        if not showing then return end
        showing=nil
        ring(frame,false)
        if GameTooltip:IsOwned(frame) then GameTooltip:Hide() end
    end
    frame:HookScript("OnEnter",function()
        if not read() then return end
        showing=true
        ring(frame,true)
        GameTooltip:SetOwner(frame,"ANCHOR_RIGHT")
        GameTooltip:SetText(drop.label or "Drop item here")
        GameTooltip:Show()
    end)
    frame:HookScript("OnLeave",clear)
    frame:HookScript("OnHide",clear)
    function view.AcceptDrop()
        local id,kind,link,key=read()
        clear()
        if not id then return false,kind end
        if drop.accept(id,link,key)==false then return false,kind end
        if view.Discard then view.Discard() end
        return true,kind
    end
    frame:SetScript("OnReceiveDrag",view.AcceptDrop)
    return clear
end

function gallery.validDecoration(o)
    return type(o)=="table" and rgb(o.color) and level(o.opacity)
        and (not o.blend or o.blend=="ADD" or o.blend=="BLEND" or o.blend=="MOD")
        and (not o.badge or validText(o.badge))
end

function lib.NewItemCue(parent,o)
    if not parent or type(o)~="table" then return nil,"cue" end
    if o.itemDrop~=nil and not gallery.validDrop(o.itemDrop) then return nil,"itemDrop" end
    local f=action(parent,"",nil,true)
    local icon=f:CreateTexture(nil,"ARTWORK")
    place(icon,f,6,5,34,34)
    local badge=label(f,"GameFontNormalSmall","",48,24,100,"item")
    local view={frame=f,badge=badge,menu=lib.NewActionMenu(f)}
    local item,shift,mark
    local function decorate()
        if item and item.overlay then mark.Update(item.overlay)
        elseif mark then mark.Clear() end
    end
    local function tooltip()
        shift=IsShiftKeyDown()
        GameTooltip:SetOwner(f,"ANCHOR_RIGHT")
        GameTooltip:SetText(item.title)
        local r,g,b=skin.tone(f,nil,"item.tooltip.badge",1,.8,.35)
        GameTooltip:AddLine(item.badge,r,g,b,true)
        for _,line in ipairs(item.lines or {}) do
            if not line.shift or shift then
                local lr,lg,lb=skin.tone(f,nil,"item.tooltip.label",1,.85,.55)
                GameTooltip:AddDoubleLine(line.label,line.value,lr,lg,lb,skin.tone(f,nil,"item.tooltip.value",1,1,1))
            end
        end
        r,g,b=skin.tone(f,nil,"item.tooltip.hint",.8,.8,.8)
        if not shift and item.hint then GameTooltip:AddLine(item.hint,r,g,b,true) end
        GameTooltip:Show()
    end
    local function leave()
        f:SetScript("OnUpdate",nil)
        if GameTooltip:IsOwned(f) then GameTooltip:Hide() end
    end
    f:SetScript("OnEnter",function()
        if not item then return end
        tooltip()
        f:SetScript("OnUpdate",function()
            if GameTooltip:IsOwned(f) and shift~=IsShiftKeyDown() then tooltip() end
        end)
    end)
    f:SetScript("OnLeave",leave)
    f:SetScript("OnHide",leave)
    local clearDrop
    if o.itemDrop then
        clearDrop=gallery.drop(view,f,o,function()
            return item and not item.disabledReason and item.id or false
        end)
    end
    f:RegisterForClicks("LeftButtonUp","RightButtonUp")
    f:SetScript("OnClick",function(_,button)
        if not item or item.disabledReason or not f:IsVisible() then return end
        if button=="LeftButton" and view.AcceptDrop then
            local _,cursor=view.AcceptDrop()
            if cursor then return end
        end
        local id=item.id
        if button=="RightButton" and item.actions and o.run then
            leave()
            view.menu.Open(f,item.actions,function(key) o.run(id,key) end)
        elseif button=="LeftButton" and o.select then o.select(id) end
    end)
    function view.Bind(data,w)
        if not entriesValid({data},"badge") or (data.actions and not entriesValid(data.actions)) then
            return nil,"item"
        end
        if data.overlay~=nil then
            if not (validText(data.icon) or atLeast(data.icon,1)) or not gallery.validDecoration(data.overlay) then
                return nil,"decoration"
            end
            if not mark then
                local overlay,why=lib.NewIconOverlay(icon,{parent=f,tintLayer="ARTWORK"})
                if not overlay then return nil,why end
                mark=overlay
                f:HookScript("OnShow",decorate)
            end
        end
        leave()
        if clearDrop then clearDrop() end
        view.menu.Close()
        item=data
        icon:SetTexture(item.icon)
        decorate()
        badge:SetText(item.badge)
        badge:SetTextColor(unpack(item.accent or {skin.tone(badge,"heading","text.accent",unpack(gold))}))
        badge:SetWidth(w-54)
        f.title:SetText(item.title)
        place(f.title,f,48,4,w-54,18)
        f:SetSize(w,math.max(44,badge:GetStringHeight()+30))
        return f:GetHeight()
    end
    return view
end

local function form(parent,o)
    local f=CreateFrame("Frame",nil,parent)
    local view={frame=f,rows={}}
    local order,bindings={},{}
    local function add(key,title,kind,options)
        local row=options or {}
        row.title,row.kind,row.strings=collectionText(o,key,title),kind,o.strings
        row.scope=o.scope
        row.get=row.get or function() return o.get(key) end
        local set=row.set or function(v) return o.set(key,v) end
        row.set=function(v)
            local ok,why=set(v)
            if ok~=false then view.Refresh() end
            return ok,why
        end
        if row.exact then
            row.reflow=function()
                view.Refresh()
                if o.reflow then o.reflow() end
            end
        end
        bindings[key]=row
        if not row.visible then view.rows[key]=assert(lib.NewFieldRow(f,row)) end
        order[#order+1]=key
    end
    local function layout(w,y)
        for _,key in ipairs(order) do
            local row,options=view.rows[key],bindings[key]
            if options.visible and not options.visible() then
                if row then row.frame:Hide() end
            else
                if not row then
                    row=assert(lib.NewFieldRow(f,options))
                    view.rows[key]=row
                end
                row.frame:Show()
                row.Refresh()
                row.frame:SetPoint("TOPLEFT",0,-y)
                y=y+row.Layout(w)+3
            end
        end
        return y
    end
    return view,add,layout
end

-- A faint grid stays outside the sample's opacity and scale. Reuse strips across resizes.
function gallery.tinted(parent,style,r,g,b,a)
    skin.tint=true
    local f,surface=lib.NewPanel(parent,{r,g,b},style)
    -- Only a style gives this fill an opacity.
    if a then surface.fill:SetColorTexture(r,g,b,a) end
    return f,surface
end
function gallery.previewFrame(parent,title)
    if not title then return parent end
    local frame,surface=gallery.tinted(parent,nil,skin.tone(parent,"surface","settings.group.fill",.063,.071,.086))
    local function edges() surface.SetEdgeColor(skin.tone(frame,"edge","settings.group.edge",.18,.20,.24)) end
    skin.redo[frame]=edges
    edges()
    frame:SetPoint("TOPLEFT")
    local caption=label(frame,"GameFontHighlightSmall",title,16,10,100,"form")
    caption:SetTextColor(skin.tone(caption,"muted","settings.group.caption",.68,.72,.78))
    local body=CreateFrame("Frame",nil,frame)
    local strips={}
    local function layout(width,height)
        local pad=width<520 and 12 or 16
        pad=math.max(0,math.min(pad,(width-120)/2))
        local inner=width-pad*2
        if not height then
            caption:SetPoint("TOPLEFT",pad,-10)
            caption:SetWidth(inner)
            body:SetWidth(inner)
            return inner
        end
        local y=18+caption:GetStringHeight()
        local extent=math.max(72,height+y+12)
        place(body,frame,pad,y,inner,height)
        frame:SetSize(width,extent)
        local n=0
        for axis=1,2 do
            local length=axis==1 and width or extent
            for x=9,math.min(length-8,2048),16 do
                n=n+1
                local t=strips[n]
                if not t then
                    t=frame:CreateTexture(nil,"BACKGROUND",nil,1)
                    t:SetColorTexture(skin.tone(t,"row","settings.group.shade",.32,.36,.44,.05))
                    strips[n]=t
                end
                if axis==1 then place(t,frame,x,1,8,extent-2)
                else place(t,frame,1,x,width-2,8) end
                t:Show()
            end
        end
        for i=n+1,#strips do strips[i]:Hide() end
        return extent
    end
    return body,layout
end

-- The rows of a form in one frame with a faint edge.
function gallery.boxed(parent,items,reflow)
    local f,surface=gallery.tinted(parent,nil,skin.tone(parent,"surface","settings.group.fill",.063,.071,.086))
    local function edges() surface.SetEdgeColor(skin.tone(f,"edge","settings.group.edge",.18,.20,.24)) end
    skin.redo[f]=edges
    edges()
    local form=assert(lib.NewForm(f,items,reflow))
    form.frame:SetPoint("TOPLEFT",12,-12)
    return {frame=f,Refresh=function(width)
        local height=form.Refresh(math.max(120,width-24))+24
        f:SetSize(width,height)
        return height
    end}
end

function lib.NewAppearanceEditor(parent,o)
    if not widgetHost(parent,o) or (o.previewTitle~=nil and not validText(o.previewTitle))
        or (o.fields~=nil and type(o.fields)~="table")
        or (o.preview~=nil and type(o.preview)~="function") then return nil,"appearance" end
    local fields=o.fields or {}
    local move,why
    if o.move~=false then
        move,why=lib.NewMove(o.move)
        if not move then return nil,why end
    end
    if (fields.color~=false and o.pick~=true and type(o.pick)~="function")
        or (o.resetPosition~=false and type(o.resetPosition)~="function") then return nil,"appearance" end
    local entries={{"color","Background color","color"},{"background","Background","range"},
        {"text","Text","range"},{"icon","Icon","range"},{"scale","Scale","range"},{"locked","Lock position","check"}}
    -- Validate every descriptor before calling a host getter.
    for _,entry in ipairs(entries) do
        local key,kind=entry[1],entry[3]
        local cfg=fields[key]
        if cfg~=false and (key~="locked" or move or cfg~=nil) then
            if cfg==nil then cfg={} end
            if type(cfg)~="table" then return nil,key end
            for _,name in ipairs({"min","max","step"}) do
                if cfg[name]~=nil and type(cfg[name])~="number" then return nil,key end
            end
            for _,name in ipairs({"visible","disabled","get","set","validate"}) do
                if cfg[name]~=nil and type(cfg[name])~="function" then return nil,key end
            end
            local row={visible=cfg.visible,disabled=cfg.disabled,get=cfg.get,set=cfg.set,validate=cfg.validate}
            if kind=="range" then
                row.min=cfg.min or (key=="scale" and 75 or 0)
                row.max=cfg.max or (key=="scale" and 125 or 100)
                row.exact=cfg.exact
                row.step=cfg.step or 1
                row.unit=cfg.unit or "%"
                if type(row.min)~="number" or type(row.max)~="number" or not (row.min<row.max)
                    or row.min==-math.huge or row.max==math.huge or not atLeast(row.step,.000001)
                    or type(row.unit)~="string" then return nil,key end
            elseif key=="color" then row.pick,row.previewColor=o.pick,o.previewColor
            elseif move then row.get=row.get or o.move.locked end
            entry[4]=row
        end
    end
    local view,add,layout=form(parent,o)
    local f=view.frame
    local sample,stage=gallery.previewFrame(f,o.preview and o.previewTitle)
    local session,owner,width
    local function locked() return move and (o.move.locked()~=false or not o.move.owner()) end
    for _,entry in ipairs(entries) do if entry[4] then add(unpack(entry)) end end
    local function finish(confirm)
        if not session then return end
        local token=session
        session=nil
        local ok,reason
        if confirm then ok,reason=move.Done(token) else ok,reason=move.Cancel(token) end
        if not ok and o.onError then o.onError(reason) end
        view.Refresh()
    end
    if move then
        view.move=action(f,collectionText(o,"move","Move preview"),function()
            if not session and not locked() then
                owner=o.move.owner()
                local reason
                session,reason=move.Begin()
                if not session and o.onError then o.onError(reason) end
                if session and not f:IsVisible() then finish(false) end
                view.Refresh()
            end
        end)
        view.done=action(f,collectionText(o,"done","Done"),function() finish(true) end)
        view.cancel=action(f,collectionText(o,"cancel","Cancel"),function() finish(false) end)
    end
    if o.resetPosition then
        view.reset=action(f,collectionText(o,"resetPosition","Reset position"),function()
            if not session and not locked() then o.resetPosition(); view.Refresh() end
        end)
    end
    f:SetScript("OnHide",function() finish(false) end)
    function view.Refresh(w)
        width=w or width or 320
        if session and (locked() or owner~=o.move.owner()) then finish(false); return f:GetHeight() end
        local y=0
        if o.preview then
            local h=o.preview(sample,stage and stage(width) or width)
            y=stage and stage(width,h)+10 or h+6
        end
        y=layout(width,y)
        local buttons={}
        local function button(b,editing)
            if not b then return end
            b:SetShown(editing==(session~=nil))
            b:Update(false,not editing and locked())
            if b:IsShown() then buttons[#buttons+1]=b end
        end
        button(view.reset,false)
        button(view.move,false)
        button(view.cancel,true)
        button(view.done,true)
        if #buttons>0 then y=gallery.commands(f,buttons,width,y)+2 end
        f:SetSize(width,y)
        return y
    end
    return view
end

-- The same settings for one of the addon's own surfaces, such as a tracker or a status window.
function lib.NewLookSettings(parent,reflow,options)
    if type(parent)~="table" or not parent.CreateTexture then return nil,"parent" end
    if reflow~=nil and type(reflow)~="function" then return nil,"reflow" end
    local o=options
    if type(o)~="table" then return nil,"options" end
    for _,name in ipairs({"get","set"}) do if type(o[name])~="function" then return nil,name end end
    for name,kind in pairs({fields="table",minimum="table",strings="table",scope="function",disabled="function",
        sample="function",move="function",resetPosition="function",defaults="function"}) do
        if o[name]~=nil and type(o[name])~=kind then return nil,name end
    end
    local names,low={},{}
    for _,name in ipairs(o.fields or {"scale","color","opacity","textOpacity","iconOpacity"}) do names[name]=true end
    for name,value in pairs(o.minimum or {}) do
        if type(value)~="number" or not (value>=0 and value<=.95) then return nil,"minimum" end
        low[name]=math.floor(value*100+.5)
    end
    local tr=gallery.reader(o.strings)
    local function why() return o.disabled and o.disabled() or nil end
    local function fixed()
        return why() or o.get("locked")==true and tr("The position is locked.") or nil
    end
    local items=gallery.lookItems({tr=tr,read=o.get,write=o.set,low=low,with={scope=o.scope,disabled=why}},names)
    local actions={}
    local function add(title,run,disabled)
        if run then actions[#actions+1]={title=tr(title),run=run,disabled=disabled} end
    end
    add("Move",o.move,function() return fixed() or InCombatLockdown() and tr("You cannot move this in combat.") or nil end)
    add("Reset position",o.resetPosition,fixed)
    add("Default look",o.defaults,why)
    if #actions>0 then items[#items+1]={scope=o.scope,actions=actions} end
    if #items==0 then return nil,"fields" end
    local list={{create=function(f,changed) return gallery.boxed(f,items,changed) end}}
    if o.sample then table.insert(list,1,{scope=o.scope,actions={{title=tr("Show sample"),run=o.sample,disabled=why}}}) end
    return lib.NewForm(parent,list,reflow)
end

function lib.NewNotificationPreview(parent,o)
    if not widgetHost(parent,o) or not entriesValid(o.samples)
        or (o.showAudio~=nil and type(o.showAudio)~="boolean")
        or (o.previewWidth~=nil and not atLeast(o.previewWidth,120))
        or (o.previewTitle~=nil and not validText(o.previewTitle))
        or (o.reflow~=nil and type(o.reflow)~="function")
        or (type(o.sounds)~="function" and (type(o.sounds)~="table" or (#o.sounds>0 and not entriesValid(o.sounds))))
        or (o.channels and not entriesValid(o.channels))
        or (o.appearance~=nil and type(o.appearance)~="function")
        or type(o.play)~="function" or type(o.preview)~="function" then return nil,"notifications" end
    for _,sample in ipairs(o.samples) do if not toastItem(sample) then return nil,"notifications" end end
    if o.actions~=nil and type(o.actions)~="table" then return nil,"actions" end
    for _,a in ipairs(o.actions or {}) do
        if type(a)~="table" or not validText(a.title) or type(a.run)~="function" then return nil,"actions" end
    end
    local view,add,layout=form(parent,o)
    local f=view.frame
    local sample,width=o.samples[1]
    local function muted()
        if not o.get("enabled") then return collectionText(o,"muted","Enable sound to choose a cue.") end
    end
    local sampleRow={choices=o.samples,get=function() return sample.id end,
        set=function(id) for _,s in ipairs(o.samples) do if s.id==id then sample=s end end end}
    add("sample","Example","choice",sampleRow)
    sampleRow.visible=function()return #o.samples>1 end
    if o.showAudio~=false then
        add("enabled","Play a sound","check")
        view.audio=assert(lib.NewSoundPicker(f,{sounds=o.sounds,channels=o.channels,channel=o.channel,
            muted=o.muted,play=o.play,get=o.get,set=o.set,scope=o.scope,strings=o.strings,disabled=muted,
            reflow=function()
                view.Refresh()
                if o.reflow then o.reflow() end
            end}))
        view.play,view.rows.sound=view.audio.play,view.audio.sound
    end
    view.preview=action(f,collectionText(o,"preview","Preview toast"),function() o.preview(sample) end)
    view.actions={view.preview}
    for _,a in ipairs(o.actions or {}) do
        local b=action(f,a.title,function()
            if not gallery.covered(f) and not disabled(a) then a.run() end
        end)
        hint(b,function() return disabled(a) end)
        table.insert(view.actions,b)
    end
    local sampleParent,stage=gallery.previewFrame(f,o.previewTitle)
    view.stack=lib.NewToastStack(sampleParent,240,1)
    function view.Refresh(w)
        width=w or width or 320
        local style=o.appearance and o.appearance(sample) or {}
        if type(style)~="table" then return nil,"style" end
        if not atLeast(style.scale or 1,.001) then return nil,"style" end
        local room=stage and stage(width) or width
        if o.previewWidth then room=math.min(room,math.max(120,o.previewWidth*(style.scale or 1))) end
        if not view.stack.SetWidth(room) then return nil,"width" end
        local ok,why=view.stack.Render({sample},style.background or 1,style.text or 1,style.icon or 1,style)
        if not ok then return nil,why end
        local y=layout(width,stage and stage(width,view.stack.height)+10 or view.stack.height+6)
        if view.audio then
            local h=view.audio.Refresh(width)
            place(view.audio.frame,f,0,y,width,h)
            y=y+h+6
        end
        for i,b in ipairs(view.actions) do
            if o.scope then gallery.scopeClick(b,o.scope(),i,o) end
            if i>1 then b:Update(false,disabled(o.actions[i-1])) end
        end
        y=gallery.commands(f,view.actions,width,y,#view.actions>1)+2
        f:SetSize(width,y)
        return y
    end
    return view
end

-- Standalone controls. A host can drive several views from the same getter.
local function entryControl(parent,o)
    local kind=o.kind
    local stepper=kind=="stepper"
    local search=kind=="search"
    if search and o.searchDelay~=nil and not atLeast(o.searchDelay,0) then return nil,"searchDelay" end
    if search and o.itemDrop~=nil and not gallery.validDrop(o.itemDrop) then return nil,"itemDrop" end
    local args={}
    for k,v in pairs(o) do args[k]=v end
    args.reset=nil
    args.kind=stepper and "number" or search and "text" or kind
    if stepper and not atLeast(o.step or 1,.000001) then return nil,"step" end
    local v,why=field(parent,args,true)
    if not v then return nil,why end
    local box=v.inputs.value
    local width
    local layout,refresh=v.Layout,v.Refresh
    local submit=v.Submit
    v.Submit=nil
    if stepper or search then
        v.plus=action(v.frame,search and "×" or "+",function()
            if v.CancelSearch then v.CancelSearch() end
            if search then submit("") else submit(o.get()+(o.step or 1)) end
        end)
        if stepper then v.minus=action(v.frame,"−",function() submit(o.get()-(o.step or 1)) end) end
        for _,b in ipairs({v.plus,v.minus}) do
            b.title:ClearAllPoints()
            b.title:SetPoint("CENTER")
        end
        gallery.symbol(v.plus,search and "close" or "plus")
        if v.minus then gallery.symbol(v.minus,"minus") end
        if search then
            local changed=box:GetScript("OnTextChanged")
            local change=v.Commit
            if (o.searchDelay or 0)>0 and o.live~=false then
                change=gallery.delay(v,box,o,v.Commit,function()refresh(true)end)
            end
            box:SetScript("OnTextChanged",function(self,user)
                changed(self,user)
                if user and o.live~=false then change() end
            end)
        end
    end
    local function tip() return disabled(o) or o.tip end
    for _,b in pairs(v.inputs) do hint(b,tip) end
    if v.slider or v.control then hint(v.slider or v.control,tip) end
    local clearDrop,scope
    if search and o.itemDrop then
        clearDrop=gallery.drop(v,box,o,function()
            if (o.scope and o.scope()~=scope) or (o.visible and not o.visible()) then return false end
        end)
        box:HookScript("OnMouseDown",function(_,button)
            if button=="LeftButton" then v.AcceptDrop() end
        end)
        local enter=box:GetScript("OnEnterPressed")
        box:SetScript("OnEnterPressed",function(self)
            local _,cursor=v.AcceptDrop()
            if not cursor then enter(self) end
        end)
    end
    function v.Layout(w)
        width=w
        local h=layout(w)
        if v.plus then
            local left=stepper and 36 or 6
            place(box,box:GetParent(),left,2,w-left-32-(o.unit and unitSlot or 0),26)
            place(v.plus,v.frame,w-28,1,28,28)
            if v.minus then
                place(v.minus,v.frame,0,1,28,28)
                v.minus:Update(false,disabled(o) or (o.min and o.get()-(o.step or 1)<o.min))
            end
            v.plus:Update(false,disabled(o) or (stepper and o.max and o.get()+(o.step or 1)>o.max))
            if v.unit then place(v.unit,v.frame,w-82,0,48,28) end
        end
        return h
    end
    function v.Refresh(w)
        if search and (v.CancelSearch or clearDrop) then
            local current=o.scope and o.scope()
            if v.CancelSearch and (w==true or scope~=current or disabled(o)) then v.CancelSearch() end
            scope=current
            if clearDrop then clearDrop() end
        end
        if type(w)=="boolean" then return refresh(w) end
        w=w or width or o.width or (kind=="money" and 228 or 160)
        local minimum=kind=="money" and 156 or stepper and 104 or search and 76
            or (v.slider and 96 or kind=="color" and (o.opacity and 88 or 36) or kind=="check" and o.look=="switch" and 40 or 28)
        if not atLeast(w,minimum+(o.unit and not v.slider and unitSlot or 0)) then return nil,"width" end
        local h=refresh(false)
        if w==width then return h end
        return v.Layout(w)
    end
    function v.Discard() v.Refresh(true) end
    return v
end

local function selectionControl(parent,o)
    local kind=o.kind
    local grouped=kind=="radio" or kind=="segments" or kind=="tabs"
    local menu=kind=="dropdown" or kind=="multi"
    local command=kind=="button" or kind=="icon" or kind=="row"
    if not (grouped or menu or command or kind=="toggle" or kind=="disclosure") then return nil,"kind" end
    local trigger=kind=="button" or menu
    local plain=kind=="button" and o.emphasis=="plain"
    local quiet=plain or ((kind=="button" or kind=="dropdown") and o.emphasis=="quiet")
    local tabs=kind=="tabs" and o.tabStyle=="underline"
    if o.tabStyle~=nil and not tabs then return nil,"tabStyle" end
    if o.accent~=nil and (kind~="button" or not rgb(o.accent)) then return nil,"accent" end
    if o.emphasis~=nil and not quiet and (not trigger or o.emphasis~="secondary") then return nil,"emphasis" end
    if o.align~=nil and (not trigger or (o.align~="left" and o.align~="right" and o.align~="center")) then
        return nil,"align"
    end
    if o.indicator~=nil and (not trigger or type(o.indicator)~="boolean") then return nil,"indicator" end
    if (grouped or menu) and not entriesValid(o.choices) then return nil,"choices" end
    if o.minWidth and not atLeast(o.minWidth,24) then return nil,"minWidth" end
    if command and type(o.run)~="function" then return nil,"run" end
    if not command and not widgetHost(parent,o) then return nil,"binding" end
    if kind=="icon" and not o.icon then return nil,"icon" end
    if o.outline~=nil and (kind~="icon" or type(o.outline)~="boolean") then return nil,"outline" end
    local bareIcon=quiet or tabs or (kind=="icon" and not o.outline)
    local f=CreateFrame("Frame",nil,parent)
    roots[f]=o.buttonStyle
    popupColors[f]=o.popupRgb
    local v={frame=f,buttons={}}
    local width,scope,focused,caption,buttonHeight,blocked
    if kind=="button" then
        function v.SetText(text)
            if not validText(text) then return nil,"title" end
            caption=text
            return v.Refresh()
        end
        function v.GetText() return caption or o.title end
        function v.Resize(w,h)
            if not atLeast(w,24) or not atLeast(h,16) then return nil,"size" end
            buttonHeight=h
            return v.Refresh(w)
        end
        function v.SetDisabled(reason)
            blocked=reason
            return v.Refresh()
        end
    end
    if menu then v.menu=lib.NewActionMenu(f) end
    if tabs then
        v.rule=f:CreateTexture(nil,"BACKGROUND")
        v.rule:SetColorTexture(skin.tone(v.rule,"edge","control.tabs.rule",.21,.25,.29,1))
    end
    local repaint=bindOpacity(v,function(background,text,icon,edge,reset)
        if menu then
            if reset then v.menu.SetOpacity() else v.menu.SetOpacity(background,text,icon,edge) end
        end
        if v.arrow then v.arrow:SetAlpha(text) end
        if v.rule then v.rule:SetAlpha(background) end
        for _,b in ipairs(v.buttons) do
            if b.run then
                rowOpacity(b,background,text,icon,edge)
                if b.accent then b.accent:SetAlpha(text) end
                if tabs then b.mark:SetAlpha(text) end
                local hasIcon=b.icon:IsShown() and icon>0
                local visible=(kind~="icon" and text>0 and validText(b.title:GetText())) or (command and hasIcon)
                b:SetShown(visible)
            end
        end
    end)
    local function activate(id,keyboard)
        local expected=scope
        if blocked or disabled(o) or (o.scope and (o.scope()~=expected or scope~=expected)) then return end
        if command then return o.run(o.id) end
        if id then
            local found
            for _,item in ipairs(o.choices) do
                if item.id==id and not gallery.value(item.disabledReason,id) then found=item end
            end
            if not found then return end
            if kind=="multi" then o.set(id,found.mark=="radio" or not o.get(id))
            elseif id~=o.get() then o.set(id) end
        elseif menu then
            if v.menu.frame:IsShown() then return v.menu.Close() end
            local entries={}
            for i,item in ipairs(o.choices) do
                entries[i]={id=item.id,title=item.title,section=item.section,
                    mark=kind=="multi" and item.mark=="radio" and "radio" or "check",
                    checked=kind=="multi" and o.get or o.get()==item.id,
                    disabledReason=function(id)return gallery.value(item.disabledReason,id)end}
            end
            local restore=keyboard and o.emphasis=="secondary" and v.Focus or nil
            return v.menu.Open(v.buttons[1],entries,activate,v.buttons[1]:GetWidth(),kind=="multi" and o.keepOpen,restore)
        else o.set(not o.get()) end
        v.Refresh()
    end
    -- Keyboard capture is explicit. A toolbar never intercepts gameplay on mount.
    function v.Blur()
        if not focused then return end
        dropFocus(v.buttons[focused],v.Blur)
        focused=nil
        f:EnableKeyboard(false)
    end
    function v.Focus(index)
        local count=grouped and #o.choices or 1
        index=index or 1
        if not whole(index) or index<1 or index>count or not canFocus(v.buttons[index]) then
            return nil,"focus"
        end
        local reason=blocked or disabled(o) or v.buttons[index].reason
        if reason then return nil,o.emphasis=="secondary" and validText(reason) and reason or "focus" end
        takeFocus(v.buttons[index],v.Blur)
        focused=index
        f:EnableKeyboard(true)
        f:SetPropagateKeyboardInput(true)
        return true
    end
    f:SetScript("OnHide",v.Blur)
    f:SetScript("OnKeyDown",function(_,key)
        if not focused or InCombatLockdown() then return end
        if not canFocus(v.buttons[focused]) then v.Blur(); return end
        if key=="TAB" and v.nextField then
            f:SetPropagateKeyboardInput(false)
            v.Blur()
            return v.nextField(IsShiftKeyDown() and -1 or 1)
        end
        local count=grouped and #o.choices or 1
        local delta=({LEFT=-1,RIGHT=1,UP=-1,DOWN=1})[key]
        if delta then v.Focus((focused-1+delta)%count+1) end
        local submit=key=="ENTER" or key=="SPACE"
        f:SetPropagateKeyboardInput(not delta and not submit and key~="ESCAPE")
        if submit then
            local b=v.buttons[focused]
            v.Blur()
            if b.run and not b.reason then b.run(true) end
        elseif key=="ESCAPE" then v.Blur() end
    end)
    f:EnableKeyboard(false)
    function v.Refresh(w)
        w=w or width or o.width or 160
        if not atLeast(w,24) then return nil,"width" end
        if kind=="icon" then w=math.min(w,o.width or 32) end
        width=w
        if (menu or grouped) and not entriesValid(o.choices) then return nil,"choices" end
        local previous=scope
        scope=o.scope and o.scope()
        if menu and (kind~="multi" or not o.keepOpen or previous~=scope or disabled(o)) then v.menu.Close() end
        local count=grouped and #o.choices or 1
        if focused and (focused>count or previous~=scope) then v.Blur() end
        local cols=math.max(1,math.min(count,math.floor((width+4)/(o.minWidth or 94))))
        local bw=(width+4)/cols-4
        if menu then bw=math.min(228,bw) end
        local h=quiet and menu and 22 or 28
        for i=1,count do
            local b=v.buttons[i]
            if not b then
                b=collectionRow(f,trigger or kind=="icon",bareIcon)
                if plain then
                    b.manualHover:SetAlpha(0)
                    b:GetPushedTexture():SetAlpha(0)
                end
                if o.accent then
                    local mark=b:CreateTexture(nil,"OVERLAY")
                    mark:SetPoint("BOTTOMLEFT",5,2)
                    mark:SetPoint("BOTTOMRIGHT",-5,2)
                    mark:SetHeight(2)
                    mark:SetColorTexture(o.accent[1],o.accent[2],o.accent[3],1)
                    b.accent=mark
                end
                if tabs then
                    b.mark:ClearAllPoints()
                    b.mark:SetPoint("BOTTOMLEFT",0,0)
                    b.mark:SetPoint("BOTTOMRIGHT",0,0)
                    b.mark:SetHeight(2)
                end
                if not bareIcon and not b.buttonStyle then b:SetPushedTexture(skin.media(b,"highlight","control.media.hover","Interface\\Buttons\\UI-Listbox-Highlight2")) end
                v.buttons[i]=b
            end
            if trigger and not quiet and b.emphasis~=o.emphasis then
                b.emphasis=o.emphasis
                paintCommand(b,b.buttonStyle,b.blocked)
            end
            local item=grouped and o.choices[i] or o
            local reason=blocked or disabled(o) or item.disabledReason or nil
            if reason and focused==i then v.Blur() end
            local text,on=caption or item.title or "",false
            if grouped then
                on=o.get()==item.id
                if kind=="radio" then text=(on and "(•) " or "( ) ")..text end
            elseif menu then
                local labels={}
                for _,c in ipairs(o.choices) do
                    if (kind=="multi" and o.get(c.id)) or (kind~="multi" and o.get()==c.id) then
                        labels[#labels+1]=c.title
                    end
                end
                text=o.format and o.format(labels) or (#labels>0 and table.concat(labels,", ") or text)
                if not b.indicator then
                    v.arrow=dropdownIndicator(b,o)
                end
                v.arrow:SetShown(o.indicator~=false and b.indicator==v.arrow)
                b.title:SetMaxLines(1)
                b.title:SetWordWrap(false)
            elseif command then on=o.selected and o.selected() or false
            else
                on=not not o.get()
                text=(kind=="toggle" and (on and "[x] " or "[ ] ") or (on and "− " or "+ "))..text
            end
            local key=grouped and item.id or nil
            b:Bind(text,function(keyboard) if b:IsVisible() then activate(key,keyboard) end end,on,reason)
            if (quiet and not plain) or (tabs and not on) then b.title:SetTextColor(skin.tone(b.title,"text","control.quiet.text",.65,.85,.95)) end
            if kind=="button" and o.indicator and not v.arrow then v.arrow=dropdownIndicator(b,o) end
            -- Resize supplies exact dimensions for table headers and toolbars.
            if kind=="button" and not buttonHeight then
                bw=gallery.commandWidth(b.title,bw,(item.icon and 48 or 28)+(o.indicator and 20 or 0))
                b.title:SetMaxLines(0)
            end
            if o.scope or grouped then gallery.scopeClick(b,scope,key) end
            b.tip=item.tip or text
            local x=(tabs or (quiet and o.align=="left")) and 0 or 8
            if item.icon then
                b.icon:SetTexture(item.icon)
                place(b.icon,b,kind=="icon" and (bw-20)/2 or 6,4,20,20)
                b.icon:Show()
                x=32
            end
            b.title:SetShown(kind~="icon")
            b.title:SetPoint("LEFT",x,0)
            if tabs then
                b.title:SetWidth(0)
                b.title:SetWordWrap(false)
                bw=math.min(width,math.max(24,math.ceil(b.title:GetStringWidth())+10))
                b.title:SetWordWrap(true)
                b.title:SetMaxLines(0)
            end
            b.title:SetWidth(math.max(1,bw-x-(tabs and 0 or v.arrow and o.indicator~=false and 26 or 6)))
            if kind=="button" and not item.icon then b.title:SetJustifyH("CENTER") end
            if buttonHeight then
                b.title:SetJustifyH("CENTER")
                b.title:SetMaxLines(1)
                h=buttonHeight
            elseif kind~="icon" then h=math.max(h,b.title:GetStringHeight()+(quiet and menu and 6 or 10)) end
            if trigger and o.align then b.title:SetJustifyH(o.align:upper()) end
            if tabs then b:SetWidth(bw) end
        end
        local x,y=0,0
        for i,b in ipairs(v.buttons) do
            if i>count then b.run=nil; b:Hide()
            elseif tabs then
                local size=b:GetWidth()
                if x>0 and x+size>width then x,y=0,y+h+6 end
                place(b,f,x,y,size,h)
                x=x+size+18
            else place(b,f,((i-1)%cols)*(bw+4),math.floor((i-1)/cols)*(h+4),bw,h) end
        end
        local height=tabs and y+h or math.ceil(count/cols)*(h+4)-4
        if tabs then place(v.rule,f,0,height-1,width,1) end
        f:SetSize(trigger and bw or width,height)
        repaint()
        return height
    end
    return v
end

function lib.NewControl(parent,o)
    if not parent or type(o)~="table" then return nil,"control" end
    if o.buttonStyle~=nil and not palettes[o.buttonStyle] then return nil,"buttonStyle" end
    if o.popupRgb~=nil and not rgb(o.popupRgb) then return nil,"popupRgb" end
    local fields={text=true,number=true,money=true,check=true,range=true,color=true,stepper=true,search=true}
    local build=fields[o.kind] and entryControl or selectionControl
    local v,why=build(parent,o)
    if not v then return nil,why end
    local height,err=v.Refresh(o.width)
    if not height then v.frame:Hide(); return nil,err end
    function v.Clear()
        if v.menu then v.menu.Close() end
        v.frame:Hide()
        v.frame:ClearAllPoints()
    end
    return v
end

function lib.NewScrollArea(parent)
    if not parent then return nil,"parent" end
    local scroll,body=viewport(parent)
    local v={frame=scroll,body=body}
    function v.Refresh(w,h,extent,offset)
        if not atLeast(w,48) or not atLeast(h,48) or not atLeast(extent,0)
            or (offset and not atLeast(offset,0)) then return nil,"size" end
        scroll:SetSize(w-28,h)
        body:SetSize(w-28,math.max(1,extent))
        setOffset(scroll,offset or scroll:GetVerticalScroll(),extent)
        return true
    end
    return v
end

function lib.NewScrollbar(parent,o)
    if not widgetHost(parent,o) then return nil,"binding" end
    local s=CreateFrame("Slider",nil,parent)
    s:SetOrientation("VERTICAL")
    s:SetThumbTexture(skin.media(s,"thumb","scrollbar.media.scroll-thumb","Interface\\Buttons\\UI-ScrollBar-Knob"))
    s:GetThumbTexture():SetSize(16,22)
    color(s,skin.tone(s,"control","scrollbar.track.fill",.1,.1,.1,1))
    local v={frame=s}
    local rendering,limit
    function v.Refresh(h,extent)
        if not atLeast(h,32) or not atLeast(extent,0) then return nil,"size" end
        limit=math.max(0,extent-h)
        rendering=true
        s:SetSize(16,h)
        s:SetMinMaxValues(0,math.max(limit,1))
        s:SetValue(math.min(limit,math.max(0,o.get())))
        s:SetEnabled(limit>0 and not disabled(o))
        rendering=false
        return true
    end
    s:SetScript("OnValueChanged",function(_,value)
        if not rendering and limit and limit>0 and not disabled(o) and value~=o.get() then o.set(value) end
    end)
    return v
end

local function chartRows(rows,series)
    if type(rows)~="table" or not entriesValid(series) then return false end
    local seen={}
    for _,r in ipairs(rows) do
        if type(r)~="table" or not (finite(r.id) or validText(r.id)) or seen[r.id]
            or type(r.values)~="table" or (r.time~=nil and not finite(r.time)) then return false end
        seen[r.id]=true
        for _,s in ipairs(series) do
            local value=r.values[s.id]
            if value~=nil and not finite(value) then return false end
        end
    end
    return true
end

local function joins(row,key)
    if type(row.joined)=="table" then return row.joined[key]~=false end
    return row.joined~=false
end

-- Sample one history, never summed series. Keep exact observations and propagate breaks.
function lib.SampleSeries(rows,key,limit)
    if not whole(limit) or limit<4 or not chartRows(rows,{{id=key,title="sample"}}) then return nil,"series" end
    local points,breaks={},0
    local timed=rows[1] and rows[1].time~=nil
    for i,r in ipairs(rows) do
        if timed~=(r.time~=nil) or (timed and i>1 and r.time<=rows[i-1].time) then return nil,"time" end
        local value=r.values[key]
        if value==nil or not joins(r,key) then breaks=breaks+1 end
        if value~=nil then points[#points+1]={row=r,time=r.time or i,breaks=breaks,value=value} end
    end
    local out,prev={}
    local function take(i)
        local p=points[i]
        if not p or p==prev then return end
        out[#out+1]={id=p.row.id,time=p.time,values={[key]=p.value},original=p.row,
            joined=prev~=nil and prev.breaks==p.breaks}
        prev=p
    end
    if #points<=limit then
        for i=1,#points do take(i) end
    else
        take(1)
        local buckets=math.floor((limit-2)/2)
        for b=1,buckets do
            local a=2+math.floor((b-1)*(#points-2)/buckets)
            local z=1+math.floor(b*(#points-2)/buckets)
            local lo,hi=a,a
            for j=a+1,z do
                if points[j].value<points[lo].value then lo=j end
                if points[j].value>points[hi].value then hi=j end
            end
            take(math.min(lo,hi)); take(math.max(lo,hi))
        end
        take(#points)
    end
    return out
end

-- Coordinates are measured from bottom left. nil is missing, zero is an observation.
function lib.ChartLayout(rows,series,w,h,zero,guides)
    if not atLeast(w,1) or not atLeast(h,1) or not chartRows(rows,series) then return nil,"chart" end
    local lo,hi,points=nil,nil,{}
    local timed=rows[1] and rows[1].time~=nil
    for i,r in ipairs(rows) do
        if timed~=(r.time~=nil) or (timed and i>1 and r.time<=rows[i-1].time) then return nil,"time" end
        for _,s in ipairs(series) do
            local n=r.values[s.id]
            if n~=nil then lo=math.min(lo or n,n); hi=math.max(hi or n,n) end
        end
    end
    local size=math.max(1,#rows)
    local step=w/size
    local layout={points=points,step=step,empty=lo==nil}
    if lo==nil then return layout end
    if guides then
        if type(guides)~="table" then return nil,"guides" end
        for _,key in ipairs({"reference","zone"}) do
            local n=guides[key]
            if n~=nil then
                if not finite(n) then return nil,key end
                lo=math.min(lo,n)
                hi=math.max(hi,n)
            end
        end
    end
    if zero then lo=math.min(0,lo); hi=math.max(0,hi) end
    if not finite(hi-lo) then return nil,"range" end
    local function y(n) return hi==lo and h/2 or (n-lo)/(hi-lo)*h end
    layout.low,layout.high=lo,hi
    if zero then layout.zero=y(0) end
    if guides and guides.reference then layout.reference=y(guides.reference) end
    if guides and guides.zone then layout.zone=y(guides.zone) end
    for i,r in ipairs(rows) do
        local x=(i-.5)*step
        if timed and size>1 then
            x=step/2+(r.time-rows[1].time)/(rows[size].time-rows[1].time)*(w-step)
            if not finite(x) then return nil,"time" end
        end
        local p={}
        points[i]=p
        layout[i]=x
        for _,s in ipairs(series) do
            local key=s.id
            if r.values[key]~=nil then
                p[key]={x=x,y=y(r.values[key]),joined=i>1 and points[i-1][key]~=nil and joins(r,key)}
            end
        end
    end
    return layout
end

local mint,violet={.42,.86,.75},{.74,.67,1}
function lib.NewChart(parent,o)
    if not parent or type(o)~="table" or not entriesValid(o.series) then return nil,"chart" end
    if o.selected~=nil and type(o.selected)~="function" then return nil,"selected" end
    if o.inspectGap~=nil and type(o.inspectGap)~="function" then return nil,"inspectGap" end
    local bars,spark=o.kind=="bars",o.kind=="spark"
    if not bars and not spark and o.kind~="line" then return nil,"kind" end
    local plain,accent=cream,gold
    local cream,gold
    local colors={}
    for _,s in ipairs(o.series) do
        if s.color and not rgb(s.color) then return nil,"color" end
    end
    local function tint()
        cream,gold={skin.tone(parent,"text","text.primary",unpack(plain))},
            {skin.tone(parent,"heading","text.accent",unpack(accent))}
        for i,s in ipairs(o.series) do
            colors[s.id]=s.color or i==1 and {skin.tone(parent,nil,"chart.series.first",unpack(mint))}
                or {skin.tone(parent,nil,"chart.series.second",unpack(violet))}
        end
    end
    tint()
    local f=CreateFrame("Frame",nil,parent)
    f:EnableMouse(false)
    local v={frame=f,marks={},lines={},hits={},labels={}}
    local nm,nl,nh,nt
    local function mark(x,y,w,h,c,a)
        nm=nm+1
        local m=v.marks[nm] or f:CreateTexture(nil,"ARTWORK")
        v.marks[nm]=m
        m:ClearAllPoints()
        m:SetPoint("BOTTOMLEFT",f,"BOTTOMLEFT",x,y)
        m:SetSize(w,h)
        m:SetColorTexture(c[1],c[2],c[3],a)
        m:Show()
    end
    local function segment(p,q,c,a)
        if not f.CreateLine then
            local count=math.ceil(math.max(q.x-p.x,math.abs(q.y-p.y))/2)
            for i=0,count-1 do
                mark(p.x+(q.x-p.x)*i/count-1,p.y+(q.y-p.y)*i/count-1,2,2,c,a)
            end
            return
        end
        nl=nl+1
        local line=v.lines[nl] or f:CreateLine(nil,"ARTWORK")
        v.lines[nl]=line
        line:SetThickness(spark and 1 or 2)
        line:SetColorTexture(c[1],c[2],c[3],a)
        line:SetStartPoint("BOTTOMLEFT",f,p.x,p.y)
        line:SetEndPoint("BOTTOMLEFT",f,q.x,q.y)
        line:Show()
    end
    local function caption(text,x,y,w,c,a)
        nt=nt+1
        local t=v.labels[nt] or label(f,"GameFontHighlightSmall","",0,0,80,"chart")
        v.labels[nt]=t
        t:SetText(text)
        t:SetJustifyH("CENTER")
        t:SetMaxLines(1)
        t:SetTextColor(c[1],c[2],c[3],a)
        place(t,f,x,y,w,16)
        t:Show()
    end
    local function hit(row,x,w,h,gap)
        nh=nh+1
        local b=v.hits[nh]
        if not b then
            b=CreateFrame("Button",nil,f)
            v.hits[nh]=b
            b:SetHighlightTexture(skin.media(b,"highlight","chart.media.hover","Interface\\QuestFrame\\UI-QuestTitleHighlight"))
            hint(b,function()
                if not b.row then return end
                local tip=o.tip
                if b.gap then tip=o.gapTip end
                if tip then return tip(b.row.id,b.row) end
            end)
            b:SetScript("OnClick",function()
                local row=b.row
                if not row or disabled(o) or row~=b.row or not b:IsVisible() then return end
                if b.gap then
                    if o.inspectGap then o.inspectGap(row.id,row) end
                elseif o.select then o.select(row.id,row) end
            end)
        end
        gallery.scopeClick(b,row.id,gap)
        b.row,b.gap=row,gap
        place(b,f,x,0,w,h)
        b:Show()
    end
    function v.Clear()
        for _,pool in ipairs({v.marks,v.lines,v.labels,v.hits}) do
            for _,region in ipairs(pool) do region:Hide() end
        end
        for _,b in ipairs(v.hits) do b.row=nil end
        nm,nl,nt,nh=0,0,0,0
    end
    function v.Render(rows,w,h,opacity,guides)
        local a=opacity==nil and 1 or opacity
        if not level(a) or not atLeast(w,6) or not atLeast(h,6) then v.Clear(); return nil,"size" end
        local active={}
        for _,s in ipairs(o.series) do
            if not o.visible or o.visible(s.id) then active[#active+1]=s end
        end
        local bottom=not spark and o.tick and h>=46 and 18 or 2
        local top=not spark and o.legend and h>=64 and 18 or 2
        local ph=h-bottom-top
        local inset=not spark and o.amount and w>=180 and 58 or 0
        if #active==0 then v.Clear(); f:SetSize(w,h); return true end
        local layout,why=lib.ChartLayout(rows,active,w-inset,ph,bars or o.zero,guides)
        if not layout then v.Clear(); return nil,why end
        v.Clear()
        f:SetSize(w,h)
        if a==0 then return true end
        if layout.empty then
            if validText(o.empty) and not spark then caption(o.empty,0,math.max(0,h/2-8),w,cream,a) end
            return true
        end
        if top>2 then
            local sw=w/#active
            for i,s in ipairs(active) do caption(s.title,(i-1)*sw,0,sw,colors[s.id],a) end
        end
        if inset>0 then
            caption(o.amount(layout.high),0,top,inset-4,cream,a)
            if layout.low~=layout.high then caption(o.amount(layout.low),0,h-bottom-16,inset-4,cream,a) end
            if layout.zero and layout.zero>22 and layout.zero<ph-22 then
                caption(o.amount(0),0,h-bottom-layout.zero-8,inset-4,cream,a)
            end
        end
        if layout.zone then
            local tint=rgb(guides.color) and guides.color or {skin.tone(f,nil,"chart.series.first",unpack(mint))}
            if layout.zone>0 then mark(inset,bottom,w-inset,layout.zone,tint,.16*a) end
            mark(inset,bottom+layout.zone,w-inset,1,tint,.55*a)
        end
        if layout.reference then mark(inset,bottom+layout.reference,w-inset,1,gold,.85*a) end
        if layout.zero and not spark then mark(inset,bottom+layout.zero,w-inset,1,cream,.5*a) end
        local lastTick=-math.huge
        local canHit=not spark and not o.passive and not disabled(o)
        local selected=not spark and o.selected and o.selected()
        for i,row in ipairs(rows) do
            local x=inset+layout[i]
            local left=i==1 and inset or (inset+layout[i-1]+x)/2
            local right=i==#rows and w or (inset+layout[i+1]+x)/2
            local gap=not next(layout.points[i])
            if gap and not spark then mark(left,bottom,right-left,ph,cream,.08*a) end
            if selected==row.id then mark(left,h-top,right-left,2,gold,a) end
            if bottom>2 then
                local tw=math.min(w,62)
                local tx=math.max(0,math.min(w-tw,x-tw/2))
                if tx>=lastTick+64 then
                    caption(o.tick(row.id,row),tx,h-17,tw,cream,a)
                    lastTick=tx
                end
            end
            for j,s in ipairs(active) do
                local p=layout.points[i][s.id]
                if p then
                    local c=colors[s.id]
                    if bars then
                        local bw=math.min(22,(right-left)*.8/#active)
                        if p.y~=layout.zero then
                            mark(left+(right-left-bw*#active)/2+(j-1)*bw,bottom+math.min(p.y,layout.zero),
                                bw*.9,math.abs(p.y-layout.zero),c,a)
                        end
                    else
                        local q={x=x,y=p.y+bottom}
                        if p.joined then
                            local prev=layout.points[i-1][s.id]
                            segment({x=inset+prev.x,y=prev.y+bottom},q,c,a)
                        end
                        local size=spark and 2 or 3
                        if not spark or not p.joined or i==#rows then
                            mark(math.max(0,math.min(w-size,x-size/2)),q.y-size/2,size,size,c,a)
                        end
                    end
                end
            end
            if canHit and ((gap and (o.gapTip or o.inspectGap)) or (not gap and (o.select or o.tip))) then
                hit(row,left,right-left,h,gap)
            end
        end
        return true
    end
    local render,clear,last=v.Render,v.Clear
    function v.Clear() last=nil;return clear() end
    function v.Render(...)
        last={n=select("#",...),...}
        return render(...)
    end
    skin.redo[f]=function()
        tint()
        if last and f:IsShown() then render(unpack(last,1,last.n)) end
    end
    return v
end

function lib.NewSummaryCard(parent,o)
    if not parent or type(o)~="table" or type(o.select)~="function" then return nil,"card" end
    local b=collectionRow(parent)
    local amount=label(b,"GameFontNormalLarge","",12,30,120,"summary")
    local v={frame=b}
    v.spark=lib.NewChart(b,{kind="spark",series={{id=o.id,title=o.title,color=o.color}}})
    if not v.spark then b:Hide(); return nil,"series" end
    local hidden
    local repaint=bindOpacity(v,function(background,text,icon,edge)
        rowOpacity(b,background,text,icon,edge)
        amount:SetAlpha(skin.see(amount,text))
        local identified=b.icon:IsShown() and b.icon:GetAlpha()>0 and validText(b.tip)
            and (validText(o.icon) or atLeast(o.icon,1))
        hidden=b.title:GetAlpha()==0 and not identified
        b:EnableMouse(not hidden)
        b:SetEnabled(not hidden and not b.reason)
        if hidden and GameTooltip:IsOwned(b) then GameTooltip:Hide() end
    end)
    function v.Render(w,text,detail,rows,opacity)
        if not atLeast(w,120) or not validText(text) then return nil,"summary" end
        local selected=o.selected and o.selected()==o.id
        b:Bind((selected and "[x] " or "")..o.title,function()
            if hidden or disabled(o) then return end
            if o.selected and o.selected()==o.id then o.select(nil) else o.select(o.id) end
        end,selected,disabled(o))
        b.tip=o.tip or (o.title.." · "..text)
        if o.icon then
            b.icon:SetTexture(o.icon)
            place(b.icon,b,10,7,20,20)
            b.icon:Show()
        end
        repaint()
        local x=o.icon and 36 or 12
        b.title:SetPoint("TOPLEFT",x,-9)
        b.title:SetWidth(w-x-8)
        local y=math.max(32,b.title:GetStringHeight()+14)
        local narrow=w<240
        amount:SetWidth(w-(narrow and 24 or 92))
        amount:SetText(text)
        amount:ClearAllPoints()
        amount:SetPoint("TOPLEFT",12,-y)
        local h=math.max(24,amount:GetStringHeight()+4)
        place(v.spark.frame,b,narrow and 12 or w-72,narrow and y+h or y,60,22)
        local ok,why=v.spark.Render(rows or {},60,22,opacity)
        if not ok then return nil,why end
        y=y+h+(narrow and 26 or 0)
        b.info:ClearAllPoints()
        b.info:SetPoint("TOPLEFT",12,-y)
        b.info:SetWidth(w-24)
        b.info:SetText(detail or "")
        b.info:Show()
        y=y+b.info:GetStringHeight()+10
        b:SetSize(w,y)
        return y
    end
    return v
end

-- The host supplies formatted cells and owns sort order. Only visible rows have buttons.
do
local function validRowID(id)
    return finite(id) or validText(id)
end

-- A binding lives until the next scroll, render or hide. Only allocate a timer
-- for visible keys. A queued callback must never touch a recycled button.
local function rowPool(v,body,o,draw,gap)
    gap=gap or 1
    local visible,pending,generation={},nil,0
    local acquire,blur=gallery.rowFocus(v.frame)
    function v.Focus(id)
        local b=visible[id]
        if not o.select or not b or not b.boundRow or b.boundRow.id~=id or b.unreadable then return nil,"focus" end
        return acquire(b)
    end
    v.Blur=blur
    local function bind(b,row,width,height)
        local hovered=GameTooltip:IsOwned(b)
        if hovered then GameTooltip:Hide() end
        local reason=row.disabledReason or disabled(o) or nil
        gallery.scopeClick(b,row.id)
        b:Bind("",function()
            if o.select and b.boundRow==row and not disabled(o) and not row.disabledReason
                and b.boundRow==row and not b.unreadable and b:IsVisible() then o.select(row.id,row) end
        end,o.selected and o.selected()==row.id or false,reason)
        if o.alternating then
            if b.mark:IsShown() then b.fill:SetColorTexture(skin.tone(b.fill,"selection","table.row.selected",.19,.15,.08,1))
            elseif b.odd then b.fill:SetColorTexture(skin.tone(b.fill,"row","table.row.alternate",.082,.098,.114,1))
            else b.fill:SetColorTexture(skin.tone(b.fill,"row","table.row.fill",.031,.039,.047,1)) end
            b.fill:SetAlpha(1)
        end
        b.tip=row.tip
        draw(b,row,width,height)
        if o.bind then o.bind(b,row,width,height) end
        if ((hovered and b:IsMouseOver()) or (o.navigation and focusState.target==b))
            and not b.unreadable and b:GetScript("OnEnter")==enterRow then showRowTip(b) end
    end
    local function show(i,row,y,width,height,index)
        local b=v.buttons[i]
        if not b then
            b=collectionRow(body)
            v.buttons[i]=b
        end
        place(b,body,0,y,width,height-gap)
        visible[row.id]=b
        b.boundRow=row
        if o.alternating then b.alternating,b.odd=true,index%2==1 end
        bind(b,row,width,height)
    end
    local function trim(count)
        for i=count+1,#v.buttons do
            local b=v.buttons[i]
            b.run,b.tip,b.boundRow=nil,nil,nil
            b:Hide()
        end
    end
    local function cancel()
        blur()
        pending=nil
        generation=generation+1
    end
    local function reset()
        cancel()
        for id in pairs(visible) do visible[id]=nil end
    end
    v.frame:HookScript("OnHide",cancel)
    function v.Invalidate(id)
        if not validRowID(id) then return nil,"id" end
        local b=visible[id]
        if not b or not b:IsVisible() then return false end
        if not pending then
            local batch,expected={},generation
            pending=batch
            C_Timer.After(0,function()
                if pending~=batch then return end
                pending=nil
                for key,button in pairs(batch) do
                    if generation~=expected then return end
                    if visible[key]==button and button:IsVisible() and button.boundRow.id==key then
                        bind(button,button.boundRow,button:GetWidth(),button:GetHeight()+gap)
                    end
                end
            end)
        end
        pending[id]=b
        return true
    end
    return reset,show,trim
end

function lib.NewDataTable(parent,o)
    if type(o)=="table" and o.alternating~=nil and type(o.alternating)~="boolean" then return nil,"alternating" end
    if not parent or type(o)~="table" or not entriesValid(o.columns) then return nil,"columns" end
    if o.rowSeparator~=nil and type(o.rowSeparator)~="boolean" then return nil,"rowSeparator" end
    local rh=o.rowHeight or 28
    if not atLeast(rh,18) then return nil,"height" end
    local weight,sortable=0,{}
    for _,col in ipairs(o.columns) do
        if not atLeast(col.weight or 1,.01) then return nil,"weight" end
        weight=weight+(col.weight or 1)
        if col.sortable then
            if type(o.sorted)~="function" or type(o.sort)~="function" then return nil,"sort" end
            sortable[col.id]=col
        end
    end
    local f=CreateFrame("Frame",nil,parent)
    local scroll,body=viewport(f)
    local empty=label(f,"GameFontHighlight","",8,40,140,"table")
    local v={frame=f,scroll=scroll,headers={},totals={},buttons={},headerControls={}}
    local rows,width,sortKey,direction,rendering={},0
    local function header(col,x,cw)
        local id=col.id
        local c=v.headerControls[id]
        if not c then
            c=assert(lib.NewControl(f,{kind="button",title=col.title,disabled=o.disabled,
                selected=function()return sortKey==id end,
                run=function()
                    local dir=col.numeric and "desc" or "asc"
                    if sortKey==id then dir=direction=="asc" and "desc" or "asc" end
                    o.sort(id,dir)
                end}))
            c.arrow=c.buttons[1]:CreateTexture(nil,"OVERLAY")
            c.arrow:SetTexture(skin.media(c.arrow,"icon","table.media.sort-arrow","Interface\\Buttons\\UI-SortArrow"))
            c.arrow:SetSize(10,9)
            c.arrow:SetPoint("RIGHT",-5,0)
            v.headerControls[id]=c
        end
        c.Resize(cw-2,rh-2)
        place(c.frame,f,x,0,cw-2,rh-2)
        c.arrow:SetShown(sortKey==id)
        if direction=="asc" then c.arrow:SetTexCoord(0,1,1,0) else c.arrow:SetTexCoord(0,1,0,1) end
        local title=c.buttons[1].title
        title:SetWidth(math.max(1,cw-(sortKey==id and 26 or 16)))
        return title
    end
    function v.FocusHeader(id)
        local c=v.headerControls[id]
        if not c then return nil,"header" end
        return c.Focus()
    end
    local function columns(host,cells,row,y,head)
        local x=0
        for j,col in ipairs(o.columns) do
            local cw=width*(col.weight or 1)/weight
            if head and col.sortable then
                cells[j]=header(col,x,cw)
            else
                local t=cells[j]
                if not t then
                    t=label(host,head and "GameFontNormalSmall" or (o.alternating and "GameFontHighlight" or "GameFontHighlightSmall"),"",0,0,40,"table")
                    if o.alternating and not head then t:SetTextColor(skin.tone(t,"text","text.primary",unpack(cream))) end
                    cells[j]=t
                    t:SetJustifyH(col.numeric and "RIGHT" or "LEFT")
                    t:SetMaxLines(1)
                end
                local value=head and col.title or row[col.id]
                t:SetText(value==nil and "" or tostring(value))
                place(t,host,x+5,y,math.max(1,cw-10),rh)
            end
            x=x+cw
        end
    end
    local reset,show,trim=rowPool(v,body,o,function(b,row)
        b.cells=b.cells or {}
        gallery.separator(b,o.rowSeparator)
        b.title:Hide()
        columns(b,b.cells,row,0)
    end)
    local function paint()
        if width==0 or rendering then return end
        reset()
        local offset=scroll:GetVerticalScroll()
        local start=math.floor(offset/rh)
        local last=math.min(#rows,math.ceil((offset+scroll:GetHeight())/rh))
        for i=start+1,last do show(i-start,rows[i],(i-1)*rh,width,rh,i) end
        trim(math.max(0,last-start))
    end
    scroll:HookScript("OnVerticalScroll",paint)
    function v.Render(data,w,h,total,offset)
        if type(data)~="table" or (total and type(total)~="table") then return nil,"data" end
        if not atLeast(w,100) or not atLeast(h,2*rh+48) or (offset and not atLeast(offset,0)) then return nil,"size" end
        local seen={}
        for _,row in ipairs(data) do
            if type(row)~="table" or not validRowID(row.id) or seen[row.id] then return nil,"id" end
            seen[row.id]=true
        end
        if next(sortable) then
            for _,col in pairs(sortable) do
                if (w-28)*(col.weight or 1)/weight<26 then return nil,"size" end
            end
            local id,dir=o.sorted()
            if (id~=nil or dir~=nil) and (not sortable[id] or (dir~="asc" and dir~="desc")) then
                return nil,"sort"
            end
            sortKey,direction=id,dir
        end
        rendering=true
        rows,width=data,w-28
        f:SetSize(w,h)
        columns(f,v.headers,nil,0,true)
        if total then columns(f,v.totals,total,h-rh) end
        for _,t in ipairs(v.totals) do t:SetShown(not not total) end
        place(scroll,f,0,rh,width,h-rh-(total and rh or 0))
        local extent=math.max(1,#rows*rh)
        body:SetSize(width,extent)
        empty:SetWidth(width-12)
        empty:SetText(o.empty or "")
        empty:SetShown(#rows==0)
        setOffset(scroll,offset or scroll:GetVerticalScroll(),extent)
        rendering=nil
        paint()
        return true
    end
    return v
end

-- Measure on render only. Binary search the first intersecting row on scroll.
function lib.NewList(parent,o)
    if type(o)=="table" and o.alternating~=nil and type(o.alternating)~="boolean" then return nil,"alternating" end
    if not parent or type(o)~="table" or (o.measure~=nil and type(o.measure)~="function")
        or (o.bind~=nil and (not o.measure or type(o.bind)~="function")) then return nil,"list" end
    local navigation=o.navigation
    if navigation~=nil and (type(navigation)~="boolean" or (navigation and o.measure)) then return nil,"list" end
    local gap=navigation and 4 or 0
    local f=CreateFrame("Frame",nil,parent)
    local scroll,body=viewport(f)
    local empty=label(f,"GameFontHighlight",o.empty or "",8,8,100,"table")
    local v={frame=f,scroll=scroll,buttons={}}
    local rows,tops,keys,width={},{0},{},0
    local bg,ink,glyph,rim
    local function tint(b)
        if not bg then return end
        rowOpacity(b,bg,ink,glyph,rim)
        if b.extra then b.extra:SetAlpha(ink) end
        b.unreadable=ink==0
        b:EnableMouse(not b.unreadable)
        if b.unreadable then
            if focusState.target==b then clearFocus() end
            if GameTooltip:IsOwned(b) then GameTooltip:Hide() end
        end
    end
    bindOpacity(v,function(background,text,icon,edge)
        bg,ink,glyph,rim=background,text,icon,not navigation and edge or nil
        empty:SetAlpha(skin.see(empty,ink))
        for _,b in ipairs(v.buttons) do if b.boundRow then tint(b) end end
    end)
    local probe
    if not o.measure and not navigation then
        probe=label(f,"GameFontHighlight","",0,0,100,"table")
        probe:Hide()
    end
    -- The same layout measures offscreen text and paints the visible slice.
    local function layout(row,w,b,h)
        local x,right=8,w-8
        if row.icon and w>=156 then
            if b then
                b.icon:SetTexture(row.icon)
                place(b.icon,b,x,(h-30)/2,30,30)
                b.icon:Show()
            end
            x=x+36
        end
        local tallest=0
        local function column(value,t)
            local cell=math.min(132,math.floor(w*.4))
            right=right-cell
            if b then
                t:SetJustifyH("RIGHT")
                t:SetText(value)
                place(t,b,right,0,cell,h-1)
                t:Show()
            else
                probe:SetWidth(cell)
                probe:SetText(value)
                tallest=math.max(tallest,probe:GetStringHeight())
            end
            right=right-8
        end
        if row.trailing and w>=200 then column(row.trailing,b and b.info) end
        if b and b.extra then b.extra:Hide() end
        if row.extra and w>=460 then
            if b and not b.extra then b.extra=label(b,"GameFontHighlightSmall","",0,0,100,"table") end
            column(row.extra,b and b.extra)
        end
        local text=row.title
        if row.detail then text=text.."\n"..row.detail end
        if row.trailing and w<200 then text=text.."\n"..row.trailing end
        if b then
            b.title:SetText(text)
            place(b.title,b,x,0,right-x,h-1)
            b.tip=row.tip or text
        else
            probe:SetWidth(right-x)
            probe:SetText(text)
            return math.max(row.icon and 42 or 30,math.max(tallest,probe:GetStringHeight())+12)
        end
    end
    local function line(t,b,text,w,y,h)
        local value=text:gsub("[\r\n]+"," "):gsub("|n"," ")
        t:SetMaxLines(1)
        t:SetWordWrap(false)
        t:SetText(value)
        place(t,b,11,y,w-20,h)
        return value~=text or t:IsTruncated()
    end
    local reset,show,trim=rowPool(v,body,o,function(b,row,w,h)
        b.title:Show()
        if navigation then
            -- A long summary never moves another destination. Plain rows need no command border.
            if b.mark:IsShown() then b.fill:SetColorTexture(skin.tone(b.fill,"selection","list.row.selected",.17,.13,.067,1))
            else b.fill:SetColorTexture(skin.tone(b.fill,"row","list.row.fill",.2,.22,.26,1)) end
            local clipped=line(b.title,b,row.title,w,row.detail and 6 or 16,19)
            b.info:SetShown(row.detail~=nil)
            local detailClipped=line(b.info,b,row.detail or "",w,27,17)
            if clipped or detailClipped then
                b.tip=row.title..(row.detail and "\n"..row.detail or "")..(row.tip and "\n"..row.tip or "")
            end
        else
            b.title:SetMaxLines(0)
            if probe then layout(row,w,b,h)
            else
                b.title:SetText(row.title or "")
                place(b.title,b,8,0,w-16,h-1)
            end
        end
        tint(b)
    end,navigation and gap or 1)
    local function firstAt(offset)
        local lo,hi=1,#rows
        while lo<hi do
            local m=math.floor((lo+hi)/2)
            if tops[m+1]-gap<=offset then lo=m+1 else hi=m end
        end
        return lo
    end
    function v.Anchor()
        if #rows==0 then return nil end
        local offset=scroll:GetVerticalScroll()
        local i=firstAt(offset)
        return rows[i].id,math.max(0,offset-tops[i])
    end
    local painting
    local function paint()
        if painting then return end
        reset()
        local offset=scroll:GetVerticalScroll()
        local bottom=offset+scroll:GetHeight()
        local first=firstAt(offset)
        local i=first
        while i<=#rows and tops[i]<bottom do
            show(i-first+1,rows[i],tops[i],width,tops[i+1]-tops[i],i)
            i=i+1
        end
        trim(i-first)
    end
    scroll:HookScript("OnVerticalScroll",paint)
    local function move(offset)
        painting=true
        setOffset(scroll,offset,tops[#tops]-gap)
        painting=nil
        paint()
    end
    function v.Reveal(id)
        local i=keys[id]
        if not i then return nil,"id" end
        local top,bottom=tops[i],tops[i+1]-gap
        local offset,h=scroll:GetVerticalScroll(),scroll:GetHeight()
        if top<offset or bottom-top>h then move(top)
        elseif bottom>offset+h then move(bottom-h) end
        return true
    end
    function v.Render(data,w,h,offset)
        if type(data)~="table" then return nil,"data" end
        if not atLeast(w,100) or not atLeast(h,24) or (offset~=nil and not atLeast(offset,0)) then return nil,"size" end
        local map,heights,items={},{0},{}
        for i,row in ipairs(data) do
            if type(row)~="table" or not validRowID(row.id) or map[row.id] then return nil,"id" end
            if row.title~=nil and type(row.title)~="string" then return nil,"title" end
            if navigation and (row.icon~=nil or row.extra~=nil or row.trailing~=nil
                or (row.tip~=nil and not validText(row.tip))) then return nil,"row" end
            if probe or navigation then
                if not validText(row.title) or (row.detail~=nil and not validText(row.detail))
                    or (row.extra~=nil and not validText(row.extra))
                    or (row.trailing~=nil and not validText(row.trailing))
                    or (row.icon~=nil and not validText(row.icon) and not atLeast(row.icon,1)) then return nil,"row" end
            end
            local ok,height=true,51+gap
            if not navigation then ok,height=pcall(o.measure or layout,row,w-28) end
            if not ok or not atLeast(height,16) or not finite(heights[i]+height) then return nil,"height" end
            map[row.id],heights[i+1],items[i]=i,heights[i]+height,row
        end
        if offset==nil then
            local id,inset=v.Anchor()
            local i=map[id]
            offset=i and heights[i]+math.min(inset,heights[i+1]-heights[i]-1) or 0
        end
        local extent=math.max(1,heights[#heights]-gap)
        rows,tops,keys,width=items,heights,map,navigation and extent<=h and w or w-28
        painting=true
        f:SetSize(w,h)
        place(scroll,f,0,0,width,h)
        body:SetSize(width,extent)
        empty:SetWidth(width-12)
        empty:SetShown(#rows==0)
        move(offset)
        return true
    end
    return v
end
end

-- Overlay the host's content. The underlying filters and scroll child stay mounted.
function lib.NewDrawer(parent,o)
    if not parent or type(o)~="table" or not validText(o.back) or type(o.render)~="function" then
        return nil,"drawer"
    end
    if (o.sideWidth~=nil and not atLeast(o.sideWidth,200))
        or (o.minListWidth~=nil and not atLeast(o.minListWidth,100))
        or (o.minHeight~=nil and not atLeast(o.minHeight,100)) then return nil,"size" end
    if o.rgb~=nil and not rgb(o.rgb) then return nil,"rgb" end
    local f=lib.NewPanel(parent,o.rgb)
    f:Hide()
    if o.sideWidth then f:SetPoint("TOPRIGHT") else f:SetAllPoints(parent) end
    f:SetFrameLevel(parent:GetFrameLevel()+20)
    f:EnableMouse(true)
    f:EnableMouseWheel(true)
    f:SetScript("OnMouseWheel",function() end)
    local scroll,body=viewport(f)
    local title=label(f,"GameFontNormalLarge","",100,12,120,"drawer")
    local v={frame=f,scroll=scroll,body=body}
    local key,restore
    function v.Close() f:Hide() end
    function v.AvailableWidth()
        local w=parent:GetWidth()
        if key~=nil and o.sideWidth and w>=o.sideWidth+8+(o.minListWidth or 360)
            and parent:GetHeight()>=(o.minHeight or 300) then return w-o.sideWidth-8,true end
        return w,false
    end
    v.back=action(f,o.back,v.Close)
    function v.Refresh()
        if key==nil then return end
        local w,h=parent:GetWidth(),parent:GetHeight()
        if o.sideWidth then
            local _,beside=v.AvailableWidth()
            if beside then w=o.sideWidth
            elseif f.split then
                -- A resize behind another addon must never clear its focus.
                local target=focusState.target
                while target and target~=f do
                    if target==parent then clearFocus(); break end
                    target=target:GetParent()
                end
            end
            f.split=beside
            f:SetSize(w,h)
        end
        local bw=math.min(w*.4,math.max(72,v.back.title:GetStringWidth()+26))
        place(v.back,f,8,6,bw,28)
        title:ClearAllPoints()
        title:SetPoint("TOPLEFT",bw+16,-12)
        title:SetWidth(math.max(1,w-bw-28))
        title:SetMaxLines(2)
        local top=math.max(42,title:GetStringHeight()+22)
        local width=math.max(1,w-46)
        place(scroll,f,10,top,width,math.max(1,h-top-10))
        body:SetWidth(width)
        local extent=o.render(body,width,key,v)
        if not atLeast(extent,0) then return nil,"height" end
        body:SetHeight(math.max(1,extent))
        setOffset(scroll,scroll:GetVerticalScroll(),extent)
        return true
    end
    function v.Open(id,text,restoreFocus)
        if key~=nil then return nil,"busy" end
        if not validText(text) or id==nil or not parent:IsVisible() then return nil,"drawer" end
        key,restore=id,restoreFocus
        title:SetText(text)
        scroll:SetVerticalScroll(0)
        local ran,ok,why=pcall(v.Refresh)
        if not ran or not ok then
            key,restore=nil,nil
            if not ran then error(ok,0) end
            return nil,why
        end
        pushLayer(f)
        f:Show()
        return true
    end
    if not o.sideWidth then
        f:SetScript("OnSizeChanged",function() if f:IsVisible() then v.Refresh() end end)
    end
    f:SetScript("OnHide",function()
        popLayer(f)
        local focus,old=restore,key
        key,restore=nil,nil
        f:Hide()
        if parent:IsVisible() and focus then focus() end
        if o.closed and old~=nil then o.closed(old) end
    end)
    escapeFrame(f,v.Close)
    return v
end

-- Ordered, persistent rows. A widget factory returns {frame, Refresh(width)}.
function gallery.fieldKeys(items)
    local keys={}
    for i,item in ipairs(items) do
        if type(item)=="table" and item.fieldKey~=nil then
            local key=item.fieldKey
            if not validText(key) or keys[key] or item.actions or item.heading or item.description then return nil end
            keys[key]=i
        end
    end
    return keys
end

-- Shared by declarative settings and custom screens. Spacing belongs to the page.
-- Keep command syntax readable when a narrow pane cannot fit two columns.
function lib.NewCommandList(parent,entries)
    if not parent or type(entries)~="table" then return nil,"commands" end
    for _,v in ipairs(entries) do
        if type(v)~="table" or not validText(v[1]) or not validText(v[2]) then return nil,"command" end
    end
    local f=CreateFrame("Frame",nil,parent)
    local rows={}
    for i,v in ipairs(entries) do
        local row=CreateFrame("Frame",nil,f)
        if i%2==1 then color(row,skin.tone(row,"row","command-list.row.alternate",.05,.063,.075,1)) end
        local function text()
            return (v[1]:gsub("(<[^>]+>)","|cff"..skin.hex(row,"text","command-list.row.argument","86deed").."%1|r"))
        end
        row.cmd=label(row,"GameFontHighlight",text(),8,6,100,"settings")
        skin.redo[row]=function() row.cmd:SetText(text()) end
        row.help=label(row,"GameFontHighlightSmall",v[2],0,0,100,"settings")
        row.help:SetTextColor(skin.tone(row.help,"muted","command-list.row.help",.8,.8,.8))
        rows[i]=row
    end
    return {frame=f,Refresh=function(w)
        if not atLeast(w,40) then return nil,"width" end
        local y,stack=0,w<420
        local col=stack and w-16 or math.floor(w*.4)
        for _,row in ipairs(rows) do
            row.cmd:SetWidth(col)
            local ch=row.cmd:GetStringHeight()
            local x,top=stack and 8 or col+16,stack and ch+9 or 6
            row.help:ClearAllPoints()
            row.help:SetPoint("TOPLEFT",row,"TOPLEFT",x,-top)
            row.help:SetWidth(w-x-8)
            local h=math.max(28,math.max(ch+6,top+row.help:GetStringHeight())+6)
            place(row,f,0,y,w,h)
            y=y+h
        end
        f:SetSize(w,y)
        return y
    end}
end

function lib.NewSectionHeading(parent)
    if not parent then return nil,"parent" end
    local f=CreateFrame("Frame",nil,parent)
    local title=label(f,"GameFontNormal","",0,0,100,"settings")
    title:SetTextColor(skin.tone(title,"heading","section.heading.text",.95,.95,.94))
    local line=f:CreateTexture(nil,"ARTWORK")
    line:SetColorTexture(skin.tone(line,"edge","section.heading.rule",.21,.25,.29,1))
    local view={frame=f,title=title,rule=line}
    function view.Render(w,text,rule)
        if not atLeast(w,24) or not validText(text) then return nil,"heading" end
        title:SetWidth(w)
        title:SetWordWrap(false)
        title:SetText(text)
        local x=math.ceil(title:GetStringWidth())+12
        title:SetWordWrap(true)
        local h=math.max(14,title:GetStringHeight())
        line:SetShown(rule~=false and x+20<=w)
        if x+20<=w then place(line,f,x,math.floor(h/2),w-x,1) end
        f:SetSize(w,h+4)
        return h+4
    end
    return view
end

function lib.NewForm(parent,items,changed,options)
    if not parent or type(items)~="table" then return nil,"form" end
    if not gallery.validLayout(options) then return nil,"formLayout" end
    options=options or gallery.layoutFor(parent) or {}
    local flow,ruled=options.actions=="flow",options.headings=="rule"
    local keys=gallery.fieldKeys(items)
    if not keys then return nil,"fieldKey" end
    local f=CreateFrame("Frame",nil,parent)
    local view={frame=f,rows={}}
    function view.Field(key)
        local row=view.rows[keys[key]]
        if row and row.Focus and row.Commit and row.frame:IsVisible() then return row end
    end
    local seen={}
    function view.Release()
        seen={} -- a change can leave this page, and its rows then have no data
        for _,row in ipairs(view.rows) do
            if row.leaveDraft then row.leaveDraft() end
        end
    end
    f:SetScript("OnHide",view.Release)
    local width,busy
    local function reject(i,item,why)
        error(("NewForm row %d (%s): %s"):format(i,tostring(item.title or item.fieldKey or "untitled"),tostring(why)),0)
    end
    local function reflow()
        if not busy and width then
            local h=view.Refresh()
            if changed then changed(h) end
        end
    end
    local function reveal(row)
        local scroll=parent
        while scroll and not scroll.GetVerticalScroll do scroll=scroll:GetParent() end
        if not scroll or not row.frame:GetTop() or not scroll:GetTop() then return end
        local offset=scroll:GetVerticalScroll()
        local delta=math.min(0,scroll:GetTop()-row.frame:GetTop())
        if delta==0 then delta=math.max(0,scroll:GetBottom()-row.frame:GetBottom()) end
        if delta~=0 then scroll:SetVerticalScroll(math.max(0,offset+delta)) end
    end
    local function advance(i,step)
        for n=i+step,step>0 and #items or 1,step do
            local row=view.rows[n]
            if row.Focus and row.Focus(step<0 and items[n].kind=="money" and "copper" or nil) then reveal(row); return end
        end
    end
    -- A change in one row can show or hide another one.
    local function settled()
        for i,item in ipairs(items) do
            if seen[i]~=nil and (item.visible() and true or false)~=seen[i] then return reflow() end
        end
    end
    for i,item in ipairs(items) do
        local row
        if item.heading and (ruled or item.rule) then
            row=lib.NewSectionHeading(f)
            function row.Refresh(w) return row.Render(w,item.heading,item.rule) end
        elseif item.heading or item.description then
            local title=label(f,item.heading and "GameFontNormalLarge" or "GameFontHighlightSmall","",0,0,100,"form")
            if ruled then title:SetTextColor(skin.tone(title,"heading","form.heading.text",.72,.76,.8)) end
            row={frame=title,Refresh=function(w)
                title:SetWidth(w)
                title:SetText(item.heading or item.description)
                return title:GetStringHeight()+4
            end}
        elseif item.actions then
            local group=CreateFrame("Frame",nil,f)
            row={frame=group,buttons={}}
            for j,a in ipairs(item.actions) do
                row.buttons[j]=action(group,a.title,function()
                    if not gallery.covered(group) and not disabled(item) and not disabled(a) then a.run() end
                end)
                hint(row.buttons[j],function() return disabled(item) or disabled(a) end)
            end
            function row.Refresh(w)
                for j,b in ipairs(row.buttons) do
                    if item.scope or item.bind then gallery.scopeClick(b,item.scope and item.scope(),nil,item) end
                    b.title:SetText(item.actions[j].title)
                    b:Update(false,disabled(item) or disabled(item.actions[j]))
                end
                return gallery.commands(group,row.buttons,w,0,flow)
            end
        elseif item.create then
            local ok
            ok,row=pcall(item.create,f,reflow,function(step) advance(i,step) end)
            if not ok then reject(i,item,row) end
        else
            local opts={}
            for k,v in pairs(item) do opts[k]=v end
            opts.nextField=function(step) advance(i,step) end
            opts.reflow=function() if item.reflow then item.reflow() end; reflow() end
            opts[gallery.settled]=settled
            local ok,why
            ok,row,why=pcall(lib.NewFieldRow,f,opts)
            if not ok or not row then reject(i,item,ok and why or row) end
            row.measure=function(w)
                if item.bind then
                    if row.menu and item.choices~=opts.choices then row.menu.Close() end
                    opts.binding=item.binding
                    opts.title,opts.help,opts.choices=item.title,item.help,item.choices
                    opts.min,opts.max,opts.step=item.min,item.max,item.step
                end
                local height=row.Refresh()
                if row.frame:GetWidth()==w and height then return height end
                return row.Layout(w)
            end
        end
        view.rows[i]=row
    end
    local function layout()
        local y,nextX,lineTop=0,0,0
        for i,row in ipairs(view.rows) do
            local item=items[i]
            if item.visible then seen[i]=item.visible() and true or false end
            if seen[i]==false then row.frame:Hide()
            else
                row.frame:Show()
                local h,used=(row.measure or row.Refresh)(width,disabled(item))
                assert(atLeast(h,0),"row height")
                if h>0 then
                    local size=flow and item.actions and used or width
                    local x=flow and item.actions and nextX or 0
                    if x==0 or x+size>width then
                        x=0
                        lineTop=y+(y==0 and 0 or ruled and item.heading and 24 or 8)
                    end
                    place(row.frame,f,x,lineTop,size,h)
                    y=math.max(y,lineTop+h)
                    nextX=flow and item.actions and x+size+6 or 0
                else row.frame:Hide() end
            end
        end
        view.height=y
        f:SetSize(width,math.max(1,y))
        return y
    end
    function view.Refresh(w)
        if busy then return view.height or 0 end
        width=w or width or f:GetWidth()
        if not atLeast(width,120) then return nil,"width" end
        busy=true
        local ok,result=pcall(layout)
        busy=nil
        if not ok then error(result,0) end
        return result
    end
    f:SetScript("OnSizeChanged",function(_,w) if w>=120 and w~=width then view.Refresh(w) end end)
    return view
end

function lib.NewSoundPicker(parent,o)
    if not widgetHost(parent,o) or type(o.play)~="function" or
        (o.reflow~=nil and type(o.reflow)~="function") or
        (o.channels and not entriesValid(o.channels)) then return nil,"sound" end
    local f=CreateFrame("Frame",nil,parent)
    local v={frame=f}
    local width,scope,failure
    local function tr(key,text) return collectionText(o,key,text) end
    local function sounds()
        local list=o.sounds
        if type(list)=="function" then
            local ok,result=pcall(list)
            list=ok and result
        end
        return entriesValid(list) and list or {}
    end
    local function find(list,id)
        for _,item in ipairs(list) do if item.id==id then return item end end
    end
    local function state(list)
        local id=o.get("sound")
        local channel=o.channels and o.get("channel") or o.channel
        local cue=find(list,id)
        local route=o.channels and find(o.channels,channel)
        local why=disabled(o) or (#list==0 and tr("empty","No sounds available"))
            or (not cue and tr("missing","Sound unavailable")) or cue.disabledReason
            or (cue.silent and tr("silent","Silent"))
            or (o.channels and (not route and tr("missingChannel","Channel unavailable") or route.disabledReason))
            or (o.muted and o.muted(channel))
        return why,id,channel
    end
    local function changed()
        v.Refresh()
        if o.reflow then o.reflow() end
    end
    local function selector(key,choices)
        local opts={kind="dropdown",choices=choices,scope=o.scope,disabled=o.disabled,
            get=function() return o.get(key) end,
            set=function(id)
                local entry=find(key=="sound" and sounds() or o.channels,id)
                if entry and not entry.disabledReason then o.set(key,id) end
                changed()
            end}
        local row=assert(lib.NewControl(f,opts))
        row.control=row.buttons[1]
        row.options=opts
        return row
    end
    v.sound=selector("sound",{{id="empty",title="—"}})
    if o.channels then v.channel=selector("channel",o.channels) end
    local function play()
        local why,id,channel=state(sounds())
        failure=nil
        if not why and (not o.scope or scope==o.scope()) then
            local ok,result,reason=pcall(o.play,id,channel)
            if not ok or result==false then
                failure={id=id,channel=channel,scope=scope,
                    text=ok and validText(reason) and reason or tr("failed","Playback failed")}
            end
        end
        changed()
    end
    v.button=lib.NewControl(f,{kind="button",title=tr("play","Play"),run=play})
    v.play=v.button.buttons[1]
    local title=label(f,"GameFontHighlight",tr("sound","Sound cue"),0,0,100,"sound")
    local route=v.channel and label(f,"GameFontHighlight",tr("channel","Volume channel"),0,0,100,"sound")
    local reason=label(f,"GameFontHighlightSmall","",0,0,100,"sound")
    function v.Refresh(w)
        w=w or width or 320
        if not atLeast(w,64) then return nil,"width" end
        width=w
        scope=o.scope and o.scope()
        local list=sounds()
        local why,id,channel=state(list)
        if failure and (why or id~=failure.id or channel~=failure.channel or scope~=failure.scope) then failure=nil end
        local opts=v.sound.options
        opts.title=tostring(id or "—")
        opts.choices=#list>0 and list or {{id="empty",title=opts.title}}
        opts.disabledReason=#list==0 and tr("empty","No sounds available") or nil
        local bw=gallery.commandWidth(v.play.title,width)
        local separate=width<168+bw+6
        local sw=math.min(228,separate and width or width-bw-6)
        local group=sw+(separate and 0 or bw+6)
        local stacked=width<400 or width-group<150
        local x=stacked and 0 or width-group
        local function fieldLine(font,control,y,extra)
            font:SetWidth(stacked and width or x-14)
            local lh=font:GetStringHeight()
            local h=control.Refresh(sw)
            local height=math.max(h,extra or 0)
            local top=y+(stacked and lh+5 or 0)
            font:ClearAllPoints()
            font:SetPoint("TOPLEFT",0,-y-(stacked and 0 or math.max(0,(height-lh)/2)))
            place(control.frame,f,x,top,sw,h)
            return math.max(top+height,y+lh),top
        end
        v.button.SetDisabled(why)
        local bh=v.button.Refresh(bw)
        local y,top=fieldLine(title,v.sound,0,not separate and bh)
        if separate then
            place(v.button.frame,f,x,y+6,bw,bh)
            y=y+6+bh
        else place(v.button.frame,f,x+sw+6,top,bw,bh) end
        if v.channel then
            local cue=find(list,id)
            v.channel.options.disabledReason=cue and cue.silent and tr("silent","Silent") or nil
            y=fieldLine(route,v.channel,y+8)
        end
        v.reason=why or (failure and failure.text)
        if v.reason and type(v.reason)~="string" then v.reason=tr("disabled","Playback disabled") end
        reason:SetText(v.reason or "")
        reason:SetWidth(width)
        reason:ClearAllPoints()
        reason:SetPoint("TOPLEFT",0,-y-5)
        if v.reason then y=y+reason:GetStringHeight()+6 end
        f:SetSize(width,y)
        return y
    end
    v.Refresh()
    return v
end

-- The caller owns placement. Use a separate stack for the movement sample.
function lib.NewToastQueue(parent,width,capacity,o)
    local stack=lib.NewToastStack(parent,width,capacity)
    if not stack or type(o)~="table" or not atLeast(o.duration,.01)
        or not atLeast(o.limit or 0,0) or (o.limit or 0)%1~=0
        or not atLeast(o.fade or 0,0) or not atLeast(o.glide or 0,0) then return nil,"queue" end
    local clock=CreateFrame("Frame",nil,parent)
    local live,waiting={},{}
    local scope=o.scope and o.scope()
    local v={stack=stack,clock=clock}
    local function emit(e,event)
        if o.notify then pcall(o.notify,e.item,event) end
    end
    local function animate()
        for i,e in ipairs(live) do
            local row=stack.rows[i]
            local remaining=o.duration-e.age
            row:SetAlpha(remaining<(o.fade or 0) and remaining/o.fade or 1)
            if (o.glide or 0)>0 then
                local x=12*math.max(0,1-e.age/o.glide)
                row:ClearAllPoints()
                row:SetPoint("TOPLEFT",parent,"TOPLEFT",x,-e.top/row:GetScale())
            end
        end
    end
    local function tick(_,dt)
        if o.scope and scope~=o.scope() then v.Cancel(); return end
        local expired={}
        for i=#live,1,-1 do
            local e=live[i]
            e.age=e.age+dt
            if e.age>=o.duration then expired[#expired+1]=table.remove(live,i) end
        end
        if #expired>0 then v.Refresh() else animate() end
        for _,e in ipairs(expired) do emit(e,"expire") end
    end
    function v.Refresh(w)
        if o.scope and scope~=o.scope() then v.Cancel() end
        if w then assert(stack.SetWidth(w)) end
        local items,shown={},{}
        while #live<capacity and #waiting>0 do
            local e=table.remove(waiting,1)
            live[#live+1]=e
            shown[#shown+1]=e
        end
        for i,e in ipairs(live) do items[i]=e.item end
        local style=o.appearance and o.appearance() or {}
        assert(stack.Render(items,style.background or 1,style.text or 1,style.icon or 1,style))
        local top=0
        for i,e in ipairs(live) do
            e.top=top
            local row=stack.rows[i]
            top=top+(row:GetHeight()+8)*row:GetScale()
        end
        animate()
        clock:SetScript("OnUpdate",#live>0 and tick or nil)
        for _,e in ipairs(shown) do emit(e,"show") end
        return stack.height
    end
    function v.Push(item)
        if o.scope and scope~=o.scope() then v.Cancel() end
        if not toastItem(item) then return nil,"item" end
        local e={item=item,age=0}
        if #live>=capacity and #waiting>=(o.limit or 0) then emit(e,"discard"); return false end
        waiting[#waiting+1]=e
        if #live==capacity then emit(e,"queue") else v.Refresh() end
        return true
    end
    function v.Cancel()
        scope=o.scope and o.scope()
        local active,pending=live,waiting
        live,waiting={},{}
        clock:SetScript("OnUpdate",nil)
        stack.Render({},0,0,0)
        for _,e in ipairs(active) do emit(e,"cancel") end
        for _,e in ipairs(pending) do emit(e,"cancel") end
    end
    clock:SetScript("OnHide",v.Cancel)
    return v
end

-- The settings that every addon can put on its Appearance page: one for notices, one for the theme.
(function()
    -- The keys are the English texts, so an addon can pass its own translation table.
    function gallery.reader(strings)
        return function(text)
            local found=type(strings)=="table" and strings[text]
            return validText(found) and found or text
        end
    end
    -- One set of controls that changes one addon or all of them. The player picks which,
    -- and a bar above the controls always says it.
    -- o={title,own=row that turns the own settings on,isOwn,items(own,scope),allText,ownText,heading,scope,tr}
    function gallery.targeted(o)
        -- An addon can build its tab again at each redraw. The choice of the player stays.
        local tr,picked=o.tr,o.picked
        picked.target=picked.target or "own"
        local function own()
            if o.isOwn() then return picked.target=="own" end
            picked.target="own" -- the choice starts here again when the addon goes back to its own settings
            return false
        end
        local function scoped() return tostring(o.scope and o.scope()).."\n"..(own() and "own" or "all") end
        local set=o.own.set
        o.own.set=function(on)
            if on then picked.target="own" end
            return set(on)
        end
        local function chooser(parent,reflow)
            local f=CreateFrame("Frame",nil,parent)
            local title=label(f,"GameFontHighlight",tr("Change settings for"),0,6,100,"field")
            local pick=assert(lib.NewControl(f,{kind="segments",title=tr("Change settings for"),
                choices={{id="own",title=tr("Only this addon")},{id="all",title=tr("All compatible addons")}},
                get=function() return picked.target end,set=function(id)
                    picked.target=id
                    reflow()
                    if o.redraw then o.redraw() end -- the same choice can show in two windows
                end}))
            return {frame=f,Refresh=function(width)
                local wide=width>=400
                local x=wide and math.floor(width*.36) or 0
                title:SetWidth(wide and x-8 or width)
                local y=wide and 0 or title:GetStringHeight()+12
                pick.frame:ClearAllPoints()
                pick.frame:SetPoint("TOPLEFT",x,-y)
                pick.frame:SetWidth(math.min(360,width-x))
                local tall=pick.Refresh(math.min(360,width-x))
                local height=y+math.max(28,type(tall)=="number" and tall or pick.frame:GetHeight() or 28)
                f:SetSize(width,height)
                return height
            end}
        end
        local function bar(parent)
            local status=assert(lib.NewStatus(parent))
            return {frame=status.frame,Refresh=function(width)
                if own() then return status.Render(width,"warning",tr("Only this addon"),o.ownText) end
                return status.Render(width,"info",tr("All compatible addons"),o.allText())
            end}
        end
        local list={o.own,{create=chooser,visible=o.isOwn},{create=bar},
            {create=function(parent,reflow) return gallery.boxed(parent,o.items(own,scoped),reflow) end}}
        if o.heading then table.insert(list,2,{heading=o.heading}) end
        return list
    end
    function gallery.settingsRow(parent,reflow,options,views,items)
        if type(parent)~="table" or not parent.CreateTexture then return nil,"parent" end
        if reflow~=nil and type(reflow)~="function" then return nil,"reflow" end
        if options~=nil and type(options)~="table" then return nil,"options" end
        local strings=options and options.strings
        if strings~=nil and type(strings)~="table" then return nil,"strings" end
        local form,why=lib.NewForm(parent,items(strings),reflow)
        if not form then return nil,why end
        views[form.frame]=reflow or function() form.Refresh() end
        return {frame=form.frame,Refresh=function(width) return form.Refresh(width) end}
    end
    -- Every addon shows these settings with the same names, order, and limits.
    -- o={tr,read(name),write(name,value),with=fields for each row,low={name=lowest percentage}}
    function gallery.lookItems(o,names)
        local tr,read,write,list=o.tr,o.read,o.write,{}
        local rows={
            rows={title=tr("Show at once"),kind="range",min=1,max=20,step=1,exact=true,get=function() return read("rows") or 3 end},
            grow={title=tr("Stack direction"),kind="choice",
                choices={{id="auto",title=tr("By position")},{id="up",title=tr("Up")},{id="down",title=tr("Down")}},
                get=function() return read("grow") or "auto" end,set=function(v) return write("grow",v~="auto" and v or nil) end},
            color={title=tr("Background color"),kind="color",pick=true,
                get=function() return read("color") or black end,set=function(v) return write("color",{v[1],v[2],v[3]}) end},
            locked={title=tr("Lock position"),kind="check",get=function() return read("locked")==true end},
        }
        for name,title in pairs({scale="Size",opacity="Background opacity",textOpacity="Text opacity",iconOpacity="Icon opacity"}) do
            rows[name]={title=tr(title),kind="range",min=o.low and o.low[name] or name=="scale" and 25 or 0,
                max=name=="scale" and 250 or 100,step=5,unit="%",exact=true,
                get=function() return math.floor((read(name) or 1)*100+.5) end,set=function(v) return write(name,v/100) end}
        end
        for _,name in ipairs({"rows","grow","scale","color","opacity","textOpacity","iconOpacity","locked"}) do
            if names[name] then
                local item=rows[name]
                item.set=item.set or function(v) return write(name,v) end
                for key,value in pairs(o.with or {}) do item[key]=value end
                list[#list+1]=item
            end
        end
        return list
    end
    -- A ready tab for NewTabbedPage. The addon can put its own rows before and after the settings.
    function gallery.settingsTab(options,id,title,create,scope,sample)
        if options~=nil and type(options)~="table" then return nil,"options" end
        local o=options or {}
        for name,kind in pairs({before="table",after="table",strings="table",visible="function",scope="function"}) do
            if o[name]~=nil and type(o[name])~=kind then return nil,name end
        end
        if o.sample~=nil and type(o.sample)~="boolean" and type(o.sample)~="function" then return nil,"sample" end
        for _,name in ipairs({"id","title"}) do if o[name]~=nil and not validText(o[name]) then return nil,name end end
        local items={}
        for _,item in ipairs(o.before or {}) do items[#items+1]=item end
        -- Each addon has one sample button, always at this place. It stays when another style hides the shared settings.
        if sample then items[#items+1]={actions={sample(o)}} end
        -- Keep the addon's own rows apart from the shared ones.
        if #items>0 then
            items[#items+1]={visible=o.visible,create=function(parent)
                local gap=CreateFrame("Frame",nil,parent)
                return {frame=gap,Refresh=function(width) gap:SetSize(width,8); return 8 end}
            end}
        end
        items[#items+1]={visible=o.visible,create=function(parent,reflow) return assert(create(parent,reflow,o.strings)) end}
        for _,item in ipairs(o.after or {}) do items[#items+1]=item end
        return lib.NewFormPage({id=o.id or id,title=o.title or gallery.reader(o.strings)(title),items=items,
            app=o.app,registry=o.registry,strings=o.formStrings,scope=o.scope or scope})
    end

    -- One theme and look for every addon that joins it. Each addon keeps a copy. The newest player change wins.
    local bus=lib.sharedTheme
    bus.members,bus.views=bus.members or {},bus.views or {}
    skin.lookFields={color=rgb,opacity=level,textOpacity=level,iconOpacity=level,
        scale=function(v) return type(v)=="number" and v>=.25 and v<=2.5 end}
    -- Handles call bus.impl, so a handle from an older copy runs the newest code.
    skin.shared={}
    local impl={}
    local function kept(m)
        local sync=skin.sync
        local t=m.saved.sharedTheme
        if sync.secret(t) then return nil,true end
        if type(t)~="table" then return nil end
        local version=sync.at(t,"version")
        -- LTT does not use or change what a newer version wrote.
        return t,sync.secret(t.version) or type(version)=="number" and version>1
    end
    local function store(m)
        local _,closed=kept(m)
        if closed or not bus.settings then return end
        m.saved.sharedTheme=skin.sync.clone(bus.settings)
    end
    function skin.shared.Redraw() return bus.impl.Redraw() end
    function skin.shared.Join(m) return bus.impl.Join(m) end
    function impl.Redraw()
        for f,redraw in pairs(bus.views) do
            if f:IsVisible() then xpcall(redraw,geterrorhandler()) end
        end
    end
    local function share()
        for _,m in pairs(bus.members) do
            store(m)
            xpcall(m.refresh,geterrorhandler())
        end
        impl.Redraw()
    end
    function impl.Join(m)
        bus.members[m.id]=m
        local t,closed=kept(m)
        if t and not closed and skin.sync.newer(t,bus.settings) then
            bus.settings=skin.sync.clone(t)
            -- The addon that joins now is not ready yet. It reads its theme when it makes a window.
            for _,other in pairs(bus.members) do
                if other~=m then store(other); xpcall(other.refresh,geterrorhandler()) end
            end
        else store(m) end
        local v={}
        function v.Get(name) return bus.impl.Get(name) end
        function v.Set(fields,force) return bus.impl.Set(m,fields,force) end
        return v
    end
    function impl.Get(name)
        local value=skin.sync.at(bus.settings,name)
        -- A shared text that nobody can read would also hide the settings that bring it back.
        if name=="textOpacity" and type(value)=="number" then return math.max(.2,value) end
        return value
    end
    -- force: the player chose all compatible addons in an addon with its own theme, so every addon follows.
    -- Without it, an addon that went back to its own theme keeps that.
    function impl.Set(m,fields,force)
        if next(fields)==nil then return true end -- no known field, so nothing changes for the others
        local s,sync=bus.settings or {version=1},skin.sync
        bus.settings=s
        for name,value in pairs(fields) do s[name]=value or nil end
        local before=sync.at(s,"changed")
        s.changed=math.max(time(),sync.finite(before) and before or 0)
        s.revision=(sync.finite(sync.at(s,"revision")) and s.revision or 0)+1
        s.writer=m.id
        if force then
            for _,other in pairs(bus.members) do if other.follow then xpcall(other.follow,geterrorhandler()) end end
        end
        share()
        return true
    end
    bus.impl=impl

    function skin.themeSettings(v,o,known,shared,parent,reflow,options)
        return gallery.settingsRow(parent,reflow,options,bus.views,function(strings)
            local tr=gallery.reader(strings)
            local function colors(id)
                local style=known[id] or skin.themes[id] or {}
                local list={}
                for i,name in ipairs({"surface","heading","selection","command"}) do list[i]=style[name] or gallery.classic[i] end
                if style["surface.panel.fill"] then list[1]=style["surface.panel.fill"] end
                return list
            end
            local common={{id="classic",title=v.choices[1].title}}
            for _,theme in ipairs(skin.themes) do
                common[#common+1]={id=theme.id,title=type(o.strings)=="table" and o.strings[theme.id] or theme.title}
            end
            v.picked=v.picked or {}
            local function items(own,scope)
                local function all() return not own() end
                local function read(name) return v.Look(all())[name] end
                local list={
                    {visible=own,create=function(f) return gallery.themePicker(f,v.choices,colors,function() return v.Look(false).theme end,function(id)
                        v.Select(id)
                        skin.shared.Redraw()
                    end) end},
                }
                if shared then
                    list[2]={visible=all,create=function(f) return gallery.themePicker(f,common,colors,function() return v.Look(true).theme end,v.SelectShared) end}
                end
                if not o.look then return list end
                for _,item in ipairs(gallery.lookItems({tr=tr,low={textOpacity=20},with={scope=scope},
                    read=function(name) return read(name) or name=="color" and colors(read("theme"))[1] or nil end,
                    write=function(name,value) return v.SetLook({[name]=value},all()) end},
                    {scale=true,color=true,opacity=true,textOpacity=true,iconOpacity=true})) do list[#list+1]=item end
                list[#list+1]={actions={{title=tr("Default look"),run=function()
                    v.SetLook({scale=false,color=false,opacity=false,textOpacity=false,iconOpacity=false},all())
                end}}}
                return list
            end
            if not shared then
                local function yes() return true end
                return items(yes,function() return tostring(o.look and o.look()) end)
            end
            return gallery.targeted({tr=tr,picked=v.picked,redraw=skin.shared.Redraw,isOwn=function() return not v.Joined() end,
                own={title=tr("Use its own theme"),kind="check",
                    help=tr("Turn this off to share one theme with all compatible addons."),
                    get=function() return not v.Joined() end,set=function(on) return v.Join(not on) end},
                allText=function()
                    if v.Joined() then return tr("These settings change every compatible addon that shares this theme.") end
                    return tr("A change here gives every compatible addon this theme and look.")
                end,
                ownText=tr("These settings change only the windows of this addon."),
                -- A color that the player still picks belongs to the profile that was active then.
                scope=function() return o.look and o.look() end,items=items})
        end)
    end
end)();

-- One notice bus for every addon that joins. Handles and scripts call bus.impl, so a handle from
-- an older copy runs the newest code. Notices, sources and listeners stay plain data on the bus.
-- They have their own function because Lua allows only 200 locals in one.
(function()
    local bus=lib.notices
    for _,name in ipairs({"sources","shown","waiting","served","events","pending","listeners","handles","views"}) do bus[name]=bus[name] or {} end
    for _,name in ipairs({"nextNotice","nextEvent","nextArrival","delivered"}) do bus[name]=bus[name] or 0 end
    local impl={}
    -- Seconds to read a notice. The fade comes after them.
    -- Each step up adds a little less: .5, .45, .4, .35.
    local times={very_low=2,low=2.5,normal=2.95,high=3.35,emergency=3.7}
    local fade=.4
    bus.dirty=true -- something changed since the last drawing
    local order={"very_low","low","normal","high","emergency"}
    local rank={very_low=1,low=2,normal=3,high=4,emergency=5}

    -- The game can hide a value or a table from addons. Test for that before any comparison.
    local function secret(v)
        if issecretvalue and issecretvalue(v) then return true end
        return type(v)=="table" and canaccesstable~=nil and not canaccesstable(v)
    end
    local function word(v) return type(v)=="string" or type(v)=="number" end
    local function callable(v) return type(v)=="function" end
    local function flag(v) return type(v)=="boolean" end
    local function playable(v)
        return (v.id~=nil or v.file~=nil) and (v.id==nil or type(v.id)=="number")
            and (v.file==nil or validText(v.file) or finite(v.file)) and validText(v.channel)
    end
    local sourceFields={{"title",validText,true},{"saved",function(v) return type(v)=="table" end,true},
        {"icon",word},{"category",validText},{"scope",validText},{"valid",callable},{"notify",callable},{"temporary",flag},{"private",flag}}
    local noticeFields={{"type",validText,true},{"title",validText,true},{"key",word},
        {"detail",function(v) return type(v)=="string" end},{"image",word},{"urgency",function(v) return rank[v] end},
        {"duration",function(v) return finite(v) and v>0 end},{"sound",playable},{"category",validText},{"temporary",flag},{"private",flag},
        {"origin",function(v) return validText(v.id) and validText(v.title) end}}
    -- What a player can choose. Settings that fail these tests count as missing.
    local points={TOPLEFT=true,TOP=true,TOPRIGHT=true,LEFT=true,CENTER=true,RIGHT=true,BOTTOMLEFT=true,BOTTOM=true,BOTTOMRIGHT=true}
    local good={
        point=function(v) return points[v] end,
        x=finite,y=finite,
        rows=function(v) return finite(v) and v>=1 and v<=20 and v%1==0 end,
        grow=function(v) return v=="up" or v=="down" end,
        scale=function(v) return finite(v) and v>=.25 and v<=2.5 end,
        opacity=level,textOpacity=level,iconOpacity=level,color=rgb,title=validText,display=validText,category=validText,
        muted=flag,detached=flag,locked=flag,maximum=function(v) return rank[v] end,
    }
    local function fieldsOf(...)
        local list={}
        -- The last value lets false clear the field.
        for i,name in ipairs({...}) do list[i]={name,good[name],false,true} end
        return list
    end
    -- An addon in its own group can have its own look there.
    local ownFields=fieldsOf("rows","grow","scale","opacity","textOpacity","iconOpacity","color")
    local settingFields={look=fieldsOf("point","x","y","rows","grow","scale","opacity","textOpacity","iconOpacity","color"),
        display=fieldsOf("title","point","x","y","rows","grow","scale","opacity","textOpacity","iconOpacity","color","locked"),
        category=fieldsOf("display","muted","maximum"),addon=fieldsOf("category","muted","maximum","detached","locked","point","x","y")}
    -- These follow the addon in every profile. Its own place belongs to one profile.
    local ruleFields=fieldsOf("category","muted","maximum")
    -- Return a copy of the known fields, or nil and the first bad one.
    local function read(o,fields)
        local copy={}
        if secret(o) then return nil,"protected" end
        if type(o)~="table" then o={} end
        for _,field in ipairs(fields) do
            local name,valid,needed=field[1],field[2],field[3]
            local v=o[name]
            if secret(v) then return nil,"protected" end
            local clears=v==false and field[4]
            if clears then
            elseif name=="sound" and v~=nil then
                if type(v)~="table" then return nil,name end
                v={id=v.id,file=v.file,channel=v.channel}
                if secret(v.id) or secret(v.file) or secret(v.channel) then return nil,"protected" end
                if v.channel==nil then v.channel="Master" end
            elseif name=="origin" and v~=nil then
                if type(v)~="table" then return nil,name end
                v={id=v.id,title=v.title}
                if secret(v.id) or secret(v.title) then return nil,"protected" end
            elseif name=="color" and v~=nil then
                if type(v)~="table" then return nil,name end
                v={v[1],v[2],v[3]}
                for i=1,3 do if secret(v[i]) then return nil,"protected" end end
            end
            if v==nil and needed or v~=nil and not clears and not valid(v) then return nil,name end
            copy[name]=v
        end
        return copy
    end

    -- What the player chose for this source in its current scope.
    local function at(t,key)
        if secret(t) or type(t)~="table" then return nil end
        local v=t[key]
        if not secret(v) then return v end
        return nil
    end
    -- Return nothing for a table that the game hides, so nothing replaces it.
    local function child(t,key)
        if not t or secret(t[key]) then return nil end
        if type(t[key])~="table" then t[key]={} end
        return t[key]
    end
    -- An addon can load another profile at any time, so read the version each time.
    -- Return why LTT must not write here, or nil.
    local function newerSaved(source)
        local notices=source.saved.notices
        if secret(notices) or type(notices)=="table" and secret(notices.version) then return "protected" end
        local version=at(notices,"version")
        return finite(version) and version>1 and "version" or nil
    end
    local function choice(source,key)
        if not newerSaved(source) then return at(at(at(at(source.saved,"notices"),"scopes"),source.scope),key) end
    end
    -- Samples show where the real notices go, so a temporary source never has its own place.
    local function detached(source) return not source.temporary and choice(source,"detached")==true end
    -- Players can split, mute and limit these. Any other name follows "other" unless it has its own entry.
    local categories={"combat","group","loot","money","quests","world","skills","supplies","addons","other"}
    local known={}
    for _,name in ipairs(categories) do known[name]=true end
    local function ofAddon(id,key) return at(at(at(bus.settings,"addons"),id),key) end
    local function categoryOf(source,sent)
        local own=ofAddon(source.id,"category")
        return validText(own) and own or sent or source.category or "other"
    end
    local function rule(category,key)
        local all=at(bus.settings,"categories")
        local v=at(at(all,category),key)
        if v~=nil and good[key](v) or known[category] then return v end
        return at(at(all,"other"),key)
    end
    -- An addon that sends for another one obeys what the player chose for both.
    local function muted(source,category,origin)
        return ofAddon(source.id,"muted")==true or origin~=nil and ofAddon(origin.id,"muted")==true or rule(category,"muted")==true
    end
    -- A maximum lowers a notice. It never raises or hides one. The lowest one counts.
    local function levelOf(source,requested,category,origin)
        local most=math.min(rank[ofAddon(source.id,"maximum")] or 5,rank[rule(category,"maximum")] or 5,
            origin and rank[ofAddon(origin.id,"maximum")] or 5)
        return order[math.min(most,rank[requested])]
    end
    local function displayOf(place)
        local id=place:match("^display:(.+)$")
        return id and at(at(bus.settings,"displays"),id)
    end
    -- The addon that the player moved, then the display of the category, then the shared stack.
    -- A notice that has appeared returns to the same display, while that display exists.
    local function placeOf(e)
        if e.place=="shared" or e.place and type(displayOf(e.place))=="table" then return e.place end
        if detached(e.source) then return "own:"..e.source.id end
        local id=rule(e.category,"display")
        local place=validText(id) and "display:"..id
        return place and type(displayOf(place))=="table" and place or "shared"
    end
    -- One look for all notices. A display and an addon in its own group can have their own.
    local function lookOf(place)
        local id=place:match("^own:(.+)$")
        local source=id and bus.sources[id]
        if source then return choice(source,"own") end
        return displayOf(place)
    end
    local function look(place,key)
        local v=at(lookOf(place),key)
        if v==nil or not good[key](v) then v=at(bus.settings,key) end
        if v~=nil and good[key](v) then return v end
    end
    -- Icons follow the text until the player gives them their own opacity.
    local function iconOpacity(place)
        for _,t in ipairs({lookOf(place) or {},bus.settings or {}}) do
            for _,key in ipairs({"iconOpacity","textOpacity"}) do
                local v=at(t,key)
                if v~=nil and level(v) then return v end
            end
        end
        return 1
    end
    local function scaleOf(place) return look(place,"scale") or 1 end
    local function limit(place)
        -- Each group has its own number. It does not follow the main group.
        local rows=at(place=="shared" and bus.settings or lookOf(place),"rows")
        if rows==nil or not good.rows(rows) then rows=3 end
        return math.max(1,math.min(rows,math.floor((UIParent:GetHeight()/scaleOf(place)+8)/64)))
    end
    local function spotOf(t)
        local spot={point=at(t,"point"),x=at(t,"x"),y=at(t,"y")}
        if spot.point~=nil and good.point(spot.point) and finite(spot.x) and finite(spot.y) then return spot end
    end
    local function home() return {point="TOP",x=0,y=-140} end
    -- The screen area of a full stack: left, top, right and bottom, measured from the top left.
    local function area(place,spot)
        local s,W,H=scaleOf(place),UIParent:GetWidth(),UIParent:GetHeight()
        local w,h,tall=280*s,56*s,(limit(place)*64-8)*s
        local ax=spot.point:find("LEFT") and 0 or spot.point:find("RIGHT") and 1 or .5
        local ay=spot.point:find("TOP") and 0 or spot.point:find("BOTTOM") and 1 or .5
        local left=math.max(0,math.min(W-w,spot.x+(W-w)*ax))
        local top=math.max(0,math.min(H-h,(H-h)*ay-spot.y))
        local grow=look(place,"grow")
        if grow=="up" or not grow and top+h/2>H/2 then top=top+h-tall end
        top=math.max(0,math.min(H-tall,top))
        return left,top,left+w,top+tall
    end
    -- A place that the player never chose starts clear of the others, if the screen has room.
    local function free(place)
        local taken={{area("shared",spotOf(bus.settings) or home())}}
        local displays=at(bus.settings,"displays")
        for id,t in pairs(type(displays)=="table" and displays or {}) do
            local spot=spotOf(t)
            if spot and validText(id) and "display:"..id~=place then taken[#taken+1]={area("display:"..id,spot)} end
        end
        for id,source in pairs(bus.sources) do
            local own="own:"..id
            local drawn=bus.root and bus.root.places[own]
            local live=bus.shown[own] and #bus.shown[own]>0
            local spot=(live or detached(source)) and own~=place and (spotOf(choice(source,"own")) or drawn and drawn.spot)
            if spot then taken[#taken+1]={area(own,spot)} end
        end
        -- Try the usual spots first, then right beside each taken area.
        local s,W,H=scaleOf(place),UIParent:GetWidth(),UIParent:GetHeight()
        local w,h,tall=280*s,56*s,(limit(place)*64-8)*s
        local edge=(W-w)/2
        local xs,ys={0,-w-16,w+16,-2*w-32,2*w+32,-edge,edge},{}
        for y=140,H-h,64 do ys[#ys+1]=y end
        for _,top in ipairs({0,H-tall}) do ys[#ys+1]=top; ys[#ys+1]=top+tall-h end
        for _,t in ipairs(taken) do
            xs[#xs+1]=t[1]-w/2-W/2
            xs[#xs+1]=t[3]+w/2-W/2
            for _,top in ipairs({t[4],t[2]-tall}) do ys[#ys+1]=top; ys[#ys+1]=top+tall-h end
        end
        for _,y in ipairs(ys) do
            for _,x in ipairs(xs) do
                local clear=math.abs(x)<=edge+.01 and y>=0 and y<=H-h+.01
                if clear then
                    local left,top,right,bottom=area(place,{point="TOP",x=x,y=-y})
                    for _,t in ipairs(taken) do
                        clear=clear and (right<=t[1]+.01 or left>=t[3]-.01 or bottom<=t[2]+.01 or top>=t[4]-.01)
                    end
                end
                if clear then return {point="TOP",x=x,y=-y} end
            end
        end
        return home()
    end

    -- Every addon keeps a copy of the shared settings. The newest player change wins.
    local function clone(t)
        local copy={}
        for k,v in pairs(t) do
            if not secret(v) then copy[k]=type(v)=="table" and clone(v) or v end
        end
        return copy
    end
    -- Settings that no player changed have no stamp, so they never win.
    local function stamped(t) return finite(at(t,"changed")) and finite(at(t,"revision")) and validText(at(t,"writer")) end
    local function newer(a,b)
        if not stamped(a) then return false end
        if not stamped(b) then return true end
        for _,key in ipairs({"changed","revision"}) do
            local x,y=at(a,key),at(b,key)
            x,y=finite(x) and x or 0,finite(y) and y or 0
            if x~=y then return x>y end
        end
        return tostring(at(a,"writer"))>tostring(at(b,"writer"))
    end
    skin.sync={secret=secret,at=at,clone=clone,stamped=stamped,newer=newer,finite=finite}
    local function store(source)
        local saved=source.saved
        if newerSaved(source) or not bus.settings or secret(saved.notices) then return end
        if type(saved.notices)~="table" then saved.notices={} end
        if saved.notices.version==nil then saved.notices.version=1 end
        saved.notices.shared=clone(bus.settings)
    end
    -- Give the shared settings to every addon, and tell the open settings handles.
    local function share(except)
        for _,list in ipairs({bus.sources,bus.handles}) do
            for _,other in pairs(list) do if other~=except then store(other) end end
        end
        for _,h in pairs(bus.handles) do h.stale=true end
        impl.Settle()
    end
    -- Mutes and maximums have their own stamp, so they win or lose apart from the look and the displays.
    local function rulesOf(t)
        local own=at(t,"rules")
        if own==nil then return t end
        return own
    end
    local function stampOf(t) return {changed=t.changed,revision=t.revision,writer=t.writer} end
    local function takeRules(from)
        local stamp=rulesOf(from)
        if not newer(stamp,rulesOf(bus.settings)) then return false end
        bus.settings=bus.settings or {}
        for _,kind in ipairs({"addons","categories"}) do
            local all,theirs=child(bus.settings,kind),at(from,kind)
            for _,t in pairs(all) do if type(t)=="table" then t.muted,t.maximum=nil,nil end end
            for id,t in pairs(type(theirs)=="table" and theirs or {}) do
                local quiet,most=at(t,"muted"),at(t,"maximum")
                if not flag(quiet) then quiet=nil end
                if not good.maximum(most) then most=nil end
                if validText(id) and (quiet~=nil or most) then
                    local entry=child(all,id)
                    entry.muted,entry.maximum=quiet,most
                end
            end
        end
        bus.settings.rules=stampOf(stamp)
        return true
    end
    local function join(source)
        local why=newerSaved(source)
        if why=="protected" then return end
        local shared=at(at(source.saved,"notices"),"shared")
        shared=type(shared)=="table" and clone(shared) or nil
        -- LTT does not use or change settings from a newer version, but the mutes and maximums in them count.
        local before,news=bus.settings,false
        if not why and newer(shared,before) then
            bus.settings,news=clone(shared),true
            takeRules(before)
        else news=takeRules(shared) end
        if news then share(source) end
        if bus.settings and (newer(bus.settings,shared) or newer(rulesOf(bus.settings),rulesOf(shared))) then store(source) end
    end
    local function blocked(e) return rank[e.urgency]<=2 and InCombatLockdown() end
    local function drop(list,e)
        for i,other in ipairs(list) do if other==e then table.remove(list,i); return i end end
    end
    -- Every live notice of one source, shown ones first.
    local function each(source)
        local found={}
        for _,list in pairs(bus.shown) do
            for _,e in ipairs(list) do if e.source==source then found[#found+1]=e end end
        end
        for _,e in ipairs(bus.waiting) do if e.source==source then found[#found+1]=e end end
        return found
    end

    local function onUpdate(_,elapsed) bus.impl.Tick(elapsed) end
    local function onEvent(_,event) bus.impl.Event(event) end
    local function listen()
        bus.frame:RegisterEvent("PLAYER_REGEN_DISABLED")
        bus.frame:RegisterEvent("PLAYER_REGEN_ENABLED")
        bus.frame:SetScript("OnEvent",onEvent)
    end
    function impl.Wake()
        if not bus.frame then
            bus.frame=CreateFrame("Frame")
            listen()
        end
        bus.frame:SetScript("OnUpdate",onUpdate)
    end

    -- One fixed-size row for each notice, so every addon's notices look alike. Rows take no clicks.
    local bars={
        very_low=function(t) return 2,skin.tone(t,"muted","notice.bar.very-low",.45,.48,.53) end,
        low=function(t) return 3,skin.tone(t,"info","notice.bar.low",.35,.66,.9) end,
        normal=function(t) return 3,skin.tone(t,"text","notice.bar.normal",.89,.9,.92) end,
        high=function(t) return 5,skin.tone(t,"warning","notice.bar.high",.94,.63,.19) end,
        emergency=function(t) return 5,skin.tone(t,"error","notice.bar.emergency",1,.29,.26) end,
    }
    local function newRow(parent)
        local row=CreateFrame("Frame",nil,parent)
        row:SetSize(280,56)
        -- Each row is one piece, so a row can have its own strata.
        row:SetFlattensRenderLayers(true)
        row.fill=color(row,skin.tone(row,"surface","toast.panel.fill",0,0,0,1))
        row.edges={}
        for i,points in ipairs({{"TOPLEFT","BOTTOMLEFT"},{"TOPLEFT","TOPRIGHT"},
                {"BOTTOMLEFT","BOTTOMRIGHT"},{"TOPRIGHT","BOTTOMRIGHT"}}) do
            local t=row:CreateTexture(nil,"ARTWORK")
            t:SetPoint(points[1])
            t:SetPoint(points[2])
            t:SetWidth(2)
            t:SetHeight(2)
            row.edges[i]=t
        end
        row.icon=row:CreateTexture(nil,"ARTWORK")
        row.icon:SetPoint("LEFT",12,0)
        row.icon:SetSize(32,32)
        row.title=label(row,"GameFontHighlight","",0,0,100,"toast")
        row.title:SetMaxLines(1)
        row.title:SetWordWrap(false)
        row.detail=label(row,"GameFontHighlightSmall","",0,0,100,"toast")
        row.detail:SetMaxLines(2)
        row.detail:SetJustifyV("TOP")
        return row
    end
    local function paintRow(row,e,place)
        row.notice=e
        -- A sample shows above open windows and below questions. A real notice never covers a window.
        row:SetFrameStrata(e.temporary and "FULLSCREEN" or "HIGH")
        local tint=look(place,"color")
        if tint then row.fill:SetColorTexture(tint[1],tint[2],tint[3],1)
        else row.fill:SetColorTexture(skin.tone(row.fill,"surface","toast.panel.fill",0,0,0,1)) end
        row.fill:SetAlpha(look(place,"opacity") or 1)
        for i,t in ipairs(row.edges) do
            local width,r,g,b=bars[e.urgency](t)
            t:SetColorTexture(r,g,b,1)
            if i==1 then t:SetWidth(width) end
            t:SetShown(i==1 or e.urgency=="emergency")
        end
        row.icon:SetTexture(e.image)
        row.icon:SetShown(e.image~=nil)
        local x=e.image and 52 or 14
        row.title:SetTextColor(skin.tone(row.title,"heading","toast.panel.title",1,1,1))
        row.detail:SetTextColor(skin.tone(row.detail,"muted","toast.panel.subtitle",.8,.8,.8))
        -- Setting a text color makes the text opaque again, so the opacity comes after it.
        local words=look(place,"textOpacity") or 1
        row.title:SetAlpha(words)
        row.detail:SetAlpha(words)
        row.icon:SetAlpha(iconOpacity(place))
        row.title:SetWidth(272-x)
        row.detail:SetWidth(272-x)
        row.title:SetText(e.title)
        local first=row.title:GetStringHeight()
        local second=0
        if e.detail then
            -- Cut text can still measure as if it had every line, so measure one line first.
            -- Some languages use taller letters. Then one line of detail must do.
            row.detail:SetHeight(0)
            row.detail:SetText("A")
            local line=row.detail:GetStringHeight()
            row.detail:SetText(e.detail)
            local tall=math.min(row.detail:GetStringHeight(),first+3+line*2>52 and line or line*2)
            row.detail:SetHeight(tall+1)
            second=tall+3
        else row.detail:SetText("") end
        row.detail:SetShown(e.detail~=nil)
        local y=math.max(2,(56-first-second)/2)
        row.title:ClearAllPoints()
        row.title:SetPoint("TOPLEFT",x,-y)
        row.detail:ClearAllPoints()
        row.detail:SetPoint("TOPLEFT",x,-y-first-3)
        row:Show()
    end
    local function put(p,place,own,at)
        p:SetScale(scaleOf(place))
        p:SetSize(280,56)
        -- Without a saved place, keep the first one that was free.
        p.spot=at or spotOf(own) or place=="shared" and home() or p.spot or free(place)
        local spot=lib.FitPosition(p,UIParent,p.spot)
        p:ClearAllPoints()
        p:SetPoint(spot.point,UIParent,spot.point,spot.x,spot.y)
    end
    -- The player's choice, or away from the nearer screen edge.
    local function growsUp(p,place)
        local grow=look(place,"grow")
        return grow=="up" or not grow and (p:GetTop()+p:GetBottom())/2<UIParent:GetHeight()/p:GetScale()/2
    end
    -- The first notice takes the player's spot. The others follow in the direction of growth.
    local function arrange(p,place,list)
        -- The frame marks the first notice. Move the stack only as far as the screen needs.
        local top,bottom=p:GetTop(),p:GetBottom()
        local extra,first,step=(#list-1)*64,0,-64
        if top and bottom and #list>0 then
            local height=UIParent:GetHeight()/p:GetScale()
            if growsUp(p,place) then first,step=math.min(0,height-top-extra),64
            else first=math.max(0,extra-bottom) end
        end
        for i,e in ipairs(list) do
            local row=p.rows[i] or newRow(p)
            p.rows[i]=row
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT",0,first+(i-1)*step)
            paintRow(row,e,place)
        end
        for i=#list+1,#p.rows do
            p.rows[i].notice=nil
            p.rows[i]:Hide()
        end
    end
    local function drawPlace(place,live)
        local p=bus.root.places[place]
        if not p then
            if #live==0 then return end
            p=CreateFrame("Frame",nil,bus.root)
            p.rows={}
            bus.root.places[place]=p
        end
        if #live>0 then
            local own=bus.settings
            if place:find("^own:") then own=choice(live[1].source,"own")
            elseif place~="shared" then own=displayOf(place) end
            -- A removed display keeps its place until its last notice ends.
            if type(own)=="table" or place=="shared" or place:find("^own:") or not p:GetPoint() then
                put(p,place,own)
            end
        end
        -- The most important notice comes first.
        local sorted={unpack(live)}
        table.sort(sorted,function(a,b)
            if a.urgency~=b.urgency then return rank[a.urgency]>rank[b.urgency] end
            return a.turn<b.turn
        end)
        arrange(p,place,sorted)
    end
    local function draw()
        if bus.dirty then
            bus.dirty=false
            if not bus.root then
                bus.root=CreateFrame("Frame",nil,UIParent)
                bus.root:SetFrameStrata("HIGH")
                bus.root.places={}
            end
            for place,live in pairs(bus.shown) do drawPlace(place,live) end
        end
        for _,p in pairs(bus.root and bus.root.places or {}) do
            for _,row in ipairs(p.rows) do
                if row.notice then row:SetAlpha(math.max(0,math.min(1,row.notice.left/fade))) end
            end
        end
    end

    local function record(e,result)
        return {id=e.id,source=e.source.id,sourceTitle=e.source.title,type=e.type,key=e.key,title=e.title,
            detail=e.detail,image=e.image,urgency=e.urgency,requested=e.requested,at=e.at,count=e.count,result=result,
            category=e.category,origin=e.origin and e.origin.id,originTitle=e.origin and e.origin.title,
            temporary=e.temporary,private=e.private}
    end
    local function emit(e,result)
        bus.dirty=true
        local r=record(e,result)
        bus.nextEvent=bus.nextEvent+1
        r.sequence=bus.nextEvent
        bus.events[#bus.events+1]=r
        bus.pending[#bus.pending+1]=r
        if #bus.events>100 then table.remove(bus.events,1) end
        impl.Wake()
    end
    -- An error in an addon's callback reaches the player's error display and stops nothing else.
    local function call(f,...) return xpcall(f,geterrorhandler(),...) end
    local function tell(to,r)
        local copy={}
        for k,v in pairs(r) do copy[k]=v end
        call(to.notify,r.result,copy)
    end
    -- One event at a time, to everyone. Events that a listener causes go out on the next update.
    local function deliver()
        local batch,new=bus.pending,{}
        bus.pending={}
        for _,to in pairs(bus.listeners) do if to.stored then new[#new+1]=to end end
        for _,to in ipairs(new) do
            local stored=to.stored
            to.stored=nil
            for _,r in ipairs(stored) do if to.live then tell(to,r) end end
        end
        for _,r in ipairs(batch) do
            bus.delivered=r.sequence
            local all={}
            for _,to in pairs(bus.listeners) do all[#all+1]=to end
            for _,to in pairs(bus.sources) do if to.notify then all[#all+1]=to end end
            for _,to in ipairs(all) do
                -- A listener that joined just now hears this one after the stored events, on the next update.
                if to.stored then
                    if r.sequence>to.heard then to.heard=r.sequence; to.stored[#to.stored+1]=r end
                -- A source hears only its own notices.
                elseif to.live and r.sequence>to.heard and (not to.saved or r.source==to.id) then tell(to,r) end
            end
        end
    end

    local function finish(e,result)
        e.done=true
        emit(e,result)
    end
    local function cancel(e,result)
        if e.done then return end
        drop(bus.waiting,e)
        for _,list in pairs(bus.shown) do drop(list,e) end
        finish(e,result or "cancelled")
    end
    local function waits(e)
        if not e.waited then e.waited=true; emit(e,"waited") end
    end

    -- Take a shown notice off the screen. It returns without a sound or a second shown event.
    local function setAside(e)
        e.waited=true
        bus.waiting[#bus.waiting+1]=e
        emit(e,"waited")
    end

    -- Combat can outlast the reason for a notice. Ask before it shows.
    local function recheck()
        local held={}
        for _,e in ipairs(bus.waiting) do if e.held and not blocked(e) then held[#held+1]=e end end
        for _,e in ipairs(held) do
            -- An earlier callback can finish this notice, or send newer content for it.
            if e.held and not e.done then
                e.held=nil
                local count,good=e.count,not muted(e.source,e.category,e.origin)
                if good and e.source.valid then
                    local ok,answer=call(e.source.valid,record(e))
                    good=ok and not secret(answer) and answer
                end
                -- The callback can send newer content for the same key. Its answer is about the old one.
                if not good and e.count==count then cancel(e,not e.seen and muted(e.source,e.category,e.origin) and "muted" or nil) end
            end
        end
    end
    -- The higher level first. Then a replaced notice, a source that was not served last, the oldest.
    local function before(a,b,served)
        if a.urgency~=b.urgency then return rank[a.urgency]>rank[b.urgency] end
        if a.replaced~=b.replaced then return a.replaced==true end
        local last=served[a.urgency]
        if (a.source.id==last)~=(b.source.id==last) then return b.source.id==last end
        return a.arrival<b.arrival
    end
    local function turn() bus.nextArrival=bus.nextArrival+1; return bus.nextArrival end
    -- Fill one place from its ready notices. Add each first appearance to fresh.
    local function fill(place,ready,fresh)
        local live,served=bus.shown[place] or {},bus.served[place] or {}
        bus.shown[place],bus.served[place]=live,served
        local began=bus.nextArrival
        local function show(e,slot)
            drop(bus.waiting,e)
            drop(ready,e)
            bus.dirty=true
            live[slot],e.place=e,place
            if not e.replaced then served[e.urgency]=e.source.id end
            e.turn,e.replaced,e.held=turn(),nil,nil
            if not e.seen then
                e.seen=true
                fresh[#fresh+1]=e
                emit(e,"shown")
            end
        end
        for _,e in ipairs(ready) do
            if e.urgency~="very_low" then
                for i=#live,1,-1 do
                    if live[i].urgency=="very_low" then finish(table.remove(live,i),"expired") end
                end
                break
            end
        end
        while #live<limit(place) and #ready>0 do
            local best=ready[1]
            for _,e in ipairs(ready) do if before(e,best,served) then best=e end end
            if best.urgency=="very_low" and #live>0 then break end
            show(best,#live+1)
        end
        -- Only a new emergency that meets a full place replaces a notice, and only in its first update.
        -- Without both limits, a burst of emergencies would flash past the player.
        while true do
            local best,slot
            for _,e in ipairs(ready) do
                if e.urgency=="emergency" and not e.tried and not e.seen and (not best or before(e,best,served)) then best=e end
            end
            for i,old in ipairs(live) do
                local now=slot and live[slot]
                if old.turn<=began and (not now or rank[old.urgency]<rank[now.urgency]
                    or old.urgency==now.urgency and old.turn<now.turn) then slot=i end
            end
            if not best or not slot then break end
            local old=live[slot]
            show(best,slot)
            old.tried,old.replaced=true,true
            setAside(old)
        end
        for _,e in ipairs(ready) do
            if e.urgency=="emergency" then e.tried=true end
            if e.urgency=="very_low" then
                drop(bus.waiting,e)
                finish(e,e.seen and "expired" or "skipped")
            else waits(e) end
        end
    end
    local function play(fresh)
        local top=0
        for _,e in ipairs(fresh) do top=math.max(top,rank[e.urgency]) end
        for _,e in ipairs(fresh) do
            local sound=e.sound
            if sound and rank[e.urgency]==top then
                if sound.id then pcall(PlaySound,sound.id,sound.channel)
                else pcall(PlaySoundFile,sound.file,sound.channel) end
                return
            end
        end
    end
    -- The list of addons or a profile changed, so open settings pages must draw again.
    local function refreshPages()
        for _,h in pairs(bus.handles) do h.stale=true end
        impl.Wake()
    end
    local function refreshPanel()
        if bus.panel and bus.panel.frame:IsShown() then call(bus.panel.Refresh) end
        -- The settings that addons show on their own pages.
        for f,redraw in pairs(bus.views) do if f:IsVisible() then call(redraw) end end
    end
    impl.Redraw=refreshPanel
    -- Combat holds the low levels, even if it ends before the next update.
    function impl.Event(event)
        if event=="PLAYER_REGEN_DISABLED" then
            if bus.move then bus.move.Finish(false) end
            for _,source in pairs(bus.sources) do
                for _,e in ipairs(each(source)) do if rank[e.urgency]<=2 then e.held=true end end
            end
        end
        refreshPanel()
        impl.Wake()
    end
    function impl.Tick(elapsed)
        -- A callback can change settings again. That change is for the next update.
        local stale={}
        for _,h in pairs(bus.handles) do if h.stale then h.stale=nil; stale[#stale+1]=h end end
        for _,list in pairs(bus.shown) do
            local i,crowded=1,#list>1
            while list[i] do
                local e=list[i]
                -- A repeat can change the level of a shown notice, and combat can start.
                local quiet=e.urgency=="very_low" and crowded
                if (e.held or blocked(e)) and not quiet then
                    table.remove(list,i)
                    e.held=true
                    setAside(e)
                else
                    e.left=e.left-elapsed
                    if e.left<=0 or quiet then
                        table.remove(list,i)
                        finish(e,"expired")
                    else i=i+1 end
                end
            end
        end
        for _,e in ipairs(bus.waiting) do e.urgency=levelOf(e.source,e.requested,e.category,e.origin) end
        recheck()
        -- Fewer places than before: the least important and newest notices wait again.
        for place,list in pairs(bus.shown) do
            while #list>limit(place) do
                local last=1
                for i,e in ipairs(list) do
                    local old=list[last]
                    if rank[e.urgency]<rank[old.urgency] or e.urgency==old.urgency and e.turn>old.turn then last=i end
                end
                setAside(table.remove(list,last))
            end
        end
        local places,ready={},{}
        for _,e in ipairs(bus.waiting) do
            if blocked(e) then
                e.held=true
                waits(e)
            else
                local place=placeOf(e)
                if not ready[place] then ready[place]={}; places[#places+1]=place end
                table.insert(ready[place],e)
            end
        end
        local fresh={}
        for _,place in ipairs(places) do fill(place,ready[place],fresh) end
        play(fresh)
        draw()
        -- Held notices need no clock. The end of combat wakes the bus.
        local busy=false
        for _,list in pairs(bus.shown) do busy=busy or #list>0 end
        for _,h in pairs(bus.handles) do busy=busy or h.stale end
        if not busy then bus.frame:SetScript("OnUpdate",nil) end
        if #bus.pending>0 then refreshPanel() end
        deliver()
        for _,h in ipairs(stale) do if h.live and h.changed then call(h.changed) end end
    end

    -- A full source makes room for a more important notice. The least important waiting one goes first.
    -- Only an emergency can end a shown one.
    local function makeRoom(source,urgency,mine)
        local least
        local function look(list)
            for _,e in ipairs(list) do
                if e.source==source and rank[e.urgency]<rank[urgency] and (not least or rank[e.urgency]<=rank[least.urgency]) then least=e end
            end
        end
        look(bus.waiting)
        if not least and urgency=="emergency" then look(mine) end
        if not least then return false end
        drop(bus.waiting,least)
        for _,list in pairs(bus.shown) do drop(list,least) end
        finish(least,least.seen and "expired" or "skipped")
        return true
    end
    function impl.Send(source,notice)
        if not source.live then return nil,"released" end
        local o,why=read(notice,noticeFields)
        if not o then return nil,why end
        if not source.enabled then return false,"disabled" end
        local requested=o.urgency or "normal"
        local category=categoryOf(source,o.category)
        -- A demo or test. It shows as usual, but an addon that keeps a history leaves it out.
        -- A private notice also shows as usual, but no addon may save or repeat it.
        local temporary,private=source.temporary or o.temporary or nil,source.private or o.private or nil
        local e={source=source,type=o.type,key=o.key,category=category,temporary=temporary,private=private,at=time(),count=1}
        local muted=muted(source,category,o.origin)
        local mine=each(source)
        for _,old in ipairs(mine) do
            if not muted and o.key~=nil and old.key==o.key then
                if old.type~=o.type then return nil,"type" end
                if old.temporary~=temporary then return nil,"temporary" end
                if old.private~=private then return nil,"private" end
                old.count,e=old.count+1,old
            end
        end
        -- A repeat keeps the category it started with, so it stays in its display.
        local urgency=levelOf(source,requested,e.category,o.origin)
        e.title,e.detail,e.sound,e.origin=o.title,o.detail,o.sound,o.origin
        -- Without its own picture, a notice shows the icon of the addon that it belongs to.
        local from=o.origin and bus.sources[o.origin.id]
        e.image=o.image or from and from.icon or source.icon
        e.requested,e.urgency=requested,urgency
        -- A repeat keeps the combat hold unless it raises the level.
        e.held=blocked(e) or e.held and rank[urgency]<=2 or nil
        if e.id then emit(e,"updated"); return true end
        if not muted and #mine>=20 and not makeRoom(source,urgency,mine) then return false,"full" end
        bus.nextNotice=bus.nextNotice+1
        e.id=bus.nextNotice
        -- This is not a failure. An addon that shows its own message after a failure must stay quiet here.
        if muted then finish(e,"muted"); return true,"muted" end
        e.arrival=turn()
        e.left=math.min(o.duration or times[urgency],15)+fade
        bus.waiting[#bus.waiting+1]=e
        impl.Wake()
        return true
    end
    function impl.Cancel(source,key)
        if not source.live then return nil,"released" end
        if secret(key) then return nil,"protected" end
        for _,e in ipairs(each(source)) do if key==nil or e.key==key then cancel(e) end end
        return true
    end
    local function entryOf(source)
        local notices=child(source.saved,"notices")
        if notices and at(notices,"version")==nil then notices.version=1 end
        return child(child(notices,"scopes"),source.scope)
    end
    -- Another profile or registration must not inherit the automatic place.
    local function forget(source)
        local p=bus.root and bus.root.places["own:"..source.id]
        if p then p.spot=nil end
    end
    -- The place of the addon's own group. Without one, LTT picks a free place again.
    function impl.PlaceOwn(source,spot)
        local own=child(entryOf(source),"own")
        if not own then return nil,"protected" end
        own.point,own.x,own.y=spot.point or nil,spot.x or nil,spot.y or nil
        forget(source)
        return true
    end
    function impl.SetScope(source,scope)
        if not source.live then return nil,"released" end
        if secret(scope) then return nil,"protected" end
        if scope==nil then scope="default" end
        if not validText(scope) then return nil,"scope" end
        if scope~=source.scope then
            impl.Cancel(source)
            source.scope=scope
            forget(source)
            if bus.move and bus.move.place=="own:"..source.id then bus.move.Finish(false) end
            refreshPanel()
            refreshPages()
        end
        return true
    end
    -- For a deleted, reset or copied profile. The next Migrate starts again for a scope without settings.
    function impl.ForgetScope(source,scope,from)
        if not source.live then return nil,"released" end
        if secret(scope) or secret(from) then return nil,"protected" end
        if scope==nil then scope=source.scope end
        if not validText(scope) or from~=nil and not validText(from) then return nil,"scope" end
        if newerSaved(source) then return nil,newerSaved(source) end
        if scope==from then return true end
        local scopes=entryOf(source) and at(source.saved.notices,"scopes")
        if not scopes then return nil,"protected" end
        local kept=from and at(scopes,from)
        scopes[scope]=type(kept)=="table" and not secret(kept) and clone(kept) or nil
        if scope==source.scope then
            forget(source)
            if bus.move and bus.move.place=="own:"..source.id then bus.move.Finish(false) end
            share()
        end
        return true
    end
    function impl.CopyScope(source,from)
        if not secret(from) and from==nil then return nil,"scope" end
        return impl.ForgetScope(source,nil,from)
    end
    function impl.SetEnabled(source,enabled)
        if not source.live then return nil,"released" end
        if secret(enabled) then return nil,"protected" end
        source.enabled=enabled and true or false
        if not source.enabled then impl.Cancel(source) end
        return true
    end
    -- Take over the place and the look that the player gave this addon's old notices, each once for each scope.
    -- An old look keeps the addon in its own group, so it changes no other addon.
    function impl.Migrate(source,old)
        if not source.live then return nil,"released" end
        if newerSaved(source) then return nil,newerSaved(source) end
        if secret(old) then return nil,"protected" end
        if old~=nil and type(old)~="table" then return nil,"place" end
        local values,styled,placed
        if old then
            local why
            local fields={{"point",good.point},{"x",finite},{"y",finite},{"locked",flag}}
            for _,field in ipairs(ownFields) do fields[#fields+1]={field[1],field[2]} end
            values,why=read(old,fields)
            if not values then return nil,why end
            for _,field in ipairs(ownFields) do if values[field[1]]~=nil then styled=true end end
            placed=values.locked==nil and not styled or values.point~=nil or values.x~=nil or values.y~=nil
            for _,key in ipairs({"point","x","y"}) do
                if placed and values[key]==nil then return nil,key end
            end
        end
        local entry=entryOf(source)
        if not entry then return nil,"protected" end
        local first=not entry.migrated
        if not first and (entry.styled or not styled) then return false,"migrated" end
        -- A choice that the player already made for shared notices wins.
        local free=entry.detached==nil and entry.own==nil
        entry.migrated=true
        -- The addon joins the shared stack. Its old place and look wait for "Show in its own group".
        if first and free and values then
            entry.locked=values.locked or nil
            if placed then entry.own={point=values.point,x=values.x,y=values.y} end
        end
        if styled then
            entry.styled=true
            local own=child(entry,"own")
            for _,field in ipairs(ownFields) do
                local key=field[1]
                if own and at(own,key)==nil and not secret(own[key]) then own[key]=values[key] end
            end
        end
        if values then share() end
        return true
    end
    function impl.Release(source)
        if not source.live then return true end
        impl.Cancel(source)
        source.live=false
        if bus.sources[source.id]==source then bus.sources[source.id]=nil end
        forget(source)
        if bus.move and not bus.move.Valid() then bus.move.Finish(false) end
        refreshPanel()
        refreshPages()
        return true
    end
    function impl.ReleaseListener(listener)
        listener.live=false
        if bus.listeners[listener.id]==listener then bus.listeners[listener.id]=nil end
        return true
    end

    -- Settings handles. A change touches only the fields it has. False clears a field.
    local function assign(entry,values,fields)
        for _,field in ipairs(fields) do
            local v=values[field[1]]
            if v==false and field[2]~=flag then entry[field[1]]=nil elseif v~=nil then entry[field[1]]=v end
        end
    end
    -- A player change gets a new stamp, so it wins in every addon's copy.
    local function changed(h,rules)
        local s=bus.settings
        -- Settings without a rules stamp use one stamp for both. Keep it when the rules do not change.
        if not stamped(at(s,"rules")) then s.rules=s.rules==nil and stamped(s) and stampOf(s) or {changed=0,revision=0,writer=h.id} end
        s.changed=math.max(time(),finite(at(s,"changed")) and s.changed or 0,s.rules.changed)
        s.revision=math.max(finite(at(s,"revision")) and s.revision or 0,s.rules.revision)+1
        s.writer=h.id
        if rules then s.rules=stampOf(s) end
    end
    -- One coordinate alone gets the others from the usual place.
    local function complete(entry,spot)
        for _,key in ipairs({"point","x","y"}) do if not good[key](entry[key]) then entry[key]=spot[key] end end
    end
    -- New settings also count for the notices that show or wait now.
    function impl.Settle()
        for _,source in pairs(bus.sources) do
            for _,e in ipairs(each(source)) do
                -- A mute that arrives late must read the same as one that was there at the start.
                if muted(source,e.category,e.origin) then cancel(e,not e.seen and "muted" or nil)
                else
                    e.urgency=levelOf(source,e.requested,e.category,e.origin)
                    if blocked(e) then e.held=true end
                end
            end
        end
        local move=bus.move
        if move then
            if move.Valid() then move.Draw() else move.Finish(false) end
        end
        bus.dirty=true
        impl.Wake()
    end
    local function writable(h)
        if not h.live then return nil,"released" end
        local why=newerSaved(h)
        if why=="version" then return nil,"version" end
        if why then return nil,"protected" end
        return true
    end
    function impl.Change(h,kind,id,values)
        local ok,why=writable(h)
        if not ok then return nil,why end
        if secret(id) or secret(values) then return nil,"protected" end
        if kind~="look" and not validText(id) then return nil,kind end
        if values==nil and (kind=="look" or kind=="addon") or values~=nil and type(values)~="table" then return nil,"fields" end
        local fields=settingFields[kind]
        local style,styled
        if values then
            if kind=="addon" then
                style,why=read(values,ownFields)
                if not style then return nil,why end
                styled=next(style)~=nil
            end
            values,why=read(values,fields)
            if not values then return nil,why end
            -- Without a known field nothing changes, so it must not win over the player's settings. An empty display is new.
            if next(values)==nil and not styled and (kind=="look" or kind=="category"
                or kind=="display" and displayOf("display:"..id)~=nil) then return true end
        end
        if kind=="addon" then
            local source=bus.sources[id]
            if not source then return nil,"addon" end
            local placed=values.point~=nil or values.x~=nil or values.y~=nil
            if placed or values.locked~=nil then
                -- Test everything first, so a refused change changes nothing.
                if newerSaved(source) then return nil,newerSaved(source) end
                local entry=entryOf(source)
                if not entry or secret(entry.own) then return nil,"protected" end
                if placed then
                    if not (values.point==false and values.x==false and values.y==false) and not spotOf(values) then return nil,"point" end
                    if values.locked~=false and choice(source,"locked")==true then return nil,"locked" end
                end
            end
            if values.detached~=nil then
                if newerSaved(source) then return nil,newerSaved(source) end
                if values.detached and source.temporary then return nil,"temporary" end
                local entry=entryOf(source)
                if not entry then return nil,"protected" end
                -- Another addon can have taken the automatic place that this one had before.
                if values.detached and entry.detached~=true then forget(source) end
                entry.detached=values.detached
            end
            if styled then
                if newerSaved(source) then return nil,newerSaved(source) end
                local own=child(entryOf(source),"own")
                if not own then return nil,"protected" end
                assign(own,style,ownFields)
            end
            if values.locked~=nil then entryOf(source).locked=values.locked or nil end
            if placed then
                ok,why=impl.PlaceOwn(source,values)
                if not ok then return nil,why end
            end
            if values.category~=nil or values.muted~=nil or values.maximum~=nil then
                bus.settings=bus.settings or {}
                assign(child(child(bus.settings,"addons"),id),values,ruleFields)
                changed(h,values.muted~=nil or values.maximum~=nil)
            end
        else
            bus.settings=bus.settings or {}
            if kind=="look" then
                assign(bus.settings,values,fields)
                if values.point~=nil or values.x~=nil or values.y~=nil then complete(bus.settings,home()) end
            else
                local all=child(bus.settings,kind=="display" and "displays" or "categories")
                if not values then all[id]=nil
                else
                    assign(child(all,id),values,fields)
                    if kind=="display" and not spotOf(all[id]) then
                        complete(all[id],free("display:"..id))
                    end
                end
            end
            changed(h,kind=="category" and (not values or values.muted~=nil or values.maximum~=nil))
        end
        share()
        return true
    end
    function impl.GetSettings(h)
        if not h.live then return nil,"released" end
        local all=clone(bus.settings or {})
        for _,field in ipairs(settingFields.look) do all[field[1]]=look("shared",field[1]) end
        all.color=all.color and clone(all.color)
        local spot=spotOf(all) or home()
        all.point,all.x,all.y=spot.point,spot.x,spot.y
        all.rows,all.scale,all.opacity=all.rows or 3,all.scale or 1,all.opacity or 1
        all.textOpacity,all.iconOpacity=all.textOpacity or 1,iconOpacity("shared")
        -- Leave out saved values that a setter would refuse.
        for key,fields in pairs({displays=settingFields.display,categories=settingFields.category}) do
            if type(all[key])~="table" then all[key]={} end
            for id,t in pairs(all[key]) do
                if not validText(id) or type(t)~="table" then all[key][id]=nil
                else for _,field in ipairs(fields) do
                    local v=t[field[1]]
                    if v~=nil and not field[2](v) then t[field[1]]=nil end
                end end
            end
        end
        -- Each source below has its own part. The rest is how the copies agree on the newest change.
        all.addons,all.rules,all.changed,all.revision,all.writer=nil,nil,nil,nil,nil
        all.order,all.sources,all.readOnly={unpack(categories)},{},newerSaved(h)~=nil
        for id,source in pairs(bus.sources) do
            local mine={title=source.title,icon=source.icon,scope=source.scope,
                defaultCategory=source.category or "other",temporary=source.temporary or nil,readOnly=newerSaved(source)~=nil}
            for _,field in ipairs(settingFields.addon) do
                local v=ofAddon(id,field[1])
                if field[1]=="detached" then v=choice(source,"detached"); if source.temporary then v=nil end end
                if field[1]=="locked" then v=choice(source,"locked") or nil end
                if field[1]=="point" or field[1]=="x" or field[1]=="y" then v=at(choice(source,"own"),field[1]) end
                if v~=nil and field[2](v) then mine[field[1]]=v end
            end
            for _,field in ipairs(ownFields) do
                local v=at(choice(source,"own"),field[1])
                if v~=nil and field[2](v) then mine[field[1]]=type(v)=="table" and clone(v) or v end
            end
            all.sources[id]=mine
        end
        return all
    end
    -- One display again. Mutes, maximums, the shared look and each addon's own place stay.
    function impl.Reset(h)
        local ok,why=writable(h)
        if not ok then return nil,why end
        bus.settings=bus.settings or {}
        bus.settings.displays=nil
        local all=at(bus.settings,"categories")
        for _,t in pairs(type(all)=="table" and all or {}) do if type(t)=="table" then t.display=nil end end
        for _,source in pairs(bus.sources) do
            if not source.temporary and choice(source,"detached")~=nil then entryOf(source).detached=nil end
        end
        changed(h)
        share()
        return true
    end

    -- Drag one sample to choose where the first notice shows. The real notices stay where they are until Done.
    local sample
    local function newSample()
        local p=CreateFrame("Frame",nil,UIParent)
        p:SetFrameStrata("FULLSCREEN_DIALOG")
        p:SetFlattensRenderLayers(true)
        p:SetMovable(true)
        p:SetClampedToScreen(true)
        p.rows={}
        p.buttons=CreateFrame("Frame",nil,p)
        p.buttons:SetSize(100,56)
        for i,save in ipairs({true,false}) do
            local b=assert(lib.NewControl(p.buttons,{kind="button",title=save and "Done" or CANCEL,width=100,
                run=function() if bus.move then bus.move.Finish(save) end end}))
            b.frame:SetPoint("TOPLEFT",0,(1-i)*30)
        end
        function p.Drag(f)
            f:EnableMouse(true)
            f:RegisterForDrag("LeftButton")
            f:SetScript("OnDragStart",function() p:StartMoving() end)
            f:SetScript("OnDragStop",function()
                p:StopMovingOrSizing()
                p.moved=true
                if bus.move then bus.move.Draw() end
            end)
        end
        p.Drag(p)
        return p
    end
    -- A source moves its own place. It joins the stack again when the player drops it there.
    function impl.Move(h,id,source)
        local ok,why=writable(h)
        if not ok then return nil,why end
        if secret(id) then return nil,"protected" end
        local place="shared"
        if source then
            if newerSaved(source) then return nil,newerSaved(source) end
            if not detached(source) then return nil,"shared" end
            if choice(source,"locked")==true then return nil,"locked" end
            place="own:"..source.id
        elseif id~=nil then
            if not validText(id) or type(displayOf("display:"..id))~="table" then return nil,"display" end
            place="display:"..id
            if at(displayOf(place),"locked")==true then return nil,"locked" end
        end
        if InCombatLockdown() then return nil,"combat" end
        if bus.move then return nil,"busy" end
        local p=sample or newSample()
        local drawn=bus.root and bus.root.places[place]
        sample,p.spot,p.moved=p,drawn and drawn.spot,nil
        put(p,place,source and choice(source,"own") or id and displayOf(place) or not source and bus.settings or nil)
        local move={handle=h,place=place}
        function move.Valid()
            if source then return source.live and not newerSaved(source) and detached(source) and choice(source,"locked")~=true end
            return place=="shared" or type(displayOf(place))=="table" and at(displayOf(place),"locked")~=true
        end
        function move.Draw()
            if p:GetScale()~=scaleOf(place) then put(p,place,nil,lib.CapturePosition(p,UIParent,"TOP")) end
            arrange(p,place,{{title="Drag to move",urgency="normal",
                detail=source and "Drop it on the shared stack to join it again."
                    or limit(place)==1 and "Notices show here."
                    or growsUp(p,place) and "Notices stack up from here." or "Notices stack down from here."}})
            p.Drag(p.rows[1])
            -- Keep the buttons on the screen.
            p.buttons:ClearAllPoints()
            if p:GetRight()+108<=UIParent:GetWidth()/p:GetScale() then p.buttons:SetPoint("TOPLEFT",p,"TOPRIGHT",8,0)
            elseif p:GetLeft()>=108 then p.buttons:SetPoint("TOPRIGHT",p,"TOPLEFT",-8,0)
            else p.buttons:SetPoint("RIGHT",p,"RIGHT",-4,0) end
            p.buttons:SetFrameLevel(p:GetFrameLevel()+10)
        end
        function move.Finish(save)
            if bus.move~=move then return end
            bus.move=nil
            p:StopMovingOrSizing()
            local x,y=p:GetCenter()
            local spot=lib.CapturePosition(p,UIParent,y<UIParent:GetHeight()/p:GetScale()/2 and "BOTTOM" or "TOP")
            x,y=x*p:GetScale(),UIParent:GetHeight()-y*p:GetScale() -- from the top left of the screen
            p:Hide()
            if not save or not spot or not writable(h) or not move.Valid() then return end
            if source then
                local mine=entryOf(source)
                local left,top,right,bottom=area("shared",spotOf(bus.settings) or home())
                if not mine then return end
                -- What counts is the sample that the player sees, not the length or direction of its group.
                if p.moved and x>=left and x<=right and y>=top and y<=bottom then mine.detached=nil
                else
                    local own=child(mine,"own")
                    if own then own.point,own.x,own.y=spot.point,spot.x,spot.y end
                end
                share()
                return
            end
            bus.settings=bus.settings or {}
            local entry=id and displayOf(place) or bus.settings
            entry.point,entry.x,entry.y=spot.point,spot.x,spot.y
            changed(h)
            share()
        end
        bus.move=move
        p:Show()
        move.Draw()
        return true
    end
    function impl.ReleaseSettings(h)
        h.live=false
        if bus.handles[h.id]==h then bus.handles[h.id]=nil end
        if bus.move and bus.move.handle==h then bus.move.Finish(false) end
        return true
    end
    -- One settings window for every addon. Its handle stays, so closing the window does not stop a move.
    local ourId="LibThatThat"
    local levelNames={very_low="Very low",low="Low",normal="Normal",high="High",emergency="No limit"}
    local function recent(parent)
        local f=CreateFrame("Frame",nil,parent)
        local text=label(f,"GameFontHighlightSmall","",0,0,100,"settings")
        return {frame=f,Refresh=function(width)
            local lines,last,listed,waiting={},{},{},{}
            for _,e in ipairs(bus.waiting) do waiting[e.id]=true end
            for i=#bus.events,1,-1 do
                local r=bus.events[i]
                -- An update can change the text of a notice. Many updates push its first event out of the list.
                local how=r.result=="muted" and " (muted)" or r.result=="skipped" and " (not shown)"
                    or (r.result=="shown" or r.result=="updated" and not waiting[r.id]) and ""
                last[r.id]=last[r.id] or r.title
                if how and not listed[r.id] and not r.private and #lines<10 then
                    listed[r.id]=true
                    lines[#lines+1]=r.sourceTitle..": "..last[r.id]..how
                end
            end
            text:SetWidth(width)
            text:SetText(#lines>0 and table.concat(lines,"\n") or "No notices yet.")
            f:SetSize(width,text:GetStringHeight()+4)
            return text:GetStringHeight()+4
        end}
    end
    -- The handle for every settings view of LTT itself. It stays, so closing a view does not stop a move.
    local function ours()
        local h=bus.handles[ourId]
        if not h then
            h={id=ourId,saved={},live=true}
            bus.handles[ourId]=h
        end
        h.changed=function() bus.impl.Redraw() end
        return h
    end
    function impl.ResetPosition(source)
        if not source.live then return nil,"released" end
        return impl.Change(ours(),"addon",source.id,{point=false,x=false,y=false})
    end
    function impl.Sample(source,text)
        local category=categoryOf(source)
        if muted(source,category) then return nil,"muted" end
        -- An older sample can stand in a group that the player just left.
        for _,e in ipairs(each(source)) do
            if e.type=="ltt.sample" and (e.category~=category or e.place and e.place~=placeOf({source=source,category=category})) then cancel(e) end
        end
        return impl.Send(source,{type="ltt.sample",key="ltt.sample",title=source.title,detail=text or "This is a sample notice.",
            image=source.icon,temporary=true})
    end
    function impl.ForAddon(h,id,action)
        if not h.live then return nil,"released" end
        if secret(id) then return nil,"protected" end
        local source=id~=nil and bus.sources[id]
        if not source then return nil,"addon" end
        if action=="Move" then return impl.Move(h,nil,source) end
        return impl.Sample(source)
    end
    -- The one sample button of an addon. shown() is false while the addon shows its messages in another way.
    local function sampleAction(source,strings,run,shown)
        local tr,id=gallery.reader(strings),source.id
        return {title=tr("Show sample"),disabled=function()
            local now=bus.sources[id]
            if not now then return tr("LTT cannot change the settings of this addon now.") end
            if shown and not shown() then return nil end
            return muted(now,categoryOf(now)) and tr("This addon is muted.") or nil
        end,run=type(run)=="function" and run or function()
            bus.impl.Sample(bus.sources[id],tr("This is a sample notice."))
        end}
    end
    local function panelItems(sources,embedded,strings,sample)
        local tr=gallery.reader(strings)
        -- An addon keeps its settings page when a newer copy loads, so always ask the newest copy.
        local impl=setmetatable({},{__index=function(_,key) return bus.impl[key] end})
        local h=ours()
        local function get(key) return impl.GetSettings(h)[key] end
        local function set(key,value)
            return impl.Change(h,"look",nil,{[key]=value or false})
        end
        local function fighting() return InCombatLockdown() and tr("You cannot move notices in combat.") or nil end
        -- A move that is still open gives way to the one that the player asks for now.
        local function start(source)
            if bus.move then bus.move.Finish(false) end
            impl.Move(h,nil,source)
        end
        -- The same controls for all notices and for one addon in its own group.
        local function lookItems(read,write,with)
            return gallery.lookItems({tr=tr,read=read,write=write,with=with},
                {rows=true,grow=true,scale=true,color=true,opacity=true,textOpacity=true,iconOpacity=true})
        end
        local plain={}
        for _,field in ipairs(ownFields) do plain[field[1]]=false end
        local items={}
        local function put(list) for _,item in ipairs(list) do items[#items+1]=item end end
        local allActions={{title=tr("Move"),disabled=fighting,run=function() start() end},
            {title=tr("Reset position"),run=function() impl.Change(h,"look",nil,home()) end},
            {title=tr("Default look"),run=function() impl.Change(h,"look",nil,plain) end}}
        local together={actions={{title=tr("Put everything in one stack"),run=function() impl.Reset(h) end}},visible=function()
            local all=impl.GetSettings(h)
            local split=next(all.displays)~=nil
            for _,mine in pairs(all.sources) do split=split or mine.detached==true and not mine.readOnly end
            return split
        end}
        -- What one addon has for itself.
        local function parts(source)
            -- Look the addon up each time. It can register again under the same name.
            local id=source.id
            local function now() return bus.sources[id] end
            local function scope() return now() and now().scope end
            local function mine() return impl.GetSettings(h).sources[id] or {} end
            local function choose(key,value) return impl.Change(h,"addon",id,{[key]=value or false}) end
            local function gone() return not now() and tr("LTT cannot change the settings of this addon now.") or nil end
            local function locked()
                return (not now() or newerSaved(now())) and tr("LTT cannot change the settings of this addon now.") or nil
            end
            local function apart() return mine().detached==true end
            local function fixed() return choice(now() or source,"locked")==true end
            local function check(title,key,disabled)
                return {title=title,kind="check",scope=scope,disabled=disabled,
                    get=function() return mine()[key]==true end,set=function(on) return choose(key,on) end}
            end
            local levels={}
            for i=5,1,-1 do levels[#levels+1]={id=order[i],title=tr(levelNames[order[i]])} end
            local own=check(tr("Show in its own group"),"detached",locked)
            own.help=tr("Gives this addon its own place and look.")
            function own.visible() return not (now() or source).temporary end
            local p={scope=scope,locked=locked,apart=apart,own=own,rules={
                {title=tr("Highest level"),kind="choice",scope=scope,choices=levels,disabled=gone,
                    get=function() return mine().maximum or "emergency" end,
                    set=function(v) return choose("maximum",v~="emergency" and v or nil) end},
                check(tr("Mute"),"muted",gone)}}
            function p.read(key)
                local set=mine()
                if set[key]~=nil then return set[key] end
                if key=="rows" then return 3 end
                if key=="iconOpacity" and set.textOpacity then return set.textOpacity end
                return get(key)
            end
            p.write=choose
            p.lock={title=tr("Lock position"),kind="check",scope=scope,disabled=locked,get=fixed,set=function(on)
                local entry=now() and not newerSaved(now()) and entryOf(now())
                if not entry then return false end
                entry.locked=on or nil
                share()
            end}
            p.actions={{title=tr("Move"),disabled=function()
                return locked() or fixed() and tr("The position is locked.") or fighting()
            end,run=function() start(now()) end},
            {title=tr("Reset position"),disabled=function() return locked() or fixed() and tr("The position is locked.") or nil end,
                run=function() impl.ResetPosition(now()) end},
            {title=tr("Use the look of all notices"),disabled=locked,run=function() impl.Change(h,"addon",id,plain) end}}
            return p
        end
        if embedded then
            -- One set of controls. The player picks what it changes, and a bar says so.
            local source=sources[1]
            local p=parts(source)
            if sample~=false then put({{actions={sampleAction(source,strings,sample)}}}) end
            put({{heading=source.title}})
            put(p.rules)
            source.picked=source.picked or {}
            put(gallery.targeted({tr=tr,picked=source.picked,redraw=function() bus.impl.Redraw() end,title=source.title,own=p.own,isOwn=p.apart,scope=p.scope,heading=tr("Look and place"),
                allText=function()
                    if not p.apart() then return tr("These settings change the notices of every compatible addon.") end
                    return tr("These settings change the shared notices. This addon keeps its own group.")
                end,
                ownText=tr("These settings change only the notices of this addon."),
                items=function(own,scoped)
                    local list=lookItems(function(key) if own() then return p.read(key) end return get(key) end,
                        function(key,value) if own() then return p.write(key,value) end return set(key,value) end,
                        {scope=scoped,disabled=function() return own() and p.locked() or nil end})
                    p.lock.visible=own
                    list[#list+1]=p.lock
                    list[#list+1]={actions=p.actions,visible=own}
                    list[#list+1]={actions=allActions,visible=function() return not own() end}
                    return list
                end}))
            put({together,{actions={{title=tr("All addons and recent notices"),disabled=function()
                return not bus.sources[source.id] and tr("LTT cannot change the settings of this addon now.") or nil
            end,run=function() impl.OpenSettings(bus.sources[source.id]) end}}}})
            return items
        end
        put({{heading=tr("All notices")}})
        put(lookItems(get,set))
        put({{actions=allActions},together})
        for _,source in ipairs(sources) do
            local p=parts(source)
            put({{heading=source.title},{actions={sampleAction(source,strings)}}})
            put(p.rules)
            put({p.own})
            put(lookItems(p.read,p.write,{scope=p.scope,disabled=p.locked,visible=p.apart}))
            p.lock.visible=p.apart
            put({p.lock,{actions=p.actions,visible=p.apart}})
        end
        put({{heading=tr("Recent notices")},{create=recent}})
        return items
    end
    function impl.OpenSettings(source)
        if not source.live then return nil,"released" end
        ours()
        if not bus.panel then
            -- Keep each layout, because the game never frees a frame.
            local form,forms=nil,{}
            -- Notices show at the top center by default, so start at the left.
            local width=math.max(340,math.min(440,(UIParent:GetWidth()-280)/2-24))
            local view=assert(lib.NewWindow({title="Shared notices",width=width,height=600,render=function(body,w)
                local sources,key={},""
                for _,s in pairs(bus.sources) do sources[#sources+1]=s end
                table.sort(sources,function(a,b) if a.title~=b.title then return a.title<b.title end return a.id<b.id end)
                for _,s in ipairs(sources) do key=key..s.id.."\n"..s.title.."\n" end
                if not forms[key] then
                    forms[key]=assert(lib.NewForm(body,panelItems(sources),function() bus.panel.Refresh() end))
                    forms[key].frame:SetPoint("TOPLEFT")
                end
                if form and form~=forms[key] then form.frame:Hide() end
                form=forms[key]
                form.frame:Show()
                return form.Refresh(w)
            end}))
            view.frame:ClearAllPoints()
            view.frame:SetPoint("LEFT",UIParent,"LEFT",12,0)
            bus.panel=view
        end
        bus.panel.Open()
        return true
    end
    -- For the commands of an addon. all=true is the look of all notices, false the one of the addon's own group.
    -- Without it, use the one that shows now.
    local function targetOf(source,all)
        if secret(all) or all==nil then return not detached(source) end
        return all
    end
    function impl.Look(source,all)
        if not source.live then return nil,"released" end
        all=targetOf(source,all)
        local from=impl.GetSettings(ours())
        local shown=from.sources[source.id]
        local look={}
        for _,field in ipairs(ownFields) do
            local name=field[1]
            look[name]=from[name]
            if not all then
                if name=="rows" then look.rows=3 end
                if name=="iconOpacity" and shown.textOpacity then look[name]=shown.textOpacity end
                if shown[name]~=nil then look[name]=shown[name] end
            end
        end
        look.locked,look.shared=choice(source,"locked")==true,not detached(source)
        return look
    end
    function impl.SetLook(source,fields,all)
        if not source.live then return nil,"released" end
        if secret(fields) then return nil,"protected" end
        if type(fields)~="table" then return nil,"fields" end
        local clean={}
        for _,field in ipairs(ownFields) do clean[field[1]]=fields[field[1]] end
        -- The lock belongs to the addon's own group.
        local lock=fields.locked
        if secret(lock) then return nil,"protected" end
        if lock~=nil and type(lock)~="boolean" then return nil,"locked" end
        if lock~=nil and newerSaved(source) then return nil,newerSaved(source) end
        if next(clean)~=nil or lock==nil then
            local ok,why
            if targetOf(source,all) then ok,why=impl.Change(ours(),"look",nil,clean)
            else ok,why=impl.Change(ours(),"addon",source.id,clean) end
            if not ok then return nil,why end
        end
        if lock~=nil then
            local entry=entryOf(source)
            if not entry then return nil,"protected" end
            entry.locked=lock or nil
            share()
        end
        return true
    end
    -- The same settings as one row of an addon's own form.
    function impl.NewSettings(source,parent,reflow,options)
        if not source.live then return nil,"released" end
        return gallery.settingsRow(parent,reflow,options,bus.views,function(strings)
            return panelItems({source},true,strings,options and options.sample)
        end)
    end
    function impl.SettingsTab(source,options)
        if not source.live then return nil,"released" end
        return gallery.settingsTab(options,"notices","Notices",function(parent,reflow,strings)
            return bus.impl.NewSettings(source,parent,reflow,{strings=strings,sample=false})
        end,function() return source.scope end,not (type(options)=="table" and options.sample==false) and function(o)
            return sampleAction(source,o.strings,o.sample,o.visible)
        end or nil)
    end

    -- For an addon that lets the player choose how all shared notices show.
    function lib.NoticeSettings(id,options)
        if secret(id) then return nil,"protected" end
        if not validText(id) then return nil,"id" end
        local h,why=read(options,{{"saved",function(v) return type(v)=="table" end,true},{"changed",callable}})
        if not h then return nil,why end
        if id==ourId or bus.handles[id] then return nil,"registered" end
        h.id,h.live=id,true
        join(h)
        bus.handles[id]=h
        local v={}
        function v.Get() return bus.impl.GetSettings(h) end
        function v.SetLook(fields) return bus.impl.Change(h,"look",nil,fields) end
        function v.SetDisplay(display,fields) return bus.impl.Change(h,"display",display,fields) end
        function v.SetCategory(category,fields) return bus.impl.Change(h,"category",category,fields) end
        function v.SetAddon(source,fields) return bus.impl.Change(h,"addon",source,fields) end
        function v.Move(display) return bus.impl.Move(h,display) end
        -- The own group of one addon, and a sample that shows where its notices go.
        function v.MoveAddon(source) return bus.impl.ForAddon(h,source,"Move") end
        function v.SampleAddon(source) return bus.impl.ForAddon(h,source,"Sample") end
        function v.Reset() return bus.impl.Reset(h) end
        function v.OpenSettings() return bus.impl.OpenSettings(h) end
        function v.Release() return bus.impl.ReleaseSettings(h) end
        return v,newerSaved(h)
    end

    -- The id is a stable name that the addon chooses, normally its folder name.
    function lib.RegisterNotices(id,options)
        if secret(id) then return nil,"protected" end
        if not validText(id) then return nil,"id" end
        local source,why=read(options,sourceFields)
        if not source then return nil,why end
        if id==ourId or bus.sources[id] then return nil,"registered" end
        source.id,source.live,source.enabled,source.heard=id,true,true,bus.nextEvent
        source.scope=source.scope or "default"
        join(source)
        bus.sources[id]=source
        refreshPanel()
        refreshPages()
        local v={}
        function v.Send(notice) return bus.impl.Send(source,notice) end
        function v.Cancel(key) return bus.impl.Cancel(source,key) end
        function v.SetScope(scope) return bus.impl.SetScope(source,scope) end
        function v.CopyScope(from) return bus.impl.CopyScope(source,from) end
        function v.ForgetScope(scope) return bus.impl.ForgetScope(source,scope) end
        function v.SetEnabled(enabled) return bus.impl.SetEnabled(source,enabled) end
        function v.Migrate(old) return bus.impl.Migrate(source,old) end
        function v.OpenSettings() return bus.impl.OpenSettings(source) end
        function v.Look(all) return bus.impl.Look(source,all) end
        function v.SetLook(fields,all) return bus.impl.SetLook(source,fields,all) end
        function v.NewSettings(parent,reflow,settings) return bus.impl.NewSettings(source,parent,reflow,settings) end
        function v.SettingsTab(tab) return bus.impl.SettingsTab(source,tab) end
        function v.Release() return bus.impl.Release(source) end
        return v,newerSaved(source)
    end
    -- A new listener first hears the stored events of this session, oldest first.
    function lib.ObserveNotices(id,callback)
        if secret(id) then return nil,"protected" end
        if not validText(id) then return nil,"id" end
        if not callable(callback) then return nil,"callback" end
        if id==ourId or bus.listeners[id] then return nil,"registered" end
        -- It hears the stored events on the next update, so the caller has its handle by then.
        local listener={id=id,live=true,heard=bus.delivered,stored={},notify=callback}
        for _,r in ipairs(bus.events) do
            if r.sequence<=listener.heard then listener.stored[#listener.stored+1]=r end
        end
        bus.listeners[id]=listener
        impl.Wake()
        local v={}
        function v.Release() return bus.impl.ReleaseListener(listener) end
        return v
    end

    -- The older copy owns the samples of an unfinished move.
    if bus.move then bus.move.Finish(false) end
    if bus.panel then bus.panel.Close(); bus.panel=nil end
    bus.impl=impl
    -- This copy draws its own rows on the next update.
    if bus.root then
        bus.root:Hide()
        for _,p in pairs(bus.root.places) do for _,row in ipairs(p.rows) do row.notice=nil end end
        bus.root=nil
    end
    if bus.frame then listen(); impl.Wake() end
end)();

-- One message bus between addons. Nothing here shows on the screen: a notice is for the player,
-- a message is for another addon. Handles call bus.impl, so a handle from an older copy runs the
-- newest code. Peers and queued messages stay plain data on the bus.
(function()
    local bus=lib.messages
    -- listeners[topic] is a list. The queue runs from head to tail, so a long one costs no more than a short one.
    for _,name in ipairs({"peers","listeners","queue"}) do bus[name]=bus[name] or {} end
    for _,name in ipairs({"sequence","hop","asking","tail"}) do bus[name]=bus[name] or 0 end
    bus.head=bus.head or 1
    local impl,secret={},skin.sync.secret
    local function call(f,...) return xpcall(f,geterrorhandler(),...) end
    -- A copy of plain data. No addon can change the table of another one.
    local function copy(v,depth,count)
        if secret(v) then return nil,"protected" end
        local kind=type(v)
        if kind~="table" then
            if v==nil or kind=="string" or kind=="number" or kind=="boolean" then return v end
            return nil,"value"
        end
        local meta=getmetatable(v)
        if depth>8 or secret(meta) or meta~=nil then return nil,"value" end
        local new={}
        for key,item in next,v do
            count.n=count.n+1
            if count.n>1000 then return nil,"value" end
            if secret(key) then return nil,"protected" end
            if type(key)=="table" then return nil,"value" end
            local k,why=copy(key,depth,count)
            if not why then item,why=copy(item,depth+1,count) end
            if why then return nil,why end
            new[k]=item
        end
        return new
    end
    local function plain(v) return copy(v,1,{n=0}) end
    -- For data that plain() made, so it needs no test again.
    local function clone(v)
        if type(v)~="table" then return v end
        local new={}
        for key,item in next,v do
            if type(item)=="table" then item=clone(item) end
            new[key]=item
        end
        return new
    end
    -- Can this peer use this topic now? A third value names the other addon.
    local function usable(peer,topic,...)
        local from=...
        if not peer.live then return nil,"released" end
        if secret(topic) or secret(from) then return nil,"protected" end
        if not validText(topic) then return nil,"topic" end
        if select("#",...)>0 and not validText(from) then return nil,"from" end
        return true
    end
    function impl.Register(id)
        if secret(id) then return nil,"protected" end
        if not validText(id) or id=="*" then return nil,"id" end
        if id=="LibThatThat" or bus.peers[id] then return nil,"registered" end
        local peer={id=id,live=true,states={},answers={}}
        bus.peers[id]=peer
        local v={}
        function v.Send(topic,value) return bus.impl.Send(peer,topic,value) end
        function v.Share(topic,value) return bus.impl.Share(peer,topic,value) end
        function v.Read(from,topic) return bus.impl.Read(peer,from,topic) end
        function v.Listen(from,topic,callback) return bus.impl.Listen(peer,from,topic,callback) end
        function v.Answer(topic,callback) return bus.impl.Answer(peer,topic,callback) end
        function v.Ask(from,topic,question) return bus.impl.Ask(peer,from,topic,question) end
        function v.AskAll(topic,question) return bus.impl.AskAll(peer,topic,question) end
        function v.Release() return bus.impl.Release(peer) end
        return v
    end
    function impl.Deliver(m)
        local all={}
        for _,to in ipairs(bus.listeners[m.topic] or {}) do
            -- A listener hears only what comes after it joined. "*" is every other addon.
            if to.after<m.sequence and (to.from==m.from or to.from=="*" and to.peer.id~=m.from) then all[#all+1]=to end
        end
        for i,to in ipairs(all) do
            -- The last listener gets the message itself. Everyone before got a copy.
            if to.live then call(to.notify,i==#all and m.value or clone(m.value),{topic=m.topic,from=m.from,kind=m.kind}) end
        end
    end
    -- Everyone hears a message in the same frame, before the first Send returns. A message that a
    -- listener sends waits for its turn, so all listeners hear all messages in one order.
    local function drain()
        while bus.head<=bus.tail do
            local m=bus.queue[bus.head]
            bus.queue[bus.head]=nil
            bus.head=bus.head+1
            bus.hop=m.hop
            call(bus.impl.Deliver,m)
        end
        bus.head,bus.tail=1,0
    end
    -- Return why there is no room. Addons that answer each other without end stop here.
    local function closed()
        if not bus.draining then return true end
        if bus.hop>=16 then return nil,"depth" end
        if bus.tail-bus.head>=999 then return false,"full" end
        return true
    end
    local function add(peer,topic,value,kind)
        bus.sequence=bus.sequence+1
        bus.tail=bus.tail+1
        bus.queue[bus.tail]={from=peer.id,topic=topic,value=value,kind=kind,sequence=bus.sequence,
            hop=bus.draining and bus.hop+1 or 1}
    end
    local function flush()
        if bus.draining then return end
        bus.draining=true
        call(drain)
        bus.draining,bus.hop=nil,0
    end
    -- Something happened. Only addons that listen now hear it.
    function impl.Send(peer,topic,value)
        local ok,why=usable(peer,topic)
        if not ok then return nil,why end
        value,why=plain(value)
        if why then return nil,why end
        ok,why=closed()
        if not ok then return ok,why end
        add(peer,topic,value,"event")
        flush()
        return true
    end
    -- Something is true until the next Share. An addon that comes later can still read it.
    function impl.Share(peer,topic,value)
        local ok,why=usable(peer,topic)
        if not ok then return nil,why end
        value,why=plain(value)
        if why then return nil,why end
        ok,why=closed()
        if not ok then return ok,why end
        peer.states[topic]=clone(value)
        add(peer,topic,value,"state")
        flush()
        return true
    end
    function impl.Read(peer,from,topic)
        local ok,why=usable(peer,topic,from)
        if not ok then return nil,why end
        local other=bus.peers[from]
        if not other or other.states[topic]==nil then return nil,"none" end
        return clone(other.states[topic])
    end
    function impl.Listen(peer,from,topic,callback)
        local ok,why=usable(peer,topic,from)
        if not ok then return nil,why end
        if type(callback)~="function" then return nil,"callback" end
        local to={peer=peer,from=from,topic=topic,notify=callback,live=true,after=bus.sequence}
        local list=bus.listeners[topic] or {}
        bus.listeners[topic]=list
        list[#list+1]=to
        local v={}
        function v.Release() return bus.impl.Unlisten(to) end
        return v
    end
    function impl.Unlisten(to)
        to.live=false
        local list=bus.listeners[to.topic] or {}
        for i=#list,1,-1 do if list[i]==to then table.remove(list,i) end end
        if #list==0 then bus.listeners[to.topic]=nil end
        return true
    end
    function impl.Answer(peer,topic,callback)
        local ok,why=usable(peer,topic)
        if not ok then return nil,why end
        if type(callback)~="function" then return nil,"callback" end
        if peer.answers[topic] then return nil,"registered" end
        local entry={notify=callback}
        peer.answers[topic]=entry
        local v={}
        function v.Release() return bus.impl.Unanswer(peer,topic,entry) end
        return v
    end
    function impl.Unanswer(peer,topic,entry)
        if peer.answers[topic]==entry then peer.answers[topic]=nil end
        return true
    end
    local function ask(peer,other,topic,question)
        local entry=other and other.answers[topic]
        if not entry then return nil,"nobody" end
        if bus.asking>=8 then return nil,"depth" end
        bus.asking=bus.asking+1
        local ok,answer=call(entry.notify,clone(question),{topic=topic,from=peer.id,kind="question"})
        bus.asking=bus.asking-1
        if not ok then return nil,"error" end
        local why
        answer,why=plain(answer)
        if why then return nil,why end
        if answer==nil then return nil,"none" end
        return true,answer
    end
    -- The answer comes back at once. nil and a reason mean no answer, never "no".
    function impl.Ask(peer,from,topic,question)
        local ok,why=usable(peer,topic,from)
        if not ok then return nil,why end
        question,why=plain(question)
        if why then return nil,why end
        return ask(peer,bus.peers[from],topic,question)
    end
    -- Ask every other addon that answers this topic. Return the answers and the failures, both by addon.
    function impl.AskAll(peer,topic,question)
        local ok,why=usable(peer,topic)
        if not ok then return nil,why end
        question,why=plain(question)
        if why then return nil,why end
        local others,answers,failed={},{},{}
        for id,other in pairs(bus.peers) do if other~=peer and other.answers[topic] then others[id]=other end end
        for id,other in pairs(others) do
            local good,answer=ask(peer,other,topic,question)
            if good then answers[id]=answer elseif answer~="nobody" then failed[id]=answer end
        end
        return answers,failed
    end
    function impl.Release(peer)
        if not peer.live then return true end
        peer.live=false
        if bus.peers[peer.id]==peer then bus.peers[peer.id]=nil end
        local mine={}
        for _,list in pairs(bus.listeners) do
            for _,to in ipairs(list) do if to.peer==peer then mine[#mine+1]=to end end
        end
        for _,to in ipairs(mine) do impl.Unlisten(to) end
        -- What it shared is not true any more.
        local topics={}
        for topic in pairs(peer.states) do topics[#topics+1]=topic end
        peer.states,peer.answers={},{}
        -- Add them all first. A listener can register this addon again and share new values.
        for _,topic in ipairs(topics) do add(peer,topic,nil,"state") end
        flush()
        return true
    end
    function lib.RegisterMessages(id) return bus.impl.Register(id) end
    bus.impl=impl
end)()

-- Only regions created here are modified. One pool per drawing parent.
function lib.NewIconOverlay(target,options)
    if type(target)~="table" or not target.GetParent then return nil,"target" end
    if options~=nil and type(options)~="table" then return nil,"options" end
    local o=options or {}
    local layer,depth=o.tintLayer,o.tintSublevel
    if layer==nil then layer="OVERLAY" end
    if depth==nil then depth=1 end
    if layer~="BACKGROUND" and layer~="BORDER" and layer~="ARTWORK" and layer~="OVERLAY"
        or type(depth)~="number" or depth%1~=0 or depth< -8 or depth>7 then return nil,"layer" end
    local parent=o.parent
    if parent==nil then parent=target.CreateTexture and target or target:GetParent() end
    if type(parent)~="table" or not parent.CreateTexture or not parent.CreateFontString or not parent.HookScript then
        return nil,"target"
    end
    local function protected()
        return InCombatLockdown() and ((parent.IsProtected and parent:IsProtected())
            or (target.IsProtected and target:IsProtected()))
    end
    if protected() then return nil,"combat" end
    lib.overlayPools=lib.overlayPools or {}
    local pool=lib.overlayPools[parent]
    if not pool then
        pool={}
        lib.overlayPools[parent]=pool
        parent:HookScript("OnHide",function()
            for _,slot in ipairs(pool) do if slot.owner then slot.owner.Clear() end end
        end)
    end
    local slot
    for _,candidate in ipairs(pool) do if not candidate.owner then slot=candidate; break end end
    if not slot then
        slot={badge=parent:CreateFontString(nil,"OVERLAY",skin.face(parent,"item","GameFontHighlightSmall"))}
        for i=1,6 do slot[i]=parent:CreateTexture(nil,"OVERLAY",nil,1) end
        pool[#pool+1]=slot
    end
    -- A minor 10 slot may already exist. Only its first region is the tint.
    slot[1]:SetDrawLayer(layer,depth)
    local v={}
    slot.owner=v
    function v.Clear()
        if slot.owner~=v then return end
        for _,t in ipairs(slot) do t:Hide() end
        slot.badge:Hide()
        slot.badge:SetText("")
        v.description=nil
    end
    function v.Release()
        v.Clear()
        if slot.owner==v then slot.owner=nil end
    end
    function v.Update(o)
        if slot.owner~=v then return nil,"released" end
        v.Clear()
        if protected() then return nil,"combat" end
        if not gallery.validDecoration(o) then return nil,"decoration" end
        if o.opacity==0 or not target:IsShown() or (target.GetTexture and not target:GetTexture()) then return true end
        local function draw(i,point,other,w,h)
            local t=slot[i]
            t:ClearAllPoints()
            if i==1 then
                -- Seed the region with the current icon size, then track both
                -- edges as the host resizes or reuses the slot.
                t:SetSize(target:GetWidth(),target:GetHeight())
                t:SetAllPoints(target)
            else
                t:SetPoint(point,target,point)
                if other then t:SetPoint(other,target,other) end
            end
            if w then t:SetWidth(w) end
            if h then t:SetHeight(h) end
            t:SetColorTexture(o.color[1],o.color[2],o.color[3],1)
            t:SetBlendMode(o.blend or "BLEND")
            t:SetAlpha(o.opacity)
            t:Show()
        end
        if o.tint~=false then draw(1,"TOPLEFT","BOTTOMRIGHT") end
        if o.border then
            draw(2,"TOPLEFT","TOPRIGHT",nil,2)
            draw(3,"BOTTOMLEFT","BOTTOMRIGHT",nil,2)
            draw(4,"TOPLEFT","BOTTOMLEFT",2)
            draw(5,"TOPRIGHT","BOTTOMRIGHT",2)
        end
        if o.corner then draw(6,"TOPLEFT",nil,7,7) end
        if o.badge then
            slot.badge:ClearAllPoints()
            slot.badge:SetPoint("TOPRIGHT",target,"TOPRIGHT",-2,-2)
            slot.badge:SetWidth(math.max(1,target:GetWidth()-4))
            slot.badge:SetMaxLines(1)
            slot.badge:SetText(o.badge)
            slot.badge:SetAlpha(o.opacity)
            slot.badge:Show()
        end
        v.description=o.description or o.badge
        return true
    end
    v.Clear()
    return v
end

-- A renderer may also write into a host preview implementing these two methods.
function lib.NewTooltipSections()
    local providers,frames={},{}
    local v={}
    function v.Register(owner,id,priority,provide)
        if not validText(owner) or not validText(id) or type(provide)~="function"
            or type(priority)~="number" or not (math.abs(priority)<math.huge) then return nil,"provider" end
        local key=#owner..":"..owner..id
        local entry={owner=owner,id=id,priority=priority,provide=provide}
        providers[key]=entry
        return function() if providers[key]==entry then providers[key]=nil end end
    end
    local function append(tip,section,shift)
        if type(section)~="table" then return end
        local lines={}
        local function line(left,right)
            assert(validText(left) and (not right or validText(right)))
            lines[#lines+1]={left,right}
        end
        if section.heading then
            local icon=section.icon and ("|T"..section.icon..":14|t ") or ""
            line(icon..section.heading)
        end
        for _,r in ipairs(section.rows or {}) do
            if shift or not r.shift then line(r.label,r.value) end
        end
        if section.status then line(section.status) end
        if #lines==0 then return end
        if section.separator then tip:AddLine(" ") end
        local owner
        if next(styles) and tip.GetOwner then
            local ok,found=pcall(tip.GetOwner,tip)
            owner=ok and type(found)=="table" and found or nil
        end
        for _,r in ipairs(lines) do
            local r2,g2,b2=skin.tone(owner,nil,"tooltip.section.value",1,.82,.4)
            if r[2] then
                local r1,g1,b1=skin.tone(owner,nil,"tooltip.section.label",1,1,1)
                tip:AddDoubleLine(r[1],r[2],r1,g1,b1,r2,g2,b2)
            else tip:AddLine(r[1],r2,g2,b2,true) end
        end
        return true
    end
    function v.Clear(tip) frames[tip]=nil end
    function v.Render(tip,item,shift,redraw)
        if not tip or not item or (tip.IsForbidden and tip:IsForbidden()) then return end
        local ordered={}
        local state={item=item}
        frames[tip]=state
        for key,p in pairs(providers) do
            ordered[#ordered+1]={key=key,p=p}
        end
        table.sort(ordered,function(a,b)
            if a.p.priority~=b.p.priority then return a.p.priority<b.p.priority end
            if a.p.owner~=b.p.owner then return a.p.owner<b.p.owner end
            return a.p.id<b.p.id
        end)
        local function draw()
            if frames[tip]~=state then return end
            for _,entry in ipairs(ordered) do
                if providers[entry.key]==entry.p then
                    local ok,written=pcall(append,tip,entry.section,shift)
                    if ok and written then state.written=true end
                end
            end
        end
        for _,entry in ipairs(ordered) do
            local function reply(section)
                if frames[tip]~=state or providers[entry.key]~=entry.p or entry.done then return end
                entry.section,entry.done=section,true
                if state.ready then
                    if redraw then redraw(draw)
                    elseif not state.written then draw() end
                end
            end
            local ok,section=pcall(entry.p.provide,item,shift,reply)
            if ok and section then reply(section) end
        end
        state.ready=true
        draw()
        return state.written
    end
    function v.Attach(tip)
        if not tip or not tip.HookScript then return nil,"tooltip" end
        local enabled=true
        lib.tooltipHooks=lib.tooltipHooks or {}
        local hook=lib.tooltipHooks[tip]
        if not hook then
            hook={listeners={}}
            lib.tooltipHooks[tip]=hook
            local function clear()
                hook.item=nil
                for listener in pairs(hook.listeners) do listener.Clear(tip) end
            end
            function hook.show(data)
                if not next(hook.listeners) or (tip.IsForbidden and tip:IsForbidden()) then return end
                local item=data and data.id
                if not item and tip.GetItem then
                    local _,link=tip:GetItem()
                    item=link and tonumber(link:match("item:(%d+)"))
                end
                if not item then clear(); return end
                if item==hook.item then return end
                clear()
                hook.item=item
                hook.shift=not not IsShiftKeyDown()
                for listener in pairs(hook.listeners) do listener.Render(tip,item,hook.shift) end
            end
            local api=_G.TooltipDataProcessor
            local kind=_G.Enum and Enum.TooltipDataType and Enum.TooltipDataType.Item
            if api and api.AddTooltipPostCall and kind and not lib.tooltipPost then
                lib.tooltipPost=pcall(api.AddTooltipPostCall,kind,function(frame,data)
                    local h=lib.tooltipHooks[frame]
                    if h then h.show(data) end
                end)
            end
            if not lib.tooltipPost then
                if not tip.HasScript or not tip:HasScript("OnTooltipSetItem") then
                    lib.tooltipHooks[tip]=nil
                    return nil,"unsupported"
                end
                tip:HookScript("OnTooltipSetItem",function() hook.show() end)
            end
            tip:HookScript("OnHide",clear)
            if tip.HasScript and tip:HasScript("OnTooltipCleared") then tip:HookScript("OnTooltipCleared",clear) end
        end
        hook.listeners[v]=(hook.listeners[v] or 0)+1
        return function()
            if not enabled then return end
            enabled=false
            hook.listeners[v]=hook.listeners[v]-1
            if hook.listeners[v]==0 then hook.listeners[v]=nil; v.Clear(tip) end
            if not next(hook.listeners) then hook.item=nil end
        end
    end
    return v
end

-- All independently installed addons share one ordering domain for native tips.
lib.ItemTooltips=lib.ItemTooltips or lib.NewTooltipSections()

-- Extend the live registry in place, including providers and hooks from minor 10.
do
    local state=lib.tooltipShift
    local watched=state.watched
    local function refresh(tip,requests)
        local hook=lib.tooltipHooks[tip]
        -- A native redraw of the main tooltip can already have rebuilt its comparisons.
        if not hook or not hook.item or requests.busy or hook.shift==state.down then return end
        if tip.IsForbidden and tip:IsForbidden() then return end
        if not tip:IsShown() or (tip.IsVisible and not tip:IsVisible()) then return end
        local item=hook.item
        for listener in pairs(hook.listeners) do listener.Clear(tip) end
        local function rebuild()
            if tip.RefreshData and (not tip.GetPrimaryTooltipInfo or tip:GetPrimaryTooltipInfo()) then
                return tip:RefreshData()
            end
            if tip.UpdateTooltip then return tip:UpdateTooltip() end
            -- A redraw can detach itself or others. Ask each one that is still attached.
            for _,request in ipairs({unpack(requests)}) do
                local attached
                for _,entry in ipairs(requests) do attached=attached or entry==request end
                if attached and request.redraw and request.redraw(tip,item,state.down)~=false then return end
            end
        end
        -- Native clears invalidate hook.item before the next item post-call.
        -- Keep the duplicate guard intact when a refresh is unavailable.
        requests.busy=true
        pcall(rebuild)
        requests.busy=nil
    end
    local function modifier(_,_,key)
        if key~="LSHIFT" and key~="RSHIFT" then return end
        local down=not not IsShiftKeyDown()
        if down==state.down then return end
        state.down=down
        local primary=_G.GameTooltip
        if watched[primary] then pcall(refresh,primary,watched[primary]) end
        for tip,requests in pairs(watched) do
            if tip~=primary then pcall(refresh,tip,requests) end
        end
    end
    function lib.ItemTooltips.AttachWithShift(tip,redraw)
        if redraw~=nil and type(redraw)~="function" then return nil,"redraw" end
        if not tip or not tip.IsShown then return nil,"tooltip" end
        local detach,why=lib.ItemTooltips.Attach(tip)
        if not detach then return nil,why end
        if not state.events then
            state.events=CreateFrame("Frame")
            state.events:SetScript("OnEvent",modifier)
        end
        if not next(watched) then
            state.down=not not IsShiftKeyDown()
            state.events:RegisterEvent("MODIFIER_STATE_CHANGED")
        end
        local requests=watched[tip] or {}
        watched[tip]=requests
        local token={redraw=redraw}
        requests[#requests+1]=token
        return function()
            if not detach then return end
            detach()
            detach=nil
            for i,entry in ipairs(requests) do
                if entry==token then table.remove(requests,i); break end
            end
            if #requests==0 then watched[tip]=nil end
            if not next(watched) then state.events:UnregisterEvent("MODIFIER_STATE_CHANGED") end
        end
    end
end

-- Inline text lives with its host. One-off export remains NewCopyWindow.
do
    function lib.NewMultiline(parent,o)
        if not parent or type(o)~="table" then return nil,"multiline" end
        local paste=o.mode=="paste"
        if not paste and (o.mode~="history" or type(o.get)~="function") then return nil,"history" end
        if paste and (not atLeast(o.maxBytes,1) or o.maxBytes%1~=0 or type(o.validate)~="function"
            or type(o.commit)~="function" or not validText(o.submitTitle) or not validText(o.cancelTitle)
            or not validText(o.limitReason) or not validText(o.invalidReason)) then return nil,"paste" end
        for _,key in ipairs({"nextField","escape","cancel","disabled","textAlpha"}) do
            if o[key]~=nil and type(o[key])~="function" then return nil,key end
        end
        if o.rgb~=nil and not rgb(o.rgb) then return nil,"rgb" end
        local height=o.height or (paste and 112)
        if height and not atLeast(height,48) then return nil,"height" end
        local initialHeight,available=height
        local f=CreateFrame("Frame",nil,parent)
        local panel,surface=lib.NewPanel(f,o.rgb)
        panel:SetPoint("TOPLEFT")
        local scroll,body
        if height then scroll,body=viewport(panel) end
        local edit=CreateFrame("EditBox",nil,body or panel)
        gallery.edit(edit)
        edit:SetMultiLine(true)
        edit:SetFontObject(skin.face(edit,"multiline","ChatFontNormal"))
        skin.dress(edit,"ChatFontNormal")
        edit:SetJustifyV("TOP")
        edit:SetPoint("TOPLEFT",6,-4)
        local measure=label(f,"ChatFontNormal","",0,0,1,"multiline")
        -- Match the multiline edit box for encoded imports with no spaces.
        if measure.SetNonSpaceWrap then measure:SetNonSpaceWrap(true) end
        measure:Hide()
        local v={frame=f,edit=edit,scroll=scroll}
        local text,width,blocked,writing,busy,validating,ready,footer=""
        local previewBody
        local function preview(message)
            local changed=v.preview:GetText()~=message
            if changed then v.preview:SetText(message) end
            if ready then v.preview:SetTextColor(skin.tone(v.preview,"text","text.primary",unpack(cream)))
            else v.preview:SetTextColor(skin.tone(v.preview,"heading","text.accent",unpack(gold))) end
            if not width then return end
            v.preview:SetWidth(width-28)
            local extent=math.max(1,v.preview:GetStringHeight())
            previewBody:SetSize(width-28,extent)
            v.previewScroll:SetSize(width-28,48)
            setOffset(v.previewScroll,changed and 0 or v.previewScroll:GetVerticalScroll(),extent)
        end
        local function layout()
            if not width then return end
            -- The host has already reserved its own headers, hint and actions.
            local actions=paste and 56+footer.Refresh(width) or 0
            if scroll then
                height=available and math.max(48,available-actions) or initialHeight
            end
            local w=width-(scroll and 28 or 0)
            edit:SetWidth(w-12)
            measure:SetWidth(w-12)
            measure:SetText(text.." ")
            -- Leave room for descenders on the final line after rounding.
            local extent=math.max(height or available or 0,26,math.ceil(measure:GetStringHeight())+12)
            local h=height or extent
            panel:SetSize(width,h)
            edit:SetHeight(extent-8)
            if scroll then
                place(scroll,panel,0,0,w,h)
                body:SetSize(w,extent)
                setOffset(scroll,scroll:GetVerticalScroll(),extent)
            end
            if paste then
                footer.frame:SetPoint("TOPLEFT",0,-h-56)
                h=h+actions
            end
            f:SetSize(width,h)
            return h
        end
        local function write(value)
            if edit:GetText()~=value then
                writing=true
                edit:SetText(value)
                writing=nil
                if edit:GetText()~=value then return false end
            end
            text=value
            return true
        end
        local function validate()
            ready=false
            local message=blocked or disabled(o)
            if not message and text~="" then
                if validating then message=o.invalidReason
                elseif #text>o.maxBytes then message=o.limitReason
                else
                    local draft=text
                    validating=true
                    local ok,valid,preview=pcall(o.validate,draft)
                    validating=nil
                    if text~=draft then return false end
                    ready=ok and valid==true and validText(preview)
                    message=ok and validText(preview) and preview or o.invalidReason
                end
            end
            preview(message or "")
            v.submit:Update(false,not ready)
            return ready
        end
        local override
        local function appearance(alpha)
            edit:SetAlpha(alpha)
            local hidden=not paste and edit:GetAlpha()==0
            if hidden then edit:ClearFocus() end
            if not paste then
                edit:EnableMouse(not hidden)
                if scroll then
                    scroll:EnableMouseWheel(not hidden)
                    scroll:SetShown(not hidden)
                end
            end
            edit:SetEnabled(not (hidden or blocked or disabled(o)))
        end
        function v.Refresh(w,reason,room)
            if not atLeast(w,120) then return nil,"width" end
            if room~=nil and not atLeast(room,0) then return nil,"height" end
            local alpha=override or (o.textAlpha and o.textAlpha() or 1)
            if not level(alpha) then return nil,"alpha" end
            width,blocked,available=w,reason,room
            if paste then validate()
            else
                local value=o.get()
                if type(value)~="string" or value:find("%z") then return nil,"text" end
                if not write(value) then return nil,"text" end
            end
            appearance(alpha)
            return layout()
        end
        function v.Focus()
            if blocked or disabled(o) or not edit:IsVisible() or gallery.covered(edit)
                    or (not paste and edit:GetAlpha()==0) then return nil,"focus" end
            edit:SetFocus()
            return true
        end
        function v.SelectAll()
            if not v.Focus() then return nil,"focus" end
            edit:HighlightText()
            return true
        end
        if paste then
            v.previewScroll,previewBody=viewport(f)
            v.previewScroll:SetPoint("TOPLEFT",panel,"BOTTOMLEFT",0,-4)
            v.preview=label(previewBody,"GameFontHighlightSmall","",0,0,1,"multiline")
            function v.Draft() return text end
            function v.SetDraft(value)
                if type(value)~="string" or value:find("%z") or not write(value) then
                    write("")
                    ready=false
                    v.submit:Update(false,true)
                    preview(o.invalidReason)
                    return nil,"text"
                end
                validate()
                layout()
                return true
            end
            function v.Cancel()
                if busy then return nil,"busy" end
                edit:ClearFocus()
                v.SetDraft("")
                if o.cancel then o.cancel() end
                return true
            end
            function v.Submit()
                if busy or validating or not f:IsVisible() or gallery.covered(f) then return nil,"invalid" end
                busy=true
                local draft=text
                if not validate() or not f:IsVisible() or draft~=text or edit:GetText()~=draft then
                    busy=nil
                    return nil,"invalid"
                end
                local ok=invoke(o.commit,draft)
                busy=nil
                if not ok then preview(o.invalidReason); return nil,"commit" end
                edit:ClearFocus()
                v.SetDraft("")
                return true
            end
            footer=lib.NewForm(f,{{actions={{title=o.cancelTitle,run=v.Cancel},
                {title=o.submitTitle,run=v.Submit,disabled=function() return not ready and o.invalidReason end}}}})
            v.cancel,v.submit=unpack(footer.rows[1].buttons)
            edit:SetScript("OnCursorChanged",function(self,_,y,_,line)
                if writing or not self:HasFocus() then return end
                local top=-y
                local offset=scroll:GetVerticalScroll()
                if top<offset then scroll:SetVerticalScroll(math.max(0,top))
                elseif top+line+8>offset+height then
                    setOffset(scroll,top+line+8-height,body:GetHeight())
                end
            end)
        end
        edit:SetScript("OnTextChanged",function(self)
            -- The event for our own text comes one frame later.
            if writing or self:GetText()==text then return end
            if paste then v.SetDraft(self:GetText()) else write(text) end
        end)
        edit:SetScript("OnTabPressed",function(self)
            self:ClearFocus()
            if o.nextField then o.nextField(IsShiftKeyDown() and -1 or 1) end
        end)
        edit:SetScript("OnEscapePressed",function(self)
            self:ClearFocus()
            if paste then v.Cancel() end
            if o.escape then o.escape() end
        end)
        f:SetScript("OnHide",function()
            edit:ClearFocus()
            if paste and text~="" then v.SetDraft("") end
        end)
        if not paste then
            bindOpacity(v,function(background,ink,icon,edge,reset)
                override=not reset and ink or nil
                local alpha=override or (o.textAlpha and o.textAlpha() or 1)
                appearance(level(alpha) and alpha or 1)
                lib.ApplySurface(surface,background,ink,icon,edge)
            end)
        end
        return v
    end
end

-- One layout and one decision owner. The host supplies raw profile names and
-- operations, never an AceConfig control, popup or settings database.
do
    local translations={
        deDE={
            ["Profiles"]="Profile",
            ["Choose shared settings or keep separate settings for this character."]="Verwende gemeinsame Einstellungen oder eigene für diesen Charakter.",
            ["Current Profile"]="Aktuelles Profil", ["Switch profile"]="Profil wechseln",
            ["Switch to the shared %s profile."]="Zum gemeinsamen Profil %s wechseln.",
            ["Switch to %s."]="Zu %s wechseln.", ["Reset Profile"]="Profil zurücksetzen",
            ["Restore the current profile to addon defaults."]="Das aktuelle Profil auf die Standardwerte des Addons zurücksetzen.",
            ["Choose a profile"]="Profil auswählen", ["New"]="Neu", ["Profile name"]="Profilname", ["Okay"]="Okay",
            ["Create a profile with default settings and switch to it."]="Ein Profil mit Standardwerten erstellen und zu diesem wechseln.",
            ["Existing Profiles"]="Vorhandene Profile",
            ["Changes apply to every character using this profile."]="Änderungen gelten für alle Charaktere mit diesem Profil.",
            ["Manage profiles"]="Profile verwalten", ["Copy From"]="Kopieren von",
            ["Replace the current settings with a copy from another profile."]="Aktuelle Einstellungen durch eine Kopie eines anderen Profils ersetzen.",
            ["Delete a Profile"]="Profil löschen", ["Delete Profile"]="Profil löschen",
            ["Only unused named profiles can be deleted."]="Nur ungenutzte benannte Profile können gelöscht werden.",
            ["There are no unused profiles to delete."]="Es gibt keine ungenutzten Profile zum Löschen.",
            ["None available"]="Keine verfügbar", ["Cancel"]="Abbrechen", ["Warning"]="Warnung",
            ["Reset Profile?"]="Profil zurücksetzen?", ["Restore “%s” to addon defaults?"]="„%s“ auf die Standardwerte des Addons zurücksetzen?",
            ["All characters using this profile will lose its current settings. This cannot be undone."]="Alle Charaktere mit diesem Profil verlieren die aktuellen Einstellungen. Dies kann nicht rückgängig gemacht werden.",
            ["Delete a Profile?"]="Profil löschen?", ["Permanently delete “%s”?"]="„%s“ dauerhaft löschen?",
            ["All settings saved in this profile will be lost. This cannot be undone."]="Alle Einstellungen dieses Profils gehen unwiderruflich verloren.",
            ["Replace settings?"]="Einstellungen ersetzen?", ["Copy settings from “%s” into “%s”?"]="Einstellungen von „%s“ nach „%s“ kopieren?",
            ["This replaces the current settings for everyone using this profile."]="Dies ersetzt die Einstellungen für alle Charaktere mit diesem Profil.",
            ["Switch profiles?"]="Profil wechseln?", ["Switch from “%s” to “%s”?"]="Von „%s“ zu „%s“ wechseln?",
            ["Both profiles keep their values. No settings are copied."]="Beide Profile bleiben erhalten. Es werden keine Einstellungen kopiert.",
            ["Profile management is unavailable."]="Profilverwaltung ist nicht verfügbar.",
            ["Profile changed. Select it again."]="Profil geändert. Bitte erneut auswählen.",
            ["Choose a unique profile name."]="Wähle einen eindeutigen Profilnamen.",
            ["Enter a name of 1 to 50 characters without vertical bars."]="Gib einen Namen mit 1 bis 50 Zeichen ohne senkrechte Striche ein.",
            ["Profile updated."]="Profil aktualisiert.", ["Profile change failed."]="Profiländerung fehlgeschlagen.",
        },
    }
    local function t(text)
        local locale=translations[GetLocale()]
        return locale and locale[text] or text
    end
    -- Only a verified personal key can have a friendlier display name. Keys,
    -- account assignments and the strings passed to apply stay byte-for-byte intact.
    local function personalName(key)
        local realm=GetRealmName()
        if validText(realm) then
            local name=UnitName("player")
            if validText(name) and key==name.."-"..realm then return name.." - "..realm end
        elseif RegionalUniqueNamesEnabled and RegionalUniqueNamesEnabled() then
            local first,last=UnitNameUnmodified("player")
            if validText(first) and validText(last) then
                local full=first.." "..last
                if key==first.."-"..last or key:sub(1,#full+3)==full.." - " then return full end
            end
        end
    end
    function lib.ProfileDisplayName(key,character,names)
        if not validText(key) then return nil,"name" end
        if names~=nil and type(names)~="table" then return nil,"profiles" end
        if key==character then
            local ok,name=pcall(personalName,key)
            if ok and name and (not names or not rawget(names,name)) then key=name end
        end
        return (key:gsub("|","||"))
    end
    local function display(state,key)
        return lib.ProfileDisplayName(key,state.personal and state.character,state.names)
    end
    local function read(host,personal)
        local ok,s,reason=pcall(host.read)
        if not ok or type(s)~="table" or not s.owner or not validText(s.active)
            or not validText(s.character) or type(s.names)~="table"
            or (s.default~=nil and not validText(s.default)) then
            return nil,ok and validText(reason) and reason or t("Profile management is unavailable.")
        end
        local base=s.default or "Default"
        local state={personal=personal,owner=s.owner,active=s.active,character=s.character,default=base,
            shortcut=s.active==s.character and base or s.character,
            names={},existing={},copy={},delete={},deletable={}}
        local function add(key,saved)
            if not validText(key) or state.names[key] then return end
            state.names[key]=true
            local item={id=key}
            table.insert(state.existing,item)
            if saved and key~=s.active then
                table.insert(state.copy,item)
                if key~=base and key~=s.character and type(s.deletable)=="table" and s.deletable[key]==true then
                    state.deletable[key]=true
                    table.insert(state.delete,item)
                end
            end
        end
        for _,key in ipairs(s.names) do add(key,true) end
        add(s.active)
        add(base)
        add(s.character)
        for _,item in ipairs(state.existing) do item.title=display(state,item.id) end
        for _,list in ipairs({state.existing,state.copy,state.delete}) do
            table.sort(list,function(a,b)return a.id<b.id end)
        end
        return state
    end

    local function build(host,body,window)
        local p={rows={},groups={}}
        local state,busy
        local prompt=assert(lib.NewConfirmation(window.frame))
        p.question=prompt
        local feedback=label(body,"GameFontHighlight","",0,0,1,"settings")
        local function notify(msg,error)
            feedback:SetText(msg or "")
            if error then feedback:SetTextColor(skin.tone(feedback,"error","profiles.result.error",1,.55,.61)) else feedback:SetTextColor(skin.tone(feedback,"success","profiles.result.success",.55,.9,.72)) end
        end
        local function refresh()
            if window.profiles==p and body:IsVisible() then window.Refresh() end
        end
        local function allowed(op,key,origin)
            local s=read(host,window.personalProfiles)
            if not s or window.profiles~=p or not body:IsVisible() or origin.owner~=s.owner
                or origin.active~=s.active or origin.character~=s.character or origin.default~=s.default
                or display(origin,origin.character)~=display(s,s.character) then
                return false,t("Profile changed. Select it again.")
            end
            if op=="create" then
                if not validText(key) or key:find("[|%c]") or select(2,key:gsub("[^\128-\191]",""))>50 then
                    return false,t("Enter a name of 1 to 50 characters without vertical bars.")
                end
                for other in pairs(s.names) do
                    if other:lower()==key:lower() then return false,t("Choose a unique profile name.") end
                end
            elseif op=="copy" then
                for _,item in ipairs(s.copy) do if item.id==key then return true end end
                return false,t("Profile changed. Select it again.")
            elseif (op=="switch" and (not s.names[key] or key==s.active))
                or (op=="delete" and not s.deletable[key])
                or (op=="reset" and key~=s.active) then
                return false,t("Profile changed. Select it again.")
            end
            return true
        end
        local function request(op,key)
            if busy or not state or prompt.frame:IsShown() or gallery.covered(body) then return end
            local origin=state
            local function check()return allowed(op,key,origin)end
            local function perform()
                local ready,why=check()
                if not ready then notify(why,true);refresh();return end
                busy=true
                local ok,done,reason=pcall(host.apply,op,key,origin.active)
                busy=false
                if window.profiles~=p then return end
                if ok and done==true then
                    p.input:SetText("")
                    p.input:ClearFocus()
                    notify(t("Profile updated."))
                else
                    notify(ok and validText(reason) and reason or t("Profile change failed."),true)
                end
                refresh()
            end
            if op=="create" then perform();return end
            local title,summary,warning,accept
            local name,active=display(origin,key),display(origin,origin.active)
            if op=="reset" then
                title,accept=t("Reset Profile?"),t("Reset Profile")
                summary=t("Restore “%s” to addon defaults?"):format(active)
                warning=t("All characters using this profile will lose its current settings. This cannot be undone.")
            elseif op=="delete" then
                title,accept=t("Delete a Profile?"),t("Delete Profile")
                summary=t("Permanently delete “%s”?"):format(name)
                warning=t("All settings saved in this profile will be lost. This cannot be undone.")
            elseif op=="copy" then
                title,accept=t("Replace settings?"),t("Copy From")
                summary=t("Copy settings from “%s” into “%s”?"):format(name,active)
                warning=t("This replaces the current settings for everyone using this profile.")
            else
                title,accept=t("Switch profiles?"),t("Switch profile")
                summary=t("Switch from “%s” to “%s”?"):format(active,name)
                warning=t("Both profiles keep their values. No settings are copied.")
            end
            p.input:ClearFocus()
            prompt.Open({title=title,summary=summary,label=t("Warning"),reason=warning,
                cancelTitle=t("Cancel"),confirmTitle=accept,canConfirm=check,confirm=perform})
        end

        local layout=window.formLayout or {}
        local ruled=layout.headings=="rule"
        for i,title in ipairs({"Current Profile","Choose a profile","Manage profiles"}) do
            local group=CreateFrame("Frame",nil,body)
            if ruled then
                group.section=lib.NewSectionHeading(body)
                group.heading=group.section.frame
                group.sectionTitle=t(title)
            else
                color(group,skin.tone(group,"surface","profiles.group.fill",.133,.157,.176,1))
                group.heading=label(body,"GameFontNormalLarge",t(title),0,0,1,"settings")
                group.line=group:CreateTexture(nil,"BORDER")
                group.line:SetColorTexture(skin.tone(group.line,"edge","profiles.group.rule",.23,.27,.30,1))
            end
            p.groups[i]=group
        end
        local function row(id,title,help,options)
            local group=p.groups[math.ceil((#p.rows+1)/2)]
            local r={title=label(group,"GameFontHighlight",t(title),0,0,1,"settings"),
                hint=label(group,"GameFontHighlightSmall",t(help),0,0,1,"settings"),options=options}
            r.hint:SetTextColor(skin.tone(r.hint,"muted","profiles.row.help",.74,.78,.81))
            options.buttonStyle="steel"
            r.control=assert(lib.NewControl(group,options))
            p[id]=r.control
            table.insert(p.rows,r)
        end
        local function button(title,fn)
            return {kind="button",title=t(title),run=fn}
        end
        local empty={{id="empty",title=t("None available")}}
        local function menu(id,op)
            return {kind="dropdown",choices=empty,title=t("Choose a profile"),
                get=function()return state and id=="existing" and state.active or nil end,
                set=function(key)request(op,key)end,
                disabled=function()if not state or #state[id]==0 then return t("None available") end end}
        end
        row("switch","","",button("Switch profile",function()if state then request("switch",state.shortcut) end end))
        row("reset","Reset Profile","Restore the current profile to addon defaults.",
            button("Reset Profile",function()if state then request("reset",state.active) end end))
        local edit=inputBox(p.groups[2],true)
        p.input=edit
        local placeholder=label(edit,"GameFontDisableSmall",t("Profile name"),6,7,1,"settings")
        edit:SetScript("OnTextChanged",function()placeholder:SetShown(edit:GetText()=="")end)
        local function create()request("create",edit:GetText():match("^%s*(.-)%s*$"))end
        edit:SetScript("OnEnterPressed",create)
        edit:SetScript("OnEscapePressed",function()edit:SetText("");edit:ClearFocus()end)
        edit:SetScript("OnHide",function()edit:ClearFocus()end)
        row("create","New","Create a profile with default settings and switch to it.",button("Okay",create))
        row("existing","Existing Profiles","Changes apply to every character using this profile.",menu("existing","switch"))
        row("copy","Copy From","Replace the current settings with a copy from another profile.",menu("copy","copy"))
        row("delete","Delete a Profile","Only unused named profiles can be deleted.",menu("delete","delete"))

        local function layoutRow(r,i,w,y)
            local inner=w-24
            local stacked=w<460
            local cw=stacked and inner or math.min(244,math.floor(inner*.47))
            local tw=stacked and inner or inner-cw-14
            local title,hint=r.title,r.hint
            title:SetWidth(tw)
            hint:SetWidth(tw)
            local th=title:GetStringHeight()
            local textHeight=th+3+hint:GetStringHeight()
            local control=r.control
            local bw=i==3 and math.min(70,math.floor(cw*.35)) or
                (r.options.kind=="button" and math.min(cw,148) or math.min(cw,210))
            local ch=assert(control.Refresh(bw))
            bw=control.frame:GetWidth()
            local height=stacked and textHeight+8+ch or math.max(textHeight,ch)
            local ty=y+8+(stacked and 0 or (height-textHeight)/2)
            local cy=y+8+(stacked and textHeight+8 or (height-ch)/2)
            place(title,title:GetParent(),12,ty,tw,th)
            place(hint,hint:GetParent(),12,ty+th+3,tw,textHeight-th-3)
            place(control.frame,control.frame:GetParent(),w-12-bw,cy,bw,ch)
            if i==3 then
                local ew=cw-bw-8
                place(edit,p.groups[2],w-12-cw,cy,ew,ch)
                placeholder:SetWidth(ew-12)
            end
            return y+height+16
        end
        function p.leave()
            prompt.Close()
            edit:ClearFocus()
            edit:SetText("")
            notify()
            state=nil
            if window.profiles==p then window.profiles=nil end
        end
        function p.render(w)
            w=math.min(w,layout.maxWidth or w)
            local nextState,why=read(host,window.personalProfiles)
            if not nextState or not state or state.owner~=nextState.owner or state.active~=nextState.active
                or state.character~=nextState.character or state.default~=nextState.default then
                prompt.Close()
                edit:ClearFocus()
                edit:SetText("")
                if not busy then notify() end
            end
            state=nextState
            for _,group in ipairs(p.groups) do
                group:SetShown(state~=nil)
                group.heading:SetShown(state~=nil)
            end
            if not state then
                notify(why,true)
            else
                p.rows[1].title:SetText(display(state,state.active))
                local hint=state.active==state.character and "Switch to the shared %s profile." or "Switch to %s."
                p.rows[1].hint:SetText(t(hint):format(display(state,state.shortcut)))
                p.rows[6].hint:SetText(t(#state.delete==0 and "There are no unused profiles to delete."
                    or "Only unused named profiles can be deleted."))
                for i,key in ipairs({"existing","copy","delete"}) do
                    local options=p.rows[i+3].options
                    options.choices=#state[key]>0 and state[key] or empty
                    options.title=t(#state[key]>0 and "Choose a profile" or "None available")
                end
                if prompt.frame:IsShown() then prompt.Refresh() end
            end
            feedback:SetWidth(w)
            local y=validText(feedback:GetText()) and feedback:GetStringHeight()+8 or 0
            if not state then return y end
            for i,group in ipairs(p.groups) do
                if ruled and i>1 then y=y+20 end
                local h
                if ruled then h=group.section.Render(w,group.sectionTitle)
                else
                    group.heading:SetWidth(w)
                    h=group.heading:GetStringHeight()
                end
                place(group.heading,body,0,y,w,h)
                y=y+h+(ruled and 4 or 6)
                local top=layoutRow(p.rows[i*2-1],i*2-1,w,0)
                if group.line then place(group.line,group,0,top,w,1);top=top+1 end
                local height=layoutRow(p.rows[i*2],i*2,w,top)
                place(group,body,0,y,w,height)
                y=y+height+(ruled and 0 or 14)
            end
            return y
        end
        return p
    end

    local function unavailable()return 0 end
    profiles.renderers[unavailable]=true
    function profiles.mount(page)
        local ready=profiles.renderers[page.render]
        return {id=page.id,title=t("Profiles"),
            help=ready and t("Choose shared settings or keep separate settings for this character.")
                or t("Profile management is unavailable."),
            render=ready and page.render or unavailable,targets=ready and page.targets or nil}
    end

    function lib.NewProfilesPage(host)
        if type(host)~="table" or type(host.read)~="function" or type(host.apply)~="function" then
            return nil,"profiles"
        end
        local pages={}
        local function render(body,width,window)
            local p=pages[body]
            if not p then p=build(host,body,window);pages[body]=p end
            window.profiles=p
            window.OnLeave(p.leave)
            return p.render(width)
        end
        profiles.renderers[render]=true
        return profiles.mount({id="profiles",render=render})
    end
end

do
    -- Use the same button and keyboard owner for the disclosure and each choice.
    local function checks(parent,item,reflow,advance)
        local frame=gallery.tinted(parent,nil,skin.tone(parent,"surface","multiselect.group.fill",.14,.18,.21))
        local row={frame=frame,buttons={}}
        local heading=label(frame,"GameFontHighlight",item.title,10,10,100,"multiselect")
        local count=label(frame,"GameFontHighlight","",0,0,60,"multiselect")
        count:ClearAllPoints()
        count:SetPoint("TOPRIGHT",-10,-10)
        count:SetJustifyH("RIGHT")
        count:SetTextColor(skin.tone(count,nil,"chart.series.first",unpack(mint)))
        local help=label(frame,"GameFontHighlightSmall","",10,0,100,"multiselect")
        local summary=label(frame,"GameFontHighlight","",10,0,100,"multiselect")
        row.summary=summary
        local expanded=item.layout~="expand"
        local controls,scope,reason={},nil,nil
        local function move(index,step)
            while index>=0 and index<=#item.choices do
                if controls[index] and controls[index].Focus() then return true end
                index=index+step
            end
        end
        function row.Focus() return move(0,1) end
        local function create(index)
            local options={kind="button",emphasis="secondary",align="left",title=item.title}
            local controller
            function options.run()
                if gallery.covered(frame) or disabled(item) or (item.scope and not rawequal(scope,item.scope())) then return end
                if index==0 then
                    expanded=not expanded
                else
                    local choice=item.choices[index]
                    if not choice or gallery.value(choice.disabledReason,choice.id) then return end
                    local ok,why=item.set(choice.id,not item.get(choice.id))
                    reason=ok==false and (why or item.invalid or "Invalid value") or nil
                end
                reflow()
            end
            controller=assert(lib.NewControl(frame,options))
            controls[index]=controller
            controller.nextField=function(step)
                if not move(index+step,step) then advance(step) end
            end
            local b=controller.buttons[1]
            if index==0 then row.toggle=b
            else
                row.buttons[index]=b
                b.check=gallery.checkbox(b,"UICheckButtonTemplate")
                b.check:SetSize(24,24)
                b.check:SetPoint("LEFT",3,0)
                b.check:EnableMouse(false)
            end
            controller.options=options
            return controller
        end
        local function button(i,title,on,blocked,width)
            local c=controls[i] or create(i)
            local b=c.buttons[1]
            local key=i>0 and item.choices[i].id
            if key~=c.key or not rawequal(c.owner,scope) then c.Blur() end
            c.key,c.owner=key,scope
            gallery.scopeClick(b,scope,key,item)
            c.options.title=title
            c.options.disabled=function()return blocked end
            c.frame:Show()
            if b.check then c.Resize(width,34) else c.Refresh(width) end
            if b.check then
                b.check:SetChecked(on)
                b.check:SetEnabled(not blocked)
                if not blocked then
                    local face=skin.command(b,recessedFace,"secondary")
                    if on then b.title:SetTextColor(skin.tone(b.title,"selection","multiselect.option.selected-text",.702,.957,.875))
                    else b.title:SetTextColor(unpack(face.ink)) end
                    for i,edge in ipairs(b.edges) do
                        if on then edge:SetColorTexture(skin.tone(edge,"selection","multiselect.option.selected-edge",.486,.816,.718,1))
                        else edge:SetColorTexture(unpack(i==1 and face.rim or face.edge)) end
                    end
                end
                b.title:SetPoint("LEFT",29,0)
                b.title:SetWidth(width-35)
            end
            b.title:SetMaxLines(0)
            local h=math.max(34,b.title:GetStringHeight()+12)
            b:SetHeight(h)
            c.frame:SetHeight(h)
            return h
        end
        function row.Refresh(w,blocked)
            local owner=item.scope and item.scope()
            if scope~=owner or blocked then reason=nil end
            scope=owner
            local selected,marks={},{}
            for i,c in ipairs(item.choices) do
                marks[i]=not not item.get(c.id)
                if marks[i] then selected[#selected+1]=c.title end
            end
            local n=#item.choices
            count:SetText(#selected.." / "..n)
            heading:SetWidth(w-82)
            heading:SetText(item.title)
            local y=math.max(heading:GetStringHeight(),count:GetStringHeight())+16
            local function line(font,text)
                font:SetShown(validText(text) and true or false)
                if not validText(text) then return end
                font:SetPoint("TOPLEFT",10,-y)
                font:SetWidth(w-20)
                font:SetText(text)
                y=y+font:GetStringHeight()+8
            end
            line(help,reason or type(blocked)=="string" and blocked or item.help)
            line(summary,not expanded and table.concat(selected," · "))
            if item.layout=="expand" then
                local h=button(0,(item.choose or "Choose")..(expanded and " -" or " +"),nil,blocked,w-20)
                local bw=controls[0].frame:GetWidth()
                place(controls[0].frame,frame,w-10-bw,y,bw,h)
                y=y+h+6
            end
            local cols=math.max(1,math.min(n,math.floor((w-14)/128)))
            local cell=math.min(228,(w-14)/cols-6)
            local h=0
            for i,c in ipairs(item.choices) do
                h=math.max(h,button(i,c.title,marks[i],blocked or gallery.value(c.disabledReason,c.id),cell))
            end
            for i=1,#row.buttons do
                local c=controls[i]
                c.frame:SetShown(expanded and i<=n)
                if i<=n and expanded then
                    row.buttons[i]:SetHeight(h)
                    place(c.frame,frame,10+(i-1)%cols*(cell+6),y+math.floor((i-1)/cols)*(h+6),cell,h)
                end
            end
            return y+(expanded and math.ceil(n/cols)*(h+6) or 0)+4
        end
        return row
    end

    local function multiselect(item)
        item.create=function(parent,reflow,advance) return checks(parent,item,reflow,advance) end
    end

    local fieldKinds={toggle="check",multiselect="multi",input="text",select="choice",range="range",color="color"}
    local function choices(item,values,sorting,none)
        local list,used,ids={},{},{}
        local function add(key)
            if values[key]==nil or used[key] then return end
            local id=tostring(key)
            if ids[id]~=nil or not validText(values[key]) then error("values") end
            list[#list+1]={id=id,title=values[key]}
            ids[id],used[key]=key,true
        end
        for _,key in ipairs(item.order or sorting or {}) do add(key) end
        local keys={}
        for key in pairs(values) do if not used[key] then keys[#keys+1]=key end end
        table.sort(keys,function(a,b)return tostring(a)<tostring(b) end)
        for _,key in ipairs(keys) do add(key) end
        if #list==0 then
            item.blocked=none
            list[1]={id="empty",title=none,disabledReason=none}
        end
        item.choices,item.ids=list,ids
    end

    local function deciding(state)
        return state.busy or state.form.prompt and state.form.prompt.frame:IsShown()
    end
    local function dispatch(state,item)
        local entry=item.binding
        local scope=item.scope and item.scope()
        local target=item.target and item.target()
        local strings=state.strings
        local active=state.active
        local function current()
            return active and state.active==active and rawequal(state.owner,scope)
                and (not item.scope or rawequal(item.scope(),scope))
                and (not item.target or target~=nil and rawequal(item.target(),target))
        end
        local function ready()
            local stale=strings.stale or "Selection changed. Try again."
            if not current() then return false,stale end
            for _,key in ipairs({"hidden","disabled"}) do
                local ok,value=entry.Read(key)
                if not ok then return false,stale end
                if value then return false,item.reason or strings.disabled or "This action is no longer available." end
            end
            if not current() then return false,stale end
            return true
        end
        local function run()
            if ready() then
                local busy=state.busy
                state.busy=true
                local ok,why=entry.CommitIf(current,"func")
                state.busy=busy
                if not ok then state.fail(why) end
            end
        end
        if not ready() then return state.fail("stale") end
        local ok,question=entry.Read("confirm")
        if not ok then return state.fail(question) end
        if not question then return run() end
        if not item.target or scope==nil then return state.fail("target") end
        if question==true then
            ok,question=entry.Read("confirmText")
            if not ok then return state.fail(question) end
        end
        if not validText(question) then return state.fail("confirmText") end
        if not ready() then return state.fail("stale") end
        local form=state.form
        -- The form scrolls and would clip the question. The window does not.
        form.prompt=form.prompt or assert(lib.NewConfirmation(state.window.frame))
        return form.prompt.Open({title=item.title,summary=question,confirmTitle=item.confirmTitle or item.title,
            label=strings.unavailable or "Unavailable",
            canConfirm=ready,confirm=run})
    end

    local function bind(state,item)
        local binding,why=state.registry.Resolve(state.app,item.bind)
        if not binding then error(why,0) end
        local function read(key,...)
            local ok,value,b,c=binding.Read(key,...)
            if not ok then error(value,0) end
            return value,b,c
        end
        local kind=binding.option.type
        if item.type and item.type~=kind then error("type",0) end
        item.type,item.binding=kind,binding
        item.hidden=read("hidden")
        item.title=item.hidden and item.bind[#item.bind] or read("name")
        if not validText(item.title) then error("name",0) end
        item.blocked=not item.hidden and read("disabled") and (item.reason or state.strings.disabled or "Unavailable") or nil
        if kind=="group" or kind=="header" then item.heading=item.title
        elseif kind=="description" then item.description=item.title
        elseif kind=="execute" then
            if not item.actions then
                item.actions={{run=function()
                    if not state.active or item.hidden or deciding(state) then return end
                    if state.feedback then state.feedback:Hide() end
                    state.busy=true
                    local ok,why=pcall(dispatch,state,item)
                    state.busy=nil
                    if not ok then state.fail(why) end
                end}}
            end
            item.actions[1].title=item.title
        else
            item.kind=fieldKinds[kind]
            item.help=not item.hidden and read("desc") or nil
            if kind=="multiselect" or kind=="select" then
                local values=item.hidden and {} or read("values")
                if type(values)~="table" then error("values",0) end
                choices(item,values,not item.hidden and read("sorting"),state.strings.empty or "No choices")
            end
            if kind=="multiselect" then
                local selected={}
                if not item.hidden then
                    for _,choice in ipairs(item.choices) do
                        local key=item.ids[choice.id]
                        if key~=nil then selected[choice.id]=read("get",key) end
                    end
                end
                item.value=selected
                multiselect(item)
            elseif kind=="color" then
                if not item.hidden and read("hasAlpha") then error("alpha",0) end
                item.pick=true
                item.value=item.hidden and {0,0,0} or {read("get")}
                for i=1,3 do if not level(item.value[i]) then error("color",0) end end
            else
                if kind=="range" then
                    local o=binding.option
                    if not finite(o.min) or not finite(o.max) or o.max<=o.min
                        or not atLeast(o.step or 1,.000001) then error("range",0) end
                    item.min,item.max,item.step=o.min,o.max,o.step
                end
                if not item.hidden then
                    item.value=read("get")
                    if kind=="range" and not finite(item.value) then error("value",0) end
                    if kind=="select" and item.value~=nil then item.value=tostring(item.value) end
                elseif kind=="range" then item.value=item.min end
            end
        end
    end

    local function prepare(state,item)
        function item.visible()return not item.hidden end
        function item.disabled()return item.blocked end
        function item.get(key)
            if key then return item.value[key] end
            return item.value
        end
        function item.set(value,on)
            local owner,active=state.owner,state.active
            local function current()
                return active and state.active==active and not deciding(state) and rawequal(state.owner,owner)
                    and (not item.scope or rawequal(item.scope(),owner))
            end
            if not current() then return false,state.strings.stale end
            local ok,why
            local commit=item.binding.CommitIf
            if item.type=="multiselect" then ok,why=commit(current,"set",item.ids[value],on)
            elseif item.type=="select" then ok,why=commit(current,"set",item.ids[value])
            elseif item.type=="color" then ok,why=commit(current,"set",unpack(value))
            else ok,why=commit(current,"set",value) end
            if not ok then return false,why end
            if item.type=="multiselect" then item.value[value]=on else item.value=value end
            return true
        end
    end

    function lib.NewFormPage(host)
        if type(host)~="table" or not validText(host.id) or profileRoute(host.id) or not validText(host.title)
            or type(host.items)~="table" or #host.items==0 or host.scope and type(host.scope)~="function" then
            return nil,"page"
        end
        if not gallery.fieldKeys(host.items) then return nil,"fieldKey" end
        for i,item in ipairs(host.items) do
            if type(item)~="table" then return nil,"item",i end
            if item.layout and item.layout~="wrap" and item.layout~="expand" then return nil,"layout",i end
            if item.bind then
                if not validText(host.app) or type(host.registry)~="table" or type(host.registry.Resolve)~="function"
                    or type(host.registry.Subscribe)~="function" then return nil,"registry",i end
                if type(item.bind)~="table" or #item.bind==0 then return nil,"path",i end
                for _,key in ipairs(item.bind) do if not validText(key) then return nil,"path",i end end
                if profileRoute(nil,item.bind) or item.target and type(item.target)~="function"
                    or item.create or item.actions or item.get or item.set or item.heading or item.description
                    or item.scope then return nil,"binding",i end
            elseif item.kind=="multi" and (not entriesValid(item.choices) or not validText(item.title)
                or not widgetHost(true,item)) then return nil,"multi",i end
        end
        local pages={}
        local function render(body,width,window)
            local state=pages[body]
            if not state then
                state={items={},app=host.app,registry=host.registry,strings=host.strings or {}}
                for i,source in ipairs(host.items) do
                    local item={}
                    for k,v in pairs(source) do item[k]=v end
                    item.scope=item.scope or host.scope
                    if item.bind then prepare(state,item)
                    elseif item.kind=="multi" then multiselect(item) end
                    state.items[i]=item
                end
                function state.leave()
                    state.active,state.pending,window.form=nil,nil,nil
                    if state.form then state.form.Release() end
                    if state.feedback then state.feedback:Hide() end
                    if state.stop then state.stop();state.stop=nil end
                    if state.form and state.form.prompt then state.form.prompt.Close() end
                end
                function state.fail(why)
                    if host.onError then host.onError(why) end
                    if not state.active then return end
                    local feedback=state.feedback or label(body,"GameFontHighlight","",0,0,width,"form")
                    state.feedback=feedback
                    feedback:SetTextColor(skin.tone(feedback,"error","form.result.error",1,.58,.48))
                    feedback:SetText(state.strings.failed or "Action unavailable. Review your selection.")
                    feedback:Show()
                    window.Refresh()
                end
                pages[body]=state
            end
            state.window=window
            window.OnLeave(state.leave)
            local owner=host.scope and host.scope()
            for _,item in ipairs(state.items) do
                if item.bind then
                    local ok,reason=pcall(bind,state,item)
                    if not ok then error(table.concat(item.bind,".").." · "..tostring(reason),0) end
                end
            end
            if not state.form then
                state.form=assert(lib.NewForm(body,state.items,function(h)
                    body:SetHeight(math.max(1,h+(state.offset or 0)))
                end))
                state.form.frame:SetPoint("TOPLEFT")
            end
            if state.registry and not state.stop then
                state.stop=assert(state.registry.Subscribe(state.app,function()
                    if state.pending then return end
                    local token={}
                    state.pending=token
                    C_Timer.After(0,window.Guard(function()
                        if state.pending==token then window.Refresh() end
                    end))
                end))
            end
            if not state.active or not rawequal(state.owner,owner) then
                state.active={}
                if state.form.prompt then state.form.prompt.Close() end
                if state.feedback then state.feedback:Hide() end
            end
            state.pending,state.owner=nil,owner
            window.form=state.form
            if state.form.prompt then state.form.prompt.Refresh() end
            local y=0
            if state.feedback and state.feedback:IsShown() then
                state.feedback:SetWidth(width)
                y=state.feedback:GetStringHeight()+8
            end
            state.form.frame:SetPoint("TOPLEFT",0,-y)
            state.offset=y
            return y+state.form.Refresh(math.min(width,window.formLayout and window.formLayout.maxWidth or width))
        end
        return {id=host.id,title=host.title,group=host.group,help=host.help,targets=host.targets,render=render}
    end
end
