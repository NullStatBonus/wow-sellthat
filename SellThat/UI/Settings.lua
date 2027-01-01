-- SellThat supplies page content and actions. LTT owns every control and recovery.
local _, ns = ...
local A, L, D, Dr, Fmt, W = ns.Adapter, ns.L, ns.Defaults, ns.Draft, ns.Format, ns.Widgets
local S = { APP = "SellThat", controls = {} }
ns.Settings = S

local NIL = {} -- sentinel for nil values in undo snapshots

local function db() return ns.db.settings end

local function presetOf(s)
    local mode = s.budgetCopper ~= nil and "fixed" or "share"
    return Dr.PresetOf(s, mode)
end

local T = ns.Theme

local function paintLiveSurfaces()
    if ns.Window and ns.Window.IsShown() then W.Surface(ns.Window.shared.surface) end
    if ns.LogWindow and ns.LogWindow.shared and ns.LogWindow.frame:IsShown() then ns.LogWindow.Refresh() end
    if ns.View and ns.View.report and ns.View.report:IsShown() then W.Surface(ns.View.report.surface) end
    if ns.SellBar and ns.SellBar.surface and ns.SellBar.frame and ns.SellBar.frame:IsShown() then W.Surface(ns.SellBar.surface) end
    if ns.Preview then ns.Preview.Refresh() end
end

-- Applies one changed setting key: Core.SettingChanged runs Core.Refresh() (updating Report, SellBar, Overlay);
-- here we only refresh surfaces that are not Core.OnRefresh listeners.
function S.Changed(key)
    if key == "theme" then T.Refresh() end
    ns.Core.SettingChanged(key)
    if ns.Window and (key == "windowX" or key == "windowY" or key == "reportScale") then ns.Window.Position() end
    paintLiveSurfaces()
    if ns.Minimap then ns.Minimap.Refresh() end
end

-- LTT recolored its windows. Paint what SellThat draws on them.
function S.Repaint()
    paintLiveSurfaces()
    if ns.View then ns.View.Redraw() end
    if ns.Merchant then ns.Merchant.Repaint() end
    S.Redraw()
end

function S.ProfileChanged(pageRefreshes)
    T.Refresh()
    if ns.Merchant then ns.Merchant.SettingsChanged() end
    if ns.Window then ns.Window.Position() end
    S.undo, S.drag = nil, nil
    S.errors = {}
    paintLiveSurfaces()
    if ns.Minimap then ns.Minimap.Refresh() end
    if not pageRefreshes then S.Redraw() end
end

-- LTT keeps the look of the windows. All other settings are in the profile.
local function read(key)
    if T.LOOK[key] then return T.Get(key) end
    return db()[key]
end

local function write(key, value)
    if T.LOOK[key] then T.Put(key, value) else db()[key] = value end
end

