local ct = ...

local function trace(ns)
    local lib = ns.Libraries.Get("LibThatThat-1.0")
    local calls = {}
    for _,key in ipairs({"NewSettingsWindow","NewSettingsLauncher","NewCopyWindow","NewPanel",
        "NewList","NewChart","NewProgress","NewControl","NewAbout","NewWindow","NewDrawer"}) do
        local factory = lib[key]
        if factory then
            lib[key] = function(...)
                local bucket = calls[key] or {}
                calls[key] = bucket
                bucket[#bucket+1] = {...}
                return factory(...)
            end
        end
    end
    return calls
end

ct.test("ST17 one settings window and local diagnostic snapshots",function(ctx)
    local ns = ctx.ns
    local used = trace(ns)
    ctx.fire("PLAYER_LOGIN")
    local S = ns.Settings
    S.Open("home")
    ctx.ok(S.IsShown())
    for _,w in ipairs({340,580,940}) do
        S.frame:SetSize(w,360)
        for _,page in ipairs(S.PAGES) do
            S.Open(page.id)
            ctx.eq(ns.Log.failures.settings,nil,page.id)
            ctx.eq(S.page,page.id)
        end
    end
    S.Open("integrations")
    ctx.eq(S.page,"integrations/auctionator")
    S.Open("integrations/auctionator")
    S.Open("vendors")
    ctx.eq(#used.NewSettingsWindow,1)
    local host=used.NewSettingsWindow[1][1]
    ctx.eq(host.native,true)
    ctx.eq(host.personalProfiles,true)
    ctx.eq(host.formLayout.headings,"rule")
    ctx.eq(host.formLayout.actions,"flow")
    ctx.eq(host.formLayout.maxWidth,600)
    local roots={}
    for _,page in ipairs(host.pages) do
        ctx.ok(page.id~="integrations","no duplicate directory")
        roots[#roots+1]=page.id
    end
    ctx.eq(table.concat(roots,","),"home,vendors,auctions,ignored,integrations/auctionator,integrations/keepthat,integrations/checkthat,integrations/outside,appearance,advanced,profiles,about")
    -- CheckThat may already have delivered login before this test installs its spies.
    ctx.ok(S.launcherRegistered and S.launcherRegistered.Activate)
    ctx.eq(#(used.NewSettingsLauncher or {}),0)
    ctx.ok(used.NewAbout)
    ns.LogWindow.Copy(false)
    ctx.eq(used.NewCopyWindow[1][1],nil)
    ctx.eq(used.NewCopyWindow[1][2].native,true)
end)

ct.test("ST17 earlier panel and page providers retain all controls",function(ctx)
    local ns = ctx.ns
    ctx.fire("PLAYER_LOGIN")
    local lib = ns.Libraries.Get("LibThatThat-1.0")
    local providers, panel = lib.IntegrationPages, lib.NewPanel
    lib.NewTabbedPage = nil
    lib.IntegrationPages = function(title,entries) return providers(title,entries) end
    ctx.ok(ns.Settings.Open("integrations"))
    ctx.eq(ns.Settings.page,"integrations/auctionator")
    ctx.ok(ns.Settings.Open("advanced"))
    ctx.ok(ns.Settings.controls.minProfit and ns.Settings.controls.house)
    ctx.eq(ns.Log.failures.settings,nil)
    ns.Settings.Close()
    lib.NewPanel = function(...)
        local frame,surface = panel(...)
        surface.SetEdgeColor=nil
        return frame,surface
    end
    ns.db.settings.auctionsEnabled = true
    ns.View.Toggle(true)
    ctx.ok(ns.View.Report().today.cards[1].open:IsVisible())
    ctx.eq(ctx.entry("failures"),"none")
end)

ct.test("ST17 one report and inert preview",function(ctx)
    local ns = ctx.ns
    local used = trace(ns)
    ctx.fire("PLAYER_LOGIN")
    local failures={}
    ns.Log.Failure=function(area,msg) failures[#failures+1]=area.." "..tostring(msg) end
    ns.db.settings.auctionsEnabled=true
    ns.View.Toggle(true)
    ctx.ok(ns.Window.IsShown())
    ctx.ok(used.NewWindow)
    local v = ns.View.Report()
    for _,page in ipairs({"sell","vendor","buy","fin","today"}) do
        v:SetPage(page)
        ctx.eq(table.concat(failures," | "),"",page)
    end
    for _,outer in ipairs({340,580,940}) do
        ns.Window.frame:SetSize(outer,380)
        ns.Window.shared.Refresh()
        for _,page in ipairs({"today","sell","buy","vendor","fin"}) do
            v:SetPage(page)
            if page=="fin" then v:FullHistory(true);v:FullHistory(false) end
            ctx.eq(table.concat(failures," | "),"",page)
        end
        v:SetPage("today",true)
        for _,entry in ipairs(v.today.changes) do ctx.ok(entry.item:GetWidth()>0,"Live Changes at "..outer) end
        v:SetPage("sell")
        ctx.ok(v.cells.name.w>0 and v.cells.margin.w>=0,"row width at "..outer)
        ctx.ok(v.message:GetWidth()>=60,"scan status at "..outer)
    end
    ctx.ok(used.NewList)
    local n = #used.NewList
    ns.Preview.Toggle()
    ctx.ok(#used.NewList>n)
    ctx.eq(table.concat(failures," | "),"")
    ctx.ok(ns.Preview.frame:IsVisible())
    ns.Preview.Toggle()
    ctx.ok(not ns.Preview.frame:IsVisible())
end)

ct.test("ST17 report retries an incomplete list without leaving partial controls",function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns=ctx.ns
    local lib=ns.Libraries.Get("LibThatThat-1.0")
    local make,failed=lib.NewList
    lib.NewList=function(parent) failed=parent; error("injected list failure") end
    ns.View.Toggle(true)
    ctx.ok(not ns.Window.IsShown() and not ns.View.report)
    ctx.ok(failed and not failed:IsVisible(),"hidden partial")
    lib.NewList=make
    ns.View.Toggle(true)
    ctx.ok(ns.Window.IsShown() and ns.View.report.navRows)
    ctx.eq(ns.View.report.page,"today")
end)

ct.test("ST17 the minimap tooltip starts with the addon's name",function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns=ctx.ns
    local map=ns.Adapter.Minimap() or CreateFrame("Frame",nil,UIParent)
    ns.Adapter.Minimap=function() return map end
    local b=ns.Minimap.Build()
    b:Show()
    for _,auctions in ipairs({true,false}) do
        ns.db.settings.auctionsEnabled=auctions
        local lines
        ns.Adapter.ShowTooltip=function(_,l) lines=l end
        b:GetScript("OnEnter")(b)
        ctx.eq(lines[1][1],"SellThat","first line")
        ctx.eq(lines[2][1],"No price scan on record yet.","second line")
    end
end)

ct.test("ST17 minimap drag and clicks use the shared route with no trading side effects",function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns=ctx.ns
    local map=ns.Adapter.Minimap() or CreateFrame("Frame",nil,UIParent)
    ns.Adapter.Minimap=function() return map end
    local b=ns.Minimap.Build()
    map.GetCenter=function() return 180,180 end
    map.GetEffectiveScale=function() return 1 end
    ns.Adapter.CursorPosition=function() return 180,260 end
    b:Show()
    b:GetScript("OnDragStart")(b)
    b:GetScript("OnUpdate")(b)
    b:GetScript("OnDragStop")(b)
    ctx.eq(ns.db.settings.minimapAngle,90)
    ctx.eq(b:GetScript("OnUpdate"),nil)
    local calls=0
    ns.ActionRunner.Step=function() calls=calls+1 end
    ns.Adapter.StageForSale=ns.ActionRunner.Step
    ns.Adapter.SellBagSlot=ns.ActionRunner.Step
    local click=b:GetScript("OnClick")
    click(b,"LeftButton")
    ctx.ok(ns.Window.IsShown())
    click(b,"LeftButton")
    ctx.ok(not ns.Window.IsShown())
    click(b,"RightButton")
    local settings=ns.Settings.shared
    ctx.ok(settings and ns.Settings.IsShown())
    ns.Settings.Open("profiles")
    ctx.eq(ns.Settings.shared,settings)
    ctx.eq(calls,0)
    ctx.eq(#ctx.sent(),0)
end)
