-- The settings draft (Model/Draft.lua): edits and their errors, Apply and Cancel, the effective budget, what a field's edit
-- changes in the bags (a threshold crossing, a no-effect edit) and the buying lines. No frames.
package.path = "tests/?.lua;" .. package.path
local H = require("harness")
local eq = H.eq
local ns = {}
for _, f in ipairs({ "Locales/enUS.lua", "Model/Rules.lua", "Model/Format.lua", "Model/Money.lua", "Model/Finance.lua", "Model/Ledger.lua",
    "Model/Engine.lua", "Model/Flips.lua", "Model/Prices.lua", "Model/Confidence.lua", "Model/Layout.lua", "Model/Draft.lua", "Core/Defaults.lua", "UI/Rows.lua" }) do H.load(f, ns) end
local Dr, D, Rows, C, F = ns.Draft, ns.Defaults, ns.Rows, ns.Confidence, ns.Flips

local function live(over)
    local s = {}
    for k, v in pairs(D.settings) do s[k] = v end
    s.minPoints, s.minProfit, s.minMarginBp, s.house, s.budgetBp = 2, 10000, 3000, "faction", 1000
    for k, v in pairs(over or {}) do s[k] = v end
    return s
end
local function newDraft(s) return Dr.New(s, D.Parse, D.meta) end

-- 1. Edits: a bad value keeps the last valid value and says what to enter; a good one clears the message.
local s = live()
local d = newDraft(s)
eq(Dr.Valid(d), true, "a new draft is valid")
eq(Dr.Dirty(d), false, "and untouched")
eq(select(2, Dr.Edit(d, "minProfit", "abc")), "Enter a money amount such as 50s.", "money message")
eq(d.values.minProfit, 10000, "the last valid value stays")
eq(Dr.Text(d, "minProfit"), "abc", "the box keeps what was typed")
eq(Dr.Valid(d), false, "invalid: Apply is off")
eq(Dr.Apply(d, {}), nil, "nothing is written while invalid")
eq(select(2, Dr.Edit(d, "budgetBp", "101")), "Enter a percentage from 0 to 100.", "percent message")
eq(select(2, Dr.Edit(d, "flipQty", "0")), "Enter a whole number from 1 to 1000.", "whole number message with the range")
eq(Dr.Edit(d, "minProfit", "50s"), true, "a valid amount")
eq(d.values.minProfit, 5000, "50s")
eq(Dr.Text(d, "minProfit"), "50s", "as text the parser reads back")
eq(d.errors.minProfit, nil, "the message went")
eq(Dr.Edit(d, "minMarginBp", "20s"), true, "20s per 1g")
eq(d.values.minMarginBp, 2000, "one copper per gold of cost is one basis point")
eq(Dr.Text(d, "minMarginBp"), "20s", "shown as money")
eq(select(2, Dr.Edit(d, "windowDays", "1")), "Choose a lookback at least as long as the number of price days needed.", "an impossible trend window")
eq(d.values.windowDays, 14, "the lookback stays")
eq(select(2, Dr.Edit(d, "minPoints", "20")), "Choose a lookback at least as long as the number of price days needed.", "too many price days for the lookback")
eq(d.values.minPoints, 2, "the price days stay")
eq(Dr.Edit(d, "flipQty", "3"), true, "valid")
eq(Dr.Valid(d), false, "the earlier errors still hold")
Dr.Edit(d, "windowDays", "14"); Dr.Edit(d, "minPoints", "2"); Dr.Edit(d, "budgetBp", "10")
eq(Dr.Valid(d), true, "valid when every field is")

-- 2. A draft never writes: Apply copies into the table it is given, dropping the draft is Cancel.
local before = live()
local saved = live()
local d2 = newDraft(saved)
Dr.Edit(d2, "minProfit", "2g"); Dr.Set(d2, "house", "neutral"); Dr.Set(d2, "autoList", false); Dr.SetMode(d2, "fixed", 5000)
local function same(a, b) for k, v in pairs(a) do if b[k] ~= v then return false end end for k, v in pairs(b) do if a[k] ~= v then return false end end return true end
eq(same(saved, before), true, "edits left the saved settings exactly as they were")
eq(Dr.Dirty(d2), true, "dirty")
local fresh = newDraft(saved) -- Cancel: a new draft from the saved values
eq(Dr.Dirty(fresh), false, "Cancel restores the saved values")
eq(fresh.values.minProfit, before.minProfit, "the saved amount")
local target = live()
local changed = Dr.Apply(d2, target)
eq(table.concat(changed, ","), "minProfit,budgetCopper,autoList,house", "Apply names what changed")
eq(target.minProfit, 20000, "2g")
eq(target.budgetCopper, 5000, "fixed amount")
eq(target.house, "neutral", "house")
local d3 = newDraft(target)
eq(d3.mode, "fixed", "a saved fixed budget opens as Fixed amount")
Dr.SetMode(d3, "share")
eq(Dr.Settings(d3, target).budgetCopper, nil, "share mode drops the fixed amount")

