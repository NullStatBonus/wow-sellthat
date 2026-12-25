-- Pure-Lua Market-Reset Feasibility Calculator (ST-022).
-- Thin wrapper around ns.Rules.ResetProjection (spec "Market reset projection").
local _, ns = ...
local R = ns.Rules
local Reset = {}
ns.Reset = Reset

function Reset.Evaluate(listings, opts)
    return (R.ResetProjection(listings, opts))
end
