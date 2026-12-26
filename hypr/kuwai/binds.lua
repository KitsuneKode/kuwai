local K = require("kuwai.core")
local A = require("kuwai.actions")
local W = require("kuwai.workspaces")

local bind, group = K.bind, K.group
local dsp = hl.dsp
local S = "SUPER"

local function kuwai(name)
	return dsp.global("kuwai:" .. name)
end

local BIN = K.bin

local function app(name)
	return function()
		local cmd = K.apps[name]
		if cmd and cmd ~= "" then
			hl.exec_cmd(K.q(BIN .. "/kuwai-launch") .. " -- " .. cmd)
		end
	end
end

group("Windows")
bind(S .. " + Q", "Close window", A.close)
bind("ALT + F4", "Close window", A.close)
bind(S .. " + W", "Float / tile", A.float_toggle)
bind(S .. " + F", "Fullscreen", dsp.window.fullscreen({ mode = "fullscreen" }))
bind(S .. " + F11", "Fullscreen", dsp.window.fullscreen({ mode = "fullscreen" }))
bind(S .. " + SHIFT + F", "Maximise (bar and gaps stay)", dsp.window.fullscreen({ mode = "maximized" }))
bind(S .. " + CTRL + F", "Pin on every workspace", A.pin_toggle)
bind(S .. " + G", "Group (tabs) or show game bar", function()
	local g = K.game and K.game.identify(hl.get_active_window())
	if g and g.on then hl.dispatch(dsp.event("kuwai-game-bar"))
	else hl.dispatch(dsp.group.toggle()) end
end)
bind(S .. " + bracketleft", "Previous (tab / window / column)", W.next(false))
bind(S .. " + bracketright", "Next (tab / window / column)", W.next(true))
bind(S .. " + J", "Rearrange (split / column / next)", W.arrange)
local function unless_live(act, which)
	return function()
		if K.live_held then
			return hl.dispatch(kuwai("live-" .. which))
		end
		return hl.dispatch(act)
	end
end
bind(S .. " + Escape", "Jump to the window that needs you, or back", unless_live(dsp.focus({ urgent_or_last = true }), "cancel"))
bind(S .. " + CTRL + SHIFT + BackSpace", "Click a window to kill it", "hyprctl kill")
bind(S .. " + DELETE", "Log out (Power menu)", A.exit)
bind(S .. " + L", "Lock", K.q(BIN .. "/kuwai") .. " lock")
bind(S .. " + CTRL + L", "Turn off the screens, nothing else (a key or the mouse wakes them)", dsp.dpms({ action = "disable" }), { release = true, locked = true })

group("Windows|Focus")
bind(S .. " + left", "Focus left", unless_live(dsp.focus({ direction = "left" }), "left"))
bind(S .. " + right", "Focus right", unless_live(dsp.focus({ direction = "right" }), "right"))
bind(S .. " + up", "Focus up", dsp.focus({ direction = "up" }))
bind(S .. " + down", "Focus down", dsp.focus({ direction = "down" }))

if K.feature("island_switcher") then
	local function sw(which, held)
		return function()
			K.alt_switch = held or "alt"
			hl.dispatch(dsp.global("kuwai:switch-" .. which))
		end
	end
	bind("ALT + Tab", "Switch windows (hold Alt)", sw("next"))
	bind("ALT + SHIFT + Tab", "Switch windows (back)", sw("prev"))
	bind("ALT + grave", "Switch between this workspace's windows (hold Alt)", sw("ws"))
	bind("ALT + SHIFT + grave", "Switch between this workspace's windows (back)", sw("ws-prev"))
	bind(S .. " + CTRL + Tab", "Switch between this workspace's windows (hold Super+Ctrl)", sw("ws", "ctrl"))
	bind(S .. " + CTRL + SHIFT + Tab", "Switch between this workspace's windows (back)", sw("ws-prev", "ctrl"))
	bind(S .. " + ALT + grave", "Switch between this app's windows", sw("app"))
	bind(S .. " + ALT + SHIFT + grave", "Switch between this app's windows (back)", sw("app-prev"))
