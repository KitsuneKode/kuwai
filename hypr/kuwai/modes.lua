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

function M.sync_gaming_services(entering)
	local helper = K.bin and (K.bin .. "/kuwai-gaming-services") or nil
	if not helper or not hl.exec_cmd then
		return
	end
	local q = K.q or function(s) return "'" .. tostring(s):gsub("'", "'\\''") .. "'" end
	hl.exec_cmd(q(helper) .. " " .. (entering and "enter" or "leave"))
end
K.sync_gaming_services = M.sync_gaming_services

if hl.on then
	hl.on("hyprland.start", function()
		if M.current == "gaming" then
			M.sync_gaming_services(true)
		end
	end)
end

function kuwai.mode(name)
	if name == nil then
		return M.current
	end
	if not apply[name] then
		K.notify("There’s no “" .. tostring(name) .. "” mode", 2500, "info")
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
	K.notify((name:gsub("^%l", string.upper)) .. " mode — " .. (M.describe[name] or ""), 2000, "ok", ({ gaming = "game-controller", battery = "battery-high" })[name] or "sparkle")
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
