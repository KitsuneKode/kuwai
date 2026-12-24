local WINDOW = 2
local SLOTS = {
	overview = { ttl = 15, previews = true, shell = true },
	switcher = { ttl = 15, previews = true, shell = true },
	shell = { ttl = 15, shell = true },
	shot = { ttl = 4, once = true },
	scroll = { ttl = 60 },
	pick = { ttl = 2, once = true },
}
local PICKS = { selection = true, ["t3-snap-shot"] = true }
local PAUSE = 0.45
local QUIET = 60
local TAIL = 3
local RESTARTS, RESTART_SPAN = 4, 6

return function(K)
	local function rule(kind, spec)
		local ok, made = pcall(hl[kind], spec)
		return ok and made or nil
	end
	local windows = rule("window_rule", { name = "privacy-windows", match = { class = K.privacy.windows }, no_screen_share = true })
	local layers = rule("layer_rule", { name = "privacy-layers", match = { namespace = K.privacy.layers }, no_screen_share = true })
	local windows_still = rule("window_rule", { name = "privacy-windows-still", match = { class = K.privacy.windows }, no_anim = true, enabled = false })
	local layers_still = rule("layer_rule", { name = "privacy-layers-still", match = { namespace = K.privacy.layers }, no_anim = true, enabled = false })

	local session = os.getenv("HYPRLAND_INSTANCE_SIGNATURE") or ""
	local stream = K.state.share_stream == session
	local direct = K.state.share_direct == session
	local engaged = (stream or direct) and K.state.sharing == "1"
	local seen, due, portal = false, false, stream
	local picking, picks, foreign, began, last, run, ended = 0, 0, 0, 0, 0, 0, -TAIL
	local own, slots, starts, refused = {}, {}, {}, {}
	local shown = { [windows or 1] = true, [layers or 2] = true, [windows_still or 3] = false, [layers_still or 4] = false }

	local function after(seconds, fn)
		hl.timer(fn, { timeout = math.floor(seconds * 1000), type = "oneshot" })
	end
	local function set(which, on)
		if not which or shown[which] == on then
			return false
		end
		shown[which] = on
		pcall(function()
			which:set_enabled(on)
		end)
		return true
	end
	local function held(previews, lifting)
		local alive
		for name, till in pairs(slots) do
			local kind = SLOTS[name]
			if kind.shell and alive == nil then
				alive = K.shell_alive()
			end
			if K.clock() >= till or (kind.shell and not alive) then
				slots[name] = nil
			elseif (previews or not kind.previews) and not (lifting and refused[name]) then
				return true
			end
		end
		return false
	end
	local function portal_known()
		if not K.exists(K.runtime .. "/pipewire-0.lock") then
			return true
		end
		local said_in, said_by = tostring(K.state.share_said or ""):match("^(.*):(%d+)$")
		return said_in == session and K.shell_alive(said_by)
	end
	local function watched()
		return stream or direct or picking > 0 or not portal_known()
	end
	local function refresh()
		local busy = watched()
		if busy then
			for name in pairs(slots) do
				refused[name] = true
			end
		end
		local all = not busy and held(false, true)
		local some = all or (not busy and held(true, true))
		local changed = set(windows, not some)
		changed = set(layers, not all) or changed
		changed = set(windows_still, busy) or changed
		changed = set(layers_still, busy) or changed
		if changed and hl.exec_scheduled_prop_refresh_immediately then
			pcall(hl.exec_scheduled_prop_refresh_immediately)
		end
	end
	local function mark(on)
		if direct ~= on then
			direct = on
			K.set_state("share_direct", on and session or nil)
		end
	end
	local function ask()
		hl.exec_cmd(K.q(K.bin .. "/kuwai-capture-watch"))
	end
	local function engage()
		if engaged then
			return
		end
		engaged = true
		K.set_state("sharing", "1")
		hl.exec_cmd(K.bin .. "/kuwai notifs mute-on")
		K.notify("Sharing your screen — notifications muted, private apps hidden", 3000, "info", "screencast")
	end
	local function release()
		if not stream and not direct and engaged then
			engaged = false
			K.set_state("sharing", "0")
			hl.exec_cmd(K.bin .. "/kuwai notifs mute-off")
		end
		refresh()
	end
	local function over()
		run = run + 1
		seen, due, portal = false, false, stream
		mark(false)
		release()
	end
	local function restarted(at)
		local kept = {}
		for _, t in ipairs(starts) do
			if at - t < RESTART_SPAN then
				kept[#kept + 1] = t
			end
		end
		kept[#kept + 1] = at
		starts = kept
		return #kept >= RESTARTS
	end
	local function suspect()
		portal = portal or stream or K.clock() - ended < TAIL
		if direct then
			return
		end
		run = run + 1
		seen, due = false, false
		mark(true)
		refresh()
		local mine = run
		after(2.5, function()
			if direct and run == mine then
				due = true
				if foreign > 0 or seen then
					engage()
				end
			end
		end)
	end
	local function adopt()
		for kind, n in pairs(own) do
			if n > 0 and not held(kind == WINDOW) then
				foreign = foreign + n
				own[kind] = nil
			end
		end
		if foreign > 0 and not direct then
			suspect()
			ask()
		end
	end

	K.set_state("sharing", engaged and "1" or "0")
	if K.state.shares then
		K.set_state("shares", nil)
	end

	function kuwai.capture_hold(on, source, seconds)
		local tag = type(source) == "string" and source or "shell"
		local kind = SLOTS[tag]
		if not kind then
			return hl.dsp.no_op()
		end
		if on then
			if kind.shell and not K.shell_alive() then
				return hl.dsp.no_op()
			end
			local ttl = math.max(1, math.min(60, tonumber(seconds) or kind.ttl))
			slots[tag], refused[tag] = K.clock() + ttl, nil
			after(ttl + 0.05, refresh)
			after(ttl + 1, adopt)
		else
			slots[tag] = nil
			after(1, adopt)
		end
		refresh()
		return hl.dsp.no_op()
	end
	function kuwai.capture_reset()
		slots = {}
		refresh()
		return hl.dsp.no_op()
	end

	function kuwai.share_stream(on, pid)
		local said = pid and (session .. ":" .. tostring(math.floor(pid))) or K.state.share_said
		if said ~= K.state.share_said then
			K.set_state("share_said", said)
		end
		if on and not stream then
			stream, portal = true, true
			K.set_state("share_stream", session)
			refresh()
			engage()
		elseif not on and stream then
			stream, ended = false, K.clock()
			K.set_state("share_stream", nil)
			if direct and foreign == 0 and not seen then
				over()
			else
				release()
			end
		else
			refresh()
		end
		return hl.dsp.no_op()
	end

	function kuwai.viewer(what)
		if not direct then
			return hl.dsp.no_op()
		end
		local left = seen or what == "gone"
		seen = what == "seen"
		if seen then
			if due then
				engage()
			end
		elseif foreign > 0 then
			return hl.dsp.no_op()
		elseif left then
			over()
		elseif what == "none" then
			if portal then
				if not stream then
					over()
				end
			else
				local mine = last
				after(math.max(0.05, QUIET - (K.clock() - last)), function()
					if direct and foreign == 0 and not seen and last == mine then
						over()
					end
				end)
			end
		end
		return hl.dsp.no_op()
	end

	local function share_picker(w)
		return w and (w.class or "") == "hyprland-share-picker"
	end
	hl.on("window.open_early", function(w)
		if share_picker(w) then
			picking = picking + 1
			refresh()
		end
	end)
	hl.on("window.close", function(w)
		if share_picker(w) and picking > 0 then
			after(10, function()
				picking = math.max(0, picking - 1)
				refresh()
			end)
		end
	end)
	hl.on("layer.opened", function(l)
		if l and PICKS[l.namespace or ""] then
			picks = picks + 1
			kuwai.capture_hold(true, "pick", 60)
		end
	end)
	hl.on("layer.closed", function(l)
		if l and PICKS[l.namespace or ""] and picks > 0 then
			picks = picks - 1
			if picks == 0 then
				kuwai.capture_hold(true, "pick")
			end
		end
	end)

	hl.on("screenshare.state", function(active, kind)
		kind = kind or 1
		local at = K.clock()
		if active then
			if held(kind == WINDOW) then
				own[kind] = (own[kind] or 0) + 1
				if kind ~= WINDOW and not slots.shell and not slots.scroll then
					after(1, function()
						if (own[kind] or 0) > 0 then
							slots.shot, slots.pick = nil, nil
							adopt()
							refresh()
						end
					end)
				end
				return
			end
			foreign = foreign + 1
			if not direct then
				began = at
				suspect()
				ask()
			end
			last = at
			if restarted(at) then
				engage()
			end
			return
		end
		if (own[kind] or 0) > 0 then
			own[kind] = own[kind] - 1
			return
		end
		foreign = math.max(0, foreign - 1)
		if not direct or foreign > 0 then
			return
		end
		last = at
		if began > 0 and at - began < PAUSE and not seen and not portal and not engaged then
			return over()
		end
		began = 0
		ask()
	end)

	function kuwai.privacy_resync()
		K.set_state("sharing", engaged and "1" or "0")
		hl.exec_cmd(K.bin .. "/kuwai notifs " .. (engaged and "mute-on" or "mute-off"))
		return hl.dsp.no_op()
	end
	function kuwai.privacy_clear(force)
		if not force and (stream or direct) then
			return hl.dsp.no_op()
		end
		foreign, stream, picking, engaged, own, starts = 0, false, 0, false, {}, {}
		K.set_state("share_stream", nil)
		over()
		K.set_state("sharing", "0")
		hl.exec_cmd(K.bin .. "/kuwai notifs mute-off")
		return hl.dsp.no_op()
	end

	if direct then
		after(0.5, ask)
	end
	refresh()
end