-- 3. The budget the plan uses: 10% of 8g 65s is 86s 50c, shown as 86s.
local purse = 86500
local b = Dr.Budget(live(), purse)
eq(b.text, "10% of your 8g 65s is 86s.", "effective amount")
eq(b.exact, "The plan uses exactly 86s 50c.", "exact amount")
eq(b.copper, 8650, "the cap in copper")
local plan = F.Plan({ { kind = "flip", qualifies = true, buyUnit = 4000, basisTotal = 4000, profit = 3000, marginBp = 7000, sellUnit = 9000, itemID = 1, qty = 1 },
    { kind = "flip", qualifies = true, buyUnit = 4000, basisTotal = 4000, profit = 2900, marginBp = 7000, sellUnit = 9000, itemID = 2, qty = 1 },
    { kind = "flip", qualifies = true, buyUnit = 4000, basisTotal = 4000, profit = 2800, marginBp = 7000, sellUnit = 9000, itemID = 3, qty = 1 } }, b.copper, { minProfit = 0, minMarginBp = 0 }, false, { noPositionCap = true })
eq(plan.budget, 8650, "the plan uses 86s 50c")
eq(#plan.picks, 2, "two purchases fit")
local starter = Dr.Budget(live({ budgetBp = 500 }), purse)
eq(starter.text, "5% of your 8g 65s is 43s.", "Starter on the same purse")
eq(starter.exact, "The plan uses exactly 43s 25c.", "exact Starter amount")
eq(Dr.Budget(live({ budgetCopper = 3000 }), purse).text, "Your limit for this scan is 30s.", "fixed amount")
eq(Dr.Budget(live(), nil).text, "Your carried gold is unknown. Choose a fixed amount or wait for a gold reading.", "unknown gold")
eq(Dr.Budget(live({ budgetCopper = 3000 }), nil).copper, 3000, "a fixed budget needs no purse")
eq(Dr.Budget(live({ budgetCopper = 3000 }), nil).text, "Your limit for this scan is 30s. Your carried gold is unknown.", "and says the gold is unknown")
eq(Dr.Budget(live({ budgetCopper = 3000 }), 1000).copper, 1000, "a fixed budget never exceeds the gold carried")
eq(Dr.Budget(live({ budgetCopper = 3000 }), 1000).text, "Your carried gold is below your limit, so this scan can use 10s.", "and says so")

-- 4. Evaluation: a threshold crossing moves the item between groups; counts and money come from the same rows.
local TODAY = 100
local function obs(prices, last)
    local out = {}
    for i, p in ipairs(prices) do out[#out + 1] = { day = (last or TODAY) - (#prices - i), copper = p } end
    return out
end
local snap = { today = TODAY, house = "faction", rows = {}, rowsSorted = true,
    bags = { { itemID = 1, qty = 1, vendorUnit = 1000 },   -- the 4g item: one day of prices
             { itemID = 2, qty = 1, vendorUnit = 1000 },   -- three days of prices
             { itemID = 3, qty = 1, vendorUnit = 100000 } }, -- profit passes, return does not
    prices = { [1] = obs({ 40000 }), [2] = obs({ 40000, 40000, 40000 }), [3] = obs({ 130000, 130000, 130000 }) } }
local function evalFor(st)
    return Dr.EvalSell(snap, st, function(r)
        local points, lo, hi = C.Stats(snap.prices[r.itemID], TODAY, st.windowDays)
        return C.Rate({ points = points, lo = lo, hi = hi, scanDays = 3, provisional = r.provisional, minPoints = st.minPoints, worstCaseHouse = r.worstCaseHouse })
    end)
end
local function ctxFor(draft, extra)
    local c = { d = draft, live = live({ minPoints = 1 }), eval = evalFor, group = Rows.SellGroup, buy = nil, gold = purse,
        scan = { day = TODAY }, now = TODAY * 86400, memo = {}, houseOf = function(st) return st.house == "faction" and "faction" or nil end }
    for k, v in pairs(extra or {}) do c[k] = v end
    return c
end
local function groupOf(rows, id)
    for _, r in ipairs(rows) do if r.itemID == id then return Rows.SellGroup(r) end end
end
local atOne, atTwo = evalFor(live({ minPoints = 1 })), evalFor(live({ minPoints = 2 }))
eq(groupOf(atOne, 1), "meets", "at 1 day the 4g item is in Meets your profit goals")
eq(groupOf(atTwo, 1), "waiting", "at 2 days it moves behind the disclosure")
eq(groupOf(atTwo, 2), "meets", "an item with three days stays")
eq(groupOf(atOne, 3), "return", "the return goal blocks the third item")
local function entriesFor(rows, st)
    local out, group = {}, nil
    for _, e in ipairs(Rows.Sell({ rows = rows, settings = st, page = "sell", open = { waiting = true }, scan = { day = TODAY }, today = TODAY, now = TODAY * 86400, hasAuctionator = true, atAH = false, house = "faction" })) do
        if e.kind == "header" then group = e.group elseif e.kind == "disclosure" then group = "waiting" elseif e.kind == "row" then out[e.itemID] = group end
    end
    return out
end
eq(entriesFor(atOne, live({ minPoints = 1 }))[1], "meets", "the preview lists the item under Meets at 1 day")
eq(entriesFor(atTwo, live({ minPoints = 2 }))[1], "waiting", "and under the waiting disclosure at 2 days")

local d4 = newDraft(live({ minPoints = 1 }))
Dr.Edit(d4, "minPoints", "2")
local f = Dr.Field(ctxFor(d4), "minPoints")
eq(f.lines[1].role, "saved", "the saved value first")
eq(f.lines[1].text:find("At 1 day, 3 of 3 bag items have enough price history. Of these, 2 meet your profit goals for a projected", 1, true) == 1, true, "saved line: " .. f.lines[1].text)
eq(f.lines[2].role, "draft", "then the draft")
eq(f.lines[2].text:find("At 2 days, 2 of 3 bag items have enough price history. Of these, 1 meet your profit goals", 1, true) == 1, true, "draft line: " .. f.lines[2].text)
eq(f.lines[2].text:find("1 bag item is waiting for more price days.", 1, true) == nil, true, "the waiting count is not repeated in the line")
local waiting = Dr.Result(Dr.Summary(atTwo, Rows.SellGroup))
eq(waiting:find("1 bag item is waiting for more price days.", 1, true) ~= nil, true, "the result line counts the waiting item")
eq(Dr.Result(Dr.Summary({}, Rows.SellGroup)), "Your bags are empty.", "empty bags")
eq(Dr.Result(nil), "Your bag contents are loading.", "unknown bags are not zero")
eq(Dr.Result(Dr.Summary(evalFor(live({ minPoints = 1, minProfit = 100000000 })), Rows.SellGroup)):find("No bag items meet your goals.", 1, true) == 1, true, "zero qualifying is its own sentence")

-- All items waiting: the one-day-short line.
local dAll = newDraft(live({ minPoints = 1 }))
snap.prices = { [1] = obs({ 40000 }), [2] = obs({ 40000 }), [3] = obs({ 130000 }) }
Dr.Edit(dAll, "minPoints", "2")
local fa = Dr.Field(ctxFor(dAll), "minPoints")
eq(fa.lines[2].text, "At 2 days, 0 of 3 bag items have enough price history. All 3 are waiting for another price day.", "none have enough history")
snap.prices = { [1] = obs({ 40000 }), [2] = obs({ 40000, 40000, 40000 }), [3] = obs({ 130000, 130000, 130000 }) }

-- 5. A no-effect edit explains the remaining blocker (the return goal), from the same rows.
local d5 = newDraft(live({ minPoints = 1, minProfit = 10000 }))
Dr.Edit(d5, "minProfit", "1000g")
local g = Dr.Field(ctxFor(d5), "minProfit")
eq(g.lines[1].role, "saved", "saved line")
eq(g.lines[2].role, "draft", "a higher profit goal changes who qualifies")
eq(g.lines[2].text, "At 1000g 0s per stack, no bag items meet both goals.", "none meet it")
-- lowering the stack goal changes nothing: the third item is held back by the return goal, not by the stack goal
local d6 = newDraft(live({ minPoints = 1, minProfit = 10000 }))
Dr.Edit(d6, "minProfit", "1s")
local h = Dr.Field(ctxFor(d6), "minProfit")
eq(h.lines[2].role, "same", "the same items qualify")
eq(h.lines[2].text, "The same 2 items qualify. The other priced item still falls below your return goal.", "and the blocker is named")

-- 6. Before the first edit: the saved value and a labeled alternative; Starter's ladder value or an adjacent one.
local d7 = newDraft(live({ minPoints = 1, minProfit = 10000 }))
local k = Dr.Field(ctxFor(d7), "minProfit")
eq(k.lines[1].role, "saved", "the current value")
eq(k.lines[2].role, "preview", "labeled as a preview")
eq(k.lines[2].text, "Preview of another value.", "the label")
eq(k.lines[3].role == "alternative" or k.lines[3].role == "same", true, "then the alternative")
eq(Dr.Alternative(d7, "minProfit", 10000), 5000, "the nearest distinct value")
eq(Dr.Alternative(d7, "minPoints", 30), 29, "an adjacent whole number at the top")
eq(Dr.Alternative(d7, "minPoints", 3), 4, "an adjacent whole number")
local realPresets = Dr.PRESETS
Dr.PRESETS = { Starter = { minProfit = 1000 }, Strict = { minProfit = 10000 } }
eq(Dr.Alternative(d7, "minProfit", 5000), 1000, "a preset value takes the place of the ladder (the hook for step 4)")
Dr.PRESETS = realPresets

-- 7. Days and diagnostics.
local d8 = newDraft(live({ minPoints = 1 }))
Dr.Edit(d8, "maxAgeDays", "0")
local a = Dr.Field(ctxFor(d8), "maxAgeDays")
eq(a.diag, "3 bag items have prices within this limit.", "age diagnostic")
local zero = Dr.Field(ctxFor(d8, { eval = function() return {} end }), "windowDays")
eq(zero.diag, "0 bag items have a usual price in this period.", "a diagnostic even when the count is zero")
eq(Dr.Field(ctxFor(d8), "remindHours").lines[1].text, "This changes the reminder only.", "reminder edits")
eq(Dr.Field(ctxFor(d8, { scan = {} }), "remindHours").diag, "A reminder is due at your next visit.", "never scanned: due")
eq(Dr.Field(ctxFor(d8, { scan = { time = TODAY * 86400 - 60 }, now = TODAY * 86400 }), "remindHours").diag, "Your scan is recent enough.", "fresh scan")

-- 8. Buying lines: saved against draft, and the plan that has not arrived yet.
local d9 = newDraft(live())
Dr.Edit(d9, "budgetBp", "5")
local function buyFor(st)
    if st.budgetBp == 500 then return { picks = 1, spent = 3000, units = 1, budget = 4325 } end
    return { picks = 2, spent = 6000, units = 2, budget = 8650 }
end
local bl = Dr.Field(ctxFor(d9, { buy = buyFor }), "budgetBp")
eq(bl.lines[1].text, "At 86s, 2 purchases fit for 60s.", "saved plan")
eq(bl.lines[2].text, "At 43s, 1 purchase fits for 30s.", "draft plan")
local pending = Dr.Field(ctxFor(d9, { buy = function(st) if st.budgetBp == 500 then return nil end return buyFor(st) end }), "budgetBp")
eq(pending.lines[2].text, "Updating the buying plan.", "the plan is on its way")
eq(pending.pending, true, "and the field knows")
eq(Dr.BuyLine("5s", { picks = 0, spent = 0 }), "At 5s, no purchase fits.", "no purchase")
local d10 = newDraft(live())
local alt = Dr.Field(ctxFor(d10, { buy = buyFor }), "budgetBp")
eq(alt.lines[2].role, "preview", "before an edit the budget compares with another share")
eq(alt.lines[3].text, "At 43s, 1 purchase fits for 30s.", "Starter's share")

-- 7. Presets (Starter, Balanced, Strict): the four values together, Custom on any edit, Cancel restores, an old account.
eq(Dr.PRESETS.starter.minPoints, 3, "Starter 3 days")
eq(Dr.PRESETS.starter.minProfit, 1000, "Starter 10s per stack")
eq(Dr.PRESETS.starter.minMarginBp, 1000, "Starter 10s per 1g of cost")
eq(Dr.PRESETS.starter.budgetBp, 500, "Starter 5% budget")
eq(Dr.PRESETS.balanced.minPoints, 5, "Balanced 5 days")
eq(Dr.PRESETS.balanced.minProfit, 5000, "Balanced 50s")
eq(Dr.PRESETS.balanced.minMarginBp, 2000, "Balanced 20s per 1g")
eq(Dr.PRESETS.balanced.budgetBp, 1000, "Balanced 10%")
eq(Dr.PRESETS.strict.minPoints, 7, "Strict 7 days")
eq(Dr.PRESETS.strict.minProfit, 10000, "Strict 1g")
eq(Dr.PRESETS.strict.minMarginBp, 3000, "Strict 30s per 1g")
eq(Dr.PRESETS.strict.budgetBp, 500, "Strict 5%")
local saved8 = live({ minPoints = 4, minProfit = 20000, minMarginBp = 500, budgetBp = 700, budgetCopper = 9000, windowDays = 14 })
local p = newDraft(saved8)
eq(Dr.Preset(p), "custom", "saved values that match no preset show Custom")
eq(Dr.PresetLines(p)[1], "You changed a number in Advanced. Your strategy is Custom.", "the Custom description")
eq(Dr.SelectPreset(p, "balanced"), true, "Balanced fits")
eq(Dr.Preset(p), "balanced", "the control shows Balanced")
eq(p.values.minPoints, 5, "days")
eq(p.values.minProfit, 5000, "profit")
eq(p.values.minMarginBp, 2000, "return")
eq(p.values.budgetBp, 1000, "budget share")
eq(p.values.budgetCopper, nil, "a fixed amount gives way to the share")
eq(p.mode, "share", "share mode")
eq(saved8.minProfit, 20000, "nothing was saved")
eq(Dr.Dirty(p), true, "Apply has something to write")
local lines = Dr.PresetLines(p)
eq(lines[1], "Wait for prices on five days and look for at least 50s per stack.", "the dropdown description")
eq(lines[2], "Price days needed: 5. Profit per stack: 50s. Profit per 1g of cost: 20s. Buying limit: 10% of carried gold.", "all four values, budget included")
local ds = newDraft(live({ minPoints = 3, minProfit = 1000, minMarginBp = 1000, budgetBp = 500 }))
eq(Dr.Preset(ds), "starter", "saved Starter values show Starter")
eq(Dr.PresetLines(ds)[1], "See small gains from three days of prices.", "Starter description")
eq(Dr.PresetLines(ds)[2], "Price days needed: 3. Profit per stack: 10s. Profit per 1g of cost: 10s. Buying limit: 5% of carried gold.", "Starter values")
Dr.SelectPreset(ds, "strict")
eq(Dr.PresetLines(ds)[1], "Wait for a week of price observations and look for at least 1g per stack.", "Strict description")
eq(Dr.PresetLines(ds)[2], "Price days needed: 7. Profit per stack: 1g. Profit per 1g of cost: 30s. Buying limit: 5% of carried gold.", "Strict values")
-- any edit of a preset value selects Custom
for _, e in ipairs({ { "minPoints", "4" }, { "minProfit", "2g" }, { "minMarginBp", "5s" }, { "budgetBp", "7" } }) do
    local q = newDraft(live({ minPoints = 1, minProfit = 1000, minMarginBp = 1000, budgetBp = 500 }))
    Dr.SelectPreset(q, "balanced")
    eq(Dr.Preset(q), "balanced", "chosen")
    Dr.Edit(q, e[1], e[2])
    eq(Dr.Preset(q), "custom", "editing " .. e[1] .. " selects Custom")
end
local q2 = newDraft(live({ minPoints = 1, minProfit = 1000, minMarginBp = 1000, budgetBp = 500 }))
Dr.SelectPreset(q2, "strict"); Dr.SetMode(q2, "fixed", 100)
eq(Dr.Preset(q2), "custom", "a fixed budget selects Custom")
Dr.SelectPreset(q2, "custom")
eq(Dr.Preset(q2), "custom", "picking Custom changes nothing: it is read-only")
local q3 = newDraft(live({ minPoints = 3, minProfit = 1000, minMarginBp = 1000, budgetBp = 500 }))
eq(Dr.Preset(q3), "starter", "the new-account numbers read Starter")
Dr.SelectPreset(q3, "custom")
eq(Dr.Preset(q3), "starter", "Custom cannot be picked on a preset")
Dr.SelectPreset(q2, "strict")
eq(q2.mode, "share", "a preset brings the share budget back")
Dr.Set(q2, "budgetBp", 600)
eq(Dr.Preset(q2), "custom", "a changed share selects Custom")
Dr.SelectPreset(q2, "custom")
eq(q2.values.budgetBp, 600, "choosing Custom keeps the values")
-- the lookback must cover the price days: a Strict choice with a 5 day lookback says so and shows Custom
local q3 = newDraft(live({ windowDays = 5, minPoints = 2 }))
local okc, why = Dr.SelectPreset(q3, "strict")
eq(okc, false, "7 days do not fit a 5 day lookback")
eq(why, "Choose a lookback at least as long as the number of price days needed.", "and the player is told")
eq(Dr.Preset(q3), "custom", "shown as Custom")
-- Cancel (a new draft from the saved values) restores everything
local cancelled = newDraft(saved8)
eq(Dr.Preset(cancelled), "custom", "after Cancel the saved values show again")
eq(cancelled.values.minProfit, 20000, "profit restored")
eq(cancelled.values.budgetCopper, 9000, "fixed amount restored")
eq(cancelled.mode, "fixed", "mode restored")
-- Apply writes the preset into the settings
local tgt = live({ minPoints = 4, minProfit = 20000, minMarginBp = 500, budgetBp = 700 })
local pa = newDraft(tgt)
Dr.SelectPreset(pa, "starter")
Dr.Apply(pa, tgt)
eq(tgt.minPoints, 3, "Apply writes days")
eq(tgt.minProfit, 1000, "profit")
eq(tgt.minMarginBp, 1000, "return")
eq(tgt.budgetBp, 500, "budget")
eq(Dr.PresetOf(tgt, "share"), "starter", "and the saved values show Starter")
-- Starter budget against an 8g 65s purse: 43s displayed, 43s 25c planned
local sb = Dr.Budget(Dr.Settings(pa, tgt), purse)
eq(sb.text, "5% of your 8g 65s is 43s.", "Starter displays 43s")
eq(sb.exact, "The plan uses exactly 43s 25c.", "and shows the exact amount")
eq(sb.copper, 4325, "and plans with 43s 25c")
-- A character whose items have several days of history: Balanced gives the same Sell preview as the same Custom values.
snap.prices = { [1] = obs({ 40000, 40000, 40000, 40000, 40000 }), [2] = obs({ 40000, 40000, 40000, 40000, 40000, 40000 }), [3] = obs({ 130000, 130000, 130000, 130000, 130000 }) }
local base7 = live({ minPoints = 1, minProfit = 10000, minMarginBp = 3000, budgetBp = 1000 })
local viaPreset, viaCustom = newDraft(base7), newDraft(base7)
Dr.SelectPreset(viaPreset, "balanced")
Dr.Edit(viaCustom, "minPoints", "5"); Dr.Edit(viaCustom, "minProfit", "50s"); Dr.Edit(viaCustom, "minMarginBp", "20s"); Dr.Edit(viaCustom, "budgetBp", "10")
eq(Dr.Preset(viaCustom), "custom", "the Custom draft shows Custom")
local a1, a2 = evalFor(Dr.Settings(viaPreset, base7)), evalFor(Dr.Settings(viaCustom, base7))
local summaryA, summaryB = Dr.Summary(a1, Rows.SellGroup), Dr.Summary(a2, Rows.SellGroup)
eq(Dr.Result(summaryA), Dr.Result(summaryB), "the same result line")
eq(#a1, #a2, "the same rows")
for i = 1, #a1 do
    eq(a1[i].itemID, a2[i].itemID, "same order " .. i)
    eq(Rows.SellGroup(a1[i]), Rows.SellGroup(a2[i]), "same group " .. i)
    eq(a1[i].profit, a2[i].profit, "same profit " .. i)
end
eq(summaryA.meets > 0, true, "and the result is not empty")
snap.prices = { [1] = obs({ 40000 }), [2] = obs({ 40000, 40000, 40000 }), [3] = obs({ 130000, 130000, 130000 }) }
-- Alternatives: a slider uses an adjacent whole number even with presets; a goal uses the nearest other preset value.
eq(Dr.Alternative(newDraft(live()), "minPoints", 3), 4, "days: adjacent")
eq(Dr.Alternative(newDraft(live()), "minProfit", 5000), 1000, "profit: the nearest distinct preset value")

H.done()
