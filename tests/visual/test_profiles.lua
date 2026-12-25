local ct = ...

ct.test("Profiles shared settings and confirmation", {character={name="Sample",realm="Example"}}, function(ctx)
    ctx.character({screen={width=1920,height=1080,uiScale=1}})
    ctx.fire("PLAYER_LOGIN")
    local ns,S = ctx.ns,ctx.ns.Settings
    local capture = ctx.capture or function() end
    ctx.slash("/st settings advanced")
    local shell = S.shared
    local field = S.controls.profileSaveAs
    ctx.ok(field and field.frame:IsVisible())
    ctx.modifier("alt",true)
    ctx.key(S.frame,"DOWN")
    ctx.modifier("alt",false)
    ctx.eq(S.page,"profiles")
    local p = shell.profiles
    ctx.ok(p and not shell.pane and not field.frame:IsVisible())
    ctx.eq(#p.rows,6)
    ctx.ok(p.copy.buttons[1].reason and p.delete.buttons[1].reason,"empty choices are disabled")
    local active = ns.Core.ActiveProfile()
    for _,width in ipairs({940,580,340}) do
        S.frame:SetSize(width, width==340 and 350 or 610)
        shell.Refresh()
        ctx.ok(p.input:GetWidth()>0)
        for _,row in ipairs(p.rows) do
            ctx.ok(row.control.frame:GetWidth()>0 and row.control.frame:GetWidth()<=width)
        end
        capture("profiles-"..width)
    end
    p.reset.buttons[1]:Click()
    ctx.ok(p.question.frame:IsVisible())
    capture("profiles-reset")
    ctx.key(p.question.frame,"ESCAPE")
    ctx.ok(S.IsShown() and not p.question.frame:IsVisible())
    ctx.eq(ns.Core.ActiveProfile(),active)
    ctx.eq(shell.profiles,p)
    capture("profiles-return")
    S.Close()
end)
