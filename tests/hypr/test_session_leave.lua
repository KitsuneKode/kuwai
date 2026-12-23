package.path = 'hypr/?.lua;hypr/?/init.lua;' .. package.path
local function stub()
	return setmetatable({}, { __index = function(t, k) local v = stub(); rawset(t, k, v); return v end, __call = function() return stub() end })
end
_G.hl = stub()
local dir = os.tmpname()
os.remove(dir)
assert(os.execute('mkdir -p ' .. dir))
local K = require('kuwai.core')
K.state_dir = dir
K.feature = function(name) return name == 'session_restore' end
local real_read = K.read
K.read = function(path)
	if path:match('^/proc/%d+/cmdline$') then return 'krita\0' end
	return real_read(path)
end
local wins = {
	{ class = 'krita', address = '0xa1', pid = 1, workspace = { id = 1 }, at = { x = 0, y = 0 }, size = { x = 10, y = 10 }, monitor = { x = 0, y = 0 } },
	{ class = 'kuwai-term', address = '0xa2', pid = 2, workspace = { id = 1 }, at = {}, size = {}, monitor = {} },
}
local closed = {}
rawset(hl, 'get_windows', function() return wins end)
rawset(hl, 'dispatch', function(d) closed[#closed + 1] = d end)
hl.dsp.window.close = function(o) return o.window end
hl.dsp.no_op = function() return 'none' end
local R = require('kuwai.resilience')
assert(kuwai.session_leave() == 'none')
assert(#closed == 1 and closed[1] == 'address:0xa1', "kuwai's own windows stay")
local before = real_read(dir .. '/session') or ''
assert(before:find('krita'), 'the apps are written down before they are asked to close')
wins = {}
R.save()
assert(real_read(dir .. '/session') == before, 'closing apps does not empty the saved session')
assert(kuwai.session_stay() == 'none')
R.save()
assert(not K.exists(dir .. '/session'), 'after Cancel it follows the desktop again')
wins = { { class = 'krita', address = '0xa1', pid = 1, workspace = { id = 1 }, at = {}, size = {}, monitor = {} } }
kuwai.session_leave()
R.held = os.time() - 1
wins[1].workspace.id = 4
R.save()
assert((real_read(dir .. '/session') or ''):find('\n4\t'), 'a hold nobody ended runs out')
os.execute('rm -rf ' .. dir)
print('leaving the session fixtures pass')
