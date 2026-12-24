local K = require("kuwai.core")

local ok, err = pcall(require, "kuwai.boot")
if not ok then
	if K.reload_again(err) then
		err = "the computer is very busy. Your shortcuts come back in a few seconds"
	end
	error(err, 0)
end
