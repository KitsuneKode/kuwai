local root = debug.getinfo(1, "S").source:match("^@(.+)/tests/hypr/test_omarchy_user_files%.lua$") or "."
package.path = root .. "/hypr/?.lua;" .. package.path

local tmp = os.tmpname()
os.remove(tmp)
local function put(path, text)
    os.execute("mkdir -p '" .. (tmp .. "/" .. path):match("^(.+)/") .. "'")
    local f = assert(io.open(tmp .. "/" .. path, "w"))
    f:write(text)
    f:close()
end

put("omarchy/default/hypr/bootstrap.lua", 'package.path = "' .. tmp .. '/omarchy/?.lua;" .. package.path\n')
put("omarchy/default/hypr/omarchy.lua", [[
o = {}
function o.bind(keys, desc, act, opts)
    opts = opts or {}
    opts.description = desc
    if type(act) == "table" and act.menu then act = hl.dsp.global("omarchy:menu." .. act.menu) end
    if type(act) == "string" then act = hl.dsp.exec_cmd(act) end
    hl.bind(keys, act, opts)
end
function o.rebind(keys, ...) hl.unbind(keys) o.bind(keys, ...) end
function o.launch_on_start(cmd) hl.on("hyprland.start", function() hl.exec_cmd(cmd) end) end
require("default.hypr.monitor-workspaces")
return true
]])
put("omarchy/default/hypr/monitor-workspaces.lua", [[
hl.on("monitor.added", function() error("two workspace managers") end)
o.workspaces = { workspace_id = function() return 99 end, focus = function() error("theirs") end }
return o.workspaces
]])
put("omarchy/default/hypr/disabled-input-device.lua", 'return function(kind) hl.device({ name = kind, enabled = false }) end\n')
put("omarchy/default/hypr/bindings/utilities.lua", [[
o.bind("SUPER + CTRL + L", "Lock system", "omarchy-system-lock")
o.bind("SUPER + SPACE", "Omarchy menu", { menu = "root" })
o.bind("SUPER + W", "Not kuwai's", "x")
o.bind("SUPER + SHIFT + SPACE", "Toggle top bar", "omarchy-toggle-bar")
o.bind("switch:on:Lid Switch", nil, "omarchy-system-lid-close", { locked = true })
hl.on("layer.opened", function() error("no picker keys") end)
hl.bind("RETURN", hl.dsp.exec_cmd("x")):set_enabled(false)
]])
put("omarchy/default/hypr/bindings/applications.lua", [[
o.bind("SUPER + SHIFT + Q", "Calculator", "omacalc")
if _G.omarchy_preinstalled_bindings ~= false then o.bind("SUPER + SHIFT + D", "Docker", "docker") end
]])
put("cfg/kuwai/omarchy-hyprland.lua.bak", "-- omarchy_default_bindings = false\nomarchy_preinstalled_bindings = false\n")
put("cfg/hypr/monitors.lua", 'hl.monitor({ output = "DP-9", mode = "preferred" })\n')
put("cfg/hypr/bindings.lua", [[
o.bind("SUPER + T", "Notes", "my-notes")
o.rebind("SUPER + SHIFT + F", "Files", "flea")
hl.unbind("SUPER + G")
o.bind("SUPER + SPACE", "Omarchy menu", { menu = "root" })
o.bind("SUPER + 3", "Third", o.workspaces.focus(3))
hl.bind("mouse:274", function() end, { device = { inclusive = true, list = { "pad" } } })
]])
put("cfg/hypr/looknfeel.lua", 'error("a typo")\n')
put("cfg/hypr/autostart.lua", 'o.launch_on_start("my-service")\n')
put("state/omarchy/monitors/settings", "2560x1440@144.00\t0x0\t1.25\t1\tDell U2723QE\n\t\t2\tAcme Panel\n\t100x0\t\t\tTwin #2\n\t0x0\t\t\tTwin\n")

local real_getenv = os.getenv
os.getenv = function(k)
    return ({ HOME = tmp, XDG_CONFIG_HOME = tmp .. "/cfg", XDG_STATE_HOME = tmp .. "/state", XDG_DATA_HOME = tmp .. "/data",
        PATH = "/usr/bin", KUWAI_PLATFORM = "omarchy", KUWAI_PLATFORM_MARKER = tmp .. "/omarchy/default/hypr/bootstrap.lua" })[k]
end

