-- The settings draft and what an edit changes (docs/ux-settings-v2.md section C). Pure Lua, no game globals.
-- A draft holds the player's unapplied edits next to the saved values. It never writes a setting: Apply copies the valid
-- values into the table it is given, and Cancel is dropping the draft. Evaluations run on settings tables built from the
-- draft (D.Settings), through the same Engine, Confidence and Flips as the live model, so a comparison is always two
-- evaluations of the same bags with one field apart. No money arithmetic here but additions of projected profits
-- and the budget (Rules.Share through Flips.ScanBudget): fees, trends and margins stay in Rules.
local _, ns = ...
local L, R, Fmt, F, E = ns.L, ns.Rules, ns.Format, ns.Flips, ns.Engine
local D = {}
ns.Draft = D

-- The fields the Settings pages edit through a draft, and the page that shows each.
D.KEYS = { "minPoints", "minProfit", "minMarginBp", "budgetBp", "budgetCopper", "autoList", "maxAgeDays", "windowDays",
    "flipQty", "remindHours", "house" }
D.PAGE = { minPoints = "sell", minProfit = "sell", minMarginBp = "sell", budgetBp = "budget", budgetCopper = "budget",
    autoList = "budget", maxAgeDays = "advanced", windowDays = "advanced", flipQty = "advanced", remindHours = "advanced",
    house = "advanced" }
-- A budget edit is one field: the share and the fixed amount together decide the amount.
D.GROUP = { budgetBp = "budget", budgetCopper = "budget" }
D.GROUPS = { budget = { "budgetBp", "budgetCopper" } }
-- Fields that move the Sell rows, and fields that move the buying plan.
D.SELL_KEYS = { minPoints = true, minProfit = true, minMarginBp = true, maxAgeDays = true, windowDays = true, house = true }
D.BUY_KEYS = { minPoints = true, minProfit = true, minMarginBp = true, maxAgeDays = true, windowDays = true, house = true,
    flipQty = true, budget = true }
-- Of those, the ones that change which scan items qualify (the rest only re-plan the cached candidates).
D.FLIP_KEYS = { minPoints = true, minProfit = true, minMarginBp = true, maxAgeDays = true, windowDays = true, house = true,
    flipQty = true }

-- The presets (docs/ux-settings-v2.md section C): the four goal values a player picks together. Starter is also the
-- explicit settings profile of a new account (Core/Defaults.lua passes it to Rules as settings; the calculator's own
-- fallback defaults stay 1g and 30%). A preset value is the first alternative shown in a preview. Money values are copper;
-- one copper per 1g of cost is one basis point, so 10s per 1g is 1000 bp.
D.PRESETS = {
    starter = { minPoints = 3, minProfit = 1000, minMarginBp = 1000, budgetBp = 500 },
    balanced = { minPoints = 5, minProfit = 5000, minMarginBp = 2000, budgetBp = 1000 },
    strict = { minPoints = 7, minProfit = 10000, minMarginBp = 3000, budgetBp = 500 },
}
D.PRESET_ORDER = { "starter", "balanced", "strict", "custom" }
D.PRESET_KEYS = { "minPoints", "minProfit", "minMarginBp", "budgetBp" }
local PRESET_EDIT = { minPoints = true, minProfit = true, minMarginBp = true, budgetBp = true, budgetCopper = true }
-- Values shown as the other choice when no preset names one (money fields and the budget share).
D.LADDER = { minProfit = { 1000, 5000, 10000 }, minMarginBp = { 1000, 2000, 3000 }, budgetBp = { 500, 1000 } }

---- The draft -----------------------------------------------------------------------------------------

local function copyKeys(from)
    local out = {}
    for _, k in ipairs(D.KEYS) do out[k] = from[k] end
    return out
end

-- parse(key, text) -> ok, value | false, reason (Defaults.Parse); meta = Defaults.meta (the ranges of the whole numbers).
function D.New(saved, parse, meta)
    return { saved = copyKeys(saved), values = copyKeys(saved), text = {}, errors = {}, parse = parse, meta = meta or {},
        mode = saved.budgetCopper ~= nil and "fixed" or "share", savedMode = saved.budgetCopper ~= nil and "fixed" or "share", rev = 0 }
end

local function touch(d) d.rev = d.rev + 1 end

