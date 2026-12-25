-- Local decision history. The ledger remains the only source of realized amounts.
local _, ns = ...
local R = ns.Rules
local T = { HOURS = { 1, 6, 24, 48 }, LIMIT = 500 }
ns.Trades = T

-- The caller holds the previous event in memory. Never bridge a reload or an AFK gap.
function T.Activity(db, prev, owner, now)
    if not owner or not R.IsCopper(now) then return end
    local day = R.Day(now)
    local sessions = db.sessions
    if not sessions then sessions = {}; db.sessions = sessions end
    local s = sessions[#sessions]
    if s and prev == s.last and s.owner == owner and s.day == day and now >= prev and now - prev <= 120 then
        s.last = now
    else
        sessions[#sessions + 1] = { owner = owner, day = day, first = now, last = now }
        if #sessions > 1000 then db.trimDay = math.max(db.trimDay or 0, table.remove(sessions, 1).day) end
    end
    return now
end

-- A compacted ledger no longer has individual deposit losses. Drop those
-- decision records instead of showing an incomplete lifecycle as a win.
function T.Prune(db, cutoff)
    for i = #db, 1, -1 do
        if R.Day(db[i].time) < cutoff then table.remove(db, i) end
    end
end

function T.Find(db, id)
    if not id then return end
    for i = #db, 1, -1 do if db[i].id == id then return db[i] end end
end

-- Repaints never reset a deadline. A later deliberate Find can supersede a list search.
function T.Record(db, p, owner, market, now, action)
    if not (owner and R.IsCopper(now) and p and R.Price(p.itemID) and R.Price(p.qty)
        and R.Price(p.buyUnit) and R.Price(p.sellUnit)) then return end
    for i = #db, 1, -1 do
        local s = db[i]
        if s.owner == owner and s.market == market and s.itemID == p.itemID and s.route == p.route then
            if now >= s.time and now - s.time < 3600 and s.qty == p.qty and s.buyUnit == p.buyUnit
                and s.target == p.sellUnit and s.nextPrice == p.nextPrice and s.profit == p.profit
                and s.strategy == (p.strategy or p.route) and s.lowQty == p.lowQty then
                if not action then return s.id end
                if not s.buys then
                    if not s.action or action == "find" or (s.action == "auto" and action == "list") then
                        s.action, s.acted = action, now
                    end
                    return s.id
                end
            end
            break
        end
    end
    if #db >= T.LIMIT then
        local drop
        for i, s in ipairs(db) do
            if not s.buys and (not drop or not s.action) then drop = i; if not s.action then break end end
        end
        if not action and (not drop or db[drop].action) then return end
        local old = table.remove(db, drop or 1)
        if old.buys then db.trimDay = R.Day(now) end
    end
    db.seq = (db.seq or 0) + 1
    local bp = p.route == "vendor" and 0 or p.cutBp
    db[#db + 1] = { id = db.seq, itemID = p.itemID, owner = owner, market = market, time = now,
        action = action, acted = action and now, route = p.route, strategy = p.strategy or p.route,
        qty = p.qty, buyUnit = p.buyUnit, target = p.sellUnit, lowQty = p.lowQty, nextPrice = p.nextPrice,
        cutBp = bp, cutUnit = R.CutCeil(p.sellUnit, bp), burn = p.route == "vendor" and 0 or p.depositBurn, profit = p.profit,
        marginBp = p.marginBp, unverifiedDemand = p.unverifiedDemand or nil, checks = {} }
    return db.seq
end

-- One direct quote per window. Never backfill earlier windows from a later price.
local function window(s, owner, market, now)
    if not now or s.owner ~= owner or s.market ~= market or s.route == "vendor" then return end
    local age = now - s.time
    if age >= 72 * 3600 then return end
    for i = #T.HOURS, 1, -1 do
        local h = T.HOURS[i]
        if age >= h * 3600 then return not s.checks[h] and h or nil end
    end
end

function T.Due(db, owner, market, now)
    local ids = {}
    for _, s in ipairs(db or {}) do
        if window(s, owner, market, now) then ids[#ids + 1] = s.itemID end
    end
    return ids
end

function T.Observe(db, owner, market, now, id, price, issue)
    for _, s in ipairs(db or {}) do
        if s.itemID == id then
            local h = window(s, owner, market, now)
            if h and issue then
                s.rejected = s.rejected or {}
                s.rejected[h] = issue
            elseif h then
                s.checks[h] = { time = now, price = price, verified = true }
                if s.rejected then s.rejected[h] = nil end
            end
        end
    end
end

-- Join FIFO parts to their original recommendation. Mixed postings have no exact
-- split of proceeds or fees. Keep the links, but never allocate their results.
function T.Results(db, postings, lots, owners, from, to, now, player, bags)
    local out = { seconds = 0, net = 0, finished = 0, rows = {}, details = {}, mixed = 0, gaps = {}, unmatched = 0, via = {} }
    local function within(day) return day and day >= from and day <= to end
    for _, a in ipairs(db.sessions or {}) do
        if owners[a.owner] and within(a.day) then out.seconds = out.seconds + a.last - a.first end
    end
    local byLot = {}
    for _, s in ipairs(db) do
        if owners[s.owner] then
            local d = { signal = s, events = {}, qty = 0, sold = 0, net = 0, held = 0, stock = 0 }
            out.details[#out.details + 1] = d
            for _, b in ipairs(s.buys or {}) do
                byLot[b.lot] = d
                if within(R.Day(s.time)) then
                    local via = b.source == "manual" and "manual" or b.via or "uncertain"
                    out.via[via] = (out.via[via] or 0) + 1
                end
                d.qty = d.qty + b.qty
                if not b.time then d.noTime = true
                elseif not d.first or b.time < d.first then d.first = b.time end
            end
        end
    end
    local free = {}
    for _, l in ipairs(lots) do
        if bags and l.owner == player and owners[l.owner] and l.itemID then
            free[l.itemID] = (free[l.itemID] or 0) + l.qty - (l.reserved or 0)
        end
        local d = byLot[l.id]
        if d and l.owner == d.signal.owner and (not l.itemID or l.itemID == d.signal.itemID) then
            d.stock = d.stock + l.qty
            local cost = R.Mul(l.unit, l.qty)
            if cost and d.held then d.held = d.held + cost else d.held = nil end
        elseif owners[l.owner] then
            out.unmatched = out.unmatched + l.qty
        end
    end
    for id, n in pairs(free) do
        local gap = n - (bags[id] or 0)
        if gap > 0 then out.gaps[id] = gap end
    end
    for _, p in ipairs(postings) do
        local matched, units, links, mixed = nil, 0, {}, false
        for _, part in ipairs(p.lots or {}) do
            local d = byLot[part[1]]
            if d and d.signal.owner == p.owner and d.signal.itemID == p.itemID then
                if not links[d] then
                    links[d] = true
                    d.events[#d.events + 1] = p
                end
                if matched and matched ~= d then mixed = true end
                matched, units = d, units + part[2]
                if p.status == "sold" then
                    d.sold = d.sold + part[2]
                    if p.soldTime then d.last = math.max(d.last or 0, p.soldTime) end
                end
            end
        end
        if matched and p.status ~= "open" then
            if units ~= p.qty or mixed or p.realized == nil then
                for d in pairs(links) do d.incomplete = true end
                if within(p.day) then out.mixed = out.mixed + 1 end
            else
                local d = matched
                d.net = d.net + p.realized
                if within(p.day) then
                    out.net, out.finished = out.net + p.realized, out.finished + 1
                end
            end
        end
    end
    if out.finished > 0 and out.mixed == 0 and (not db.trimDay or from > db.trimDay) then
        out.hourly = R.TradingHourly(out.net, out.seconds)
    end
    for _, d in ipairs(out.details) do
        local s = d.signal
        d.missing = math.max(0, d.qty - d.sold - d.stock)
        if d.qty ~= d.sold + d.stock or not d.held or (s.owner == player and d.stock > 0 and out.gaps[s.itemID]) then
            d.incomplete, d.held = true, nil
            if within(R.Day(s.time)) then out.hourly = nil end
        end
        if within(R.Day(s.time)) then
            local key = s.route == "vendor" and "vendor" or s.strategy == "market" and "unknown" or s.strategy
            local t = out.rows[key] or { count = 0, bought = 0, qty = 0, sold = 0, closed = 0, wins = 0,
                net = 0, held = 0, timed = 0, elapsed = 0, checked = 0, coverage = {}, hit = 0, missed = 0, compared = 0, expected = 0, actual = 0 }
            out.rows[key] = t
            t.count = t.count + 1
            if s.route ~= "vendor" then
                local checked, hit = false, false
                for _, h in ipairs(T.HOURS) do
                    local c = s.checks[h]
                    local v = t.coverage[h] or { due = 0, seen = 0 }
                    t.coverage[h] = v
                    if c or (now and now - s.time >= h * 3600) then v.due = v.due + 1 end
                    if c and c.verified then
                        v.seen, checked = v.seen + 1, true
                        if c.price and c.price >= s.target then hit = true end
                    end
                end
                if checked then t.checked = t.checked + 1 end
                if hit then
                    t.hit = t.hit + 1
                    if d.qty == 0 then t.missed = t.missed + 1 end
                end
            end
            if d.qty > 0 then
                t.bought = t.bought + 1
                t.qty, t.sold = t.qty + d.qty, t.sold + d.sold
                if d.held and t.held then t.held = t.held + d.held else t.held = nil end
                if d.incomplete then
                    t.incomplete = true
                    t.missing = (t.missing or 0) + d.missing
                else
                    t.net = t.net + d.net
                    if d.sold == d.qty then
                        t.closed = t.closed + 1
                        if d.net > 0 then t.wins = t.wins + 1 end
                        if d.qty == s.qty and s.profit then
                            t.compared, t.expected, t.actual = t.compared + 1, t.expected + s.profit, t.actual + d.net
                        end
                        if not d.noTime and d.last and d.first and d.last >= d.first then
                            t.timed, t.elapsed = t.timed + 1, t.elapsed + d.last - d.first
                        end
                    end
                end
            end
        end
    end
    for _, t in pairs(out.rows) do
        t.winRate, t.soldRate = R.ObservedRateBp(t.wins, t.closed), R.ObservedRateBp(t.sold, t.qty)
        if t.incomplete then t.net, t.winRate = nil, nil end
        if t.timed > 0 then t.hold = R.IDiv(t.elapsed, t.timed) end
    end
    return out
end
