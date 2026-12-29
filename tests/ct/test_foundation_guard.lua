-- The foundation run pauses trading and exports, and restores them. These tests are outside the plan's scenario.
local ct = ...

ct.test("foundation pauses and restores automatic exports", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns, exported = ctx.ns, false
    ns.Core.ExportList = function() exported = true; return 1, 0 end
    ctx.run("start", { plan = "SellThat foundation plan" })
    ns.Core.AutoList("test")
    ctx.eq(exported, false, "no automatic shopping list")
    ctx.run("end")
    ns.Core.AutoList("normal")
    ctx.ok(exported, "exports resume after test")
end)

ct.test("foundation renders four settings pages without changing the profile", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns, settings = ctx.ns, {}
    ns.Theme.Get("bgAlpha") -- the first use moves the look once
    for k,v in pairs(ns.db.settings) do settings[k] = v end
    for _, page in ipairs({ "home", "advanced", "appearance", "about" }) do
        ctx.slash("/st settings " .. page)
        ctx.eq(ns.Settings.page, page, "CLI selected " .. page)
        ctx.ok(ns.Settings.IsShown() and ns.Settings.body:IsVisible(), "visible body")
        ctx.ok(ns.Settings.body:GetHeight() > 0 and ns.Settings.body:GetWidth() > 0, "usable body")
    end
    ns.Settings.Close()
    ctx.same(ns.db.settings, settings, "profile unchanged")
    ctx.eq(ctx.entry("failures"), "none", "no hook failures")
end)
