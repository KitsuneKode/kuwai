local M = {}

M.sockets = {
	gcr = function(_, runtime)
		return { runtime .. "/gcr/ssh" }
	end,
	bitwarden = function(home)
		return {
			home .. "/.bitwarden-ssh-agent.sock",
			home .. "/.var/app/com.bitwarden.desktop/data/.bitwarden-ssh-agent.sock",
			home .. "/snap/bitwarden/current/.bitwarden-ssh-agent.sock",
		}
	end,
	["1password"] = function(home)
		return { home .. "/.1password/agent.sock" }
	end,
}

function M.socket(choice, home, runtime, exists, gcr_installed)
	if choice == "none" then
		return nil
	end
	local list = M.sockets[choice]
	if not list or choice == "gcr" then
		if not gcr_installed then
			return nil
		end
		list = M.sockets.gcr
	end
	local paths = list(home, runtime)
	if #paths == 1 then
		return paths[1]
	end
	for _, p in ipairs(paths) do
		if exists(p) then
			return p
		end
	end
	return paths[1]
end

return M
