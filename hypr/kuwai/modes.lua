local K = require("kuwai.core")

local M = { list = { "focus", "default", "glass", "gaming", "battery" } }

M.describe = {
	focus = "Opaque windows, glass on the shell only",
	default = "Theme as designed, per-app translucency",
	glass = "Liquid glass: acrylic lens blur, translucent windows",
	gaming = "Nothing between you and the frame",
	battery = "Light effects, longer battery",
}

local apply = {}

local SOLID = "1 override 1 override 1 override"

function apply.focus()
	K.config({
		decoration = {
			active_opacity = 1,
			inactive_opacity = 1,
			fullscreen_opacity = 1,
			blur = { size = 5, passes = 2, popups = false, special = false },
		},
	})
	pcall(hl.window_rule, { name = "mode-focus-opaque", match = { class = ".*" }, opaque = true, opacity = SOLID })
end

function apply.default() end

function apply.glass()
	K.config({
		decoration = {
			active_opacity = 0.92,
			inactive_opacity = 0.86,
			blur = {
				enabled = true,
				variant = "acrylic",
				size = 8,
				passes = 3,
				vibrancy = 0.35,
				acrylic = {
					refraction = 18,
					bulb = 40,
					clarity = 0.78,
					aberration = 0.02,
					tint = "rgba(eef5ff14)",
				},
			},
		},
	})
	for _, c in ipairs({ "video", "game", "photo" }) do
		pcall(hl.window_rule, { name = "mode-glass-opaque-" .. c, match = { content = c }, opaque = true })
	end
end

function apply.gaming()
	K.config({
		animations = { enabled = false },
		general = { gaps_in = 0, gaps_out = 0, border_size = 1, allow_tearing = true },
		decoration = {
			rounding = 0,
			active_opacity = 1,
			inactive_opacity = 1,
			shadow = { enabled = false },
			glow = { enabled = false },
			blur = { enabled = false },
			motion_blur = { enabled = false },
			dim_special = 0,
		},
		misc = { vrr = 2 },
	})
	pcall(hl.window_rule, { name = "mode-gaming-opaque", match = { class = ".*" }, opaque = true, opacity = SOLID })
end

function apply.battery()
	K.config({
		decoration = {
			shadow = { enabled = false },
			glow = { enabled = false },
			motion_blur = { enabled = false },
			blur = { size = 4, passes = 1, special = false, popups = false, vibrancy = 0.2 },
		},
		misc = { render_unfocused_fps = 5 },
	})
	pcall(hl.window_rule, { name = "mode-battery-opaque", match = { class = ".*" }, opaque = true, opacity = SOLID })
end

M.current = K.state["mode"] or "focus"
if not apply[M.current] then
	M.current = "focus"
end

function M.apply()
	local ok, err = pcall(apply[M.current])
	if not ok then
		K.err("mode " .. M.current .. ": " .. tostring(err))
	end
end

_G.kuwai = _G.kuwai or {}

local function read_cmd(cmd)
	if K.read_cmd then
		return K.read_cmd(cmd) or ""
	end
	local h = io.popen(cmd)
	if not h then
		return ""
	end
	local out = h:read("*a") or ""
	h:close()
	return out
end

function M.sync_gaming_services(entering)
	if entering then
		if K.has("systemctl") and K.state["voxtype_paused_by_gaming"] ~= "1" then
			local active = read_cmd("systemctl --user is-active voxtype.service 2>/dev/null")
			if active:find("active", 1, true) and not active:find("inactive", 1, true) then
				K.set_state("voxtype_paused_by_gaming", "1")
				hl.exec_cmd("systemctl --user stop voxtype.service")
			end
		end
		if K.has("powerprofilesctl") and K.state["power_before_gaming"] == nil then
			local prof = read_cmd("powerprofilesctl get 2>/dev/null"):match("^%s*([%a%-]+)%s*$")
			if prof and prof ~= "" and prof ~= "performance" then
				K.set_state("power_before_gaming", prof)
				hl.exec_cmd("powerprofilesctl set performance")
			end
		end
	else
		if K.state["voxtype_paused_by_gaming"] == "1" then
			K.set_state("voxtype_paused_by_gaming", nil)
			if K.has("systemctl") then
				hl.exec_cmd("systemctl --user start voxtype.service")
			end
		end
		local prev_power = K.state["power_before_gaming"]
		if prev_power and prev_power:match("^[%a%-]+$") then
			K.set_state("power_before_gaming", nil)
			if K.has("powerprofilesctl") then
				hl.exec_cmd("powerprofilesctl set " .. prev_power)
			end
		end
	end
end
K.sync_gaming_services = M.sync_gaming_services

function kuwai.mode(name)
	if name == nil then
		return M.current
	end
	if not apply[name] then
		K.notify("kuwai: no mode '" .. tostring(name) .. "'", 2500, "error")
		return M.current
	end
	local was_gaming = M.current == "gaming" or K.state["mode"] == "gaming"
	if name ~= "gaming" then
		K.set_state("mode_before_gaming", nil)
		local prev_display = K.state["display_before_gaming"]
		if prev_display then
			K.set_state("display_before_gaming", nil)
			K.set_state("display", prev_display ~= "everyday" and prev_display or nil)
			K.set_state("mode_before_display_gaming", nil)
		elseif K.state["display"] == "gaming" then
			K.set_state("display", nil)
			K.set_state("mode_before_display_gaming", nil)
		end
		M.sync_gaming_services(false)
		if was_gaming and K.night_sync then
			K.night_sync(true)
		end
	else
		if K.state["display_before_gaming"] == nil and K.state["display"] and K.state["display"] ~= "gaming" then
			K.set_state("display_before_gaming", K.state["display"])
		end
		M.sync_gaming_services(true)
	end
	K.set_state("mode", name)
	M.current = name
	K.notify("Mode: " .. name .. " — " .. (M.describe[name] or ""), 2000)
	hl.dispatch(hl.dsp.reload_config())
	return name
end

function kuwai.mode_toggle(name)
	if M.current == name then
		local back = K.state["mode_before_gaming"] or K.state["mode_before_display_gaming"] or "focus"
		K.set_state("mode_before_gaming", nil)
		return kuwai.mode(back)
	end
	K.set_state("mode_before_gaming", M.current)
	return kuwai.mode(name)
end

function kuwai.modes()
	return table.concat(M.list, " ")
end

return M
