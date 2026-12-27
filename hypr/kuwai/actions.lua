local K = require("kuwai.core")

local A = {}

local function sel(w)
	return "address:" .. w.address
end

local function dsp(d)
	return hl.dispatch(d)
end

local function logical_size(m)
	local w, h = m.width or 0, m.height or 0
	if (m.transform or 0) % 2 == 1 then
		w, h = h, w
	end
	local scale = m.scale or 1
	return w / scale, h / scale
end

function A.usable(m)
	local width, height = logical_size(m)
	local w, h = math.floor(width + 0.5), math.floor(height + 0.5)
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
local video_rects, fitted = {}, {}

function A.on_open(w)
	if shown(w) and not w.active and A.keyboard_holder() then
		A.refused = w.address
	end
end

local unmapping

local function end_unmap()
	if unmapping then
		unmapping = nil
		dsp(hl.dsp.global("kuwai:unmapped"))
	end
end

function A.on_active(w, reason)
	end_unmap()
	if w and (w.address == A.refused or ((reason or 0) & DELIBERATE_FOCUS) ~= 0) then
		A.refused = nil
	end
end

function A.on_gone(w)
	if w and w.address then
		video_rects[w.address], fitted[w.address] = nil, nil
	end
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
	local ms = {}
	for _, m in ipairs(hl.get_monitors() or {}) do
		ms[#ms + 1] = m
	end
	table.sort(ms, function(a, b)
		if (a.x or 0) ~= (b.x or 0) then return (a.x or 0) < (b.x or 0) end
		if (a.y or 0) ~= (b.y or 0) then return (a.y or 0) < (b.y or 0) end
		return a.name < b.name
	end)
	return ms
end

A.monitors_by_x = monitors_by_x

local function same(a, b)
	if not a or not b then
		return false
	end
	if a.name ~= nil and b.name ~= nil then
		return a.name == b.name
	end
	return a.id ~= nil and a.id == b.id
end

local function resolve(here)
	if type(here) == "number" then
		here = { id = here }
	elseif type(here) == "string" then
		here = { name = here }
	end
	for _, m in ipairs(hl.get_monitors() or {}) do
		if same(m, here) then
			return m
		end
	end
	return nil
end

function A.screen_after(here, delta)
	local ms = monitors_by_x()
	if #ms < 2 or not here then
		return nil
	end
	for i, m in ipairs(ms) do
		if same(m, here) then
			return ms[((i - 1 + delta) % #ms) + 1]
		end
	end
	return nil
end

function A.with_no_warps(fn, value)
	local current = K.get("cursor.no_warps")
	local before = current == true or current == 1
	local desired = value ~= false
	if before == desired then
		return fn()
	end
	K.config({ cursor = { no_warps = desired } })
	local ok, err = pcall(fn)
	K.config({ cursor = { no_warps = before } })
	if not ok then
		error(err, 0)
	end
end

function A.focus_screen(delta)
	return function()
		local target = A.screen_after(hl.get_active_monitor(), delta)
		if target then
			A.with_no_warps(function()
				dsp(hl.dsp.focus({ monitor = target.name }))
			end, false)
		end
	end
end

local function span(m, axis)
	local lo = m[axis] or 0
	local w, h = logical_size(m)
	return lo, lo + (axis == "x" and w or h)
end

local function nearest(here, dir, along, across)
	local best, bd, bt
	local hlo, hhi = span(here, across)
	for _, m in ipairs(hl.get_monitors() or {}) do
		local off = (m[along] or 0) - (here[along] or 0)
		local lo, hi = span(m, across)
		local beside = lo < hhi and hlo < hi
		if m.name ~= here.name and beside and ((dir < 0 and off < 0) or (dir > 0 and off > 0)) then
			local d, t = math.abs(off), -(math.min(hi, hhi) - math.max(lo, hlo))
			if not best or d < bd or (d == bd and t < bt) then
				best, bd, bt = m, d, t
			end
		end
	end
	return best
end

function A.screen_in_dir(here, dir, axis)
	here = resolve(here)
	if not here then
		return nil
	end
	if axis == "next" then
		return A.screen_after(here, dir)
	end
	if axis == "y" then
		return nearest(here, dir, "y", "x")
	end
	local m = nearest(here, dir, "x", "y") or nearest(here, dir, "y", "x")
	if m then
		return m
	end
	local ms = hl.get_monitors() or {}
	if #ms == 2 then
		return same(ms[1], here) and ms[2] or ms[1]
	end
	return nil
end

local function pair(t)
	t = t or {}
	return t.x or t[1] or 0, t.y or t[2] or 0
end

function A.float_slot(area, size, index, count)
	local width, height = pair(size)
	local cols = math.min(count, math.max(1, math.floor(math.sqrt(count * area.w / math.max(area.h, 1)) + 0.5)))
	local row = math.floor((index - 1) / cols)
	local n = math.min(cols, count - row * cols)
	local function axis(start, span, length, slot, total)
		local center = (slot + 0.5) * span / total
		return start + math.floor(math.max(0, math.min(span - length, center - length / 2)))
	end
	return axis(area.x, area.w, width, (index - 1) % cols, n),
		axis(area.y, area.h, height, row, math.ceil(count / cols))
end

function A.resize_step(x, y)
	return function()
		local w = hl.get_active_window()
		if not w or (w.fullscreen or 0) ~= 0 then return end
		local m = w.monitor or hl.get_active_monitor()
		if not m then return end
		local u = A.usable(m)
		local layout = w.workspace and w.workspace.tiled_layout
		if not w.floating and layout == "scrolling" and x ~= 0 then
			dsp(hl.dsp.layout(("colresize %+.6f"):format(x)))
			dsp(hl.dsp.layout("fit_into_view"))
			return
		end
		local dx, dy = math.floor(u.w * math.abs(x) + 0.5), math.floor(u.h * math.abs(y) + 0.5)
		if x < 0 then dx = -dx end
		if y < 0 then dy = -dy end
		if not w.floating and layout == "dwindle" then
			local px, py = pair(w.at)
			local width, height = pair(w.size)
			if px - u.x > u.x + u.w - px - width then dx = -dx end
			if py - u.y > u.y + u.h - py - height then dy = -dy end
		end
		dsp(hl.dsp.window.resize({ x = dx, y = dy, relative = true }))
	end
end

local function player_pip(w)
	local addr = sel(w)
	local old = video_rects[w.address]
	if old then
		video_rects[w.address] = nil
		if not old.pinned and w.pinned then
			dsp(hl.dsp.window.pin({ window = addr, action = "disable" }))
		end
		if old.floating then
			dsp(hl.dsp.window.resize({ window = addr, x = old.width, y = old.height }))
			dsp(hl.dsp.window.move({ window = addr, x = old.x, y = old.y }))
		else
			dsp(hl.dsp.window.float({ window = addr, action = "disable" }))
		end
		if old.fullscreen ~= 0 then
			dsp(hl.dsp.window.fullscreen_state({ window = addr, action = "set", internal = old.fullscreen, client = old.client }))
		end
		return
	end
	local u = A.usable(w.monitor or hl.get_active_monitor())
	local x, y = pair(w.at)
	local width, height = pair(w.size)
	video_rects[w.address] = { floating = w.floating, pinned = w.pinned, x = x, y = y, width = width, height = height,
		fullscreen = w.fullscreen or 0, client = w.fullscreen_client or w.fullscreen or 0 }
	unmaximize(w)
	if not w.floating then
		dsp(hl.dsp.window.float({ window = addr, action = "enable" }))
	end
	if not w.pinned then
		dsp(hl.dsp.window.pin({ window = addr, action = "enable" }))
	end
	local scale = math.min(1, (u.w - 32) / PIP_SIZES.small[1], (u.h - 32) / PIP_SIZES.small[2])
	local pw, ph = math.floor(PIP_SIZES.small[1] * scale), math.floor(PIP_SIZES.small[2] * scale)
	dsp(hl.dsp.window.resize({ window = addr, x = pw, y = ph }))
	dsp(hl.dsp.window.move({ window = addr, x = u.x + u.w - pw - 16, y = u.y + u.h - ph - 16 }))
end

local gecko = { firefox = true, zen = true, librewolf = true, floorp = true, ["app.zen_browser.zen"] = true,
	["zen-browser"] = true, ["org.mozilla.firefox"] = true, ["io.gitlab.librewolf-community"] = true }
local chrome = { ["google-chrome"] = true, ["google-chrome-stable"] = true, chrome = true, chromium = true,
	["chromium-browser"] = true, ["org.chromium.chromium"] = true, ["com.google.chrome"] = true }

function A.video(address, action)
	if not address:match("^0x%x+$") then
		return hl.dsp.no_op()
	end
	local w = hl.get_window("address:" .. address)
	if not w or w.mapped == false or w.hidden then
		return hl.dsp.no_op()
	end
	local c = (w.class or ""):lower()
	local mpv = c == "mpv" or c == "io.mpv.mpv"
	local vlc = c == "vlc" or c == "org.videolan.vlc"
	if action == "captions" and (mpv or vlc) then
		return hl.dsp.send_shortcut({ window = sel(w), mods = vlc and "SHIFT" or "", key = "v" })
	elseif action == "pip" then
		if gecko[c] then
			return hl.dsp.send_shortcut({ window = sel(w), mods = "CTRL SHIFT", key = "bracketright" })
		elseif chrome[c] then
			return hl.dsp.send_shortcut({ window = sel(w), mods = "ALT", key = "p" })
		elseif mpv or vlc then
			player_pip(w)
		end
	end
	return hl.dsp.no_op()
end

local function place(p, origin, room)
	if room <= 0 then
		return 0
	end
	return math.max(0, math.min(1, (p - origin) / room))
end

local function preferred(w)
	local cw, ch = pair(w.size)
	local old = fitted[w.address]
	if old and cw == old.width and ch == old.height then
		return old.preferred_w, old.preferred_h
	end
	return cw, ch
end

function A.remap_floating_rect(w, from_mon, to_mon)
	local uf, ut = A.usable(from_mon), A.usable(to_mon)
	local cw, ch = pair(w.size)
	local px, py = pair(w.at or w.position)
	local margin = 16
	local pw, ph = preferred(w)
	local nw = pw <= ut.w and pw or math.max(1, ut.w - margin * 2)
	local nh = ph <= ut.h and ph or math.max(1, ut.h - margin * 2)
	local rx, ry = place(px, uf.x, uf.w - cw), place(py, uf.y, uf.h - ch)
	local nx = ut.x + math.floor(rx * (ut.w - nw) + 0.5)
	local ny = ut.y + math.floor(ry * (ut.h - nh) + 0.5)
	nx = math.max(ut.x, math.min(nx, ut.x + ut.w - nw))
	ny = math.max(ut.y, math.min(ny, ut.y + ut.h - nh))
	return nx, ny, nw, nh, (nw ~= cw or nh ~= ch)
end

function A.carry(w, ws, from_mon, to_mon, follow)
	local addr = sel(w)
	local remap = w.floating and from_mon and to_mon and from_mon.name ~= to_mon.name
	local nx, ny, nw, nh, resized
	if remap then
		nx, ny, nw, nh, resized = A.remap_floating_rect(w, from_mon, to_mon)
		local pw, ph = preferred(w)
		fitted[w.address] = (pw ~= nw or ph ~= nh) and { preferred_w = pw, preferred_h = ph, width = nw, height = nh } or nil
	else
		fitted[w.address] = nil
	end
	dsp(hl.dsp.window.move({ window = addr, workspace = ws, follow = follow == true }))
	if remap then
		if resized then
			dsp(hl.dsp.window.resize({ window = addr, x = nw, y = nh }))
		end
		dsp(hl.dsp.window.move({ window = addr, x = nx, y = ny }))
	end
end

function A.window_to_screen(dir, axis)
	return function()
		local w = hl.get_active_window()
		if not w then
			return
		end
		local here = resolve(w.monitor) or hl.get_active_monitor()
		local target = A.screen_in_dir(here, dir, axis)
		local dest = target and target.active_workspace and target.active_workspace.id
		if not dest or dest <= 0 then
			return
		end
		local addr, pinned = sel(w), w.pinned
		if pinned then
			dsp(hl.dsp.window.pin({ window = addr, action = "disable" }))
		end
		local ok, err = pcall(A.carry, w, dest, here, target, true)
		if pinned then
			dsp(hl.dsp.window.pin({ window = addr, action = "enable" }))
		end
		if not ok then
			error(err, 0)
		end
		dsp(hl.dsp.focus({ window = addr }))
	end
end

function A.exit()
	dsp(hl.dsp.global("kuwai:logout"))
	hl.exec_cmd(K.q(K.bin .. "/kuwai-quit"))
end

hl.on("window.open", A.on_open)
hl.on("window.active", A.on_active)
hl.on("window.close", function(w)
	A.on_gone(w)
	local active = hl.get_active_window()
	if not w or not active or active.address ~= w.address then
		return
	end
	local holder = A.keyboard_holder()
	if holder and (holder.namespace or ""):match("^kuwai%-") then
		unmapping = w.address
		dsp(hl.dsp.global("kuwai:unmapping"))
	end
end)
hl.on("window.destroy", function(w)
	A.on_gone(w)
	if w and w.address == unmapping then end_unmap() end
end)

_G.kuwai = _G.kuwai or {}
_G.kuwai.actions = A

function _G.kuwai.magnify(times)
	local n = tonumber(times) or 1
	if n == 0 then n = (K.get("cursor.zoom_factor") or 1) > 1 and 1 or 2 end
	local want = math.max(1, math.min(10, n))
	K.config({ cursor = { zoom_factor = want } })
	return want
end

return A
