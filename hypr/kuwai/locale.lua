local M = {}

function M.vars(text)
	local out = {}
	for line in ((text or "") .. "\n"):gmatch("([^\n]*)\n") do
		local key, val = line:match("^%s*export%s+([%u_]+)=(.-)%s*$")
		if not key then
			key, val = line:match("^%s*([%u_]+)=(.-)%s*$")
		end
		if key and (key == "LANG" or key == "LANGUAGE" or key:match("^LC_")) then
			val = val:match('^"(.*)"$') or val:match("^'(.*)'$") or val
			if val ~= "" then
				out[#out + 1] = { key, val }
			end
		end
	end
	return out
end

function M.apply(set, getenv, read, config_home)
	if (getenv("LANG") or "") ~= "" then
		return 0
	end
	local text = read(config_home .. "/locale.conf") or read("/etc/locale.conf")
	local n = 0
	for _, kv in ipairs(M.vars(text)) do
		if (getenv(kv[1]) or "") == "" then
			set(kv[1], kv[2])
			n = n + 1
		end
	end
	return n
end

return M
