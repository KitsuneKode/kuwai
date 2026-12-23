package.path = "hypr/?.lua;hypr/?/init.lua;" .. package.path

local fails = 0
local function check(cond, what)
	if not cond then
		fails = fails + 1
		print("FAIL " .. what)
	end
end

local function fresh(opts)
	for k in pairs(package.loaded) do
		if k:match("^kuwai") then
			package.loaded[k] = nil
		end
	end
	_G.__kuwai_raw_monitor, _G.kuwai = nil, {}
	local ac = opts.ac and "1" or "0"
	local reloads, monitor_calls, timers, deferred, mode_calls = 0, {}, {}, {}, {}
	local windows = opts.windows or {}
	local K = {
		gpu = {
			batteries = { "/sys/class/power_supply/BAT9" },
			supplies = { "/sys/class/power_supply/ACAD", "/sys/class/power_supply/ucsi-source-psy-USBC000:001" },
		},
		state = opts.state or {},
		home = "/tmp/kuwai-test-home",
		night_off = "true",
		colour_apps = { "^gimp" },
	}
	function K.set_state(k, v)
		K.state[k] = v ~= nil and tostring(v) or nil
	end
	function K.feature(name)
		return name == "auto_battery" or name == "auto_display"
	end
	function K.config() end
	function K.json_str(v)
		return '"' .. tostring(v) .. '"'
	end
	function K.notify() end
	function K.err(m)
		error(m)
	end
	function K.exists()
		return false
	end
	function K.read_line(p)
		if p == "/sys/class/power_supply/ACAD/online" then
			if opts.usb then return "0" end
			return ac
		elseif opts.usb and p == "/sys/class/power_supply/ucsi-source-psy-USBC000:001/online" then
			return ac
		end
	end
	function K.defer(f)
		deferred[#deferred + 1] = f
	end
	package.loaded["kuwai.core"] = K

	_G.hl = {
		dsp = {
			reload_config = function()
				return "reload"
			end,
			no_op = function()
				return "noop"
			end,
		},
		monitor = function(spec)
			local copy = {}
			for k, v in pairs(spec) do
				copy[k] = v
			end
			monitor_calls[#monitor_calls + 1] = copy
		end,
		get_monitors = function()
			return opts.monitors
		end,
		get_windows = function()
			return windows
		end,
		get_active_window = function()
			return nil
		end,
		get_cursor_pos = function()
			return { x = 0, y = 0 }
		end,
		get_active_monitor = function()
			return opts.monitors[1]
		end,
		window_rule = function() end,
		layer_rule = function() end,
		on = function() end,
		timer = function(f, spec)
			timers[#timers + 1] = { fn = f, spec = spec }
		end,
		dispatch = function(a)
			if a == "reload" then
				reloads = reloads + 1
			end
		end,
		exec_cmd = function() end,
	}

	require("kuwai.automation")
	K.display = require("kuwai.display")
	function kuwai.mode(name)
		mode_calls[#mode_calls + 1] = name
		K.set_state("mode", name)
		hl.dispatch(hl.dsp.reload_config())
	end
	for _, f in ipairs(deferred) do
		f()
	end
	return {
		K = K,
		D = K.display,
		set_ac = function(on)
			ac = on and "1" or "0"
		end,
		poll_ac = function()
			for _, t in ipairs(timers) do
				if t.spec and t.spec.timeout == 15000 then
					t.fn()
				end
			end
		end,
		reloads = function()
			return reloads
		end,
		reset_counts = function()
			reloads = 0
			monitor_calls = {}
			mode_calls = {}
		end,
		mode_calls = function()
			return mode_calls
		end,
		monitor_calls = function()
			return monitor_calls
		end,
	}
end

do
	local edp = {
		name = "eDP-1",
		description = "Built-in Panel",
		width = 2560,
		height = 1440,
		refresh_rate = 165,
		scale = 1,
		x = 0,
		y = 0,
		available_modes = {
			{ width = 2560, height = 1440, refresh_rate = 165 },
			{ width = 2560, height = 1440, refresh_rate = 60 },
		},
	}
	local env = fresh({ ac = true, monitors = { edp }, state = { mode = "focus", ac_last = "1" } })
	env.reset_counts()
	env.set_ac(false)
	env.poll_ac()
	check(env.K.state.display_auto == "battery", "unplug sets display_auto=battery immediately")
	check(env.K.state.mode == "battery", "unplug switches mode to battery")
	check(env.reloads() == 1, "unplug combines mode and 60 Hz display preset into one reload")

	env.reset_counts()
	env.set_ac(true)
	env.poll_ac()
	check(env.K.state.display_auto == nil, "replug clears display_auto immediately")
	check(env.K.state.mode == "focus", "replug restores previous mode")
	check(env.reloads() == 1, "replug combines mode and refresh restore into one reload")

	local usb = fresh({ ac = true, usb = true, monitors = { edp }, state = { mode = "focus", ac_last = "1" } })
	check(usb.K.state.mode == "focus", "a live USB-C source wins over the offline barrel connector")
	usb.set_ac(false)
	usb.poll_ac()
	check(usb.K.state.mode == "battery", "disconnecting USB-C switches to battery")
	usb.set_ac(true)
	usb.poll_ac()
	check(usb.K.state.mode == "focus", "reconnecting USB-C restores focus")
	usb.K.read_line = function() return nil end
	usb.poll_ac()
	check(usb.K.ac_online() == nil and usb.K.state.mode == "focus", "a missing reading does not force battery mode")
	usb.K.read_line = function(path)
		if path == "/sys/class/power_supply/BAT9/status" then return "Discharging" end
	end
	usb.poll_ac()
	check(usb.K.state.mode == "battery", "battery status covers a charger that disappeared")
end

do
	local edp = {
		name = "eDP-1",
		description = "Built-in Panel",
		width = 2560,
		height = 1440,
		refresh_rate = 165,
		scale = 1,
		x = 0,
		y = 0,
		available_modes = {
			{ width = 2560, height = 1440, refresh_rate = 165 },
			{ width = 2560, height = 1440, refresh_rate = 60 },
		},
	}
	local env = fresh({
		ac = true,
		monitors = { edp },
		state = { mode = "focus", ac_last = "1", display_auto = "accurate" },
		windows = { { address = "0x1", class = "gimp" } },
	})
	env.reset_counts()
	env.set_ac(false)
	env.poll_ac()
	check(env.K.state.display_auto == "accurate", "colour app keeps accurate preset on unplug")
	check(env.reloads() == 1, "unplug with colour app still reloads once for battery look mode")
end

do
	local oled = {
		name = "eDP-1",
		description = "LTPO Panel",
		width = 2880,
		height = 1800,
		refresh_rate = 120,
		scale = 1,
		x = 0,
		y = 0,
		available_modes = {
			{ width = 2880, height = 1800, refresh_rate = 120 },
			{ width = 2880, height = 1800, refresh_rate = 48.01 },
		},
	}
	local env = fresh({ ac = false, monitors = { oled }, state = { display = "battery", ac_last = "0" } })
	env.reset_counts()
	env.D.apply()
	local calls = env.monitor_calls()
	check(calls[1] and calls[1].mode == "2880x1800@48", "panel without 60 Hz falls back to lowest low-power mode (48 Hz)")
end

if fails > 0 then
	os.exit(1)
end
print("ok test_battery_display_policy")
