package.path = "hypr/?.lua;hypr/?/init.lua;" .. package.path

local specs, cfg = {}, {}
_G.hl = {
	window_rule = function(spec) specs[#specs + 1] = spec; return {} end,
	layer_rule = function() end,
	workspace_rule = function() end,
}
package.loaded["kuwai.core"] = { err = function(m) error(m) end, config = function(c) cfg[#cfg + 1] = c end }
dofile("hypr/kuwai/rules.lua")

local function class_matches(re, class)
	if re == ".*" then return true end
	local body = re:match("^%^%((.*)%)%$$") or re:match("^%^(.*)%$$")
	if not body then return false end
	for alt in (body .. "|"):gmatch("([^|]*)|") do
		local pat = "^" .. alt:gsub("\\%.", "\1"):gsub("%.", "\2"):gsub("\1", "%%."):gsub("\2", ".") .. "$"
		if class:match(pat) then return true end
	end
	return false
end

local function resolve(w)
	local props = { content = w.content }
	for _, s in ipairs(specs) do
		local m, ok = s.match or {}, true
		if m.class and not class_matches(m.class, w.class) then ok = false end
		if m.title and not class_matches(m.title, w.title or "") then ok = false end
		if m.tag and m.tag ~= w.tag then ok = false end
		if m.content and m.content ~= props.content then ok = false end
		if m.fullscreen ~= nil and m.fullscreen ~= true then ok = false end
		for k in pairs(m) do
			if k ~= "tag" and k ~= "class" and k ~= "title" and k ~= "content" and k ~= "fullscreen" then ok = false end
		end
		if ok then
			for k, v in pairs(s) do
				if k ~= "name" and k ~= "match" then props[k] = v end
			end
		end
	end
	return props
end

local fails = 0
local function check(cond, what)
	if not cond then fails = fails + 1; print("FAIL " .. what) end
end

for _, w in ipairs({
	{ class = "mpv" }, { class = "vlc" }, { class = "haruna" },
	{ class = "firefox", content = "video" }, { class = "chromium" }, { class = "kitty" },
}) do
	local p = resolve(w)
	check(p.no_vrr == true, w.class .. (w.content and (" (" .. w.content .. ")") or "") .. " turns VRR on in fullscreen")
end
check(resolve({ class = "mpv" }).content == "video", "mpv isn't marked as video")

for _, w in ipairs({ { class = "cs2" }, { class = "steam_app_570" }, { class = "gamescope" }, { class = "x", content = "game" } }) do
	check(resolve(w).no_vrr == true, "inactive game requests VRR")
	w.tag = "kuwai-playing"
	check(resolve(w).no_vrr == false, w.class .. " lost VRR in fullscreen")
end

for _, s in ipairs(specs) do
	check(not (s.match and s.match.content == "video" and s.no_vrr == false), "rule " .. tostring(s.name) .. " gives video VRR")
end

if fails > 0 then
	os.exit(1)
end
print("ok test_fullscreen_vrr")
