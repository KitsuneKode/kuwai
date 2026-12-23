package.path = "hypr/?.lua;hypr/?/init.lua;" .. package.path
local events, banners = {}, {}
_G.hl = {
	dsp = { event = function(text) return { event = text } end },
	dispatch = function(d) table.insert(events, d.event) end,
	notification = { create = function(o)
		local n = { text = o.text, dismiss = function(self) self.gone = true end }
		table.insert(banners, n)
		return n
	end },
	get_monitors = function() return {} end,
	on = function() end,
	timer = function() end,
}
local K = dofile("hypr/kuwai/core.lua")

K.state = {}
K.read_line = function() return nil end
assert(K.shell_alive() == false, "no shell known: not alive")
K.notify("Nothing minimized", 1200, "info", "minus-square")
assert(#events == 0 and banners[1].text == "Nothing minimized", "without a shell the compositor says it")
K.hint("Resize — arrows")
K.hint()
assert(banners[2].gone, "its own hint is put away")

K.shell_alive = function() return true end
K.notify("One\n two", 900, "info", "minus-square")
assert(events[1] == "kuwai:say:info,minus-square,900,One two", events[1])
K.notify("Done")
assert(events[2] == "kuwai:say:ok,,2500,Done", events[2])
K.hint("Resize — arrows")
K.hint()
assert(events[3] == "kuwai:hint:Resize — arrows" and events[4] == "kuwai:hint:", "a hint is shown and cleared")
assert(#banners == 2, "with a shell nothing is said twice")
K.notify(("x"):rep(900))
assert(#events == 4 and #banners == 3, "too long for an event: the banner")
K.banner("broken", 100, "error")
assert(#banners == 4, "a config error never depends on the shell")
print("session messages pass")
