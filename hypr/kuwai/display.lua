local K = require("kuwai.core")

local D = {
	list = { "everyday", "accurate", "movie", "gaming", "battery" },
	describe = {
		everyday = "Configured rates, Night Shift on schedule",
		accurate = "Night Shift held off, strict colour management",
		movie = "External screens at 120 Hz for even film cadence",
		gaming = "Gaming look: no effects, tearing allowed",
		battery = "Built-in panel at 60 Hz",
	},
}

K.colour_apps = K.colour_apps
	or {
		"^gimp", "^org%.gimp", "^krita$", "^org%.kde%.krita$", "^inkscape$", "^org%.inkscape",
		"^darktable$", "^org%.darktable", "^rawtherapee", "^com%.rawtherapee", "^kdenlive$",
		"^org%.kde%.kdenlive$", "^resolve$", "^blender$", "^figma", "^penpot", "^photopea",
		"^shotcut$", "^org%.shotcut", "^digikam$", "^org%.kde%.digikam",
	}

local function valid(name)
	return D.describe[name] ~= nil
end

function D.choice()
	local c = K.state["display"]
	return valid(c) and c or "everyday"
end

function D.current()
	local c = D.choice()
	if c == "everyday" and valid(K.state["display_auto"]) then
		return K.state["display_auto"]
	end
	return c
end

function D.hdr_choice()
	return K.state["display_hdr"] == "on"
end

function D.hdr_active(preset)
	return D.hdr_choice() and (preset or D.current()) ~= "accurate"
end

if K.state["display_auto"] == "movie" then
	K.set_state("display_auto", nil)
	K.set_state("display_why", nil)
end

local rules = {}

local function key_of(output)
	return "screen." .. tostring(output):lower():gsub("[^%w]+", "-")
end
function D.override(spec, m, key_override)
	local k = key_override or key_of(spec.output)
	local scale = tonumber(K.state[k .. ".scale"] or "")
	if scale then
		spec.scale = scale
	end
	local rate = tonumber(K.state[k .. ".rate"] or "")
	local w, h = tostring(spec.mode or ""):match("^(%d+)x(%d+)")
	if not w and m then
		w, h = m.width, m.height
	end
	if rate and w then
		spec.mode = ("%sx%s@%s"):format(w, h, K.state[k .. ".rate"])
	end
	return spec
