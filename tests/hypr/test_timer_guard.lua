package.path = "hypr/?.lua;hypr/?/init.lua;" .. package.path
local dir = os.tmpname()
os.remove(dir)
assert(os.execute("mkdir -p " .. dir))
local armed
_G.hl = setmetatable({ timer = function(fn) armed = fn return "handle" end, on = function() end }, { __index = function() return function() end end })
local K = require("kuwai.core")
K.state_dir = dir
local function faults()
	return K.read(dir .. "/timer-faults") or ""
end

assert(hl.timer(function() end, { timeout = 1, type = "oneshot" }) == "handle", "the timer's handle is handed back")
assert(pcall(armed) and faults() == "", "a timer that works leaves no trace")

local slow = function() error("[Lua] execution timed out in hl.timer callback") end
for _ = 1, 3 do
	hl.timer(slow, { timeout = 1, type = "oneshot" })
	assert(pcall(armed), "a timer the machine stalled does not raise a popup")
end
local _, n = faults():gsub("\n", "")
assert(n == 1, "written once, not once a run: " .. faults())
assert(faults():find("test_timer_guard.lua:%d+\t") and faults():find("timed out"), "it names the timer: " .. faults())

hl.timer(function() error("a nil value") end, { timeout = 1, type = "oneshot" })
local ok, err = pcall(armed)
assert(not ok and tostring(err):find("a nil value"), "a real error still reaches Hyprland")
assert(faults():find("a nil value"), "and is written down")
os.execute("rm -rf " .. dir)
print("timer guard fixtures pass")
