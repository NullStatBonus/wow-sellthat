-- Pure opportunity engine (scoring contract). Every number comes from ns.Rules; this file only chooses which
-- rule to call and records why a row has no number. Rows: sell (bags) and flip (scan), best profit first.
local _, ns = ...
local R = ns.Rules
local E = {}
ns.Engine = E

local function thresholds(s)
    return { minProfit = s.minProfit, minMarginBp = s.minMarginBp }
end

-- current, age, trend, info for one item's observations; or nil and the reason. The trend is the robust trend
-- (Rules.RobustTrend: outlier days dropped, needs minPoints kept days); it is nil with too few kept days, and info
-- (kept days, spread) is still there when any day was seen.
local function prices(obs, today, s)
    local cur, age = R.Current(obs, today, s.maxAgeDays)
    if not cur then return nil, age end
    local trend, a, b = R.RobustTrend(obs, today, s.windowDays, s.minPoints)
    if trend then return cur, age, trend, a end
    return cur, age, nil, b
end

local function sellRow(b, snap, s, cutBp, worst)
    local row = { itemID = b.itemID, kind = "sell", qty = b.qty, spot = b.spot, qualifies = false, provisional = false,
        worstCaseHouse = worst, bought = b.purchaseUnit ~= nil, currentIgnored = false }
    local cur, age, trend, info = prices(snap.prices[b.itemID], snap.today, s)
    if not cur then row.reason = age; return row end
    -- Only a complete search of today that saw this price can prove a bait.
    local past, units = nil, nil
    if age == 0 then past, units = R.SkipBait(snap.depth and snap.depth[b.itemID], cur) end
    if past then row.baitUnit, row.baitUnits, cur = cur, units, past end
    row.age, row.currentUnit, row.trendUnit = age, cur, trend
    row.spreadBp, row.volatile = info and info.spreadBp, info and R.IsVolatile(info.spreadBp) or false
    if info then
        row.keptDays, row.loUnit, row.hiUnit, row.confWindow = info.kept, info.lo, info.hi, s.windowDays
    end
    -- A bought stack: a current price not newer than the purchase day is ignored (Rules.ExpectedUnit).
    local purchaseDay = b.purchaseUnit ~= nil and b.purchaseDay or nil
    local expected, provisional, ignored = R.ExpectedUnit(cur, trend, snap.today - age, purchaseDay)
    row.currentIgnored = ignored or false
    if not expected then row.reason = provisional; return row end
    row.provisional = provisional
    local basis, source = R.Basis(b.purchaseUnit, b.vendorUnit)
    if not basis then row.reason = source; return row end
    local p, perr = R.SellProjection({ expectedUnit = expected, basisUnit = basis, basisSource = source,
        qty = b.qty, cutBp = cutBp, vendorUnit = b.vendorUnit })
    if not p then row.reason = perr; return row end
    row.profit, row.marginBp, row.expectedUnit, row.basisUnit = p.profit, p.marginBp, expected, basis
    row.basisSource, row.vendorIsBetter = source, p.vendorIsBetter
    row.vendorUnit, row.house = b.vendorUnit, snap.house
    -- Deposit burn check on owned items when sell-through (own or outside prior) is known.
    local ob = snap.orderBook and snap.orderBook[b.itemID]
    local sellDep = b.vendorUnit ~= nil and R.DepositEstimate({ vendorUnit = b.vendorUnit, qty = b.qty, hours = E.POST_HOURS, house = snap.house }) or nil
    local sellSales = snap.sales and snap.sales[b.itemID]
    local sellExt = snap.outsideSpeed and snap.outsideSpeed[b.itemID]
    local sellListed = snap.listedQty and snap.listedQty[b.itemID]
    local burnOk, burnWhy, burn, burnSrc, beBp = E.CheckDepositBurn(row, sellSales, sellDep, p.profit, sellExt, sellListed)
    row.depositBurn, row.burnSource, row.breakEvenRateBp = burn, burnSrc, beBp
    if burn and burn > 0 then
        row.grossProfit = p.profit
        row.profit = p.profit - burn
        if not burnOk and source == "vendor" then row.vendorIsBetter = true end
    end
    -- Suggested price (Rules.SuggestPrice): only from a real trend and a current price newer than any purchase.
    -- When Companion order-book flags a 1-2 unit bait listing, suggest against vwap15 instead of undercutting bait.
    -- When Companion order-book confirms a reset above trend (vwap15 > trend with depth >= 3), let the posting hint
    -- follow vwap15 while keeping the projection above strictly capped at ExpectedUnit.
    if trend and not ignored then
        local suggestCur = (ob and ob.bait and ob.vwap15 and ob.vwap15 > cur) and ob.vwap15 or cur
        local resetCap = (ob and ob.vwap15 and ob.vwap15 > trend and (ob.depth20 or 0) >= 3) and ob.vwap15 or nil
        row.suggest, row.suggestReason = R.SuggestPrice({ current = suggestCur, trend = trend, basisUnit = basis, qty = b.qty,
            goal = s.minProfit, vendorUnit = b.vendorUnit, cutBp = cutBp, resetCap = resetCap })
    end
    if row.vendorIsBetter then row.reason = "vendor pays more"; return row end
    if not burnOk then row.qualifies, row.reason = false, burnWhy; return row end
    local qProj = (burn and burn > 0) and { profit = row.profit, basisTotal = p.basisTotal } or p
    local ok, reason = R.Qualifies(qProj, thresholds(s))
    row.qualifies, row.reason = ok, reason
    return row
