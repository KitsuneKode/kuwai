local K = require("kuwai.core")

local VENDORS = { ["0x10de"] = "nvidia", ["0x8086"] = "intel", ["0x1002"] = "amd" }
local cards, indices, connectors, batteries, lids = {}, {}, {}, {}, {}
local on_ac, supply_seen = false, false
for _, path in ipairs(K.hardware_paths()) do
	local n = path:match("^/sys/class/drm/card(%d+)$")
	local owner, name = path:match("^/sys/class/drm/card(%d+)%-([%w%-]+)$")
	if n then
		indices[#indices + 1] = tonumber(n)
	elseif owner then
		owner = tonumber(owner)
		connectors[owner] = connectors[owner] or {}
		table.insert(connectors[owner], name)
	elseif path:match("^/sys/class/power_supply/[^/]+$") and K.read_line(path .. "/scope") ~= "Device" then
		if K.read_line(path .. "/type") == "Battery" then
			if K.read_line(path .. "/present") ~= "0" then
				batteries[#batteries + 1] = path
			end
		else
			local online = K.read_line(path .. "/online")
			supply_seen = supply_seen or online ~= nil
			on_ac = on_ac or online == "1"
		end
	elseif path:match("^/proc/acpi/button/lid/[^/]+$") then
		lids[#lids + 1] = path .. "/state"
	end
end
if #batteries == 0 then
	on_ac = true
elseif not supply_seen then
	on_ac = true
	for _, path in ipairs(batteries) do
		if K.read_line(path .. "/status") == "Discharging" then
			on_ac = false
		end
	end
end
table.sort(indices)
for _, n in ipairs(indices) do
	local vendor = K.read_line("/sys/class/drm/card" .. n .. "/device/vendor")
	if vendor then
		local card = { n = n, dev = "/dev/dri/card" .. n, vendor = VENDORS[vendor] or vendor, outputs = {} }
		card.pci = ((K.read("/sys/class/drm/card" .. n .. "/device/uevent") or ""):match("PCI_SLOT_NAME=([%x:%.]+)")) or ""
		local rt = K.read_line("/sys/class/drm/card" .. n .. "/device/power/runtime_status")
		local ps = K.read_line("/sys/class/drm/card" .. n .. "/device/power_state")
		local asleep = rt == "suspended" or rt == "suspending" or ps == "D3cold" or ps == "D3hot" or ps == "D3"
		card.asleep = asleep
		if not asleep then
			for _, name in ipairs(connectors[n] or {}) do
				if not name:match("^Virtual") and K.read_line("/sys/class/drm/card" .. n .. "-" .. name .. "/status") == "connected" then
					card.outputs[#card.outputs + 1] = name
				end
			end
		end
		cards[#cards + 1] = card
	end
end

local function first(vendor)
	for _, c in ipairs(cards) do
		if c.vendor == vendor then
			return c
		end
	end
end

local nv = first("nvidia")
local igpu = first("intel") or first("amd")

for _, card in ipairs(cards) do
	if card ~= nv and (card.vendor == "amd" or card.vendor == "intel") then
		if #card.outputs > 0 and #igpu.outputs == 0 then
			igpu = card
		end
		for _, output in ipairs(card.outputs) do
			if output:match("^eDP") or output:match("^LVDS") or output:match("^DSI") then
				igpu = card
			end
		end
	end
end
local G = { cards = cards, nvidia = nv, igpu = igpu, batteries = batteries, lids = lids }

local mode = os.getenv("KUWAI_GPU") or K.state["gpu"] or "auto"
local primary = igpu or nv
if nv and igpu then
	if mode == "nvidia" then
		primary = nv
	elseif mode == "intel" or mode == "igpu" then
		primary = igpu
	else
		local uptime = tonumber((K.read_line("/proc/uptime") or ""):match("^[%d.]+")) or 0
		primary = (#nv.outputs > 0 or (on_ac and uptime < 120 and not nv.asleep)) and nv or igpu
	end
end

G.session_file = K.runtime .. "/kuwai-gpu"
local instance = os.getenv("HYPRLAND_INSTANCE_SIGNATURE") or ""
local kept = {}
for line in (K.read(G.session_file) or ""):gmatch("[^\n]+") do
	local k, v = line:match("^([%w_]+)=(.*)$")
	if k then
		kept[k] = v
	end
end
local same_session = instance ~= "" and kept.instance == instance
if same_session then
	for _, c in ipairs(cards) do
		if c.vendor == kept.primary and (not kept.card or kept.card == tostring(c.n)) then
			primary = c
		end
	end
	on_ac = kept.ac == "1"
end

local SYNCS = { stock = true, workaround = true, none = true }
local hybrid = nv ~= nil and primary == nv and igpu ~= nil and #igpu.outputs > 0
local trial = K.state["gpu_sync_next"]
local sync, sync_source = "none", "single-gpu"
if same_session and SYNCS[kept.sync] then
	sync, sync_source = kept.sync, kept.sync_source or "session"
elseif hybrid then
	if not same_session and (trial == "stock" or trial == "workaround") then
		sync, sync_source = trial, "trial"
	elseif K.state["gpu_mgpu_fix"] == "off" then
		sync, sync_source = "stock", "state"
	else
		sync, sync_source = "workaround", "default"
	end
end
if not same_session and instance ~= "" and trial and K.set_state then
	K.set_state("gpu_sync_next", nil)
end

local function profile_of(p)
	if nv and p == nv then
		return "docked"
	end
	return on_ac and "balanced" or "battery"
end
G.mode, G.primary = mode, primary and primary.vendor or "none"
G.profile = profile_of(primary)
G.leakfix = K.state["gpu_leakfix"] ~= "off"
G.sync, G.sync_source = sync, sync_source

if instance ~= "" and kept.instance ~= instance then
	local f = io.open(G.session_file .. ".new", "w")
	if f then
		f:write(
			(
				"instance=%s\nprimary=%s\ncard=%s\nprofile=%s\nmode=%s\nac=%s\nnvidia_outputs=%s\nnvidia_pci=%s\n"
				.. "igpu=%s\nigpu_outputs=%s\nsync=%s\nsync_source=%s\n"
			):format(
				instance,
				G.primary,
				primary and primary.n or "",
				G.profile,
				mode,
				on_ac and "1" or "0",
				nv and table.concat(nv.outputs, ",") or "",
				nv and nv.pci or "",
				igpu and igpu.vendor or "",
				igpu and table.concat(igpu.outputs, ",") or "",
				sync,
				sync_source
			)
		)
		f:close()
		os.rename(G.session_file .. ".new", G.session_file)
	end
end

if primary and #cards > 1 then
	local list = { primary.dev }
	for _, c in ipairs(cards) do
		if c ~= primary then
			list[#list + 1] = c.dev
		end
	end
	hl.env("AQ_DRM_DEVICES", table.concat(list, ":"))
end

if nv then
	hl.env("NVD_BACKEND", "direct")
	hl.env("__GL_SHADER_DISK_CACHE_SIZE", "10737418240")
	hl.env("__GL_SHADER_DISK_CACHE_SKIP_CLEANUP", "1")
	if primary == nv then
		if K.exists("/usr/lib/dri/nvidia_drv_video.so") then
			hl.env("LIBVA_DRIVER_NAME", "nvidia")
			hl.env("MOZ_DISABLE_RDD_SANDBOX", "1")
		end
		hl.env("GBM_BACKEND", "nvidia-drm")
		hl.env("__GLX_VENDOR_LIBRARY_NAME", "nvidia")
		if sync == "workaround" then
			hl.env("AQ_MGPU_NO_EXPLICIT", "1")
			hl.env("AQ_FORCE_LINEAR_BLIT", "0")
		end
	end
	if G.leakfix then
		hl.env("__GL_4718a5", "0")
	end
end

if primary and primary ~= nv then
	if primary.vendor == "intel" then
		if K.exists("/usr/lib/dri/iHD_drv_video.so") then
			hl.env("LIBVA_DRIVER_NAME", "iHD")
		elseif K.exists("/usr/lib/dri/i965_drv_video.so") then
			hl.env("LIBVA_DRIVER_NAME", "i965")
		end
	elseif primary.vendor == "amd" and K.exists("/usr/lib/dri/radeonsi_drv_video.so") then
		hl.env("LIBVA_DRIVER_NAME", "radeonsi")
	end
end

G.video_route = (G.primary == "intel" or G.primary == "amd" or G.primary == "nvidia") and G.primary or "none"
hl.env("KUWAI_GPU_PRIMARY", G.primary)
hl.env("KUWAI_GPU_PROFILE", G.profile)
hl.env("KUWAI_VIDEO_ROUTE", G.video_route)
hl.env("KUWAI_GPU_SYNC", sync)
print(("[kuwai] gpu: mode=%s primary=%s profile=%s nvidia_outputs=%s sync=%s (%s)"):format(
	mode,
	G.primary,
	G.profile,
	nv and table.concat(nv.outputs, ",") or "-",
	sync,
	sync_source
))

K.config({
	cursor = { no_hardware_cursors = 2 },
	opengl = { nvidia_anti_flicker = false },
})

return G
