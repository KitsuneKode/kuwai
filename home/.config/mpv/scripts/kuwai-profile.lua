local M = {}

local SIT_TO_PROFILE = {
	docked = "quality",
	balanced = "balanced",
	battery = "battery",
}

local VALID_PROFILES = {
	quality = true,
	balanced = true,
	battery = true,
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
		local k, v = line:match("^([%w_]+)=(.*)$")
		if k then
			out[k] = trim(v)
		end
	end
	return out
end

function M.parse_cli_flags(raw)
	local flags = { has_profile = false, has_hwdec = false, no_config = false }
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
		elseif a:match("^%-%-hwdec=") or a == "--no-hwdec" then
			flags.has_hwdec = true
		elseif a == "--hwdec" and i < #args then
			flags.has_hwdec = true
			i = i + 1
		end
		i = i + 1
	end
	return flags
end

local function make_ctx(ctx)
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
	local gpu_path = ctx.gpu_path or (runtime_dir ~= "" and (runtime_dir .. "/kuwai-gpu") or nil)
	return {
		getenv = getenv,
		read = read,
		mtime = mtime,
		power_dir = power_dir,
		sit_path = sit_path,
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

function M.resolve_profile(raw_ctx, route, gpu_kv)
	local ctx = make_ctx(raw_ctx)
	if not route then
		route, gpu_kv = M.resolve_route(ctx)
	elseif not gpu_kv then
		gpu_kv = parse_kv(ctx.read(ctx.gpu_path))
	end

	local env_override = trim(ctx.getenv("KUWAI_VIDEO_PROFILE"))
	if env_override and VALID_PROFILES[env_override] then
		return env_override, "env"
	end

	local sit_raw = trim(ctx.read(ctx.sit_path))
	local sit_prof = sit_raw and SIT_TO_PROFILE[sit_raw] or nil
	local gpu_prof = gpu_kv.profile and SIT_TO_PROFILE[gpu_kv.profile] or nil

	if sit_prof and gpu_prof then
		if ctx.mtime and ctx.gpu_path and ctx.sit_path then
			local gm = ctx.mtime(ctx.gpu_path)
			local sm = ctx.mtime(ctx.sit_path)
			if gm and sm and gm > sm then
				return gpu_prof, "kuwai-gpu"
			end
		end
		return sit_prof, "power-situation"
	elseif sit_prof then
		return sit_prof, "power-situation"
	elseif gpu_prof then
		return gpu_prof, "kuwai-gpu"
	end

	local env_gpu_prof = trim(ctx.getenv("KUWAI_GPU_PROFILE"))
	if env_gpu_prof and SIT_TO_PROFILE[env_gpu_prof] then
		return SIT_TO_PROFILE[env_gpu_prof], "env-gpu-profile"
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
			return "battery", "sysfs-battery"
		end
		return route == "nvidia" and "quality" or "balanced", "sysfs-ac"
	end

	return route == "nvidia" and "quality" or "balanced", "route-default"
end

function M.choose(raw_ctx, forced_profile)
	local route, gpu_kv = M.resolve_route(raw_ctx)
	local profile, source
	if forced_profile and VALID_PROFILES[forced_profile] then
		profile, source = forced_profile, "manual"
	else
		profile, source = M.resolve_profile(raw_ctx, route, gpu_kv)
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

	return {
		route = route,
		profile = profile,
		label = LABELS[profile] or profile,
		source = source,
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
		local key = choice.route .. ":" .. choice.profile .. ":" .. (forced or "auto")
		if key == last_key and not announce then
			return choice
		end
		local avail = known_profiles()
		local saved_hwdec = cli.has_hwdec and mp.get_property("hwdec") or nil
		local applied = {}
		for _, name in ipairs(choice.profiles) do
			if avail[name] then
				mp.commandv("apply-profile", name)
				applied[#applied + 1] = name
			end
		end
		if cli.has_hwdec and saved_hwdec then
			mp.set_property("hwdec", saved_hwdec)
		elseif choice.force_hwdec_no then
			mp.set_property("hwdec", "no")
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
		elseif VALID_PROFILES[req] then
			manual_override = req
			apply_choice(req, true)
		else
			mp.osd_message("kuwai-profile: expected auto, quality, balanced, or battery", 2.0)
		end
	end)
end

return M