elseif K.has("snappy-switcher") then
	bind("ALT + Tab", "Switch windows", "snappy-switcher next --mod alt")
	bind("ALT + SHIFT + Tab", "Switch windows (back)", "snappy-switcher prev --mod alt")
else
	bind("ALT + Tab", "Switch windows", function()
		hl.dispatch(dsp.window.cycle_next())
		hl.dispatch(dsp.window.alter_zorder({ mode = "top" }))
	end)
end
if K.feature("overview") then
	bind(S .. " + Tab", "Mission Control: every workspace and window", kuwai("overview"))
	bind(S .. " + SHIFT + Tab", "Previous workspace (in Mission Control: back)", kuwai("overview-back"))
	bind(S .. " + CTRL + up", "Mission Control", kuwai("overview"))
else
	bind(S .. " + Tab", "Previous workspace", W.back)
	bind(S .. " + SHIFT + Tab", "Previous workspace", W.back)
end

local rep = { repeating = true }
group("Windows|Move")
bind(S .. " + SHIFT + left", "Move window left", A.move("left", -30, 0), rep)
bind(S .. " + SHIFT + right", "Move window right", A.move("right", 30, 0), rep)
bind(S .. " + SHIFT + up", "Move window up", A.move("up", 0, -30), rep)
bind(S .. " + SHIFT + down", "Move window down", A.move("down", 0, 30), rep)

group("Windows|Resize")
bind(S .. " + ALT + right", "Wider", A.resize_step(0.025, 0), rep)
bind(S .. " + ALT + left", "Narrower", A.resize_step(-0.025, 0), rep)
bind(S .. " + ALT + up", "Shorter", A.resize_step(0, -0.025), rep)
bind(S .. " + ALT + down", "Taller", A.resize_step(0, 0.025), rep)

bind(S .. " + ALT + mouse_up", "Widen focused window", A.resize_step(0.025, 0))
bind(S .. " + ALT + mouse_down", "Narrow focused window", A.resize_step(-0.025, 0))

group("Windows|Move")
bind(S .. " + mouse:272", "Drag to move", dsp.window.drag(), { mouse = true })
bind(S .. " + mouse:273", "Drag to resize", dsp.window.resize(), { mouse = true })
bind(S .. " + Z", "Hold to move", dsp.window.drag(), { mouse = true })
bind(S .. " + X", "Hold to resize", dsp.window.resize(), { mouse = true })

group("Screens")
bind(S .. " + ALT + comma", "Focus previous screen", A.focus_screen(-1))
bind(S .. " + ALT + period", "Focus next screen", A.focus_screen(1))
bind(S .. " + ALT + Tab", "Next screen", A.focus_screen(1))
bind(S .. " + ALT + SHIFT + Tab", "Previous screen", A.focus_screen(-1))
bind(S .. " + CTRL + ALT + left", "Window to the screen on the left", A.window_to_screen(-1))
bind(S .. " + CTRL + ALT + right", "Window to the screen on the right", A.window_to_screen(1))
bind(S .. " + CTRL + ALT + SHIFT + left", "This workspace's windows to the screen on the left", W.windows_to_screen(-1))
bind(S .. " + CTRL + ALT + SHIFT + right", "This workspace's windows to the screen on the right", W.windows_to_screen(1))
bind(S .. " + CTRL + ALT + up", "Window to the screen above", A.window_to_screen(-1, "y"))
bind(S .. " + CTRL + ALT + down", "Window to the screen below", A.window_to_screen(1, "y"))
bind(S .. " + CTRL + ALT + SHIFT + up", "This workspace's windows to the screen above", W.windows_to_screen(-1, "y"))
bind(S .. " + CTRL + ALT + SHIFT + down", "This workspace's windows to the screen below", W.windows_to_screen(1, "y"))
bind(S .. " + SHIFT + period", "Window to the next screen", A.window_to_screen(1, "next"))
bind(S .. " + SHIFT + comma", "Window to the previous screen", A.window_to_screen(-1, "next"))
bind(S .. " + CTRL + period", "This workspace's windows to the next screen", W.windows_to_screen(1, "next"))
bind(S .. " + CTRL + comma", "This workspace's windows to the previous screen", W.windows_to_screen(-1, "next"))
bind(S .. " + CTRL + ALT + Z", "Note a frozen window (for diagnosis)", BIN .. "/kuwai-freeze-snap")

