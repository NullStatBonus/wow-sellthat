-- Unit tests for Merchant vendor-sell queue (Model/VendorSell.lua) and Merchant station in ActionQueue.
package.path = "tests/?.lua;" .. package.path
local H = require("harness")
local eq = H.eq
local ns = {}
H.load("Model/Rules.lua", ns)
H.load("Model/Flips.lua", ns)
H.load("Model/VendorSell.lua", ns)
H.load("Model/ActionQueue.lua", ns)

local F, VS, Q = ns.Flips, ns.VendorSell, ns.ActionQueue

local lots = {}
-- Tagged AH-to-Vendor flip: 3 units bought at 1000c
F.AddLot(lots, { itemID = 101, qty = 3, unit = 1000, flip = true, route = "vendor", owner = "CharA" })
-- Normal market flip: must NOT be queued for vendor selling!
F.AddLot(lots, { itemID = 102, qty = 5, unit = 1000, flip = true, route = "market", owner = "CharA" })
-- Another character's vendor flip: must NOT be queued for CharA!
F.AddLot(lots, { itemID = 103, qty = 2, unit = 1000, flip = true, route = "vendor", owner = "CharB" })
-- Kept / ignored vendor flip: must NOT be queued!
F.AddLot(lots, { itemID = 104, qty = 1, unit = 1000, flip = true, route = "vendor", owner = "CharA" })
F.AddLot(lots, { itemID = 105, qty = 1, unit = 1000, flip = true, route = "vendor", owner = "CharA" })

eq(F.VendorFlipQty(lots, 101, "CharA"), 3, "CharA has 3 tagged vendor-flip units of item 101")
eq(F.VendorFlipQty(lots, 102, "CharA"), 0, "market flip is not counted as vendor flip")
eq(F.VendorFlipQty(lots, 103, "CharA"), 0, "other character vendor flip not counted")

local bags = {
    -- Item 101: stack of 2 (fits in 3), stack of 5 (too large for remaining 1 -> skipped!), stack of 1 (fits remaining 1!)
    { itemID = 101, qty = 8, spots = { { bag = 0, slot = 1, count = 2 }, { bag = 0, slot = 2, count = 5 }, { bag = 0, slot = 3, count = 1 } } },
    { itemID = 102, qty = 5, spots = { { bag = 0, slot = 4, count = 5 } } },
    { itemID = 103, qty = 2, spots = { { bag = 0, slot = 5, count = 2 } } },
    { itemID = 104, qty = 1, spots = { { bag = 0, slot = 6, count = 1 } } },
    { itemID = 105, qty = 1, spots = { { bag = 0, slot = 7, count = 1 } } },
    { itemID = 200, qty = 4, spots = { { bag = 1, slot = 1, count = 4 } } },
}
local rows = {
    { kind = "sell", itemID = 200, vendorIsBetter = true, kept = false },
}

-- Default (includeVendorBetter = false): only safe tagged vendor-flip slots queued.
local res1 = VS.Build({
    bags = bags,
    lots = lots,
    owner = "CharA",
    rows = rows,
    ignored = { [104] = true },
    keepFn = function(id) return id == 105 end,
    includeVendorBetter = false,
})
eq(res1.summary.total, 2, "two safe stacks queued for item 101 (2 + 1 = 3, stack of 5 skipped)")
eq(res1.summary.flips, 2, "both are tagged vendor flips")
eq(res1.summary.better, 0, "vendor-better excluded by default")
eq(res1.queue[1].bag, 0, "first spot bag 0")
eq(res1.queue[1].slot, 1, "first spot slot 1 (count 2)")
eq(res1.queue[2].slot, 3, "second spot slot 3 (count 1, slot 2 skipped to avoid oversell)")

-- Opt-in (includeVendorBetter = true): appends vendor-better bag stack after tagged flips.
local res2 = VS.Build({
    bags = bags,
    lots = lots,
    owner = "CharA",
    rows = rows,
    ignored = { [104] = true },
    keepFn = function(id) return id == 105 end,
    includeVendorBetter = true,
})
eq(res2.summary.total, 3, "two vendor-flip spots plus one vendor-better spot")
eq(res2.summary.better, 1, "one vendor-better stack queued")
eq(res2.queue[3].itemID, 200, "vendor-better item queued after vendor flips")
eq(res2.queue[3].reason, "vendor_better", "tagged vendor_better reason")

-- ActionQueue dispatches merchant station ahead of AH and after Mailbox.
local actM = Q.Next({ atMerchant = true, merchantNext = res1.queue[1], atAH = false })
eq(actM and actM.kind, "vendor", "ActionQueue returns vendor action at merchant")
eq(actM.entry.itemID, 101, "ActionQueue passes next merchant entry")

