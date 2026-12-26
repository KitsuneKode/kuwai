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

local live, sent, set = {}, {}, {}
_G.hl = stub()
rawset(hl.dsp, 'global', function(name) return { global = name } end)
rawset(hl.dsp, 'exec_cmd', function(cmd) return { cmd = cmd } end)
rawset(hl, 'dispatch', function(d) sent[#sent + 1] = d.cmd end)
rawset(hl, 'config', function(c) set = c end)
rawset(hl, 'bind', function(keys, d, opts)
	local b = { keys = keys, d = d, opts = opts, remove = function(self) live[self] = nil end }
	live[b] = true
	return b
end)
rawset(hl, 'get_config', function() return nil end)
rawset(hl, 'get_monitors', function() return {} end)
rawset(hl, 'on', function() end)

local dir = os.tmpname()
os.remove(dir)
assert(os.execute('mkdir -p ' .. dir .. '/kuwai'))
local K = require('kuwai.core')
K.config_home, K.state_home, K.state_dir, K.state = dir, dir, dir .. '/kuwai', {}
K.load('kuwai.features')
assert(K.load('kuwai.binds'), 'binds.lua loads: ' .. table.concat(K.errors, '; '))

local key, n = nil, 0
for b in pairs(live) do
	if b.keys:gsub('%s', ''):upper() == 'SUPER+F5' then key, n = b, n + 1 end
end
assert(n == 1, 'Super+F5 is bound once, found ' .. n)
assert(key.opts and key.opts.locked, 'the screen reader can be started on the lock screen')
if type(key.d) == 'function' then key.d() end
local cmd = type(key.d) == 'table' and key.d.cmd or sent[#sent]
assert(cmd and cmd:find('kuwai%-reader toggle %-%-notify'), 'it switches the screen reader, ran ' .. tostring(cmd))

assert(_G.kuwai.magnify(2) == 2 and set.cursor.zoom_factor == 2, 'the magnifier takes a size')
assert(_G.kuwai.magnify(99) == 10 and _G.kuwai.magnify('x') == 1, 'and stays between 1 and 10')
assert(_G.kuwai.magnify(0) == 2, '0 switches it: on when it was off')
