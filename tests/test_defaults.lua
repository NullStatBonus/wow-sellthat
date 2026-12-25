package.path = "tests/?.lua;" .. package.path
local H = require("harness")
local eq = H.eq
local ns = { L = setmetatable({}, { __index = function(_, k) return k end }) }
H.load("Model/Rules.lua", ns)
H.load("Model/Engine.lua", ns)
H.load("Model/Flips.lua", ns)
H.load("Model/Format.lua", ns)
H.load("Model/Draft.lua", ns)
H.load("Core/Defaults.lua", ns)
local D = ns.Defaults

-- A new account gets Starter as settings in the Default profile; the calculator's own fallback defaults stay 1g and 30%.
local rawDb = D.Apply({}, "Whitemane-Alliance", "Ada-Whitemane")
local db = D.MarketView(rawDb, "Whitemane-Alliance", "Ada-Whitemane")
eq(rawDb.settings, nil, "top-level settings cleared after migration into profiles.Default")
eq(rawDb.profiles.Default.minPoints, 3, "Default profile holds Starter settings")
eq(db.settings.minPoints, 3, "a new account needs a price from 3 days")
eq(db.settings.minProfit, 1000, "Starter: 10s per stack")
eq(db.settings.minMarginBp, 1000, "Starter: 10s per 1g of cost")
eq(db.settings.budgetBp, 500, "Starter: 5% of the gold carried")
eq(ns.Rules.DEFAULTS.minProfit, 10000, "Rules keeps its 1g fallback")
eq(ns.Rules.DEFAULTS.minMarginBp, 3000, "Rules keeps its 30% fallback")
eq(ns.Rules.DEFAULTS.minPoints, 3, "Rules keeps its 3 point fallback")
eq(ns.Draft.PresetOf(db.settings, "share"), "starter", "the new account shows Starter")
-- The author's presets (2026-12-08): days, profit per stack, profit per 1g of cost, buying limit share.
local PR = ns.Draft.PRESETS
eq(PR.starter.minPoints, 3, "Starter: 3 days"); eq(PR.starter.minProfit, 1000, "Starter: 10s"); eq(PR.starter.minMarginBp, 1000, "Starter: 10s per 1g"); eq(PR.starter.budgetBp, 500, "Starter: 5%")
eq(PR.balanced.minPoints, 5, "Balanced: 5 days"); eq(PR.balanced.minProfit, 5000, "Balanced: 50s"); eq(PR.balanced.minMarginBp, 2000, "Balanced: 20s per 1g"); eq(PR.balanced.budgetBp, 1000, "Balanced: 10%")
eq(PR.strict.minPoints, 7, "Strict: 7 days"); eq(PR.strict.minProfit, 10000, "Strict: 1g"); eq(PR.strict.minMarginBp, 3000, "Strict: 30s per 1g"); eq(PR.strict.budgetBp, 500, "Strict: 5%")
for _, name in ipairs({ "starter", "balanced", "strict" }) do eq(ns.Draft.PresetOf(PR[name], "share"), name, name .. " is found by its numbers") end
-- Custom: any other number, or a fixed limit.
local c = {}; for k, v in pairs(PR.balanced) do c[k] = v end
c.minProfit = 6000
eq(ns.Draft.PresetOf(c, "share"), nil, "one edited number reads Custom")
eq(ns.Draft.PresetOf(PR.balanced, "fixed"), nil, "a fixed limit reads Custom")
-- An existing account keeps every saved value, including a fixed budget and its own price-day count, migrated into Default.
local old = { v = 1, settings = { minPoints = 4, minProfit = 10000, minMarginBp = 3000, budgetBp = 1000, budgetCopper = 25000, windowDays = 10 } }
D.Apply(old, "Whitemane-Alliance", "Ada-Whitemane")
local kept = D.MarketView(old, "Whitemane-Alliance", "Ada-Whitemane").settings
eq(old.settings, nil, "pre-profile settings moved cleanly into Default profile")
eq(kept.minPoints, 4, "saved price days are kept")
eq(kept.minProfit, 10000, "saved profit goal is kept")
eq(kept.minMarginBp, 3000, "saved return goal is kept")
eq(kept.budgetBp, 1000, "saved budget share is kept")
eq(kept.budgetCopper, 25000, "a saved fixed budget is kept")
eq(kept.windowDays, 10, "saved lookback is kept")
eq(ns.Draft.PresetOf(kept, "fixed"), nil, "and it shows Custom")
eq(ns.Draft.PresetOf({ minPoints = 5, minProfit = 5000, minMarginBp = 2000, budgetBp = 1000 }, "share"), "balanced", "a saved account that equals a preset shows that preset")
eq(db.settings.budgetCopper, nil, "no explicit budget by default")
db.settings.minProfit = 5
D.Apply(rawDb, "Whitemane-Alliance", "Ada-Whitemane")
eq(db.settings.minProfit, 5, "Apply keeps what the player set")

