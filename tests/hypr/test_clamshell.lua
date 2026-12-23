package.path = 'hypr/?.lua;hypr/?/init.lua;' .. package.path

local function load(t)
    for k in pairs(package.loaded) do
        if k:match('^kuwai') then package.loaded[k] = nil end
    end
    local monitors, timers, handlers, binds, cmds = {}, {}, {}, {}, {}
    local K = {
        state = {}, home = '/nonexistent', bin = '/k/bin', config_home = '/nonexistent',
        state_dir = '/nonexistent/state',
        panel = { output = 'eDP-1', mode = '2560x1440@165', position = '0x360', scale = 1.333 },
        gpu = { lids = { '/proc/acpi/button/lid/LID0/state' }, cards = {
            { vendor = 'intel', outputs = { 'eDP-1' } },
            { vendor = 'nvidia', outputs = t.docked and { 'DP-3' } or {} },
        } },
    }
    function K.feature(n)
        if n == 'clamshell' then
            return t.clamshell ~= false
        end
        return false
    end
    function K.read(p) if p == '/proc/acpi/button/lid/LID0/state' then return 'state:      ' .. (t.lid or 'open') .. '\n' end end
    function K.read_line() return nil end
    function K.exists() return false end
    function K.defer() end
    function K.bind(keys, _, fn) binds[keys] = fn end
    function K.group() end
    function K.config() end
    package.loaded['kuwai.core'] = K
    local live = t.live or { { name = 'eDP-1' }, { name = 'DP-3' } }
    _G.hl = {
        dsp = {},
        on = function(ev, fn) handlers[ev] = handlers[ev] or {}; table.insert(handlers[ev], fn) end,
        monitor = function(spec) monitors[#monitors + 1] = spec end,
        exec_cmd = function(c) cmds[#cmds + 1] = c end,
        timer = function(fn, o) timers[#timers + 1] = { fn = fn, timeout = o.timeout } end,
        get_monitors = function() return live end,
        get_windows = function() return {} end,
    }
    _G.kuwai = {}
    local popen = io.popen
    io.popen = function() error('the lid is read without a shell inside an event callback') end
    local R = dofile('hypr/kuwai/resilience.lua')
    io.popen = popen
    t.K, t.cmds = K, cmds
    return R, monitors, timers, handlers, binds, live, t
end

local R, mons = load({ lid = 'closed', docked = true })
assert(R.clamshell_at_load() == true, 'logged in with the lid shut and the dock screen on: clamshell')
assert(#mons == 1 and mons[1].output == 'eDP-1' and mons[1].disabled == true, 'the closed panel is off from the first frame')

R, mons = load({ lid = 'open', docked = true })
assert(R.clamshell_at_load() == false and #mons == 0, 'lid open: both screens stay')

R, mons = load({ lid = 'closed', docked = false })
assert(R.clamshell_at_load() == false and #mons == 0, 'lid shut, nothing else plugged in: the panel stays (logind sleeps the laptop)')

local function fire(handlers, ev, ...)
    local popen = io.popen
    io.popen = function() error('the lid is read without a shell inside an event callback') end
    for _, fn in ipairs(handlers[ev] or {}) do fn(...) end
    io.popen = popen
end
local function due(timers)
    local popen = io.popen
    io.popen = function() error('the lid is read without a shell inside an event callback') end
    local list = {}
    for i, tm in ipairs(timers) do list[i] = tm end
    for i = #timers, 1, -1 do timers[i] = nil end
    for _, tm in ipairs(list) do tm.fn() end
    io.popen = popen
end
local function panel_back(mons)
    for _, m in ipairs(mons) do if m.output == 'eDP-1' and not m.disabled then return m end end
end

local timers, handlers, live, t
R, mons, timers, handlers, _, live, t = load({ lid = 'closed', docked = true, live = { { name = 'DP-3' } } })
assert(#handlers['monitor.removed'] == 1, 'one handler decides what a screen going means')
for i = #live, 1, -1 do live[i] = nil end
fire(handlers, 'monitor.removed')
assert(#timers == 1 and timers[1].timeout == 3000, 'the last external screen going with the lid shut is checked again once it has settled')
due(timers)
assert(panel_back(mons), 'no screen left: the panel comes back, so the session is never without one')
assert(t.cmds[#t.cmds] == '/k/bin/kuwai lock', 'and the laptop locks: its owner unplugged and walked away')

R, mons, timers, handlers, _, live, t = load({ lid = 'closed', docked = true, live = { { name = 'DP-3' } } })
local dp = live[1]
live[1] = nil
fire(handlers, 'monitor.removed')
live[1] = dp
fire(handlers, 'monitor.added', dp)
due(timers)
assert(not panel_back(mons), 'a screen that blinks off and back (DPMS, a loose cable) leaves the shut panel off')
for _, c in ipairs(t.cmds) do assert(c ~= '/k/bin/kuwai lock', 'and never locks the session') end

R, mons, timers, handlers, _, live, t = load({ lid = 'closed', docked = true, live = { { name = 'DP-3' } } })
live[1] = nil
fire(handlers, 'monitor.removed')
live[1] = { name = 'FALLBACK' }
fire(handlers, 'monitor.added', live[1])
due(timers)
assert(panel_back(mons), "Hyprland's stand-in for no screen at all isn't a screen: the panel comes back")
assert(t.cmds[#t.cmds] == '/k/bin/kuwai lock', 'and the laptop locks')

R, mons, timers, handlers, _, live, t = load({ lid = 'closed', docked = true, live = { { name = 'DP-3' } } })
live[1] = nil
t.K.shutting_down = true
fire(handlers, 'monitor.removed')
due(timers)
assert(not panel_back(mons) and #t.cmds == 0, 'screens going while the session shuts down wake nothing and lock nothing')

R, mons, timers, handlers, _, live, t = load({ lid = 'closed', docked = true, live = { { name = 'DP-3' } } })
live[1] = nil
fire(handlers, 'monitor.removed')
t.K.shutting_down = true
due(timers)
assert(not panel_back(mons) and #t.cmds == 0, 'a shutdown that starts during the settle wins')

R, mons, timers, handlers, _, live = load({ lid = 'closed', docked = true, live = { { name = 'DP-3' }, { name = 'HDMI-A-5' } } })
table.remove(live, 2)
fire(handlers, 'monitor.removed')
due(timers)
for _, m in ipairs(mons) do assert(m.disabled or m.output ~= 'eDP-1', 'one external screen left: the shut panel stays off') end

R, mons, timers, handlers = load({ lid = 'open', docked = true })
fire(handlers, 'monitor.removed')
assert(#timers == 0, 'lid open: a screen going is none of the clamshell rule\'s business')

local binds
R, mons, timers, handlers, binds, live, t = load({ lid = 'open', docked = true, clamshell = false })
binds['switch:on:Lid Switch']()
assert(t.cmds[1] == '/k/bin/kuwai lock', 'clamshell off: closing lid docked locks')
assert(t.cmds[2] == 'systemctl sleep || systemctl suspend', 'clamshell off: closing lid docked triggers sleep despite logind docked ignore')
binds['switch:off:Lid Switch']()
assert(panel_back(mons), 'clamshell off: opening lid re-enables panel as a safety net')

R, mons, timers, handlers, binds, live, t = load({ lid = 'open', docked = false, clamshell = false, live = { { name = 'eDP-1' } } })
binds['switch:on:Lid Switch']()
assert(#t.cmds == 1 and t.cmds[1] == '/k/bin/kuwai lock', 'clamshell off undocked: locks and lets logind handle sleep')

R, mons, timers, handlers, binds, live, t = load({ lid = 'closed', docked = true })
t.K.gpu.cards[2].outputs = { 'HEADLESS-1', 'Virtual-1' }
assert(not R.clamshell_at_load() and #mons == 0, 'a virtual screen cannot replace the laptop panel')

for _, name in ipairs({ 'Virtual-1', 'HEADLESS-2', 'FALLBACK-1' }) do
    R, mons, timers, handlers, binds, live, t = load({ lid = 'closed', docked = true, live = {} })
    fire(handlers, 'monitor.removed')
    live[1] = { name = name }
    fire(handlers, 'monitor.added', live[1])
    due(timers)
    assert(panel_back(mons) and t.cmds[#t.cmds] == '/k/bin/kuwai lock', name .. ' cannot cancel a lid safety check')
end

R, mons, timers, handlers, binds, live, t = load({ lid = 'open', live = {} })
t.K.gpu.primary, t.K.gpu.mode = 'nvidia', 'auto'
local notices = {}
t.K.notify = function(text) table.insert(notices, text) end
fire(handlers, 'monitor.removed')
assert(#notices == 0, 'NVIDIA only: no suggestion to switch to another GPU')
t.K.gpu.primary, t.K.gpu.nvidia = 'amd', { n = 10 }
t.K.read_line = function(path)
    if path == '/sys/class/drm/card10-DP-12/status' then return 'connected' end
end
fire(handlers, 'monitor.added', { name = 'DP-1' })
assert(#notices == 0, 'a monitor on the integrated GPU needs no advice')
fire(handlers, 'monitor.added', { name = 'DP-12' })
assert(#notices == 1 and not notices[1]:find('Intel'), 'an AMD hybrid gets the right dock advice')
print('clamshell fixtures pass')
