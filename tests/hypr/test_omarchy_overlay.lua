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
    if k == "PATH" then return "/usr/share/omarchy/bin:/usr/bin:" .. tmp .. "/dev/bin/compat" end
    if k == "HOME" then return tmp end
    if k == "XDG_DATA_HOME" then return tmp .. "/data" end
    if k == "KUWAI_PLATFORM" then return "omarchy" end
    if k == "KUWAI_PLATFORM_MARKER" then return tmp .. "/omarchy/default/hypr/bootstrap.lua" end
    if k == "XDG_CONFIG_HOME" then return tmp .. "/cfg" end
    return orig_getenv(k)
end
local env = {}
_G.hl = { env = function(k, v) env[k] = v end, on = function() end }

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

local K = require("kuwai.core")
local compat = K.bin .. "/compat"
local function launcher()
    for dir in env.PATH:gmatch("[^:]+") do
        if dir == compat or dir == "/usr/bin" or dir == "/usr/share/omarchy/bin" then
            return dir .. "/omarchy-launch-shell"
        end
    end
end
K.platform_adapter = M
for _, bin in ipairs({ K.bin, tmp .. "/dev/bin" }) do
    K.bin = bin
    dofile(root .. "/hypr/kuwai/env.lua")
    assert(launcher() == compat .. "/omarchy-launch-shell", "overlay lost PATH precedence: " .. env.PATH)
end

os.getenv = orig_getenv
os.execute("rm -rf " .. tmp)
print("ok: omarchy drop-in overlay loads bootstrap, base, and user overrides in order")
