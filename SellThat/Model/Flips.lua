-- Pure flip model: the per-scan budget, the plan of what to buy and purchase lots (the cost basis of bought
-- items). Every number comes from ns.Rules; F.Mul, F.UnitCeil and F.Budget are thin wrappers kept for callers.
local _, ns = ...
local R = ns.Rules
local F = {}
ns.Flips = F

-- unit × qty in copper (Rules.Mul); nil when unknown or too large.
function F.Mul(unit, qty)
    return (R.Mul(unit, qty))
end

-- Cost per unit of a purchase, rounded UP so a recorded cost is never below what was paid.
function F.UnitCeil(total, qty)
    return (R.UnitCeil(total, qty))
end

-- floor(gold × bp / 10000), bp clamped to 0..10000 (Rules.Share). nil when gold is unknown.
function F.Budget(gold, bp)
    return (R.Share(gold, bp))
end

-- "12g 5s 3c", "12g", "5" (gold), "50s" to copper; nil when it does not parse.
function F.ParseMoney(text)
    if type(text) ~= "string" then return nil end
    local total, seen = 0, false
    local rest = text:lower():gsub("%s+", "")
    if rest == "" then return nil end
    local pos = 1
    while pos <= #rest do
        local n, unit, e = rest:match("^(%d+)([gsc]?)()", pos)
        if not n then return nil end
        local mult = ({ g = 10000, s = 100, c = 1 })[unit == "" and "g" or unit]
        local part = F.Mul(mult, tonumber(n))
        if not part or not R.IsCopper(total + part) then return nil end
        total, seen, pos = total + part, true, e
    end
    return seen and total or nil
end

-- The player's budget for one scan: a share of the gold carried, or a copper setting that never exceeds the gold
-- carried. The second value says why the setting was not used as it is: "purse" (the gold carried is lower) or
-- "unknown" (the gold is unknown, so the setting stands). No multiplication here: the purse is Rules.Share at 100%.
function F.ScanBudget(settings, gold)
    if settings.budgetCopper == nil then return F.Budget(gold, settings.budgetBp) end
    local purse = F.Budget(gold, 10000)
    if purse == nil then return settings.budgetCopper, "unknown" end
    if purse < settings.budgetCopper then return purse, "purse" end
    return settings.budgetCopper
end

-- Zero-risk instant vendor flips first (highest profit, then riskBp, then itemID), then steady bulk sellers
-- (spec "Profit per gold at risk" + ST-004 RoC/day): strict lexicographic total order (transitive for mixed velocity data).
function F.RiskBetter(a, b)
    local av, bv = a.route == "vendor", b.route == "vendor"
    if av ~= bv then return av end
    if av then
        local ap, bp = a.profit or 0, b.profit or 0
        if ap ~= bp then return ap > bp end
        if (a.riskBp ~= nil) ~= (b.riskBp ~= nil) then return a.riskBp ~= nil end
        if a.riskBp ~= b.riskBp then return a.riskBp > b.riskBp end
        return a.itemID < b.itemID
    end
    if (a.rocDayBp ~= nil) ~= (b.rocDayBp ~= nil) then return a.rocDayBp ~= nil end
    if a.rocDayBp ~= b.rocDayBp then return a.rocDayBp > b.rocDayBp end
    if (a.riskBp ~= nil) ~= (b.riskBp ~= nil) then return a.riskBp ~= nil end
    if a.riskBp ~= b.riskBp then return a.riskBp > b.riskBp end
    return a.itemID < b.itemID
end

