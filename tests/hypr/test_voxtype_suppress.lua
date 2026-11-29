package.path = 'hypr/?.lua;hypr/?/init.lua;' .. package.path

local on, timers, dispatched, execs = {}, {}, {}, {}
local cur, suppress_keys, all = nil, {}, {}
_G.hl = {
	exec_cmd = function(cmd) execs[#execs + 1] = cmd end,
	dispatch = function(d) dispatched[#dispatched + 1] = d end,
	on = function(name, fn) on[name] = on[name] or {}; table.insert(on[name], fn) end,
	timer = function(fn, opts) timers[#timers + 1] = { fn = fn, opts = opts } end,
	dsp = { no_op = function() return 'noop' end, submap = function(n) return 'submap:' .. n end, global = function(n) return n end },
}
package.loaded['kuwai.core'] = {
	home = '/home/a b', runtime = '/run', voxtype_scripts = '/home/a b/s/', bin = '/kuwai/bin',
	has = function() return true end,
	q = function(s) return "'" .. s:gsub("'", "'\\''") .. "'" end,
	exists = function() return true end,
	read_line = function() return nil end,
	bind = function(keys, _, act)
		all[#all + 1] = { keys = keys, act = act }
		if cur then suppress_keys[#suppress_keys + 1] = keys end
	end,
	bind_hold = function(keys, _, press, release) all[#all + 1] = { keys = keys, act = press }; all[#all + 1] = { keys = keys, act = release } end,
	group = function() end,
	submap = function(name, fn) cur = name; fn(); cur = nil end,
}
dofile('hypr/kuwai/voxtype.lua')

for _, k in ipairs(suppress_keys) do
	assert(not k:find('Escape'), 'Escape stays unbound while text is typed (Hyprland #3165 drops the first character): ' .. k)
end
for _, b in ipairs(all) do
	if type(b.act) == 'string' then
		assert(not b.act:gsub("'[^']*'", ''):find('/home/a b', 1, true), 'a script path with a space is quoted: ' .. b.act)
	end
end

local fire = function(name) for _, fn in ipairs(on['keybinds.submap'] or {}) do fn(name) end end
fire('voxtype_suppress')
assert(#timers == 1 and timers[1].opts.timeout == 30000 and timers[1].opts.type == 'oneshot', 'entering the submap starts one safety timer')
timers[1].fn()
assert(dispatched[#dispatched] == 'submap:reset', 'a submap voxtype never left is reset by the timer')

dispatched = {}
fire('voxtype_suppress')
fire('reset')
timers[#timers].fn()
assert(#dispatched == 0, 'a submap already left is not reset again by an old timer')

dispatched = {}
fire('resize')
assert(#timers == 2, 'another submap starts no timer')
print('test_voxtype_suppress: ok')
