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
rawset(hl.dsp, 'focus', function(spec) return { focus = spec } end)
rawset(hl.dsp, 'layout', function(msg) return { layout = msg } end)
rawset(hl, 'dispatch', function(d)
	if d.global then
		log[#log + 1] = 'global ' .. d.global
	elseif d.layout then
		log[#log + 1] = 'layout ' .. d.layout
	elseif d.focus then
		log[#log + 1] = 'focus ' .. (d.focus.monitor or d.focus.workspace or '?')
	else
		log[#log + 1] = 'other'
	end
end)
rawset(hl, 'exec_cmd', function(cmd) log[#log + 1] = 'exec ' .. cmd end)
rawset(hl, 'bind', function(keys, d, opts)
	local b = { keys = keys, d = d, opts = opts, remove = function(self) live[self] = nil end }
	live[b] = true
	return b
end)
rawset(hl, 'get_config', function() return nil end)
local monitors = {}
rawset(hl, 'get_monitors', function() return monitors end)
rawset(hl, 'get_active_monitor', function() return { name = 'DP-3' } end)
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
assert(K.feature('island_switcher') and K.feature('overview'), 'the switcher and Mission Control are on by default')
assert(K.load('kuwai.binds'), 'binds.lua loads: ' .. table.concat(K.errors, '; '))
assert(#K.conflicts == 0, 'no kuwai shortcut replaces another: ' .. table.concat(K.conflicts, '; '))

local function count(keys)
	local n, found = 0, nil
	for b in pairs(live) do
		if K.chord(b.keys) == K.chord(keys) and not (b.opts or {}).release then
			n, found = n + 1, b
		end
	end
	return n, found
end
local function find(keys)
	local n, found = count(keys)
	assert(n == 1, keys .. ' is bound once, not ' .. n .. ' times')
	return found
end
local function press(keys)
	local b = find(keys)
	log = {}
	K.alt_switch = false
	if type(b.d) == 'function' then
		b.d()
	else
		hl.dispatch(b.d)
	end
	return log, b
end
local function only(got, want, why)
	assert(#got == 1 and got[1] == want, why .. ': ' .. table.concat(got, '; '))
end

local got = press('SUPER + CTRL + Tab')
only(got, 'global kuwai:switch-ws', "Super+Ctrl+Tab opens the switcher on this workspace's windows")
assert(K.alt_switch == 'ctrl', 'Super+Ctrl+Tab commits when Ctrl or Super comes up, not Alt')
got = press('SUPER + CTRL + SHIFT + Tab')
only(got, 'global kuwai:switch-ws-prev', 'Super+Ctrl+Shift+Tab steps back through them')
assert(K.alt_switch == 'ctrl', 'Super+Ctrl+Shift+Tab commits on Ctrl or Super too')
for _, keys in ipairs({ 'ALT + Tab', 'ALT + SHIFT + Tab', 'ALT + grave', 'ALT + SHIFT + grave', 'SUPER + ALT + grave', 'SUPER + ALT + SHIFT + grave' }) do
	press(keys)
	assert(K.alt_switch == 'alt', keys .. ' still commits when Alt comes up')
end

monitors = { { name = 'DP-3', x = 0, y = 0 }, { name = 'eDP-1', x = 2560, y = 0 } }
only(press('SUPER + ALT + comma'), 'focus eDP-1', 'comma focuses the previous screen')
only(press('SUPER + ALT + period'), 'focus eDP-1', 'period focuses the next screen')
got = press('SUPER + ALT + Tab')
only(got, 'focus eDP-1', 'Super+Alt+Tab focuses the next screen')
got = press('SUPER + ALT + SHIFT + Tab')
only(got, 'focus eDP-1', 'Super+Alt+Shift+Tab focuses the previous screen')
assert(K.alt_switch == false, 'the screen keys never arm the switcher')
monitors = {}

got = press('SUPER + Tab')
only(got, 'global kuwai:overview', 'Super+Tab is Mission Control')
got = press('SUPER + SHIFT + Tab')
only(got, 'global kuwai:overview-back', 'Super+Shift+Tab asks Mission Control to step back (or goes to the previous workspace when it is closed)')

for key, name in pairs({
	['SUPER + CTRL + up'] = 'overview',
	['SUPER + SHIFT + C'] = 'caffeine',
	['SUPER + CTRL + SHIFT + C'] = 'caffeine-stay',
	['SUPER + ALT + I'] = 'island-peek',
	['SUPER + ALT + H'] = 'island-unhide',
	['SUPER + SHIFT + V'] = 'clipboard-pins',
}) do
	only(press(key), 'global kuwai:' .. name, key)
end
assert(count('SUPER + ALT + V') == 0 and count('SUPER + CTRL + C') == 0)

local moved = {
	['SUPER + ALT + A'] = 'fit all',
	['SUPER + ALT + mouse:274'] = 'fit all',
	['SUPER + ALT + E'] = 'fit visible',
	['SUPER + ALT + SHIFT + E'] = 'fit expand',
	['SUPER + ALT + SHIFT + G'] = 'inhibit_scroll',
}
for keys, msg in pairs(moved) do
	only((press(keys)), 'layout ' .. msg, keys .. ' runs the layout message ' .. msg)
end
local island = {
	['SUPER + ALT + SHIFT + I'] = 'kuwai:island-tuck',
	['SUPER + CTRL + ALT + I'] = 'kuwai:island-style',
}
for keys, name in pairs(island) do
	local got, b = press(keys)
	only(got, 'global ' .. name, keys .. ' sends ' .. name)
	assert((b.opts or {}).locked == true, keys .. ' still works on the lock screen')
end

for _, keys in ipairs({ 'CTRL + ALT + E', 'CTRL + ALT + SHIFT + E', 'CTRL + ALT + G', 'CTRL + ALT + W', 'CTRL + ALT + SHIFT + W', 'CTRL + ALT + Tab', 'CTRL + ALT + SHIFT + Tab' }) do
	assert(count(keys) == 0, keys .. ' is left to the app in front (kittymux)')
end

local overview = assert(io.open('shell/modules/overview/Overview.qml')):read('a')
assert(overview:find('name: "overview-back"', 1, true), 'the shell answers kuwai:overview-back')
assert(overview:find('root.next(-1)', 1, true), 'in Mission Control it steps back')
assert(overview:find('Hyprland.dispatch("kuwai.ws_back()")', 1, true), 'closed, it goes back the way W.back does, every screen at once in desktops mode')

package.loaded['kuwai.automation'] = nil
local handlers = {}
local delayed
local core = {
	bin = '/fixture/bin', state = {}, set_state = function() end, read_line = function() return nil end,
	notify = function() end, config = function() end, shell_alive = function() return true end,
	feature = function(name) return name == 'island_switcher' or name == 'hold_super' end,
}
_G.kuwai = {}
local saved_hl = _G.hl
_G.hl = {
	dsp = { global = function(name) return { global = name } end, no_op = function() return {} end },
	dispatch = function(d) log[#log + 1] = 'global ' .. tostring(d.global) end,
	exec_cmd = function() end,
	on = function(event, fn)
		handlers[event] = handlers[event] or {}
		table.insert(handlers[event], fn)
	end,
	timer = function(fn) delayed = fn end,
	get_cursor_pos = function() return { x = 20, y = 100 } end,
	window_rule = function() return { set_enabled = function() end } end,
	layer_rule = function() return { set_enabled = function() end } end,
}
package.loaded['kuwai.core'] = core
dofile('hypr/kuwai/automation.lua')
local function key(code, state)
	for _, fn in ipairs(handlers['input.keyboard.key'] or {}) do
		fn(code, nil, state)
	end
end
local ALT, SHIFT, CTRL, SUPER = 64, 50, 37, 133

log = {}
core.alt_switch = 'ctrl'
key(ALT, 0)
key(SHIFT, 0)
assert(#log == 0 and core.alt_switch == 'ctrl', 'armed from Super+Ctrl+Tab, Alt or Shift coming up does not switch')
key(CTRL, 0)
only(log, 'global kuwai:switch-commit', 'Ctrl coming up switches')
assert(core.alt_switch == false, 'and disarms')

log = {}
core.alt_switch = 'ctrl'
key(SUPER, 0)
only(log, 'global kuwai:switch-commit', 'Super coming up switches too')

log = {}
core.alt_switch = 'alt'
key(CTRL, 0)
assert(#log == 0, 'armed from Alt+Tab, Ctrl coming up does not switch')
key(ALT, 1)
assert(#log == 0, 'a key going down never switches')
key(ALT, 0)
only(log, 'global kuwai:switch-commit', 'Alt coming up switches')

log = {}
key(ALT, 0)
assert(#log == 0, 'nothing armed, nothing switches')

key(SUPER, 1)
local first = delayed
key(SUPER, 0)
only(log, 'global kuwai:keys-close', 'a tap of Super closes the shortcuts')
log = {}
key(SUPER, 1)
first()
assert(#log == 0, 'a previous hold cannot open a peek on a new press')
delayed()
key(SUPER, 0)
only(log, 'global kuwai:keys-open', 'a hold alone opens the shortcuts and they stay after release')
log = {}
key(SUPER, 1)
key(SUPER, 0)
only(log, 'global kuwai:keys-close', 'the next tap of Super closes them')
log = {}
key(SUPER, 1)
delayed()
key(CTRL, 1)
key(CTRL, 0)
key(SUPER, 0)
assert(table.concat(log, ',') == 'global kuwai:keys-open,global kuwai:keys-close', 'a shortcut pressed during the hold closes them as Super comes up')
log = {}
key(SUPER, 1)
local chord = delayed
key(CTRL, 1)
chord()
key(CTRL, 0)
key(SUPER, 0)
assert(#log == 0, 'a chord never opens or closes the shortcuts')
log = {}
key(SUPER, 0)
assert(#log == 0, 'Super coming up without its press does nothing')

_G.hl = saved_hl
package.loaded['kuwai.core'] = K
os.execute('rm -rf ' .. dir)
print('ok: Super+Ctrl+Tab is this workspace, Super+Alt+Tab the next screen, Super+Shift+Tab steps Mission Control back, column and island keys off Ctrl+Alt')

local A = require('kuwai.actions')
local focused
rawset(hl, 'get_active_window', function() return focused end)
local resize
rawset(hl.dsp.window, 'resize', function(params) resize = params; return {} end)
for _, screen in ipairs({
	{ x = 0, y = 0, width = 2560, height = 1440, scale = 1 },
	{ x = 2560, y = -400, width = 2560, height = 1440, scale = 4/3 },
	{ x = -1080, y = 0, width = 1920, height = 1080, scale = 1, transform = 1 },
}) do
	local area = A.usable(screen)
	local size = {x = 640, y = 400}
	local x1, y1 = A.float_slot(area, size, 1, 2)
	local x2, y2 = A.float_slot(area, size, 2, 2)
	assert(x1 >= area.x and y1 >= area.y and x2 + size.x <= area.x + area.w and y2 + size.y <= area.y + area.h)
	assert(x2 - x1 >= size.x or y2 - y1 >= size.y, 'new floaters have distinct positions on wide and portrait outputs')
	focused = { monitor = screen, workspace = { tiled_layout = 'dwindle' }, size = {area.w/2,area.h/2}, at = {area.x,area.y} }
	press('SUPER + ALT + left')
	local step = math.floor(0.025 * area.w + 0.5)
	assert(resize.x == -step and resize.y == 0)
	focused.at = {area.x + area.w/2,area.y + area.h/2}
	press('SUPER + ALT + left')
	assert(resize.x == step, 'right edge stays fixed when narrowing the right tile')
	press('SUPER + ALT + up')
	assert(resize.y > 0 and resize.x == 0)
	focused.floating = true
	press('SUPER + ALT + mouse_down')
	assert(resize.x == -step)
	focused.floating = false
	focused.workspace.tiled_layout = 'scrolling'
	local messages = press('SUPER + ALT + right')
	assert(messages[1] == 'layout colresize +0.025000' and messages[2] == 'layout fit_into_view')
	focused.fullscreen = 2
	assert(#press('SUPER + ALT + right') == 0)
end
assert(A.usable({x=0,y=0,width=2560,height=1440,scale=1.3333334}).w == 1920)

_G.kuwai = {}
rawset(hl, 'define_submap', function(_, fn) fn() end)
assert(K.load('kuwai.extras'), table.concat(K.errors, '; '))
local function in_resize(keys)
	local spec = assert(K.bind_spec['resize|' .. K.chord(keys)], 'missing resize key ' .. keys)
	log = {}
	if type(spec.d) == 'function' then spec.d() else hl.dispatch(spec.d) end
	return log
end
focused.fullscreen = 0
for key, msg in pairs({ A = 'fit all', F = 'fit active', V = 'fit visible' }) do
	only(in_resize(key), 'layout ' .. msg, key)
end
assert(in_resize('mouse_down')[1] == 'layout colresize -0.025000')
assert(in_resize('Shift + Right')[1] == 'layout colresize +0.125000')
