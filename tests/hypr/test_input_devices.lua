package.path = 'hypr/?.lua;hypr/?/init.lua;' .. package.path

local function load_input(opts)
	opts = opts or {}
	local applied, devices_set, gestures, events, commands, timers = {}, {}, {}, {}, {}, {}
	local key_cb = nil
	local state = opts.state or {}
	_G.kuwai = {}
	_G.hl = setmetatable({
		env = function() end,
		get_devices = function() return opts.devices or {} end,
		device = function(spec) devices_set[#devices_set + 1] = spec end,
		gesture = function(spec) gestures[#gestures + 1] = spec end,
		dispatch = function(d) events[#events + 1] = d end,
		exec_cmd = function(c) commands[#commands + 1] = c end,
		on = function(name, cb) if name == 'input.keyboard.key' then key_cb = cb end end,
		timer = function(cb, cfg)
			local t = { cb = cb, timeout = cfg.timeout, type = cfg.type }
			timers[#timers + 1] = t
			return t
		end,
		dsp = {
			no_op = function() return function() end end,
			event = function(t) return 'event:' .. t end,
			global = function(t) return 'global:' .. t end,
			reload_config = function() return 'reload' end,
		},
	}, { __index = function() return function() return {} end end })
	local core = {
		state = state,
		set_state = function(k, v) state[k] = v end,
		config = function(c) applied[#applied + 1] = c end,
		feature = function(f) return f == 'overview' and (opts.overview ~= false) end,
		locked = function() return opts.locked == true end,
		has = function() return false end,
		err = function(m) error(m) end,
		on_start = function() end,
		bin = '/fixture/bin',
		exists = function() return opts.bright ~= false end,
		q = function(x) return "'" .. x .. "'" end,
		json_str = function(s) return '"' .. tostring(s) .. '"' end,
	}
	package.loaded['kuwai.core'] = core
	dofile('hypr/kuwai/input.lua')
	return {
		applied = applied,
		devices_set = devices_set,
		gestures = gestures,
		events = events,
		commands = commands,
		timers = timers,
		key_cb = function(...) if key_cb then key_cb(...) end end,
		state = state,
		core = core,
	}
end

local r = load_input({
	devices = {
		{ type = 'pointer', name = 'logitech-mx-master-3s' },
		{ type = 'pointer', name = 'gxtp5100:00-27c6:01e0-touchpad' },
		{ type = 'pointer', name = 'apple-inc.-magic-trackpad' },
		{ type = 'keyboard', name = 'at-translated-set-2-keyboard' },
	},
})

assert(#r.devices_set == 2, 'only internal and external trackpads get per-device trackpad overrides')
assert(r.devices_set[1].name == 'gxtp5100:00-27c6:01e0-touchpad')
assert(r.devices_set[2].name == 'apple-inc.-magic-trackpad')
assert(r.devices_set[1].sensitivity == 0 and r.devices_set[1].accel_profile == 'adaptive', 'trackpad keeps its own natural speed')
assert(r.applied[1].input.sensitivity == -0.5 and r.applied[1].input.accel_profile == 'flat', 'mouse keeps flat -0.5 speed')
assert(r.applied[1].input.scroll_factor == 1 and r.applied[1].input.emulate_discrete_scroll == 1, 'scroll smoothing auto')
assert(r.applied[1].input.touchpad.disable_while_typing == true and r.applied[1].input.touchpad.tap_and_drag == true)
assert(r.applied[1].input.touchpad.drag_lock == 0 and r.applied[1].input.touchpad.drag_3fg == 0)

assert(kuwai.pointer('trackpad-speed', '0.4') == 'trackpad-speed 0.4')
assert(r.devices_set[#r.devices_set].sensitivity == 0.4, 'external trackpad updated live')
assert(kuwai.pointer('mouse-scroll', '1.5') == 'mouse-scroll 1.5')
assert(r.applied[#r.applied].input.scroll_factor == 1.5)
assert(kuwai.pointer('scroll-smooth', 'discrete') == 'scroll-smooth discrete')
assert(r.applied[#r.applied].input.emulate_discrete_scroll == 2)
assert(kuwai.pointer('drag-3fg', '3fg') == 'drag-3fg 3fg')
assert(r.applied[#r.applied].input.touchpad.drag_3fg == 1)
assert(kuwai.pointer('drag-lock', 'timeout') == 'drag-lock timeout')
assert(r.applied[#r.applied].input.touchpad.drag_lock == 2)
assert(kuwai.pointer('palm-reject', 'off') == 'palm-reject off')
assert(r.applied[#r.applied].input.touchpad.disable_while_typing == false)

local dev_json = kuwai.input_devices()
assert(dev_json:find('"kind":"mouse"', 1, true), 'mouse reported')
assert(dev_json:find('"kind":"trackpad"', 1, true), 'internal trackpad reported')
assert(dev_json:find('"kind":"external-trackpad"', 1, true), 'external trackpad reported')

local function find_g(list, f, d, m)
	for _, g in ipairs(list) do
		if g.fingers == f and g.direction == d and g.mods == m then
			return g
		end
	end
	return nil
end

local ov = find_g(r.gestures, 3, 'vertical', nil)
local vol = find_g(r.gestures, 3, 'vertical', 'ALT')
assert(ov and vol)

r.key_cb(38, 0, 1)
assert(#r.timers == 1 and r.timers[1].timeout == 350, 'typing starts guard timer')
local ev_before = #r.events
ov.action.start()
ov.action.update({ delta = { x = 0, y = -70 }, time_ms = 10 })
ov.action.finish({ time_ms = 20 })
assert(#r.events == ev_before, 'overview gesture blocked while typing')

local cmd_before = #r.commands
vol.action.start()
vol.action.update({ delta = { x = 0, y = -30 }, time_ms = 10 })
vol.action.finish({ time_ms = 20 })
assert(#r.commands == cmd_before, 'volume slider blocked while typing')

r.timers[1].cb()
r.key_cb(64, 0, 1)
assert(#r.timers == 1, 'modifier key alone does not trigger typing guard')
vol.action.start()
vol.action.update({ delta = { x = 0, y = -30 }, time_ms = 10 })
vol.action.finish({ time_ms = 20 })
assert(#r.commands == cmd_before + 1, 'volume gesture fires once typing guard expires')

local cmd_cancel = #r.commands
vol.action.start()
vol.action.update({ delta = { x = 0, y = -5 }, time_ms = 10 })
vol.action.finish({ time_ms = 20, cancelled = true })
assert(#r.commands == cmd_cancel, 'cancelled slider does not jump')

assert(type(kuwai.gesture_probe(true)) ~= 'boolean', 'the probe answers a dispatch with a dispatcher')
local probe_before = #r.events
ov.action.start()
assert(r.events[probe_before + 1] == 'event:kuwai:gesture-hit:3v', 'probe emits gesture hit')
kuwai.gesture_probe(false)

assert(kuwai.gesture('3h', 'scroll_move') == '3h scroll_move' and r.state['gest.3h'] == 'scroll_move')
assert(kuwai.gesture('3h', 'bogus'):find('not a choice'))
assert(kuwai.gesture('nope', 'off'):find('unknown gesture'))

local r2 = load_input({ state = { ['gest.3h'] = 'off', ['gest.3v'] = 'volume', ['gest.3p'] = 'off', ['gest.4v'] = 'off' } })
assert(find_g(r2.gestures, 3, 'horizontal', nil) == nil, '3h turned off')
assert(find_g(r2.gestures, 3, 'pinchin', nil) == nil, '3p turned off')
assert(find_g(r2.gestures, 4, 'vertical', nil) == nil, '4v turned off')
local g3v_vol = find_g(r2.gestures, 3, 'vertical', nil)
assert(g3v_vol, '3v remapped to volume')
g3v_vol.action.start()
g3v_vol.action.update({ delta = { x = 0, y = -20 }, time_ms = 10 })
assert(r2.commands[1] == 'wpctl set-volume -l 1.0 @DEFAULT_AUDIO_SINK@ 2%+')

print('input devices and gesture controls pass')
