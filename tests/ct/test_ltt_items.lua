-- UX-3. Count requests at the adapter boundary without placing any item or posting an auction.
local ct = ...
local H = require("helpers")
local BAR = 12360

local function stock(ctx, slot)
    ctx.character({ bags = { [0] = { slots = { [slot] = { id = BAR, count = 20 } } } } })
end

local function setup(ctx, standalone)
    local ns, state = ctx.ns, { loaded = not standalone, keep = false, attempts = 0 }
    local loaded = ns.Adapter.IsAddOnLoaded
    ns.Adapter.IsAddOnLoaded = function(name)
        if name == "KeepThat" then return state.loaded end
        return loaded(name)
    end
    KeepThat_ShouldKeep = function(itemID) if itemID == BAR then return state.keep end end
    ctx.fire("PLAYER_LOGIN")
    ns.db.settings.house, ns.db.settings.scanMin = "faction", 1
    H.history(ctx, { BAR }, 10000)
    H.market(ctx, { [BAR] = 10000 })
    stock(ctx, 1)
    ns.Core.Sweep()
    ns.state.atAH = true
    ns.Adapter.StageForSale = function(id, bag, slot, count)
        state.attempts = state.attempts + 1
        ctx.eq(id, BAR)
        ctx.eq(bag, 0)
        ctx.eq(slot, 1)
        ctx.eq(count, 20)
        return count
    end
    local row = ns.Core.NextUnstagedSell()
    ctx.ok(row and row.itemID == BAR and row.qty == 20, "initial clearance")
    return ns, state, row
end

local function check(ctx, state, n)
    ctx.eq(state.attempts, n, "staging calls")
    ctx.eq(ctx.ns.Core.IsStaged(BAR), n == 1)
    ctx.eq(#ctx.ns.ledger.s.postings, 0)
end

for _, route in ipairs({"row", "Stage next", "sell bar", "shortcut"}) do
    ct.test("auction staging rechecks a changed KeepThat profile from " .. route, function(ctx)
        local ns, state, row = setup(ctx)
        state.keep = true
        if route == "row" then
            ns.Report.Sell(row, {stage = {bag = 0, slot = 1, qty = 20}})
        elseif route == "Stage next" then
            local view = ns.View.Report()
            view.page, view.atAH = "sell", true
            view:StepAction()
        elseif route == "sell bar" then
            ns.SellBar.current = row
            ns.SellBar.Press()
        else
            ns.ActionRunner.Step()
        end
        check(ctx, state, 0)
        ctx.eq(ns.Core.NextUnstagedSell(), nil, "old recommendation was withdrawn")
        ctx.eq(ns.Tooltip.Text(BAR), "SellThat excludes this item from sale.")
    end)
end

ct.test("auction staging rechecks protection on the shared Stage next button",function(ctx)
        local ns,state=setup(ctx)
        ns.View.Mount(UIParent,"ah",0,0,832,447)
        local view=ns.View.Report()
        view:SetPage("sell")
        local button=ns.Widgets.Control(view.stepperBtn).buttons[1]
        ctx.ok(not view.stepperBtn:GetScript("OnClick"),"no click proxy")
        ctx.ok(button:IsVisible() and button:IsEnabled(), "eligible stack before protection changes")
        state.keep = true
        button:Click()
        check(ctx, state, 0)
        ctx.eq(view.message:GetText(), "SellThat excludes this item from sale.")
        ctx.eq(ns.Core.NextUnstagedSell(), nil, "old recommendation was withdrawn")
end)

ct.test("auction staging fails closed without the shared Stage next control",function(ctx)
    local ns,state=setup(ctx)
    ns.Libraries.Get("LibThatThat-1.0").NewControl=nil
    ctx.eq(ns.Window.Show(true),false)
    ctx.eq(ns.Window.IsShown(),false)
    check(ctx,state,0)
end)

for _, fault in ipairs({"provider removed", "bridge missing", "unknown", "failed"}) do
    ct.test("auction staging withdraws prior clearance on " .. fault, function(ctx)
        local ns, state, row = setup(ctx)
        if fault == "provider removed" then state.loaded = false
        elseif fault == "bridge missing" then
            KeepThat_ShouldKeep = nil
            KeepThat = {Classify = function() return false end}
        elseif fault == "failed" then KeepThat_ShouldKeep = function() error("offline") end
        else state.keep = nil end
        local message = ns.Report.Sell(row)
        check(ctx, state, 0)
        ctx.eq(message, "Protection unknown. Check the item before selling.")
        ctx.eq(ns.Core.NextUnstagedSell(), nil)
        ctx.eq(ns.Tooltip.Text(BAR), message)
    end)
end

ct.test("auction staging checks slot identity even when quantity did not change", function(ctx)
    local ns, state, row = setup(ctx)
    stock(ctx, 2)
    ctx.eq(ns.Report.Sell(row), "The stack changed. Select the stack again.")
    check(ctx, state, 0)
end)

ct.test("auction staging rejects stale prices and a previous profile's row", function(ctx)
    local ns, state, row = setup(ctx)
    ctx.ok(ns.Core.SaveAsProfile("Review"))
    ns.Report.Sell(row)
    check(ctx, state, 0)
    row = ns.Core.NextUnstagedSell()
    ns.db.prices[BAR] = {ns.Core.Today() - 12, 10000}
    ns.Report.Sell(row)
    check(ctx, state, 0)
end)

for _, mode in ipairs({"standalone", "disabled", "cleared"}) do
    ct.test("auction staging permits one valid request when " .. mode, function(ctx)
        local ns, state, row = setup(ctx, mode == "standalone")
        if mode == "disabled" then
            ns.Integrations.SetEnabled("keepthat", false)
            state.keep = true
            ctx.eq(ns.Tooltip.Text(BAR), "KeepThat is off. Review Settings.")
        end
        ns.Report.Sell(row)
        ns.Report.Sell(row)
        check(ctx, state, 1)
    end)
end
