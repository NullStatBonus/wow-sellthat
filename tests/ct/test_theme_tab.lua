-- The Theme tab of LibThatThat: its page, open windows, commands, copied profiles and a sale that runs.
local ct = ...
local H = require("helpers")
local V = require("theme_look")
local OWN, database, near, wait, look, windows, switch = V.OWN, V.database, V.near, V.wait, V.look, V.windows, V.switch

ct.test("theme tab: a slider change reaches the open windows, and Undo still works", { savedVariables = database() }, function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns = ctx.ns
    ns.Slash.Handle("")
    ns.Settings.Open("appearance")
    ctx.ok(ns.Theme.tab.SetLook({ opacity = .3, scale = .9 }, false))
    wait(ctx)
    windows(ctx, .3, .9, "tab")
    ns.Settings.SetValue("bgAlpha", 40)
    near(ctx, ns.Window.shared.surface.fill:GetAlpha(), .4, .005, "the report changes at once")
    wait(ctx)
    windows(ctx, .4, .9, "own code")
    ctx.ok(ns.Settings.Undo())
    wait(ctx)
    windows(ctx, .3, .9, "undo")
    ctx.eq(ctx.entry("failures"), "none", "no failure")
end)

ct.test("theme tab: Settings, the log and questions take the look, but stay readable below 20% text",
    { savedVariables = database() }, function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns = ctx.ns
    local function ink(frame)
        local list = {}
        local function walk(f)
            for _, r in ipairs({ f:GetRegions() }) do
                if r:GetObjectType() == "FontString" and r:GetText() == "Clear the recording?" then
                    list[#list + 1] = r:GetAlpha() -- the client keeps one alpha for the text and its color
                end
            end
            for _, c in ipairs({ f:GetChildren() }) do walk(c) end
        end
        walk(frame)
        return list[1]
    end
    ctx.slash("/st log clear")
    wait(ctx)
    local ask = ns.LogWindow.confirmation
    near(ctx, ink(ask.frame), .9, .005, "question text")
    near(ctx, ns.LogWindow.shared.surface.fill:GetAlpha(), .55, .005, "log fill")
    near(ctx, ns.LogWindow.frame:GetScale(), 1.1, .005, "log size")
    ctx.slash("/st set textalpha 0")
    wait(ctx)
    near(ctx, ink(ask.frame), 1, .005, "readable question")
    near(ctx, ns.LogWindow.shared.surface.fill:GetAlpha(), 1, .005, "readable log")
    ctx.slash("/st set textalpha 20")
    wait(ctx)
    near(ctx, ink(ask.frame), .2, .005, "the look is back")
    ctx.eq(ctx.entry("failures"), "none", "no failure")
end)

ct.test("theme tab: commands keep their names and units", { savedVariables = database() }, function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns = ctx.ns
    for key, old in pairs({ bgalpha = 55, textalpha = 90, iconalpha = 70 }) do
        ctx.same(ns.Slash.Run("get " .. key), { key .. " = " .. old }, "get")
        ctx.same(ns.Slash.Run("set " .. key .. " 33"), { key .. " = 33" }, "set")
        ctx.same(ns.Slash.Run("get " .. key), { key .. " = 33" }, "get after set")
        ctx.ok(ns.Slash.Run("set " .. key .. " 101")[1]:find("Wrong value. Use ", 1, true), "limit")
    end
    look(ctx, 33, 33, 33, 110, OWN, "commands")
    ctx.eq(SellThatDB.profiles.Default.bgAlpha, 55, "old value stays")
end)

ct.test("theme tab: a copied profile keeps the look and its color", { savedVariables = database() }, function(ctx)
    ctx.fire("PLAYER_LOGIN")
    look(ctx, 55, 90, 70, 110, OWN, "source")
    ctx.ok(ctx.ns.Core.SaveAsProfile("Copy"))
    look(ctx, 55, 90, 70, 110, OWN, "copy")
    ctx.ns.Settings.SetValue("bgAlpha", 10)
    ctx.ns.Settings.SetValue("surface", nil)
    switch(ctx, "Default")
    look(ctx, 55, 90, 70, 110, OWN, "the source did not change")
end)

ct.test("theme tab: the page shows LTT's settings above SellThat's own rows", { savedVariables = database() }, function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local S = ctx.ns.Settings
    S.Open("appearance")
    wait(ctx)
    for _, key in ipairs({ "themeColor" }) do
        ctx.ok(S.controls[key] and S.controls[key].frame:IsVisible(), key)
    end
    ctx.eq(S.controls.theme, nil, "no second theme choice")
    local seen = {}
    local function scan(f)
        for _, r in ipairs({ f:GetRegions() }) do if r.GetText and r:IsVisible() then seen[r:GetText() or ""] = true end end
        for _, c in ipairs({ f:GetChildren() }) do scan(c) end
    end
    scan(S.frame)
    do -- no large empty space above the first switch
        local own, texts = nil, {}
        local function find(f)
            for _, r in ipairs({ f:GetRegions() }) do
                local t = r.GetText and r:IsVisible() and r:GetText()
                if t == "Use its own theme" then own = r elseif t and t ~= "" then texts[#texts + 1] = r end
            end
            for _, c in ipairs({ f:GetChildren() }) do find(c) end
        end
        find(S.frame)
        local gap = math.huge
        for _, r in ipairs(texts) do
            local d = (r:GetBottom() or -1e9) - own:GetTop()
            if d >= 0 and r:GetLeft() < own:GetRight() and r:GetRight() > own:GetLeft() then gap = math.min(gap, d) end
        end
        ctx.ok(gap <= 40, "gap " .. gap)
    end
    for _, text in ipairs({ "Theme", "Use its own theme", "Only this addon", "All compatible addons", "Size", "Background color",
        "Background opacity", "Text opacity", "Icon opacity", "Default look" }) do ctx.ok(seen[text], text) end
    for _, text in ipairs({ "Scale", "Icon and chart opacity", "Preview", "Preview shows sample data." }) do ctx.ok(not seen[text], "one control only: " .. text) end
    S.shared.tabs.buttons[2]:Click()
    wait(ctx)
    for _, text in ipairs({ "Show sample", "Lock position", "Move", "Reset position" }) do ctx.ok(H.shows(S.frame, text), text) end
    ctx.eq(ctx.entry("failures"), "none", "no failure")
end)

ct.test("theme tab: a new look or theme does not stop a sale that runs", function(ctx)
    local w = H.world(ctx, { { quality = 0 }, { quality = 0 }, { quality = 0 }, { quality = 0 } })
    w.settings.autoSellGreys = true
    ctx.fire("MERCHANT_SHOW")
    for _ = 1, 100 do if #w.sold > 0 then break end; ctx.advance(.05) end
    ctx.ok(#w.sold > 0 and #w.sold < 4 and ctx.ns.Merchant.visit.job == "sell", "the sale runs")
    ctx.ok(ctx.ns.Theme.tab.SetLook({ opacity = .5 }, false))
    ctx.ok(ctx.ns.Theme.tab.Select("frostguard"))
    w.advance(8)
    ctx.eq(#w.sold, 4, "every stack sells")
end)
