-- SellThat supplies page content and actions. LTT owns every control and recovery.
local _, ns = ...
local A, L, D, Dr, Fmt, W = ns.Adapter, ns.L, ns.Defaults, ns.Draft, ns.Format, ns.Widgets
local S = { APP = "SellThat", W = 720, H = 540, SIDEBAR = 180, COMPACT_W = 520 }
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
    if ns.Merchant and ns.Merchant.visit then ns.Merchant.Refresh() end
    S.Redraw()
end

function S.ProfileChanged(pageRefreshes)
    T.Refresh()
    if ns.Merchant then ns.Merchant.SettingsChanged() end
    if ns.Window then ns.Window.Position() end
    S.undo = nil
    S.errors = {}
    paintLiveSurfaces()
    if ns.Minimap then ns.Minimap.Refresh() end
    if not pageRefreshes then S.Redraw() end
end

-- Commits a map of { key = newValue } (use NIL to clear a key like budgetCopper) as one undoable edit.
local function commit(changes, focusKey)
    local s = db()
    local prev, keys, changed = {}, {}, false
    for k, v in pairs(changes) do
        local nextVal = v
        if v == NIL then nextVal = nil end
        local curVal = s[k]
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
            s[k] = nextVal
            keys[#keys + 1] = k
        end
    end
    if not changed then return false end
    S.undo = { prev = prev, keys = keys }
    S.errors = {}
    if focusKey then S.focus = focusKey end
    local pick = keys[1]
    for _, k in ipairs(keys) do if ns.Core.FLIP_SETTINGS[k] then pick = k; break end end
    S.Changed(pick)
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
    local s = db()
    for k, v in pairs(u.prev) do
        if v == NIL then s[k] = nil else s[k] = v end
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
    S.confirmation = S.confirmation or ns.Libraries.Widget("NewConfirmation","Open Close Refresh",S.frame)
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
    minimap = "appearance", mask = "appearance", tooltip = "appearance",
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
    local status = state == "off" and L["Off"] or state == "not detected" and L["Not installed"]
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
            if state == "not detected" then status = L["No data file loaded"] end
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

---- Native UI builder (pooled) ----------------------------------------------------------------------------

local POOL_KINDS = { "texts", "boxes", "sections" }

local function ensurePools(body)
    if not body._pools then
        body._pools = {}
        body._used = {}
        for _, k in ipairs(POOL_KINDS) do body._pools[k], body._used[k] = {}, 0 end
    end
end

local function clearBody(body)
    ensurePools(body)
    for _, k in ipairs(POOL_KINDS) do
        local pool = body._pools[k]
        for i = 1, body._used[k] do
            local frame = k == "sections" and pool[i].frame or pool[i]
            frame:Hide()
        end
        body._used[k] = 0
    end
    S.controls = {}
end

local function acquire(body, kind, create)
    ensurePools(body)
    local idx = body._used[kind] + 1
    body._used[kind] = idx
    local obj = body._pools[kind][idx]
    if not obj then
        obj = create()
        body._pools[kind][idx] = obj
    end
    local frame = kind == "sections" and obj.frame or obj
    frame:ClearAllPoints()
    frame:Show()
    return obj
end

local function acquireText(body, font)
    local fs = acquire(body, "texts", function() return W.Text(body, font or "GameFontHighlightSmall") end)
    if fs.SetFontObject then fs:SetFontObject(font or "GameFontHighlightSmall") end
    if fs.SetJustifyH then fs:SetJustifyH("LEFT") end
    return fs
end

local function acquireBox(body)
    return acquire(body, "boxes", function()
        local f, surface = ns.Libraries.Call("NewPanel",body)
        assert(f and surface,"settings panel")
        f.surface=surface
        f.t1 = W.Text(f, "GameFontHighlight")
        f.t2 = W.Text(f, "GameFontHighlightSmall")
        f.b1=W.Button(f,L["Show in report"],120,function()
            if not (ns.AHTab.IsShown() or ns.Window.IsShown()) and not ns.AHTab.Open() then ns.Window.Show(true) end
            if ns.View.report and ns.View.report:IsShown() then ns.View.report:SetPage("sell") end
        end,24)
        f.b2=W.Button(f,L["Edit in Advanced"],128,function() S.Open("advanced","minPoints") end,24)
        return f
    end)
end

local function addSection(body, y, w, title)
    local section = acquire(body, "sections", function()
        return assert(ns.Libraries.Widget("NewSectionHeading","Render",body),"section heading")
    end)
    if y > 10 then y = y + 16 end
    section.frame:SetPoint("TOPLEFT", body, "TOPLEFT", 12, -y)
    return y + section.Render(w - 24, title) + 4
end

-- The shared settings shell already labels each page.
local function addIntro(body, y, w, text)
    local sub = acquireText(body, "GameFontHighlightSmall")
    W.Rect(sub,body,12,y,w-24)
    T.Set(sub, "muted")
    sub:SetText(text)
    local _, height = W.Measure(text, "GameFontHighlightSmall", w - 24)
    return y + math.max(16, math.ceil(height or 16)) + 10
end

local function addHeading(body, y, w, title, subtitle)
    return addIntro(body, addSection(body, y, w, title), w, subtitle)
end

-- A field belongs to its page and key. Refreshing a page must not hide a live draft.
local function sharedField(body, y, width, opts)
    local key, kind = opts.key, opts.kind
    local meta = D.meta[key]
    if kind == "input" and meta then
        if meta.type == "money" or key == "minMarginBp" then kind = "money"
        elseif meta.type == "int" or key == "budgetBp" then kind = "number"
        else return end
    elseif kind == "select" then kind = "choice"
    elseif kind ~= "check" and kind ~= "text" then return end
    local fields = body.fields
    local field = fields[key]
    local o = field and field.options or {
        title = opts.label, kind = kind, scope = db, arrows = kind == "money",
        compact = kind == "number" or kind == "choice" or kind == "money",
        strings = { gold=L["Gold"], silver=L["Silver"], copper=L["Copper"],
            invalidGold=L["Enter a whole, nonnegative gold amount."],
            invalidCoins=L["Silver and copper must each be 0–99."], invalid=L["Invalid value"] },
        reflow = function() S.Redraw() end,
    }
    o.help = opts.help
    if opts.effect and S.focus == key then o.help = opts.help .. "\n" .. opts.effect end
    o.disabled = function() return opts.disabled and opts.help or nil end
    if kind == "number" then
        o.integer, o.min, o.max = true, meta.min or 0, key == "budgetBp" and 100 or meta.max
        o.unit = key == "budgetBp" and "%" or nil
        o.invalid = L["Enter a whole number from %d to %d."]:format(o.min,o.max)
    elseif kind == "choice" then
        o.choices = {}
        for i,c in ipairs(opts.choices) do
            o.choices[i] = { id=c.value or c[1], title=c.text or c[2] }
        end
    end
    o.get = function()
        if kind == "money" then return db()[key] end
        if kind == "number" then return key=="budgetBp" and tonumber(opts.value:match("%d+")) or db()[key] end
        return opts.value
    end
    o.set = function(value)
        if kind == "money" then
            if key == "minMarginBp" and value > 100000 then
                return false, L["Enter an amount per %s of cost, such as %s or %s."]:format(Fmt.Coins(10000,"compact"), Fmt.Coins(1000,"compact"), Fmt.Coins(2000,"compact"))
            end
            if key == "greyAdvantage" and not ns.Rules.Price(value) then return false, L["Invalid value"] end
            return S.SetValue(key, value)
        end
        if kind == "number" then return S.SetText(key,tostring(value)) end
        if kind == "text" then return opts.onCommit(value) end
        opts.onChange(value)
        return true
    end
    if not field then
        field = ns.Libraries.Widget("NewFieldRow","Refresh Layout",body,o)
        if not field then return end
        fields[key], field.options = field, o
    end
    field.used = true
    field.frame:Show()
    W.Rect(field.frame,body,10 + (opts.x or 0),y)
    field.Refresh()
    local h = field.Layout(width - 20)
    S.controls[key] = field
    return y + h + 4
end

local function addRow(body, y, w, opts)
    if opts.kind and opts.kind ~= "button" and opts.kind ~= "info" then
        return (assert(sharedField(body,y,w,opts),opts.key))
    end
    local button = opts.kind == "button"
    local width = math.min(w-24,opts.inputW or 124)
    local stacked = w < (opts.inline and width+160 or 400)
    local textWidth = w-24-(button and not stacked and width+12 or 0)
    local top = y
    for i,text in ipairs({opts.label,opts.help or opts.value}) do
        local font = i==1 and "GameFontHighlight" or "GameFontHighlightSmall"
        local label = acquireText(body,font)
        T.Set(label, i==1 and "text" or "muted")
        label:SetText(text)
        W.Rect(label,body,12,y,textWidth)
        y = y + math.max(16,label:GetStringHeight())+4
    end
    if button then
        local key = opts.key
        local action = body.fields[key]
        if not action then
            action=assert(ns.Libraries.Widget("NewControl","Refresh",body,{
                kind="button",title=opts.buttonText,run=opts.onClick,
            }),key)
            body.fields[key]=action
        end
        action.used=true
        action.frame:Show()
        W.Rect(action.frame,body,(stacked or not opts.label) and 12 or w-12-width,stacked and y or top)
        y=math.max(y,(stacked and y or top)+action.Refresh(width))
        S.controls[key]=action
    end
    return y+10
end

local function check(body, y, w, key, label, help, x)
    return addRow(body, y, w, {
        key = key, kind = "check", label = label, help = help, x = x,
        value = db()[key], onChange = function(value) S.SetValue(key, value) end,
    })
end

local function renderVendors(body, w)
    local s = db()
    local y = addIntro(body, 10, w, L["Enable merchant review and sales, including automatic sales."])
    if not s.vendorsEnabled then return check(body, y, w, "vendorsEnabled", L["Vendors"]) end
    y = addHeading(body, y, w, L["Junk sales"], L["Choose which items qualify for automatic sales."])
    y = check(body, y, w, "autoSellGreys", L["Auto-sell Junk on open"], L["Sell eligible Junk even with the window off. Quest starters are protected."])
    y = check(body, y, w, "junkGreyGear", L["Include gray gear"], L["Sell gray weapons and armor. Keeps appearances you have not collected."])
    y = check(body, y, w, "junkWhites", L["Include white items"], L["Sell white junk. Ammo, reagents and profession items are always kept."])
    y = check(body, y, w, "junkGear", L["Include white gear"], L["Sell white weapons and armor when you have the appearance. Tools and ammo are always kept."])
    y = addHeading(body, y, w, L["Merchant review"], L["Choose what appears during a merchant visit."])
    y = check(body, y, w, "merchantWindow", L["Show at merchants"], L["Review bag stacks beside the merchant window."])
    y = check(body, y, w, "merchantChat", L["Print sales to chat"], L["Show each confirmed stack and the Junk total."])
    if s.merchantWindow then
        y = check(body, y, w, "merchantProfit", L["Profitable"], L["Offer verified profitable sales and the vendor shortcut."])
        y = check(body, y, w, "merchantHeld", L["Held"], L["Allow manual review of price warnings. Locks always apply."])
        y = check(body, y, w, "merchantLedger", L["Sold ledger"], L["List confirmed sales until the merchant closes."])
        y = check(body, y, w, "confirmSellAll", L["Confirm Sell All"], L["Ask before selling a group. Individual sales are immediate."])
        y = check(body, y, w, "merchantTotals", L["Show visit totals"], L["Show verified sales and gold received."])
    end
    y = addHeading(body, y, w, L["Sale protection"], L["Protect items that sell for more at auction."])
    if s.merchantWindow then
        y = addRow(body, y, w, {
            key = "merchantDays", kind = "input", label = L["Vendor history (days)"],
            help = L["Hold items if auction net was higher in the last 3–30 days."],
            value = tostring(s.merchantDays), inputW = 72,
            onCommit = function(t) S.Edit("merchantDays", t) end,

        })
    end
    local disclosure=body.fields.grayDisclosure or assert(ns.Libraries.Widget("NewControl","Refresh",body,{
        kind="disclosure",title=L["Junk protection"],
        get=function() return S.grayOpen==true end,
        set=function(open) S.grayOpen=open; S.Redraw(); return true end,
    }),"Junk protection")
    body.fields.grayDisclosure,S.controls.grayDisclosure=disclosure,disclosure
    disclosure.used=true
    disclosure.frame:Show()
    W.Rect(disclosure.frame,body,12,y)
    y=y+disclosure.Refresh(math.min(w-24,220))+6

    if S.grayOpen then
        local function threshold(key, label, help)
            y = addRow(body, y, w, {
                key = key, kind = "input", label = label, help = help,
                value = D.Text(key, s[key]), inputW = 90,
                onCommit = function(t) S.Edit(key, t) end,

            })
        end
        threshold("greySales", L["Minimum confirmed sales"], L["Only matched auction receipts count here."])
        threshold("greySaleDays", L["Minimum distinct sale days"])
        threshold("greyWindow", L["Review period (days)"])
        threshold("greyAdvantage", L["Minimum extra per item after fees"])
        y = addHeading(body, y, w, L["Sustained market activity"], L["Set the minimum activity that counts as regular demand."])
        threshold("junkWindow", L["Market history (days)"])
        threshold("junkDays", L["Minimum active days"])
        threshold("junkUnits", L["Minimum daily units"])
        threshold("junkListings", L["Minimum daily listings"])
        threshold("junkBand", L["Median price tolerance (%)"])
        threshold("junkMargin", L["Minimum AH advantage (%)"])
        threshold("junkShare", L["Minimum qualifying days (%)"])
    end
    return y + 12
end

local function renderHome(body, w)
    local s = db()
    local y = addIntro(body, 10, w, L["Choose how to sell items and which trades to consider."])
    y = addHeading(body, y, w, L["Features"], L["Both features can use Auctionator, Companion and KeepThat."])
    local half = w >= 440 and math.floor(w / 2)
    local bottom = check(body, y, half or w, "vendorsEnabled", L["Vendors"])
    y = math.max(bottom, check(body, half and y or bottom, half or w, "auctionsEnabled", L["Auction House"], nil, half))
    if not s.auctionsEnabled then return y + 12 end
    local curPreset = presetOf(s)
    y = addHeading(body, y, w, L["Strategy"], L["Choose goals for selling and buying."])

    if not curPreset then
        local banner = acquireBox(body)
        banner:SetPoint("TOPLEFT", body, "TOPLEFT", 12, -y)
        banner:SetSize(w - 24, 30)
        W.Surface(banner.surface)
        banner.t1:Hide(); banner.b1:Hide(); banner.b2:Hide()
        local txt = banner.t2
        txt:ClearAllPoints()
        txt:SetPoint("LEFT", banner, "LEFT", 10, 0)
        txt:SetWidth(w - 44)
        T.Set(txt, "warning")
        txt:SetText(L["You changed a number in Advanced. Your strategy is Custom."])
        txt:Show()
        y = y + 38
    end

    local choices = {
        {id="starter", title=L["Starter (new account)"], description=L["See small gains from three days of prices."]},
        {id="balanced", title=L["Balanced"], description=L["Wait for prices on five days and look for at least %s per stack."]:format(Fmt.Coins(5000,"compact"))},
        {id="strict", title=L["Strict"], description=L["Longer history and bigger stack profits."]},
    }
    if not body.deck then
        for _, item in ipairs(choices) do
            local preset = Dr.PRESETS[item.id]
            local stats = L["%dd · %s profit · %s/%s · %s"]:format(preset.minPoints,
                Fmt.Coins(preset.minProfit,"compact"), Fmt.Coins(preset.minMarginBp,"compact"),
                Fmt.Coins(10000,"compact"), Dr.Percent(preset.budgetBp))
            item.description = table.concat({item.description,stats},"\n")
        end
        body.deck = ns.Libraries.Widget("NewChoiceCards","Refresh",body,choices,
            function(id) return presetOf(db()) == id end, S.SelectPreset, false)
    end
    local deck = assert(body.deck,"strategy")
    deck.frame:Show()
    W.Rect(deck.frame,body,12,y)
    y = y + deck.Refresh(w-24) + 14

    -- Live Impact Strip (dynamic height from wrapped line heights)
    local resText, budText = bagSummaryLine(), budgetSummaryLine()
    local stripW = w - 24
    local textW = math.max(120, stripW - 24)
    local _, resH = W.Measure(resText, "GameFontHighlight", textW)
    local _, budH = W.Measure(budText, "GameFontHighlightSmall", textW)
    resH = math.max(16, math.ceil(resH or 16))
    budH = math.max(14, math.ceil(budH or 14))
    local reportW = math.min(textW, math.ceil(W.Measure(L["Show in report"], "GameFontHighlight")) + 24)
    local advancedW = math.min(textW, math.ceil(W.Measure(L["Edit in Advanced"], "GameFontHighlight")) + 24)
    local stacked = textW < reportW + advancedW + 8
    local stripH = 10 + resH + 6 + budH + 12 + (stacked and 56 or 24) + 10

    local strip = acquireBox(body)
    strip:SetPoint("TOPLEFT", body, "TOPLEFT", 12, -y)
    strip:SetSize(stripW, stripH)
    W.Surface(strip.surface)

    local resLine = strip.t1
    resLine:ClearAllPoints()
    resLine:SetPoint("TOPLEFT", strip, "TOPLEFT", 12, -10)
    resLine:SetWidth(textW)
    T.Set(resLine, "text")
    resLine:SetText(resText)
    resLine:Show()

    local budLine = strip.t2
    budLine:ClearAllPoints()
    budLine:SetPoint("TOPLEFT", strip, "TOPLEFT", 12, -(10 + resH + 6))
    budLine:SetWidth(textW)
    T.Set(budLine, "muted")
    budLine:SetText(budText)
    budLine:Show()

    local btnReport = strip.b1
    btnReport:ClearAllPoints()
    W.Size(btnReport,reportW,24)
    btnReport:SetPoint("BOTTOMLEFT", strip, "BOTTOMLEFT", 12, stacked and 42 or 10)
    btnReport:Show()
    S.controls.showReport = btnReport

    local btnAdv = strip.b2
    btnAdv:ClearAllPoints()
    W.Size(btnAdv,advancedW,24)
    if stacked then btnAdv:SetPoint("TOPLEFT",btnReport,"BOTTOMLEFT",0,-8)
    else btnAdv:SetPoint("LEFT", btnReport, "RIGHT", 8, 0) end
    btnAdv:Show()
    S.controls.editAdvanced = btnAdv
    y = y + stripH + 12

    return y + 12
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

local function renderBuying(body, w)
    local s = db()
    local y = addIntro(body, 10, w, L["Change the numbers behind your strategy. Changing one makes the strategy Custom."])

    y = addRow(body,y,w,{
        key="priceReference",kind="select",label=L["Price reference"],
        help=L["Compare prices in item details. This does not change buying rules."],
        value=s.priceReference,choices={{"auction",L["Current auction price"]},{"median",L["Recent median"]},
            {"outside",L["Companion estimate"]}},
        onChange=function(value) S.SetValue("priceReference",value) end,
    })
    y = addRow(body, y, w, {
        key = "minPoints", kind = "input", label = L["Price days needed"],
        help = L["Count each day with a price once for selling and buying."],
        effect = bagSummaryLine(),
        value = tostring(s.minPoints), inputW = 72,
        onCommit = function(t) S.Edit("minPoints", t) end,
    })
    y = addRow(body, y, w, {
        key = "minProfit", kind = "input", label = L["Profit per stack"],
        help = L["Set the smallest gain per stack after fees and cost."],
        effect = bagSummaryLine(),
        value = Dr.MoneyText(s.minProfit), inputW = 96,
        onCommit = function(t) S.Edit("minProfit", t) end,
    })
    y = addRow(body, y, w, {
        key = "minMarginBp", kind = "input", label = L["Profit per %s of cost"]:format(Fmt.Coins(10000,"compact")),
        help = L["At %s per gold, a %s cost must earn at least %s."]:format(Fmt.Coins(2000,"compact"), Fmt.Coins(20000,"compact"), Fmt.Coins(4000,"compact")),
        effect = bagSummaryLine(),
        value = Dr.MoneyText(s.minMarginBp), inputW = 96,
        onCommit = function(t) S.Edit("minMarginBp", t) end,
    })

    local mode = s.budgetCopper ~= nil and "fixed" or "share"
    y = addRow(body, y, w, {
        key = "budgetMode", kind = "select", label = L["Buying limit"],
        help = L["Choose a share of carried gold or a fixed amount."],
        effect = budgetSummaryLine(),
        value = mode, inputW = 152,
        choices = {
            { value = "share", text = L["Share of carried gold"] },
            { value = "fixed", text = L["Fixed amount"] },
        },
        onChange = function(v) S.SetMode(v) end,
    })
    if mode == "share" then
        y = addRow(body, y, w, {
            key = "budgetBp", kind = "input", label = L["Percent of carried gold"],
            help = L["Limit one scan's purchases to this share of your gold."],
            effect = budgetSummaryLine(),
            value = Dr.Percent(s.budgetBp), inputW = 84,
            onCommit = function(t) S.Edit("budgetBp", t) end,
        })
    else
        y = addRow(body, y, w, {
            key = "budgetCopper", kind = "input", label = L["Amount to spend"],
            help = L["Limit one scan's purchases to this amount."],
            effect = budgetSummaryLine(),
            value = Dr.MoneyText(s.budgetCopper or 0), inputW = 96,
            onCommit = function(t) S.Edit("budgetCopper", t) end,
        })
    end

    if body.fields and S.profileFactory then
        local active = ns.Core.ActiveProfile()
        y = sharedField(body, y, w, {
            key="profileSaveAs", kind="text", label=L["Save current as profile"], value="",
            help=L["Type a name and press Enter to save a copy of your current settings and switch to it."],
            onCommit=function(name) return applyProfile("save",name,active) end,
        }) or y
    end
    return y + 12
end

local function renderScan(body, w, y)
    local s = db()
    y = addIntro(body, y or 10, w, L["Choose how much market history to use."])
    local options = {
        {"windowDays", L["Look back this many days"], L["Use daily prices from this period to find the usual price."]},
        {"maxAgeDays", L["Maximum price age in days"], L["Zero uses today's prices only."]},
        {"flipQty", L["Units to plan per purchase"], L["Use this quantity when the scan omits stock."]},
        {"scanMin", L["Minimum items for a full scan"], L["Count the scan as full after this many items have prices today."]},
    }
    if body.fields and not body.scanForm then
        local items = {}
        for i,opt in ipairs(options) do
            local key, meta = opt[1], D.meta[opt[1]]
            items[i] = {fieldKey=key, title=opt[2], help=opt[3], kind="number", compact=true, integer=true, min=meta.min, max=meta.max,
                invalid=L["Enter a whole number from %d to %d."]:format(meta.min,meta.max), scope=db,
                get=function() return db()[key] end,
                set=function(n) return S.SetText(key,tostring(n)) end}
        end
        body.scanForm = ns.Libraries.Widget("NewForm","Refresh",body,items,S.Redraw)
    end
    assert(body.scanForm,"scan settings")
    W.Rect(body.scanForm.frame,body,10,y)
    y = y + body.scanForm.Refresh(w-20) + 8
    y = addRow(body, y, w, {
        key = "house", kind = "select", label = L["Auction house fee"],
        help = L["Automatic uses 15% when the house is unknown."],
        value = s.house or "auto", inputW = 152,
        choices = {
            { value = "auto", text = L["Automatic"] },
            { value = "faction", text = L["Faction house (5%)"] },
            { value = "neutral", text = L["Neutral house (15%)"] },
            { value = "unknown", text = L["Unknown (15%)"] },
        },
        onChange = function(v) S.SetValue("house", v) end,
    })
    y = addRow(body, y, w, {
        key = "requireSupply", kind = "check", label = L["Require market supply count"],
        help = L["While Companion data is current, hide Buy items whose listed count is unknown."],
        value = s.requireSupply ~= false,
        onChange = function(v) S.SetValue("requireSupply", v) end,
    })
    return y + 12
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

local function renderIgnored(body, w)
    local y = addIntro(body, 10, w, L["Items hidden from Sell and Buy recommendations across your account."])
    local list = ns.Core.IgnoredList and ns.Core.IgnoredList() or {}
    if body.tracker then body.tracker.frame:Hide() end
    if #list == 0 then
        y = addRow(body, y, w, {
            key = "ignoredEmpty", kind = "info", label = L["No ignored items"],
            value = L["Click any item in Sell or Buy and press Ignore to hide it."],
        })
        return y + 12
    end
    y = addRow(body, y, w, {
        key = "ignoredClear", kind = "button", label = L["Ignored items (%d)"]:format(#list),
        help = L["Restore every ignored item back to Sell and Buy reports."],
        buttonText = L["Restore all"], inputW = 112,
        onClick = restoreIgnored,
    })
    if body.fields then
        body.tracker = body.tracker or ns.Libraries.Widget("NewTracker","Refresh",body,{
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
        local tracker=body.tracker
        local height=math.min(344,math.max(160,#list*46+72))
        if tracker and tracker.Refresh(w-24,height) then
            tracker.frame:Show()
            W.Rect(tracker.frame,body,12,y)
            return y+height+12
        end
    end
    error("ignored items")
end

local function appearanceEditor(body)
    local keys={background="bgAlpha",text="textAlpha",icon="iconAlpha",scale="reportScale",locked="windowLocked"}
    local sample, ghost
    local function preview(parent,width)
        if not sample then
            local surface
            sample,surface=ns.Libraries.Call("NewPanel",parent)
            sample.surface=surface
            sample.label=W.Text(sample,"GameFontNormal")
            sample.label:SetPoint("LEFT",sample,"LEFT",34,0)
            sample.icon=sample:CreateTexture(nil,"ARTWORK")
            sample.icon:SetTexture("Interface\\Buttons\\UI-GroupLoot-Coin-Up")
            W.Rect(sample.icon,sample,5,6,22,22)
        end
        local s=db()
        local scale = s.reportScale/100
        sample.label:SetWidth(math.max(1,width/scale-42))
        sample.label:SetWordWrap(true)
        sample.label:SetText(L["Preview shows sample data."])
        local height = math.max(34,math.ceil(sample.label:GetStringHeight())+12)
        W.Rect(sample,parent,0,0,width/scale,height)
        sample:SetScale(scale)
        W.Surface(sample.surface)
        sample.label:SetAlpha(s.textAlpha/100)
        sample.icon:SetAlpha(s.iconAlpha/100)
        return math.ceil(height*scale)
    end
    local move={
        owner=db, locked=function() return db().windowLocked==true end,
        preview=function()
            ghost=ns.Preview.Build()
            ghost:SetScale(db().reportScale/100)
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
    }
    local fields = {}
    for name,key in pairs(keys) do
        if name ~= "locked" then
            local meta = D.meta[key] or {}
            fields[name] = {min=meta.min,max=meta.max,step=1,exact=true}
        end
    end
    return ns.Libraries.Widget("NewAppearanceEditor","Refresh",body,{
        fields=fields,
        scope=db,move=move,preview=preview,previewTitle=L["Preview"],
        strings={color=L["Surface color"],background=L["Background opacity"],text=L["Text opacity"],
            icon=L["Icon and chart opacity"],scale=L["Scale"],locked=L["Lock report position"],
            move=L["Move preview"],resetPosition=L["Reset position"],done=L["Done"],cancel=L["Cancel"]},
        get=function(k)
            local c=T.Surface()
            if k=="color" then return {c.r,c.g,c.b} end
            return db()[keys[k]]
        end,
        set=function(k,v)
            if k=="color" then return S.SetValue("surface",{r=v[1],g=v[2],b=v[3]}) end
            return S.SetValue(keys[k],v)
        end,
        pick=true,
        previewColor=function(rgb,done)
            if not sample then return end
            local c=not done and rgb and {r=rgb[1],g=rgb[2],b=rgb[3]}
            W.Surface(sample.surface,c)
        end,
        resetPosition=function() commit({windowX=NIL,windowY=NIL}) end,
    })
end

local function themeChoices()
    local out = {}
    for i, c in ipairs(T.Choices()) do out[i] = { c.id, c.title } end
    return out
end

local function renderAppearance(body, w)
    local s = db()
    local y = addIntro(body, 10, w, L["Choose a theme for SellThat windows. At 0% opacity, SellThat draws no fill or border."])
    if T.Choices() then
        y = addRow(body, y, w, {
            key = "theme", kind = "select", label = L["Theme"], help = L["Changes the colors of all SellThat windows at once."],
            choices = themeChoices(), value = T.Selected(), onChange = function(id) S.SetValue("theme", id) end,
        })
    end
    if s.surface then
        y = addRow(body, y, w, {
            key = "themeColor", kind = "button", label = L["Surface color"],
            help = L["Your own surface color replaces the theme color."], buttonText = L["Use theme color"], inputW = 140,
            onClick = function() S.SetValue("surface", nil) end,
        })
    end

    y = check(body, y, w, "minimap", L["Show minimap button"], L["Show a minimap button to open the report or settings."])
    y = check(body, y, w, "mask", L["Show bag marks"], L["Mark bag stacks that qualify for sale."])
    y = check(body, y, w, "tooltip", L["Show tooltip line"], L["Show the opportunity in the item tooltip."])
    y = addRow(body, y, w, {
        key = "preview", kind = "button", label = L["Sample preview"],
        help = L["Show sample rows using your current color and opacity."],
        buttonText = L["Show preview"], inputW = 124,
        onClick = function() if ns.Preview then ns.Preview.Toggle(S.frame) end end,
    })
    body.editor=body.editor or assert(appearanceEditor(body),"appearance")
    W.Rect(body.editor.frame,body,12,y)
    return y+body.editor.Refresh(w-24)+12
end

local function providerStatus(body, w, key)
    local state, detail = intStatusText(key)
    body.providerStatus = body.providerStatus or assert(ns.Libraries.Widget("NewStatus","Render",body))
    W.Rect(body.providerStatus.frame,body,12,10)
    return 22 + body.providerStatus.Render(w-24,"info",L["Status: %s"]:format(state),detail or L["Auctionator supplies prices."])
end

local function renderAuctionator(body, w)
    local y = providerStatus(body, w, "auctionator")

    y = addRow(body, y, w, {
        key = "auctionSettings", kind = "button", label = L["Auction House"], buttonText = L["Settings"],
        onClick = function() S.Open("auctions") end,
    })
    return y + 12
end

local function renderAuctions(body, w)
    local s = db()
    local y = addIntro(body, 10, w, L["Enable trading reports, auction tools and reminders."])
    if not s.auctionsEnabled then return check(body, y, w, "auctionsEnabled", L["Auction House"]) end
    y = check(body, y, w, "sellBar", L["Show sell bar"], L["Show the next stack at the auction house."])
    y = addRow(body, y, w, {
        key = "autoList", kind = "check", label = L["Write shopping list after a scan"],
        help = L["Replaces SellThat: Flips automatically after a full scan."],
        value = s.autoList, onChange = function(v) S.SetValue("autoList", v) end,
    })
    y = addRow(body, y, w, {
        key = "staging", kind = "check", label = L["Stage stacks in Auctionator Selling"],
        help = L["You still review and post each stack yourself."],
        value = s.staging ~= false, onChange = function(v) S.SetValue("staging", v) end,
    })
    local hasLib = A.LibAHTab() ~= nil
    y = addRow(body, y, w, {
        key = "ahTab", kind = "check", label = L["Show auction house tab"],
        help = hasLib and L["LibAHTab is available."] or L["LibAHTab is not installed; uses standard tab fallback."],
        value = s.ahTab ~= false, onChange = function(v) S.SetValue("ahTab", v) end,
    })
    y = addRow(body, y, w, {
        key = "scanRemind", kind = "check", label = L["Scan reminder"],
        help = L["Prompt at the auction house when prices get old."],
        value = s.scanRemind ~= false, onChange = function(v) S.SetValue("scanRemind", v) end,
    })
    if s.scanRemind ~= false then
        y = addRow(body, y, w, {
            key = "remindHours", kind = "input", label = L["Hours between reminders"],
            help = L["Hours before SellThat reminds you to run a full scan (1-720)."],
            value = tostring(s.remindHours), inputW = 72,
            onCommit = function(t) S.Edit("remindHours", t) end,
        })
    end
    return y + 12
end

local function renderIntegration(body, w, key, setting, title, help)
    local y = providerStatus(body, w, key)
    y = addRow(body, y, w, {
        key = setting, kind = "check", label = title, help = help,
        value = ns.Integrations.Enabled(key), onChange = function(v) S.SetValue(setting, v) end,
    })
    if key == "outside" and ns.Integrations.Active(key) then
        local credits = ns.OutsideData.CreditLine()
        if credits then y = addRow(body, y, w, { label = L["Data attribution"], help = credits }) end
    end
    return y + 12
end

local function renderDebug(body, w)
    local y = addHeading(body,10,w,L["Recording"],L["Turn recording on. Repeat the problem. Open the report. Press Ctrl+A, then Ctrl+C to copy it. Turn recording off."])
    y = addRow(body,y,w,{key="debugRecording",kind="check",label=L["Enable debug recording"],
        value=ns.Log.Recording(),onChange=ns.Log.SetRecording})
    y = addHeading(body,y,w,L["Debug report"],L["Review the recorded events before sharing them."])
    y = addRow(body,y,w,{key="showDebug",kind="button",
        buttonText=L["Show debug report"],inputW=136,onClick=function() ns.LogWindow.Copy() end})
    y = addHeading(body,y,w,L["Clear"],L["Use /st log clear to clear diagnostics after confirmation. Sales, settings and profiles stay the same."])
    return addRow(body,y,w,{key="clearDebug",kind="button",
        buttonText=L["Clear recording"],inputW=120,onClick=function() ns.Slash.Handle("log clear") end})
end

local function renderAbout(body, w)
    local width = w
    if not body.about then
        body.inventory = body.inventory or A.CreateFrame("Frame",nil,body)
        body.about = assert(ns.Libraries.Call("NewAbout",body.inventory,width,ns.LibThatThatPins,{
            heading=L["SellThat · Version %s"]:format(A.Version() or L["unknown"]),
            purpose=L["Review items to sell and track your trading results."],
            gettingStarted=L["Getting started"],
            guide=L["Check Today for opportunities. Review the merchant queues before selling."],
            libraries=L["Libraries"], library=L["Library"], status=L["Status"],
            libraryHelp=L["Compare the included versions with the ones loaded for this session."],
            embedded=L["Embedded"], active=L["Active"], missing=L["Not installed"],
            matching=L["Matching"], newer=L["Newer"], older=L["Older"],
        }),"libraries")
    end
    local about=body.about
    assert(about.Refresh(width))
    W.Rect(body.inventory,body,0,0,width,about.height)
    body.inventory:Show()
    local y = about.height + 8
    local credits = ns.OutsideData and ns.OutsideData.CreditLine and ns.OutsideData.CreditLine()
    if credits then
        y = addRow(body, y, w, { label = L["Data attribution"], help = credits })
    end
    return y + 12
end

---- Frame construction & redraw ---------------------------------------------------------------------------

local function drawPage(body,cw,tabbed)
    for _, field in pairs(body.fields or {}) do field.used = false end
    clearBody(body)
    if body.deck then body.deck.frame:Hide() end
    if body.inventory then body.inventory:Hide() end
    body:SetWidth(cw)

    local page = S.page or "home"
    local h
    if page == "home" then h = renderHome(body, cw)
    elseif page == "vendors" then h = renderVendors(body, cw)
    elseif page == "auctions" then h = renderAuctions(body, cw)
    elseif page == "advanced" and not tabbed then
        -- An earlier minor 17 may have loaded first. Keep both forms reachable.
        h = renderScan(body,cw,addSection(body,renderBuying(body,cw),cw,L["Scan options"]))
    elseif page == "advanced" then h = (advancedTab=="debug" and renderDebug or advancedTab=="scan" and renderScan or renderBuying)(body, cw)
    elseif page == "ignored" then h = renderIgnored(body, cw)
    elseif page == "profiles" then h = addIntro(body,10,cw,L["Profile management is unavailable."])
    elseif page == "appearance" then h = renderAppearance(body, cw)
    elseif page == "integrations/auctionator" then h = renderAuctionator(body, cw)
    elseif page == "integrations/keepthat" then
        h = renderIntegration(body,cw,"keepthat","keepThat",L["Enable KeepThat"],
            db().keepThat ~= false and L["Turning this off skips auction checks but blocks merchant sales while KeepThat is loaded."] or nil)
    elseif page == "integrations/checkthat" then
        h = renderIntegration(body,cw,"checkthat","checkThat",L["Enable CheckThat"])
    elseif page == "integrations/outside" then
        h = renderIntegration(body,cw,"outside","outsideData",L["Enable outside price data"],
            L["Use historical prices written by SellThat Companion alongside Auctionator."])
    else h = renderAbout(body, cw) end

    for _, field in pairs(body.fields or {}) do if not field.used then field.frame:Hide() end end
    return h
end

local function cliPage(lib)
    local form
    return function(body,width)
        if not form then
            form=assert(lib.NewForm(body,{
                {heading=L["Commands"]},
                {description=L["Enter commands in chat. Replace text in angle brackets with your own value."]},
                {create=function(parent)
                    return assert(lib.NewCommandList(parent,{
                        {"/st",L["Open the trading report."]},
                        {"/st settings <page>",L["Open a Settings page."]},
                        {"/st scan",L["Refresh prices from your active source."]},
                        {"/st qs",L["Start a Quick Scan at the auction house."]},
                        {"/st list",L["Export searches to Auctionator."]},
                        {"/st get <key>",L["Read a setting."]},
                        {"/st set <key> <value>",L["Change a setting."]},
                        {"/st status",L["Check diagnostic status."]},
                        {"/st debug on",L["Start recording. Use /st debug off to stop."]},
                        {"/st log",L["Open the event log."]},
                        {"/st log clear",L["Ask to clear recorded events."]},
                    }))
                end},
                {heading=L["Find the right command"]},
                {description=L["Use help to see all available commands."]},
                {create=function(parent)
                    return assert(lib.NewCommandList(parent,{
                        {"/st help",L["List the available commands."]},
                    }))
                end},
            }))
            form.frame:SetPoint("TOPLEFT")
        end
        return form.Refresh(width)
    end
end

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
    for i,p in ipairs(pages) do
        local id = p.id
        if id == "profiles" and profilePage then
            pages[i] = profilePage
        else
            p.render = function(body,width,view,viewportHeight)
                S.body = body
                body.fields = body.fields or {}
                if view.OnLeave then
                    view.OnLeave(function()
                        if S.confirmation then S.confirmation.Close() end
                        if body.fields.profileSaveAs then body.fields.profileSaveAs.Refresh(true) end
                        S.body, S.controls = nil, {}
                        if S.page == id then S.focus = nil end
                        if ns.Preview and ns.Preview.frame then ns.Preview.frame:Hide() end
                    end,"SellThat")
                end
                local height = drawPage(body,width,tabbed)
                W.ApplyAppearance(db().textAlpha/100,db().iconAlpha/100)
                return height
            end
            if id == "about" and tabbed and lib.NewCommandList then
                pages[i] = assert(B.Call("NewTabbedPage",{
                    id=id,title=p.title,group=p.group,scope=db,
                    help=L["Check the addon version, library providers and available commands."],
                    tabs={{id="summary",title=L["About"],render=p.render},
                          {id="cli",title=L["CLI"],render=cliPage(lib)}},
                }))
            elseif id == "advanced" and tabbed then
                pages[i] = B.Call("NewTabbedPage",{
                    id=id, title=p.title, group=p.group, scope=db,help=L["Adjust trading rules or collect a problem report."],
                    tabs={{id="buy",title=L["Buying rules"],render=p.render},
                          {id="scan",title=L["Scan options"],render=p.render},
                          {id="debug",title=L["Debug"],render=p.render}},
                    get=function() return advancedTab end,
                    set=function(tab) advancedTab, S.focus = tab, nil; S.Redraw() end,
                })
                if not pages[i] then return end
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
        personalProfiles=true,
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
    local field = focusKey and S.body and S.body.fields and S.body.fields[focusKey]
    if not field and focusKey and S.controls then field = S.controls[focusKey] end
    if not field and focusKey and S.body and S.body.scanForm then field = S.body.scanForm.Field(focusKey) end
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
