local K = require("kuwai.core")

local M = { active = K.platform == "omarchy", loaded_base = false, user_overrides = {}, spare = {} }
if not M.active then
	return M
end

_G.omarchy_default_bindings = false
_G.omarchy_default_gestures = false
M.defaults_off = { "omarchy_default_bindings", "omarchy_default_gestures" }

local function file_exists(p)
	if type(K.exists) == "function" then
		return K.exists(p)
	end
	local f = io.open(p, "r")
	if f then
		f:close()
		return true
	end
	return false
end

local function bootstrap_path()
	local env_marker = os.getenv("KUWAI_PLATFORM_MARKER")
	if env_marker and env_marker ~= "" and file_exists(env_marker) then
		return env_marker
	end
	local base = os.getenv("OMARCHY_PATH")
	if base and base ~= "" then
		local p = base .. "/default/hypr/bootstrap.lua"
		if file_exists(p) then
			return p
		end
	end
	local sys = "/usr/share/omarchy/default/hypr/bootstrap.lua"
	if file_exists(sys) then
		return sys
	end
	return nil
end

local function take_workspaces()
	local name = "default.hypr.monitor-workspaces"
	package.preload[name] = function()
		local path = package.searchpath(name, package.path)
		if not path then
			return true
		end
		local on = hl.on
		hl.on = function() end
		local ok, mod = pcall(dofile, path)
		hl.on = on
		if not ok then
			K.err(name .. ": " .. tostring(mod))
			return true
		end
		return mod
	end
end

local function answer_workspaces()
	local theirs = type(_G.o) == "table" and _G.o.workspaces
	if type(theirs) ~= "table" then
		return
	end
	local function ours()
		return K.workspaces or require("kuwai.workspaces")
	end
	theirs.workspace_id = function(monitor, slot)
		return ours().base(monitor) + slot
	end
	theirs.focus = function(slot, monitor)
		return function()
			ours().go(slot, monitor and hl.get_monitor(monitor) or nil)
		end
	end
	theirs.move_window = function(slot, follow)
		return ours().send(slot, follow ~= false)
	end
	theirs.move_to_monitor = function(direction)
		return hl.dsp.workspace.move({ monitor = direction })
	end
end

local COMMANDS = {
	menu = function(t)
		return "omarchy-menu toggle " .. K.q(t)
	end,
	panel = function(t)
		return "omarchy-shell shell toggle " .. K.q(t)
	end,
	audio = function(t)
		return "omarchy-audio-output-volume " .. K.q(t)
	end,
	brightness = function(t)
		return "omarchy-brightness-display " .. (t == "raise" and "+5%" or "5%-")
	end,
	ipc = function(t)
		local target, method = t:match("^(.+)%.([^.]+)$")
		return target and ("omarchy-shell " .. K.q(target) .. " " .. K.q(method))
	end,
	panelAt = function(t)
		local section, index = t:match("^([^:]+):(.+)$")
		return section and ("omarchy-shell -q shell togglePanelAt " .. K.q(section) .. " " .. K.q(index))
	end,
}

local function answer_shortcuts()
	local dsp = hl.dsp
	local raw = dsp and dsp.global
	if not raw or M.shortcuts then
		return
	end
	dsp.global = function(name, ...)
		local kind, target = tostring(name):match("^omarchy:(%a+)%.(.+)$")
		local command = kind and COMMANDS[kind] and COMMANDS[kind](target)
		if command then
			return dsp.exec_cmd(command)
		end
		return raw(name, ...)
	end
	M.shortcuts = true
end

local boot = bootstrap_path()
if boot and not _G._kuwai_omarchy_bootstrapped then
	_G._kuwai_omarchy_bootstrapped = true
	local ok, err = pcall(dofile, boot)
	if ok then
		take_workspaces()
		ok, err = pcall(require, "default.hypr.omarchy")
		M.loaded_base = ok
	end
	if not ok then
		K.err("Omarchy's defaults: " .. tostring(err))
	end
	answer_workspaces()
	answer_shortcuts()
end

