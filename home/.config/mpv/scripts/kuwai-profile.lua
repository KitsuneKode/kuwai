local M = {}

local SIT_TO_PROFILE = {
	docked = "quality",
	balanced = "balanced",
	battery = "battery",
}

local CREATOR_PRESETS = {
	accurate = true,
	design = true,
	photo = true,
	video = true,
}

local VALID_DISPLAY_PRESETS = {
	everyday = true,
	accurate = true,
	design = true,
	photo = true,
	video = true,
	movie = true,
	gaming = true,
	battery = true,
}

local VALID_PROFILES = {
	quality = true,
	balanced = true,
	battery = true,
	accurate = true,
	movie = true,
	["movie-60"] = true,
	gaming = true,
}

local VALID_ROUTES = {
	intel = true,
	amd = true,
	nvidia = true,
	v4l2 = true,
	none = true,
}

local LIBVA_TO_ROUTE = {
	iHD = "intel",
	i965 = "intel",
	radeonsi = "amd",
	nvidia = "nvidia",
}

local AC_NAMES = { "ACAD", "AC", "AC0", "ADP0", "ADP1", "ACAD0" }

local LABELS = {
	quality = "Quality",
	balanced = "Balanced",
	battery = "Battery",
	accurate = "Accurate",
	movie = "Movie",
	["movie-60"] = "Movie 60 Hz",
	gaming = "Game",
	off = "Off",
}

local VALUE_OPTS = {
	hwdec = true,
	["gpu-hwdec-interop"] = true,
	scale = true,
	["scale-antiring"] = true,
	cscale = true,
	["cscale-antiring"] = true,
	dscale = true,
	dither = true,
	["dither-depth"] = true,
	["target-colorspace-hint"] = true,
	["target-colorspace-hint-mode"] = true,
	["wayland-content-type"] = true,
	["tone-mapping"] = true,
	["hdr-compute-peak"] = true,
	["hdr-peak-percentile"] = true,
	["hdr-contrast-recovery"] = true,
	["video-sync"] = true,
	tscale = true,
}

local FLAG_OPTS = {
	["vulkan-async-compute"] = true,
	["correct-downscaling"] = true,
	["linear-downscaling"] = true,
	["sigmoid-upscaling"] = true,
	deband = true,
	["allow-delayed-peak-detect"] = true,
	["inverse-tone-mapping"] = true,
	interpolation = true,
}

local function trim(s)
	if type(s) ~= "string" then
		return nil
	end
	local t = s:match("^%s*(.-)%s*$")
	return t ~= "" and t or nil
end

local function default_read(path)
	if not path or path == "" then
		return nil
	end
	local f = io.open(path, "rb")
	if not f then
		return nil
	end
	local data = f:read("*a")
	f:close()
	return data
end

local function parse_kv(text)
	local out = {}
	if type(text) ~= "string" then
		return out
	end
	for line in text:gmatch("[^\r\n]+") do
		local k, v = line:match("^([%w_%.%-]+)=(.*)$")
		if k then
			out[k] = trim(v)
		end
	end
	return out
end

