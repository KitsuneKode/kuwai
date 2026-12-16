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
	local out = {}
	for b in pairs(live) do
		if K.chord(b.keys) == K.chord(keys) and not (b.opts or {}).release then
			out[#out + 1] = b
		end
	end
	return out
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

local panel = bound('CTRL + SHIFT + Escape')
assert(#panel == 1, 'Ctrl+Shift+Escape is bound exactly once, got ' .. #panel)
assert(press(panel[1]) == 'kuwai:system', 'Ctrl+Shift+Escape opens the System panel')
local app = bound('SUPER + SHIFT + Escape')
assert(#app == 1 and type(app[1].d) == 'function', 'Super+Shift+Escape launches the monitor app')
for _, keys in ipairs({ 'SUPER + SHIFT + period', 'SUPER + SHIFT + comma', 'SUPER + CTRL + period', 'SUPER + CTRL + comma' }) do
	local b = bound(keys)
	assert(#b == 1 and type(b[1].d) == 'function', keys .. ' moves to the next or previous screen, bound once')
end
assert(#bound('SUPER + SHIFT + M') == 1, 'Super+Shift+M stays Shazam')
os.execute('rm -rf ' .. dir)

local function apps_with(present)
	package.loaded['kuwai.core'] = {
		home = '/fixture',
		has = function(cmd)
			return present[cmd] == true
		end,
	}
	return dofile('hypr/kuwai/apps.lua')
end

assert(apps_with({ missioncenter = true, kitty = true, btop = true }).monitor == 'missioncenter', 'Mission Center first')
local flat = '/fixture/.local/share/flatpak/exports/bin/io.missioncenter.MissionCenter'
assert(apps_with({ [flat] = true, kitty = true, btop = true }).monitor == flat, 'the Mission Center Flatpak before btop')
assert(apps_with({ kitty = true, btop = true }).monitor == 'kitty --class kuwai-monitor -e btop', 'btop in kitty next')
assert(apps_with({ kitty = true, ['gnome-system-monitor'] = true }).monitor == 'gnome-system-monitor', 'no btop: a desktop monitor')
assert(apps_with({}).monitor == nil, 'nothing installed: no monitor app')
print('ok: Ctrl+Shift+Escape opens System, Super+Shift+Escape the monitor app')
