local K = require("kuwai.core")

_G.kuwai = _G.kuwai or {}

local TAKEN = {
	"^feature%.[a-z_]+$", "^ptr%.[a-z%-]+$", "^kb_layout$", "^kb_variant$", "^kb_switch$", "^motion$",
	"^later%.[a-z0-9%-]+%.scale$", "^later%.[a-z0-9%-]+%.rate$", "^later%.[a-z0-9%-]+%.place$",
}

local function taken(key)
	for _, shape in ipairs(TAKEN) do
		if key:match(shape) then
			return true
		end
	end
	return false
end

function kuwai.take_state()
	local path = K.state_dir .. "/state.incoming"
	local text = K.read(path)
	if not text then
		return "nothing"
	end
	os.remove(path)
	local n = 0
	for line in text:gmatch("[^\n]+") do
		local key, value = line:match("^([%w_%.%-]+)=(.*)$")
		if key and #key <= 200 and #value <= 120 and taken(key) and not value:find("[^%w_%.,:%+%(%) %-]") then
			local want = value ~= "" and value or nil
			if K.state[key] ~= want then
				K.set_state(key, want)
			end
			n = n + 1
		end
	end
	return "taken " .. n
end

return true
