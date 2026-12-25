-- The SellThat tab in the auction house window (graft from p09), on both clients, after Auctionator's tabs.
--   Era (AuctionFrame): a bottom tab AuctionFrameTab<n> at the first free number, PanelTemplates_SetNumTabs, an
--     OnClick that runs Blizzard's AuctionFrameTab_OnClick and then shows our panel; a hook on
--     AuctionFrameTab_OnClick hides it when another tab is chosen.
--   Forever (AuctionHouseFrame): the frame's tab system (AddNamedTab) when present, else a tab in its Tabs list
--     with PanelTemplates and a hook on SetDisplayMode.
--   Neither: a SellThat button on the frame opens the standalone report (degraded access, labeled in the log).
-- Installed the frame after AUCTION_HOUSE_SHOW (G5.4), so Auctionator's own tabs exist; checked again at each
-- visit. The panel mounts the shared report with market actions on. Nothing here posts, buys or bids.
local _, ns = ...
local L, A = ns.L, ns.Adapter

local T = { state = "none", conflicts = 0 }
ns.AHTab = T

local function name(frame) return A.Method(frame, "GetName") end

-- Every tab button of the window except ours: { button, id, pos, foreign, name, text }.
-- id is the button's own number (GetID; 0 or nil when the tab has none: Blizzard's tabs of the modern frame are
-- numbered by their place in frame.Tabs, pos). Foreign tabs are the ones other addons add under a child of the frame
-- (LibAHTab, which Auctionator uses, parents its buttons to a helper frame, so the template's parentArray puts them
-- in that child's Tabs, never in frame.Tabs).
function T.List()
    local frame = A.AHFrame()
    local out, seen = {}, {}
    if not frame then return out end
    local function add(button, pos, foreign)
        if type(button) ~= "table" or seen[button] or button == T.button then return end
        seen[button] = true
        local id = A.Method(button, "GetID")
        if type(id) ~= "number" or id <= 0 then id = nil end
        out[#out + 1] = { button = button, id = id, pos = pos, foreign = foreign, name = A.Method(button, "GetName"),
            text = A.Method(button, "GetText") }
    end
    local base = name(frame)
    if base then for i = 1, (rawget(frame, "numTabs") or 0) + 8 do add(A.Resolve(base .. "Tab" .. i), i) end end
    local tabs = rawget(frame, "Tabs")
    if type(tabs) == "table" then for i, b in ipairs(tabs) do add(b, i) end end
    for _, child in ipairs({ A.Method(frame, "GetChildren") }) do
        local sub = type(child) == "table" and rawget(child, "Tabs")
        if type(sub) == "table" and sub ~= tabs then for i, b in ipairs(sub) do add(b, i, true) end end
    end
    return out
end

-- The number a tab holds in the window: its own number, else its place in the frame's Tabs. Other addons' tabs
-- count only with a number of their own (their place is in another array).
local function numberOf(t) return t.id or (not t.foreign and t.pos) or nil end

-- Tabs that share a number with another, ours included (0 is healthy).
function T.Verify()
    local used, bad = {}, 0
    local all = T.List()
    if T.button and T.id then all[#all + 1] = { id = T.id } end
    for _, t in ipairs(all) do
        local n = not t.foreign and numberOf(t) or nil -- tabs of another parent number nothing in frame.Tabs
        if n ~= nil then
            if used[n] then bad = bad + 1 end
            used[n] = true
        end
    end
    T.conflicts = bad
    if bad > 0 then ns.Log.Failure("ah-tab", ("%d tab number conflicts"):format(bad)) end
    return bad
end

-- The panel is the report's rectangle R inside the host (Era 804 x 339 in 832 x 447, Forever 784 x 502 in 800 x 538 at
-- the reference sizes). When the panel has no size yet, the rectangle is computed from the host's size.
local function panelRect()
    local kind = T.kind == "legacy" and "era" or "forever"
    local w, h = T.panel:GetWidth(), T.panel:GetHeight()
    if not w or w < 100 or not h or h < 100 then
        local fw, fh = T.frame:GetWidth(), T.frame:GetHeight()
        if not fw or fw < 100 then fw = kind == "era" and 832 or 800 end
        if not fh or fh < 100 then fh = kind == "era" and 447 or 538 end
        local _, _, rw, rh = ns.Layout.Host(kind, fw, fh)
        return rw, rh
    end
    return w, h
end

local function enabled()
    local s = ns.Core.Settings()
    return s.auctionsEnabled ~= false and s.ahTab ~= false
end

local function show()
    if not T.panel then return end
    if not enabled() then T.panel:Hide(); return end
    if ns.Window.IsShown() then ns.Window.Show(false) end -- one report on screen: the tab takes it
    T.panel:Show()
    local w, h = panelRect()
    local report=ns.View.Report()
    if not report then T.Release(); return end
    report:ResetFinance("ah")
    ns.View.Mount(T.panel, "ah", 0, 0, w, h)
    ns.SellBar.Refresh()
    ns.Log.Record("ah-tab", "shown")
end

local function hide() if T.panel then T.panel:Hide() end end

local function buildPanel(frame, kind)
    local panel = A.CreateFrame("Frame", "SellThatAHPanel", frame)
    local h = ns.Layout.HOSTS[kind == "legacy" and "era" or "forever"]
    panel:SetPoint("TOPLEFT", frame, "TOPLEFT", h.x, -h.y)
    panel:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -h.right, h.bottom)
    panel:SetFrameLevel((frame:GetFrameLevel() or 1) + 20)
    panel:EnableMouse(true)
    panel:SetScript("OnHide", function() ns.SellBar.Refresh() end)
    panel:SetScript("OnSizeChanged", function()
        if panel:IsVisible() and ns.View and ns.View.report and ns.View.report.host == "ah" then
            local w, h = panelRect()
            ns.View.report:Layout(w, h)
        end
    end)
    panel:Hide()
    return panel
