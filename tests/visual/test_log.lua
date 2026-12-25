local ct = ...

local function overlap(ctx, scale)
    UIParent:SetScale(scale)
    ctx.fire("PLAYER_LOGIN")
    local ns, log = ctx.ns, ctx.ns.LogWindow
    ns.Settings.Open("about")
    ns.db.log = {"[profile] switched=Private"}
    for i = 1, 40 do ns.db.log[i+1] = "[core] login" end
    log.Open()
    ctx.drag(log.frame, -120, -90)
    ctx.type(log.search.inputs.value, "login")
    log.shared.scroll:SetVerticalScroll(47)
    local filtered = log.history.edit:GetText()
    ctx.ok(not filtered:find("Private", 1, true))

    -- The fake client cannot resolve some nested scroll-child coordinates.
    -- Assert the front window owns the pointer and its editor owns typing.
    local function preview(button, name)
        ctx.click(button)
        local edit = GetCurrentKeyBoardFocus()
        ctx.ok(edit and edit ~= log.history.edit)
        local frame = edit
        while frame:GetParent() ~= UIParent do frame = frame:GetParent() end
        ctx.ok(frame:GetFrameLevel() > log.history.edit:GetFrameLevel(), "preview covers Log content")
        ctx.ok(frame:GetFrameLevel() > ns.Settings.body.inventory:GetFrameLevel(), "preview covers About")
        local text = edit:GetText()
        if button == log.shared.buttons[5] then ctx.eq(text, filtered)
        else ctx.ok(text:find("Recording", 1, true) and not text:find("login", 1, true)) end
        ctx.moveCursor(frame)
        if ctx.capture then ctx.capture(name) end
        local hit=GetMouseFoci()[1]
        while hit and hit~=frame do hit=hit:GetParent() end
        ctx.eq(hit,frame,"preview receives input above the Log window")
        ctx.eq(GetCurrentKeyBoardFocus(),edit)
        ctx.ok(not log.shared.close:IsMouseMotionFocus())
        ctx.click(GetMouseFoci()[1])
        ctx.scroll(frame, -1)
        edit:HighlightText(2, 5)
        ctx.eq(edit:GetText(), text)
        edit:GetScript("OnEscapePressed")(edit)
        ctx.ok(log.frame:IsVisible() and ns.Settings.frame:IsVisible())
        ctx.moveCursor(log.shared.close)
        ctx.ok(log.shared.close:IsMouseMotionFocus(), "Escape exposes the Log close button")
        ctx.eq(log.query, "login")
        ctx.eq(log.history.edit:GetText(), filtered)
        ctx.eq(log.shared.scroll:GetVerticalScroll(), 47)
    end
    preview(log.shared.buttons[4], "support-over-log")
    preview(log.shared.buttons[5], "events-over-log")
    if ctx.capture then ctx.capture("back-to-log") end
    ctx.click(log.shared.buttons[3])
    ctx.eq(log.confirmation.frame:GetFrameStrata(), "FULLSCREEN_DIALOG")
    ctx.click(log.confirmation.cancel)
    ctx.eq(#ns.db.log, 41)
end

for _, scale in ipairs({1, .75}) do
    ct.test("Log previews over Settings and Log at "..scale, function(ctx) overlap(ctx, scale) end)
end

ct.test("Log footer focus with long actions",function(ctx)
    ctx.fire("PLAYER_LOGIN")
    local ns,log=ctx.ns,ctx.ns.LogWindow
    for key,value in pairs({
        ["Refresh"]="Aktualisieren",["Select all"]="Alles auswählen",
        ["Clear"]="Diagnoseverlauf löschen",["Support summary"]="Supportzusammenfassung",
        ["Visible events"]="Sichtbare Ereignisse",
    }) do ns.L[key]=value end
    ns.db.log={}
    for i=1,40 do ns.db.log[i]="[core] login" end
    log.Open()
    for _,scale in ipairs({1,.75}) do
        log.frame:SetScale(scale)
        for _,width in ipairs({340,940}) do
            log.frame:SetSize(width,270)
            ns.db.settings.bgAlpha=width==340 and 0 or 100
            log.Refresh()
            local v=log.shared
            ctx.eq(log.history.edit:GetJustifyV(),"TOP","history starts at the top of its scroll area")
            ctx.ok(log.shared.scroll:GetHeight()>=24,"readable scroll area")
            ctx.ok(log.history.edit:GetHeight()>log.shared.scroll:GetHeight(),"log still scrolls")
            for i,b in ipairs(v.buttons) do
                ctx.ok(b:GetLeft()>=log.frame:GetLeft() and b:GetRight()<=log.frame:GetRight())
                -- Touching edges differ by 1e-13 units at 75% scale on Era.
                ctx.ok(b:GetBottom()>=log.frame:GetBottom() and b:GetTop()<=v.status:GetBottom()+1e-6)
                if i>1 then
                    local last=v.buttons[i-1]
                    ctx.ok(b:GetLeft()>=last:GetRight() or b:GetTop()<=last:GetBottom(),"actions do not overlap")
                end
            end
            local box=log.search.inputs.value
            box:SetFocus()
            box:GetScript("OnTabPressed")(box)
            log.frame:GetScript("OnKeyDown")(log.frame,"LEFT")
            local ring=v.buttons[5].focusRing
            ctx.ok(ring and ring[1]:IsShown() and ring[1]:GetAlpha()>0,"focus visible")
            if ctx.capture then ctx.capture("log-actions-"..width.."-"..scale) end
            log.frame:GetScript("OnKeyDown")(log.frame,"ESCAPE")
            ctx.ok(log.frame:IsShown())
        end
    end
end)
