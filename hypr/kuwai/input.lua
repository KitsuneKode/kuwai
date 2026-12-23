local K = require("kuwai.core")
local swipe = require("kuwai.swipe")

local KB_SWITCH = {
	["alt-shift"] = "grp:alt_shift_toggle",
	caps = "grp:caps_toggle",
	["win-space"] = "grp:win_space_toggle",
	["ctrl-shift"] = "grp:ctrl_shift_toggle",
	none = "",
}
local function kb_settings()
	return {
		kb_layout = K.state["kb_layout"] or "us",
		kb_variant = K.state["kb_variant"] or "",
		kb_options = KB_SWITCH[K.state["kb_switch"] or "none"] or "",
	}
end
_G.kuwai = _G.kuwai or {}
function kuwai.keyboard(layout, variant, switch)
	if layout then
		K.set_state("kb_layout", layout ~= "" and layout or nil)
	end
	if variant then
		K.set_state("kb_variant", variant ~= "" and variant or nil)
	end
	if switch and KB_SWITCH[switch] ~= nil then
		K.set_state("kb_switch", switch ~= "none" and switch or nil)
	end
	K.config({ input = kb_settings() })
	local s = kb_settings()
	return s.kb_layout .. (s.kb_variant ~= "" and (" (" .. s.kb_variant .. ")") or "") .. (s.kb_options ~= "" and (" · " .. s.kb_options) or "")
end

local POINTER = {
	speed = { default = "-0.5", num = { -1, 1 } },
	accel = { default = "flat", one_of = { flat = true, adaptive = true } },
	["mouse-natural"] = { default = "off", one_of = { on = true, off = true } },
	["mouse-scroll"] = { default = "1", num = { 0.2, 3 } },
	["scroll-smooth"] = { default = "auto", one_of = { auto = true, raw = true, discrete = true } },
	["trackpad-speed"] = { default = "0", num = { -1, 1 } },
	["trackpad-accel"] = { default = "adaptive", one_of = { flat = true, adaptive = true } },
	["trackpad-natural"] = { default = "on", one_of = { on = true, off = true } },
	tap = { default = "on", one_of = { on = true, off = true } },
	["tap-drag"] = { default = "on", one_of = { on = true, off = true } },
	["drag-lock"] = { default = "off", one_of = { off = true, timeout = true, sticky = true } },
	["drag-3fg"] = { default = "off", one_of = { off = true, ["3fg"] = true, ["4fg"] = true } },
	["palm-reject"] = { default = "on", one_of = { on = true, off = true } },
	["typing-guard"] = { default = "350", num = { 0, 1500 } },
	clickfinger = { default = "on", one_of = { on = true, off = true } },
	["middle-emu"] = { default = "off", one_of = { on = true, off = true } },
	["trackpad-scroll"] = { default = "0.7", num = { 0.2, 3 } },
	["repeat-delay"] = { default = "250", num = { 150, 1000 } },
	["repeat-rate"] = { default = "35", num = { 10, 80 } },
}

local SCROLL_SMOOTH = { auto = 1, raw = 0, discrete = 2 }
local DRAG_LOCK = { off = 0, sticky = 1, timeout = 2 }
local DRAG_3FG = { off = 0, ["3fg"] = 1, ["4fg"] = 2 }

local function ptr(key)
	return K.state["ptr." .. key] or POINTER[key].default
end

local function is_trackpad_name(name)
	local s = tostring(name or ""):lower()
	return s:find("touchpad", 1, true) ~= nil
		or s:find("trackpad", 1, true) ~= nil
		or s:find("synaptics", 1, true) ~= nil
		or s:find("bcm5974", 1, true) ~= nil
end

local function is_external_trackpad(name)
	local s = tostring(name or ""):lower()
	return is_trackpad_name(s) and (s:find("magic", 1, true) ~= nil or s:find("apple", 1, true) ~= nil or s:find("usb", 1, true) ~= nil or s:find("bluetooth", 1, true) ~= nil)
end

local function touchpad_settings()
	return {
		natural_scroll = ptr("trackpad-natural") == "on",
		disable_while_typing = ptr("palm-reject") == "on",
		clickfinger_behavior = ptr("clickfinger") == "on",
		tap_to_click = ptr("tap") == "on",
		tap_and_drag = ptr("tap-drag") == "on",
		drag_lock = DRAG_LOCK[ptr("drag-lock")] or 0,
		drag_3fg = DRAG_3FG[ptr("drag-3fg")] or 0,
		middle_button_emulation = ptr("middle-emu") == "on",
		scroll_factor = tonumber(ptr("trackpad-scroll")),
	}
