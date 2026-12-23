local K = require("kuwai.core")

local dsp = hl.dsp

K.privacy = K.privacy
	or {
		windows = "^(Bitwarden|bitwarden|org\\.keepassxc\\.KeePassXC|1Password|pinentry-.*|gcr-prompter|org\\.telegram\\.desktop|vesktop|discord|com\\.rtosta\\.zapzap|signal|Signal)$",
		layers = "^(kuwai-notifs|kuwai-center|kuwai-island|kuwai-islandbar|kuwai-assistant|kuwai\\.voxtarget|notifications|swaync-notification-window|swaync-control-center)$",
	}

function kuwai.privacy_resync()
	K.set_state("sharing", "0")
	hl.exec_cmd(K.bin .. "/kuwai notifs mute-off")
	return hl.dsp.no_op()
end
kuwai.privacy_clear = kuwai.privacy_resync
function kuwai.share_stream()
	return hl.dsp.no_op()
end
kuwai.capture_hold, kuwai.capture_reset = kuwai.share_stream, kuwai.share_stream

if K.feature("screenshare_privacy") then
	local _, wr = pcall(hl.window_rule, { name = "privacy-windows", match = { class = K.privacy.windows }, no_screen_share = true, enabled = false })
	local _, lr = pcall(hl.layer_rule, { name = "privacy-layers", match = { namespace = K.privacy.layers }, no_screen_share = true, enabled = false })
	local function privacy(on)
		for _, r in ipairs({ wr, lr }) do
			if type(r) == "userdata" or type(r) == "table" then
				pcall(function()
					r:set_enabled(on)
				end)
			end
		end
	end
	local session = os.getenv("HYPRLAND_INSTANCE_SIGNATURE") or ""
	local kept_n = tonumber(((K.state.shares or ""):match("^" .. session:gsub("%p", "%%%0") .. ":(%d+)$")) or "") or 0
	local stream = K.state.share_stream == session
	local shares, engaged = kept_n, (kept_n > 0 or stream) and K.state.sharing == "1"
	local function keep_count()
		K.set_state("shares", session .. ":" .. shares)
	end
	privacy(shares > 0 or stream)
	K.set_state("sharing", engaged and "1" or "0")

	local ALLOWED_SLOTS = { overview = true, switcher = true, shell = true }
	local HOLD_TTL = 15
	local slots = {}
	local function shell_alive()
		if type(K.shell_alive) == "function" then
			return not not K.shell_alive()
		end
		local pid = tostring(K.state.shell_pid or "")
		if not pid:match("^%d+$") and type(K.read_line) == "function" and type(K.runtime) == "string" then
			pid = tostring(K.read_line(K.runtime .. "/kuwai/shell.pid") or "")
		end
		if not pid:match("^%d+$") then
			return false
		end
		local f = io.open("/proc/" .. pid .. "/cmdline", "rb")
		if not f then
			return false
		end
		local cmd = f:read(256) or ""
		f:close()
		return cmd:find("quickshell", 1, true) ~= nil or cmd:find("/qs\0", 1, true) ~= nil or cmd:sub(1, 3) == "qs\0"
	end
	local function held_count()
		if not shell_alive() then
			slots = {}
			return 0
		end
		local now, n = os.time(), 0
		for k, exp in pairs(slots) do
			if now < exp then
				n = n + 1
			else
				slots[k] = nil
			end
		end
		return math.min(2, n)
	end
	function kuwai.capture_reset()
		slots = {}
		if shares > 0 then
			privacy(true)
		end
		return hl.dsp.no_op()
	end
	function kuwai.capture_hold(on, source)
		local tag = type(source) == "string" and source or "shell"
		if not ALLOWED_SLOTS[tag] then
			return hl.dsp.no_op()
		end
		if on then
			if shell_alive() then
				slots[tag] = os.time() + HOLD_TTL
			end
		else
			slots[tag] = nil
			if stream or shares > held_count() then
				privacy(true)
			end
		end
		return hl.dsp.no_op()
	end
	local LINGER, RESTARTS, RESTART_SPAN = 60, 4, 6
	local run, picking, over = 0, 0, stream
	local quiet_until, starts = 0, {}
	local function engage()
		if engaged then
			return
		end
		engaged = true
		run = run + 1
		privacy(true)
		K.set_state("sharing", "1")
		hl.exec_cmd(K.bin .. "/kuwai notifs mute-on")
		if os.time() >= quiet_until then
			K.notify("Sharing your screen — notifications muted, private apps hidden", 3000, "info")
		end
	end
	local function unmute()
		if engaged then
			engaged = false
			K.set_state("sharing", "0")
			hl.exec_cmd(K.bin .. "/kuwai notifs mute-off")
		end
	end
	local function release()
		if stream or picking > 0 or shares > held_count() then
			return
		end
		run = run + 1
		unmute()
		privacy(false)
	end
	local function settle(seconds)
		run = run + 1
		local mine = run
		hl.timer(function()
			if run == mine and shares == 0 then
				release()
			end
		end, { timeout = seconds * 1000, type = "oneshot" })
	end
	local function restarted()
		local now, kept = os.time(), {}
		for _, at in ipairs(starts) do
			if now - at < RESTART_SPAN then
				kept[#kept + 1] = at
			end
		end
		kept[#kept + 1] = now
		starts = kept
		return #kept >= RESTARTS
	end
	function kuwai.share_stream(on)
		if on and not stream then
			stream, over = true, true
			K.set_state("share_stream", session)
			engage()
		elseif not on and stream then
			stream = false
			K.set_state("share_stream", nil)
			if shares == 0 then
				over = false
				release()
			end
		end
		return hl.dsp.no_op()
	end
	local function picker(w)
		return w and (w.class or "") == "hyprland-share-picker"
	end
	hl.on("window.open_early", function(w)
		if picker(w) then
			picking = picking + 1
			privacy(true)
		end
	end)
	hl.on("window.close", function(w)
		if picker(w) and picking > 0 then
			hl.timer(function()
				picking = math.max(0, picking - 1)
				if shares == 0 and not engaged then
					release()
				end
			end, { timeout = 10000, type = "oneshot" })
		end
	end)
	local function check(mine)
		if shares == 0 or run ~= mine or engaged then
			return
		end
		if shares <= held_count() then
			hl.timer(function()
				check(mine)
			end, { timeout = 1000, type = "oneshot" })
			return
		end
		engage()
	end
	function kuwai.privacy_resync()
		K.set_state("sharing", engaged and "1" or "0")
		hl.exec_cmd(K.bin .. "/kuwai notifs " .. (engaged and "mute-on" or "mute-off"))
		return hl.dsp.no_op()
	end
	function kuwai.privacy_clear(force)
		if not force and (stream or shares > 0) then
			privacy(true)
			return hl.dsp.no_op()
		end
		shares, stream, picking, over = 0, false, 0, false
		K.set_state("share_stream", nil)
		engaged = false
		run = run + 1
		keep_count()
		privacy(false)
		K.set_state("sharing", "0")
		hl.exec_cmd(K.bin .. "/kuwai notifs mute-off")
		return hl.dsp.no_op()
	end
	hl.on("screenshare.state", function(active)
		if active then
			if shares == 0 then
				run = run + 1
			end
			shares = shares + 1
			keep_count()
			if shares <= held_count() then
				return
			end
			privacy(true)
			if held_count() == 0 and restarted() then
				return engage()
			end
			local mine = run
			hl.timer(function()
				check(mine)
			end, { timeout = 2500, type = "oneshot" })
			return
		end
		shares = math.max(0, shares - 1)
		keep_count()
		if shares > 0 or stream then
			return
		end
		if engaged and not over then
			quiet_until = os.time() + LINGER
			unmute()
			settle(LINGER)
		elseif os.time() < quiet_until then
			settle(quiet_until - os.time())
		else
			release()
		end
		over = false
	end)
end

if K.feature("persistent_size") then
	pcall(hl.window_rule, { name = "remember-float-size", match = { float = true }, persistent_size = true })
end

K.config({
	decoration = {
		wobble = {
			enabled = K.feature("wobble"),
			intensity = 0.15,
			stiffness = 260,
			damping = 16,
		},
	},
})
pcall(hl.window_rule, { name = "no-wobble-games", match = { content = "game" }, no_wobble = true })

local AC
for _, name in ipairs({ "ACAD", "AC", "AC0", "ADP0", "ADP1", "ACAD0" }) do
	if K.read_line("/sys/class/power_supply/" .. name .. "/online") then
		AC = "/sys/class/power_supply/" .. name .. "/online"
		break
	end
end

function K.ac_online()
	if not AC then
		return nil
	end
	return K.read_line(AC) == "1"
end

if K.feature("auto_battery") and AC then
	local function check()
		local online = K.read_line(AC) == "1"
		local last = K.state["ac_last"]
		local now = online and "1" or "0"
		if last == now then
			return
		end
		K.set_state("ac_last", now)
		local mode = K.state["mode"] or "focus"
		local mode_target
		if not online and mode ~= "battery" and mode ~= "gaming" then
			mode_target = "battery"
		elseif online and mode == "battery" and K.state["mode_before_battery"] then
			mode_target = K.state["mode_before_battery"]
		end
		local display_changed = false
		if K.feature("auto_display") and K.display and K.display.sync_battery then
			display_changed = K.display.sync_battery(mode_target ~= nil)
		elseif K.feature("auto_display") and K.display and K.display.reconcile then
			K.display.reconcile()
		elseif K.feature("auto_display") and K.state["display_auto"] ~= "accurate" then
			local want = (not online) and "battery" or nil
			if K.state["display_auto"] ~= want then
				K.set_state("display_auto", want)
				K.set_state("display_why", want and "On battery" or nil)
				display_changed = true
			end
		end
		if not online and mode_target == "battery" then
			K.set_state("mode_before_battery", mode)
			kuwai.mode("battery")
		elseif online and mode_target then
			K.set_state("mode_before_battery", nil)
			kuwai.mode(mode_target)
		elseif display_changed and not (K.display and K.display.sync_battery) then
			hl.dispatch(dsp.reload_config())
		end
	end
	K.defer(function()
		hl.timer(check, { timeout = 15000, type = "repeat" })
		check()
	end)
end

K.night = K.night or { warm = 4200, start = 20, stop = 6 }

local function sun_hours(lat, lon, t)
	t = t or os.time()
	local rad, deg = math.pi / 180, 180 / math.pi
	local N = os.date("*t", t).yday
	local lng = lon / 15
	local function calc(rising)
		local tt = N + (((rising and 6 or 18) - lng) / 24)
		local M = 0.9856 * tt - 3.289
		local L = (M + 1.916 * math.sin(M * rad) + 0.020 * math.sin(2 * M * rad) + 282.634) % 360
		local RA = (math.atan(0.91764 * math.tan(L * rad)) * deg) % 360
		RA = (RA + (math.floor(L / 90) * 90 - math.floor(RA / 90) * 90)) / 15
		local sinDec = 0.39782 * math.sin(L * rad)
		local cosDec = math.cos(math.asin(sinDec))
		local cosH = (math.cos(90.833 * rad) - sinDec * math.sin(lat * rad)) / (cosDec * math.cos(lat * rad))
		if cosH > 1 or cosH < -1 then
			return nil
		end
		local H = (rising and (360 - math.acos(cosH) * deg) or (math.acos(cosH) * deg)) / 15
		local T = H + RA - 0.06571 * tt - 6.622
		return (T - lng) % 24
	end
	local offset = (os.time(os.date("*t", t)) - os.time(os.date("!*t", t))) / 3600
	local r, s = calc(true), calc(false)
	return r and (r + offset) % 24, s and (s + offset) % 24
end
K.sun_hours = sun_hours

local function sun_date_key(t, previous)
	local d = os.date("*t", t)
	if previous then
		d.day = d.day - 1
		d.hour = 12
		d.isdst = nil
		d = os.date("*t", os.time(d))
	end
	return string.format("%04d-%02d-%02d", d.year, d.month, d.day)
end

local function sun_phase(t)
	local now = os.date("*t", t)
	local h = (now.hour or 0) + (now.min or 0) / 60 + (now.sec or 0) / 3600
	local rise, set
	if K.night.lat and K.night.lon then
		rise, set = K.sun_hours(K.night.lat, K.night.lon, t)
	else
		set = tonumber(K.night.start) or 20
		rise = tonumber(K.night.stop) or 6
	end
	local night = rise and set and (set > rise and (h >= set or h < rise) or set < rise and h >= set and h < rise)
	return night and "night" or "day", rise, set, h
end
K.sun_phase = sun_phase

local function sun_schedule(t)
	t = t or os.time()
	local phase, rise, set, h = sun_phase(t)
	local previous = rise and set and (set > rise and phase == "night" and h < rise
		or set < rise and phase == "day" and h < set)
	return { phase = phase, rise = rise, set = set, boundary = sun_date_key(t, previous) .. ":" .. phase }
end
K.sun_schedule = sun_schedule

function kuwai.sun_schedule(t)
	local s = sun_schedule(t)
	local jstr = K.json_str or function(v)
		return '"' .. tostring(v):gsub('\\', '\\\\'):gsub('"', '\\"') .. '"'
	end
	return string.format(
		'{"phase":%s,"rise":%s,"set":%s,"boundary":%s}',
		jstr(s.phase),
		s.rise and string.format("%.4f", s.rise) or "null",
		s.set and string.format("%.4f", s.set) or "null",
		jstr(s.boundary)
	)
end

K.dim = { floor = 55, ceil = 95, default = 75, neutral = 6500 }

local function dim_gamma()
	local setting = K.setting or function() end
	if setting("screenDim") ~= true then
		return nil
	end
	local n = tonumber(setting("screenDimLevel"))
	n = n and math.floor(n + 0.5) or K.dim.default
	return math.max(K.dim.floor, math.min(K.dim.ceil, n))
end

function K.day_light()
	local n = dim_gamma()
	if not n then
		return K.night_off
	end
	return ("hyprctl hyprsunset temperature %d; hyprctl hyprsunset gamma %d"):format(K.dim.neutral, n)
end

function K.night_light()
	local cmd = "hyprctl hyprsunset temperature " .. K.night.warm
	local n = dim_gamma()
	return n and (cmd .. "; hyprctl hyprsunset gamma " .. n) or cmd
end

function K.light_held()
	local d = K.display
	if not d then
		return false
	end
	if d.holds_light then
		return d.holds_light() == true
	end
	return d.current and d.current() == "accurate" or false
end

if K.feature("night_light") then
	local function phase()
		return K.sun_phase()
	end
	local function apply(p)
		if K.light_held() then
			hl.exec_cmd(K.night_off)
		elseif p == "night" then
			hl.exec_cmd(K.night_light())
		else
			hl.exec_cmd(K.day_light())
		end
	end
	function K.night_sync()
		local p = phase()
		K.set_state("night_phase", p)
		apply(p)
	end
	hl.on("hyprland.start", function()
		hl.exec_cmd("systemctl --user start hyprsunset.service")
		local p = phase()
		K.set_state("night_phase", p)
		hl.timer(function()
			apply(p)
		end, { timeout = 3000, type = "oneshot" })
	end)
	K.defer(function()
		hl.timer(function()
			local p = phase()
			if p ~= K.state["night_phase"] then
				K.set_state("night_phase", p)
				apply(p)
			end
		end, { timeout = 60000, type = "repeat" })
	end)
end

local last_key = 0
hl.on("input.keyboard.key", function()
	last_key = os.time()
end)
function kuwai.where()
	local p = hl.get_cursor_pos()
	local focused = hl.get_active_monitor()
	local pointer
	for _, m in ipairs(hl.get_monitors() or {}) do
		local rot = (m.transform or 0) % 2 == 1
		local pw = rot and m.height or m.width
		local ph = rot and m.width or m.height
		local w, h = pw / (m.scale or 1), ph / (m.scale or 1)
		if p and p.x >= m.x and p.y >= m.y and p.x < m.x + w and p.y < m.y + h then
			pointer = m.name
		end
	end
	local f = focused and focused.name or ""
	pointer = pointer or f
	local typing = os.time() - last_key <= 5
	local looking = (pointer == f or not typing) and pointer or f
	return string.format('{"looking":%s,"pointer":%s,"focused":%s,"typing":%s}',
		K.json_str(looking), K.json_str(pointer), K.json_str(f), typing and "true" or "false")
end

if K.feature("hold_super") then
	local SUPER = { [133] = true, [134] = true }
	local token, opened, held, chord, pos = 0, false, false, false, nil
	hl.on("input.keyboard.key", function(code, _, state)
		if SUPER[code] then
			if state == 1 then
				held, opened, chord = true, false, false
				token = token + 1
				local mine = token
				pos = hl.get_cursor_pos()
				hl.timer(function()
					local p = hl.get_cursor_pos()
					local still = pos and p and math.abs(p.x - pos.x) + math.abs(p.y - pos.y) < 8
					if mine == token and held and still then
						opened = true
						hl.dispatch(dsp.global("kuwai:keys-open"))
					end
				end, { timeout = 900, type = "oneshot" })
			elseif state == 0 and held then
				held = false
				token = token + 1
				local tapped = not opened and not chord
				local fired = opened and chord
				opened = false
				if tapped or fired then
					hl.dispatch(dsp.global("kuwai:keys-close"))
				end
			end
		elseif state == 1 then
			token = token + 1
			if held then
				chord = true
			end
		end
	end)
end

if K.feature("island_switcher") then
	local HELD = {
		alt = { [64] = true, [108] = true },
		ctrl = { [37] = true, [105] = true, [133] = true, [134] = true },
		super = { [133] = true, [134] = true },
	}
	hl.on("input.keyboard.key", function(code, _, state)
		local held = K.alt_switch and HELD[K.alt_switch]
		if state == 0 and held and held[code] then
			K.alt_switch = false
			hl.dispatch(dsp.global("kuwai:switch-commit"))
		end
	end)
end

do
	local MOD = { [37] = true, [105] = true, [64] = true, [108] = true, [133] = true, [134] = true }
	K.mods_down = {}
	hl.on("input.keyboard.key", function(code, _, state)
		if not MOD[code] then
			return
		end
		K.mods_down[code] = state ~= 0 or nil
		if state == 0 and K.live_held then
			K.live_held = false
			hl.dispatch(dsp.global("kuwai:live-release"))
		end
	end)
end
