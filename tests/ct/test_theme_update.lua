-- The Theme tab of LibThatThat: old looks carry over once, a reset stays, and a new player gets the standard look.
local ct = ...
local V = require("theme_look")
local OWN, database, wait, look, windows, switch = V.OWN, V.database, V.wait, V.look, V.windows, V.switch

ct.test("theme tab: an old profile looks the same after the update, a reload and a profile switch",
    { savedVariables = database() }, function(ctx)
    for _, when in ipairs({ "update", "reload" }) do
        ctx.fire("PLAYER_LOGIN")
        local ns = ctx.ns
        ns.Slash.Handle("")
        ns.Settings.Open("appearance")
        wait(ctx)
        look(ctx, 55, 90, 70, 110, OWN, when)
        windows(ctx, .55, 1.1, when)
        ctx.eq(ns.Theme.Selected(), "frostguard", when .. " theme")
        switch(ctx, "Plain")
        look(ctx, 80, 100, 100, 100, nil, when .. " plain")
        windows(ctx, .8, 1, when .. " plain")
        ctx.eq(ns.Theme.Selected(), "classic", when .. " plain theme")
        switch(ctx, "Huge")
        look(ctx, 80, 0, 100, 250, nil, when .. " limited")
        switch(ctx, "Default")
        look(ctx, 55, 90, 70, 110, OWN, when .. " back")
        local s = SellThatDB.profiles.Default
        ctx.same({ s.theme, s.bgAlpha, s.textAlpha, s.iconAlpha, s.reportScale, s.surface.b }, { "frostguard", 55, 90, 70, 110, .3 }, "old values stay")
        ctx.eq(s.look.shared, nil, "sharing is off")
        ctx.eq(ctx.entry("failures"), "none", "no failure")
        if when == "update" then ctx.reload() end
    end
end)

ct.test("theme tab: a reset stays after a reload and does not bring the old look back", { savedVariables = database() }, function(ctx)
    ctx.fire("PLAYER_LOGIN")
    ctx.ns.Settings.Open("appearance")
    -- What "Default look" does.
    ctx.ok(ctx.ns.Theme.tab.SetLook({ scale = false, color = false, opacity = false, textOpacity = false, iconOpacity = false }, false))
    wait(ctx)
    look(ctx, 100, 100, 100, 100, nil, "reset")
    ctx.reload()
    ctx.fire("PLAYER_LOGIN")
    look(ctx, 100, 100, 100, 100, nil, "after a reload")
    ctx.ok(ctx.ns.Core.ResetProfile())
    ctx.ns.Settings.ProfileChanged()
    look(ctx, 100, 100, 100, 100, nil, "a reset profile")
    ctx.eq(ctx.ns.Theme.Selected(), "classic", "a reset profile has the default theme")
end)

ct.test("theme tab: a new player and a new profile start with the standard look", function(ctx)
    for _, when in ipairs({ "new player", "reload" }) do
        ctx.fire("PLAYER_LOGIN")
        look(ctx, 100, 100, 100, 100, nil, when)
        ctx.eq(ctx.ns.Theme.Selected(), "classic", when .. " theme")
        ctx.ns.Slash.Handle("")
        ctx.ns.Settings.Open("appearance")
        wait(ctx)
        windows(ctx, 1, 1, when)
        if when == "new player" then ctx.reload() end
    end
end)
