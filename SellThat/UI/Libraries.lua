-- Only the packaged bytes have known provenance. LibStub reports active minors.
local _, ns = ...
local A = ns.Adapter
local B = {}
ns.Libraries = B

function B.Get(major, minimum, ...)
    if major == "LibThatThat-1.0" and type(ns.LTTProvider) == "function" then
        local lib, minor = ns.LTTProvider(minimum or 0, ...)
        if lib then return lib, minor end
        return
    end
    local lib, minor = A.Method(A.Resolve("LibStub"), "GetLibrary", major, true)
    if type(lib) == "table" and type(minor) == "number" then return lib, minor end
end

function B.Provider(minimum, name)
    local lib, minor = B.Get("LibThatThat-1.0", minimum, name)
    if lib and minor >= minimum and type(lib[name]) == "function" then return lib end
end

function B.Call(name, ...)
    local lib = B.Provider(3, name)
    if lib then
        local ok, value, detail = pcall(lib[name], ...)
        if ok then return value, detail end
    end
end

-- The shared glyphs came late in minor 21. The active copy can come from another addon, so ask for the function.
function B.Glyphs() return B.Provider(21,"NewTitleControls") ~= nil end
-- An older copy refuses a style that it does not know.
function B.CloseStyle() return B.Glyphs() and "glyph" or nil end

-- Reserve header and footer once. The keyed NewList owns the only scrollbar.
function B.Companion(host, options)
    if not B.Provider(17,"NewCompanionWindow") then return end
    local panel=B.Widget("NewCompanionWindow","Open Close Refresh SetBackground",host,options)
    if not panel then return end
    if panel.content and panel.header and panel.detail then return panel end
    panel.Close()
end

function B.Rows()
    local shared = B.Call("LibraryVersions", ns.LibThatThatPins)
    if type(shared) == "table" and #shared == #ns.LibThatThatPins then return shared end
    local rows = {}
    for i, pin in ipairs(ns.LibThatThatPins or {}) do
        local _, active = B.Get(pin.major)
        local status = not active and "missing" or active == pin.minor and "matching"
            or active > pin.minor and "newer" or "older"
        rows[i] = { major = pin.major, embedded = pin.minor, active = active, status = status,
            revision = pin.revision, sha256 = pin.sha256 }
    end
    return rows
end

function B.Report()
    local lines = { ("SellThat %s"):format(A.Version() or "unknown") }
    local shared = B.Call("VersionReport", ns.LibThatThatPins)
    if type(shared) == "string" and shared ~= "" then
        -- Keep existing support exports explicit about embedded provenance.
        return lines[1] .. "\n" .. shared:gsub(" source=", " embeddedRevision="):gsub(" sha256=", " embeddedSHA256=")
    end
    for _, row in ipairs(B.Rows()) do
        lines[#lines + 1] = ("%s embedded=%d active=%s status=%s embeddedRevision=%s embeddedSHA256=%s activeSource=unknown"):format(
            row.major, row.embedded, row.active or "unknown", row.status, row.revision or "unknown", row.sha256 or "unknown")
    end
    return table.concat(lines, "\n")
end

-- Fail closed if another addon registered an incompatible provider.
function B.Widget(name, methods, ...)
    local lib = B.Provider(17, name)
    if not lib then return end
    local ok, v = pcall(lib[name], ...)
    if not ok or type(v) ~= "table" or not v.frame then return end
    for method in methods:gmatch("%w+") do
        if type(v[method]) ~= "function" then A.Method(v.frame, "Hide"); return end
    end
    return v
end
