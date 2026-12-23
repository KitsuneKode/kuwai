package.path = "hypr/?.lua;hypr/?/init.lua;" .. package.path

local RT = os.getenv("TMPDIR") or "/tmp"
RT = RT .. "/kuwai-locked-" .. tostring(os.time()) .. tostring(math.random(1e9))
assert(os.execute("mkdir -p '" .. RT .. "/kuwai'"))

local function start(locked)
	local ran, hooks, set = {}, {}, {}
	local env = {
		HOME = "/nonexistent",
		XDG_CONFIG_HOME = "/nonexistent/.config",
		XDG_RUNTIME_DIR = RT,
		HYPRLAND_INSTANCE_SIGNATURE = "sig",
		KUWAI_LOCKED_START = locked,
		KUWAI_UDISKIE = "1",
		KUWAI_NM_APPLET = "1",
	}
	local getenv = os.getenv
	os.getenv = function(k) return env[k] end
	_G.KUWAI_ROOT = "/k"
	_G.hl = {
		on = function(ev, fn) hooks[ev] = hooks[ev] or {}; table.insert(hooks[ev], fn) end,
		exec_cmd = function(cmd) table.insert(ran, cmd) end,
		env = function(k, v) set[k] = v end,
	}
	local K = {
		bin = "/k/bin",
		hyde = false,
		cursor = { theme = "Adwaita", size = "24" },
		q = function(s) return "<" .. tostring(s) .. ">" end,
		exists = function() return true end,
		read = function(p) return p:find("collect.conf", 1, true) and "clipboard=on\nfeeds=on" or "" end,
		has = function() return true end,
	}
	package.loaded["kuwai.core"] = K
	dofile("hypr/kuwai/startup.lua")
	for _, fn in ipairs(hooks["hyprland.start"]) do fn() end
	local before = #ran
	K.after_unlock("mine")
	local mine = ran[before + 1]
	table.remove(ran)
	os.getenv = getenv
	return ran, set, mine
end

local function find(list, text)
	for i, cmd in ipairs(list) do
		if cmd:find(text, 1, true) then return i, cmd end
	end
end
local function flag()
	local f = io.open(RT .. "/kuwai/first-lock-sig")
	if f then f:close() end
	return f ~= nil
end

local plain, set, mine = start(nil)
assert(not flag(), "a plain start leaves no first-lock flag")
assert(next(set) == nil and mine == "mine", "outside a locked start nothing waits")
local last = 0
for _, name in ipairs({ "kuwai-clipboard.service", "kuwai-look init", "bin/kuwai-shell", "kuwai-wall restore", "kuwai-fonts", "greeter/sync", "wl-clip-persist", "nm-applet", "udiskie" }) do
	local i = find(plain, name)
	assert(i and i > last, "a plain start runs what it always did, in the same order: " .. name)
	last = i
end
assert(not find(plain, "kuwai-locked-start"), "a plain start never calls the locked one")

local ran, env, waits = start("/run/x/locked-start")
assert(flag(), "the flag is there before anything is started")
assert(env.KUWAI_LOCKED_START == "", "what the session starts doesn't inherit the pipe's name")
assert(waits == "</k/bin/kuwai-locked-start> --after <mine>", "a command of the owner's can wait: " .. tostring(waits))
local _, helper = find(ran, "kuwai-locked-start")
assert(helper, "the locked start's helper runs")
for i, cmd in ipairs(ran) do
	for _, name in ipairs({ "bin/kuwai-shell", "clipboard", "feeds", "kuwai-wall ", "kuwai-fonts", "greeter/sync", "nm-applet", "udiskie" }) do
		assert(cmd == helper or not cmd:find(name, 1, true), name .. " starts on its own before the lock: " .. cmd)
	end
end
for _, name in ipairs({ "kuwai-wall restore", "kuwai-fonts", "greeter/sync" }) do
	assert(helper:find("--behind <[^>]*" .. name:gsub("%-", "%%-")) , name .. " runs behind the lock")
end
for _, name in ipairs({ "kuwai-clipboard", "kuwai-feeds", "wl-clip-persist", "nm-applet", "udiskie" }) do
	assert(helper:find(name, helper:find("--then", 1, true), true), name .. " waits for the first unlock")
end

os.execute("rm -r '" .. RT .. "'")
print("locked start ok")
