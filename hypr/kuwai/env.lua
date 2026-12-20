local K = require("kuwai.core")

local set = hl.env

set("XDG_CURRENT_DESKTOP", "Hyprland")
set("XDG_SESSION_TYPE", "wayland")
set("XDG_SESSION_DESKTOP", "Hyprland")
require("kuwai.locale").apply(set, os.getenv, K.read, K.config_home)

set("GDK_BACKEND", "wayland,x11,*")
set("QT_QPA_PLATFORM", "wayland;xcb")
set("SDL_VIDEODRIVER", "wayland,x11")
set("CLUTTER_BACKEND", "wayland")
set("ELECTRON_OZONE_PLATFORM_HINT", "auto")
set("MOZ_ENABLE_WAYLAND", "1")
set("MESA_SHADER_CACHE_MAX_SIZE", "12G")
set("QT_AUTO_SCREEN_SCALE_FACTOR", "1")
set("QT_WAYLAND_DISABLE_WINDOWDECORATION", "1")
local qt_theme = K.state["qt_theme"] or (K.has("qt6ct") and "qt6ct") or (K.has("qt5ct") and "qt5ct") or nil
if qt_theme then
	set("QT_QPA_PLATFORMTHEME", qt_theme)
end
set("GDK_SCALE", "1")
if K.state["a11y"] == "1" then
	set("ACCESSIBILITY_ENABLED", "1")
	set("QT_LINUX_ACCESSIBILITY_ALWAYS_ON", "1")
end

local default_cursor = (K.exists(K.data_home .. "/icons/macOS/index.theme") or K.exists("/usr/share/icons/macOS/index.theme")) and "macOS" or "Adwaita"
local cursor_theme = K.state["cursor_theme"] or default_cursor
local cursor_size = K.state["cursor_size"] or "24"
set("XCURSOR_THEME", cursor_theme)
set("XCURSOR_SIZE", cursor_size)
set("HYPRCURSOR_THEME", cursor_theme)
set("HYPRCURSOR_SIZE", cursor_size)
K.cursor = { theme = cursor_theme, size = cursor_size }

local function is_socket(path)
	local probe = io.popen("test -S " .. K.q(path) .. " && echo yes")
	if not probe then return false end
	local found = probe:read("*l")
	probe:close()
	return found == "yes"
end

local ssh_sock = require("kuwai.sshagent").socket(
	K.state["ssh_agent"],
	K.home,
	K.runtime,
	is_socket,
	K.exists("/usr/lib/systemd/user/gcr-ssh-agent.socket")
)
if ssh_sock then
	set("SSH_AUTH_SOCK", ssh_sock)
end

set("HYPRLAND_CONFIG", K.user_dir .. "/hyprland.lua")

local path = os.getenv("PATH") or "/usr/local/bin:/usr/bin"
local seen, parts = {}, {}
local function add(dir, front)
	if dir and dir ~= "" and not seen[dir] then
		seen[dir] = true
		if front then
			table.insert(parts, 1, dir)
		else
			parts[#parts + 1] = dir
		end
	end
end
local others = {}
if K.platform == "omarchy" then
	add(K.bin .. "/compat")
	add(K.data_home .. "/kuwai/bin/compat")
end
for _, root in ipairs({ K.home .. "/Projects/rice", K.home .. "/Projects/kuwai", (os.getenv("XDG_DATA_HOME") or (K.home .. "/.local/share")) .. "/kuwai" }) do
	others[root .. "/bin"] = true
	others[root .. "/bin/compat"] = true
end
for dir in path:gmatch("[^:]+") do
	if not (others[dir] and dir ~= K.bin) then
		add(dir)
	end
end
add(K.home .. "/.local/bin", true)
add(K.bin, true)
add(K.bin .. "/compat")
if K.hyde then
	add(K.hyde_lib)
end
set("PATH", table.concat(parts, ":"))

set("KUWAI_ROOT", K.root)
