-- Pure smart-cancel model (ST-008): evaluates active owned auctions against live market prices and robust trends
-- using Rules.ShouldCancel. Pure Lua (no game globals). Only cancels when relisting beats waiting after lost + repost deposits.
local _, ns = ...
local R = ns.Rules
local C = {}
ns.Cancel = C

-- owned = list of { auctionID (Forever) or index (Era), itemID, itemName, qty, unitPrice, buyoutTotal, deposit (optional), hours (optional) }
-- ctx = { today, house, prices (itemID -> obs), market (itemID -> current unit price, optional override),
--         vendor (itemID -> vendorUnit), basis (itemID -> { unit, source }), settings }
-- Returns { cancel = { ... }, keep = { ... }, unknown = { ... } } sorted by netAfterDeposits descending.
function C.Evaluate(owned, ctx)
    local out = { cancel = {}, keep = {}, unknown = {} }
    if type(owned) ~= "table" or type(ctx) ~= "table" then return out end
    local s = ctx.settings or {}
    local cutBp = R.CutRateBp(ctx.house)
    local hours = s.postHours or 24
    local goal = s.minProfit or R.DEFAULTS.minProfit

    for _, a in ipairs(owned) do
        local id = a.itemID
        local qty = a.qty or 1
        local myUnit = a.unitPrice
        if not myUnit and R.Price(a.buyoutTotal) and R.IsCopper(qty) and qty >= 1 then
            myUnit = R.IDiv(a.buyoutTotal, qty)
        end
        local obs = id and ctx.prices and ctx.prices[id] or nil
        -- Prefer live market override; when ctx.requireLiveMarket is true, do not cancel on stale scan minimum.
        local mkt = (id and ctx.market and ctx.market[id])
            or ((not ctx.requireLiveMarket) and obs and R.Current(obs, ctx.today, 0))
            or nil
        local trend = obs and R.RobustTrend(obs, ctx.today, s.windowDays or 14, s.minPoints or R.TREND_MIN_DAYS) or nil
        local vUnit = id and ctx.vendor and ctx.vendor[id] or nil
        local basisUnit = a.basisUnit
        if basisUnit == nil and ctx.basis ~= nil and not a.basisAmbiguous then
            local bInfo = id and ctx.basis[id] or nil
            basisUnit = R.Basis(bInfo and bInfo.unit, vUnit)
        end
        local repostDep = R.DepositEstimate({ vendorUnit = vUnit, qty = qty, hours = a.hours or hours, house = ctx.house })
        local lostDep = a.deposit ~= nil and a.deposit or repostDep

        local res, why = R.ShouldCancel({
            myUnit = myUnit,
            marketUnit = mkt,
            trend = trend,
            basisUnit = basisUnit,
            qty = qty,
            goal = goal,
            vendorUnit = vUnit,
            cutBp = cutBp,
            lostDeposit = lostDep,
            repostDeposit = repostDep,
            priorBurn = (id and ctx.priorBurn and ctx.priorBurn[id]) or a.priorBurn,
            cancelsUsed = (id and ctx.cancelsUsed and ctx.cancelsUsed[id]) or a.cancelsUsed,
            maxCancels = ctx.maxCancels or s.maxCancelsPerDay,
            minUndercutBp = ctx.minUndercutBp or s.minUndercutBp,
            competitorDepth = (id and ctx.competitorDepth and ctx.competitorDepth[id]) or a.competitorDepth,
            minDepth = ctx.minDepth or s.minCancelDepth,
        })
        local entry = {
            auctionID = a.auctionID,
            index = a.index,
            itemID = id,
            itemName = a.itemName,
            qty = qty,
            myUnit = myUnit,
            marketUnit = mkt,
            trendUnit = trend,
            action = res and res.action or nil,
            reason = res and res.reason or why,
            suggestedUnit = res and res.suggestedUnit or nil,
            suggestedTotal = res and res.suggestedTotal or nil,
            netAfterDeposits = res and res.netAfterDeposits or nil,
            depositCost = res and res.depositCost or nil,
        }
        if res and res.action == "cancel" then
            out.cancel[#out.cancel + 1] = entry
        elseif res and res.action == "keep" then
            out.keep[#out.keep + 1] = entry
        else
            out.unknown[#out.unknown + 1] = entry
        end
    end

    table.sort(out.cancel, function(a, b)
        if a.netAfterDeposits ~= b.netAfterDeposits then return a.netAfterDeposits > b.netAfterDeposits end
        return (a.itemID or 0) < (b.itemID or 0)
    end)
    return out
end
