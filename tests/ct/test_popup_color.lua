-- Menus and confirmations use the window color, the theme's or the player's, and building the report in combat
-- calls no protected function.
-- ct.test
local ct = ...
local H = require("helpers")

-- A solid texture has no color getter, so record what each frame's textures paint.
local function record()
    local last, create = {}, CreateFrame
    CreateFrame = function(...)
        local f = create(...)
        local texture = f.CreateTexture
        f.CreateTexture = function(self, ...)
            local t = texture(self, ...)
            local set = t.SetColorTexture
            t.SetColorTexture = function(region, r, g, b, a)
                last[self] = last[self] or { r, g, b } -- the first solid texture of a popup is its fill
                return set(region, r, g, b, a)
            end
            return t
        end
        return f
    end
    return last, function() CreateFrame = create end
end

local function color(ctx, last, view, want, label)
    ctx.ok(view and view.frame, label .. " exists")
    ctx.same(last[view.frame], want, label)
end

for _, case in ipairs({ { "the theme color", { .055, .059, .067 } }, { "the player's color", { 0.2, 0.1, 0.3 } } }) do
    local name, rgb = case[1], case[2]
    ct.test("popup color: report menus, log and merchant popups use " .. name, function(ctx)
        local last, restore = record()
        ctx.fire("PLAYER_LOGIN")
        local ns = ctx.ns
        if name ~= "the theme color" then ns.Settings.SetValue("surface", { r = rgb[1], g = rgb[2], b = rgb[3] }) end
        ns.db.log = { "[core] login" }
        H.world(ctx, { { quality = 0 } })
        ns.Slash.Handle("")
        local menu = ns.Widgets.Dropdown(ns.View.report.frame, 120, function() return { { 1, "One" } } end, function() return 1 end, function() end)
        color(ctx, last, ns.Widgets.Control(menu).menu, rgb, "filter menu")
        ns.LogWindow.Open()
        ns.Slash.Run("log clear")
        color(ctx, last, ns.LogWindow.confirmation, rgb, "clear confirmation")
        ctx.fire("MERCHANT_SHOW")
        for _ = 1, 20 do ctx.advance(0.1) end
        color(ctx, last, ns.MerchantUI.confirmation, rgb, "sale confirmation")
        restore()
    end)
end

ct.test("popup color: Settings menus and confirmations use the player's color like the Settings window", function(ctx)
    local last, restore = record()
    ctx.fire("PLAYER_LOGIN")
    local S, lib = ctx.ns.Settings, ctx.ns.Libraries.Get("LibThatThat-1.0")
    ctx.ns.Settings.SetValue("surface", { r = 0.2, g = 0.1, b = 0.3 })
    S.Open("home")
    color(ctx, last, lib.NewConfirmation(S.frame), { .2, .1, .3 }, "settings confirmation")
    color(ctx, last, lib.NewActionMenu(S.frame), { .2, .1, .3 }, "settings menu")
    restore()
end)

ct.test("popup color: opening the report for the first time in combat calls no protected function", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local blocked, create = 0, CreateFrame
    InCombatLockdown = function() return true end
    CreateFrame = function(...)
        local f = create(...)
        f.SetPropagateKeyboardInput = function() blocked = blocked + 1 end
        return f
    end
    ctx.ns.Slash.Handle("")
    ctx.ok(ctx.ns.Window.frame:IsShown(), "the report opens")
    ctx.eq(blocked, 0, "protected calls in combat")
    CreateFrame = create
    InCombatLockdown = function() return false end
end)
