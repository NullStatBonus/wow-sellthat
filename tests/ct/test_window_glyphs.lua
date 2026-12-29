-- Every window has the shared glyphs of LibThatThat in the same places, and an older copy still gives a gear and Close.
local ct = ...
local H = require("helpers")

local GEAR = "interface\\icons\\trade_engineering"
local TYPED = { ["×"] = true, ["<"] = true, [">"] = true, ["+"] = true, ["−"] = true, ["..."] = true, ["…"] = true }

-- Buttons with a typed symbol, the old gear picture or the old arrow.
local function old(frame, found)
    if frame:IsObjectType("Button") then
        for _, r in ipairs({ frame:GetRegions() }) do
            if r:IsVisible() then
                local text = r:GetObjectType() == "FontString" and r:GetText()
                local art = r:GetObjectType() == "Texture" and r:GetTexture()
                if text and (TYPED[text] or text:find("NextPage", 1, true)) then found[#found + 1] = text end
                if type(art) == "string" and art:lower() == GEAR then found[#found + 1] = art end
            end
        end
    end
    for _, c in ipairs({ frame:GetChildren() }) do if c:IsVisible() then old(c, found) end end
    return found
end

local function place(ctx, frame, button, glyph, x, label)
    ctx.ok(button and button:IsVisible(), label .. ": " .. glyph)
    ctx.eq(button.glyph and button.glyph.name, glyph, label .. ": picture of " .. glyph)
    ctx.eq(button:GetWidth() .. "x" .. button:GetHeight(), "24x24", label .. ": size of " .. glyph)
    ctx.ok(math.abs(frame:GetRight() - button:GetRight() - x) < .01, label .. ": x of " .. glyph)
    ctx.ok(math.abs(frame:GetTop() - button:GetTop() - 4) < .01, label .. ": y of " .. glyph)
end

ct.test("window glyphs: the report, log, copy, sample and Settings windows", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns = ctx.ns
    ctx.slash("/st")
    local report = ns.Window.shared
    place(ctx, report.frame, report.close, "close", 4, "report")
    place(ctx, report.frame, report.controls.buttons.settings, "settings", 32, "report")
    for _, page in ipairs({ "sell", "vendor", "buy", "fin", "today" }) do
        ns.View.report:SetPage(page)
        ctx.same(old(report.frame, {}), {}, "report " .. page)
    end
    local v = ns.View.report
    v:SetPage("sell")
    v.search = "x"
    v.searchControl.Refresh(true)
    ctx.same(old(report.frame, {}), {}, "clear search")
    report.Close()
    ctx.slash("/st log")
    place(ctx, ns.LogWindow.frame, ns.LogWindow.shared.close, "close", 4, "log")
    ctx.same(old(ns.LogWindow.frame, {}), {}, "log")
    local seen = {}
    for _, f in ipairs({ UIParent:GetChildren() }) do seen[f] = f:IsVisible() end
    ctx.ok(ns.LogWindow.Copy(false))
    local copies = 0
    for _, f in ipairs({ UIParent:GetChildren() }) do
        if f:IsVisible() and not seen[f] then copies = copies + 1; ctx.same(old(f, {}), {}, "copy") end
    end
    ctx.ok(copies > 0, "the copy window shows")
    ns.LogWindow.copy.Close()
    ns.LogWindow.shared.Close()
    ns.Settings.Open("home")
    place(ctx, ns.Settings.frame, ns.Settings.shared.close, "close", 4, "Settings")
    for _, page in ipairs({ "home", "vendors", "advanced", "appearance", "about" }) do
        ns.Settings.Open(page)
        ctx.same(old(ns.Settings.frame, {}), {}, "Settings " .. page)
    end
    ns.Preview.Toggle()
    place(ctx, ns.Preview.frame, ns.Preview.window.close, "close", 4, "sample")
    ctx.eq(ctx.entry("failures"), "none", "no failure")
end)

ct.test("window glyphs: the vendor window opens its settings from the title bar", function(ctx)
    H.world(ctx, { { quality = 0 } })
    ctx.fire("MERCHANT_SHOW")
    ctx.advance(1)
    local panel = ctx.ns.MerchantUI.panel
    place(ctx, panel.frame, panel.close, "close", 4, "vendor")
    place(ctx, panel.frame, panel.settings, "settings", 32, "vendor")
    ctx.same(old(panel.frame, {}), {}, "vendor")
    panel.settings:Click()
    ctx.ok(ctx.ns.Settings.IsShown() and ctx.ns.Settings.page == "vendors", "vendor settings")
    ctx.eq(ctx.entry("failures"), "none", "no failure")
end)

ct.test("window glyphs: an older LibThatThat still shows a gear and Close in every window", function(ctx)
    local lib = ctx.ns.Libraries.Get("LibThatThat-1.0")
    lib.NewTitleControls, lib.NewGlyph, lib.NewGlyphButton = nil, nil, nil
    for name, at in pairs({ NewWindow = 1, NewSettingsWindow = 1, NewCompanionWindow = 2, NewCloseButton = 2, NewCopyWindow = 2 }) do
        local create = lib[name]
        lib[name] = function(...)
            local o = select(at, ...)
            if type(o) == "table" and (o.closeStyle == "glyph" or o.controls) then return nil, "closeStyle" end
            return create(...)
        end
    end
    H.world(ctx, { { quality = 0 } })
    local ns = ctx.ns
    ctx.fire("MERCHANT_SHOW")
    ctx.advance(1)
    ctx.ok(ns.MerchantUI.panel.close:IsVisible() and ns.MerchantUI.panel.settings:IsVisible(), "vendor")
    ctx.fire("MERCHANT_CLOSED")
    ctx.slash("/st")
    local report, gear = ns.Window.shared, ns.Window.gear
    ctx.ok(report.close:IsVisible() and gear.frame:IsVisible(), "report")
    ns.View.report:SetPage("fin")
    ctx.ok(ns.View.report.summary.flow.buttons[1].title:GetText():find("NextPage", 1, true), "the old arrow")
    gear.buttons[1]:Click()
    ctx.ok(ns.Settings.IsShown() and ns.Settings.shared.close:IsVisible(), "Settings")
    ns.Settings.Close()
    ctx.slash("/st log")
    ctx.ok(ns.LogWindow.frame:IsVisible() and ns.LogWindow.Copy(false), "log and copy")
    ctx.eq(ctx.entry("failures"), "none", "no failure")
end)
