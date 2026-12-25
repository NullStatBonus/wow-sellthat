-- Types for a SellThat Companion plugin, API 1. Copy what you need into source.lua.

export type Market = {
    flavor: "forever",
    region: "us" | "eu",
    ruleset: "pve" | "pvp" | "rp" | "rppvp",
    faction: "alliance" | "horde" | "neutral",
}

export type Host = {
    -- A JSON null in a reply. Lua treats it as true, so compare with it.
    null: any,
    -- Unix seconds.
    now: number,
    -- https GET to a host in plugin.json. Raises an error when it fails.
    get_json: (url: string, query: { [string]: string | number }?) -> any,
    -- One row for one item and one day. Prices are copper for one item. Time is Unix seconds.
    emit: (
        item_id: number,
        time: number,
        lowest: number?,
        market_value: number?,
        median: number?,
        quantity: number?,
        sold_per_day: number?
    ) -> (),
}

export type Result = { label: string?, warning: string? }

export type Source = { fetch: (market: Market, host: Host) -> Result? }

return {}
