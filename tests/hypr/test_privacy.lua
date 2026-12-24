-- No compositor: the sharing module sees a fake clock, fake rules and only collected commands.
package.path = 'hypr/?.lua;hypr/?/init.lua;' .. package.path
local commands, timers, handlers, state, on, now, alive, pipewire
local function load_module(enabled)
    timers, handlers, on = {}, {}, {}
    _G.kuwai = {}
    local function rule(spec)
        on[spec.name] = spec.enabled ~= false
        return { set_enabled = function(_, v) on[spec.name] = v end }
    end
    _G.hl = {
        dsp = { no_op = function() return {} end },
        exec_cmd = function(c) table.insert(commands, c) end,
        window_rule = rule, layer_rule = rule,
        on = function(event, fn) handlers[event] = fn end,
        timer = function(fn, o) table.insert(timers, { at = now + o.timeout / 1000, fn = fn }) end,
    }
    package.loaded['kuwai.sharing'] = nil
    package.loaded['kuwai.core'] = {
        bin = '/fixture/bin', runtime = '/fixture/run', feature = function(name) return enabled and name == 'screenshare_privacy' end,
        config = function() end, read_line = function() return nil end, notify = function() end,
        q = function(s) return s end, clock = function() return now end,
        exists = function(p) return p == '/fixture/run/pipewire-0.lock' and pipewire end,
        state = state, set_state = function(k, v) state[k] = v ~= nil and tostring(v) or nil end,
        shell_alive = function(said) if said then return alive == tonumber(said) end return alive ~= nil end,
    }
    dofile('hypr/kuwai/automation.lua')
end
local function setup(enabled)
    commands, state, now, alive, pipewire = {}, {}, 1000, 7, false
    load_module(enabled ~= false)
end
local function pass(seconds)
    local till = now + seconds
    while true do
        local pick
        for i, t in ipairs(timers) do if t.at <= till and (not pick or t.at < timers[pick].at) then pick = i end end
        if not pick then break end
        local t = table.remove(timers, pick)
        now = math.max(now, t.at)
        t.fn()
    end
    now = till
end
local SCREEN, WINDOW, REGION = 1, 2, 3
local function ev(active, kind) handlers['screenshare.state'](active, kind or SCREEN, 'X') end
local function hidden() return on['privacy-windows'] and on['privacy-layers'] end
local function count(what) local n = 0 for _, c in ipairs(commands) do if c:find(what, 1, true) then n = n + 1 end end return n end
local function muted() return state.sharing == '1' end

