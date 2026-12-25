-- /st audit (graft from p03, on p12's money store): recomputes what the reports show from the stored records and
-- lists every mismatch. Pure Lua, run on demand in chunks (G1.8): Audit.Start only notes the characters; Step(job, n)
-- visits at most about n records (days, raw events, postings, lots) and keeps cursors between calls, so a busy
-- character's week of events or a long ledger is spread over frames. Never runs at login or on the refresh path.
local _, ns = ...
local R, M, L = ns.Rules, ns.Money, ns.L
local Audit = {}
ns.Audit = Audit

-- data = { money = money store, ledger = ledger store, lots = lots, today = day }.
function Audit.Start(data)
    local job = { checks = 0, problems = {}, data = data, keys = {}, ci = 1, phase = "days", pi = 1, li = 1,
        sold = 0 }
    for key in pairs(data.money and data.money.chars or {}) do job.keys[#job.keys + 1] = key end
    table.sort(job.keys)
    return job
end

local function check(job, ok, text)
    job.checks = job.checks + 1
    if not ok then job.problems[#job.problems + 1] = text end
end

local function dayUnit(job, key, c, day, prev)
    local d = c.days[day]
    local net, change = M.DayNet(d)
    check(job, net == change, (L["%s day %d: sources add up to %d, the purse changed by %d"]):format(key, day, net, change))
    if prev then
        check(job, d.o == c.days[prev].c, (L["%s day %d: starts at %d, the day before closed at %d"]):format(key, day, d.o, c.days[prev].c))
    end
end

-- Stored day totals against the raw events for every day of the retained raw window, for the union of the sources
-- either side names (a stored total with no event, an event with no stored total, or a missing debit all show).
-- Days moved from an earlier build (m) have no raw events and are left out.
local function rawCheck(job, key, c)
    local from = job.data.today - M.RAW_DAYS
    for day, d in pairs(c.days) do
        if day >= from and not d.m then
            local sums, names = job.sums[day] or {}, {}
            for src in pairs(sums) do names[src] = true end
            for src in pairs(d.i) do names[src] = true end
            for src in pairs(d.p) do names[src] = true end
            for src in pairs(names) do
                local stored = (d.i[src] or 0) - (d.p[src] or 0)
                local v = sums[src] or 0
                check(job, stored == v, (L["%s day %d %s: events add up to %d, the day total is %d"]):format(key, day, src, v, stored))
                check(job, (d.i[src] or 0) == (job.recv[day] and job.recv[day][src] or 0)
                    and (d.p[src] or 0) == (job.paid[day] and job.paid[day][src] or 0),
                    (L["%s day %d %s: received or paid differs from its events"]):format(key, day, src))
            end
        end
    end
end

local function postingUnit(job, p)
    local bu, bq = ns.Ledger.BasisArgs(p)
    if p.route == "vendor" then
        local proceeds = p.vendorUnit and p.qty and R.Mul(p.vendorUnit, p.qty) or nil
        local r = (proceeds and bu and bq) and R.RealizedSale({ bid = proceeds, consignment = 0, basisUnit = bu, qty = bq }) or nil
        check(job, (r and r.profit) == p.projected, (L["posting %d: stored projection %s, recomputed %s"]):format(p.id,
            tostring(p.projected), tostring(r and r.profit)))
        check(job, (r and r.profit) == p.realized, (L["posting %d: stored loss %s, recomputed %s"]):format(p.id,
            tostring(p.realized), tostring(r and r.profit)))
        return
    end
    local proj = bq and R.PostingProjection({ buyoutTotal = p.buyout or p.bid, basisUnit = bu, qty = bq,
        cutBp = (R.CutRateBp(p.house)) })
    check(job, (proj and proj.profit) == p.projected, (L["posting %d: stored projection %s, recomputed %s"]):format(p.id,
        tostring(p.projected), tostring(proj and proj.profit)))
    if p.status ~= "open" and p.expired then
        local r = p.depositSource ~= "estimate" and R.RealizedExpiry(p.deposit) or nil
        check(job, (r and r.profit) == p.realized, (L["posting %d: stored loss %s, recomputed %s"]):format(p.id, tostring(p.realized), tostring(r and r.profit)))
    end
    if p.status == "sold" and p.receipt then job.sold = job.sold + 1 end
end

-- Every committed receipt is either a settled posting or an unmatched sale, and no settled posting lacks a receipt.
local function totalsUnit(job)
    local ledger = job.data.ledger
    local rc = ledger and ledger.receipts
    if rc then
        local closed = 0
        for _, c in ipairs(ledger.closed or {}) do closed = closed + (c.sold or 0) end
        check(job, rc.matched + rc.unmatched == rc.total, (L["%d receipts, %d settled and %d unmatched"]):format(rc.total, rc.matched, rc.unmatched))
        check(job, job.sold + closed == rc.matched, (L["%d sales are counted from %d invoices"]):format(job.sold + closed, rc.matched))
    end
end

-- Does about n units of work. Returns true when the audit is complete.
function Audit.Step(job, n)
    local budget = n
    local money = job.data.money
    while budget > 0 and not job.done do
        local key = job.keys[job.ci]
        local c = key and money.chars[key]
        if c and job.phase == "days" then
            local days = {}
            for day in pairs(c.days) do days[#days + 1] = day end
            table.sort(days)
            job.days, job.di, job.phase = days, 1, "day"
            budget = budget - math.max(1, math.ceil(#days / 10))
        elseif c and job.phase == "day" then
            local last = math.min(#job.days, job.di + budget - 1)
            for i = job.di, last do dayUnit(job, key, c, job.days[i], job.days[i - 1]) end
            budget = budget - (last - job.di + 1)
            job.di = last + 1
            if job.di > #job.days then job.phase, job.ei, job.sums, job.recv, job.paid = "raw", 1, {}, {}, {} end
        elseif c and job.phase == "raw" then
            local from = job.data.today - M.RAW_DAYS
            local last = math.min(#c.ev, job.ei + budget - 1)
            for i = job.ei, last do
                local e = c.ev[i]
                local day = R.Day(e.t)
                if day and day >= from then
                    job.sums[day] = job.sums[day] or {}
                    job.sums[day][e.s] = (job.sums[day][e.s] or 0) + e.a
                    local side = e.a > 0 and job.recv or job.paid
                    side[day] = side[day] or {}
                    side[day][e.s] = (side[day][e.s] or 0) + (e.a > 0 and e.a or -e.a)
                end
            end
            budget = budget - math.max(1, last - job.ei + 1)
            job.ei = last + 1
            if job.ei > #c.ev then
                rawCheck(job, key, c)
                job.ci, job.phase, job.sums, job.recv, job.paid = job.ci + 1, "days", nil, nil, nil
            end
        elseif not c and job.ci <= #job.keys then
            job.ci = job.ci + 1
        else
            local postings = job.data.ledger and job.data.ledger.postings or {}
            local lots = job.data.lots or {}
            if job.pi <= #postings then
                local last = math.min(#postings, job.pi + budget - 1)
                for i = job.pi, last do postingUnit(job, postings[i]) end
                budget = budget - (last - job.pi + 1)
                job.pi = last + 1
            elseif job.li <= #lots then
                local last = math.min(#lots, job.li + budget - 1)
                for i = job.li, last do
                    check(job, lots[i].qty >= 0, (L["lot %d has %d items left"]):format(i, lots[i].qty))
                end
                budget = budget - (last - job.li + 1)
                job.li = last + 1
            else
                totalsUnit(job)
                job.done = true
            end
        end
    end
    return job.done or false
end
