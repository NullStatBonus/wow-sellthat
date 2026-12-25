local ct = ...

ct.test("Settings and overlapping Log previews", {
    scenario = "windows",
    predicts = {"st.v1.1", "st.v1.2", "st.v2.1", "st.v2.2", "st.v2.3", "st.v2.4"},
}, function(ctx)
    ctx.character({screen = {width = 1920, height = 1080, uiScale = 1}})
    ctx.fire("PLAYER_LOGIN")
    ctx.run("start", {plan = "SellThat windows"})
    local settings, log = ctx.ns.Settings, ctx.ns.LogWindow
    ctx.slash("/st settings integrations checkthat")
    local check = settings.controls.checkThat.control
    ctx.ok(ctx.entry("version") >= 3501)
    ctx.ok(check:IsVisible() and check:GetChecked() and not settings.controls.keepThat, "integration switch")
    if ctx.capture then ctx.capture("st.v1.1", {IntegrationSwitch = check}) end

    ctx.slash("/st settings advanced")
    ctx.eq(ctx.entry("integration", "checkthat"), "working")
    local price = settings.controls.priceReference.control
    ctx.eq(price.title:GetText(), "Current auction price")
    ctx.ok(not check:IsVisible() and not settings.controls.checkThat and not settings.controls.keepThat,
        "advanced excludes integration switches")
    if ctx.capture then ctx.capture("st.v1.2", {PriceReference = price}) end

    ctx.ns.db.log = {"[profile] switched=Private", "[core] login"}
    ctx.slash("/st log")
    ctx.drag(log.frame, -120, -90)
    ctx.type(log.search.inputs.value, "login")
    local filtered = log.history.edit:GetText()
    ctx.ok(filtered:find("login", 1, true) and not filtered:find("Private", 1, true))

    local function preview(button, name, openCard, readCard)
        -- CheckThat binds each capture to the immediately adjacent named assertion.
        ctx.eq(ctx.entry("failures"), "none")
        local driven = ctx.capture and ctx.capture(openCard, {PreviewButton = button})
        if not driven then ctx.click(button) end
        local edit = GetCurrentKeyBoardFocus()
        local frame = edit
        while frame:GetParent() ~= UIParent do frame = frame:GetParent() end
        ctx.ok(edit ~= log.history.edit and frame:GetFrameLevel() > log.history.edit:GetFrameLevel(), name.." opened")
        if button == log.shared.buttons[4] then
            ctx.eq(ctx.entry("integration", "checkthat"), "working")
            ctx.eq(edit:GetText():find("checkthat=working", 1, true) ~= nil, true, "diagnostic status")
        else
            ctx.eq(ctx.entry("failures"), "none")
            ctx.eq(edit:GetText(), filtered, "only visible events")
        end
        local function selectAction(parent)
            for _,child in ipairs({parent:GetChildren()}) do
                if child.title and child.title.GetText and child.title:GetText()=="Select all" then return child end
                local action=selectAction(child)
                if action then return action end
            end
        end
        local button=assert(selectAction(frame),"visible Select all action")
        if ctx.capture then ctx.capture(readCard,{SelectAll=button}) end
        ctx.ok(log.copy.IsOpen() and button:IsVisible())
        edit:GetScript("OnEscapePressed")(edit)
        ctx.ok(log.frame:IsVisible() and settings.frame:IsVisible())
        ctx.eq(log.history.edit:GetText(), filtered)
        ctx.eq(log.query, "login")
    end

    preview(log.shared.buttons[4], "Support summary", "st.v2.1", "st.v2.2")
    preview(log.shared.buttons[5], "Visible events", "st.v2.3", "st.v2.4")
    ctx.run("end")
end)