-- The text of an edit box for a saved value: money as 12g 5s 3c with the parts it has (the parser reads this back).
function D.MoneyText(copper)
    local g, s, c = R.Split(copper)
    if not g then return "" end
    local out = {}
    if g > 0 then out[#out + 1] = ("%dg"):format(g) end
    if s > 0 then out[#out + 1] = ("%ds"):format(s) end
    if c > 0 or #out == 0 then out[#out + 1] = ("%dc"):format(c) end
    return table.concat(out, " ")
end

-- The edit-box text of a field: what the player typed while it is invalid, else the value.
function D.Text(d, key)
    if d.text[key] ~= nil then return d.text[key] end
    local v = d.values[key]
    if v == nil then return "" end
    if key == "minProfit" or key == "budgetCopper" or key == "minMarginBp" then return D.MoneyText(v) end
    if key == "budgetBp" then
        local whole = R.IDiv(v, 100)
        return v - whole * 100 == 0 and tostring(whole) or ("%d.%02d"):format(whole, v - whole * 100)
    end
    return tostring(v)
end

local MONEY, PERCENT = "money", "percent"
local function kindOf(d, key)
    if key == "minProfit" or key == "budgetCopper" or key == "minMarginBp" then return MONEY end
    if key == "budgetBp" then return PERCENT end
    return "int"
end

local function badInput(d, key)
    local kind = kindOf(d, key)
    if kind == MONEY then return L["Enter a money amount such as 50s."] end
    if kind == PERCENT then return L["Enter a percentage from 0 to 100."] end
    local m = d.meta[key] or {}
    return L["Enter a whole number from %d to %d."]:format(m.min or 0, m.max or 1000000)
end

-- Parses an edit of one field. Returns true, or false and the sentence for the player. An invalid edit keeps the text for
-- the box and the last valid value for the preview.
function D.Edit(d, key, input)
    input = tostring(input == nil and "" or input)
    local ok, v
    if PRESET_EDIT[key] then d.preset = "custom" end
    if key == "minMarginBp" then -- one copper per 1g of cost is one basis point: the field is a money amount
        local n = F.ParseMoney(input:lower())
        if n ~= nil and n <= ((d.meta.minMarginBp or {}).max or 100000) then ok, v = true, n end
    elseif key == "budgetCopper" then
        local n = F.ParseMoney(input:lower())
        if n ~= nil then ok, v = true, n end
    elseif key == "minProfit" then
        local n = F.ParseMoney(input:lower())
        if n ~= nil then ok, v = true, n end
    else
        ok, v = d.parse(key, input)
        if ok == false then ok = nil end
    end
    if not ok then
        d.text[key], d.errors[key] = input, badInput(d, key)
        touch(d)
        return false, d.errors[key]
    end
    -- the trend needs at least as many days of lookback as price days
    local points, window = d.values.minPoints, d.values.windowDays
    if key == "minPoints" then points = v elseif key == "windowDays" then window = v end
    if (key == "minPoints" or key == "windowDays") and points > window then
        d.text[key], d.errors[key] = input, L["Choose a lookback at least as long as the number of price days needed."]
        touch(d)
        return false, d.errors[key]
    end
    d.values[key], d.text[key], d.errors[key] = v, nil, nil
    touch(d)
    return true
end

-- A field without text (a toggle, a choice, a slider value).
function D.Set(d, key, value)
    if PRESET_EDIT[key] then d.preset = "custom" end
    if key == "minPoints" or key == "windowDays" then return D.Edit(d, key, tostring(value)) end
    d.values[key], d.text[key], d.errors[key] = value, nil, nil
    touch(d)
    return true
end

-- Spend up to: "share" (a percent of the gold carried) or "fixed" (an amount). seed is the amount a fixed budget starts from.
function D.SetMode(d, mode, seed)
    if d.mode == mode then return end
    d.preset = "custom"
    d.mode = mode
    d.errors.budgetCopper, d.text.budgetCopper = nil, nil
    if mode == "fixed" then
        d.values.budgetCopper = d.saved.budgetCopper or seed or 0
    else
        d.values.budgetCopper = nil
    end
    touch(d)
end

---- Presets ---------------------------------------------------------------------------------------------

-- The preset whose four values (and a share budget) the table holds, else nil.
function D.PresetOf(values, mode)
    if mode == "fixed" then return nil end
    for _, name in ipairs(D.PRESET_ORDER) do
        local p = D.PRESETS[name]
        if p then
            local all = true
            for _, k in ipairs(D.PRESET_KEYS) do if values[k] ~= p[k] then all = false; break end end
            if all then return name end
        end
    end
end

-- The preset the Preset control shows: the one chosen, else the one the values match, else "custom".
function D.Preset(d) return d.preset or D.PresetOf(d.values, d.mode) or "custom" end

-- Chooses a preset: its four values go into the draft (the share budget too). "custom" keeps the values. Nothing is saved.
-- Returns true, or false and the sentence for the player when a value does not fit (a lookback shorter than the price days).
function D.SelectPreset(d, name)
    local p = D.PRESETS[name]
    if not p then return true end -- Custom is read-only: the dial shows it, a player cannot pick it
    local ok, why = D.Edit(d, "minPoints", tostring(p.minPoints))
    for _, k in ipairs({ "minProfit", "minMarginBp", "budgetBp" }) do
        d.values[k], d.text[k], d.errors[k] = p[k], nil, nil
    end
    if d.mode ~= "share" then
        d.mode = "share"
        d.errors.budgetCopper, d.text.budgetCopper, d.values.budgetCopper = nil, nil, nil
    end
    d.preset = ok and name or "custom"
    touch(d)
    return ok, why
end

-- The text under the Preset control: what the choice means and all four values, the buying budget included.
function D.PresetLines(d)
    local name = D.Preset(d)
    local p = D.PRESETS[name]
    if not p then return { L["You changed a number in Advanced. Your strategy is Custom."] } end
    local desc = { starter = L["See small gains from three days of prices."],
        balanced = L["Wait for prices on five days and look for at least 50s per stack."],
        strict = L["Wait for a week of price observations and look for at least 1g per stack."] }
    return { desc[name], L["Price days needed: %d. Profit per stack: %s. Profit per 1g of cost: %s. Buying limit: %s of carried gold."]
        :format(p.minPoints, D.MoneyText(p.minProfit), D.MoneyText(p.minMarginBp), D.Percent(p.budgetBp)) }
end

function D.Valid(d) return next(d.errors) == nil end

local function same(a, b) return a == b end
function D.Edited(d, key)
    local group = D.GROUPS[key] or { key }
    for _, k in ipairs(group) do if not same(d.values[k], d.saved[k]) then return true end end
    if key == "budget" and d.mode ~= d.savedMode then return true end
    return false
end

-- Whether Apply has something to write.
function D.Dirty(d)
    for _, k in ipairs(D.KEYS) do if d.errors[k] or not same(d.values[k], d.saved[k]) then return true end end
    return d.mode ~= d.savedMode
end

-- The settings with the draft's valid values on top of base (the live settings table); budgetCopper is nil in share mode.
function D.Settings(d, base)
    local out = {}
    for k, v in pairs(base) do out[k] = v end
    for _, k in ipairs(D.KEYS) do out[k] = d.values[k] end
    if d.mode == "share" then out.budgetCopper = nil end
    return out
end

-- The same settings with one field (or group) at its saved value, or at another value.
function D.WithSaved(d, s, group)
    local out = {}
    for k, v in pairs(s) do out[k] = v end
    for _, k in ipairs(D.GROUPS[group] or { group }) do out[k] = d.saved[k] end
    return out
end

function D.With(s, key, value)
    local out = {}
    for k, v in pairs(s) do out[k] = v end
    out[key] = value
    return out
end

-- Writes the valid draft into target (the live settings); returns the keys that changed, in key order. Nothing when invalid.
function D.Apply(d, target)
    if not D.Valid(d) then return nil end
    local changed = {}
    for _, k in ipairs(D.KEYS) do
        local v = d.values[k]
        if k == "budgetCopper" and d.mode == "share" then v = nil end
        if not same(target[k], v) then changed[#changed + 1] = k end
        target[k] = v
    end
    return changed
end

-- A key that tells two settings tables apart, for caching evaluations.
function D.SettingsKey(s)
    local out = {}
    for _, k in ipairs(D.KEYS) do out[#out + 1] = tostring(s[k]) end
    out[#out + 1] = tostring(s.requireSupply)
    return table.concat(out, "|")
end

-- The part of the key that changes which scan items qualify.
function D.FlipKey(s)
    local out = {}
    for _, k in ipairs(D.KEYS) do if D.FLIP_KEYS[k] then out[#out + 1] = tostring(s[k]) end end
    out[#out + 1] = tostring(s.requireSupply)
    return table.concat(out, "|")
end

---- The other choice -----------------------------------------------------------------------------------

-- The nearest distinct value to show before the first edit: a preset's value, else the ladder's, else the next whole
-- number (one higher, or one lower at the top). nil when there is none.
function D.Alternative(d, key, value)
    local set, seen = {}, {}
    local m0 = d.meta[key]
    for _, preset in pairs(m0 and m0.type == "int" and {} or D.PRESETS) do -- a slider uses an adjacent whole number
        local v = preset[key]
        if v ~= nil and v ~= value and not seen[v] then seen[v] = true; set[#set + 1] = v end
    end
    if #set == 0 then
        for _, v in ipairs(D.LADDER[key] or {}) do if v ~= value then set[#set + 1] = v end end
    end
    if #set == 0 then
        local m = d.meta[key]
        if m and m.type == "int" and type(value) == "number" then
            if value + 1 <= (m.max or value + 1) then return value + 1 end
            if value - 1 >= (m.min or 0) then return value - 1 end
        end
        return nil
    end
    local best
    for _, v in ipairs(set) do
        local gap, bestGap = math.abs(v - value), best and math.abs(best - value)
        if not best or gap < bestGap or (gap == bestGap and v > best) then best = v end
    end
    return best
end

---- Evaluating Sell rows -----------------------------------------------------------------------------------

-- Rows of one evaluation: the Engine's sell rows for the bags in snap under settings s, each rated by rate(row), with
-- the KeepThat mark and the shown flag set the way Core.Refresh does. hoard(itemID) may be nil.
function D.EvalSell(snap, s, rate, hoard)
    local rows = E.Opportunities(snap, s)
    local out = {}
    for _, r in ipairs(rows) do
        if r.kind == "sell" then
            if hoard and hoard(r.itemID) then r.hoard = true end
            r.conf = rate(r)
            r.shown = r.qualifies and not r.conf.hide and not r.hoard
            out[#out + 1] = r
        end
    end
    return out
end

local REASONS = { "hold", "kept", "needs", "vendor", "profit", "return" }

-- Counts of a row list: { total, waiting, meets, profit (sum of the projected profits of the meeting rows), ids (the
-- meeting items), groups = { kept =, needs =, vendor =, profit =, ["return"] = }, minPoints (fewest price days of any
-- row), priced (rows with a price in the age limit), trended (rows with a usual price) }. nil rows: unknown bags.
function D.Summary(rows, groupOf)
    if rows == nil then return nil end
    local s = { total = 0, waiting = 0, meets = 0, profit = 0, ids = {}, groups = { hold = 0, kept = 0, needs = 0, vendor = 0, profit = 0, ["return"] = 0 },
        priced = 0, trended = 0 }
    for _, r in ipairs(rows) do
        s.total = s.total + 1
        local g = groupOf(r)
        local pts = r.conf and r.conf.points or 0
        if s.minPoints == nil or pts < s.minPoints then s.minPoints = pts end
        if r.age ~= nil then s.priced = s.priced + 1 end
        if r.trendUnit ~= nil then s.trended = s.trended + 1 end
        if g == "waiting" then s.waiting = s.waiting + 1
        elseif g == "meets" then
            s.meets, s.ids[r.itemID] = s.meets + 1, true
            if r.profit then s.profit = s.profit + r.profit end
        else s.groups[g] = s.groups[g] + 1 end
    end
    return s
end

local function sameItems(a, b)
    if a.meets ~= b.meets or a.waiting ~= b.waiting then return false end
    for id in pairs(a.ids) do if not b.ids[id] then return false end end
    return true
end

local function money(c) return Fmt.Money(c, "projected") end

-- A percent of whole points without a decimal when it is whole: 1000 -> "10%".
local function percent(bp)
    local whole = R.IDiv(bp, 100)
    if bp - whole * 100 == 0 then return L["%d%%"]:format(whole) end
    return Fmt.Percent(bp)
end
D.Percent = percent

-- The fee a house type takes, as text.
local function feeText(house)
    local cut = R.CutRateBp(house)
    return percent(cut)
end
-- Only a faction or neutral house is known; any other setting is read as the neutral cut by Rules.
local function houseKind(c, s) return c.houseOf and c.houseOf(s) or nil end

---- Sentences ------------------------------------------------------------------------------------------------

local WAITING = {
    one = L["1 bag item is waiting for more price days."],
    many = L["%d bag items are waiting for more price days."],
}
local function waitingSentence(n) return n == 1 and WAITING.one or WAITING.many:format(n) end

local REASON_TEXT = {
    hold = { L["1 bag item is held because the price dipped below 85% of the usual price."], L["%d bag items are held because the price dipped below 85%% of the usual price."] },
    kept = { L["1 bag item is kept or unavailable to sell."], L["%d bag items are kept or unavailable to sell."] },
    needs = { L["1 bag item still needs a price or cost."], L["%d bag items still need a price or cost."] },
    vendor = { L["1 bag item sells for at least as much at a vendor."], L["%d bag items sell for at least as much at a vendor."] },
    profit = { L["The other priced item still falls below your profit goal."], L["The other %d priced items still fall below your profit goal."] },
    ["return"] = { L["The other priced item still falls below your return goal."], L["The other %d priced items still fall below your return goal."] },
}
local function reasonSentence(g, n)
    local t = REASON_TEXT[g]
    return n == 1 and t[1] or t[2]:format(n)
end

-- The groups that still hold items, as sentences, for a summary.
function D.Reasons(s)
    local out = {}
    for _, g in ipairs(REASONS) do
        if s.groups[g] > 0 then out[#out + 1] = reasonSentence(g, s.groups[g]) end
    end
    return out
end

-- The line of a Sell evaluation for a field: "At 1g per stack, 3 of 33 bag items qualify for a projected 12g 40s in total."
local function qualify(key, value, s, house)
    if s == nil then return L["Your bag contents are loading."] end
    if s.total == 0 then return L["Your bags are empty."] end
    local m = s.meets
    if key == "minProfit" then
        if m == 0 then return L["At %s per stack, no bag items meet both goals."]:format(money(value)) end
        return L["At %s per stack, %d of %d bag items qualify for a projected %s in total."]:format(money(value), m, s.total, money(s.profit))
    elseif key == "minMarginBp" then
        if m == 0 then return L["At %s per 1g of cost, no bag items meet both goals."]:format(money(value)) end
        return L["At %s per 1g of cost, %d of %d bag items qualify for a projected %s in total."]:format(money(value), m, s.total, money(s.profit))
    elseif key == "house" then
        local fee = feeText(house)
        if m == 0 then return L["With a %s auction fee, no bag items meet both goals."]:format(fee) end
        return L["With a %s auction fee, %d of %d bag items qualify for a projected %s in total."]:format(fee, m, s.total, money(s.profit))
    elseif key == "minPoints" then
        local enough = s.total - s.waiting
        if value == 1 then
            if enough == 0 then return L["At 1 day, 0 of %d bag items have enough price history. All %d are waiting for another price day."]:format(s.total, s.total) end
            if m == 0 then return L["At 1 day, %d of %d bag items have enough price history. Of these, none meet your profit goals."]:format(enough, s.total) end
            return L["At 1 day, %d of %d bag items have enough price history. Of these, %d meet your profit goals for a projected %s in total."]:format(enough, s.total, m, money(s.profit))
        end
        if enough == 0 then return L["At %d days, 0 of %d bag items have enough price history. All %d are waiting for another price day."]:format(value, s.total, s.total) end
        if m == 0 then return L["At %d days, %d of %d bag items have enough price history. Of these, none meet your profit goals."]:format(value, enough, s.total) end
        return L["At %d days, %d of %d bag items have enough price history. Of these, %d meet your profit goals for a projected %s in total."]:format(value, enough, s.total, m, money(s.profit))
    end
    -- a number of days (price age, lookback)
    if value == 1 then
        if m == 0 then return L["At 1 day, no bag items meet both goals."] end
        return L["At 1 day, %d of %d bag items qualify for a projected %s in total."]:format(m, s.total, money(s.profit))
    end
    if m == 0 then return L["At %d days, no bag items meet both goals."]:format(value) end
    return L["At %d days, %d of %d bag items qualify for a projected %s in total."]:format(value, m, s.total, money(s.profit))
end
D.Qualify = qualify

-- Why a change made no difference, from the observations behind the rows it left alone.
local function nochange(key, s, need)
    if s == nil or s.total == 0 then return nil end
    local parts = {}
    if key == "minPoints" and s.waiting == 0 then
        local at = math.max(s.minPoints or 0, need or 1)
        parts[1] = at == 1 and L["All %d bag items already have prices on at least 1 day."]:format(s.total)
            or L["All %d bag items already have prices on at least %d days."]:format(s.total, at)
    elseif s.meets == 0 then parts[1] = L["No bag items meet both goals."]
    elseif s.meets == 1 then parts[1] = L["The same item qualifies."]
    else parts[1] = L["The same %d items qualify."]:format(s.meets) end
    for _, t in ipairs(D.Reasons(s)) do parts[#parts + 1] = t end
    if s.waiting > 0 then parts[#parts + 1] = waitingSentence(s.waiting) end
    return table.concat(parts, " ")
end
D.NoChange = nochange

-- The one result line of the preview, from a summary of the draft evaluation.
function D.Result(s)
    if s == nil then return L["Your bag contents are loading."] end
    if s.total == 0 then return L["Your bags are empty."] end
    local text
    if s.meets == 0 then text = L["No bag items meet your goals."]
    else text = L["%d of your %d bag items meet your goals for a projected gain of %s."]:format(s.meets, s.total, money(s.profit)) end
    if s.waiting > 0 then text = text .. " " .. waitingSentence(s.waiting) end
    return text
end

---- The buying plan -------------------------------------------------------------------------------------------

-- What a plan says: purchases, planned cost, planned units, the budget it used (nil with the reason when the gold is unknown).
function D.PlanSummary(plan)
    if not plan then return nil end
    local units = 0
    for _, p in ipairs(plan.picks or {}) do units = units + (p.qty or 0) end
    return { picks = #(plan.picks or {}), spent = plan.spent or 0, units = units, budget = plan.budget, reason = plan.reason }
end

-- The effective buying budget: { copper, text, exact } for the settings and the gold carried (nil when unknown).
function D.Budget(s, gold)
    local copper, note = F.ScanBudget(s, gold)
    if s.budgetCopper ~= nil then
        local text = L["Your limit for this scan is %s."]
        if note == "purse" then text = L["Your carried gold is below your limit, so this scan can use %s."]
        elseif note == "unknown" then text = L["Your limit for this scan is %s. Your carried gold is unknown."] end
        return { copper = copper, text = text:format(money(copper)) }
    end
    if copper == nil then
        return { text = L["Your carried gold is unknown. Choose a fixed amount or wait for a gold reading."] }
    end
    return { copper = copper, text = L["%s of your %s is %s."]:format(percent(s.budgetBp), money(gold), money(copper)),
        exact = L["The plan uses exactly %s."]:format(Fmt.Money(copper)) }
end

local function days(n) return n == 1 and L["1 day"] or L["%d days"]:format(n) end
local function units(n) return n == 1 and L["1 unit"] or L["%d units"]:format(n) end

-- What a field's value is called in a buying line.
local function label(c, key, s, gold)
    if key == "minProfit" or key == "minMarginBp" then return money(s[key]) end
    if key == "minPoints" or key == "maxAgeDays" or key == "windowDays" then return days(s[key]) end
    if key == "flipQty" then return units(s.flipQty) end
    if key == "house" then return feeText(houseKind(c, s)) end
    if key == "budget" then
        local b = D.Budget(s, gold)
        return b.copper and money(b.copper) or L["unknown"]
    end
end

local function buyLine(lab, b)
    if b == nil then return L["Updating the buying plan."] end
    if b.reason then return L["Your carried gold is unknown. Choose a fixed amount or wait for a gold reading."] end
    if b.picks == 0 then return L["At %s, no purchase fits."]:format(lab) end
    if b.picks == 1 then return L["At %s, 1 purchase fits for %s."]:format(lab, money(b.spent)) end
    return L["At %s, %d purchases fit for %s."]:format(lab, b.picks, money(b.spent))
end
D.BuyLine = buyLine

---- One field's comparison ------------------------------------------------------------------------------------

-- c = { d = draft, live = live settings, eval(settings) -> rows | nil, group(row) -> name, buy(settings) -> plan summary | nil
-- (pending), gold, scan, now, memo = {} }. Returns { lines = { { role, text } }, diag = text | nil, pending = bool }. role: "saved"
-- (the saved value), "draft" (the edit), "preview" (a label), "alternative" (the other choice before an edit), "same"
-- (why an edit changes nothing), "plan" (a buying line).
local function summaryOf(c, settings)
    local key = D.SettingsKey(settings)
    local hit = c.memo[key]
    if hit == nil then
        local rows = c.eval(settings)
        hit = { s = D.Summary(rows, c.group) or false, rows = rows }
        c.memo[key] = hit
    end
    return hit.s or nil
end

function D.Field(c, key)
    local d, out = c.d, { lines = {} }
    local group = D.GROUP[key] or key
    local function add(role, text) if text then out.lines[#out.lines + 1] = { role = role, text = text } end end
    local draftS = D.Settings(d, c.live)
    local savedS = D.WithSaved(d, draftS, group)
    local edited = D.Edited(d, group)
    local altS, altValue
    if not edited and (group ~= "budget" or d.mode == "share") then
        local v = d.values[key]
        if type(v) == "number" then
            altValue = D.Alternative(d, key, v)
            if altValue ~= nil then altS = D.With(draftS, key, altValue) end
        elseif key == "house" then
            altValue = d.values.house == "faction" and "neutral" or "faction"
            altS = D.With(draftS, "house", altValue)
        end
    end
    local other = edited and draftS or altS
    local otherRole = edited and "draft" or "alternative"
    if key == "remindHours" then
        add("same", L["This changes the reminder only."])
        local due = E.ScanDue(c.scan, c.now, d.values.remindHours)
        out.diag = due and L["A reminder is due at your next visit."] or L["Your scan is recent enough."]
        return out
    end
    if key == "autoList" then return out end
    if D.SELL_KEYS[key] then
        local a = summaryOf(c, savedS)
        local savedVal = d.saved[key]
        add("saved", qualify(key, savedVal, a, houseKind(c, savedS)))
        if other then
            local b = summaryOf(c, other)
            local v = edited and d.values[key] or altValue
            if not edited then add("preview", L["Preview of another value."]) end
            if a and b and sameItems(a, b) and a.total > 0 then
                add("same", nochange(key, b, type(savedVal) == "number" and type(v) == "number" and math.max(savedVal, v) or nil))
            else
                add(otherRole, qualify(key, v, b, houseKind(c, other)))
            end
        end
        local dr = summaryOf(c, draftS)
        if key == "maxAgeDays" and dr then
            out.diag = dr.priced == 1 and L["1 bag item has a price within this limit."] or L["%d bag items have prices within this limit."]:format(dr.priced)
        elseif key == "windowDays" and dr then
            out.diag = dr.trended == 1 and L["1 bag item has a usual price in this period."] or L["%d bag items have a usual price in this period."]:format(dr.trended)
        elseif key == "house" then
            out.diag = L["These estimates use a %s auction fee."]:format(feeText(houseKind(c, draftS)))
        end
    end
    if D.BUY_KEYS[group] and c.buy and (edited or group == "budget" and altS) then
        local a = c.buy(savedS)
        local lab = group == "budget" and "budget" or key
        add("plan", buyLine(label(c, lab, savedS, c.gold), a))
        local o = edited and draftS or altS
        local b = c.buy(o)
        if o and group == "budget" and not edited then add("preview", L["Preview of another value."]) end
        add(edited and "plan" or "alternative", buyLine(label(c, lab, o, c.gold), b))
        if a == nil or b == nil then out.pending = true end
    end
    if key == "flipQty" then
        local b = c.buy(draftS)
        if b and not b.reason then
            out.diag = b.units == 1 and L["The plan includes 1 unit at a cost of %s."]:format(money(b.spent))
                or L["The plan includes %d units at a cost of %s."]:format(b.units, money(b.spent))
        end
    end
    return out
end
