package.path = 'hypr/?.lua;hypr/?/init.lua;' .. package.path

local real_date = os.date
local NIGHT_OFF = 'hyprctl hyprsunset temperature 6500; hyprctl hyprsunset gamma 100; hyprctl hyprsunset identity'

local function light_at(hour, settings, display)
    local commands = {}
    _G.kuwai = {}
    _G.hl = {
        dsp = { no_op = function() return {} end },
        exec_cmd = function(cmd) commands[#commands + 1] = cmd end,
        window_rule = function() return { set_enabled = function() end } end,
        layer_rule = function() return { set_enabled = function() end } end,
        on = function() end,
        timer = function() end,
    }
    local state = {}
    local core = {
        bin = '/fixture/bin',
        night_off = NIGHT_OFF,
        feature = function(name) return name == 'night_light' end,
        config = function() end,
        read_line = function() return nil end,
        notify = function() end,
        defer = function() end,
        state = state,
        set_state = function(k, v) state[k] = v end,
        night = { warm = 4200, start = 20, stop = 6 },
        setting = function(key) return settings[key] end,
        display = display,
    }
    package.loaded['kuwai.core'] = core
    os.date = function(fmt)
        if fmt == '*t' then
            return { hour = hour, min = 0 }
        end
        return real_date(fmt)
    end
    dofile('hypr/kuwai/automation.lua')
    core.night_sync()
    os.date = real_date
    return commands[#commands], state.night_phase
end

local function sunrise(settings, display)
    local cmd, phase = light_at(7, settings, display)
    assert(phase == 'day', '07:00 is day for 20..6')
    return cmd
end

local function nightfall(settings, display)
    local cmd, phase = light_at(22, settings, display)
    assert(phase == 'night', '22:00 is night for 20..6')
    return cmd
end

local function preserves(cmd, gamma)
    assert(cmd:find('temperature 6500', 1, true), 'sunrise goes neutral: ' .. cmd)
    assert(cmd:find('gamma ' .. gamma, 1, true), 'sunrise keeps Screen Dim at ' .. gamma .. ': ' .. cmd)
    assert(not cmd:find('identity', 1, true), 'sunrise never resets the gamma under Screen Dim: ' .. cmd)
end

assert(sunrise({}) == NIGHT_OFF, 'no Screen Dim: sunrise is identity')
assert(sunrise({ screenDim = false, screenDimLevel = 70 }) == NIGHT_OFF, 'Screen Dim off: sunrise is identity')
preserves(sunrise({ screenDim = true, screenDimLevel = 70 }), 70)
preserves(sunrise({ screenDim = true, screenDimLevel = 10 }), 55)
preserves(sunrise({ screenDim = true, screenDimLevel = 100 }), 95)
preserves(sunrise({ screenDim = true, screenDimLevel = 80.6 }), 81)
preserves(sunrise({ screenDim = true }), 75)
preserves(sunrise({ screenDim = true, screenDimLevel = 'bright' }), 75)
assert(sunrise({ screenDim = true, screenDimLevel = 70 }, { current = function() return 'accurate' end }) == NIGHT_OFF,
    'the accurate display preset still resets everything')
assert(nightfall({}) == 'hyprctl hyprsunset temperature 4200', 'no Screen Dim: night is warmth alone')
assert(nightfall({ screenDim = true, screenDimLevel = 70 }) == 'hyprctl hyprsunset temperature 4200; hyprctl hyprsunset gamma 70',
    'Screen Dim comes back at night too, after a held preset reset it')
assert(nightfall({ screenDim = true, screenDimLevel = 10 }):find('gamma 55', 1, true), 'night Screen Dim keeps the floor')
for _, preset in ipairs({ 'accurate', 'design', 'photo', 'video' }) do
    local held = { current = function() return preset end, holds_light = function() return true end }
    assert(sunrise({ screenDim = true, screenDimLevel = 70 }, held) == NIGHT_OFF, preset .. ' holds neutral light by day')
    assert(nightfall({ screenDim = true, screenDimLevel = 70 }, held) == NIGHT_OFF, preset .. ' holds neutral light at night')
end
local movie = { current = function() return 'movie' end, holds_light = function() return false end }
assert(nightfall({}, movie) == 'hyprctl hyprsunset temperature 4200', 'movie keeps Night Shift')
print('test_sunrise_dim: ok')
