package.path = "hypr/?.lua;" .. package.path
local events, jobs, sent, windows, focus, ready = {}, {}, {}, {}
_G.kuwai = {}
_G.hl = {
	on = function(name, cb) events[name] = cb end,
	get_window = function(sel) return windows[sel] end,
	get_windows = function() return focus and {focus} or {} end,
	get_active_window = function() return focus end,
	timer = function(fn) jobs[#jobs + 1] = fn end,
	dsp = { event = function(msg) return msg end, window = {
		tag = function(spec) return spec.tag end,
		close = function(spec) return spec.window end,
	}},
	dispatch = function(msg) sent[#sent + 1] = msg end,
}
local K = require("kuwai.core")
K.state = {}
K.feature = function(name) return name == "auto_game" end
K.set_state = function(k, v) K.state[k] = v end
K.defer = function(fn) ready = fn end
local G = require("kuwai.game")
local function window(cls, content)
	return { class = cls, content_type = content, fullscreen = 2, monitor = { name = "DP-3" },
		address = "0xa", stable_id = "beef", title = "Minecraft.exe" }
end
for _, cls in ipairs({"firefox", "org.mozilla.Firefox", "google-chrome", "zen", "brave-browser", "mpv", "vlc", "steam", "lutris", "heroic"}) do
	assert(not G.identify(window(cls, "game")), cls)
end
assert(not G.identify(window("steam_app_33", "video")))
assert(not G.identify(window("installer.exe")).on)
for _, cls in ipairs({"steam_app_730", "gamescope", "proton-570", "heroic-night", "lutris_game", "cs2"}) do
	local w = window(cls)
	w.fullscreen = 0
	assert(G.identify(w).on)
end
assert(G.identify(window("unknown", "game")).on)
local big = window("Steam")
big.title = "Steam Big Picture Mode"
assert(G.identify(big).big and G.identify(big).on)
big.title = "Friends List"
assert(not G.identify(big))
focus = window("steam_app_730")
windows["address:0xa"] = focus
ready()
assert(sent[1] == "+kuwai-playing" and sent[2]:find('"on":true'))
assert(kuwai.game("off", "beef") and not G.identify(focus).on)
assert(sent[3] == "-kuwai-playing")
assert(not kuwai.game("quit", "beef"))
assert(kuwai.game("auto", "beef") and G.identify(focus).on)
assert(next(K.state) == nil)
assert(not kuwai.game("quit", "bad"))
assert(kuwai.game("quit", "beef") and sent[#sent] == "address:0xa")
focus = nil
events["window.close"]()
events["window.active"]()
assert(#jobs == 1)
jobs[1]()
assert(sent[#sent-1] == "-kuwai-playing" and sent[#sent] == "kuwai-game:{}")
focus = window("my game.exe")
windows["address:0xa"] = focus
assert(kuwai.game("on", "beef"))
focus.tags = {"kuwai-playing"}
dofile("hypr/kuwai/game.lua")
ready()
assert(sent[#sent]:find('"on":true') and sent[#sent-1] == "+kuwai-playing")
focus.stable_id = "dead"
assert(not kuwai.game("quit", "beef"))
print("ok test_game_session")
