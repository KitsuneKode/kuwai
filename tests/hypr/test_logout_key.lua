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

local live, sent = {}, {}
_G.hl = stub()
rawset(hl.dsp, 'global', function(name) return { global = name } end)
rawset(hl.dsp, 'exit', function() return { exit = true } end)
rawset(hl, 'dispatch', function(d) sent[#sent + 1] = d.global or (d.exit and 'exit') or '?' end)
rawset(hl, 'exec_cmd', function(cmd) sent[#sent + 1] = cmd end)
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
K.config_home, K.state_home, K.state_dir, K.state = dir, dir, dir .. '/kuwai', {}
K.load('kuwai.features')
assert(K.load('kuwai.binds'), 'binds.lua loads: ' .. table.concat(K.errors, '; '))

local key, n = nil, 0
for b in pairs(live) do
	if K.chord(b.keys) == K.chord('SUPER + DELETE') then
		key, n = b, n + 1
	end
end
assert(n == 1, 'Super+Delete is bound once')
key.d()
assert(sent[1] == 'kuwai:logout', 'the shell is asked for the Power menu first: ' .. tostring(sent[1]))
assert(sent[2] == K.q(K.bin .. '/kuwai-quit'), 'then the helper that quits only without a shell: ' .. tostring(sent[2]))
assert(#sent == 2, 'and nothing quits Hyprland itself')

local shortcuts = assert(io.open('shell/modules/Shortcuts.qml')):read('a')
assert(shortcuts:find('name: "logout"', 1, true), 'Shortcuts.qml answers kuwai:logout')
local panel = assert(io.open('shell/modules/island/PowerPanel.qml')):read('a')
assert(panel:find('id: "logout"', 1, true), 'the Power menu has the Log Out it is asked for')
local template = assert(io.open('hypr/templates/hyprland.lua')):read('a')
assert(template:find('hl.bind("SUPER + DELETE", hl.dsp.exit())', 1, true), 'with no kuwai at all the same key still quits')
local sheet = assert(io.open('docs/manual/keybindings.md')):read('a')
assert(sheet:find('`Super+Delete` | Power menu, on Log Out', 1, true), 'the binds sheet says so')

os.execute('rm -rf ' .. dir)
print('ok: Super+Delete asks before it logs out')