group("Columns")
bind("CTRL + ALT + mouse_up", "Scroll the tape right", dsp.layout("move +col"))
bind("CTRL + ALT + mouse_down", "Scroll the tape left", dsp.layout("move -col"))
bind("CTRL + ALT + left", "Focus column left", dsp.layout("focus l"))
bind("CTRL + ALT + right", "Focus column right", dsp.layout("focus r"))
bind("CTRL + ALT + up", "Focus up in column", dsp.layout("focus u"))
bind("CTRL + ALT + down", "Focus down in column", dsp.layout("focus d"))
bind("CTRL + ALT + equal", "Wider column", dsp.layout("colresize +0.1"), rep)
bind("CTRL + ALT + minus", "Narrower column", dsp.layout("colresize -0.1"), rep)
bind("CTRL + ALT + C", "Next preset width", dsp.layout("colresize +conf"))
bind("CTRL + ALT + X", "Previous preset width", dsp.layout("colresize -conf"))
bind("CTRL + ALT + P", "Window to its own column", dsp.layout("promote"))
bind("CTRL + ALT + S", "Swap column right", dsp.layout("swapcol r"))
bind("CTRL + ALT + A", "Swap column left", dsp.layout("swapcol l"))
bind("CTRL + ALT + F", "Fill the screen with this column", dsp.layout("fit active"))
bind(S .. " + ALT + A", "Fit all columns on this workspace", dsp.layout("fit all"))
bind(S .. " + ALT + mouse:274", "Fit all columns on this workspace", dsp.layout("fit all"))
bind(S .. " + mouse:274", "Maximise or restore the focused window", dsp.window.fullscreen({ mode = "maximized" }))
bind(S .. " + ALT + E", "Fit visible columns", dsp.layout("fit visible"))
bind("CTRL + ALT + SHIFT + F", "Scroll column fully into view", dsp.layout("fit_into_view"))
bind(S .. " + ALT + SHIFT + E", "Grow column into free space", dsp.layout("fit expand"))
bind(S .. " + ALT + SHIFT + G", "Hold the tape still on this workspace", dsp.layout("inhibit_scroll"))
bind("CTRL + ALT + Return", "Center column", dsp.layout("center"))
if K.exists(K.bin .. "/kuwai-tile-two") then
	bind(S .. " + ALT + F", "Tile two side by side", K.bin .. "/kuwai-tile-two r")
	bind(S .. " + ALT + SHIFT + F", "Tile two (left)", K.bin .. "/kuwai-tile-two l")
end

group("Workspaces")
for i = 1, 10 do
	local key, code = tostring(i % 10), "code:" .. (9 + i)
	bind(S .. " + " .. code, "Workspace " .. i, W.focus(i), { show = S .. " + " .. key })
	bind(S .. " + SHIFT + " .. code, "Move window to workspace " .. i, W.send(i, true), { show = S .. " + SHIFT + " .. key })
	bind(S .. " + ALT + " .. code, "Send window to workspace " .. i .. " (stay)", W.send(i, false), { show = S .. " + ALT + " .. key })
