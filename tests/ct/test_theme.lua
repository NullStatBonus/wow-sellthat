-- LibThatThat themes: the default look, a change with open windows, the player's own window color and old profiles.
local ct = ...
local H = require("helpers")

local FROST = { 0x2e / 255, 0x34 / 255, 0x40 / 255 }
local CLASSIC = { .055, .059, .067 }

-- A solid texture has no color getter, so remember what each one paints.
local function record()
    local painted, create = setmetatable({}, { __mode = "k" }), CreateFrame
    CreateFrame = function(...)
        local f = create(...)
        local texture = f.CreateTexture
        f.CreateTexture = function(self, ...)
            local t = texture(self, ...)
            local set = t.SetColorTexture
            t.SetColorTexture = function(region, r, g, b, a)
                painted[region] = { r, g, b }
                return set(region, r, g, b, a)
            end
            return t
        end
        return f
    end
    return painted, function() CreateFrame = create end
end

local function near(ctx, got, want, label)
    ctx.ok(got, label .. " painted")
    for i = 1, 3 do ctx.ok(math.abs(got[i] - want[i]) < .003, ("%s %d: %s, not %s"):format(label, i, got[i], want[i])) end
end

local function wait(ctx) for _ = 1, 12 do ctx.advance(0.1) end end

ct.test("theme: every window of a new player starts with the Classic colors", function(ctx)
    local painted, restore = record()
    ctx.fire("PLAYER_LOGIN")
    local ns = ctx.ns
    ctx.eq(ns.db.settings.theme, "classic", "default theme")
    ctx.eq(ns.db.settings.surface, nil, "no color of the player")
    ns.Slash.Handle("")
    ns.Settings.Open("appearance")
    ns.LogWindow.Open()
    near(ctx, painted[ns.Window.shared.surface.fill], CLASSIC, "report window")
    near(ctx, painted[ns.View.report.surface.fill], CLASSIC, "report")
    near(ctx, painted[ns.Settings.shared.surface.fill], CLASSIC, "settings")
    near(ctx, painted[ns.LogWindow.shared.surface.fill], CLASSIC, "log")
    ctx.eq(ctx.entry("failures"), "none", "no failure")
    restore()
end)

ct.test("theme: a choice recolors open windows and text at once, and undo and reload keep it right", function(ctx)
    local painted, restore = record()
    ctx.fire("PLAYER_LOGIN")
    local ns = ctx.ns
    H.world(ctx, { { quality = 0 } })
    ns.Slash.Handle("")
    ctx.fire("MERCHANT_SHOW")
    wait(ctx)
    ns.Settings.Open("appearance")
    local S, C = ns.Settings, ns.Theme.COLORS
    local plain = ns.Widgets.Text(ns.Window.frame, "GameFontHighlight")
    local own = { plain:GetTextColor() }
    ns.Theme.tab.Select("frostguard")
    wait(ctx)
    ctx.eq(ns.db.settings.theme, "frostguard", "saved")
    for name, view in pairs({ report = ns.Window.shared, settings = S.shared }) do near(ctx, painted[view.surface.fill], FROST, name) end
    near(ctx, painted[ns.View.report.surface.fill], FROST, "report body")
    near(ctx, { plain:GetTextColor() }, { C.text.r, C.text.g, C.text.b }, "text")
    ctx.ok(math.abs(C.text.r - 0xec / 255) < .003, "theme text color")
    ctx.eq(ctx.entry("failures"), "none", "no failure")
    S.Undo()
    wait(ctx)
    ctx.eq(ns.db.settings.theme, "classic", "undo")
    near(ctx, painted[ns.Window.shared.surface.fill], CLASSIC, "report after undo")
    near(ctx, { plain:GetTextColor() }, own, "text after undo")
    S.SetValue("theme", "tidecaller")
    restore()
    ctx.reload()
    ctx.fire("PLAYER_LOGIN")
    ctx.eq(ctx.ns.db.settings.theme, "tidecaller", "kept after a reload")
    ctx.eq(ctx.ns.Theme.Selected(), "tidecaller", "used after a reload")
end)

