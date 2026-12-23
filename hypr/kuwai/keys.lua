local K = require("kuwai.core")

local M = { changed = {}, hidden = {}, overrides = {}, own = {}, mac_handles = {}, fkeys = { "F7", "F8", "F9", "F10" } }

function M.path()
	return K.config_home .. "/kuwai/keys.tsv"
end

local mods = { SUPER = true, CTRL = true, ALT = true, SHIFT = true }

local TERMINALS = {
	kitty = true,
	["com.mitchellh.ghostty"] = true,
	ghostty = true,
	foot = true,
	footclient = true,
	alacritty = true,
	["org.wezfurlong.wezterm"] = true,
	wezterm = true,
	["org.kde.konsole"] = true,
	konsole = true,
	["org.gnome.console"] = true,
	["org.gnome.terminal"] = true,
	rio = true,
	["dev.warp.warp"] = true,
	["drop-term"] = true,
	["float-term"] = true,
	["kuwai-monitor"] = true,
}

function M.is_terminal(cls)
	return TERMINALS[tostring(cls or ""):lower()] == true
end

function M.valid(keys)
	if keys == "" then
		return true
	end
	local n, key = 0, nil
	for part in keys:gmatch("[^+]+") do
		local p = part:gsub("^%s+", ""):gsub("%s+$", "")
		if key then
			return false
		end
		if mods[p:upper()] then
			n = n + 1
		elseif p:match("^[%w_]+$") or p:match("^code:%d+$") then
			key = p
		else
			return false
		end
	end
	if key == nil or n > 4 then
		return false
	end
	local plain = n == 0 or (n == 1 and keys:upper():find("SHIFT", 1, true))
	return not plain or key:match("^F%d%d?$") ~= nil or key == "Print" or key == "Pause"
end

