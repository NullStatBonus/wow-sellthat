-- One visit owns its checks, confirmation and sale requests. No timers survive a visit.
local _, ns = ...
local A, C, L = ns.Adapter, ns.Core, ns.L
local M = {}
local R = ns.Rules
ns.Merchant = M

local function tabs(s)
    return {grey=s.merchantWindow and not s.autoSellGreys,
        profit=s.merchantWindow and s.merchantProfit,
        held=s.merchantWindow and s.merchantHeld,
        sold=s.merchantWindow and s.merchantLedger}
end

local function allowed()
    return ns.db and C.Settings().vendorsEnabled ~= false and ns.state.atMerchant and A.MerchantOpen()
        and A.Method(A.Resolve("MerchantFrame"), "IsVisible") == true
        and not A.InCombat() and not (ns.CheckThat and ns.CheckThat.FoundationActive())
end

function M.Close()
    local v = M.visit
    if v and v.confirm then v.confirm(true) end
    if v and v.summary then v.summary(true) end
    if v and ns.state.atMerchant and C.Settings().merchantWindow and C.Settings().merchantLedger then
        M.saved = {ledger=v.ledger,kept=v.kept,sold=v.sold,received=v.received,
            autoCount=v.autoCount,autoPayout=v.autoPayout,autoJudged=v.autoJudged,judgedLeft=v.judgedLeft}
    end
    M.visit, M.inventory = nil, nil
    if ns.MerchantUI then ns.MerchantUI.Hide() end
end

local function later(v, seconds, fn)
    if not A.After(seconds, function()
        if M.visit ~= v then return end
        if not allowed() then M.Close(); return end
        local ok, err = pcall(fn)
        if not ok then M.Close(); ns.Log.Failure("merchant", err) end
    end) then M.Close() end
end

local function same(a, b)
    return b and a.itemID == b.itemID and a.count == b.count and a.link == b.link
        and a.unit == b.unit and a.quality == b.quality
        and a.junk == b.junk and a.judged == b.judged and a.classID == b.classID and a.subclass == b.subclass and a.equipLoc == b.equipLoc
end

local JUDGED_LIMIT = 12 -- the Buyback tab holds 12, so every judged automatic sale stays recoverable
local REASONS = {
    appearance=L["Sold because the game could not confirm this appearance."],
}
M.JudgedReasons = REASONS

local function unknown(r, why)
    if not r.lock then r.lock, r.why = "unknown", why end
end

