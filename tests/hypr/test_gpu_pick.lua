package.path = 'hypr/?.lua;hypr/?/init.lua;' .. package.path
local tmp = os.tmpname()
os.remove(tmp)
os.execute('mkdir -p ' .. tmp)
local real_getenv = os.getenv
local cleared = {}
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
        hardware_paths = function()
            local paths = {}
            for path in pairs(files) do
                local prefix = path:match('^(/sys/class/drm/card%d+)/device/vendor')
                    or path:match('^(/sys/class/drm/card%d+%-.-)/status')
                    or path:match('^(/sys/class/power_supply/.-)/online')
                    or path:match('^(/sys/class/power_supply/.-)/type')
                if prefix then table.insert(paths, prefix) end
            end
            return paths
        end,
        state = st, config = function() end, runtime = tmp,
        set_state = function(k, v) st[k] = v; cleared[#cleared + 1] = k end,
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
        ['/sys/class/power_supply/BAT9/type'] = 'Battery',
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
assert(env1.LIBVA_DRIVER_NAME == 'nvidia' and env1.MOZ_DISABLE_RDD_SANDBOX == '1' and env1.KUWAI_VIDEO_ROUTE == 'nvidia', 'NVIDIA primary exports VA-API and RDD sandbox bypass')
assert(env1.GBM_BACKEND == 'nvidia-drm' and env1.AQ_MGPU_NO_EXPLICIT == '1' and env1.AQ_FORCE_LINEAR_BLIT == '0', 'hybrid NVIDIA primary with iGPU output enables multi-GPU blit and sync safeguards')
assert(env1.__GL_4718a5 == '0', 'NVIDIA present: its explicit-sync profiler (the leak) is off')
assert(env1.__GL_SHADER_DISK_CACHE_SIZE == '10737418240', 'NVIDIA present: 10 GiB shader cache avoids eviction stutters')
assert(env1.__GL_SHADER_DISK_CACHE_SKIP_CLEANUP == '1', 'NVIDIA present: shader cache cleanup skipped')
local G2 = load(machine{ ac = false }, nil, 'sig-a')
assert(G2.primary == 'nvidia' and G2.profile == 'docked', 'a config reload in the same session keeps the renderer Hyprland really uses')
local intel_files = machine{ ac = false }
intel_files['/usr/lib/dri/iHD_drv_video.so'] = ''
local G3, env3 = load(intel_files, nil, 'sig-b')
assert(G3.primary == 'intel' and G3.profile == 'battery', 'a new session decides again')
assert(env3.LIBVA_DRIVER_NAME == 'iHD' and env3.MOZ_DISABLE_RDD_SANDBOX == nil and env3.KUWAI_VIDEO_ROUTE == 'intel', 'Intel primary exports iHD without RDD sandbox bypass')
local amd_files = {
    ['/sys/class/drm/card0/device/vendor'] = '0x1002',
    ['/usr/lib/dri/radeonsi_drv_video.so'] = '',
}
local G_amd, env_amd = load(amd_files, nil, 'sig-amd')
assert(G_amd.primary == 'amd' and env_amd.LIBVA_DRIVER_NAME == 'radeonsi' and env_amd.KUWAI_VIDEO_ROUTE == 'amd', 'AMD primary exports radeonsi')
local f = io.open(tmp .. '/kuwai-gpu')
local text = f:read('a')
f:close()
assert(text:find('instance=sig%-amd') and text:find('primary=amd'), 'the session file names the session, its renderer and its profile')
local _, env4 = load(machine{ ac = true, external = true }, nil, 'sig-c', { gpu_leakfix = 'off' })
assert(env4.__GL_4718a5 == nil, 'kuwai state gpu_leakfix=off leaves the driver default')

local reads = {}
local suspended_files = machine{ ac = false, external = true }
suspended_files['/sys/class/drm/card0/device/power/runtime_status'] = 'suspended'
suspended_files['/sys/class/drm/card0/device/power_state'] = 'D3cold'
local tracked_files = setmetatable({}, {
    __pairs = function() return pairs(suspended_files) end,
    __index = function(_, p)
        reads[p] = true
        return suspended_files[p]
    end,
})
local Gs = load(tracked_files, nil, 'sig-sus')
assert(Gs.primary == 'intel', 'suspended dGPU card is skipped and Intel renders')
assert(reads['/sys/class/drm/card0-DP-3/status'] == nil, 'suspended dGPU connectors are never probed')

local boot = machine{ ac = true, up = 18 }
boot['/sys/class/drm/card0/device/power/runtime_status'] = 'suspended'
assert(pick(boot) == 'intel', 'the early dock grace period never wakes a sleeping GPU')
assert(pick(boot, 'nvidia') == 'nvidia', 'explicit preference remains available')
local virtual = machine{ ac = true }
virtual['/sys/class/drm/card0-Virtual-1/status'] = 'connected'
assert(pick(virtual) == 'intel', 'a virtual connector is not a physical dock')
local desktop = {
    ['/sys/class/drm/card2/device/vendor'] = '0x1002',
    ['/sys/class/power_supply/USB0/online'] = '0',
}
assert(load(desktop).profile == 'balanced', 'an unused USB supply does not make a desktop a laptop on battery')

local function session_text()
    local fh = io.open(tmp .. '/kuwai-gpu')
    local t = fh:read('a')
    fh:close()
    return t
end
local Gw, envw = load(machine{ ac = true, external = true }, nil, 'sig-w')
assert(Gw.sync == 'workaround' and Gw.sync_source == 'default' and envw.KUWAI_GPU_SYNC == 'workaround', 'hybrid NVIDIA primary: the workaround stays the default')
assert(session_text():find('sync=workaround') and session_text():find('igpu_outputs=eDP%-1'), 'the session file records the sync path and what Intel drives')
local Gst, envst = load(machine{ ac = true, external = true }, nil, 'sig-st', { gpu_mgpu_fix = 'off' })
assert(Gst.sync == 'stock' and Gst.sync_source == 'state', 'gpu_mgpu_fix=off: stock Hyprland sync')
assert(envst.AQ_MGPU_NO_EXPLICIT == nil and envst.AQ_FORCE_LINEAR_BLIT == nil and envst.KUWAI_GPU_SYNC == 'stock', 'stock sync leaves both multi-GPU variables unset')
assert(envst.GBM_BACKEND == 'nvidia-drm' and envst.__GL_4718a5 == '0', 'stock sync changes nothing but the two multi-GPU variables')

cleared = {}
local trial_state = { gpu_sync_next = 'stock' }
local Gt, envt = load(machine{ ac = true, external = true }, nil, 'sig-t', trial_state)
assert(Gt.sync == 'stock' and Gt.sync_source == 'trial' and envt.AQ_MGPU_NO_EXPLICIT == nil, 'a stock trial applies to this login')
assert(cleared[1] == 'gpu_sync_next' and trial_state.gpu_sync_next == nil, 'the trial is used once')
assert(session_text():find('sync_source=trial'), 'the session file says the sync came from a trial')
local Gr, envr = load(machine{ ac = true, external = true }, nil, 'sig-t', {})
assert(Gr.sync == 'stock' and Gr.sync_source == 'trial' and envr.AQ_MGPU_NO_EXPLICIT == nil, 'a reload in the trial login keeps the sync Hyprland started with')
local Gn = load(machine{ ac = true, external = true }, nil, 'sig-n', {})
assert(Gn.sync == 'workaround', 'the next login returns to the saved choice')

local Gwt, envwt = load(machine{ ac = true, external = true }, nil, 'sig-wt', { gpu_mgpu_fix = 'off', gpu_sync_next = 'workaround' })
assert(Gwt.sync == 'workaround' and envwt.AQ_MGPU_NO_EXPLICIT == '1', 'a workaround trial overrides a saved stock choice for one login')

cleared = {}
local Gl, envl = load(machine{ ac = true, up = 3600 }, nil, 'sig-l', { gpu_sync_next = 'stock' })
assert(Gl.sync == 'none' and Gl.sync_source == 'single-gpu' and envl.KUWAI_GPU_SYNC == 'none', 'Intel renders alone: no cross-GPU path to compare')
assert(cleared[1] == 'gpu_sync_next', 'a trial is spent on the next login, even one without a cross-GPU path')
local Gd, envd = load(machine{ ac = true, external = true }, 'nvidia', 'sig-d', {})
local nv_only = machine{ ac = true, external = true }
nv_only['/sys/class/drm/card1-eDP-1/status'] = 'disconnected'
local Go, envo = load(nv_only, nil, 'sig-o', {})
assert(Go.sync == 'none' and envo.AQ_MGPU_NO_EXPLICIT == nil, 'NVIDIA alone (lid shut): nothing crosses GPUs')
local Gx = load(machine{ ac = true, external = true }, nil, 'sig-o', {})
assert(Gx.sync == 'none', 'a reload after the lid opens keeps the sync Hyprland started with')
assert(Gd.sync == 'workaround' and envd.AQ_FORCE_LINEAR_BLIT == '0', 'forced NVIDIA with the laptop screen: workaround')

cleared = {}
load(machine{ ac = true, external = true }, nil, '', { gpu_sync_next = 'stock' })
assert(#cleared == 0, 'without a Hyprland instance the trial is left for the real login')

os.execute('rm -rf ' .. tmp)
print('gpu pick fixtures pass')
