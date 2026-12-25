-- Pure one-button action queue dispatcher (ST-007): selects the single next highest-value manual action for the
-- player's current station (Mailbox or Auction House). Pure Lua; execution always requires a hardware event.
local _, ns = ...
local Q = {}
ns.ActionQueue = Q

-- ctx = { atMail = bool, mailNext = entry|nil, atMerchant = bool, merchantNext = entry|nil,
--         atAH = bool, cancelNext = entry|nil, sellNext = row|nil, buyNext = row|nil }
-- Priority:
--   1. At Mailbox: collect next AH mail (sales/purchases/expired).
--   2. At Merchant: sell next tagged AH-to-Vendor flip stack (or opt-in vendor-better bag stack).
--   3. At Auction House: cancel next profitable undercut -> stage next qualifying bag stack -> search next planned flip.
-- Returns { kind = "mail"|"vendor"|"cancel"|"sell"|"buy", entry = ... } or nil.
function Q.Next(ctx)
    if type(ctx) ~= "table" then return nil end
    if ctx.atMail and ctx.mailNext then
        return { kind = "mail", entry = ctx.mailNext }
    end
    if ctx.atMerchant and ctx.merchantNext then
        return { kind = "vendor", entry = ctx.merchantNext }
    end
    if ctx.atAH then
        if ctx.cancelNext then return { kind = "cancel", entry = ctx.cancelNext } end
        if ctx.sellNext then return { kind = "sell", entry = ctx.sellNext } end
        if ctx.buyNext then return { kind = "buy", entry = ctx.buyNext } end
    end
    return nil
end
