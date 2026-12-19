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
		state_path = '/state/kuwai/state',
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
local f5 = P.parse_cli_flags('mpv\0--interpolation\0--no-deband\0--video-sync=display-resample\0--target-colorspace-hint\0yes\0clip.mkv\0')
assert(not f5.has_profile and not f5.has_hwdec)
assert(f5.opts.interpolation and f5.opts.deband and f5.opts['video-sync'] and f5.opts['target-colorspace-hint'])

for _, preset in ipairs({ 'accurate', 'design', 'photo', 'video' }) do
	local ca = P.choose(make_ctx({
		files = {
			['/run/kuwai-gpu'] = 'primary=nvidia\nprofile=docked\n',
			['/state/kuwai/power-situation'] = 'docked\n',
			['/state/kuwai/state'] = 'display=' .. preset .. '\ndisplay_hdr=on\n',
		},
	}))
	assert(ca.profile == 'accurate' and ca.display == preset and ca.hdr == false and ca.source == 'display-state')
	assert(eq_list(ca.profiles, { 'kuwai-nvidia', 'kuwai-accurate' }))

	local ci = P.choose(make_ctx({
		files = {
			['/run/kuwai-gpu'] = 'primary=intel\nprofile=balanced\n',
			['/state/kuwai/power-situation'] = 'balanced\n',
			['/state/kuwai/state'] = 'display=' .. preset .. '\ndisplay_hdr=on\n',
		},
	}))
	assert(ci.profile == 'accurate' and ci.hdr == false)
	assert(eq_list(ci.profiles, { 'kuwai-igpu', 'kuwai-accurate' }))
end

local c_auto_acc = P.choose(make_ctx({
	files = {
		['/run/kuwai-gpu'] = 'primary=nvidia\nprofile=docked\n',
		['/state/kuwai/state'] = 'display_auto=accurate\ndisplay_hdr=on\n',
	},
}))
assert(c_auto_acc.profile == 'accurate' and c_auto_acc.source == 'display-auto' and c_auto_acc.hdr == false)

local c_movie_acer = P.choose(make_ctx({
	files = {
		['/run/kuwai-gpu'] = 'primary=nvidia\nprofile=docked\n',
		['/state/kuwai/power-situation'] = 'docked\n',
		['/state/kuwai/state'] = 'display=movie\n',
	},
}))
assert(c_movie_acer.profile == 'movie' and c_movie_acer.hdr == false and c_movie_acer.source == 'display-state')
assert(eq_list(c_movie_acer.profiles, { 'kuwai-nvidia', 'kuwai-movie' }))

local c_movie_acer_hdr = P.choose(make_ctx({
	files = {
		['/run/kuwai-gpu'] = 'primary=nvidia\nprofile=docked\n',
		['/state/kuwai/power-situation'] = 'docked\n',
		['/state/kuwai/state'] = 'display=movie\ndisplay_hdr=on\n',
	},
}))
assert(c_movie_acer_hdr.profile == 'movie' and c_movie_acer_hdr.hdr == true)
assert(eq_list(c_movie_acer_hdr.profiles, { 'kuwai-nvidia', 'kuwai-movie', 'kuwai-hdr' }))

local c_movie_laptop = P.choose(make_ctx({
	files = {
		['/run/kuwai-gpu'] = 'primary=intel\nprofile=balanced\n',
		['/state/kuwai/power-situation'] = 'balanced\n',
		['/state/kuwai/state'] = 'display=movie\n',
	},
}))
assert(c_movie_laptop.profile == 'movie-60' and c_movie_laptop.hdr == false)
assert(eq_list(c_movie_laptop.profiles, { 'kuwai-igpu', 'kuwai-movie-60' }))

local c_movie_bat = P.choose(make_ctx({
	files = {
		['/run/kuwai-gpu'] = 'primary=nvidia\nprofile=docked\n',
		['/state/kuwai/power-situation'] = 'battery\n',
		['/state/kuwai/state'] = 'display=movie\n',
	},
}))
assert(c_movie_bat.profile == 'movie-60')
assert(eq_list(c_movie_bat.profiles, { 'kuwai-nvidia', 'kuwai-movie-60' }))

local c_stale_auto_movie = P.choose(make_ctx({
	files = {
		['/run/kuwai-gpu'] = 'primary=nvidia\nprofile=docked\n',
		['/state/kuwai/power-situation'] = 'docked\n',
		['/state/kuwai/state'] = 'display_auto=movie\n',
	},
}))
assert(c_stale_auto_movie.display == 'everyday' and c_stale_auto_movie.profile == 'quality')

local c_gaming = P.choose(make_ctx({
	files = {
		['/run/kuwai-gpu'] = 'primary=nvidia\nprofile=docked\n',
		['/state/kuwai/power-situation'] = 'docked\n',
		['/state/kuwai/state'] = 'display=gaming\n',
	},
}))
assert(c_gaming.profile == 'gaming' and c_gaming.hdr == false)
assert(eq_list(c_gaming.profiles, { 'kuwai-nvidia', 'kuwai-gaming' }))

local c_disp_bat = P.choose(make_ctx({
	files = {
		['/run/kuwai-gpu'] = 'primary=nvidia\nprofile=docked\n',
		['/state/kuwai/power-situation'] = 'docked\n',
		['/state/kuwai/state'] = 'display=battery\n',
	},
}))
assert(c_disp_bat.profile == 'battery' and c_disp_bat.source == 'display-state')
assert(eq_list(c_disp_bat.profiles, { 'kuwai-battery' }))

local c_off = P.choose(make_ctx({
	env = { KUWAI_VIDEO_PROFILE = 'off' },
	files = {
		['/run/kuwai-gpu'] = 'primary=nvidia\nprofile=docked\n',
		['/state/kuwai/state'] = 'display=accurate\n',
	},
}))
assert(c_off.profile == 'off' and eq_list(c_off.profiles, {}))

local c_forced_acc = P.choose(make_ctx({
	files = {
		['/run/kuwai-gpu'] = 'primary=nvidia\nprofile=docked\n',
		['/state/kuwai/state'] = 'display_hdr=on\n',
	},
}), 'accurate')
assert(c_forced_acc.profile == 'accurate' and c_forced_acc.hdr == false)
assert(eq_list(c_forced_acc.profiles, { 'kuwai-nvidia', 'kuwai-accurate' }))

print('mpv profile fixtures pass')
