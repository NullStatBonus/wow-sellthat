-- Pure merchant sell queue for closing AH-to-Vendor flips and (optionally) selling "Better at a vendor" bag stacks.
-- Pure Lua (no game globals). Never sells kept, ignored, or untagged items; never over-sells a stack larger than
-- the remaining tagged vendor-flip lot quantity.
local _, ns = ...
local F = ns.Flips
local VS = {}
ns.VendorSell = VS

local function isProtected(itemID, ignored, keepFn)
    if ignored and ignored[itemID] then return true end
    if type(keepFn) == "function" and keepFn(itemID) then return true end
    return false
end

-- ctx = {
--   bags = { { itemID, qty, spots = { { bag, slot, count } } } },
--   lots = ns.db.lots,
--   owner = charKey,
--   rows = ns.rows,
--   ignored = ns.db.ignored,
--   keepFn = function(itemID) -> bool,
--   includeVendorBetter = bool (default false),
-- }
-- Returns { queue = { { itemID, bag, slot, count, reason } }, summary = { total, flips, better } }.
function VS.Build(ctx)
    local out = { queue = {}, summary = { total = 0, flips = 0, better = 0 } }
    if type(ctx) ~= "table" or type(ctx.bags) ~= "table" then return out end
    local ignored, keepFn, skipSlots = ctx.ignored, ctx.keepFn, ctx.skipSlots
    local queuedSlots = {}

    local function spotKey(b, s) return tostring(b) .. ":" .. tostring(s) end
    local function canQueue(sp)
        if sp.locked == true or sp.bag == nil or sp.slot == nil then return false end
        local k = spotKey(sp.bag, sp.slot)
        if queuedSlots[k] or (skipSlots and skipSlots[k]) then return false end
        return true, k
    end

    -- Priority 1: Tagged AH-to-Vendor flip lots (exact lot quantity budget; never oversell a larger stack).
    if F and type(ctx.lots) == "table" then
        for _, stack in ipairs(ctx.bags) do
            local id = stack.itemID
            if id and not isProtected(id, ignored, keepFn) then
                local need = F.VendorFlipQty(ctx.lots, id, ctx.owner)
                if need > 0 then
                    for _, sp in ipairs(stack.spots or {}) do
                        local cnt = sp.count or 1
                        local ok, k = canQueue(sp)
                        if ok and need >= cnt then
                            queuedSlots[k] = true
                            out.queue[#out.queue + 1] = {
                                itemID = id,
                                bag = sp.bag,
                                slot = sp.slot,
                                count = cnt,
                                reason = "vendor_flip",
                            }
                            out.summary.flips = out.summary.flips + 1
                            out.summary.total = out.summary.total + 1
                            need = need - cnt
                        end
                    end
                end
            end
        end
    end

    -- Priority 2 (opt-in): Bag stacks classified as "Better at a vendor" in the Sell tab.
    if ctx.includeVendorBetter and type(ctx.rows) == "table" then
        local betterByItem = {}
        for _, r in ipairs(ctx.rows) do
            if r.kind == "sell" and r.vendorIsBetter and not r.kept and r.itemID then
                betterByItem[r.itemID] = true
            end
        end
        for _, stack in ipairs(ctx.bags) do
            local id = stack.itemID
            if id and betterByItem[id] and not isProtected(id, ignored, keepFn) then
                for _, sp in ipairs(stack.spots or {}) do
                    local ok, k = canQueue(sp)
                    if ok then
                        queuedSlots[k] = true
                        out.queue[#out.queue + 1] = {
                            itemID = id,
                            bag = sp.bag,
                            slot = sp.slot,
                            count = sp.count or 1,
                            reason = "vendor_better",
                        }
                        out.summary.better = out.summary.better + 1
                        out.summary.total = out.summary.total + 1
                    end
                end
            end
        end
    end

    return out
end

local function gear(r)
    return r.classID == 2 or r.classID == 4 or (r.equipLoc ~= nil and r.equipLoc ~= "")
end

-- Reagent, trade goods, recipe and profession equipment item classes.
local CRAFTING = { [5] = true, [7] = true, [9] = true, [19] = true }

-- Ammo, thrown weapons, reagents and profession items (spec "Supplies are kept"). Ammo has an equip slot, so this
-- comes before every gear rule. Gray crafting items stay Junk: no profession uses them.
function VS.Supply(r)
    if r.classID == 6 or (r.classID == 2 and r.subclass == 16 and r.quality ~= 0) then return true end
    if r.quality == 0 then return false end
    return CRAFTING[r.classID] == true or (r.classID == 15 and r.subclass == 1)
