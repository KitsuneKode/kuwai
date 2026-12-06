package.path = 'hypr/?.lua;hypr/?/init.lua;' .. package.path

local function load_modes(opts)
	for k in pairs(package.loaded) do
		if k:match('^kuwai') then package.loaded[k] = nil end
	end
	local cmds, reloads, night_syncs = {}, 0, 0
	local K = {
		state = opts.state or {},
		has = function() return true end,
		notify = function() end,
		err = function(m) error(m) end,
		config = function() end,
		read_cmd = function(cmd)
			if cmd:find('voxtype', 1, true) then
				return opts.voxtype_active and 'active\n' or 'inactive\n'
			end
			if cmd:find('powerprofilesctl get', 1, true) then
				return (opts.power or 'balanced') .. '\n'
			end
			return ''
		end,
		night_sync = function()
			night_syncs = night_syncs + 1
		end,
	}
	function K.set_state(k, v)
		K.state[k] = v ~= nil and tostring(v) or nil
	end
	package.loaded['kuwai.core'] = K
	_G.hl = {
		dsp = { reload_config = function() return 'reload' end },
		window_rule = function() end,
		exec_cmd = function(c) cmds[#cmds + 1] = c end,
		dispatch = function(a)
			if a == 'reload' then reloads = reloads + 1 end
		end,
	}
	_G.kuwai = {}
	local M = dofile('hypr/kuwai/modes.lua')
	return M, K, cmds, function() return reloads end, function() return night_syncs end
end

local M, K, cmds, reloads, night_syncs = load_modes({
	state = { mode = 'glass', display = 'movie' },
	voxtype_active = true,
	power = 'balanced',
})
assert(M.current == 'glass')
kuwai.mode_toggle('gaming')
assert(K.state.mode == 'gaming')
assert(K.state.mode_before_gaming == 'glass')
assert(K.state.display_before_gaming == 'movie')
assert(K.state.voxtype_paused_by_gaming == '1')
assert(K.state.power_before_gaming == 'balanced')
assert(cmds[1] == 'systemctl --user stop voxtype.service')
assert(cmds[2] == 'powerprofilesctl set performance')

kuwai.mode_toggle('gaming')
assert(K.state.mode == 'glass')
assert(K.state.display == 'movie')
assert(K.state.mode_before_gaming == nil)
assert(K.state.display_before_gaming == nil)
assert(K.state.voxtype_paused_by_gaming == nil)
assert(K.state.power_before_gaming == nil)
assert(cmds[3] == 'systemctl --user start voxtype.service')
assert(cmds[4] == 'powerprofilesctl set balanced')
assert(night_syncs() == 1)
assert(reloads() == 2)

M, K, cmds = load_modes({
	state = { mode = 'focus' },
	voxtype_active = false,
	power = 'performance',
})
kuwai.mode_toggle('gaming')
assert(#cmds == 0)
assert(K.state.voxtype_paused_by_gaming == nil)
assert(K.state.power_before_gaming == nil)
kuwai.mode_toggle('gaming')
assert(K.state.mode == 'focus')
assert(#cmds == 0)

print('gaming toggle fixtures pass')
