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
for _, f in ipairs({ 'voxtype-toggle.sh', 'voxtype-cancel.sh', 'shuush_do.py' }) do
	assert(io.open(dir .. '/scripts/' .. f, 'w')):close()
end
local marker = dir .. '/run/kuwai/vox-press'
local function read()
	local f = io.open(marker)
	if not f then
		return ''
	end
	local s = f:read('*a')
	f:close()
	return s
end

local live, execs = {}, {}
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
rawset(hl, 'exec_cmd', function(cmd) execs[#execs + 1] = { cmd = cmd, marked = read() } end)
rawset(hl, 'dispatch', function() end)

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

local function find(keys, release)
	for b in pairs(live) do
		if K.chord(b.keys) == K.chord(keys) and (not not b.opts.release) == release then
			return b
		end
	end
end

local function press(keys, release, kind, script)
	local b = assert(find(keys, release), keys .. ' is bound')
	b.d()
	local last = execs[#execs]
	assert((last.cmd:gsub("'", "")):find(script, 1, true), keys .. ' still runs ' .. script .. ': ' .. last.cmd)
	assert(last.cmd:find("/voxtype-", 1, true) and last.cmd:sub(1, 1) == "'", keys .. ' quotes the script path: ' .. last.cmd)
	assert(last.marked:match('^' .. kind .. ' %d+\n$'), keys .. ' marks "' .. kind .. '" before the helper starts: ' .. last.marked)
	return last.marked
end

local a = press('F9', false, 'hold', 'voxtype-toggle.sh hold')
local b = press('F9', true, 'release', 'voxtype-toggle.sh release')
assert(a ~= b, 'each press is a new line, so the island sees a change')
press('SUPER + CTRL + D', false, 'toggle', 'voxtype-toggle.sh')
press('SUPER + SHIFT + D', false, 'cancel', 'voxtype-cancel.sh now')
press('SUPER + CTRL + E', false, 'command', 'voxtype-toggle.sh command')
local do_key = assert(find('F10', false), 'F10 is bound')
local before = read()
do_key.d()
assert(read() == before, 'the Do key leaves the marker alone: a tap or a hold is not known on the press')

os.execute('rm -rf ' .. dir)
K.runtime = '/nonexistent-' .. tostring(os.time())
execs = {}
press = find('F9', false)
press.d()
assert(#execs == 1, 'no runtime folder: the helper still runs')
print('test_vox_press: ok')
