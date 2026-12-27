local guards, hooks, issues, active = {}, {}, {}, false
local function listen(list, name, fn, opts)
	list[name] = {fn, opts}
	return { remove = function() list[name] = nil end }
end
_G.kuwai = {}
_G.hl = {
	on = function(name, fn) return listen(hooks, name, fn) end,
	bind = function(name, fn, opts) return listen(guards, name .. (opts.release and ":up" or ""), fn, opts) end,
	dispatch = function() end,
	dsp = { event = function(s) return s end, no_op = function() end },
	get_cursor_pos = function() return { x = 1, y = 2 } end,
	get_active_window = function() return { stable_id = "one" } end,
	get_current_submap = function() return "" end,
	timer = function()
		active = true
		return {set_enabled = function(_, value) active = value end}
	end
}
package.loaded["kuwai.core"] = {
	state = {}, mods_down = {}, locked = function() return false end,
	clock = function() return 1 end, palette_index = {}
}
dofile("hypr/kuwai/draw.lua")
local function check(ok, reason) if not ok then table.insert(issues, reason) end end
local function key(code, state) hooks["input.keyboard.key"][1](code, nil, state) end
local function ctrl() key(105, 1); guards["code:105"][1]() end
local function forward(up)
	local g = guards[up and "mouse:276:up" or "mouse:276"]
	local result = g[1]()
	return g[2].non_consuming or (result and result.pass_event)
end
check(not next(hooks) and not next(guards), "installed while off")
kuwai.draw_config(true, "", true)
for _, code in ipairs({50, 62}) do
	key(code, 1)
	ctrl()
	check(not active, "Shift + right Ctrl drew")
	key(105, 0)
	check(forward(false) and not active, "Shift + Forward drew")
	check(forward(true), "modified Forward lost release")
	key(code, 0)
end
forward(false)
ctrl()
check(not active, "Ctrl restarted over Forward")
key(105, 0)
check(not forward(true), "cancelled Forward leaked release")
ctrl()
check(not forward(false) and not active, "Forward leaked on top of Ctrl")
key(105, 0)
forward(true)
check(not forward(false) and active, "short press went to browser")
check(not forward(true) and not active, "short release went to browser")
forward(false)
key(9, 1)
check(not forward(true), "Escape leaked release")
kuwai.draw_config(false, "")
check(not next(hooks) and not next(guards) and not active, "input work after disable")
assert(#issues == 0, table.concat(issues, ", "))
