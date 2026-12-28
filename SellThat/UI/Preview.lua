-- The Appearance preview (docs/ux-design.md): two sample rows drawn by the production row renderer (UI/Report.lua)
-- with the player's surface color and opacity settings. The rows hold sample data, take no item data and have no
-- trading callbacks: the Sell and Buy buttons stay disabled and the stand-in view ignores every click.
local _, ns = ...
local A, L, Fmt, W, Lay = ns.Adapter, ns.L, ns.Format, ns.Widgets, ns.Layout
local P = { W = 588, ROWS = 2 }
ns.Preview = P

-- The stand-in for the report view that the row renderer reads: geometry and no-op callbacks.
local function stand()
    local C = P.W - 20
    return { C = C, cells = Lay.Cells(C, false), wide = false, atAH = false, selected = "sample:1",
        Select = function() end, Act = function() end, WriteList = function() end,
        SetExpRange = function() end, IgnoreItem = function() end }
end

local function sampleEntries()
    local R = ns.Rows
    local function entry(n, level, profit, margin, qty, kind, badges)
        return { kind = "row", sample = true, key = "sample:" .. n, itemID = 0, qty = qty, level = level, hidden = false,
            profit = R.Signed(profit), margin = Fmt.Percent(margin), confText = R.Level(level),
            ageText = L["Auctionator %s"]:format(Fmt.Age(0)), badgeText = badges, action = kind, enabled = false, h = Lay.ROW_H,
            row = { profit = profit } }
    end
    return {
        entry(1, "high", 18000, 9000, 20, "sell", ""),
        entry(2, "low", 4000, 3000, 3, "buy", table.concat({ L["Quantity assumed"], L["15% cut assumed"] }, "  ·  ")),
    }
end

function P.Build()
    if P.frame then return P.frame end
    P.view=stand()
    P.window=assert(ns.Libraries.Widget("NewWindow","Open Close Refresh",{
        title=L["Sample data"],width=P.W,height=270,style=ns.Theme.PaintedStyle(),closeStyle=ns.Libraries.CloseStyle(),
        render=function(body,w,v,h)
            if not P.list then
                P.list=W.List.New(body,ns.Report.BuildOpp,ns.Report.BindOpp)
                P.list.view=P.view
            end
            W.Surface(v.surface)
            P.view.C=w-28
            P.view.cells=Lay.Cells(w-28,false)
            P.list:Place(0,0,w,h)
            P.list:SetEntries(sampleEntries())
            return h
        end,
    }),"preview")
    P.frame=P.window.frame
    return P.frame
end

function P.Refresh()
    if not (P.frame and P.frame:IsShown()) then return end
    P.frame:SetScale(ns.Theme.Alpha("reportScale"))
    P.window.Refresh()
end

-- Shows or hides the preview next to a frame (the settings window), or in the middle of the screen.
function P.Toggle(anchor)
    local ok, err = pcall(function()
        local f = P.Build()
        if f:IsShown() then f:Hide(); return end
        f:ClearAllPoints()
        P.anchor = anchor
        if anchor then f:SetPoint("TOP", anchor, "BOTTOM", 0, -4) else f:SetPoint("CENTER", nil, "CENTER", 0, -250) end
        P.window.Open()
        P.Refresh()
    end)
    if not ok then ns.Log.Failure("preview", err) end
    return P.frame and P.frame:IsShown() or false
end
