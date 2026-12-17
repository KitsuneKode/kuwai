package.path = "hypr/?.lua;hypr/?/init.lua;" .. package.path

local fails = 0
local function check(cond, what)
	if not cond then
		fails = fails + 1
		print("FAIL " .. what)
	end
end

local function session(opts)
	for k in pairs(package.loaded) do
		if k:match("^kuwai") then
			package.loaded[k] = nil
		end
	end
	_G.kuwai = nil
	local features = opts.features or { per_monitor_ws = true }
	local mons = {
		{ name = "eDP-1", description = "Laptop panel", x = 0, active_workspace = { id = opts.shown and opts.shown[1] or 1 }, special_workspace = { name = "" } },
		{ name = "DP-3", description = "Acer XV272U", x = 1920, active_workspace = { id = opts.shown and opts.shown[2] or 11 }, special_workspace = { name = "" } },
	}
	if opts.single then mons[2] = nil end
	if opts.third then mons[3] = opts.third end
	local focused = opts.focused or "eDP-1"
	for _, m in ipairs(mons) do
		if opts.special and opts.special[m.name] then
			m.special_workspace = { name = opts.special[m.name] }
		end
	end
	local windows = opts.windows or {}
	local log, cfg = {}, {}
	local function auto(name)
		return setmetatable({}, {
			__index = function(t, k)
				local v = auto(name .. "." .. k)
				rawset(t, k, v)
				return v
			end,
			__call = function(_, args)
				return { op = name, args = args }
			end,
		})
	end
	local function named(n)
		for _, m in ipairs(mons) do
			if m.name == n then
				return m
			end
		end
	end
	local function owner(id)
		if not features.per_monitor_ws then
			for _, m in ipairs(mons) do
				if m.active_workspace.id == id then
					return m
				end
			end
			return named(focused)
		end
		return id > 10 and named("DP-3") or named("eDP-1")
	end
	_G.hl = auto("hl")
	hl.dsp = auto("dsp")
	hl.get_monitors = function() return mons end
	hl.get_active_monitor = function() return named(focused) end
	hl.get_active_workspace = function() return named(focused).active_workspace end
	hl.get_workspaces = function() return opts.workspaces or {} end
	hl.get_windows = function() return windows end
	hl.on = function() end
	hl.timer = function() end
	hl.workspace_rule = function() return { set_enabled = function() end } end
	hl.dispatch = function(a)
		log[#log + 1] = a
		if a.op ~= "dsp.focus" and a.op ~= "dsp.workspace.toggle_special" then
			return
		end
		local args = a.args
		if a.op == "dsp.workspace.toggle_special" then
			named(focused).special_workspace = { name = "" }
		elseif args.workspace then
			if args.workspace == "previous_per_monitor" then return end
			local m = owner(args.workspace)
			focused = m.name
			m.active_workspace = { id = args.workspace }
			if opts.hides_special then
				m.special_workspace = { name = "" }
			end
		elseif args.monitor then
			focused = args.monitor
		elseif args.window then
			for _, w in ipairs(windows) do
				if "address:" .. w.address == args.window then
					focused = owner(w.workspace.id).name
				end
			end
		end
	end
	local state = opts.state or {}
	local K = {
		state = state,
		feature = function(f) return features[f] == true end,
		set_state = function(k, v) state[k] = v ~= nil and tostring(v) or nil end,
		get = function(key) assert(key == "cursor.no_warps"); return opts.no_warps end,
		config = function(c) cfg[#cfg + 1] = c.cursor and c.cursor.no_warps end,
	}
	setmetatable(K, { __index = function(_, k) return auto("K." .. k) end })
	package.loaded["kuwai.core"] = K
	require("kuwai.workspaces")
	log = {}
	return {
		log = function() return log end,
		cfg = cfg, state = state, mons = mons,
		focused = function() return focused end,
		special = function(n) return named(n).special_workspace.name end,
	}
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

local function last_focus(log)
	local f = ops(log, "dsp.focus")
	return f[#f]
end

do
	local s = session({ focused = "eDP-1" })
	kuwai.show_ws("DP-3", 13)
	local f = ops(s.log(), "dsp.focus")
	check(#f == 1 and f[1].workspace == 13, "another workspace on a screen: one focus of that workspace")
	check(s.focused() == "DP-3", "another workspace on the other screen: focus lands on that screen")
	check(#ops(s.log(), "dsp.workspace.toggle_special") == 0, "no special open: nothing toggled")
end

do
	local s = session({
		focused = "DP-3",
		windows = {
			{ address = "0xa", workspace = { id = 1 }, focus_history_id = 3 },
			{ address = "0xb", workspace = { id = 1 }, focus_history_id = 1 },
			{ address = "0xc", workspace = { id = 11 }, focus_history_id = 0 },
		},
	})
	kuwai.show_ws("eDP-1", 1)
	local f = ops(s.log(), "dsp.focus")
	check(#f == 1 and f[1].window == "address:0xb", "current pill with windows: its last used window takes the keys")
	check(not f[1] or f[1].workspace == nil, "current pill never focuses its own workspace (back-and-forth would leave it)")
	check(s.cfg[1] == true and s.cfg[#s.cfg] == false, "current pill: the pointer is not warped into the window")
	check(s.focused() == "eDP-1", "current pill with windows: focus moves to that screen")
end

do
	local s = session({ focused = "eDP-1" })
	kuwai.show_ws("DP-3", 11)
	local f = ops(s.log(), "dsp.focus")
	check(#f == 1 and f[1].monitor == "DP-3", "current pill, empty workspace: the screen is focused")
end

do
	local s = session({ focused = "eDP-1", special = { ["eDP-1"] = "special:special" } })
	kuwai.show_ws("eDP-1", 1)
	local t = ops(s.log(), "dsp.workspace.toggle_special")
	check(#t == 1 and t[1] == "special", "current pill under an open scratchpad: the scratchpad closes")
	check((s.log()[#s.log()] or {}).op == "dsp.workspace.toggle_special", "the scratchpad closes after focus is on its screen")
	check(s.special("eDP-1") == "", "current pill under an open scratchpad: no special left open")
end

do
	local s = session({ focused = "eDP-1", special = { ["eDP-1"] = "special:special" }, hides_special = true })
	kuwai.show_ws("eDP-1", 4)
	check(#ops(s.log(), "dsp.workspace.toggle_special") == 0, "another workspace already hides the scratchpad: it is not toggled back open")
	check(s.special("eDP-1") == "", "another workspace under an open scratchpad: no special left open")
end

do
	local s = session({ focused = "eDP-1", special = { ["DP-3"] = "special:console" } })
	kuwai.show_ws("eDP-1", 2)
	check(#ops(s.log(), "dsp.workspace.toggle_special") == 0, "a scratchpad on the other screen is left alone")
end

do
	local s = session({ focused = "eDP-1", features = { per_monitor_ws = true, desktops = true } })
	kuwai.desktop(4, "DP-3")
	local f = ops(s.log(), "dsp.focus")
	check(#f == 2 and f[1].workspace == 4 and f[2].workspace == 14, "desktops: the other screen switches first, the clicked one last")
	check(s.focused() == "DP-3", "desktops: a click on the other screen's island ends there")
end

do
	local s = session({ focused = "DP-3", features = { per_monitor_ws = true, desktops = true } })
	kuwai.desktop(4)
	check((last_focus(s.log()) or {}).workspace == 14 and s.focused() == "DP-3", "desktops from a key: ends on the screen you were on")
end

do
	local s = session({ focused = "eDP-1", shown = { 2, 12 }, features = { per_monitor_ws = true, desktops = true } })
	kuwai.desktop(2, "DP-3")
	local f = ops(s.log(), "dsp.focus")
	check(#f == 1 and f[1].monitor == "DP-3", "desktops, current desktop clicked on the other screen: that screen takes focus")
end

do
	local s = session({ focused = "DP-3", shown = { 1, 2 }, features = {} })
	kuwai.show_ws("DP-3", 1)
	check((last_focus(s.log()) or {}).workspace == 1 and s.focused() == "eDP-1", "global: a pill for a workspace shown elsewhere goes to it on its screen")
end

do
	local s = session({ shown = { 3, 12 } })
	kuwai.workspaces.focus(2)()
	check(s.focused() == "eDP-1" and s.mons[1].active_workspace.id == 2, "first press goes to the local slot")
	kuwai.workspaces.focus(2)()
	check(s.focused() == "DP-3" and last_focus(s.log()).monitor == "DP-3", "second press focuses the visible slot")
	kuwai.workspaces.focus(2)()
	check(s.focused() == "eDP-1", "repeats wrap")
end

do
	local s = session({ shown = { 3, 12 }, special = { ["eDP-1"] = "special:console" } })
	kuwai.workspaces.focus(3)()
	check(s.special("eDP-1") == "" and not last_focus(s.log()), "repeating closes the console first")
	kuwai.workspaces.focus(3)()
	check(last_focus(s.log()).monitor == "DP-3" and s.mons[2].active_workspace.id == 12, "no matching slot leaves the other screen alone")
end

do
	local s = session({ shown = { 3, 12 }, no_warps = true, workspaces = { { id = 13, windows = 1, name = "13" } },
		windows = { { address = "0xa", workspace = { id = 13 } } } })
	kuwai.workspaces.focus(3)()
	check(last_focus(s.log()).window == "address:0xa" and s.mons[2].active_workspace.id == 13, "busy hidden slot lands on its last window")
	check(s.cfg[1] == false and s.cfg[2] == true, "keyboard focus warps then restores the preference")
	hl.dispatch = function() error("failed focus") end
	check(not pcall(require("kuwai.actions").focus_screen(1)) and s.cfg[3] == false and s.cfg[4] == true, "failed focus restores warps")
end

do
	local s = session({ shown = { 3, 12 }, third = { name = "DP-4", x = 3840, active_workspace = { id = 23 } } })
	kuwai.workspaces.focus(3)()
	check(s.focused() == "DP-4" and #s.log() == 1, "skip the intervening screen with an empty slot")
end

for _, opts in ipairs({ { single = true }, { features = {} } }) do
	local s = session(opts)
	kuwai.workspaces.focus(1)()
	check(last_focus(s.log()).workspace == "previous_per_monitor", "single and global go back")
end

do
	local features = { per_monitor_ws = true, desktops = true }
	local s = session({ features = features, shown = { 4, 11 }, no_warps = true })
	kuwai.desktop(4)
	check(s.focused() == "eDP-1" and s.mons[2].active_workspace.id == 14, "sync returns to an already visible desktop")
	check(#s.cfg == 0, "sync preserves disabled warps")
	kuwai.desktop(2)
	check(s.state.desktop_prev == "4", "previous desktop saved")
	s = session({ features = features, shown = { 2, 12 }, state = s.state })
	kuwai.ws_back()
	check(s.mons[1].active_workspace.id == 4 and s.mons[2].active_workspace.id == 14, "back after reload synchronises every screen")
	kuwai.workspaces.focus(4)()
	check(s.focused() == "DP-3" and s.state.desktop_prev == "2", "repeated desktop focuses the other screen without changing history")
end

if fails > 0 then
	os.exit(1)
end
print("ok test_workspace_click")
