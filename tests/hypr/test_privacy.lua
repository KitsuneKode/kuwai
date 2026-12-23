-- No compositor: the actual automation module emits only collected commands.
package.path = 'hypr/?.lua;hypr/?/init.lua;' .. package.path
local commands, timers, handlers, state
local rules_on
local waits = {}
local function setup(enabled)
    commands, timers, handlers, state = {}, {}, {}, {}
    _G.kuwai = {}
    _G.hl = {
        dsp = { no_op=function() return {} end },
        exec_cmd=function(command) table.insert(commands,command) end,
        window_rule=function() return {set_enabled=function(_, on) rules_on = on end} end,
        layer_rule=function() return {set_enabled=function(_, on) rules_on = on end} end,
        on=function(event, fn) handlers[event]=fn end,
        timer=function(fn, opts) table.insert(timers,fn) waits[#timers]=opts.timeout end,
    }
    package.loaded['kuwai.core'] = {
        bin='/fixture/bin', feature=function(name) return enabled and name=='screenshare_privacy' end,
        config=function() end, read_line=function() return nil end, notify=function() end,
        state=state, set_state=function(k, v) state[k]=v end,
        shell_alive=function() return true end,
    }
    dofile('hypr/kuwai/automation.lua')
end
setup(true)
assert(state.sharing=='0','initial share state must be written as 0')
kuwai.privacy_resync()
assert(commands[#commands]=='/fixture/bin/kuwai notifs mute-off','idle resync must acknowledge known-not-sharing')
assert(state.sharing=='0','idle resync must keep sharing=0')
handlers['screenshare.state'](true)
assert(rules_on == true, 'private windows and layers leave the capture the moment a share starts')
assert(state.sharing=='0', 'notifications are muted only once the share is confirmed')
table.remove(timers,1)()
assert(state.sharing=='1','engaged share must write sharing=1')
kuwai.privacy_resync()
assert(commands[#commands]=='/fixture/bin/kuwai notifs mute-on','restart must recover active share')
assert(state.sharing=='1','active resync must keep sharing=1')
handlers['screenshare.state'](false)
assert(commands[#commands]=='/fixture/bin/kuwai notifs mute-off','end must release share state')
assert(state.sharing=='0','end must reset sharing=0')
setup(true)
handlers['screenshare.state'](true)
assert(rules_on == true, 'a capture starts private')
handlers['screenshare.state'](false)
assert(rules_on == false and state.sharing == '0', 'a capture that ends before it is a share (a screenshot) releases the rules and never mutes')
setup(false)
kuwai.privacy_resync()
assert(commands[#commands]=='/fixture/bin/kuwai notifs mute-off','disabled automation must acknowledge deliberate opt-out')
assert(state.sharing=='0','disabled resync must write sharing=0')
print('privacy handshake fixtures pass')

setup(true)
handlers['screenshare.state'](true)
table.remove(timers, 1)()
assert(state.sharing == '1' and rules_on == true, 'share engaged before the reload')
local kept = state
commands, timers, handlers = {}, {}, {}
rules_on = nil
package.loaded['kuwai.core'].state = kept
dofile('hypr/kuwai/automation.lua')
assert(rules_on == true, 'a reload mid-share leaves private windows hidden')
assert(kept.sharing == '1', 'and the share still counts as engaged')
handlers['screenshare.state'](false)
assert(rules_on == true and kept.sharing == '0', 'the share ending after the reload unmutes at once')
timers[#timers]()
assert(rules_on == false, 'and lets the windows go a minute later')
print('privacy reload fixture passes')

setup(true)
kuwai.capture_hold(true)
handlers['screenshare.state'](true)
assert(rules_on ~= true, 'a single capture while held is the shell itself')
handlers['screenshare.state'](true)
assert(rules_on == true, 'an extra share beyond held captures hides private windows immediately')
table.remove(timers, 1)()
assert(state.sharing == '1', 'extra share engages privacy even while capture_hold is active')
local notifs = io.open('shell/services/Notifs.qml'):read('a')
local button = notifs:match('function clearSharing%(%) {%s*Hyprland%.dispatch%("([^"]+)"%)')
assert(button, 'the Clear sharing button dispatches a privacy_clear call')
kuwai.privacy_clear()
assert(rules_on == true and state.sharing == '1', 'a bare privacy_clear keeps a counted share private')
assert(load('return ' .. button))()
assert(rules_on == false and state.sharing == '0', 'the Clear sharing button resets a stuck share with no capture hook defined')
assert(commands[#commands] == '/fixture/bin/kuwai notifs mute-off', 'the Clear sharing button unmutes notifications')
print('privacy clear and hold-overflow fixtures pass')

setup(true)
kuwai.capture_hold(true, 'overview')
kuwai.capture_hold(true, 'overview')
kuwai.capture_hold(true, 'overview')
handlers['screenshare.state'](true)
assert(rules_on ~= true, 'single overview capture is exempt')
handlers['screenshare.state'](true)
assert(rules_on == true, 'repeated overview holds cannot stack beyond 1')
kuwai.capture_hold(false, 'overview')
assert(rules_on == true, 'releasing hold with active shares keeps privacy on')

setup(true)
kuwai.capture_reset()
handlers['screenshare.state'](true)
assert(rules_on == true, 'no post-reset grace window allows unhidden captures')
table.remove(timers, 1)()
assert(state.sharing == '1', 'share engaged')
kuwai.privacy_clear()
assert(rules_on == true and state.sharing == '1', 'an unforced privacy_clear fails closed while a share is counted')
kuwai.privacy_clear(true)
assert(rules_on == false and state.sharing == '0', 'forced privacy_clear overrides stuck state when requested')
setup(true)
package.loaded['kuwai.core'].shell_alive = function() return false end
kuwai.capture_hold(true, 'overview')
handlers['screenshare.state'](true)
assert(rules_on == true, 'unknown shell_pid fails closed and refuses capture_hold')
print('privacy fail-closed fixtures pass')

local ev = function(on) handlers['screenshare.state'](on) end
local clock, real = 1000, os.time
os.time = function() return clock end

setup(true)
kuwai.share_stream(true)
assert(rules_on == true and state.sharing == '1', 'a portal stream hides private windows before its first frame')
ev(true); ev(false)
assert(rules_on == true and state.sharing == '1', 'a shared screen that stands still stays private')
local kept_state = state
commands, timers, handlers, rules_on = {}, {}, {}, nil
package.loaded['kuwai.core'].state = kept_state
dofile('hypr/kuwai/automation.lua')
kuwai.share_stream(true)
assert(rules_on == true, 'a reload during a still share leaves it private')
kuwai.share_stream(false)
assert(rules_on == false and kept_state.sharing == '0', 'the stream ending releases it')

setup(true)
kuwai.share_stream(true); ev(true); kuwai.share_stream(false)
assert(rules_on == true, 'frames still going out keep it private')
ev(false)
assert(rules_on == false and state.sharing == '0', 'and the last one releases it at once')

setup(true)
handlers['window.open_early']({ class = 'hyprland-share-picker' })
assert(rules_on == true and state.sharing == '0', 'choosing what to share already hides private windows, without muting')
handlers['window.close']({ class = 'hyprland-share-picker' })
assert(rules_on == true, 'the choice is followed by a stream: still hidden')
timers[#timers]()
assert(rules_on == false, 'a cancelled choice lets go')
handlers['window.open_early']({ class = 'kitty' })
assert(rules_on == false, 'other windows change nothing')

setup(true)
ev(true); timers[#timers](); assert(state.sharing == '1')
ev(false)
assert(state.sharing == '0' and rules_on == true, 'a recorder of a still screen: notifications come back, private windows stay hidden for a minute')
assert(waits[#timers] == 60000, 'one minute')
clock = clock + 30
ev(true); ev(false)
assert(rules_on == true and waits[#timers] == 30000, 'a frame in that minute does not cancel the release')
clock = clock + 30
timers[#timers]()
assert(rules_on == false, 'the minute ends')

setup(true)
clock = clock + 100
for i = 1, 3 do ev(true); ev(false); assert(rules_on == false and state.sharing == '0', 'screenshots in a row are not a share') end
ev(true)
assert(state.sharing == '1' and rules_on == true, 'a capture that keeps starting again is a recorder of a still screen')
os.time = real
setup(false)
kuwai.share_stream(true); kuwai.capture_hold(true, 'overview'); kuwai.capture_reset()
print('privacy still-share fixtures pass')
