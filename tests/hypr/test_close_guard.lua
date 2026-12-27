package.path = "hypr/?.lua;hypr/?/init.lua;" .. package.path

local KEYBIND, NEW_WINDOW, FFM, DISPATCH = 1 << 1, 1 << 16, 1 << 0, 1 << 2

local world, handlers, sent
local function setup()
	world = { layers = {}, windows = {}, active = nil }
	handlers, sent = {}, {}
	_G.hl = {
		dsp = {
			global = function(name)
				return { op = "global", name = name }
			end,
			window = {
				close = function(a)
					return { op = "close", window = a.window }
				end,
			},
		},
		on = function(ev, f)
			handlers[ev] = handlers[ev] or {}
			table.insert(handlers[ev], f)
		end,
		dispatch = function(d)
			sent[#sent + 1] = d
		end,
		exec_cmd = function(c)
			sent[#sent + 1] = { op = "exec", cmd = c }
		end,
		get_layers = function()
			return world.layers
		end,
		get_active_window = function()
			return world.active
		end,
		get_window = function(sel)
			for _, w in ipairs(world.windows) do
				if sel == "address:" .. w.address then
					return w
				end
			end
			return nil
		end,
	}
	package.loaded["kuwai.core"] = { has = function() return false end }
	package.loaded["kuwai.actions"] = nil
	return dofile("hypr/kuwai/actions.lua")
end

local function fire(ev, ...)
	for _, f in ipairs(handlers[ev] or {}) do
		f(...)
	end
end

local function window(addr, class, visible)
	local w = { address = addr, class = class, mapped = true, workspace = { visible = visible ~= false } }
	world.windows[#world.windows + 1] = w
	return w
end

local function panel(open)
	world.layers = {
		{ namespace = "kuwai-islandbar", mapped = true, keyboard_interactivity = open and 1 or 0 },
		{ namespace = "kuwai.scrim", mapped = true, keyboard_interactivity = 0 },
	}
end

local failed = 0
local function check(name, got, want)
	if got ~= want then
		failed = failed + 1
		print("FAIL " .. name .. ": got " .. tostring(got) .. ", want " .. tostring(want))
	end
end
local function only()
	if #sent ~= 1 then
		return #sent .. " dispatches"
	end
	return sent[1].op .. ":" .. tostring(sent[1].name or sent[1].window)
end

local A = setup()
local a = window("0xa", "kitty")
world.active = a
panel(false)
A.close()
check("no panel: Super+Q closes the active window", only(), "close:address:0xa")

A = setup()
a = window("0xa", "kitty")
world.active = a
panel(true)
A.close()
check("a kuwai panel holds the keyboard: Super+Q closes the panel, not a window", only(), "global:kuwai:dismiss")

A = setup()
a = window("0xa", "kitty")
world.active = a
world.layers = { { namespace = "rofi", mapped = true, keyboard_interactivity = 1 } }
A.close()
check("someone else's layer holds the keyboard: nothing closes", #sent, 0)

A = setup()
a = window("0xa", "kitty")
world.active = a
panel(true)
local satty = window("0xs", "com.gabm.satty")
satty.active = false
fire("window.open", satty)
check("Satty mapped under a panel is remembered as refused", A.refused, "0xs")
panel(false)
fire("window.active", a, FFM)
A.close()
check("the panel let go but Satty never got the keyboard: Super+Q closes nothing", #sent, 0)

sent = {}
fire("window.active", satty, DISPATCH)
world.active = satty
A.close()
check("the shell gave Satty the keyboard: Super+Q closes Satty", only(), "close:address:0xs")

A = setup()
a = window("0xa", "kitty")
world.active = a
panel(true)
satty = window("0xs", "com.gabm.satty")
fire("window.open", satty)
panel(false)
fire("window.active", a, KEYBIND)
A.close()
check("the owner moved to another window on purpose: Super+Q closes that one", only(), "close:address:0xa")

A = setup()
a = window("0xa", "kitty")
world.active = a
panel(true)
satty = window("0xs", "com.gabm.satty")
fire("window.open", satty)
panel(false)
fire("window.close", satty)
A.close()
check("the refused window closed: Super+Q works again", only(), "close:address:0xa")

A = setup()
a = window("0xa", "kitty")
world.active = a
panel(true)
local away = window("0xw", "kitty", false)
fire("window.open", away)
check("a window opening on a workspace not shown is not remembered", A.refused, nil)
local focused = window("0xf", "kitty")
focused.active = true
fire("window.open", focused)
check("a window that did get focus is not remembered", A.refused, nil)
panel(false)
fire("window.open", window("0xn", "kitty"))
check("with no panel up nothing is refused", A.refused, nil)
fire("window.active", a, NEW_WINDOW)

A = setup()
a = window("0xa", "kitty")
local b = window("0xb", "kitty")
world.active = a
panel(true)
fire("window.close", b)
check("unfocused exit leaves the grab alone", #sent, 0)
fire("window.close", a)
check("the focused window is being unmapped under the layer", only(), "global:kuwai:unmapping")
sent = {}
fire("window.active", nil, 1 << 18)
check("the focus reset ends the unmap immediately", only(), "global:kuwai:unmapped")
sent = {}
fire("window.destroy", a)
check("destroy does not signal a second reset", #sent, 0)
fire("window.close", a)
sent = {}
fire("window.destroy", a)
check("destroy ends an unmap with no focus signal", only(), "global:kuwai:unmapped")
sent = {}
panel(false)
fire("window.close", a)
check("no layer holding the keyboard", #sent, 0)
world.layers = { { namespace = "other", keyboard_interactivity = 1 } }
fire("window.close", a)
check("foreign layer", #sent, 0)

if failed > 0 then
	print(failed .. " failed")
	os.exit(1)
end
print("all passed")
