local root = debug.getinfo(1, "S").source:match("^@(.+)/tests/hypr/test_omarchy_overlay%.lua$") or "."
package.path = root .. "/hypr/?.lua;" .. package.path

local tmp = os.tmpname()
os.remove(tmp)
os.execute("mkdir -p " .. tmp .. "/omarchy/default/hypr " .. tmp .. "/cfg/hypr")

local calls = {}
_G._overlay_calls = calls

local boot = assert(io.open(tmp .. "/omarchy/default/hypr/bootstrap.lua", "w"))
boot:write('table.insert(_G._overlay_calls, "bootstrap")\n')
boot:write('package.preload["default.hypr.omarchy"] = function() table.insert(_G._overlay_calls, "base:" .. tostring(_G.omarchy_default_bindings) .. ":" .. tostring(_G.omarchy_default_gestures)); return true end\n')
boot:close()

for _, name in ipairs({ "monitors.lua", "input.lua", "looknfeel.lua" }) do
    local f = assert(io.open(tmp .. "/cfg/hypr/" .. name, "w"))
    f:write('table.insert(_G._overlay_calls, "user:" .. "' .. name .. '")\n')
    f:close()
end

local orig_getenv = os.getenv
os.getenv = function(k)
    if k == "KUWAI_PLATFORM" then return "omarchy" end
    if k == "KUWAI_PLATFORM_MARKER" then return tmp .. "/omarchy/default/hypr/bootstrap.lua" end
    if k == "XDG_CONFIG_HOME" then return tmp .. "/cfg" end
    return orig_getenv(k)
end
_G.hl = { env = function() end, on = function() end }

local M = require("kuwai.omarchy")
assert(M.active == true, "expected omarchy active")
assert(M.loaded_base == true, "expected default.hypr.omarchy loaded")
assert(_G.omarchy_default_bindings == false, "expected default bindings disabled")
assert(_G.omarchy_default_gestures == false, "expected default gestures disabled")
local loaded = M.load_user_overrides()
assert(#loaded == 3, "expected all 3 user override files loaded")
assert(calls[1] == "bootstrap", "bootstrap must run first")
assert(calls[2] == "base:false:false", "base must see bindings & gestures disabled")
assert(calls[3] == "user:monitors.lua", "monitors override must load")
assert(calls[4] == "user:input.lua", "input override must load")
assert(calls[5] == "user:looknfeel.lua", "looknfeel override must load")

os.getenv = orig_getenv
os.execute("rm -rf " .. tmp)
print("ok: omarchy drop-in overlay loads bootstrap, base, and user overrides in order")