-- The qualifying flip rows in buying order: scored rows (and vendor flips) by F.RiskBetter, then the unscored rows as
-- they came. A sort: build it once per sweep (Core keeps the result), never on a bag refresh.
function F.RiskOrder(rows)
    local scored, rest = {}, {}
    for _, r in ipairs(rows) do
        if r.kind == "flip" and r.qualifies and R.Price(r.buyUnit) then
            if r.route == "vendor" or r.rocDayBp ~= nil or r.riskBp ~= nil then scored[#scored + 1] = r else rest[#rest + 1] = r end
        end
    end
    table.sort(scored, F.RiskBetter)
    for _, r in ipairs(rest) do scored[#scored + 1] = r end
    return scored
end

-- Picks what to buy from the qualifying flip rows (steady bulk sellers first, F.RiskBetter), never spending more than
-- `budget`. Enforces Rules.PositionSize (20% single-item concentration cap, liquidity cap, and held-lot deduction) on
-- market/rising routes, and caps unverified-demand rows to 1 unit.
-- Returns { picks = { {itemID, qty, cost, profit, marginBp, riskBp, partial, unverifiedDemand} }, spent, budget, skipped = n, reason }.
function F.Plan(rows, budget, th, presorted, opts)
    local plan = { picks = {}, spent = 0, budget = budget, skipped = 0 }
    if budget == nil then plan.reason = "unknown gold"; return plan end
    local left = budget
    local useCap = not (opts and opts.noPositionCap)
    local heldByItem = opts and opts.heldByItem
    for _, r in ipairs(presorted and rows or F.RiskOrder(rows)) do
        if r.kind == "flip" and r.qualifies and R.Price(r.buyUnit) then
            local qty, partial = r.planQty or r.qty, false
            if r.unverifiedDemand and qty > 1 then qty, partial = 1, true end
            if useCap and r.route ~= "vendor" then
                local ps = R.PositionSize({
                    budget = budget,
                    buyUnit = r.buyUnit,
                    maxShareBp = opts and opts.maxShareBp or R.DEFAULT_MAX_SHARE_BP,
                    soldPerDayMilli = r.speed and r.speed.soldPerDayMilli,
                    outside = r.speed and r.speed.source == "outside",
                    maxDaysSupply = opts and opts.maxDaysSupply or R.DEFAULT_MAX_DAYS_SUPPLY,
                    maxQty = r.unverifiedDemand and 1 or nil,
                })
                if ps then
                    local held = (heldByItem and heldByItem[r.itemID]) or 0
                    local allowed = math.max(0, ps.qty - held)
                    if allowed < qty then qty, partial = allowed, true end
                end
            end
            local affordable = R.IDiv(left, r.buyUnit)
            if r.route == "vendor" then affordable = R.VendorQty(qty, r.lots, affordable) end
            if affordable < qty then qty, partial = affordable, true end
            local p
            -- A reduced lot leaves competing units at the purchase price.
            if qty >= 1 and (not r.clearQty or qty >= r.clearQty) then
                if qty == (r.planQty or r.qty) and (qty == r.qty or r.scoredQty == qty) then
                    p = r
                else
                    p = ns.Engine.PlannedFlip(r, qty, th)
                end
            end
            if p then
                plan.picks[#plan.picks + 1] = { itemID = r.itemID, qty = qty, buyUnit = r.buyUnit, cost = p.basisTotal,
                    sellUnit = r.sellUnit, cutBp = r.cutBp, nextPrice = r.nextPrice, lowQty = r.lowQty,
                    profit = p.profit, marginBp = p.marginBp, riskBp = p.riskBp, rocDayBp = p.rocDayBp,
                    unitProfit = r.route == "vendor" and R.IDiv(p.profit,qty) or nil, estimated = r.estimated,
                    depositBurn = p.depositBurn, partial = partial, route = r.route, strategy = r.strategy,
                    unverifiedDemand = r.unverifiedDemand or false }
                left, plan.spent = left - p.basisTotal, plan.spent + p.basisTotal
            else
                plan.skipped = plan.skipped + 1
            end
        end
    end
    return plan
end

-- Total units currently held (free in bags + reserved on open postings) per itemID for owner.
function F.HeldByItem(lots, owner)
    local out = {}
    if type(lots) ~= "table" then return out end
    for _, l in ipairs(lots) do
        if l.qty and l.qty > 0 and (owner == nil or l.owner == nil or l.owner == owner) then
            out[l.itemID] = (out[l.itemID] or 0) + l.qty
        end
    end
    return out
end

-- Lots: purchases kept as the cost basis of bought items, in a plain list kept in saved variables.
-- lot = { id, itemID, qty (units still held or on an open posting), reserved (units on open postings), unit, time
-- (when the purchase was made; nil when the buy was never seen), flip, owner (character key; nil in records from
-- before p12), source ("invoice" | "manual") }. A post reserves units, a return releases them, a sale retires them.
-- A lot with an owner serves only that character; an ownerless (old) lot serves any character.
F.LOT_MAX_AGE = 365 * 86400 -- seconds an unreserved lot is kept; units still held keep their basis for a year

local function free(l) return l.qty - (l.reserved or 0) end
local function serves(l, itemID, owner)
    return l.itemID == itemID and (owner == nil or l.owner == nil or l.owner == owner)
end

function F.AddLot(lots, lot)
    if not (type(lot.qty) == "number" and lot.qty >= 1) or not R.Price(lot.unit) then return false end
    lots.seq = (lots.seq or 0) + 1
    lots[#lots + 1] = { id = lots.seq, itemID = lot.itemID, qty = lot.qty, unit = lot.unit, time = lot.time,
        flip = lot.flip and true or nil, route = lot.route, strategy = lot.strategy, owner = lot.owner, source = lot.source or "invoice" }
    return true
end

-- Free (unreserved) units of tagged AH-to-Vendor flip lots held by owner for itemID.
function F.VendorFlipQty(lots, itemID, owner)
    if type(lots) ~= "table" or itemID == nil then return 0 end
    local qty = 0
    for _, l in ipairs(lots) do
        if l.route == "vendor" and serves(l, itemID, owner) and free(l) > 0 then
            qty = qty + free(l)
        end
    end
    return qty
end

-- The purchase unit price to use as cost basis for an item: the highest unit among the free units of its lots (never
-- understates the cost), the quantity those lots cover, whether any is a flip, the time of the newest lot (nil when
-- no lot has a time) and the source of the lot that gives the unit. nil when none.
function F.Basis(lots, itemID, owner)
    local unit, qty, flip, time, source
    for _, l in ipairs(lots) do
        if serves(l, itemID, owner) and free(l) > 0 then
            if not unit or l.unit > unit then unit, source = l.unit, l.source or "invoice" end
            if l.time and (not time or l.time > time) then time = l.time end
            qty, flip = (qty or 0) + free(l), flip or l.flip
        end
    end
    return unit, qty, flip, time, source
end

-- Reserves up to qty free units from the oldest lots of the item (a post). Returns { qty, cost (exact copper of
-- the covered units, nil when too large), flip, parts = { { lot id, n } } }.
function F.Reserve(lots, itemID, qty, owner)
    local took = { qty = 0, cost = 0, parts = {} }
    local oldestTime, allTimed = nil, true
    for _, l in ipairs(lots) do
        if serves(l, itemID, owner) and free(l) > 0 and took.qty < qty then
            local strategy = l.strategy or "unknown"
            if took.qty == 0 then took.strategy = strategy
            elseif took.strategy ~= strategy then took.strategy = "unknown" end
            local n = math.min(free(l), qty - took.qty)
            if not l.id then lots.seq = (lots.seq or 0) + 1; l.id = lots.seq end -- an old lot gets an id when first used
            l.reserved, took.qty = (l.reserved or 0) + n, took.qty + n
            local c = R.Mul(l.unit, n)
            took.cost = (took.cost and c and R.IsCopper(took.cost + c)) and (took.cost + c) or nil
            took.flip = took.flip or l.flip
            if type(l.time) == "number" then
                if not oldestTime or l.time < oldestTime then oldestTime = l.time end
            else
                allTimed = false
            end
            took.parts[#took.parts + 1] = { l.id, n }
        end
    end
    if took.qty ~= qty then took.strategy = nil end
    if took.qty == qty and allTimed and oldestTime ~= nil then took.acquiredTime = oldestTime end
    return took
end

local function each(lots, parts, fn)
    for _, part in ipairs(parts or {}) do
        for _, l in ipairs(lots) do
            if l.id == part[1] then fn(l, part[2]); break end
        end
    end
end

-- A returned posting (expired or cancelled): its units are free again, with their basis.
function F.Release(lots, parts)
    each(lots, parts, function(l, n) l.reserved = math.max(0, (l.reserved or 0) - n) end)
end

-- A sold posting: its units are gone.
function F.Retire(lots, parts)
    each(lots, parts, function(l, n)
        l.reserved = math.max(0, (l.reserved or 0) - n)
        l.qty = math.max(0, l.qty - n)
    end)
end

-- Old name kept for callers: reserve and retire at once.
function F.Consume(lots, itemID, qty, owner)
    local took = F.Reserve(lots, itemID, qty, owner)
    F.Retire(lots, took.parts)
    took.unit = nil
    for _, part in ipairs(took.parts) do
        for _, l in ipairs(lots) do if l.id == part[1] and (not took.unit or l.unit > took.unit) then took.unit = l.unit end end
    end
    return took
end

-- Total basis of a stack of qty: the covered units at their lot cost, the rest at the vendor price. nil when unknown.
function F.StackBasis(took, qty, vendorUnit)
    local rest = qty - (took and took.qty or 0)
    local covered = took and took.qty > 0 and took.cost or (rest == qty and 0 or nil)
    if covered == nil then return nil end
    if rest <= 0 then return covered end
    local unit = R.Basis(nil, vendorUnit)
    local restCost = unit and R.Mul(unit, rest)
    if not restCost or not R.IsCopper(covered + restCost) then return nil end
    return covered + restCost
end

-- Units and exact cost of the lots still held (free or on a posting) by some characters (owners = { [key] = true },
-- nil for all). Ownerless lots are counted apart in legacyQty, never in a character's total.
function F.Outstanding(lots, owners)
    local qty, cost, legacy = 0, 0, 0
    for _, l in ipairs(lots) do
        if l.qty > 0 then
            if l.owner == nil and owners then
                legacy = legacy + l.qty
            elseif not owners or owners[l.owner] then
                local c = R.Mul(l.unit, l.qty)
                if c and cost and R.IsCopper(cost + c) then
                    qty, cost = qty + l.qty, cost + c
                else
                    qty, cost = qty + l.qty, nil
                end
            end
        end
    end
    return qty, cost, legacy
end

-- Reduces excess free (unreserved) units of a character's lots when bag quantity drops below free lots (e.g.
-- items vendored at a merchant). Never touches reserved units (posted on AH), other characters, or legacy lots.
-- When preferVendor is true, trims tagged route == "vendor" lots before non-vendor lots.
-- Returns total units trimmed and a list of trimmed slices { itemID, qty, unit, route, flip, time }.
function F.Reconcile(lots, bagsByItem, owner, preferVendor)
    if not (type(lots) == "table" and type(bagsByItem) == "table" and owner) then return 0, {} end
    local freeByItem = {}
    for _, l in ipairs(lots) do
        if l.owner == owner and free(l) > 0 then
            freeByItem[l.itemID] = (freeByItem[l.itemID] or 0) + free(l)
        end
    end
    local dropByItem = {}
    for itemID, total in pairs(freeByItem) do
        local drop = total - (bagsByItem[itemID] or 0)
        if drop > 0 then dropByItem[itemID] = drop end
    end
    local removed, trimmed = 0, {}
    if next(dropByItem) == nil then return 0, trimmed end
    local function pass(onlyVendor)
        for _, l in ipairs(lots) do
            local matchRoute = (onlyVendor == nil) or (onlyVendor and l.route == "vendor") or (not onlyVendor and l.route ~= "vendor")
            local drop = matchRoute and dropByItem[l.itemID] or nil
            if drop and drop > 0 and l.owner == owner and free(l) > 0 then
                local n = math.min(free(l), drop)
                l.qty = l.qty - n
                dropByItem[l.itemID] = drop - n
                removed = removed + n
                trimmed[#trimmed + 1] = { lot = l.id, itemID = l.itemID, qty = n, unit = l.unit, route = l.route, flip = l.flip, time = l.time, source = l.source }
            end
        end
    end
    if preferVendor then
        pass(true)
        pass(false)
    else
        pass(nil)
    end
    return removed, trimmed
end

-- Drops used-up lots and unreserved lots older than LOT_MAX_AGE (seconds).
function F.Prune(lots, now)
    for i = #lots, 1, -1 do
        local l = lots[i]
        if l.qty <= 0 or ((l.reserved or 0) == 0 and l.time and now and now - l.time > F.LOT_MAX_AGE) then table.remove(lots, i) end
    end
end
