-- Pure ledger of postings and their results (spec: projected versus realized). The store is a plain table
-- kept in saved variables. Every money value comes from ns.Rules; sums only add what Rules returned.
-- Each posting has an owner (the character key, nil in records from before p12) and a finish day; unmatched sales
-- are kept per day and owner, so the finance view can filter by character and finish date.
local _, ns = ...
local R = ns.Rules
local Ledger = {}
ns.Ledger = Ledger
Ledger.__index = Ledger

Ledger.UNMATCHED_DAYS = 365

function Ledger.New(store)
    store.postings = store.postings or {}
    store.seen = store.seen or {}
    store.nextId = store.nextId or 1
    store.unmatched = store.unmatched or { count = 0, net = 0 }
    store.unmatchedDays = store.unmatchedDays or {}
    store.receipts = store.receipts or { total = 0, matched = 0, unmatched = 0 }
    store.closed = store.closed or {}
    return setmetatable({ s = store }, Ledger)
end

-- The stack's basis for Rules: the stored total (lots at their cost, the rest at the vendor price) as one unit of
-- one, or the older unit x qty.
local function basisArgs(p)
    if p.basisTotal ~= nil then return p.basisTotal, 1 end
    return p.basisUnit, p.qty
end
Ledger.BasisArgs = basisArgs

