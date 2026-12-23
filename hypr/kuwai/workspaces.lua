local K = require("kuwai.core")
local A = require("kuwai.actions")

local W = {}
local dsp = hl.dsp

local function raw_ident(m)
	if not m then
		return "?"
	end
	local d = (m.description and m.description ~= "") and m.description or ""
	if d == "" then
		local parts = {}
		if m.make and m.make ~= "" then
			parts[#parts + 1] = m.make
		end
		if m.model and m.model ~= "" then
			parts[#parts + 1] = m.model
		end
		d = table.concat(parts, " ")
	end
	if m.serial and m.serial ~= "" and d ~= "" and not d:find(m.serial, 1, true) then
		d = d .. " " .. m.serial
	end
	return d ~= "" and d or (m.name or "?")
end

local function ident_collides(m, mons)
	local mine = raw_ident(m)
	for _, o in ipairs(mons or hl.get_monitors() or {}) do
		if o.name ~= m.name and raw_ident(o) == mine then
			return true
		end
	end
	return false
end

local function desc_collides(m, mons)
	local d = m and m.description or ""
	if d == "" then
		return true
	end
	for _, o in ipairs(mons or hl.get_monitors() or {}) do
		if o.name ~= m.name then
			local od = o.description or ""
			if od == d or (od ~= "" and (od:sub(1, #d) == d or d:sub(1, #od) == od)) then
				return true
			end
		end
	end
	return false
end

local function ident(m, mons)
	local base = raw_ident(m)
	if m and m.name and ident_collides(m, mons) then
		return base .. "@" .. m.name
	end
	return base
end

local function monitor_sel(m, mons)
	if desc_collides(m, mons) then
		return m.name
	end
	return "desc:" .. m.description
end

local function is_internal(m)
	local n = m and m.name or ""
	return n:match("^eDP") ~= nil or n:match("^LVDS") ~= nil or n:match("^DSI") ~= nil
end

local function has_internal(mons)
	for _, o in ipairs(mons or hl.get_monitors() or {}) do
		if is_internal(o) then
			if K.state["wsinternal"] ~= "1" then
				K.set_state("wsinternal", "1")
			end
			return true
		end
	end
	return K.state["wsinternal"] == "1"
end

function W.block(m)
	if not K.feature("per_monitor_ws") or not m then
		return 0
	end
	if is_internal(m) then
		return 0
	end
	local mons = hl.get_monitors() or {}
	local internal_present = has_internal(mons)
	local plain_key = "wsblock." .. raw_ident(m):gsub("[^%w]", "_")
	local disambig_key = m.name and ("wsblock." .. (raw_ident(m) .. "@" .. m.name):gsub("[^%w]", "_")) or plain_key
	local key = "wsblock." .. ident(m, mons):gsub("[^%w]", "_")
	if key == plain_key and disambig_key ~= plain_key and K.state[disambig_key] ~= nil then
		key = disambig_key
	end
	local b = tonumber(K.state[key])
	if b and not (b == 0 and internal_present) then
		return b
	end
	if key ~= plain_key then
		local prev_plain = tonumber(K.state[plain_key])
		local prev_base = tonumber(K.state["wsbase." .. (m.name or "")])
		if prev_plain ~= nil and not (prev_plain == 0 and internal_present) and prev_base ~= nil and prev_base == prev_plain * 10 then
			local taken = false
			for _, o in ipairs(mons) do
				if o.name ~= m.name then
					local ok_key = "wsblock." .. ident(o, mons):gsub("[^%w]", "_")
					if tonumber(K.state[ok_key]) == prev_plain then
						taken = true
					end
				end
			end
			if not taken then
				K.set_state(key, prev_plain)
				return prev_plain
			end
		end
	end
	local used = {}
	if internal_present then
		used[0] = true
	end
	for k, v in pairs(K.state) do
		if k:match("^wsblock%.") then
			used[tonumber(v) or -1] = true
		end
	end
	b = 0
	while used[b] do
		b = b + 1
	end
	K.set_state(key, b)
	return b
end

function W.base(m)
	return W.block(m or hl.get_active_monitor()) * 10
end

local rules = {}
local function claim(m)
	if not m then
		return
	end
	local mons = hl.get_monitors() or {}
	if K.state["wsbase." .. m.name] ~= tostring(W.base(m)) then
		K.set_state("wsbase." .. m.name, W.base(m))
	end
	if not K.feature("per_monitor_ws") then
		return
	end
	local base = W.base(m)
	local sel = monitor_sel(m, mons)
	for n = 1, 10 do
		local id = tostring(base + n)
		local cur = rules[id]
		if cur and cur.sel ~= sel then
			pcall(function()
				cur.handle:set_enabled(false)
			end)
			rules[id] = nil
			cur = nil
		end
		if not cur then
			local spec = { workspace = id, monitor = sel, default = (n == 1) }
			local ok, h = pcall(hl.workspace_rule, spec)
			if ok then
				rules[id] = { handle = h, sel = sel }
			end
		end
	end
	for _, ws in ipairs(hl.get_workspaces() or {}) do
		if ws.id and ws.id > base and ws.id <= base + 10 and ws.name ~= tostring(ws.id) then
			hl.dispatch(dsp.workspace.rename({ workspace = ws.id, name = tostring(ws.id) }))
		end
	end
end

local function reclaim(m)
	local base = W.base(m)
	for _, ws in ipairs(hl.get_workspaces() or {}) do
		if ws.id and ws.id > base and ws.id <= base + 10 and ws.monitor and ws.monitor.name ~= m.name then
			hl.dispatch(dsp.workspace.move({ workspace = ws.id, monitor = m.name }))
		end
	end
end

for _, m in ipairs(hl.get_monitors() or {}) do
	claim(m)
end
hl.on("monitor.added", function(m)
	for _, o in ipairs(hl.get_monitors() or {}) do
		claim(o)
	end
	if K.feature("per_monitor_ws") then
		reclaim(m)
	end
end)

function W.ws(n)
	return W.base() + n
end

local function desktops()
	return K.feature("desktops") and K.feature("per_monitor_ws")
end
W.desktops = desktops
K.set_state("workspace_model", desktops() and "desktops" or (K.feature("per_monitor_ws") and "per_screen" or "global"))

function W.current()
	local cur = hl.get_active_workspace()
	local base = W.base()
	local id = cur and cur.id or 0
	if id > base and id <= base + 10 then
		return id - base
	end
	return 1
end

local function showing(m)
	local ws = m and m.active_workspace
	return ws and ws.id
end

local function show(m, id)
	if showing(m) ~= id then
		hl.dispatch(dsp.focus({ workspace = id }))
	end
end

local function monitor_named(name)
	for _, m in ipairs(hl.get_monitors() or {}) do
		if m.name == name then
			return m
		end
	end
end

local function last_window(id)
	local best
	for _, w in ipairs(hl.get_windows() or {}) do
		if w.workspace and w.workspace.id == id and (not best or (w.focus_history_id or 99) < (best.focus_history_id or 99)) then
			best = w
		end
	end
	return best
end

local function dismiss_special(m)
	local sp = m and (m.special_workspace or m.active_special_workspace)
	local name = sp and sp.name or ""
	if name ~= "" then
		hl.dispatch(dsp.workspace.toggle_special((name:gsub("^special:", ""))))
		return true
	end
end

local function focus_slot(m, id)
	local w = last_window(id)
	hl.dispatch(w and dsp.focus({ window = "address:" .. tostring(w.address) }) or dsp.focus({ monitor = m.name }))
end

local function land(m, id)
	if showing(m) ~= id then
		hl.dispatch(dsp.focus({ workspace = id }))
	else
		A.with_no_warps(function() focus_slot(m, id) end)
	end
	dismiss_special(monitor_named(m.name))
end

function W.go(n, on)
	n = math.max(1, math.min(10, n))
	local here = on or hl.get_active_monitor()
	if not desktops() then
		local put = on and land or show
		put(here, W.base(here) + n)
		return
	end
	local was = W.current()
	A.with_no_warps(function()
		for _, m in ipairs(hl.get_monitors() or {}) do
			if not here or m.name ~= here.name then
				show(m, W.base(m) + n)
			end
		end
		if here then
			local id = W.base(here) + n
			if showing(here) == id then
				focus_slot(here, id)
			else
				show(here, id)
			end
			if on then
				dismiss_special(monitor_named(here.name))
			end
		end
	end)
	if was ~= n then
		K.set_state("desktop_prev", was)
	end
	K.set_state("desktop", n)
end

function W.back(here)
	if desktops() then
		local prev = tonumber(K.state.desktop_prev)
		if prev then
			W.go(prev, here)
		end
	else
		hl.dispatch(dsp.focus({ workspace = "previous_per_monitor" }))
	end
end

local function occupied()
	local busy = {}
	for _, ws in ipairs(hl.get_workspaces() or {}) do
		if ws.id and (ws.windows or 0) > 0 then
			busy[ws.id] = true
		end
	end
	return busy
end

local function next_slot(here, mons, n)
	local busy = occupied()
	for i, m in ipairs(mons) do
		if m.name == here.name then
			for step = 1, #mons - 1 do
				local target = mons[(i + step - 1) % #mons + 1]
				local id = W.base(target) + n
				if showing(target) == id or busy[id] then
					show(target, id)
					focus_slot(target, id)
					return
				end
			end
			hl.dispatch(dsp.focus({ monitor = mons[i % #mons + 1].name }))
			return
		end
	end
end

function W.focus(n)
	return function()
		local here = hl.get_active_monitor()
		if showing(here) ~= W.ws(n) then
			W.go(n)
		elseif not dismiss_special(here) then
			local mons = A.monitors_by_x()
			if K.feature("per_monitor_ws") and #mons >= 2 then
				A.with_no_warps(function() next_slot(here, mons, n) end, false)
			else
				W.back(here)
			end
		end
	end
end

function W.send(n, follow)
	return function()
		hl.dispatch(dsp.window.move({ workspace = W.ws(n), follow = false }))
		if follow then
			W.go(n)
		end
	end
end

function W.step(delta, carry, on)
	return function()
		local m = on or hl.get_active_monitor()
		local base = W.base(m)
		local cur = showing(m)
		local id = (cur and cur > 0) and cur or (base + 1)
		if id <= base or id > base + 10 then
			id = base + 1 - (delta > 0 and 1 or -1)
		end
		local n = math.max(1, math.min(10, (id - base) + delta))
		if base + n == id then
			return
		end
		if carry then
			hl.dispatch(dsp.window.move({ workspace = base + n, follow = false }))
		end
		if desktops() then
			W.go(n)
		else
			show(m, base + n)
		end
	end
end

function W.busy(delta)
	return function()
		local busy = occupied()
		local base = W.base()
		local function is_busy(n)
			if busy[base + n] then
				return true
			end
			if desktops() then
				for _, m in ipairs(hl.get_monitors() or {}) do
					if busy[W.base(m) + n] then
						return true
					end
				end
			end
			return false
		end
		local id = showing(hl.get_active_monitor()) or 0
		local n = (id > base and id <= base + 10) and (id - base) or (delta > 0 and 0 or 11)
		n = n + delta
		while n >= 1 and n <= 10 do
			if is_busy(n) then
				W.go(n)
				return
			end
			n = n + delta
		end
	end
end

function W.empty()
	return function()
		local base = W.base()
		local used = occupied()
		for n = 1, 10 do
			local empty = not used[base + n]
			if empty and desktops() then
				for _, m in ipairs(hl.get_monitors() or {}) do
					if used[W.base(m) + n] then
						empty = false
					end
				end
			end
			if empty then
				W.go(n)
				return
			end
		end
	end
end

W.cycle = { "scrolling", "dwindle", "monocle", "floating" }
local layout_rules, float_rules = {}, {}

local function set_layout(id, name, quiet)
	local key = tostring(id)
	if layout_rules[key] then
		pcall(function()
			layout_rules[key]:set_enabled(false)
		end)
		layout_rules[key] = nil
	end
	if float_rules[key] then
		pcall(function()
			float_rules[key]:set_enabled(false)
		end)
		float_rules[key] = nil
	end
	local tiled = (name == "floating") and "scrolling" or name
	local ok, h = pcall(hl.workspace_rule, { workspace = key, layout = tiled })
	if ok then
		layout_rules[key] = h
	end
	if name == "floating" then
		local ok2, r = pcall(hl.window_rule, { name = "kuwai-floatws-" .. key, match = { workspace = key }, float = true })
		if ok2 then
			float_rules[key] = r
		end
		if not quiet then
			local pending = {}
			for _, w in ipairs(hl.get_workspace_windows(id) or {}) do
				if not w.floating then pending[#pending + 1] = w end
			end
			for i, w in ipairs(pending) do
				local s = "address:" .. w.address
				hl.dispatch(dsp.window.tag({ window = s, tag = "+kuwai-floated" }))
				hl.dispatch(dsp.window.float({ window = s, action = "enable" }))
				if #pending > 1 and w.monitor and w.size then
					local x, y = A.float_slot(A.usable(w.monitor), w.size, i, #pending)
					hl.dispatch(dsp.window.move({ window = s, x = x, y = y }))
				end
			end
		end
	elseif not quiet then
		for _, w in ipairs(hl.get_workspace_windows(id) or {}) do
			local tags = type(w.tags) == "table" and table.concat(w.tags, " ") or tostring(w.tags or "")
			if w.floating and tags:find("kuwai%-floated") then
				local s = "address:" .. w.address
				hl.dispatch(dsp.window.tag({ window = s, tag = "-kuwai-floated" }))
				hl.dispatch(dsp.window.float({ window = s, action = "disable" }))
			end
		end
	end
end

if K.feature("layouts") then
	for k, v in pairs(K.state) do
		local id = k:match("^layout%.(%-?%d+)$")
		if id then
			set_layout(tonumber(id), v, true)
		end
	end
end

local function choose_layout(ws, name)
	set_layout(ws.id, name)
	K.set_state("layout." .. ws.id, name)
	local label = ({ scrolling = "Scrolling", dwindle = "Split tiles", monocle = "One at a time", floating = "Floating" })[name]
	K.notify("Workspace " .. (ws.id - W.base()) .. " — " .. (label or name), 1200, "ok", "squares-four")
end

function W.toggle_tiles()
	local ws = hl.get_active_workspace()
	if not ws or not ws.id or ws.id <= 0 then return end
	local current = K.state["layout." .. ws.id] or ws.tiled_layout
	choose_layout(ws, current == "scrolling" and "dwindle" or "scrolling")
end

function W.layout_next(dir)
	return function()
		local ws = hl.get_active_workspace()
		if not ws or not ws.id or ws.id <= 0 then
			return
		end
		local cur = K.state["layout." .. ws.id] or ws.tiled_layout or "scrolling"
		local i = 1
		for j, n in ipairs(W.cycle) do
			if n == cur then
				i = j
			end
		end
		local nxt = W.cycle[((i - 1 + (dir or 1)) % #W.cycle) + 1]
		choose_layout(ws, nxt)
	end
end

function W.next(forward)
	return function()
		local w = hl.get_active_window()
		if w and w.group and (w.group.size or 0) > 1 then
			hl.dispatch(forward and dsp.group.next() or dsp.group.prev())
			return
		end
		local ws = hl.get_active_workspace()
		local lay = ws and ws.tiled_layout
		if lay == "monocle" then
			hl.dispatch(dsp.layout(forward and "cyclenext" or "cycleprev"))
		elseif lay == "scrolling" and not (w and w.floating) then
			hl.dispatch(dsp.layout(forward and "focus r" or "focus l"))
		else
			hl.dispatch(dsp.window.cycle_next({ next = forward }))
		end
	end
end

function W.arrange()
	local ws = hl.get_active_workspace()
	local lay = ws and ws.tiled_layout
	if lay == "dwindle" then
		hl.dispatch(dsp.layout("togglesplit"))
	elseif lay == "scrolling" then
		hl.dispatch(dsp.layout("consume_or_expel prev"))
	elseif lay == "monocle" then
		hl.dispatch(dsp.layout("cyclenext"))
	elseif lay == "master" then
		hl.dispatch(dsp.layout("swapwithmaster"))
	end
end

local function windows_on(name)
	local out = {}
	for _, w in ipairs(hl.get_windows() or {}) do
		if w.workspace and w.workspace.name == name then
			out[#out + 1] = w
		end
	end
	return out
end

if K.feature("quake") then
	pcall(hl.window_rule, {
		name = "kuwai-console",
		match = { class = "^(kuwai-console)$" },
		workspace = "special:console",
		float = true,
		size = "monitor_w*0.72 monitor_h*0.5",
		move = "(monitor_w*0.14) 56",
		no_shadow = false,
	})
	pcall(hl.workspace_rule, { workspace = "special:console", gaps_out = 0, animation = "slidevert" })
end

function W.console()
	hl.dispatch(dsp.workspace.toggle_special("console"))
	if #windows_on("special:console") == 0 then
		hl.exec_cmd((K.apps.terminal_raw or "kitty") .. " --class kuwai-console")
	end
end

local hidden = {}

function W.close_special(keep_name)
	for _, m in ipairs(hl.get_monitors() or {}) do
		local sp = m.special_workspace or m.active_special_workspace
		local name = sp and sp.name or ""
		if name ~= "" and name ~= keep_name then
			local short = name:gsub("^special:", "")
			if short ~= "" then
				hl.dispatch(dsp.workspace.toggle_special(short))
			end
		end
	end
end

function W.focus_window(matcher)
	W.close_special(nil)
	hl.dispatch(dsp.focus({ window = matcher }))
end

function W.minimize()
	local w = hl.get_active_window()
	if not w then
		return
	end
	local ws_id = w.workspace and w.workspace.id or 1
	hidden[#hidden + 1] = { addr = w.address, from_ws = ws_id, at = os.time() }
	hl.dispatch(dsp.window.move({ window = "address:" .. w.address, workspace = "special:minimized", follow = false }))
end

function W.restore()
	local present = {}
	for _, w in ipairs(windows_on("special:minimized")) do
		present[w.address] = w
	end
	local target
	while #hidden > 0 and not target do
		local entry = table.remove(hidden)
		local addr = type(entry) == "table" and entry.addr or entry
		target = present[addr]
	end
	if not target then
		for _, w in pairs(present) do
			if not target or (w.focus_history_id or 99) < (target.focus_history_id or 99) then
				target = w
			end
		end
	end
	if not target then
		K.notify("Nothing minimized", 1200, "info", "minus-square")
		return
	end
	W.close_special(nil)
	local ws = hl.get_active_workspace()
	hl.dispatch(dsp.window.move({ window = "address:" .. target.address, workspace = ws and ws.id or 1 }))
	hl.dispatch(dsp.focus({ window = "address:" .. target.address }))
end

function W.minimized_json()
	local present = {}
	local list = windows_on("special:minimized")
	for _, w in ipairs(list) do
		present[w.address] = w
	end
	local ordered, seen = {}, {}
	for i = #hidden, 1, -1 do
		local entry = hidden[i]
		local addr = type(entry) == "table" and entry.addr or entry
		if addr and present[addr] and not seen[addr] then
			seen[addr] = true
			ordered[#ordered + 1] = {
				address = addr,
				from_ws = type(entry) == "table" and (entry.from_ws or 0) or 0,
				at = type(entry) == "table" and (entry.at or 0) or 0,
			}
		end
	end
	table.sort(list, function(a, b)
		return (a.focus_history_id or 99) < (b.focus_history_id or 99)
	end)
	for _, w in ipairs(list) do
		if not seen[w.address] then
			seen[w.address] = true
			ordered[#ordered + 1] = { address = w.address, from_ws = 0, at = 0 }
		end
	end
	local out = {}
	for _, item in ipairs(ordered) do
		out[#out + 1] = ('{"address":%s,"from_ws":%d,"at":%d}'):format(K.json_str(item.address), item.from_ws, item.at)
	end
	return "[" .. table.concat(out, ",") .. "]"
end

function W.restore_all()
	local list = windows_on("special:minimized")
	if #list == 0 then
		K.notify("Nothing minimized", 1200, "info", "minus-square")
		return
	end
	W.close_special(nil)
	local ws = hl.get_active_workspace()
	local here = ws and ws.id or 1
	if type(here) ~= "number" or here <= 0 then
		here = 1
	end
	local origin, rank = {}, {}
	for i, entry in ipairs(hidden) do
		if type(entry) == "table" and entry.addr then
			origin[entry.addr] = entry.from_ws
			rank[entry.addr] = i
		end
	end
	hidden = {}
	table.sort(list, function(a, b)
		return (rank[a.address] or 0) > (rank[b.address] or 0)
	end)
	local stay, first
	for _, w in ipairs(list) do
		local home = origin[w.address]
		local target = (type(home) == "number" and home > 0 and home == math.floor(home)) and home or here
		hl.dispatch(dsp.window.move({ window = "address:" .. w.address, workspace = target, follow = false }))
		first = first or w
		if target == here and not stay then
			stay = w
		end
	end
	local focus = stay or first
	if focus then
		hl.dispatch(dsp.focus({ window = "address:" .. focus.address }))
	end
end

_G.kuwai = _G.kuwai or {}
kuwai.workspaces = W
kuwai.minimized_json = W.minimized_json
local function key_of(m)
	return ident(m):gsub("[^%w]", "_")
end
local function owned(id, mons)
	for _, m in ipairs(mons) do
		local base = W.base(m)
		if id > base and id <= base + 10 then
			return m
		end
	end
end
local homes = {}
for addr, home, temp in (K.state["wshomes"] or ""):gmatch("([%w]+)=(%d+):(%d+)") do
	homes[addr] = { home = tonumber(home), temp = tonumber(temp) }
end
hl.on("hyprland.start", function()
	homes = {}
	if K.state["wshomes"] then
		K.set_state("wshomes", nil)
	end
end)
local function save_homes()
	local parts = {}
	for addr, place in pairs(homes) do
		parts[#parts + 1] = addr .. "=" .. place.home .. ":" .. place.temp
	end
	K.set_state("wshomes", #parts > 0 and table.concat(parts, ";") or nil)
end
local function wsid(w)
	local ws = w and w.workspace
	if not ws then
		return nil
	end
	return ws.id or tonumber(tostring(ws):match("%((%-?%d+):"))
end
local focused_key
local function remember_shown()
	local here = hl.get_active_monitor()
	local mons = hl.get_monitors() or {}
	if #mons < 2 then
		return
	end
	focused_key = here and key_of(here) or focused_key
	for _, m in ipairs(mons) do
		local id = showing(m)
		local k = "wsshown." .. key_of(m)
		if id and id > 0 and K.state[k] ~= tostring(id) then
			K.set_state(k, id)
		end
	end
	if focused_key and K.state["wsfocus"] ~= focused_key then
		K.set_state("wsfocus", focused_key)
	end
end
hl.on("workspace.active", remember_shown)
hl.on("monitor.removed", function()
	if not K.feature("per_monitor_ws") then
		return
	end
	hl.timer(function()
		local mons = hl.get_monitors() or {}
		local here = hl.get_active_monitor()
		local base = here and W.base(here) or 0
		local moved = false
		for _, w in ipairs(hl.get_windows() or {}) do
			local id = wsid(w)
			if id and id > 0 and not owned(id, mons) then
				local n = (id - 1) % 10 + 1
				local addr, dest = tostring(w.address), base + n
				local old = homes[addr]
				homes[addr] = { home = old and old.temp == id and old.home or id, temp = dest }
				hl.dispatch(dsp.window.move({ window = "address:" .. addr, workspace = dest, follow = false }))
				moved = true
			end
		end
		if moved then
			save_homes()
		end
	end, { timeout = 700, type = "oneshot" })
end)
hl.on("monitor.added", function(m)
	if not K.feature("per_monitor_ws") then
		return
	end
	hl.timer(function()
		local mons = hl.get_monitors() or {}
		local live = {}
		for _, w in ipairs(hl.get_windows() or {}) do
			live[tostring(w.address)] = w
		end
		for addr, place in pairs(homes) do
			if wsid(live[addr]) ~= place.temp then
				homes[addr] = nil
			elseif owned(place.home, mons) then
				hl.dispatch(dsp.window.move({ window = "address:" .. addr, workspace = place.home, follow = false }))
				homes[addr] = nil
			end
		end
		save_homes()
		if desktops() then
			W.go(W.current())
			return
		end
		local mon
		for _, x in ipairs(mons) do
			if m and x.name == m.name then
				mon = x
			end
		end
		local was = mon and tonumber(K.state["wsshown." .. key_of(mon)])
		if mon and was and owned(was, { mon }) then
			local here = hl.get_active_monitor()
			local stay = here and here.name ~= mon.name and K.state["wsfocus"] ~= key_of(mon)
			A.with_no_warps(function()
				show(mon, was)
				if stay then
					local cur = here.active_workspace and here.active_workspace.id
					if cur then
						hl.dispatch(dsp.focus({ workspace = cur }))
					end
				end
			end)
		end
	end, { timeout = 250, type = "oneshot" })
end)

local function owner_of(id, mons)
	for _, m in ipairs(mons) do
		local base = W.base(m)
		if id > base and id <= base + 10 then
			return m
		end
	end
end
local keeping = false
local function keep_home()
	if keeping or not K.feature("per_monitor_ws") or desktops() then
		return
	end
	local mons = hl.get_monitors() or {}
	if #mons < 2 then
		return
	end
	keeping = true
	local used = {}
	for _, ws in ipairs(hl.get_workspaces() or {}) do
		if ws.id then
			used[ws.id] = true
		end
	end
	for _, ws in ipairs(hl.get_workspaces() or {}) do
		local id = ws.id
		local on = ws.monitor and ws.monitor.name
		local home = id and id > 0 and on and owner_of(id, mons)
		if home and home.name ~= on then
			local m
			for _, x in ipairs(mons) do
				if x.name == on then
					m = x
				end
			end
			local base, dest = W.base(m), nil
			for n = 1, 10 do
				if not used[base + n] then
					dest = base + n
					break
				end
			end
			local visible = showing(m) == id
			if not visible then
				hl.dispatch(dsp.workspace.move({ workspace = id, monitor = home.name }))
			elseif dest then
				used[dest] = true
				for _, w in ipairs(hl.get_windows() or {}) do
					if w.workspace and w.workspace.id == id then
						hl.dispatch(dsp.window.move({ window = "address:" .. tostring(w.address), workspace = dest, follow = false }))
					end
				end
				if visible then
					A.with_no_warps(function()
						hl.dispatch(dsp.focus({ workspace = dest }))
					end)
				end
			end
		end
	end
	keeping = false
end
local keep_pending = false
local function keep_soon()
	if keep_pending then
		return
	end
	keep_pending = true
	hl.timer(function()
		keep_pending = false
		keep_home()
	end, { timeout = 150, type = "oneshot" })
end
W.keep_home = keep_home
hl.on("workspace.created", keep_soon)
hl.on("workspace.move_to_monitor", keep_soon)
hl.on("monitor.added", function()
	hl.timer(keep_home, { timeout = 1500, type = "oneshot" })
end)
keep_soon()

function W.plan_slot_move(slot, occupied_slots)
	if not occupied_slots[slot] then
		return { mode = "direct", dest = slot }
	end
	for d = 1, 9 do
		for _, n in ipairs({ slot + d, slot - d }) do
			if n >= 1 and n <= 10 and not occupied_slots[n] then
				return { mode = "near", dest = n }
			end
		end
	end
	return { mode = "swap", dest = slot }
end

local function corner(w)
	local at = w.at or {}
	return at.x or at[1] or 0, at.y or at[2] or 0
end

function W.layout_order(list)
	local out = {}
	for i, w in ipairs(list or {}) do
		out[i] = w
	end
	table.sort(out, function(a, b)
		if (a.floating == true) ~= (b.floating == true) then
			return b.floating == true
		end
		local ax, ay = corner(a)
		local bx, by = corner(b)
		if ax ~= bx then
			return ax < bx
		end
		if ay ~= by then
			return ay < by
		end
		return tostring(a.address) < tostring(b.address)
	end)
	return out
end

local function carry_all(A, list, id, from_mon, to_mon)
	for _, w in ipairs(W.layout_order(list)) do
		A.carry(w, id, from_mon, to_mon, false)
	end
end

function W.windows_to_screen(dir, axis)
	return function()
		local here = hl.get_active_monitor()
		local cur = hl.get_active_workspace()
		local target = here and cur and cur.id and cur.id > 0 and A.screen_in_dir(here, dir, axis)
		if not target then
			return
		end
		local on = {}
		for _, w in ipairs(hl.get_windows() or {}) do
			local id = w.workspace and w.workspace.id
			if id and not w.pinned then
				on[id] = on[id] or {}
				table.insert(on[id], w)
			end
		end
		local mine = on[cur.id] or {}
		if #mine == 0 then
			return
		end
		local active, prev_active = hl.get_active_window(), nil
		for _, w in ipairs(mine) do
			if active and w.address == active.address then
				prev_active = w
			end
		end
		local function settle(id)
			if id then
				show(target, id)
			end
			if prev_active then
				hl.dispatch(dsp.focus({ window = "address:" .. tostring(prev_active.address) }))
			elseif not id or showing(target) == id then
				hl.dispatch(dsp.focus({ monitor = target.name }))
			end
		end
		if not K.feature("per_monitor_ws") then
			hl.dispatch(dsp.workspace.move({ workspace = cur.id, monitor = target.name }))
			hl.dispatch(dsp.focus({ workspace = cur.id }))
			settle(nil)
			return
		end
		local slot, baseB = ((cur.id - 1) % 10) + 1, W.base(target)
		local occupied = {}
		for _, ws in ipairs(hl.get_workspaces() or {}) do
			local n = ws.id and ws.id - baseB
			if n and n >= 1 and n <= 10 and (ws.windows or 0) > 0 then
				occupied[n] = true
			end
		end
		for n = 1, 10 do
			if on[baseB + n] then
				occupied[n] = true
			end
		end
		local plan = desktops() and { mode = "swap", dest = slot } or W.plan_slot_move(slot, occupied)
		local dest = baseB + plan.dest
		if dest == cur.id then
			return
		end
		local theirs = plan.mode == "swap" and on[dest] or nil
		carry_all(A, mine, dest, here, target)
		carry_all(A, theirs, cur.id, target, here)
		settle(dest)
	end
end

function kuwai.ws_back()
	W.back(hl.get_active_monitor())
	return hl.dsp.no_op()
end

function kuwai.desktop(n, screen)
	W.go(tonumber(n) or 1, screen and monitor_named(screen) or nil)
	return hl.dsp.no_op()
end

function kuwai.ws_step(d, screen)
	W.step(d >= 0 and 1 or -1, false, screen and monitor_named(screen) or nil)()
	return hl.dsp.no_op()
end

function kuwai.show_ws(screen, id)
	local m = monitor_named(screen) or hl.get_active_monitor()
	id = tonumber(id)
	if m and id then
		land(m, id)
	end
	return hl.dsp.no_op()
end

function kuwai.go_ws(screen, id)
	local m = monitor_named(screen)
	id = tonumber(id)
	if not (m and id) then
		return hl.dsp.no_op()
	end
	if showing(m) == id then
		hl.dispatch(dsp.focus({ monitor = m.name }))
	else
		hl.dispatch(dsp.focus({ workspace = id }))
	end
	return hl.dsp.no_op()
end

return W