end
bind(S .. " + CTRL + right", "Next workspace", W.step(1))
bind(S .. " + CTRL + left", "Previous workspace", W.step(-1))
bind(S .. " + CTRL + down", "First empty workspace on this screen", W.empty())
bind(S .. " + ALT + SHIFT + L", "Next busy workspace", W.busy(1))
bind(S .. " + ALT + SHIFT + H", "Previous busy workspace", W.busy(-1))
bind(S .. " + mouse_down", "Next busy workspace", W.busy(1))
bind(S .. " + mouse_up", "Previous busy workspace", W.busy(-1))
bind(S .. " + CTRL + SHIFT + right", "Carry window to the next workspace", W.step(1, true))
bind(S .. " + CTRL + SHIFT + left", "Carry window to the previous workspace", W.step(-1, true))
if K.feature("layouts") then
	bind(S .. " + ALT + L", "Cycle layouts: scrolling, split tiles, one at a time, floating", W.layout_next(1))
	bind(S .. " + CTRL + ALT + L", "Switch scrolling and split tiles", W.toggle_tiles)
end

group("Workspaces|Scratchpad")
bind(S .. " + S", "Scratchpad", dsp.workspace.toggle_special("special"))
bind(S .. " + SHIFT + S", "Move window to scratchpad", dsp.window.move({ workspace = "special:special" }))
bind(S .. " + ALT + S", "Send window to scratchpad (stay)", dsp.window.move({ workspace = "special:special", follow = false }))
if K.feature("quake") then
	bind(S .. " + grave", "Drop-down console", W.console)
	bind(S .. " + SHIFT + grave", "Move window to the console", dsp.window.move({ workspace = "special:console" }))
end
if K.feature("minimize") then
	bind(S .. " + O", "Minimise window", W.minimize)
	bind(S .. " + SHIFT + O", "Bring back the last minimized", W.restore)
	bind(S .. " + ALT + O", "Pick a minimized window to restore", kuwai("switch-minimized"))
	bind(S .. " + CTRL + SHIFT + O", "Bring back all minimized windows", W.restore_all)
end

group("Launch")
bind(S .. " + T", "Terminal", app("terminal"))
bind(S .. " + RETURN", "Terminal", app("terminal"))
bind(S .. " + SHIFT + RETURN", "Terminal here (focused terminal's folder)", function()
	local w = hl.get_active_window()
	hl.exec_cmd(K.bin .. "/kuwai-term" .. (w and w.pid and (" " .. w.pid) or ""))
end)
local function agent(name)
	return function()
		local w = hl.get_active_window()
		hl.exec_cmd(K.bin .. "/kuwai-agent " .. name .. (w and w.pid and (" " .. w.pid) or ""))
	end
end
bind(S .. " + ALT + RETURN", "Claude here (kittymux tab in this folder)", agent("claude"))
bind(S .. " + ALT + SHIFT + RETURN", "Codex here (kittymux tab in this folder)", agent("codex"))
bind(S .. " + E", "Files", app("files"))
bind(S .. " + SHIFT + E", "Find a file (Shiori)", kuwai("kura"))
bind(S .. " + C", "Editor", app("editor"))
bind(S .. " + SHIFT + B", "Browser", app("browser"))
bind(S .. " + SHIFT + Escape", "System monitor (app)", app("monitor"))
bind(S .. " + CTRL + T", "Drop-down terminal", function()
	hl.exec_cmd(K.q(BIN .. "/kuwai-launch") .. " -- " .. (K.apps.terminal_raw or "kitty") .. " --class drop-term")
end)
bind(S .. " + ALT + T", "Floating terminal", function()
	hl.exec_cmd(K.q(BIN .. "/kuwai-launch") .. " -- " .. (K.apps.terminal_raw or "kitty") .. " --class float-term")
end)

group("Shell")
bind(S .. " + ALT + I", "Show the island's details (minimal island)", kuwai("island-peek"))
local function live(which)
	return function()
		K.live_held = K.mods_down ~= nil and next(K.mods_down) ~= nil
		hl.dispatch(kuwai("live-" .. which))
		if not K.live_held then
			hl.dispatch(kuwai("live-release"))
		end
	end
