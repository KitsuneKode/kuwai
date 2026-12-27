local K = require("kuwai.core")

local dsp = hl.dsp
local R = {}

local function internal(m)
	local n = m and m.name or ""
	return n:match("^eDP") ~= nil or n:match("^LVDS") ~= nil or n:match("^DSI") ~= nil
end

local function external(m)
	local name = m and m.name or ""
	return name ~= "" and not internal(m) and not name:match("^FALLBACK") and not name:match("^HEADLESS") and not name:match("^Virtual")
end

local auto_panel = nil
local function resolve_panel()
	if K.panel then
		return K.panel
	end
	for _, m in ipairs(hl.get_monitors() or {}) do
		if internal(m) then
			local mode = (m.width and m.height and m.refresh_rate and m.refresh_rate > 0)
				and ("%dx%d@%d"):format(m.width, m.height, math.floor(m.refresh_rate + 0.5)) or "preferred"
			local pos = (m.x ~= nil and m.y ~= nil) and ("%dx%d"):format(m.x, m.y) or "auto"
			auto_panel = { output = m.name, mode = mode, position = pos, scale = m.scale or "auto" }
			return auto_panel
		end
	end
	return auto_panel
end

local function externals()
	local n = 0
	for _, m in ipairs(hl.get_monitors() or {}) do
		if external(m) then
			n = n + 1
		end
	end
	return n
end

local LOCK = K.bin .. "/kuwai lock"
local SLEEP = "systemctl sleep || systemctl suspend"
local lid_recheck = 0

function R.lid_closed()
	for _, path in ipairs((K.gpu or {}).lids or {}) do
		local s = K.read(path)
		if s then
			return s:match("closed") ~= nil
		end
	end
	return false
end

local function wired_externals()
	local n = 0
	for _, c in ipairs((K.gpu or {}).cards or {}) do
		for _, o in ipairs(c.outputs or {}) do
			if external({ name = o }) then
				n = n + 1
			end
		end
	end
	return n
end

local function panel_off()
	local panel = resolve_panel()
	if not panel then
		return
	end
	local spec = {}
	for k, v in pairs(panel) do
		spec[k] = v
	end
	spec.disabled = true
	pcall(hl.monitor, spec)
end

function R.clamshell_at_load()
	if K.feature("clamshell") and resolve_panel() and R.lid_closed() and wired_externals() > 0 then
		panel_off()
		return true
	end
	return false
end

if K.feature("clamshell") then
	K.bind("switch:on:Lid Switch", "", function()
		if externals() > 0 and resolve_panel() then
			panel_off()
		else
			hl.exec_cmd(LOCK)
		end
	end, { locked = true })
	K.bind("switch:off:Lid Switch", "", function()
		local panel = resolve_panel()
		if panel then
			pcall(hl.monitor, panel)
		end
	end, { locked = true })
else
	K.bind("switch:on:Lid Switch", "", function()
		hl.exec_cmd(LOCK)
		if externals() > 0 then
			hl.exec_cmd(SLEEP)
		end
	end, { locked = true })
	K.bind("switch:off:Lid Switch", "", function()
		local panel = resolve_panel()
		if panel then
			pcall(hl.monitor, panel)
		end
	end, { locked = true })
end

hl.on("monitor.added", function(m)
	if external(m) and K.feature("clamshell") and resolve_panel() and R.lid_closed() then
		lid_recheck = lid_recheck + 1
		panel_off()
	end
	local g = K.gpu or {}
	if not external(m) or not g.nvidia or g.mode ~= "auto" then
		return
	end
	if (g.primary == "intel" or g.primary == "amd") and g.nvidia.n then
		local status = "/sys/class/drm/card" .. g.nvidia.n .. "-" .. m.name .. "/status"
		local state = K.read_line("/sys/class/drm/card" .. g.nvidia.n .. "/device/power/runtime_status")
		if state ~= "suspended" and state ~= "suspending" and m.name:match("^[%w%-]+$") and K.read_line(status) == "connected" then
			K.notify("This display is connected to NVIDIA. Log out and back in to use NVIDIA for rendering.", 9000, "info", "graphics-card")
		end
	end
end)

