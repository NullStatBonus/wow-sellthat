-- Held guidance: why a stack is held, what to do next, a price history the
-- settings can satisfy, a missing price source and a true /st status. ct.test
local ct = ...
local H = require("helpers")
local here = debug.getinfo(1, "S").source:match("^@(.*)/[^/]+$")

local function advance(ctx)
    for _ = 1, 20 do ctx.advance(0.1) end
end

local function bags(ctx, loaded)
    local ns = ctx.ns
    local A = ns.Adapter
    local host = CreateFrame("Frame", "MerchantFrame", UIParent)
    host:SetSize(330, 454); host:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 15, -85); host:Show()
    local slots = { 60001, 60002, 60003, 60004, 60005 }
    A.Money = function() return 1000 end
    A.CharKey = function() return "Buyer" end
    A.IsAddOnLoaded = function(name) return name == "KeepThat" and loaded or name == "Auctionator" end
    KeepThat_ShouldKeep = function() return false end
    A.ItemClass = function() return 0, 0, "" end -- consumables: never Junk
    A.ItemInfo = function(id) return "Item " .. id, 100 end
    A.EnsureMacro = A.EnsureMacro
    if C_TooltipInfo then C_TooltipInfo.GetBagItem = function() return { lines = { { leftText = "Item" } } } end end
    C_Item.GetItemSpell = function() return nil end
    C_Item.IsItemDataCachedByID = function() return true end
    C_Container.GetContainerNumSlots = function(b) return b == 0 and 5 or 0 end
    C_Container.GetContainerItemID = function(_, slot) return slots[slot] end
    C_Container.GetContainerItemInfo = function(_, slot)
        local id = slots[slot]
        if id then return { itemID = id, stackCount = 1, isLocked = false, isBound = false, quality = 1 } end
    end
end

-- 60001 costed below the vendor (Profitable), 60002 no recorded cost, 60003 bought above the vendor price,
-- 60004 an earlier higher auction price, 60005 too few price days.
local function world(ctx, opts)
    opts = opts or {}
    ctx.fire("PLAYER_LOGIN")
    local ns = ctx.ns
    bags(ctx, opts.keepThat)
    local prices = { [60001] = 80, [60002] = 80, [60003] = 80, [60004] = 80, [60005] = 80 }
    if not opts.noSource then
        H.market(ctx, prices)
        H.history(ctx, { 60001, 60002, 60003, 60004 }, 80, 10)
        local today = ns.Core.Today()
        ns.db.prices[60004] = { today - 5, 3000, today - 3, 3000, today - 1, 80 }
    end
    ns.Flips.AddLot(ns.db.lots, { itemID = 60001, owner = "Buyer", qty = 1, unit = 50, route = "vendor", time = ns.Core.Now() })
    ns.Flips.AddLot(ns.db.lots, { itemID = 60003, owner = "Buyer", qty = 1, unit = 100, route = "vendor", time = ns.Core.Now() })
    if opts.before then opts.before(ns) end
    ctx.fire("MERCHANT_SHOW")
    advance(ctx)
    return ns.Merchant, ns.MerchantUI, ns
end

local function row(u, id)
    for _, r in ipairs(u.rows) do
        if r:IsShown() and r.data and r.data.itemID == id then return r end
    end
end

local function open(u, id)
    for i, r in ipairs(u.rows) do
        if r:IsShown() and r.data and r.data.itemID == id then u.list.shared.buttons[i]:Click(); return true end
    end
end

ct.test("held rows name the reason and one next step", function(ctx)
    local m, u = world(ctx)
    m.Select("held")
    ctx.eq(row(u, 60002).reason:GetText(), "No recorded cost")
    ctx.eq(row(u, 60003).reason:GetText(), "No gain on cost")
    ctx.eq(row(u, 60005).reason:GetText(), "Price days: 1 of 3")
    local want = {
        [60002] = "If you looted it, click Sell.",
        [60003] = "Vendor pays no more than you paid. Post it instead.",
        [60005] = "Scan on more days, or click Sell.",
        [60004] = "Auctions paid more before. Post it, or click Sell.",
    }
    for id, step in pairs(want) do
        ctx.ok(open(u, id), "row " .. id)
        ctx.eq(u.status:GetText(), step)
        ctx.ok(open(u, id), "close " .. id)
    end
end)

