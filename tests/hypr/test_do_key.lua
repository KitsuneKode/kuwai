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

local live, execs, dispatched = {}, {}, {}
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
local handlers = {}
rawset(hl, 'on', function(ev, fn) handlers[ev] = handlers[ev] or {}; table.insert(handlers[ev], fn) end)
rawset(hl, 'timer', function() end)
rawset(hl, 'exec_cmd', function(cmd) execs[#execs + 1] = cmd end)
rawset(hl, 'dispatch', function(d) dispatched[#dispatched + 1] = d end)

local dir = os.tmpname()
os.remove(dir)
assert(os.execute('mkdir -p ' .. dir .. '/kuwai ' .. dir .. '/scripts ' .. dir .. '/state'))
for _, f in ipairs({ 'voxtype-toggle.sh', 'voxtype-cancel.sh', 'shuush_do.py' }) do
	assert(io.open(dir .. '/scripts/' .. f, 'w')):close()
end

local K = require('kuwai.core')
K.config_home = dir
K.state_home = dir
K.state_dir = dir .. '/kuwai'
K.state = {}
K.state_dir = dir .. '/state'
K.counts_path = dir .. '/state/bind-counts.tsv'
K.voxtype_scripts = dir .. '/scripts/'
K.has = function() return true end
K.load('kuwai.features')
assert(K.load('kuwai.binds'), 'binds.lua loads: ' .. table.concat(K.errors, '; '))
assert(K.load('kuwai.voxtype'), 'voxtype.lua loads: ' .. table.concat(K.errors, '; '))
assert(#K.conflicts == 0, 'nothing replaces another: ' .. table.concat(K.conflicts, '; '))

local function find(keys, release)
	local found = {}
	for b in pairs(live) do
		if K.chord(b.keys) == K.chord(keys) and (not not b.opts.release) == release then
			found[#found + 1] = b
		end
	end
	return found
end

local press, rel = find('F10', false), find('F10', true)
assert(#press == 1 and #rel == 1, 'F10 is one hold bind: a press and a release')
assert(press[1].opts.description == '[Dictation] Tap to send · hold to say a command', 'F10 is the Do key, listed with dictation')
assert(#find('XF86AudioMute', false) == 1, 'the hardware mute key still mutes')
local e = K.palette_index[K.bind_id('F10')]
assert(e and e.group == 'Dictation', 'Settings and the sheet list the Do key under Dictation')

press[1].d()
assert(execs[#execs]:find("shuush_do.py' press", 1, true), 'F10 down tells the Do key it is down')
rel[1].d()
assert(execs[#execs]:find("shuush_do.py' release", 1, true), 'F10 up decides tap or hold')

press[1].d()
local ws = find('SUPER + F', false)
assert(#ws == 1, 'Super+F is bound')
ws[1].d()
assert(#dispatched == 1, 'a dispatcher bind still dispatches through the counter')
K.counts_flush()
local f = assert(io.open(K.counts_path))
local text = f:read('*a')
f:close()
local today = os.date('%Y-%m-%d')
assert(text:find(today .. '\tF10\t2\tDictation\tTap to send · hold to say a command\n', 1, true), 'two presses of F10 counted: ' .. text)
assert(text:find(today .. '\tSUPER+F\t1\tWindows\tFullscreen', 1, true), 'one press of Fullscreen counted')
assert(not text:find('release'), 'releases are not counted')

local f2 = assert(io.open(K.counts_path, 'w'))
f2:write('2000-01-01\tSUPER+2\t9\tWorkspaces\tWorkspace 2\n' .. text)
f2:close()
press[1].d()
K.counts_flush()
f = assert(io.open(K.counts_path))
local grown = f:read('*a')
f:close()
assert(grown:sub(1, #text + 10):find('2000-01-01', 1, true) and grown:find('\tF10\t1\t', 1, true), 'a flush only adds lines: ' .. grown)
K.counts_compact()
f = assert(io.open(K.counts_path))
text = f:read('*a')
f:close()
assert(text:find(today .. '\tF10\t3\t', 1, true), 'counts add up across flushes')
assert(not text:find('2000-01-01', 1, true), 'days past the keep window are dropped')

local n = 0
for _ in text:gmatch('[^\n]+') do
	n = n + 1
end
assert(n == 2, 'one line per bind per day, nothing else: ' .. text)

local before = #execs
for _, fn in ipairs(handlers['config.unload'] or {}) do fn() end
assert(#execs == before + 1 and execs[#execs]:find("shuush_do.py' release", 1, true), 'a reload with F10 held lets go of it')
for _, fn in ipairs(handlers['config.unload'] or {}) do fn() end
rel[1].d()
assert(#execs == before + 1, 'and only once: no second release, the late key-up does nothing')
press[1].d()
rel[1].d()
assert(#execs == before + 3, 'the next hold is its own again')

os.execute('rm -rf ' .. dir)
print('test_do_key: ok')