end

local function pointer_settings()
	return {
		sensitivity = tonumber(ptr("speed")),
		accel_profile = ptr("accel"),
		force_no_accel = ptr("accel") == "flat",
		natural_scroll = ptr("mouse-natural") == "on",
		scroll_factor = tonumber(ptr("mouse-scroll")),
		emulate_discrete_scroll = SCROLL_SMOOTH[ptr("scroll-smooth")] or 1,
		repeat_delay = math.floor(tonumber(ptr("repeat-delay"))),
		repeat_rate = math.floor(tonumber(ptr("repeat-rate"))),
		touchpad = touchpad_settings(),
	}
end

local function apply_devices()
	if type(hl.get_devices) ~= "function" or type(hl.device) ~= "function" then
		return {}
	end
	local ok, devs = pcall(hl.get_devices)
	if not ok or type(devs) ~= "table" then
		return {}
	end
	local tp = touchpad_settings()
	local tp_speed = tonumber(ptr("trackpad-speed"))
	local tp_accel = ptr("trackpad-accel")
	local applied = {}
	for _, dev in ipairs(devs) do
		if type(dev) == "table" and dev.type == "pointer" and type(dev.name) == "string" and dev.name ~= "" then
			if is_trackpad_name(dev.name) then
				local spec = {
					name = dev.name,
					sensitivity = tp_speed,
					accel_profile = tp_accel,
					natural_scroll = tp.natural_scroll,
					scroll_factor = tp.scroll_factor,
					disable_while_typing = tp.disable_while_typing,
					clickfinger_behavior = tp.clickfinger_behavior,
					tap_to_click = tp.tap_to_click,
					tap_and_drag = tp.tap_and_drag,
					drag_lock = tp.drag_lock,
					drag_3fg = tp.drag_3fg,
					middle_button_emulation = tp.middle_button_emulation,
				}
				pcall(hl.device, spec)
				applied[#applied + 1] = { name = dev.name, kind = is_external_trackpad(dev.name) and "external-trackpad" or "trackpad" }
			else
				applied[#applied + 1] = { name = dev.name, kind = "mouse" }
			end
		end
	end
	return applied
end

function kuwai.pointer(key, value)
	local spec = POINTER[key]
	if not spec then
		return "unknown setting: " .. tostring(key)
	end
	value = tostring(value)
	if spec.num then
		local n = tonumber(value)
		if not n or n < spec.num[1] or n > spec.num[2] then
			return key .. " takes a number from " .. spec.num[1] .. " to " .. spec.num[2]
		end
	elseif not spec.one_of[value] then
		return key .. ": not a choice (" .. value .. ")"
	end
	K.set_state("ptr." .. key, value ~= spec.default and value or nil)
	K.config({ input = pointer_settings() })
	apply_devices()
	return key .. " " .. value
end

function kuwai.input_devices()
	local list = apply_devices()
	local j = K.json_str or function(s) return '"' .. tostring(s):gsub('"', '\\"') .. '"' end
	local out = {}
	for _, d in ipairs(list) do
		out[#out + 1] = ('{"name":%s,"kind":%s}'):format(j(d.name), j(d.kind))
	end
	return "[" .. table.concat(out, ",") .. "]"
end

if K.feature("input_method") then
	local im = K.has("fcitx5") and "fcitx" or K.has("ibus-daemon") and "ibus" or nil
	if im then
		pcall(hl.env, "XMODIFIERS", "@im=" .. im)
		pcall(hl.env, "QT_IM_MODULE", im)
		pcall(hl.env, "SDL_IM_MODULE", im)
		K.on_start(im == "fcitx" and "fcitx5 -d --replace" or "ibus-daemon -drx --panel disable")
	else
		K.err("input_method is on, but neither fcitx5 nor ibus is installed")
	end
end

local kb = kb_settings()
local ps = pointer_settings()
K.config({
	input = {
		kb_layout = kb.kb_layout,
		kb_variant = kb.kb_variant,
		kb_options = kb.kb_options,
		numlock_by_default = false,
		repeat_delay = ps.repeat_delay,
		repeat_rate = ps.repeat_rate,

		sensitivity = ps.sensitivity,
		accel_profile = ps.accel_profile,
		force_no_accel = ps.force_no_accel,
		natural_scroll = ps.natural_scroll,
		scroll_factor = ps.scroll_factor,
		emulate_discrete_scroll = ps.emulate_discrete_scroll,
		follow_mouse = 1,
		float_switch_override_focus = 1,
		off_window_axis_events = 2,
		follow_mouse_shrink = 4,
		special_fallthrough = true,

		touchpad = ps.touchpad,
	},

	gestures = {
		workspace_swipe_distance = 700,
		workspace_swipe_cancel_ratio = 0.2,
		workspace_swipe_min_speed_to_force = 5,
		workspace_swipe_direction_lock = true,
		workspace_swipe_direction_lock_threshold = 10,
		workspace_swipe_create_new = true,
		workspace_swipe_forever = true,
	},

	cursor = {
		hide_on_key_press = true,
		zoom_factor = 1,
		zoom_rigid = false,
		zoom_disable_aa = true,
		hotspot_padding = 1,
		warp_on_toggle_special = 1,
		inactive_timeout = 5,
		persistent_warps = true,
	},
})

apply_devices()

local MOD_CODES = {
	[37] = true, [105] = true,
	[64] = true, [108] = true,
	[50] = true, [62] = true,
	[133] = true, [134] = true,
}
local typing_busy, typing_seq = false, 0
if type(hl.on) == "function" then
	pcall(hl.on, "input.keyboard.key", function(code, _, state)
		if state ~= 1 or MOD_CODES[code] then
			return
		end
		local ms = math.floor(tonumber(ptr("typing-guard")) or 0)
		if ms <= 0 then
			typing_busy = false
			return
		end
		typing_busy = true
		typing_seq = typing_seq + 1
		local mine = typing_seq
		pcall(hl.timer, function()
			if typing_seq == mine then
				typing_busy = false
			end
		end, { timeout = ms, type = "oneshot" })
	end)
end

local function gesture_allowed()
	if K.locked() then
		return false
	end
	if math.floor(tonumber(ptr("typing-guard")) or 0) > 0 and typing_busy then
		return false
	end
	return true
end

local probe_on = false
function kuwai.gesture_probe(on)
	probe_on = on == true or on == "on" or on == 1
	return hl.dsp.no_op()
end

local function note_probe(slot)
	if probe_on then
		pcall(hl.dispatch, hl.dsp.event("kuwai:gesture-hit:" .. slot))
	end
end

local GESTURES = {
	["3h"] = { default = "workspace", one_of = { workspace = true, scroll_move = true, off = true } },
	["3v"] = { default = "overview", one_of = { overview = true, volume = true, brightness = true, off = true } },
	["3v-alt"] = { default = "volume", one_of = { volume = true, brightness = true, overview = true, off = true } },
	["3p"] = { default = "float", one_of = { float = true, zoom = true, off = true } },
	["4h"] = { default = "scroll_move", one_of = { scroll_move = true, workspace = true, off = true } },
	["4v"] = { default = "brightness", one_of = { brightness = true, volume = true, overview = true, off = true } },
	["4v-super"] = { default = "fullscreen", one_of = { fullscreen = true, off = true } },
	["4p"] = { default = "overview", one_of = { overview = true, special = true, off = true } },
	["4p-alt"] = { default = "special", one_of = { special = true, off = true } },
	["4p-super"] = { default = "zoom", one_of = { zoom = true, off = true } },
}

local function gest(slot)
	return K.state["gest." .. slot] or GESTURES[slot].default
end

function kuwai.gesture(slot, value)
	local spec = GESTURES[slot]
	if not spec then
		return "unknown gesture: " .. tostring(slot)
	end
	value = tostring(value)
	if not spec.one_of[value] then
		return slot .. ": not a choice (" .. value .. ")"
	end
	K.set_state("gest." .. slot, value ~= spec.default and value or nil)
	pcall(hl.dispatch, hl.dsp.reload_config())
	return slot .. " " .. value
end

function kuwai.gestures()
	local names = {}
	for k in pairs(GESTURES) do
		names[#names + 1] = k
	end
	table.sort(names)
	local out = {}
	for _, k in ipairs(names) do
		out[#out + 1] = k .. "=" .. gest(k)
	end
	return table.concat(out, "\n")
end

local function gesture(spec)
	local ok, err = pcall(hl.gesture, spec)
	if not ok then
		K.err("gesture " .. spec.fingers .. " " .. spec.direction .. ": " .. tostring(err))
	end
end

local VOL = "wpctl set-volume -l 1.0 @DEFAULT_AUDIO_SINK@ "

local function make_volume(slot)
	return swipe.slider({
		px = 10,
		gap = 40,
		allowed = gesture_allowed,
		on_start = function() note_probe(slot) end,
		send = function(n)
			hl.exec_cmd(VOL .. math.abs(n) .. "%" .. (n > 0 and "+" or "-"))
		end,
	})
end

local function make_brightness(slot)
	if not K.exists(K.bin .. "/kuwai-brightness") then
		return nil
	end
	return swipe.slider({
		px = 50,
		gap = 100,
		allowed = gesture_allowed,
		on_start = function() note_probe(slot) end,
		send = function(n)
			local one = K.q(K.bin .. "/kuwai-brightness") .. (n > 0 and " i" or " d")
			hl.exec_cmd(string.rep(one, math.min(4, math.abs(n)), "; "))
		end,
	})
end

local function make_overview(slot)
	return swipe.pull({
		span = 350,
		allowed = gesture_allowed,
		on_start = function() note_probe(slot) end,
		send = function(text)
			hl.dispatch(hl.dsp.event("kuwai:overview:" .. text))
		end,
	})
end

local function vertical_action(kind, slot)
	if kind == "overview" then
		return K.feature("overview") and make_overview(slot) or nil
	elseif kind == "volume" then
		return make_volume(slot)
	elseif kind == "brightness" then
		return make_brightness(slot)
	end
	return nil
end

local g3h = gest("3h")
if g3h ~= "off" then
	gesture({ fingers = 3, direction = "horizontal", action = g3h })
end

local g3v = gest("3v")
local g3v_alt = gest("3v-alt")
if g3v == "overview" and not K.feature("overview") and not K.state["gest.3v"] then
	gesture({ fingers = 3, direction = "vertical", action = make_volume("3v") })
else
	local act3v = vertical_action(g3v, "3v")
	if act3v then
		gesture({ fingers = 3, direction = "vertical", action = act3v })
	end
	local act3va = vertical_action(g3v_alt, "3v-alt")
	if act3va then
		gesture({ fingers = 3, direction = "vertical", mods = "ALT", action = act3va })
	end
end

local g3p = gest("3p")
if g3p == "float" then
	gesture({ fingers = 3, direction = "pinchin", action = "float", mode = "tile" })
	gesture({ fingers = 3, direction = "pinchout", action = "float", mode = "float" })
elseif g3p == "zoom" then
	gesture({ fingers = 3, direction = "pinch", action = "cursor_zoom", mode = "live", zoom_level = 2 })
end

local g4h = gest("4h")
if g4h ~= "off" then
	gesture({ fingers = 4, direction = "horizontal", action = g4h })
end

local act4v = vertical_action(gest("4v"), "4v")
if act4v then
	gesture({ fingers = 4, direction = "vertical", action = act4v })
end

if gest("4v-super") == "fullscreen" then
	gesture({ fingers = 4, direction = "up", mods = "SUPER", scale = 1.5, action = "fullscreen" })
	gesture({ fingers = 4, direction = "down", mods = "SUPER", action = "fullscreen", mode = "maximize" })
end

if gest("4p-alt") == "special" then
	gesture({ fingers = 4, direction = "pinch", mods = "ALT", action = "special", workspace_name = "special" })
end

local g4p = gest("4p")
if g4p == "overview" and K.feature("overview") then
	gesture({
		fingers = 4,
		direction = "pinchin",
		action = function()
			if not gesture_allowed() then
				return
			end
			note_probe("4p")
			hl.dispatch(hl.dsp.global("kuwai:overview"))
		end,
	})
elseif g4p == "special" then
	gesture({ fingers = 4, direction = "pinchin", action = "special", workspace_name = "special" })
end

if gest("4p-super") == "zoom" then
	gesture({ fingers = 4, direction = "pinch", mods = "SUPER", action = "cursor_zoom", mode = "live", zoom_level = 2 })
end

K.input_classify = {
	is_trackpad = is_trackpad_name,
	is_external_trackpad = is_external_trackpad,
	typing_active = function() return typing_busy end,
}
