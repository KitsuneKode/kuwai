local K = require("kuwai.core")

local M = { active = K.platform == "omarchy", loaded_base = false, user_overrides = {} }
if not M.active then
	return M
end

_G.omarchy_default_bindings = false
_G.omarchy_default_gestures = false
M.defaults_off = { "omarchy_default_bindings", "omarchy_default_gestures" }

local function bootstrap_path()
	local env_marker = os.getenv("KUWAI_PLATFORM_MARKER")
	if env_marker and env_marker ~= "" and K.exists(env_marker) then
		return env_marker
	end
	local base = os.getenv("OMARCHY_PATH")
	if base and base ~= "" then
		local p = base .. "/default/hypr/bootstrap.lua"
		if K.exists(p) then
			return p
		end
	end
	local sys = "/usr/share/omarchy/default/hypr/bootstrap.lua"
	if K.exists(sys) then
		return sys
	end
	return nil
end

local boot = bootstrap_path()
if boot and not _G._kuwai_omarchy_bootstrapped then
	_G._kuwai_omarchy_bootstrapped = true
	local ok = pcall(dofile, boot)
	if ok then
		local req_ok = pcall(require, "default.hypr.omarchy")
		M.loaded_base = req_ok
	end
end

function M.load_user_overrides()
	local cfg = (os.getenv("XDG_CONFIG_HOME") or ((os.getenv("HOME") or "") .. "/.config")) .. "/hypr"
	for _, name in ipairs({ "monitors.lua", "input.lua", "looknfeel.lua" }) do
		local path = cfg .. "/" .. name
		if K.exists(path) then
			local ok = pcall(dofile, path)
			if ok then
				M.user_overrides[#M.user_overrides + 1] = name
			end
		end
	end
	return M.user_overrides
end

if K.gpu and K.gpu.nvidia and (os.getenv("GSK_RENDERER") or "") == "" then
	hl.env("GSK_RENDERER", "gl")
	M.gsk = "gl"
end

return M
