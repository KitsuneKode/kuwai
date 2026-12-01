local K = require("kuwai.core")

local A = {}

local function sel(w)
	return "address:" .. w.address
end

local function dsp(d)
	return hl.dispatch(d)
end

function A.usable(m)
	local s = m.scale or 1
	local w, h = math.floor(m.width / s), math.floor(m.height / s)
	local r = m.reserved or {}
	local top, bot = r.top or 0, r.bottom or 0
	local left, right = r.left or 0, r.right or 0
	return {
		x = m.x + left,
		y = m.y + top,
		w = w - left - right,
		h = h - top - bot,
		mx = m.x,
		my = m.y,
		mw = w,
		mh = h,
	}
end

local function unmaximize(w)
	if (w.fullscreen or 0) ~= 0 then
		dsp(hl.dsp.window.fullscreen_state({ window = sel(w), internal = 0, client = 0, action = "set" }))
	end
end

function A.float_toggle()
	local w = hl.get_active_window()
	if not w then
		return
	end
	if w.floating then
		dsp(hl.dsp.window.float({ window = sel(w), action = "disable" }))
		return
	end
	local was_fs = (w.fullscreen or 0) ~= 0
	local u = A.usable(w.monitor or hl.get_active_monitor())
	local ww, wh = math.floor(u.w * 0.62), math.floor(u.h * 0.66)
	local addr = sel(w)
	dsp(hl.dsp.window.float({ window = addr, action = "enable" }))
	dsp(hl.dsp.window.resize({ window = addr, x = ww, y = wh }))
	dsp(hl.dsp.window.move({ window = addr, x = u.x + math.floor((u.w - ww) / 2), y = u.y + math.floor((u.h - wh) / 2) }))
	if was_fs then
		unmaximize(w)
	end
end

function A.pin_toggle()
	local w = hl.get_active_window()
	if not w then
		return
	end
	if w.pinned then
		dsp(hl.dsp.window.pin({ window = sel(w), action = "disable" }))
		dsp(hl.dsp.window.float({ window = sel(w), action = "disable" }))
	else
		if not w.floating then
			dsp(hl.dsp.window.float({ window = sel(w), action = "enable" }))
		end
		dsp(hl.dsp.window.pin({ window = sel(w), action = "enable" }))
	end
end

local KEYBOARD_EXCLUSIVE = 1
local DELIBERATE_FOCUS = (1 << 1) | (1 << 2) | (1 << 4) | (1 << 8) | (1 << 9) | (1 << 11)

function A.keyboard_holder()
	for _, l in ipairs(hl.get_layers() or {}) do
		if l.mapped ~= false and l.keyboard_interactivity == KEYBOARD_EXCLUSIVE then
			return l
		end
	end
	return nil
end

local function shown(w)
	return w ~= nil and w.mapped ~= false and w.workspace ~= nil and w.workspace.visible == true
end

A.refused = nil

function A.on_open(w)
	if shown(w) and not w.active and A.keyboard_holder() then
		A.refused = w.address
	end
end

function A.on_active(w, reason)
	if w and (w.address == A.refused or ((reason or 0) & DELIBERATE_FOCUS) ~= 0) then
		A.refused = nil
	end
end

function A.on_gone(w)
	if w and w.address == A.refused then
		A.refused = nil
	end
end

local function looks_focused_elsewhere(active)
	if not A.refused or A.refused == active.address then
		return false
	end
	local r = hl.get_window("address:" .. A.refused)
	if shown(r) then
		return true
	end
	A.refused = nil
	return false
end

function A.close()
	local holder = A.keyboard_holder()
	if holder then
		if (holder.namespace or ""):match("^kuwai%-") then
			dsp(hl.dsp.global("kuwai:dismiss"))
		end
		return
	end
	local w = hl.get_active_window()
	if not w or looks_focused_elsewhere(w) then
		return
	end
	if w.class == "steam" or w.class == "Steam" then
		if K.has("xdotool") then
			hl.exec_cmd("xdotool windowunmap $(xdotool getactivewindow)")
			return
		end
	end
	dsp(hl.dsp.window.close({ window = sel(w) }))