end

-- Hours a repost is assumed to run when the deposit at risk is estimated: the longest, the largest deposit.
E.POST_HOURS = 24

-- Deposit-burn guard (ST-003): uses empirical posting sell-through rate (soldPosts / ended, never units),
-- falling back to a conservative prior from outside velocity & listed supply when personal history is < 3 ended posts.
-- Returns passes (bool), reason (nil or string), burn (copper or nil), source ("own"|"prior"|nil), breakEvenRateBp.
function E.CheckDepositBurn(row, sales, deposit, profit, outsideSoldPerDayMilli, listedQty)
    if row.route == "vendor" or not deposit then return true, nil, nil, nil, nil end
    local beBp = R.BreakEvenSaleRateBp(deposit, profit)
    local rateBp, source
    if sales then
        rateBp = R.PostingSaleRateBp(sales.soldPosts, sales.ended)
        if rateBp ~= nil then source = "own" end
    end
    if rateBp == nil and outsideSoldPerDayMilli ~= nil then
        rateBp = R.PriorSaleRateBp(outsideSoldPerDayMilli, listedQty)
        if rateBp ~= nil then source = "prior" end
    end
    if rateBp == nil then return true, nil, nil, nil, beBp end
    if rateBp == 0 then return false, "deposit burn exceeds profit", nil, source, beBp end
    local burn = R.ExpectedDepositBurn(deposit, rateBp)
    if burn and profit ~= nil and burn >= profit then
        return false, "deposit burn exceeds profit", burn, source, beBp
    end
    return true, nil, burn, source, beBp
end

-- Profit per gold at risk of a purchase of qty units costing cost (Rules.ProfitPerRisk): the deposit of a repost is
-- at risk on the market route and none on the vendor route. nil when the deposit is unknown (no vendor price).
function E.Risk(row, qty, cost, profit)
    local deposit = 0
    if row.route ~= "vendor" then
        deposit = R.DepositEstimate({ vendorUnit = row.vendorUnit, qty = qty, hours = E.POST_HOURS, house = row.house })
    end
    return (R.ProfitPerRisk({ profit = profit, cost = cost, deposit = deposit })), deposit
end

-- Velocity-adjusted RoC/day in bp (ST-004) when sale speed and deposit are known; nil otherwise.
function E.RoC(row, qty, cost, profit, deposit)
    local spd = row.speed and row.speed.soldPerDayMilli
    if spd == nil then return nil end
    if deposit == nil then
        deposit = row.route == "vendor" and 0
            or R.DepositEstimate({ vendorUnit = row.vendorUnit, qty = qty, hours = E.POST_HOURS, house = row.house })
    end
    local shareBp = (row.speed and row.speed.source == "outside") and R.COMPETITION_SHARE_BP or nil
    return (R.RoCPerDayBp({ profit = profit, cost = cost, deposit = deposit, soldPerDayMilli = spd, qty = qty, historical = row.historical, shareBp = shareBp }))
