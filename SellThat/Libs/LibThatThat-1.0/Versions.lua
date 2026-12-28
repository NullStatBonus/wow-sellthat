local _, ns = ...
ns.LibThatThatPins = {
    {major="LibThatThat-1.0", minor=21, sha256="dfe099cb028ce00de70d0a030cbb705d3908d2154b1603730e9826d5950b33a7", revision="2868f3500c24a45bf3325809611cee1a9c581f17"},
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