hl.on("monitor.removed", function()
	if K.feature("clamshell") and not K.shutting_down and externals() == 0 and resolve_panel() and R.lid_closed() then
		lid_recheck = lid_recheck + 1
		local mine = lid_recheck
		hl.timer(function()
			local panel = resolve_panel()
			if mine == lid_recheck and not K.shutting_down and externals() == 0 and panel and R.lid_closed() then
				pcall(hl.monitor, panel)
				hl.exec_cmd(LOCK)
			end
		end, { timeout = 3000, type = "oneshot" })
	end
	local g = K.gpu or {}
	if g.primary == "nvidia" and g.igpu and g.mode == "auto" and externals() == 0 and resolve_panel() then
		K.notify("NVIDIA is still drawing the laptop screen. Log out and back in to switch to integrated graphics.", 9000, "info", "graphics-card")
	end
end)

local SNAP = K.state_dir .. "/session"
local SKIP = {
	"^xdg%-desktop%-portal", "polkit", "pinentry", "gcr%-prompter", "^hyprland%-", "^kuwai%-", "^kuwai%-",
	"^steam_app_", "^gamescope", "xwaylandvideobridge", "^org%.kde%.polkit", "^$",
}

local function skip(cls)
	for _, p in ipairs(SKIP) do
		if cls:find(p) then
			return true
		end
	end
	return false
end

local function cmdline(pid)
	local s = K.read("/proc/" .. tostring(pid) .. "/cmdline")
	if not s or s == "" then
		return nil
	end
	local parts = {}
	for arg in s:gmatch("([^%z]+)") do
		if arg:find("[\t\n\r]") then
			return nil
		end
		parts[#parts + 1] = K.q(arg)
	end
	return table.concat(parts, " ")
end

function R.save(keep_if_empty)
	if os.time() < (R.held or 0) then
		return 0
	end
	local lines, seen = {}, {}
	for _, w in ipairs(hl.get_windows() or {}) do
		local cls = (w.class or ""):lower()
		local ws = w.workspace
		if cls:match("^[%w%._%-]+$") and not skip(cls) and ws and ws.id and ws.id > 0 and not seen[cls] then
			local cmd = cmdline(w.pid)
			if cmd then
				seen[cls] = true
				local at, sz, m = w.at or {}, w.size or {}, w.monitor or {}
				lines[#lines + 1] = table.concat({
					ws.id,
					w.floating and 1 or 0,
					math.floor((at.x or 0) - (m.x or 0)) .. "," .. math.floor((at.y or 0) - (m.y or 0)),
					math.floor(sz.x or 0) .. "," .. math.floor(sz.y or 0),
					cls,
					cmd,
				}, "\t")
			end
		end
	end
	if #lines == 0 then
		if not keep_if_empty then
			os.remove(SNAP)
		end
		return 0
	end
	local pid = (K.read_line("/proc/self/stat") or ""):match("^%d+")
	if not pid then
		return 0
	end
	local tmp = SNAP .. "." .. pid .. ".new"
	local removed, _, errno = os.remove(tmp)
	if not removed and errno ~= 2 then
		return 0
	end
	os.execute("umask 077; set -C; : > " .. K.q(tmp))
	local f = io.open(tmp, "r+")
	if not f then
		return 0
	end
	local ok = f:write("# kuwai session ", os.date("%Y-%m-%d %H:%M"), "\n", table.concat(lines, "\n"), "\n")
	if not f:close() or not ok or not os.rename(tmp, SNAP) then
		os.remove(tmp)
		return 0
	end
	return #lines
end

function R.restore()
	local h = io.popen("stat -c '%a %u' " .. K.q(SNAP) .. " 2>/dev/null; id -u")
	local out = h and h:read("*a") or ""
	if h then
		h:close()
	end
	local mode, owner, me = out:match("^(%d+) (%d+)%s+(%d+)")
	local m = tonumber(mode or "", 8)
	if not m or owner ~= me or (m % 64) ~= 0 then
		K.notify("Last session’s apps weren’t reopened — another account can change the saved list", 6000, "error")
		return "unsafe snapshot"
	end
	local s = K.read(SNAP)
	if not s then
		return "no saved session"
	end
	local running = {}
	for _, w in ipairs(hl.get_windows() or {}) do
		running[(w.class or ""):lower()] = true
	end
	local n = 0
	for line in s:gmatch("[^\n]+") do
		local ws, fl, pos, size, cls, cmd = line:match("^(%-?%d+)\t(%d)\t([^\t]*)\t([^\t]*)\t([^\t]*)\t(.+)$")
		if ws and cls:match("^[%w%._%-]+$") and not running[cls] then
			local rules = { workspace = ws .. " silent" }
			if fl == "1" then
				local x, y = pos:match("(%-?%d+),(%-?%d+)")
				local w, h = size:match("(%d+),(%d+)")
				rules.float = true
				if w and tonumber(w) > 50 then
					rules.size = w .. " " .. h
				end
				if x then
					rules.move = x .. " " .. y
				end
			end
			hl.exec_cmd(cmd, rules)
			n = n + 1
		end
	end
	K.notify(n > 0 and ("Restoring " .. n .. " apps to their workspaces") or "Everything from the last session is already open", 2500, "ok", "arrow-counter-clockwise")
	return n
