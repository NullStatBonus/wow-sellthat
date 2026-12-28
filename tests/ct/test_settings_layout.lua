-- Every settings page has the edges, gaps and help line of LTT's settings standard.
local ct = ...
local H = require("helpers")

ct.test("settings layout: every page starts at the shared edge and stays inside the form width", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns, S = ctx.ns, ctx.ns.Settings
    ns.Core.Ignore(4306, "Silk Cloth")
    S.grayOpen = true
    local function measure(name)
        local left = S.frame:GetLeft()
        ctx.eq(ns.Log.failures.settings, nil, name)
        H.near(ctx, S.body:GetLeft() - left, 206, .5, name .. " left edge")
        for key, c in pairs(S.controls) do
            local f = c.frame
            if f and f:IsVisible() then
                H.near(ctx, f:GetLeft() - left, 206, .5, name .. " " .. key .. " left edge")
                ctx.ok(f:GetRight() - left <= 806.5, name .. " " .. key .. " right edge " .. (f:GetRight() - left))
            end
        end
    end
    for _, page in ipairs(S.PAGES) do
        ctx.ok(S.Open(page.id), page.id)
        S.frame:SetSize(940, 620)
        S.Redraw()
        local shown
        for _, p in ipairs(S.shared.pages or {}) do if p.id == S.page then shown = p end end
        if shown then
            ctx.ok(shown.help and #shown.help > 0 and #shown.help <= 100, page.id .. " help line: " .. tostring(shown.help))
        end
        if S.page ~= "profiles" then measure(page.id) end
        if page.id == "advanced" then
            for i = 2, 3 do S.shared.tabs.buttons[i]:Click(); measure("advanced tab " .. i) end
        end
    end
end)

ct.test("settings layout: consecutive rows are 8 apart", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local S = ctx.ns.Settings
    S.Open("auctions")
    local c = S.controls
    local rows = { c.sellBar, c.autoList, c.staging, c.ahTab, c.scanRemind, c.remindHours }
    for i = 2, #rows do H.near(ctx, rows[i - 1].frame:GetBottom() - rows[i].frame:GetTop(), 8, .5, "gap " .. i) end
end)

ct.test("settings layout: one slider drag saves each step, recomputes once and is one Undo", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns, S = ctx.ns, ctx.ns.Settings
    S.Open("advanced", "minPoints")
    local before, changed, original = ns.db.settings.minPoints, 0, S.Changed
    S.Changed = function(...) changed = changed + 1; return original(...) end
    local slider = S.controls.minPoints.slider
    slider:GetScript("OnMouseDown")(slider, "LeftButton")
    for _, v in ipairs({ before + 1, before + 2, before + 3 }) do slider:SetValue(v) end
    ctx.eq(ns.db.settings.minPoints, before + 3, "saved while dragging")
    ctx.eq(changed, 0, "no recompute while dragging")
    slider:GetScript("OnMouseUp")(slider, "LeftButton")
    ctx.eq(changed, 1, "one recompute")
    ctx.ok(S.Undo())
    ctx.eq(ns.db.settings.minPoints, before, "Undo restores the value from before the drag")
end)

ct.test("settings layout: Move saves on Done and restores on Cancel, page change and lock", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns, S = ctx.ns, ctx.ns.Settings
    local s = ns.db.settings
    s.windowX, s.windowY = 42, 16
    ns.Adapter.ScreenSize = function() return 1280, 720 end
    local function start()
        H.reportTab(S)
        H.press(S.controls.report.frame, "Move")
        ctx.ok(ns.Preview.frame:IsVisible(), "the sample shows the place")
        ctx.ok(S.controls.moving, "Done and Cancel")
        ns.Preview.frame:ClearAllPoints()
        ns.Preview.frame:SetPoint("CENTER", nil, "CENTER", 11, -22)
    end
    start(); H.press(S.controls.moving.frame, "Cancel")
    ctx.eq(s.windowX, 42, "Cancel")
    start(); S.Open("home")
    ctx.eq(s.windowX, 42, "page change")
    ctx.ok(not ns.Preview.frame:IsShown(), "sample closed")
    start(); S.SetValue("windowLocked", true); S.Redraw()
    ctx.eq(s.windowX, 42, "lock")
    ctx.ok(not S.controls.moving, "no Done after a lock")
    S.SetValue("windowLocked", false)
    start(); H.press(S.controls.moving.frame, "Done")
    ctx.ok(s.windowX ~= 42, "Done saves the new place")
    ctx.ok(S.Undo())
    ctx.eq(s.windowX, 42, "Undo restores it")
    ctx.eq(ctx.entry("failures"), "none", "no failure")
end)
