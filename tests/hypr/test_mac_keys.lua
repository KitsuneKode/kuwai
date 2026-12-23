package.path = 'hypr/?.lua;hypr/?/init.lua;' .. package.path

local function stub()
	return setmetatable({}, {
		__index = function(t, k)
			local v = stub()
			rawset(t, k, v)
			return v
		end,
		__call = function()
			return stub()
		end,
	})
end

local live, dispatches, active_win = {}, {}, nil
_G.hl = stub()
rawset(hl, 'bind', function(keys, d, opts)
	local b = { keys = keys, d = d, opts = opts or {} }
	b.remove = function(self) live[self] = nil end
	live[b] = true
	return b
end)
rawset(hl, 'get_config', function() return nil end)
rawset(hl, 'get_monitors', function() return {} end)
rawset(hl, 'get_active_window', function() return active_win end)
rawset(hl, 'on', function() end)
rawset(hl, 'dsp', setmetatable({
	send_shortcut = function(spec) return { kind = 'send_shortcut', spec = spec } end,
	global = function(name) return { kind = 'global', name = name } end,
	event = function(name) return { kind = 'event', name = name } end,
	no_op = function() return { kind = 'noop' } end,
}, { __index = function() return stub() end }))
rawset(hl, 'dispatch', function(d) dispatches[#dispatches + 1] = d end)

local dir = os.tmpname()
os.remove(dir)
assert(os.execute('mkdir -p ' .. dir .. '/kuwai'))

local K = require('kuwai.core')
K.config_home = dir
K.state_home = dir
K.state_dir = dir .. '/kuwai'
K.state = {}
K.load('kuwai.features')
assert(K.load('kuwai.binds'))
local M = require('kuwai.keys')

local function find_live(keys)
	local want = K.chord(keys)
	local hits = {}
	for b in pairs(live) do
		if K.chord(b.keys) == want and not (b.opts or {}).release then
			hits[#hits + 1] = b
		end
	end
	return hits
end

assert(not M.mac_enabled(), 'mac keys off by default')
assert(#find_live('SUPER + A') == 1 and #find_live('SUPER + space') == 0)

kuwai.mac_keys(true)
assert(M.mac_enabled(), 'mac keys turned on with one switch')
assert(#find_live('SUPER + space') == 1, 'Launcher moved to Super+Space')
assert(#find_live('SUPER + ALT + V') == 1, 'Clipboard moved to Super+Alt+V')
assert(#find_live('SUPER + L') == 1, 'Lock stayed on Super+L')
assert(#find_live('SUPER + CTRL + Q') == 1, 'Mac lock alias added on Super+Ctrl+Q')

local c_binds = find_live('SUPER + C')
assert(#c_binds == 1, 'exactly one Super+C bind active in Mac mode')
active_win = { address = '0x1', class = 'zen' }
c_binds[1].d()
assert(dispatches[#dispatches].kind == 'send_shortcut' and dispatches[#dispatches].spec.mods == 'CTRL' and dispatches[#dispatches].spec.key == 'c', 'Super+C sends Ctrl+C to browser')

active_win = { address = '0x2', class = 'kitty' }
c_binds[1].d()
assert(dispatches[#dispatches].kind == 'send_shortcut' and dispatches[#dispatches].spec.mods == 'CTRL SHIFT' and dispatches[#dispatches].spec.key == 'c', 'Super+C sends Ctrl+Shift+C to kitty')

local v_binds = find_live('SUPER + V')
assert(#v_binds == 1)
v_binds[1].d()
assert(dispatches[#dispatches].spec.mods == 'CTRL SHIFT' and dispatches[#dispatches].spec.key == 'v', 'Super+V sends Ctrl+Shift+V to kitty')

local z_binds = find_live('SUPER + Z')
assert(#z_binds == 1)
local before_z = #dispatches
z_binds[1].d()
assert(#dispatches == before_z, 'Super+Z does not send SIGTSTP Ctrl+Z to terminal')
active_win = { address = '0x3', class = 'dev.zed.Zed' }
z_binds[1].d()
assert(#dispatches == before_z + 1 and dispatches[#dispatches].spec.mods == 'CTRL' and dispatches[#dispatches].spec.key == 'z', 'Super+Z sends Ctrl+Z to editor')

local tab_binds = find_live('SUPER + Tab')
assert(#tab_binds == 1)
tab_binds[1].d()
assert(K.alt_switch == 'super' and dispatches[#dispatches].name == 'kuwai:switch-next', 'Super+Tab switches apps and arms super release commit')

assert(not K.exists(dir .. '/kuwai/keys.tsv'), 'mac key set never mutates user keys.tsv')

kuwai.mac_keys(false)
assert(not M.mac_enabled(), 'mac keys turned off cleanly')
assert(#M.mac_handles == 0, 'all Mac extra handles removed')
assert(#find_live('SUPER + space') == 0, 'Super+Space freed on undo')
assert(#find_live('SUPER + ALT + V') == 0, 'Super+Alt+V freed on undo')
assert(#find_live('SUPER + A') == 1 and #find_live('SUPER + C') == 1 and #find_live('SUPER + V') == 1 and #find_live('SUPER + Tab') == 1, 'all default kuwai binds restored cleanly')

os.execute('rm -rf ' .. dir)
print('mac keys pass')