end

-- Score the executable quantity with the same sales evidence after any budget cut.
function E.PlannedFlip(row, qty, th)
    local args = { buyUnit = row.buyUnit, buyAge = 0, sellUnit = row.sellUnit, qty = qty, cutBp = row.cutBp }
    local p, why = R.FlipProjection(args)
    if not p then return nil, why end
    local _, dep = E.Risk(row, qty, p.basisTotal, p.profit)
    local ok, reason, burn, source, be = E.CheckDepositBurn(row, row.sales, dep, p.profit,
        row.outsideSpeed or (row.speed and row.speed.source == "outside" and row.speed.soldPerDayMilli or nil), row.listedQty)
    if not ok then return nil, reason end
    if burn == nil and qty == row.planQty and row.route ~= "vendor" then burn = row.depositBurn end
    if burn and burn > 0 then
        local gross = p.profit
        args.depositBurn = burn
        p = R.FlipProjection(args)
        p.grossProfit = gross
    end
    if row.route == "vendor" then
        ok, reason = R.QualifiesVendor(p, th and th.vendorMinProfit)
    else
        ok, reason = R.Qualifies(p, th)
    end
    if not ok then return nil, reason end
    p.depositBurn, p.burnSource, p.breakEvenRateBp = burn, source, be
    p.riskBp = E.Risk(row, qty, p.basisTotal, p.profit)
    p.rocDayBp = E.RoC(row, qty, p.basisTotal, p.profit, dep)
    return p
end