end

_G.kuwai = _G.kuwai or {}
kuwai.session_save = R.save

function kuwai.session_leave()
	local windows = hl.get_windows() or {}
	if K.feature("session_restore") then
		R.save(true)
	end
	R.held = os.time() + 900
	for _, w in ipairs(windows) do
		if w.address and not (w.class or ""):find("^kuwai%-") then
			pcall(hl.dispatch, hl.dsp.window.close({ window = "address:" .. w.address }))
		end
	end
	return hl.dsp.no_op()
end

function kuwai.session_stay()
	R.held = 0
	return hl.dsp.no_op()
end

kuwai.session_restore = R.restore

if K.feature("session_restore") then
	K.defer(function()
		if K.exists(SNAP) then
			hl.exec_cmd("chmod 600 " .. K.q(SNAP))
		end
		hl.timer(function()
			R.save()
		end, { timeout = 300000, type = "repeat" })
	end)
	hl.on("hyprland.shutdown", function()
		R.save(true)
	end)
	hl.on("hyprland.start", function()
		hl.timer(function()
			if K.exists(SNAP) and #(hl.get_windows() or {}) <= 2 then
				hl.exec_cmd(K.bin .. "/kuwai session offer")
			end
		end, { timeout = 8000, type = "oneshot" })
	end)
end

K.battery = K.battery or { low = 10, critical = 4, critical_action = "suspend" }

function R.critical_command(action)
	if action == "hibernate" then
		return "systemctl hibernate || systemctl suspend"
	end
	return "systemctl suspend"
end

function R.critical_verb(action)
	return action == "hibernate" and "hibernate (or sleep, if it can’t)" or "sleep"
end

local BAT
for _, b in ipairs((K.gpu or {}).batteries or {}) do
	if K.read_line(b .. "/capacity") then
		BAT = b
		break
	end
end

if K.feature("battery_guard") and BAT then
	local warned, pending = false, false
	local function check()
		local cap = tonumber(K.read_line(BAT .. "/capacity") or "")
		local discharging = K.read_line(BAT .. "/status") == "Discharging"
		if not cap then
			return
		end
		if not discharging then
			warned, pending = false, false
			return
		end
		if cap <= K.battery.critical and not pending then
			pending = true
			R.save()
			hl.exec_cmd(K.bin .. "/kuwai-notify -u critical -a kuwai -i battery-empty 'Battery " .. cap .. "% — saving your session' 'Plug in within 30 seconds, or the laptop will " .. R.critical_verb(K.battery.critical_action) .. ".'")
			if K.exists(K.bin .. "/kuwai-hook") then
				local hook = K.q and K.q(K.bin .. "/kuwai-hook") or (K.bin .. "/kuwai-hook")
				hl.exec_cmd(hook .. " run battery-low KUWAI_BATTERY_PCT=" .. tostring(cap) .. " KUWAI_BATTERY_LEVEL=critical")
			end
			hl.timer(function()
				pending = false
				if K.read_line(BAT .. "/status") == "Discharging" and (tonumber(K.read_line(BAT .. "/capacity")) or 100) <= K.battery.critical then
					hl.exec_cmd(R.critical_command(K.battery.critical_action))
				end
			end, { timeout = 30000, type = "oneshot" })
		elseif cap <= K.battery.low and not warned then
			warned = true
			hl.exec_cmd(K.bin .. "/kuwai-notify -u critical -a kuwai -i battery-caution 'Battery " .. cap .. "%' 'Plug in soon. At " .. K.battery.critical .. "% kuwai saves your session and puts the laptop to " .. (K.battery.critical_action == "hibernate" and "hibernate" or "sleep") .. ".'")
			if K.exists(K.bin .. "/kuwai-hook") then
				local hook = K.q and K.q(K.bin .. "/kuwai-hook") or (K.bin .. "/kuwai-hook")
				hl.exec_cmd(hook .. " run battery-low KUWAI_BATTERY_PCT=" .. tostring(cap) .. " KUWAI_BATTERY_LEVEL=low")
			end
		end
	end
	K.defer(function()
		hl.timer(check, { timeout = 60000, type = "repeat" })
		check()
	end)
end

return R
