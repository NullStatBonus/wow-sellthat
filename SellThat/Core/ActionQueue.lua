-- One-button / scroll-wheel action queue button (ST-007) + smart cancel & express mailbox runner (ST-008, ST-011).
-- ToS guarantee: every protected action runs strictly inside a direct player hardware-event click on SellThatActionBtn.
local _, ns = ...
local A, L, Fmt = ns.Adapter, ns.L, ns.Format
local Runner = { cancelled = {}, cancelCounts = {}, cancelBurn = {}, buyVisited = {}, CANCEL_TTL = 5 }
ns.ActionRunner = Runner

local function cancelKey(e)
    if e.auctionID ~= nil then return "id:" .. tostring(e.auctionID) end
    if e.index ~= nil then return "idx:" .. tostring(e.index) end
    return nil
end

function Runner.MailList()
    local n = A.InboxCount()
    if not (n and n > 0) then return { queue = {}, summary = { total = 0, sales = 0, purchases = 0, expired = 0, pendingGold = 0 } } end
    local inflight = {}
    for _, t in ipairs(ns.Core and ns.Core.takes or {}) do
        if t.index then inflight[t.index] = true end
    end
    local mails = {}
    for i = 1, n do
        if not inflight[i] then
            local m = A.InboxMail(i)
            if m then mails[#mails + 1] = m end
        end
    end
    return ns.MailQueue.Build(mails)
end

-- Matches an owned auction to its open ledger posting to recover its exact recorded cost basis (never falling back
-- to vendor price when the player posted their whole purchased stack). Leaves ambiguous matches nil (unknown).
local function matchedPostingBasis(o, owner)
    local ps = ns.ledger and ns.ledger.s and ns.ledger.s.postings
    if type(ps) ~= "table" then return nil end
    local hit, count = nil, 0
    for _, p in ipairs(ps) do
        if p.status == "open" and p.itemID == o.itemID and p.qty == o.qty
            and (owner == nil or p.owner == nil or p.owner == owner)
            and (o.buyoutTotal == nil or p.buyout == o.buyoutTotal) then
            hit, count = p, count + 1
        end
    end
    if count == 1 and hit and hit.basisUnit ~= nil then return hit.basisUnit end
    return nil
end

function Runner.CancelEval()
    local rawOwned = A.OwnedAuctions()
    if #rawOwned == 0 then return { cancel = {}, keep = {}, unknown = {} } end
    local now = A.Clock() or 0
    local owned = {}
    for _, o in ipairs(rawOwned) do
        local ck = cancelKey(o)
        local t = ck and Runner.cancelled[ck]
        if t and now - t < Runner.CANCEL_TTL then
            -- Skip auctions already requested for cancellation while awaiting server confirmation.
        else
            if ck then Runner.cancelled[ck] = nil end
            owned[#owned + 1] = o
        end
    end
    if #owned == 0 then return { cancel = {}, keep = {}, unknown = {} } end
    local s = ns.Core.Settings()
    local today = ns.Core.Today()
    local prices, vendor, compDepth = {}, {}, {}
    local owner = A.CharKey()
    local livePrice = ns.Core and ns.Core.liveMinPrice or nil
    local liveMinQty = ns.Core and ns.Core.liveMinQty or nil
    for _, o in ipairs(owned) do
        local id = o.itemID
        o.basisUnit = matchedPostingBasis(o, owner)
        if id and not prices[id] then
            prices[id] = ns.Core.PriceObs(id)
            vendor[id] = A.CachedSellPrice(id)
            if liveMinQty and liveMinQty[id] then compDepth[id] = liveMinQty[id] end
        end
    end
    local dayCounts = (today and Runner.cancelCounts[today]) or nil
    local dayBurn = (today and Runner.cancelBurn[today]) or nil
    return ns.Cancel.Evaluate(owned, {
        today = today,
        house = ns.Core.House(s),
        prices = prices,
        market = livePrice,
        vendor = vendor,
        basis = nil,
        cancelsUsed = dayCounts,
        priorBurn = dayBurn,
        competitorDepth = compDepth,
        settings = s,
    })
end

function Runner.NextBuy()
    local plan = ns.Core.EnsurePlan()
    if not (plan and plan.picks and #plan.picks > 0) then return nil end
    local sig = ns.Core.PlanSignature and ns.Core.PlanSignature() or ""
    if Runner.buyPlanSig ~= sig then
        Runner.buyPlanSig = sig
        Runner.buyVisited = {}
    end
    for _, pick in ipairs(plan.picks) do
        if not Runner.buyVisited[pick.itemID] then
            return { itemID = pick.itemID, qty = pick.qty, pick = pick }
        end
    end
    -- All picks visited once; cycle back to the top pick.
    Runner.buyVisited = {}
    local pick = plan.picks[1]
    return { itemID = pick.itemID, qty = pick.qty, pick = pick }
end

function Runner.MerchantList()
    local v = ns.Merchant and ns.Merchant.visit
    if not v or v.job or v.pending or not v.tabs.profit then
        return {queue={}, summary={total=0,flips=0,better=0}}
    end
    -- Limit the shortcut to reviewed slots. Dispatch repeats all live checks.
    local eligible = {}
    for _,r in ipairs(v.groups.profit) do
        eligible[r.bag] = eligible[r.bag] or {}
        eligible[r.bag][r.slot] = r.itemID
    end
    local bags = A.BagStacks()
    for _,stack in ipairs(bags) do
        for _,spot in ipairs(stack.spots) do
            local slots = eligible[spot.bag]
            if not slots or slots[spot.slot] ~= stack.itemID then spot.locked = true end
        end
    end
    return ns.VendorSell.Build({
        bags = bags,
        lots = ns.db and ns.db.lots,
        owner = A.CharKey(),
        rows = ns.rows,
        ignored = ns.db and ns.db.ignored,
        includeVendorBetter = ns.Core.Settings().sellVendorBetter == true,
    })
end

function Runner.Step()
    if ns.CheckThat and ns.CheckThat.FoundationActive() then return L["Trading is paused during the foundation test."] end
    local s = ns.Core and ns.Core.Settings and ns.Core.Settings() or {}
    local atMail = s.auctionsEnabled ~= false and A.MailOpen()
    local atMerchant = s.vendorsEnabled ~= false and A.MerchantOpen and A.MerchantOpen() or false
    local atAH = ns.Core.AtAH()
    local mailQ = atMail and Runner.MailList() or nil
    local merchQ = atMerchant and Runner.MerchantList() or nil
    local cancelEval = (atAH and s.skipCancels ~= true) and Runner.CancelEval() or nil
    local act = ns.ActionQueue.Next({
        atMail = atMail,
        mailNext = mailQ and mailQ.queue[1] or nil,
        atMerchant = atMerchant,
        merchantNext = merchQ and merchQ.queue[1] or nil,
        atAH = atAH,
        cancelNext = cancelEval and cancelEval.cancel[1] or nil,
        sellNext = atAH and ns.Core.NextUnstagedSell() or nil,
        buyNext = atAH and Runner.NextBuy() or nil,
    })
    if not act then
        return L["Nothing queued right now. Open the auction house or mailbox."]
    end
    if act.kind == "mail" then
        local e = act.entry
        if A.CollectMail(e.index, e.kind) then
            return L["Collected auction mail: %s."]:format(e.itemName or L["The item"])
        end
        return L["Could not collect mail. Try clicking the mailbox item directly."]
    elseif act.kind == "vendor" then
        if ns.Merchant.Shortcut(act.entry) then return end
        return L["Could not sell to vendor. Sell the item directly."]
    elseif act.kind == "cancel" then
        local e = act.entry
        if A.CancelOwnedAuction(e) then
            local ck = cancelKey(e)
            if ck then Runner.cancelled[ck] = A.Clock() or 0 end
            local today = ns.Core and ns.Core.Today and ns.Core.Today()
            if today and e.itemID then
                Runner.cancelCounts[today] = Runner.cancelCounts[today] or {}
                Runner.cancelCounts[today][e.itemID] = (Runner.cancelCounts[today][e.itemID] or 0) + 1
                if type(e.depositCost) == "number" and e.depositCost > 0 then
                    Runner.cancelBurn[today] = Runner.cancelBurn[today] or {}
                    Runner.cancelBurn[today][e.itemID] = (Runner.cancelBurn[today][e.itemID] or 0) + e.depositCost
                end
            end
            return L["Cancelled undercut auction: %s. Relist at %s."]:format(
                e.itemName or ns.Core.ItemName(e.itemID) or L["The item"],
                Fmt.Coins(e.suggestedUnit))
        end
        return L["Could not cancel the auction. Cancel it from the Auctions tab."]
    elseif act.kind == "sell" then
        return ns.Report.Sell(act.entry)
    elseif act.kind == "buy" then
        if act.entry and act.entry.itemID then Runner.buyVisited[act.entry.itemID] = true end
        return ns.Report.Buy(act.entry)
    end
end

function Runner.Init()
    if Runner.button then return Runner.button end
    local parent = A.Resolve("UIParent")
    local b = A.CreateFrame("Button", "SellThatActionBtn", parent)
    if b and b.SetScript then
        b:SetScript("OnClick", function()
            local msg = Runner.Step()
            if msg then A.Print(msg, true) end
        end)
    end
    Runner.button = b
    return b
end

A.OnEvent("PLAYER_LOGIN", function() Runner.Init() end)
A.OnEvent("AUCTION_HOUSE_CLOSED", function()
    Runner.cancelled = {}
    Runner.buyVisited = {}
end)
