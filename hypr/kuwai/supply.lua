return function(read_line, supplies, batteries)
	local connected
	for _, path in ipairs(supplies) do
		local online = read_line(path .. "/online")
		if online == "1" or online == "2" then
			return true
		elseif online == "0" then
			connected = false
		end
	end
	for _, path in ipairs(batteries) do
		local status = read_line(path .. "/status")
		if status == "Charging" then
			return true
		elseif status == "Discharging" then
			connected = false
		elseif status == "Full" and connected == nil then
			connected = true
		end
	end
	return connected
end
