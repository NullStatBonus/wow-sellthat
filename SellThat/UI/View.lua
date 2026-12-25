-- One report, two hosts (G5.3): the standalone window and the auction house tab mount the same Report widget,
-- with the same rows, page, filters, selection and scroll. Only one host shows it at a time. Redraws are
-- coalesced: item data for visible rows and money changes redraw once, never the opportunity model.
local _, ns = ...
local A, L = ns.Adapter, ns.L
local V = { redraws = 0, rev = 0 }
ns.View = V

-- The data revision of the Finance page: it changes whenever the money record or the ledger changes, and the page
-- keeps its history result for one revision (UI/Report.lua, View:FinData). Wrapping the writers here keeps every path
-- that records money or a posting counted, whatever calls it.
local function bump(owner, name)
    local original = owner and owner[name]
    if type(original) ~= "function" then return end
    owner[name] = function(...)
        V.rev = V.rev + 1
        return original(...)
    end
end
for _, name in ipairs({ "Observe", "Record", "Compact" }) do bump(ns.Money, name) end
for _, name in ipairs({ "Post", "Sale", "Expire", "Prune" }) do bump(ns.Ledger, name) end

function V.Report()
    if not V.report then
        local ok,report=pcall(ns.Report.New)
        if not ok then
            ns.Log.Failure("report",report)
            A.Print(L["Unavailable"])
            return
        end
        V.report=report
    end
    return V.report
end

-- Puts the report into host (a frame) as "window" or "ah": its rectangle R is (x, y, w, h) inside the host (the
-- layout sheet's host rectangles, Model/Layout.lua).
function V.Mount(host, mode, x, y, w, h)
    local r = V.Report()
    if not r then return end
    r.frame:SetParent(host)
    -- The auction panel sits above the standalone window. Rebase navigation after each move.
    r.overview:SetFrameLevel(r.frame:GetFrameLevel() + 10)
    r.frame:ClearAllPoints()
    r.frame:SetPoint("TOPLEFT", host, "TOPLEFT", x, -y)
    r.host = mode
    r.frame:Show()
    r:Layout(w, h)
end

-- A bar review and a confirmed post use the same route. Never press a trade action.
function V.Review()
    if ns.db and ns.db.settings.auctionsEnabled == false then return end
    if not ns.AHTab.IsShown() and (ns.Core.Settings().ahTab == false or not ns.AHTab.Open()) then
        ns.Window.Show(true)
    end
    local v, row = V.report, ns.Core.NextUnstagedSell()
    if not v or not v:IsShown() then return end
    v:Say(nil)
    v.reviewing = not row
    v:TodayReview("sell", row and row.itemID)
end

-- A confirmation can precede BAG_UPDATE_DELAYED. Never focus a stack still in the old snapshot.
local function afterPost()
    local post = ns.Core.reviewPost
    if not post then return end
    if (A.Clock() or 0) - post.at > ns.Core.POST_SECONDS then ns.Core.reviewPost = nil; return end
    local stack = ns.Report.Stack(post.itemID)
    if stack and stack.qty > post.before - post.qty then return end
    ns.Core.reviewPost = nil
    ns.SellBar.message = nil
    ns.SellBar.Refresh()
    V.Review()
end

-- /st: toggles the standalone report. With the AH tab showing it, the report moves out and the auction house
-- returns to the tab the player had before.
function V.Toggle(today)
    if ns.db and ns.db.settings.auctionsEnabled == false then return ns.Settings.Open("home") end
    if ns.Window.IsShown() then ns.Window.Show(false); return end
    if ns.AHTab.IsShown() then ns.AHTab.Release() end
    if today and V.report then V.report:SetPage("today") end
    ns.Window.Show(true)
end

function V.Shows(itemID)
    return V.report ~= nil and V.report:VisibleItems()[itemID] == true
end

-- One redraw of the visible report, after a short wait that gathers bursts.
function V.Redraw()
    if not (V.report and V.report:IsShown()) or V.pending then return end
    V.pending = true
    local function run()
        V.pending = false
        if V.report and V.report:IsShown() then
            V.redraws = V.redraws + 1
            V.report:Redraw()
        end
    end
    if not A.After(0.2, run) then run() end
end

function V.MoneyChanged()
    V.rev = V.rev + 1
    if V.report and V.report:IsShown() and (V.report.page == "fin" or V.report.page == "today") then V.Redraw() end
end

-- Name (cached) and quality of a visible item; asks the client for item data only here and for watched items.
function V.ItemLabel(itemID)
    local name, quality = A.ItemDetails(itemID)
    if name then ns.db.names[itemID] = name; return name, quality end
    return ns.db.names[itemID] or L["Item %d"]:format(itemID), nil
end

function V.ItemIcon(itemID)
    return A.ItemIcon(itemID) or "Interface\\Icons\\INV_Misc_QuestionMark"
end

-- Tooltip lines of a gap marker: the days with no data between two plotted points.
function V.GapTip(g)
    return { L["No data from %s to %s"]:format(V.DateText(g.from), V.DateText(g.to)) }
end

function V.DateText(day)
    return A.DateText(day) or L["day %d"]:format(day)
end

-- Combat lockdown: the report lets go of the keyboard, and takes it back when the player is out of combat.
A.OnEvent("PLAYER_REGEN_DISABLED", function() if V.report then V.report:KeyboardOff() end end)

A.OnEvent("PLAYER_LOGIN", function()
    ns.Core.OnRefresh(afterPost)
    ns.Core.OnRefresh(function() if V.report then V.report:Redraw() end end)
end)
