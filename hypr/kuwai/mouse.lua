local K = require("kuwai.core")
local A = require("kuwai.actions")
local W = require("kuwai.workspaces")

local M = {}

local MOUSE = {
	thumb = { default = "app", one_of = { app = true, ["per-app"] = true, workspace = true, columns = true, overview = true, volume = true, media = true } },
	tilt = { default = "app", one_of = { app = true, columns = true, workspace = true, volume = true } },
	["edge-tile"] = { default = "on", one_of = { on = true, off = true } },
	["edge-slide"] = { default = "on", one_of = { on = true, off = true } },
	["gap-double-click"] = { default = "off", one_of = { off = true, overview = true, launcher = true, maximize = true } },
	["middle-paste"] = { default = "on", one_of = { on = true, off = true } },
	["corner-tl"] = { default = "off", one_of = { off = true, overview = true, launcher = true, notifs = true, controls = true, lock = true, scratchpad = true } },
	["corner-tr"] = { default = "off", one_of = { off = true, overview = true, launcher = true, notifs = true, controls = true, lock = true, scratchpad = true } },
	["corner-bl"] = { default = "off", one_of = { off = true, overview = true, launcher = true, notifs = true, controls = true, lock = true, scratchpad = true } },
	["corner-br"] = { default = "off", one_of = { off = true, overview = true, launcher = true, notifs = true, controls = true, lock = true, scratchpad = true } },
}

local NAV_APPS = {
	zen = true,
	["zen-browser"] = true,
	["app.zen_browser.zen"] = true,
	firefox = true,
	["org.mozilla.firefox"] = true,
	librewolf = true,
	floorp = true,
	["google-chrome"] = true,
	["google-chrome-stable"] = true,
	chromium = true,
	["brave-browser"] = true,
	vivaldi = true,
	["org.kde.dolphin"] = true,
	dolphin = true,
	["org.gnome.nautilus"] = true,
	nautilus = true,
	thunar = true,
	nemo = true,
	luciole = true,
	["dev.noctalia.luciole"] = true,
	code = true,
	codium = true,
	cursor = true,
	zed = true,
	zeditor = true,
	["dev.zed.zed"] = true,
	obsidian = true,
	["md.obsidian.obsidian"] = true,
	steam = true,
	discord = true,
	vesktop = true,
}

local function opt(key)
	return K.state["mouse." .. key] or MOUSE[key].default
end

function M.is_nav_app(cls)
	return NAV_APPS[tostring(cls or ""):lower()] == true
end

local VOL = "wpctl set-volume -l 1.0 @DEFAULT_AUDIO_SINK@ "

local function run_named(action)
	if action == "overview" then
		hl.dispatch(hl.dsp.global("kuwai:overview"))
	elseif action == "launcher" then
		hl.dispatch(hl.dsp.global("kuwai:launcher"))
	elseif action == "notifs" then
		hl.dispatch(hl.dsp.global("kuwai:center"))
	elseif action == "controls" then
		hl.dispatch(hl.dsp.global("kuwai:controls"))
	elseif action == "lock" then
		hl.exec_cmd(K.q(K.bin .. "/kuwai") .. " lock")
	elseif action == "scratchpad" then
		hl.dispatch(hl.dsp.workspace.toggle_special("special"))
	elseif action == "maximize" then
		hl.dispatch(hl.dsp.window.fullscreen({ mode = "maximized" }))
	end
end

local function thumb_action(dir)
	return function()
		local mode = opt("thumb")
		if mode == "per-app" then
			local w = hl.get_active_window()
			if w and M.is_nav_app(w.class) then
				hl.dispatch(hl.dsp.send_shortcut({ window = "address:" .. w.address, mods = "ALT", key = dir < 0 and "left" or "right" }))
				return
			end
			W.step(dir)()
		elseif mode == "workspace" then
			W.step(dir)()
		elseif mode == "columns" then
			hl.dispatch(hl.dsp.layout(dir < 0 and "focus l" or "focus r"))
		elseif mode == "overview" then
			run_named(dir < 0 and "overview" or "launcher")
		elseif mode == "volume" then
			hl.exec_cmd(VOL .. (dir < 0 and "5%-" or "5%+"))
		elseif mode == "media" then
			hl.exec_cmd(dir < 0 and "playerctl previous" or "playerctl next")
		end
	end
