local K = {}

local env = os.getenv
K.home = env("HOME") or ""
K.config_home = env("XDG_CONFIG_HOME") or (K.home .. "/.config")
K.state_home = env("XDG_STATE_HOME") or (K.home .. "/.local/state")
K.data_home = env("XDG_DATA_HOME") or (K.home .. "/.local/share")
K.state_dir = K.state_home .. "/kuwai"
K.runtime = env("XDG_RUNTIME_DIR") or (K.state_dir .. "/run")
K.hypr = K.config_home .. "/hypr"
K.user_dir = KUWAI_USER_DIR or K.hypr
K.root = KUWAI_ROOT or (K.data_home .. "/kuwai")
K.bin = K.root .. "/bin"

function K.hardware_paths()
	local paths = {}
	local pipe = io.popen([[printf '%s\n' /sys/class/drm/card* /sys/class/power_supply/* /proc/acpi/button/lid/*]])
	if pipe then
		for path in pipe:lines() do
			if not path:find("*", 1, true) then
				paths[#paths + 1] = path
			end
		end
		pipe:close()
	end
	return paths
end

function K.read(path)
	local f = io.open(path, "r")
	if not f then
		return nil
	end
	local s = f:read("*a")
	f:close()
	return s
end

function K.read_line(path)
	local f = io.open(path, "r")
	if not f then
		return nil
	end
	local s = f:read("*l")
	f:close()
	return s
end

function K.exists(path)
	local f = io.open(path, "r")
	if f then
		f:close()
		return true
	end
	return false
end

function K.saved_walls()
	local text = K.read(K.state_dir .. "/wallpapers.json") or ""
	return text:find('"default"%s*:%s*"[^"]') ~= nil or text:find('"screens"%s*:%s*{%s*"') ~= nil
end

K.platform_marker = env("KUWAI_PLATFORM_MARKER") or "/usr/share/omarchy/default/hypr/bootstrap.lua"
function K.detect_platform(exists, getenv)
	local forced = getenv("KUWAI_PLATFORM")
	if forced == "arch" or forced == "omarchy" then
		return forced
	end
	if (getenv("OMARCHY_PATH") or "") ~= "" and exists(K.platform_marker) then
		return "omarchy"
	end
	return "arch"
end
K.platform = K.detect_platform(K.exists, env)

K.hyde_lib = K.home .. "/.local/lib/hyde"
K.hyde = K.exists(K.hyde_lib .. "/globalcontrol.sh")

function K.has(cmd)
	if cmd:find("/", 1, true) then
		return K.exists(cmd)
	end
	for dir in ((env("PATH") or "/usr/bin") .. ":"):gmatch("([^:]*):") do
		if dir ~= "" and K.exists(dir .. "/" .. cmd) then
			return true
		end
	end
	return false
end

function K.q(s)
	return "'" .. tostring(s):gsub("'", "'\\''") .. "'"
end

K.errors = {}

function K.err(msg)
	K.errors[#K.errors + 1] = msg
	print("[kuwai] " .. msg)
end

function K.load(name)
	local ok, res = pcall(require, name)
	if not ok then
		K.err(name .. ": " .. tostring(res))
		K.reload_again(res)
		return nil
	end
	return res
end

local again_mark = K.runtime .. "/kuwai-reload-again"
local AGAIN_MS = { 500, 2000, 5000, 15000 }
function K.reload_again(why)
	if K.reloading_again ~= nil then
		return K.reloading_again
	end
	local at, tries = (K.read_line(again_mark) or ""):match("^(%d+) ?(%d*)$")
	tries = at and os.time() - tonumber(at) < 60 and (tonumber(tries) or 1) or 0
	local late = tostring(why):find("execution timed out", 1, true)
	local wait = AGAIN_MS[tries + 1]
	K.reloading_again = wait ~= nil and (late ~= nil or tries == 0)
	if not K.reloading_again then
		return false
	end
	K.defer(function()
		local f = io.open(again_mark, "w")
		if f then
			f:write(os.time(), " ", tries + 1)
			f:close()
		end
		hl.timer(function()
			hl.exec_cmd("hyprctl reload")
		end, { timeout = wait, type = "oneshot" })
	end)
	return true
end

function K.load_user(file)
	local path = K.user_dir .. "/" .. file
	if not K.exists(path) then
		return false
	end
	local ok, err = pcall(dofile, path)
	if not ok then
		K.err(file .. ": " .. tostring(err))
		if tostring(err):find("execution timed out", 1, true) then
			K.reload_again(err)
		end
	end
	return ok
end

function K.config(t)
	local ok, err = pcall(hl.config, t)
	if not ok then
		K.err("hl.config: " .. tostring(err))
	end
end

function K.get(key)
	local ok, v = pcall(hl.get_config, key)
	if ok then
		return v
	end
	return nil
end

K.state = {}
do
	local s = K.read(K.state_dir .. "/state")
	if s then
		for k, v in s:gmatch("([%w_%.%-]+)=([^\n]*)") do
			K.state[k] = v
		end
	end
end

function K.set_state(key, value)
	K.state[key] = value ~= nil and tostring(value) or nil
	local path = K.state_dir .. "/state"
	local tmp = K.state_dir .. "/.state.new"
	local f = io.open(tmp, "w")
	if not f then
		os.execute("mkdir -p -m 700 " .. K.q(K.state_dir))
		f = io.open(tmp, "w")
	end
	if not f then
		K.err("cannot write " .. path)
		return
	end
	local keys = {}
	for k in pairs(K.state) do
		keys[#keys + 1] = k
	end
	table.sort(keys)
	local ok = true
	for _, k in ipairs(keys) do
		ok = f:write(k, "=", K.state[k], "\n") and ok
	end
	ok = f:close() and ok
	local moved, why = false, "short write"
	if ok then
		moved, why = os.rename(tmp, path)
	end
	if not moved then
		os.remove(tmp)
		K.err("cannot write " .. path .. ": " .. tostring(why))
	end
end

K.media_event = "kuwai-media"
K.lock_flag = K.runtime .. "/kuwai/locked-" .. (env("HYPRLAND_INSTANCE_SIGNATURE") or "session")
function K.locked()
	return K.exists(K.lock_flag)
end

function K.run(d)
	if type(d) == "string" then
		hl.exec_cmd(d)
	elseif type(d) == "function" then
		d()
	elseif d ~= nil then
		hl.dispatch(d)
	end
end

K.night_off = "hyprctl hyprsunset temperature 6500; hyprctl hyprsunset gamma 100; hyprctl hyprsunset identity"

function K.clock()
	return tonumber((K.read_line("/proc/uptime") or ""):match("^[%d.]+")) or os.time()
end

function K.shell_alive(said)
	local pid = tostring(said or K.state.shell_pid or "")
	if not said and not pid:match("^%d+$") then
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

function K.banner(text, ms, icon)
	pcall(hl.notification.create, { text = text, timeout = ms or 2500, icon = icon or "ok" })
end

local function to_shell(what)
	return #what <= 700 and K.shell_alive() and (pcall(hl.dispatch, hl.dsp.event("kuwai:" .. what:gsub("%s*\n%s*", " "))))
end

function K.notify(text, ms, icon, glyph)
	if not to_shell(("say:%s,%s,%d,%s"):format(icon or "ok", glyph or "", ms or 2500, text)) then
		K.banner(text, ms, icon)
	end
end

local hinting
function K.hint(text)
	if hinting then
		pcall(function()
			hinting:dismiss()
		end)
		hinting = nil
	end
	if not to_shell("hint:" .. (text or "")) and text then
		local ok, n = pcall(hl.notification.create, { text = text, timeout = 600000, icon = "info" })
		hinting = ok and n or nil
	end
end

local deferred, ran = {}, false
function K.defer(fn)
	deferred[#deferred + 1] = fn
end
local function run_deferred()
	if ran or #(hl.get_monitors() or {}) == 0 then
		return
	end
	ran = true
	for _, fn in ipairs(deferred) do
		local ok, err = pcall(fn)
		if not ok then
			K.err("deferred: " .. tostring(err))
		end
	end
end
local faults = {}
function K.timer_fault(at, err)
	local key = at .. "\t" .. err
	if faults[key] then
		return
	end
	faults[key] = true
	local f = io.open(K.state_dir .. "/timer-faults", "a")
	if f then
		f:write(os.date("%Y-%m-%d %H:%M:%S"), "\t", at, "\t", (err:gsub("[%c]", " ")), "\n")
		f:close()
	end
end
function K.guard_timer(fn)
	local info = debug and debug.getinfo and debug.getinfo(fn, "S")
	local at = info and (info.short_src:match("[^/]+$") .. ":" .. info.linedefined) or "timer"
	return function(...)
		local ok, err = pcall(fn, ...)
		if ok then
			return
		end
		err = tostring(err)
		K.timer_fault(at, err)
		if not err:find("execution timed out", 1, true) then
			error(err, 0)
		end
	end
end
local raw_timer = type(hl) == "table" and rawget(hl, "timer")
if type(raw_timer) == "function" and not rawget(hl, "kuwai_guarded") then
	rawset(hl, "kuwai_guarded", true)
	rawset(hl, "timer", function(fn, opts)
		return raw_timer(type(fn) == "function" and K.guard_timer(fn) or fn, opts)
	end)
end

K.shutting_down = false
hl.on("hyprland.shutdown", function()
	K.shutting_down = true
	if K.counts_flush then
		pcall(K.counts_flush)
	end
end)
hl.on("hyprland.start", run_deferred)
hl.on("config.reloaded", run_deferred)

function K.on_start(cmd)
	hl.on("hyprland.start", function()
		K.run(cmd)
	end)
end

local group = nil
local submap = ""
K.binds = {}
K.bind_desc = {}
K.conflicts = {}
_G.kuwai = _G.kuwai or {}
_G.kuwai.bind_conflicts = function()
	return table.concat(K.conflicts, "\n")
end

local mod_names = { SUPER = "SUPER", WIN = "SUPER", LOGO = "SUPER", MOD4 = "SUPER", META = "SUPER", CTRL = "CTRL", CONTROL = "CTRL", ALT = "ALT", MOD1 = "ALT", SHIFT = "SHIFT" }
local mod_order = { "SUPER", "CTRL", "ALT", "SHIFT" }

function K.chord(keys)
	local mods, key = {}, ""
	for part in tostring(keys or ""):gmatch("[^+]+") do
		local p = part:gsub("^%s+", ""):gsub("%s+$", ""):upper()
		if mod_names[p] then
			mods[mod_names[p]] = true
		elseif p ~= "" then
			key = p
		end
	end
	local out = {}
	for _, m in ipairs(mod_order) do
		if mods[m] then
			out[#out + 1] = m
		end
	end
	if key:match("^%d$") then
		key = "CODE:" .. (key == "0" and 19 or tonumber(key) + 9)
	end
	out[#out + 1] = key
	return table.concat(out, "+")
end

function K.show(keys)
	return (tostring(keys or ""):gsub("code:(%d+)", function(n)
		n = tonumber(n)
		if n >= 10 and n <= 19 then
			return tostring((n - 9) % 10)
		end
	end))
end

local function bind_id(keys, release)
	return submap .. "|" .. K.chord(keys) .. (release and "#release" or "")
end
K.bind_id = bind_id
K.bind_spec = {}

function K.group(name)
	group = name
end

K.counts_path = K.state_dir .. "/bind-counts.tsv"
K.counts_keep_days = 60
local counts = { pending = {}, armed = false }

local function tsv_field(v)
	return (tostring(v or ""):gsub("[%c]", " "))
end

function K.counts_flush()
	counts.armed = false
	if next(counts.pending) == nil then
		return
	end
	local lines = {}
	for k, p in pairs(counts.pending) do
		lines[#lines + 1] = table.concat({ k, p.n, tsv_field(p.group), tsv_field(p.text) }, "\t")
	end
	table.sort(lines)
	local f = io.open(K.counts_path, "a")
	if not f then
		os.execute("mkdir -p " .. K.q(K.state_dir))
		f = io.open(K.counts_path, "a")
		if not f then
			return
		end
	end
	counts.pending = {}
	f:write(table.concat(lines, "\n"), "\n")
	f:close()
end

function K.counts_compact()
	local s = K.read(K.counts_path)
	if not s or s == "" then
		return
	end
	local merged, order = {}, {}
	local old = os.date("%Y-%m-%d", os.time() - K.counts_keep_days * 86400)
	for line in s:gmatch("[^\n]+") do
		local day, aid, n, grp, text = line:match("^([^\t]+)\t([^\t]+)\t(%d+)\t([^\t]*)\t([^\t]*)$")
		if day and day >= old then
			local k = day .. "\t" .. aid
			if not merged[k] then
				order[#order + 1] = k
				merged[k] = { n = 0 }
			end
			local m = merged[k]
			m.n, m.group, m.text = m.n + tonumber(n), grp, text
		end
	end
	table.sort(order)
	local out = {}
	for _, k in ipairs(order) do
		local m = merged[k]
		out[#out + 1] = table.concat({ k, m.n, m.group, m.text }, "\t") .. "\n"
	end
	local text = table.concat(out)
	if text == s then
		return
	end
	local tmp = K.counts_path .. ".tmp"
	local f = io.open(tmp, "w")
	if not f then
		return
	end
	local ok = f:write(text)
	if f:close() and ok then
		os.rename(tmp, K.counts_path)
	else
		os.remove(tmp)
	end
end

function K.count_bind(id)
	local e = K.palette_index[id]
	if not e then
		return
	end
	local k = os.date("%Y-%m-%d") .. "\t" .. tsv_field(e.aid)
	local p = counts.pending[k]
	if not p then
		p = { n = 0 }
		counts.pending[k] = p
	end
	p.n, p.group, p.text = p.n + 1, e.group, e.text
	if not counts.armed then
		counts.armed = true
		pcall(hl.timer, K.counts_flush, { timeout = 60000, type = "oneshot" })
	end
end

K.holding = {}

function K.release_held()
	local held = K.holding
	K.holding = {}
	for _, release in pairs(held) do
		pcall(K.run, release)
	end
end

pcall(hl.on, "config.unload", function()
	pcall(K.counts_flush)
	pcall(K.release_held)
end)

function K.bind(keys, desc, action, opts)
	opts = opts or {}
	local show = opts.show or keys
	opts.show = nil
	if desc and desc ~= "" then
		opts.description = group and ("[" .. group .. "] " .. desc) or desc
	end
	local d = action
	if type(action) == "string" then
		d = hl.dsp.exec_cmd(action)
	end
	local id = bind_id(keys, opts.release)
	local counted = desc and desc ~= "" and submap == "" and not opts.mouse and not opts.release and not keys:find("^switch:")
	local act = d
	if counted then
		act = function(...)
			pcall(K.count_bind, id)
			if type(d) == "function" then
				return d(...)
			end
			return hl.dispatch(d)
		end
	end
	local spec = {}
	for k, v in pairs(opts) do
		spec[k] = v
	end
	local ok, b = pcall(hl.bind, keys, act, opts)
	if not ok or not b then
		K.err("bind '" .. keys .. "': " .. tostring(b))
		return nil
	end
	if K.binds[id] then
		local src = (debug.getinfo(2, "S") or {}).short_src or ""
		local was = K.bind_desc[id]
		if not src:find("user%.lua") then
			K.conflicts[#K.conflicts + 1] = keys .. ": " .. tostring(was) .. " ← replaced by " .. tostring(opts.description)
		end
		pcall(function()
			K.binds[id]:remove()
		end)
	end
	K.binds[id] = b
	K.bind_desc[id] = opts.description
	K.bind_spec[id] = { keys = keys, d = act, opts = spec }
	if counted then
		if not K.palette_index[id] then
			K.palette_order[#K.palette_order + 1] = id
		end
		K.palette_index[id] = { id = id, aid = K.chord(keys), group = group or "Other", text = desc, keys = show, action = d }
	end
	return b
end

function K.setting(key)
	local s = K.read(K.config_home .. "/kuwai/settings.json")
	if not s then
		return nil
	end
	local v = s:match('"' .. key .. '"%s*:%s*("[^"]*")') or s:match('"' .. key .. '"%s*:%s*([%w%.%-]+)')
	if not v then
		return nil
	end
	if v:sub(1, 1) == '"' then
		return v:sub(2, -2)
	end
	if v == "true" or v == "false" then
		return v == "true"
	end
	return tonumber(v)
end

K.palette_order, K.palette_index = {}, {}

local function json_str(v)
	return '"' .. tostring(v):gsub('[%c"\\]', function(c)
		return ({ ['"'] = '\\"', ["\\"] = "\\\\", ["\n"] = "\\n", ["\t"] = "\\t" })[c] or string.format("\\u%04x", c:byte())
	end) .. '"'
end
K.json_str = json_str

function K.unbind(keys)
	for _, release in ipairs({ false, true }) do
		local id = bind_id(keys, release)
		if K.binds[id] then
			pcall(function()
				K.binds[id]:remove()
			end)
			K.binds[id] = nil
		end
		K.bind_desc[id], K.bind_spec[id], K.palette_index[id] = nil, nil, nil
		for i, entry in ipairs(K.palette_order) do
			if entry == id then
				table.remove(K.palette_order, i)
				break
			end
		end
	end
end

function K.submap(name, fn)
	local ok, err = pcall(hl.define_submap, name, function()
		local prev = submap
		submap = name
		local ok2, err2 = pcall(fn)
		submap = prev
		if not ok2 then
			K.err("submap " .. name .. ": " .. tostring(err2))
		end
	end)
	if not ok then
		K.err("submap " .. name .. ": " .. tostring(err))
	end
end

function K.bind_hold(keys, desc, press, release, opts)
	local p = {}
	for k, v in pairs(opts or {}) do
		p[k] = v
	end
	K.bind(keys, desc, function()
		K.holding[keys] = release
		K.run(press)
	end, p)
	K.bind(keys, nil, function()
		if K.holding[keys] then
			K.holding[keys] = nil
			K.run(release)
		end
	end, { release = true, transparent = true, ignore_mods = true, non_consuming = true })
end

return K
