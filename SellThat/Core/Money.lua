-- Money watch (G3): turns PLAYER_MONEY into one money record with its source. The context comes from the
-- adapter (which windows are open) and from evidence the player's own actions leave for a short time (a repair,
-- a post, a bid or buyout, a taken seller invoice, a quest turned in). Evidence is used only by a change of the
-- balance (a PLAYER_MONEY that reads no change keeps it), and each piece explains one change at most. Seller
-- invoices queue: several taken before one update are reconciled together. The work per PLAYER_MONEY is O(1)
-- (G1.5): no refresh of the opportunity model, one debounced redraw of a visible finance view.
local _, ns = ...
local A, R, M = ns.Adapter, ns.Rules, ns.Money
local W = { WINDOW = 10, QUEST_WINDOW = 1, LOOT_WINDOW = 0.25, INVOICE_MAX = 20, pending = {}, invoices = {} }
ns.MoneyWatch = W

-- Records evidence of the player's action: kind "repair" | "post" | "buy" | "invoice" | "quest".
function W.Evidence(kind, data)
    if ns.CheckThat then ns.CheckThat.Probe(kind) end
    local now = A.Clock() or 0
    if kind == "invoice" then
        local q = W.invoices
        q[#q + 1] = { at = now, data = data }
        if #q > W.INVOICE_MAX then table.remove(q, 1) end
        return
    end
    W.pending[kind] = { at = now, data = data or true }
end

-- The evidence that is still fresh, without using it up.
local function fresh()
    local now, out, invs = A.Clock() or 0, {}, {}
    for kind, e in pairs(W.pending) do
        local limit = kind == "quest" and W.QUEST_WINDOW or W.WINDOW
        if now - e.at <= limit then out[kind] = e.data end
    end
    local kept = {}
    for _, e in ipairs(W.invoices) do
        if now - e.at <= W.WINDOW and type(e.data) == "table" then kept[#kept + 1] = e; invs[#invs + 1] = e.data end
    end
    W.invoices = kept
    return out, invs
end

-- A money read that cannot be recorded writes one debug line per reason per session.
local skipped = {}
local function skip(reason)
    if skipped[reason] then return end
    skipped[reason] = true
    ns.Log.Record("money", "not recorded: " .. reason)
end

local function why(key, balance, now)
    if not key then return "no character key" end
    if not R.IsCopper(balance) then return "unknown balance" end
    if not R.Day(now) then return "unknown time" end
end

local function who()
    local key = A.CharKey()
    return key, A.PlayerName(), A.RealmName()
end

-- Auto-loot can close twice without LOOT_OPENED. One close can explain at most
-- one change, and only when the client also announces money loot.
local loot, closedAt
local function clearLoot() loot, closedAt = nil, nil end
local function recentClose(now)
    return closedAt and now and now >= closedAt and now - closedAt <= W.LOOT_WINDOW
end
A.OnEvent("LOOT_READY", clearLoot)
A.OnEvent("LOOT_OPENED", clearLoot)
A.OnEvent("LOOT_CLOSED", function()
    local now = A.Clock()
    if now and not recentClose(now) then closedAt, loot = now, {} end
end)
A.OnEvent("CHAT_MSG_MONEY", function()
    if not loot or not recentClose(A.Clock()) then return end
    if not loot.receipt then loot.notified = true; return end
    local pending = loot
    loot = nil
    if M.ConfirmLoot(pending.char, pending.receipt) then
        if ns.CheckThat then ns.CheckThat.Report("money.source", "loot") end
        if ns.View then ns.View.MoneyChanged() end
    end
end)

-- Login or reload: the balance read starts or continues coverage (a difference from the last known balance is a
-- gap, never income), then old raw events are compacted to daily totals.
function W.Login()
    clearLoot()
    if not (ns.db and ns.db.money) then return end
    local key, name, realm = who()
    local now, balance = ns.Core.Now(), A.Money()
    local reason = why(key, balance, now)
    if reason then return skip(reason) end
    M.Observe(ns.db.money, key, name, realm, now, balance)
    M.Compact(ns.db.money, ns.Core.Today())
    W.day = ns.Core.Today()
end

function W.OnMoney()
    if not (ns.db and ns.db.money) then return end
    local key = A.CharKey()
    local balance, now = A.Money(), ns.Core.Now()
    local reason = why(key, balance, now)
    if reason then loot = nil; return skip(reason) end
    local c = ns.db.money.chars[key]
    if not c or c.bal == nil then W.Login(); return end
    local delta = balance - c.bal
    if delta == 0 then -- nothing happened yet: the evidence waits for the real change
        M.Record(ns.db.money, key, now, balance, {})
        return
    end
    if ns.CheckThat then ns.CheckThat.Probe("PLAYER_MONEY", delta > 0 and "gain" or "loss") end
    local ev, invs = fresh()
    local repairMode = A.InRepairMode()
    local ctx = { open = A.MoneyContexts(), repair = ev.repair, post = ev.post, buy = ev.buy, quest = ev.quest,
        invoices = #invs > 0 and invs or nil, repairMode = repairMode == true, repairUnknown = repairMode == nil }
    if loot then
        if not recentClose(A.Clock()) or loot.receipt or delta < 0 or next(ctx.open)
            or next(ev) or ctx.invoices or ctx.repairMode then
            loot = nil
        elseif loot.notified then
            ctx.open.loot = true
            loot = nil
        end
    end
    local parts, used = M.Attribute(delta, ctx)
    -- use up only the pending evidence that explained this change, and only the invoices it reconciled
    local srcToPending = { repair = "repair", ahFee = "post", ahBuy = "buy", quest = "quest" }
    for _, part in ipairs(parts) do
        local k = srcToPending[part[1]]
        if k then W.pending[k] = nil end
    end
    if used then
        local kept = {}
        for i, e in ipairs(W.invoices) do if not used[i] then kept[#kept + 1] = e end end
        W.invoices = kept
    end
    M.Record(ns.db.money, key, now, balance, parts)
    if loot then loot.char, loot.receipt = c, c.ev[#c.ev] end
    if W.day ~= R.Day(now) then M.Compact(ns.db.money, R.Day(now)); W.day = R.Day(now) end
    if ev.post and delta < 0 and parts[1] and parts[1][1] == "ahFee" and #parts == 1 then
        ns.Core.OnDepositPaid(-delta)
    end
    if ns.CheckThat then ns.CheckThat.Report("money.source", parts[1] and parts[1][1] or "none") end
    ns.Core.BudgetChanged()
    if ns.View then ns.View.MoneyChanged() end
end

A.OnEvent("PLAYER_MONEY", function() W.OnMoney() end)
-- No read at PLAYER_LOGOUT: WoW Forever answers GetMoney with 0 there (run 4, 2026-12-08), which recorded the whole
-- balance as a loss and the next login as a gain. PLAYER_MONEY records every change; the login read covers the rest.
A.OnEvent("QUEST_TURNED_IN", function() W.Evidence("quest") end)
A.OnEvent("PLAYER_LOGIN", function()
    if ns.state.moneyHooks then return end -- hooked once per session (a second login event must not double the buys)
    ns.state.moneyHooks = A.HookMoneyActions(function(kind, data)
        W.Evidence(kind)
        if kind == "buy" and data then ns.Core.OnBuy(data) end
    end)
end)
