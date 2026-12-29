-- The shared theme of LibThatThat: only the standard look follows it, and an older library keeps the old controls.
local ct = ...
local V = require("theme_look")
local OWN, database, near, wait, look, windows = V.OWN, V.database, V.near, V.wait, V.look, V.windows

-- Another addon that uses the same library.
local function other(ctx, saved, profile)
    local lib = ctx.ns.Libraries.Get("LibThatThat-1.0")
    return assert(lib.NewThemes({ id = "OtherAddon", addon = "Other", saved = saved, look = function() return profile.look end,
        get = function() return profile.theme end, set = function(id) profile.theme = id; return true end }))
end

for _, order in ipairs({ "before", "after" }) do
    ct.test("theme tab: another addon that joins " .. order .. " SellThat changes only with the shared theme",
        { savedVariables = database() }, function(ctx)
        local saved, profile, theirs = {}, { look = {} }, nil
        if order == "before" then theirs = other(ctx, saved, profile) end
        ctx.fire("PLAYER_LOGIN")
        local ns = ctx.ns
        ns.Slash.Handle("")
        ns.Settings.Open("appearance")
        theirs = theirs or other(ctx, saved, profile)
        ns.Settings.SetValue("bgAlpha", 20)
        ctx.eq(theirs.Look().opacity, nil, "own change stays here")
        ctx.ok(theirs.Join(true))
        ctx.ok(theirs.SetLook({ opacity = .6, scale = 1.2 }))
        ctx.ok(theirs.SelectShared("wildgrove"))
        wait(ctx)
        ctx.eq(ns.Theme.Get("bgAlpha"), 20, "the shared look does not reach SellThat")
        ctx.eq(ns.Theme.Selected(), "frostguard", "the shared theme does not reach SellThat")
        ctx.ok(ns.Theme.tab.Join(true))
        wait(ctx)
        windows(ctx, .6, 1.2, "joined")
        ctx.eq(ns.Theme.Selected(), "wildgrove", "joined theme")
        ctx.same(ns.Slash.Run("set bgalpha 45"), { "bgalpha = 45" }, "command on the shared look")
        near(ctx, theirs.Look().opacity, .45, .001, "both changed")
        ctx.ok(ns.Theme.tab.Join(false))
        wait(ctx)
        windows(ctx, .2, 1.1, "own look is back")
        ctx.eq(ns.Theme.Selected(), "frostguard", "own theme is back")
        ctx.eq(ctx.entry("failures"), "none", "no failure")
    end)
end

ct.test("theme tab: SellThat is in the shared theme from login, before a window opens", function(ctx)
    for _, when in ipairs({ "login", "reload" }) do
        ctx.fire("PLAYER_LOGIN")
        local ns, lib = ctx.ns, ctx.ns.Libraries.Get("LibThatThat-1.0")
        ctx.ok(lib.sharedTheme.members.SellThat, when .. ": joined")
        ctx.eq(ns.Window.frame, nil, when .. ": no report yet")
        ctx.eq(ns.Settings.frame, nil, when .. ": no Settings yet")
        local theirs = other(ctx, {}, { look = {} })
        local opacity = when == "login" and .6 or .4
        ctx.ok(theirs.SetLook({ opacity = opacity }, true))
        near(ctx, SellThatDB.sharedTheme.opacity, opacity, .001, when .. ": SellThat keeps the change")
        wait(ctx)
        ctx.eq(ns.Theme.Get("bgAlpha"), opacity * 100, when .. ": the standard look follows")
        ctx.eq(ctx.entry("failures"), "none", "no failure")
        if when == "login" then ctx.reload() end
    end
end)

ct.test("theme tab: an older LibThatThat keeps the old controls and values", { savedVariables = database() }, function(ctx)
    local lib = ctx.ns.Libraries.Get("LibThatThat-1.0")
    local create = lib.NewThemes
    lib.NewThemes = function(o)
        return create({ get = o.get, set = o.set, applied = o.applied, strings = o.strings })
    end
    -- Minor 20 had no tab.
    local plain = lib.NewThemes
    lib.NewThemes = function(o)
        local v = plain(o)
        v.SettingsTab, v.Migrate, v.Look, v.SetLook = nil, nil, nil, nil
        return v
    end
    -- The login before this test used the new library. Undo that, and log in again with the older one.
    local ns = ctx.ns
    wait(ctx) -- its first draw is still to come
    ns.Theme.themes, ns.Theme.tab, ns.db.settings.look = nil, nil, nil
    ctx.fire("PLAYER_LOGIN")
    ctx.eq(ns.Theme.tab, nil, "no tab")
    look(ctx, 55, 90, 70, 110, OWN, "old values")
    ns.Slash.Handle("")
    ns.Settings.Open("appearance")
    wait(ctx)
    windows(ctx, .55, 1.1, "old values")
    ctx.ok(ns.Settings.controls.theme, "old theme choice")
    ns.Settings.SetValue("bgAlpha", 30)
    ctx.eq(ns.db.settings.bgAlpha, 30, "saved in the old place")
    ctx.eq(ns.db.settings.look, nil, "nothing new saved")
    ctx.eq(ctx.entry("failures"), "none", "no failure")
end)