ct.test("theme: the player's own window color wins, and one click returns to the theme", function(ctx)
    local painted, restore = record()
    ctx.fire("PLAYER_LOGIN")
    local ns = ctx.ns
    local S = ns.Settings
    ns.Slash.Handle("")
    S.Open("appearance")
    ns.LogWindow.Open()
    ctx.eq(S.controls.themeColor, nil, "nothing to undo without a color")
    S.SetValue("surface", { r = .2, g = .1, b = .3 })
    S.SetValue("theme", "frostguard")
    ctx.advance(.06)
    near(ctx, painted[ns.View.report.surface.fill], { .2, .1, .3 }, "no flash of the theme color in the report body")
    wait(ctx)
    near(ctx, painted[ns.Window.shared.surface.fill], { .2, .1, .3 }, "own color")
    near(ctx, painted[ns.LogWindow.shared.surface.fill], { .2, .1, .3 }, "own color of the open log")
    near(ctx, painted[S.shared.surface.fill], { .2, .1, .3 }, "own color in Settings")
    S.controls.themeColor.buttons[1]:Click()
    wait(ctx)
    ctx.eq(ns.Theme.Get("surface"), nil, "color cleared")
    near(ctx, painted[ns.Window.shared.surface.fill], FROST, "theme color")
    restore()
end)

ct.test("theme: Black paints every window black and keeps the Classic text", function(ctx)
    local painted, restore = record()
    ctx.fire("PLAYER_LOGIN")
    local ns = ctx.ns
    local text = ns.Theme.COLORS.text.r
    ns.Settings.SetValue("theme", "black")
    ns.Slash.Handle("")
    ns.Settings.Open("appearance")
    wait(ctx)
    for name, fill in pairs({ window = ns.Window.shared.surface.fill, body = ns.View.report.surface.fill, settings = ns.Settings.shared.surface.fill }) do
        near(ctx, painted[fill], { 0, 0, 0 }, name)
    end
    ctx.eq(ns.Theme.COLORS.text.r, text, "text")
    restore()
end)

ct.test("theme: another profile brings its theme to open windows", function(ctx)
    local painted, restore = record()
    ctx.fire("PLAYER_LOGIN")
    local ns = ctx.ns
    ctx.ok(ns.Core.SaveAsProfile("Frost"))
    ns.db.settings.theme = "frostguard"
    ctx.ok(ns.Core.SwitchProfile("Default"))
    ns.Settings.ProfileChanged()
    ns.Slash.Handle("")
    ns.Settings.Open("appearance")
    wait(ctx)
    near(ctx, painted[ns.Window.shared.surface.fill], CLASSIC, "first profile")
    ctx.ok(ns.Core.SwitchProfile("Frost"))
    ns.Settings.ProfileChanged()
    wait(ctx)
    near(ctx, painted[ns.Window.shared.surface.fill], FROST, "report")
    near(ctx, painted[ns.Settings.shared.surface.fill], FROST, "settings")
    restore()
end)

ct.test("theme: a window hidden during the change keeps the player's color when it opens", function(ctx)
    local painted, restore = record()
    ctx.fire("PLAYER_LOGIN")
    local ns = ctx.ns
    ns.Slash.Handle("")
    ns.LogWindow.Open()
    ns.Settings.SetValue("surface", { r = .2, g = .1, b = .3 })
    ns.Window.Show(false)
    ns.LogWindow.frame:Hide()
    ns.Settings.SetValue("theme", "frostguard")
    wait(ctx)
    ns.Window.Show(true)
    ns.LogWindow.Open()
    wait(ctx)
    near(ctx, painted[ns.Window.shared.surface.fill], { .2, .1, .3 }, "report")
    near(ctx, painted[ns.View.report.surface.fill], { .2, .1, .3 }, "report body")
    near(ctx, painted[ns.LogWindow.shared.surface.fill], { .2, .1, .3 }, "log")
    restore()
end)

