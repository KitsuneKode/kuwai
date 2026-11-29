package.path = 'hypr/?.lua;hypr/?/init.lua;' .. package.path

_G.hl = setmetatable({}, { __index = function() return function() end end })

local dir = os.tmpname()
os.remove(dir)
local K = require('kuwai.core')
K.state_dir = dir .. '/kuwai'
K.state = {}

K.set_state('sharing', 1)
local f = assert(io.open(K.state_dir .. '/state'))
assert(f:read('*a') == 'sharing=1\n', 'the first write makes the folder and the file')

K.set_state('sharing', 0)
assert(f:seek('set', 0))
assert(f:read('*a') == 'sharing=1\n', 'a reader holding the file sees the whole old one, never a truncated one')
f:close()

local g = assert(io.open(K.state_dir .. '/state'))
assert(g:read('*a') == 'sharing=0\n', 'the next open sees the whole new one')
g:close()
assert(io.open(K.state_dir .. '/.state.new') == nil, 'no temporary file is left behind')
assert(#K.errors == 0, table.concat(K.errors, '; '))

os.execute('rm -rf ' .. K.q(dir))
print('ok: the state file is replaced whole')
