local P = dofile('home/.config/mpv/scripts/kuwai-profile.lua')

local function make_ctx(opts)
	opts = opts or {}
	local env = opts.env or {}
	local files = opts.files or {}
	local mtimes = opts.mtimes or {}
	return {
		getenv = function(k)
			return env[k]
		end,
		read = function(p)
			return files[p]
		end,
		mtime = function(p)
			return mtimes[p]
		end,
		situation_path = '/state/kuwai/power-situation',
		gpu_path = '/run/kuwai-gpu',
		power_supply_dir = '/sys/class/power_supply',
	}
end

local function eq_list(a, b)
	if #a ~= #b then
		return false
	end
	for i = 1, #a do
		if a[i] ~= b[i] then
			return false
		end
	end
	return true
end

local c1 = P.choose(make_ctx({
	files = {
		['/run/kuwai-gpu'] = 'primary=nvidia\nprofile=docked\n',
		['/state/kuwai/power-situation'] = 'docked\n',
	},
}))
assert(c1.route == 'nvidia' and c1.profile == 'quality' and c1.source == 'power-situation')
assert(eq_list(c1.profiles, { 'kuwai-nvidia', 'kuwai-quality' }))

local c2 = P.choose(make_ctx({
	files = {
		['/run/kuwai-gpu'] = 'primary=intel\nprofile=docked\n',
		['/state/kuwai/power-situation'] = 'docked\n',
	},
}))
assert(c2.route == 'intel' and c2.profile == 'quality')
assert(eq_list(c2.profiles, { 'kuwai-igpu', 'kuwai-quality' }))

local c3 = P.choose(make_ctx({
	files = {
		['/run/kuwai-gpu'] = 'primary=intel\nprofile=balanced\n',
		['/state/kuwai/power-situation'] = 'balanced\n',
	},
}))
assert(c3.route == 'intel' and c3.profile == 'balanced')
assert(eq_list(c3.profiles, { 'kuwai-igpu', 'kuwai-balanced' }))

local c4 = P.choose(make_ctx({
	files = {
		['/run/kuwai-gpu'] = 'primary=nvidia\nprofile=docked\n',
		['/state/kuwai/power-situation'] = 'battery\n',
	},
	mtimes = {
		['/run/kuwai-gpu'] = 100,
		['/state/kuwai/power-situation'] = 200,
	},
}))
assert(c4.profile == 'battery' and c4.source == 'power-situation')
assert(eq_list(c4.profiles, { 'kuwai-battery' }))

local c5 = P.choose(make_ctx({
	files = {
		['/run/kuwai-gpu'] = 'primary=intel\nprofile=battery\n',
		['/state/kuwai/power-situation'] = 'docked\n',
	},
	mtimes = {
		['/run/kuwai-gpu'] = 300,
		['/state/kuwai/power-situation'] = 100,
	},
}))
assert(c5.profile == 'battery' and c5.source == 'kuwai-gpu')
assert(eq_list(c5.profiles, { 'kuwai-battery' }))

local c6 = P.choose(make_ctx({
	env = { KUWAI_VIDEO_PROFILE = 'quality', KUWAI_VIDEO_ROUTE = 'amd' },
	files = { ['/state/kuwai/power-situation'] = 'battery\n' },
}))
assert(c6.route == 'amd' and c6.profile == 'quality' and c6.source == 'env')
assert(eq_list(c6.profiles, { 'kuwai-igpu', 'kuwai-quality' }))

local c7 = P.choose(make_ctx({
	env = { LIBVA_DRIVER_NAME = 'iHD' },
	files = { ['/sys/class/power_supply/ACAD/online'] = '0\n' },
}))
assert(c7.route == 'intel' and c7.profile == 'battery' and c7.source == 'sysfs-battery')
assert(eq_list(c7.profiles, { 'kuwai-battery' }))

local c8 = P.choose(make_ctx({
	env = { LIBVA_DRIVER_NAME = 'iHD' },
	files = { ['/sys/class/power_supply/ACAD/online'] = '1\n' },
}))
assert(c8.route == 'intel' and c8.profile == 'balanced' and c8.source == 'sysfs-ac')

local c9 = P.choose(make_ctx({
	files = { ['/state/kuwai/power-situation'] = 'battery\n' },
}))
assert(c9.route == 'none' and c9.profile == 'battery' and c9.force_hwdec_no == true)

local c10 = P.choose(make_ctx({
	env = { KUWAI_GPU_PRIMARY = 'nvidia', KUWAI_GPU_PROFILE = 'docked' },
}))
assert(c10.route == 'nvidia' and c10.profile == 'quality' and c10.source == 'env-gpu-profile')

local f1 = P.parse_cli_flags('mpv\0--profile=low-latency\0clip.mkv\0')
assert(f1.has_profile and not f1.has_hwdec and not f1.no_config)
local f2 = P.parse_cli_flags('mpv\0--profile\0kuwai-battery\0--hwdec=no\0clip.mkv\0')
assert(f2.has_profile and f2.has_hwdec)
local f3 = P.parse_cli_flags('mpv\0--\0--profile=ignored\0')
assert(not f3.has_profile and not f3.has_hwdec)
local f4 = P.parse_cli_flags('mpv\0--no-config\0clip.mkv\0')
assert(f4.no_config)

print('mpv profile fixtures pass')
