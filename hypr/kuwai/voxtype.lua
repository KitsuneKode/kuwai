local K = require("kuwai.core")

if not K.has("voxtype") and not K.exists(K.home .. "/.local/lib/voxtype-fork/voxtype") then
	return
end

local bind, group = K.bind, K.group
local SCRIPTS = K.voxtype_scripts
	or (K.exists(K.home .. "/.local/share/shuush/libexec/voxtype-toggle.sh") and (K.home .. "/.local/share/shuush/libexec/"))
	or (K.home .. "/Scripts/")
local TOGGLE = SCRIPTS .. "voxtype-toggle.sh"
local CANCEL = SCRIPTS .. "voxtype-cancel.sh"
if not K.exists(TOGGLE) then
	return
end
local QTOGGLE, QCANCEL = K.q(TOGGLE), K.q(CANCEL)
local SUPPRESS_MS = 30000
local STATE = K.runtime .. "/voxtype/state"
local ASK = K.runtime .. "/voxtype/do_ask.json"
local KEYS = K.runtime .. "/kuwai/keys"
local PRESS = K.runtime .. "/kuwai/vox-press"
local presses = 0

local function pressed(kind, cmd)
	return function()
		presses = presses + 1
		local f = io.open(PRESS, "w")
		if f then
			f:write(kind, " ", presses, "\n")
			f:close()
		end
		hl.exec_cmd(cmd)
	end
end

local function dictating()
	local s = K.read_line(STATE)
	if s ~= "recording" and s ~= "streaming" and s ~= "transcribing" then
		return false
	end
	local p = io.popen(K.q(K.bin .. "/kuwai-dictating") .. " && echo yes")
	if not p then
		return false
	end
	local said = p:read("l")
	p:close()
	return said == "yes"
end

local function asking()
	local due = tonumber(string.match(K.read_line(ASK) or "", '"until_ms":%s*(%d+)'))
	return due ~= nil and due / 1000 > os.time()
end

group("Dictation")
bind("SUPER + CTRL + D", "Dictate (again to stop)", pressed("toggle", QTOGGLE))
bind("SUPER + SHIFT + F23", "Dictate (again to stop)", pressed("toggle", QTOGGLE))
bind("SUPER + SHIFT + D", "Cancel dictation", pressed("cancel", QCANCEL .. " now"))
bind("SUPER + CTRL + ALT + D", "Bring back the cancelled dictation",
	"sh -c '{ if command -v shuush >/dev/null; then shuush recover; else voxtype record recover; fi; } 2>/dev/null || \"$1\" -a Dictation \"Nothing to bring back\" \"A cancelled take is kept for 10 minutes when it held 2 seconds of speech\"' sh "
		.. K.q(K.bin .. "/kuwai-notify"))
bind("SUPER + CTRL + SHIFT + D", "Teach a dictation fix", K.q(SCRIPTS .. "voxtype_learn.py") .. " fix")
local CLIP = K.q(K.bin .. "/kuwai-clip")
bind("SUPER + CTRL + Z", "Undo the last dictation", CLIP .. " undo-last")
bind("SUPER + CTRL + V", "Paste the last dictation again", CLIP .. " paste-last")
if K.exists(SCRIPTS .. "shuush_wrong.py") then
	bind("SUPER + CTRL + X", "That was wrong · keep the last command or dictation to fix", "python3 -I " .. K.q(SCRIPTS .. "shuush_wrong.py"))
end
if K.exists(SCRIPTS .. "voxtype-studio.py") then
	bind("SUPER + ALT + D", "Shuush Studio (history, corrections, vocabulary, snippets)", K.q(SCRIPTS .. "voxtype-studio.py"))
end
K.bind_hold("F9", "Dictate while held", pressed("hold", QTOGGLE .. " hold"), pressed("release", QTOGGLE .. " release"))
if type(K.voxtype_mouse_hold) == "string" and K.voxtype_mouse_hold ~= "" then
	K.bind_hold(K.voxtype_mouse_hold, "Dictate while mouse button held", pressed("hold", QTOGGLE .. " hold"), pressed("release", QTOGGLE .. " release"))
end
local DO = SCRIPTS .. "shuush_do.py"
if K.exists(DO) then
	K.bind_hold("F10", "Tap to send · hold to say a command", "python3 -I " .. K.q(DO) .. " press", "python3 -I " .. K.q(DO) .. " release")
	if type(K.voxtype_mouse_do) == "string" and K.voxtype_mouse_do ~= "" then
		K.bind_hold(K.voxtype_mouse_do, "Mouse button · tap to send · hold for command", "python3 -I " .. K.q(DO) .. " press", "python3 -I " .. K.q(DO) .. " release")
	end
end
bind("SUPER + CTRL + E", "Edit the selection by voice", pressed("command", QTOGGLE .. " command"))

bind("Escape", "", function()
	if K.read_line(KEYS) == "panel" then
		return { ok = false }
	end
	if dictating() then
		hl.exec_cmd(QCANCEL)
		return
	end
	if K.exists(DO) and asking() then
		hl.exec_cmd("python3 -I " .. K.q(DO) .. " dismiss")
		return
	end
	return { ok = false }
end, { auto_consuming = true })

K.submap("voxtype_suppress", function()
	for _, key in ipairs({ "Super_L", "Super_R", "Control_L", "Control_R", "Alt_L", "Alt_R", "Shift_L", "Shift_R" }) do
		bind(key, "", hl.dsp.no_op())
	end
	bind("SUPER + CTRL + D", "", pressed("toggle", QTOGGLE))
	bind("SUPER + SHIFT + F23", "", pressed("toggle", QTOGGLE))
	bind("SUPER + CTRL + E", "", pressed("command", QTOGGLE .. " command"))
	local cancel = pressed("cancel", QCANCEL .. " now")
	bind("SUPER + SHIFT + D", "", function()
		cancel()
		hl.dispatch(hl.dsp.submap("reset"))
	end)
	bind("F12", "", function()
		hl.exec_cmd("voxtype record cancel")
		hl.dispatch(hl.dsp.submap("reset"))
	end)
end)
local suppress_turn = 0
pcall(hl.on, "keybinds.submap", function(name)
	suppress_turn = suppress_turn + 1
	if name ~= "voxtype_suppress" then
		return
	end
	local mine = suppress_turn
	pcall(hl.timer, function()
		if suppress_turn == mine then
			hl.dispatch(hl.dsp.submap("reset"))
		end
	end, { timeout = SUPPRESS_MS, type = "oneshot" })
end)
group(nil)
