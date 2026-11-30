package.path = 'hypr/?.lua;hypr/?/init.lua;' .. package.path

local real_execute, real_popen = os.execute, io.popen
local function run(state, keys, ask, live)
    local esc, execs = nil, {}
    local asked = nil
    os.execute = function() return nil, 'No child processes', 10 end
    io.popen = function(cmd)
        asked = cmd
        local said = live == false and '' or 'yes\n'
        return { read = function() return said:match('^[^\n]*') end, close = function() return nil, 'No child processes', 10 end }
    end
    _G.hl = {
        exec_cmd = function(cmd) execs[#execs + 1] = cmd end,
        dispatch = function() end,
        dsp = { no_op = function() end, submap = function() end, global = function(n) return n end },
    }
    local files = { ['/run/voxtype/state'] = state, ['/run/kuwai/keys'] = keys, ['/run/voxtype/do_ask.json'] = ask }
    package.loaded['kuwai.core'] = {
        home = '/fixture', runtime = '/run', voxtype_scripts = '/s/', bin = '/kuwai/bin',
        has = function() return true end,
        q = function(s) return "'" .. s .. "'" end,
        exists = function() return true end,
        read_line = function(path) return files[path] end,
        bind = function(keys_, _, fn) if keys_ == 'Escape' then esc = fn end end,
        bind_hold = function() end,
        group = function() end,
        submap = function() end,
    }
    dofile('hypr/kuwai/voxtype.lua')
    assert(esc, 'Escape is bound')
    local r = esc()
    os.execute, io.popen = real_execute, real_popen
    return r, execs, asked
end

local r, execs = run('recording', 'panel')
assert(type(r) == 'table' and r.ok == false and #execs == 0, 'a kuwai panel has the keys: Esc is the panel\'s, dictation untouched')
r, execs = run('recording', '')
assert(r == nil and #execs == 1 and execs[1]:find('voxtype-cancel.sh', 1, true), 'dictating, no panel: Esc goes to the cancel (twice to cancel)')
r, execs = run('transcribing', nil)
assert(r == nil and #execs == 1, 'transcribing counts as dictating')
r, execs = run('idle', '')
assert(type(r) == 'table' and r.ok == false and #execs == 0, 'not dictating: Esc passes through')
local soon = string.format('{"until_ms": %d, "say": "Close Zen?"}', (os.time() + 5) * 1000)
local gone = string.format('{"until_ms": %d, "say": "Close Zen?"}', (os.time() - 5) * 1000)
r, execs = run('idle', '', soon)
assert(r == nil and #execs == 1 and execs[1]:find("shuush_do.py' dismiss", 1, true), 'a command\'s card is up: Esc leaves it')
r, execs = run('idle', '', gone)
assert(type(r) == 'table' and r.ok == false and #execs == 0, 'a card that has gone: Esc passes through')
r, execs = run('idle', 'panel', soon)
assert(type(r) == 'table' and r.ok == false and #execs == 0, 'a kuwai panel still has the keys first')
local asked
r, execs, asked = run('recording', '', nil, false)
assert(type(r) == 'table' and r.ok == false and #execs == 0, 'a state file left by a dead daemon, or older than the longest take: Esc passes through')
assert(asked == "'/kuwai/bin/kuwai-dictating' && echo yes", 'the daemon and the age are asked of kuwai-dictating, by what it prints: ' .. tostring(asked))
r, execs, asked = run('idle', '', nil, false)
assert(asked == nil, 'not dictating by the file: nothing is run on Esc')
r, execs = run('streaming', '', nil, true)
assert(r == nil and #execs == 1, 'under Hyprland os.execute never has a status (it reaps its children): the answer is read, so Esc still cancels')
print('test_voxtype_escape: ok')
