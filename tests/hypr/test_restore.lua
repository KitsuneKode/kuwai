package.path = "hypr/?.lua;hypr/?/init.lua;" .. package.path

local files, removed = {}, {}
local real_remove = os.remove
os.remove = function(p) removed[p], files[p] = true, nil end

local ID = "dell-inc-dell-u2723qe-7x1"
local mons, handlers, calls, timers
local function start(state)
	for k in pairs(package.loaded) do
		if k:match("^kuwai") then package.loaded[k] = nil end
	end
	_G.__kuwai_raw_monitor, _G.kuwai = nil, nil
	handlers, calls, timers = {}, {}, {}
	local K = { state = state, state_dir = "/kw/state", home = "/kw", night_off = "", colour_apps = {} }
	function K.set_state(k, v) K.state[k] = v ~= nil and tostring(v) or nil end
	function K.read(p) return files[p] end
	function K.feature() return false end
	function K.config() end
	function K.json_str(v) return '"' .. tostring(v) .. '"' end
	function K.notify() end
	function K.err(m) error(m) end
	function K.exists() return false end
	function K.ac_online() return true end
	function K.defer() end
	package.loaded["kuwai.core"] = K
	_G.hl = {
		dsp = { reload_config = function() end },
		monitor = function(spec) calls[#calls + 1] = spec end,
		get_monitors = function() return mons end,
		get_windows = function() return {} end,
		on = function(ev, f) handlers[ev] = f end,
		timer = function(f) timers[#timers + 1] = f end,
		dispatch = function() end,
		exec_cmd = function() end,
	}
	require("kuwai.display")
	require("kuwai.restore")
	return K
end

local function dell()
	return { name = "DP-3", description = "Dell Inc. DELL U2723QE 7X1", width = 3840, height = 2160, refresh_rate = 60, scale = 1, x = 0, y = 0,
		available_modes = { { width = 3840, height = 2160, refresh_rate = 60 }, { width = 3840, height = 2160, refresh_rate = 119.88 } } }
end

mons = { dell() }
local K = start({ ["later." .. ID .. ".scale"] = "1.5", ["later." .. ID .. ".rate"] = "120", ["later." .. ID .. ".place"] = "left", ["later.tv.scale"] = "2" })
assert(kuwai.screens_saved():find('"id":"' .. ID .. '","name":"DP-3"', 1, true), kuwai.screens_saved())
handlers["monitor.added"](mons[1])
assert(K.state["screen.dp-3.scale"] == "1.5" and K.state["screen.dp-3.rate"] == "120" and K.state["screen.dp-3.place"] == "left", "a screen takes what was kept for it")
assert(#calls > 0 and calls[#calls].scale == 1.5, "and is shown that way")
assert(not K.state["later." .. ID .. ".scale"] and not K.state["later." .. ID .. ".place"], "once")
assert(K.state["later.tv.scale"] == "2", "another one's stays")

mons = { dell() }
K = start({ ["later." .. ID .. ".scale"] = "40", ["later." .. ID .. ".rate"] = "999", ["later." .. ID .. ".place"] = "mirror" })
handlers["monitor.added"](mons[1])
assert(not K.state["screen.dp-3.scale"] and not K.state["screen.dp-3.rate"] and not K.state["screen.dp-3.place"], "a scale, a rate or a place it can't have is dropped")

mons = {}
K = start({ ["feature.wobble"] = "on", sharing = "1" })
assert(kuwai.take_state() == "nothing", "no file, nothing to take")
files["/kw/state/state.incoming"] = "feature.wobble=\nptr.speed=0.5\nlater.tv.rate=120\nsharing=0\nwsbase.DP-3=4\nfeature.overview=$(id)\nmotion=reduced\n"
assert(kuwai.take_state() == "taken 4", "only choices somebody can carry over are taken")
assert(K.state["feature.wobble"] == nil and K.state["ptr.speed"] == "0.5" and K.state["later.tv.rate"] == "120" and K.state.motion == "reduced")
assert(K.state.sharing == "1" and not K.state["wsbase.DP-3"] and not K.state["feature.overview"], "the rest of the session is left alone")
assert(removed["/kw/state/state.incoming"], "the file is used once")

os.remove = real_remove
print("ok: a saved machine's screens and choices are taken")