end
bind(S .. " + H", "What's live: music, agents, timers… (again: next; hold and let go: open)", live("next"))
bind(S .. " + SHIFT + H", "What's live (back)", live("prev"))
bind(S .. " + ALT + H", "Show hidden island capsules", kuwai("island-unhide"))
bind(S .. " + SHIFT + C", "Caffeine · Prevent idle sleep", kuwai("caffeine"))
bind(S .. " + CTRL + SHIFT + C", "Stay awake · Keep screen on and unlocked", kuwai("caffeine-stay"))
bind(S .. " + F10", "Kuu · Listen for commands, or stop everything", kuwai("kuu"))
bind(S .. " + A", "Launcher", kuwai("launcher"))
bind(S .. " + CTRL + SHIFT + A", "AI Assistant", kuwai("assistant"))
bind(S .. " + N", "Notifications", kuwai("center"))
bind(S .. " + CTRL + N", "Go to what needs you", kuwai("attend"))
bind(S .. " + SHIFT + N", "Agents: every pane and thread", kuwai("agents"))
bind(S .. " + CTRL + A", "Agents: go to the one that needs you", kuwai("agents-go"))
bind(S .. " + ALT + N", "Do not disturb", kuwai("dnd"))
bind(S .. " + ALT + B", "Bluetooth", kuwai("bluetooth"))
bind(S .. " + CTRL + space", "Controls: Wi-Fi, Bluetooth, sound, Do Not Disturb", kuwai("controls"))
bind(S .. " + CTRL + ALT + W", "Wi-Fi networks", kuwai("wifi"))
bind(S .. " + CTRL + Return", "Focus the island prompt, notifications or status", kuwai("island-card"))
bind(S .. " + SHIFT + BackSpace", "Dismiss the newest notification or card (keeps your window focused)", kuwai("dismiss-latest"))
bind(S .. " + SHIFT + J", "Notes", kuwai("notes"))
bind(S .. " + CTRL + J", "Quick note (jot)", kuwai("note"))
bind(S .. " + CTRL + SHIFT + J", "Remind me", kuwai("remind"))
bind(S .. " + V", "Clipboard", kuwai("clipboard"))
bind(S .. " + SHIFT + V", "Clipboard pins", kuwai("clipboard-pins"))
bind(S .. " + BACKSPACE", "Power menu", kuwai("power"))
bind(S .. " + CTRL + ALT + BackSpace", "Restart kuwai shell", K.q(BIN .. "/kuwai") .. " restart")
bind(S .. " + ALT + C", "Calendar", kuwai("calendar"))
bind(S .. " + ALT + M", "Meeting: now and past meetings", kuwai("meeting"))
bind(S .. " + CTRL + I", "Settings", kuwai("settings"))
bind(S .. " + SHIFT + T", "Themes", kuwai("themes"))
bind(S .. " + SHIFT + W", "Wallpapers", kuwai("wallpapers"))
bind(S .. " + ALT + bracketright", "Next wallpaper", BIN .. "/kuwai-wallstep still next")
bind(S .. " + ALT + bracketleft", "Previous wallpaper", BIN .. "/kuwai-wallstep still prev")
bind(S .. " + CTRL + bracketright", "Next live wallpaper", BIN .. "/kuwai-wallstep live next")
bind(S .. " + CTRL + bracketleft", "Previous live wallpaper", BIN .. "/kuwai-wallstep live prev")
bind(S .. " + CTRL + ALT + bracketright", "Next screensaver", BIN .. "/kuwai-wallstep saver next")
bind(S .. " + CTRL + ALT + bracketleft", "Previous screensaver", BIN .. "/kuwai-wallstep saver prev")
bind(S .. " + ALT + SHIFT + S", "Screensaver now", BIN .. "/kuwai screensaver start")
bind(S .. " + comma", "Emoji", kuwai("emoji"))
bind(S .. " + period", "Glyphs", kuwai("glyphs"))
bind(S .. " + ALT + SHIFT + I", "Top bar: tuck the island (Minimal ⇄ Hidden)", kuwai("island-tuck"), { locked = true })
bind(S .. " + CTRL + ALT + I", "Island: minimal ⇄ everything (workspaces, time, status)", kuwai("island-style"), { locked = true })
bind(S .. " + slash", "Keyboard shortcuts", kuwai("keys"))
bind(S .. " + CTRL + SHIFT + U", "Software Update", kuwai("updates"))
bind("CTRL + SHIFT + Escape", "System monitor", kuwai("system"))
bind(S .. " + SHIFT + slash", "Desktop mode (focus, glass, gaming…)", kuwai("modes"))
bind(S .. " + CTRL + ALT + G", "Game bar", function() hl.dispatch(dsp.event("kuwai-game-bar")) end)
bind(S .. " + ALT + G", "Game mode on/off", function()
	if _G.kuwai.game then
		if _G.kuwai.game("toggle") then return end
		if K.state.mode ~= "gaming" then return hl.dispatch(dsp.event("kuwai-game-bar")) end
	end
	_G.kuwai.mode_toggle("gaming")
end)

