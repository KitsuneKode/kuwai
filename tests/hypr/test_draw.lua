local hooks, guards, events = {}, {}, {}
local cursor, window, locked, now = { x = -90, y = 60 }, nil, false, 1
local timer, runs = nil, 0
_G.kuwai = { run = function(id) assert(id == "a:SUPER+V"); runs = runs + 1 end }
_G.hl = {
	on = function(name, fn) hooks[name] = fn end,
	bind = function(name, fn, opts)
		assert(opts.non_consuming)
		if opts.release then name = name .. ":up" end
		guards[name] = fn
		return { remove = function() guards[name] = nil end }
	end,
	dispatch = function(v) events[#events + 1] = v end,
	dsp = { event = function(s) return s end, no_op = function() end },
	get_cursor_pos = function() return cursor end,
	get_active_window = function() return window end,
	get_current_submap = function() return "" end,
	timer = function(fn, opts)
		assert(opts.timeout == 4 and not timer)
		timer = { tick = fn, active = true, set_enabled = function(self, on) self.active = on end }
		return timer
	end,
}
package.loaded["kuwai.core"] = {
	mods_down = {}, locked = function() return locked end, clock = function() return now end,
	game = { identify = function(w) return w.game end }, keys = {fixed = function(e) return e.fixed end},
	palette_index = { ["|SUPER+V"] = {}, ["|SUPER+Q"] = {}, ["|F9"] = { fixed = true } },
}
dofile("hypr/kuwai/draw.lua")
local function key(code, state) hooks["input.keyboard.key"](code, nil, state) end
local function start()
	key(105, 1)
	if guards["code:105"] then guards["code:105"]() end
end
local function release() key(105, 0) end
start()
assert(not next(guards) and not timer)
kuwai.draw_config(true, " Blender, krita")
for _, w in ipairs({ {class="org.kde.Krita"}, {class="BLENDER"}, {game=true}, {fullscreen=2} }) do
	window = w
	start()
	assert(not timer)
end
window = { stable_id = "one", class = "test" }
locked = true
start()
assert(not timer)
locked = false
guards["mouse:272"]()
start()
assert(not timer)
guards["mouse:272:up"]()
start()
assert(events[1] == "kuwai:draw:1:begin:-90:60")
timer.tick()
assert(#events == 1)
cursor.y = 0
timer.tick()
release()
assert(events[2] == "kuwai:draw:1:move:-90:0" and events[3] == "kuwai:draw:1:end:-90:0")
assert(not timer.active)
kuwai.draw_run(1, "SUPER+V")
kuwai.draw_run(1, "SUPER+V")
assert(runs == 1)
for _, cancel in ipairs({ function() key(9, 1) end, function() guards["mouse:273"](); guards["mouse:273:up"]() end, hooks["window.active"], hooks["keybinds.submap"], hooks["config.unload"],
	function() for _ = 1, 2000 do timer.tick() end end }) do
	start()
	assert(timer.active)
	cancel()
	release()
	assert(events[#events]:match(":cancel$") and not timer.active)
end
start()
release()
local close_id = tonumber(events[#events]:match("draw:(%d+):end"))
kuwai.draw_run(close_id, "SUPER+Q", false)
assert(runs == 1)
start()
release()
local prior = tonumber(events[#events]:match("draw:(%d+):end"))
window.stable_id = "two"
kuwai.draw_run(prior, "SUPER+V")
assert(runs == 1)
for i = 1, 1000 do
	start()
	release()
	local id = tonumber(events[#events]:match("draw:(%d+):end"))
	if i % 2 == 0 then now = now + 10 end
	kuwai.draw_run(id, i % 2 == 0 and "SUPER+V" or "F9")
	assert(not timer.active and runs == 1)
end
start()
kuwai.draw_config(false, "")
assert(not next(guards) and not timer.active)

kuwai.draw_config(true, "")
start()
release()
local approved = tonumber(events[#events]:match("draw:(%d+):end"))
kuwai.run = function(id) assert(id == "a:SUPER+Q"); runs = runs + 1 end
kuwai.draw_run(approved, "SUPER+Q", true)
assert(runs == 2)