end

-- A white Miscellaneous Junk item without an equip slot, which the white option may admit.
local function whiteJunk(r, s)
    return r.quality == 1 and s.junkWhites == true and r.equipLoc == "" and r.classID == 15 and r.subclass == 0
end

-- Whether the settings could admit this stack as Junk, before tool and market checks.
function VS.Candidate(r, s)
    if VS.Supply(r) then return false end
    if r.quality == 0 then return true end
    return r.quality == 1 and (gear(r) or whiteJunk(r, s)) or false
end

VS.IsGear = gear

-- true, false, or nil while the client cannot say (spec "Tools and equipment sets"). onUse is the adapter's answer.
function VS.Tool(itemID, classID, subclass, onUse)
    if classID == 2 and (subclass == 14 or subclass == 20) then return true end
    if ns.ToolData and ns.ToolData.items[itemID] then return true end
    return onUse
end

-- The Junk category of a stack, or nil. Equipment never inherits the white option; a tool or a supply is never Junk.
function VS.JunkKind(r, s)
    if (r.quality ~= 0 and r.quality ~= 1) or VS.Supply(r) then return end
    if r.quality == 1 and r.tool == true then return end
    if gear(r) then return "gear" end
    if r.quality == 0 then return "gray" end
    if whiteJunk(r, s) then return "white" end
end

-- The Junk verdict: a lock, a warning (manual sale from Held only), or the Junk queue, judged when it rests on a
-- judgment the player should check.
local function junk(r, kind, s)
    if r.lookupFailed then r.lock = "failed"
    elseif not r.classID then r.lock, r.why = "unknown", "item"
    elseif r.demand == nil then r.lock, r.why = "unknown", "data"
    elseif r.quality == 1 and r.tool == nil then r.lock, r.why = "unknown", "item"
    elseif kind == "gear" and r.collected == false then r.warning = "uncollected"
    elseif kind == "gear" and r.quality == 1 and r.collected == nil then r.warning = "appearance"
    elseif kind == "gear" and r.quality == 1 and s.junkGear ~= true then r.warning = r.rebound and "rebound" or "equipment"
    elseif kind == "gear" and r.quality == 0 and s.junkGreyGear == false then r.warning = "equipment"
    elseif r.demand then r.warning = "demand"
    elseif r.signal == "market" or r.value then r.warning = "sustained"
    else
        r.tab = "grey"
        if kind == "gear" and r.collected == nil then r.judged = "appearance" end
    end
end

-- One merchant stack. Locks prevent every sale. Price warnings allow a deliberate
-- sale from Held, but never an automatic sale or inclusion on another tab.
local R = ns.Rules
function VS.Assess(r, observations, today, settings, house)
    r.payout = R.Mul(r.unit, r.count)
    r.tab, r.points = "held", {}
    if not r.payout or not R.Price(r.unit) then r.lock = "unknown"; return r end
    if r.costUnit then
        local p = R.SellProjection({ expectedUnit = r.unit, basisUnit = r.costUnit, qty = r.count, cutBp = 0 })
        if p then r.cost, r.profit = p.basisTotal, p.profit end
    end
    local bp = R.CutRateBp(house)
    local prices = R.Normalize(observations)
    if today then
        for _, o in ipairs(prices) do
            local age = today - o.day
            if age >= 0 and age < settings.merchantDays then
                local p = R.SellProjection({expectedUnit = o.copper, basisUnit = r.unit, qty = r.count, cutBp = bp})
                local net = p and R.Mul(p.netUnit, r.count)
                if net then
                    r.points[#r.points + 1] = { age = age, net = net }
                    if not r.high or net > r.high or (net == r.high and age < r.peakAge) then r.high, r.peakAge = net, age end
                    r.age = age
                    if age == 0 then
                        r.net, r.ask = net, R.Mul(o.copper, r.count)
                    end
                end
            end
        end
    end
    if r.lock then return r end
    local kind = VS.JunkKind(r, settings)
    if kind then junk(r, kind, settings)
    elseif r.rebound then r.warning = "rebound"
    elseif not r.net then r.warning = "stale"
    elseif r.net >= r.payout then r.warning = "market"
    elseif r.high > r.payout then r.warning = "peak"
    elseif #r.points < math.max(3, settings.minPoints) then r.warning = "sparse"
    elseif r.profit and r.profit > 0 then r.tab = "profit"
    else r.warning = "cost" end
    return r
end
