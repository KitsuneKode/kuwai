local K = require("kuwai.core")
local enabled, ignored, timer, stroke, pending
local serial, guards, down = 0, {}, {}
local right_ctrl = 105
local captured = false
local want_forward, forward = false, false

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

local function start(source)
	if stroke or next(down) then return end
	cancel()
	local owner, p = context(), hl.get_cursor_pos()
	if not owner or not p then return end
	for code in pairs(K.mods_down or {}) do
		if source == "forward" or code ~= right_ctrl then return end
	end
	if timer then
		timer:set_enabled(true)
	else
		local ok, handle = pcall(hl.timer, sample, { timeout = 4, type = "repeat" })
		if not ok or not handle then return end
		timer = handle
	end
	serial = serial + 1
	stroke = { source = source, owner = owner, x = math.floor(p.x), y = math.floor(p.y), ticks = 0 }
	send("begin", p)
end

local function finish(source)
	if not stroke or stroke.source ~= source then return end
	local p = hl.get_cursor_pos()
	if not p or stroke.owner ~= context() then return cancel() end
	timer:set_enabled(false)
	pending, stroke = { owner = stroke.owner, until_time = K.clock() + 9 }, nil
	send("end", p)
end

local function key(code, _, state)
	if not enabled then return end
	if code == 50 or code == 62 then down[code] = state ~= 0 or nil end
	if state == 1 and (code ~= right_ctrl or (stroke and stroke.source == "forward")) then
		cancel()
	elseif code == right_ctrl and state == 0 then
		finish("ctrl")
	end
end

local function press_forward()
	if down[276] then
		if not captured then return { pass_event = true } end
		return
	end
	captured = stroke ~= nil
	if captured then
		cancel()
	else
		start("forward")
		captured = stroke ~= nil
	end
	down[276] = true
	if not captured then return { pass_event = true } end
end

local function release_forward()
	down[276] = nil
	if not captured then return { pass_event = true } end
	captured = false
	finish("forward")
end

local function install()
	guards[#guards + 1] = assert(hl.on("input.keyboard.key", key))
	for _, event in ipairs({ "config.unload", "monitor.layout_changed", "keybinds.submap", "window.active", "window.fullscreen", "window.class", "workspace.active" }) do
		guards[#guards + 1] = assert(hl.on(event, cancel))
	end
	local function watch(name, fn, release, consume)
		local handle = hl.bind(name, fn, {
			release = release == true, non_consuming = not consume, transparent = true,
			ignore_mods = name:match("^mouse:") ~= nil or name == "code:" .. right_ctrl,
		})
		guards[#guards + 1] = assert(handle)
	end
	for n = 272, forward and 275 or 276 do
		watch("mouse:" .. n, function()
			down[n] = true
			if stroke then cancel() end
		end)
		watch("mouse:" .. n, function() down[n] = nil end, true)
	end
	for _, wheel in ipairs({ "mouse_up", "mouse_down", "mouse_left", "mouse_right" }) do
		watch("CTRL + " .. wheel, cancel)
		if forward then watch(wheel, function() if stroke then cancel() end end) end
	end
	if forward then
		watch("mouse:276", press_forward, false, true)
		watch("mouse:276", release_forward, true, true)
	end
	watch("code:" .. right_ctrl, function() start("ctrl") end)
end

local function uninstall()
	for _, b in ipairs(guards) do b:remove() end
	guards, down, captured = {}, {}, false
end

function kuwai.draw_config(on, list, mouse)
	cancel()
	want_forward = mouse == true
	local next_forward = want_forward and (K.state["mouse.thumb"] or "app") == "app"
	if forward ~= next_forward then uninstall() end
	forward = next_forward
	enabled, ignored = on == true, tostring(list or ""):lower()
	if enabled and #guards == 0 then
		local ok, err = pcall(install)
		if not ok then
			enabled = false
			K.err("draw gestures: " .. tostring(err))
		end
	end
	if not enabled then uninstall() end
	return hl.dsp.no_op()
end

function K.draw_thumb_changed()
	if enabled and want_forward then kuwai.draw_config(true, ignored, true) end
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
