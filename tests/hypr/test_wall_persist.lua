package.path = 'hypr/?.lua;hypr/?/init.lua;' .. package.path

local tmp = os.tmpname()
os.remove(tmp)
assert(os.execute('mkdir -p ' .. tmp .. '/state/kuwai ' .. tmp .. '/home'))

local real_getenv = os.getenv
os.getenv = function(k)
    if k == 'HOME' then return tmp .. '/home' end
    if k == 'XDG_STATE_HOME' then return tmp .. '/state' end
    return real_getenv(k)
end
_G.hl = setmetatable({ on = function() end }, { __index = function() return function() end end })
package.loaded['kuwai.core'] = nil
local K = dofile('hypr/kuwai/core.lua')
os.getenv = real_getenv

local function write(text)
    local f = assert(io.open(tmp .. '/state/kuwai/wallpapers.json', 'w'))
    f:write(text)
    f:close()
end

assert(K.saved_walls() == false, 'no wallpapers.json: nothing saved')
write('{\n  "schema": 1,\n  "default": "",\n  "screens": {}\n}\n')
assert(K.saved_walls() == false, 'empty default and screens: nothing saved')
write('{\n  "schema": 1,\n  "default": "/w/a.png",\n  "screens": {}\n}\n')
assert(K.saved_walls() == true, 'a saved default counts')
write('{\n  "schema": 1,\n  "default": "",\n  "screens": {\n    "Acer XV272U": "/w/b.png"\n  }\n}\n')
assert(K.saved_walls() == true, 'a saved screen counts')

local function startup(hyde, saved)
    local execs = {}
    local orig = os.getenv
    os.getenv = function(k) if k == 'KUWAI_SANDBOX_SESSION' then return nil end return orig(k) end
    _G.KUWAI_ROOT = '/fixture'
    _G.hl = {
        on = function(_, fn) fn() end,
        exec_cmd = function(cmd) execs[#execs + 1] = cmd end,
    }
    package.loaded['kuwai.core'] = {
        platform = 'arch', bin = '/fixture/bin', hyde = hyde, cursor = { theme = 't', size = 24 },
        exists = function() return false end, has = function() return false end, read = function() return nil end,
        q = function(s) return "'" .. s .. "'" end,
        saved_walls = function() return saved end,
    }
    local real_print = print
    print = function() end
    dofile('hypr/kuwai/startup.lua')
    print = real_print
    os.getenv = orig
    local restore, fonts = false, false
    for _, c in ipairs(execs) do
        if c == '/fixture/bin/kuwai-wall restore' then restore = true end
        if c:find('kuwai-fonts', 1, true) then fonts = true end
    end
    return restore, fonts
end

local restore, fonts = startup(false, false)
assert(restore and fonts, 'standalone: kuwai-wall restore and fonts run at login')
restore, fonts = startup(true, true)
assert(restore, 'HyDE with saved wallpapers: kuwai-wall restore brings back every screen')
assert(not fonts, 'HyDE: fonts stay HyDE\'s')
restore = startup(true, false)
assert(not restore, 'HyDE without saved wallpapers: HyDE starts its own wallpaper')

os.execute('rm -rf ' .. tmp)
print('test_wall_persist: ok')