end

function A.move(direction, dx, dy)
	return function()
		local w = hl.get_active_window()
		if w and w.floating then
			dsp(hl.dsp.window.move({ window = sel(w), x = dx, y = dy, relative = true }))
		else
			dsp(hl.dsp.window.move({ direction = direction }))
		end
	end
end

local PIP_SIZES = { small = { 480, 270 }, large = { 955, 540 } }
function A.pip_toggle(kind)
	return function()
		local target
		for _, w in ipairs(hl.get_windows()) do
			local t, c = (w.title or ""):lower(), (w.class or ""):lower()
			if (kind == "mpv" and c:find("mpv", 1, true)) or (kind ~= "mpv" and t:find("picture.in.picture")) then
				target = w
				break
			end
		end
		if not target then
			return
		end
		local size = target.size or {}
		local cur_w = size.x or size[1] or 0
		local s = (cur_w == PIP_SIZES.large[1]) and PIP_SIZES.small or PIP_SIZES.large
		local u = A.usable(target.monitor or hl.get_active_monitor())
		local margin = 16
		unmaximize(target)
		if not target.floating then
			dsp(hl.dsp.window.float({ window = sel(target), action = "enable" }))
		end
		dsp(hl.dsp.window.resize({ window = sel(target), x = s[1], y = s[2] }))
		local px = u.x + u.w - s[1] - margin
		local py = u.y + u.h - s[2] - margin
		if _G.kuwai and _G.kuwai.pip_note_move then
			_G.kuwai.pip_note_move(target.address, px, py)
		end
		dsp(hl.dsp.window.move({ window = sel(target), x = px, y = py }))
	end
end

function A.zoom(mult)
	return function()
		local z = K.get("cursor.zoom_factor") or 1
		local nz = (mult == 0) and 1 or math.max(1, math.min(10, z * mult))
		K.config({ cursor = { zoom_factor = nz } })
	end
end

function A.app(pattern, cmd)
	return function()
		if not K.feature("launch_focus") then
			hl.exec_cmd(cmd)
			return
		end
		local mine, active = {}, hl.get_active_window()
		for _, w in ipairs(hl.get_windows() or {}) do
			if (w.class or ""):lower():match(pattern) and w.mapped ~= false then
				mine[#mine + 1] = w
			end
		end
		if #mine == 0 then
			hl.exec_cmd(cmd)
			return
		end
		table.sort(mine, function(a, b)
			return (a.focus_history_id or 99) < (b.focus_history_id or 99)
		end)
		local target = mine[1]
		if active and (active.class or ""):lower():match(pattern) then
			target = mine[#mine]
		end
		dsp(hl.dsp.focus({ window = sel(target) }))
	end
end
A.focus_or_launch = A.app

local function monitors_by_x()
	local ms = hl.get_monitors() or {}
	table.sort(ms, function(a, b)
		return (a.x or 0) < (b.x or 0)
	end)
	return ms
end

function A.focus_screen(delta)
	return function()
		local ms, cur = monitors_by_x(), hl.get_active_monitor()
		if #ms < 2 or not cur then
			return
		end
		local i = 1
		for j, m in ipairs(ms) do
			if m.name == cur.name then
				i = j
			end
		end
		dsp(hl.dsp.focus({ monitor = ms[((i - 1 + delta) % #ms) + 1].name }))
	end
end

function A.exit()
	if K.has("hyprshutdown") then
		hl.exec_cmd("hyprshutdown")
	else
		dsp(hl.dsp.exit())
	end
end

hl.on("window.open", A.on_open)
hl.on("window.active", A.on_active)
hl.on("window.close", A.on_gone)
hl.on("window.destroy", A.on_gone)

_G.kuwai = _G.kuwai or {}
_G.kuwai.actions = A

return A
