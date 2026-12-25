-- Pure live sniper & ending-soon bid-snipe evaluator (ST-013, ST-016).
-- Pure Lua (no game globals). Every price/profit/regime check delegates to ns.Rules.
-- Never executes a purchase: returns ranked deals for player 1-click confirmation (100% ToS-compliant).
local _, ns = ...
local R = ns.Rules
local S = {}
ns.Sniper = S

S.BID_SNIPE_RATIO_BP = 6000 -- ending-soon bid snipe requires next bid <= 60% of trend

-- Evaluates a batch of live AH listings:
-- listing = { auctionID|index, itemID, itemName, qty, buyoutTotal, unitPrice, minNextBid, timeLeft ("SHORT"|"MEDIUM"|...) }
-- ctx = { today, house, prices (itemID -> obs), vendor (itemID -> copper), sales (itemID -> {sold,soldPosts,ended}),
--         outsideSpeed (itemID -> milli), orderbook (itemID -> { vwap15, depth20, bait }), budget, settings }
-- Returns { deals = { ... }, bidSnipes = { ... } } sorted by best profit/RoC first.
function S.Evaluate(listings, ctx)
    local out = { deals = {}, bidSnipes = {} }
    if type(listings) ~= "table" or type(ctx) ~= "table" then return out end
    local s = ctx.settings or {}
    local cutBp = R.CutRateBp(ctx.house)
    local th = { minProfit = s.minProfit or R.DEFAULTS.minProfit, minMarginBp = s.minMarginBp or R.DEFAULTS.minMarginBp }
    local needDays = math.max(1, math.min(s.minPoints or R.MIN_PRICE_DAYS, R.SPEED_WINDOW_DAYS))

    local obMap = ctx.orderBook or ctx.orderbook
    local itemCache = {}
    local function itemStats(id)
        if not id then return {} end
        local cached = itemCache[id]
        if cached then return cached end
        local obs = ctx.prices and ctx.prices[id] or nil
        local trend, tinfo
        if obs then
            local t, a, b = R.RobustTrend(obs, ctx.today, s.windowDays or 14, s.minPoints or R.TREND_MIN_DAYS)
            trend, tinfo = t, t and a or b
        end
        local regime = (trend and obs) and R.RegimeState(obs, ctx.today, trend) or "normal"
        local sales = ctx.sales and ctx.sales[id]
        local pd = obs and R.PriceDays(obs, ctx.today) or 0
        local speed = R.SaleSpeed({
            priceDays = pd or 0,
            minPriceDays = needDays,
            sold = sales and sales.sold,
            ended = sales and sales.ended,
            outsideSoldPerDayMilli = ctx.outsideSpeed and ctx.outsideSpeed[id],
        })
        local priorLow = obs and R.RecentPriorLow(obs, ctx.today) or nil
        cached = {
            obs = obs, trend = trend, tinfo = tinfo, regime = regime, speed = speed, priorLow = priorLow,
            sales = sales,
            extSpd = ctx.outsideSpeed and ctx.outsideSpeed[id] or nil,
            listedQty = ctx.listedQty and ctx.listedQty[id] or nil,
            vUnit = ctx.vendor and ctx.vendor[id] or nil,
            ob = obMap and obMap[id] or nil,
        }
        itemCache[id] = cached
        return cached
    end

    local function fitsMarket(st, id, unit, qty)
        local speed = st.speed
        if not speed or not speed.passes or not speed.soldPerDayMilli then return false end
        local size = R.PositionSize({
            budget = ctx.budget, buyUnit = unit, soldPerDayMilli = speed.soldPerDayMilli,
            outside = speed.source == "outside",
        })
        return size and qty + (ctx.heldByItem and ctx.heldByItem[id] or 0) <= size.qty
    end

    local function project(route, st, qty, unit, sell, cut)
        local burn
        if route == "market" and st.vUnit then
            local dep = R.DepositEstimate({ vendorUnit = st.vUnit, qty = qty, hours = 24, house = ctx.house })
            local rate = st.sales and R.PostingSaleRateBp(st.sales.soldPosts, st.sales.ended)
            if rate == nil and st.extSpd ~= nil then rate = R.PriorSaleRateBp(st.extSpd, st.listedQty) end
            if rate == 0 then return nil end
            if dep and rate then burn = R.ExpectedDepositBurn(dep, rate) end
        end
        local proj = R.FlipProjection({
            buyUnit = unit, buyAge = 0, sellUnit = sell, trendProvisional = false,
            qty = qty, cutBp = cut, depositBurn = burn,
        })
        if not proj or (ctx.budget and proj.basisTotal > ctx.budget) then return nil end
        if route == "vendor" then
            if not R.QualifiesVendor(proj, s.vendorMinProfit) then return nil end
        elseif not R.Qualifies(proj, th) then return nil end
        return proj, burn
    end

    for _, l in ipairs(listings) do
        local id = l.itemID
        local hasQty = type(l.qty) == "number" and l.qty >= 1
        local qty = hasQty and l.qty or 1
        local st = itemStats(id)
        local trend, tinfo, vUnit, ob, regime, speed, priorLow = st.trend, st.tinfo, st.vUnit, st.ob, st.regime, st.speed, st.priorLow

        -- 1. Buyout snipe evaluation
        local buyUnit = l.unitPrice
        if not buyUnit and R.Price(l.buyoutTotal) and hasQty then buyUnit = R.UnitCeil(l.buyoutTotal, qty) end
        if R.Price(buyUnit) then
            local route, sellUnit, routeCut = R.BuyRoute({
                buyUnit = buyUnit,
                buyAge = 0,
                trend = trend,
                spreadBp = tinfo and tinfo.spreadBp or nil,
                vendorUnit = vUnit,
                cutBp = cutBp,
                minMarginBp = th.minMarginBp,
                soldPerDayMilli = speed and speed.soldPerDayMilli,
                keptDays = tinfo and tinfo.kept,
                p25 = tinfo and tinfo.p25,
            })
            if route == "market" and regime == "falling" then
                route, sellUnit, routeCut = R.BuyRoute({ buyUnit = buyUnit, buyAge = 0, vendorUnit = vUnit, cutBp = cutBp })
            end
            if route then
                local effSell = sellUnit
                local obOk = true
                if route == "market" then
                    local book = ctx.books and ctx.books[id]
                    if not book or book.price ~= buyUnit or book.qty ~= qty or not book.nextPrice then
                        obOk = false
                    else
                        effSell = math.min(effSell, book.nextPrice)
                    end
                    if priorLow and buyUnit >= priorLow then obOk = false end
                    if not fitsMarket(st, id, buyUnit, qty) then obOk = false end
                    if obOk and st.listedQty ~= nil then
                        local sw = R.SupplyWall({ listedQty = st.listedQty, soldPerDayMilli = speed and speed.soldPerDayMilli,
                            requireSupply = s.requireSupply })
                        if sw and not sw.passes then obOk = false end
                    end
                    if obOk and ob and ob.vwap15 then
                        local obRes = R.OrderBookBuy({
                            buyUnit = buyUnit, trend = trend, vwap15 = ob.vwap15, depth20 = ob.depth20,
                            bait = ob.bait, soldPerDayMilli = speed and speed.soldPerDayMilli,
                        })
                        if not obRes or not obRes.passes then
                            obOk = false
                        elseif obRes.sellCap and obRes.sellCap < effSell then
                            effSell = obRes.sellCap
                        end
                    end
                end
                local proj, burn
                if obOk then proj, burn = project(route, st, qty, buyUnit, effSell, routeCut) end
                if not proj and route == "market" and vUnit and vUnit > buyUnit then
                    route, effSell = "vendor", vUnit
                    proj, burn = project(route, st, qty, buyUnit, effSell, 0)
                end
                if proj then
                    out.deals[#out.deals + 1] = {
                        kind = "buyout",
                        preview = not hasQty,
                        auctionID = l.auctionID,
                        index = l.index,
                        itemID = id,
                        itemName = l.itemName,
                        qty = qty,
                        route = route,
                        buyUnit = buyUnit,
                        totalCost = proj.basisTotal,
                        sellUnit = effSell,
                        profit = proj.profit,
                        depositBurn = burn,
                        marginBp = proj.marginBp,
                        bait = ob and ob.bait == true or false,
                        speed = route == "market" and speed or nil,
                    }
                end
            end
        end

        -- 2. Ending-soon bid snipe evaluation (ST-016): requires observed SHORT timeLeft, real minNextBid, and observed qty.
        if l.timeLeft == "SHORT" and hasQty and R.Price(l.minNextBid) then
            local bidUnit = R.UnitCeil(l.minNextBid, qty)
            local addedBid = false
            if bidUnit and trend and regime ~= "falling" and tinfo and not R.IsVolatile(tinfo.spreadBp) and fitsMarket(st, id, bidUnit, qty) then
                local book = ctx.books and ctx.books[id]
                local ask = book and book.price
                if ask and ask == buyUnit and book.qty == qty then ask = book.nextPrice end
                local effTrend = ask and math.min(trend, ask)
                local obOk = effTrend ~= nil
                if st.listedQty ~= nil then
                    local sw = R.SupplyWall({ listedQty = st.listedQty, soldPerDayMilli = speed and speed.soldPerDayMilli,
                        requireSupply = s.requireSupply })
                    if sw and not sw.passes then obOk = false end
                end
                if obOk and ob and ob.vwap15 then
                    local obRes = R.OrderBookBuy({
                        buyUnit = bidUnit, trend = trend, vwap15 = ob.vwap15, depth20 = ob.depth20,
                        bait = ob.bait, soldPerDayMilli = speed and speed.soldPerDayMilli,
                    })
                    if not obRes or not obRes.passes then
                        obOk = false
                    elseif obRes.sellCap and obRes.sellCap < effTrend then
                        effTrend = obRes.sellCap
                    end
                end
                local maxBidUnit = obOk and R.Share(effTrend, S.BID_SNIPE_RATIO_BP) or nil
                if maxBidUnit and bidUnit <= maxBidUnit and (not priorLow or bidUnit < priorLow) then
                    local proj, burn = project("market", st, qty, bidUnit, effTrend, cutBp)
                    if proj then
                        addedBid = true
                        out.bidSnipes[#out.bidSnipes + 1] = {
                            kind = "bid",
                            route = "market",
                            auctionID = l.auctionID,
                            index = l.index,
                            itemID = id,
                            itemName = l.itemName,
                            qty = qty,
                            bidUnit = bidUnit,
                            totalBid = proj.basisTotal,
                            sellUnit = effTrend,
                            profit = proj.profit,
                            depositBurn = burn,
                            marginBp = proj.marginBp,
                            timeLeft = l.timeLeft,
                        }
                    end
                end
            end
            if not addedBid and bidUnit and vUnit and vUnit > bidUnit then
                local vp = project("vendor", st, qty, bidUnit, vUnit, 0)
                if vp then
                    out.bidSnipes[#out.bidSnipes + 1] = {
                        kind = "bid",
                        route = "vendor",
                        auctionID = l.auctionID,
                        index = l.index,
                        itemID = id,
                        itemName = l.itemName,
                        qty = qty,
                        bidUnit = bidUnit,
                        totalBid = vp.basisTotal,
                        sellUnit = vUnit,
                        profit = vp.profit,
                        marginBp = vp.marginBp,
                        timeLeft = l.timeLeft,
                    }
                end
            end
        end
    end

    local function best(a, b)
        if a.profit ~= b.profit then return a.profit > b.profit end
        return (a.itemID or 0) < (b.itemID or 0)
    end
    table.sort(out.deals, best)
    table.sort(out.bidSnipes, best)
    return out
end
