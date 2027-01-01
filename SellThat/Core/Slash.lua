-- /st commands. Run(text) is plain Lua: it returns the lines to print, so tests drive it without a client.
local _, ns = ...
local A, L, D, F = ns.Adapter, ns.L, ns.Defaults, ns.Flips
local Slash = { NAMES = { "/st", "/sellthat" } }
ns.Slash = Slash

-- The CLI tab and /st help show this list: own commands first, then the common ones in the order of the LTT standard.
Slash.ROWS = {
    { "/st", L["Open the trading report."] },
    { "/st scan", L["Refresh prices from your active source."] },
    { "/st qs", L["Start a Quick Scan at the auction house."] },
    { "/st list", L["Export searches to Auctionator."] },
    { "/st audit", L["Check your saved money and sales records for errors."] },
    { "/st bought <item> <count> <total price>", L["Record the cost of items that you bought."] },
    { "/st settings <page>", L["Open a settings page."] },
    { "/st status", L["Show the current state."] },
    { "/st get <key>", L["Read one setting, or list them all."] },
    { "/st set <key> <value>", L["Change a setting."] },
    { "/st debug <on/off>", L["Start or stop recording."] },
    { "/st log", L["Open the debug report."] },
    { "/st log clear", L["Ask to clear the recording."] },
    { "/st help", L["List the commands."] },
}

local function help()
    local out = {}
    for i, row in ipairs(Slash.ROWS) do out[i] = row[1] .. "  " .. row[2] end
    return out
end

local KEYS = { vendorsenabled = "vendorsEnabled", auctionsenabled = "auctionsEnabled", minprofit = "minProfit", minmargin = "minMarginBp", maxage = "maxAgeDays", window = "windowDays",
    minpoints = "minPoints", remindhours = "remindHours", budgetpercent = "budgetBp", budgetcopper = "budgetCopper", budget = "budgetCopper",
    flipqty = "flipQty", scanmin = "scanMin", house = "house", autolist = "autoList", staging = "staging",
    ahtab = "ahTab", scanremind = "scanRemind", keepthat = "keepThat", checkthat = "checkThat", outsidedata = "outsideData",
    requiresupply = "requireSupply",
    skipcancels = "skipCancels",
    sellvendorbetter = "sellVendorBetter",
    autosellgreys = "autoSellGreys", junkgreygear = "junkGreyGear", junkwhites = "junkWhites", junkgear = "junkGear",
    tooltip = "tooltip", mask = "mask", sellbar = "sellBar", minimap = "minimap", bgalpha = "bgAlpha", textalpha = "textAlpha", iconalpha = "iconAlpha" }
Slash.KEYS = KEYS

local function parseItemToken(rest)
    return rest:match("^(|c[^|]+|H.-|h.-|h|r)") or rest:match("^(|H.-|h.-|h)") or rest:match("^(%S+)")
end

local function setting(key, value)
    local meta = D.meta[KEYS[key]]
    return L["%s = %s"]:format(key, meta and meta.type == "money" and value ~= nil and ns.Format.Coins(value) or D.Text(KEYS[key], value))
end

-- The reason that a value does not fit: the values that do, or the other setting that stops it.
local function wrong(id, value, why)
    if D.Parse(id, value) then return L["Wrong value. %s"]:format(why) end
    return L["Wrong value. Use %s."]:format(D.Fits(id))
end

local function saved(id)
    if ns.Theme.LOOK[id] then return ns.Theme.Get(id) end
    return ns.db.settings[id]
end

local trading = { scan=true, quickscan=true, qs=true, list=true, watch=true, unwatch=true,
    cancel=true, npc=true, portfolio=true, snipe=true, learnvendor=true, history=true, bought=true }