-- Commits a map of { key = newValue } (use NIL to clear a key like budgetCopper) as one undoable edit.
local function commit(changes, focusKey)
    local prev, keys, changed = {}, {}, false
    for k, v in pairs(changes) do
        local nextVal = v
        if v == NIL then nextVal = nil end
        local curVal = read(k)
        local same = curVal == nextVal
        if type(curVal) == "table" and type(nextVal) == "table" then
            same = curVal.r == nextVal.r and curVal.g == nextVal.g and curVal.b == nextVal.b
        end
        if not same then
            changed = true
            if curVal == nil then
                prev[k] = NIL
            elseif type(curVal) == "table" then
                prev[k] = { r = curVal.r, g = curVal.g, b = curVal.b }
            else
                prev[k] = curVal
            end
            write(k, nextVal)
            keys[#keys + 1] = k
        end
    end
    if not changed then return false end
    local drag = S.drag
    if drag then
        drag.prev = drag.prev or prev
        prev = drag.prev
    end
    S.undo = { prev = prev, keys = keys }
    S.errors = {}
    if focusKey then S.focus = focusKey end
    local pick = keys[1]
    for _, k in ipairs(keys) do if ns.Core.FLIP_SETTINGS[k] then pick = k; break end end
    if drag then drag.key = pick else S.Changed(pick) end
    S.Redraw()
    return true
end

function S.CanUndo()
    if not S.undo then return false end
    -- A slash edit can change the other limit while the window is open.
    local prev, s = S.undo.prev, db()
    local points = prev.minPoints or s.minPoints
    return points <= (prev.windowDays or s.windowDays) and points <= (prev.merchantDays or s.merchantDays)
end

function S.Undo()
    local u = S.undo
    if not S.CanUndo() then return false end
    for k, v in pairs(u.prev) do
        if v == NIL then write(k, nil) else write(k, v) end
        -- A normal redraw preserves drafts. Discard only the inputs restored by Undo.
        local field = S.shared and S.controls[k]
        if field and field.Refresh then field.Refresh(true) end
    end
    local pick = u.keys[1]
    for _, k in ipairs(u.keys) do if ns.Core.FLIP_SETTINGS[k] then pick = k; break end end
    S.undo = nil
    S.errors = {}
    S.Changed(pick)
    S.Redraw()
    return true
end

-- Public helpers preserved for slash commands, report links and tests.
function S.SetText(key, text)
    local ok, val = D.Parse(key, text, db())
    if not ok then return false, val end
    if (key == "greySaleDays" and val > db().greyWindow) or (key == "greyWindow" and val < db().greySaleDays) then
        return false, L["Sale days cannot exceed the review period."]
    end
    if (key == "junkDays" and val > db().junkWindow) or (key == "junkWindow" and val < db().junkDays) then
        return false, L["Sale days cannot exceed the review period."]
    end
    commit({ [key] = val == nil and NIL or val }, key)
    return true
end

function S.SetValue(key, value)
    if key == "minPoints" or key == "windowDays" then return S.SetText(key, value) end
    commit({ [key] = value == nil and NIL or value }, key)
    return true
end

function S.Edit(key, text)
    if key == "minMarginBp" then
        local c = ns.Flips.ParseMoney(text or "")
        if not c or c < 0 or c > 100000 then
            S.errors = S.errors or {}
            S.errors[key] = L["Enter an amount per %s of cost, such as %s or %s."]:format(Fmt.Coins(10000,"compact"), Fmt.Coins(1000,"compact"), Fmt.Coins(2000,"compact"))
            S.Redraw()
            return false, S.errors[key]
        end
        return S.SetValue(key, c)
    end
    local ok, why = S.SetText(key, text)
    if not ok then
        S.errors = S.errors or {}
        S.errors[key] = tostring(why)
        S.Redraw()
    end
    return ok, why
end

local function confirmChange(request, current)
    if not S.frame or not S.frame:IsVisible() then return false end
    S.confirmation = S.confirmation or ns.Libraries.Widget("NewConfirmation","Open Close Refresh",S.frame,{style=T.Style()})
    if not S.confirmation then return false end
    local scope, page = db(), S.page
    request.cancelTitle = L["Cancel"]
    request.canConfirm = function()
        return db() == scope and S.page == page and current(), L["Close and review the changed settings."]
    end
    return S.confirmation.Open(request) == true
end

function S.SelectPreset(name)
    local p = Dr.PRESETS[name]
    if not p then return false end
    local changes = {
        minPoints = p.minPoints, minProfit = p.minProfit,
        minMarginBp = p.minMarginBp, budgetBp = p.budgetBp, budgetCopper = NIL,
    }
    local window, history = db().windowDays, db().merchantDays
    local short, shortHistory = p.minPoints > window, p.minPoints > history
    if not (short or shortHistory) then return commit(changes) end
    if short then changes.windowDays = p.minPoints end
    if shortHistory then changes.merchantDays = p.minPoints end
    local title, summary
    if short and shortHistory then
        title = L["Extend both price histories to %d days?"]:format(p.minPoints)
        summary = L["This strategy needs %d price days. Lookback covers %d and Vendor history %d."]:format(p.minPoints,window,history)
    elseif short then
        title = L["Extend the lookback to %d days?"]:format(p.minPoints)
        summary = L["This strategy needs %d days of prices. Your lookback covers only %d."]:format(p.minPoints,window)
    else
        title = L["Extend Vendor history to %d days?"]:format(p.minPoints)
        summary = L["This strategy needs %d days of prices. Vendor history covers only %d."]:format(p.minPoints,history)
    end
    return confirmChange({
        title = title, summary = summary,
        label = L["Strategy"], reason = L["Undo restores the previous settings together."],
        confirmTitle = L["Extend and apply"], confirm = function() commit(changes) end,
    }, function() return db().windowDays == window and db().merchantDays == history end)
end

function S.SetMode(mode)
    local s = db()
    if mode == "share" then
        return commit({ budgetCopper = NIL }, "budgetMode")
    end
    if mode == "fixed" then
        local seed = s.budgetCopper
        if seed == nil then
            local b = Dr.Budget(s, A.Money())
            seed = b.copper or 0
        end
        return commit({ budgetCopper = seed }, "budgetMode")
    end
    return false
end

function S.ResetField(key)
    local def = D.settings[key]
    if def == nil then return false end
    if key == "junkWindow" and def < db().junkDays then
        return commit({ junkWindow = def, junkDays = D.settings.junkDays }, key)
    end
    if key == "greySaleDays" and def > db().greyWindow then
        return commit({ greySaleDays = def, greyWindow = def }, key)
    end
    if key == "greyWindow" and def < db().greySaleDays then
        return commit({ greyWindow = def, greySaleDays = def }, key)
    end
    if key == "minPoints" and (def > db().windowDays or def > db().merchantDays) then
        return commit({ minPoints = def, windowDays = math.max(def, db().windowDays),
            merchantDays = math.max(def, db().merchantDays) }, key)
    end
    if key == "windowDays" and def < db().minPoints then
        return commit({ windowDays = def, minPoints = def }, key)
    end
    if key == "merchantDays" then return commit({ merchantDays = math.max(def, db().minPoints) }, key) end
    return commit({ [key] = def }, key)
end

function S.ResetBudget()
    return commit({ budgetBp = D.settings.budgetBp, budgetCopper = NIL }, "budgetMode")
end

---- Routing -----------------------------------------------------------------------------------------------

S.PAGES = {
    { id = "home", label = L["Home"], group = L["Setup"] },
    { id = "vendors", label = L["Vendors"], group = L["Setup"] },
    { id = "auctions", label = L["Auction House"], group = L["Setup"] },
    { id = "ignored", label = L["Ignored items"], group = L["Setup"] },
    { id = "integrations/auctionator", label = L["Auctionator"], group = L["Integrations"], intKey = "auctionator", description = L["Auctionator supplies prices."] },
    { id = "integrations/keepthat", label = L["KeepThat"], group = L["Integrations"], intKey = "keepthat", description = L["Honor kept items."] },
    { id = "integrations/checkthat", label = L["CheckThat"], group = L["Integrations"], intKey = "checkthat", description = L["Send SellThat diagnostics to CheckThat."] },
    { id = "integrations/outside", label = L["Outside price data"], group = L["Integrations"], intKey = "outside", description = L["Companion app price history (live Auctionator scans win for today)."] },
    { id = "appearance", label = L["Appearance"], group = L["Display"] },
    { id = "advanced", label = L["Advanced"], group = L["Addon"] },
    { id = "profiles", label = L["Profiles"], group = L["Addon"] },
    { id = "about", label = L["About"], group = L["Addon"] },
}

local VALID_PAGE = {}
for _, p in ipairs(S.PAGES) do VALID_PAGE[p.id] = p end

S.ALIAS = {
    sell = "advanced",
    budget = "advanced",
    ["advanced/profiles"] = "profiles",
    ["advanced/ignored"] = "ignored",
    blacklist = "ignored",
    finance = "home",
    vendor = "vendors",
    ah = "auctions",
    auction = "auctions",
    ["auction/house"] = "auctions",
    integrations = "integrations/auctionator",
    auctionator = "integrations/auctionator",
    keepthat = "integrations/keepthat",
    checkthat = "integrations/checkthat",
    outside = "integrations/outside",
}
S.ALIAS_FOCUS = { sell = "minPoints", budget = "budgetMode" }
S.FIELD_PAGE = {
    vendorsEnabled = "home", auctionsEnabled = "home",
    junkGreyGear = "vendors", junkWhites = "vendors", junkGear = "vendors", junkWindow = "vendors", junkDays = "vendors",
    junkUnits = "vendors", junkListings = "vendors", junkBand = "vendors", junkMargin = "vendors", junkShare = "vendors",
    merchantWindow = "vendors", autoSellGreys = "vendors", merchantChat = "vendors",
    merchantProfit = "vendors", merchantHeld = "vendors", merchantLedger = "vendors",
    confirmSellAll = "vendors", merchantTotals = "vendors", merchantDays = "vendors",
    greySales = "vendors", greySaleDays = "vendors", greyWindow = "vendors", greyAdvantage = "vendors",
    autoList = "auctions", staging = "auctions", ahTab = "auctions", sellBar = "auctions",
    scanRemind = "auctions", remindHours = "auctions",
    minimap = "home", mask = "home", tooltip = "home",
    keepThat = "integrations/keepthat",
    checkThat = "integrations/checkthat",
    outsideData = "integrations/outside",
}

function S.Resolve(page, focus)
    if focus and S.FIELD_PAGE[focus] then return S.FIELD_PAGE[focus], focus end
    local raw = type(page) == "string" and page:lower() or "home"
    local target = S.ALIAS[raw] or raw
    if not VALID_PAGE[target] then target = "home" end
    return target, focus or S.ALIAS_FOCUS[raw]
end

-- /st settings takes a page id or an older name.
function S.HasPage(name) return VALID_PAGE[S.ALIAS[name] or name] ~= nil end

---- Live summary helpers ----------------------------------------------------------------------------------

local function bagMetrics()
    local rows = ns.rows or {}
    local ignored = ns.db and ns.db.ignored
    local total, qual, wait, gain = 0, 0, 0, 0
    for _, r in ipairs(rows) do
        if r.kind == "sell" and not (ignored and ignored[r.itemID]) then
            total = total + 1
            local held = r.suggest and r.suggest.action == "hold" and r.suggest.reason == "below 85% of trend"
            if r.shown and not held then
                qual = qual + 1
                if r.profit and r.profit > 0 then gain = gain + r.profit end
            elseif r.conf and r.conf.hide then
                wait = wait + 1
            end
        end
    end
    return total, qual, wait, gain
end

local function bagSummaryLine()
    if not (ns.Integrations.Active("auctionator") or ns.Integrations.Active("outside")) then
        return L["SellThat cannot find Auctionator. Enable Auctionator to scan prices and trade."]
    end
    if not (ns.db and ns.db.scan and (ns.db.scan.day or ns.db.scan.time)) then
        return L["Run a full scan in Auctionator."]
    end
    local total, qual, wait, gain = bagMetrics()
    if total == 0 then return L["Your bags are empty."] end
    if qual == 0 then return L["No bag items meet your goals."] end
    if wait > 0 then
        return L["%d of %d bag items qualify for a projected %s. %d waiting for more price days."]:format(
            qual, total, Fmt.Coins(gain, "projected"), wait)
    end
    return L["%d of %d bag items qualify for a projected %s."]:format(qual, total, Fmt.Coins(gain, "projected"))
end

local function budgetSummaryLine()
    local s = db()
    local gold = A.Money()
    if s.budgetCopper ~= nil then
        return L["Your buying limit is %s."]:format(Fmt.Coins(s.budgetCopper))
    end
    if type(gold) ~= "number" then
        return L["Waiting for your carried gold."]
    end
    local b = Dr.Budget(s, gold)
    return L["Your buying limit is %s of carried gold (%s)."]:format(Dr.Percent(s.budgetBp), Fmt.Coins(b.copper or 0, "projected"))
end

-- Resolve readiness when the page redraws, including failures after login.
local function intStatusText(key)
    local state = ns.Integrations.Status(key)
    local status = state == "off" and L["Turned off"] or state == "not detected" and L["Not installed"]
        or state:sub(1,6) == "failed" and L["Failed"] or L["Unavailable"]
    if key == "keepthat" then
        if not ns.KeepThat.Detect() and (state == "off" or state == "not detected") then
            return status, L["Neither merchant sales nor auctions use KeepThat checks."]
        end
        if state == "off" then
            return status, L["Merchant sales are on hold while KeepThat is loaded. Auctions skip KeepThat checks."]
        end
        if ns.KeepThat.CanCheck() then
            return L["Available"], L["Merchant sales and auctions require clearance from KeepThat."]
        end
        return status, L["Merchant sales and auctions are on hold until KeepThat can check items."]
    elseif key == "checkthat" then
        if state == "off" then return status, L["CheckThat is off. Diagnostic reporting is paused."] end
        if state == "not detected" then return status, L["CheckThat is not installed."] end
        if ns.CheckThat.CanReport() then return L["Available"], L["Diagnostic reporting is active."] end
        return status, L["Diagnostic reporting is unavailable."]
    elseif key == "outside" then
        if state == "off" then return status, L["Outside price data is off."] end
        local od = ns.OutsideData
        if state ~= "working" then
            return status, od.LoadAdvice()
        end
        if od.IsStale then
            local stale, age = od.IsStale(ns.Core.Now(), db().remindHours)
            if stale and age then
                return L["Stale"], od.StaleAdvice(Fmt.Since(age))
            end
        end
        local count, market = od.ItemCount(), od.MarketLabel() or L["unknown"]
        return L["Available"], count == 1 and L["Loaded 1 item for %s."]:format(market)
            or L["Loaded %d items for %s."]:format(count, market)
    end
    return state == "working" and L["Available"] or status
end

---- Form rows ---------------------------------------------------------------------------------------------
-- LTT's form sets every edge, width and gap (its docs/SETTINGS-STANDARD.md). A row here only says what it edits.

local FIELD_STRINGS = { gold=L["Gold"], silver=L["Silver"], copper=L["Copper"],
    invalidGold=L["Enter a whole, nonnegative gold amount."],
    invalidCoins=L["Silver and copper must each be 0–99."], invalid=L["Invalid value"] }

-- A slider writes on every step. Recompute once when the player lets go, and let Undo restore the value from before.
local function watchDrag(slider)
    local function done()
        local key = S.drag and S.drag.key
        S.drag = nil
        if key then S.Changed(key); S.Redraw() end
    end
    slider:HookScript("OnMouseDown", function() S.drag = {} end)
    slider:HookScript("OnMouseUp", done)
    slider:HookScript("OnHide", done)
end

-- One field. help and effect can be functions. The effect shows after an edit of this field.
local function row(o)
    local key, kind = o.key, o.kind
    local meta, number = D.meta[key] or {}, o.kind == "number" or o.kind == "range"
    local f = {
        title = o.title, kind = kind, scope = db, visible = o.visible, choices = o.choices, unit = o.unit, pick = kind == "color" or nil,
        arrows = kind == "money", compact = kind == "number" or kind == "choice" or kind == "money", strings = FIELD_STRINGS,
        reflow = function() S.Redraw() end,
        get = o.get or function() return db()[key] end,
        set = o.set or number and function(n) return S.SetText(key, tostring(n)) end or function(v) return S.SetValue(key, v) end,
    }
    if number then
        f.integer, f.min, f.max, f.exact = true, o.min or meta.min, o.max or meta.max, kind == "range"
        f.invalid = L["Enter a whole number from %d to %d."]:format(f.min, f.max)
    end
    return { fieldKey = key, visible = o.visible, create = function(parent, _, advance)
        f.nextField = advance
        local field = assert(ns.Libraries.Widget("NewFieldRow", "Refresh Layout", parent, f), key)
        field.options = f
        if field.slider then watchDrag(field.slider) end
        return { field = field, frame = field.frame, Focus = field.Focus, Commit = field.Commit, leaveDraft = field.leaveDraft,
            Refresh = function(width)
                f.help = type(o.help) == "function" and o.help() or o.help
                if o.effect and S.focus == key then f.help = table.concat({ f.help, o.effect() }, "\n") end
                field.Refresh()
                return field.Layout(width)
            end }
    end }
end

local function check(key, title, help, visible)
    return row({ key = key, kind = "check", title = title, help = help, visible = visible })
end

-- Text that changes while the page is open.
local function words(key, get, color, visible)
    return { fieldKey = key, visible = visible, create = function(parent)
        local f = A.CreateFrame("Frame", nil, parent)
        local text = W.Text(f, color == "text" and "GameFontHighlight" or "GameFontHighlightSmall")
        text:SetPoint("TOPLEFT")
        text:SetJustifyH("LEFT")
        return { frame = f, text = text, Refresh = function(width)
            T.Set(text, color or "muted")
            text:SetWidth(width)
            text:SetText(get())
            local height = math.ceil(text:GetStringHeight())
            f:SetSize(width, height)
            return height
        end }
    end }
end

local function buttons(key, list, visible) return { key = key, actions = list, visible = visible } end

-- An LTT widget as one row.
local function widget(key, create, refresh, visible)
    return { fieldKey = key, visible = visible, create = function(parent)
        local w = assert(create(parent), key)
        return { field = w, frame = w.frame, Refresh = function(width) return refresh(w, width) end }
    end }
end

-- Lists the visible rows by key for Undo, focus and the tests.
local function track(items, form)
    local rows = form and form.rows or {}
    for i, item in ipairs(items) do
        local key, shown = item.fieldKey or item.key, rows[#rows - #items + i]
        if key and shown and (not item.visible or item.visible()) then S.controls[key] = shown.field or shown end
    end
end

---- Pages -------------------------------------------------------------------------------------------------

local function vendorsOn() return db().vendorsEnabled end
local function vendorsOff() return not db().vendorsEnabled end
local function auctionsOn() return db().auctionsEnabled end
local function auctionsOff() return not db().auctionsEnabled end

local function homeItems()
    local function custom() return auctionsOn() and not presetOf(db()) end
    local cards = {
        {id="starter", title=L["Starter (new account)"], description=L["See small gains from three days of prices."]},
        {id="balanced", title=L["Balanced"], description=L["Wait for prices on five days and look for at least %s per stack."]:format(Fmt.Coins(5000,"compact"))},
        {id="strict", title=L["Strict"], description=L["Longer history and bigger stack profits."]},
    }
    for _, card in ipairs(cards) do
        local preset = Dr.PRESETS[card.id]
        card.description = table.concat({card.description, L["%dd · %s profit · %s/%s · %s"]:format(preset.minPoints,
            Fmt.Coins(preset.minProfit,"compact"), Fmt.Coins(preset.minMarginBp,"compact"),
            Fmt.Coins(10000,"compact"), Dr.Percent(preset.budgetBp))}, "\n")
    end
    return {
        {heading=L["Features"]},
        {description=L["Both features can use Auctionator, Companion and KeepThat."]},
        check("vendorsEnabled", L["Vendors"]),
        check("auctionsEnabled", L["Auction House"]),
        words("selfFound", function() return L["Paused for this Self-Found character. Your saved setting stays on."] end, "warning",
            function() return auctionsOn() and A.SelfFound() end),
        {heading=L["Strategy"], visible=auctionsOn},
        {description=L["Choose goals for selling and buying."], visible=auctionsOn},
        words("customStrategy", function() return L["You changed a number in Advanced. Your strategy is Custom."] end, "warning", custom),
        widget("deck", function(parent)
            return ns.Libraries.Widget("NewChoiceCards", "Refresh", parent, cards,
                function(id) return presetOf(db()) == id end, S.SelectPreset, false)
        end, function(deck, width) return deck.Refresh(width) end, auctionsOn),
        words("bagSummary", bagSummaryLine, "text", function() return ns.Core.AuctionsOn() end),
        words("budgetSummary", budgetSummaryLine, "muted", ns.Core.AuctionsOn),
        buttons("strategyActions", {
            {title=L["Show in report"], run=function()
                if not (ns.AHTab.IsShown() or ns.Window.IsShown()) and not ns.AHTab.Open() then ns.Window.Show(true) end
                if ns.View.report and ns.View.report:IsShown() then ns.View.report:SetPage("sell") end
            end},
            {title=L["Edit in Advanced"], run=function() S.Open("advanced","minPoints") end},
        }, ns.Core.AuctionsOn),
        {heading=L["Display"]},
        check("minimap", L["Show the minimap button"], L["Show a minimap button to open the report or settings."]),
        check("mask", L["Show bag marks"], L["Mark bag stacks that qualify for sale."]),
        check("tooltip", L["Show tooltip line"], L["Show the opportunity in the item tooltip."]),
    }
end

local function vendorItems()
    local function review() return vendorsOn() and db().merchantWindow end
    local function open() return vendorsOn() and S.grayOpen == true end
    local function limit(key, title, kind, unit, help)
        return row({ key = key, kind = kind, title = title, unit = unit, help = help, visible = open })
    end
    return {
        check("vendorsEnabled", L["Vendors"], nil, vendorsOff),
        {heading=L["Junk sales"], visible=vendorsOn},
        {description=L["Choose which items qualify for automatic sales."], visible=vendorsOn},
        check("autoSellGreys", L["Auto-sell Junk on open"], L["Sell eligible Junk even with the window off, except items that start a quest."], vendorsOn),
        check("junkGreyGear", L["Include gray gear"], L["Sell gray weapons and armor, except appearances you have not collected."], vendorsOn),
        check("junkWhites", L["Include white items"], L["Sell white junk, but never ammo, reagents or profession items."], vendorsOn),
        check("junkGear", L["Include white gear"], L["Sell white weapons and armor when you have the appearance, but never tools or ammo."], vendorsOn),
        {heading=L["Merchant review"], visible=vendorsOn},
        {description=L["Choose what appears during a merchant visit."], visible=vendorsOn},
        check("merchantWindow", L["Show at merchants"], L["Review bag stacks beside the merchant window."], vendorsOn),
        check("merchantChat", L["Print sales to chat"], L["Show each confirmed stack and the Junk total."], vendorsOn),
        check("merchantProfit", L["Profitable"], L["Offer verified profitable sales and the vendor shortcut."], review),
        check("merchantHeld", L["Held"], L["Review price warnings yourself, while locked items stay locked."], review),
        check("merchantLedger", L["Sold ledger"], L["List confirmed sales until the merchant closes."], review),
        check("confirmSellAll", L["Confirm Sell All"], L["Ask before selling a group, but not before a single sale."], review),
        check("merchantTotals", L["Show visit totals"], L["Show verified sales and gold received."], review),
        {heading=L["Sale protection"], visible=vendorsOn},
        {description=L["Protect items that sell for more at auction."], visible=vendorsOn},
        row({ key = "merchantDays", kind = "range", title = L["Vendor history"], unit = L["days"], visible = review,
            help = L["Hold items if auction net was higher in the last 3–30 days."] }),
        widget("grayDisclosure", function(parent)
            return ns.Libraries.Widget("NewControl", "Refresh", parent, {
                kind="disclosure", title=L["Junk protection"],
                get=function() return S.grayOpen==true end,
                set=function(on) S.grayOpen=on; S.Redraw(); return true end,
            })
        end, function(control, width) return control.Refresh(math.min(width, 220)) end, vendorsOn),
        limit("greySales", L["Minimum confirmed sales"], "range", nil, L["Only matched auction receipts count here."]),
        limit("greySaleDays", L["Minimum distinct sale days"], "range", L["days"]),
        limit("greyWindow", L["Review period"], "range", L["days"]),
        row({ key = "greyAdvantage", kind = "money", title = L["Minimum extra per item after fees"], visible = open,
            set = function(copper)
                if not ns.Rules.Price(copper) then return false, L["Invalid value"] end
                return S.SetValue("greyAdvantage", copper)
            end }),
        {heading=L["Sustained market activity"], visible=open},
        {description=L["Set the minimum activity that counts as regular demand."], visible=open},
        limit("junkWindow", L["Market history"], "range", L["days"]),
        limit("junkDays", L["Minimum active days"], "range", L["days"]),
        limit("junkUnits", L["Minimum daily units"], "number"),
        limit("junkListings", L["Minimum daily listings"], "range"),
        limit("junkBand", L["Median price tolerance"], "range", "%"),
        limit("junkMargin", L["Minimum AH advantage"], "number", "%"),
        limit("junkShare", L["Minimum qualifying days"], "range", "%"),
    }
end

local function auctionItems()
    return {
        check("auctionsEnabled", L["Auction House"], nil, auctionsOff),
        check("sellBar", L["Show sell bar"], L["Show the next stack at the auction house."], auctionsOn),
        check("autoList", L["Write shopping list after a scan"], L["Replaces SellThat: Flips automatically after a full scan."], auctionsOn),
        check("staging", L["Stage stacks in Auctionator Selling"], L["You still review and post each stack yourself."], auctionsOn),
        check("ahTab", L["Show auction house tab"], function()
            return A.LibAHTab() ~= nil and L["LibAHTab is available."] or L["LibAHTab is not installed; uses standard tab fallback."]
        end, auctionsOn),
        check("scanRemind", L["Scan reminder"], L["Prompt at the auction house when prices get old."], auctionsOn),
        row({ key = "remindHours", kind = "number", title = L["Time between reminders"], unit = L["hours"],
            help = L["Hours before SellThat reminds you to run a full scan (1-720)."],
            visible = function() return auctionsOn() and db().scanRemind ~= false end }),
    }
end

-- LTT owns the six profile rows and every confirmation. SellThat owns the store.
local function profileFactory()
    local lib = ns.Libraries.Provider(17, "NewProfilesPage")
    return lib and lib.NewProfilesPage
end

local function readProfiles()
    local C = ns.Core
    local character = C.ProfileCharacter()
    if not character or not S.profileFactory or S.profileFactory ~= profileFactory()
        or type(ns.db.profiles) ~= "table" or type(ns.db.profileKeys) ~= "table" then
        return nil, L["Profile management is unavailable."]
    end
    local active = C.ActiveProfile()
    if type(db()) ~= "table" or ns.db.profiles[active] ~= db() or ns.db.profileKeys[character] ~= active
        or type(ns.db.profiles[D.DEFAULT_PROFILE]) ~= "table" then
        return nil, L["Profile management is unavailable."]
    end
    local names, deletable = {}, {}
    for _, name in ipairs(C.ListProfiles()) do
        if type(ns.db.profiles[name]) == "table" then
            names[#names+1] = name
            if name ~= active and name ~= D.DEFAULT_PROFILE and name ~= character then deletable[name] = true end
        end
    end
    -- An inactive personal profile still belongs to its character.
    for personal, assigned in pairs(ns.db.profileKeys) do
        deletable[personal], deletable[assigned] = nil, nil
    end
    return { owner=db(), active=active, character=character, default=D.DEFAULT_PROFILE, names=names, deletable=deletable }
end

local function newName(name)
    if name == "" or name:find("[|%c]") or select(2,name:gsub("[^\128-\191]", "")) > 50 then
        return false, L["Enter a name of 1 to 50 characters without vertical bars."]
    end
    local lower = name:lower()
    for key in pairs(ns.db.profiles) do
        if type(key) == "string" and key:lower() == lower then return false, L["Choose a unique profile name."] end
    end
    for personal, assigned in pairs(ns.db.profileKeys) do
        if type(personal) == "string" and personal:lower() == lower
            or type(assigned) == "string" and assigned:lower() == lower then
            return false, L["Choose a unique profile name."]
        end
    end
    return true
end

local function applyProfile(op, key, from)
    local state, reason = readProfiles()
    if not state then return false, reason end
    if state.active ~= from or type(key) ~= "string" or not S.IsShown()
        or S.page ~= (op == "save" and "advanced" or "profiles") then
        return false, L["Profile management is unavailable."]
    end
    local C, ok = ns.Core
    if op == "create" or op == "save" then
        key = key:match("^%s*(.-)%s*$")
        local valid, why = newName(key)
        if not valid then return false, why end
        if op == "save" then ok = C.SaveAsProfile(key) else ok = C.SwitchProfile(key) end
    elseif op == "switch" and key ~= from then
        if key == state.character then ok = C.SetCharacterProfile(true)
        elseif key == state.default and C.CharacterProfileOn() then ok = C.SetCharacterProfile(false)
        elseif type(ns.db.profiles[key]) == "table" then ok = C.SwitchProfile(key) end
    elseif op == "copy" and key ~= from and type(ns.db.profiles[key]) == "table" then
        ok = C.CopyProfile(key)
    elseif op == "reset" and key == from then
        ok = C.ResetProfile()
    elseif op == "delete" and state.deletable[key] then
        ok = C.DeleteProfile(key)
    end
    if not ok then return false, L["Profile management is unavailable."] end
    if op == "delete" then S.Redraw() else S.ProfileChanged(op ~= "save") end
    return true
end

local advancedTab = "buy"
local scanFields = {windowDays=true,maxAgeDays=true,flipQty=true,scanMin=true,house=true,requireSupply=true}

local function buyingItems()
    local function share() return db().budgetCopper == nil end
    local function fixed() return db().budgetCopper ~= nil end
    return {
        {description=L["Change the numbers behind your strategy. Changing one makes the strategy Custom."]},
        row({ key = "priceReference", kind = "choice", title = L["Price reference"],
            help = L["Compare prices in item details without a change to the buying rules."],
            choices = {{id="auction",title=L["Current auction price"]},{id="median",title=L["Recent median"]},
                {id="outside",title=L["Companion estimate"]}} }),
        row({ key = "minPoints", kind = "range", title = L["Price days needed"], unit = L["days"],
            help = L["Count each day with a price once for selling and buying."], effect = bagSummaryLine }),
        row({ key = "minProfit", kind = "money", title = L["Profit per stack"],
            help = L["Set the smallest gain per stack after fees and cost."], effect = bagSummaryLine }),
        row({ key = "minMarginBp", kind = "money", title = L["Profit per %s of cost"]:format(Fmt.Coins(10000,"compact")),
            help = L["At %s per gold, a %s cost must earn at least %s."]:format(Fmt.Coins(2000,"compact"), Fmt.Coins(20000,"compact"), Fmt.Coins(4000,"compact")),
            effect = bagSummaryLine,
            set = function(copper)
                if copper > 100000 then
                    return false, L["Enter an amount per %s of cost, such as %s or %s."]:format(Fmt.Coins(10000,"compact"), Fmt.Coins(1000,"compact"), Fmt.Coins(2000,"compact"))
                end
                return S.SetValue("minMarginBp", copper)
            end }),
        row({ key = "budgetMode", kind = "choice", title = L["Buying limit"],
            help = L["Choose a share of carried gold or a fixed amount."], effect = budgetSummaryLine,
            choices = {{id="share",title=L["Share of carried gold"]},{id="fixed",title=L["Fixed amount"]}},
            get = function() return fixed() and "fixed" or "share" end,
            set = function(mode) S.SetMode(mode); return true end }),
        row({ key = "budgetBp", kind = "range", title = L["Percent of carried gold"], unit = "%", min = 0, max = 100, visible = share,
            help = L["Limit one scan's purchases to this share of your gold."], effect = budgetSummaryLine,
            get = function() return tonumber(Dr.Percent(db().budgetBp):match("%d+")) end }),
        row({ key = "budgetCopper", kind = "money", title = L["Amount to spend"], visible = fixed,
            help = L["Limit one scan's purchases to this amount."], effect = budgetSummaryLine }),
        row({ key = "profileSaveAs", kind = "text", title = L["Save current as profile"],
            help = L["Type a name and press Enter to save a copy of your current settings and switch to it."],
            visible = function() return S.profileFactory ~= nil end,
            get = function() return "" end, set = function(name) return applyProfile("save", name, ns.Core.ActiveProfile()) end }),
    }
end

local function scanItems()
    return {
        {description=L["Choose how much market history to use."]},
        row({ key = "windowDays", kind = "range", title = L["Price history to use"], unit = L["days"], help = L["Use daily prices from this period to find the usual price."] }),
        row({ key = "maxAgeDays", kind = "range", title = L["Maximum price age"], unit = L["days"], help = L["Zero uses today's prices only."] }),
        row({ key = "flipQty", kind = "number", title = L["Units to plan per purchase"], help = L["Use this quantity when the scan omits stock."] }),
        row({ key = "scanMin", kind = "number", title = L["Minimum items for a full scan"], help = L["Count the scan as full after this many items have prices today."] }),
        row({ key = "house", kind = "choice", title = L["Auction house fee"], help = L["Automatic uses 15% when the house is unknown."],
            choices = {{id="auto",title=L["Automatic"]},{id="faction",title=L["Faction house (5%)"]},
                {id="neutral",title=L["Neutral house (15%)"]},{id="unknown",title=L["Unknown (15%)"]}},
            get = function() return db().house or "auto" end }),
        check("requireSupply", L["Require market supply count"], L["While Companion data is current, hide Buy items whose listed count is unknown."]),
    }
end

local function debugItems()
    return {
        {heading=L["Recording"]},
        {description=L["Turn recording on and repeat the problem. Then copy the debug report and turn recording off."]},
        row({ key = "debugRecording", kind = "check", title = L["Enable debug recording"], get = ns.Log.Recording,
            set = function(on) ns.Log.SetRecording(on); return true end }),
        {heading=L["Debug report"]},
        {description=L["Review the recorded events before sharing them."]},
        buttons("showDebug", {{title=L["Show debug report"], run=function() ns.LogWindow.Copy() end}}),
        {heading=L["Clear"]},
        {description=L["Use /st log clear to clear diagnostics after confirmation. Sales, settings and profiles stay the same."]},
        buttons("clearDebug", {{title=L["Clear recording"], run=function() ns.Slash.Handle("log clear") end}}),
    }
end

local function restoreIgnored()
    local items = ns.Core.IgnoredList()
    if #items == 0 then return end
    return confirmChange({
        title = L["Restore all"], label = L["Ignored items (%d)"]:format(#items),
        summary = L["Restore every ignored item back to Sell and Buy reports."],
        reason = L["This affects all characters. No items are sold."],
        confirmTitle = L["Restore all"],
        confirm = function() ns.Core.ClearIgnored(); S.Redraw() end,
    }, function()
        if #ns.Core.IgnoredList() ~= #items then return false end
        for _, item in ipairs(items) do
            if not ns.Core.IsIgnored(item.itemID) then return false end
        end
        return true
    end)
end

local function ignoredItems()
    local function some() return #ns.Core.IgnoredList() > 0 end
    local function none() return not some() end
    return {
        words("ignoredEmpty", function() return L["No ignored items"] end, "text", none),
        words("ignoredHint", function() return L["Click any item in Sell or Buy and press Ignore to hide it."] end, "muted", none),
        words("ignoredCount", function() return L["Ignored items (%d)"]:format(#ns.Core.IgnoredList()) end, "text", some),
        words("ignoredHelp", function() return L["Restore every ignored item back to Sell and Buy reports."] end, "muted", some),
        buttons("ignoredClear", {{title=L["Restore all"], run=restoreIgnored}}, some),
        widget("tracker", function(parent)
            return ns.Libraries.Widget("NewTracker", "Refresh", parent, {
                items=function()
                    local rows={}
                    for _,r in ipairs(ns.Core.IgnoredList()) do
                        rows[#rows+1]={id=tostring(r.itemID),title=r.name,detail=L["Item ID %d"]:format(r.itemID)}
                    end
                    return rows
                end,
                actionTitle=L["Restore"], empty=L["No items match your search or category filter."],
                run=function(id)
                    if ns.Core.IsIgnored(tonumber(id)) then ns.Core.Unignore(tonumber(id)); S.Redraw() end
                end,
            })
        end, function(tracker, width)
            local height = math.min(344, math.max(160, #ns.Core.IgnoredList()*46+72))
            assert(tracker.Refresh(width, height), "ignored items")
            return height
        end, some),
    }
end

local function creditLine()
    return ns.OutsideData and ns.OutsideData.CreditLine and ns.OutsideData.CreditLine() or nil
end

local function creditItems(visible)
    local function shown() return (not visible or visible()) and creditLine() ~= nil end
    return words("creditTitle", function() return L["Data attribution"] end, "text", shown),
        words("credit", creditLine, "muted", shown)
end

local function statusItem(key)
    return widget("providerStatus", function(parent) return ns.Libraries.Widget("NewStatus", "Render", parent) end,
        function(status, width) return status.Render(width, "info", L["Status"], (intStatusText(key))) end)
end

local function auctionatorItems()
    return {
        statusItem("auctionator"),
        words("statusDetail", function() return (select(2, intStatusText("auctionator"))) end),
        {description=L["Choose the auction house tools that use these prices."]},
        buttons("auctionSettings", {{title=L["Open Auction House settings"], run=function() S.Open("auctions") end}}),
    }
end

-- The status and the check box first, then what works now.
local function integrationItems(key, setting, title, note)
    local items = {
        statusItem(key),
        row({ key = setting, kind = "check", title = title, get = function() return ns.Integrations.Enabled(key) end }),
        words("statusDetail", function() return (select(2, intStatusText(key))) end),
    }
    if note then items[#items+1] = words("integrationNote", note, "muted", function() return note() ~= nil end) end
    if key == "outside" then
        items[#items+1], items[#items+2] = creditItems(function() return ns.Integrations.Active(key) end)
    end
    return items
end

local function aboutItems()
    local title, text = creditItems()
    return {
        { fieldKey = "about", create = function(parent)
            local shown = { frame = A.CreateFrame("Frame", nil, parent) }
            function shown.Refresh(width)
                shown.about = shown.about or assert(ns.Libraries.Call("NewAbout", shown.frame, width, ns.LibThatThatPins, {
                    heading=L["SellThat · Version %s"]:format(A.Version() or L["unknown"]),
                    purpose=L["Review items to sell and track your trading results."],
                    gettingStarted=L["Getting started"],
                    guide=L["Check Today for opportunities. Review the merchant queues before selling."],
                    libraries=L["Libraries"], library=L["Library"], status=L["Status"],
                    libraryHelp=L["Compare the included versions with the ones loaded for this session."],
                    embedded=L["Embedded"], active=L["Active"], missing=L["Not installed"],
                    matching=L["Matching"], newer=L["Newer"], older=L["Older"],
                }), "libraries")
                assert(shown.about.Refresh(width))
                shown.frame:SetSize(width, shown.about.height)
                return shown.about.height
            end
            return shown
        end },
        title, text,
    }
end

---- The report window: sample, lock and move ---------------------------------------------------------------

local mover, moving, moveOwner

-- Leaving the page, locking or another profile cancels the move.
local function endMove(done)
    if not moving then return end
    local session = moving
    moving = nil
    if done then mover.Done(session) else mover.Cancel(session) end
end

local function newMover()
    local ghost
    return ns.Libraries.Call("NewMove", {
        owner=db, locked=function() return db().windowLocked==true end,
        preview=function()
            ghost=ns.Preview.Build()
            ghost:SetScale(T.Alpha("reportScale"))
            ghost:ClearAllPoints()
            ghost:SetPoint("CENTER",nil,"CENTER",db().windowX or 0,db().windowY or 0)
            ns.Preview.window.Open()
            ns.Preview.Refresh()
        end,
        stop=function() if ghost then ghost:StopMovingOrSizing() end end,
        candidate=function()
            local x,y=ghost:GetCenter()
            local w,h=A.ScreenSize()
            local scale=ghost:GetScale()
            if x and y and w and h then return {x-w/(2*scale),y-h/(2*scale)} end
        end,
        commit=function(p) commit({windowX=p[1],windowY=p[2]}) end,
        apply=ns.Window.Position,
        finish=function()
            if ghost then
                ghost:Hide()
                ghost:SetScale(1)
                ghost=nil
            end
        end,
    })
end

local function startMove()
    mover = mover or newMover()
    moving, moveOwner = mover and mover.Begin() or nil, db()
    S.Redraw()
end

local function showSample()
    if not moving then ns.Preview.Toggle(S.frame) end
end

local function resetPosition()
    if not moving then commit({windowX=NIL,windowY=NIL}) end
end

local function setLocked(on)
    endMove(false)
    return S.SetValue("windowLocked", on)
end

local function reportItems()
    local lib = ns.Libraries.Get("LibThatThat-1.0")
    local function busy() return moving ~= nil end
    local items = {}
    if lib.NewLookSettings then
        items[1] = { fieldKey = "report", create = function(parent, reflow)
            return assert(lib.NewLookSettings(parent, reflow, {
                fields = { "locked" }, scope = db, sample = showSample, move = startMove, resetPosition = resetPosition,
                get = function() return db().windowLocked == true end, set = function(_, on) return setLocked(on) end,
                strings = {
                    ["Show sample"] = L["Show sample"], ["Lock position"] = L["Lock position"], ["Move"] = L["Move"],
                    ["Reset position"] = L["Reset position"], ["The position is locked."] = L["The position is locked."],
                    ["You cannot move this in combat."] = L["You cannot move this in combat."],
                },
            }))
        end }
    else
        items[1] = buttons("report", {{title=L["Show sample"],run=showSample},{title=L["Move"],run=startMove},
            {title=L["Reset position"],run=resetPosition}})
        items[2] = row({ key = "windowLocked", kind = "check", title = L["Lock position"], set = setLocked })
    end
    items[#items+1] = buttons("moving", {
        {title=L["Done"], run=function() endMove(true); S.Redraw() end},
        {title=L["Cancel"], run=function() endMove(false); S.Redraw() end},
    }, busy)
    return items
end

local function themeItems()
    local function own() return T.Get("surface") ~= nil end
    return {
        words("themeColorHelp", function() return L["Your own surface color replaces the theme color."] end, "muted", own),
        buttons("themeColor", {{title=L["Use theme color"], run=function() S.SetValue("surface", nil) end}}, own),
    }
end

-- An LTT without the Theme tab: the same names, saved in the old settings.
local function oldLookItems()
    local items = {}
    if T.Choices() then
        items[1] = row({ key = "theme", kind = "choice", title = L["Theme"], help = L["Changes the colors of all SellThat windows at once."],
            choices = T.Choices(), get = T.Selected })
    end
    local function percent(key, title, min, max)
        items[#items+1] = row({ key = key, kind = "range", title = title, unit = "%", min = min, max = max,
            get = function() return T.Get(key) end, set = function(v) return S.SetValue(key, v) end })
    end
    percent("reportScale", L["Size"], 25, 250)
    items[#items+1] = row({ key = "surface", kind = "color", title = L["Background color"],
        get = function() local c = T.Surface(); return { c.r, c.g, c.b } end,
        set = function(c) return S.SetValue("surface", { r = c[1], g = c[2], b = c[3] }) end })
    percent("bgAlpha", L["Background opacity"], 0, 100)
    percent("textAlpha", L["Text opacity"], 0, 100)
    percent("iconAlpha", L["Icon opacity"], 0, 100)
    for _, item in ipairs(themeItems()) do items[#items+1] = item end
    items[#items+1] = {heading=L["Report window"]}
    for _, item in ipairs(reportItems()) do items[#items+1] = item end
    return items
end

local function themeTab(after)
    if not (T.Style() and T.tab) then return end -- Style() makes the tab on first use
    return assert(T.tab.SettingsTab({
        after = after,
        strings = {
            ["Theme"] = L["Theme"], ["Use its own theme"] = L["Use its own theme"],
            ["Turn this off to share one theme with all compatible addons."] = L["Turn this off to share one theme with all compatible addons."],
            ["Change settings for"] = L["Change settings for"], ["Only this addon"] = L["Only this addon"],
            ["All compatible addons"] = L["All compatible addons"],
            ["These settings change every compatible addon that shares this theme."] = L["These settings change every compatible addon that shares this theme."],
            ["These settings change only the windows of this addon."] = L["These settings change only the windows of this addon."],
            ["Size"] = L["Size"], ["Background color"] = L["Background color"], ["Background opacity"] = L["Background opacity"],
            ["Text opacity"] = L["Text opacity"], ["Icon opacity"] = L["Icon opacity"], ["Default look"] = L["Default look"],
        },
    }))
end

local function cliPage(lib)
    local form
    return function(body,width,view)
        if not form then
            form=assert(lib.NewForm(body,{
                {heading=L["Commands"]},
                {description=L["Enter commands in chat. Replace text in angle brackets with your own value."]},
                {create=function(parent)
                    return assert(lib.NewCommandList(parent,ns.Slash.ROWS))
                end},
            }))
            form.frame:SetPoint("TOPLEFT")
        end
        return form.Refresh(math.min(width,view.formLayout and view.formLayout.maxWidth or width))
    end
end

-- One line under each page title.
local HELP = {
    home=L["Choose how to sell items and which trades to consider."],
    vendors=L["Enable merchant review and sales, including automatic sales."],
    auctions=L["Enable trading reports, auction tools and reminders."],
    ignored=L["Items hidden from Sell and Buy recommendations across your account."],
    appearance=L["Choose the theme of SellThat windows and set up the report window."],
    advanced=L["Adjust trading rules or collect a problem report."],
    about=L["Check the addon version, library providers and available commands."],
}

local function sharedWindow()
    local B = ns.Libraries
    if not B or not B.Widget then return end
    local lib, minor = B.Get("LibThatThat-1.0")
    if not lib or minor < 17 or type(lib.IntegrationPages)~="function" or type(lib.NewFieldRow)~="function" then return end
    local factory = profileFactory()
    local profilePage
    if factory then
        local ok, page = pcall(factory, {read=readProfiles, apply=applyProfile})
        if ok and type(page) == "table" and page.id == "profiles" and type(page.render) == "function" then
            profilePage = page
        end
    end
    local pages, entries = {}, {}
    for _, page in ipairs(S.PAGES) do
        if page.intKey then
            entries[#entries+1] = {id=page.intKey,title=page.label,description=page.description,help=page.description}
        end
    end
    local links = B.Call("IntegrationPages",L["Integrations"],entries,{direct=true})
    if type(links) ~= "table" or #links < #entries then return end
    local tabbed = type(lib.NewTabbedPage)=="function"
    local byID = {}
    for _, link in ipairs(links) do byID[link.id] = link end
    for _, p in ipairs(S.PAGES) do
        pages[#pages+1] = byID[p.id] or { id=p.id, title=p.label, group=p.group }
    end
    local function enter(id,body,view)
        S.body, S.controls = body, {}
        body.fields = S.controls
        if moving and (moveOwner ~= db() or db().windowLocked == true) then endMove(false) end
        view.OnLeave(function()
            endMove(false)
            if S.confirmation then S.confirmation.Close() end
            if S.controls.profileSaveAs then S.controls.profileSaveAs.Refresh(true) end
            S.body, S.controls = nil, {}
            if S.page == id then S.focus = nil end
            if ns.Preview and ns.Preview.frame then ns.Preview.frame:Hide() end
        end,"SellThat")
    end
    local function wrap(id,items,render)
        return function(body,width,view,height)
            enter(id,body,view)
            local extent = render(body,width,view,height)
            track(items,view.form)
            W.ApplyAppearance(T.Alpha("textAlpha"),T.Alpha("iconAlpha"))
            return extent
        end
    end
    local function form(id,items)
        return wrap(id,items,assert(B.Call("NewFormPage",{id="form",title=L["SellThat"],items=items,scope=db}),id).render)
    end
    local build = {
        home=homeItems, vendors=vendorItems, auctions=auctionItems, ignored=ignoredItems, about=aboutItems,
        profiles=function() return {{description=L["Profile management is unavailable."]}} end,
        appearance=oldLookItems,
        ["integrations/auctionator"]=auctionatorItems,
        ["integrations/keepthat"]=function()
            return integrationItems("keepthat","keepThat",L["Enable KeepThat"],function()
                return db().keepThat ~= false and L["Turning this off skips auction checks but blocks merchant sales while KeepThat is loaded."] or nil
            end)
        end,
        ["integrations/checkthat"]=function() return integrationItems("checkthat","checkThat",L["Enable CheckThat"]) end,
        ["integrations/outside"]=function()
            return integrationItems("outside","outsideData",L["Enable outside price data"],function()
                return L["Use historical prices written by SellThat Companion alongside Auctionator."]
            end)
        end,
    }
    for i,p in ipairs(pages) do
        local id = p.id
        p.help = HELP[id] or p.help
        local function tabs(list,get,set)
            pages[i] = assert(B.Call("NewTabbedPage",{id=id,title=p.title,group=p.group,scope=db,help=p.help,tabs=list,get=get,set=set}),id)
        end
        if id == "profiles" and profilePage then
            pages[i] = profilePage
        elseif id == "advanced" and tabbed then
            tabs({{id="buy",title=L["Buying rules"],render=form(id,buyingItems())},
                {id="scan",title=L["Scan options"],render=form(id,scanItems())},
                {id="debug",title=L["Debug"],render=form(id,debugItems())}},
                function() return advancedTab end,
                function(tab) advancedTab, S.focus = tab, nil; S.Redraw() end)
        elseif id == "advanced" then
            -- An earlier minor 17 may have loaded first. Keep both forms reachable.
            local items = buyingItems()
            items[#items+1] = {heading=L["Scan options"]}
            for _, item in ipairs(scanItems()) do items[#items+1] = item end
            p.render = form(id,items)
        else
            local after = id == "appearance" and tabbed and themeItems()
            local theme = after and themeTab(after)
            if theme then
                local list, notices = {{id=theme.id,title=theme.title,render=wrap(id,after,theme.render)}}, ns.Notices.Tab()
                if notices then list[2] = {id=notices.id,title=notices.title,render=wrap(id,{},notices.render)} end
                list[#list+1] = {id="report",title=L["Report window"],render=form(id,reportItems())}
                tabs(list)
            elseif id == "about" and tabbed and lib.NewCommandList then
                tabs({{id="summary",title=L["About"],render=form(id,aboutItems())},
                    {id="cli",title=L["CLI"],render=cliPage(lib)}})
            else
                p.render = form(id,build[id]())
            end
        end
    end
    local function scope()
        local view = S.shared
        if view and view.id then
            if view.id ~= S.page then
                S.page, S.errors, S.focus = view.id, {}, nil
                if view.id=="advanced" then advancedTab="buy" end
            end
        end
        local name = ns.Core.ActiveProfile()
        local shown = B.Call("ProfileDisplayName", name, ns.Core.ProfileCharacter(), ns.db and ns.db.profiles)
        return L["Profile: %s"]:format(shown or (name:gsub("|","||")))
    end
    local v = B.Widget("NewSettingsWindow","Open Refresh Close Select",{
        formLayout={headings="rule",actions="flow",maxWidth=600},
        personalProfiles=true, closeStyle=B.CloseStyle(),
        native=true, app=S.APP, style=T.Style(), title=L["SellThat"], addonTitle=L["Addon"], pages=pages,
        icon="Interface\\AddOns\\SellThat\\Media\\icon.tga",
        scope=scope,
        undo={title=L["Undo last change"],enabled=S.CanUndo,run=S.Undo},
        recovery={
            message=function(_,title) return L["Could not load %s. Your settings are unchanged."]:format(title) end,
            retry=L["Retry"],
            report=function(id,phase,err)
                S.body, S.controls = nil, {}
                ns.Log.Failure("settings", ("%s %s: %s"):format(id,phase,tostring(err)))
            end,
        },
    })
    if v then
        S.profileFactory = profilePage and factory
        v.frame:HookScript("OnHide",function()
            S.undo, S.errors = nil, {}
            if ns.Preview and ns.Preview.anchor == v.frame and ns.Preview.frame then ns.Preview.frame:Hide() end
        end)
    end
    return v
end

function S.Redraw()
    if not (S.frame and S.frame:IsShown() and ns.db) then return end
    S.shared.Refresh()
end

function S.Open(page, focus)
    local target, focusKey = S.Resolve(page, focus)
    if target == "vendors" and focusKey and D.meta[focusKey] and D.meta[focusKey].type ~= "bool"
        and focusKey ~= "merchantDays" then S.grayOpen = true end
    if target=="advanced" then advancedTab=scanFields[focusKey] and "scan" or "buy" end
    S.page = target
    S.focus = focusKey
    S.errors = {}
    if S.shared and S.profileFactory ~= profileFactory() then
        S.shared.Close()
        S.frame, S.shared, S.profileFactory, S.confirmation = nil, nil, nil, nil
    end
    S.shared = S.shared or sharedWindow()
    if not S.shared then
        ns.Log.Record("settings", "shared window unavailable")
        A.Print(L["Could not load %s. Your settings are unchanged."]:format(L["SellThat Settings"]))
        return false
    end
    S.frame=S.shared.frame
    S.shared.Open(target)
    local field = focusKey and S.controls[focusKey]
    if field and field.Focus then field.Focus() end
    return "native"
end

function S.Close()
    if S.shared then S.shared.Close() end
end

function S.IsShown()
    return S.frame ~= nil and S.frame:IsShown() and true or false
end

-- The launcher stays valid when the active library or profile changes.
local routes={Open=S.Open, HasPage=function(id) return id=="home" end}
local function registerLauncher()
    if S.launcherRegistered or A.InCombat() then return end
    S.launcherRegistered=ns.Libraries.Call("NewSettingsLauncher",routes,{
        app=S.APP,title=L["SellThat"],action=L["Open SellThat Settings"],
    })
end
A.OnEvent("PLAYER_LOGIN", registerLauncher)
A.OnEvent("PLAYER_REGEN_ENABLED", registerLauncher)
