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

local live = {}
_G.hl = stub()
rawset(hl.dsp, 'exec_cmd', function(cmd) return { cmd = cmd } end)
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
K.config_home = dir
K.state_home = dir
K.state_dir = dir .. '/kuwai'
K.state = {}
K.load('kuwai.features')
assert(K.load('kuwai.binds'), 'binds.lua loads: ' .. table.concat(K.errors, '; '))

local wanted = K.q(K.bin .. '/kuwai') .. ' lock'
local found = false
for b in pairs(live) do
	if K.chord(b.keys) == K.chord('SUPER + L') then
		local seen = {}
		for i = 1, 20 do
			local name, v = debug.getupvalue(b.d, i)
			if not name then break end
			seen[#seen + 1] = v
		end
		for _, v in ipairs(seen) do
			if type(v) == 'table' and v.cmd then
				assert(v.cmd == wanted, 'Super+L runs this kuwai by its full path, not whatever kuwai is on PATH: ' .. tostring(v.cmd))
				found = true
			end
		end
	end
end
assert(found, 'Super+L runs a command')
os.execute('rm -rf ' .. dir)
print('ok: Super+L locks with this kuwai')
