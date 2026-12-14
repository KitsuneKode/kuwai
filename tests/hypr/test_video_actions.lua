package.path = "hypr/?.lua;" .. package.path
package.loaded["kuwai.core"] = {}

local player = {
	address = "0xabc", mapped = true,
	monitor = { x = 1536, y = 0, width = 2560, height = 1440, scale = 1 },
	at = { x = 1800, y = 30 }, size = { x = 810, y = 500 },
}
local calls = {}
local function dispatch(op)
	return function(args)
		assert(args.window == "address:0xabc", "must target only the matched player")
		args.op = op
		return args
	end
end
hl = {
	on = function() end,
	get_window = function(s) if s == "address:0xabc" then return player end end,
	dispatch = function(d) calls[#calls + 1] = d end,
	dsp = {
		no_op = function() return false end,
		send_shortcut = dispatch("shortcut"),
		window = { pin = dispatch("pin"), float = dispatch("float"), move = dispatch("move"),
			resize = dispatch("resize"), fullscreen_state = dispatch("fullscreen") },
	},
}
local A = require("kuwai.actions")
for _, row in ipairs({
	{ "google-chrome", "pip", "ALT", "p" }, { "firefox", "pip", "CTRL SHIFT", "bracketright" },
	{ "app.zen_browser.zen", "pip", "CTRL SHIFT", "bracketright" },
	{ "mpv", "captions", "", "v" }, { "vlc", "captions", "SHIFT", "v" },
}) do
	player.class = row[1]
	local cmd = A.video(player.address, row[2])
	assert(cmd.op == "shortcut" and cmd.mods == row[3] and cmd.key == row[4])
end
player.class = "google-chrome"
assert(not A.video(player.address, "captions"))
assert(not A.video("0xbad", "pip"))
player.class = "kitty"
assert(not A.video(player.address, "pip"))
player.class, player.hidden = "mpv", true
assert(not A.video(player.address, "pip") and #calls == 0)
player.hidden, player.floating = false, true
A.video(player.address, "pip")
assert(calls[1].op == "pin" and calls[1].action == "enable")
assert(calls[3].op == "move" and calls[3].x == 3600 and calls[3].y == 1154)
player.pinned = true
calls = {}
A.video(player.address, "pip")
assert(calls[1].op == "pin" and calls[1].action == "disable")
assert(calls[2].x == 810 and calls[2].y == 500 and calls[3].x == 1800 and calls[3].y == 30)
player.pinned, player.floating, player.fullscreen = false, false, 2
A.video(player.address, "pip")
player.pinned, player.floating, player.fullscreen = true, true, 0
calls = {}
A.video(player.address, "pip")
assert(calls[2].op == "float" and calls[2].action == "disable")
assert(calls[3].op == "fullscreen" and calls[3].internal == 2)
A.video(player.address, "pip")
A.on_gone(player)
calls = {}
A.video(player.address, "pip")
assert(calls[1].op == "resize" and calls[1].x == 480, "a new window cannot inherit a restore")