end

local function tilt_action(dir)
	return function()
		local mode = opt("tilt")
		if mode == "columns" then
			hl.dispatch(hl.dsp.layout(dir < 0 and "move -col" or "move +col"))
		elseif mode == "workspace" then
			W.step(dir)()
		elseif mode == "volume" then
			hl.exec_cmd(VOL .. (dir < 0 and "5%-" or "5%+"))
		end
	end
end

local thumb_binds, tilt_binds = {}, {}

local function clear_handles(list)
	for i = #list, 1, -1 do
		pcall(function() list[i]:remove() end)
		list[i] = nil
	end
end

local function sync_buttons()
	clear_handles(thumb_binds)
	clear_handles(tilt_binds)
	if opt("thumb") ~= "app" then
		local ok1, b1 = pcall(hl.bind, "mouse:275", thumb_action(-1), { description = "[Mouse] Thumb back" })
		local ok2, b2 = pcall(hl.bind, "mouse:276", thumb_action(1), { description = "[Mouse] Thumb forward" })
		if ok1 and b1 then thumb_binds[#thumb_binds + 1] = b1 end
		if ok2 and b2 then thumb_binds[#thumb_binds + 1] = b2 end
	end
	if opt("tilt") ~= "app" then
		local ok1, b1 = pcall(hl.bind, "mouse_left", tilt_action(-1), { description = "[Mouse] Wheel tilt left" })
		local ok2, b2 = pcall(hl.bind, "mouse_right", tilt_action(1), { description = "[Mouse] Wheel tilt right" })
		if ok1 and b1 then tilt_binds[#tilt_binds + 1] = b1 end
		if ok2 and b2 then tilt_binds[#tilt_binds + 1] = b2 end
	end
end

local EDGE_PX = 14
local DRAG_MIN_PX = 16
local GAPS = { out = 10, within = 5, border = 2 }
local WATCH_MS = 50
local WATCH_MOST = 1200

function M.edge_zone(c, u)
	if not c or not u or not c.x or not c.y then
		return nil
	end
	local band = math.min(180, math.floor(u.h * 0.18))
	local side = (c.x <= u.x + EDGE_PX and "left") or (c.x >= u.x + u.w - EDGE_PX and "right") or nil
	if side then
		if c.y <= u.y + band then
			return "top-" .. side
		end
		if c.y >= u.y + u.h - band then
			return "bottom-" .. side
		end
		return side
	end
	if c.y <= u.y + EDGE_PX then
		return "top"
	end
	return nil
end

local function gaps()
	local function read(key, fallback)
		local ok, v = pcall(hl.get_config, key)
		v = ok and (type(v) == "table" and (v.top or v[1]) or v)
		return tonumber(v) or fallback
	end
	local border = read("general.border_size", GAPS.border)
	return read("general.gaps_out", GAPS.out) + border, 2 * (read("general.gaps_in", GAPS.within) + border)
end

function M.zone_rect(zone, u)
	local g, mid = gaps()
	if zone == "top" then
		return u.x + g, u.y + g, u.w - g * 2, u.h - g * 2
	end
	local w = math.floor((u.w - g * 2 - mid) / 2)
	local x = zone:find("left", 1, true) and (u.x + g) or (u.x + g + mid + w)
	if zone == "left" or zone == "right" then
		return x, u.y + g, w, u.h - g * 2
	end
	local h = math.floor((u.h - g * 2 - mid) / 2)
	return x, zone:find("top", 1, true) and (u.y + g) or (u.y + g + mid + h), w, h
end

local function monitor_under(c, w)
	return (c and hl.get_monitor_at and hl.get_monitor_at(c.x, c.y)) or (w and w.monitor) or hl.get_active_monitor()
end

local function is_pip_window(w)
	return w and (w.title or ""):lower():find("picture.?in.?picture") ~= nil
end

local before = {}

local function place(addr, x, y, width, height)
	hl.dispatch(hl.dsp.window.resize({ window = addr, x = width, y = height }))
	hl.dispatch(hl.dsp.window.move({ window = addr, x = x, y = y }))
end

local function xy(t)
	t = t or {}
	return t.x or t[1] or 0, t.y or t[2] or 0
end

function M.edge_tile_window(w, c)
	if not w or not w.floating or w.pinned or is_pip_window(w) then
		return nil
	end
	local m = monitor_under(c, w)
	if not m then
		return nil
	end
	local u = A.usable(m)
	local zone = M.edge_zone(c, u)
	if not zone then
		return nil
	end
	local addr = "address:" .. w.address
	local x, y, width, height = M.zone_rect(zone, u)
	local ow, oh = xy(w.size)
	local old = before[w.address]
	if old and math.abs(ow - old.sw) <= 2 and math.abs(oh - old.sh) <= 2 then
		ow, oh = old.w, old.h
	end
	if zone == "top" then
		before[w.address] = nil
		if ow > 0 and oh > 0 then
			local left = math.max(x, math.min(x + width - ow, c.x - ow / 2))
			place(addr, math.floor(left + 0.5), y, ow, oh)
		end
		hl.dispatch(hl.dsp.window.fullscreen({ window = addr, mode = "maximized" }))
		return "top"
	end
	if ow > 0 and oh > 0 then
		before[w.address] = { w = ow, h = oh, sw = width, sh = height }
	end
	place(addr, x, y, width, height)
	return zone
end

function M.restore_size(w, c)
	local old = before[w.address]
	if not old then
		return nil
	end
	before[w.address] = nil
	local width, height = xy(w.size)
	if math.abs(width - old.sw) > 2 or math.abs(height - old.sh) > 2 then
		return nil
	end
	local x, y = xy(w.at)
	local share = math.max(0, math.min(1, (c.x - x) / math.max(1, width)))
	place("address:" .. w.address, math.floor(c.x - share * old.w + 0.5), y, old.w, old.h)
	return "restored"
end

local function point_in_window(c, w)
	if not w or w.mapped == false or w.hidden then
		return false
	end
	local at, sz = w.at or {}, w.size or {}
	local wx, wy = at.x or at[1], at.y or at[2]
	local ww, wh = sz.x or sz[1], sz.y or sz[2]
	if not wx or not wy or not ww or not wh then
		return false
	end
	return c.x >= wx and c.x <= wx + ww and c.y >= wy and c.y <= wy + wh
end

function M.in_gap(c, windows, mon)
	if not c or not c.x or not c.y then
		return false
	end
	if mon then
		local u = A.usable(mon)
		if c.y < u.y then
			return false
		end
	end
	local active_ws = mon and mon.active_workspace and mon.active_workspace.id
	for _, w in ipairs(windows or {}) do
		local ws_id = w.workspace and w.workspace.id
		if (not active_ws or ws_id == active_ws) and point_in_window(c, w) then
			return false
		end
	end
	return true
end

local drag_start = nil
local last_gap_click = nil
local DOUBLE_CLICK_SEC = 0.38

local function now_sec()
	local f = io.open("/proc/uptime", "r")
	if not f then
		return os.time()
	end
	local line = f:read("l") or ""
	f:close()
	return tonumber(line:match("^[%d.]+")) or os.time()
end

local watch, watched, shown, wanted = nil, 0, nil, nil
local drag_stays
local held = {}

local function preview(zone, c, w)
	if zone == shown then
		return
	end
	shown = zone
	local text = ""
	if zone then
		text = zone .. "," .. table.concat({ M.zone_rect(zone, A.usable(monitor_under(c, w))) }, ",")
	end
	pcall(hl.dispatch, hl.dsp.event("kuwai:snap:" .. text))
end

local function watch_stop()
	watched, wanted = 0, nil
	if watch then
		pcall(function() watch:set_enabled(false) end)
	end
	preview(nil)
end

function M.watch_tick()
	watched = watched + 1
	local d = drag_start
	local w = d and hl.get_active_window() or nil
	if not w or w.address ~= d.address or not w.floating or watched > WATCH_MOST or K.locked() then
		watch_stop()
		return nil
	end
	local x, y = xy(w.at)
	if math.abs(x - d.x) < DRAG_MIN_PX and math.abs(y - d.y) < DRAG_MIN_PX then
		return nil
	end
	local c = hl.get_cursor_pos()
	local u = A.usable(monitor_under(c, w))
	if c and opt("edge-slide") == "on" and held[272] and not drag_stays() then
		local edge = math.min(c.x - u.mx, c.y - u.my, u.mx + u.mw - c.x, u.my + u.mh - c.y) <= 2
		if edge and not M.corner_at(c, hl.get_monitors()) then
			if d.edge == 1 then
				pcall(hl.dispatch, hl.dsp.event(("kuwai:carry:%d,%d"):format(math.floor(c.x), math.floor(c.y))))
			end
			d.edge = (d.edge or 0) + 1
		else
			d.edge = nil
		end
	end
	if d.tiled or opt("edge-tile") ~= "on" then return nil end
	local zone = M.edge_zone(c, u)
	if zone == wanted then
		preview(zone, c, w)
	end
	wanted = zone
	return shown
end

local function watch_start()
	watched, wanted = 0, nil
	if watch then
		pcall(function() watch:set_enabled(true) end)
	elseif type(hl.timer) == "function" then
		watch = hl.timer(M.watch_tick, { timeout = WATCH_MS, type = "repeat" })
	end
end

function M.on_press(t)
	local c = hl.get_cursor_pos and hl.get_cursor_pos() or nil
	local w = hl.get_active_window()
	drag_start = nil
	if w and w.at and not w.pinned and not is_pip_window(w)
			and ((w.floating and opt("edge-tile") == "on") or (opt("edge-slide") == "on" and #(hl.get_monitors() or {}) > 1)) then
		drag_start = { address = w.address, tiled = not w.floating, x = w.at.x or w.at[1] or 0, y = w.at.y or w.at[2] or 0 }
		watch_start()
	end
	local gap_act = opt("gap-double-click")
	if gap_act ~= "off" and c and not K.locked() then
		local m = (hl.get_monitor_at and hl.get_monitor_at(c.x, c.y)) or hl.get_active_monitor()
		if M.in_gap(c, hl.get_windows(), m) then
			local ts = t or now_sec()
			if last_gap_click and (ts - last_gap_click.t) <= DOUBLE_CLICK_SEC
				and math.abs(c.x - last_gap_click.x) <= 8 and math.abs(c.y - last_gap_click.y) <= 8 then
				last_gap_click = nil
				run_named(gap_act)
				return gap_act
			end
			last_gap_click = { t = ts, x = c.x, y = c.y }
		else
			last_gap_click = nil
		end
	end
	return nil
end

function M.on_release()
	local d = drag_start
	drag_start = nil
	if d then
		watch_stop()
	end
	if not d or d.tiled or opt("edge-tile") ~= "on" or K.locked() then
		return nil
	end
	local w = hl.get_active_window()
	if not w or w.address ~= d.address or not w.floating or not w.at then
		return nil
	end
	local nx, ny = w.at.x or w.at[1] or 0, w.at.y or w.at[2] or 0
	if math.abs(nx - d.x) < DRAG_MIN_PX and math.abs(ny - d.y) < DRAG_MIN_PX then
		return nil
	end
	local c = hl.get_cursor_pos and hl.get_cursor_pos() or nil
	if not c then
		return nil
	end
	return M.edge_tile_window(w, c) or M.restore_size(w, c)
end

pcall(hl.on, "window.destroy", function(w)
	if w and w.address then
		before[w.address] = nil
	end
end)

pcall(hl.bind, "mouse:272", function() M.on_press() end, { transparent = true, ignore_mods = true, non_consuming = true })
pcall(hl.bind, "mouse:272", function() M.on_release() end, { release = true, transparent = true, ignore_mods = true, non_consuming = true })

local CORNER_PX = 8
local LEAVE_PX = 36

function M.corner_at(c, mons)
	if not c or not c.x or not c.y then
		return nil, nil
	end
	for _, m in ipairs(mons or {}) do
		local u = A.usable(m)
		local x0, y0 = u.mx, u.my
		local x1, y1 = u.mx + u.mw, u.my + u.mh
		if c.x >= x0 and c.x <= x1 and c.y >= y0 and c.y <= y1 then
			local left = c.x <= x0 + CORNER_PX
			local right = c.x >= x1 - CORNER_PX
			local top = c.y <= y0 + CORNER_PX
			local bottom = c.y >= y1 - CORNER_PX
			if top and left then return "corner-tl", m end
			if top and right then return "corner-tr", m end
			if bottom and left then return "corner-bl", m end
			if bottom and right then return "corner-br", m end
			return nil, m
		end
	end
	return nil, nil
end

local corner_timer = nil
local corner_dwell = nil
local corner_armed = true

local function any_corner_on()
	for _, k in ipairs({ "corner-tl", "corner-tr", "corner-bl", "corner-br" }) do
		if opt(k) ~= "off" then
			return true
		end
	end
	return false
end

local function monitor_has_fullscreen(m)
	return m and m.active_workspace and m.active_workspace.has_fullscreen == true
end

function M.corner_tick()
	if K.locked() then
		corner_dwell = nil
		return nil
	end
	local c = hl.get_cursor_pos and hl.get_cursor_pos() or nil
	local mons = hl.get_monitors and hl.get_monitors() or {}
	local hit, m = M.corner_at(c, mons)
	if not hit then
		corner_dwell = nil
		if not corner_armed and c and m then
			local u = A.usable(m)
			local near_edge = c.x <= u.mx + LEAVE_PX or c.x >= u.mx + u.mw - LEAVE_PX
				or c.y <= u.my + LEAVE_PX or c.y >= u.my + u.mh - LEAVE_PX
			if not near_edge then
				corner_armed = true
			end
		end
		return nil
	end
	if not corner_armed or monitor_has_fullscreen(m) then
		return nil
	end
	local act = opt(hit)
	if act == "off" then
		corner_dwell = nil
		return nil
	end
	if corner_dwell == hit then
		corner_dwell = nil
		corner_armed = false
		run_named(act)
		return act
	end
	corner_dwell = hit
	return nil
end

local function sync_corners()
	if any_corner_on() then
		if corner_timer then
			pcall(function() corner_timer:set_enabled(true) end)
		elseif type(hl.timer) == "function" then
			corner_timer = hl.timer(M.corner_tick, { timeout = 140, type = "repeat" })
		end
	elseif corner_timer then
		pcall(function() corner_timer:set_enabled(false) end)
		corner_dwell = nil
		corner_armed = true
	end
end

local function sync_middle()
	K.config({ misc = { middle_click_paste = opt("middle-paste") == "on" } })
end

_G.kuwai = _G.kuwai or {}

local QUIET_SEC = 0.25
local quiet_from

local function moved_by_itself()
	quiet_from = now_sec()
end

local function under_pointer(l)
	local c = hl.get_cursor_pos and hl.get_cursor_pos() or nil
	if not c or not l or not l.x or tostring(l.namespace or ""):match("^kuwai%.edge$") then
		return false
	end
	return c.x >= l.x and c.x < l.x + (l.w or 0) and c.y >= l.y and c.y < l.y + (l.h or 0)
end

local function hold(button)
	local w = hl.get_active_window()
	held[button] = w and w.at and { address = w.address, floating = w.floating, x = w.at.x or w.at[1], y = w.at.y or w.at[2],
		w = w.size and (w.size.x or w.size[1]), h = w.size and (w.size.y or w.size[2]) } or {}
end

local function let_go(button)
	held[button] = nil
	moved_by_itself()
end

drag_stays = function()
	for button in pairs(held) do
		if button ~= 272 then return true end
	end
	local d = held[272]
	if not d then
		return false
	end
	local w = hl.get_active_window()
	if not w or not d.address or w.address ~= d.address or not w.floating or not w.at then
		return true
	end
	if not d.floating then
		return false
	end
	local size = w.size or {}
	local moved = (w.at.x or w.at[1]) ~= d.x or (w.at.y or w.at[2]) ~= d.y
	return not moved or (size.x or size[1]) ~= d.w or (size.y or size[2]) ~= d.h
end

for _, name in ipairs({ "window.fullscreen", "window.close", "workspace.active", "workspace.special_active", "monitor.layout_changed" }) do
	pcall(hl.on, name, moved_by_itself)
end
pcall(hl.on, "layer.closed", function(l)
	if under_pointer(l) then
		moved_by_itself()
	end
end)
for button = 272, 279 do
	local plain = { transparent = true, ignore_mods = true, non_consuming = true }
	pcall(hl.bind, "mouse:" .. button, function() hold(button) end, plain)
	pcall(hl.bind, "mouse:" .. button, function() let_go(button) end, { release = true, transparent = true, ignore_mods = true, non_consuming = true })
end

function kuwai.edge_slide(from, x, y, t, carry)
	x, y = tonumber(x), tonumber(y)
	if opt("edge-slide") ~= "on" or not x or not y or K.locked() then
		return false
	end
	if quiet_from and (t or now_sec()) - quiet_from < QUIET_SEC then
		return false
	end
	local c = hl.get_cursor_pos and hl.get_cursor_pos() or nil
	local m = c and hl.get_monitor_at and hl.get_monitor_at(c.x, c.y) or nil
	local target = m and hl.get_monitor_at(x, y) or nil
	if not m or m.name ~= from or not target or target.name == from or drag_stays() then
		return false
	end
	if monitor_has_fullscreen(m) or monitor_has_fullscreen(target) then
		return false
	end
	if carry then
		if not held[272] or not drag_start then return false end
		local dest = A.usable(target)
		x = math.max(dest.x + EDGE_PX + 2, math.min(x, dest.x + dest.w - EDGE_PX - 2))
		y = math.max(dest.y + EDGE_PX + 2, math.min(y, dest.y + dest.h - EDGE_PX - 2))
	end
	local u = A.usable(m)
	if math.min(c.x - u.mx, c.y - u.my, u.mx + u.mw - c.x, u.my + u.mh - c.y) > 2 then
		return false
	end
	local corner = M.corner_at(c, { m })
	if corner and opt(corner) ~= "off" then
		return false
	end
	hl.dispatch(hl.dsp.cursor.move({ x = x, y = y }))
	return true
end

sync_buttons()
sync_corners()
sync_middle()

function kuwai.mouse(key, value)
	local spec = MOUSE[key]
	if not spec then
		return "unknown mouse setting: " .. tostring(key)
	end
	value = tostring(value)
	if not spec.one_of[value] then
		return key .. ": not a choice (" .. value .. ")"
	end
	K.set_state("mouse." .. key, value ~= spec.default and value or nil)
	if key == "thumb" and K.draw_thumb_changed then K.draw_thumb_changed() end
	if key == "thumb" or key == "tilt" then
		sync_buttons()
	elseif key == "middle-paste" then
		sync_middle()
	elseif key:sub(1, 7) == "corner-" then
		sync_corners()
	end
	return key .. " " .. value
end

function kuwai.mouse_state()
	local keys = {}
	for k in pairs(MOUSE) do
		keys[#keys + 1] = k
	end
	table.sort(keys)
	local out = {}
	for _, k in ipairs(keys) do
		out[#out + 1] = k .. "=" .. opt(k)
	end
	return table.concat(out, "\n")
end

M.corner_timer = function() return corner_timer end
M.reset_corner_state = function() corner_dwell = nil; corner_armed = true end

return M