local function flipRow(id, info, snap, s, cutBp, worst)
    local qty = info and info.available or 1
    local row = { itemID = id, kind = "flip", qty = qty, qualifies = false, provisional = false,
        worstCaseHouse = worst }
    local cur, age, trend, tinfo = prices(snap.prices[id], snap.today, s)
    if not cur then row.reason = age; return row end
    row.age = age
    row.spreadBp, row.volatile = tinfo and tinfo.spreadBp, tinfo and R.IsVolatile(tinfo.spreadBp) or false
    if tinfo then
        row.keptDays, row.loUnit, row.hiUnit, row.confWindow = tinfo.kept, tinfo.lo, tinfo.hi, s.windowDays
    end
    -- Buy rule (Rules.BuyRoute): market route (margin-driven cap for >=1/day, 70% for slow, 25th-pct resale for
    -- liquid 35-50% volatile items) or vendor-flip tag (below vendor price; no trend needed).
    local sales = snap.sales and snap.sales[id]
    local priceDays = R.PriceDays(snap.prices[id], snap.today)
    local needDays = math.max(1, math.min(s.minPoints or R.MIN_PRICE_DAYS, R.SPEED_WINDOW_DAYS))
    local preSpeed = R.SaleSpeed({ priceDays = priceDays, minPriceDays = needDays,
        sold = sales and sales.sold, ended = sales and sales.ended,
        outsideSoldPerDayMilli = snap.outsideSpeed and snap.outsideSpeed[id] })
    local route, sellUnit, routeCutBp, maxBuy = R.BuyRoute({ buyUnit = cur, buyAge = age, trend = trend,
        spreadBp = tinfo and tinfo.spreadBp, vendorUnit = snap.vendor and snap.vendor[id], cutBp = cutBp,
        minMarginBp = s.minMarginBp, soldPerDayMilli = preSpeed and preSpeed.soldPerDayMilli,
        keptDays = tinfo and tinfo.kept, p25 = tinfo and tinfo.p25 })
    local risingInfo
    local ob = snap.orderBook and snap.orderBook[id]
    if not route then
        if age == 0 and s.allowRising == true then
            local rt = R.RisingTrend(snap.prices[id], snap.today, {
                soldPerDayMilli = preSpeed and preSpeed.soldPerDayMilli,
                listedQty = snap.listedQty and snap.listedQty[id],
                minMarginBp = s.minMarginBp,
                cutBp = cutBp,
                maxTargetUnit = ob and ob.vwap15 or nil,
            })
            if rt and rt.passes and cur >= (R.Share(rt.recentMed, 9500) or 0) then
                route, sellUnit, routeCutBp, risingInfo = "rising", rt.targetUnit, cutBp, rt
            end
        end
        if not route then
            if age == 0 and not trend then row.provisional, row.reason = true, "needs more days of prices"
            else row.reason = sellUnit end -- no route: the second value is the reason
            return row
        end
    end
    -- Flag unverified-demand market flips clearly (BatchQty, Core.FlipRows, and Flips.Plan cap them to 1 unit).
    if route == "market" and preSpeed and preSpeed.source == "days" then
        row.unverifiedDemand = true
    end
    -- Never size a full stack against a flagged 1-2 unit bait listing.
    if route ~= "vendor" and ob and ob.bait and qty > 2 then
        qty, row.qty = 2, 2
    end
    local vendorQty = info and info.vendorQty or qty
    if route == "vendor" then qty, row.qty = vendorQty, vendorQty end
    local p, perr = R.FlipProjection({ buyUnit = cur, buyAge = age, sellUnit = sellUnit, trendProvisional = false,
        qty = qty, cutBp = routeCutBp })
    if not p then row.reason = perr; return row end
    row.route, row.maxBuy = route, maxBuy
    if risingInfo then
        row.risingGainBp, row.speculative = risingInfo.gainBp, true
        row.speed = preSpeed
        row.priceDays = priceDays
    end
    row.profit, row.marginBp, row.buyUnit, row.sellUnit = p.profit, p.marginBp, cur, sellUnit
    row.basisTotal, row.cutBp = p.basisTotal, routeCutBp
    row.vendorUnit, row.house = snap.vendor and snap.vendor[id], snap.house
    row.listedQty = snap.listedQty and snap.listedQty[id] or nil
    local riskBp, deposit = E.Risk(row, qty, p.basisTotal, p.profit)
    row.riskBp = riskBp
    local ok, reason
    if route == "vendor" then
        ok, reason = R.QualifiesVendor(p, s.vendorMinProfit)
    else
        ok, reason = R.Qualifies(p, thresholds(s))
    end
    local extSpd = snap.outsideSpeed and snap.outsideSpeed[id]
    local function applyBurn(dep, proj)
        local burnOk, burnWhy, burn, burnSrc, beBp = E.CheckDepositBurn(row, sales, dep, proj.profit, extSpd, row.listedQty)
        row.depositBurn, row.burnSource, row.breakEvenRateBp = burn, burnSrc, beBp
        if burn and burn > 0 then
            row.grossProfit = proj.profit
            row.profit = proj.profit - burn
            row.riskBp = E.Risk(row, qty, proj.basisTotal, row.profit)
            row.rocDayBp = E.RoC(row, qty, proj.basisTotal, row.profit, dep)
            if ok and burnOk then
                ok, reason = R.Qualifies({ profit = row.profit, basisTotal = proj.basisTotal }, thresholds(s))
            end
        end
        if ok and not burnOk then ok, reason = false, burnWhy end
    end
    if route ~= "vendor" and snap.loserItems and snap.loserItems[id] then
        ok, reason = false, "negative realized return"
    end
    if route == "rising" then
        row.rocDayBp = E.RoC(row, qty, p.basisTotal, p.profit, deposit)
        if ob and ob.vwap15 then
            local obRes = R.OrderBookBuy({ buyUnit = cur, trend = sellUnit, vwap15 = ob.vwap15, depth20 = ob.depth20,
                bait = ob.bait, soldPerDayMilli = preSpeed and preSpeed.soldPerDayMilli })
            row.orderBook = obRes
            if obRes and obRes.sellCap and obRes.sellCap < sellUnit then
                local cp = R.FlipProjection({ buyUnit = cur, buyAge = age, sellUnit = obRes.sellCap,
                    trendProvisional = false, qty = qty, cutBp = routeCutBp })
                if cp then
                    p = cp
                    row.profit, row.marginBp, row.sellUnit = cp.profit, cp.marginBp, obRes.sellCap
                    row.riskBp, deposit = E.Risk(row, qty, cp.basisTotal, cp.profit)
                    row.rocDayBp = E.RoC(row, qty, cp.basisTotal, cp.profit, deposit)
                    if ok then ok, reason = R.Qualifies(cp, thresholds(s)) end
                end
            end
            if ok and obRes and not obRes.passes then ok, reason = false, obRes.reason end
        end
        applyBurn(deposit, p)
        if not ok and age == 0 and row.vendorUnit and row.vendorUnit > cur then
            local vp = R.FlipProjection({ buyUnit = cur, buyAge = 0, sellUnit = row.vendorUnit,
                trendProvisional = false, qty = vendorQty, cutBp = 0 })
            if vp then
                local vok, vwhy = R.QualifiesVendor(vp, s.vendorMinProfit)
                if vok then
                    row.qty = vendorQty
                    row.route, row.sellUnit, row.cutBp = "vendor", row.vendorUnit, 0
                    row.profit, row.marginBp, row.basisTotal = vp.profit, vp.marginBp, vp.basisTotal
                    row.speed, row.rocDayBp = nil, nil
                    row.speculative, row.risingGainBp = nil, nil
                    row.riskBp = E.Risk(row, vendorQty, vp.basisTotal, vp.profit)
                    ok, reason = true, vwhy
                end
            end
        end
    end
    -- Sale-speed gate (Rules.SaleSpeed), falling-market guard (Rules.RegimeState), RoC/day (Rules.RoCPerDayBp),
    -- and deposit-burn guard (Rules.ExpectedDepositBurn): a vendor flip needs no buyer, so only market route is gated.
    if route == "market" then
        local speed = preSpeed
        row.priceDays, row.speed = priceDays, speed
        row.rocDayBp = E.RoC(row, qty, p.basisTotal, p.profit, deposit)
        if speed and not speed.passes then ok, reason = false, speed.reason end
        local regime, regimeWhy = R.RegimeState(snap.prices[id], snap.today, trend)
        row.regime = regime
        if ok and regime == "falling" then ok, reason = false, regimeWhy end
        local sw = R.SupplyWall({ listedQty = row.listedQty, soldPerDayMilli = speed and speed.soldPerDayMilli,
            requireSupply = s.requireSupply })
        row.supplyWall = sw
        if ok and sw and not sw.passes then ok, reason = false, sw.reason end
        local priorLow = R.RecentPriorLow(snap.prices[id], snap.today)
        row.recentPriorLow = priorLow
        if ok and priorLow and cur and cur >= priorLow then ok, reason = false, "above recent low" end
        if ob and ob.vwap15 then
            local obRes = R.OrderBookBuy({ buyUnit = cur, trend = trend, vwap15 = ob.vwap15, depth20 = ob.depth20,
                bait = ob.bait, soldPerDayMilli = speed and speed.soldPerDayMilli })
            row.orderBook = obRes
            if obRes and obRes.sellCap and obRes.sellCap < sellUnit then
                local cp = R.FlipProjection({ buyUnit = cur, buyAge = age, sellUnit = obRes.sellCap,
                    trendProvisional = false, qty = qty, cutBp = routeCutBp })
                if cp then
                    p = cp
                    row.profit, row.marginBp, row.sellUnit = cp.profit, cp.marginBp, obRes.sellCap
                    row.riskBp, deposit = E.Risk(row, qty, cp.basisTotal, cp.profit)
                    row.rocDayBp = E.RoC(row, qty, cp.basisTotal, cp.profit, deposit)
                    if ok then ok, reason = R.Qualifies(cp, thresholds(s)) end
                end
            end
            if ok and obRes and not obRes.passes then ok, reason = false, obRes.reason end
        end
        applyBurn(deposit, p)
        if not ok and age == 0 and row.vendorUnit and row.vendorUnit > cur then
            local vp = R.FlipProjection({ buyUnit = cur, buyAge = 0, sellUnit = row.vendorUnit,
                trendProvisional = false, qty = vendorQty, cutBp = 0 })
            if vp then
                local vok, vwhy = R.QualifiesVendor(vp, s.vendorMinProfit)
                if vok then
                    row.qty = vendorQty
                    row.route, row.sellUnit, row.cutBp = "vendor", row.vendorUnit, 0
                    row.profit, row.marginBp, row.basisTotal = vp.profit, vp.marginBp, vp.basisTotal
                    row.speed, row.rocDayBp = nil, nil
                    row.speculative, row.risingGainBp = nil, nil
                    row.riskBp = E.Risk(row, vendorQty, vp.basisTotal, vp.profit)
                    ok, reason = true, vwhy
                end
            end
        end
    end
    row.qualifies, row.reason = ok, reason
    -- Also attach vendor-flip projection whenever current AH price is below vendor sell price, so Buy to Vendor
    -- includes ALL profitable AH-to-vendor items even if they also qualify as market flips in Buy to Resell.
    if route ~= "vendor" and age == 0 and row.vendorUnit and row.vendorUnit > cur then
        local vp = R.FlipProjection({ buyUnit = cur, buyAge = 0, sellUnit = row.vendorUnit,
            trendProvisional = false, qty = vendorQty, cutBp = 0 })
        if vp then
            local vok = R.QualifiesVendor(vp, s.vendorMinProfit)
            if vok then
                row.vendorFlip = {
                    sellUnit = row.vendorUnit,
                    profit = vp.profit,
                    marginBp = vp.marginBp,
                    basisTotal = vp.basisTotal,
                    qualifies = true,
                }
            end
        end
    end
    return row
