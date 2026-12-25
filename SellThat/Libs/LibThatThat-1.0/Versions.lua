local _, ns = ...
ns.LibThatThatPins = {
    {major="LibThatThat-1.0", minor=20, sha256="517cb28f823a4c9cbe41143477a0baf42ac516fd7bcdf32bcf44358af1716a6d", revision="b24279a64ba6f6690e9a47c4b396b2594da79d22"},
}
-- Look up the current provider at use time, including after a LibStub upgrade.
function ns.LTTProvider(minimum, ...)
    local stub = _G.LibStub
    if type(stub) ~= "table" then return nil, "missing" end
    local ok, lib, minor = pcall(stub.GetLibrary, stub, "LibThatThat-1.0", true)
    if not ok or type(lib) ~= "table" or type(minor) ~= "number" then return nil, "missing" end
    if minor < minimum then return nil, "older" end
    for i = 1, select("#", ...) do
        local method = select(i, ...)
        if type(lib[method]) ~= "function" then return nil, method end
    end
    return lib, minor
end
