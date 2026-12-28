-- The size of the report window: from 25% to 250%, and a large window stays on the screen.
local ct = ...

local function wait(ctx) for _ = 1, 12 do ctx.advance(.1) end end

ct.test("window size: 250% keeps the title bar controls on the screen, and 100% brings the old frame back", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    ctx.slash("/st")
    local ns = ctx.ns
    local f, shared, s = ns.Window.frame, ns.Window.shared, ns.Core.Settings()
    local w, h = f:GetWidth(), f:GetHeight()
    s.windowX, s.windowY = 300, 200
    ns.Window.Position()
    local function inside(label)
        local by = f:GetEffectiveScale() / UIParent:GetEffectiveScale()
        for name, b in pairs({ close = shared.close, gear = shared.controls.buttons.settings, window = f }) do
            ctx.ok(b:GetLeft() * by >= 0 and b:GetRight() * by <= UIParent:GetWidth(), label .. ": x of " .. name)
            ctx.ok(b:GetBottom() * by >= 0 and b:GetTop() * by <= UIParent:GetHeight(), label .. ": y of " .. name)
        end
    end
    for _, size in ipairs({ 200, 250 }) do
        ns.Settings.SetValue("reportScale", size)
        wait(ctx)
        ctx.eq(ns.Theme.Get("reportScale"), size, "saved")
        ctx.ok(f:GetScale() > 1.2, size .. "%: the content grows")
        inside(size .. "%")
    end
    ns.Settings.SetValue("reportScale", 25)
    wait(ctx)
    ctx.eq(f:GetScale(), .25, "the smallest size")
    ns.Settings.SetValue("reportScale", 100)
    wait(ctx)
    ctx.ok(math.abs(f:GetWidth() - w) < 1 and math.abs(f:GetHeight() - h) < 1, "the old frame is back")
    ctx.same({ s.windowX, s.windowY }, { 300, 200 }, "the saved place stays")
    ctx.eq(ctx.entry("failures"), "none", "no failure")
end)
