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
	local active_ws = { id = opts.here or 1 }
	local windows = opts.windows or {}
	local active
	local log = {}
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
	local function by_addr(matcher)
		for _, w in ipairs(windows) do
			if "address:" .. w.address == matcher then
				return w
			end
		end
	end
	local mons = { { name = "eDP-1", x = 0, active_workspace = active_ws, special_workspace = { name = "" } } }
	_G.hl = auto("hl")
	hl.dsp = auto("dsp")
	hl.get_monitors = function() return mons end
	hl.get_active_monitor = function() return mons[1] end
	hl.get_active_workspace = function() return active_ws end
	hl.get_active_window = function() return active end
	hl.get_workspaces = function() return {} end
	hl.get_windows = function() return windows end
	hl.on = function() end
	hl.timer = function() end
	hl.workspace_rule = function() return { set_enabled = function() end } end
	hl.dispatch = function(a)
		log[#log + 1] = a
		if a.op == "dsp.window.move" then
			local w = by_addr(a.args.window)
			if w then
				local ws = a.args.workspace
				w.workspace = type(ws) == "number" and { id = ws, name = tostring(ws) } or { id = -99, name = ws }
			end
		end
	end
	local notes = {}
	local K = {
		state = {},
		feature = function() return false end,
		set_state = function() end,
		notify = function(text) notes[#notes + 1] = text end,
		json_str = function(v) return '"' .. tostring(v) .. '"' end,
	}
	setmetatable(K, { __index = function(_, k) return auto("K." .. k) end })
	package.loaded["kuwai.core"] = K
	local W = require("kuwai.workspaces")
	W = type(W) == "table" and W.minimize and W or kuwai.workspaces
	return {
		W = W,
		focus = function(addr)
			for _, w in ipairs(windows) do
				if w.address == addr then
					active = w
				end
			end
		end,
		reset = function() log = {} end,
		log = function() return log end,
		notes = notes,
		ws_of = function(addr)
			for _, w in ipairs(windows) do
				if w.address == addr then
					return w.workspace.id
				end
			end
		end,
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

local function win(addr, id, hist)
	return { address = addr, workspace = { id = id, name = tostring(id) }, focus_history_id = hist }
end

do
	local s = session({ here = 5, windows = { win("0xa", 2, 0), win("0xb", 12, 1), win("0xc", 5, 2) } })
	for _, a in ipairs({ "0xa", "0xb", "0xc" }) do
		s.focus(a)
		s.W.minimize()
	end
	check(s.ws_of("0xa") == -99 and s.ws_of("0xb") == -99, "minimize tucks windows into special:minimized")
	local json = kuwai.minimized_json()
	check(json:find('"0xc","from_ws":5', 1, true) and json:find('"0xa","from_ws":2', 1, true), "minimized_json keeps each window's origin")
	check(json:find("0xc") < json:find("0xb") and json:find("0xb") < json:find("0xa"), "minimized_json is most recently minimized first")
	s.reset()
	s.W.restore_all()
	check(s.ws_of("0xa") == 2, "restore all: a window goes back to its own workspace")
	check(s.ws_of("0xb") == 12, "restore all: a window from the other screen goes back there")
	check(s.ws_of("0xc") == 5, "restore all: a window minimized here comes back here")
	local moves = ops(s.log(), "dsp.window.move")
	check(#moves == 3, "restore all: one move per window")
	for _, m in ipairs(moves) do
		check(m.follow == false, "restore all: moves never drag the view along")
	end
	local f = ops(s.log(), "dsp.focus")
	check(#f == 1 and f[1].window == "address:0xc", "restore all: focus stays here on the window that landed here")
end

do
	local s = session({ here = 7, windows = { win("0xa", 2, 0), win("0xb", 3, 1) } })
	s.focus("0xa")
	s.W.minimize()
	s.focus("0xb")
	s.W.minimize()
	s.reset()
	s.W.restore_all()
	check(s.ws_of("0xa") == 2 and s.ws_of("0xb") == 3, "restore all from elsewhere: each goes home")
	local f = ops(s.log(), "dsp.focus")
	check(#f == 1 and f[1].window == "address:0xb", "restore all with nothing landing here: focus the most recently minimized")
end

do
	local s = session({ here = 4, windows = {
		{ address = "0xd", workspace = { id = -99, name = "special:minimized" }, focus_history_id = 0 },
		{ address = "0xe", workspace = { id = -99, name = "special:minimized" }, focus_history_id = 1 },
	} })
	s.W.restore_all()
	check(s.ws_of("0xd") == 4 and s.ws_of("0xe") == 4, "restore all with no recorded origin: windows come to the current workspace")
	check(#ops(s.log(), "dsp.focus") == 1, "restore all with no recorded origin: one focus")
end

do
	local s = session({ here = 3, windows = { win("0xa", 2, 0) } })
	s.focus("0xa")
	s.W.minimize()
	s.reset()
	s.W.restore()
	check(s.ws_of("0xa") == 3, "Super+Shift+O still brings the last one to the current workspace")
end

do
	local s = session({ here = 3, windows = {} })
	s.W.restore_all()
	check(#ops(s.log(), "dsp.window.move") == 0 and s.notes[1] == "Nothing minimized", "restore all with nothing minimized says so and moves nothing")
end

if fails > 0 then
	os.exit(1)
end
print("ok test_minimize_restore")