-- Each price source's observations of one item for the auction value tests; false marks a failed source.
local function valueSources(id, day)
    local sources = {}
    local price, age, failed = ns.Auctionator.GreyQuote(id)
    if failed then sources[#sources+1] = false
    elseif price and age then sources[#sources+1] = { { day = day - age, copper = price } } end
    sources[#sources+1] = ns.Prices.Decode(ns.db.prices[id])
    local outside = ns.OutsideData.ProofObs(id)
    if outside ~= nil then sources[#sources+1] = outside end
    return sources
end

local function houseCut()
    local house = C.House()
    return house and ns.Rules.CutRateBp(house) or nil
end

-- fresh: ask the other addons again. The list asks once for each item ID.
local function inspect(v, spot, total, fresh)
    local r = A.MerchantSlot(spot.bag, spot.slot)
    if not r or r.itemID ~= spot.itemID or spot.count ~= r.count then return end
    local id, s, day = r.itemID, C.Settings(), C.Today()
    local VS = ns.VendorSell
    r.candidate = VS.Candidate(r, s)
    if r.candidate then
        if r.quality == 1 then r.tool = VS.Tool(id, r.classID, r.subclass, A.OnUseSpell(id)) end
        if VS.IsGear(r) then
            r.gear = true
            r.inSet = A.InEquipmentSet(id)
        end
    end
    -- Only a stack bought to sell to a vendor keeps the normal price checks.
    r.supply = VS.Supply(r) and not (v.owner and ns.Flips.VendorFlipQty(ns.db.lots, id, v.owner) >= total)
    local kind = VS.JunkKind(r,s)
    r.junk = kind ~= nil
    if not s.merchantWindow and not kind then return end
    if (r.quality == 0 or r.quality == 1) and (type(r.subclass) ~= "number" or type(r.equipLoc) ~= "string") then
        unknown(r, "item")
    end
    if kind == "gear" then r.collected = A.CollectedAppearance(r.link or id, id) end
    local unit, qty = ns.Flips.Basis(ns.db.lots, id, v.owner)
    -- Never count the same purchase against multiple stacks or a mixed bag.
    if v.owner and qty and qty >= total then r.costUnit = unit end
    if not r.name or not r.quality or not r.unit then unknown(r, "item") end
    local keptBy = C.IsIgnored(id) and "ignored" or v.kept[id] and "kept" or C.IsStaged(id) and "staged"
    if keptBy then r.lock, r.keptBy = "keep", keptBy end
    -- A posting dip alone says nothing about demand. It never affects a Junk item.
    r.rebound = v.rebound[id]
    local obs = v.solo and {} or C.PriceObs(id)
    local live, age
    -- A Self-Found character cannot use the auction house, so its prices never hold or release a stack.
    if v.solo then
        if kind then r.signal, r.demand = "thin", false end
    elseif kind then
        r.signal = ns.Rules.JunkSignal(ns.db.junkDepth, id, day, r.unit, ns.Rules.CutRateBp(C.House()), s)
        if not r.signal then unknown(r, "data") end
        local _, failed = ns.OutsideData.GreyQuote(id)
        live, age, r.lookupFailed = ns.Auctionator.GreyQuote(id)
        r.lookupFailed = r.lookupFailed or failed
        -- A white item that auctions clearly pay more for is never sold on its own.
        if r.quality == 1 and (kind == "white" or kind == "gear") and r.unit and day then
            local value, why = ns.Rules.ClearAuctionValue(valueSources(id, day), day, r.unit, houseCut(), s)
            r.value = value
            r.lookupFailed = r.lookupFailed or why == "source failed"
        end
        r.demand = ns.ledger and ns.ledger:GreyDemand(id, r.unit, day, C.marketKey, v.owner, s)
    else
        live, age = ns.Auctionator.Price(id)
        if age ~= 0 then
            local outside = ns.OutsideData.FreshPrice(id, day)
            -- A conflicting higher price today must still protect the stack.
            if outside then
                local last = obs[#obs]
                live = last and last.day == day and math.max(last.copper, outside) or outside
                age = 0
            end
        end
    end
    if live and day and age == 0 then
        if not kind then live = C.SkipBait(id, live) end
        obs[#obs + 1] = { day = day, copper = live }
    end
    ns.VendorSell.Assess(r, obs, day, s, C.House())
    -- Require current evidence from an active source outside Junk.
    if age ~= 0 then
        r.net, r.ask, r.age = nil, nil, age or r.age
        if not kind then r.tab, r.warning = "held", v.solo and "solo" or "stale" end
    end
    -- Tools and equipment sets are never Junk. A set that cannot be read holds the stack.
    if r.gear and r.inSet == nil then r.tab = "held"; unknown(r, "set")
    elseif r.inSet then r.tab = "held"; r.warning = "set"
    elseif r.tool and r.tab == "held" and not r.lock then r.warning = "tool"
    elseif r.supply then
        r.tab = "held"
        if not r.lock then r.warning = "supply" end
    end
    if r.tab ~= "grey" then r.judged = nil end
    local lock = ns.KeepThat.MerchantLock(id)
    if lock then
        r.tab, r.lock, r.judged = "held", lock, nil
        if lock == "keep" then r.keptBy = nil end
        if lock == "offline" then v.offline = true end
    elseif r.lock ~= "keep" then
        v.holds = v.holds or {}
        if fresh or v.holds[id] == nil then v.holds[id] = ns.OtherAddons.Hold(id) or false end
        if v.holds[id] then r.tab, r.lock, r.judged, r.hold = "held", "other", nil, v.holds[id] end
    end
    if r.tab == "grey" and s.autoSellGreys and not v.opening and not r.judged then
        r.tab, r.warning = "held", "next"
    end
    return r
end

local function snapshot(v)
    v.rebound, v.solo = {}, A.SelfFound()
    for _, row in ipairs(not v.solo and ns.rows or {}) do
        if row.kind == "sell" and row.suggest and row.suggest.action == "hold" and row.suggest.reason == "below 85% of trend" then
            v.rebound[row.itemID] = true
        end
    end
    local spots, counts = {}, {}
    local stacks, complete = A.BagStacks()
    for _, stack in ipairs(stacks) do
        counts[stack.itemID] = stack.qty
        for _, spot in ipairs(stack.spots) do
            spot.itemID = stack.itemID
            spots[#spots + 1] = spot
        end
    end
    return spots, counts, complete
end

local function draw(v)
    if M.visit ~= v then return end
    if v.visible then ns.MerchantUI.Draw(v) else ns.MerchantUI.Hide() end
end

-- New colors only. Refresh would stop a sale that runs.
function M.Repaint() if M.visit then draw(M.visit) end end

-- Freeze the comparison at sale time. Never use a later scan to reprice an earlier sale.
local function comparison(row)
    if row.bound or not row.quality or A.SelfFound() then return end
    local id, day, s = row.itemID, C.Today(), C.Settings()
    local bp, ask = R.CutRateBp(C.House())
    if not day then return end
    if row.junk or row.quality == 0 then
        local _, quote = R.JunkSignal(ns.db.junkDepth,id,day,R.UnitCeil(row.received,row.count),bp,s)
        ask = quote
    else
        local current, age = ns.Auctionator.Price(id)
        if age ~= 0 then current = ns.OutsideData.FreshPrice(id,day) end
        if not current then return end
        current = C.SkipBait(id, current)
        local obs = C.PriceObs(id)
        obs[#obs+1] = {day=day,copper=current}
        if R.Trend(obs,day,s.merchantDays,math.max(3,s.minPoints)) then ask = current end
    end
    return R.VendorDelta(row.received,row.count,ask,bp)
end

local function record(v,row)
    v.sold, v.received = v.sold + 1, v.received + row.received
    local s = C.Settings()
    if not (s.merchantWindow and s.merchantLedger) then return end
    local ok, delta = pcall(comparison,row)
    if ok then row.delta = delta else ns.Log.Failure("sold comparison", delta) end
    table.insert(v.ledger,1,row)
end

local function inventory()
    local stacks, complete = A.BagStacks(true)
    local money = A.Money()
    if not complete or not money then return end
    local byID = {}
    for _, r in ipairs(stacks) do byID[r.itemID] = r end
    return {bags=byID, money=money}
end

-- Use bag losses to exclude old buyback rows and exact purse changes to exclude unrelated bag moves.
-- A SellThat request is credited only by its own confirmation below.
local function observe(v)
    local before = M.inventory
    if not before or not v.tabs.sold then return end
    local after = inventory()
    if not after then return end
    local gain = after.money - before.money
    if gain >= 0 and not before.expired then
        local lost = false
        for id, r in pairs(before.bags) do
            if r.qty > (after.bags[id] and after.bags[id].qty or 0) then lost = true; break end
        end
        if lost ~= (gain > 0) then
            if before.waiting then return end
            before.waiting = true
            if A.After(lost and 2 or 0.4, function()
                if M.visit == v and M.inventory == before then
                    before.expired = true
                    observe(v)
                    if not v.job then draw(v) end
                end
            end) then return end
        end
    end
    M.inventory = after
    if gain <= 0 then return end
    local removed, rows, sum = {}, {}, 0
    for id, r in pairs(before.bags) do
        local n = r.qty - (after.bags[id] and after.bags[id].qty or 0)
        if n > 0 then removed[id] = n end
    end
    local n = A.BuybackCount()
    if R.Price(n) then
        for i = math.min(n,12),1,-1 do
            local row = A.BuybackRow(i)
            if not row or (removed[row.itemID] or 0) < row.count then break end
            removed[row.itemID] = removed[row.itemID] - row.count
            rows[#rows+1], sum = row, sum + row.received
            if sum >= gain then break end
        end
    end
    -- A large sale can exceed buyback capacity. Only accept the remaining drops if the gold matches.
    if sum < gain then
        for id,count in pairs(removed) do
            if count > 0 then
                local name, unit = A.ItemInfo(id)
                local value = R.Mul(unit,count)
                if not R.Price(value) then return end
                rows[#rows+1] = {itemID=id, name=name, count=count, received=value}
                sum = sum + value
            end
        end
    end
    if sum ~= gain then return end
    local request = v.selling
    for i = #rows,1,-1 do
        local row = rows[i]
        if request and request.itemID == row.itemID and request.count == row.count and request.payout == row.received then
            request = nil
        else
            local item = before.bags[row.itemID]
            row.source, row.bound, row.quality = "player",item.bound,item.quality or A.ItemQuality(row.itemID)
            row.name = row.name or C.ItemName(row.itemID) or tostring(row.itemID)
            local class, subclass, loc = A.ItemClass(row.itemID)
            row.junk = row.quality == 1 and (class == 2 or class == 4 or (loc and loc ~= "") or (class == 15 and subclass == 0))
            record(v,row)
        end
    end
end

-- "Check n sales" in the chat summary and the Sold footer.
function M.CheckText(n)
    return n == 1 and L["Check 1 sale. Use Buyback to undo a sale."] or L["Check %d sales. Use Buyback to undo a sale."]:format(n)
end

local APPEARANCE = { none="none", [true]="collected", [false]="uncollected" }
local HELD = {"quest","appearance","data","item","set","busy","failed","keep","offline","other","rebound","uncollected",
    "equipment","demand","sustained","tool","supply","stale","market","peak","sparse","cost","solo","next"}

-- One line per visit: counts only, never an item or a character name.
local function logVisit(results, total)
    if M.logged then return end
    M.logged = true
    local held, gear, judged = {}, { none=0, collected=0, uncollected=0, unknown=0 }, 0
    for i = 1, total do
        local r = results[i]
        if r and (r.candidate or r.supply) then
            if r.judged then judged = judged + 1 end
            if r.gear then
                local key = APPEARANCE[r.collected == nil and 0 or r.collected]
                if r.junk then key = key or "unknown" end
                if key then gear[key] = gear[key] + 1 end
            end
            if r.tab == "held" then
                local why = r.lock == "unknown" and (r.why or "item") or r.lock or r.warning
                if why then held[why] = (held[why] or 0) + 1 end
            end
        end
    end
    local parts = {"visit"}
    for _, why in ipairs(HELD) do
        if held[why] then parts[#parts+1] = "held_" .. why .. "=" .. held[why] end
    end
    for _, key in ipairs({"none","collected","uncollected","unknown"}) do
        parts[#parts+1] = key .. "=" .. gear[key]
    end
    parts[#parts+1] = "judged=" .. judged
    M.lastSummary = table.concat(parts, " ")
    ns.Log.Record("merchant", M.lastSummary)
end

function M.Select(tab)
    local v = M.visit
    if not v or v.job or not v.tabs[tab] then return end
    M.selectedTab = tab
    v.tab, v.pending, v.detail = tab, nil, nil
    draw(v)
end

-- Sell All skips what a player could not easily replace. Each of these needs its own Sell click.
local ONE_BY_ONE = { uncollected=true, appearance=true, tool=true, set=true, supply=true }

function M.Selection(v)
    local list, sum, profit = {}, 0, 0
    if not v.tab or not v.tabs[v.tab] or v.tab == "sold" then return list, sum, profit end
    for _, r in ipairs(v.groups[v.tab]) do
        if not r.lock and not ONE_BY_ONE[r.warning] then
            list[#list + 1] = r
            sum = sum + r.payout
            profit = profit + (r.profit or 0)
        end
    end
    return list, sum, profit
end

-- The game may reject a request or move a slot. Wait for both the empty slot
-- and the expected purse change before counting it or sending another request.
local function dispatch(v, batch, automatic, shortcut)
    if #batch == 0 or M.visit ~= v or not allowed() then return end
    local s, i = C.Settings(), 1
    v.job, v.pending, v.detail, v.notice = "sell", nil, nil, nil
    local stacks, units, proceeds, judged = 0, 0, 0, 0
    local function summary(stopped)
        v.summary = nil
        if not C.Settings().merchantChat then return end
        if stacks > 0 then A.VendorReceipt(nil, proceeds, stacks, units, stopped and i <= #batch) end
        if judged > 0 then A.Warn(M.CheckText(judged)) end
    end
    v.summary = summary
    local function finish(stopped)
        v.confirm, v.selling = nil, nil
        summary(stopped)
        v.job = nil
        M.Refresh()
    end
    local function stop()
        v.notice = L["Sale stopped. Check your bags and prices."]
        finish(true)
    end
    local function send()
        if i > #batch then finish(false); return end
        local expected = batch[i]
        if v.cancel or not allowed() or s ~= C.Settings() or (automatic and not s.autoSellGreys)
            -- With auto-sell on, the Junk tab exists only for the judged stacks that were not sold.
            or (not automatic and not (tabs(s)[expected.tab]
                or (expected.tab == "grey" and v.tabs.grey and s.merchantWindow))) then stop(); return end
        local _, counts, complete = snapshot(v)
        local total = counts[expected.itemID]
        local r = complete and total and inspect(v, expected, total, true)
        if not same(expected, r) or r.lock or r.tab ~= expected.tab or r.warning ~= expected.warning
            or (r.quality ~= 0 and (r.net ~= expected.net or r.high ~= expected.high)) or r.profit ~= expected.profit
            or (automatic and r.tab ~= "grey") then stop(); return end
        if M.inventory and M.inventory.queued then observe(v) end
        v.selling = r
        local before = A.Money()
        if not before or not A.SellBagSlot(r.bag, r.slot, r.itemID, r.count) then stop(); return end
        local attempts = 0
        local function confirm(closing)
            attempts = attempts + 1
            local after = A.Money()
            if after and after - before == r.payout and not A.ContainerItemID(r.bag, r.slot) then
                local _, current, ok = snapshot(v)
                if not ok or total - (current[r.itemID] or 0) ~= r.count then
                    if not closing then stop() end
                    return
                end
                v.confirm = nil
                local gained = after - before
                if M.inventory then M.inventory = inventory() end
                v.selling = nil
                if automatic then v.autoCount, v.autoPayout = v.autoCount + 1, v.autoPayout + gained end
                if r.junk then
                    stacks, units, proceeds = stacks + 1, units + r.count, proceeds + gained
                end
                local now = C.Settings()
                record(v,{itemID=r.itemID,name=r.name,count=r.count,quality=r.quality,junk=r.junk,judged=r.judged,
                    source=automatic and "auto" or shortcut and "shortcut" or r.tab,received=gained})
                if now.merchantChat then A.VendorReceipt(r,gained) end
                if r.judged then
                    judged = judged + 1
                    if automatic then v.autoJudged = v.autoJudged + 1 end
                    if now.merchantChat then A.Warn(REASONS[r.judged]) end
                end
                v.progress = i / #batch
                i = i + 1
                if closing then return end
                draw(v)
                later(v, 0.06, send)
            elseif closing then return
            elseif attempts >= 20 then stop()
            else later(v, 0.1, confirm) end
        end
        v.confirm = confirm
        later(v, 0.1, confirm)
    end
    v.progress = 0
    draw(v)
    send()
end

-- The shortcut may only dispatch a reviewed, profitable stack. A held
-- price warning always needs an explicit action on the Held tab.
function M.Shortcut(entry)
    local v = M.visit
    if not v or v.job or v.pending or not v.tabs.profit or not allowed() then return false end
    for _,r in ipairs(v.groups.profit) do
        if not r.lock and r.itemID == entry.itemID and r.bag == entry.bag and r.slot == entry.slot and r.count == entry.count then
            dispatch(v,{r},false,true)
            return true
        end
    end
    return false
end

-- Only the confirmation owns this batch. Repeated Sell All clicks cannot accept it.
function M.Confirm(batch)
    local v=M.visit
    if v and batch and v.pending==batch and not v.job and A.MerchantOpen() then
        dispatch(v,batch,false)
    end
end

function M.Sell(row)
    local v = M.visit
    if not v or v.job or v.pending or not allowed() then return end
    if row then
        if v.tab == "sold" then return end
        for _, r in ipairs(v.groups[v.tab] or {}) do
            if row == r and not r.lock then dispatch(v, {r}, false); return end
        end
        return
    end
    local list = M.Selection(v)
    if #list > 0 then
        if C.Settings().confirmSellAll ~= false then v.pending = list; draw(v)
        else dispatch(v, list, false) end
    end
end

function M.Refresh(opening)
    local old = M.visit
    if not old or not allowed() then M.Close(); return end
    if old.job == "sell" then old.cancel = true; return end
    local s = C.Settings()
    local enabled = tabs(s)
    -- With auto-sell on, the Junk tab still holds the judged stacks that were not sold.
    if s.merchantWindow and old.judgedLeft then enabled.grey = true end
    local visible = enabled.grey or enabled.profit or enabled.held or enabled.sold
    if not visible and not (opening and s.autoSellGreys) then M.Close(); return end
    -- A fresh token invalidates delayed checks and old confirmations.
    local v = { kept = old.kept, sold = old.sold, received = old.received, autoCount = old.autoCount,
        autoPayout = old.autoPayout, autoJudged = old.autoJudged or 0, judgedLeft = old.judgedLeft,
        owner = A.CharKey(), notice = old.notice, tab = old.tab,
        job = "check", progress = 0, opening = opening == true, groups = {grey={}, profit={}, held={}} }
    v.tabs, v.visible = enabled, visible
    v.ledger = enabled.sold and old.ledger or {}
    v.groups.sold = v.ledger
    if enabled.sold then M.inventory = M.inventory or inventory() else M.inventory = nil end
    M.visit = v
    local spots, counts, complete = snapshot(v)
    local results, index = {}, 1
    local function check(i)
        local spot = spots[i]
        local r = inspect(v, spot, counts[spot.itemID])
        if r and not complete then r.lock, r.why, r.tab, r.judged = "unknown", "item", "held", nil end
        results[i] = r
    end
    local function finish()
        local g, judged = v.groups, {}
        for i = 1, #spots do
            local r = results[i]
            -- Judged stacks sort last in every batch.
            if r and r.judged then judged[#judged+1] = r
            elseif r and (enabled[r.tab] or (r.tab == "grey" and v.opening)) then
                local group = g[r.tab]
                group[#group + 1] = r
            end
        end
        -- A judged stack found after the automatic batch still needs a place to be sold from.
        if #judged > 0 and not v.opening and C.Settings().merchantWindow then enabled.grey, v.visible = true, true end
        for _, r in ipairs(judged) do
            if enabled.grey or v.opening then g.grey[#g.grey + 1] = r end
        end
        logVisit(results, #spots)
        local now = C.Settings()
        if v.opening and now.autoSellGreys and #g.grey > 0 then
            -- Judged stacks sell only with a way to report them, and no more than Buyback can return.
            local channel = now.merchantChat or (now.merchantWindow and now.merchantLedger)
            local batch, left, n = {}, {}, 0
            for _, r in ipairs(g.grey) do
                if not r.judged then batch[#batch+1] = r
                elseif channel and n < JUDGED_LIMIT then batch[#batch+1], n = r, n + 1
                else left[#left+1] = r end
            end
            v.judgedLeft = #left > 0 and now.merchantWindow or nil
            if v.judgedLeft then enabled.grey, v.visible = true, true end
            if #batch > 0 then dispatch(v, batch, true); return end
            g.grey = left
        end
        v.opening, v.job = false, nil
        if #g.grey == 0 then enabled.grey = false end
        if not (enabled.grey or enabled.profit or enabled.held or enabled.sold) then
            v.visible, v.tab = false, nil
            draw(v)
            return
        end
        if not enabled[v.tab] then
            M.selectedTab = nil
            -- Choose once after checks and any confirmed automatic sales.
            if enabled.sold and v.autoJudged > 0 and #v.ledger > 0 then v.tab = "sold"
            elseif enabled.held and #g.held > 0 and #g.profit == 0 then v.tab = "held"
            elseif enabled.grey then v.tab = "grey"
            elseif enabled.sold and v.autoCount > 0 and #v.ledger > 0 then v.tab = "sold"
            elseif enabled.profit then v.tab = "profit"
            elseif enabled.held then v.tab = "held"
            else v.tab = "sold" end
        end
        draw(v)
    end
    local function step()
        for _ = 1, 8 do
            if not spots[index] then break end
            check(index)
            index = index + 1
        end
        if index <= #spots then
            v.progress = (index - 1) / #spots
            draw(v)
            later(v, 0, step)
            return
        end
        -- Late data: check the Junk that was not ready once more before the automatic batch. That includes gray
        -- gear judged only because its appearance did not answer.
        local late = {}
        if v.opening then
            for i = 1, #spots do
                local r = results[i]
                if r and r.candidate and (r.lock == "unknown" or r.lock == "busy" or r.judged == "appearance") then late[#late+1] = i end
            end
        end
        if #late == 0 then finish(); return end
        later(v, 1, function()
            for _, i in ipairs(late) do check(i) end
            finish()
        end)
    end
    draw(v)
    later(v, 0, step)
end

-- The game's own Sell All Junk ignores every hold. Warn while it asks; never touch its button or its answer.
function M.SweepText()
    local n = M.sweep
    if not n then return end
    return n == 1 and L["The game will sell 1 held stack. Click Cancel to keep it."]
        or L["The game will sell %d held stacks. Click Cancel to keep them."]:format(n)
end

local function sweepHeld()
    local v, n = { kept = M.visit and M.visit.kept or M.kept or {}, owner = A.CharKey() }, 0
    snapshot(v)
    for _, stack in ipairs(A.BagStacks(true)) do
        local id = stack.itemID
        local name, unit = A.ItemInfo(id)
        -- A price that has not loaded here is still a price for the game.
        for _, spot in ipairs(stack.quality == 0 and (not name or R.Price(unit)) and stack.spots or {}) do
            spot.itemID = id
            local r = not A.JunkSkipsBag(spot.bag) and (inspect(v, spot, stack.qty) or "bound")
            -- A bound stack never reaches inspect, but the game sells it too.
            if r == "bound" and (v.kept[id] or C.IsIgnored(id) or ns.KeepThat.MerchantLock(id)
                or A.InEquipmentSet(id) or ns.OtherAddons.Hold(id))
                or type(r) == "table" and r.tab == "held" and r.lock ~= "busy" then n = n + 1 end
        end
    end
    return n
end

local function endSweep()
    if not M.sweep then return end
    M.sweep = nil
    if M.visit then draw(M.visit) end
end

local function watchSweep(token)
    if M.sweep and M.sweepToken == token and not (ns.state.atMerchant and A.Question() == token.question) then return endSweep() end
    if M.sweep and M.sweepToken == token and not A.After(.2, function() watchSweep(token) end) then endSweep() end
end

function M.OnSweep()
    if not (ns.db and C.Settings().vendorsEnabled ~= false and ns.state.atMerchant) then return end
    local ok, n = pcall(sweepHeld)
    if not ok then ns.Log.Failure("merchant", n); return end
    if n == 0 then endSweep(); return end
    M.sweep, M.sweepToken = n, { question = A.Question() or "closed" }
    ns.Log.Record("merchant", "sell-all-junk held=" .. n)
    if M.visit and M.visit.visible and ns.MerchantUI and ns.MerchantUI.open then draw(M.visit) else A.Warn(M.SweepText()) end
    watchSweep(M.sweepToken)
end
A.OnSellAllJunk(M.OnSweep)

local function start(opening)
    if not allowed() then return end
    M.kept = M.kept or {}
    M.visit = M.saved or {kept=M.kept,sold=0,received=0,autoCount=0,autoPayout=0,autoJudged=0}
    M.visit.tab = M.selectedTab
    M.saved = nil
    M.Refresh(opening)
end

function M.SettingsChanged()
    if not C.Settings().merchantWindow or not C.Settings().merchantLedger then M.saved = nil end
    if M.visit then M.Refresh()
    elseif ns.state.atMerchant then start(false) end
end

local visitID = 0
A.OnEvent("MERCHANT_SHOW", function()
    visitID = visitID + 1
    local token = visitID
    local s = C.Settings()
    if s.vendorsEnabled and s.merchantWindow and s.merchantLedger then M.inventory = inventory() end
    if s.vendorsEnabled and (s.merchantWindow or s.autoSellGreys) then
        A.After(0, function()
            if token == visitID and not M.visit and ns.state.atMerchant then
                local ok, err = pcall(start, true)
                if not ok then M.Close(); ns.Log.Failure("merchant", err) end
            end
        end)
    end
end)
A.OnEvent("MERCHANT_CLOSED", function()
    visitID = visitID + 1
    M.sweep = nil
    M.Close()
    M.saved, M.kept, M.selectedTab, M.logged = nil, nil, nil, nil
end)
A.OnEvent("PLAYER_REGEN_DISABLED", M.Close)
A.OnEvent("BAG_UPDATE_DELAYED", function()
    local v = M.visit
    if v and not v.job then later(v, 0.15, function() if not v.job then M.Refresh() end end) end
end)

-- Bag, buyback and money events can span several frames. Coalesce them before comparing snapshots.
local function queueObservation()
    local baseline = M.inventory
    if not baseline or baseline.queued then return end
    baseline.queued = true
    A.After(0.15,function()
        baseline.queued = nil
        local v = M.visit
        if v and M.inventory == baseline and allowed() then
            local count = v.sold
            observe(v)
            if v.sold ~= count and not v.job then draw(v) end
        end
    end)
end
A.OnEvent("MERCHANT_UPDATE",queueObservation)
A.OnEvent("PLAYER_MONEY",queueObservation)
A.OnEvent("BAG_UPDATE_DELAYED",queueObservation)