function M.parse_cli_flags(raw)
	local flags = { has_profile = false, has_hwdec = false, no_config = false, opts = {} }
	if type(raw) ~= "string" or raw == "" then
		return flags
	end
	local args = {}
	for part in raw:gmatch("([^%z]+)") do
		args[#args + 1] = part
	end
	local i = 2
	while i <= #args do
		local a = args[i]
		if a == "--" then
			break
		elseif a == "--no-config" then
			flags.no_config = true
		elseif a:match("^%-%-profile=") then
			flags.has_profile = true
		elseif a == "--profile" and i < #args then
			flags.has_profile = true
			i = i + 1
		elseif a:sub(1, 5) == "--no-" then
			local opt = a:sub(6)
			if VALUE_OPTS[opt] or FLAG_OPTS[opt] then
				flags.opts[opt] = true
				if opt == "hwdec" then
					flags.has_hwdec = true
				end
			end
		elseif a:sub(1, 2) == "--" then
			local eq_opt = a:match("^%-%-([%w%-]+)=")
			if eq_opt then
				if VALUE_OPTS[eq_opt] or FLAG_OPTS[eq_opt] then
					flags.opts[eq_opt] = true
					if eq_opt == "hwdec" then
						flags.has_hwdec = true
					end
				end
			else
				local opt = a:sub(3)
				if VALUE_OPTS[opt] and i < #args then
					flags.opts[opt] = true
					if opt == "hwdec" then
						flags.has_hwdec = true
					end
					i = i + 1
				elseif FLAG_OPTS[opt] then
					flags.opts[opt] = true
				end
			end
		end
		i = i + 1
	end
	return flags
end

local function make_ctx(ctx)
	if type(ctx) == "table" and ctx._ready then
		return ctx
	end
	ctx = ctx or {}
	local getenv = ctx.getenv or os.getenv
	local read = ctx.read or default_read
	local mtime = ctx.mtime
	local home = getenv("HOME") or ""
	local state_home = getenv("XDG_STATE_HOME")
	if not state_home or state_home == "" then
		state_home = home ~= "" and (home .. "/.local/state") or ""
	end
	local runtime_dir = getenv("XDG_RUNTIME_DIR") or ""
	local power_dir = ctx.power_supply_dir or getenv("KUWAI_POWER_SUPPLY_DIR") or "/sys/class/power_supply"
	local sit_path = ctx.situation_path or (state_home ~= "" and (state_home .. "/kuwai/power-situation") or nil)
	local state_path = ctx.state_path or (state_home ~= "" and (state_home .. "/kuwai/state") or nil)
	local gpu_path = ctx.gpu_path or (runtime_dir ~= "" and (runtime_dir .. "/kuwai-gpu") or nil)
	return {
		_ready = true,
		getenv = getenv,
		read = read,
		mtime = mtime,
		power_dir = power_dir,
		sit_path = sit_path,
		state_path = state_path,
		gpu_path = gpu_path,
	}
end

function M.resolve_route(raw_ctx)
	local ctx = make_ctx(raw_ctx)
	local gpu_kv = parse_kv(ctx.read(ctx.gpu_path))
	if gpu_kv.primary and VALID_ROUTES[gpu_kv.primary] then
		return gpu_kv.primary, gpu_kv
	end
	local env_route = trim(ctx.getenv("KUWAI_VIDEO_ROUTE"))
	if env_route and VALID_ROUTES[env_route] then
		return env_route, gpu_kv
	end
	local env_primary = trim(ctx.getenv("KUWAI_GPU_PRIMARY"))
	if env_primary and VALID_ROUTES[env_primary] then
		return env_primary, gpu_kv
	end
	local libva = trim(ctx.getenv("LIBVA_DRIVER_NAME"))
	if libva and LIBVA_TO_ROUTE[libva] then
		return LIBVA_TO_ROUTE[libva], gpu_kv
	end
	return "none", gpu_kv
end

function M.resolve_display(raw_ctx)
	local ctx = make_ctx(raw_ctx)
	local state_kv = parse_kv(ctx.read(ctx.state_path))
	local preset = "everyday"
	local source = "default"

	local env_disp = trim(ctx.getenv("KUWAI_DISPLAY_PRESET"))
	if env_disp and VALID_DISPLAY_PRESETS[env_disp] then
		preset = env_disp
		source = "env-display"
	elseif state_kv.display and VALID_DISPLAY_PRESETS[state_kv.display] and state_kv.display ~= "everyday" then
		preset = state_kv.display
		source = "display-state"
	elseif
		state_kv.display_auto
		and VALID_DISPLAY_PRESETS[state_kv.display_auto]
		and state_kv.display_auto ~= "everyday"
		and state_kv.display_auto ~= "movie"
	then
		preset = state_kv.display_auto
		source = "display-auto"
	end

	local env_hdr = trim(ctx.getenv("KUWAI_DISPLAY_HDR"))
	local hdr_choice
	if env_hdr == "on" then
		hdr_choice = true
	elseif env_hdr == "off" then
		hdr_choice = false
	else
		hdr_choice = state_kv.display_hdr == "on"
	end
	local hdr_active = hdr_choice and not CREATOR_PRESETS[preset]

	return preset, source, hdr_active
end

function M.resolve_situation(raw_ctx, route, gpu_kv)
	local ctx = make_ctx(raw_ctx)
	if not route then
		route, gpu_kv = M.resolve_route(ctx)
	elseif not gpu_kv then
		gpu_kv = parse_kv(ctx.read(ctx.gpu_path))
	end

	local sit_raw = trim(ctx.read(ctx.sit_path))
	local sit_prof = sit_raw and SIT_TO_PROFILE[sit_raw] or nil
	local gpu_prof = gpu_kv.profile and SIT_TO_PROFILE[gpu_kv.profile] or nil

	if sit_prof and gpu_prof then
		if ctx.mtime and ctx.gpu_path and ctx.sit_path then
			local gm = ctx.mtime(ctx.gpu_path)
			local sm = ctx.mtime(ctx.sit_path)
			if gm and sm and gm > sm then
				return gpu_prof, "kuwai-gpu", gpu_kv.profile
			end
		end
		return sit_prof, "power-situation", sit_raw
	elseif sit_prof then
		return sit_prof, "power-situation", sit_raw
	elseif gpu_prof then
		return gpu_prof, "kuwai-gpu", gpu_kv.profile
	end

	local env_gpu_prof = trim(ctx.getenv("KUWAI_GPU_PROFILE"))
	if env_gpu_prof and SIT_TO_PROFILE[env_gpu_prof] then
		return SIT_TO_PROFILE[env_gpu_prof], "env-gpu-profile", env_gpu_prof
	end

	local saw_ac = false
	local on_ac = false
	for _, name in ipairs(AC_NAMES) do
		local val = trim(ctx.read(ctx.power_dir .. "/" .. name .. "/online"))
		if val then
			saw_ac = true
			if val == "1" then
				on_ac = true
				break
			end
		end
	end
	if saw_ac then
		if not on_ac then
			return "battery", "sysfs-battery", "battery"
		end
		if route == "nvidia" then
			return "quality", "sysfs-ac", "docked"
		end
		return "balanced", "sysfs-ac", "balanced"
	end

	if route == "nvidia" then
		return "quality", "route-default", "docked"
	end
	return "balanced", "route-default", "balanced"
end

function M.resolve_profile(raw_ctx, route, gpu_kv)
	local ctx = make_ctx(raw_ctx)
	if not route then
		route, gpu_kv = M.resolve_route(ctx)
	elseif not gpu_kv then
		gpu_kv = parse_kv(ctx.read(ctx.gpu_path))
	end

	local env_override = trim(ctx.getenv("KUWAI_VIDEO_PROFILE"))
	if env_override == "off" or env_override == "none" then
		return "off", "env"
	end
	if env_override and VALID_PROFILES[env_override] then
		return env_override, "env"
	end

	local display_preset, disp_source = M.resolve_display(ctx)
	local sit_prof, sit_source, sit_name = M.resolve_situation(ctx, route, gpu_kv)

	if CREATOR_PRESETS[display_preset] then
		return "accurate", disp_source
	elseif display_preset == "movie" then
		if route == "nvidia" and sit_name ~= "battery" then
			return "movie", disp_source
		end
		return "movie-60", disp_source
	elseif display_preset == "gaming" then
		return "gaming", disp_source
	elseif display_preset == "battery" then
		return "battery", disp_source
	end

	return sit_prof, sit_source
end

function M.choose(raw_ctx, forced_profile)
	local route, gpu_kv = M.resolve_route(raw_ctx)
	local display_preset, _, hdr_active = M.resolve_display(raw_ctx)
	local profile, source
	if forced_profile == "off" or forced_profile == "none" then
		profile, source = "off", "manual"
	elseif forced_profile and VALID_PROFILES[forced_profile] then
		profile, source = forced_profile, "manual"
	else
		profile, source = M.resolve_profile(raw_ctx, route, gpu_kv)
	end

	if profile == "off" then
		return {
			route = route,
			profile = "off",
			label = LABELS.off,
			source = source,
			display = display_preset,
			hdr = false,
			profiles = {},
			force_hwdec_no = false,
		}
	end

	if profile == "accurate" then
		hdr_active = false
	end

	local profiles = {}
	local force_hwdec_no = false
	if profile == "battery" then
		profiles[#profiles + 1] = "kuwai-battery"
		if route == "none" then
			force_hwdec_no = true
		end
	else
		if route == "nvidia" then
			profiles[#profiles + 1] = "kuwai-nvidia"
		elseif route == "intel" or route == "amd" then
			profiles[#profiles + 1] = "kuwai-igpu"
		end
		profiles[#profiles + 1] = "kuwai-" .. profile
	end
	if hdr_active then
		profiles[#profiles + 1] = "kuwai-hdr"
	end

	return {
		route = route,
		profile = profile,
		label = LABELS[profile] or profile,
		source = source,
		display = display_preset,
		hdr = hdr_active,
		profiles = profiles,
		force_hwdec_no = force_hwdec_no,
	}
end

local ok_mp, mp = pcall(require, "mp")
if ok_mp and type(mp) == "table" and mp.commandv then
	local ok_utils, utils = pcall(require, "mp.utils")
	local function mtime_fn(path)
		if not (ok_utils and utils and utils.file_info) then
			return nil
		end
		local info = utils.file_info(path)
		return info and info.mtime or nil
	end

	local cli = M.parse_cli_flags(default_read("/proc/self/cmdline"))
	local saved_cli_opts = {}
	for opt in pairs(cli.opts) do
		saved_cli_opts[opt] = mp.get_property_native(opt)
	end
	local manual_override = nil
	local last_key = nil

	local function known_profiles()
		local set = {}
		local list = mp.get_property_native("profile-list")
		if type(list) == "table" then
			for _, entry in ipairs(list) do
				if type(entry) == "table" and entry.name then
					set[entry.name] = true
				end
			end
		end
		return set
	end

	local function apply_choice(forced, announce)
		local choice = M.choose({ mtime = mtime_fn }, forced)
		local key = choice.route .. ":" .. choice.profile .. ":" .. tostring(choice.hdr) .. ":" .. (forced or "auto")
		if key == last_key and not announce then
			return choice
		end
		if choice.profile == "off" then
			last_key = key
			if announce then
				mp.osd_message("Video profile: Off", 1.8)
			end
			return choice
		end
		local avail = known_profiles()
		local applied = {}
		for _, name in ipairs(choice.profiles) do
			if avail[name] then
				mp.commandv("apply-profile", name)
				applied[#applied + 1] = name
			end
		end
		if choice.force_hwdec_no and not cli.opts["hwdec"] then
			mp.set_property("hwdec", "no")
		end
		for opt, val in pairs(saved_cli_opts) do
			if val ~= nil then
				mp.set_property_native(opt, val)
			end
		end
		last_key = key
		if #applied > 0 then
			mp.msg.info(
				("kuwai-profile: %s (%s via %s -> %s)"):format(
					choice.profile,
					choice.route,
					choice.source,
					table.concat(applied, ", ")
				)
			)
		end
		if announce then
			mp.osd_message(("Video profile: %s (%s)"):format(choice.label, choice.route), 1.8)
		end
		return choice
	end

	if not cli.has_profile and not cli.no_config then
		apply_choice(nil, false)
		mp.register_event("start-file", function()
			if not manual_override then
				apply_choice(nil, false)
			end
		end)
	end

	mp.register_script_message("kuwai-profile", function(arg)
		local req = trim(arg)
		if req == "auto" or req == nil then
			manual_override = nil
			apply_choice(nil, true)
		elseif req == "off" or req == "none" then
			manual_override = "off"
			apply_choice("off", true)
		elseif VALID_PROFILES[req] then
			manual_override = req
			apply_choice(req, true)
		else
			mp.osd_message("kuwai-profile: expected auto, off, quality, balanced, battery, accurate, movie, movie-60, or gaming", 2.0)
		end
	end)
end

return M
