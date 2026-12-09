package.path = 'hypr/?.lua;hypr/?/init.lua;' .. package.path

local real_getenv = os.getenv
local function with_env(vars, fn)
    os.getenv = function(k) if vars[k] ~= nil then return vars[k] or nil end return real_getenv(k) end
    local ok, res = pcall(fn)
    os.getenv = real_getenv
    assert(ok, res)
    return res
end

local function core(vars)
    return with_env(vars, function()
        _G.hl = setmetatable({ on = function() end }, { __index = function() return function() end end })
        package.loaded['kuwai.core'] = nil
        return dofile('hypr/kuwai/core.lua')
    end)
end

local tmp = os.tmpname()
os.remove(tmp)
assert(os.execute('mkdir -p ' .. tmp))
local marker = tmp .. '/bootstrap.lua'
local f = assert(io.open(marker, 'w'))
f:write('-- fixture\n')
f:close()

assert(core({ KUWAI_PLATFORM = false, OMARCHY_PATH = false, KUWAI_PLATFORM_MARKER = marker }).platform == 'arch', 'no OMARCHY_PATH: arch')
assert(core({ KUWAI_PLATFORM = false, OMARCHY_PATH = '/usr/share/omarchy', KUWAI_PLATFORM_MARKER = tmp .. '/missing.lua' }).platform == 'arch', 'no bootstrap file: arch')
assert(core({ KUWAI_PLATFORM = false, OMARCHY_PATH = '/usr/share/omarchy', KUWAI_PLATFORM_MARKER = marker }).platform == 'omarchy', 'both: omarchy')
assert(core({ KUWAI_PLATFORM = 'arch', OMARCHY_PATH = '/usr/share/omarchy', KUWAI_PLATFORM_MARKER = marker }).platform == 'arch', 'forced arch wins')
assert(core({ KUWAI_PLATFORM = 'bogus', OMARCHY_PATH = false, KUWAI_PLATFORM_MARKER = marker }).platform == 'arch', 'an unknown forced value is ignored')
local K = core({})
assert(K.detect_platform(function() return true end, function(k) return k == 'OMARCHY_PATH' and '/x' or nil end) == 'omarchy')
assert(K.detect_platform(function() return true end, function() return nil end) == 'arch')
assert(K.detect_platform(function() return false end, function(k) return k == 'OMARCHY_PATH' and '/x' or nil end) == 'arch')

local function adapter(platform, gpu, gsk)
    local envs = {}
    _G.omarchy_default_bindings, _G.omarchy_default_gestures = nil, nil
    _G.hl = { env = function(k, v) envs[k] = v end }
    package.loaded['kuwai.core'] = { platform = platform, gpu = gpu }
    local M = with_env({ GSK_RENDERER = gsk or false }, function() return dofile('hypr/kuwai/omarchy.lua') end)
    return M, envs
end

local M, envs = adapter('arch', { nvidia = { vendor = 'nvidia' } })
assert(M.active == false and _G.omarchy_default_bindings == nil and _G.omarchy_default_gestures == nil, 'arch: the adapter does nothing')
assert(next(envs) == nil, 'arch: no env')

M, envs = adapter('omarchy', { nvidia = { vendor = 'nvidia' } })
assert(M.active and _G.omarchy_default_bindings == false and _G.omarchy_default_gestures == false, 'omarchy: its default binds and gestures are off')
assert(envs.GSK_RENDERER == 'gl', 'omarchy + NVIDIA: GTK4 renders with GL')
assert(envs.AQ_DRM_DEVICES == nil and envs.LIBVA_DRIVER_NAME == nil, 'gpu.lua stays the owner of the NVIDIA env')

M, envs = adapter('omarchy', { nvidia = nil })
assert(envs.GSK_RENDERER == nil, 'omarchy without NVIDIA: GSK untouched')
M, envs = adapter('omarchy', { nvidia = { vendor = 'nvidia' } }, 'vulkan')
assert(envs.GSK_RENDERER == nil, "omarchy: the user's GSK_RENDERER is kept")

local function startup(platform)
    local execs = {}
    _G.KUWAI_ROOT = '/fixture'
    _G.hl = {
        on = function(_, fn) fn() end,
        exec_cmd = function(cmd) execs[#execs + 1] = cmd end,
    }
    package.loaded['kuwai.core'] = {
        platform = platform, bin = '/fixture/bin', hyde = true, cursor = { theme = 't', size = 24 }, saved_walls = function() return false end,
        exists = function() return false end, has = function() return false end, read = function() return nil end,
        q = function(s) return "'" .. s .. "'" end,
    }
    dofile('hypr/kuwai/startup.lua')
    for _, c in ipairs(execs) do
        if c:find('/greeter/sync', 1, true) then return true end
    end
    return false
end
assert(startup('arch') == true, 'arch: the login screen is kept in sync')
assert(startup('omarchy') == false, "omarchy: its own login screen; kuwai's greeter sync never runs")

os.execute('rm -rf ' .. tmp)
print('ok test_platform')
