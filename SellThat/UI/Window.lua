-- The standalone window (/st): the report anywhere, read-only for market actions outside the auction house.
-- LTT owns the window and resizing. SellThat owns the saved position per profile.
local _, ns = ...
local A, L, W, Lay = ns.Adapter, ns.L, ns.Widgets, ns.Layout
local Window = { W = 620, H = 400 }
ns.Window = Window

-- Keep room for the game on both sides, even on ultrawide screens.
local function defaultSize()
    local sw, sh
    if A.ScreenSize then sw, sh = A.ScreenSize() end
    if type(sw) == "number" and type(sh) == "number" and sw > 0 and sh > 0 then
        local w = math.max(420, math.min(math.floor(sw - 24), 820, math.max(620, math.floor(sw * 0.46))))
        local h = math.max(440, math.min(math.floor(sh * 0.70), math.floor(sh - 80)))
        return w, h
    end
    return Window.W, Window.H
end

-- LTT keeps its own windows on the screen, but SellThat scales this one. A large size makes the frame smaller, so
-- the content still grows. Returns how far the center can move, or nil when nothing limits the window.
local full
local function fit(f)
    local size, sw, sh = ns.Theme.Alpha("reportScale"), A.ScreenSize()
    if not (sw and sh) then f:SetScale(size); return end
    sw, sh = sw - 16, sh - 16
    local w, h = f:GetWidth(), f:GetHeight()
    -- The size without the limit returns when there is room, unless the player gave the window another one.
    if not full or math.abs(w - full.nowW) > 1 or math.abs(h - full.nowH) > 1 then full = { w = w, h = h } end
    local nowW, nowH = full.w, full.h
    if size > 1 then
        local minW, minH = f:GetResizeBounds()
        minW, minH = math.min(nowW, minW), math.min(nowH, minH)
        size = math.max(1, math.min(size, sw / minW, sh / minH))
        nowW, nowH = math.min(nowW, math.max(minW, sw / size)), math.min(nowH, math.max(minH, sh / size))
    end
    full.nowW, full.nowH = nowW, nowH
    f:SetScale(size)
    if math.abs(w - nowW) > .01 or math.abs(h - nowH) > .01 then f:SetSize(nowW, nowH) end
    if size > 1 then return math.max(0, (sw / size - nowW) / 2), math.max(0, (sh / size - nowH) / 2) end
end

function Window.Position()
    local f, s = Window.frame, ns.Core.Settings()
    if not f then return end
    local farX, farY = fit(f)
    local x, y = s.windowX, s.windowY
    if farX and type(x) == "number" and type(y) == "number" then
        x, y = math.max(-farX, math.min(farX, x)), math.max(-farY, math.min(farY, y))
    end
    f:ClearAllPoints()
    if type(x) == "number" and type(y) == "number" and math.abs(x) < 100000 and math.abs(y) < 100000 then
        f:SetPoint("CENTER", nil, "CENTER", x, y)
    else
        f:SetPoint("CENTER")
    end
end

local function build()
    local dw,dh=defaultSize()
    local glyphs=ns.Libraries.Glyphs()
    local v=assert(ns.Libraries.Widget("NewWindow","Open Close Refresh",{
        title=L["SellThat"],width=dw,height=dh,style=ns.Theme.PaintedStyle(),
        controls=glyphs and {settings=function() ns.Settings.Open() end} or nil,
        render=function(body,w,view,h)
            W.Surface(view.surface)
            -- Do not steal the single report back from the native AH host.
            if ns.AHTab.IsShown() then return h end
            local extent=math.max(330,h)
            ns.View.Mount(body,"window",0,0,w,extent)
            return extent
        end,
    }),"report window")
    local f=v.frame
    Window.shared,Window.frame=v,f
    if not glyphs then
        Window.gear=W.Gear(f)
        Window.gear.frame:SetPoint("RIGHT",v.close,"LEFT",-4,0)
    end
    local session
    local host = {
        owner = ns.Core.Settings,
        locked = function() return ns.Core.Settings().windowLocked == true end,
        preview = function() end, -- NewWindow starts the drag before this hook.
        stop = function() f:StopMovingOrSizing() end,
        candidate = function()
            local x, y = A.Method(f, "GetCenter")
            local w, h = A.ScreenSize()
            local scale = f:GetScale() or 1
            if x and y and w and h then return { x - w / (2*scale), y - h / (2*scale) } end
        end,
        commit = function(point, owner) owner.windowX, owner.windowY = point[1], point[2] end,
        apply = Window.Position,
        finish = function() session = nil end,
    }
    local move=assert(ns.Libraries.Call("NewMove",host),"window movement")
    f:HookScript("OnDragStart",function()
        session=move.Begin()
        if not session then host.stop(); Window.Position() end
    end)
    f:HookScript("OnDragStop",function()
        if session then move.Done(session) end
    end)
    f:HookScript("OnHide",function()
        if session then move.Cancel(session) end
    end)
    return v
end

-- Shows (true) or hides (false) the window. Failure turns the window off and is logged.
function Window.Show(show)
    if show and ns.db and ns.db.settings.auctionsEnabled == false then return false end
    local ok, err = pcall(function()
        if not show then
            if Window.shared then Window.shared.Close() end
            return
        end
        local v=Window.shared or build()
        Window.Position()
        local report=ns.View.Report()
        if not report then return end
        report:ResetFinance("window")
        v.Open()
        -- NewWindow measures before Show, so the first paint runs once visible.
        report:Redraw()
    end)
    if not ok then
        if Window.shared then Window.shared.Close() end
        ns.Log.Failure("window",err)
        A.Print(L["Unavailable"])
        return false
    end
    return Window.IsShown()
end

function Window.IsShown() return Window.frame ~= nil and Window.frame:IsShown() and true or false end
