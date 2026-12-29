-- The common commands, the debug report and its clear question follow the LTT commands standard.
-- ct.test
local ct = ...
local H = require("helpers")

local function said(ctx, from)
    local out = {}
    for i = from + 1, #ctx.said() do out[#out + 1] = (ctx.said()[i]:gsub("^|c%x+%[SellThat%]|r%s*", "")) end
    return out
end

local function run(ctx, command)
    local from = #ctx.said()
    ctx.slash("/st " .. command)
    return said(ctx, from)
end

ct.test("commands: /st help prints the rows of the CLI tab", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns = ctx.ns
    local lib = ns.Libraries.Get("LibThatThat-1.0")
    local create, shown = lib.NewCommandList
    lib.NewCommandList = function(parent, rows) shown = rows; return create(parent, rows) end
    ns.Settings.Open("about")
    ns.Settings.shared.tabs.buttons[2]:Click()
    lib.NewCommandList = create
    ctx.ok(shown and #shown == 14, "the list has 14 rows")
    local help = ns.Slash.Run("help")
    ctx.eq(#help, #shown)
    for i, row in ipairs(shown) do ctx.eq(help[i], row[1] .. "  " .. row[2]) end
end)

ct.test("commands: a wrong setting, value or page says what fits", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local cases = {
        { "get nothing", "Unknown setting. Type /st get." },
        { "set nothing 1", "Unknown setting. Type /st get." },
        { "set", "Unknown setting. Type /st get." },
        { "set tooltip maybe", "Wrong value. Use on, off." },
        { "set house guild", "Wrong value. Use auto, faction, neutral, unknown." },
        { "set minprofit much", "Wrong value. Use 5g, 50s." },
        { "set budgetcopper much", "Wrong value. Use 5g, 50s, off." },
        { "set budgetpercent 150", "Wrong value. Use 0% - 100%." },
        { "set bgalpha 101", "Wrong value. Use 0 - 100." },
        { "set minpoints 30", "Wrong value. Price days needed cannot exceed the lookback window." },
        { "nothing", "Unknown command. Type /st help." },
    }
    for _, case in ipairs(cases) do ctx.same(run(ctx, case[1]), { case[2] }, case[1]) end
end)

ct.test("commands: page ids and older page names open their page", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local S = ctx.ns.Settings
    for _, page in ipairs(S.PAGES) do
        ctx.same(run(ctx, "settings " .. page.id), {}, page.id)
        ctx.eq(S.page, page.id)
    end
    for name, id in pairs(S.ALIAS) do
        ctx.same(run(ctx, "settings " .. name), {}, name)
        ctx.eq(S.page, id, name)
    end
end)

ct.test("commands: debug off stops the recording and debug on starts it", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns = ctx.ns
    ctx.same(run(ctx, "debug off"), { "Debug recording is off." })
    local count = #ns.db.log
    ns.Log.Record("core", "login")
    ctx.eq(#ns.db.log, count, "off records nothing")
    ctx.same(run(ctx, "debug"), { "Debug recording is off." })
    ctx.same(run(ctx, "debug on"), { "Debug recording is on. Type /st log to see the report." })
    ns.Log.Record("core", "login")
    ctx.eq(#ns.db.log, count + 1, "on records")
end)

ct.test("commands: log clear asks also when empty, Cancel keeps all, and clearing keeps the other data", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns = ctx.ns
    local db = ns.db
    db.log = {}
    ctx.same(run(ctx, "log clear"), {}, "an empty recording")
    ctx.ok(ns.LogWindow.confirmation.frame:IsVisible(), "asks when empty")
    ns.LogWindow.confirmation.Close()
    ns.Log.Record("core", "login")
    local settings, ledger, money = db.settings, db.ledger, db.money
    ctx.same(run(ctx, "log clear"), {})
    local ask = ns.LogWindow.confirmation
    for _, text in ipairs({ "Clear the recording?", "Clear recording", "Cancel" }) do ctx.ok(H.shows(ask.frame, text), text) end
    local from = #ctx.said()
    ask.cancel:Click()
    ctx.eq(#db.log, 1, "Cancel keeps the recording")
    ctx.same(said(ctx, from), {}, "Cancel says nothing")
    ctx.slash("/st log clear")
    from = #ctx.said()
    ask.confirm:Click()
    ctx.eq(#db.log, 0, "cleared")
    ctx.same(said(ctx, from), { "Recording cleared." })
    ctx.ok(db.settings == settings and db.ledger == ledger and db.money == money, "the other data stays")
end)

ct.test("commands: the report has the standard title and line from the log window and the Debug page", function(ctx)
    local lib = ctx.ns.Libraries.Get("LibThatThat-1.0")
    local create, shown = lib.NewCopyWindow, {}
    lib.NewCopyWindow = function(...)
        local copy = create(...)
        local show = copy.Show
        copy.Show = function(kind, title, text, hint) shown[#shown + 1] = { title, text, hint }; return show(kind, title, text, hint) end
        return copy
    end
    ctx.fire("PLAYER_LOGIN")
    local ns = ctx.ns
    ctx.slash("/st log")
    H.press(ns.LogWindow.frame, "Support summary")
    ns.LogWindow.copy.Close()
    ns.Settings.Open("advanced")
    ns.Settings.shared.tabs.buttons[3]:Click()
    H.press(ns.Settings.frame, "Show debug report")
    ctx.eq(#shown, 2)
    for _, s in ipairs(shown) do
        ctx.eq(s[1], "SellThat debug report")
        ctx.ok(s[2]:find("SellThat ", 1, true), "not empty")
        ctx.eq(s[3], "Press Ctrl+A to select everything, then Ctrl+C to copy.")
    end
    ctx.eq(shown[1][2], shown[2][2], "the same report")
end)
