local K = require("kuwai.core")
local enabled, ignored, timer, stroke, pending
local serial, guards, down = 0, {}, {}
local right_ctrl = 105

for _, aid in ipairs({ "SUPER+V", "SUPER+CTRL+LEFT", "SUPER+CTRL+RIGHT", "SUPER+A", "SUPER+N" }) do
	local e = K.palette_index["|" .. aid]
	if e then e.drawInstant = true end
end

local function send(kind, p)
	local xy = p and (":%d:%d"):format(math.floor(p.x), math.floor(p.y)) or ""
	hl.dispatch(hl.dsp.event("kuwai:draw:" .. serial .. ":" .. kind .. xy))
end

local function context()
	if not enabled or K.locked() then return nil end
	local sub = hl.get_current_submap()
	if sub and sub ~= "" and sub ~= "reset" then return nil end
	local w = hl.get_active_window()
	if not w then return "" end
	if (w.fullscreen or 0) >= 2 or (K.game and K.game.identify(w)) then return nil end
	local class = (w.class or ""):lower()
	for part in ignored:gmatch("[^,]+") do
		local token = part:match("^%s*(.-)%s*$")
		if token ~= "" and class:find(token, 1, true) then return nil end
	end
	return w.stable_id or w.address
end

local function cancel()
	if stroke or pending then
		stroke, pending = nil, nil
		timer:set_enabled(false)
		send("cancel")
	end
end

local function sample()
	if not stroke then return end
	local p = hl.get_cursor_pos()
	stroke.ticks = stroke.ticks + 1
	if not p or stroke.ticks >= 2000 then return cancel() end
	local x, y = math.floor(p.x), math.floor(p.y)
	if stroke.x ~= x or stroke.y ~= y then
		stroke.x, stroke.y = x, y
		send("move", p)
	end
end

local function start()
	if stroke or next(down) then return end
	cancel()
	local owner, p = context(), hl.get_cursor_pos()
	if not owner or not p then return end
	for code in pairs(K.mods_down or {}) do
		if code ~= right_ctrl then return end
	end
	if timer then
		timer:set_enabled(true)
	else
		local ok, handle = pcall(hl.timer, sample, { timeout = 4, type = "repeat" })
		if not ok or not handle then return end
		timer = handle
	end
	serial = serial + 1
	stroke = { owner = owner, x = math.floor(p.x), y = math.floor(p.y), ticks = 0 }
	send("begin", p)
end

local function key(code, _, state)
	if not enabled then return end
	if code ~= right_ctrl then
		if state == 1 then cancel() end
	elseif state == 0 and stroke then
		local p = hl.get_cursor_pos()
		if not p or stroke.owner ~= context() then return cancel() end
		timer:set_enabled(false)
		pending, stroke = { owner = stroke.owner, until_time = K.clock() + 9 }, nil
		send("end", p)
	end
end

local function install()
	local function watch(name, fn, release)
		local handle = hl.bind(name, fn, {
			release = release == true, non_consuming = true, transparent = true,
			ignore_mods = name:match("^mouse:") ~= nil,
		})
		guards[#guards + 1] = assert(handle)
	end
	for n = 272, 276 do
		watch("mouse:" .. n, function()
			down[n] = true
			if stroke then cancel() end
		end)
		watch("mouse:" .. n, function() down[n] = nil end, true)
	end
	for _, wheel in ipairs({ "mouse_up", "mouse_down", "mouse_left", "mouse_right" }) do
		watch("CTRL + " .. wheel, cancel)
	end
	watch("code:" .. right_ctrl, start)
end

function kuwai.draw_config(on, list)
	cancel()
	enabled, ignored = on == true, tostring(list or ""):lower()
	if enabled and #guards == 0 then
		local ok, err = pcall(install)
		if not ok then
			enabled = false
			K.err("draw gestures: " .. tostring(err))
		end
	end
	if not enabled then
		for _, b in ipairs(guards) do b:remove() end
		guards, down = {}, {}
	end
	return hl.dsp.no_op()
end

function kuwai.draw_cancel(id)
	if id == serial then cancel() end
	return hl.dsp.no_op()
end

function kuwai.draw_run(id, aid, confirmed)
	if id == serial and pending then
		local ticket = pending
		pending = nil
		local e = K.palette_index["|" .. aid]
		if K.keys and e and (e.drawInstant or confirmed == true) and not K.keys.fixed(e)
			and ticket.until_time >= K.clock() and context() == ticket.owner then
			return kuwai.run("a:" .. aid)
		end
	end
	return hl.dsp.no_op()
end

hl.on("input.keyboard.key", key)
for _, event in ipairs({ "config.unload", "monitor.layout_changed", "keybinds.submap", "window.active", "window.fullscreen", "window.class", "workspace.active" }) do
	hl.on(event, cancel)
end