end

local function better(a, b)
    if (a.profit ~= nil) ~= (b.profit ~= nil) then return a.profit ~= nil end
    if a.profit ~= b.profit then return a.profit > b.profit end
    if a.kind ~= b.kind then return a.kind < b.kind end
    return a.itemID < b.itemID
end

E.Better = better

-- snapshot and settings are described in docs/prototype-contract.md. Returns the rows, best first.
function E.Opportunities(snap, s)
    local cutBp, worst = R.CutRateBp(snap.house)
    snap.prices = snap.prices or {}
    local rows = {}
    for _, b in ipairs(snap.bags or {}) do rows[#rows + 1] = sellRow(b, snap, s, cutBp, worst) end
    for id, info in pairs(snap.scan or {}) do rows[#rows + 1] = flipRow(id, info, snap, s, cutBp, worst) end
    table.sort(rows, better)
    local built = snap.rows or {} -- rows already built (the sweep's flips)
    if snap.rowsSorted then -- both lists are sorted: merge in one pass instead of sorting every flip again
        local out, i, j = {}, 1, 1
        while i <= #rows or j <= #built do
            if j > #built or (i <= #rows and not better(built[j], rows[i])) then out[#out + 1] = rows[i]; i = i + 1
            else out[#out + 1] = built[j]; j = j + 1 end
        end
        return out
    end
    for _, r in ipairs(built) do rows[#rows + 1] = r end
    table.sort(rows, better)
    return rows
end


-- Whether to remind the player to scan. scan = { time =, day = } as SellThat saved it (either may be nil).
-- With a scan time the hours decide; with only a day, a scan from today counts as fresh.
-- Returns due (bool) and the reason ("never", "old", "fresh").
function E.ScanDue(scan, now, remindHours)
    remindHours = remindHours or R.DEFAULTS.remindHours
    if type(scan) ~= "table" or (not scan.time and not scan.day) then return true, "never" end
    if type(now) ~= "number" then return false, "unknown" end
    if scan.time then
        if now - scan.time > remindHours * 3600 then return true, "old" end
        return false, "fresh"
    end
    if scan.day == R.Day(now) and remindHours >= 24 then return false, "fresh" end
    return true, "old"
end