end

local function createButton(btnName, parent, templates)
    for _, template in ipairs(templates) do
        local b = A.CreateFrame("Button", btnName, parent, template)
        if type(b) == "table" then return b end
    end
    return A.CreateFrame("Button", btnName, parent)
end

-- First number after every other tab (Blizzard's and other addons', whatever their number or place), never one in
-- use. Our own slot does not count, so a repair does not keep climbing.
local function freeNumber(frame, base)
    local top = T.button and 0 or math.max(rawget(frame, "numTabs") or 0, #(rawget(frame, "Tabs") or {}))
    local used = {}
    for _, t in ipairs(T.List()) do
        top = math.max(top, t.id or 0, t.pos or 0)
        local n = numberOf(t)
        if n then used[n] = true end
    end
    local n = top + 1
    while A.Resolve(base .. "Tab" .. n) ~= nil or used[n] do n = n + 1 end
    return n
end

-- The number PanelTemplates counts our tab by: its place in frame.Tabs.
local function placeOf(frame, button, fallback)
    local tabs = rawget(frame, "Tabs")
    if type(tabs) == "table" then for i, b in ipairs(tabs) do if b == button then return i end end end
    return fallback
end

local function viaTabSystem(frame)
    if type(rawget(frame, "AddNamedTab")) ~= "function" and type(frame.AddNamedTab) ~= "function" then return false end
    local ok, id = pcall(frame.AddNamedTab, frame, L["SellThat"], T.panel)
    if not ok then ns.Log.Failure("ah-tab", "AddNamedTab: " .. tostring(id)); return false end
    T.id = id
    T.button = A.Method(frame, "GetTabButton", id) or { GetID = function() return id end }
    T.state = "tabsystem"
    T.panel:SetScript("OnShow", function() show() end)
    return true
end

-- LibAHTab (Auctionator ships it; the established control for extra tabs of the modern window): it numbers nothing,
-- chains the tab after the last one and hides the attached panel at each display mode change. Created once, after
-- AUCTION_HOUSE_SHOW; a tab of the same id (an earlier window) is reused.
local function viaLibAHTab(frame, kind)
    if kind ~= "modern" then return false end
    local lib = A.LibAHTab()
    if not lib then return false end
    if not A.Method(lib, "DoesIDExist", "SellThat") then
        local ok, err = pcall(lib.CreateTab, lib, "SellThat", T.panel, L["SellThat"])
        if not ok then ns.Log.Failure("ah-tab", "LibAHTab: " .. tostring(err)); return false end
    end
    local b = A.Method(lib, "GetButton", "SellThat")
    if type(b) ~= "table" then return false end
    b.frameRef = T.panel -- a tab kept from an earlier window shows this window's panel
    T.panel:SetScript("OnShow", function() if not T.mounting then T.mounting = true; pcall(show); T.mounting = false end end)
    T.lib, T.button, T.id, T.state, T.conflicts = lib, b, nil, "libahtab", 0
    return true
end

local function viaPanelTabs(frame, kind)
    local base = name(frame)
    if not base or not (A.Has("PanelTemplates_SetNumTabs") and A.Has("PanelTemplates_SetTab")) then return false end
    local n = freeNumber(frame, base)
    local tabs = rawget(frame, "Tabs")
    local last = A.Resolve(base .. "Tab" .. (n - 1))
    if type(tabs) == "table" and tabs[#tabs] then last = tabs[#tabs] end
    for _, t in ipairs(T.List()) do -- after other addons' tabs too, when they are already there
        if t.foreign and t.button ~= last and type(t.button.GetRight) == "function" then
            local r, lr = A.Method(t.button, "GetRight"), last and A.Method(last, "GetRight")
            if r and (not lr or r > lr) then last = t.button end
        end
    end
    local templates = kind == "legacy" and { "AuctionTabTemplate", "CharacterFrameTabButtonTemplate", "PanelTabButtonTemplate" }
        or { "AuctionHouseFrameDisplayModeTabTemplate", "PanelTabButtonTemplate" }
    local b = createButton(base .. "Tab" .. n, frame, templates)
    if not b then return false end
    b:SetID(n)
    b:SetText(L["SellThat"])
    A.Call("PanelTemplates_TabResize", b, 0)
    if last then b:SetPoint("LEFT", last, "RIGHT", -8, 0) else b:SetPoint("TOPLEFT", frame, "BOTTOMLEFT", 20, 2) end
    b:SetScript("OnClick", function(self)
        T.previous = T.Selected()
        if kind == "legacy" and A.Has("AuctionFrameTab_OnClick") then
            A.Call("AuctionFrameTab_OnClick", self)
        elseif kind ~= "legacy" and type(frame.SetDisplayMode) == "function" then
            A.Method(frame, "SetDisplayMode", {})
        end
        A.Call("PanelTemplates_SetTab", frame, placeOf(frame, b, T.id or n))
        show()
    end)
    if type(tabs) == "table" and not placeOf(frame, b) then tabs[#tabs + 1] = b end -- the template may add it already
    local count = type(tabs) == "table" and #tabs or n
    frame.numTabs = count
    A.Call("PanelTemplates_SetNumTabs", frame, count)
    A.Call("PanelTemplates_EnableTab", frame, count)
    if kind == "legacy" then A.HookGlobal("AuctionFrameTab_OnClick", function(self) if self ~= b then hide() end end) end
    A.HookMethod(frame, "SetDisplayMode", hide)
    T.id, T.button, T.state = n, b, "paneltabs"
    -- a tab added later (Auctionator's) calls this: check the numbers again
    A.HookGlobal("PanelTemplates_SetNumTabs", function(target) if target == frame then T.Recheck() end end)
    -- LibAHTab (Auctionator) resizes each tab it creates: the moment a new tab exists
    A.HookGlobal("PanelTemplates_TabResize", function() T.Recheck() end)
    return true
end

-- No tab mechanism: one SellThat button on the frame opens the standalone report.
local function viaButton(frame)
    local ok,b=pcall(ns.Widgets.Button,frame,L["SellThat"],90,function() ns.View.Toggle() end,22)
    if not ok then return false end
    b:SetPoint("TOPRIGHT",frame,"TOPRIGHT",-40,-4)
    T.button, T.state = b, "button"
    return true
end

-- The tab the host shows now (before ours was chosen), to return to it on /st.
function T.Selected()
    local frame = T.frame
    local id = frame and (rawget(frame, "selectedTab") or A.Call("PanelTemplates_GetSelectedTab", frame))
    for _, t in ipairs(T.List()) do if numberOf(t) == id then return t.button end end
end

-- Our tab shares its number with a later tab: take the first free number. When that cannot be done (the number is
-- not ours to choose, or the change did not hold), hide the tab and keep the SellThat button on the frame.
function T.Repair()
    local frame, button = T.frame, T.button
    if T.state == "paneltabs" and button then
        local n = freeNumber(frame, name(frame))
        if pcall(button.SetID, button, n) then
            T.id = n
            local tabs = rawget(frame, "Tabs")
            local count = type(tabs) == "table" and #tabs or math.max(rawget(frame, "numTabs") or 0, n)
            frame.numTabs = count
            A.Call("PanelTemplates_SetNumTabs", frame, count)
            if T.Verify() == 0 then
                ns.Log.Record("ah-tab", ("moved to number %d"):format(n))
                return true
            end
        end
    end
    ns.Log.Failure("ah-tab", "the tab number cannot be kept: using the SellThat button")
    if button and type(button.Hide) == "function" then pcall(button.Hide, button) end
    hide()
    T.id, T.button = nil, nil
    if not viaButton(frame) then T.state = "none" end
    T.conflicts = 0
    return false
end

-- Checks the numbers (at each visit and when the window's tab count changes) and repairs a clash.
function T.Recheck()
    if not enabled() or T.rechecking or not T.frame or not T.button or T.state == "button" or T.state == "none" or T.state == "libahtab" then return end
    T.rechecking = true
    local ok, err = pcall(function() if T.Verify() > 0 then T.Repair() end end)
    T.rechecking = false
    if not ok then ns.Log.Failure("ah-tab", err) end
end

-- Installs once per window; at later visits only checks the numbers. Returns true when a tab or button exists.
function T.Install()
    if not enabled() then return false end
    local frame = A.AHFrame()
    if not frame then return false end
    if T.frame == frame then
        T.Recheck()
        if T.state ~= "none" then ns.Log.Record("ah-tab", ("installed %s on %s window"):format(T.state, T.kind)) end
        return T.state ~= "none"
    end
    T.frame, T.kind = frame, rawget(frame, "Tabs") ~= nil and "modern" or (A.Resolve("AuctionHouseFrame") == frame and "modern" or "legacy")
    T.panel = buildPanel(frame, T.kind)
    local done = viaLibAHTab(frame, T.kind) or viaTabSystem(frame) or viaPanelTabs(frame, T.kind) or viaButton(frame)
    if not done then T.state = "none" end
    ns.Log.Record("ah-tab", ("installed %s on %s window"):format(T.state, T.kind))
    if T.state == "libahtab" then return done end -- no tab numbers to verify
    T.Verify()
    -- Auctionator adds its tabs when its own frame shows, which can be after this: look again shortly.
    for _, s in ipairs({ 0.5, 2, 5 }) do A.After(s, function() pcall(T.Recheck) end) end
    return done
end

function T.SetEnabled(on)
    if not on then
        if T.IsShown() then T.Release() end
        hide()
        if T.button and type(T.button.Hide) == "function" then pcall(T.button.Hide, T.button) end
        return
    end
    if T.button and type(T.button.Show) == "function" then pcall(T.button.Show, T.button)
    elseif ns.Core and ns.Core.AtAH() then pcall(T.Install) end
end

function T.IsShown() return T.panel ~= nil and T.panel:IsVisible() and true or false end

-- Opens the SellThat tab (a player's click elsewhere, never from a timer).
function T.Open()
    if not enabled() then return false end
    if not T.button then return false end
    if T.state == "tabsystem" then
        local frame = T.frame
        if type(frame.SetTab) == "function" and pcall(frame.SetTab, frame, T.id) then return true end
    end
    if T.state == "button" then return false end
    return (pcall(T.button.Click, T.button))
end

-- Gives the auction house body back to the tab the player had before ours (the report moves to /st).
function T.Release()
    local prev = T.previous
    if not prev then
        for _, t in ipairs(T.List()) do
            if not t.foreign and type(t.button) == "table" and type(t.button.Click) == "function" then
                prev = t.button
                break
            end
        end
    end
    if prev and type(prev.Click) == "function" then pcall(prev.Click, prev) end
    hide()
end

A.OnEvent("AUCTION_HOUSE_SHOW", function()
    local function install()
        local ok, err = pcall(T.Install)
        if not ok then ns.Log.Failure("ah-tab", err) end
        if ns.SellBar then ns.SellBar.Open() end
    end
    if not A.After(0, install) then install() end
end)
A.OnEvent("AUCTION_HOUSE_CLOSED", function()
    hide()
    if ns.SellBar then ns.SellBar.Close() end
end)
