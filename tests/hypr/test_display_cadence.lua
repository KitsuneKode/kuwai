package.path = "hypr/?.lua;hypr/?/init.lua;" .. package.path

local fails = 0
local function check(cond, what)
	if not cond then
		fails = fails + 1
		print("FAIL " .. what)
	end
end

local ACER_DESC = "Acer Technologies XV272U X1 ABCD1234"
local PANEL_DESC = "California Institute of Technology 0x1509"

local function modes(w, h, list)
	local out = {}
	for _, r in ipairs(list) do
		out[#out + 1] = { width = w, height = h, refresh_rate = r }
	end
	return out
end

local function acer()
	local am = modes(2560, 1440, { 59.95, 200, 180, 165, 144, 120 })
	for _, x in ipairs(modes(1920, 1080, { 119.88, 60, 59.94, 50 })) do
		am[#am + 1] = x
	end
	return { name = "DP-3", description = ACER_DESC, enabled = true, width = 2560, height = 1440, refresh_rate = 200, scale = 1,
		x = 1920, y = 0, hardware_details = { hdr = true }, available_modes = am }
end

local function panel(rates)
	return { name = "eDP-1", description = PANEL_DESC, enabled = true, width = 2560, height = 1440, refresh_rate = 165.00301,
		scale = 4 / 3, x = 0, y = 360, hardware_details = { hdr = false }, available_modes = modes(2560, 1440, rates or { 165, 60 }) }
end

local function owner_rules()
	return {
		{ output = "desc:" .. PANEL_DESC, mode = "2560x1440@165", position = "0x360", scale = 4 / 3, vrr = 3 },
		{ output = "desc:" .. ACER_DESC, mode = "2560x1440@200", position = "1920x0", scale = 1, vrr = 3, bitdepth = 10, cm = "srgb",
			max_luminance = 400, max_avg_luminance = 350, min_luminance = 0.4, sdr_max_luminance = 140 },
	}
end

local function target(mons, output)
	for _, m in ipairs(mons) do
		if m.name == output or ("desc:" .. (m.description or "")):sub(1, #output) == output then
			return m
		end
	end
end

local function boot(mons, state, rules)
	for k in pairs(package.loaded) do
		if k:match("^kuwai") then
			package.loaded[k] = nil
		end
	end
	_G.__kuwai_raw_monitor, _G.kuwai = nil, nil
	local env = { calls = {}, reloads = 0, mons = mons, handlers = {}, timers = {} }
	local K = { state = state, home = "/kw-home", night_off = "NIGHT_OFF", colour_apps = {} }
	function K.set_state(k, v)
		K.state[k] = v ~= nil and tostring(v) or nil
	end
	function K.feature(name)
		return name == "auto_display"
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
	function K.ac_online()
		return true
	end
	function K.defer() end
	function K.night_sync() end
	package.loaded["kuwai.core"] = K
	local loading = true
	_G.hl = {
		dsp = { reload_config = function() return "reload" end },
		monitor = function(spec)
			local copy = {}
			for k, v in pairs(spec) do
				copy[k] = v
			end
			if not loading then
				env.calls[#env.calls + 1] = copy
			end
			local m = target(env.mons, spec.output)
			local hz = tonumber(tostring(spec.mode or ""):match("@([%d%.]+)"))
			if m and hz and not loading then
				for _, am in ipairs(m.available_modes) do
					if am.width == m.width and am.height == m.height and math.abs(am.refresh_rate - hz) < 0.5 then
						m.refresh_rate = am.refresh_rate
					end
				end
			end
			if m and spec.scale then
				m.scale = spec.scale
			end
		end,
		get_monitors = function()
			local live = {}
			for _, m in ipairs(env.mons) do
				if m.enabled ~= false then
					live[#live + 1] = m
				end
			end
			return live
		end,
		get_windows = function() return {} end,
		on = function(event, cb) env.handlers[event] = cb end,
		timer = function(cb) env.timers[#env.timers + 1] = cb end,
		dispatch = function(a)
			if a == "reload" then
				env.reloads = env.reloads + 1
			end
		end,
		exec_cmd = function() end,
	}
	env.D = require("kuwai.display")
	env.K = K
	for _, spec in ipairs(rules or {}) do
		local fresh_spec = {}
		for k, v in pairs(spec) do
			fresh_spec[k] = v
		end
		hl.monitor(fresh_spec)
	end
	loading = false
	function env.reset()
		env.calls, env.reloads = {}, 0
	end
	function env.by_output()
		local out = {}
		for _, c in ipairs(env.calls) do
			out[c.output] = c
		end
		return out
	end
	function env.real_reload()
		local again = boot(env.mons, env.K.state, rules)
		again.D.apply()
		return again
	end
	return env
end

local function mode_of(env, output)
	local c = env.by_output()[output]
	return c and c.mode
end

local function rate_of(env, name)
	for _, m in ipairs(env.mons) do
		if m.name == name then
			return m.refresh_rate
		end
	end
end

do
	local D = boot({ acer(), panel() }, {}).D
	check(D.cadence_score(120) == 3 and D.cadence_score(119.88) == 3, "120 Hz is even for 24, 30 and 60 fps (NTSC too)")
	check(D.cadence_score(59.95) == 2 and D.cadence_score(60) == 2, "60 Hz is even for 30 and 60 fps")
	check(D.cadence_score(200) == 0 and D.cadence_score(165) == 0, "200 and 165 Hz judder every common frame rate")
	check(D.cadence_score(144) == 1 and D.cadence_score(180) == 2, "144 suits 24 fps only, 180 suits 30 and 60")
	check(D.cadence_rate({ 59.95, 200, 180, 165, 144, 120 }, 200) == 120, "the Acer's best cadence rate is 120")
	check(D.cadence_rate({ 165, 60 }, 165) == 60, "a 165/60 panel falls back to 60")
	check(D.cadence_rate({ 165, 120, 60 }, 165) == 120, "a panel with 120 uses it")
	check(D.cadence_rate({ 240, 120 }, 240) == nil, "a screen already even keeps its rate")
	check(D.cadence_rate({ 240, 120, 60 }, 200) == 240, "the even rate nearest the configured one wins")
	check(D.hz_text(59.95) == "59.95" and D.hz_text(165.00301) == "165", "rates print as Hyprland mode text")
end

for _, preset in ipairs({ "movie", "video" }) do
	local env = boot({ acer(), panel() }, {}, owner_rules())
	env.D.apply()
	check(#env.calls == 0, preset .. ": everyday at configured rates applies nothing")
	kuwai.display(preset)
	env.D.apply()
	local acer_call = env.by_output()["desc:" .. ACER_DESC]
	check(acer_call and acer_call.mode == "2560x1440@120", preset .. ": the Acer moves to 120 Hz")
	check(acer_call and acer_call.bitdepth == 10 and acer_call.cm == "srgb" and acer_call.scale == 1, preset .. ": the Acer keeps 10-bit, sRGB and its scale")
	check(acer_call and acer_call.vrr == 3 and acer_call.max_luminance == 400, preset .. ": VRR and luminance stay the owner's")
	check(not env.by_output()["desc:" .. PANEL_DESC], preset .. ": the laptop keeps its configured 165 Hz beside an external screen")
	check(rate_of(env, "eDP-1") > 164, preset .. ": the panel is still at 165 Hz")
	kuwai.display("everyday")
	if env.reloads > 0 then
		env = env.real_reload()
	end
	check(rate_of(env, "DP-3") == 200, preset .. " → everyday: the Acer is back at 200 Hz")
end

do
	local env = boot({ panel() }, {}, owner_rules())
	kuwai.display("movie")
	local p = env.by_output()["desc:" .. PANEL_DESC]
	check(p and p.mode == "2560x1440@60", "laptop alone: Movie takes the panel to 60 Hz")
	check(p and p.scale == 4 / 3 and p.vrr == 3, "laptop alone: scale 4/3 and VRR survive")
	env.reset()
	kuwai.display("everyday")
	p = env.by_output()["desc:" .. PANEL_DESC]
	check(p and p.mode == "2560x1440@165" and rate_of(env, "eDP-1") == 165, "laptop alone: leaving Movie restores 165 Hz")
	env.reset()
	kuwai.display("everyday")
	check(#env.calls == 0, "reselecting everyday changes nothing")
end

do
	local env = boot({ panel() }, {}, owner_rules())
	kuwai.display("movie")
	env.mons[2] = acer()
	env.handlers["monitor.added"](env.mons[2])
	env.timers[#env.timers]()
	check(rate_of(env, "DP-3") == 120 and rate_of(env, "eDP-1") == 165, "docking during playback moves the cadence choice to the Acer")
	env.mons[2] = nil
	env.handlers["monitor.removed"]("DP-3")
	env.timers[#env.timers]()
	check(rate_of(env, "eDP-1") == 60, "undocking during playback picks 60 Hz again")
	kuwai.display("everyday")
	check(rate_of(env, "eDP-1") == 165, "the desktop restores the laptop rate after undocking")
end

do
	local env = boot({ panel() }, {}, {})
	kuwai.screen("eDP-1", "scale", "1.3333333333333333")
	local saved = tonumber(env.K.state["screen.edp-1.scale"])
	check(saved and math.abs(saved - 4/3) < 1e-9, "saving scale preserves the full QHD fraction")
end

do
	local env = boot({ panel({ 165, 120, 60 }) }, {}, owner_rules())
	kuwai.display("video")
	env.D.apply()
	check(mode_of(env, "desc:" .. PANEL_DESC) == "2560x1440@120", "laptop alone with 120 Hz: Video picks 120 over 60")
end

do
	local mons = { acer(), panel() }
	mons[2].enabled = false
	local env = boot(mons, {}, owner_rules())
	kuwai.display("movie")
	check(mode_of(env, "desc:" .. ACER_DESC) == "2560x1440@120", "lid shut: the Acer still gets 120 Hz")
	check(not env.by_output()["desc:" .. PANEL_DESC], "lid shut: the disabled panel is left alone")
end

do
	local env = boot({ acer(), panel() }, {}, owner_rules())
	kuwai.display("movie")
	check(rate_of(env, "DP-3") == 120, "movie caps the Acer at 120")
	kuwai.display("gaming")
	check(env.reloads == 1, "movie → gaming is a real reload")
	env = env.real_reload()
	check(rate_of(env, "DP-3") == 200, "movie → gaming: the real reload drops the 120 Hz cap")
	check(rate_of(env, "eDP-1") > 164, "movie → gaming: the panel stays at 165 Hz")
	kuwai.display("everyday")
	env = env.real_reload()
	check(rate_of(env, "DP-3") == 200, "gaming → desktop: the Acer stays at 200 Hz")
	env.reset()
	env.D.apply()
	check(#env.calls == 0, "back on the desktop, a second apply changes nothing")
end

do
	local env = boot({ acer(), panel() }, {}, owner_rules())
	kuwai.display("battery")
	check(mode_of(env, "desc:" .. PANEL_DESC) == "2560x1440@60", "battery: the panel goes to 60 Hz")
	check(not env.by_output()["desc:" .. ACER_DESC], "battery: the Acer is left alone")
	env.reset()
	kuwai.display("movie")
	check(mode_of(env, "desc:" .. PANEL_DESC) == "2560x1440@165", "battery → movie: the panel returns to 165 Hz beside the Acer")
	check(mode_of(env, "desc:" .. ACER_DESC) == "2560x1440@120", "battery → movie: the Acer moves to 120 Hz")
end

do
	local state = {}
	local env = boot({ acer(), panel() }, state)
	kuwai.display("movie")
	local a = env.by_output()["DP-3"]
	check(a and a.mode == "2560x1440@120", "no monitors.lua: movie takes the Acer to 120 Hz")
	check(a and a.scale == 1 and a.position == "1920x0", "no monitors.lua: the Acer keeps its scale and place")
	check(state["screen.dp-3.held"] == "2560x1440@200|" .. ACER_DESC, "no monitors.lua: the Acer's own rate is remembered")
	env = env.real_reload()
	check(rate_of(env, "DP-3") == 120, "no monitors.lua: a reload inside Movie keeps 120 Hz")
	kuwai.display("gaming")
	env = env.real_reload()
	check(rate_of(env, "DP-3") == 200, "no monitors.lua: movie → gaming over a real reload restores 200 Hz")
	check(state["screen.dp-3.held"] == nil, "no monitors.lua: the remembered rate is dropped once restored")
	kuwai.display("everyday")
	env = env.real_reload()
	env.reset()
	env.D.apply()
	check(#env.calls == 0 and rate_of(env, "DP-3") == 200, "no monitors.lua: back on the desktop nothing is held")
end

do
	local state = {}
	local env = boot({ panel() }, state)
	kuwai.display("movie")
	local p = env.by_output()["eDP-1"]
	check(p and p.mode == "2560x1440@60" and p.scale == 4 / 3, "no monitors.lua, laptop alone: 60 Hz at scale 4/3")
	kuwai.display("gaming")
	env = env.real_reload()
	check(rate_of(env, "eDP-1") == 165, "no monitors.lua, laptop alone: gaming over a reload restores 165 Hz")
end

do
	local state = { ["screen.desc-acer-technologies-xv272u-x1-abcd1234.rate"] = "144" }
	local env = boot({ acer(), panel() }, state, owner_rules())
	env.D.apply()
	check(rate_of(env, "DP-3") == 144, "a saved 144 Hz override applies")
	kuwai.display("movie")
	check(rate_of(env, "DP-3") == 120, "movie lifts the 144 Hz override to 120 for 30 and 60 fps")
	kuwai.display("everyday")
	check(rate_of(env, "DP-3") == 144, "leaving movie returns to the owner's 144 Hz")
	state["screen.desc-acer-technologies-xv272u-x1-abcd1234.rate"] = "120"
	env = env.real_reload()
	env.reset()
	kuwai.display("movie")
	check(not env.by_output()["desc:" .. ACER_DESC], "an owner already at 120 Hz gets no modeset for movie")
end

do
	local env = boot({ acer(), panel() }, { display_hdr = "on" }, owner_rules())
	kuwai.display("movie")
	local a = env.by_output()["desc:" .. ACER_DESC]
	check(a and a.sdr_max_luminance == 140 and a.sdrbrightness == 1 and a.sdrsaturation == 1, "HDR preserves SDR white and neutral multipliers")
	check(a and a.cm == "hdredid" and a.bitdepth == 10, "movie keeps the owner's HDR choice and 10-bit")
	env = boot({ acer(), panel() }, {}, owner_rules())
	kuwai.display("movie")
	a = env.by_output()["desc:" .. ACER_DESC]
	check(a and a.cm == "srgb", "movie never turns HDR on by itself")
end

if fails > 0 then
	os.exit(1)
end
print("ok test_display_cadence")