local function load_file(name)
	local path = (os.getenv("XDG_CONFIG_HOME") or ((os.getenv("HOME") or "") .. "/.config")) .. "/hypr/" .. name
	if not file_exists(path) then
		return
	end
	local ok, err = pcall(dofile, path)
	if ok then
		M.user_overrides[#M.user_overrides + 1] = name
	else
		K.err("hypr/" .. name .. ": " .. tostring(err))
	end
end

local function bind_as_ours(bind, keys, action, opts)
	local ours = {}
	for k, v in pairs(opts) do
		ours[k] = v
	end
	ours.description = nil
	local wrapper = hl.bind
	hl.bind = bind
	local made = K.bind(keys, opts.description, action, ours)
	hl.bind = wrapper
	return made
end

local SPARE = {
	{ "media" },
	{ "clipboard", "SUPER + CTRL + V" },
	{
		"utilities",
		"SUPER + SPACE", "SUPER + ALT + SPACE", "SUPER + K", "XF86PowerOff", "SUPER + CTRL + L",
		"SUPER + CTRL + E", "SUPER + CTRL + C", "SUPER + CTRL + O", "SUPER + CTRL + H", "SUPER + CTRL + W",
		"SUPER + SHIFT + CTRL + SPACE", "SUPER + CTRL + B", "SUPER + CTRL + D", "SUPER + CTRL + ALT + D", "SUPER + CTRL + X",
		"SUPER + CTRL + R", "SUPER + SHIFT + CTRL + R", "SUPER + SHIFT + ALT + comma", "SUPER + CTRL + ALT + comma",
		"SUPER + CTRL + ALT + T", "SUPER + CTRL + ALT + B", "SUPER + CTRL + PRINT", "ALT + PRINT",
	},
	{ "applications" },
}

local function own_choices()
	local text = "\n" .. (K.read(K.config_home .. "/kuwai/omarchy-hyprland.lua.bak") or "")
	local function off(name)
		return text:find("\n%s*" .. name .. "%s*=%s*false") ~= nil
	end
	if off("omarchy_preinstalled_bindings") then
		_G.omarchy_preinstalled_bindings = false
	end
	return off("omarchy_default_bindings")
end

local function load_spare_keys()
	if not M.loaded_base or own_choices() then
		return
	end
	local bind, unbind, on = hl.bind, hl.unbind, hl.on
	local inert = { set_enabled = function() end, remove = function() end }
	local wanted
	hl.on, hl.unbind = function() end, function() end
	hl.bind = function(keys, action, opts)
		opts = opts or {}
		local chord = K.chord(keys)
		if wanted and wanted[chord] and chord == K.chord("SUPER + CTRL + L")
			and not opts.release and (opts.description or "") ~= "" and not K.binds[K.bind_id(keys)] then
			K.unbind(keys)
		end
		local taken = K.binds[K.bind_id(keys)] or K.binds[K.bind_id(keys, true)]
		if taken or (opts.description or "") == "" or (wanted and not wanted[chord]) then
			return inert
		end
		M.spare[#M.spare + 1] = keys
		return bind_as_ours(bind, keys, action, opts) or inert
	end
	K.group("Omarchy")
	for _, set in ipairs(SPARE) do
		wanted = #set > 1 and {} or nil
		for i = 2, #set do
			wanted[K.chord(set[i])] = true
		end
		local name = "default.hypr.bindings." .. set[1]
		if package.searchpath(name, package.path) then
			local ok, err = pcall(require, name)
			if not ok then
				K.err(name .. ": " .. tostring(err))
			end
		end
	end
	K.group(nil)
	hl.bind, hl.unbind, hl.on = bind, unbind, on
end

local function with_user_keys(load)
	local bind, unbind, define = hl.bind, hl.unbind, hl.define_submap
	local cleared, inside = {}, false
	local function clear(keys)
		cleared[K.chord(keys)] = true
		K.unbind(keys)
	end
	hl.unbind = function(keys, ...)
		clear(keys)
		if unbind then
			return unbind(keys, ...)
		end
	end
	hl.define_submap = function(name, a, b)
		local function wrapped(fn)
			return type(fn) == "function" and function(...)
				inside = true
				local ok, err = pcall(fn, ...)
				inside = false
				if not ok then
					error(err, 0)
				end
			end or fn
		end
		return define(name, wrapped(a), wrapped(b))
	end
	hl.bind = function(keys, action, opts)
		opts = opts or {}
		if inside or opts.device or tostring(keys):find("^switch:") then
			return bind(keys, action, opts)
		end
		if not cleared[K.chord(keys)] then
			clear(keys)
		end
		if K.binds[K.bind_id(keys, opts.release)] then
			return bind(keys, action, opts)
		end
		return bind_as_ours(bind, keys, action, opts)
	end
	K.group("Launch|Yours")
	local ok, err = pcall(load)
	K.group(nil)
	hl.bind, hl.unbind, hl.define_submap = bind, unbind, define
	if not ok then
		K.err(tostring(err))
	end
end

local function state_home()
	local v = os.getenv("XDG_STATE_HOME")
	return (v and v ~= "") and v or ((os.getenv("HOME") or "") .. "/.local/state")
end

function M.saved_screens(text)
	local rows, seen = {}, {}
	for line in tostring(text or ""):gmatch("[^\n]+") do
		local mode, position, scale, transform, identity = line:match("^([^\t]*)\t([^\t]*)\t([^\t]*)\t([^\t]*)\t([^\t]+)$")
		if not identity then
			mode, position, scale, identity = line:match("^([^\t]*)\t([^\t]*)\t([^\t]*)\t([^\t]+)$")
		end
		if identity then
			local base = identity:gsub(" #%d+$", "")
			local spec = {
				output = base:match("^%u[%w]*%-[%w%-]*%d$") and base or ("desc:" .. base),
				mode = mode ~= "" and mode or "preferred",
				position = position ~= "" and position or "auto",
				scale = tonumber(scale) or "auto",
				transform = tonumber(transform),
			}
			if seen[base] then
				seen[base].position = "auto"
			else
				seen[base] = spec
				rows[#rows + 1] = spec
			end
		end
	end
	return rows
end

local function load_screens()
	if _G.omarchy_monitor_panel_settings == false then
		return
	end
	local rows = M.saved_screens(K.read(state_home() .. "/omarchy/monitors/settings"))
	for _, spec in ipairs(rows) do
		local ok, err = pcall(hl.monitor, spec)
		if not ok then
			K.err("saved display " .. spec.output .. ": " .. tostring(err))
		end
	end
	if #rows > 0 then
		M.user_overrides[#M.user_overrides + 1] = "displays"
	end
end

local function load_devices()
	local ok, disable = pcall(require, "default.hypr.disabled-input-device")
	if ok and type(disable) == "function" then
		for _, kind in ipairs({ "touchpad", "touchscreen" }) do
			pcall(disable, kind)
		end
	end
end

function M.load_user_overrides()
	load_file("monitors.lua")
	load_screens()
	load_spare_keys()
	with_user_keys(function()
		load_file("input.lua")
		load_devices()
		load_file("bindings.lua")
		load_file("looknfeel.lua")
		load_file("autostart.lua")
	end)
	return M.user_overrides
end

if K.gpu and K.gpu.nvidia and (os.getenv("GSK_RENDERER") or "") == "" then
	hl.env("GSK_RENDERER", "gl")
	M.gsk = "gl"
end

return M
