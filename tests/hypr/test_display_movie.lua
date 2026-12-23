package.path = "hypr/?.lua;hypr/?/init.lua;" .. package.path

local DP3 = { name = "DP-3", width = 2560, height = 1440, available_modes = {
	{ width = 2560, height = 1440, refresh_rate = 200 }, { width = 2560, height = 1440, refresh_rate = 120 } } }
local EDP = { name = "eDP-1", width = 2560, height = 1440, available_modes = {
	{ width = 2560, height = 1440, refresh_rate = 165 }, { width = 2560, height = 1440, refresh_rate = 60 } } }

local W, active, timers, modes, cms, last_cfg, reloads, handlers
local function fresh(state)
	for k in pairs(package.loaded) do
		if k:match("^kuwai") then package.loaded[k] = nil end
	end
	_G.__kuwai_raw_monitor, _G.kuwai = nil, nil
	W, active, timers, modes, cms, last_cfg, reloads, handlers = {}, nil, {}, {}, {}, {}, 0, {}
	local K = { state = state or {}, home = "/nonexistent", night_off = "true", colour_apps = {} }
	function K.set_state(k, v) K.state[k] = v ~= nil and tostring(v) or nil end
	function K.feature(name) return name == "auto_display" end
	function K.config(c) last_cfg = c end
	function K.notify() end
	function K.err(m) error(m) end
	function K.exists() return false end
	function K.ac_online() return true end
	function K.defer() end
	package.loaded["kuwai.core"] = K
	_G.hl = {
		dsp = { reload_config = function() return "reload" end },
		monitor = function(spec) modes[spec.output] = spec.mode; cms[spec.output] = spec.cm end,
		get_monitors = function() return { DP3, EDP } end,
		get_windows = function() return W end,
		get_active_window = function() return active end,
		on = function(ev, f) handlers[ev] = f end,
		timer = function(f) timers[#timers + 1] = f end,
		dispatch = function(a) if a == "reload" then reloads = reloads + 1 end end,
		exec_cmd = function() end,
	}
	local D = require("kuwai.display")
	hl.monitor({ output = "DP-3", mode = "2560x1440@200", bitdepth = 10, cm = "srgb", max_luminance = 400 })
	hl.monitor({ output = "eDP-1", mode = "2560x1440@165" })
	modes, cms = {}, {}
	return D, K
end
local function settle()   -- let every pending timer run (the settles are one-shot)
	for _ = 1, 10 do
		local t = timers; timers = {}
		if #t == 0 then return end
		for _, f in ipairs(t) do f() end
	end
end
local function open(w) W[#W + 1] = w; active = w; handlers["window.open"](w); settle() end
local function emit(event, w)
	if handlers[event] then handlers[event](w) end
	settle()
end
local function close(w)
	for i, x in ipairs(W) do if x == w then table.remove(W, i) end end
	if active == w then active = W[1] end
	handlers["window.destroy"](w); settle()
end
local fails = 0
local function check(cond, what)
	if not cond then fails = fails + 1; print("FAIL " .. what) end
end

for _, mon in ipairs({ DP3, EDP }) do
	for _, media in ipairs({ { class = "mpv" }, { class = "firefox", content_type = "video" },
		{ class = "chromium" }, { class = "cs2", content_type = "game" } }) do
		local D, K = fresh()
		media.monitor, media.address, media.fullscreen = mon, "0x1", 0
		open(media)
		for _, mode in ipairs({ 1, 2, 0, 2, 0 }) do
			media.fullscreen = mode
			emit("window.fullscreen", media)
			emit("window.update_rules", media)
			active = { class = "kitty" }; emit("window.active", active)
			active = media; emit("window.active", media)
		end
		close(media)
		D.apply()
		check(K.state.display_auto == nil and reloads == 0, "playback reloaded a display preset")
		check(next(modes) == nil and next(last_cfg) == nil, "playback changed an output or render setting")
	end
end

do
	local D, K = fresh({ display_auto = "movie", display_why = "mpv" })
	D.apply()
	check(D.current() == "everyday" and not K.state.display_why and not next(modes), "old auto Movie persisted")
	local spec = { output = "DP-3", mode = "2560x1440@200", vrr = 3 }
	hl.monitor(spec)
	check(spec.vrr == 3, "kuwai rewrote the screen's own VRR choice")
end

do -- Movie you chose yourself is for a browser too: every external screen, player or not
	local D, K = fresh()
	K.state.display = "movie"
	D.apply()
	check(modes["DP-3"] == "2560x1440@120", "a chosen Movie didn't take the Acer")
end

do
	local D, K = fresh()
	check(kuwai.display_hdr() == "off", "HDR starts off")
	local first = kuwai.display_hdr("on"):match("^preview (%d+)$")
	check(first and not K.state.display_hdr, "HDR preview is temporary")
	check(reloads == 0, "preview must not reload the desktop")
	settle()
	check(kuwai.display_hdr() == "off" and cms["DP-3"] == "srgb", "unconfirmed HDR rolled back")
	local second = kuwai.display_hdr("on", "DP-3"):match("^preview (%d+)$")
	check(kuwai.display_hdr("keep", first) == "expired", "old confirmation rejected")
	check(kuwai.display_hdr("keep", second) == "on", "accepted visible preview")
	settle()
	check(K.state.display_hdr == "on", "confirmed HDR persisted in state")
	modes, cms, last_cfg = {}, {}, {}
	D.apply()
	check(cms["DP-3"] == "hdredid", "DP-3 didn't switch to hdredid")
	check(cms["eDP-1"] == nil, "eDP-1 was touched by HDR")
	check(not last_cfg.render, "explicit HDR also changed automatic HDR")

	kuwai.display("accurate")
	check(kuwai.display_hdr() == "paused", "HDR isn't paused under Accurate")
	modes, cms, last_cfg = {}, {}, {}
	D.apply()
	check(cms["DP-3"] == "srgb", "Accurate still applied hdredid to DP-3")
	check(last_cfg.render and last_cfg.render.direct_scanout == 0, "Accurate let a fullscreen window skip colour management")
	kuwai.display("everyday")
	check(kuwai.display_hdr() == "on", "HDR didn't resume after leaving Accurate")
	modes, cms = {}, {}
	D.apply()
	check(cms["DP-3"] == "hdredid", "DP-3 didn't return to hdredid after Accurate")

	check(kuwai.display_hdr("toggle") == "off", "toggle didn't turn HDR off")
	check(K.state.display_hdr == nil, "HDR off left display_hdr state set")
	K.state.display = "movie"
	modes, cms, last_cfg = {}, {}, {}
	D.apply()
	check(cms["DP-3"] == "srgb", "Movie with HDR off didn't keep base srgb")
	check(not last_cfg.render, "Movie armed automatic HDR")
end

do
	local _, K = fresh({ display_hdr_preview = "stale" })
	check(not K.state.display_hdr_preview and kuwai.display_hdr() == "off", "reload abandons preview")
	DP3.hardware_details = { hdr = false }
	check(kuwai.display_hdr("on", "DP-3") == "unavailable", "a configured peak cannot overrule missing HDR support")
	DP3.hardware_details = { hdr = true }
	check(kuwai.display_hdr("on", "eDP-1") == "unavailable", "the wrong screen cannot enable an external display")
	kuwai.display_hdr("on", "DP-3")
	DP3.cm = "hdredid"
	settle()
	check(reloads == 1, "a failed SDR restore retries once with the base monitor rules")
	DP3.cm = nil
	kuwai.display_hdr("on", "DP-3")
	handlers["monitor.removed"]("DP-3")
	check(not K.state.display_hdr_preview and kuwai.display_hdr() == "off", "unplug cancels the trial")
end

if fails > 0 then
	os.exit(1)
end
print("ok test_display_movie")
