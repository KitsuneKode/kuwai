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
	return s == "recording" or s == "streaming" or s == "transcribing"
end

local function asking()
	local due = tonumber(string.match(K.read_line(ASK) or "", '"until_ms":%s*(%d+)'))
	return due ~= nil and due / 1000 > os.time()
end

group("Dictation")
bind("SUPER + CTRL + D", "Dictate (again to stop)", pressed("toggle", TOGGLE))
bind("SUPER + SHIFT + F23", "Dictate (again to stop)", pressed("toggle", TOGGLE))
bind("SUPER + SHIFT + D", "Cancel dictation", pressed("cancel", CANCEL .. " now"))
bind("SUPER + CTRL + ALT + D", "Bring back the cancelled dictation",
	"sh -c '{ if command -v shuush >/dev/null; then shuush recover; else voxtype record recover; fi; } 2>/dev/null || \"$1\" -a Dictation \"Nothing to bring back\" \"A cancelled take is kept for 10 minutes when it held 2 seconds of speech\"' sh "
		.. K.bin .. "/kuwai-notify")
bind("SUPER + CTRL + SHIFT + D", "Teach a dictation fix", SCRIPTS .. "voxtype_learn.py fix")
if K.exists(SCRIPTS .. "voxtype-studio.py") then
	bind("SUPER + ALT + D", "Voxtype Studio (history, corrections, vocabulary, snippets)", SCRIPTS .. "voxtype-studio.py")
end
K.bind_hold("F9", "Dictate while held (tap: hands-free)", pressed("hold", TOGGLE .. " hold"), pressed("release", TOGGLE .. " release"))
local DO = SCRIPTS .. "shuush_do.py"
if K.exists(DO) then
	K.bind_hold("F10", "Tap to send · hold to say a command", "python3 -I " .. K.q(DO) .. " press", "python3 -I " .. K.q(DO) .. " release")
end
bind("SUPER + CTRL + E", "Edit the selection by voice", pressed("command", TOGGLE .. " command"))

bind("Escape", "", function()
	if K.read_line(KEYS) == "panel" then
		return { ok = false }
	end
	if dictating() then
		hl.exec_cmd(CANCEL)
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
	bind("SUPER + CTRL + D", "", pressed("toggle", TOGGLE))
	bind("SUPER + SHIFT + F23", "", pressed("toggle", TOGGLE))
	bind("SUPER + CTRL + E", "", pressed("command", TOGGLE .. " command"))
	local cancel = pressed("cancel", CANCEL .. " now")
	bind("SUPER + SHIFT + D", "", function()
		cancel()
		hl.dispatch(hl.dsp.submap("reset"))
	end)
	bind("F12", "", function()
		hl.exec_cmd("voxtype record cancel")
		hl.dispatch(hl.dsp.submap("reset"))
	end)
end)
group(nil)