ct.test("held peak row shows the auction high and its age, newest on a tie", function(ctx)
    local m, u, ns = world(ctx)
    m.Select("held")
    local r = row(u, 60004)
    ctx.eq(r.data.peakAge, 3, "two days tie at the high")
    ctx.eq(r.reason:GetText(), "AH high " .. ns.Format.Coins(r.data.high, "compact") .. " · 3 days old")
end)

ct.test("held keep steps follow how the item was kept", function(ctx)
    local m, u, ns = world(ctx, { keepThat = true, before = function(ns)
        ns.Core.Ignore(60002, "Item 60002")
        KeepThat_ShouldKeep = function(id) return id == 60003 end
    end })
    m.Select("held")
    ctx.ok(open(u, 60002))
    ctx.eq(u.status:GetText(), "Restore it in Settings, Ignored items.")
    ctx.ok(open(u, 60002))
    ctx.ok(open(u, 60003))
    ctx.eq(u.status:GetText(), "KeepThat protects this item. Review its mark in KeepThat.")
    ctx.ok(open(u, 60003))
    ctx.ok(open(u, 60005))
    ns.Widgets.Control(u.keep).buttons[1]:Click()
    advance(ctx)
    ctx.ok(open(u, 60005))
    ctx.eq(u.status:GetText(), "Select Undo keep to release it.")
    KeepThat_ShouldKeep = nil
    m.Refresh(); advance(ctx)
    ctx.ok(open(u, 60001))
    ctx.eq(u.status:GetText(), "Update KeepThat, then /reload.")
end)

ct.test("held says quest items never sell, and an empty Profitable tab points to it", function(ctx)
    local m, u = world(ctx, { before = function(ns) ns.db.lots = {} end })
    m.Select("held")
    local found
    for _, region in ipairs({ u.bagNote:GetRegions() }) do
        if region.GetText and region:GetText() == "Locks apply only to SellThat. Quest items are not listed and never sell." then found = true end
    end
    ctx.ok(found, "quest items line")
    m.Select("profit")
    ctx.eq(u.empty:GetText(), "No verified profit yet. Open Held to see why.")
    ctx.ns.db.settings.merchantHeld = false
    m.SettingsChanged(); advance(ctx)
    m.Select("profit")
    ctx.eq(u.empty:GetText(), "No stacks in this group.")
end)

