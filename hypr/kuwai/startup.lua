local K = require("kuwai.core")

local function unit(name)
	return "systemctl --user start " .. name
end

local function first_lock()
	local rt, sig = os.getenv("XDG_RUNTIME_DIR") or "", os.getenv("HYPRLAND_INSTANCE_SIGNATURE") or ""
	if (os.getenv("KUWAI_LOCKED_START") or "") == "" or rt == "" or sig == "" then
		return false
	end
	local f = io.open(rt .. "/kuwai/first-lock-" .. sig, "w")
	if f then
		f:close()
	end
	hl.env("KUWAI_LOCKED_START", "")
	return true
end

local locked_start = false

function K.after_unlock(cmd)
	if locked_start then
		cmd = K.q(K.bin .. "/kuwai-locked-start") .. " --after " .. K.q(cmd)
	end
	hl.exec_cmd(cmd)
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

	locked_start = first_lock()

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
	local after = {}
	local function late(cmd)
		if locked_start then
			after[#after + 1] = cmd
		else
			hl.exec_cmd(cmd)
		end
	end
	local behind = {}
	local function soon(cmd)
		if locked_start then
			behind[#behind + 1] = cmd
		else
			hl.exec_cmd(cmd)
		end
	end
	local collect = xdg ~= "" and (K.read(xdg .. "/kuwai/collect.conf") or "") or ""
	local collectors = locked_start and after or units
	if collect:find("clipboard=on", 1, true) then
		collectors[#collectors + 1] = unit("kuwai-clipboard.service")
	end
	if os.getenv("KUWAI_FEEDS") == "1" or collect:find("feeds=on", 1, true) then
		collectors[#collectors + 1] = unit("kuwai-feeds.service")
	end
	hl.exec_cmd(table.concat(units, "; "))

	hl.exec_cmd(K.bin .. "/kuwai-look init --no-apply")
	if not locked_start then
		hl.exec_cmd(K.bin .. "/kuwai-shell")
	end
	if K.exists(K.bin .. "/kuwai-brightness") then
		hl.exec_cmd(K.bin .. "/kuwai-brightness circadian")
	end
	if not K.hyde or K.saved_walls() then
		soon(K.bin .. "/kuwai-wall restore")
	end
	if not K.hyde then
		soon(K.q(K.bin .. "/kuwai-fonts") .. " apply --if-changed")
	end
	if K.platform ~= "omarchy" then
		soon(KUWAI_ROOT .. "/greeter/sync")
	end

	if K.has("wl-clip-persist") then
		late("wl-clip-persist --clipboard regular --all-mime-type-regex " .. K.q("(?i)^(?!.*password-?manager).+"))
	end

	if os.getenv("KUWAI_NM_APPLET") == "1" and K.has("nm-applet") then
		late("nm-applet --indicator")
	end
	if os.getenv("KUWAI_UDISKIE") == "1" and K.has("udiskie") then
		late("udiskie --no-automount --smart-tray")
	end
	if K.exists(K.bin .. "/kuwai-hook") then
		late(K.q(K.bin .. "/kuwai-hook") .. " run post-login")
	end

	if locked_start then
		local cmd = K.q(K.bin .. "/kuwai-locked-start")
		for _, c in ipairs(behind) do
			cmd = cmd .. " --behind " .. K.q(c)
		end
		for _, c in ipairs(after) do
			cmd = cmd .. " --then " .. K.q(c)
		end
		hl.exec_cmd(cmd)
	end
end)

hl.exec_cmd("hyprctl setcursor " .. K.cursor.theme .. " " .. K.cursor.size)
