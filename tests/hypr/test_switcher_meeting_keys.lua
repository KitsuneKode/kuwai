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

local live, log = {}, {}
_G.hl = stub()
rawset(hl.dsp, 'global', function(name) return { global = name } end)
rawset(hl, 'dispatch', function(d) log[#log + 1] = d.global and ('global ' .. d.global) or 'other' end)
rawset(hl, 'exec_cmd', function(cmd) log[#log + 1] = 'exec ' .. cmd end)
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
assert(K.feature('island_switcher'), 'the island switcher is on by default')
assert(K.load('kuwai.binds'), 'binds.lua loads: ' .. table.concat(K.errors, '; '))
assert(#K.conflicts == 0, 'no kuwai shortcut replaces another: ' .. table.concat(K.conflicts, '; '))

local function find(keys)
	local n, found = 0, nil
	for b in pairs(live) do
		if K.chord(b.keys) == K.chord(keys) and not (b.opts or {}).release then
			n, found = n + 1, b
		end
	end
	assert(n == 1, keys .. ' is bound once, not ' .. n .. ' times')
	return found
end

local function press(keys)
	local b = find(keys)
	log = {}
	K.alt_switch = false
	assert(type(b.d) == 'function', keys .. ' runs a function')
	b.d()
	return log, b
end

local switcher = {
	['ALT + Tab'] = 'switch-next',
	['ALT + SHIFT + Tab'] = 'switch-prev',
	['ALT + grave'] = 'switch-ws',
	['ALT + SHIFT + grave'] = 'switch-ws-prev',
	['SUPER + CTRL + Tab'] = 'switch-ws',
	['SUPER + CTRL + SHIFT + Tab'] = 'switch-ws-prev',
	['SUPER + ALT + grave'] = 'switch-app',
	['SUPER + ALT + SHIFT + grave'] = 'switch-app-prev',
}
for keys, name in pairs(switcher) do
	local got = press(keys)
	assert(#got == 1 and got[1] == 'global kuwai:' .. name, keys .. ' asks the switcher for ' .. name .. ': ' .. table.concat(got, '; '))
	assert(K.alt_switch == (keys:find('CTRL', 1, true) and 'ctrl' or 'alt'), keys .. ' arms the commit on its held modifier coming up')
end

local got = press('SUPER + ALT + M')
assert(#got == 1 and got[1] == 'global kuwai:meeting', 'Super+Alt+M toggles the meeting panel: ' .. table.concat(got, '; '))
assert(K.alt_switch == false, 'the meeting key never arms the switcher')

local function described(keys)
	for _, id in ipairs(K.palette_order) do
		local e = K.palette_index[id]
		if e.aid == K.chord(keys) then
			return e
		end
	end
end
local ws = described('ALT + grave')
assert(ws and ws.text:find("this workspace's windows", 1, true), 'Alt+` is listed as this workspace\'s windows')
assert(ws.group == 'Windows|Focus', 'Alt+` sits beside Alt+Tab in the list: ' .. tostring(ws.group))
local app = described('SUPER + ALT + grave')
assert(app and app.text:find("this app's windows", 1, true), 'Super+Alt+` is listed as this app\'s windows')
local meeting = described('SUPER + ALT + M')
assert(meeting and meeting.group == 'Shell' and meeting.text:find('^Meeting'), 'Super+Alt+M is listed with the other panels')

local shortcuts = assert(io.open('shell/modules/Shortcuts.qml')):read('a')
local names = { meeting = true }
for _, name in pairs(switcher) do
	names[name] = true
end
for name in pairs(names) do
	assert(shortcuts:find('name: "' .. name .. '"', 1, true), 'the shell answers kuwai:' .. name)
end

os.execute('rm -rf ' .. dir)
print('ok: Alt+` is this workspace, Super+Alt+` this app, Super+Alt+M the meeting panel; the shell answers each')
