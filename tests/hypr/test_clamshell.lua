package.path = 'hypr/?.lua;hypr/?/init.lua;' .. package.path

local function load(t)
    for k in pairs(package.loaded) do
        if k:match('^kuwai') then package.loaded[k] = nil end
    end
    local monitors, timers, handlers, binds = {}, {}, {}, {}
    local K = {
        state = {}, home = '/nonexistent', bin = '/k/bin', config_home = '/nonexistent',
        state_dir = '/nonexistent/state',
        panel = { output = 'eDP-1', mode = '2560x1440@165', position = '0x360', scale = 1.333 },
        gpu = { cards = {
            { vendor = 'intel', outputs = { 'eDP-1' } },
            { vendor = 'nvidia', outputs = t.docked and { 'DP-3' } or {} },
        } },
    }
    function K.feature(n) return n == 'clamshell' end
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
        exec_cmd = function() end,
        timer = function(fn, o) timers[#timers + 1] = { fn = fn, timeout = o.timeout } end,
        get_monitors = function() return live end,
        get_windows = function() return {} end,
    }
    _G.kuwai = {}
    local R = dofile('hypr/kuwai/resilience.lua')
    return R, monitors, timers, handlers, binds, live, t
end

local R, mons = load({ lid = 'closed', docked = true })
assert(R.clamshell_at_load() == true, 'logged in with the lid shut and the dock screen on: clamshell')
assert(#mons == 1 and mons[1].output == 'eDP-1' and mons[1].disabled == true, 'the closed panel is off from the first frame')

R, mons = load({ lid = 'open', docked = true })
assert(R.clamshell_at_load() == false and #mons == 0, 'lid open: both screens stay')

R, mons = load({ lid = 'closed', docked = false })
assert(R.clamshell_at_load() == false and #mons == 0, 'lid shut, nothing else plugged in: the panel stays (logind sleeps the laptop)')

local timers, handlers, live, t
R, mons, timers, handlers, _, live, t = load({ lid = 'closed', docked = true, live = { { name = 'DP-3' } } })
for i = #live, 1, -1 do live[i] = nil end
for _, fn in ipairs(handlers['monitor.removed']) do fn() end
local found
for _, tm in ipairs(timers) do if tm.timeout == 300 then found = tm end end
assert(found, 'the last external screen going with the lid shut is checked again a moment later')
found.fn()
local back
for _, m in ipairs(mons) do if m.output == 'eDP-1' and not m.disabled then back = m end end
assert(back, 'no screen left: the panel comes back, so the session is never without one')

R, mons, timers, handlers, _, live = load({ lid = 'closed', docked = true, live = { { name = 'DP-3' }, { name = 'HDMI-A-5' } } })
table.remove(live, 2)
for _, fn in ipairs(handlers['monitor.removed']) do fn() end
for _, tm in ipairs(timers) do if tm.timeout == 300 then tm.fn() end end
for _, m in ipairs(mons) do assert(m.disabled or m.output ~= 'eDP-1', 'one external screen left: the shut panel stays off') end

R, mons, timers, handlers = load({ lid = 'open', docked = true })
for _, fn in ipairs(handlers['monitor.removed']) do fn() end
assert(#timers == 0, 'lid open: a screen going is none of the clamshell rule\'s business')
print('clamshell fixtures pass')
