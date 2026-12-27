package.path = "hypr/?.lua;hypr/?/init.lua;" .. package.path

local DP3 = { name = "DP-3", description = "Acer XV272U", refresh_rate = 200, scale = 1, x = 0, y = 0, width = 2560, height = 1440, available_modes = {
	{ width = 2560, height = 1440, refresh_rate = 200 }, { width = 2560, height = 1440, refresh_rate = 120 } } }
local EDP = { name = "eDP-1", description = "Panel", refresh_rate = 165, scale = 1, x = 2560, y = 0, width = 2560, height = 1440, available_modes = {
	{ width = 2560, height = 1440, refresh_rate = 165 }, { width = 2560, height = 1440, refresh_rate = 60 } } }

local W, active, timers, modes, cms, last_cfg, reloads, handlers
local scales, mirrors, sides = {}, {}, {}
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
	function K.json_str(v) return '"' .. tostring(v) .. '"' end
	function K.notify() end
	function K.err(m) error(m) end
	function K.exists() return false end
	function K.ac_online() return true end
	function K.defer() end
	package.loaded["kuwai.core"] = K
	_G.hl = {
		dsp = { reload_config = function() return "reload" end },
		monitor = function(spec) modes[spec.output] = spec.mode; cms[spec.output] = spec.cm; scales[spec.output] = spec.scale; mirrors[spec.output] = spec.mirror; sides[spec.output] = spec.position end,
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

do
    local _, state = fresh()
    kuwai.screen("DP-3", "place", "above")
    assert(sides["DP-3"] == "auto-center-up")
    kuwai.screen("DP-3", "confirm")
    kuwai.screen("DP-3", "place", "below")
    assert(sides["DP-3"] == "auto-center-down")
    kuwai.screen("DP-3", "revert")
    assert(sides["DP-3"] == "auto-center-up" and state.state["screen.dp-3.place"] == "above")
end

local D, K = fresh()
assert(kuwai.screen("DP-3", "scale", "1.25"):find("scale 1.25"), "scale applied")
assert(scales["DP-3"] == 1.25 and K.state["screen.dp-3.scale"] == "1.25", "scale saved under the rule's output")
assert(kuwai.screen("DP-3", "rate", "120"):find("2560x1440@120"), "rate applied")
assert(kuwai.screen("DP-3", "rate", "75"):find("no 75 Hz"), "a rate the screen lacks is refused")
assert(kuwai.screen("DP-3", "scale", "9"):find("0.5 to 3"), "an absurd scale is refused")
local json = kuwai.screens_json()
assert(json:find('"rates":%[120,200%]') and json:find('"changed":true'), "the list says what it can do and what changed")
assert(kuwai.screen("DP-3", "reset"):find("2560x1440@200"), "reset goes back to monitors.lua's rule")
assert(K.state["screen.dp-3.scale"] == nil and K.state["screen.dp-3.rate"] == nil, "reset forgets")
local D2, K2 = (function()
	local saved = { ["screen.dp-3.scale"] = "1.5" }
	local D, K = fresh()
	for k, v in pairs(saved) do K.state[k] = v end
	hl.monitor({ output = "DP-3", mode = "2560x1440@200" })
	return D, K
end)()
assert(scales["DP-3"] == 1.5, "a saved scale is applied when the rule is registered")

local D3, K3 = fresh()
K3.state["screen.dp-3.scale"] = "1.25"
K3.state["screen.dp-3.rate"] = "120"
modes, scales = {}, {}
assert(type(handlers["monitor.added"]) == "function", "monitor.added handler registered")
handlers["monitor.added"]({ name = "DP-3" })
assert(scales["DP-3"] == 1.25 and modes["DP-3"] == "2560x1440@120", "hotplug reapplies saved scale and rate overrides")
modes, scales = {}, {}
handlers["monitor.added"]({})
assert(next(modes) == nil, "an unidentified event cannot rewrite all monitors")
hl.get_monitors = function() return { EDP } end
handlers["monitor.added"]("DP-3")
assert(#timers == 1 and next(modes) == nil, "wait once for a late monitor")
hl.get_monitors = function() return { EDP, DP3 } end
timers[1]()
assert(scales["DP-3"] == 1.25 and not modes["eDP-1"], "retry targets only the returning output")

local D4, K4 = fresh()
local EXT_A = { name = "DP-5", description = "Monitor A", refresh_rate = 144, scale = 1, x = 0, y = 0, width = 2560, height = 1440, available_modes = {
	{ width = 2560, height = 1440, refresh_rate = 144 } } }
local EXT_B = { name = "DP-5", description = "Monitor B", refresh_rate = 60, scale = 1.5, x = 0, y = 0, width = 3840, height = 2160, available_modes = {
	{ width = 3840, height = 2160, refresh_rate = 60 } } }
local current_mons = { EXT_A }
_G.hl.get_monitors = function() return current_mons end
assert(kuwai.screen("DP-5", "scale", "1.25"):find("scale 1.25"))
current_mons = { EXT_B }
assert(kuwai.screen("DP-5", "reset"):find("3840x2160@60"), "unruled baseline isolates distinct monitors on same port")

local D5, K5 = fresh()
K5.state["display"] = "movie"
K5.state["display_hdr"] = "on"
handlers["monitor.added"]({ name = "DP-3" })
assert(modes["DP-3"] == "2560x1440@120" and cms["DP-3"] == "hdredid" and not modes["eDP-1"], "hotplug restores movie and HDR without saved overrides")
modes, cms = {}, {}
D5.apply()
assert(modes["DP-3"] == "2560x1440@120" and cms["DP-3"] == "hdredid", "movie + HDR applied")
modes, cms, scales = {}, {}, {}
assert(kuwai.screen("DP-3", "scale", "1.25"):find("scale 1.25"), "scale under movie + HDR applied")
assert(modes["DP-3"] == "2560x1440@120" and cms["DP-3"] == "hdredid" and scales["DP-3"] == 1.25, "scale change preserves active preset and HDR")

local D6, K6 = fresh()
K6.state["screen.dp-3.scale"] = "1.25"
_G.__kuwai_raw_monitor = nil
local orig_mon = _G.hl.monitor
package.loaded["kuwai.display"] = nil
_G.hl.monitor = function() error("rejected") end
local D6b = require("kuwai.display")
local err_msg = kuwai.screen("DP-3", "scale", "1.5")
assert(err_msg:find("couldn't apply"), "failed apply reports error")
assert(K6.state["screen.dp-3.scale"] == "1.25", "rejected scale rolls back persisted state")

local D7, K7 = fresh()
local SDR_EXT = { name = "DP-6", description = "Plain SDR", refresh_rate = 60, scale = 1, x = 0, y = 0, width = 1920, height = 1080,
	hardware_details = { hdr = false }, available_modes = { { width = 1920, height = 1080, refresh_rate = 60 } } }
_G.hl.get_monitors = function() return { SDR_EXT } end
K7.state["display_hdr"] = "on"
modes, cms = {}, {}
D7.apply()
assert(cms["DP-6"] == nil, "unruled SDR external is never forced into HDR")

local D8, K8 = fresh()
assert(kuwai.screen("DP-3", "scale", "1.25"):find("scale 1.25"))
assert(D8.pending_snapshot("DP-3") ~= nil and D8.pending_snapshot("DP-3").scale == nil, "first apply records original nil snapshot")
assert(kuwai.screen("DP-3", "scale", "1.5"):find("scale 1.5"))
assert(D8.pending_snapshot("DP-3").scale == nil, "second scale apply preserves original snapshot")
assert(kuwai.screen("DP-3", "rate", "120"):find("2560x1440@120"))
assert(D8.pending_snapshot("DP-3").scale == nil and D8.pending_snapshot("DP-3").rate == nil, "subsequent rate apply preserves original snapshot")
assert(kuwai.screens_json():find('"pending":true'), "screens_json reports pending rollback")
assert(kuwai.screen("DP-3", "revert"):find("2560x1440@200"), "revert restores original mode and scale")
assert(K8.state["screen.dp-3.scale"] == nil and K8.state["screen.dp-3.rate"] == nil, "revert clears unconfirmed state overrides")
assert(D8.pending_snapshot("DP-3") == nil, "revert clears pending snapshot")

assert(kuwai.screen("DP-3", "scale", "1.25"):find("scale 1.25"))
assert(kuwai.screen("DP-3", "confirm"):find("confirmed"))
assert(D8.pending_snapshot("DP-3") == nil, "confirm drops pending snapshot")
assert(kuwai.screen("DP-3", "scale", "1.5"):find("scale 1.5"))
assert(D8.pending_snapshot("DP-3").scale == "1.25", "post-confirm apply snapshots newly confirmed value")
assert(kuwai.screen("DP-3", "revert"):find("scale 1.25"))
assert(K8.state["screen.dp-3.scale"] == "1.25", "revert restores confirmed value")

local D9, K9 = fresh()
K9.state["screen.dp-3.scale"] = "1.25"
timers = {}
assert(kuwai.screen("DP-3", "scale", "1.75"):find("scale 1.75"))
assert(K9.state["screen.dp-3.rollback"] == "1.25||", "unconfirmed change persists rollback sentinel")
assert(#timers == 1, "compositor watchdog timer armed")
timers[1]()
assert(K9.state["screen.dp-3.scale"] == "1.25" and K9.state["screen.dp-3.rollback"] == nil, "compositor watchdog reverts without shell")

local D10, K10 = fresh()
K10.state["screen.dp-3.scale"] = "1.75"
K10.state["screen.dp-3.rollback"] = "1.25|"
handlers["hyprland.start"]()
assert(K10.state["screen.dp-3.scale"] == "1.25" and K10.state["screen.dp-3.rollback"] == nil, "compositor restart recovers unconfirmed rollback")

local _, K11 = fresh({
    ["screen.dp-3.scale"] = "1.75",
    ["screen.dp-3.rate"] = "120",
    ["screen.dp-3.rollback"] = "1.25|200",
})
assert(scales["DP-3"] == 1.25 and K11.state["screen.dp-3.rate"] == "200", "reload recovers the confirmed mode before registering rules")
assert(K11.state["screen.dp-3.rollback"] == nil, "reload consumes the interrupted change")

local preview, saved = fresh({ ["screen.dp-3.scale"] = "1.25", ["screen.dp-3.rate"] = "120" })
assert(kuwai.screen("DP-3", "preview"):find("2560x1440@200"))
assert(preview.pending_snapshot("DP-3").scale == "1.25")
timers[#timers]()
assert(saved.state["screen.dp-3.scale"] == "1.25" and saved.state["screen.dp-3.rate"] == "120")
assert(kuwai.screen("DP-3", "preview"):find("2560x1440@200"))
assert(kuwai.screen("DP-3", "confirm"):find("confirmed"))
timers[#timers]()
assert(saved.state["screen.dp-3.scale"] == nil and saved.state["screen.dp-3.rate"] == nil)

local safety, owner = fresh()
kuwai.screen("DP-3", "scale", "1.25")
local first = tostring(safety.pending_snapshot("DP-3").gen)
kuwai.screen("DP-3", "rate", "120")
local current = safety.pending_snapshot("DP-3")
assert(tostring(current.gen) ~= first)
assert(kuwai.screen("DP-3", "confirm", first):find("stale"))
assert(kuwai.screen("DP-3", "revert", first):find("stale"))
assert(kuwai.screens_json():find('"deadline":' .. current.deadline))
current.deadline = os.time() - 1
assert(kuwai.screen("DP-3", "confirm", tostring(current.gen)):find("expired"))
assert(owner.state["screen.dp-3.rate"] == nil and owner.state["screen.dp-3.scale"] == nil)
kuwai.screen("DP-3", "scale", "1.5")
handlers["monitor.removed"]("DP-3")
assert(safety.pending_snapshot("DP-3") == nil and owner.state["screen.dp-3.scale"] == nil)

local sharing = fresh()
local other = { name = "DP-7", description = "Monitor C", width = 2560, height = 1440, scale = 1, refresh_rate = 144 }
local attached = { EXT_A }
hl.get_monitors = function() return attached end
hl.monitor({output = "desc:Monitor", mode = "2560x1440@144", scale = 1})
assert(kuwai.screen("DP-5", "scale", "1.5"):find("scale 1.5"))
local expire = timers[#timers]
attached = { EXT_A, other }
assert(not sharing.pending_snapshot("DP-5"))
expire()
assert(scales["DP-5"] == 1, "a newly shared rule must restore the visible output after expiry")

print("display settings pass")

local _, K12 = fresh()
local TV = { name = "HDMI-A-1", description = "TV", refresh_rate = 60, scale = 1, x = 5120, y = 0, width = 1920, height = 1080, available_modes = { { width = 1920, height = 1080, refresh_rate = 60 } } }
local live, all = { DP3, EDP, TV }, { DP3, EDP, TV }
hl.get_monitors = function(o) return o and o.all and all or live end
timers = {}
assert(kuwai.screens_json():find('"name":"HDMI%-A%-1".-"place":"extend","met":false'), "a screen nobody chose for is new")
assert(kuwai.screens_json():find('"name":"DP%-3".-"met":true'), "one with its own rule is not")
assert(kuwai.screen("HDMI-A-1", "place", "diagonal"):find("^place takes"), "an unknown side is refused")
assert(kuwai.screen("HDMI-A-1", "place", "mirror"):find("HDMI"), "mirror applies")
assert(K12.state["screen.hdmi-a-1.place"] == "mirror:eDP-1", "a mirror shows the built-in screen")
assert(mirrors["HDMI-A-1"] == "eDP-1", "Hyprland is told what to mirror")
live, TV.is_mirror = { DP3, EDP }, true
assert(kuwai.screens_json():find('"name":"HDMI%-A%-1".-"place":"mirror".-"pending":true'), "a mirroring screen is still listed, waiting for an answer")
timers[#timers]()
assert(K12.state["screen.hdmi-a-1.place"] == nil, "unanswered, the mirror goes back by itself")
assert(mirrors["HDMI-A-1"] == "", "leaving the field out keeps Hyprland mirroring, so the end of it is said")
live, TV.is_mirror = all, false
assert(kuwai.screen("HDMI-A-1", "place", "left"):find("HDMI"))
assert(sides["HDMI-A-1"] == "auto-left" and mirrors["HDMI-A-1"] == "", "a side is applied at once")
kuwai.screen("HDMI-A-1", "confirm")
assert(K12.state["screen.hdmi-a-1.place"] == "left", "a kept side is remembered")
local spec = kuwai.display_module.override({ output = "HDMI-A-1", mode = "1920x1080@60", position = "5120x0" })
assert(spec.position == "auto-left" and spec.mirror == nil, "and used the next time it is plugged in")
kuwai.screen("HDMI-A-1", "met")
assert(kuwai.screens_json():find('"name":"HDMI%-A%-1".-"met":true'), "asked once")
live, all = { TV }, { TV }
assert(kuwai.screen("HDMI-A-1", "place", "mirror"):find("needs another screen"))
print("ok screen places")