local function set(key, text) local ok, v = D.Parse(key, text) return ok, v end
eq(select(2, set("minProfit", "5g")), 50000, "money")
eq(select(2, set("minMarginBp", "45")), 4500, "percent to basis points")
eq(select(2, set("minMarginBp", "45%")), 4500, "percent sign")
eq(set("minMarginBp", "100001"), false, "above the limit")
eq(set("budgetBp", "101"), false, "budget share above 100%")
eq(select(2, set("budgetBp", "100")), 10000, "all of the gold")
eq(select(2, set("autoList", "off")), false, "bool off")
eq(select(2, set("autoList", "ON")), true, "bool on")
eq(set("autoList", "maybe"), false, "bad bool")
eq(select(2, set("house", "Faction")), "faction", "enum")
eq(set("house", "bogus"), false, "bad enum")
eq(set("maxAgeDays", "22"), false, "age beyond Auctionator's 21 days")
eq(set("maxAgeDays", "-1"), false, "negative")
eq(set("maxAgeDays", "1.5"), false, "fraction")
eq(select(2, set("budgetCopper", "off")), nil, "explicit budget cleared")
eq(set("minProfit", "off"), false, "only the explicit budget can be cleared")
eq(set("nonsense", "1"), false, "unknown key")
eq(D.Text("minProfit", 12345), "1g 23s 45c", "money text")
eq(D.Text("minMarginBp", 3000), "30.0%", "percent text")
eq(D.Text("budgetCopper", nil), "off", "unset")

-- Per-realm market bucketing and one-time migration from flat SavedVariables.
do
    local flat = {
        v = 1,
        prices = { [100] = "20000:5000" },
        scanSet = { 100 },
        scanDays = { 20000 },
        scan = { day = 20000, fresh = 500 },
        agedDay = 20000,
    }
    D.Apply(flat, "Whitemane-Alliance")
    eq(flat.prices, nil, "flat prices cleared after migration (no double serialization)")
    eq(flat.scanSet, nil, "flat scanSet cleared after migration")
    eq(flat.markets["Whitemane-Alliance"].prices[100], "20000:5000", "migrated prices land in current market bucket")
    eq(flat.markets["Whitemane-Alliance"].scan.fresh, 500, "migrated scan lands in current market bucket")

    local view = D.MarketView(flat, "Whitemane-Alliance")
    eq(view.prices[100], "20000:5000", "view reads active market prices")
    eq(view.settings.minPoints, 3, "view reads shared account settings")

    -- Switching to another realm/faction isolates prices and scan state while keeping settings shared.
    D.SwitchMarket(view, flat, "Whitemane-Horde")
    eq(view.prices[100], nil, "other faction has its own empty price bucket")
    view.prices[100] = "20000:9000"
    eq(flat.markets["Whitemane-Alliance"].prices[100], "20000:5000", "Alliance bucket untouched by Horde write")
    eq(flat.markets["Whitemane-Horde"].prices[100], "20000:9000", "Horde bucket holds its own price")
    eq(flat.prices, nil, "proxy writes never leak flat prices onto SellThatDB")
end

