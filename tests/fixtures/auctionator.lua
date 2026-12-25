-- Shared Auctionator mock for ct tests (docs/guardrails.md G4.3). Encodes today's ASSUMPTIONS about
-- Auctionator (docs/contracts.md); a probe replaces them. Returns a handle that counts what the addon read,
-- so a test can assert that the path it claims to test ran.
-- opts: prices = { [id] = copper }, ages = { [id] = days }, universe = { id, ... } (Database.db keys),
--       dbUpdate = true to provide RegisterForDBUpdate,
--       merchantBuy = copper | function(id): what GetVendorPriceByItemID returns. The real API returns Auctionator's cache of
--       MERCHANT BUY prices (not what a vendor pays), so the default is far above any AH price; SellThat must never read it.
--       onVendor = function(id) called on every GetVendorPriceByItemID read (reads.vendor counts them).
return function(opts)
    local h = { lists = {}, reads = { price = 0, age = 0, vendor = 0 }, dbUpdate = {} }
    local db = {}
    for _, id in ipairs(opts.universe or {}) do db[tostring(id)] = {} end
    local v1 = {
        GetAuctionPriceByItemID = function(_, id) h.reads.price = h.reads.price + 1; return opts.prices[id] end,
        GetAuctionAgeByItemID = function(_, id) h.reads.age = h.reads.age + 1; return (opts.ages or {})[id] end,
        GetVendorPriceByItemID = function(_, id)
            h.reads.vendor = h.reads.vendor + 1
            if opts.onVendor then opts.onVendor(id) end
            if type(opts.merchantBuy) == "function" then return opts.merchantBuy(id) end
            return opts.merchantBuy or 200000
        end,
        ConvertToSearchString = function(_, term) return term.searchString .. "|" .. tostring(term.quantity) end,
        CreateShoppingList = function(_, name, searches) h.lists[name] = searches end,
    }
    if opts.dbUpdate then
        v1.RegisterForDBUpdate = function(_, fn) h.dbUpdate[#h.dbUpdate + 1] = fn end
    end
    Auctionator = { API = { v1 = v1 }, Database = { db = db } }
    -- Auctionator finished a scan: call every registered DB-update callback.
    function h.scanDone() for _, fn in ipairs(h.dbUpdate) do fn() end end
    return h
end
