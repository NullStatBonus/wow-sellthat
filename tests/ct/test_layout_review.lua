-- Check the addon inside the real shared windows. Nested scroll children have
-- relative anchors even when the simulator cannot resolve screen coordinates.
local ct = ...
local function y(frame) return select(5, frame:GetPoint(1)) end

ct.test("layout review keeps page labels in the shell and short fields compact", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns, S = ctx.ns, ctx.ns.Settings
    local create, labels = ns.Widgets.Text, {}
    ns.Widgets.Text = function(...)
        local region = create(...)
        labels[#labels+1] = region
        return region
    end
    for _,page in ipairs(S.PAGES) do
        if page.id ~= "home" and page.id ~= "integrations" and page.id ~= "profiles" then
            ctx.ok(S.Open(page.id))
            ctx.eq(S.page, page.id)
            ctx.eq(ns.Log.failures.settings, nil, page.id)
            for _,text in ipairs(labels) do
                if text:IsVisible() then
                    ctx.ok(text:GetText() ~= page.label, "repeated "..page.label)
                    if page.id == "integrations/checkthat" then
                        local field = S.controls.checkThat
                        ctx.ok(text:GetText() ~= field.options.help, "repeated help on "..page.id)
                    end
                end
            end
        end
    end
    S.Open("advanced")
    for _,key in ipairs({"priceReference","minProfit","budgetMode"}) do
        ctx.ok(S.controls[key].options.compact, key)
    end
    S.Open("advanced","windowDays")
    for _,key in ipairs({"windowDays","maxAgeDays","flipQty","scanMin"}) do ctx.ok(S.controls[key].frame:IsVisible(),key) end
    local reference = S.controls.flipQty.inputs.value
    local function edge(input)
        local _,group,_,x = input:GetPoint(1)
        local _,_,_,offset = group:GetPoint(1)
        return offset+x+input:GetWidth()
    end
    for _,key in ipairs({"flipQty","scanMin"}) do
        local box = S.controls[key].inputs.value
        ctx.eq(box:GetWidth(),reference:GetWidth(),"scan field width")
        ctx.eq(edge(box),edge(reference),"scan field alignment")
    end
end)

ct.test("layout review keeps report destinations fixed and preserves the narrow selector", function(ctx)
    ctx.character({screen={width=1920,height=1080,uiScale=1}})
    ctx.fire("PLAYER_LOGIN")
    local ns = ctx.ns
    ns.db.settings.auctionsEnabled = true
    ns.View.Toggle(true)
    local v = ns.View.Report()
    ns.Window.frame:SetSize(940,480)
    ns.Window.shared.Refresh()
    ctx.ok(v.overview:IsShown())
    ctx.eq(v.navigation.Anchor(), "today")
    for i,page in ipairs({"today","sell","buy","vendor","fin"}) do
        local row = v.navigation.buttons[i]
        ctx.ok(row and row:IsVisible(), page)
        ctx.eq(row:GetHeight(), 51, "row height")
        ctx.eq(y(row), -55*(i-1), "row position")
        ctx.eq(v.navRows[i].id, page)
        row:Click()
        ctx.eq(v.page, page)
        ctx.eq(y(v.navigation.buttons[i]), -55*(i-1), "position after selection")
    end
    ns.Window.frame:SetSize(340,380)
    ns.Window.shared.Refresh()
    ctx.ok(v.pageMenu:IsShown() and not v.overview:IsShown())
    ctx.eq(#ctx.sent(), 0)
end)

ct.test("layout review keeps About informational across resizes", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns, S, log = ctx.ns, ctx.ns.Settings, ctx.ns.LogWindow
    ns.db.log = {"[core] login","[profile] switched=Secret"}
    S.Open("about")
    for _,w in ipairs({940,340,580,940}) do
        S.frame:SetSize(w,520)
        S.Redraw()
        ctx.ok(S.controls.about.frame:IsVisible())
        ctx.ok(not S.controls.log and not S.controls.diagnostics and not S.controls.about.about.copyControl)
        ns.Slash.Handle("log")
        ctx.ok(log.frame:IsShown())
        ctx.ok(not log.text:find("Secret",1,true))
        log.shared.Close()
        log.Copy(false)
        local text = GetCurrentKeyBoardFocus():GetText()
        ctx.ok(text:find("embedded="..ctx.ns.LibThatThatPins[1].minor,1,true))
        ctx.ok(not text:find("login",1,true))
        log.copy.Close()
    end
    ctx.eq(#ctx.sent(), 0)
end)

ct.test("layout review keeps earlier minor 17 About informational", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns, S = ctx.ns, ctx.ns.Settings
    local lib=ns.Libraries.Get("LibThatThat-1.0")
    local create=lib.NewAbout
    lib.NewCommandList=nil
    lib.NewAbout=function(parent,width,pins,strings)
        strings.heading,strings.copyTitle,strings.onCopy=nil,nil,nil
        return create(parent,width,pins,strings)
    end
    ctx.ok(S.Open("about"))
    ctx.ok(not S.controls.log and not S.controls.diagnostics)
    ns.Slash.Handle("log")
    ctx.ok(ns.LogWindow.frame:IsShown())
    ns.LogWindow.shared.Close()
    ns.LogWindow.Copy(false)
    ctx.ok(GetCurrentKeyBoardFocus():GetText():find("embedded="..ctx.ns.LibThatThatPins[1].minor,1,true))
end)

ct.test("layout review fills short and filtered history but scrolls long logs", function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns, log = ctx.ns, ctx.ns.LogWindow
    ns.db.log = {"[core] login"}
    ctx.ok(log.Open())
    local function check()
        local room = log.shared.scroll:GetHeight() - log.search.frame:GetHeight() - 6
        ctx.eq(log.history.frame:GetHeight(), room, "history fills remaining room")
        ctx.eq(log.history.scroll, nil, "only window scrolls")
        ctx.ok(log.history.edit:IsEnabled())
    end
    check()
    log.frame:SetSize(340,360)
    check()
    for i=2,81 do ns.db.log[i]="[core] login" end
    log.Refresh()
    ctx.ok(log.history.frame:GetHeight() > log.shared.scroll:GetHeight())
    ctx.type(log.search.inputs.value, "nowhere")
    ctx.eq(#log.visible, 0)
    check()
    ctx.eq(#ns.db.log, 81)
end)

ct.test("settings header identifies the active profile literally",function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns, S = ctx.ns, ctx.ns.Settings
    ctx.ok(S.Open("home"))
    local function header(value)
        for _,region in ipairs({S.frame:GetRegions()}) do
            if region:GetObjectType()=="FontString" and region:IsVisible() and region:GetText()==value then return true end
        end
    end
    ctx.ok(header("SellThat") and header("Profile: Default"),"addon title and default profile")
    ctx.ok(S.Open("profiles"))
    local input = S.shared.profiles.input
    input:SetText("Raid")
    input:GetScript("OnEnterPressed")(input)
    ctx.advance(.1)
    ctx.eq(ns.Core.ActiveProfile(), "Raid")
    ctx.ok(header("Profile: Raid"),"updated profile")
    ns.Core.ActiveProfile = function() return "A|B" end
    S.Redraw()
    ctx.ok(header("Profile: A||B"),"literal profile name")
end)