-- Profile lifecycle: create/switch, copy, delete, reset, per-character separation, account-wide prices/money kept.
do
    local raw = {
        v = 1,
        settings = { minProfit = 7777, bgAlpha = 60 },
        prices = { [2589] = "20796:500" },
        lots = { { itemID = 2589, qty = 5, unit = 300 } },
    }
    D.Apply(raw, "Copperpinch-Alliance", "Banksy-Copperpinch")
    local v = D.MarketView(raw, "Copperpinch-Alliance", "Banksy-Copperpinch")
    eq(D.ActiveProfileName(raw, "Banksy-Copperpinch"), "Default", "starts on Default")
    eq(v.settings.minProfit, 7777, "migrated minProfit preserved")
    eq(v.settings.bgAlpha, 60, "migrated bgAlpha preserved")

    -- Create and switch to a new profile for Banksy; prices and lots stay shared.
    eq(D.SwitchProfile(v, raw, "Banksy-Copperpinch", "Goblin"), "Goblin", "switched to new profile")
    eq(v.settings.minProfit, 1000, "new profile starts with Starter defaults")
    eq(v.prices[2589], "20796:500", "price history stays outside profiles")
    eq(#v.lots, 1, "lots stay outside profiles")
    v.settings.minProfit = 25000

    -- Another character stays on Default.
    eq(D.ActiveProfileName(raw, "Alt-Copperpinch"), "Default", "other character defaults to Default")
    eq(raw.profiles.Default.minProfit, 7777, "Default profile untouched by Goblin edits")

    -- Copy Default into Goblin.
    eq(D.CopyProfile(v, raw, "Banksy-Copperpinch", "Default"), true, "copy succeeds")
    eq(v.settings.minProfit, 7777, "copied value matches Default")
    v.settings.minProfit = 9999
    eq(raw.profiles.Default.minProfit, 7777, "copy is independent of source")

    -- Reset Goblin back to Starter defaults.
    eq(D.ResetProfile(v, raw, "Banksy-Copperpinch"), true, "reset succeeds")
    eq(v.settings.minProfit, 1000, "reset restores Starter default")

    -- Protected deletes fail; switching away allows delete.
    eq(D.DeleteProfile(raw, "Banksy-Copperpinch", "Default"), false, "Default cannot be deleted")
    eq(D.DeleteProfile(raw, "Banksy-Copperpinch", "Goblin"), false, "active profile cannot be deleted")
    D.SwitchProfile(v, raw, "Banksy-Copperpinch", "Default")
    eq(D.DeleteProfile(raw, "Banksy-Copperpinch", "Goblin"), true, "inactive custom profile deleted")
    eq(raw.profiles.Goblin, nil, "deleted profile removed")

    -- Save current profile as a new snapshot (for testing & iterating).
    v.settings.minProfit = 12300
    eq(D.SaveAsProfile(v, raw, "Banksy-Copperpinch", "TestRun"), "TestRun", "SaveAsProfile creates and switches")
    eq(v.settings.minProfit, 12300, "saved snapshot keeps current settings")
    v.settings.minProfit = 50000
    eq(raw.profiles.Default.minProfit, 12300, "editing snapshot does not mutate Default")

    -- KeepThat-style character scope toggle.
    eq(D.CharacterProfileOn(raw, "Banksy-Copperpinch"), false, "not on character profile yet")
    eq(D.SetCharacterProfile(v, raw, "Banksy-Copperpinch", true), "Banksy-Copperpinch", "switches to character profile")
    eq(D.CharacterProfileOn(raw, "Banksy-Copperpinch"), true, "character scope toggle is on")
    eq(D.SetCharacterProfile(v, raw, "Banksy-Copperpinch", false), "Default", "clearing returns to Default")
    eq(D.CharacterProfileOn(raw, "Banksy-Copperpinch"), false, "character scope toggle is off")

    eq(db.settings.sellBar, true, "new profiles show the compact bar")
    local upgraded = { v = 1, profiles = { Default = { sellBar = false, minProfit = 5000 } } }
    D.Apply(upgraded, "Whitemane-Alliance", "Ada-Whitemane")
    eq(upgraded.profiles.Default.sellBar, false, "saved opt-out is kept")
    upgraded.profiles.Default.sellBar = true
    D.Apply(upgraded, "Whitemane-Alliance", "Ada-Whitemane")
    eq(upgraded.profiles.Default.sellBar, true, "saved opt-in is kept")
    eq(upgraded.profiles.Default.requireSupply, true, "requireSupply defaults to true (fail-closed without supply data)")
end


do
    local db = D.Apply({ profiles = { Default = { remindHours = 24 }, Custom = { remindHours = 8 } } })
    eq(db.profiles.Default.remindHours, 4, "old default migrated")
    eq(db.profiles.Custom.remindHours, 8, "custom preserved")
    db.profiles.Default.remindHours = 24
    D.Apply(db)
    eq(db.profiles.Default.remindHours, 24, "explicit reset retained")
end

H.done()
