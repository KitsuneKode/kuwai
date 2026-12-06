package.path = 'hypr/?.lua;hypr/?/init.lua;' .. package.path

local function load_modes(opts)
	for k in pairs(package.loaded) do
		if k:match('^kuwai') then package.loaded[k] = nil end
	end
	local cmds, reloads, night_syncs, handlers = {}, 0, 0, {}
	local K = {
		bin = '/k/bin',
		state = opts.state or {},
		has = function() return true end,
		notify = function() end,
		err = function(m) error(m) end,
		config = function() end,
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
		on = function(ev, fn) handlers[ev] = fn end,
		dispatch = function(a)
			if a == 'reload' then reloads = reloads + 1 end
		end,
	}
	_G.kuwai = {}
	local popen = io.popen
	io.popen = function() error('modes.lua must never block Hyprland with io.popen') end
	local M = dofile('hypr/kuwai/modes.lua')
	io.popen = popen
	return M, K, cmds, function() return reloads end, function() return night_syncs end, handlers
end

local M, K, cmds, reloads, night_syncs = load_modes({
	state = { mode = 'glass', display = 'movie' },
})
assert(M.current == 'glass')
kuwai.mode_toggle('gaming')
assert(K.state.mode == 'gaming')
assert(K.state.mode_before_gaming == 'glass')
assert(K.state.display_before_gaming == 'movie')
assert(cmds[1] == "'/k/bin/kuwai-gaming-services' enter")

kuwai.mode_toggle('gaming')
assert(K.state.mode == 'glass')
assert(K.state.display == 'movie')
assert(K.state.mode_before_gaming == nil)
assert(K.state.display_before_gaming == nil)
assert(cmds[2] == "'/k/bin/kuwai-gaming-services' leave")
assert(night_syncs() == 1)
assert(reloads() == 2)

local _, _, cmds2, _, _, handlers = load_modes({ state = { mode = 'gaming' } })
handlers['hyprland.start']()
assert(cmds2[1] == "'/k/bin/kuwai-gaming-services' enter")

print('gaming toggle fixtures pass')
