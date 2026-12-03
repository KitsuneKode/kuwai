package.path = 'hypr/?.lua;hypr/?/init.lua;' .. package.path
local tmp = os.tmpname()
os.remove(tmp)
os.execute('mkdir -p ' .. tmp)
local real_getenv = os.getenv
local function load(files, mode, instance, state)
    local env = {}
    _G.hl = { env = function(k, v) env[k] = v end }
    os.getenv = function(k)
        if k == 'HYPRLAND_INSTANCE_SIGNATURE' then return instance end
        if k == 'KUWAI_GPU' then return nil end
        return real_getenv(k)
    end
    local st = state or {}
    st.gpu = mode
    package.loaded['kuwai.core'] = {
        state = st, config = function() end, runtime = tmp,
        read_line = function(p) return files[p] end,
        read = function(p)
            local f = io.open(p)
            if not f then return nil end
            local s = f:read('a')
            f:close()
            return s
        end,
        exists = function(p) return files[p] ~= nil or p:find('nvidia_drv_video') ~= nil end,
    }
    local real_print = print
    print = function() end
    local G = dofile('hypr/kuwai/gpu.lua')
    print = real_print
    os.getenv = real_getenv
    return G, env
end
local function pick(files, mode)
    local G, env = load(files, mode)
    return G.primary, env
end
local function machine(t)
    local f = {
        ['/sys/class/drm/card0/device/vendor'] = '0x10de',
        ['/sys/class/drm/card1/device/vendor'] = '0x8086',
        ['/sys/class/drm/card1-eDP-1/status'] = 'connected',
        ['/sys/class/power_supply/ACAD/online'] = t.ac and '1' or '0',
        ['/proc/uptime'] = tostring(t.up or 3600) .. ' 1000.0',
    }
    if t.external then f['/sys/class/drm/card0-DP-3/status'] = 'connected' end
    return f
end
assert(pick(machine{ ac = true, up = 3600 }) == 'intel', 'laptop screen alone on AC: Intel renders the screen it drives')
assert(pick(machine{ ac = false }) == 'intel', 'on battery: Intel')
assert(pick(machine{ external = true }) == 'nvidia', 'a screen on NVIDIA: NVIDIA renders')
assert(pick(machine{ ac = true, up = 20 }) == 'nvidia', 'just booted on AC: NVIDIA, the dock screen may not have answered yet')
assert(pick(machine{ ac = true, up = 3600 }, 'nvidia') == 'nvidia', 'KUWAI_GPU/state nvidia still wins')
local _, env = pick(machine{ ac = true, up = 3600 })
assert(env.AQ_DRM_DEVICES == '/dev/dri/card1:/dev/dri/card0', 'Intel first in AQ_DRM_DEVICES')

assert(load(machine{ ac = true, external = true }).profile == 'docked', 'AC and the external screen: Docked')
assert(load(machine{ ac = false, external = true }).profile == 'docked', 'the external screen on battery still needs NVIDIA: Docked')
assert(load(machine{ ac = true, up = 3600 }).profile == 'balanced', 'plugged in, laptop screen only: Balanced')
assert(load(machine{ ac = false }).profile == 'battery', 'unplugged: Battery')
assert(load(machine{ ac = true, external = true }, 'intel').profile == 'balanced', 'Intel by choice on AC: Balanced, even docked')

local G1, env1 = load(machine{ ac = true, external = true }, nil, 'sig-a')
assert(G1.primary == 'nvidia' and env1.KUWAI_GPU_PROFILE == 'docked', 'first load of a session: docked')
assert(env1.__GL_4718a5 == '0', 'NVIDIA present: its explicit-sync profiler (the leak) is off')
assert(env1.__GL_SHADER_DISK_CACHE_SIZE == '10737418240', 'NVIDIA present: 10 GiB shader cache avoids eviction stutters')
assert(env1.__GL_SHADER_DISK_CACHE_SKIP_CLEANUP == '1', 'NVIDIA present: shader cache cleanup skipped')
local G2 = load(machine{ ac = false }, nil, 'sig-a')
assert(G2.primary == 'nvidia' and G2.profile == 'docked', 'a config reload in the same session keeps the renderer Hyprland really uses')
local G3 = load(machine{ ac = false }, nil, 'sig-b')
assert(G3.primary == 'intel' and G3.profile == 'battery', 'a new session decides again')
local f = io.open(tmp .. '/kuwai-gpu')
local text = f:read('a')
f:close()
assert(text:find('instance=sig%-b') and text:find('profile=battery') and text:find('primary=intel'), 'the session file names the session, its renderer and its profile')
local _, env4 = load(machine{ ac = true, external = true }, nil, 'sig-c', { gpu_leakfix = 'off' })
assert(env4.__GL_4718a5 == nil, 'kuwai state gpu_leakfix=off leaves the driver default')
os.execute('rm -rf ' .. tmp)
print('gpu pick fixtures pass')
