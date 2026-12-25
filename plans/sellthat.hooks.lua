-- replay-flow supplies every expected line at once. Exercise a separate run with real
-- CheckThat windows and delayed, interleaved events before settling the version card.
local function version(R)
    local Run = R.ns.Run
    local run, ctx = R.App.Current()
    local loaded = R.env.IsAddOnLoaded
    R.env.IsAddOnLoaded = function(name) return name == "Auctionator" or loaded(name) end
    local probes = R.step.id == "st.p1.1"
    local auction = probes and "st.p2.1" or "st.f3.1"
    local facts = { "[SellThat] money.source=quest", "[SellThat] ah.swept=42" }
    local debug = { "12:00:00 [SellThat] [INFO] [probe] scan 1.000 callback" }
    local trial = { plan = ctx.plan, client = ctx.client, now = 100, character = "Replay",
        env = { IsAddOnLoaded = R.env.IsAddOnLoaded, SellThatDB = { log = debug },
                CheckThatDB = { global = { facts = facts, errors = {} } } } }
    local early = Run.New(trial)
    Run.JudgeAtStart(early, trial)
    local function tick(n)
        trial.now = trial.now + 1
        assert(#Run.SettleBackground(early, trial) == n, "unexpected background results")
        assert(Run.CurrentId(early) == R.step.id, "background changed focus")
    end
    tick(0) -- stale evidence
    if probes then
        debug[#debug+1] = "12:00:00 [SellThat] [INFO] [probe] repair 2.000"
        debug[#debug+1] = "12:00:00 [SellThat] [INFO] [probe] quest 2.500"
        debug[#debug+1] = "12:00:00 [SellThat] [INFO] [probe] LOOT_OPENED 2.600"
        debug[#debug+1] = "12:00:00 [SellThat] [INFO] [probe] PLAYER_MONEY 3.000 loss"
        debug[#debug+1] = "12:00:00 [SellThat] [INFO] [probe] PLAYER_MONEY 3.500 gain"
        facts[#facts+1] = "[SellThat] money.source=other"
        tick(0)
        for _, source in ipairs({ "loot", "vendorBuy", "vendorSale" }) do
            facts[#facts+1] = "[SellThat] money.source=" .. source
        end
        tick(3) -- all changes survive one tick, including a purchase before a sale
        assert(early.steps["st.p3.3"].verdict == "pending" and early.steps["st.p3.4"].verdict == "pending")
        facts[#facts+1] = "[SellThat] money.source=quest"
        tick(1)
        debug[#debug+1] = "12:00:00 [SellThat] [INFO] [probe] scan 4.000 fallback"
    else
        facts[#facts+1] = "[SellThat] ah.swept=0"
    end
    tick(1)
    assert(early.steps[auction].verdict == "pass")
    tick(0)
    Run.FinalizeBackground(early, trial)
    if probes then assert(early.steps["st.p3.3"].verdict == "unverified") end

    -- The stock replay only loads CheckThat and SellThat. Arm the auction check
    -- now that its dependency is available and trace the actual mid-run result.
    Run.ArmBackground(run, ctx)
    R.feed(Run.stepOf(ctx, auction))
    for _, result in ipairs(Run.SettleBackground(run, ctx)) do
        assert(result.attempt.verdict == "pass")
        io.write(result.step.id, " ", result.attempt.verdict, " (background)\n")
    end
    assert(run.steps[auction].verdict == "pass")
    R.feed(R.step)
    assert(R.App.AutoSettle())
end

return {
    action = { ["st.f1.1"] = version, ["st.p1.1"] = version },
    versionAtLeast = function(ctx, minimum)
        local actual = ctx.entry("version")
        return type(actual) == "number" and actual >= minimum
    end,
}