ct.test("theme: profit and loss stay readable and different in every theme", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns = ctx.ns
    local C = ns.Theme.COLORS
    local function light(c)
        local function linear(v) return v <= .03928 and v / 12.92 or ((v + .055) / 1.055) ^ 2.4 end
        return .2126 * linear(c.r) + .7152 * linear(c.g) + .0722 * linear(c.b)
    end
    ctx.eq(#ns.Theme.Choices(), 7, "Classic, five themes and Black")
    ctx.eq(ns.Theme.Choices()[1].title, "Classic", "first name")
    ctx.eq(ns.Theme.Choices()[7].title, "Black", "last name")
    for _, choice in ipairs(ns.Theme.Choices()) do
        ns.Settings.SetValue("theme", choice.id)
        for _, name in ipairs({ "text", "muted", "heading", "success", "error", "warning", "info" }) do
            ctx.ok((light(C[name]) + .05) / (light(C.row) + .05) >= 4.49, choice.id .. " " .. name .. " is readable")
        end
        ctx.ok(C.success.g > C.success.r and C.error.r > C.error.g, choice.id .. " gain is green, loss is red")
    end
end)

-- The large fills that show behind the vendor window.
local function vendor(ctx, painted, want, label)
    local U, seen = ctx.ns.MerchantUI, 0
    for region, c in pairs(painted) do
        local owner = region:GetParent()
        local behind = owner == U.frame or U.surface and region == U.surface.fill
        if behind and region:GetWidth() > 300 and region:GetHeight() > 300 and region:IsShown() and region:GetAlpha() > 0 then
            seen = seen + 1
            near(ctx, c, want, label)
        end
    end
    ctx.eq(seen, 1, label .. ": one fill")
end

ct.test("theme: the vendor window follows the theme and the player's color", function(ctx)
    local painted, restore = record()
    ctx.fire("PLAYER_LOGIN")
    local ns = ctx.ns
    H.world(ctx, { { quality = 0 } })
    ctx.fire("MERCHANT_SHOW")
    wait(ctx)
    ctx.ok(ns.MerchantUI.frame and ns.MerchantUI.frame:IsVisible(), "vendor window open")
    vendor(ctx, painted, CLASSIC, "default")
    ns.Settings.SetValue("theme", "frostguard")
    wait(ctx)
    vendor(ctx, painted, FROST, "theme")
    ns.Settings.SetValue("surface", { r = .2, g = .1, b = .3 })
    wait(ctx)
    vendor(ctx, painted, { .2, .1, .3 }, "own color")
    ns.Settings.SetValue("bgAlpha", 0)
    wait(ctx)
    ctx.eq(ns.MerchantUI.surface.fill:IsShown(), false, "no fill at zero opacity")
    ctx.eq(ctx.entry("failures"), "none", "no failure")
    restore()
end)

local function old(surface)
    return { SellThatDB = { v = 1, reminderIntervalMigrated = true, profileKeys = {},
        profiles = { Default = { minProfit = 1, surface = surface }, Other = { minProfit = 2, surface = { r = 0, g = 0, b = 0 } } } } }
end

ct.test("theme: an old profile with the black default follows the theme", { savedVariables = old({ r = 0, g = 0, b = 0 }) }, function(ctx)
    ctx.fire("PLAYER_LOGIN")
    ctx.eq(ctx.ns.db.settings.surface, nil, "active profile")
    ctx.eq(SellThatDB.profiles.Other.surface, nil, "other profile")
    ctx.ns.Settings.SetValue("surface", { r = 0, g = 0, b = 0 })
    ctx.reload()
    ctx.fire("PLAYER_LOGIN")
    ctx.same(ctx.ns.Theme.Get("surface"), { r = 0, g = 0, b = 0 }, "black that the player picks later stays")
end)

ct.test("theme: an old profile keeps the player's own color, and an unknown theme shows the default", { savedVariables = old({ r = .1, g = .2, b = .3 }) }, function(ctx)
    ctx.fire("PLAYER_LOGIN")
    ctx.same(ctx.ns.db.settings.surface, { r = .1, g = .2, b = .3 }, "own color")
    ctx.ns.db.settings.theme = "gone"
    ctx.ns.Slash.Handle("")
    ctx.ns.Settings.Open("appearance")
    ctx.eq(ctx.ns.Theme.Selected(), "classic", "shown")
    ctx.eq(ctx.ns.db.settings.theme, "gone", "kept")
    ctx.eq(ctx.entry("failures"), "none", "no failure")
end)
