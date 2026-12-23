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

local live, log, handlers = {}, {}, {}
_G.hl = stub()
rawset(hl.dsp, 'global', function(name) return { global = name } end)
rawset(hl.dsp, 'focus', function(spec) return { focus = spec } end)
rawset(hl, 'dispatch', function(d)
	log[#log + 1] = d.global or d.focus and 'focus ' .. (d.focus.direction or 'last') or 'other'
end)
rawset(hl, 'bind', function(keys, d, opts)
	local b = { keys = keys, d = d, opts = opts, remove = function(self) live[self] = nil end }
	live[b] = true
	return b
end)
rawset(hl, 'get_config', function() return nil end)
rawset(hl, 'get_monitors', function() return {} end)
rawset(hl, 'get_cursor_pos', function() return { x = 20, y = 100 } end)
rawset(hl, 'on', function(event, fn)
	handlers[event] = handlers[event] or {}
	table.insert(handlers[event], fn)
end)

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
assert(#K.conflicts == 0, 'the live keys replace no other shortcut: ' .. table.concat(K.conflicts, '; '))

local function bound(keys)
	local n, found = 0, nil
	for b in pairs(live) do
		if K.chord(b.keys) == K.chord(keys) and not (b.opts or {}).release then
			n, found = n + 1, b
		end
	end
	return n, found
end
local function press(keys)
	local n, b = bound(keys)
	assert(n == 1, keys .. ' is bound once, not ' .. n)
	log = {}
	if type(b.d) == 'function' then b.d() else hl.dispatch(b.d) end
	return table.concat(log, ', ')
end
local function key(code, state)
	log = {}
	for _, fn in ipairs(handlers['input.keyboard.key'] or {}) do
		fn(code, nil, state)
	end
	return table.concat(log, ', ')
end
local function has(s, what) return s:find(what, 1, true) ~= nil end

assert(press('SUPER + H') == 'kuwai:live-next, kuwai:live-release', 'with no way to see the key come up, one press opens it and it stays')
assert(not K.live_held, 'and nothing is captured')

K.load('kuwai.automation')
assert(#(handlers['input.keyboard.key'] or {}) > 0, 'the keys are watched')
local H, SUPER, CTRL, RIGHT_SUPER = 43, 133, 37, 134

key(SUPER, 1)
key(H, 1)
assert(press('SUPER + H') == 'kuwai:live-next', 'the key opens the layer, or goes on')
assert(press('SUPER + SHIFT + H') == 'kuwai:live-prev', 'with Shift it goes back')
assert(press('SUPER + left') == 'kuwai:live-left', 'held, the arrows move in the layer')
assert(press('SUPER + right') == 'kuwai:live-right', 'both ways')
assert(press('SUPER + Escape') == 'kuwai:live-cancel', 'and Esc closes it')
assert(not has(key(H, 0), 'live-release'), 'the letter coming up is not letting go')
assert(has(key(SUPER, 0), 'kuwai:live-release'), 'Super coming up is')
assert(not has(key(SUPER, 0), 'kuwai:live-release'), 'once')

assert(press('SUPER + left') == 'focus left', 'let go, the arrows are the windows\' again')
assert(press('SUPER + right') == 'focus right', 'both ways')
assert(press('SUPER + Escape') == 'focus last', 'and so is Super+Escape')

key(CTRL, 1)
press('SUPER + H')
assert(has(key(CTRL, 0), 'kuwai:live-release'), 'moved to another modifier, that one lets go')
key(RIGHT_SUPER, 1)
press('SUPER + H')
assert(has(key(RIGHT_SUPER, 0), 'kuwai:live-release'), 'the right Super works as well')
assert(next(K.mods_down) == nil, 'nothing is left held')
os.execute('rm -r ' .. dir)
print('live keys: ok')
