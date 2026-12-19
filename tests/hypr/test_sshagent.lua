package.path = 'hypr/?.lua;hypr/?/init.lua;' .. package.path
local S = require('kuwai.sshagent')

local home, run = '/home/u', '/run/user/1000'
local function only(...)
    local set = {}
    for _, p in ipairs({ ... }) do set[p] = true end
    return function(p) return set[p] == true end
end
local none = only()

assert(S.socket(nil, home, run, none, true) == run .. '/gcr/ssh', 'unset uses gcr when it is installed')
assert(S.socket(nil, home, run, none, false) == nil, 'unset without gcr leaves SSH_AUTH_SOCK alone')
assert(S.socket('gcr', home, run, none, true) == run .. '/gcr/ssh', 'gcr is the gcr socket')
assert(S.socket('gcr', home, run, none, false) == nil, 'gcr without gcr installed leaves it alone')
assert(S.socket('none', home, run, none, true) == nil, 'none leaves SSH_AUTH_SOCK to the login session')
assert(S.socket('typo', home, run, none, true) == run .. '/gcr/ssh', 'an unknown choice behaves like unset')

assert(S.socket('bitwarden', home, run, none, true) == home .. '/.bitwarden-ssh-agent.sock',
    'bitwarden before it has started points at the native socket')
local flat = home .. '/.var/app/com.bitwarden.desktop/data/.bitwarden-ssh-agent.sock'
assert(S.socket('bitwarden', home, run, only(flat), true) == flat, 'the Flatpak socket when only it exists')
assert(S.socket('bitwarden', home, run, only(flat, home .. '/.bitwarden-ssh-agent.sock'), true) == home .. '/.bitwarden-ssh-agent.sock',
    'the native socket wins over the Flatpak one')
assert(S.socket('bitwarden', home, run, none, false) == home .. '/.bitwarden-ssh-agent.sock', 'bitwarden does not need gcr')
assert(S.socket('1password', home, run, none, true) == home .. '/.1password/agent.sock', '1password socket')

print('ok: ssh agent choice maps to the right SSH_AUTH_SOCK')
