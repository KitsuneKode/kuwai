package.path = 'hypr/?.lua;hypr/?/init.lua;' .. package.path

local function load(battery, files)
    for k in pairs(package.loaded) do
        if k:match('^kuwai') then package.loaded[k] = nil end
    end
    local run, timers = {}, {}
    local K = {
        gpu = { batteries = { '/sys/class/power_supply/BAT1' } },
        state = {}, home = '/nonexistent', bin = '/k/bin', config_home = '/nonexistent',
        state_dir = '/nonexistent/state', battery = battery,
    }
    local deferred = {}
    function K.feature(n) return n == 'battery_guard' end
    function K.read_line(p) return files[p] end
    function K.exists() return false end
    function K.defer(fn) deferred[#deferred + 1] = fn end
    function K.bind() end
    function K.group() end
    function K.config() end
    package.loaded['kuwai.core'] = K
    _G.hl = {
        dsp = {},
        on = function() end,
        exec_cmd = function(c) run[#run + 1] = c end,
        timer = function(fn, o) timers[#timers + 1] = { fn = fn, timeout = o.timeout, type = o.type } end,
        get_monitors = function() return {} end,
        get_windows = function() return {} end,
    }
    _G.kuwai = {}
    local R = dofile('hypr/kuwai/resilience.lua')
    R.save = function() end
    for _, fn in ipairs(deferred) do fn() end
    return R, run, timers
end

local function laptop(cap, status)
    return {
        ['/sys/class/power_supply/BAT1/capacity'] = tostring(cap),
        ['/sys/class/power_supply/BAT1/status'] = status,
    }
end

local function sleeps(battery)
    local files = laptop(3, 'Discharging')
    local R, run, timers = load(battery, files)
    local told = run[#run]
    local grace
    for _, t in ipairs(timers) do
        if t.timeout == 30000 then grace = t end
    end
    assert(grace, 'a 30 s grace timer starts at the critical level')
    grace.fn()
    return run[#run], told, R
end

local cmd, told, R = sleeps(nil)
assert(cmd == 'systemctl suspend', 'by default a critical battery suspends: ' .. cmd)
assert(told:find('or the laptop will sleep%.') ~= nil, 'the warning says it will sleep: ' .. told)

cmd, told = sleeps({ low = 10, critical = 4, critical_action = 'hibernate' })
assert(cmd == 'systemctl hibernate || systemctl suspend', 'hibernate falls back to suspend when hibernation is refused: ' .. cmd)
assert(told:find('hibernate %(or sleep, if it can’t%)') ~= nil, 'the warning names both outcomes: ' .. told)
assert(select(2, told:gsub("'", '')) % 2 == 0, 'the message keeps its shell quotes balanced')

assert(R.critical_command('reboot') == 'systemctl suspend', 'an unknown action still only suspends')

local _, run, timers = load(nil, laptop(3, 'Charging'))
local graces = 0
for _, t in ipairs(timers) do if t.timeout == 30000 then graces = graces + 1 end end
assert(graces == 0 and #run == 0, 'on the charger nothing is said or done')

_, run = load({ low = 10, critical = 4, critical_action = 'hibernate' }, laptop(9, 'Discharging'))
assert(run[1]:find('puts the laptop to hibernate%.') ~= nil, 'the low warning names what will happen: ' .. run[1])

print('battery critical fixtures pass')

local recovered = laptop(3, 'Discharging')
_, run, timers = load(nil, recovered)
recovered['/sys/class/power_supply/BAT1/capacity'] = '9'
for _, timer in ipairs(timers) do
    if timer.timeout == 30000 then timer.fn() end
end
assert(#run == 1, 'a recovered reading cancels the critical sleep')