ct.test("held guidance fits the merchant window in every language", function(ctx)
    local m, u, ns = world(ctx)
    m.Select("held")
    local over = {}
    local function fits(fs, text, width, label)
        local probe = fs:GetParent():CreateFontString(nil, "OVERLAY")
        probe:SetFontObject(fs:GetFontObject())
        -- The fake measures bytes, not characters, and counts coin texture codes as letters. So measure ASCII
        -- and add the rest per character: 12px an icon, about 10px a CJK glyph, 1.15 letters a Cyrillic one.
        local plain, icons = text:gsub("|T.-|t", "")
        probe:SetText("aaaaaaaaaa")
        local letter, extra = probe:GetStringWidth() / 10, 12 * icons
        local ascii = plain:gsub("[\194-\244][\128-\191]*", function(c)
            local b = c:byte()
            if b >= 224 and b ~= 226 then extra = extra + 10
            elseif b == 208 or b == 209 then extra = extra + 1.15 * letter
            else extra = extra + letter end
            return ""
        end)
        probe:SetText(ascii)
        local w = probe:GetStringWidth() + extra
        probe:Hide()
        if w > width then over[#over+1] = ("%s: %d > %d: %s"):format(label, math.ceil(w), width, plain) end
    end
    local reason = row(u, 60002).reason
    local note
    for _, region in ipairs({ u.bagNote:GetRegions() }) do
        if region.GetText then note = note or region end
    end
    local saved = GetLocale
    for _, loc in ipairs({ "enUS", "deDE", "frFR", "esES", "ruRU", "zhCN" }) do
        local pack = { L = {} }
        GetLocale = function() return loc end
        assert(loadfile(here .. "/../../SellThat/Locales/" .. loc .. ".lua"))("SellThat", pack)
        local L = pack.L
        local function tr(key) return (assert(L[key], loc .. " " .. key)) end
        for _, step in pairs(u.steps) do
            local key
            for k, v in pairs(ns.L) do if v == step then key = k; break end end
            fits(u.status, tr(key), 508, loc .. " step")
        end
        fits(u.status, tr("SellThat cannot find Auctionator. Enable Auctionator to scan prices and trade."), 508, loc .. " source")
        fits(u.empty, tr("No verified profit yet. Open Held to see why."), 476, loc .. " empty")
        fits(note, tr("Locks apply only to SellThat. Quest items are not listed and never sell."), 508, loc .. " note")
        local high = ns.Format.Coins(34000, "compact")
        fits(reason, tr("AH high %s · %s"):format(high, tr("%d days old"):format(13)), 198, loc .. " peak")
        fits(reason, tr("Price days: %d of %d"):format(2, 30), 198, loc .. " days")
        fits(reason, tr("No recorded cost"), 198, loc .. " cost")
        fits(reason, tr("No gain on cost"), 198, loc .. " gain")
        fits(u.history, tr("%s · Price days: %d of %d · High %s (%s) · Vendor line in gold"):format(
            tr("today"), 9, 14, high, tr("%d days old"):format(13)), 508, loc .. " history")
    end
    GetLocale = saved
    ctx.eq(table.concat(over, "\n"), "")
end)

ct.test("price days cannot exceed vendor history, in either direction", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns = ctx.ns
    local D, s = ns.Defaults, ns.db.settings
    s.windowDays, s.merchantDays, s.minPoints = 30, 5, 3
    local ok, why = D.Set(ns.db, "minPoints", "6")
    ctx.eq(ok, false)
    ctx.eq(why, "Price days needed (6) cannot exceed Vendor history (5 days).")
    s.minPoints = 5
    ok, why = D.Set(ns.db, "merchantDays", "4")
    ctx.eq(ok, false)
    ctx.eq(why, "Price days needed (5) cannot exceed Vendor history (4 days).")
    ctx.eq(ns.db.settings.merchantDays, 5)
    ctx.eq(D.Set(ns.db, "minPoints", "4"), true)
    -- Old, copied and switched profiles raise the history and keep the minimum.
    local old = D.FillSettings({ minPoints = 20, merchantDays = 3, windowDays = 30 })
    ctx.eq(old.merchantDays, 20); ctx.eq(old.minPoints, 20)
    ctx.eq(D.FillSettings({ minPoints = 1, merchantDays = 3 }).merchantDays, 3)
end)

ct.test("presets, reset and undo keep a possible price history", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns = ctx.ns
    local S, s = ns.Settings, ns.db.settings
    S.Open("home")
    s.windowDays, s.merchantDays, s.minPoints = 30, 3, 3
    ctx.ok(S.SelectPreset("strict"))
    ctx.ok(S.confirmation.frame:IsShown(), "asks before it extends Vendor history")
    ctx.eq(s.merchantDays, 3)
    S.confirmation.confirm:Click()
    ctx.eq(s.merchantDays, 7); ctx.eq(s.minPoints, 7)
    s.merchantDays, s.minPoints = 30, 20
    ctx.ok(S.ResetField("merchantDays"))
    ctx.eq(s.merchantDays, 20, "reset keeps the minimum"); ctx.eq(s.minPoints, 20)
    s.merchantDays, s.minPoints = 14, 3
    ctx.ok(S.SetText("merchantDays", "5"))
    s.minPoints = 5
    ctx.ok(S.CanUndo(), "14 days can return")
    S.undo.prev.merchantDays = 4
    ctx.eq(S.CanUndo(), false, "undo cannot restore an impossible pair")
    ctx.eq(S.Undo(), false)
end)

local NO_SOURCE = "SellThat cannot find Auctionator. Enable Auctionator to scan prices and trade."

local function modes(ctx, vendors, auctions, fresh)
    ctx.fire("PLAYER_LOGIN")
    local s = ctx.ns.db.settings
    s.vendorsEnabled, s.auctionsEnabled = vendors, auctions
    if not fresh then
        ctx.ns.db.scan = { day = ctx.ns.Core.Today() - 3, time = ctx.ns.Core.Now() - 259200 }
    end
end

local function count(ctx, text)
    local n = 0
    for _, line in ipairs(ctx.said()) do if line:find(text, 1, true) then n = n + 1 end end
    return n
end

for _, mode in ipairs({ { "Vendors only", true, false }, { "Auction House only", false, true }, { "both", true, true } }) do
    for _, fresh in ipairs({ true, false }) do
        ct.test("no price source, " .. mode[1] .. (fresh and ", fresh profile" or ", existing profile"), function(ctx)
            local vendors, auctions = mode[2], mode[3]
            modes(ctx, vendors, auctions, fresh)
            local m, u, ns = nil, ctx.ns.MerchantUI, ctx.ns
            bags(ctx, false)
            ctx.fire("MERCHANT_SHOW"); advance(ctx)
            m = ns.Merchant
            if vendors then
                ctx.eq(u.status:GetText(), NO_SOURCE)
            else
                ctx.eq(m.visit, nil, "no vendor window, no prompt")
            end
            ctx.fire("MERCHANT_CLOSED")
            ctx.fire("AUCTION_HOUSE_SHOW"); advance(ctx)
            ctx.eq(count(ctx, NO_SOURCE), auctions and 1 or 0)
            ctx.eq(count(ctx, "full scan"), 0, "no request to scan without a source")
            -- A reload fills the saved profile again, and a mode switch leaves the other preferences alone.
            ns.db.settings.merchantHeld = false
            ns.Defaults.FillSettings(ns.db.settings)
            ns.db.settings.vendorsEnabled, ns.db.settings.auctionsEnabled = not vendors, not auctions
            ns.db.settings.vendorsEnabled, ns.db.settings.auctionsEnabled = vendors, auctions
            ctx.eq(ns.db.settings.merchantHeld, false)
            ctx.eq(ns.db.settings.vendorsEnabled, vendors)
            ctx.eq(ns.db.settings.auctionsEnabled, auctions)
        end)
    end
end

local function status(ctx) return ctx.ns.Slash.Run("status")[1] end

ct.test("status gives a true next step", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns = ctx.ns
    local s = ns.db.settings
    ctx.eq(status(ctx), "Vendors and Auction House · " .. NO_SOURCE)
    H.market(ctx, { [60001] = 80 })
    ns.db.scan = {}
    ctx.eq(status(ctx), "Vendors and Auction House · Run Full Scan in Auctionator.")
    ns.db.scan = { day = ns.Core.Today(), time = ns.Core.Now() }
    ctx.eq(status(ctx), "Vendors and Auction House · Prices are from today. Visit a merchant or the Auction House.")
    s.vendorsEnabled = false
    ctx.eq(status(ctx), "Auction House · Prices are from today. Open the Auction House.")
    s.vendorsEnabled, s.auctionsEnabled = true, false
    ctx.eq(status(ctx), "Vendors only · Prices are from today. Visit a merchant.")
    ns.Adapter.IsAddOnLoaded = function(name) return name == "KeepThat" end
    KeepThat_ShouldKeep = nil
    ctx.eq(status(ctx), "Vendors only · Merchant sales are on hold. Update KeepThat, then /reload.")
    ns.Integrations.SetEnabled("keepthat", false)
    ctx.eq(status(ctx), "Vendors only · Merchant sales are on hold. Turn on Enable KeepThat.")
end)

ct.test("log clear on an empty log answers in one line", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns = ctx.ns
    ns.Log.Lines = function() return {} end
    local out = ns.Slash.Run("log clear")
    ctx.eq(#out, 1)
    ctx.eq(out[1], "The log is empty.")
    ctx.ok(not (ns.LogWindow.confirmation and ns.LogWindow.confirmation.frame:IsShown()), "no confirmation")
end)
