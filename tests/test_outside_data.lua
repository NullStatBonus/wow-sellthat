package.path = "tests/?.lua;" .. package.path
local H = require("harness")
local eq = H.eq

local ns = {
    L = setmetatable({}, { __index = function(_, k) return k end }),
    Log = { Record = function() end, Failure = function() end },
    db = { settings = { outsideData = true } },
}
H.load("Model/Rules.lua", ns)
H.load("Model/Prices.lua", ns)
H.load("Integrations/Gate.lua", ns)
H.load("Integrations/OutsideData.lua", ns)

local OD = ns.OutsideData

-- Before any outside data file is loaded, Detect is false and Merge passes local data through.
eq(OD.Detect(), false, "no outside data loaded initially")
local localOnly = { { day = 20796, copper = 1500 } }
local merged0 = OD.Merge(localOnly, 2589)
eq(#merged0, 1, "local observations preserved when outside data absent")
eq(merged0[1].copper, 1500, "local copper preserved")
eq(OD.CreditLine(), nil, "no credit line when inactive")

-- Attach a generated outside dataset (matching companion Lua output format).
OD.Attach({
    schema = 1,
    generatedAt = 1796785200,
    market = { flavor = "forever", region = "us", ruleset = "normal", faction = "alliance", label = "WoW Forever · US · PvE · Alliance" },
    stats = { items = 1, overlapCells = 1, rejectedOutliers = 0 },
    sources = {
        { code = "u", name = "Example", credit = "Data by Example", url = "https://example.invalid/forever", items = 1, points = 2, status = "OK" },
        { code = "a", name = "Retired Source", credit = "Data by Retired Source", url = "https://example.invalid", items = 1, points = 1, status = "OK" },
    },
    items = {
        -- 0x513a = 20794 (500c = 0x1f4), 20795 (600c = 0x258), 20796 (700c = 0x2bc)
        [2589] = { p = "513a:1f4,258,2bc", s = "u,a", q = 40, spd = 250 },
    },
})
ns.Integrations.Start()
eq(OD.Detect(), true, "outside data detected")
eq(ns.Integrations.Active("outside"), true, "outside integration active")
eq(OD.MarketLabel(), "WoW Forever · US · PvE · Alliance", "market label")
eq(OD.ItemCount(), 1, "item count")
eq(OD.GeneratedAt(), 1796785200, "generatedAt timestamp")
do
    local stale1, age1 = OD.IsStale(1796785200 + 3600, 24)
    eq(stale1, false, "1 hour old outside data is fresh under 24h limit")
    eq(age1, 3600, "age in seconds")
    local stale2, age2 = OD.IsStale(1796785200 + 25 * 3600, 24)
    eq(stale2, true, "25 hour old outside data is stale under 24h limit")
    eq(age2, 25 * 3600, "stale age in seconds")
    local staleNil = OD.IsStale(nil, 24)
    eq(staleNil, false, "nil clock never crashes or flags stale")
end
eq(OD.FreshPrice(2589, 20796), 700, "fresh price matches today")
eq(OD.FreshPrice(2589, 20797), nil, "stale price returns nil")
do
    local iter = OD.UniverseIter()
    local ids, done, visited = iter(10)
    eq(#ids, 1, "universe iter yields item")
    eq(ids[1], 2589, "universe iter item ID")
    eq(done, true, "universe iter finishes")
    eq(visited, 1, "universe iter visited count")
end

-- Merge: outside fills missing historical days (20794, 20795), while local Auctionator wins on overlapping day 20796!
local merged = OD.Merge({ { day = 20796, copper = 1500 } }, 2589)
eq(#merged, 3, "three merged days")
eq(merged[1].day, 20794, "day 1 from outside")
eq(merged[1].copper, 500, "day 1 copper from outside")
eq(merged[2].day, 20795, "day 2 from outside")
eq(merged[2].copper, 600, "day 2 copper from outside")
eq(merged[3].day, 20796, "day 3 overlapping")
eq(merged[3].copper, 1500, "local Auctionator price wins on overlapping day")

-- Source attribution. Old data files can carry codes of sources the Companion no longer has ("a", "b");
-- they must still load and credit what the file names.
eq(OD.CreditLine(), "Data by Example (https://example.invalid/forever) · Data by Retired Source (https://example.invalid)", "full credit line")
eq(OD.ItemCredits(2589), "Data by Example (https://example.invalid/forever), Data by Retired Source (https://example.invalid)", "per-item credits")
eq(OD.ItemCredits(99999), nil, "untracked item has no outside credits")

-- Disabling outsideData turns off merging and attribution cleanly.
ns.Integrations.SetEnabled("outside", false)
eq(ns.Integrations.Active("outside"), false, "disabled")
local afterOff = OD.Merge({ { day = 20796, copper = 1500 } }, 2589)
eq(#afterOff, 1, "disabled outside data no longer merges historical days")
eq(OD.CreditLine(), nil, "disabled outside data hides credit line")

-- Multi-market schema = 2 selects the matching market bucket by key or faction fallback.
ns.Integrations.SetEnabled("outside", true)
OD.Attach({
    schema = 2,
    generatedAt = 1796785200,
    market = { flavor = "forever", region = "us", ruleset = "normal", faction = "alliance", key = "forever-us-normal-alliance", label = "WoW Forever · US · PvE · Alliance" },
    items = { [2589] = { p = "513c:4b0", s = "u" } },
    markets = {
        ["Whitemane-Alliance"] = {
            generatedAt = 1796785200,
            market = { flavor = "classic-era", region = "us", realm = "Whitemane", faction = "alliance", key = "Whitemane-Alliance", label = "Classic Era · US · Whitemane · Alliance" },
            sources = { { code = "b", credit = "Data by Retired Source", url = "https://example.invalid", items = 1 } },
            items = { [2589] = { p = "513c:3e8", s = "b" } },
        },
        ["forever-us-normal-horde"] = {
            generatedAt = 1796785200,
            market = { flavor = "forever", region = "us", ruleset = "normal", faction = "horde", key = "forever-us-normal-horde", label = "WoW Forever · US · PvE · Horde" },
            sources = { { code = "u", credit = "Data by Example", url = "https://example.invalid/forever", items = 1 } },
            items = { [2589] = { p = "513c:5dc", s = "u" } },
        },
    },
})
eq(OD.MarketCount(), 2, "multi-market count")
OD.SetMarket("Whitemane-Alliance", "Alliance")
eq(OD.MarketLabel(), "Classic Era · US · Whitemane · Alliance", "exact market key match")
eq(OD.FreshPrice(2589, 20796), 1000, "exact market key price")
OD.SetMarket("Dreamscythe", "Horde")
eq(OD.MarketLabel(), "WoW Forever · US · PvE · Horde", "faction fallback match for Forever realm")
eq(OD.FreshPrice(2589, 20796), 1500, "faction fallback price")
OD.SetMarket("UnknownRealm", nil)
eq(OD.MarketLabel(), "WoW Forever · US · PvE · Alliance", "primary market fallback when no bucket matches")
eq(OD.FreshPrice(2589, 20796), 1200, "primary market fallback price")

-- External sale speed (spd) and listed quantity (q) accessors (ST-002).
OD.Attach({
    schema = 1,
    generatedAt = 1796785200,
    items = {
        [101] = { p = "513c:3e8", s = "s", spd = 450, q = 37 },
        [102] = { p = "513c:3e8", s = "s", spd = 0, q = 0 },
        [103] = { p = "513c:3e8", s = "s", spd = -5, q = -2 },
    },
})
eq(OD.Speed(101), 450, "outside speed read from spd")
eq(OD.ListedQty(101), 37, "outside listed qty read from q")
eq(OD.Speed(102), 0, "zero outside speed is valid (slow seller)")
eq(OD.ListedQty(102), nil, "zero listed qty is unknown")
eq(OD.Speed(103), nil, "negative outside speed ignored")
eq(OD.ListedQty(103), nil, "negative listed qty ignored")
eq(OD.Speed(999), nil, "missing item has nil speed")

-- Flavor disambiguation and ambiguity rejection (0.11.0).
ns.Adapter = { Has = function(name) return name == "C_AuctionHouse.PostItem" end }
OD.Attach({
    schema = 2,
    generatedAt = 1796785200,
    markets = {
        ["Whitemane-Alliance"] = {
            generatedAt = 1796785200,
            market = { flavor = "classic-era", faction = "alliance", key = "Whitemane-Alliance", label = "Classic Era · Alliance" },
            items = { [2589] = { p = "513c:3e8", s = "b" } },
        },
        ["forever-us-normal-alliance"] = {
            generatedAt = 1796785200,
            market = { flavor = "forever", faction = "alliance", key = "forever-us-normal-alliance", label = "Forever · Alliance" },
            items = { [2589] = { p = "513c:4b0", s = "u" } },
        },
    },
})
OD.SetMarket("UnknownForeverRealm", "Alliance")
eq(OD.MarketLabel(), "Forever · Alliance", "disambiguates same-faction buckets by client flavor")

-- Two realms with the same faction AND flavor must not pick randomly (returns nil).
OD.Attach({
    schema = 2,
    generatedAt = 1796785200,
    markets = {
        ["forever-a"] = {
            generatedAt = 1796785200,
            market = { flavor = "forever", faction = "alliance", key = "forever-a", label = "Forever A" },
            items = { [2589] = { p = "513c:3e8", s = "u" } },
        },
        ["forever-b"] = {
            generatedAt = 1796785200,
            market = { flavor = "forever", faction = "alliance", key = "forever-b", label = "Forever B" },
            items = { [2589] = { p = "513c:4b0", s = "u" } },
        },
    },
})
OD.SetMarket("UnknownForeverRealm", "Alliance")
eq(OD.Data(), nil, "ambiguous same-faction same-flavor buckets return nil")

-- Single bucket with wrong flavor is rejected on Forever.
OD.Attach({
    schema = 2,
    generatedAt = 1796785200,
    markets = {
        ["Whitemane-Alliance"] = {
            generatedAt = 1796785200,
            market = { flavor = "classic-era", faction = "alliance", key = "Whitemane-Alliance", label = "Classic Era · Alliance" },
            items = { [2589] = { p = "513c:3e8", s = "b" } },
        },
    },
})
OD.SetMarket("UnknownForeverRealm", "Alliance")
eq(OD.Data(), nil, "single bucket with mismatched flavor is rejected")
ns.Adapter = nil

-- Snapshot freshness (q, spd) uses generatedAt first; OrderBook also requires fresh entry.p.
OD.Attach({
    schema = 1,
    generatedAt = 20797 * 86400 + 3600, -- day 20797
    items = {
        [501] = { p = "5120:3e8", s = "u", q = 42, spd = 500, v15 = 1000, d20 = 10 }, -- price day 20768 (29d old)
    },
})
eq(OD.ListedQty(501, 20797, 14), nil, "an old price day makes q unknown even in a fresh export")
eq(OD.ListedQty(501, 20797, 29), 42, "q is known when the export day and the price day are within the limit")
eq(OD.ListedQty(501, 20797, 28), nil, "one day past the limit")
eq(OD.Current(20797, 0), true, "export from today is current")
eq(OD.Current(20798, 1), true, "export at the limit is current")
eq(OD.Current(20799, 1), false, "export one day past the limit is not current")
eq(OD.Speed(501, 20797, 14), 500, "fresh export keeps spd even if entry.p is older")
eq(OD.OrderBook(501, 20797, 14), nil, "OrderBook rejects stale entry.p even on fresh export")

-- The Companion only covers WoW Forever, so Classic Era advice never says to run it for data.
do
    eq(OD.CompanionCovers(), true, "no adapter keeps the default advice")
    ns.Adapter = { Has = function() return false end }
    eq(OD.CompanionCovers(), false, "legacy auction house is not covered")
    eq(OD.LoadAdvice(), "The SellThat Companion has no price data for Classic Era.", "Era load advice")
    eq(OD.StaleAdvice("2d"), "Outside price data is old (2d). The SellThat Companion cannot refresh Classic Era data.", "Era stale advice")
    eq(OD.MissingAdvice(), "Outside price data is missing. The SellThat Companion cannot write new Classic Era data.", "Era missing advice")
    eq(OD.SupplyAdvice(), "Market supply count is unknown. Browse the AH first.", "Era supply advice")
    ns.Adapter = { Has = function() return true end }
    eq(OD.LoadAdvice(), "Run SellThat Companion and /reload to load outside price history.", "Forever load advice")
    ns.Adapter = nil
end

H.done()
