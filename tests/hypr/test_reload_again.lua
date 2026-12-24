package.path = "hypr/?.lua;" .. package.path

local dir = os.tmpname()
os.remove(dir)
assert(os.execute("mkdir -p " .. dir .. "/run " .. dir .. "/state/kuwai"))
local getenv, now, clock = os.getenv, os.time, 0
os.getenv = function(k)
	return ({ XDG_RUNTIME_DIR = dir .. "/run", XDG_STATE_HOME = dir .. "/state", HOME = dir })[k] or getenv(k)
end
os.time = function(t) return t and now(t) or now() + clock end

local function stub()
	return setmetatable({}, { __index = function(t, k)
		if type(k) == "number" then return nil end
		local v = stub()
		rawset(t, k, v)
		return v
	end, __call = function() return stub() end })
end

local events, timers, said, ran
local function load(boot)
	for k in pairs(package.loaded) do
		if k:match("^kuwai") then package.loaded[k] = nil end
	end
	_G.kuwai = nil
	events, timers, said, ran = {}, {}, {}, {}
	_G.hl = stub()
	rawset(hl, "get_monitors", function() return { { name = "DP-1", description = "Screen", width = 1920, height = 1080, refresh_rate = 60, scale = 1, x = 0, y = 0, id = 0 } } end)
	rawset(hl, "on", function(name, fn) events[name] = events[name] or {} table.insert(events[name], fn) end)
	rawset(hl, "timer", function(fn, o) timers[#timers + 1] = { fn = fn, ms = o.timeout } end)
	rawset(hl, "exec_cmd", function(cmd) ran[#ran + 1] = cmd end)
	rawset(hl, "notification", { create = function(n) said[#said + 1] = n.text end })
	package.preload["kuwai.boot"] = boot
	local ok, err = pcall(dofile, "hypr/init.lua")
	for _, fn in ipairs(events["config.reloaded"] or {}) do fn() end
	return ok, err
end

local LATE = "[Lua] execution timed out in config reload"
for try, ms in ipairs({ 500, 2000, 5000, 15000 }) do
	local ok, err = load(function() error(LATE) end)
	assert(not ok and err:find("come back in a few seconds", 1, true) and not err:find("timed out", 1, true), "it says what happens next: " .. tostring(err))
	assert(#timers == 1 and timers[1].ms == ms, "try " .. try .. " waits longer than the one before")
	timers[1].fn()
	assert(ran[1] == "hyprctl reload")
end
local ok, err = load(function() error(LATE) end)
assert(not ok and #timers == 0 and err:find("timed out", 1, true), "after four tries it stops and says why")
clock = 120
load(function() error(LATE) end)
assert(#timers == 1 and timers[1].ms == 500, "a later reload starts over")

clock = 300
load(function() error("module 'kuwai.x' not found") end)
assert(#timers == 1, "half-copied files get one more look")
timers[1].fn()
ok, err = load(function() error("module 'kuwai.x' not found") end)
assert(not ok and #timers == 0 and err:find("kuwai.x", 1, true), "a real mistake isn't tried over and over")
clock = 600
assert(load(function() return {} end) and #timers == 0, "a good load asks for nothing")

package.preload["kuwai.boot"] = nil
local popen, execute, started = io.popen, os.execute, {}
io.popen = function(c, m) started[#started + 1] = c return popen(c, m) end
os.execute = function(c) started[#started + 1] = c return execute(c) end
KUWAI_ROOT, KUWAI_USER_DIR = ".", dir
load(nil)
io.popen, os.execute = popen, execute
local count = 0
for _, c in ipairs(started) do
	if not c:find("mkdir", 1, true) then count = count + 1 end
end
assert(kuwai and kuwai.loaded_at and count <= 1, "loading waits for one program at most: " .. table.concat(started, " | "))

local sockets = require("kuwai.sshagent")
assert(sockets)
execute("rm -rf " .. dir)
