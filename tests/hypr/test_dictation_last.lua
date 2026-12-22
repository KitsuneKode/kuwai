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

local dir = os.tmpname()
os.remove(dir)
assert(os.execute('mkdir -p ' .. dir .. '/kuwai ' .. dir .. '/scripts ' .. dir .. '/state ' .. dir .. '/run/kuwai'))
for _, f in ipairs({ 'voxtype-toggle.sh', 'voxtype-cancel.sh', 'shuush_do.py', 'shuush_wrong.py' }) do
	assert(io.open(dir .. '/scripts/' .. f, 'w')):close()
end

local live = {}
_G.hl = stub()
rawset(hl, 'bind', function(keys, d, opts)
	local b = { keys = keys, d = d, opts = opts or {} }
	b.remove = function(self)
		live[self] = nil
	end
	live[b] = true
	return b
end)
rawset(hl, 'get_config', function() return nil end)
rawset(hl, 'get_monitors', function() return {} end)
rawset(hl, 'on', function() end)
rawset(hl, 'timer', function() end)
rawset(hl, 'exec_cmd', function() end)
rawset(hl, 'dispatch', function() end)
rawset(hl.dsp, 'exec_cmd', function(cmd) return { exec = cmd } end)

local K = require('kuwai.core')
K.config_home = dir
K.state_home = dir
K.state_dir = dir .. '/kuwai'
K.runtime = dir .. '/run'
K.state = {}
K.state_dir = dir .. '/state'
K.counts_path = dir .. '/state/bind-counts.tsv'
K.voxtype_scripts = dir .. '/scripts/'
K.has = function() return true end
assert(K.load('kuwai.voxtype'), 'voxtype.lua loads: ' .. table.concat(K.errors, '; '))

local function entry(keys)
	for _, id in ipairs(K.palette_order) do
		local e = K.palette_index[id]
		if e and K.chord(e.keys) == K.chord(keys) then
			return e
		end
	end
end

for keys, want in pairs({ ['SUPER + CTRL + Z'] = 'undo-last', ['SUPER + CTRL + V'] = 'paste-last' }) do
	local e = assert(entry(keys), keys .. ' is a kuwai shortcut (Settings → Shortcuts lists it and can rebind it)')
	assert(e.group == 'Dictation', keys .. ' sits with the other dictation keys: ' .. tostring(e.group))
	local cmd = type(e.action) == 'table' and e.action.exec or ''
	assert(cmd:find('/kuwai-clip', 1, true) and cmd:find(want, 1, true), keys .. ' runs kuwai-clip ' .. want .. ': ' .. tostring(cmd))
end
local wrong = assert(entry('SUPER + CTRL + X'), 'the last take can be marked wrong with a key')
assert(wrong.group == 'Dictation' and wrong.action.exec:find('shuush_wrong.py', 1, true), 'the mark is shuush\'s own')
assert(#K.conflicts == 0, 'no kuwai key was taken: ' .. table.concat(K.conflicts, '; '))

os.execute('rm -rf ' .. dir)
print('ok')
