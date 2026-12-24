package.path = 'hypr/?.lua;hypr/?/init.lua;' .. package.path

local real_getenv = os.getenv
local function core_with_home(home)
    os.getenv = function(k) if k == 'HOME' then return home end return real_getenv(k) end
    _G.hl = setmetatable({ on = function() end }, { __index = function() return function() end end })
    package.loaded['kuwai.core'] = nil
    local K = dofile('hypr/kuwai/core.lua')
    os.getenv = real_getenv
    return K
end

local tmp = os.tmpname()
os.remove(tmp)
assert(os.execute('mkdir -p ' .. tmp .. '/without ' .. tmp .. '/with/.local/lib/hyde'))
local f = assert(io.open(tmp .. '/with/.local/lib/hyde/globalcontrol.sh', 'w'))
f:write('# HyDE\n')
f:close()

local without = core_with_home(tmp .. '/without')
assert(without.hyde == false, 'no HyDE: K.hyde must be false')
assert(without.hyde_lib == tmp .. '/without/.local/lib/hyde')
local with = core_with_home(tmp .. '/with')
assert(with.hyde == true, 'HyDE installed: K.hyde must be true')

local function bridge(hyde, rofi_binds, hyde_shell, saved)
    local execs, binds, starts = {}, {}, {}
    local apps = {}
    local F = { defaults = {}, describe = {} }
    _G.hl = {
        on = function(event, fn) starts[#starts + 1] = event; fn() end,
        exec_cmd = function(cmd) execs[#execs + 1] = cmd end,
        dsp = { global = function(name) return name end },
    }
    package.loaded['kuwai.core'] = {
        home = '/fixture', hyde = hyde, hyde_lib = '/fixture/.local/lib/hyde', apps = apps, F = F,
        has = function(cmd) return hyde_shell and cmd == 'hyde-shell' end,
        saved_walls = function() return saved == true end,
        feature = function(name) return name == 'hyde_rofi_binds' and rofi_binds == true end,
        bind = function(keys, what) binds[#binds + 1] = keys .. ' ' .. what end,
        group = function() end,
    }
    dofile('hypr/kuwai/hyde.lua')
    return execs, binds, starts, apps, F
end
local execs, binds, starts, _, F = bridge(false, true)
assert(#execs == 0 and #binds == 0 and #starts == 0, 'no HyDE: the bridge must add nothing')
assert(F.defaults.hyde_rofi_binds == nil, 'no HyDE: no rofi feature in the list')
local apps
execs, binds, starts, apps, F = bridge(true, false, true)
assert(F.defaults.hyde_rofi_binds == false and F.describe.hyde_rofi_binds, 'HyDE: the rofi pickers are an opt-in feature, off')
assert(#binds == 0, 'HyDE without the opt-in: none of its rofi pickers are bound')
assert(apps.monitor == nil, "HyDE: its system monitor script never replaces kuwai's monitor app")
local wall = false
for _, c in ipairs(execs) do if c:find('/fixture/.local/lib/hyde/wallpaper.sh', 1, true) then wall = true end end
assert(wall, "HyDE: its wallpaper starts from HyDE's own folder")
execs = bridge(true, false, true, true)
for _, c in ipairs(execs) do
    assert(not c:find('wallpaper.sh', 1, true), 'HyDE with saved kuwai wallpapers: wallpaper.sh --global never stomps them')
end
execs, binds = bridge(true, true)
for _, keys in ipairs({ 'SUPER + SHIFT + A', 'SUPER + SHIFT + R', 'SUPER + SHIFT + U', 'SUPER + SHIFT + G' }) do
    local found = false
    for _, b in ipairs(binds) do if b:sub(1, #keys + 1) == keys .. ' ' then found = true end end
    assert(found, 'HyDE with hyde_rofi_binds: ' .. keys .. ' is bound')
end
for _, b in ipairs(binds) do
    assert(b:sub(1, 18) ~= 'SUPER + SHIFT + E ', 'Super+Shift+E is kuwai\'s file finder, never HyDE\'s rofi')
end

local native_binds = {}
_G.hl = {
    dsp = {
        global = function(name) return 'global:' .. name end,
        window = setmetatable({}, { __index = function() return function() return '' end end }),
        group = setmetatable({}, { __index = function() return function() return '' end end }),
        workspace = setmetatable({}, { __index = function() return function() return '' end end }),
        focus = function() return '' end,
        layout = function() return '' end,
        dpms = function() return '' end,
    },
    exec_cmd = function() end,
    dispatch = function() end,
    get_active_window = function() return nil end,
}
package.loaded['kuwai.core'] = {
    home = '/fixture', bin = '/fixture/bin', hyde = false, hyde_lib = '/fixture/.local/lib/hyde', apps = {},
    has = function() return false end,
    exists = function() return false end,
    feature = function() return false end,
    get = function() return 'us' end,
    q = function(s) return "'" .. s .. "'" end,
    bind = function(keys, _, act) native_binds[keys] = act end,
    group = function() end,
}
package.loaded['kuwai.actions'] = setmetatable({}, { __index = function() return function() return '' end end })
package.loaded['kuwai.workspaces'] = setmetatable({}, { __index = function() return function() return '' end end })
dofile('hypr/kuwai/binds.lua')
assert(native_binds['SUPER + comma'] == 'global:kuwai:emoji', 'no HyDE: emoji bind still exists')
assert(native_binds['SUPER + period'] == 'global:kuwai:glyphs', 'no HyDE: glyphs bind still exists')
assert(native_binds['SUPER + ALT + SHIFT + I'] == 'global:kuwai:island-tuck', 'no HyDE: island-tuck bind still exists')
assert(native_binds['SUPER + CTRL + ALT + I'] == 'global:kuwai:island-style', 'no HyDE: island-style bind still exists')
assert(native_binds['SUPER + SHIFT + E'] == 'global:kuwai:kura', 'Super+Shift+E opens Shiori, HyDE or not')
assert(native_binds['SUPER + CTRL + SHIFT + T'] == nil, 'the second Reaper OCR key is gone (Super+Shift+Alt+K stays)')
assert(native_binds['SUPER + SHIFT + ALT + K'] ~= nil, 'Reaper OCR keeps its key')

os.execute('rm -rf ' .. tmp)
print('test_hyde: ok')