setup()
assert(hidden(), 'private things are hidden from every capture before anyone looks')
assert(state.sharing == '0' and not on['privacy-windows-still'], 'and nothing else changes until someone does')
kuwai.privacy_resync()
assert(commands[#commands] == '/fixture/bin/kuwai notifs mute-off' and state.sharing == '0', 'idle resync acknowledges known-not-sharing')

for _, still in ipairs({ 0.3, 0.6, 1, 3, 10, 59, 600 }) do
    setup()
    ev(true)
    assert(hidden(), 'the first frame')
    pass(0.5) ev(false)
    kuwai.viewer('seen')
    pass(still)
    assert(hidden(), 'a picture that stands still for ' .. still .. ' s')
    ev(true)
    assert(hidden(), 'and the change after it')
    pass(3)
    assert(muted() and hidden() and on['privacy-windows-still'], 'a viewer mutes notifications, and closing windows do not fade')
    pass(0.5) ev(false)
    pass(3600)
    assert(muted(), 'still watching an hour later')
    kuwai.capture_hold(true, 'shot')
    assert(hidden(), 'my own screenshot hides them too while someone watches')
    kuwai.viewer('gone')
    assert(not muted() and hidden() and not on['privacy-windows-still'], 'over when the viewer has left')
    assert(commands[#commands] == '/fixture/bin/kuwai notifs mute-off', 'and notifications come back')
end

setup()
ev(true) pass(0.1) ev(false)
assert(state.share_direct == nil and count('capture-watch') == 1, 'a capture that ends sooner than a pause can be told is a screenshot')
pass(5)
assert(not muted() and count('mute-on') == 0, 'a screenshot never mutes')

setup()
ev(true) pass(0.5) ev(false) kuwai.viewer('none')
pass(40) assert(state.share_direct, 'an unknown viewer that went quiet may still be there')
ev(true) pass(0.5) ev(false) kuwai.viewer('none')
pass(40) assert(state.share_direct, 'each frame starts the minute again')
pass(25) assert(not state.share_direct, 'a quiet minute ends it')

setup()
for i = 1, 3 do ev(true) pass(0.1) ev(false) pass(0.2) assert(not muted(), 'screenshots in a row are not a share') end
ev(true)
assert(muted(), 'a capture that keeps starting again is a recorder of a still screen')

setup()
kuwai.capture_hold(true, 'shot')
assert(not on['privacy-windows'] and not on['privacy-layers'], 'my own screenshot shows everything')
ev(true, REGION) pass(0.1) ev(false, REGION)
kuwai.capture_hold(false, 'shot')
assert(hidden() and not state.share_direct and count('capture-watch') == 0, 'and is over at once')
kuwai.capture_hold(true, 'shot') pass(4.1)
assert(hidden(), 'a screenshot that never says it is done hides them again by itself')
kuwai.capture_hold(true, 'shot')
ev(true) pass(1.1)
assert(hidden() and state.share_direct and count('capture-watch') == 1, 'a recording started like a screenshot is a viewer after a second')
kuwai.capture_hold(true, 'shell')
kuwai.capture_hold(true, 'anything')
assert(hidden(), 'only known reasons lift the cover')
setup()
kuwai.capture_hold(true, 'scroll', 9999)
pass(59) assert(not on['privacy-layers'])
pass(1.1) assert(hidden(), 'never longer than a minute')

setup()
handlers['layer.opened']({ namespace = 'selection' })
assert(not hidden(), 'choosing a region is about to be a picture')
handlers['layer.closed']({ namespace = 'selection' })
pass(1) assert(not hidden()) pass(1.1) assert(hidden(), 'and it is taken within two seconds')
handlers['layer.opened']({ namespace = 'kuwai-osd' })
assert(hidden(), 'other layers change nothing')

setup()
kuwai.capture_hold(true, 'overview')
assert(not on['privacy-windows'] and on['privacy-layers'], 'Mission Control sees private windows; other captures still do not see the island')
for i = 1, 5 do ev(true, WINDOW) end
pass(3) assert(not muted() and not state.share_direct, 'its previews are not a share, however many')
ev(true, SCREEN)
assert(hidden(), 'a screen capture during it hides them at once')
for i = 1, 5 do ev(false, WINDOW) end
pass(3) assert(muted(), 'and is a share')
setup()
kuwai.capture_hold(true, 'overview') pass(15.1)
assert(hidden(), 'a shell that stops renewing its previews loses them')
alive = nil
kuwai.capture_hold(true, 'overview')
assert(hidden(), 'no shell, no previews')

setup()
kuwai.share_stream(true, 7)
assert(hidden() and muted(), 'a portal stream is a share before its first frame')
ev(true) pass(0.5) ev(false) kuwai.viewer('none') pass(3600)
assert(muted() and hidden(), 'and stays one however long it stands still')
kuwai.capture_hold(true, 'shot') kuwai.capture_hold(true, 'overview') assert(hidden())
kuwai.capture_hold(false, 'overview') kuwai.capture_hold(false, 'shot')
kuwai.share_stream(false, 7)
assert(not muted() and not state.share_direct, 'until its node is gone')
ev(true) pass(0.5) ev(false) kuwai.viewer('none')
assert(not state.share_direct, 'the last frame the portal takes after that belongs to it')

setup()
kuwai.share_stream(true, 7) ev(true) ev(true) pass(0.5) ev(false) kuwai.viewer('seen')
kuwai.share_stream(false, 7)
assert(muted(), 'two viewers: the second is still there')
pass(0.5) ev(false) assert(muted()) kuwai.viewer('gone') assert(not muted(), 'and then it is not')

setup()
ev(true) ev(true) kuwai.viewer('seen') pass(3)
kuwai.viewer('gone') assert(muted(), 'the known one left, somebody else still watches')
pass(0.5) ev(false) ev(false) kuwai.viewer('none') pass(59) assert(muted())
pass(2) assert(not muted(), 'and is over after a quiet minute')
setup()
ev(true) kuwai.viewer('seen') pass(3) ev(false)
kuwai.viewer('none') assert(not muted(), 'a goodbye that got lost is made up for by the next answer')

setup()
pipewire = true
kuwai.capture_hold(true, 'shot')
assert(hidden(), 'unknown until the shell has looked: hidden')
kuwai.share_stream(false, 7)
kuwai.capture_hold(true, 'shot')
assert(not hidden(), 'the shell says nobody watches')
alive = 8
kuwai.capture_hold(true, 'shot')
assert(hidden(), 'a restarted shell has not said so yet')
kuwai.share_stream(true, 8)
assert(muted() and hidden(), 'and then finds the share that was going on')

for _, how in ipairs({ 'portal', 'direct' }) do
    setup()
    if how == 'portal' then kuwai.share_stream(true, 7) else ev(true) pass(3) end
    assert(muted())
    load_module(true)
    assert(hidden() and muted() and on['privacy-windows-still'], 'a reload in the middle of a ' .. how .. ' share changes nothing')
    pass(1)
    kuwai.capture_hold(true, 'shot') assert(hidden(), 'and still refuses')
    if how == 'portal' then kuwai.share_stream(false, 7) else assert(count('capture-watch') == 2, 'and asks again who is watching') kuwai.viewer('gone') end
    assert(not muted(), 'and it can still end')
end

setup()
handlers['window.open_early']({ class = 'hyprland-share-picker' })
kuwai.capture_hold(true, 'shot')
assert(hidden() and not muted(), 'choosing what to share allows no lift, and mutes nothing')
handlers['window.close']({ class = 'hyprland-share-picker' })
pass(5) kuwai.capture_hold(true, 'shot') assert(hidden(), 'the choice is followed by a stream')
pass(6) kuwai.capture_hold(true, 'shot') assert(not hidden(), 'a cancelled choice lets go')

setup()
ev(true) pass(3) assert(muted())
kuwai.privacy_resync()
assert(commands[#commands] == '/fixture/bin/kuwai notifs mute-on', 'a restarted shell hears about the share')
kuwai.privacy_clear()
assert(muted(), 'a bare privacy_clear keeps a share')
local notifs = io.open('shell/services/Notifs.qml'):read('a')
local button = notifs:match('function clearSharing%(%) {%s*Hyprland%.dispatch%("([^"]+)"%)')
assert(button, 'the button dispatches a privacy_clear call')
assert(load('return ' .. button))()
assert(not muted() and hidden(), "the I'm not sharing button unmutes; captures still hide private things")
assert(commands[#commands] == '/fixture/bin/kuwai notifs mute-off')

setup(false)
assert(on['privacy-windows'] == nil and on['privacy-layers'] == nil, 'switched off: no rules')
kuwai.privacy_resync()
assert(commands[#commands] == '/fixture/bin/kuwai notifs mute-off' and state.sharing == '0', 'and a known answer')
kuwai.share_stream(true, 7) kuwai.capture_hold(true, 'overview') kuwai.capture_reset() kuwai.viewer('gone')
print('privacy fixtures pass')
