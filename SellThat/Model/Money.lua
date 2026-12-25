-- Gold by source (docs/guardrails.md G3). Pure Lua: the adapter feeds it game-given copper and the context the game
-- shows at that moment; nothing here asks the game anything.
--
-- store.chars[key] = { name, realm, bal = last known balance,
--     days = { [day] = { o = balance the day started from, c = close, u = change seen with no event (a gap, never
--                        income), i = { [source] = copper received }, p = { [source] = copper paid } } },
--     ev = { { t = time, s = source, a = signed copper }, ... } }   -- raw events, the last RAW_DAYS days only
-- Each day: sum over sources of (i - p) + u == c - o, exactly (the audit and the property test check it).
-- After RAW_DAYS days only the daily totals per source stay (G1.7); after KEEP_DAYS the day goes.
-- Only addition and subtraction of copper the game gave.
local _, ns = ...
local R = ns.Rules
local M = { RAW_DAYS = 7, KEEP_DAYS = 365 }
ns.Money = M

-- Sources in display order. "ahFee" is deposits and cuts: deposits paid and the cut are paid, a returned deposit
-- is received.
M.SOURCES = { "quest", "ahSale", "ahBuy", "ahFee", "vendorSale", "vendorBuy", "loot", "mail", "repair", "flight",
    "training", "other" }

function M.New(store)
    store.chars = store.chars or {}
    return store
end

local function char(store, key, name, realm)
    local c = store.chars[key]
    if not c then
        c = { name = name, realm = realm, days = {}, ev = {} }
        store.chars[key] = c
    end
    if name then c.name = name end
    if realm then c.realm = realm end
    return c
end

local function dayOf(c, day, start)
    local d = c.days[day]
    if not d then
        d = { o = start, c = start, u = 0, i = {}, p = {} }
        c.days[day] = d
    end
    return d
end

-- A balance read with no money event: login, reload, a new day. The first read of a character starts its
-- coverage (no income). A later read that differs from the last known balance is a gap: recorded as u, never as
-- a source. Returns the gap (0 when none), or nil when the read is unknown.
function M.Observe(store, key, name, realm, now, balance)
    if not (R.IsCopper(balance) and type(key) == "string") then return nil end
    local day = R.Day(now)
    if not day then return nil end
    local c = char(store, key, name, realm)
    local d = dayOf(c, day, c.bal or balance)
    local gap = c.bal and (balance - c.bal) or 0
    d.u, d.c, c.bal = d.u + gap, balance, balance
    return gap
end

