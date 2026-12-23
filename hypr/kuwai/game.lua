local K = require("kuwai.core")
local G = {}
local active, sent

local blocked = {
	"firefox", "librewolf", "floorp", "chrom", "brave", "vivaldi", "msedge", "opera", "browser",
	"zen$", "zen%-", "qutebrowser", "waterfox", "epiphany", "mpv", "vlc", "haruna", "celluloid", "clapper",
}

function G.identify(w)
	if not w or w.hidden or w.mapped == false or not w.monitor then return end
	local id = (w.class or ""):lower()
	local content = (w.content_type or ""):lower()
	if content == "video" or content == "photo" or id == "" or #id > 120 then return end
	for _, pat in ipairs(blocked) do
		if id:find(pat) then return end
	end
	local full = (w.fullscreen or 0) >= 2
	local steam = id == "steam" or id == "com.valvesoftware.steam"
	local big = steam and full and (w.title or ""):lower():match("^steam big picture")
	if steam and not big then return end
	if id == "lutris" or id == "net.lutris.lutris" or id == "heroic" or id == "com.heroicgameslauncher.hgl" then return end
	local known = big or content == "game" or id:match("^steam_app_%d+$") or id == "gamescope"
		or id == "cs2" or id == "dota2" or id:match("^minecraft") or id:match("^gamescope%-")
		or id:match("^lutris[_%-].+") or id:match("^heroic[_%-].+") or id:match("^proton[_%-].+")
		or id:match("^net%.lutris%.lutris%.") or id:match("^com%.heroicgameslauncher%.hgl%.")
	if not known and not full then return end
	local key = "game." .. id:gsub(".", function(c) return ("%02x"):format(c:byte()) end)
	local choice = K.state[key] or "auto"
	local on = choice == "on" or (choice == "auto" and known and K.feature("auto_game"))
	local name = w.title or ""
	return { key = key, id = id, name = #name <= 200 and name or "", addr = w.address, token = w.stable_id, output = w.monitor.name, full = full,
		choice = choice, on = not not on, big = not not big }
end

local function tag(g, op)
	local sel = "address:" .. g.addr
	local w = hl.get_window(sel)
	if w and w.stable_id == g.token then
		hl.dispatch(hl.dsp.window.tag({ window = sel, tag = op .. "kuwai-playing" }))
	end
end

local function encode(g)
	if not g then return "{}" end
	local j = K.json_str
	return ('{"app":%s,"name":%s,"token":%s,"screen":%s,"choice":%s,"on":%s,"big":%s}'):format(
		j(g.id), j(g.name), j(g.token), j(g.output), j(g.choice), tostring(g.on), tostring(g.big))
end

function G.refresh(force)
	local g = G.identify(hl.get_active_window())
	local next_game = g and g.on and g or nil
	if active and (not next_game or active.token ~= next_game.token) then tag(active, "-") end
	if next_game and (not active or active.token ~= next_game.token) then tag(next_game, "+") end
	active = next_game
	local message = encode(g)
	if force or sent ~= message then
		sent = message
		hl.dispatch(hl.dsp.event("kuwai-game:" .. message))
	end
end

function kuwai.game(action, token)
	if not action then return G.refresh(true) end
	local g = G.identify(hl.get_active_window())
	if not g or (token and token ~= g.token) then return false end
	if action == "quit" then
		if not token or not g.on or g.big then return false end
		hl.dispatch(hl.dsp.window.close({ window = "address:" .. g.addr }))
		return true
	end
	if action == "toggle" then action = g.on and "off" or "on" end
	if action ~= "on" and action ~= "off" and action ~= "auto" then return false end
	K.set_state(g.key, action ~= "auto" and action or nil)
	G.refresh(true)
	return true
end

local pending = false
local function schedule()
	if K.shutting_down or pending then return end
	pending = true
	hl.timer(function()
		pending = false
		if not K.shutting_down then G.refresh() end
	end, { timeout = 35, type = "oneshot" })
end

for _, event in ipairs({ "window.active", "window.close", "window.class", "window.fullscreen",
	"window.move_to_workspace", "window.update_rules", "monitor.removed", "workspace.active" }) do
	hl.on(event, schedule)
end
hl.on("window.title", function(w)
	if w and (w.class or ""):lower():find("steam", 1, true) then schedule() end
end)
K.defer(function()
	for _, w in ipairs(hl.get_windows() or {}) do
		for _, t in ipairs(w.tags or {}) do
			if t == "kuwai-playing" then tag({ addr = w.address, token = w.stable_id }, "-") end
		end
	end
	G.refresh(true)
end)

return G
