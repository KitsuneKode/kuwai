package.path = "hypr/?.lua;hypr/?/init.lua;" .. package.path

local fails = 0
local function check(cond, what)
	if not cond then
		fails = fails + 1
		print("FAIL " .. what)
	end
end

local function auto(name)
	return setmetatable({}, {
		__index = function(t, k)
			local v = auto(name .. "." .. k)
			rawset(t, k, v)
			return v
		end,
		__call = function(_, args)
			return { op = name, args = args or {} }
		end,
	})
end

local function edp(y)
	return { name = "eDP-1", description = "Laptop panel", x = 0, y = y or 360, width = 1920, height = 1080, scale = 1, reserved = {}, active_workspace = { id = 3 } }
end

local function dp3()
	return { name = "DP-3", description = "Acer XV272U", x = 1920, y = 0, width = 2560, height = 1440, scale = 1, reserved = {}, active_workspace = { id = 11 } }
end

local function world(opts)
	for k in pairs(package.loaded) do
		if k:match("^kuwai") then
			package.loaded[k] = nil
		end
	end
	_G.kuwai = nil
	local mons = opts.monitors or { edp(), dp3() }
	local features = opts.features or { per_monitor_ws = true }
	local windows = opts.windows or {}
	local s = { log = {}, focused = opts.focused or mons[1].name, active = opts.active }
	local function named(n)
		for _, m in ipairs(mons) do
			if m.name == n then
				return m
			end
		end
	end
	local function win(sel)
		for _, w in ipairs(windows) do
			if sel == "address:" .. w.address then
				return w
			end
		end
	end
	_G.hl = auto("hl")
	hl.dsp = auto("dsp")
	hl.get_monitors = function()
		return mons
	end
	hl.get_active_monitor = function()
		return named(s.focused)
	end
	hl.get_active_workspace = function()
		return named(s.focused).active_workspace
	end
	hl.get_workspaces = function()
		local count = {}
		for _, w in ipairs(windows) do
			count[w.workspace.id] = (count[w.workspace.id] or 0) + 1
		end
		local out = {}
		for id, n in pairs(count) do
			out[#out + 1] = { id = id, windows = n }
		end
		return out
	end
	hl.get_windows = function()
		return windows
	end
	hl.get_active_window = function()
		return s.active
	end
	hl.on = function() end
	hl.timer = function() end
	hl.workspace_rule = function()
		return { set_enabled = function() end }
	end
	hl.dispatch = function(a)
		s.log[#s.log + 1] = a
		local args = a.args or {}
		local w = args.window and win(args.window)
		if a.op == "dsp.window.move" and w and args.workspace then
			w.workspace = { id = args.workspace }
		elseif a.op == "dsp.window.move" and w and args.x then
			w.at = { x = args.x, y = args.y }
		elseif a.op == "dsp.window.resize" and w then
			w.size = { x = args.x, y = args.y }
		elseif a.op == "dsp.window.pin" and w then
			w.pinned = args.action == "enable"
		elseif a.op == "dsp.focus" and w then
			s.focus = w.address
		end
	end
	local state = {}
	local K = {
		state = state,
		home = "/home/u",
		feature = function(f)
			return features[f] == true
		end,
		has = function(b)
			return (opts.bins or {})[b] == true
		end,
		set_state = function(k, v)
			state[k] = v ~= nil and tostring(v) or nil
		end,
		config = function() end,
	}
	setmetatable(K, {
		__index = function(_, k)
			return auto("K." .. k)
		end,
	})
	package.loaded["kuwai.core"] = K
	s.A = require("kuwai.actions")
	s.W = require("kuwai.workspaces")
	s.log = {}
	s.named = named
	s.windows = windows
	return s
end

local function ops(log, op)
	local out = {}
	for _, a in ipairs(log) do
		if a.op == op then
			out[#out + 1] = a.args
		end
	end
	return out
end

local function on_ws(s, id)
	local out = {}
	for _, w in ipairs(s.windows) do
		if w.workspace.id == id then
			out[#out + 1] = w.address
		end
	end
	table.sort(out)
	return table.concat(out, ",")
end

local function name(m)
	return m and m.name
end

do
	local s = world({})
	local A = s.A
	check(name(A.screen_in_dir(s.named("eDP-1"), 1)) == "DP-3", "right of the laptop is the external screen")
	check(name(A.screen_in_dir(s.named("DP-3"), -1)) == "eDP-1", "left of the external screen is the laptop")
	check(name(A.screen_in_dir(s.named("eDP-1"), -1)) == "DP-3", "two screens: the dead arrow falls back to the other one")
	check(name(A.screen_in_dir(s.named("DP-3"), 1)) == "eDP-1", "two screens: the dead arrow on the right falls back too")
end

do
	local top = dp3()
	top.x, top.y = 0, 0
	local bottom = edp(1440)
	local s = world({ monitors = { top, bottom } })
	check(name(s.A.screen_in_dir(top, 1)) == "eDP-1", "stacked: next is the screen below")
	check(name(s.A.screen_in_dir(bottom, -1)) == "DP-3", "stacked: previous is the screen above")
	check(not s.A.screen_in_dir(top, -1, "y"), "Up at the top does not send a window down")
	local side = { name = "HDMI-A-1", x = 2560, y = 0, width = 1920, height = 1080 }
	s = world({ monitors = { bottom, side, top }, focused = top.name })
	check(name(s.A.screen_in_dir(top, 1, "y")) == bottom.name, "Down chooses the lower display even with a right neighbour")
	s.A.focus_screen(1)()
	check(ops(s.log, "dsp.focus")[1].monitor == bottom.name, "screen cycling orders a stack top to bottom, not by connection order")
end

do
	local top = { name = "top", x = 0, y = 0, width = 1920, height = 1080 }
	local bottom = { name = "bottom", x = 240, y = 1080, width = 1440, height = 900 }
	local right = { name = "right", x = 1920, y = 0, width = 1440, height = 900 }
	local s = world({ monitors = { top, bottom, right } })
	check(name(s.A.screen_in_dir(top, 1)) == "right", "an offset screen below does not steal Right")
	check(name(s.A.screen_in_dir(top, 1, "y")) == "bottom", "Down reaches the offset stack")
end

do
	local mid = dp3()
	local near = { name = "HDMI-A-1", x = 4480, y = 0, width = 1920, height = 1080, active_workspace = { id = 21 } }
	local far = { name = "DP-2", x = 6400, y = 0, width = 1920, height = 1080, active_workspace = { id = 31 } }
	local s = world({ monitors = { edp(), mid, far, near } })
	check(name(s.A.screen_in_dir(mid, 1)) == "HDMI-A-1", "three screens: the nearest one to the right wins")
	check(name(s.A.screen_in_dir(mid, -1)) == "eDP-1", "three screens: the nearest one to the left wins")
	check(s.A.screen_in_dir(s.named("eDP-1"), -1) == nil, "three screens: no wrap past the edge")
	check(name(s.A.screen_in_dir(s.named("DP-2"), 1, "next")) == "eDP-1", "three screens: next wraps from the last to the first")
	check(name(s.A.screen_in_dir(s.named("eDP-1"), -1, "next")) == "DP-2", "three screens: previous wraps from the first to the last")
	check(name(s.A.screen_in_dir(mid, 1, "next")) == "HDMI-A-1", "three screens: next follows the screens left to right")
end

do
	local s = world({})
	check(name(s.A.screen_in_dir("DP-3", 1)) == "eDP-1", "a screen given by name still finds the other one")
	check(name(s.A.screen_in_dir({ name = "eDP-1" }, 1)) == "DP-3", "a screen given without its geometry is looked up")
	check(name(s.A.screen_in_dir(s.named("eDP-1"), 1, "next")) == "DP-3", "two screens: next is the other one")
	check(name(s.A.screen_in_dir(s.named("DP-3"), 1, "next")) == "eDP-1", "two screens: next wraps back")
	check(s.A.screen_in_dir({ name = "HDMI-9" }, 1) == nil, "a screen that is gone moves nothing")
end

do
	local mons = { edp(), dp3() }
	local w = { address = "0xn", floating = false, workspace = { id = 3 }, monitor = "eDP-1" }
	local s = world({ monitors = mons, windows = { w }, active = w, focused = "eDP-1" })
	s.A.window_to_screen(-1)()
	check(w.workspace.id == 11, "two screens: the dead arrow still sends the window to the other screen")
	s.log = {}
	s.A.window_to_screen(1, "next")()
	check(#ops(s.log, "dsp.window.move") == 1, "next screen: the window moves")
end

do
	local mons = { edp(), dp3() }
	local w = { address = "0xt", floating = false, workspace = { id = 11 }, monitor = mons[2], at = { x = 1930, y = 10 }, size = { x = 1200, y = 1400 } }
	local s = world({ monitors = mons, windows = { w }, active = w, focused = "DP-3" })
	s.A.window_to_screen(-1)()
	local mv = ops(s.log, "dsp.window.move")
	check(#mv == 1 and mv[1].workspace == 3 and mv[1].follow == true, "tiled window goes to the shown workspace of the left screen and is followed")
	check(#ops(s.log, "dsp.window.resize") == 0, "tiled window: no resize")
	check(s.focus == "0xt", "tiled window keeps focus")
end

do
	local mons = { edp(), dp3() }
	local w = { address = "0xf", floating = true, workspace = { id = 11 }, monitor = mons[2], at = { x = 2000, y = 70 }, size = { x = 2400, y = 1300 } }
	local s = world({ monitors = mons, windows = { w }, active = w, focused = "DP-3" })
	s.A.window_to_screen(-1)()
	check(w.workspace.id == 3, "windowed: lands on the laptop's shown workspace")
	check(w.size.x == 1888 and w.size.y == 1048, "windowed: too big for the laptop, shrunk to fit inside a margin")
	check(w.at.x == 16 and w.at.y == 376, "windowed: centred stays centred inside the laptop's area")
	check(w.at.x >= 0 and w.at.x + w.size.x <= 1920 and w.at.y >= 360 and w.at.y + w.size.y <= 1440, "windowed: fully on the laptop")
	check(s.focus == "0xf", "windowed: focus stays on the moved window")
	w.monitor = mons[1]
	s.A.window_to_screen(1)()
	check(w.size.x == 2400 and w.size.y == 1300, "moving back restores the size before the laptop fitted it")
end

do
	local mons = { edp(), dp3() }
	mons[1].width, mons[1].height, mons[1].scale = 2560, 1440, 4 / 3
	local w = { address = "0xc", floating = true, workspace = { id = 11 }, monitor = mons[2], at = { 3680, 840 }, size = { 800, 600 } }
	local s = world({ monitors = mons, windows = { w }, active = w, focused = "DP-3" })
	s.A.window_to_screen(1)()
	check(#ops(s.log, "dsp.window.resize") == 0, "small windowed: no resize")
	check(w.at.x == 1120 and w.at.y == 840, "small windowed: bottom-right corner stays bottom-right")
	w.size = { x = 1910, y = 1070 }
	local _, _, _, _, resized = s.A.remap_floating_rect(w, mons[2], mons[1])
	check(not resized, "a window that fits needs no resize for a margin")
end

do
	local mons = { edp(), dp3() }
	mons[1].reserved = { top = 40 }
	local w = { address = "0xp", floating = true, pinned = true, workspace = { id = 3 }, monitor = mons[1], at = { x = 0, y = 400 }, size = { x = 480, y = 270 } }
	local s = world({ monitors = mons, windows = { w }, active = w, focused = "eDP-1" })
	s.A.window_to_screen(1)()
	local pins = ops(s.log, "dsp.window.pin")
	check(#pins == 2 and pins[1].action == "disable" and pins[2].action == "enable", "pinned: unpinned for the move and pinned again")
	local first_pin, move_at
	for i, a in ipairs(s.log) do
		if a.op == "dsp.window.pin" and not first_pin then
			first_pin = i
		end
		if a.op == "dsp.window.move" and a.args.workspace and not move_at then
			move_at = i
		end
	end
	check(first_pin and move_at and first_pin < move_at, "pinned: unpinned before it moves")
	check(w.pinned == true and w.workspace.id == 11, "pinned: ends pinned on the other screen")
	check(w.at.x == 1920 and w.at.y == 0, "pinned: the top-left corner stays top-left")
	check(s.focus == "0xp", "pinned: focus stays")
end

do
	local s = world({})
	s.A.window_to_screen(1)()
	check(#s.log == 0, "no active window: nothing happens")
end

do
	local W = world({}).W
	local p = W.plan_slot_move(4, {})
	check(p.mode == "direct" and p.dest == 4, "plan: free slot lands directly")
	p = W.plan_slot_move(3, { [2] = true, [3] = true })
	check(p.mode == "near" and p.dest == 4, "plan: taken, the nearest free slot to the right")
	p = W.plan_slot_move(3, { [3] = true, [4] = true, [5] = true })
	check(p.mode == "near" and p.dest == 2, "plan: taken, the nearest free slot to the left")
	p = W.plan_slot_move(3, { [3] = true })
	check(p.mode == "near" and p.dest == 4, "plan: a tie goes right")
	p = W.plan_slot_move(10, { [9] = true, [10] = true })
	check(p.mode == "near" and p.dest == 8, "plan: right edge looks left")
	p = W.plan_slot_move(3, { [3] = true, [4] = true, [5] = true, [1] = true, [2] = true })
	check(p.mode == "near" and p.dest == 6, "plan: past a run of taken slots")
	check(p.shifts == nil, "plan: nothing else is renumbered")
	local full = {}
	for n = 1, 10 do
		full[n] = true
	end
	p = W.plan_slot_move(6, full)
	check(p.mode == "swap" and p.dest == 6, "plan: all ten full swaps")
end

local function ws_world(slot, taken, extra)
	local mons = { edp(), dp3() }
	mons[1].active_workspace = { id = slot }
	local windows = {}
	local mine = { address = "0xm", workspace = { id = slot }, monitor = mons[1], at = { x = 100, y = 500 }, size = { x = 800, y = 600 } }
	if slot then
		windows[1] = mine
	end
	for _, n in ipairs(taken or {}) do
		windows[#windows + 1] = { address = string.format("0x%02d", n), workspace = { id = 10 + n }, monitor = mons[2], at = { x = 2000, y = 10 }, size = { x = 500, y = 500 } }
	end
	for _, w in ipairs(extra or {}) do
		windows[#windows + 1] = w
	end
	return world({ monitors = mons, windows = windows, active = mine, focused = "eDP-1" }), mine
end

do
	local mons = { edp(), dp3() }
	mons[1].active_workspace = { id = 5 }
	local s = world({ monitors = mons, windows = {}, focused = "eDP-1" })
	s.W.windows_to_screen(1)()
	check(#s.log == 0, "empty workspace: nothing happens")
end

do
	local s, mine = ws_world(4)
	s.W.windows_to_screen(1)()
	check(mine.workspace.id == 14, "free slot: 4 lands on 14")
	check(s.focus == "0xm", "free slot: the active window keeps focus")
	local f = ops(s.log, "dsp.focus")
	check(f[1] and f[1].workspace == 14, "free slot: the target shows the landed workspace")
end

do
	local s, mine = ws_world(3, { 2, 3 })
	s.W.windows_to_screen(1)()
	check(mine.workspace.id == 14 and on_ws(s, 14) == "0xm", "taken: lands alone in the nearest free slot, 14")
	check(on_ws(s, 13) == "0x03" and on_ws(s, 12) == "0x02", "taken: 13 and 12 keep their numbers")
	check(#ops(s.log, "dsp.window.move") == 1, "taken: only the moved workspace's window moves")
end

do
	local s, mine = ws_world(3, { 3, 4, 5 })
	s.W.windows_to_screen(1)()
	check(mine.workspace.id == 12 and on_ws(s, 12) == "0xm", "taken to the right: lands in 12")
	check(on_ws(s, 13) == "0x03" and on_ws(s, 14) == "0x04" and on_ws(s, 15) == "0x05", "taken to the right: 13, 14 and 15 untouched")
end

do
	local s, mine = ws_world(3, { 3 })
	s.W.windows_to_screen(1)()
	check(mine.workspace.id == 14 and on_ws(s, 13) == "0x03" and on_ws(s, 12) == "", "tie: lands right, 13 untouched")
end

do
	local mons = { edp(), dp3() }
	mons[1].active_workspace = { id = 10 }
	local mine = { address = "0xm", workspace = { id = 10 }, monitor = mons[1] }
	local s = world({
		monitors = mons,
		active = mine,
		focused = "eDP-1",
		windows = {
			mine,
			{ address = "0x09", workspace = { id = 19 }, monitor = mons[2] },
			{ address = "0x10", workspace = { id = 20 }, monitor = mons[2] },
		},
	})
	s.W.windows_to_screen(1)()
	check(on_ws(s, 18) == "0xm" and on_ws(s, 19) == "0x09" and on_ws(s, 20) == "0x10", "right edge: lands in 18, 19 and 20 untouched")
	local f = ops(s.log, "dsp.focus")
	check(f[1] and f[1].workspace == 18, "right edge: the target shows where it landed")
end

do
	local mons = { edp(), dp3() }
	mons[1].active_workspace = { id = 4 }
	local a = { address = "0xa", workspace = { id = 4 }, monitor = mons[1], at = { x = 960, y = 0 } }
	local b = { address = "0xb", workspace = { id = 4 }, monitor = mons[1], at = { x = 0, y = 540 } }
	local c = { address = "0xc", workspace = { id = 4 }, monitor = mons[1], at = { x = 0, y = 0 } }
	local f = { address = "0xf", floating = true, workspace = { id = 4 }, monitor = mons[1], at = { x = 10, y = 10 }, size = { x = 300, y = 200 } }
	local s = world({ monitors = mons, windows = { a, f, b, c }, active = a, focused = "eDP-1" })
	s.W.windows_to_screen(1)()
	local order = {}
	for _, mv in ipairs(ops(s.log, "dsp.window.move")) do
		if mv.workspace then
			order[#order + 1] = mv.window
		end
	end
	check(table.concat(order, ",") == "address:0xc,address:0xb,address:0xa,address:0xf", "windows move in layout order, left to right and top to bottom, floating last: " .. table.concat(order, ","))
	check(s.focus == "0xa", "layout order: the active window keeps focus")
end

do
	local taken = {}
	for n = 1, 10 do
		taken[n] = n
	end
	local s, mine = ws_world(6, taken)
	s.W.windows_to_screen(1)()
	check(mine.workspace.id == 16 and on_ws(s, 16) == "0xm", "full: mine land alone on 16")
	check(on_ws(s, 6) == "0x06", "full: 16's windows swap back to 6")
	for n = 1, 10 do
		if n ~= 6 then
			check(on_ws(s, 10 + n) == string.format("0x%02d", n), "full: workspace " .. (10 + n) .. " untouched")
		end
	end
end

do
	local mons = { edp(), dp3() }
	mons[1].active_workspace = { id = 2 }
	local float = { address = "0xf", floating = true, workspace = { id = 2 }, monitor = mons[1], at = { x = 1120, y = 840 }, size = { x = 800, y = 600 } }
	local tiled = { address = "0xt", workspace = { id = 2 }, monitor = mons[1] }
	local s = world({ monitors = mons, windows = { tiled, float }, active = tiled, focused = "eDP-1" })
	s.W.windows_to_screen(1)()
	check(float.workspace.id == 12 and tiled.workspace.id == 12, "both windows of the workspace move")
	check(float.at.x == 1920 + 2560 - 800 and float.at.y == 1440 - 600, "floating window inside the workspace is placed on the target screen")
	check(tiled.at == nil, "tiled window is not placed by hand")
	check(s.focus == "0xt", "the window that was active keeps focus")
end

do
	local mons = { edp(), dp3() }
	mons[1].active_workspace = { id = 2 }
	local pin = { address = "0xp", pinned = true, floating = true, workspace = { id = 2 }, monitor = mons[1] }
	local w = { address = "0xa", workspace = { id = 2 }, monitor = mons[1] }
	local s = world({ monitors = mons, windows = { pin, w }, active = w, focused = "eDP-1" })
	s.W.windows_to_screen(1)()
	check(w.workspace.id == 12 and pin.workspace.id == 2, "a pinned window stays with its screen")
end

do
	local mons = { edp(), dp3() }
	mons[1].active_workspace = { id = 3 }
	mons[2].active_workspace = { id = 13 }
	local mine = { address = "0xm", workspace = { id = 3 }, monitor = mons[1] }
	local theirs = { address = "0xo", floating = true, workspace = { id = 13 }, monitor = mons[2], at = { x = 1920, y = 0 }, size = { x = 600, y = 400 } }
	local s = world({ monitors = mons, windows = { mine, theirs }, active = mine, focused = "eDP-1", features = { per_monitor_ws = true, desktops = true } })
	s.W.windows_to_screen(1)()
	check(mine.workspace.id == 13 and theirs.workspace.id == 3, "desktops: the two screens swap the same desktop")
	check(theirs.at.x == 0 and theirs.at.y == 360, "desktops: the swapped floating window is placed on the laptop")
	check(s.focus == "0xm", "desktops: focus stays on the moved window")
end

do
	local mons = { edp(), dp3() }
	mons[1].active_workspace = { id = 3 }
	mons[2].active_workspace = { id = 1 }
	local mine = { address = "0xm", workspace = { id = 3 }, monitor = mons[1] }
	local s = world({ monitors = mons, windows = { mine }, active = mine, focused = "eDP-1", features = {} })
	s.W.windows_to_screen(1)()
	local m = ops(s.log, "dsp.workspace.move")
	check(#m == 1 and m[1].workspace == 3 and m[1].monitor == "DP-3", "global: the workspace itself moves to the other screen")
	check(#ops(s.log, "dsp.window.move") == 0, "global: windows are not moved one by one")
	check(s.focus == "0xm", "global: focus stays on the window")
end

do
	for k in pairs(package.loaded) do
		if k:match("^kuwai") then
			package.loaded[k] = nil
		end
	end
	local bins = { luciole = true, dolphin = true }
	package.loaded["kuwai.core"] = {
		home = "/home/u",
		has = function(b)
			return bins[b] == true
		end,
	}
	local apps = require("kuwai.apps")
	check(apps.files == "luciole", "files: luciole before dolphin")
	package.loaded["kuwai.apps"] = nil
	bins.luciole = nil
	check(require("kuwai.apps").files == "dolphin", "files: dolphin when luciole is missing")
end

for transform = 0, 7 do
	local m = dp3()
	m.transform, m.scale = transform, 2
	m.reserved = { top = 25, left = 10 }
	local s = world({ monitors = { m, edp() } })
	local u = s.A.usable(m)
	local odd = transform % 2 == 1
	check(u.w == (odd and 710 or 1270) and u.h == (odd and 1255 or 695), "logical size " .. transform)
	check(s.A.monitors_by_x()[1].name == "eDP-1", "spatial order")
end

do
	local left, above = edp(), dp3()
	left.transform, above.x = 1, 1500
	local s = world({ monitors = { left, above } })
	check(not s.A.screen_in_dir(left, -1, "y"), "rotated screen does not overlap the one above")
	local w = { address = "0xa", pinned = true, workspace = { id = 3 } }
	s = world({ windows = { w }, active = w })
	s.named("DP-3").active_workspace = nil
	s.A.window_to_screen(1)()
	check(#s.log == 0 and w.pinned, "missing workspace leaves the pin alone")
	s.named("DP-3").active_workspace = { id = 12 }
	s.A.window_to_screen(1)()
	check(w.workspace.id == 12 and w.pinned, "pin follows a moved window")
	s.A.carry = function() error("failed move") end
	check(not pcall(s.A.window_to_screen(1)) and w.pinned, "failed move restores pin")
	w.workspace, w.pinned = { id = -99 }, false
	s.named("eDP-1").active_workspace = w.workspace
	s.log = {}
	s.W.windows_to_screen(1)()
	check(#s.log == 0, "special workspace stays put")
end

if fails > 0 then
	os.exit(1)
end
print("ok test_monitor_moves")
