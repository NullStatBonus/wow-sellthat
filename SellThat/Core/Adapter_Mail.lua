-- Mail reads for invoices (sales and purchases) and the hooks that fire when the player takes mail money or
-- items. Guarded; nil when a function is missing. Invoice field order is the client's own.
local _, ns = ...
local A = ns.Adapter

-- Pattern for a global mail subject such as "Auction expired: %s" ("%s" becomes a capture).
local function subjectPattern(globalName)
    local s = A.Resolve(globalName)
    if type(s) ~= "string" then return nil end
    return "^" .. s:gsub("[%^%$%(%)%.%[%]%*%+%-%?]", "%%%0"):gsub("%%s", "(.+)") .. "$"
end

-- Number of mails in the inbox (nil when the client cannot tell).
function A.InboxCount()
    local n = A.Call("GetInboxNumItems")
    return type(n) == "number" and n or nil
end

-- One mail: { index, kind = "sale" | "purchase" | "expired" | "cancelled" | nil, itemName, bid, buyout,
-- deposit, consignment, itemID, count, money (copper still attached), items (attachments), daysLeft }. count is
-- the invoice's own count when the client gives one; a seller invoice without it keeps count nil (its money is
-- not an item stack). nil when the index has no mail or the client gives nothing.
function A.InboxMail(index)
    local _, _, _, subject, money, cod, daysLeft, itemCount, _, _, _, canReply, isGM = A.Call("GetInboxHeaderInfo", index)
    if type(subject) ~= "string" then return nil, "unavailable" end
    local mail = { index = index, money = type(money) == "number" and money or nil,
        cod = type(cod) == "number" and cod or nil,
        items = type(itemCount) == "number" and itemCount or nil, daysLeft = type(daysLeft) == "number" and daysLeft or nil }
    local invoice, name, _, bid, buyout, deposit, consignment, _, _, _, invoiceCount = A.Call("GetInboxInvoiceInfo", index)
    mail.invoiceCount = type(invoiceCount) == "number" and invoiceCount > 0 and invoiceCount or nil
    if invoice == "seller" then
        mail.kind, mail.trusted = "sale", true
    elseif invoice == "buyer" then
        mail.kind, mail.trusted = "purchase", true
    else
        for kind, global in pairs({ expired = "AUCTION_EXPIRED_MAIL_SUBJECT", cancelled = "AUCTION_REMOVED_MAIL_SUBJECT" }) do
            local pattern = subjectPattern(global)
            local item = pattern and subject:match(pattern)
            if item then
                mail.kind, name = kind, item
                -- System/AH expired mail has no COD and cannot be replied to (or isGM); reject spoofed player mail.
                mail.trusted = (mail.cod == 0) and (canReply == false or isGM == true)
            end
        end
    end
    if not mail.kind then return nil end
    mail.itemName, mail.bid, mail.buyout, mail.deposit, mail.consignment = name, bid, buyout, deposit, consignment
    local itemName, second, _, count = A.Call("GetInboxItem", index, 1)
    mail.itemID = A.ItemIDFromLink(A.Call("GetInboxItemLink", index, 1)) or (type(second) == "number" and second or nil)
    if mail.invoiceCount then
        mail.count = mail.invoiceCount
    elseif mail.kind ~= "sale" then
        mail.count = type(count) == "number" and count or (type(itemCount) == "number" and itemCount or nil)
    end
    if mail.kind == "expired" or mail.kind == "cancelled" then
        mail.itemName = itemName or mail.itemName
    else
        mail.itemName = mail.itemName or itemName
    end
    return mail
end

-- Hooks the three ways a player takes mail contents: fn(kind, index) with kind "money" or "item".
-- Returns the number of functions hooked.
function A.HookMailTake(fn)
    local n = 0
    local function hook(name, kind)
        if A.HookGlobal(name, function(index) if type(index) == "number" then fn(kind, index) end end) then n = n + 1 end
    end
    hook("TakeInboxMoney", "money")
    hook("TakeInboxItem", "item")
    hook("AutoLootMailItem", "all")
    return n
end

-- True when the game's mailbox window is currently open.
function A.MailOpen()
    local f = A.Resolve("MailFrame")
    return type(f) == "table" and A.Method(f, "IsShown") == true
end

-- Requests collection of one auction house mail. MUST only be called from a player hardware-event click (ToS rule).
function A.CollectMail(index, kind)
    if type(index) ~= "number" or index < 1 then return false end
    if kind == "sale" then
        local fn = A.Resolve("TakeInboxMoney")
        if type(fn) == "function" then return (pcall(fn, index)) end
    end
    local auto = A.Resolve("AutoLootMailItem")
    if type(auto) == "function" then return (pcall(auto, index)) end
    local take = A.Resolve("TakeInboxItem")
    if type(take) == "function" then return (pcall(take, index, 1)) end
    return false
end
