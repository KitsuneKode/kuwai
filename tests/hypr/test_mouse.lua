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
	local heard = {}
	_G.hl = {
		on = function(name, fn) heard[name] = heard[name] or {}; table.insert(heard[name], fn) end,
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
		get_monitor_at = function(x, y)
			for _, m in ipairs(monitors) do
				if x and x >= m.x and x < m.x + m.width / m.scale and y >= m.y and y < m.y + m.height / m.scale then return m end
			end
			return monitors[1]
		end,
		timer = function(cb, cfg)
			local t = { cb = cb, timeout = cfg.timeout, type = cfg.type, enabled = true }
			t.set_enabled = function(self, on) self.enabled = on end
			timers[#timers + 1] = t
			return t
		end,
		dsp = {
			global = function(n) return { kind = 'global', name = n } end,
			cursor = { move = function(s) return { kind = 'cursor', x = s.x, y = s.y } end },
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
		say = function(name, what) for _, fn in ipairs(heard[name] or {}) do fn(what) end end,
		press = function(key, up)
			for _, b in ipairs(binds) do
				if b.alive and b.keys == key and (b.opts.release == true) == (up == true) then b.fn() end
			end
		end,
	}
end

local function live_bind(binds, key)
	for i = #binds, 1, -1 do
		if binds[i].alive and binds[i].keys == key and not binds[i].opts.non_consuming then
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

local LATER = 1e9
local two = {
	{ name = 'eDP-1', x = 0, y = 360, width = 1920, height = 1080, scale = 1, active_workspace = { id = 1 } },
	{ name = 'DP-3', x = 1920, y = 0, width = 2560, height = 1440, scale = 1, active_workspace = { id = 11 } },
}
r = load_mouse({ monitors = two, cursor = { x = 1921, y = 100 } })
local function slid(t)
	local n = #r.dispatches
	local said = kuwai.edge_slide('DP-3', 1916, 364, t or LATER)
	local last = r.dispatches[#r.dispatches]
	assert(said == (#r.dispatches > n), 'it says whether it moved the pointer')
	return said and last.kind == 'cursor' and last.x == 1916 and last.y == 364
end
assert(slid(), 'a push at the wall slides the pointer over')
r.set_cursor(2000, 100)
assert(not slid(), 'a delayed request after leaving the edge stays')
r.set_cursor(1921, 100)
two[1].active_workspace.has_fullscreen = true
assert(not slid(), 'a fullscreen window at the destination stays undisturbed')
two[1].active_workspace.has_fullscreen = false
r.press('mouse:275')
assert(not slid(), 'a held side button stays')
r.press('mouse:275', true)
assert(not kuwai.edge_slide('DP-3', 'os.exit()', 3, LATER), 'only numbers')
assert(not kuwai.edge_slide('eDP-1', 1, 1, LATER), 'the pointer is on another screen by now')
r.set_locked(true)
assert(not slid(), 'not while locked')
r.set_locked(false)
kuwai.mouse('edge-slide', 'off')
assert(not slid(), 'not when switched off')
kuwai.mouse('edge-slide', 'on')

r.set_active({ address = '0x1', floating = false, at = { x = 2000, y = 50 }, size = { x = 900, y = 600 } })
r.press('mouse:273')
assert(not slid(), 'a resize stays')
r.press('mouse:273', true)
r.press('mouse:272')
assert(not slid(), 'a selection stays')
r.set_active({ address = '0x1', floating = true, at = { x = 1930, y = 60 }, size = { x = 700, y = 500 } })
assert(slid(), 'a window lifted out of the tiles comes along')
r.press('mouse:272', true)
r.press('mouse:272')
assert(not slid(), 'a held button on a still window stays')
r.set_active({ address = '0x1', floating = true, at = { x = 1900, y = 60 }, size = { x = 700, y = 500 } })
assert(slid(), 'a window in hand comes along')
r.set_active({ address = '0x1', floating = true, at = { x = 1900, y = 60 }, size = { x = 730, y = 500 } })
assert(not slid(), 'pulling its left edge stays')
r.press('mouse:272', true)
assert(slid())

local up = io.open('/proc/uptime'):read('n')
r.say('window.fullscreen')
assert(not slid(up), 'a film that closes under a resting pointer sends it nowhere')
assert(slid(up + 1))
r = load_mouse({ monitors = two, cursor = { x = 1921, y = 100 } })
r.say('layer.closed', { namespace = 'kuwai-notifs', x = 4000, y = 40, w = 380, h = 90 })
assert(slid(up), 'a card that closes elsewhere changes nothing')
r.say('layer.closed', { namespace = 'selection', x = 1920, y = 0, w = 2560, h = 1440 })
assert(not slid(up), 'nor does the end of a region pick under the pointer')

r = load_mouse({ monitors = two, cursor = { x = 1921, y = 3 }, state = { ['mouse.corner-tl'] = 'overview' } })
assert(not slid(), 'a hot corner keeps the pointer')
r.set_cursor(1921, 60)
assert(slid())

local carried = { address = '0x4', floating = true, at = { x = 2100, y = 60 }, size = { x = 640, y = 480 } }
r = load_mouse({ monitors = two, cursor = { x = 2220, y = 100 }, active = carried })
r.press('mouse:272')
carried.at.x = 1801
r.set_cursor(1921, 100)
r.M.watch_tick()
local function carries()
	local count = 0
	for _, d in ipairs(r.dispatches) do
		if d.text == 'kuwai:carry:1921,100' then count = count + 1 end
	end
	return count
end
assert(carries() == 0, 'grazing a blocked edge does not move a window')
r.M.watch_tick()
r.M.watch_tick()
assert(carries() == 1, 'only one crossing while the drag rests on the edge')
assert(kuwai.edge_slide('DP-3', 1916, 364, LATER, true))
local drop = r.dispatches[#r.dispatches]
assert(drop.x < 1906 and drop.y > 374, 'land beyond both snap bands')
r.press('mouse:272', true)
assert(not kuwai.edge_slide('DP-3', 1916, 364, LATER, true), 'never follow a finished drag')

print('mouse controls pass')
