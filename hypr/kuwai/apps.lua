local K = require("kuwai.core")

local function pick(...)
	for _, c in ipairs({ ... }) do
		local bin = c:match("^(%S+)")
		if bin == "prime-run" then
			bin = c:match("^%S+%s+(%S+)")
		end
		if bin and K.has(bin) then
			return c
		end
	end
	return nil
end

K.apps = {
	terminal = pick("kitty", "ghostty", "foot", "alacritty", "wezterm"),
	terminal_raw = pick("kitty", "ghostty", "foot", "alacritty"),
	files = pick("luciole", "dolphin", "nautilus", "thunar", "nemo"),
	editor = pick("zeditor", "code", "codium", "cursor"),
	browser = pick("zen-browser", "firefox", "google-chrome-stable", "chromium", "brave"),
	monitor = pick(
		"missioncenter",
		"/var/lib/flatpak/exports/bin/io.missioncenter.MissionCenter",
		K.home .. "/.local/share/flatpak/exports/bin/io.missioncenter.MissionCenter"
	)
		or (K.has("kitty") and K.has("btop") and "kitty --class kuwai-monitor -e btop")
		or pick("gnome-system-monitor", "plasma-systemmonitor"),
}

return K.apps
