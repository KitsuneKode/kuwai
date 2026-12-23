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
rawset(hl.dsp, 'exec_cmd', function(cmd) return { cmd = cmd } end)
rawset(hl.dsp, 'event', function(name) return { event = name } end)
rawset(hl, 'dispatch', function(d) log[#log + 1] = d.event and ('event ' .. d.event) or ('dispatch ' .. tostring(d.cmd)) end)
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
K.lock_flag = dir .. '/locked'
K.load('kuwai.features')
assert(K.load('kuwai.binds'), 'binds.lua loads: ' .. table.concat(K.errors, '; '))

local function press(keys)
	for b in pairs(live) do
		if K.chord(b.keys) == K.chord(keys) and not (b.opts or {}).release then
			log = {}
			assert(type(b.d) == 'function', keys .. ' runs a function')
			b.d()
			return log, b.opts or {}
		end
	end
	error('no bind for ' .. keys)
end

local has_snd = K.exists(K.bin .. '/kuwai-sound')
local media = {
	XF86AudioPlay = 'playerctl play-pause',
	XF86AudioPause = 'playerctl play-pause',
	XF86AudioNext = 'playerctl next',
	XF86AudioPrev = 'playerctl previous',
	['SUPER + F7'] = 'playerctl play-pause',
	XF86AudioRaiseVolume = has_snd and (K.bin .. '/kuwai-sound volume up') or 'wpctl set-volume -l 1.0 @DEFAULT_AUDIO_SINK@ 5%+',
	XF86AudioLowerVolume = has_snd and (K.bin .. '/kuwai-sound volume down') or 'wpctl set-volume -l 1.0 @DEFAULT_AUDIO_SINK@ 5%-',
	['SHIFT + XF86AudioRaiseVolume'] = has_snd and (K.bin .. '/kuwai-sound volume fine-up') or 'wpctl set-volume -l 1.0 @DEFAULT_AUDIO_SINK@ 2%+',
	['SHIFT + XF86AudioLowerVolume'] = has_snd and (K.bin .. '/kuwai-sound volume fine-down') or 'wpctl set-volume -l 1.0 @DEFAULT_AUDIO_SINK@ 2%-',
	XF86AudioMute = has_snd and (K.bin .. '/kuwai-sound volume mute') or 'wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle',
}
for keys, cmd in pairs(media) do
	local got, opts = press(keys)
	assert(got[1] == 'event kuwai-media', keys .. ' tells the shell first: ' .. tostring(got[1]))
	assert(got[2] == 'exec ' .. cmd, keys .. ' then runs its command: ' .. tostring(got[2]))
	assert(opts.locked == true, keys .. ' works on the lock screen')
end

for _, keys in ipairs({ 'XF86AudioMicMute', 'CTRL + ALT + M' }) do
	local got = press(keys)
	assert(#got == 1 and got[1] == 'exec wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle', keys .. ' toggles the mic when unlocked, and is no media key: ' .. table.concat(got, '; '))
	local f = assert(io.open(K.lock_flag, 'w'))
	f:close()
	got = press(keys)
	assert(got[1] == 'exec wpctl set-mute @DEFAULT_AUDIO_SOURCE@ 1', keys .. ' only mutes on the lock: ' .. tostring(got[1]))
	os.remove(K.lock_flag)
end

os.execute('rm -rf ' .. dir)
print('ok: media keys tell the shell and work on the lock; the mic key only mutes there')
