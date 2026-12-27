local K = require("kuwai.core")

local D = {
	list = { "everyday", "accurate", "design", "photo", "video", "movie", "gaming", "battery" },
	describe = {
		everyday = "Configured rates, Night Shift on schedule",
		accurate = "Night Shift held off, strict colour management",
		design = "Accurate for UI and web work in sRGB, configured rates",
		photo = "Accurate for photo editing, configured rates",
		video = "Accurate SDR for video, even 24, 30 and 60 fps cadence",
		movie = "Even 24, 30 and 60 fps cadence, 120 Hz where supported",
		gaming = "Gaming look: no effects, tearing allowed",
		battery = "Built-in panel at 60 Hz",
	},
	creator = { accurate = true, design = true, photo = true, video = true },
	cadence = { movie = true, video = true },
	content_fps = { 24, 30, 60 },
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

local preview
if K.state.display_hdr_preview then K.set_state("display_hdr_preview", nil) end

function D.hdr_choice()
	return preview ~= nil or K.state["display_hdr"] == "on"
end

function D.creative(preset)
	return D.creator[preset or D.current()] == true
end

function D.holds_light(preset)
	return D.creative(preset)
end

function D.family(preset)
	if D.creative(preset) then
		return "creator"
	end
	return preset == "gaming" and "gaming" or "plain"
end

function D.hdr_active(preset)
	return D.hdr_choice() and not D.creative(preset)
end

if K.state["display_auto"] == "movie" then
	K.set_state("display_auto", nil)
	K.set_state("display_why", nil)
end

local rules = {}

local function key_of(output)
	return "screen." .. tostring(output):lower():gsub("[^%w]+", "-")
end
local placement = { left = "auto-left", right = "auto-right", above = "auto-center-up", below = "auto-center-down" }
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
	local place = K.state[k .. ".place"] or ""
	if placement[place] then
		spec.position, spec.mirror = placement[place], nil
	elseif place:find("^mirror:") then
		spec.mirror = place:sub(8)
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
	local best, best_len, named = nil, -1, nil
	local desc = m.description or ""
	for _, r in ipairs(rules) do
		local o = r.base.output
		if o == m.name then
			named = r
		elseif o:sub(1, 5) == "desc:" then
			local pref = o:sub(6)
			if desc:sub(1, #pref) == pref and #pref >= best_len then
				best, best_len = r, #pref
			end
		end
	end
	return named or best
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

local function in_use(m)
	return m.enabled ~= false and not m.disabled
end

local function external_in_use(mons, except)
	for _, x in ipairs(mons or {}) do
		if x ~= except and x.name ~= except.name and not internal(x) and in_use(x) then
			return true
		end
	end
	return false
end

function D.hz_text(r)
	local whole = math.floor(r + 0.5)
	if math.abs(r - whole) < 0.01 then
		return tostring(whole)
	end
	return (("%.2f"):format(r):gsub("0+$", ""):gsub("%.$", ""))
end

function D.cadence_score(hz)
	local n = 0
	for _, fps in ipairs(D.content_fps) do
		local whole = math.floor(hz / fps + 0.5)
		if whole >= 1 and math.abs(hz - whole * fps) <= whole * fps * 0.0025 then
			n = n + 1
		end
	end
	return n
end

function D.cadence_rate(rates, base_hz)
	local best, best_score = nil, base_hz and D.cadence_score(base_hz) or -1
	for _, r in ipairs(rates) do
		local s = D.cadence_score(r)
		local closer = best and base_hz and math.abs(r - base_hz) < math.abs(best - base_hz)
		if s > best_score or (best and s == best_score and closer) then
			best, best_score = r, s
		end
	end
	return best
end

local function mode_rate(mode)
	return tonumber(tostring(mode or ""):match("@([%d%.]+)"))
end

local function mode_for(m, base_mode, preset, mons)
	local w, h = tostring(base_mode or ""):match("^(%d+)x(%d+)")
	w, h = tonumber(w) or m.width, tonumber(h) or m.height
	local rates = {}
	for _, am in ipairs(m.available_modes or {}) do
		if am.width == w and am.height == h and am.refresh_rate then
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
	if D.cadence[preset] and (not internal(m) or not external_in_use(mons or hl.get_monitors(), m)) then
		local base_hz = mode_rate(base_mode)
		if not base_hz and tostring(base_mode or ""):match("^%d+x%d+") and m.refresh_rate and m.refresh_rate > 0 then
			base_hz = m.refresh_rate
		end
		local even = D.cadence_rate(rates, base_hz)
		if even then
			return ("%dx%d@%s"):format(w, h, D.hz_text(even))
		end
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
local function icc_id(m)
	return ((m.description or "") ~= "" and m.description or m.name or ""):lower():gsub("[^%w]+", "-"):gsub("^-+", ""):gsub("-+$", "")
end

function D.icc_for(m)
	local base = K.home .. "/.local/share/kuwai-data/icc/"
	local full = icc_id(m)
	if full ~= "" and K.exists(base .. full .. ".icc") then
		return base .. full .. ".icc"
	end
	local path = base .. D.icc_name(m) .. ".icc"
	return K.exists(path) and path or nil
end

function D.icc_always(k)
	return K.state[k .. ".icc"] == "always"
end

function D.icc_wanted(m, k, preset, hdr_on)
	if hdr_on then
		return nil
	end
	if D.creative(preset) or (preset ~= "gaming" and D.icc_always(k)) then
		return D.icc_for(m)
	end
end

local function hdr_support(m, r)
	if r and (r.base.hdr == false or r.base.supports_hdr == -1) then return "disabled" end
	local hdr, details = m.hdr, m.hardware_details
	if type(details) == "table" and details.hdr ~= nil then hdr = details.hdr end
	if hdr == false then return "unsupported" end
	if hdr == true then return "supported" end
	if r and (r.base.hdr == true or r.base.supports_hdr == 1 or (not internal(m) and r.base.max_luminance)) then
		return "configured"
	end
	return "unknown"
end

local function hdr_id(m)
	return key_of(m.name) .. "." .. icc_id(m)
end

local function hdr_capable(m, r)
	local status = hdr_support(m, r)
	local target = preview and preview.target or K.state.display_hdr_target
	return (status == "supported" or status == "configured") and (not target or target == hdr_id(m))
end

local unruled = {}
local applied_screens = {}

local function unruled_key(m)
	return (m.name or "") .. "|" .. (m.description or "")
end

local function held_key(m)
	return key_of(m.name) .. ".held"
end

local function has_mode(m, mode)
	local w, h = tostring(mode or ""):match("^(%d+)x(%d+)")
	local hz = mode_rate(mode)
	if not (w and hz) then
		return false
	end
	for _, am in ipairs(m.available_modes or {}) do
		if am.width == tonumber(w) and am.height == tonumber(h) and am.refresh_rate and math.abs(am.refresh_rate - hz) < 0.5 then
			return true
		end
	end
	return false
end

local function held_mode(m)
	local rec = K.state[held_key(m)]
	local mode, desc = tostring(rec or ""):match("^([^|]+)|(.*)$")
	if mode and desc == (m.description or "") and has_mode(m, mode) then
		return mode
	end
end

local function unruled_base(m)
	local uk = unruled_key(m)
	if not unruled[uk] then
		local mode = held_mode(m)
		if not mode and m.width and m.height then
			local hz = m.refresh_rate and m.refresh_rate > 0 and m.refresh_rate or 0
			local cur_preset = D.current()
			if cur_preset == "battery" or D.cadence[cur_preset] then
				for _, am in ipairs(m.available_modes or {}) do
					if am.width == m.width and am.height == m.height and am.refresh_rate and am.refresh_rate > hz then
						hz = am.refresh_rate
					end
				end
			end
			if hz > 0 then
				mode = ("%dx%d@%s"):format(m.width, m.height, D.hz_text(hz))
			else
				mode = ("%dx%d"):format(m.width, m.height)
			end
		elseif not mode then
			mode = "preferred"
		end
		local pos = (m.x ~= nil and m.y ~= nil) and ("%dx%d"):format(m.x, m.y) or "auto"
		unruled[uk] = { output = m.name, mode = mode, position = pos, scale = m.scale or "auto" }
		if tostring(m.current_format or m.format or ""):match("2101010") then
			unruled[uk].bitdepth = 10
		end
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
	local mode = mode_for(m, base.mode, preset, mons) or base.mode
	local hdr_on = hdr and hdr_capable(m, r)
	local cm = hdr_on and "hdredid" or base.cm
	local icc = D.icc_wanted(m, k, preset, hdr_on)
	local eff = {}
	for sk, sv in pairs(base) do
		eff[sk] = sv
	end
	if shared or not r then
		eff.output = m.name
	end
	eff.mode = mode
	eff.mirror = base.mirror or ""
	if cm ~= nil then
		eff.cm = cm
	end
	if hdr_on then
		eff.icc = nil
		eff.sdrbrightness = base.sdrbrightness or 1.0
		eff.sdrsaturation = base.sdrsaturation or 1.0
	elseif icc then
		eff.icc = icc
	end
	return eff, base, shared, mode, cm, icc
end

local function live_differs(m, mode)
	local w, h = tostring(mode or ""):match("^(%d+)x(%d+)")
	local hz = mode_rate(mode)
	if not (hz and m.refresh_rate and m.refresh_rate > 0 and has_mode(m, mode)) then
		return false
	end
	return math.abs(m.refresh_rate - hz) >= 0.5 or (m.width and tonumber(w) ~= m.width) or (m.height and tonumber(h) ~= m.height) or false
end

local function remember_held(m, r, base, changed)
	local want = not r and changed and mode_rate(base.mode) and (base.mode .. "|" .. (m.description or "")) or nil
	if K.state[held_key(m)] ~= want then
		K.set_state(held_key(m), want)
	end
end

local function apply_screens(preset, settled)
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
		local revert = prev ~= nil and (prev.mode ~= mode or prev.cm ~= cm or prev.icc ~= icc)
		local stale = live_differs(m, mode)
		local same = settled and prev ~= nil and not revert and not stale
		if (changed or revert or stale) and not same then
			if eff.cm == nil and revert and prev.cm ~= nil then
				eff.cm = "srgb"
			end
			local ok, err = pcall(raw_monitor, eff)
			if ok then
				applied_screens[m.name] = changed and { mode = mode, cm = cm, icc = icc } or nil
				remember_held(m, r, base, changed and mode ~= base.mode)
			else
				K.err("display " .. m.name .. ": " .. tostring(err))
			end
		end
	end
end

function D.apply(settled)
	local p = D.current()
	local ok, err = pcall(function()
		apply_screens(p, settled == true)
		if D.creative(p) then
			K.config({ render = { non_shader_cm = 0, direct_scanout = 0, send_content_type = false } })
			hl.exec_cmd(K.night_off)
		end
	end)
	if not ok then
		K.err("display " .. p .. ": " .. tostring(err))
	end
end

local function restore_light()
	if K.night_sync then
		K.night_sync(true)
	elseif K.day_light and K.setting and K.setting("screenDim") == true then
		hl.exec_cmd(K.day_light())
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
	if D.creative(to) and not D.creative(from) then
		hl.exec_cmd(K.night_off)
	elseif D.creative(from) and not D.creative(to) then
		restore_light()
	end
	if D.family(from) == D.family(to) and D.family(to) ~= "gaming" then
		D.apply(true)
	else
		hl.dispatch(hl.dsp.reload_config())
	end
end

_G.kuwai = _G.kuwai or {}

function kuwai.display(name)
	if name == nil then
		return D.current()
	end
	if not valid(name) then
		K.notify("There’s no “" .. tostring(name) .. "” display preset", 2500, "info", "monitor")
		return D.current()
	end
	local from = D.current()
	K.set_state("display", name ~= "everyday" and name or nil)
	K.set_state("display_auto", nil)
	K.set_state("display_why", nil)
	if from == name and D.creative(name) then
		D.apply()
	else
		switch(from, D.current())
	end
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

local function screen_profile(m, mons)
	local r = rule_for(m)
	local k = screen_key(m, r, mons)
	local found = D.icc_for(m)
	local preset = D.current()
	local hdr_on = D.hdr_active(preset) and hdr_capable(m, r)
	local selected = D.icc_wanted(m, k, preset, hdr_on) ~= nil
	local use = D.icc_always(k) and "always" or "creator"
	return {
		path = found or (K.home .. "/.local/share/kuwai-data/icc/" .. icc_id(m) .. ".icc"),
		found = found ~= nil,
		selected = selected,
		use = use,
		hdr = hdr_on == true,
		hdrSupport = hdr_support(m, r),
	}
end

function kuwai.display_icc_targets()
	local rows = {}
	for _, m in ipairs(hl.get_monitors() or {}) do
		rows[#rows + 1] = ("[%s,%s]"):format(K.json_str(m.name), K.json_str(icc_id(m)))
	end
	return "[" .. table.concat(rows, ",") .. "]"
end

function kuwai.display_profiles()
	local out = {}
	local mons = hl.get_monitors() or {}
	for _, m in ipairs(mons) do
		local p = screen_profile(m, mons)
		out[#out + 1] = table.concat({ m.name, m.description or "", p.path, p.found and "yes" or "no", p.selected and "selected" or "idle", p.use }, "\t")
	end
	return table.concat(out, "\n")
end

local function stop_preview()
	preview = nil
	K.set_state("display_hdr_preview", nil)
end

local function preview_target(name)
	for _, m in ipairs(hl.get_monitors() or {}) do
		local support = hdr_support(m, rule_for(m))
		if (not name or m.name == name) and (support == "supported" or support == "configured") then return m end
	end
end

function kuwai.display_hdr(val, arg)
	if val == nil then
		if D.hdr_active() then return preview and "preview " .. preview.id or "on" end
		return D.hdr_choice() and "paused" or "off"
	end
	if val == "keep" then
		if not preview or preview.id ~= tostring(arg) or os.time() >= preview.deadline or D.creative() then return "expired" end
		local m = preview_target(preview.name)
		if not m or hdr_id(m) ~= preview.target then return "expired" end
		K.set_state("display_hdr_target", preview.target)
		K.set_state("display_hdr", "on")
		stop_preview()
		return "on"
	end
	if val == "toggle" then val = D.hdr_choice() and "off" or "on" end
	if val == false or val == "off" then
		local restoring = {}
		for _, m in ipairs(hl.get_monitors() or {}) do
			local r = rule_for(m)
			local base_cm = r and r.orig.cm or ""
			if D.hdr_active() and hdr_capable(m, r) and not tostring(base_cm):find("hdr") then
				restoring[hdr_id(m)] = true
			end
		end
		if preview then stop_preview() end
		K.set_state("display_hdr", nil)
		K.set_state("display_hdr_target", nil)
		D.apply(true)
		if next(restoring) and hl.timer then
			hl.timer(function()
				if D.hdr_choice() or K.shutting_down then return end
				for _, m in ipairs(hl.get_monitors() or {}) do
					if restoring[hdr_id(m)] and (m.cm == "hdredid" or m.cm == "hdr") then
						hl.dispatch(hl.dsp.reload_config())
						return
					end
				end
			end, { timeout = 2000, type = "oneshot" })
		end
	elseif val == true or val == "on" then
		if D.creative() or D.hdr_choice() then return kuwai.display_hdr() end
		local m = preview_target(arg)
		if not m or not hl.timer then return "unavailable" end
		local generation = math.max(os.time(), (tonumber(K.state.hdr_generation) or 0) + 1)
		local snap = { id = tostring(generation), name = m.name, target = hdr_id(m), deadline = os.time() + 16 }
		hl.timer(function()
			if preview == snap and not K.shutting_down then kuwai.display_hdr("off") end
		end, { timeout = 16000, type = "oneshot" })
		preview = snap
		K.set_state("hdr_generation", snap.id)
		K.set_state("display_hdr_preview", snap.id .. "|" .. snap.deadline .. "|" .. snap.name)
		D.apply(true)
	end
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
		if D.creative(from) and not D.creative(D.current()) then
			restore_light()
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

local function screens()
	local out, seen = {}, {}
	for _, m in ipairs(hl.get_monitors() or {}) do
		out[#out + 1], seen[m.name] = m, true
	end
	for _, m in ipairs(hl.get_monitors({ all = true }) or {}) do
		if m.is_mirror and not seen[m.name] then
			out[#out + 1] = m
		end
	end
	return out
end

local function screen_named(name)
	for _, m in ipairs(screens()) do
		if m.name == name then
			return m
		end
	end
end

local function mirror_source(m)
	local first
	for _, x in ipairs(hl.get_monitors() or {}) do
		if x.name ~= m.name and not x.is_mirror and in_use(x) then
			if internal(x) then
				return x.name
			end
			first = first or x.name
		end
	end
	return first
end

local CHOICES = { "scale", "rate", "place" }
local function choices(k)
	local out = {}
	for _, field in ipairs(CHOICES) do
		out[field] = K.state[k .. "." .. field]
	end
	return out
end
local function choose(k, picked)
	for _, field in ipairs(CHOICES) do
		if K.state[k .. "." .. field] ~= picked[field] then
			K.set_state(k .. "." .. field, picked[field])
		end
	end
end

local function apply_override(m, preset_only)
	local mons = hl.get_monitors() or {}
	local r = rule_for(m)
	local eff, base, shared, mode, cm, icc = compose_screen(m, r, mons, D.current())
	if preset_only and mode == base.mode and cm == base.cm and not icc and not live_differs(m, mode) then
		return
	end
	local ok = pcall(raw_monitor, eff)
	local changed = mode ~= base.mode or cm ~= base.cm or icc ~= nil
	if ok and r and not shared then
		r.ref.scale, r.ref.mode, r.ref.cm = eff.scale, mode, cm
	end
	if ok then
		applied_screens[m.name] = changed and { mode = mode, cm = cm, icc = icc } or nil
		remember_held(m, r, base, mode ~= base.mode)
	end
	return ok, eff
end

local pending_snapshots = {}
local pending_gen = tonumber(K.state.display_generation) or 0

local function save_rollback(k, snap)
	if not snap then
		K.set_state(k .. ".rollback", nil)
		return
	end
	K.set_state(k .. ".rollback", (snap.scale or "") .. "|" .. (snap.rate or "") .. "|" .. (snap.place or ""))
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
		local sc, rt, at = sv:match("^([^|]*)|([^|]*)|?(.*)$")
		choose(base, { scale = sc ~= "" and sc or nil, rate = rt ~= "" and rt or nil, place = at ~= "" and at or nil })
		K.set_state(base .. ".rollback", nil)
	end
end

recover_pending_rollbacks()

local function discard_preview(k, snap)
	choose(k, snap)
	pending_snapshots[k] = nil
	save_rollback(k, nil)
end

local function arm_rollback_timer(name, k, gen)
	local snap = pending_snapshots[k]
	snap.gen, snap.name, snap.deadline = gen, name, os.time() + 16
	K.set_state("display_generation", tostring(gen))
	if type(hl.timer) ~= "function" then
		return
	end
	hl.timer(function()
		local cur = pending_snapshots[k]
		if cur and cur.gen == gen then
			if D.pending_snapshot(name) == cur then
				kuwai.screen(name, "revert", tostring(gen))
			else
				discard_preview(k, cur)
				local monitor = screen_named(name)
				if monitor and not D.pending_snapshot(name) then apply_override(monitor) end
			end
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
	local before = choices(k)
	local current = pending_snapshots[k]
	local function preview_mode(wanted)
		if type(hl.timer) ~= "function" then return "preview timer unavailable" end
		pending_gen = pending_gen + 1
		if not current then
			pending_snapshots[k] = { scale = before.scale, rate = before.rate, place = before.place, gen = pending_gen }
			save_rollback(k, pending_snapshots[k])
		end
		choose(k, wanted)
		local ok, applied = apply_override(m)
		if not ok then
			choose(k, before)
			if not current then
				pending_snapshots[k] = nil
				save_rollback(k, nil)
			end
			return "couldn't apply it to " .. name
		end
		arm_rollback_timer(name, k, pending_gen)
		return name .. ": " .. tostring(applied.mode) .. " · scale " .. tostring(applied.scale)
	end
	if field == "confirm" or field == "revert" then
		if not current then return "no pending change on " .. name end
		if value and value ~= "" and tostring(current.gen) ~= value then return "stale display change" end
		if field == "confirm" and os.time() >= current.deadline then
			kuwai.screen(name, "revert", tostring(current.gen))
			return "expired display change"
		end
	end
	if field == "confirm" then
		pending_snapshots[k] = nil
		save_rollback(k, nil)
		return name .. ": confirmed"
	elseif field == "revert" then
		local snap = pending_snapshots[k]
		if not snap then
			return "no pending change on " .. name
		end
		choose(k, snap)
		local ok, applied = apply_override(m)
		if not ok then
			choose(k, before)
			return "couldn't revert " .. name
		end
		pending_snapshots[k] = nil
		save_rollback(k, nil)
		return name .. ": " .. tostring(applied.mode) .. " · scale " .. tostring(applied.scale)
	elseif field == "reset" then
		choose(k, {})
		local ok, applied = apply_override(m)
		if not ok then
			choose(k, before)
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
		return preview_mode({ scale = ("%.12g"):format(n), rate = before.rate, place = before.place })
	elseif field == "preview" then
		return preview_mode({ place = before.place })
	elseif field == "place" then
		local place = placement[value] and value or nil
		if value == "mirror" then
			local source = mirror_source(m)
			if not source then
				return "mirroring needs another screen"
			end
			place = "mirror:" .. source
		elseif not place and value ~= "extend" then
			return "place takes left, right, above, below, mirror or extend"
		elseif not m.is_mirror and not mirror_source(m) then
			return "a side needs another screen"
		end
		return preview_mode({ scale = before.scale, rate = before.rate, place = place })
	elseif field == "met" then
		K.set_state(k .. ".met", "1")
		return name .. ": met"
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
		return preview_mode({ scale = before.scale, rate = rate_str, place = before.place })
	elseif field == "icc" then
		if value ~= "always" and value ~= "creator" then
			return "icc takes always or creator"
		end
		if value == "always" and not D.icc_for(m) then
			return name .. ": no ICC profile yet"
		end
		local want = value == "always" and "always" or nil
		if K.state[k .. ".icc"] ~= want then
			K.set_state(k .. ".icc", want)
			hl.dispatch(hl.dsp.reload_config())
		end
		return name .. ": profile " .. (want and "in SDR presets except Game" or "in Accurate presets only")
	else
		return "usage: scale N | rate HZ | place left|right|above|below|mirror|extend | preview | reset | confirm | revert | icc always|creator"
	end
end

function kuwai.screens_json()
	local out = {}
	local mons = hl.get_monitors() or {}
	for _, m in ipairs(screens()) do
		local ruled = rule_for(m)
		local k = screen_key(m, ruled, mons)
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
		local p = screen_profile(m, mons)
		local snap = pending_snapshots[k]
		out[#out + 1] = ('{"name":%s,"description":%s,"size":"%d × %d","rate":%d,"scale":%.12g,"rates":[%s],"changed":%s,"place":%s,"met":%s,"pending":%s,"changeId":"%d","deadline":%d,"profile":%s,"profileSelected":%s,"profileUse":%s,"hdr":%s,"hdrSupport":%s}'):format(
			K.json_str(m.name), K.json_str(m.description or ""), m.width or 0, m.height or 0, math.floor((m.refresh_rate or 0) + 0.5), m.scale or 1,
			table.concat(rs, ","), tostring(next(choices(k)) ~= nil), K.json_str((K.state[k .. ".place"] or "extend"):match("^%a+")),
			tostring(ruled ~= nil or K.state[k .. ".met"] == "1"), tostring(snap ~= nil), snap and snap.gen or 0, snap and snap.deadline or 0,
			tostring(p.found), tostring(p.selected), K.json_str(p.use), tostring(p.hdr), K.json_str(p.hdrSupport))
	end
	return "[" .. table.concat(out, ",") .. "]"
end

local function has_rate(m, want)
	for _, am in ipairs(m.available_modes or {}) do
		if am.width == m.width and am.height == m.height and math.abs(am.refresh_rate - want) < 0.5 then
			return true
		end
	end
	return false
end

local function adopt_later(m, k)
	local id = "later." .. icc_id(m)
	local scale, rate, place = K.state[id .. ".scale"], K.state[id .. ".rate"], K.state[id .. ".place"]
	if not scale and not rate and not place then
		return
	end
	local n, hz, picked = tonumber(scale), tonumber(rate), choices(k)
	if n and n >= 0.5 and n <= 3 then picked.scale = ("%.12g"):format(n) end
	if hz and has_rate(m, hz) then picked.rate = D.hz_text(hz) end
	if placement[place] then picked.place = place end
	choose(k, picked)
	for _, field in ipairs(CHOICES) do
		if K.state[id .. "." .. field] then K.set_state(id .. "." .. field, nil) end
	end
end

function kuwai.screens_saved()
	local out = {}
	local mons = hl.get_monitors() or {}
	for _, m in ipairs(mons) do
		local k = screen_key(m, rule_for(m), mons)
		out[#out + 1] = ('{"id":%s,"name":%s,"label":%s,"scale":%.12g,"rate":%s,"place":%s}'):format(
			K.json_str(icc_id(m)), K.json_str(m.name), K.json_str((m.description or "") ~= "" and m.description or m.name), m.scale or 1, D.hz_text(m.refresh_rate or 60),
			K.json_str((K.state[k .. ".place"] or "extend"):match("^%a+")))
	end
	return "[" .. table.concat(out, ",") .. "]"
end

local function apply_saved_overrides(target)
	local mons = hl.get_monitors() or {}
	for _, m in ipairs(mons) do
		if not target or m.name == target then
			local k = screen_key(m, rule_for(m), mons)
			adopt_later(m, k)
			if next(choices(k)) then
				apply_override(m)
			elseif target and (D.current() ~= "everyday" or D.hdr_active() or D.icc_always(k)) then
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

local pending_cadence = false
local function refresh_cadence()
	if pending_cadence or K.shutting_down or not D.cadence[D.current()] then
		return
	end
	pending_cadence = true
	hl.timer(function()
		pending_cadence = false
		if not K.shutting_down and D.cadence[D.current()] then
			apply_screens(D.current(), true)
		end
	end, { timeout = 300, type = "oneshot" })
end

hl.on("monitor.removed", function(removed)
	local name = type(removed) == "string" and removed or ((type(removed) == "table" or type(removed) == "userdata") and removed.name)
	if preview and preview.name == name then stop_preview() end
	for k, snap in pairs(pending_snapshots) do
		if snap.name == name or not screen_named(snap.name) then discard_preview(k, snap) end
	end
	refresh_cadence()
end)
hl.on("monitor.added", function(m)
	if K.shutting_down then
		return
	end
	local name = type(m) == "string" and m or ((type(m) == "table" or type(m) == "userdata") and m.name)
	if not name or name == "" then
		return
	end
	if apply_saved_overrides(name) then
		refresh_cadence()
		return
	end
	hl.timer(function()
		if not K.shutting_down then
			apply_saved_overrides(name)
			refresh_cadence()
		end
	end, { timeout = 300, type = "oneshot" })
end)

return D