function M.read()
	local out = {}
	local s = K.read(M.path())
	if not s then
		return out
	end
	for line in s:gmatch("[^\n]+") do
		local aid, keys, text = line:match("^([^\t]+)\t([^\t]*)\t([^\t]*)$")
		if aid and M.valid(keys) then
			out[#out + 1] = { aid = aid, keys = keys, text = text }
		end
	end
	return out
end

function M.fixed(e)
	return K.bind_spec[e.id .. "#release"] ~= nil
end

function M.plain()
	if M.plain_fkeys == nil then
		M.plain_fkeys = K.setting("fKeys") == "plain"
	end
	return M.plain_fkeys
end

function M.mac_enabled()
	if M.mac_mode == nil then
		M.mac_mode = K.setting("macKeys") == true
	end
	return M.mac_mode
end

local function copy(t)
	local o = {}
	for k, v in pairs(t or {}) do
		o[k] = v
	end
	return o
end

local function lock(e)
	return e.text == "Lock" or e.aid == "SUPER+L"
end

local function allowed(e, dest)
	if M.fixed(e) or dest == e.id then
		return false
	end
	if not dest then
		return not lock(e)
	end
	local target = K.palette_index[dest]
	return dest ~= "|SUPER+L" and not K.bind_spec[dest .. "#release"] and not (target and lock(target))
end

local function mac_send(normal_mods, normal_key, term_mods, term_key)
	return function()
		local w = hl.get_active_window and hl.get_active_window() or nil
		if not w or not w.address then
			return
		end
		local addr = "address:" .. w.address
		if M.is_terminal(w.class) then
			if term_key then
				hl.dispatch(hl.dsp.send_shortcut({ window = addr, mods = term_mods, key = term_key }))
			end
			return
		end
		hl.dispatch(hl.dsp.send_shortcut({ window = addr, mods = normal_mods, key = normal_key }))
	end
end

local function mac_switch(which)
	return function()
		K.alt_switch = "super"
		hl.dispatch(hl.dsp.global("kuwai:switch-" .. which))
	end
end

M.MAC_RELOCATE = {
	{ aid = "SUPER+A", keys = "SUPER + space" },
	{ aid = "SUPER+V", keys = "SUPER + ALT + V" },
	{ aid = "SUPER+W", keys = "SUPER + ALT + X" },
	{ aid = "SUPER+S", keys = "SUPER + ALT + Z" },
	{ aid = "SUPER+C", keys = "SUPER + CTRL + ALT + C" },
	{ aid = "SUPER+F", keys = "SUPER + CTRL + ALT + F" },
	{ aid = "SUPER+T", keys = "" },
	{ aid = "SUPER+TAB", keys = "" },
	{ aid = "SUPER+SHIFT+TAB", keys = "" },
	{ aid = "SUPER+Z", keys = "" },
	{ aid = "SUPER+X", keys = "" },
}

M.MAC_EXTRA = {
	{ keys = "SUPER + C", desc = "Copy (Mac key set)", action = mac_send("CTRL", "c", "CTRL SHIFT", "c") },
	{ keys = "SUPER + V", desc = "Paste (Mac key set)", action = mac_send("CTRL", "v", "CTRL SHIFT", "v") },
	{ keys = "SUPER + X", desc = "Cut (Mac key set)", action = mac_send("CTRL", "x", nil, nil) },
	{ keys = "SUPER + Z", desc = "Undo (Mac key set)", action = mac_send("CTRL", "z", nil, nil) },
	{ keys = "SUPER + SHIFT + Z", desc = "Redo (Mac key set)", action = mac_send("CTRL SHIFT", "z", nil, nil) },
	{ keys = "SUPER + A", desc = "Select all (Mac key set)", action = mac_send("CTRL", "a", nil, nil) },
	{ keys = "SUPER + S", desc = "Save (Mac key set)", action = mac_send("CTRL", "s", nil, nil) },
	{ keys = "SUPER + F", desc = "Find (Mac key set)", action = mac_send("CTRL", "f", "CTRL SHIFT", "f") },
	{ keys = "SUPER + T", desc = "New tab (Mac key set)", action = mac_send("CTRL", "t", "CTRL SHIFT", "t") },
	{ keys = "SUPER + W", desc = "Close tab (Mac key set)", action = mac_send("CTRL", "w", "CTRL SHIFT", "w") },
	{ keys = "SUPER + R", desc = "Reload (Mac key set)", action = mac_send("CTRL", "r", nil, nil) },
	{ keys = "SUPER + Tab", desc = "Switch apps (Mac key set)", action = mac_switch("next") },
	{ keys = "SUPER + SHIFT + Tab", desc = "Switch apps back (Mac key set)", action = mac_switch("prev") },
	{ keys = "SUPER + CTRL + Q", desc = "Lock screen (Mac key set)", action = function() hl.exec_cmd(K.q(K.bin .. "/kuwai") .. " lock") end },
}

local function clear_mac_handles()
	for i = #M.mac_handles, 1, -1 do
		pcall(function() M.mac_handles[i]:remove() end)
		M.mac_handles[i] = nil
	end
end

function M.apply()
	local changes, overrides, hidden = {}, {}, {}
	local user_taken = {}
	for _, o in ipairs(M.read()) do
		local e = K.palette_index["|" .. K.chord(o.aid)]
		local dest = o.keys ~= "" and K.bind_id(o.keys) or nil
		if e and e.text == o.text and not overrides[e.id] and allowed(e, dest) then
			if dest and changes[dest] then
				K.err("duplicate override: " .. o.keys)
				return
			end
			overrides[e.id] = o.keys
			changes[e.id] = changes[e.id] or false
			if dest then
				local spec = K.bind_spec[e.id]
				changes[dest] = { keys = o.keys, d = spec.d, opts = spec.opts }
				user_taken[dest] = true
			end
		end
	end
	if M.mac_enabled() then
		for _, r in ipairs(M.MAC_RELOCATE) do
			local id = "|" .. K.chord(r.aid)
			local e = K.palette_index[id]
			if e and not overrides[id] then
				local dest = r.keys ~= "" and K.bind_id(r.keys) or nil
				if dest and (changes[dest] or user_taken[dest]) then
					dest = nil
				end
				overrides[id] = dest and r.keys or ""
				changes[id] = changes[id] or false
				if dest then
					local spec = K.bind_spec[id]
					if spec then
						changes[dest] = { keys = r.keys, d = spec.d, opts = spec.opts }
					end
				end
			elseif not e and K.bind_spec[id] and not overrides[id] then
				changes[id] = changes[id] or false
			end
		end
	end
	for id, spec in pairs(changes) do
		if spec and K.palette_index[id] and not overrides[id] then
			overrides[id] = ""
		end
	end
	if M.plain() then
		for _, k in ipairs(M.fkeys) do
			local id = K.bind_id(k)
			if K.palette_index[id] and not overrides[id] then
				hidden[id] = true
				changes[id] = false
				if M.fixed(K.palette_index[id]) then
					changes[id .. "#release"] = false
				end
			end
		end
	end
	local pending, staged = copy(changes), {}
	for id in pairs(M.changed) do
		if pending[id] == nil then
			pending[id] = K.bind_spec[id] or false
		end
	end
	for id, spec in pairs(pending) do
		if spec then
			local ok, b = pcall(hl.bind, spec.keys, spec.d, copy(spec.opts))
			if not ok or not b then
				for _, handle in pairs(staged) do
					handle:remove()
				end
				K.err("bind '" .. spec.keys .. "': " .. tostring(b))
				return
			end
			staged[id] = b
		end
	end
	clear_mac_handles()
	for id in pairs(pending) do
		if K.binds[id] then
			K.binds[id]:remove()
		end
		K.binds[id] = staged[id]
	end
	if M.mac_enabled() then
		for _, m in ipairs(M.MAC_EXTRA) do
			local dest = K.bind_id(m.keys)
			if not user_taken[dest] then
				local ok, b = pcall(hl.bind, m.keys, m.action, { description = "[Mac] " .. m.desc })
				if ok and b then
					M.mac_handles[#M.mac_handles + 1] = b
				end
			end
		end
	end
	M.changed, M.overrides, M.hidden = changes, overrides, hidden
end

function M.own_path()
	return K.config_home .. "/kuwai/launch-keys.tsv"
end

function M.launch(target)
	return hl.dsp.event("kuwai-launch:" .. target)
end

function M.apply_own()
	for _, o in ipairs(M.own) do
		o.bind:remove()
	end
	M.own = {}
	local taken = {}
	for line in (K.read(M.own_path()) or ""):gmatch("[^\n]+") do
		local keys, target, text = line:match("^([^\t]+)\t(%l+:[^\t]+)\t([^\t]+)$")
		local id = keys and M.valid(keys) and K.bind_id(keys)
		if id and not taken[id] and not K.binds[id] and not K.binds[id .. "#release"] then
			local ok, b = pcall(hl.bind, keys, M.launch(target), { description = "[Launch|Yours] " .. text })
			if ok and b then
				taken[id] = true
				M.own[#M.own + 1] = { bind = b, keys = keys, target = target, text = text }
			end
		end
	end
end

function M.export()
	local runtime = os.getenv("XDG_RUNTIME_DIR")
	if not runtime or runtime == "" then
		return
	end
	local dir = runtime .. "/kuwai"
	local path = dir .. "/palette.json"
	local tmp = path .. ".tmp"
	local data = kuwai.palette(true)
	local f = io.open(tmp, "w")
	if not f then
		os.execute("mkdir -p -m 700 " .. K.q(dir))
		f = io.open(tmp, "w")
	end
	if not f then
		K.err("cannot open " .. tmp)
		return
	end
	local wrote = f:write(data)
	if not f:close() or not wrote or not os.rename(tmp, path) then
		os.remove(tmp)
		K.err("cannot write " .. path)
	end
end

function M.current(e)
	local o = M.overrides[e.id]
	if o == nil then
		return e.keys, false
	end
	return K.show(o), true
end

M.capture = "kuwai_capture"
K.submap(M.capture, function()
	K.bind("SUPER + CTRL + ALT + SHIFT + Escape", "", hl.dsp.submap("reset"))
end)
local turn = 0
pcall(hl.on, "keybinds.submap", function(name)
	turn = turn + 1
	if name ~= M.capture then
		return
	end
	local mine = turn
	pcall(hl.timer, function()
		if turn == mine then
			hl.dispatch(hl.dsp.submap("reset"))
		end
	end, { timeout = 30000, type = "oneshot" })
end)

_G.kuwai = _G.kuwai or {}

function kuwai.keys_apply()
	local ok, err = pcall(function()
		M.apply()
		M.apply_own()
		M.export()
	end)
	if not ok then
		K.notify("kuwai: " .. tostring(err), 4000, "error")
	end
	return hl.dsp.no_op()
end

function kuwai.fkeys(plain)
	M.plain_fkeys = plain and true or false
	return kuwai.keys_apply()
end

function kuwai.mac_keys(on)
	M.mac_mode = on and true or false
	return kuwai.keys_apply()
end

return M
