local ct = ...

ct.test("LTT runtime keeps one continuous account history", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns = ctx.ns
    local log = ns.Log
    local saved = ns.db.log
    local old = "[core] old login"
    saved[1] = old
    local db = ns.db
    ns.db = nil
    log.Record("early", "before storage")
    ns.db = db
    local before = #saved
    log.Attach()
    log.Attach()
    ctx.eq(#saved, before + 1, "early transfer exactly once")
    ctx.ok(saved[#saved]:match("^%d%d:%d%d:%d%d %[SellThat%] %[INFO%] %[early%] before storage$"))
    ctx.eq(saved[1], old, "retain legacy lines")
    log.Failure("fixture", "first error")
    ctx.eq(log.failures.fixture, "first error")
    ctx.ok(saved[#saved]:find("[ERROR] [fixture] first error", 1, true))
    local snapshot = log.Lines(1)
    for i = 1, 210 do log.Record("burst", i) end
    ctx.eq(#saved, 200)
    ctx.ok(saved[1]:match("%[burst%] 11$"))
    ctx.ok(saved[200]:match("%[burst%] 210$"))
    ctx.eq(#snapshot, 1)
    ctx.ok(snapshot[1]:find("first error", 1, true))
    ctx.reload()
    ctx.fire("PLAYER_LOGIN")
    ctx.ok(table.concat(ctx.ns.db.log,"\n"):find("[burst] 210",1,true))
    ctx.ok(#ctx.ns.db.log <= 200)
end)

ct.test("LTT runtime changes providers and follows replaced log storage", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns = ctx.ns
    local lib = ns.Libraries.Get("LibThatThat-1.0")
    local ctor = lib.NewLogger
    ns.db.log = {}
    lib.NewLogger = nil
    ns.Log.Record("fixture", "fallback")
    lib.NewLogger = ctor
    ns.Log.Record("fixture", "restored")
    ctx.eq(#ns.db.log, 2)
    ctx.eq(ns.db.log[1], "[fixture] fallback")
    ctx.ok(ns.db.log[2]:find("[INFO] [fixture] restored", 1, true))
    ctx.eq(#ctx.sent(),0)
end)

ct.test("LTT chat and coin icons preserve units and trust boundaries", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns, A = ctx.ns, ctx.ns.Adapter
    local g = "|TInterface\\MoneyFrame\\UI-GoldIcon:12:12|t"
    local s = "|TInterface\\MoneyFrame\\UI-SilverIcon:12:12|t"
    local c = "|TInterface\\MoneyFrame\\UI-CopperIcon:12:12|t"
    local title = "|cff8ee6c2[SellThat]|r "
    local count = #ctx.said()
    A.Print("one | two")
    A.Print("invalid\ncontent")
    ctx.eq(#ctx.said(),count+1)
    ctx.eq(ctx.said()[count+1],title.."one || two")
    ctx.eq(ns.Format.Coins(-18025),"-1"..g.." 80"..s.." 25"..c)
    ctx.eq(ns.Format.Coins(0),"0"..c)
    ctx.eq(ns.Format.Coins(nil),"unknown")
    ctx.eq(ns.Format.Coins(18025,"projected"),"1"..g.." 80"..s)
    ctx.eq(ns.Format.Money(18025),"1g 80s 25c","plain text stays editable")
    local link = "|cff9d9d9d|Hitem:4306:0|h[Silk Cloth]|h|r"
    C_CurrencyInfo = C_CurrencyInfo or {}
    C_CurrencyInfo.GetCoinTextureString = function() return "25"..c end
    local row = {name="Cloth | test",itemID=4306,count=2,link=link}
    A.VendorReceipt(row,25)
    ctx.eq(ctx.said()[count+2],title..link.." ×2: 25"..c)
    row.link=link.."|Tbad|t"
    A.VendorReceipt(row,25)
    ctx.eq(ctx.said()[count+3],title.."[Cloth || test] ×2: 25"..c)
    local lib=ns.Libraries.Get("LibThatThat-1.0")
    lib.FormatChatLine=nil
    A.Print("fallback |")
    ctx.eq(ctx.said()[count+4],"[SellThat] fallback ||")
    A.Print(ns.Format.Coins(18025).." |Tbad|t",true)
    ctx.eq(ctx.said()[count+5],"[SellThat] 1"..g.." 80"..s.." 25"..c.." ||Tbad||t")
    ctx.eq(#ctx.sent(),0)
end)

local function chooseProfile(control, name)
    control.buttons[1]:Click()
    for _, b in ipairs(control.menu.buttons) do
        if b:IsShown() and b.title:GetText():find(name,1,true) then b:Click(); return end
    end
    error("Profile not offered: "..name)
end

local function enter(box, text)
    box:SetText(text)
    box:GetScript("OnTextChanged")(box,true)
    box:GetScript("OnEnterPressed")(box)
end

local function watchProfiles(ctx)
    local ns = ctx.ns
    local S, C = ns.Settings, ns.Core
    local log = {ace=0, changed=0, writes=0, prompts=0}
    ctx.eq(ns.Libraries.Get("AceConfigDialog-3.0"),nil)
    local changed = S.ProfileChanged
    S.ProfileChanged = function(...)
        log.changed = log.changed+1
        return changed(...)
    end
    for _, name in ipairs({"SwitchProfile","SetCharacterProfile","CopyProfile","DeleteProfile","ResetProfile","SaveAsProfile"}) do
        local run = C[name]
        C[name] = function(...)
            log.writes = log.writes+1
            return run(...)
        end
    end
    return log
end

ct.test("LTT Profiles one operation per approval and native Save As across reload", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns = ctx.ns
    local S,C = ns.Settings,ns.Core
    local counts = watchProfiles(ctx)
    local ledger, prices = ns.db.ledger, ns.db.prices
    prices[4306] = "20796:500"
    S.Open("home")
    local shell = S.shared
    ctx.ok(S.controls.deck and S.controls.deck.frame:IsVisible(), "shared presets")
    local old = C.Settings().minProfit
    S.controls.deck.buttons[3]:Click()
    ctx.ok(S.CanUndo())
    shell.Select("advanced")
    local save = S.controls.profileSaveAs.inputs.value
    for _,name in ipairs({" default ",string.rep("x",51),"bad|field",C.profileChar}) do
        enter(save,name)
        ctx.ok(S.controls.profileSaveAs.error:GetText()~="")
        ctx.eq(counts.writes,0)
        ctx.ok(S.CanUndo())
    end
    enter(save," Example ")
    ctx.eq(C.ActiveProfile(),"Example")
    ctx.eq(C.Settings().minProfit,10000)
    ctx.eq(S.CanUndo(),false)
    ctx.eq(save:GetText(),"")
    shell.Select("profiles")
    ctx.eq(S.page,"profiles")
    ctx.ok(not shell.pane and not S.body)
    local p = shell.profiles
    ctx.eq(#p.rows,6)
    local q = p.question
    q.frame:HookScript("OnShow",function() counts.prompts=counts.prompts+1 end)
    local function accept()
        ctx.ok(q.frame:IsVisible())
        ctx.eq(counts.prompts, counts.writes, "one prompt per action after Save As and New")
        local prior=counts.writes
        q.confirm:Click()
        q.confirm:Click()
        ctx.eq(counts.writes,prior+1,"one accepted operation")
        ctx.ok(not q.frame:IsShown())
    end
    enter(p.input,"Another")
    ctx.eq(C.Settings().minProfit,old)
    ctx.eq(C.ActiveProfile(),"Another")
    ctx.eq(counts.prompts,0)
    p.reset.buttons[1]:Click()
    q.cancel:Click()
    ctx.eq(counts.writes,2)
    chooseProfile(p.copy,"Example")
    accept()
    ctx.eq(C.Settings().minProfit,10000)
    p.reset.buttons[1]:Click()
    accept()
    ctx.eq(C.Settings().minProfit,old)
    p.switch.buttons[1]:Click()
    accept()
    ctx.ok(C.CharacterProfileOn())
    p.switch.buttons[1]:Click()
    accept()
    ctx.eq(C.ActiveProfile(),"Default")
    chooseProfile(p.existing,"Example")
    accept()
    ctx.eq(C.Settings().minProfit,10000)
    chooseProfile(p.delete,"Another")
    accept()
    ctx.eq(ns.db.profiles.Another,nil)
    ctx.eq(counts.writes,8)
    ctx.eq(counts.changed,7,"deleting an unused profile keeps the active settings")
    ctx.eq(counts.ace,0)
    ctx.eq(ns.db.ledger,ledger)
    ctx.eq(ns.db.prices,prices)
    ctx.ok(not table.concat(ns.db.log,"\n"):find("Example",1,true))
    S.Close()
    ctx.reload()
    ctx.fire("PLAYER_LOGIN")
    ctx.eq(ctx.ns.Core.ActiveProfile(),"Example")
    ctx.eq(ctx.ns.Core.Settings().minProfit,10000)
    ctx.eq(ctx.ns.db.prices[4306],"20796:500")
end)

ct.test("LTT Profiles routes and stale decisions do not open Ace or write", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns = ctx.ns
    local S,C = ns.Settings,ns.Core
    local counts = watchProfiles(ctx)
    local base, keys = ns.db.settings, ns.db.profileKeys
    ns.db.profiles.Raid=ns.Defaults.CopySettings(base)
    local other="Alt-Example"
    ns.db.profiles[other]=ns.Defaults.CopySettings(base)
    keys[other]="Default"
    ctx.slash("/st settings")
    local shell=S.shared
    for _,cmd in ipairs({"/st profiles","/st profile","/st settings profiles","/st settings advanced profiles"}) do
        ctx.slash(cmd)
        ctx.ok(S.IsShown() and S.page=="profiles" and S.shared==shell and not shell.pane,cmd)
        ctx.eq(#shell.profiles.rows,6)
    end
    local p=shell.profiles
    local q=p.question
    ctx.eq(#p.rows[6].options.choices,1)
    ctx.eq(p.rows[6].options.choices[1].id,"Raid","another character's inactive personal settings are protected")
    chooseProfile(p.delete,"Raid")
    keys[other]="Raid"
    q.confirm:Click()
    ctx.eq(keys[other],"Raid")
    ctx.ok(ns.db.profiles.Raid)
    q.cancel:Click()
    chooseProfile(p.copy,"Raid")
    ns.db.profiles.Raid=nil
    q.confirm:Click()
    q.cancel:Click()
    p.reset.buttons[1]:Click()
    ns.db.settings=ns.Defaults.CopySettings(base)
    q.confirm:Click()
    shell.Refresh()
    ctx.ok(not q.frame:IsShown(),"owner replaced")
    p.reset.buttons[1]:Click()
    local char = C.profileChar
    keys[char]=other
    q.confirm:Click()
    shell.Refresh()
    ctx.ok(not q.frame:IsShown(),"binding changed")
    keys[char]="Default"
    shell.Refresh()
    p.reset.buttons[1]:Click()
    C.profileChar=nil
    q.confirm:Click()
    shell.Refresh()
    ctx.ok(not q.frame:IsShown() and not p.input:IsVisible(),"locked")
    C.profileChar=char
    shell.Refresh()
    p.switch.buttons[1]:Click()
    ctx.key(q.frame,"ESCAPE")
    ctx.ok(not q.frame:IsShown())
    for _,leave in ipairs({function() shell.Select("home") end,S.Close}) do
        p.reset.buttons[1]:Click()
        leave()
        q.confirm:Click()
        S.Open("profiles")
        ctx.ok(not q.frame:IsShown())
    end
    S.Open("advanced")
    local field=S.controls.profileSaveAs.inputs.value
    field:SetText("Unsubmitted")
    S.Open("profiles")
    S.Open("advanced")
    ctx.eq(field:GetText(),"")
    ctx.eq(counts.writes,0)
    ctx.eq(counts.changed,0)
    ctx.eq(counts.ace,0)
    ctx.eq(#ctx.sent(),0)
end)

ct.test("LTT Profiles requires a capable provider and rebuilds after a later registration",function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns,S=ctx.ns,ctx.ns.Settings
    local counts=watchProfiles(ctx)
    local lib=ns.Libraries.Get("LibThatThat-1.0")
    local factory=lib.NewProfilesPage
    lib.NewProfilesPage=nil
    S.Open("profiles")
    local old=S.shared
    ctx.ok(S.IsShown() and not old.pane and not old.profiles)
    S.Open("advanced")
    ctx.ok(S.controls.minProfit and not S.controls.profileSaveAs)
    lib.NewProfilesPage=factory
    S.Open("profiles")
    ctx.ok(S.shared~=old and S.shared.profiles and not old.frame:IsShown())
    ctx.eq(counts.writes,0)
    ctx.eq(counts.ace,0)
end)

ct.test("LTT Profiles launcher, sidebar and compact picker use the same controller",function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns,S=ctx.ns,ctx.ns.Settings
    local counts=watchProfiles(ctx)
    ctx.ok(S.launcherRegistered and S.launcherRegistered.Activate)
    ctx.ok(not S.launcherRegistered.Activate("invalid"))
    ctx.slash("/st settings")
    ctx.eq(S.page,"home")
    local shell=S.shared
    S.frame:SetSize(940,630)
    shell.Refresh()
    local function sidebar(frame)
        for _,child in ipairs({frame:GetChildren()}) do
            if child:IsVisible() then
                if child.title and child.title.GetText and child.title:GetText()=="Profiles" then return child end
                local found=sidebar(child)
                if found then return found end
            end
        end
    end
    local link=assert(sidebar(S.frame),"visible Profiles link")
    ctx.click(link)
    local p=assert(shell.profiles)
    ctx.eq(#p.rows,6)
    S.frame:SetSize(340,350)
    shell.Select("home")
    chooseProfile(shell.picker,"Profiles")
    ctx.eq(shell.profiles,p)
    ctx.eq(S.page,"profiles")
    ctx.eq(counts.ace,0)
    ctx.eq(counts.writes,0)
end)

ct.test("LTT Settings preserves the shell on failure",function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns=ctx.ns
    local S=ns.Settings
    S.Open("profiles")
    local shell=S.shared
    local attempts=0
    local previous=ns.Adapter.Version
    ns.Adapter.Version=function() attempts=attempts+1;error("fixture") end
    shell.Select("about")
    ctx.ok(shell.status and S.IsShown() and S.frame==shell.frame)
    shell.Refresh()
    ctx.eq(attempts,1,"no automatic retry")
    ns.Adapter.Version=previous
    shell.Retry()
    ctx.ok(not shell.status and S.page=="about")
    S.Close()
    ctx.eq(#ctx.sent(),0)
end)

ct.test("LTT log wraps five actions and keeps the login preview separate from the live log",function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns=ctx.ns
    local log=ns.LogWindow
    local entries={"[core] login"}
    ns.db.log={"[profile] login Private","[core] login","[audit] checks=3 problems=0"}
    for i=1,32 do
        local line=("%02d:02:03 [SellThat] [INFO] [core] login"):format(i%24)
        entries[#entries+1]=line
        ns.db.log[#ns.db.log+1]=line
    end
    ctx.slash("/st log")
    log.frame:SetScale(.75)
    log.frame:SetSize(340,270)
    log.query="login"
    log.Refresh()
    local buttons=log.shared.buttons
    ctx.eq(#buttons,5)
    for _,b in ipairs(buttons) do
        ctx.ok(b:IsVisible() and b.buttonStyle=="steel")
    end
    ctx.ok(buttons[5]:GetTop()<buttons[1]:GetBottom())
    ctx.ok(log.shared.scroll:GetBottom()>=buttons[1]:GetTop() and log.shared.scroll:GetHeight()>20)
    log.shared.scroll:SetVerticalScroll(32)
    local said=#ctx.said()
    log.shared.buttons[5]:Click()
    local edit=GetCurrentKeyBoardFocus()
    local expected=table.concat(entries,"\n")
    ctx.eq(edit:GetText(),expected)
    ns.Log.Record("core","login")
    ctx.advance(.1)
    ctx.eq(edit:GetText(),expected)
    edit:GetScript("OnEscapePressed")(edit)
    ctx.ok(log.frame:IsVisible() and not edit:HasFocus())
    ctx.eq(log.query,"login")
    ctx.eq(log.shared.scroll:GetVerticalScroll(),32)
    ctx.eq(#log.visible,#entries+1,"hidden profile text cannot match the filter")
    log.shared.buttons[4]:Click()
    local summary=GetCurrentKeyBoardFocus()
    ctx.ok(summary:GetText():find("Recording",1,true))
    ctx.ok(not summary:GetText():find("login",1,true))
    summary:GetScript("OnEscapePressed")(summary)
    ctx.eq(#ctx.said(),said)
    ctx.eq(#ctx.sent(),0)
    log.shared.buttons[3]:Click()
    ctx.ok(log.confirmation.frame:IsVisible())
    log.confirmation.cancel:Click()
    ctx.eq(#ns.db.log,#entries+3)
end)

ct.test("LTT diagnostics keep filtered copy and clear separate",function(ctx)
        ctx.fire("PLAYER_LOGIN")
        local ns=ctx.ns
        local LW=ns.LogWindow
        ctx.slash("/st log")
        ctx.ok(LW.shared and LW.frame:IsVisible())
        local db = ns.db
        local ledger, money, settings = db.ledger, db.money, db.settings
        db.log={"[sweep] items=17 fresh=12","[audit] checks=4 problems=1","[profile] switched=Private"}
        LW.query="items=17"
        LW.Refresh()
        -- An event queued between paint and copy is not yet visible.
        db.log[4]="[sweep] items=17 fresh=14"
        ns.Log.lastFailure="private"
        LW.shared.buttons[4]:Click()
        local copied=GetCurrentKeyBoardFocus():GetText()
        ctx.ok(copied:find("Recording",1,true) and not copied:find("Private",1,true))
        ctx.ok(not copied:find("private",1,true))
        LW.copy.Close()
        LW.shared.buttons[5]:Click()
        ctx.eq(GetCurrentKeyBoardFocus():GetText(),(LW.history and LW.history.edit or LW.edit):GetText())
        LW.copy.Close()
        db.log[4]=nil
        LW.query=""
        LW.Refresh()
        LW.shared.buttons[5]:Click()
        ctx.ok(not GetCurrentKeyBoardFocus():GetText():find("Private",1,true))
        LW.copy.Close()
        ctx.eq(#db.log,3)
        LW.shared.buttons[3]:Click()
        ctx.eq(#db.log,3)
        LW.confirmation.cancel:Click()
        ctx.slash("/st log clear extra")
        ctx.eq(LW.confirmation.frame:IsShown(),false)
        ctx.slash("/st log clear")
        LW.frame:Hide()
        LW.confirmation.confirm:Click()
        ctx.eq(#db.log,3)
        ctx.slash("/st log clear")
        ns.Core.SwitchProfile("Sample")
        LW.confirmation.confirm:Click()
        ctx.ok(#db.log>=3)
        ns.Core.SwitchProfile("Default")
        ctx.slash("/st log clear")
        LW.confirmation.confirm:Click()
        ctx.eq(#db.log,0)
        ctx.eq(db.ledger,ledger)
        ctx.eq(db.money,money)
        ctx.eq(db.settings,settings)
        ns.Log.Record("core","login")
        ctx.eq(#db.log,1)
        local said=#ctx.said()
        ctx.slash("/st debug off")
        ctx.slash("/st debug on")
        ctx.slash("/st status")
        ctx.eq(#ctx.said(),said+3)
        ctx.ok(ctx.said()[said+1]:find("Debug recording is off.",1,true))
        ctx.ok(ctx.said()[said+2]:find("Debug recording is on. Type /st log to see the report.",1,true))
        ctx.ok(ctx.said()[said+3]:find("Vendors",1,true))
        ctx.eq(#db.log,1)
        ctx.eq(#ctx.sent(),0)
end)

ct.test("LTT Settings Undo restores visible coin fields after an arrow click",function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local S, s = ctx.ns.Settings, ctx.ns.db.settings
    s.minProfit = 5000
    S.Open("advanced")
    local row, undo = S.body.fields.minProfit
    for _,child in ipairs({S.frame:GetChildren()}) do
        if child.GetScript and child:GetScript("OnClick")==S.Undo then undo=child end
    end
    ctx.ok(undo)
    local draft = S.body.fields.minMarginBp.inputs.silver
    draft:SetText("37")
    draft:GetScript("OnTextChanged")(draft,true)
    for _,coin in ipairs({"silver","copper"}) do
        row.arrows[coin].up:Click()
        ctx.eq(s.minProfit,coin=="silver" and 5100 or 5001)
        local box = row.inputs[coin]
        -- A programmatic text notification can arrive after the field has finished rendering.
        box:GetScript("OnTextChanged")(box,false)
        undo:Click()
        ctx.eq(s.minProfit,5000)
        ctx.eq(S.CanUndo(),false)
        ctx.eq(row.inputs.gold:GetText(),"0")
        ctx.eq(row.inputs.silver:GetText(),"50")
        ctx.eq(row.inputs.copper:GetText(),"0")
        ctx.eq(draft:GetText(),"37")
    end
end)

ct.test("LTT field form advances exact coin edits and keeps hidden budgets unchanged",function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns, S = ctx.ns, ctx.ns.Settings
    local s = ns.db.settings
    s.minProfit = 18025
    S.Open("advanced","minProfit")
    local body = S.body
    ctx.ok(not S.controls.flipQty)
    local row = body.fields.minProfit
    row.arrows.silver.down:Click()
    ctx.eq(s.minProfit,17925)
    ctx.ok(S.Undo())
    ctx.eq(s.minProfit,18025)
    S.SetValue("minProfit",19900)
    row.arrows.silver.up:Click()
    row.arrows.copper.down:Click()
    ctx.eq(s.minProfit,19900)
    S.SetValue("minProfit",0)
    row.arrows.gold.down:Click()
    ctx.eq(s.minProfit,0)
    ctx.eq(s.budgetCopper,nil)
    ctx.eq(#ctx.sent(),0)
end)

ct.test("LTT status and command edits match mode, provider and Settings", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns = ctx.ns
    local S, s = ns.Settings, ns.Core.Settings()
    local function reply(command, text)
        local n = #ctx.said()
        ctx.slash("/st " .. command)
        ctx.eq(#ctx.said(), n+1)
        ctx.ok(ctx.said()[n+1]:find(text,1,true),command .. " -> " .. ctx.said()[n+1])
    end
    reply("get budgetcopper","budgetcopper = off")
    reply("set minprofit 1g 42s 25c",ns.Format.Coins(14225))
    ctx.eq(s.minProfit,14225)
    S.SetValue("minProfit",0)
    reply("get minprofit",ns.Format.Coins(0))
    reply("set minprofit -1g","Wrong value. Use 5g, 50s.")
    ctx.eq(s.minProfit,0)
    for _,mode in ipairs({{true,true,"Vendors and Auction House"},{true,false,"Vendors only"},
                          {false,true,"Auction House"},{false,false,"Both features are off"}}) do
        s.vendorsEnabled, s.auctionsEnabled = mode[1], mode[2]
        reply("status",mode[3])
        if mode[2] then ctx.ok(ctx.said()[#ctx.said()]:find("cannot find Auctionator",1,true)) end
        S.Open("home")
        ctx.eq(S.page,"home")
        S.Close()
    end
    ctx.eq(#ctx.sent(),0)
end)
