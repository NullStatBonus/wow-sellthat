-- Real LibStub registration, with synthetic competing minors.
local function load(name, ns)
    assert(loadfile("SellThat/" .. name .. ".lua"))("SellThat", ns)
end

for _, order in ipairs({ "before", "after" }) do
    local ns = {}
    LibStub = nil
    load("Libs/LibStub/LibStub", ns)
    local major = "LibThatThat-1.0"
    if order == "before" then LibStub:NewLibrary(major, 21) end
    load("Libs/LibThatThat-1.0/LibThatThat-1.0", ns)
    load("Libs/LibThatThat-1.0/Versions", ns)
    load("Core/Adapter", ns)
    load("UI/Libraries", ns)
    local function observe()
        local row = ns.Libraries.Rows()[1]
        print(row.major, row.embedded, row.active or "-", row.status, row.revision, row.sha256)
    end
    observe()
    if order == "after" then
        LibStub:NewLibrary(major, 21)
        observe()
        LibStub.minors[major] = 2
        observe()
        LibStub.minors[major], LibStub.libs[major] = nil, nil
        observe()
    end
end
