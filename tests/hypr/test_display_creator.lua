package.path = "hypr/?.lua;hypr/?/init.lua;" .. package.path

local fails = 0
local function check(cond, what)
	if not cond then
		fails = fails + 1
		print("FAIL " .. what)
	end
end

local ICC = "/kw-home/.local/share/kuwai-data/icc/dell-inc-dell-u2723qe.icc"

local function screens()
	return {
		{ name = "DP-1", hardware_details = { hdr = true }, description = "Dell Inc. DELL U2723QE", width = 2560, height = 1440, refresh_rate = 200, scale = 1, x = 0, y = 0,
			available_modes = { { width = 2560, height = 1440, refresh_rate = 200 }, { width = 2560, height = 1440, refresh_rate = 120 } } },
		{ name = "eDP-1", description = "Built-in Panel", width = 2560, height = 1440, refresh_rate = 165, scale = 1, x = 2560, y = 0,
			available_modes = { { width = 2560, height = 1440, refresh_rate = 165 }, { width = 2560, height = 1440, refresh_rate = 60 } } },
	}
end

local function fresh(opts)
	opts = opts or {}
	for k in pairs(package.loaded) do
		if k:match("^kuwai") then
			package.loaded[k] = nil
		end
	end
	_G.__kuwai_raw_monitor, _G.kuwai = nil, nil
	local env = { calls = {}, reloads = 0, execs = {}, syncs = 0, cfg = nil }
	local K = { state = opts.state or {}, home = "/kw-home", night_off = "NIGHT_OFF", colour_apps = {} }
	function K.set_state(k, v)
		K.state[k] = v ~= nil and tostring(v) or nil
	end
	function K.feature(name)
		return name == "auto_display"
	end
	function K.config(c)
		env.cfg = c
	end
	function K.json_str(v)
		return '"' .. tostring(v) .. '"'
	end
	function K.notify() end
	function K.err(m)
		error(m)
	end
	function K.exists(p)
		return opts.profile ~= false and p == ICC
	end
	function K.ac_online()
		return true
	end
	function K.defer() end
	function K.night_sync()
		env.syncs = env.syncs + 1
	end
	package.loaded["kuwai.core"] = K
	local mons = screens()
	_G.hl = {
		dsp = { reload_config = function() return "reload" end },
		monitor = function(spec)
			local copy = {}
			for k, v in pairs(spec) do
				copy[k] = v
			end
			env.calls[#env.calls + 1] = copy
		end,
		get_monitors = function() return mons end,
		get_windows = function() return {} end,
		on = function() end,
		timer = function() end,
		dispatch = function(a)
			if a == "reload" then
				env.reloads = env.reloads + 1
			end
		end,
		exec_cmd = function(c)
			env.execs[#env.execs + 1] = c
		end,
	}
	local D = require("kuwai.display")
	if opts.ruled then
		hl.monitor({ output = "eDP-1", mode = "2560x1440@165", scale = 1 })
	end
	env.K, env.D = K, D
	function env.reset()
		env.calls, env.reloads, env.execs, env.syncs, env.cfg = {}, 0, {}, 0, nil
	end
	function env.by_output()
		local out = {}
		for _, c in ipairs(env.calls) do
			out[c.output] = c
		end
		return out
	end
	env.reset()
	return env
end

do
	local env = fresh()
	local names = " " .. kuwai.displays() .. " "
	for _, p in ipairs({ "everyday", "accurate", "design", "photo", "video", "movie", "gaming", "battery" }) do
		check(names:find(" " .. p .. " ", 1, true), "kuwai.displays lists " .. p)
	end
	check(env.D.creative("design") and env.D.creative("photo") and env.D.creative("video") and env.D.creative("accurate"), "the four creator presets are creative")
	check(not env.D.creative("everyday") and not env.D.creative("movie") and not env.D.creative("gaming"), "plain presets are not creative")
end

do
	local options = { profile = false, state = { display = "accurate" } }
	local env = fresh(options)
	env.D.apply()
	check(not env.by_output()["DP-1"], "no ICC before the profile is installed")
	options.profile = true
	kuwai.display("accurate")
	check(env.by_output()["DP-1"].icc == ICC and env.reloads == 0, "reselecting Accurate picks up a newly installed profile")
end

do
	local env = fresh({ state = { display = "photo" } })
	env.K.night_sync = nil
	env.K.setting = function(key) return key == "screenDim" end
	env.K.day_light = function() return "DIM_ONLY" end
	kuwai.display("everyday")
	check(env.execs[1] == "DIM_ONLY", "leaving photo restores dim even with Night Shift scheduling disabled")
end

for _, p in ipairs({ "accurate", "design", "photo", "video" }) do
	local env = fresh()
	env.K.state.display = p
	env.K.state.display_hdr = "on"
	env.D.apply()
	local m = env.by_output()
	check(m["DP-1"] and m["DP-1"].icc == ICC, p .. ": the measured profile loads on the screen it was made for")
	check(not (m["eDP-1"] and m["eDP-1"].icc), p .. ": a screen with no profile gets none")
	check(not (m["DP-1"] and m["DP-1"].cm == "hdredid"), p .. ": HDR is held off")
	check(kuwai.display_hdr() == "paused", p .. ": HDR reads paused")
	check(env.cfg and env.cfg.render and env.cfg.render.send_content_type == false, p .. ": no fullscreen content hints")
	check(env.cfg and env.cfg.render and env.cfg.render.direct_scanout == 0, p .. ": fullscreen can't skip colour management")
	check(env.execs[#env.execs] == "NIGHT_OFF", p .. ": warmth and dim go neutral")
	check(env.D.holds_light(), p .. ": light is held for automation")
end

do
	local env = fresh()
	env.K.state.display = "video"
	env.D.apply()
	check(env.by_output()["DP-1"].mode == "2560x1440@120", "video: external screen at 120 Hz")
	check(env.by_output()["eDP-1"] == nil, "video: built-in panel keeps its rate")
	env.K.state.display = "design"
	env.reset()
	env.D.apply()
	check(env.by_output()["DP-1"].mode == "2560x1440@200", "design: external screen keeps its configured rate")
end

do
	local env = fresh()
	kuwai.display("design")
	check(env.reloads == 1 and env.syncs == 0, "everyday → design reloads once and holds light")
	check(env.execs[1] == "NIGHT_OFF", "entering design sends neutral light")
	env.reset()
	kuwai.display("photo")
	check(env.reloads == 0, "design → photo needs no reload")
	check(env.syncs == 0, "design → photo keeps light held")
	check(env.by_output()["DP-1"] and env.by_output()["DP-1"].icc == ICC, "design → photo keeps the profile on")
	env.reset()
	kuwai.display("video")
	check(env.reloads == 0, "photo → video needs no reload")
	check(env.by_output()["DP-1"].mode == "2560x1440@120", "photo → video moves the external screen to 120 Hz")
	env.reset()
	kuwai.display("accurate")
	check(env.reloads == 0, "video → accurate needs no reload")
	check(env.by_output()["DP-1"].mode == "2560x1440@200", "video → accurate restores the configured rate")
	env.reset()
	kuwai.display("everyday")
	check(env.reloads == 1, "accurate → everyday reloads to restore render settings")
	check(env.syncs == 1, "leaving the creator presets restores warmth and dim")
	env.reset()
	kuwai.display("gaming")
	check(env.reloads == 1, "gaming always reloads")
	env.reset()
	kuwai.display("everyday")
	check(env.reloads == 1, "leaving gaming always reloads")
end

do
	local env = fresh({ ruled = true })
	kuwai.display("battery")
	check(env.reloads == 0, "everyday → battery needs no reload")
	check(env.by_output()["eDP-1"] and env.by_output()["eDP-1"].mode == "2560x1440@60", "battery sets the ruled panel to 60 Hz without a reload")
	env.reset()
	kuwai.display("everyday")
	check(env.reloads == 0, "battery → everyday needs no reload")
	check(env.by_output()["eDP-1"] and env.by_output()["eDP-1"].mode == "2560x1440@165", "battery → everyday restores the ruled panel's rate")
	env.reset()
	kuwai.display("movie")
	check(env.reloads == 0, "everyday → movie needs no reload")
	check(env.by_output()["DP-1"].mode == "2560x1440@120", "movie still reaches 120 Hz without a reload")
end

do
	local env = fresh()
	check(kuwai.screen("eDP-1", "icc", "always"):find("no ICC profile"), "always is refused for a screen with no profile")
	check(env.K.state["screen.edp-1.icc"] == nil, "a refused always saves nothing")
	check(kuwai.screen("DP-1", "icc", "sometimes"):find("always or creator"), "a junk icc value is refused")
	check(kuwai.screen("DP-1", "icc", "always"):find("SDR presets except Game"), "always is taken for a profiled screen")
	check(env.K.state["screen.dp-1.icc"] == "always" and env.reloads == 1, "always persists and reloads once")
	kuwai.screen("DP-1", "icc", "always")
	check(env.reloads == 1, "asking again changes nothing")
	env.reset()
	env.D.apply()
	check(env.by_output()["DP-1"] and env.by_output()["DP-1"].icc == ICC, "always: the profile loads in everyday")
	local j = kuwai.screens_json()
	check(j:find('"name":"DP%-1"[^}]-"profile":true,"profileSelected":true,"profileUse":"always","hdr":false'), "screens_json says DP-1 is profiled and selected")
	check(j:find('"name":"eDP%-1"[^}]-"profile":false,"profileSelected":false,"profileUse":"creator"'), "screens_json says eDP-1 has none")
	env.K.state.display = "gaming"
	env.reset()
	env.D.apply()
	check(not (env.by_output()["DP-1"] and env.by_output()["DP-1"].icc), "always: Game skips the profile")
	env.K.state.display = nil
	env.K.state.display_hdr = "on"
	env.reset()
	env.D.apply()
	local dp = env.by_output()["DP-1"]
	check(dp and dp.cm == "hdredid" and not dp.icc, "always: HDR wins over the SDR profile")
	check(kuwai.screens_json():find('"name":"DP%-1"[^}]-"profileSelected":false,"profileUse":"always","hdr":true'), "screens_json says the profile is off while HDR is on")
	check(kuwai.screen("DP-1", "icc", "creator"):find("Accurate presets only"), "creator puts it back")
	check(env.K.state["screen.dp-1.icc"] == nil, "creator clears the saved choice")
end

do
	local env = fresh()
	env.K.state.display = "photo"
	local rows = kuwai.display_profiles()
	check(rows:find("DP%-1\tDell Inc%. DELL U2723QE\t" .. ICC:gsub("%p", "%%%0") .. "\tyes\tselected\tcreator"), "profile list: found and selected under photo")
	check(rows:find("eDP%-1\tBuilt%-in Panel\t[^\t]+\tno\tidle\tcreator"), "profile list: none on the panel")
end

do
	local env = fresh()
	local m = hl.get_monitors()[1]
	m.description = "Dell Inc. DELL U2723QE 123ABC"
	check(kuwai.display_icc_targets():find('["DP-1","dell-inc-dell-u2723qe-123abc"]', 1, true), "ICC import distinguishes identical models by unit")
	check(env.D.icc_for(m) == ICC, "existing model profile remains the fallback")
end

if fails > 0 then
	os.exit(1)
end
print("ok test_display_creator")
