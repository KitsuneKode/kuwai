local K = require("kuwai.core")

local function unit(name)
	return "systemctl --user start " .. name
end

hl.on("hyprland.shutdown", function()
	if (os.getenv("KUWAI_SANDBOX_SESSION") or "") ~= "" then
		return
	end
	hl.exec_cmd(K.q(K.bin .. "/kuwai-session-env") .. " --stop")
end)

hl.on("hyprland.start", function()
    print("[kuwai-handoff " .. (os.getenv("KUWAI_HANDOFF_ID") or "unknown") .. "] hyprland-start-hook")
	if (os.getenv("KUWAI_SANDBOX_SESSION") or "") ~= "" then
		return
	end
	hl.exec_cmd(K.q(K.bin .. "/kuwai-handoff-log") .. " " .. K.q(os.getenv("KUWAI_HANDOFF_ID") or "unknown") .. " hyprland-start-hook")

	local home = os.getenv("HOME") or ""
	local xdg = os.getenv("XDG_CONFIG_HOME") or (home ~= "" and (home .. "/.config") or "")
	local auth_unit = "plasma-polkit-agent.service"
	if home ~= "" and K.exists(home .. "/.config/systemd/user/kuwai-auth.service") then
		auth_unit = "kuwai-auth.service"
	end
	local units = {
		K.q(K.bin .. "/kuwai-session-env"),
		unit("gcr-ssh-agent.socket"),
		unit(auth_unit),
		unit("kuwai-wallpaper.service"),
	}
	local collect = xdg ~= "" and (K.read(xdg .. "/kuwai/collect.conf") or "") or ""
	if collect:find("clipboard=on", 1, true) then
		units[#units + 1] = unit("kuwai-clipboard.service")
	end
	if os.getenv("KUWAI_FEEDS") == "1" or collect:find("feeds=on", 1, true) then
		units[#units + 1] = unit("kuwai-feeds.service")
	end
	hl.exec_cmd(table.concat(units, "; "))

	hl.exec_cmd(K.bin .. "/kuwai-look init --no-apply")
	hl.exec_cmd(K.bin .. "/kuwai-shell")
	if K.exists(K.bin .. "/kuwai-brightness") then
		hl.exec_cmd(K.bin .. "/kuwai-brightness circadian")
	end
	if not K.hyde or K.saved_walls() then
		hl.exec_cmd(K.bin .. "/kuwai-wall restore")
	end
	if not K.hyde then
		hl.exec_cmd(K.q(K.bin .. "/kuwai-fonts") .. " apply --if-changed")
	end
	if K.platform ~= "omarchy" then
		hl.exec_cmd(KUWAI_ROOT .. "/greeter/sync")
	end

	if K.has("wl-clip-persist") then
		hl.exec_cmd("wl-clip-persist --clipboard regular --all-mime-type-regex " .. K.q("(?i)^(?!.*password-?manager).+"))
	end

	if os.getenv("KUWAI_NM_APPLET") == "1" and K.has("nm-applet") then
		hl.exec_cmd("nm-applet --indicator")
	end
	if os.getenv("KUWAI_UDISKIE") == "1" and K.has("udiskie") then
		hl.exec_cmd("udiskie --no-automount --smart-tray")
	end
end)

hl.exec_cmd("hyprctl setcursor " .. K.cursor.theme .. " " .. K.cursor.size)
