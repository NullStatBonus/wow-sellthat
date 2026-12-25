-- Shared test helpers. Usage in a test file:
--   package.path = "tests/?.lua;" .. package.path
--   local H = require("harness"); local eq = H.eq
--   ... eq(actual, expected, "what is checked") ...
--   H.done()
local H = { n = 0, ROOT = os.getenv("ADDON_DIR") or "SellThat" }

function H.eq(actual, expected, msg)
    H.n = H.n + 1
    if actual ~= expected then
        error(("%s: expected %s, got %s"):format(msg, tostring(expected), tostring(actual)), 2)
    end
end

-- Last line of a passing test: the runner shows it.
function H.done(extra)
    print(("ok (%d checks%s)"):format(H.n, extra and (", " .. extra) or ""))
end

-- Load an addon file the way the game does: (addonName, ns) as varargs.
function H.load(path, ns)
    assert(loadfile(H.ROOT .. "/" .. path))("SellThat", ns)
    return ns
end

-- Preserve readable amounts in exact UI expectations, including zero units.
function H.coins(text)
    local names = {g="Gold", s="Silver", c="Copper"}
    return (text:gsub("(%d+)([gsc])%f[%W]", function(amount, unit)
        return amount .. "|TInterface\\MoneyFrame\\UI-" .. names[unit] .. "Icon:12:12|t"
    end))
end

return H
