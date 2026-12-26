package.path = "hypr/?.lua;" .. package.path

local locked = {}
for key in ([[
XF86AudioRaiseVolume XF86AudioLowerVolume SHIFT+XF86AudioRaiseVolume SHIFT+XF86AudioLowerVolume XF86AudioMute XF86AudioMicMute CTRL+ALT+M
XF86AudioPlay XF86AudioPause XF86AudioNext XF86AudioPrev SUPER+F6 SUPER+F7 SUPER+F8
XF86MonBrightnessUp XF86MonBrightnessDown F7 F8 SUPER+ALT+SHIFT+I SUPER+CTRL+ALT+I SUPER+F5
]]):gmatch("%S+") do
	locked["|" .. key:upper()] = true
end
locked["|SUPER+CTRL+L#release"] = true

local gates = {
	overview = "SUPER+CTRL+up",
	island_switcher = "ALT+SHIFT+Tab ALT+grave ALT+SHIFT+grave SUPER+CTRL+Tab SUPER+CTRL+SHIFT+Tab SUPER+ALT+grave SUPER+ALT+SHIFT+grave",
	quake = "SUPER+grave SUPER+SHIFT+grave",
	minimize = "SUPER+O SUPER+SHIFT+O SUPER+ALT+O SUPER+CTRL+SHIFT+O",
	resize_mode = "SUPER+CTRL+S",
	layouts = "SUPER+ALT+L SUPER+CTRL+ALT+L",
	focus_sessions = "SUPER+CTRL+G",
	hyde_rofi_binds = "SUPER+SHIFT+A SUPER+SHIFT+R SUPER+SHIFT+U SUPER+SHIFT+G",
}

local function stub()
	return setmetatable({}, {
		__index = function(t, k)
			t[k] = stub()
			return t[k]
		end,
		__call = function() return {} end,
	})
end

local dir = os.tmpname()
os.remove(dir)
assert(os.execute("mkdir -p " .. dir .. "/kuwai"))
local getenv = os.getenv
os.getenv = function(k)
	if k == "HOME" or k:match("^XDG_") then return dir end
	return getenv(k)
end

local function run(mode)
	for k in pairs(package.loaded) do
		if k:match("^kuwai%.") then package.loaded[k] = nil end
	end
	local game, last
	_G.kuwai = { mode_toggle = function(m) game = m end }
	_G.hl = stub()
	local mon = { name = "eDP-1", x = 0, y = 0, width = 1920, height = 1080, active_workspace = { id = 1 } }
	hl.get_monitors = function() return { mon } end
	hl.get_active_monitor = function() return mon end
	hl.get_active_workspace = function() return mon.active_workspace end
	hl.get_active_window = function() return nil end
	hl.get_config = function() return nil end
	hl.define_submap = function(_, fn) fn() end
	hl.bind = function(_, action, opts) return { action = assert(action), opts = opts, remove = function() end } end
	hl.dsp.global = function(name) return { global = name } end
	hl.dsp.focus = function(spec) return spec end
	hl.dispatch = function(d) last = d end
	local K = require("kuwai.core")
	K.state, K.apps, K.hyde = {}, {}, true
	K.has = function(cmd) return cmd == "voxtype" end
	K.exists = function(path) return not path:find("recording.active", 1, true) end
	K.F = require("kuwai.features")
	if mode ~= "default" then
		for name in pairs(K.F.defaults) do K.features[name] = mode == "on" end
		K.features.hyde_rofi_binds = mode == "on"
	end
	for _, name in ipairs({ "binds", "extras", "voxtype", "hyde", "keys" }) do
		require("kuwai." .. name)
	end
	require("kuwai.keys").apply()
	assert(#K.errors == 0, table.concat(K.errors, "\n"))
	assert(#K.conflicts == 0, table.concat(K.conflicts, "\n"))
	assert(K.bind_id("SUPER+1") == K.bind_id("SUPER+code:10"))
	local common = {}
	for id, b in pairs(K.binds) do
		assert((b.opts.locked == true) == (locked[id] == true), "lock allowlist: " .. id)
		last = nil
		local ok, err = pcall(K.run, b.action)
		assert(ok, mode .. " " .. id .. ": " .. tostring(err))
		if id == "|SUPER+TAB" or id == "|SUPER+SHIFT+TAB" then
			if K.feature("overview") then
				assert(last.global == (id == "|SUPER+TAB" and "kuwai:overview" or "kuwai:overview-back"))
			else
				assert(last.workspace == "previous_per_monitor")
			end
		end
		if id:sub(1, 1) == "|" then common[id] = true end
	end
	assert(game == "gaming")
	for id in pairs(locked) do assert(K.binds[id], id) end
	for feature, chords in pairs(gates) do
		for chord in chords:gmatch("%S+") do
			local id = K.bind_id(chord)
			assert((common[id] == true) == K.feature(feature), mode .. " " .. id)
			common[id] = nil
		end
	end
	for _, key in ipairs({ "SUPER+SHIFT+C", "SUPER+CTRL+SHIFT+C", "SUPER+ALT+I", "SUPER+ALT+H", "F9", "F10" }) do
		assert(common[K.bind_id(key)], key)
	end
	assert(not common["|SUPER+CTRL+C"])
	return common
end

local defaults = run("default")
for _, mode in ipairs({ "on", "off" }) do
	local common = run(mode)
	for id in pairs(common) do assert(defaults[id], id) end
	for id in pairs(defaults) do assert(common[id], id) end
end
os.getenv = getenv
os.execute("rm -rf " .. dir)
print("ok: shortcut registry across default, enabled and disabled features")
