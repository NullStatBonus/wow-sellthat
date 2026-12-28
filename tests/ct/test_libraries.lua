local ct = ...
-- Another addon can bring a newer LibThatThat, which then serves every addon.
local function live(ns) return select(2, ns.Adapter.Resolve("LibStub")("LibThatThat-1.0")) end
local H = require("helpers")
local function click(b) b:Click() end

local function inventory(ns)
    local lib = ns.Libraries.Get("LibThatThat-1.0")
    local create,about=lib.NewAbout
    lib.NewAbout=function(...)
        about=create(...)
        return about
    end
    return function() return about end
end

ct.test("library copy follows the current provider and expires on a profile change", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns = ctx.ns
    local log,stub = ns.LogWindow,ns.Adapter.Resolve("LibStub")
    local major = "LibThatThat-1.0"
    local lib = ns.Libraries.Get(major)
    local create = lib.NewCopyWindow
    log.Open()
    log.Copy()
    local prior = log.copy
    ctx.ok(prior)
    local upgraded = stub:NewLibrary(major,live(ns)+1)
    local created = 0
    upgraded.NewCopyWindow = function(...)
        created=created+1
        return create(...)
    end
    log.Copy("visible")
    ctx.eq(created,1,"LibStub updates the same table")
    ctx.ok(log.copy ~= prior)
    local edit = GetCurrentKeyBoardFocus()
    ns.Core.SwitchProfile("Other")
    ctx.eq(edit:GetText(),"")
    ctx.ok(not edit:HasFocus())
    upgraded.NewCopyWindow=nil
    ctx.eq(log.Copy(),false)
    ctx.ok(not log.copy and not log.snapshot)
    upgraded.NewCopyWindow=create
    ctx.ok(log.Copy(false))
    ctx.eq(GetCurrentKeyBoardFocus():GetText(),ns.Libraries.Report())
    ctx.eq(#ctx.sent(),0)
end)

ct.test("library compact Profiles releases the Steel button when leaving the pane",function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local S,gui=ctx.ns.Settings,ctx.ns.Libraries.Get("AceGUI-3.0")
    S.Open("home")
    S.frame:SetSize(340,300)
    S.shared.Select("profiles")
    ctx.eq(S.shared.picker.buttons[1].buttonStyle,"steel")
    local face=S.shared.profiles.reset.buttons[1]
    ctx.ok(face and face.buttonStyle=="steel" and face:IsVisible())
    S.shared.Select("home")
    ctx.ok(not face:IsVisible() and not S.shared.profiles)
    S.Close()
    ctx.eq(gui,nil,"no GUI registration")
end)

ct.test("library inventory and live log snapshot", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns = ctx.ns
    local S, LW, B = ns.Settings, ns.LogWindow, ns.Libraries
    local rows = B.Rows()
    ctx.eq(#rows, 1, "packaged modules")
    ctx.eq(rows[1].status, live(ns) == 21 and "matching" or "newer", rows[1].major)
    local about=inventory(ns)
    S.Open("about")
    ctx.ok(not about().toggle and about().cells[1][1]:IsVisible(), "inventory is always visible")
    ctx.click(S.shared.tabs.buttons[2])
    ctx.ok(not about().cells[1][1]:IsVisible(), "CLI replaces the summary")
    ctx.click(S.shared.tabs.buttons[1])
    ctx.ok(about().cells[1][1]:IsVisible(), "summary returns")
    S.Close()
    local stub = ns.Adapter.Resolve("LibStub")
    stub:NewLibrary("LibThatThat-1.0", 99)
    S.Open("about")
    ctx.eq(about().cells[1][3]:GetText(),"99","About is fresh")
    ctx.eq(about().cells[1][4]:GetText(),ns.L["Newer"])
    ctx.eq(B.Rows()[1].status, "newer", "later registration")
    ctx.ok(B.Report():find("active=99 status=newer", 1, true), "fresh export")
    S.Close()
    for i = 1, 60 do ns.Log.Record("fixture", i) end
    ns.Log.Record("fixture", "before")
    LW.Open()
    LW.shared.scroll:SetVerticalScroll(32)
    click(LW.shared.buttons[4])
    local edit,preview=GetCurrentKeyBoardFocus(),LW.copy
    ctx.ok(edit and preview.IsOpen() and not LW.snapshot,"native shared copy")
    local text = edit:GetText()
    ctx.ok(text:find("Recording", 1, true) and not text:find("before",1,true), "summary excludes history")
    ns.Log.Record("sweep", "items=31 fresh=29")
    ctx.advance(0.1)
    ctx.ok(LW.history.edit:GetText():find("items=31 fresh=29", 1, true), "live update")
    ctx.eq(LW.shared.scroll:GetVerticalScroll(), 32, "refresh preserves position")
    edit:SetText("accidental edit")
    edit:GetScript("OnTextChanged")(edit, true)
    ctx.eq(edit:GetText(), text, "restore selection")
    preview.Close()
    click(LW.shared.buttons[3])
    ctx.ok(#ns.db.log>0, "confirmation needed")
    LW.confirmation.confirm:Click()
    ctx.eq(#ns.db.log, 0, "clear")
    ctx.ok(not preview.IsOpen() and not edit:HasFocus())
    ctx.eq(edit:GetText(),"")
    ctx.eq(ctx.entry("failures"), "none", "UI callbacks")
end)

ct.test("library surface settings and report position", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns = ctx.ns
    local s, S, W = ns.db.settings, ns.Settings, ns.Window
    ctx.eq(s.bgAlpha, 100, "fresh opacity")
    W.Show(true)
    H.reportTab(S)
    s.windowX, s.windowY = 42, 16
    H.press(S.controls.report.frame,"Reset position")
    ctx.eq(s.windowX, nil, "center")
    S.Undo()
    ctx.eq(s.windowX, 42, "restore")
    S.SetValue("windowLocked", true)
    ctx.drag(W.frame,11,-22)
    ctx.eq(s.windowX, 42, "locked")
    S.SetValue("windowLocked", false)
    local center = W.frame.GetCenter
    local w, h = 1280, 720
    ns.Adapter.ScreenSize = function() return w, h end
    W.frame.GetCenter = function() return w / 2 + 11, h / 2 - 22 end
    ctx.drag(W.frame,11,-22)
    ctx.eq(s.windowX, 11, "unlocked drag")
    ctx.eq(s.windowY, -22, "relative to center")
    W.frame.GetCenter = center
    S.SetValue("bgAlpha", 0)
    ctx.ok(not W.shared.surface.fill:IsShown(), "no fill")
    ctx.ok(S.shared.surface.fill:IsShown(), "Settings remains visible")
    ctx.eq(S.shared.surface.fill:GetAlpha(), 1, "Settings stays opaque")
    H.press(S.controls.report.frame,"Show sample")
    ctx.ok(ns.Preview.frame:IsShown(), "sample rows visible")
    ctx.eq(ctx.entry("failures"), "none", "callbacks")
end)

ct.test("library missing helper leaves data intact and no alternate presentation", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns=ctx.ns
    local stub=ns.Adapter.Resolve("LibStub")
    local db=ns.db.settings
    stub.libs["LibThatThat-1.0"],stub.minors["LibThatThat-1.0"]=nil,nil
    ctx.eq(ns.Settings.Open("about"),false)
    ctx.eq(ns.Settings.frame,nil)
    ctx.eq(ns.Libraries.Rows()[1].status,"missing")
    ctx.eq(ns.LogWindow.Copy(false),false)
    ctx.eq(ns.LogWindow.snapshot,nil)
    ctx.eq(ns.db.settings,db)
end)

ct.test("library profile opacity survives reload and compact labels wrap", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    for key, value in pairs({ bgAlpha = 90, textAlpha = 67, iconAlpha = 48 }) do ctx.ns.Settings.SetValue(key, value) end
    ctx.reload()
    ctx.fire("PLAYER_LOGIN")
    local ns = ctx.ns
    local S = ns.Settings
    ctx.eq(ns.Theme.Get("bgAlpha"), 90, "saved surface")
    ctx.eq(ns.Theme.Get("textAlpha"), 67, "saved text")
    ctx.eq(ns.Theme.Get("iconAlpha"), 48, "saved icons")
    ns.L["Libraries"] = "Versionen der eingebetteten Bibliotheken und Komponenten"
    local about=inventory(ns)
    S.Open("about")
    for _, scale in ipairs({ 0.75, 1, 1.25 }) do
        S.frame:SetScale(scale)
        S.frame:SetSize(460, 380)
        S.Redraw()
        for _,cell in ipairs(about().cells[1]) do
            ctx.ok(cell:IsVisible() and cell:GetWidth() <= S.controls.about.frame:GetWidth(),"compact cells fit")
        end
    end
    local layout = ns.Plot.Layout({{day=1,value=400}, {day=2,value=800}}, 120, 52, false, {trend=1000, zoneCopper=300})
    ctx.eq(layout.observedHigh, 800, "exclude target")
    ctx.eq(layout.observedLow, 400, "exclude zone")
end)

ct.test("library merchant pin in About and diagnostics before and after registration", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns, major = ctx.ns, "LibThatThat-1.0"
    local S, B = ns.Settings, ns.Libraries
    local stub = ns.Adapter.Resolve("LibStub")
    local get=inventory(ns)
    local function check(active, status)
        S.Open("about")
        local about = get()
        local cells=about.cells[1]
        ctx.eq(cells[1]:GetText(),major)
        ctx.eq(cells[2]:GetText(),"21")
        ctx.eq(cells[3]:GetText(),tostring(active))
        ctx.ok(not about.copyControl)
        ns.LogWindow.Copy(false)
        local export = GetCurrentKeyBoardFocus():GetText()
        ctx.ok(export:find("embedded=21 active="..active.." status="..status,1,true))
        ctx.ok(export:find("embeddedRevision=2868f3500c24a45bf3325809611cee1a9c581f17",1,true))
        ctx.ok(export:find("embeddedSHA256=dfe099cb028ce00de70d0a030cbb705d3908d2154b1603730e9826d5950b33a7 activeSource=unknown",1,true))
        S.Close()
    end
    local now = live(ns)
    check(now,now == 21 and "matching" or "newer")
    stub:NewLibrary(major,now + 1)
    check(now + 1,"newer")
    ctx.eq(stub:NewLibrary(major,21),nil)
    check(now + 1,"newer")
end)

ct.test("library Log tab focus skips blocked actions and yields to the active layer", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns, log = ctx.ns, ctx.ns.LogWindow
    ns.db.log = {"[core] login", "[profile] switched=Private"}
    ns.Settings.SetValue("bgAlpha", 0)
    log.Open()
    local window = log.shared
    local buttons = window.buttons
    local function key(name) log.frame:GetScript("OnKeyDown")(log.frame, name) end
    local function tab()
        local box = log.search.inputs.value
        box:SetFocus()
        box:GetScript("OnTabPressed")(box)
    end
    local function focused(i)
        local ring = buttons[i].focusRing
        return ring and ring[1]:IsShown() and ring[1]:GetAlpha() > 0 or false
    end
    ctx.ok(not focused(1), "no focus on open")
    ctx.type(log.search.inputs.value,"missing")
    ctx.eq(window.status:GetText(),ns.L["No matching events."])
    ctx.ok(not buttons[2]:IsEnabled() and not buttons[5]:IsEnabled())
    tab()
    ctx.ok(focused(1), "Tab leaves search for Refresh")
    key("RIGHT")
    ctx.ok(focused(3), "skip Select all")
    key("SPACE")
    ctx.ok(log.confirmation.frame:IsVisible() and not focused(3))
    key("ENTER")
    ctx.eq(#ns.db.log,2,"Enter cannot reach a covered command")
    ctx.click(log.confirmation.cancel)
    ctx.eq(log.query,"missing")
    log.query="login"
    log.Refresh()
    tab()
    key("LEFT")
    ctx.ok(focused(5), "wrap to Visible events after enabling")
    local copy, copies = log.Copy, 0
    log.Copy=function(...) copies=copies+1;return copy(...) end
    key("ENTER")
    local edit = GetCurrentKeyBoardFocus()
    ctx.eq(edit:GetText(),"[core] login")
    key("ENTER")
    ctx.eq(copies,1,"one dispatch")
    edit:GetScript("OnEscapePressed")(edit)
    ctx.eq(log.query,"login")
    tab()
    key("ESCAPE")
    ctx.ok(not focused(1) and log.frame:IsShown(),"first Escape clears focus")
    tab()
    ctx.combat(true)
    ctx.fire("PLAYER_REGEN_DISABLED")
    ctx.ok(not focused(1),"combat clears action focus")
    key("LEFT")
    key("ENTER")
    ctx.eq(copies,1)
    ctx.combat(false)
    ctx.fire("PLAYER_REGEN_ENABLED")
    ns.db.log={}
    log.Refresh()
    ctx.ok(buttons[3]:IsEnabled(),"Clear asks also when the log is empty")
    ctx.ok(not buttons[2]:IsEnabled() and not buttons[5]:IsEnabled())
    ctx.eq(window.status:GetText(),ns.L["The log is empty."])
    ctx.eq(#ctx.sent(),0)
end)

ct.test("library Log survives incomplete providers and keyboard focus stays with the front window", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns,log = ctx.ns,ctx.ns.LogWindow
    local major = "LibThatThat-1.0"
    local lib = ns.Libraries.Get(major)
    local control = lib.NewControl
    ns.db.log = {"[core] login","[profile] switched=Private"}
    lib.NewControl = nil
    log.Open()
    ctx.ok(log.unavailable and not log.search)
    local old=log.frame
    local upgraded=ns.Adapter.Resolve("LibStub"):NewLibrary(major,live(ns)+1)
    upgraded.NewControl=control
    log.shared.buttons[1]:Click()
    ctx.ok(log.frame==old and not log.unavailable)
    ctx.type(log.search.inputs.value,"login")
    ctx.eq(log.history.edit:GetText(),"[core] login")
    ctx.eq(log.search.inputs.value:GetText(),"login")
    ctx.modifier("shift",true)
    log.history.edit:SetFocus()
    log.history.edit:GetScript("OnTabPressed")(log.history.edit)
    ctx.modifier("shift",false)
    ctx.ok(log.shared.buttons[5].focusRing[1]:IsShown(),"Shift-Tab from history")
    local other = lib.NewWindow({title="Other",render=function() return 50 end})
    other.Open()
    local key = log.frame:GetScript("OnKeyDown")
    key(log.frame,"ENTER")
    ctx.ok(not log.copy,"covered action did not run")
    other.Close()
    key(log.frame,"ESCAPE")
    ctx.ok(not log.frame:IsShown())
    upgraded.NewConfirmation=nil
    log.Open()
    ctx.ok(not log.shared.buttons[3]:IsEnabled())
    ctx.eq(log.shared.status:GetText(),ns.L["Clear needs confirmation. Update SellThat and reload."])
    ns.db.log={}
    log.Refresh()
    ctx.ok(not log.shared.buttons[2]:IsEnabled() and not log.shared.buttons[5]:IsEnabled())
    upgraded.NewWindow=nil
    ctx.eq(log.Open(),false)
    ctx.ok(not log.shared and not old:IsVisible())
    ctx.eq(log.query,"login")
    ctx.eq(#ctx.sent(),0)
end)

ct.test("library selectable history keeps a selection on refresh and never exposes raw records",function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns,log=ctx.ns,ctx.ns.LogWindow
    local private="09:32:45 [SellThat] [INFO] [profile] switched=Secret"
    local safe="[sweep] items=75 fresh=63"
    ns.db.log={safe,private,"[core] login\nSecret","[Secret] message","[audit] checks=5 problems=0 Secret"}
    ns.Settings.SetValue("textAlpha", 55)
    log.Open()
    local history=log.history
    local edit=history.edit
    ctx.ok(not history.scroll and not log.edit,"only the window scrolls")
    local _,_,_,ink=edit:GetTextColor()
    ctx.ok(math.abs(edit:GetAlpha()*ink-.55)<1/255,"history honors the text opacity once, within one byte")
    local displayed=edit:GetText()
    ctx.ok(displayed:find("[profile]",1,true) and not displayed:find("Secret",1,true))
    edit:SetFocus()
    edit:HighlightText(0,7)
    log.Refresh()
    ctx.eq(log.history,history)
    -- CheckThat Insert applies the selected byte range before OnTextChanged.
    edit:Insert("x")
    ctx.eq(edit:GetText(),"x"..displayed:sub(8),"same text preserves selection")
    edit:GetScript("OnTextChanged")(edit,true)
    ctx.eq(edit:GetText(),displayed,"attempted edit restored")
    ctx.click(log.shared.buttons[2])
    ctx.ok(edit:HasFocus())
    edit:Insert("x")
    ctx.eq(edit:GetText(),"x","Select all delegates to history")
    edit:GetScript("OnTextChanged")(edit,true)
    ctx.click(log.shared.buttons[5])
    local frozen=GetCurrentKeyBoardFocus()
    ctx.eq(frozen:GetText(),safe)
    ns.Log.Record("core","login")
    ctx.advance(.1)
    ctx.eq(frozen:GetText(),safe)
    frozen:GetScript("OnEscapePressed")(frozen)
    ctx.type(log.search.inputs.value,"Secret")
    ctx.eq(edit:GetText(),ns.L["No matching events."])
    ctx.ok(not log.shared.buttons[5]:IsEnabled() and not log.shared.buttons[2]:IsEnabled())
    ctx.eq(ns.db.log[2],private)
    ctx.eq(#ctx.sent(),0)
end)

ct.test("library history retries partial providers only on request",function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns,log=ctx.ns,ctx.ns.LogWindow
    local major="LibThatThat-1.0"
    local lib,stub=ns.Libraries.Get(major),ns.Adapter.Resolve("LibStub")
    local create=lib.NewMultiline
    ns.db.log={"[profile] switched=Secret","[core] login"}
    stub.minors[major]=14
    ctx.eq(log.Open(),false)
    stub.minors[major]=17
    local calls=0
    local incomplete
    lib.NewMultiline=function(parent)
        calls=calls+1
        incomplete=CreateFrame("Frame",nil,parent)
        return {frame=incomplete,Refresh=function() return 0 end}
    end
    ctx.ok(log.Open())
    ctx.ok(log.unavailable and not incomplete:IsShown() and not log.edit)
    ctx.ok(not log.shared.status:GetText():find("Secret",1,true))
    log.Refresh()
    ctx.eq(calls,1)
    lib.NewMultiline=create
    log.shared.buttons[1]:Click()
    ctx.ok(log.history and not log.edit and not log.unavailable)
    ctx.ok(not log.history.edit:GetText():find("Secret",1,true))
    ctx.eq(#ctx.sent(),0)
end)
