package.path = 'hypr/?.lua;hypr/?/init.lua;' .. package.path
local swipe = require('kuwai.swipe')
local function ev(y, t) return { delta = { x = 0, y = y }, time_ms = t } end

local sent = {}
local s = swipe.slider({ px = 10, gap = 40, send = function(n) table.insert(sent, n) end })
s.start()
s.update(ev(-10, 0)); s.update(ev(-15, 10)); s.update(ev(-15, 20)); s.update(ev(-10, 45))
assert(#sent == 2 and sent[1] == 1 and sent[2] == 4, 'one command per gap, nothing lost: ' .. table.concat(sent, ','))
s.update(ev(30, 60)); s.finish({ time_ms = 61 })
assert(sent[3] == -3, 'turning back turns it down, and lifting sends the rest')
s.start(); s.update(ev(-9, 100)); s.finish({ time_ms = 101 })
assert(#sent == 3, 'less than a step is no step, and a new swipe starts from nothing')

local said, ok = {}, true
local p = swipe.pull({ span = 100, allowed = function() return ok end, send = function(t) table.insert(said, t) end })
p.start(); p.update(ev(-20, 0)); p.update(ev(-20, 10)); p.update(ev(10, 20))
assert(said[1] == '0.2000' and said[2] == '0.4000' and said[3] == '0.3000', 'up is open, and it follows back down')
p.update(ev(-20, 30)); p.finish({ time_ms = 35 })
local speed = tonumber(said[5]:match('^end:(.+)$'))
assert(speed and speed > 2, 'a flick carries its speed: ' .. said[5])
p.start(); p.update(ev(-20, 0)); p.update(ev(-20, 10)); p.finish({ time_ms = 400 })
assert(said[#said] == 'end:0.000', 'fingers that rested before lifting have no speed')
p.start(); p.update(ev(-20, 0)); p.update(ev(-20, 10)); p.finish({ time_ms = 12, cancelled = true })
assert(said[#said] == 'cancel', 'a cancelled swipe says so, not where it would have gone')
p.start(); p.update(ev(-90, 0)); p.finish({ time_ms = 1, cancelled = true })
assert(said[#said] == 'cancel', 'however far it had come')
local n = #said
ok = false; p.start(); p.update(ev(-50, 0)); p.finish({ time_ms = 5 })
assert(#said == n, 'nothing is sent while the screen is locked')

local gestures, events, commands = {}, {}, {}
local function boot(overview, bright)
    gestures = {}
    _G.kuwai = {}
    _G.hl = setmetatable({
        gesture = function(g) table.insert(gestures, g) end,
        dispatch = function(d) table.insert(events, d) end,
        exec_cmd = function(c) table.insert(commands, c) end,
        dsp = { event = function(t) return t end, global = function(t) return t end },
    }, { __index = function() return function() return {} end end })
    package.loaded['kuwai.core'] = {
        state = {}, set_state = function() end, config = function() end, on_start = function() end, has = function() return false end,
        err = function(m) error(m) end, feature = function(f) return f == 'overview' and overview end, locked = function() return false end,
        bin = '/fix ture/bin', exists = function() return bright end, q = function(x) return "'" .. x .. "'" end,
    }
    dofile('hypr/kuwai/input.lua')
end
local function find(fingers, direction, mods)
    local hit
    for _, g in ipairs(gestures) do
        if g.fingers == fingers and g.direction == direction and g.mods == mods then
            assert(not hit, 'two gestures on one movement')
            hit = g
        end
    end
    return hit
end
boot(true, true)
local three = find(3, 'vertical')
three.action.start(); three.action.update(ev(-35, 0)); three.action.finish({ time_ms = 1 })
assert(events[1] == 'kuwai:overview:0.1000' and events[2]:match('^kuwai:overview:end:'), 'three fingers open Mission Control')
local vol = find(3, 'vertical', 'ALT')
vol.action.start(); vol.action.update(ev(-60, 0))
assert(commands[1] == 'wpctl set-volume -l 1.0 @DEFAULT_AUDIO_SINK@ 6%+', commands[1])
local four = find(4, 'vertical')
four.action.start(); four.action.update(ev(100, 0))
assert(commands[2] == "'/fix ture/bin/kuwai-brightness' d; '/fix ture/bin/kuwai-brightness' d", commands[2])
boot(false, false)
assert(find(3, 'vertical').action.update and not find(3, 'vertical', 'ALT') and not find(4, 'vertical'), 'without Mission Control three fingers are the volume')
print('swipes pass')