local live, handlers, screens, devices, ran = {}, {}, {}, {}, {}
_G.hl = {
    env = function() end,
    on = function(name, fn) handlers[#handlers + 1] = { name = name, fn = fn } end,
    exec_cmd = function(cmd) ran[#ran + 1] = cmd end,
    dispatch = function(d) if type(d) == "function" then d() else ran[#ran + 1] = d.cmd or d.global end end,
    monitor = function(spec) screens[#screens + 1] = spec end,
    device = function(spec) devices[#devices + 1] = spec.name end,
    get_monitor = function(name) return { name = name } end,
    dsp = {
        exec_cmd = function(cmd) return { cmd = cmd } end,
        global = function(name) return { global = name } end,
        workspace = { move = function(t) return { cmd = "move " .. t.monitor } end },
    },
    define_submap = function(_, fn) fn() end,
    unbind = function(keys) for h in pairs(live) do if h.keys == keys then live[h] = nil end end end,
    bind = function(keys, act, opts)
        local h = { keys = keys, act = act, opts = opts or {} }
        live[h] = true
        h.remove = function() live[h] = nil end
        return h
    end,
}
local function bound(keys)
    local out = {}
    for h in pairs(live) do
        if h.keys == keys then out[#out + 1] = h end
    end
    return out
end
local function press(keys)
    ran = {}
    for _, h in ipairs(bound(keys)) do hl.dispatch(h.act) end
    return table.concat(ran, ",")
end

local K = require("kuwai.core")
local went
K.workspaces = { base = function() return 10 end, go = function(n, m) went = n .. (m and m.name or "") end, send = function() end }
local M = require("kuwai.omarchy")
assert(M.loaded_base, table.concat(K.errors, "\n"))
for _, h in ipairs(handlers) do assert(h.name ~= "monitor.added", "Omarchy's workspace manager must not run beside kuwai's") end

K.group("Apps")
K.bind("SUPER + T", "Terminal", "kitty")
K.bind("SUPER + SHIFT + F", "Browser", "firefox")
K.bind("SUPER + G", "Group", "group")
K.bind("SUPER + SPACE", "Search", "launcher")
K.bind("SUPER + W", "Close", "close")
K.bind("SUPER + CTRL + L", "Turn off the screens", "screens-off", { release = true, locked = true })
K.bind("mouse:274", "Middle", "middle")
local raw_bind = hl.bind

M.load_user_overrides()

assert(hl.bind == raw_bind, "the wrappers must go when the files are read")
assert(press("SUPER + T") == "my-notes", "a user's key replaces kuwai's: " .. press("SUPER + T"))
assert(press("SUPER + SHIFT + F") == "flea")
assert(#bound("SUPER + G") == 0 and not K.bind_desc[K.bind_id("SUPER + G")], "an unbound key does nothing and leaves the sheet")
assert(press("SUPER + SPACE") == "omarchy-menu toggle 'root'", "a menu key runs the command, not a shortcut nobody answers: " .. press("SUPER + SPACE"))
press("SUPER + 3")
assert(went == "3", "o.workspaces.focus goes to kuwai's workspace")
assert(o.workspaces.workspace_id({}, 4) == 14)
assert(press("SUPER + W") == "close", "every other key stays")
assert(#bound("mouse:274") == 2, "a bind for one device sits beside kuwai's")
assert(K.palette_index[K.bind_id("SUPER + T")].text == "Notes", "the user's key is on the shortcuts sheet")
assert(#K.conflicts == 0, table.concat(K.conflicts, "\n"))

assert(press("SUPER + CTRL + L") == "omarchy-system-lock", "the stock lock replaces screen-off, including the key release")
assert(press("SUPER + SHIFT + Q") == "omacalc")
assert(#bound("SUPER + SHIFT + D") == 0, "app keys the user had switched off stay off")
assert(#bound("SUPER + SHIFT + SPACE") == 0 and #bound("switch:on:Lid Switch") == 0 and #bound("RETURN") == 0, "a key with nothing to act on stays unbound")
assert(table.concat(M.spare, " ") == "SUPER + CTRL + L SUPER + SHIFT + Q", table.concat(M.spare, " "))
for _, h in ipairs(handlers) do assert(h.name ~= "layer.opened") end

assert(#K.errors == 1 and K.errors[1]:find("hypr/looknfeel.lua", 1, true) and K.errors[1]:find("a typo", 1, true), "a broken file is named")
assert(table.concat(M.user_overrides, " ") == "monitors.lua displays bindings.lua autostart.lua", table.concat(M.user_overrides, " "))

assert(screens[1].output == "DP-9" and #screens == 4)
local dell = screens[2]
assert(dell.output == "desc:Dell U2723QE" and dell.mode == "2560x1440@144.00" and dell.position == "0x0" and dell.scale == 1.25 and dell.transform == 1)
assert(screens[3].output == "desc:Acme Panel" and screens[3].mode == "preferred" and screens[3].scale == 2, "a line saved before rotation existed")
assert(screens[4].output == "desc:Twin" and screens[4].position == "auto", "two identical monitors are not put on one spot")
assert(table.concat(devices, " ") == "touchpad touchscreen")

ran = {}
for _, h in ipairs(handlers) do if h.name == "hyprland.start" then pcall(h.fn) end end
assert(table.concat(ran, ","):find("my-service", 1, true), "autostart.lua runs at login")

os.getenv = real_getenv
os.execute("rm -rf '" .. tmp .. "'")
print("ok: an Omarchy user's keys, displays and autostart are kept, and one workspace manager runs")