end
_G.__kuwai_raw_monitor = _G.__kuwai_raw_monitor or hl.monitor
local raw_monitor = _G.__kuwai_raw_monitor
hl.monitor = function(spec, ...)
	if type(spec) == "table" and spec.output and spec.output ~= "" and not spec.disabled then
		local known
		for _, r in ipairs(rules) do
			if r.ref == spec then
				known = r
			end
		end
		if not known then
			local orig = {}
			for k, v in pairs(spec) do
				orig[k] = v
			end
			D.override(spec)
			local base = {}
			for k, v in pairs(spec) do
				base[k] = v
			end
			rules[#rules + 1] = { ref = spec, base = base, orig = orig }
		end
	end
	return raw_monitor(spec, ...)
end

local function internal(m)
	return (m.name or ""):match("^eDP") or (m.name or ""):match("^LVDS") or (m.name or ""):match("^DSI")
end

local function rule_for(m)
	local best, best_len = nil, -1
	local desc = m.description or ""
	for _, r in ipairs(rules) do
		local o = r.base.output
		if o == m.name then
			return r
		end
		if o:sub(1, 5) == "desc:" then
			local pref = o:sub(6)
			if desc:sub(1, #pref) == pref and #pref > best_len then
				best, best_len = r, #pref
			end
		end
	end
	return best
end

local function rule_shared(r, mons)
	if not r then
		return false
	end
	local n = 0
	for _, x in ipairs(mons or hl.get_monitors() or {}) do
		if rule_for(x) == r then
			n = n + 1
			if n > 1 then
				return true
			end
		end
	end
	return false
end

local function screen_key(m, r, mons)
	if r and not rule_shared(r, mons) then
		return key_of(r.orig.output)
	end
	return key_of(m.name)
end

local function mode_for(m, base_mode, preset)
	local w, h = tostring(base_mode or ""):match("^(%d+)x(%d+)")
	w, h = tonumber(w) or m.width, tonumber(h) or m.height
	local rates = {}
	for _, am in ipairs(m.available_modes or {}) do
		if am.width == w and am.height == h then
			rates[#rates + 1] = am.refresh_rate
		end
	end
	local function pick(want)
		for _, r in ipairs(rates) do
			if math.abs(r - want) < 0.5 then
				return ("%dx%d@%d"):format(w, h, want)
			end
		end
	end
	if preset == "movie" and not internal(m) then
		return pick(120)
	elseif preset == "battery" and internal(m) then
		local sixty = pick(60)
		if sixty then
			return sixty
		end
		local low
		for _, r in ipairs(rates) do
			if r >= 40 and r <= 60.5 and (not low or r < low) then
				low = r
			end
		end
		if low then
			return ("%dx%d@%d"):format(w, h, math.floor(low + 0.5))
		end
	end
end

function D.icc_name(m)
	local d = (m.description or m.name or ""):gsub("%s+%x+$", "")
	return (d:lower():gsub("[^%w]+", "-"):gsub("^-+", ""):gsub("-+$", ""))
end
function D.icc_for(m)
	local base = K.home .. "/.local/share/kuwai-data/icc/"
	local full = ((m.description or "") ~= "" and m.description or m.name or ""):lower():gsub("[^%w]+", "-"):gsub("^-+", ""):gsub("-+$", "")
	if full ~= "" and K.exists(base .. full .. ".icc") then
		return base .. full .. ".icc"
	end
	local path = base .. D.icc_name(m) .. ".icc"
	return K.exists(path) and path or nil
end

local function hdr_capable(m, r)
	if r then
		if r.base.hdr == false then
			return false
		end
		if r.base.hdr == true then
			return true
		end
		return not internal(m) and r.base.max_luminance ~= nil
	end
	if type(m.hardware_details) == "table" and m.hardware_details.hdr ~= nil then
		return m.hardware_details.hdr == true
	end
	if m.hdr ~= nil then
		return m.hdr == true
	end
	return not internal(m)
end

local unruled = {}
local applied_screens = {}

local function unruled_key(m)
	return (m.name or "") .. "|" .. (m.description or "")
end

local function unruled_base(m)
	local uk = unruled_key(m)
	if not unruled[uk] then
		local mode
		if m.width and m.height then
			local hz = m.refresh_rate and m.refresh_rate > 0 and math.floor(m.refresh_rate + 0.5) or 0
			local cur_preset = D.current()
			if cur_preset == "battery" or cur_preset == "movie" then
				local best = hz
				for _, am in ipairs(m.available_modes or {}) do
					if am.width == m.width and am.height == m.height and am.refresh_rate and am.refresh_rate > best then
						best = math.floor(am.refresh_rate + 0.5)
					end
				end
				hz = best
			end
			if hz > 0 then
				mode = ("%dx%d@%d"):format(m.width, m.height, hz)
			else
				mode = ("%dx%d"):format(m.width, m.height)
			end
		else
			mode = "preferred"
		end
		local pos = (m.x ~= nil and m.y ~= nil) and ("%dx%d"):format(m.x, m.y) or "auto"
		unruled[uk] = { output = m.name, mode = mode, position = pos, scale = m.scale or "auto" }
	end
	local spec = {}
	for k, v in pairs(unruled[uk]) do
		spec[k] = v
	end
	return spec
end

local function original(m)
	local r = rule_for(m)
	local spec = {}
	if r then
		for k, v in pairs(r.orig) do
			spec[k] = v
		end
		return spec, r
	end
	return unruled_base(m), nil
end

local function compose_screen(m, r, mons, preset)
	local shared = r ~= nil and rule_shared(r, mons)
	local k = screen_key(m, r, mons)
	local base
	if r and not shared then
		local spec = {}
		for sk, sv in pairs(r.orig) do
			spec[sk] = sv
		end
		base = D.override(spec, m, k)
		r.base.scale, r.base.mode = base.scale, base.mode
	else
		local spec = original(m)
		spec.output = m.name
		base = D.override(spec, m, k)
	end
	local hdr = D.hdr_active(preset)
	local mode = mode_for(m, base.mode, preset) or base.mode
	local cm = (hdr and hdr_capable(m, r)) and "hdredid" or base.cm
	local icc = preset == "accurate" and D.icc_for(m) or nil
	local eff = {}
	for sk, sv in pairs(base) do
		eff[sk] = sv
	end
	if shared or not r then
		eff.output = m.name
	end
	eff.mode = mode
	if cm ~= nil then
		eff.cm = cm
	end
	if icc then
		eff.icc = icc
	end
	return eff, base, shared, mode, cm, icc
end

local function apply_screens(preset)
	local mons = hl.get_monitors() or {}
	for _, m in ipairs(mons) do
		local r = rule_for(m)
		local eff, base, shared, mode, cm, icc = compose_screen(m, r, mons, preset)
		if r and not shared then
			r.ref.scale = eff.scale
			r.ref.mode = mode
			r.ref.cm = cm
		end
		local changed = mode ~= base.mode or cm ~= base.cm or icc ~= nil
		local prev = applied_screens[m.name]
		local revert = (not r or shared) and prev ~= nil and (prev.mode ~= mode or prev.cm ~= cm or prev.icc ~= icc)
		if changed or revert then
			if eff.cm == nil and revert and prev.cm ~= nil then
				eff.cm = "srgb"
			end
			pcall(raw_monitor, eff)
			if not r or shared then
				applied_screens[m.name] = changed and { mode = mode, cm = cm, icc = icc } or nil
			end
		end
	end
end

function D.apply()
	local p = D.current()
	local ok, err = pcall(function()
		apply_screens(p)
		if p == "accurate" then
			K.config({ render = { non_shader_cm = 0, direct_scanout = 0 } })
			hl.exec_cmd(K.night_off)
		end
	end)
	if not ok then
		K.err("display " .. p .. ": " .. tostring(err))
	end
end

local function switch(from, to)
	if from == to then
		return
	end
	local mode = K.state["mode"] or "focus"
	if to == "gaming" and mode ~= "gaming" then
		K.set_state("mode_before_display_gaming", mode)
		K.set_state("mode", "gaming")
		if K.sync_gaming_services then
			K.sync_gaming_services(true)
		end
	elseif from == "gaming" and to ~= "gaming" then
		local back = K.state["mode_before_display_gaming"]
		K.set_state("mode_before_display_gaming", nil)
		if mode == "gaming" then
			K.set_state("mode", back or "focus")
		end
		if K.sync_gaming_services then
			K.sync_gaming_services(false)
		end
	end
	if to == "accurate" then
		hl.exec_cmd(K.night_off)
	elseif from == "accurate" and K.night_sync then
		K.night_sync(true)
	end
	hl.dispatch(hl.dsp.reload_config())
end

_G.kuwai = _G.kuwai or {}

function kuwai.display(name)
	if name == nil then
		return D.current()
	end
	if not valid(name) then
		K.notify("kuwai: no display preset '" .. tostring(name) .. "'", 2500, "error")
		return D.current()
	end
	local from = D.current()
	K.set_state("display", name ~= "everyday" and name or nil)
	K.set_state("display_auto", nil)
	K.set_state("display_why", nil)
	switch(from, D.current())
	return name
end

function D.auto(preset, why)
	if K.state["display_auto"] == preset then
		return
	end
	local from = D.current()
	K.set_state("display_auto", preset)
	K.set_state("display_why", preset and why or nil)
	if D.choice() == "everyday" then
		switch(from, D.current())
	end
end

function kuwai.display_profiles()
	local out = {}
	for _, m in ipairs(hl.get_monitors() or {}) do
		local path = K.home .. "/.local/share/kuwai-data/icc/" .. D.icc_name(m) .. ".icc"
		out[#out + 1] = m.name .. "\t" .. (m.description or "") .. "\t" .. path .. "\t" .. (K.exists(path) and "yes" or "no")
	end
	return table.concat(out, "\n")
end

function kuwai.display_hdr(val)
	if val == nil then
		if D.hdr_active() then
			return "on"
		end
		return D.hdr_choice() and "paused" or "off"
	end
	local want
	if val == true or val == "on" then
		want = true
	elseif val == false or val == "off" then
		want = false
	elseif val == "toggle" then
		want = not D.hdr_choice()
	else
		K.notify("kuwai: display_hdr expects on, off or toggle", 2500, "error")
		return kuwai.display_hdr()
	end
	if want == D.hdr_choice() then
		return kuwai.display_hdr()
	end
	K.set_state("display_hdr", want and "on" or nil)
	hl.dispatch(hl.dsp.reload_config())
	return kuwai.display_hdr()
end

function kuwai.displays()
	return table.concat(D.list, " ")
end

local function colour_app(w)
	local c = (w and (w.class or w.initial_class) or ""):lower()
	if c == "" then
		return nil
	end
	for _, pat in ipairs(K.colour_apps) do
		if c:match(pat) then
			return w.class
		end
	end
end

local function find_colour(gone)
	local why
	for _, w in ipairs(hl.get_windows() or {}) do
		if w ~= gone and (not gone or w.address ~= gone.address) then
			why = why or colour_app(w)
		end
	end
	return why
end

function D.battery_auto()
	if K.feature("auto_display") and K.feature("auto_battery") and K.ac_online and K.ac_online() == false then
		return "battery", "On battery"
	end
end

function D.sync_battery(defer_reload)
	if K.shutting_down or not K.feature("auto_display") or D.choice() ~= "everyday" then
		return false
	end
	if find_colour() then
		return false
	end
	local want, why = D.battery_auto()
	if K.state["display_auto"] == want then
		return false
	end
	local from = D.current()
	K.set_state("display_auto", want)
	K.set_state("display_why", want and why or nil)
	if defer_reload then
		if from == "accurate" and K.night_sync then
			K.night_sync(true)
		end
	else
		switch(from, D.current())
	end
	return true
end

local restore_pending = false
function D.reconcile(gone, hint)
	if K.shutting_down or not K.feature("auto_display") or D.choice() ~= "everyday" then
		return
	end
	local colour = colour_app(hint) or find_colour(gone)
	if colour then
		D.auto("accurate", colour)
	elseif K.state["display_auto"] ~= D.battery_auto() and not restore_pending then
		restore_pending = true
		hl.timer(function()
			restore_pending = false
			if K.shutting_down or D.choice() ~= "everyday" or find_colour() then
				return
			end
			D.auto(D.battery_auto())
		end, { timeout = 2500, type = "oneshot" })
	end
end

for _, event in ipairs({ "window.open", "window.class" }) do
	hl.on(event, function(w)
		D.reconcile(nil, w)
	end)
end
local destroy_pending = false
hl.on("window.destroy", function()
	if K.shutting_down or destroy_pending then
		return
	end
	destroy_pending = true
	hl.timer(function()
		destroy_pending = false
		D.reconcile()
	end, { timeout = 1, type = "oneshot" })
end)
K.defer(function()
	D.reconcile()
end)

kuwai.display_module = D

local function screen_named(name)
	for _, m in ipairs(hl.get_monitors() or {}) do
		if m.name == name then
			return m
		end
	end
end

local function apply_override(m, preset_only)
	local mons = hl.get_monitors() or {}
	local r = rule_for(m)
	local eff, base, shared, mode, cm, icc = compose_screen(m, r, mons, D.current())
	if preset_only and mode == base.mode and cm == base.cm and not icc then
		return
	end
	local ok = pcall(raw_monitor, eff)
	if ok and r and not shared then
		r.ref.scale, r.ref.mode, r.ref.cm = eff.scale, mode, cm
	elseif ok and (not r or shared) then
		applied_screens[m.name] = { mode = mode, cm = cm, icc = icc }
	end
	return ok, eff
end

local pending_snapshots = {}
local pending_gen = 0

local function save_rollback(k, snap)
	if not snap then
		K.set_state(k .. ".rollback", nil)
		return
	end
	K.set_state(k .. ".rollback", (snap.scale or "") .. "|" .. (snap.rate or ""))
end

local function recover_pending_rollbacks()
	local to_recover = {}
	for sk, sv in pairs(K.state) do
		local base = type(sk) == "string" and sk:match("^(.+)%.rollback$")
		if base and type(sv) == "string" then
			to_recover[base] = sv
		end
	end
	for base, sv in pairs(to_recover) do
		local sc, rt = sv:match("^([^|]*)|(.*)$")
		K.set_state(base .. ".scale", sc ~= "" and sc or nil)
		K.set_state(base .. ".rate", rt ~= "" and rt or nil)
		K.set_state(base .. ".rollback", nil)
	end
end

local function arm_rollback_timer(name, k, gen)
	if type(hl.timer) ~= "function" then
		return
	end
	hl.timer(function()
		local cur = pending_snapshots[k]
		if cur and cur.gen == gen then
			kuwai.screen(name, "revert")
		end
	end, { timeout = 16000, type = "oneshot" })
end

function D.pending_snapshot(name)
	local m = screen_named(name)
	if not m then
		return nil
	end
	local mons = hl.get_monitors() or {}
	local k = screen_key(m, rule_for(m), mons)
	return pending_snapshots[k]
end

function kuwai.screen(name, field, value)
	local m = screen_named(name)
	if not m then
		return "no screen " .. tostring(name)
	end
	local mons = hl.get_monitors() or {}
	local k = screen_key(m, rule_for(m), mons)
	local prev_scale = K.state[k .. ".scale"]
	local prev_rate = K.state[k .. ".rate"]
	if field == "confirm" then
		pending_snapshots[k] = nil
		save_rollback(k, nil)
		return name .. ": confirmed"
	elseif field == "revert" then
		local snap = pending_snapshots[k]
		if not snap then
			return "no pending change on " .. name
		end
		K.set_state(k .. ".scale", snap.scale)
		K.set_state(k .. ".rate", snap.rate)
		local ok, applied = apply_override(m)
		if not ok then
			K.set_state(k .. ".scale", prev_scale)
			K.set_state(k .. ".rate", prev_rate)
			return "couldn't revert " .. name
		end
		pending_snapshots[k] = nil
		save_rollback(k, nil)
		return name .. ": " .. tostring(applied.mode) .. " · scale " .. tostring(applied.scale)
	elseif field == "reset" then
		K.set_state(k .. ".scale", nil)
		K.set_state(k .. ".rate", nil)
		local ok, applied = apply_override(m)
		if not ok then
			K.set_state(k .. ".scale", prev_scale)
			K.set_state(k .. ".rate", prev_rate)
			return "couldn't apply it to " .. name
		end
		pending_snapshots[k] = nil
		save_rollback(k, nil)
		return name .. ": " .. tostring(applied.mode) .. " · scale " .. tostring(applied.scale)
	elseif field == "scale" then
		local n = tonumber(value)
		if not n or n < 0.5 or n > 3 then
			return "scale takes 0.5 to 3"
		end
		local had_snapshot = pending_snapshots[k] ~= nil
		pending_gen = pending_gen + 1
		if not had_snapshot then
			pending_snapshots[k] = { scale = prev_scale, rate = prev_rate, gen = pending_gen }
			save_rollback(k, pending_snapshots[k])
		else
			pending_snapshots[k].gen = pending_gen
		end
		K.set_state(k .. ".scale", ("%g"):format(n))
		local ok, applied = apply_override(m)
		if not ok then
			K.set_state(k .. ".scale", prev_scale)
			K.set_state(k .. ".rate", prev_rate)
			if not had_snapshot then
				pending_snapshots[k] = nil
				save_rollback(k, nil)
			end
			return "couldn't apply it to " .. name
		end
		arm_rollback_timer(name, k, pending_gen)
		return name .. ": " .. tostring(applied.mode) .. " · scale " .. tostring(applied.scale)
	elseif field == "rate" then
		local n, matched = tonumber(value), nil
		for _, am in ipairs(m.available_modes or {}) do
			if am.width == m.width and am.height == m.height and n then
				if math.abs(am.refresh_rate - n) < 0.02 then
					matched = am.refresh_rate
					break
				elseif not matched and math.abs(am.refresh_rate - n) < 0.5 then
					matched = am.refresh_rate
				end
			end
		end
		if not matched then
			return ("%s has no %s Hz at %dx%d"):format(name, tostring(value), m.width, m.height)
		end
		local rate_str = math.abs(matched - math.floor(matched + 0.5)) < 0.01
			and tostring(math.floor(matched + 0.5))
			or (("%.2f"):format(matched):gsub("0+$", ""):gsub("%.$", ""))
		local had_snapshot = pending_snapshots[k] ~= nil
		pending_gen = pending_gen + 1
		if not had_snapshot then
			pending_snapshots[k] = { scale = prev_scale, rate = prev_rate, gen = pending_gen }
			save_rollback(k, pending_snapshots[k])
		else
			pending_snapshots[k].gen = pending_gen
		end
		K.set_state(k .. ".rate", rate_str)
		local ok, applied = apply_override(m)
		if not ok then
			K.set_state(k .. ".scale", prev_scale)
			K.set_state(k .. ".rate", prev_rate)
			if not had_snapshot then
				pending_snapshots[k] = nil
				save_rollback(k, nil)
			end
			return "couldn't apply it to " .. name
		end
		arm_rollback_timer(name, k, pending_gen)
		return name .. ": " .. tostring(applied.mode) .. " · scale " .. tostring(applied.scale)
	else
		return "usage: scale N | rate HZ | reset | confirm | revert"
	end
end

function kuwai.screens_json()
	local out = {}
	local mons = hl.get_monitors() or {}
	for _, m in ipairs(mons) do
		local k = screen_key(m, rule_for(m), mons)
		local rates, seen = {}, {}
		for _, am in ipairs(m.available_modes or {}) do
			local hz = math.floor(am.refresh_rate + 0.5)
			if am.width == m.width and am.height == m.height and not seen[hz] then
				seen[hz] = true
				rates[#rates + 1] = hz
			end
		end
		table.sort(rates)
		local rs = {}
		for i, v in ipairs(rates) do
			rs[i] = tostring(v)
		end
		out[#out + 1] = ('{"name":%s,"description":%s,"size":"%d × %d","rate":%d,"scale":%g,"rates":[%s],"changed":%s,"pending":%s}'):format(
			K.json_str(m.name), K.json_str(m.description or ""), m.width or 0, m.height or 0, math.floor((m.refresh_rate or 0) + 0.5), m.scale or 1,
			table.concat(rs, ","), tostring(K.state[k .. ".scale"] ~= nil or K.state[k .. ".rate"] ~= nil), tostring(pending_snapshots[k] ~= nil))
	end
	return "[" .. table.concat(out, ",") .. "]"
end

local function apply_saved_overrides(target)
	local mons = hl.get_monitors() or {}
	for _, m in ipairs(mons) do
		if not target or m.name == target then
			local k = screen_key(m, rule_for(m), mons)
			if K.state[k .. ".scale"] or K.state[k .. ".rate"] then
				apply_override(m)
			elseif target and (D.current() ~= "everyday" or D.hdr_active()) then
				apply_override(m, true)
			end
			if target then
				return true
			end
		end
	end
end

hl.on("hyprland.start", function()
	recover_pending_rollbacks()
	apply_saved_overrides(nil)
end)

hl.on("monitor.added", function(m)
	if K.shutting_down then
		return
	end
	local name = type(m) == "string" and m or ((type(m) == "table" or type(m) == "userdata") and m.name)
	if not name or name == "" or apply_saved_overrides(name) then
		return
	end
	hl.timer(function()
		if not K.shutting_down then
			apply_saved_overrides(name)
		end
	end, { timeout = 300, type = "oneshot" })
end)

return D