-- Reconcile returns trimmed slices with route = "vendor" for realized profit attribution.
local removed, trimmed = F.Reconcile(lots, { [101] = 1, [102] = 5, [104] = 1, [105] = 1 }, "CharA")
eq(removed, 2, "reconciled 2 sold units of item 101")
eq(#trimmed, 1, "one trimmed slice returned")
eq(trimmed[1].itemID, 101, "trimmed slice itemID")
eq(trimmed[1].qty, 2, "trimmed slice qty")
eq(trimmed[1].route, "vendor", "trimmed slice preserves vendor route")

-- Regression: Mixed older non-vendor lot + newer vendor lot trims vendor lot FIRST at merchant (preferVendor = true).
local mixed = {}
F.AddLot(mixed, { itemID = 301, qty = 5, unit = 2000, flip = false, route = nil, owner = "CharA" })
F.AddLot(mixed, { itemID = 301, qty = 5, unit = 1000, flip = true, route = "vendor", owner = "CharA" })
local remMix, trimMix = F.Reconcile(mixed, { [301] = 5 }, "CharA", true)
eq(remMix, 5, "trimmed 5 units from mixed lots")
eq(#trimMix, 1, "one slice trimmed")
eq(trimMix[1].route, "vendor", "preferVendor trims newer vendor lot ahead of older non-vendor lot")
eq(F.VendorFlipQty(mixed, 301, "CharA"), 0, "no phantom vendor-flip qty left behind to oversell non-vendor stack")
eq(mixed[1].qty, 5, "older non-vendor lot stays intact")

-- Regression: locked spots and in-flight skipSlots are never queued at merchant.
local resLocked = VS.Build({
    bags = { { itemID = 401, qty = 2, spots = { { bag = 0, slot = 1, count = 1, locked = true }, { bag = 0, slot = 2, count = 1 } } } },
    lots = { { id = 1, itemID = 401, qty = 2, unit = 500, flip = true, route = "vendor", owner = "CharA" } },
    owner = "CharA",
    skipSlots = { ["0:2"] = true },
})
eq(resLocked.summary.total, 0, "locked and in-flight skipSlots are skipped")

local history = { {day=90,copper=200}, {day=98,copper=95}, {day=99,copper=92}, {day=100,copper=96} }
local function assess(q, cost, days, lock, obs)
    return VS.Assess({count=2,unit=100,quality=q,classID=7,demand=false,costUnit=cost,lock=lock},obs or history,100,
        {merchantDays=days or 7,minPoints=3},"faction")
end
local row = assess(1, 80)
eq(row.tab, "profit", "profitable purchase")
eq(row.profit, 40, "recorded cost")
eq(row.net, 182, "rounded auction fee for each unit")
eq(row.payout, 200, "whole stack")
eq(assess(1).warning, "cost", "no invented profit")
eq(assess(0,nil,7,nil,{}).tab, "grey", "no price needed for ordinary greys")
eq(assess(0).tab, "grey", "listings alone are not demand")
eq(assess(0,nil,7,nil,{{day=15,copper=1}}).tab,"grey","ignore old quotes")
eq(assess(1,nil,7,nil,{}).warning,"stale","non-grey rules unchanged")
eq(assess(0,nil,7,"keep",{}).tab,"held","no price cannot bypass protection")
eq(assess(0,nil,14).tab, "grey", "ignore one spike")
eq(assess(0,nil,14).peakAge, 10, "spike date")
eq(assess(0,nil,7,"keep").tab, "held", "kept grey")
eq(assess(0,nil,7,nil,{history[3]}).net, nil, "old quote withheld")
eq(assess(0,nil,7,nil,{history[4]}).tab, "grey", "single cheap listing")
eq(assess(0,nil,7,nil,{{day=100,copper=120}}).tab, "grey", "current AH advantage")
local function grey(class, demand, failed)
    return VS.Assess({count=1,unit=6,quality=0,classID=class,collected=true,demand=demand,lookupFailed=failed},{},100,{},"faction")
end
eq(grey(2,false).tab,"grey","collected gray gear is Junk by default")
eq(grey(4,false).tab,"grey")
eq(VS.Assess({count=1,unit=6,quality=0,classID=4,collected=true,demand=false},{},100,{junkGreyGear=false},"faction").warning,
    "equipment","gray gear option off")
eq(grey(nil,false).lock,"unknown")
eq(grey(7,nil).lock,"unknown")
eq(grey(7,false,true).lock,"failed")
eq(grey(7,true).warning,"demand")

-- Supplies are never Junk, whatever the options say.
local open = {junkWhites=true, junkGear=true, junkGreyGear=true}
local function supply(quality, class, subclass, loc)
    local r = {quality=quality, classID=class, subclass=subclass, equipLoc=loc or ""}
    eq(VS.JunkKind(r, open) == nil, VS.Supply(r), "a supply is never Junk " .. class .. "/" .. subclass)
    eq(VS.Candidate(r, open), not VS.Supply(r), "a supply is no candidate " .. class .. "/" .. subclass)
    return VS.Supply(r)
end
eq(supply(1, 6, 2, "INVTYPE_AMMO"), true, "arrows")
eq(supply(0, 6, 3, "INVTYPE_AMMO"), true, "gray bullets")
eq(supply(1, 2, 16, "INVTYPE_THROWN"), true, "thrown weapons")
eq(supply(1, 5, 0), true, "reagents")
eq(supply(1, 15, 1), true, "miscellaneous reagents")
eq(supply(1, 7, 5), true, "trade goods")
eq(supply(1, 9, 6), true, "recipes")
eq(supply(1, 19, 0, "INVTYPE_PROFESSION_TOOL"), true, "profession equipment")
eq(supply(0, 7, 5), false, "gray trade goods stay Junk")
eq(supply(0, 2, 16, "INVTYPE_THROWN"), false, "gray thrown weapons stay Junk")
eq(supply(1, 15, 0), false, "white Miscellaneous Junk")
eq(supply(1, 4, 1, "INVTYPE_CHEST"), false, "white armor")
H.done()
