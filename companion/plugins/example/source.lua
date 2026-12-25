-- Example only. example.invalid never works. Try it with:
-- sellthat-companion plugins check plugins/example --replay plugins/example/recordings
local source = {}

function source.fetch(market, host)
    local reply = host.get_json("https://example.invalid/prices", {
        region = market.region,
        ruleset = market.ruleset,
        faction = market.faction,
    })
    for _, item in ipairs(reply.items) do
        for _, day in ipairs(item.days) do
            -- A JSON null is host.null, not nil.
            local quantity = day.quantity
            if quantity == host.null then quantity = nil end
            host.emit(item.id, day.time, day.lowest, day.market_value, nil, quantity, day.sold_per_day)
        end
    end
    return { label = reply.label }
end

return source
