-- Old profiles and look checks shared by the test_theme_* files that need LibThatThat's Theme tab.
local V = {}
local OWN = { r = .2, g = .1, b = .3 }
local function database()
    return { SellThatDB = { v = 1, themeColorMigrated = true, profileKeys = { ["Tester-Realm"] = "Default" }, profiles = {
        Default = { minProfit = 1, theme = "frostguard", surface = { r = .2, g = .1, b = .3 },
            bgAlpha = 55, textAlpha = 90, iconAlpha = 70, reportScale = 110 },
        Plain = { minProfit = 2, theme = "classic" },
        Huge = { minProfit = 3, reportScale = 300, textAlpha = 0 },
    } } }
end

local function near(ctx, got, want, by, label)
    ctx.ok(math.abs(got - want) <= by, ("%s: %s, not %s"):format(label, got, want))
end

local function wait(ctx) for _ = 1, 12 do ctx.advance(.1) end end

local function look(ctx, bg, text, icon, scale, own, label)
    local T = ctx.ns.Theme
    ctx.eq(T.Get("bgAlpha"), bg, label .. " background")
    ctx.eq(T.Get("textAlpha"), text, label .. " text")
    ctx.eq(T.Get("iconAlpha"), icon, label .. " icon")
    ctx.eq(T.Get("reportScale"), scale, label .. " size")
    ctx.same(T.Get("surface"), own, label .. " color")
end

local function windows(ctx, bg, scale, label)
    local ns = ctx.ns
    near(ctx, ns.Window.shared.surface.fill:GetAlpha(), bg, .005, label .. " report fill")
    near(ctx, ns.Window.frame:GetScale(), scale, .005, label .. " report size")
    -- LTT keeps a large Settings window on the screen. Text below 20% would hide Settings, so it then keeps its own look.
    local settings = ns.Settings.frame
    local whole = ns.Theme.tab and ns.Theme.Get("textAlpha") >= 20
    local most = math.max(1, math.min((UIParent:GetWidth() - 16) / settings:GetWidth(), (UIParent:GetHeight() - 16) / settings:GetHeight()))
    near(ctx, settings:GetScale(), whole and math.min(scale, most) or 1, .005, label .. " Settings size")
    near(ctx, ns.Settings.shared.surface.fill:GetAlpha(), whole and bg or 1, .005, label .. " Settings fill")
end

local function switch(ctx, name)
    ctx.ok(ctx.ns.Core.SwitchProfile(name), name)
    ctx.ns.Settings.ProfileChanged()
    wait(ctx)
end

-- The body of a test whose saved variables an older version left: Classic at 80% stays, also after a reload, and a
-- reset gives the standard look.
function V.keepsClassic(ctx)
    for _, when in ipairs({ "update", "reload" }) do
        ctx.fire("PLAYER_LOGIN")
        for _, profile in ipairs({ "Default", "Other", "Default" }) do
            if ctx.ns.Core.ActiveProfile() ~= profile then switch(ctx, profile) end
            look(ctx, 80, 100, 100, 100, nil, when .. " " .. profile)
            ctx.eq(ctx.ns.Theme.Selected(), "classic", when .. " " .. profile .. " theme")
        end
        ctx.eq(ctx.entry("failures"), "none", "no failure")
        if when == "update" then ctx.reload() end
    end
    ctx.ok(ctx.ns.Core.ResetProfile())
    ctx.ns.Settings.ProfileChanged()
    ctx.reload()
    ctx.fire("PLAYER_LOGIN")
    look(ctx, 100, 100, 100, 100, nil, "reset")
    ctx.eq(ctx.ns.Theme.Selected(), "classic", "reset theme")
end

V.OWN, V.database, V.near, V.wait, V.look, V.windows, V.switch = OWN, database, near, wait, look, windows, switch
return V