-- args: itemID, itemName, qty, buyout (or bid), basisTotal (the stack's exact basis; nil when unknown), basisUnit
-- (shown per item), lots (the reserved lot parts), deposit (nil when unknown), depositSource ("client" | "money" |
-- "estimate"), house, time, flip, owner. Returns the posting id.
function Ledger:Post(a)
    local s = self.s
    local cutBp = R.CutRateBp(a.house)
    local price = a.buyout or a.bid
    local bu, bq = basisArgs(a)
    local p = bq and R.PostingProjection({ buyoutTotal = price, basisUnit = bu, qty = bq, cutBp = cutBp })
    local id = s.nextId
    s.nextId = id + 1
    s.postings[#s.postings + 1] = { id = id, itemID = a.itemID, itemName = a.itemName, qty = a.qty,
        buyout = a.buyout, bid = a.bid, bidOnly = a.buyout == nil, basisUnit = a.basisUnit, basisTotal = a.basisTotal, lots = a.lots,
        acquiredTime = a.acquiredTime,
        deposit = a.deposit, depositSource = a.depositSource, house = a.house, time = a.time,
        market = a.market, strategy = a.strategy, flip = a.flip and true or nil, owner = a.owner, projected = p and p.profit or nil, status = "open" }
    return id
end

function Ledger:Find(id)
    for _, p in ipairs(self.s.postings) do if p.id == id then return p end end
end

-- The oldest open posting with the same item name and price (and quantity when the invoice gives one), of the
-- same owner when both are known.
local function match(self, sale)
    local isBuyout = R.Price(sale.buyout) ~= nil
    local key = isBuyout and sale.buyout or sale.bid
    if not R.Price(key) then return nil end
    for _, p in ipairs(self.s.postings) do
        local priceOk = isBuyout and ((p.buyout or p.bid) == key)
            or (not isBuyout and (p.bid == key or (p.bid == nil and p.buyout == key)))
        if p.status == "open" and p.itemName == sale.itemName and priceOk
            and (sale.qty == nil or sale.qty == p.qty) and (sale.owner == nil or p.owner == nil or p.owner == sale.owner) then
            return p
        end
    end
end

-- A sale from one confirmed mail collection (Core books each collected invoice once): bid, buyout, consignment as
-- the invoice gives them. A mailKey (older callers) still counts once. Every receipt is counted, matched or not, so
-- the audit can reconcile receipts with settlements. Returns the posting id, or nil (duplicate, or no matching
-- posting: shown apart as unmatched, per day).
function Ledger:Sale(a)
    if type(a) ~= "table" or not (R.IsCopper(a.bid) and R.IsCopper(a.consignment) and a.consignment <= a.bid) then
        return nil
    end
    local s = self.s
    if a.mailKey ~= nil then
        if s.seen[a.mailKey] then return nil end
        s.seen[a.mailKey] = true
    end
    local p = match(self, a)
    s.receipts.total = s.receipts.total + 1
    if p then s.receipts.matched = s.receipts.matched + 1 else s.receipts.unmatched = s.receipts.unmatched + 1 end
    if not p then
        local r = R.RealizedSale({ bid = a.bid, consignment = a.consignment, basisUnit = 0, qty = 1 })
        if r then
            s.unmatched.count = s.unmatched.count + 1
            s.unmatched.net = s.unmatched.net + r.net
            local day = a.time and R.Day(a.time)
            if day then
                local u = s.unmatchedDays
                u[#u + 1] = { day = day, owner = a.owner, net = r.net }
            end
        end
        return nil
    end
    p.status, p.soldTime, p.receipt = "sold", a.time, true
    p.salePrice, p.consignment = a.bid, a.consignment
    p.day = a.time and R.Day(a.time) or nil
    local bu, bq = basisArgs(p)
    local r = bu and R.RealizedSale({ bid = a.bid, consignment = a.consignment, basisUnit = bu, qty = bq })
    p.realized = r and r.profit or nil
    return p.id
end

-- One matched posting counts once regardless of stack size. Old records lack a market key.
function Ledger:GreyDemand(id, unit, today, market, owner, s)
    if not today or not market or not R.Price(unit) or not R.Price(s.greyAdvantage)
        or not R.Price(s.greySales) or not R.Price(s.greySaleDays) or not R.Price(s.greyWindow)
        or s.greySaleDays > s.greyWindow then return nil end
    local seen, days, count, n = {}, {}, 0, 0
    for _, p in ipairs(self.s.postings) do
        if p.itemID == id and p.status == "sold" and p.receipt == true and p.route ~= "vendor"
            and (p.market == market or (not p.market and owner and p.owner == owner)) then
            if not p.id or type(p.day) ~= "number" then return nil end
            if not seen[p.id] and p.day <= today and p.day > today - s.greyWindow then
                local sale = R.RealizedSale({bid=p.salePrice, consignment=p.consignment, basisUnit=unit, qty=p.qty})
                local threshold = R.Mul(s.greyAdvantage, p.qty)
                if not sale or not threshold then return nil end
                if sale.profit >= threshold then
                    seen[p.id], count = true, count + 1
                    if not days[p.day] then days[p.day], n = true, n + 1 end
                    if count >= s.greySales and n >= s.greySaleDays then return true end
                end
            end
        end
    end
    return false
end

-- Records a realized AH-to-Vendor flip sold directly to an NPC merchant (no mail invoice receipt).
-- Every copper number comes from ns.Rules (Rules.Mul and Rules.RealizedSale).
function Ledger:VendorSale(a)
    if type(a) ~= "table" or not (R.IsCopper(a.vendorUnit) and R.IsCopper(a.basisUnit) and R.IsCopper(a.qty) and a.qty >= 1) then
        return nil
    end
    local proceeds = R.Mul(a.vendorUnit, a.qty)
    if not proceeds then return nil end
    local r = R.RealizedSale({ bid = proceeds, consignment = 0, basisUnit = a.basisUnit, qty = a.qty })
    if not r then return nil end
    local s = self.s
    local id = s.nextId
    s.nextId = id + 1
    s.postings[#s.postings + 1] = {
        id = id,
        itemID = a.itemID,
        itemName = a.itemName,
        qty = a.qty,
        basisUnit = a.basisUnit,
        vendorUnit = a.vendorUnit, lots = a.lot and { { a.lot, a.qty } } or nil,
        acquiredTime = a.acquiredTime,
        time = a.time,
        soldTime = a.time,
        day = a.time and R.Day(a.time) or nil,
        flip = true,
        route = "vendor",
        owner = a.owner,
        projected = r.profit,
        realized = r.profit,
        status = "sold",
    }
    return id
end

-- An expired or cancelled auction: the deposit is lost (the purse was charged at posting, not again here). Only a
-- deposit the game gave (client or money) is a realized loss; an estimate leaves the result unknown.
function Ledger:Expire(id, time, reason)
    local p = self:Find(id)
    if not p or p.status ~= "open" then return end
    p.status, p.expired, p.returnReason, p.returnTime = "expired", true, reason, time
    p.day = time and R.Day(time) or nil
    local r = p.depositSource ~= "estimate" and R.RealizedExpiry(p.deposit) or nil
    p.realized = r and r.profit or nil
end

-- The deposit the game charged for a posting (from the purse change): replaces an estimate.
function Ledger:SetDeposit(id, deposit, source)
    local p = self:Find(id)
    if not (p and R.IsCopper(deposit)) then return end
    p.deposit, p.depositSource = deposit, source
    if p.status == "expired" then
        local r = R.RealizedExpiry(deposit)
        p.realized = r and r.profit or nil
    end
end

local function add(t, p)
    t.matched, t.projected, t.realized = t.matched + 1, t.projected + p.projected, t.realized + p.realized
end

-- filter (optional) = { owners = { [key] = true }, from = day, to = day }: finished postings of those owners that
-- finished in [from, to]. A record with no owner or no finish day cannot be placed: it is counted in
-- t.limited and left out of a filtered total. Open postings are counted regardless of the dates ("Open now").
-- matched/projected/realized are over postings that have both numbers; the flip part is the same for postings
-- that closed a SellThat flip. noNumber counts finished postings without a basis or deposit (left out).
function Ledger:Summary(filter)
    local t = { matched = 0, projected = 0, realized = 0, open = 0, noNumber = 0, limited = 0,
        unmatched = { count = self.s.unmatched.count, net = self.s.unmatched.net } }
    t.flip = { matched = 0, projected = 0, realized = 0, open = 0 }
    t.vendorFlip = { count = 0, realized = 0 }
    local function owned(owner) return not filter or not filter.owners or (owner ~= nil and filter.owners[owner]) end
    for _, p in ipairs(self.s.postings) do
        local f = p.flip and t.flip
        if p.status == "open" then
            if owned(p.owner) then
                t.open = t.open + 1
                if f then f.open = f.open + 1 end
            end
        elseif filter and (p.owner == nil or p.day == nil) then
            t.limited = t.limited + 1
        elseif owned(p.owner) and (not filter or ((not filter.from or p.day >= filter.from) and (not filter.to or p.day <= filter.to))) then
            if p.projected ~= nil and p.realized ~= nil then
                add(t, p)
                if f then add(f, p) end
                if p.route == "vendor" then
                    t.vendorFlip.count = t.vendorFlip.count + 1
                    t.vendorFlip.realized = t.vendorFlip.realized + p.realized
                end
            else
                t.noNumber = t.noNumber + 1
            end
        end
    end
    for _, c in ipairs(self.s.closed) do
        if owned(c.owner) and (not filter or ((not filter.from or c.day >= filter.from) and (not filter.to or c.day <= filter.to))) then
            t.matched, t.projected, t.realized, t.noNumber = t.matched + c.matched, t.projected + c.projected, t.realized + c.realized, t.noNumber + c.noNumber
            if c.flip then
                t.flip.matched, t.flip.projected, t.flip.realized = t.flip.matched + c.matched, t.flip.projected + c.projected, t.flip.realized + c.realized
            end
            if c.vendorCount and c.vendorCount > 0 then
                t.vendorFlip.count = t.vendorFlip.count + c.vendorCount
                t.vendorFlip.realized = t.vendorFlip.realized + (c.vendorRealized or 0)
            end
        end
    end
    if filter then
        t.unmatched = { count = 0, net = 0 }
        for _, u in ipairs(self.s.unmatchedDays) do
            if owned(u.owner) and (not filter.from or u.day >= filter.from) and (not filter.to or u.day <= filter.to) then
                t.unmatched.count, t.unmatched.net = t.unmatched.count + 1, t.unmatched.net + u.net
            end
        end
    end
    return t
end

-- The finished flip postings of Summary's filter, newest finish first: done = with a cost and a deposit (both
-- numbers known), incomplete = missing one of them. Records with no owner or finish day stay out of a filtered list
-- (Summary counts them in limited). Returns the stored postings; callers read them and never change them.
function Ledger:Finished(filter)
    local out = { done = {}, incomplete = {} }
    local function owned(owner) return not filter or not filter.owners or (owner ~= nil and filter.owners[owner]) end
    for _, p in ipairs(self.s.postings) do
        if p.flip and p.status ~= "open" and owned(p.owner) and p.day ~= nil and (not filter or not filter.from or p.day >= filter.from)
            and (not filter or not filter.to or p.day <= filter.to) then
            local list = (p.projected ~= nil and p.realized ~= nil) and out.done or out.incomplete
            list[#list + 1] = p
        end
    end
    local function newer(a, b) if a.day ~= b.day then return a.day > b.day end return a.id > b.id end
    table.sort(out.done, newer)
    table.sort(out.incomplete, newer)
    return out
end

-- Finished postings stay in detail for DETAIL_DAYS after they finish; then they fold into one total per finish day,
-- owner and flip flag (Summary adds them; Finished lists only the detail). Open postings always stay.
Ledger.DETAIL_DAYS = 90

-- Drops dated unmatched entries older than UNMATCHED_DAYS (the all-time count and net stay) and folds old finished
-- postings into daily totals, so the store does not grow for the lifetime of the account.
function Ledger:Prune(today)
    local u, kept = self.s.unmatchedDays, {}
    for _, e in ipairs(u) do if e.day >= today - Ledger.UNMATCHED_DAYS then kept[#kept + 1] = e end end
    self.s.unmatchedDays = kept
    local ps, keep, by = self.s.postings, {}, {}
    for _, c in ipairs(self.s.closed) do by[("%d|%s|%s"):format(c.day, tostring(c.owner), tostring(c.flip))] = c end
    for _, p in ipairs(ps) do
        if p.status ~= "open" and p.day and p.owner and p.day < today - Ledger.DETAIL_DAYS then
            local k = ("%d|%s|%s"):format(p.day, p.owner, tostring(p.flip or false))
            local c = by[k]
            if not c then
                c = { day = p.day, owner = p.owner, flip = p.flip or false, matched = 0, projected = 0, realized = 0, noNumber = 0, sold = 0 }
                by[k] = c
                self.s.closed[#self.s.closed + 1] = c
            end
            if p.projected ~= nil and p.realized ~= nil then
                c.matched, c.projected, c.realized = c.matched + 1, c.projected + p.projected, c.realized + p.realized
                if p.route == "vendor" then
                    c.vendorCount = (c.vendorCount or 0) + 1
                    c.vendorRealized = (c.vendorRealized or 0) + p.realized
                end
            else
                c.noNumber = c.noNumber + 1
            end
            if p.status == "sold" and p.receipt then c.sold = c.sold + 1 end
        else
            keep[#keep + 1] = p
        end
    end
    self.s.postings = keep
end

-- Own sales speed per item over the last days (Rules.SPEED_WINDOW_DAYS), from the postings that finished in it, of any
-- character: { [itemID] = { sold = units sold, soldPosts = postings sold, ended = postings that sold or expired } }.
-- An item with no finished posting is not in the table (no own data, never 0). Built once per sweep chunk; read-only.
function Ledger:SpeedIndex(today)
    local out = {}
    if not R.IsCopper(today) then return out end
    for _, p in ipairs(self.s.postings) do
        if (p.status == "sold" or p.status == "expired") and p.route ~= "vendor" and p.day and p.day <= today and p.day > today - R.SPEED_WINDOW_DAYS
            and p.itemID and R.IsCopper(p.qty) then
            local e = out[p.itemID]
            if not e then e = { sold = 0, soldPosts = 0, ended = 0 }; out[p.itemID] = e end
            e.ended = e.ended + 1
            if p.status == "sold" then
                e.sold = e.sold + p.qty
                e.soldPosts = e.soldPosts + 1
            end
        end
    end
    return out
end

-- Newest first: the last n postings.
function Ledger:Recent(n)
    local out, ps = {}, self.s.postings
    for i = #ps, math.max(1, #ps - n + 1), -1 do out[#out + 1] = ps[i] end
    return out
end

-- Per-item posting history for the report item inspector: counts, summed realized copper, win rate, deposit burn
-- (nil when any expiry deposit was unmeasured), average/median posting-to-sale time, and acquisition hold time.
function Ledger:ItemStats(itemID)
    if type(itemID) ~= "number" then return nil end
    local posts, sold, expired, open, realized, hasRealized, depositBurn = 0, 0, 0, 0, 0, false, 0
    local unmeasuredExpired, unmeasuredSold = 0, 0
    local durTotal, durCount, postDurs, holdDurs = 0, 0, {}, {}
    for _, p in ipairs(self.s.postings) do
        if p.itemID == itemID then
            posts = posts + 1
            if p.status == "sold" then
                sold = sold + 1
                if type(p.soldTime) == "number" and type(p.time) == "number" and p.soldTime >= p.time then
                    local dt = p.soldTime - p.time
                    durTotal = durTotal + dt
                    durCount = durCount + 1
                    postDurs[#postDurs + 1] = dt
                end
                if type(p.soldTime) == "number" and type(p.acquiredTime) == "number" and p.soldTime >= p.acquiredTime then
                    holdDurs[#holdDurs + 1] = p.soldTime - p.acquiredTime
                end
                if type(p.realized) ~= "number" then unmeasuredSold = unmeasuredSold + 1 end
            elseif p.status == "expired" then
                expired = expired + 1
                if type(p.realized) == "number" then
                    if p.realized < 0 then depositBurn = depositBurn + (-p.realized) end
                else
                    unmeasuredExpired = unmeasuredExpired + 1
                end
            else
                open = open + 1
            end
            if type(p.realized) == "number" then
                realized = realized + p.realized
                hasRealized = true
            end
        end
    end
    if posts == 0 then return nil end
    local ended = sold + expired
    local complete = unmeasuredExpired == 0 and unmeasuredSold == 0
    local avgHours = durCount > 0 and math.floor((durTotal / durCount) / 3600 + 0.5) or nil
    local medPostSec = #postDurs > 0 and R.Median(postDurs) or nil
    local medHoldSec = #holdDurs > 0 and R.Median(holdDurs) or nil
    local soldBp = ended > 0 and R.Mul(sold, 10000) or nil
    local winRateBp = soldBp and R.IDiv(soldBp, ended) or nil
    return {
        posts = posts,
        sold = sold,
        expired = expired,
        open = open,
        complete = complete,
        unmeasuredExpired = unmeasuredExpired,
        realized = (complete and hasRealized) and realized or nil,
        realizedKnown = hasRealized and realized or nil,
        depositBurn = unmeasuredExpired == 0 and depositBurn or nil,
        depositBurnKnown = depositBurn,
        winRateBp = winRateBp,
        avgSaleHours = avgHours,
        medianPostToSaleHours = medPostSec and R.IDiv(medPostSec, 3600) or nil,
        medianHoldHours = medHoldSec and R.IDiv(medHoldSec, 3600) or nil,
    }
end

-- Per-item realized performance leaderboard (ST-010): aggregates closed postings by itemID.
-- Acquisition basis is counted once on sold postings (never double-counted on expired relists), deposit burn is
-- tracked separately (nil when any expiry was unmeasured), and capital hold time uses lot acquisition time (nil when
-- unavailable; posting-to-sale time is kept separately). Incomplete items never rank as winners.
function Ledger:ItemPerformance(filter)
    local by = {}
    local function owned(owner) return not filter or not filter.owners or (owner ~= nil and filter.owners[owner]) end
    for _, p in ipairs(self.s.postings) do
        if (p.status == "sold" or p.status == "expired") and p.itemID and (not filter or not filter.resale or (p.flip and p.route ~= "vendor")) and owned(p.owner)
            and (not filter or (p.day ~= nil and (not filter.from or p.day >= filter.from) and (not filter.to or p.day <= filter.to))) then
            local e = by[p.itemID]
            if not e then
                e = { itemID = p.itemID, itemName = p.itemName, sold = 0, expired = 0, realized = 0, hasRealized = false,
                    unmeasuredSold = 0, unmeasuredExpired = 0, depositBurn = 0, soldBasis = 0, hasSoldBasis = false,
                    holds = {}, postDurs = {} }
                by[p.itemID] = e
            end
            if not e.itemName and p.itemName then e.itemName = p.itemName end
            if p.status == "sold" then
                e.sold = e.sold + 1
                if type(p.soldTime) == "number" and type(p.time) == "number" and p.soldTime >= p.time then
                    e.postDurs[#e.postDurs + 1] = p.soldTime - p.time
                end
                if type(p.soldTime) == "number" and type(p.acquiredTime) == "number" and p.soldTime >= p.acquiredTime then
                    e.holds[#e.holds + 1] = p.soldTime - p.acquiredTime
                end
                if type(p.realized) ~= "number" then e.unmeasuredSold = e.unmeasuredSold + 1 end
                local bu, bq = basisArgs(p)
                local b = (bu ~= nil and bq ~= nil) and R.Mul(bu, bq) or nil
                if b ~= nil then
                    e.soldBasis = e.soldBasis + b
                    e.hasSoldBasis = true
                end
            else
                e.expired = e.expired + 1
                if type(p.realized) == "number" then
                    if p.realized < 0 then e.depositBurn = e.depositBurn + (-p.realized) end
                else
                    e.unmeasuredExpired = e.unmeasuredExpired + 1
                end
            end
            if type(p.realized) == "number" then
                e.realized = e.realized + p.realized
                e.hasRealized = true
            end
        end
    end

    local items, winners, traps = {}, {}, {}
    for _, e in pairs(by) do
        local ended = e.sold + e.expired
        local complete = e.unmeasuredSold == 0 and e.unmeasuredExpired == 0
        -- Only use acquisition-to-collection hold time for aggregate daily RoC when every sold posting was timed.
        local holdComplete = e.sold > 0 and #e.holds == e.sold
        local medHoldSec = holdComplete and R.Median(e.holds) or nil
        local medPostSec = #e.postDurs > 0 and R.Median(e.postDurs) or nil
        local realized = (complete and e.hasRealized) and e.realized or nil
        local depositBurn = e.unmeasuredExpired == 0 and e.depositBurn or nil
        local soldBasis = e.hasSoldBasis and e.soldBasis or (e.sold == 0 and 0 or nil)
        local lr = (complete and realized ~= nil and soldBasis ~= nil and depositBurn ~= nil)
            and R.LedgerRoC({ realized = realized, soldBasis = soldBasis, depositBurn = depositBurn, holdSec = medHoldSec }) or nil
        local soldBp = ended > 0 and R.Mul(e.sold, 10000) or nil
        local row = {
            itemID = e.itemID,
            itemName = e.itemName,
            sold = e.sold,
            expired = e.expired,
            ended = ended,
            complete = complete,
            unmeasuredExpired = e.unmeasuredExpired,
            winRateBp = soldBp and R.IDiv(soldBp, ended) or nil,
            realized = realized,
            realizedKnown = e.hasRealized and e.realized or nil,
            depositBurn = depositBurn,
            depositBurnKnown = e.depositBurn,
            basisTotal = soldBasis,
            medianHoldSec = medHoldSec,
            medianHoldHours = medHoldSec and R.IDiv(medHoldSec, 3600) or nil,
            medianPostToSaleHours = medPostSec and R.IDiv(medPostSec, 3600) or nil,
            roiBp = lr and lr.roiBp or nil,
            rocPerDayBp = lr and lr.rocPerDayBp or nil,
        }
        items[#items + 1] = row
        if complete and realized ~= nil and realized > 0 then
            winners[#winners + 1] = row
        elseif (realized ~= nil and realized < 0) or (complete and e.depositBurn > 0 and (realized == nil or realized <= 0)) then
            traps[#traps + 1] = row
        end
    end

    table.sort(items, function(a, b)
        if (a.realized ~= nil) ~= (b.realized ~= nil) then return a.realized ~= nil end
        if a.realized ~= b.realized then return a.realized > b.realized end
        return a.itemID < b.itemID
    end)
    table.sort(winners, function(a, b)
        if (a.rocPerDayBp ~= nil) ~= (b.rocPerDayBp ~= nil) then return a.rocPerDayBp ~= nil end
        if a.rocPerDayBp ~= b.rocPerDayBp then return a.rocPerDayBp > b.rocPerDayBp end
        if a.realized ~= b.realized then return a.realized > b.realized end
        return a.itemID < b.itemID
    end)
    table.sort(traps, function(a, b)
        if (a.realized ~= nil) ~= (b.realized ~= nil) then return a.realized ~= nil end
        if a.realized ~= b.realized then return a.realized < b.realized end
        return a.itemID < b.itemID
    end)
    return { items = items, winners = winners, traps = traps }
end

-- Historical daily returns use completed AH flips only.
function Ledger:ResaleRates()
    local out = {}
    for _, item in ipairs(self:ItemPerformance({ resale = true }).items) do
        if item.complete and item.ended >= R.MIN_OWN_ENDED and item.rocPerDayBp then
            out[item.itemID] = item.rocPerDayBp
        end
    end
    return out
end

function Ledger:LoserIndex(minEnded)
    local need = minEnded or R.MIN_OWN_ENDED
    local perf = self:ItemPerformance()
    local out = {}
    for _, t in ipairs(perf.traps or {}) do
        if t.complete and t.ended >= need and t.realized ~= nil and t.realized < 0 then
            out[t.itemID] = true
        end
    end
    return out
end