-- Which source a money change comes from, given what the game showed at that moment.
-- delta: signed copper (new balance - last known). ctx = { open = { merchant, mail, trade, loot, ah, taxi,
-- trainer = true/false }, quest = true (QUEST_TURNED_IN in the same frame), repair = true (the player asked for a
-- repair), post = true (the player posted an auction), buy = true (the player bid or bought),
-- invoice = { bid, consignment, deposit } (a seller invoice whose money the player took), invoices = a list of them
-- (taken before this change), repairMode = true (the repair cursor is on), repairUnknown = true (the client cannot
-- tell whether the repair cursor is on) }. A missing cut or deposit never becomes 0: the change goes to Other.
-- Returns parts { { source, signed copper }, ... } whose amounts add up to delta exactly. One context or
-- none; two or more at once go to "other", as does any change the context does not explain.
function M.Attribute(delta, ctx)
    if not R.IsSignedInt(delta) or delta == 0 then return {} end
    ctx = ctx or {}
    local open = ctx.open or {}
    local contexts = {}
    for _, k in ipairs({ "merchant", "mail", "trade", "loot", "ah", "taxi", "trainer" }) do
        if open[k] then contexts[#contexts + 1] = k end
    end
    if ctx.quest then contexts[#contexts + 1] = "quest" end
    local function only(source) return { { source, delta } } end
    if #contexts ~= 1 then return only("other") end
    local k, gain = contexts[1], delta > 0
    if k == "quest" then return only(gain and "quest" or "other") end
    if k == "merchant" then
        if gain then return only("vendorSale") end
        if ctx.repair or ctx.repairMode then return only("repair") end
        if ctx.repairUnknown then return only("other") end -- a repair or a purchase: the game did not say which
        return only("vendorBuy")
    end
    if k == "mail" then
        local invs = gain and (ctx.invoices or (ctx.invoice and { ctx.invoice })) or nil
        if invs and #invs > 0 then
            -- All pending invoices together, a FIFO prefix of them, or one of them, must reconcile exactly with the change,
            -- each with its bid, cut and deposit all measured. The second result lists the invoices used.
            local function split(list)
                local parts, sum, sale, cut, dep = {}, 0, 0, 0, 0
                for _, inv in ipairs(list) do
                    if not (R.IsCopper(inv.bid) and R.IsCopper(inv.consignment) and R.IsCopper(inv.deposit)) then return nil end
                    sale, cut, dep = sale + inv.bid, cut + inv.consignment, dep + inv.deposit
                end
                sum = sale + dep - cut
                if sum ~= delta then return nil end
                if sale > 0 then parts[#parts + 1] = { "ahSale", sale } end
                if cut > 0 then parts[#parts + 1] = { "ahFee", -cut } end
                if dep > 0 then parts[#parts + 1] = { "ahFee", dep } end
                return parts
            end
            for m = #invs, 2, -1 do
                local sub = {}
                for i = 1, m do sub[i] = invs[i] end
                local pref = split(sub)
                if pref then
                    local used = {}
                    for i = 1, m do used[i] = true end
                    return pref, used
                end
            end
            for i, inv in ipairs(invs) do
                local one = split({ inv })
                if one then return one, { [i] = true } end
            end
            return only("other")
        end
        return only("mail")
    end
    if k == "trade" then return only("mail") end
    if k == "loot" then return only(gain and "loot" or "other") end
    if k == "ah" then
        if gain then return only("other") end
        if ctx.post and not ctx.buy then return only("ahFee") end
        if ctx.buy and not ctx.post then return only("ahBuy") end
        return only("other")
    end
    if k == "taxi" then return only(gain and "other" or "flight") end
    if k == "trainer" then return only(gain and "other" or "training") end
    return only("other")
end

-- Records a money change: the new balance and the parts from Attribute. O(parts). The first record of a
-- character (no known balance) only starts its coverage. Returns the delta recorded, or nil.
function M.Record(store, key, now, balance, parts)
    local c = store.chars[key]
    local day = R.Day(now)
    if not (c and R.IsCopper(balance) and day) then return nil end
    if c.bal == nil then M.Observe(store, key, nil, nil, now, balance); return 0 end
    local delta = balance - c.bal
    local d = dayOf(c, day, c.bal)
    local sum = 0
    for _, part in ipairs(parts or {}) do
        local src, amt = part[1], part[2]
        if amt > 0 then
            d.i[src] = (d.i[src] or 0) + amt
            c.ev[#c.ev + 1] = { t = now, s = src, a = amt }
            sum = sum + amt
        elseif amt < 0 then
            d.p[src] = (d.p[src] or 0) - amt
            c.ev[#c.ev + 1] = { t = now, s = src, a = amt }
            sum = sum + amt
        end
    end
    if sum ~= delta then -- parts that do not explain the change: the rest is "other" (never lost)
        local rest = delta - sum
        if rest > 0 then d.i.other = (d.i.other or 0) + rest else d.p.other = (d.p.other or 0) - rest end
        c.ev[#c.ev + 1] = { t = now, s = "other", a = rest }
    end
    d.c, c.bal = balance, balance
    return delta
end

-- A money-loot notification may follow PLAYER_MONEY. Move only the same, still-latest
-- receipt, on its original day. Never replay the balance change.
function M.ConfirmLoot(c, receipt)
    if not receipt or c.ev[#c.ev] ~= receipt or receipt.s ~= "other" or receipt.a <= 0 then return false end
    local d = c.days[R.Day(receipt.t)]
    if not d or (d.i.other or 0) < receipt.a then return false end
    d.i.other = d.i.other > receipt.a and d.i.other - receipt.a or nil
    d.i.loot = (d.i.loot or 0) + receipt.a
    receipt.s = "loot"
    return true
end

-- Drops raw events older than RAW_DAYS (their daily totals stay) and days older than KEEP_DAYS. Cost: the raw
-- events of the last days, never a replay.
function M.Compact(store, today)
    if not today then return end
    for _, c in pairs(store.chars) do
        local cut, first = today - M.RAW_DAYS, 1
        while c.ev[first] and R.Day(c.ev[first].t) < cut do first = first + 1 end
        if first > 1 then
            local kept = {}
            for i = first, #c.ev do kept[#kept + 1] = c.ev[i] end
            c.ev = kept
        end
        for day in pairs(c.days) do if day < today - M.KEEP_DAYS then c.days[day] = nil end end
    end
end

-- Net copper of a day record (sum over sources), and the day's observed change.
function M.DayNet(d)
    local net = 0
    for _, v in pairs(d.i) do net = net + v end
    for _, v in pairs(d.p) do net = net - v end
    return net, d.c - d.o - d.u
end