group("Capture")
local shot = BIN .. "/kuwai-shot "
bind(S .. " + P", "Screenshot a region (side preview)", shot .. "area")
bind(S .. " + ALT + P", "Screenshot a region (copy only)", shot .. "quick")
bind(S .. " + CTRL + P", "Screenshot a region and annotate", shot .. "annotate")
bind(S .. " + CTRL + ALT + P", "Screenshot the window you're in", shot .. "window")
bind(S .. " + SHIFT + ALT + P", "Copy the text in a region (OCR)", shot .. "ocr")
bind(S .. " + CTRL + SHIFT + P", "Screenshot this monitor", shot .. "monitor")
bind("Print", "Screenshot every monitor", shot .. "all")
bind("SHIFT + Print", "Screenshot this monitor in 3 seconds", shot .. "delay")
bind(S .. " + Print", "Screenshot a scrolling window or webpage", shot .. "scroll")
bind(S .. " + SHIFT + P", "Pick a color", BIN .. "/kuwai-uncover --leave hyprpicker -an")
bind(S .. " + SHIFT + ALT + R", "Screen recording: set up or stop", kuwai("record"))
bind(S .. " + SHIFT + ALT + space", "Screen recording: pause or resume", kuwai("record-pause"))
bind(S .. " + CTRL + ALT + R", "Record a region (again to stop)", BIN .. "/kuwai-rec toggle region")
local reaper_run = K.q(BIN .. "/kuwai-launch") .. " -- " .. K.q(BIN .. "/kuwai-reaper") .. " "
bind(S .. " + SHIFT + K", "Reaper: toggle floating capture pill", reaper_run .. "pill")
bind(S .. " + CTRL + K", "Reaper: freeze-frame screenshot & snap", reaper_run .. "shot freeze")
bind(S .. " + SHIFT + ALT + K", "Reaper: copy text from screen (OCR)", reaper_run .. "shot ocr")
bind(S .. " + CTRL + SHIFT + K", "Reaper: recent captures & pins tray", reaper_run .. "pins")
bind(S .. " + ALT + K", "Reaper: launch video & screenshot studio", reaper_run .. "studio")
do
	local runtime_dir = os.getenv("XDG_RUNTIME_DIR")
	local reaper_active = (runtime_dir and runtime_dir ~= "") and (runtime_dir .. "/reaper/recording.active") or nil
	local function reaper_is_recording()
		return reaper_active ~= nil and K.exists(reaper_active)
	end
	local function emit_click(btn)
		if not reaper_is_recording() then
			return
		end
		local p = hl.get_cursor_pos and hl.get_cursor_pos() or nil
		if p and p.x and p.y then
			hl.dispatch(hl.dsp.event(string.format("reaperclick:%s,%d,%d", btn, math.floor(p.x + 0.5), math.floor(p.y + 0.5))))
		else
			hl.dispatch(hl.dsp.event("reaperclick:" .. btn))
		end
	end
	bind("mouse:272", nil, function()
		emit_click("left")
	end, { transparent = true, ignore_mods = true, non_consuming = true })
	bind("mouse:273", nil, function()
		emit_click("right")
	end, { transparent = true, ignore_mods = true, non_consuming = true })

	local mod_keys = {
		[37] = "Ctrl",
		[105] = "Ctrl",
		[64] = "Alt",
		[50] = "Shift",
		[62] = "Shift",
		[133] = "Super",
		[134] = "Super",
	}
	local special_keys = {
		[9] = "Esc",
		[22] = "Backspace",
		[23] = "Tab",
		[36] = "Enter",
		[65] = "Space",
		[111] = "Up",
		[113] = "Left",
		[114] = "Right",
		[116] = "Down",
		[119] = "Del",
		[67] = "F1",
		[68] = "F2",
		[69] = "F3",
		[70] = "F4",
		[71] = "F5",
		[72] = "F6",
		[73] = "F7",
		[74] = "F8",
		[75] = "F9",
		[76] = "F10",
		[95] = "F11",
		[96] = "F12",
	}
	local char_keys = {
		[10] = "1", [11] = "2", [12] = "3", [13] = "4", [14] = "5",
		[15] = "6", [16] = "7", [17] = "8", [18] = "9", [19] = "0",
		[20] = "-", [21] = "=", [24] = "Q", [25] = "W", [26] = "E",
		[27] = "R", [28] = "T", [29] = "Y", [30] = "U", [31] = "I",
		[32] = "O", [33] = "P", [34] = "[", [35] = "]", [38] = "A",
		[39] = "S", [40] = "D", [41] = "F", [42] = "G", [43] = "H",
		[44] = "J", [45] = "K", [46] = "L", [47] = ";", [48] = "'",
		[49] = "`", [51] = "\\", [52] = "Z", [53] = "X", [54] = "C",
		[55] = "V", [56] = "B", [57] = "N", [58] = "M", [59] = ",",
		[60] = ".", [61] = "/",
	}
	local sensitive_classes = {
		"pinentry", "polkit", "askpass", "1password", "bitwarden",
		"keepass", "proton", "kwallet", "gcr-prompter", "gnome-keyring",
		"hyprlock", "kuwai-auth",
	}
	local sensitive_titles = {
		"password", "passphrase", "unlock", "sign in", "authenticate",
	}
	local held_codes = {}
	local function mod_active(name, now)
		for code, entry in pairs(held_codes) do
			if now - entry.at > 8 then
				held_codes[code] = nil
			elseif entry.mod == name then
				return true
			end
		end
		return false
	end
	local function is_sensitive_window()
		local w = hl.get_active_window and hl.get_active_window() or nil
		if not w then
			held_codes = {}
			return true
		end
		local cls = tostring(w.class or ""):lower()
		local title = tostring(w.title or ""):lower()
		for _, pat in ipairs(sensitive_classes) do
			if cls:find(pat, 1, true) then
				held_codes = {}
				return true
			end
		end
		for _, pat in ipairs(sensitive_titles) do
			if title:find(pat, 1, true) then
				held_codes = {}
				return true
			end
		end
		return false
	end
	if hl.on then
		hl.on("window.active", function()
			held_codes = {}
		end)
		hl.on("input.keyboard.key", function(code, _, state)
			local now = os.time()
			local m = mod_keys[code]
			if m then
				if state == 0 then
					held_codes[code] = nil
				else
					held_codes[code] = { mod = m, at = now }
				end
				return
			end
			if state ~= 1 or not reaper_is_recording() then
				return
			end
			if is_sensitive_window() then
				return
			end
			local has_cmd_mod = mod_active("Ctrl", now) or mod_active("Alt", now) or mod_active("Super", now)
			if not has_cmd_mod then
				return
			end
			local key_label = special_keys[code] or char_keys[code]
			if not key_label then
				return
			end
			local parts = {}
			for _, name in ipairs({ "Super", "Ctrl", "Alt", "Shift" }) do
				if mod_active(name, now) then
					parts[#parts + 1] = name
				end
			end
			parts[#parts + 1] = key_label
			hl.dispatch(hl.dsp.event("reaperkey:" .. table.concat(parts, " + ")))
		end)
	end
end

local function media(cmd)
	return function()
		pcall(hl.dispatch, dsp.event(K.media_event))
		hl.exec_cmd(cmd)
	end
end

local function mic_key()
	hl.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SOURCE@ " .. (K.locked() and "1" or "toggle"))
end

group("Hardware|Audio")
local SND = K.exists(K.bin .. "/kuwai-sound") and (K.bin .. "/kuwai-sound volume ") or nil
local VOL = "wpctl set-volume -l 1.0 @DEFAULT_AUDIO_SINK@ "
local lr = { locked = true, repeating = true }
local l = { locked = true }
bind("XF86AudioRaiseVolume", "Volume up", media(SND and (SND .. "up") or (VOL .. "5%+")), lr)
bind("XF86AudioLowerVolume", "Volume down", media(SND and (SND .. "down") or (VOL .. "5%-")), lr)
bind("SHIFT + XF86AudioRaiseVolume", "Volume up (fine)", media(SND and (SND .. "fine-up") or (VOL .. "2%+")), lr)
bind("SHIFT + XF86AudioLowerVolume", "Volume down (fine)", media(SND and (SND .. "fine-down") or (VOL .. "2%-")), lr)
bind("XF86AudioMute", "Mute", media(SND and (SND .. "mute") or "wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle"), l)
bind("XF86AudioMicMute", "Microphone on/off", mic_key, l)
bind("CTRL + ALT + M", "Microphone on/off", mic_key, l)

group("Hardware|Media")
bind("XF86AudioPlay", "Play / pause", media("playerctl play-pause"), l)
bind("XF86AudioPause", "Play / pause", media("playerctl play-pause"), l)
bind("XF86AudioNext", "Next track", media("playerctl next"), l)
bind("XF86AudioPrev", "Previous track", media("playerctl previous"), l)
bind(S .. " + F6", "Previous track", media("playerctl previous"), l)
bind(S .. " + F7", "Play / pause", media("playerctl play-pause"), l)
bind(S .. " + F8", "Next track", media("playerctl next"), l)
bind(S .. " + SHIFT + M", "Identify playing song (Shazam)", K.bin .. "/kuwai-shazam toggle")

group("Hardware|Brightness")
local BR = K.exists(K.bin .. "/kuwai-brightness") and (K.bin .. "/kuwai-brightness ") or nil
bind("XF86MonBrightnessUp", "Brighter", BR and (BR .. "i") or "brightnessctl -e4 -n2 set 5%+", lr)
bind("XF86MonBrightnessDown", "Dimmer", BR and (BR .. "d") or "brightnessctl -e4 -n2 set 5%-", lr)
bind("F8", "Brighter", BR and (BR .. "i") or "brightnessctl -e4 -n2 set 5%+", lr)
bind("F7", "Dimmer", BR and (BR .. "d") or "brightnessctl -e4 -n2 set 5%-", lr)
if BR then
	bind(S .. " + ALT + F7", "Brightness: this screen / all", BR .. "toggle")
end

group("Hardware")
if tostring(K.get("input.kb_layout") or ""):find(",") then
	bind(S .. " + K", "Next keyboard layout", "hyprctl switchxkblayout all next")
end

group("Zoom")
bind("ALT + SHIFT + mouse_down", "Zoom in at the cursor", A.zoom(1.15))
bind("ALT + SHIFT + mouse_up", "Zoom out", A.zoom(1 / 1.15))
bind("ALT + SHIFT + mouse:274", "Reset zoom", A.zoom(0))
bind(S .. " + ALT + equal", "Zoom in at the cursor", A.zoom(1.25), rep)
bind(S .. " + ALT + minus", "Zoom out", A.zoom(0.8), rep)
bind(S .. " + F5", "Screen reader on or off", BIN .. "/kuwai-reader toggle --notify", { locked = true })

group(nil)
