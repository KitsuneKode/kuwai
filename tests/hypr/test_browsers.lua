package.path = 'hypr/?.lua;hypr/?/init.lua;' .. package.path

local rules, handlers, timers, dispatched = {}, {}, {}, {}
local windows = {}
_G.hl = {
    window_rule = function(spec)
        local h = {
            spec = spec,
            enabled = spec.enabled ~= false,
            set_enabled = function(self, v) self.enabled = v end,
            is_enabled = function(self) return self.enabled end,
        }
        rules[spec.name] = h
        return h
    end,
    on = function(ev, fn) handlers[ev] = fn end,
    timer = function(fn, o) timers[#timers + 1] = { fn = fn, t = o.timeout } end,
    dispatch = function(d) dispatched[#dispatched + 1] = d end,
    dsp = { window = {
        float = function(a) return { op = 'float', window = a.window, action = a.action } end,
        tag = function(a) return { op = 'tag', window = a.window, tag = a.tag } end,
        resize = function(a) return { op = 'resize', window = a.window, x = a.x, y = a.y } end,
        move = function(a) return { op = 'move', window = a.window, x = a.x, y = a.y } end,
    } },
    get_windows = function() return windows end,
    get_window = function(sel) for _, w in ipairs(windows) do if 'address:' .. w.address == sel then return w end end end,
    get_active_monitor = function() return { x = 0, y = 0, width = 2560, height = 1440, scale = 1, reserved = {} } end,
}
package.loaded['kuwai.core'] = { err = function(m) error(m) end }
package.loaded['kuwai.actions'] = { usable = function(m) return { mx = m.x, my = m.y, mw = m.width, mh = m.height } end }

dofile('hypr/kuwai/browsers.lua')

local chrome_rule = rules['google-chrome-extra']
assert(chrome_rule, 'google-chrome-extra rule exists')
assert(not chrome_rule.spec.no_anim, 'browser extra rule must not disable animations on Chrome windows')
assert(not chrome_rule:is_enabled(), 'starts disabled')

local w1 = { address = '0x1', class = 'google-chrome', floating = false, title = 'Docs' }
local w2 = { address = '0x2', class = 'google-chrome', floating = true, title = 'New Tab' }
windows = { w1, w2 }
handlers['window.open_early'](w2)
assert(chrome_rule:is_enabled(), 'arms briefly for a second browser window')
handlers['window.open'](w2)
assert(not chrome_rule:is_enabled(), 'disarms immediately on window.open so Chrome rules never stick')

print('test_browsers: ok')
