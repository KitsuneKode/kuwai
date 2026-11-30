local K = require("kuwai.core")

local M = { active = K.platform == "omarchy" }
if not M.active then
	return M
end

_G.omarchy_default_bindings = false
_G.omarchy_default_gestures = false
M.defaults_off = { "omarchy_default_bindings", "omarchy_default_gestures" }

if K.gpu and K.gpu.nvidia and (os.getenv("GSK_RENDERER") or "") == "" then
	hl.env("GSK_RENDERER", "gl")
	M.gsk = "gl"
end

return M
