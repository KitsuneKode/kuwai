package.path = 'hypr/?.lua;hypr/?/init.lua;' .. package.path

local function load_mouse(opts)
	opts = opts or {}
	local binds, dispatches, commands, configs, timers = {}, {}, {}, {}, {}
	local cursor = opts.cursor or { x = 500, y = 500 }
	local active = opts.active
	local windows = opts.windows or {}
	local monitors = opts.monitors or { { name = 'DP-1', x = 0, y = 0, width = 1920, height = 1080, scale = 1, reserved = { top = 40, bottom = 0, left = 0, right = 0 }, active_workspace = { id = 1, has_fullscreen = false } } }
	local state = opts.state or {}
	local locked = opts.locked == true
	local ws_steps = {}

	_G.kuwai = {}
	_G.hl = {
		bind = function(keys, fn, o)
			local h = { keys = keys, fn = fn, opts = o or {}, alive = true }
			h.remove = function(self) self.alive = false end
			binds[#binds + 1] = h
			return h
		end,
		dispatch = function(d) dispatches[#dispatches + 1] = d end,
		exec_cmd = function(c) commands[#commands + 1] = c end,
		get_cursor_pos = function() return cursor end,
		get_active_window = function() return active end,
		get_windows = function() return windows end,
		get_monitors = function() return monitors end,
		get_active_monitor = function() return monitors[1] end,
		get_monitor_at = function() return monitors[1] end,
		timer = function(cb, cfg)
			local t = { cb = cb, timeout = cfg.timeout, type = cfg.type, enabled = true }
			t.set_enabled = function(self, on) self.enabled = on end
			timers[#timers + 1] = t
			return t
		end,
		dsp = {
			global = function(n) return { kind = 'global', name = n } end,
			event = function(n) return { kind = 'event', text = n } end,
			layout = function(a) return { kind = 'layout', arg = a } end,
			send_shortcut = function(s) return { kind = 'send_shortcut', spec = s } end,
			window = {
				resize = function(s) return { kind = 'resize', spec = s } end,
				move = function(s) return { kind = 'move', spec = s } end,
				fullscreen = function(s) return { kind = 'fullscreen', spec = s } end,
			},
			workspace = {
				toggle_special = function(n) return { kind = 'special', name = n } end,
			},
		},
	}

	package.loaded['kuwai.core'] = {
		state = state,
		set_state = function(k, v) state[k] = v end,
		config = function(c) configs[#configs + 1] = c end,
		locked = function() return locked end,
		bin = '/fixture/bin',
		q = function(s) return "'" .. s .. "'" end,
	}
	package.loaded['kuwai.actions'] = {
		usable = function(m)
			local r = m.reserved or {}
			return {
				x = m.x + (r.left or 0),
				y = m.y + (r.top or 0),
				w = m.width - (r.left or 0) - (r.right or 0),
				h = m.height - (r.top or 0) - (r.bottom or 0),
				mx = m.x,
				my = m.y,
				mw = m.width,
				mh = m.height,
			}
		end,
	}
	package.loaded['kuwai.workspaces'] = {
		step = function(d)
			return function() ws_steps[#ws_steps + 1] = d end
		end,
	}

	local M = dofile('hypr/kuwai/mouse.lua')
	return {
		M = M,
		binds = binds,
		dispatches = dispatches,
		commands = commands,
		configs = configs,
		timers = timers,
		ws_steps = ws_steps,
		state = state,
		set_cursor = function(x, y) cursor = { x = x, y = y } end,
		set_active = function(w) active = w end,
		set_windows = function(ws) windows = ws end,
		set_locked = function(v) locked = v end,
		monitors = monitors,
	}
end

local function live_bind(binds, key)
	for i = #binds, 1, -1 do
		if binds[i].alive and binds[i].keys == key then
			return binds[i]
		end
	end
	return nil
end

local r = load_mouse()
assert(live_bind(r.binds, 'mouse:275') == nil and live_bind(r.binds, 'mouse:276') == nil, 'thumb buttons stay unbound in default app mode')
assert(live_bind(r.binds, 'mouse_left') == nil and live_bind(r.binds, 'mouse_right') == nil, 'wheel tilt stays unbound in default app mode')
assert(#r.timers == 0 and r.M.corner_timer() == nil, 'hot corners off by default create zero timers')
assert(r.configs[1].misc.middle_click_paste == true, 'middle click paste on by default')

assert(kuwai.mouse('thumb', 'per-app') == 'thumb per-app')
local b_back = live_bind(r.binds, 'mouse:275')
local b_fwd = live_bind(r.binds, 'mouse:276')
assert(b_back and b_fwd, 'thumb buttons bound in per-app mode')
r.set_active({ address = '0xabc', class = 'zen' })
b_back.fn()
assert(r.dispatches[#r.dispatches].kind == 'send_shortcut' and r.dispatches[#r.dispatches].spec.key == 'left', 'browser gets Alt+Left')
r.set_active({ address = '0xdef', class = 'kitty' })
b_fwd.fn()
assert(r.ws_steps[#r.ws_steps] == 1, 'non-nav app steps workspace forward')

assert(kuwai.mouse('thumb', 'app') == 'thumb app')
assert(live_bind(r.binds, 'mouse:275') == nil, 'switching back to app unbinds thumb buttons cleanly')

assert(kuwai.mouse('tilt', 'columns') == 'tilt columns')
local tl = live_bind(r.binds, 'mouse_left')
local tr = live_bind(r.binds, 'mouse_right')
assert(tl and tr)
tl.fn()
assert(r.dispatches[#r.dispatches].arg == 'move -col')
tr.fn()
assert(r.dispatches[#r.dispatches].arg == 'move +col')

assert(kuwai.mouse('middle-paste', 'off') == 'middle-paste off')
assert(r.configs[#r.configs].misc.middle_click_paste == false)

local win = { address = '0x111', floating = true, pinned = false, title = 'Notes', at = { x = 400, y = 300 }, size = { x = 600, y = 400 }, workspace = { id = 1 } }
r.set_active(win)
r.set_cursor(450, 320)
r.M.on_press(1.0)
win.at = { x = 402, y = 301 }
r.set_cursor(5, 320)
assert(r.M.on_release() == nil, 'unmoved click near edge never tiles')

r.M.on_press(2.0)
win.at = { x = 10, y = 300 }
r.set_cursor(4, 320)
assert(r.M.on_release() == 'left', 'dragging floating window to left edge tiles left half')
assert(r.dispatches[#r.dispatches - 1].kind == 'resize' and r.dispatches[#r.dispatches].kind == 'move')

r.M.on_press(3.0)
win.at = { x = 1200, y = 300 }
r.set_cursor(1915, 320)
assert(r.M.on_release() == 'right', 'dragging floating window to right edge tiles right half')

r.M.on_press(4.0)
win.at = { x = 600, y = 50 }
r.set_cursor(700, 44)
assert(r.M.on_release() == 'top', 'dragging floating window to top edge maximizes')
assert(r.dispatches[#r.dispatches].kind == 'fullscreen' and r.dispatches[#r.dispatches].spec.mode == 'maximized')

local pip = { address = '0x222', floating = true, pinned = true, title = 'Picture-in-Picture', at = { x = 400, y = 300 }, size = { x = 400, y = 225 } }
r.set_active(pip)
r.M.on_press(5.0)
pip.at = { x = 10, y = 300 }
r.set_cursor(4, 320)
assert(r.M.on_release() == nil, 'PiP windows are not hijacked by edge-tile')

local u = { x = 0, y = 40, w = 1920, h = 1040 }
for _, at in ipairs({ { 4, 60, 'top-left' }, { 4, 600, 'left' }, { 4, 1060, 'bottom-left' }, { 1916, 60, 'top-right' }, { 1916, 1070, 'bottom-right' }, { 900, 45, 'top' }, { 900, 1078, nil }, { 900, 500, nil } }) do
	assert(r.M.edge_zone({ x = at[1], y = at[2] }, u) == at[3], 'zone at ' .. at[1] .. ',' .. at[2])
end
local function rect(zone) return table.concat({ r.M.zone_rect(zone, u) }, ',') end
assert(rect('left') == '12,52,941,1016' and rect('right') == '967,52,941,1016')
assert(rect('top-left') == '12,52,941,501' and rect('bottom-right') == '967,567,941,501')
assert(rect('top') == '12,52,1896,1016')

local clock = r.timers[1]
local function said()
	local last
	for _, d in ipairs(r.dispatches) do if d.kind == 'event' then last = d.text end end
	return last
end
local drag = { address = '0x333', floating = true, pinned = false, title = 'Draw', at = { x = 500, y = 300 }, size = { x = 600, y = 400 } }
r.set_active(drag)
r.set_cursor(700, 320)
r.M.on_press(6.0)
assert(clock.enabled, 'the watch runs while a floating window is held')
r.set_cursor(4, 600)
r.M.watch_tick()
r.M.watch_tick()
assert(said() == nil, 'a press that moves nothing shows nothing')
drag.at = { x = -196, y = 580 }
r.M.watch_tick()
assert(said() == nil, 'a pointer passing through an edge shows nothing yet')
r.M.watch_tick()
assert(said() == 'kuwai:snap:left,12,52,941,1016', 'where the window will land')
assert(r.M.on_release() == 'left' and not clock.enabled)
assert(said() == 'kuwai:snap:', 'the preview goes when the button does')
drag.at, drag.size = { x = 12, y = 52 }, { x = 941, y = 1016 }
r.set_cursor(400, 60)
r.M.on_press(7.0)
drag.at = { x = 310, y = 350 }
r.set_cursor(700, 360)
assert(r.M.on_release() == 'restored', 'pulled off the edge, a window has its own size again')
local moved, sized = r.dispatches[#r.dispatches].spec, r.dispatches[#r.dispatches - 1].spec
assert(sized.x == 600 and sized.y == 400 and moved.y == 350)
assert(moved.x <= 700 and moved.x + 600 >= 700, 'and stays under the pointer')
r.M.on_press(8.0)
r.set_active(nil)
r.M.watch_tick()
assert(not clock.enabled, 'the watch ends with the window')

assert(kuwai.mouse('gap-double-click', 'overview') == 'gap-double-click overview')
r.set_active(nil)
r.set_windows({ { mapped = true, hidden = false, at = { x = 100, y = 100 }, size = { x = 400, y = 400 }, workspace = { id = 1 } } })
r.set_cursor(600, 600)
assert(r.M.on_press(10.0) == nil)
assert(r.M.on_press(10.2) == 'overview', 'double-click in empty gap opens overview')
assert(r.dispatches[#r.dispatches].name == 'kuwai:overview')

r.set_cursor(200, 200)
assert(r.M.on_press(11.0) == nil and r.M.on_press(11.15) == nil, 'double-click on a window does not trigger gap action')

assert(kuwai.mouse('corner-tl', 'overview') == 'corner-tl overview')
assert(#r.timers == 2 and r.timers[2].enabled == true, 'enabling one hot corner starts timer')
r.set_cursor(2, 2)
assert(r.M.corner_tick() == nil, 'first tick dwells')
assert(r.M.corner_tick() == 'overview', 'second tick fires hot corner')
assert(r.M.corner_tick() == nil, 'corner stays disarmed until pointer leaves')
r.set_cursor(100, 100)
r.M.corner_tick()
r.monitors[1].active_workspace.has_fullscreen = true
r.set_cursor(2, 2)
assert(r.M.corner_tick() == nil and r.M.corner_tick() == nil, 'hot corner never fires over fullscreen')
r.monitors[1].active_workspace.has_fullscreen = false

assert(kuwai.mouse('corner-tl', 'off') == 'corner-tl off')
assert(r.timers[2].enabled == false, 'disabling all corners stops timer for 0% idle CPU')

assert(kuwai.mouse('nope', 'on'):find('unknown mouse setting'))
assert(kuwai.mouse('thumb', 'bogus'):find('not a choice'))

print('mouse controls pass')
