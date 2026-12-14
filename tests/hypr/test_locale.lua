package.path = 'hypr/?.lua;hypr/?/init.lua;' .. package.path
local L = require('kuwai.locale')

local function same(got, want, msg)
    assert(#got == #want, msg .. ': ' .. #got .. ' pairs, wanted ' .. #want)
    for i, kv in ipairs(want) do
        assert(got[i][1] == kv[1] and got[i][2] == kv[2], msg .. ': pair ' .. i .. ' is ' .. tostring(got[i][1]) .. '=' .. tostring(got[i][2]))
    end
end

same(L.vars('LANG=en_IN.UTF-8\n  export LC_TIME="en_GB.UTF-8"  \nLANGUAGE=\'en_IN:en\'\n# LC_PAPER=fr_FR.UTF-8\nLC_MESSAGES=\nPATH=/evil\nLC_A;x=1\nLD_PRELOAD=/e.so'),
    { { 'LANG', 'en_IN.UTF-8' }, { 'LC_TIME', 'en_GB.UTF-8' }, { 'LANGUAGE', 'en_IN:en' } }, 'locale.conf lines')
same(L.vars('LANG=C.UTF-8\r\n'), { { 'LANG', 'C.UTF-8' } }, 'a CRLF file')
same(L.vars(nil), {}, 'no file')

local function session(env, files)
    local sets = {}
    local function getenv(k) return env[k] end
    local function set(k, v) env[k] = v; sets[#sets + 1] = k .. '=' .. v end
    local function read(p) return files[p] end
    return L.apply(set, getenv, read, '/home/u/.config'), sets
end

local env = {}
local n, sets = session(env, { ['/etc/locale.conf'] = 'LANG=en_IN.UTF-8\n' })
assert(n == 1 and sets[1] == 'LANG=en_IN.UTF-8', 'a session without LANG takes /etc/locale.conf')
n = session(env, { ['/etc/locale.conf'] = 'LANG=en_IN.UTF-8\n' })
assert(n == 0, 'a reload after it changes nothing')

env = { LC_NUMERIC = 'C' }
n, sets = session(env, { ['/home/u/.config/locale.conf'] = 'LANG=de_DE.UTF-8\nLC_NUMERIC=de_DE.UTF-8\n', ['/etc/locale.conf'] = 'LANG=en_IN.UTF-8\n' })
assert(n == 1 and sets[1] == 'LANG=de_DE.UTF-8' and env.LC_NUMERIC == 'C', "the user's file wins and a set variable stays")

env = { LANG = 'en_US.UTF-8' }
n = session(env, { ['/etc/locale.conf'] = 'LANG=en_IN.UTF-8\nLC_TIME=en_IN.UTF-8\n' })
assert(n == 0 and env.LC_TIME == nil, 'a session that has LANG is left alone')
assert(session({}, {}) == 0, 'no locale file: nothing set')

local tmp = os.tmpname()
os.remove(tmp)
assert(os.execute('mkdir -p ' .. tmp))
local f = assert(io.open(tmp .. '/locale.conf', 'w'))
f:write('LANG=en_IN.UTF-8\nLC_TIME=en_GB.UTF-8\n')
f:close()
local real_getenv = os.getenv
local fake = { XDG_CONFIG_HOME = tmp, HOME = tmp, LANG = false, LC_TIME = false }
os.getenv = function(k)
    if fake[k] ~= nil then return fake[k] or nil end
    return real_getenv(k)
end
local got = {}
_G.hl = setmetatable({ env = function(k, v) got[k] = v; fake[k] = v end, on = function() end }, { __index = function() return function() end end })
package.loaded['kuwai.core'] = nil
package.loaded['kuwai.locale'] = nil
local ok, err = pcall(dofile, 'hypr/kuwai/env.lua')
os.getenv = real_getenv
os.execute('rm -rf ' .. tmp)
assert(ok, err)
assert(got.LANG == 'en_IN.UTF-8' and got.LC_TIME == 'en_GB.UTF-8', 'the kuwai config hands the locale to what it starts: ' .. tostring(got.LANG))
print('locale fixtures pass')
