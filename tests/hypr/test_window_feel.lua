package.path = "hypr/?.lua;hypr/?/init.lua;" .. package.path

local curves, now, state, settings = {}, {}, {}, {}
_G.hl = {
	curve = function(name, spec) curves[name] = spec end,
	animation = function() end,
}
package.loaded["kuwai.core"] = {
	state = state,
	config = function(t) for k, v in pairs(t.decoration or {}) do now[k] = v end end,
	err = function(m) error(m) end,
	setting = function(k) return settings[k] end,
}
package.loaded["kuwai.theme"] = { colors = {}, load_colors = function() end, rgba = function() end, apply = function() end }

local L = require("kuwai.look")
assert(now.dim_inactive == false and now.dim_strength == nil, "nothing dims until it is asked for")
require("kuwai.motion")
assert(curves.kuwaiGlide.stiffness == 550 and curves.kuwaiGlide.damping == 47, "Natural is what it was")

kuwai.window_feel("lively", true)
assert(curves.kuwaiGlide.damping < 47 and curves.kuwaiGlide.stiffness == 550, "Lively is looser")
assert(now.dim_inactive == true and now.dim_strength == 0.12, "a soft dim")

kuwai.window_feel("calm", false)
local c = curves.kuwaiSheet
assert(c.stiffness < 380 and c.damping >= 2 * math.sqrt(c.stiffness) - 1e-9, "Calm never goes past")
assert(now.dim_inactive == false, "and it goes away again")

kuwai.window_feel("natural", false, "slight")
assert(now.rounding == 8, "slight corners")
kuwai.window_feel("natural", false, "odd")
assert(now.rounding == 22, "an unknown name is kuwai's own corner")

state.mode = "gaming"
L.dim(true)
assert(now.dim_inactive == false, "a game is never dimmed")

state.mode, settings.motionFeel, settings.dimWindows, settings.windowCorners = nil, "calm", true, "medium"
now, package.loaded["kuwai.motion"], package.loaded["kuwai.look"] = {}, nil, nil
require("kuwai.look")
assert(now.dim_inactive == true, "a reload keeps the dim")
assert(now.rounding == 15, "a reload keeps the corners")
require("kuwai.motion")
assert(curves.kuwaiGlide.stiffness < 550, "a reload keeps the feel")
print("ok window feel")
