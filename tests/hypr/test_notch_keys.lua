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
rawset(hl, 'dispatch', function(d) log[#log + 1] = d.global or 'other' end)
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
assert(#K.conflicts == 0, 'no kuwai shortcut replaces another: ' .. table.concat(K.conflicts, '; '))

local function bound(keys)
	local n, found = 0, nil
	for b in pairs(live) do
		if K.chord(b.keys) == K.chord(keys) and not (b.opts or {}).release then
			n, found = n + 1, b
		end
	end
	return n, found
end

local function press(b)
	log = {}
	if type(b.d) == 'function' then
		b.d()
	else
		hl.dispatch(b.d)
	end
	return table.concat(log, '; ')
end

local n, grab = bound('SUPER + CTRL + Return')
assert(n == 1, 'Super+Ctrl+Return is bound once, not ' .. n .. ' times')
assert(press(grab) == 'kuwai:island-card', 'Super+Ctrl+Return asks the shell for the smart grab')

local m, drop = bound('SUPER + SHIFT + BackSpace')
assert(m == 1, 'Super+Shift+BackSpace is bound once, not ' .. m .. ' times')
assert(press(drop) == 'kuwai:dismiss-latest', 'Super+Shift+BackSpace asks the shell to dismiss the newest')

assert(K.chord('SUPER + SHIFT + BackSpace') ~= K.chord('SUPER + BACKSPACE'), 'the dismiss key is not the power menu')
assert(K.chord('SUPER + SHIFT + BackSpace') ~= K.chord('SUPER + CTRL + SHIFT + BackSpace'), 'the dismiss key is not the window killer')
assert(bound('SUPER + BACKSPACE') == 1, 'the power menu keeps Super+BackSpace')
assert(bound('SUPER + CTRL + SHIFT + BackSpace') == 1, 'click-to-kill keeps Super+Ctrl+Shift+BackSpace')
assert(bound('SUPER + CTRL + ALT + BackSpace') == 1, 'restart keeps Super+Ctrl+Alt+BackSpace')

local a, attend = bound('SUPER + CTRL + N')
assert(a == 1 and press(attend) == 'kuwai:attend', 'Super+Ctrl+N goes to what needs you')
local j, notes = bound('SUPER + SHIFT + J')
assert(j == 1 and press(notes) == 'kuwai:notes', 'Super+Shift+J opens Notes')
assert(bound('SUPER + SHIFT + ALT + N') == 0, 'the old open-latest chord is free')

local function described(keys)
	for _, id in ipairs(K.palette_order) do
		local e = K.palette_index[id]
		if e.aid == K.chord(keys) then
			return e
		end
	end
end
local d = described('SUPER + SHIFT + BackSpace')
assert(d and d.group == 'Shell' and d.text:find('^Dismiss'), 'Super+Shift+BackSpace is listed in Shell as Dismiss')
local g = described('SUPER + CTRL + Return')
assert(g and g.group == 'Shell' and g.text:find('^Focus the island prompt'), 'Super+Ctrl+Return is listed in Shell as focus the island prompt')

local shortcuts = assert(io.open('shell/modules/Shortcuts.qml')):read('a')
for _, name in ipairs({ 'island-card', 'dismiss-latest', 'attend' }) do
	assert(shortcuts:find('name: "' .. name .. '"', 1, true), 'Shortcuts.qml answers kuwai:' .. name)
end

os.execute('rm -rf ' .. dir)
print('ok')