function Slash.Run(text)
    local cmd, rest = (text or ""):match("^%s*(%S*)%s*(.-)%s*$")
    cmd = cmd:lower()
    if trading[cmd] and ns.db and not ns.Core.AuctionsOn() then
        return { A.SelfFound() and L["Auction House features are paused for this Self-Found character."]
            or L["Auction House is off. Open /st settings to enable it."] }
    end
    if cmd == "" then
        ns.View.Toggle(true)
        return {}
    elseif cmd == "history" then
        local owner, now = A.CharKey(), ns.Core.Now()
        if not owner or not now then return { L["No recorded picks."] } end
        local results = ns.Core.TradeResults({ [owner] = true }, 0, ns.Core.Today())
        return ns.Rows.History(results, tonumber(rest), ns.Core.ItemName, now)
    elseif cmd == "settings" then
        local p1, p2 = rest:match("^(%S*)%s*(%S*)")
        p1, p2 = p1 and p1:lower() or "", p2 and p2:lower() or ""
        local page = p1 ~= "" and (p2 ~= "" and (p1 .. "/" .. p2) or p1) or nil
        if page and not ns.Settings.HasPage(page) then
            local ids = {}
            for i, p in ipairs(ns.Settings.PAGES) do ids[i] = p.id end
            return { L["Unknown page. Pages: %s"]:format(table.concat(ids, ", ")) }
        end
        ns.Settings.Open(page)
        return {}
    elseif cmd == "profile" or cmd == "profiles" then
        ns.Settings.Open("profiles")
        return {}
    elseif cmd == "audit" then
        if not ns.Core.Audit(function(job)
            local out = { L["Audit done: %d checks, %d problems."]:format(job.checks, #job.problems) }
            for i = 1, math.min(10, #job.problems) do out[#out + 1] = job.problems[i] end
            for _, line in ipairs(out) do A.Print(line) end
        end) then return { L["An audit is already running."] } end
        return { L["Audit started. It runs in steps and reports here."] }
    elseif cmd == "scan" then
        local finished, summary, sync = false, nil, true
        local ok = ns.Core.Sweep("command", function(_, stats)
            finished = true
            summary = ns.Core.ScanSummary(stats)
            if not sync then A.Print(summary) end
        end)
        sync = false
        if not ok then return { L["No price source is active."] } end
        if finished then return { summary } end
        return { L["Scanning prices."] }
    elseif cmd == "quickscan" or cmd == "qs" then
        if rest:lower() == "stop" then
            if ns.Core.StopQuickScan and ns.Core.StopQuickScan() then
                return { L["Quick scan stopped."] }
            end
            return { L["Quick scan stopped."] }
        end
        local finished, summary, sync = false, nil, true
        local id
        if rest ~= "" then
            id = A.ItemIDFromLink(rest) or tonumber(rest)
            if not ns.Rules.Price(id) or id > 2147483647 then
                return { L["Could not read the item. Use an item link or item ID."] }
            end
        end
        local ok, info = ns.Core.QuickScan(function(stats)
            finished = true
            summary = L["Quick scan done: %d/%d checked, %d updated, %d deals."]:format(
                stats.scanned, stats.total, stats.updated, stats.deals)
            if not sync then A.Print(summary) end
        end, nil, nil, id)
        sync = false
        if not ok then
            if id and info == "empty" then return { L["Could not read the item. Use an item link or item ID."] } end
            if info == "not at ah" then return { L["Open the auction house to run a quick scan."] } end
            if info == "empty" then return { L["No bag or priority items to scan."] } end
            if info == "no live api" then return { L["Live auction house queries are not available on this client."] } end
            return { L["A quick scan is already running."] }
        end
        if finished then return { summary } end
        return { L["Quick scanning %d items."]:format(info) }
    elseif cmd == "list" then
        local n, _, listName = ns.Core.ExportList()
        if not n then return { L["The list was not written: Auctionator is not available or there is nothing to buy."] } end
        local tpl = listName == L["SellThat: Vendor"]
            and L["The Auctionator list \"SellThat: Vendor\" now holds %d searches."]
            or (listName == L["SellThat: Watchlist"]
                and L["The Auctionator list \"SellThat: Watchlist\" now holds %d searches."]
                or L["The Auctionator list \"SellThat: Flips\" now holds %d searches."])
        return { tpl:format(n) }
    elseif cmd == "set" then
        local key, value = rest:match("^(%S+)%s*(.*)$")
        key = key and key:lower()
        if not (key and KEYS[key]) then return { L["Unknown setting. Type /st get."] } end
        local id = KEYS[key]
        local ok, why
        if ns.Theme.LOOK[id] then
            ok, why = D.Parse(id, value, ns.db.settings)
            if ok then ns.Theme.Put(id, why) end
        else
            ok, why = D.Set(ns.db, id, value)
        end
        if not ok then return { wrong(id, value, why) } end
        ns.Core.SettingChanged(id)
        return { setting(key, saved(id)) }
    elseif cmd == "get" then
        local out = {}
        local keys = {}
        for k in pairs(KEYS) do if rest == "" or rest:lower() == k then keys[#keys + 1] = k end end
        table.sort(keys)
        for _, k in ipairs(keys) do out[#out + 1] = setting(k, saved(KEYS[k])) end
        return #out > 0 and out or { L["Unknown setting. Type /st get."] }
    elseif cmd == "bought" then
        -- the whole hyperlink first (its display name may hold spaces), then the count and the total
        local item = parseItemToken(rest)
        local count, price = (item and rest:sub(#item + 1) or ""):match("^%s+(%d+)%s+(.+)$")
        local id = item and count and (A.ItemIDFromLink(item) or tonumber(item))
        local total = F.ParseMoney(price or "")
        if not (id and total) then return { L["Use: /st bought <item link or ID> <count> <total price>."] } end
        if not ns.Core.RecordPurchase(id, tonumber(count), total, "manual") then return { L["The purchase was not recorded."] } end
        return { L["Recorded %d bought items as the cost basis."]:format(tonumber(count)) }
    elseif cmd == "ignore" then
        local item = parseItemToken(rest)
        local id = item and (A.ItemIDFromLink(item) or tonumber(item))
        if not id then return { L["Use: /st ignore <item link or ID>."] } end
        ns.Core.Ignore(id)
        return { L["Ignored %s. Restore it under Settings > Ignored items."]:format(ns.Core.ItemName(id) or L["Item %d"]:format(id)) }
    elseif cmd == "unignore" then
        local item = parseItemToken(rest)
        local id = item and (A.ItemIDFromLink(item) or tonumber(item))
        if not id then return { L["Use: /st unignore <item link or ID>."] } end
        if not ns.Core.Unignore(id) then return { L["That item is not ignored."] } end
        return { L["Restored %s to Sell and Buy reports."]:format(ns.Core.ItemName(id) or L["Item %d"]:format(id)) }
    elseif cmd == "watch" then
        if rest == "" then
            local ids = ns.Core.Watchlist and ns.Core.Watchlist() or {}
            if #ids == 0 then return { L["Your watchlist is empty. Pin an item from the report or run /st watch <item>."] } end
            local out = { L["Pinned watchlist (%d items):"]:format(#ids) }
            for _, id in ipairs(ids) do
                out[#out + 1] = "  " .. (ns.Core.ItemName(id) or L["Item %d"]:format(id))
            end
            return out
        end
        local item = parseItemToken(rest)
        local id = item and (A.ItemIDFromLink(item) or tonumber(item))
        if not id then return { L["Could not read the item. Use an item link or item ID."] } end
        local pinned, why = ns.Core.ToggleWatch(id)
        if why == "watchlist full" then return { L["Watchlist is full (max %d items)."]:format(ns.Watchlist and ns.Watchlist.MAX or 20) } end
        if why then return { L["Could not read the item. Use an item link or item ID."] } end
        local name = ns.Core.ItemName(id) or L["Item %d"]:format(id)
        return { (pinned and L["Pinned %s to your watchlist."] or L["Removed %s from your watchlist."]):format(name) }
    elseif cmd == "unwatch" then
        local item = parseItemToken(rest)
        local id = item and (A.ItemIDFromLink(item) or tonumber(item))
        if not id then return { L["Could not read the item. Use an item link or item ID."] } end
        if not (ns.Core.Unwatch and ns.Core.Unwatch(id)) then return { L["That item is not on your watchlist."] } end
        return { L["Removed %s from your watchlist."]:format(ns.Core.ItemName(id) or L["Item %d"]:format(id)) }
    elseif cmd == "cancel" then
        if not ns.Core.AtAH() then return { L["Open the auction house to check active auctions."] } end
        local ev = ns.ActionRunner and ns.ActionRunner.CancelEval() or { cancel = {}, keep = {}, unknown = {} }
        if #ev.cancel == 0 then
            return { L["No auctions need canceling (%d kept)."]:format(#ev.keep) }
        end
        local top = ev.cancel[1]
        return { L["%d undercut auctions worth canceling (%d kept). Next: %s."]:format(
            #ev.cancel, #ev.keep, top.itemName or ns.Core.ItemName(top.itemID) or L["The item"]) }
    elseif cmd == "npc" then
        local showAll = rest:lower() == "all"
        local picks, skipped, groups
        if ns.Core.VendorArbRestock then
            picks, skipped, groups = ns.Core.VendorArbRestock(showAll)
        else
            picks, skipped, groups = ns.Core.VendorArb and ns.Core.VendorArb() or {}, 0, {}
        end
        if #picks == 0 then
            if skipped > 0 then
                return { L["All %d profitable NPC recipes are already in stock. Type /st npc all to list them."]:format(skipped) }
            end
            return { L["No profitable limited-stock NPC recipes found in current AH prices."] }
        end
        local Fmt = ns.Format
        local out = { skipped > 0
            and L["Limited-stock NPC restock (%d to buy, %d already held):"]:format(#picks, skipped)
            or L["Limited-stock NPC vendor arbitrage (%d found):"]:format(#picks) }
        local shown = 0
        if #groups > 0 then
            for _, g in ipairs(groups) do
                if shown >= 10 then break end
                out[#out + 1] = L["Zone: %s (total profit %s)"]:format(g.zone, Fmt.Coins(g.totalProfit, "projected"))
                for _, p in ipairs(g.items) do
                    if shown >= 10 then break end
                    shown = shown + 1
                    out[#out + 1] = L["%s — Buy %s (%s, %s) -> AH %s (profit %s)"]:format(
                        p.name, Fmt.Coins(p.npcBuy), p.npc, p.zone, Fmt.Coins(p.marketUnit), Fmt.Coins(p.profit, "projected"))
                end
            end
        else
            for i = 1, math.min(10, #picks) do
                local p = picks[i]
                out[#out + 1] = L["%s — Buy %s (%s, %s) -> AH %s (profit %s)"]:format(
                    p.name, Fmt.Coins(p.npcBuy), p.npc, p.zone, Fmt.Coins(p.marketUnit), Fmt.Coins(p.profit, "projected"))
            end
        end
        return out
    elseif cmd == "portfolio" then
        local nw = ns.Core.RealmNetWorth and ns.Core.RealmNetWorth() or nil
        if not nw or (nw.chars or 0) == 0 then return { L["No cross-character inventory recorded yet."] } end
        local Fmt = ns.Format
        local out = {
            L["Realm net worth (%d characters): %s"]:format(nw.chars, Fmt.Coins(nw.total)),
            L["Liquid %s  ·  Active AH %s  ·  Inventory %s"]:format(Fmt.Coins(nw.liquid), Fmt.Coins(nw.ahValue), Fmt.Coins(nw.invValue)),
        }
        if nw.unpricedUnits > 0 then
            out[#out + 1] = L["%d held units have no price estimate and are excluded."]:format(nw.unpricedUnits)
        end
        return out
    elseif cmd == "snipe" then
        if not ns.Core.AtAH() then return { L["Open the auction house to trade."] } end
        local res = ns.Core.SnipeLive and ns.Core.SnipeLive() or { deals = {}, bidSnipes = {} }
        local total = #res.deals + #res.bidSnipes
        if total == 0 then
            return { L["No live buyout or ending-soon bid snipes found on the current AH page."] }
        end
        local Fmt = ns.Format
        local out = { L["Live snipe results (%d buyouts, %d ending-soon bids):"]:format(#res.deals, #res.bidSnipes) }
        for i = 1, math.min(5, #res.deals) do
            local d = res.deals[i]
            local name = d.itemName or ns.Core.ItemName(d.itemID) or L["Item %d"]:format(d.itemID)
            if d.preview then
                out[#out + 1] = L["  [Preview %s] %s — buy %s each, sell %s each (profit %s each). Check stack size."]:format(
                    d.route, name, Fmt.Coins(d.buyUnit), Fmt.Coins(d.sellUnit), Fmt.Coins(d.profit, "projected"))
            else
                out[#out + 1] = L["  [Buyout %s] %s x%d — buy %s total -> %s each (profit %s)"]:format(
                    d.route, name, d.qty, Fmt.Coins(d.totalCost), Fmt.Coins(d.sellUnit), Fmt.Coins(d.profit, "projected"))
            end
        end
        for i = 1, math.min(5, #res.bidSnipes) do
            local b = res.bidSnipes[i]
            out[#out + 1] = L["  [Bid %s] %s x%d — bid %s total -> %s each (profit %s)"]:format(
                b.route or "market", b.itemName or ns.Core.ItemName(b.itemID) or L["Item %d"]:format(b.itemID),
                b.qty, Fmt.Coins(b.totalBid), Fmt.Coins(b.sellUnit), Fmt.Coins(b.profit, "projected"))
        end
        return out
    elseif cmd == "learnvendor" then
        if not (ns.Core and ns.Core.LearnVendorPrices) then return { L["No price source is active."] } end
        local ok, total = ns.Core.LearnVendorPrices(function(learned, checked)
            A.Print(L["Learned %d vendor sell prices from %d AH items."]:format(learned or 0, checked or 0))
        end)
        if not ok then return { L["Vendor price scan is already running."] } end
        if total == 0 then return { L["All scanned AH items already have known vendor prices."] } end
        return { L["Learning vendor prices for %d AH items (cheapest first)..."]:format(total) }
    elseif cmd == "macro" then
        local ok, state = A.EnsureMacro("SellThat", "INV_Misc_Coin_02", "/click SellThatActionBtn")
        if ok then
            return {
                L["SellThat macro ready on your cursor (/click SellThatActionBtn). Drop it on an action bar or bind it."],
                L["Bind it to a key or manual scroll wheel. Each physical input runs one queued action (ToS-safe; never use external repeaters)."],
            }
        elseif state == "combat" then
            return { L["Leave combat first, then run /st macro to create the SellThat macro."] }
        elseif state == "full" then
            return {
                L["Your macro slots are full. Free one slot or make a macro with: /click SellThatActionBtn"],
                L["Bind it to a key or manual scroll wheel. Each physical input runs one queued action (ToS-safe; never use external repeaters)."],
            }
        end
        return {
            L["Create a WoW macro with: /click SellThatActionBtn"],
            L["Bind it to a key or manual scroll wheel. Each physical input runs one queued action (ToS-safe; never use external repeaters)."],
        }
    elseif cmd == "status" and rest == "" then
        return { ns.LogWindow.Status() }
    elseif cmd == "debug" and (rest == "" or rest:lower() == "on" or rest:lower() == "off") then
        if rest ~= "" then ns.Log.SetRecording(rest:lower() == "on") end
        return { ns.Log.Recording() and L["Debug recording is on. Type /st log to see the report."] or L["Debug recording is off."] }
    elseif cmd == "log" and (rest == "" or rest:lower() == "clear") then
        local ok, shown = pcall(ns.LogWindow.Command, rest ~= "")
        if ok and shown then return {} end
        return { L["Log unavailable. Close and reopen /st log."] }
    elseif cmd == "help" then
        return help()
    end
    return { L["Unknown command. Type /st help."] }
end

function Slash.Handle(text)
    for _, line in ipairs(Slash.Run(text)) do A.Print(line, true) end
end

A.Slash("SELLTHAT", Slash.NAMES, Slash.Handle)
