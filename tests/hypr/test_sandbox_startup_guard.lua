package.path = "hypr/?.lua;hypr/?/init.lua;" .. package.path

local function run_startup(sandbox_id)
	local ran = {}
	local hooks = {}
	local orig_getenv = os.getenv
	os.getenv = function(k)
		if k == "KUWAI_SANDBOX_SESSION" then
			return sandbox_id
		end
		if k == "HOME" then
			return "/tmp/fake-home"
		end
		return orig_getenv(k)
	end
	_G.KUWAI_ROOT = "/tmp/fake-kuwai"
	_G.hl = {
		on = function(ev, fn)
			hooks[ev] = hooks[ev] or {}
			table.insert(hooks[ev], fn)
		end,
		exec_cmd = function(cmd)
			table.insert(ran, cmd)
		end,
	}
	package.loaded["kuwai.core"] = {
		bin = "/tmp/fake-kuwai/bin",
		hyde = false,
		cursor = { theme = "Adwaita", size = "24" },
		q = function(s) return "'" .. tostring(s) .. "'" end,
		exists = function() return false end,
		read = function() return "" end,
		has = function() return true end,
	}
	local real_print = print
	print = function() end
	dofile("hypr/kuwai/startup.lua")
	for _, fn in ipairs(hooks["hyprland.start"] or {}) do
		fn()
	end
	print = real_print
	os.getenv = orig_getenv
	return ran
end

local sandbox_cmds = run_startup("k7q2")
for _, cmd in ipairs(sandbox_cmds) do
	assert(not cmd:find("systemctl", 1, true), "sandbox startup must not run systemctl: " .. cmd)
	assert(not cmd:find("greeter", 1, true), "sandbox startup must not run greeter: " .. cmd)
	assert(not cmd:find("kuwai-shell", 1, true), "sandbox startup must not run kuwai-shell: " .. cmd)
	assert(not cmd:find("kuwai-wall", 1, true), "sandbox startup must not run kuwai-wall: " .. cmd)
	assert(not cmd:find("kuwai-fonts", 1, true), "sandbox startup must not run kuwai-fonts: " .. cmd)
	assert(not cmd:find("wl-clip-persist", 1, true), "sandbox startup must not run wl-clip-persist: " .. cmd)
end

local live_cmds = run_startup(nil)
local saw_shell, saw_systemctl, saw_greeter = false, false, false
local guarded_clipboard = false
for _, cmd in ipairs(live_cmds) do
	if cmd:find("wl-clip-persist", 1, true) then
		guarded_clipboard = cmd:find("--all-mime-type-regex '(?i)^(?!.*password-?manager).+'", 1, true)
	end
	if cmd:find("kuwai-shell", 1, true) then saw_shell = true end
	if cmd:find("systemctl", 1, true) then saw_systemctl = true end
	if cmd:find("greeter/sync", 1, true) then saw_greeter = true end
end
assert(guarded_clipboard, "a password manager copy must expire with its owner")
assert(saw_shell, "live startup should still run kuwai-shell")
assert(saw_systemctl, "live startup should still start user units")
assert(saw_greeter, "live startup should still run greeter/sync")

print("sandbox startup guard passes")
