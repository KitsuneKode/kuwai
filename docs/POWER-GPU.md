# Power, GPUs and memory on the Lenovo 83DV

What kuwai does with the CPU, the two GPUs and memory in each situation, why,
and what the owner applies. Builds on `docs/OMARCHY-PORT.md` (the port already
applied on 2026-11-30) and the research note `~/.cache/kw/research/power-gpu-omarchy.md`.
Probes for this note were read-only, on 2026-11-30, docked to DP-3 on AC.

## The three situations

| Situation | When | CPU mode (default) | Who draws the screens | NVIDIA |
| --- | --- | --- | --- | --- |
| **Docked** | an external screen at login (or NVIDIA forced) | Performance | NVIDIA; the laptop panel gets a copy | on (DP-3 is wired to it) |
| **Balanced** | on power, laptop screen only | Balanced | Intel | sleeps (D3cold) until an app asks for it |
| **Battery** | unplugged | Power Saver; panel at 60 Hz | Intel | sleeps |

- The **CPU mode** follows the situation live. `shell/services/PowerMode.qml` and
  `power.mjs` handle it, and power-profiles-daemon drives `platform_profile` and EPP.
  Each situation remembers the mode it last had there: Fn+Q, Settings and
  `powerprofilesctl` all count.
- The **GPU** is chosen once, when Hyprland starts. Aquamarine picks one render
  GPU per session (`AQ_DRM_DEVICES`), and a running compositor can't move. A change
  waits for the next login and never ends the session. Settings → Power & Idle shows
  "This session" and, when it differs, "Next login".
- `hypr/kuwai/gpu.lua` pins its decision to the Hyprland instance, in
  `$XDG_RUNTIME_DIR/kuwai-gpu`, so a config reload can't misreport which GPU draws.

## 1. Can DP-3 run from the Intel GPU? No, in any firmware mode

**Evidence on this machine:**

- **Where the screens are wired.** `/sys/class/drm` with the monitor plugged into USB-C:
  - `card0-DP-3 connected` on card0, which is 01:00.0, the RTX 4050.
  - Every Intel connector (`card1-DP-1`, `DP-2`, `HDMI-A-1…4`) reads `disconnected`.
  - card0 also owns `eDP-2` and `HDMI-A-5`. `eDP-2` is the panel's second path:
    the MUX can hand the *panel* to NVIDIA.
- **The Type-C port.** It is managed by the firmware's UCSI controller
  (`/sys/class/typec/port0` → `USBC000:00`). The partner (the monitor) exposes no
  alternate modes to Linux, so the DP lanes are routed in hardware, and they go to
  NVIDIA.
- **supergfxd.** `supergfxctl -s` offers only `[Integrated, Hybrid]`. The MUX mode
  supergfxd knows is ASUS-only. "Integrated" powers NVIDIA off, which turns DP-3 off.
- **Lenovo's firmware switches.** They are exposed by the installed `legion_laptop`
  module (LenovoLegionLinux 0.1.9 DKMS, `/sys/bus/platform/devices/legion/`):
  - `gsync=1`, `issupportgsync=2`: the "Hybrid mode" switch, so a MUX exists.
    The module's source calls it "a Hybrid Mode boolean" and, after a change,
    says "verify PCI and **eDP** routing after reboot". It moves the panel only.
  - `igpumode=0`, `issupportigpumode=3`: Vantage's "GPU working mode". The modes are
    default, iGPU-only and auto (`IGPUState_*` in the source). The last two cut the
    dGPU off, always or on battery, and DP-3 goes dark with it.
- **Lenovo PSREF, LOQ 15IRX9.** It lists "Advanced Optimus" against the panel (the
  MUX), "USB-C … DisplayPort 1.4" and "up to 3 independent displays (native display
  and 2 external monitors via HDMI, USB-C)". It doesn't say which GPU drives the
  ports; the sysfs reading above does.

**What the Intel UHD can carry.**
- Measured: the GT's top clock is 1450 MHz (`gt_RP0_freq_mhz`). Today it idles at
  0 MHz actual: it scans out eDP-1 but composites nothing, because NVIDIA draws.
- Docked, Intel would composite 2560×1440 at 200 Hz plus 2560×1440 at 165 Hz,
  about 1.3 Gpx/s before blur passes.
- The closest public report is Hyprland discussion
  [#12421](https://github.com/hyprwm/Hyprland/discussions/12421): an i915 iGPU
  rendering with a 4K monitor on NVIDIA. There, "hyprland is usually able to take up
  60%-70% of the GPU, and even 90%+ when dragging windows quickly", and the external
  screen "becomes quite laggy".
- [aquamarine#318](https://github.com/hyprwm/aquamarine/issues/318) reports "~20–40fps
  … instead of the full 120fps" on 4K@120. That is a user report, AI-assisted, which
  the author says may be wrong.
- No measurement exists for this GPU at these rates. The A/B below gives one.

**What the cross-GPU copy costs.** From aquamarine 0.16.0's source (the installed
version):
- For a screen on the non-render GPU, every frame is a full copy:
  - The render GPU draws into a buffer the other GPU can import, a linear (untiled)
    one (`src/allocator/GBM.cpp`, "multigpu, forcing linear").
  - The scan-out GPU imports it, waits on its fence and draws it into its own
    scan-out buffer (`CDRMRenderer::blit`, `src/backend/drm/Renderer.cpp`;
    `CDRMOutput::commitState`, `src/backend/drm/DRM.cpp`).
  - If the import fails, it falls back to a CPU read-back and `memcpy` per frame.
  - **On this machine the import always fails** (measured 2026-12-23): NVIDIA can't
    draw into a linear buffer and Intel can't import NVIDIA's own layout, so every
    panel frame takes the CPU path on the compositor's main thread: about 2.7 ms at
    2560×1440 (read 1.6, upload 1.1), of the 6.1 ms a 165 Hz frame has. No setting
    changes that, the "stock" sync trial included. Fewer panel frames (60 Hz) or the
    panel off do. Upstream: [aquamarine#408](https://github.com/hyprwm/aquamarine/issues/408).
- At 2560×1440, 4 bytes a pixel, that is 14.7 MB a frame: 2.9 GB/s over PCIe at
  200 Hz, and a GPU wait in every commit.

**Verdict:**
- Docked stays on NVIDIA. That is what `auto` did, and it is now named.
  - NVIDIA must stay awake for DP-3 anyway, so drawing on Intel docked saves no
    battery.
  - It would put all composition on the weakest GPU and the copy on the fastest,
    largest screen.
  - On NVIDIA, the copy lands on the 165 Hz panel instead, with the RTX 4050 drawing.
- The A/B below measures the difference; `kuwai gpu intel` stays one command away
  if it surprises.
- **Zero copies** need Lenovo's dGPU mode (Hybrid off: BIOS, Vantage or `gsync=0`,
  then a reboot). The panel then also runs on NVIDIA via `eDP-2`, with G-SYNC.
  - The cost: NVIDIA is never off, including on battery. kuwai doesn't flip it,
    because it is a firmware write plus a reboot.
  - It is an owner choice for long docked stretches only.

**The leak.** When NVIDIA draws, `gpu.lua` sets `__GL_4718a5=0`. Per the NVIDIA
forum threads in the research note, it stops the explicit-sync profiler leak while
keeping explicit sync. `kuwai gpu leakfix off` reverts it. The A/B below checks it
(Hyprland's resident and swapped memory per hour).

## 2. NVIDIA power-down (part `nvidia-rtd3`)

On Linux 7.3 the driver's probe kthread can't open the PCI `config` file, so
runtime D3 is "Disabled by default", or "Not supported" with `0x02`
([NVIDIA/open-gpu-kernel-modules#1507](https://github.com/NVIDIA/open-gpu-kernel-modules/issues/1507),
NVIDIA bug 7039712, unfixed in 620.73.04). Re-probing from a normal process fixes it,
confirmed on several laptops in that issue. The part does three things:

- **`options nvidia NVreg_DynamicPowerManagement=0x02`**
  (`/etc/modprobe.d/90-kuwai-nvidia-rtd3.conf`). The initramfs loads nvidia, so the
  part rebuilds it.
- **`kuwai-nvidia-rtd3.service`.** It runs once at boot, before greetd,
  nvidia-powerd, nvidia-persistenced and supergfxd, and starts
  `/usr/local/lib/kuwai/nvidia-rtd3-rebind`, which:
  - does nothing if D3 is already on;
  - leaves the GPU alone if any process has it open;
  - unloads `nvidia_drm`, `nvidia_modeset` and `nvidia_uvm`. If they won't unload it
    loads them back, says `busy`, and never unbinds a GPU with its display driver
    loaded;
  - unbinds and binds under `flock`, with 20 s timeouts, reloads the modules and
    restarts nvidia-powerd (the issue's trap: an unbind kills it).
- **A status file**, `/run/kuwai/nvidia-rtd3`: `on`, `busy` or `failed`. Settings
  shows the GPU as Off, On or Always on.

The NVIDIA HDMI audio function already suspends: `snd_hda_intel power_save=1
power_save_controller=Y`, applied on 2026-11-30, from the next boot.

**If it fails:**
- `busy` most likely means `nvidia_drm.fbdev=1` keeps `nvidia_drm` loaded.
- Fall back to a linux-lts boot entry. Keep linux-zen as the default. See the owner
  steps.

## 3. Power profiles (parts `power`, `thermald`; Settings; the notch)

**The `power` part** (`system/tune/install`):
- disables auto-cpufreq;
- unmasks and starts power-profiles-daemon 0.30. It writes `platform_profile`
  (`lenovo-legion`: low-power, balanced, performance) and EPP. Fn+Q changes are read
  back.

**Lenovo's extra modes.**
- Lenovo's own **Extreme** (`max-power`) and **Custom** aren't daemon profiles;
  ppd maps them to "unset", per its docs. kuwai reads `platform_profile` itself and
  shows "Extreme, chosen with Fn+Q".
- legiond keeps its fan curves per mode; its CPU and GPU control are off, so it
  doesn't fight.

**The `thermald` part** enables thermald. Arch's unit runs `--adaptive`, which reads
the DPTF tables (`INTC1041:00`).

**Settings → Power & Idle → Performance.**
- The mode now, as Power Saver, Balanced or Performance.
- Switch by itself.
- The mode for each situation, with the current situation marked "now".
- Without ppd, it shows the firmware's mode read-only and says modes aren't set up.

**The notch: one quiet notice, never two.**
- **Fn+Q or another program:** a moment, "Performance" (1.8 s).
- **Plug or unplug:** the existing charger card carries the mode, as
  "2 h 10 min left · Power Saver". There is no second notice.
- **Screen plugged in or out:** the display card carries it the same way.
- **Picked in Settings:** nothing; you're looking at it.
- Within the ambient-only rule: no resting notch item is added.

**Timing:**
- The situation settles 0.6 s after a charger change and 1.5 s after a screen
  change, so a loose plug or a re-enumerating DP-3 doesn't flap.
- A login in a different situation than the last one applies that situation's mode.
  A shell restart in the same place leaves Fn+Q's choice alone.

## 4. Hibernation (opt-in part `hibernate`), and the space it needs

- **The part.** It installs:
  - `HibernateDelaySec=60min` and `HibernateOnACPower=no`, so on battery a sleep
    longer than an hour becomes hibernation, and on the charger it stays a sleep;
  - `SleepOperation=suspend-then-hibernate suspend` with `HandleLidSwitch=sleep`, so
    a refused hibernation still sleeps.
- **kuwai's own sleep** (idle and the Power menu) goes through `kuwai sleep`. That is
  `systemctl sleep` with the part installed, and `systemctl suspend` otherwise.
- **The guard.** The part refuses to install unless disk swap is at least the size of
  RAM.

**Space today:** RAM 23 GiB; disk swap `nvme1n1p7` 14.2 GiB (5.6 GiB in use); `/` has
29 GB free.

**Options. Not taken; the owner picks:**

| Option | Effect | Risk |
| --- | --- | --- |
| **A. 24 GiB swapfile on Depot** (`nvme0n1p6`, ext4, 88 GB free, the other NVMe) | swap 38 GiB; hibernation and zswap both possible; no repartitioning | Depot mounts `nofail`: if it ever fails to mount, that boot has no hibernation image to resume (the session is lost, the disk isn't) |
| B. 24 GiB swapfile on `/` | 5 GB left on `/` | `/` full under updates and NVIDIA's VRAM save to `/var/tmp`: no |
| C. Grow `nvme1n1p7` | one swap partition, the cleanest | p7 sits between `/` and Storage: shrinking Windows or Storage and moving partitions offline (live USB, a backup first) |
| D. Swapfile on Projects (53 GB free) | as A | Projects is a bind of an automounted disk: ordering at boot is fragile |

**Recommendation: A.**

**NVIDIA sleep and hibernation.** On Arch with nvidia-open 620.85.02, keep
the driver defaults. `UseKernelSuspendNotifiers=1` lets the kernel start the
save before device suspend. `PreserveVideoMemoryAllocations=2` means automatic.
An explicit `1` also works with the notifier. The driver then omits
`/proc/driver/nvidia/suspend` and the NVIDIA sleep services have nothing to do.
The Hyprland sleep units pause and continue the compositor separately.

`kuwai doctor --hardware` reads the loaded settings. With notifiers off or
absent and full preservation forced, check the driver interface and the
suspend, resume and hibernate services. Without the save step a busy GPU can
refuse sleep. With only partial preservation, graphics can be lost on wake.
The installer leaves this to the driver and distribution. The `nvidia-rtd3`
part only handles power while the computer is awake.

- Arch sets `TemporaryFilePath=/var/tmp`. Allow space for the combined video
  memory plus 5% on a filesystem supporting unnamed temporary files
  ([driver guide](https://download.nvidia.com/XFree86/Linux-x86_64/620.85.02/README/powermanagement.html),
  [ArchWiki](https://wiki.archlinux.org/title/NVIDIA/Tips_and_tricks#Preserve_video_memory_after_suspend)).
- `nvidia` is early-loaded in the initramfs, which the ArchWiki flags for hibernation.
- Test one hibernate with a GPU app open before trusting the lid with it.

## 5. Memory: one swap layer (parts `zswap`, `session`)

**What the memory meter means (part `sysctl`, 27 December 2026).**
The headline uses the kernel’s estimate of what is in use,
`MemTotal − MemAvailable`. “Kept ready” includes free pages on each CPU’s
local lists, the kernel reserve and the part of file cache and reclaimable
kernel memory left out of the estimate. Linux can reuse those local pages,
but it can also start reclaim or swap before they return to the shared pool.
The shell samples actual list counts while the panel is visible. It leaves
the headline and low-memory warnings on the kernel estimate.

Keep `vm.watermark_scale_factor = 125` and leave
`vm.percpu_pagelist_high_fraction` to Linux (default 0). The first sets
space between the points where background reclaim starts and stops. The
second lets Linux adjust how many free pages each CPU keeps.
On this 24 GB laptop, changing 125 to 30 would add about 901 MiB to one
snapshot’s availability estimate without shrinking any app. The gap that
absorbs a burst of allocations would also shrink by about 225 MiB.

In a 16-vCPU Zen 7.3.11 guest, setting the fraction to 64 raised reported
availability after a synthetic startup from 6,201 to 6,806 MiB at 8 GiB.
Under pressure at 3.75 GiB, the longest 4 MiB allocation in each run rose
from 91 to 143 ms (medians of three runs). At fraction 0 and scale 30 it
took 102 ms. In five more passes with a longer burst, scale 30 and 125
swapped their lead (94 and 112 ms). At scale 125, fraction 64 delayed the
first compressed swap by 140 MiB of allocations but raised the median
longest stall to 136 ms. The tests used anonymous pages and compressed
swap. They do not establish a faster login or a safe cutoff for larger machines.
See [Linux VM settings](https://docs.kernel.org/admin-guide/sysctl/vm.html#watermark-scale-factor).

`system/tune/install --undo --only sysctl` removes the unchanged files
recorded for that whole part, including its network settings. Local edits
are kept. Reboot to return to the remaining system defaults. There is no
extra service or per-CPU override to undo.

**The conflict.**
- Today zram (priority 100, 6.6 of 11.6 GiB used) and the disk partition (5.6 GiB
  used) are both active. That is the LRU inversion
  [Chris Down describes](https://chrisdown.name/2026/03/24/zswap-vs-zram-when-to-use-what.html):
  zram filled first with the oldest pages, and everything evicted since went to disk.
- The port's larger zram (applied, next boot) makes the inversion rarer, not gone.

**Decision: zswap in front of the disk swap, and no zram.**
- zswap keeps recent pages compressed in RAM (zstd, at most 25 % of RAM) and writes
  the coldest to disk first.
- It also suits hibernation, which needs the disk swap anyway.

**The `zswap` part:**
- a zram-generator drop-in with `zram-size = 0` (checked: the generator says "No
  devices configured");
- removes kuwai's larger-zram drop-in;
- turns zswap on at boot through tmpfiles, overriding `zswap.enabled=0` on the GRUB
  line.

**When it can go in.**
- Removing zram cuts swap from 25.7 to 14.2 GiB while 12 GiB is in use. So the part
  only installs once disk swap is at least RAM: option A above.
- Until then, the enlarged zram stays: one fast layer that rarely spills.

**The `session` part: protecting the desktop.**
- `MemoryLow=1024M` on `session.slice` (the shell) and on `session-N.scope`
  (Hyprland). The user slice gets 2048M, so the parents grant it; cgroup2 is mounted
  with `memory_recursiveprot`.
- `CPUWeight=500` on `session.slice` and on `session-N.scope`.
- `app-batch.slice` (CPU and I/O weight 20, oomd may end it) for `kuwai batch`, and
  the same weight on `app-t3code.slice` (below).
- voxtype moves from `app.slice` into `session.slice`. It was in `app.slice`, which
  systemd-oomd may empty.

**What it leaves out:**
- No `MemorySwapMax=0`: a leak there would pin RAM. The opt-in `session-noswap`
  below adds it with caps.
- **The OOM guard stays systemd-oomd alone**, on `app.slice` only (already on). An
  earlyoom beside it would be a second guard fighting the first, the same mistake as
  zram plus zswap.

**Swappiness follows the swap layer (part `zswap`).**
- `vm.swappiness=100` came from `/etc/sysctl.d/99-zram-perf.conf` (not kuwai's, now
  gone), a zram-era value: swapping to zram is a compressed copy in RAM. On zswap
  plus disk, what passes zswap's pool is disk I/O, and 100 or more evicts the
  compositor's pages before file cache (the 2026-12-01 audit; Omarchy's 150 was a
  measured regression for this).
- `95-kuwai-zswap.conf` sets 60 and `page-cluster=0` (no multi-page decompression on
  zswap hits).
- `kuwai-swappiness.service` (oneshot, after `swap.target` and `systemd-sysctl`) reads
  `/proc/swaps` at every boot and when the part is installed: any zram swap up → 100,
  otherwise 60. So between installing the part and the reboot that removes zram the
  value is 100, and 60 after. `cat /run/kuwai/swappiness` says `zram 100`, `zswap 60`
  or `disk 60`.

**Session never swaps, with caps (opt-in part `session-noswap`).**
- Omarchy [#20033](https://github.com/omacom/omarchy/pull/20033): with the session's
  pages kept out of swap, the worst Wayland frame under memory pressure went from
  162 ms to 17 ms, Hyprland IPC from 56 to 0.7 ms.
- `session.slice`: `MemorySwapMax=0`, `MemoryHigh=6G`, `MemoryMax=7G`.
  `kuwai-shell.service`: `MemorySwapMax=0`, `MemoryHigh=2G`, `MemoryMax=3G`.
  `MemoryLow=1024M` and `CPUWeight=500` from `session` stay.
- **The trade-off.** Nothing in the slice can swap, so idle pages stay in RAM:
  voxtype's model (about 2.3 GiB while it transcribes) and the shell's 0.2–0.4 GiB.
  A leak no longer drifts into swap: past `MemoryHigh` it is throttled (it stutters),
  past `MemoryMax` the kernel ends the largest process in the cgroup, and systemd
  starts the shell again a second later. Sized from the journal (11 days, 21 shell
  runs): the shell's peaks were 0.7–2.7 GiB and once 4.4 GiB, which the cap would have
  ended; voxtype's 2.2–2.5 GiB. The slice peaked at 15 GiB once in those days.
- **Not Hyprland, yet.** Its login scope (`session-N.scope`) held every app a
  Hyprland bind or `exec` started: browsers, Electron apps, kitty and what runs inside
  it (3.5 GiB plus 3.7 GiB swapped on 2026-12-01, of which Hyprland itself was 0.4).
  `MemorySwapMax=0` there would pin all of them. The app binds now go through
  `kuwai-launch` into `app.slice`; after a fresh login, if `kuwai perf`'s header shows
  the scope holding only Hyprland and Xwayland (`systemd-cgls -u session-N.scope`),
  the scope can join this part.
- When: after the zswap reboot, as the second A/B of the measurement plan (below).

**Batch work at a low CPU weight (`kuwai batch`, part `session`).**
- CPU weight only counts between siblings. The shell has 500 in `session.slice`,
  Hyprland 500 in its scope, apps 100 in `app.slice`.
- `kuwai batch [--weight N] -- CMD` runs CMD in its own scope in `app-batch.slice`
  at CPU and I/O weight 20, with `oom_score_adj` 700. It's work-conserving: idle cores
  are all its; the browser and the terminal win any contention five to one. The exit
  status is the command's. `kuwai-agent` starts agent CLIs this way. For builds and
  test suites: `kuwai batch -- make -j16`.
- T3 Code starts each agent in `app-t3code-agents-<id>.slice` under
  `app-t3code.slice`. A prefix drop-in (`app-t3code-agents-.slice.d`) would match those,
  but they only compete with each other; the weight belongs on `app-t3code.slice`,
  where they meet the browser. T3 Code sets 10 there at runtime itself; the `session`
  part's drop-in (20) is the floor when it doesn't.
- Cursor's agents run in `app-app\x2dcursor\x2dcursor.agents.slice`. No prefix
  drop-in matches only that name, so it isn't a tune file; set it once, as you:
  `systemctl --user set-property 'app-app\x2dcursor\x2dcursor.agents.slice' CPUWeight=20`
  (kept in `~/.config/systemd/user.control`).
- No ananicy: it demotes the wrong things and fights the weights above.

## 6. teo and NVMe APST (parts `cpuidle`, `nvme`)

- **cpuidle.** The `teo` idle governor, from Omarchy
  [#20730](https://github.com/omacom/omarchy/pull/20730). It is set through sysfs at
  boot (`/sys/devices/system/cpu/cpuidle/current_governor`), so GRUB is untouched.
  `teo` is built into linux-zen 7.3.5 (`available_governors: ladder menu teo`).
- **nvme.** The NVMe APST tolerance is capped at 15 ms instead of 100 ms. This is
  Omarchy's rule; only the kernel default is overridden.

## 7. Laptop panel at 60 Hz on battery

Already in kuwai, and checked here:
- `hypr/kuwai/automation.lua` polls the charger every 15 s.
- `display.lua` updates the `battery` preset (eDP-1 at 60 Hz, or the panel's lowest
  40–60 Hz mode when 60 Hz is absent) in the same reload as the battery look mode
  (`sync_battery`), or puts it back to 165 Hz on AC.
- It is one mode set and one reload per change. A colour app keeps `accurate`.
- `tests/hypr/test_display_presets_and_workspaces.lua` and
  `tests/hypr/test_battery_display_policy.lua` cover 60 ↔ 165 and single-reload
  transitions.
- The 15 s poll is the debounce: a flickering plug can't cause a storm.

## 8. Clamshell

- The lid closed with an external screen turns the panel off (`clamshell`, `K.panel`
  from `monitors.lua`). logind ignores the lid while docked, so the laptop keeps
  running on DP-3 alone.
- **Added: logging in with the lid already shut.** The panel is off from the first
  frame. This went into `init.lua`, after the display presets, so a config reload
  never turns the closed panel on and off again.
- **Added: the last external screen going while the lid is shut.** The panel comes
  back, so the session always has a screen, and logind sleeps the laptop as for any
  undocked closed lid.
- Tests: `tests/hypr/test_clamshell.lua`.

## 9. GPU apps on Intel sessions

- `prime-run` (installed) sets the offload variables. `__GL_4718a5=0` is in the
  session environment whenever NVIDIA exists, so offloaded GL apps get the leak fix
  too.
- kuwai's own terminal and agent helpers already use `prime-run`.
- For an app that should always use NVIDIA, copy its `.desktop` file to
  `~/.local/share/applications/` and prefix `Exec=` with `prime-run`.
- Don't set `__GLX_VENDOR_LIBRARY_NAME=nvidia` or `LIBVA_DRIVER_NAME=nvidia`
  session-wide on an Intel session: it wakes NVIDIA (Omarchy #8989).

## 10. The screensaver film and the live wallpaper

Both players are mpvpaper, and both pick their GPU through `lib/igpu.sh`.

`kuwai-check` measures the shell's anonymous PSS, not its children. Only
the Qt video fallback (`kuwai.wallpaper-video` on the shell PID) gets the
extra 750 MiB. A frozen frame, shader, separate mpvpaper process or saver
keeps the normal 450 MiB budget. Older shells use one namespace for all
wallpapers, so the check applies the normal budget when it cannot tell.

**What woke NVIDIA (measured 2026-12-01, docked, a 1440p60 HEVC 4:4:4 10-bit
fixture like the koi pond's):**
- The saver asked mpv for `hwdec=auto-copy-safe`. mpv tries NVDEC first, so every film
  opened `/dev/nvidia0`, `nvidiactl` and `nvidia-uvm` and loaded CUDA, in every GPU
  mode, undocked too. NVIDIA drew 14.5–18.3 W while it played.
- glvnd loaded `libEGL_nvidia` to probe, even with the compositor on Intel.
- mpv's GL side loaded every hwdec interop, CUDA's included, even when VA-API decoded.
- Docked, the session sets `LIBVA_DRIVER_NAME=nvidia`, so plain VA-API on the Intel
  node went to NVDEC as well. (A later fix pointed the saver's VA-API at the Intel node
  and hid CUDA, but still asked for `auto-copy-safe` and let glvnd probe NVIDIA's EGL;
  `lib/igpu.sh` replaces both, and keeps CUDA hidden whenever an integrated GPU decodes.)

**What runs now:**

| Situation | Decode | Draw | NVIDIA files open | mpv CPU |
| --- | --- | --- | --- | --- |
| Undocked (Intel draws) | VA-API on Intel, zero-copy | Mesa on Intel (`__EGL_VENDOR_LIBRARY_FILENAMES`) | none, no NVIDIA library loaded | 11 % |
| Docked (NVIDIA draws) | VA-API on Intel, copy-back | the compositor's GPU | none from decoding | 52 % |

- The saver used to cost 24 % CPU with NVDEC, and 96 % decoding on the CPU.
- Undocked was measured in `kuwai sandbox`, with mpvpaper on the host and NVIDIA
  visible to it: no NVIDIA device opened, and the film drew.

**Docked, DP-3 forces NVIDIA.** DP-3 is wired to card0 (section 1), so the GPU that
shows the film is awake anyway. The decoder no longer adds NVDEC or a CUDA context.
After `Theme.saverStillAfterMs` (10 minutes) docked, the saver pauses the film, so
the last frame stays as a still and nothing is decoded or redrawn.

A Mesa client can also draw on Intel while NVIDIA composites
(`DRI_PRIME=pci-0000_00_02_0`; eglinfo reports Intel). That would allow zero-copy
docked too, but Hyprland's cross-GPU import of those buffers hasn't been tried on DP-3.

## Owner steps, in order

Everything is from root's checked release copy after `kuwai promote`:
`T=/usr/local/lib/kuwai/current/system/tune/install`. `$T --list` and
`$T --dry-run …` change nothing.

**Root, no reboot:**
1. `sudo $T --only power,thermald,cpuidle,nvme,session`
   - auto-cpufreq → power-profiles-daemon, now.
   - thermald, teo and APST, now.
2. `systemctl --user daemon-reload` (session protection). Dictation moves at the next
   login.
3. Check:
   - `powerprofilesctl`;
   - `cat /sys/firmware/acpi/platform_profile`;
   - press Fn+Q: the notch says the new mode;
   - `cat /sys/devices/system/cpu/cpuidle/current_governor` → `teo`.

**Log out and in once.** The session gets its GPU profile and the leak fix
(`kuwai gpu` says which).

**Root + reboot:**

4. `sudo $T --only nvidia-rtd3` (rebuilds the initramfs), then reboot. Check:
   - `cat /run/kuwai/nvidia-rtd3` → `on`;
   - `grep 'Runtime D3' /proc/driver/nvidia/gpus/*/power` → `Enabled (fine-grained)`;
   - undocked, after a minute:
     `cat /sys/bus/pci/devices/0000:01:00.{0,1}/power/runtime_status` → `suspended suspended`.
5. If step 4 says `busy` or `failed`, add a linux-lts fallback. linux-zen stays the
   default:
   ```sh
   sudo pacman -S linux-lts linux-lts-headers   # nvidia-open-dkms builds for it
   sudo grub-mkconfig -o /boot/grub/grub.cfg     # "Advanced options" lists linux-lts
   ```
   Undo with `sudo $T --undo --only nvidia-rtd3` (rebuilds the initramfs).

**Root + space decision + reboot (option A):**

6. Make the swapfile:
   ```sh
   sudo mkswap --file -s 24G /home/kitsunekode/Depot/swapfile    # 0600 root, no holes
   echo '/home/kitsunekode/Depot/swapfile none swap defaults,nofail,pri=-2 0 0' | sudo tee -a /etc/fstab
   sudo swapon /home/kitsunekode/Depot/swapfile && cat /proc/swaps
   ```
7. `sudo $T --only zswap`, then reboot. Check: `cat /proc/swaps` (no zram) and
   `grep -r . /sys/module/zswap/parameters/enabled` → `Y`.
8. `sudo $T --only hibernate`. With work open, run `systemctl hibernate` once and
   check it comes back, docked and undocked, with a GPU app open.

**Performance tier 1 (2026-12-01), around the zswap reboot:**

9. Before the reboot: `sudo $T --only zswap,session`, then `systemctl --user daemon-reload`.
   `cat /run/kuwai/swappiness` → `zram 100` (zram is still up).
10. Baseline, before the reboot (optional; it's the machine that goes away):
    `kuwai perf run pre-reboot --seconds 300 -- kuwai batch -- <your usual build>`.
11. Reboot (zswap and hibernate take effect). Then:
    - `cat /proc/swaps` (no zram), `cat /run/kuwai/swappiness` → `zswap 60`;
    - `kuwai perf run post-reboot --seconds 300 -- kuwai batch -- <the same build>`.
12. Swappiness A/B on the new baseline (see the measurement plan).
13. Session protection: `sudo $T --only session-noswap`, `systemctl --user daemon-reload`,
    then `systemctl --user show session.slice kuwai-shell.service -p MemorySwapMax -p MemoryHigh -p MemoryMax`.
    Undo: `sudo $T --undo --only session-noswap` and `systemctl --user daemon-reload`.

**Optional, GRUB (root, reboot):**
- Remove `zswap.enabled=0` (tmpfiles overrides it anyway).
- Remove `nvidia.NVreg_PreserveVideoMemoryAllocations=1` (redundant on 620 with kernel
  suspend notifiers).

**BIOS / Vantage:**
- Keep GPU working mode on **Hybrid**, igpumode default.
- Optional: dGPU mode (Hybrid off) for long docked stretches. It means zero copies and
  G-SYNC on the panel, NVIDIA always on and a reboot each way. Not for battery days.

## Measurement plan: docked and battery

Write each run to `~/power-runs/<date>-<case>.txt`. All reads are unprivileged except
`intel_gpu_top`.

**Docked A/B: who draws.** Each case is a working day, same apps.
- (a) `kuwai gpu auto`: NVIDIA draws.
- (b) `kuwai gpu intel`, then log out and in.
- (c) Optional: BIOS dGPU mode.

```sh
pid=$(pgrep -x Hyprland)
while :; do echo "$(date +%s) $(awk '/RssAnon|VmSwap/{s+=$2} END{print s}' /proc/$pid/status)"; sleep 600; done >> ~/power-runs/hypr-mem-$(kuwai gpu | head -1 | cut -d' ' -f3).log &
nvidia-smi --query-gpu=pstate,power.draw,utilization.gpu --format=csv -l 30 > ~/power-runs/nvidia.csv &
sudo intel_gpu_top -J -s 1000 -o ~/power-runs/intel.json &     # Render/3D busy % on Intel
hyprctl keyword debug:overlay true                               # per-monitor frame times on screen
```

During each case, check four things:
- Scroll a long page and drag a window across DP-3 for 30 s, and watch the overlay's
  frame time for DP-3 (it should hold 5 ms, 200 Hz).
- `hyprctl monitors -j` still says 200 and 165.
- The Intel busy % (from `intel_gpu_top`).
- The Hyprland kB/h slope: the leak, with and without `__GL_4718a5=0`
  (`kuwai gpu leakfix off` for one day).

Keep (a) unless (b) holds 200 Hz with Intel render under ~60 % and no felt lag.

**Battery idle.** Undocked, fixed brightness, nothing running, 10 min to settle, then
5 min of samples:
```sh
for i in $(seq 30); do cat /sys/class/power_supply/BAT1/power_now; sleep 10; done | awk '{s+=$1} END {printf "%.2f W\n", s/NR/1e6}'
cat /sys/bus/pci/devices/0000:01:00.{0,1}/power/runtime_status
cat /sys/bus/pci/devices/0000:01:00.0/power/runtime_suspended_time
cat /sys/firmware/acpi/platform_profile; cat /sys/devices/system/cpu/cpu0/cpufreq/energy_performance_preference
```

Cases:
- before step 4 (NVIDIA awake);
- after step 4 (D3cold);
- each of Power Saver, Balanced and Performance;
- 60 Hz vs 165 Hz (`kuwai display everyday` to force 165).

Expect several watts from D3cold; the research note estimates 8–12 W.

**Sleep.** `sleep-stats` already logs each sleep to
`/var/lib/kuwai/sleep-history.tsv`: deep vs suspend-then-hibernate overnight, drain
in W. Run `kuwai sleep stats` (or `kuwai-bench sleep --json`) for per-mode median/mean
watts, `%/h`, S0ix residency and high-drain flags without touching hardware.

**`kuwai perf`: memory, reclaim, CPU power/thermals and frame tails** (from 2026-12-01).

Each run writes `~/power-runs/<date>-<case>.txt`: the setup (swappiness and where it
came from, swaps, zswap, THP, governor, profile, scheduler, the cgroups' limits, the
screens), a per-second table, and a summary: PSI (system, Hyprland's scope,
`session.slice`), `pswpin`/`pswpout`, zswap in/out/writeback, direct reclaim
(`allocstall`, `pgscan_direct`), refaults, passive unprivileged RAPL package/platform
watts (with wraparound), thermal throttle count deltas (`package`/`core`), mean/max
CPU temperature from `hwmon`, `session.slice`'s `memory.events`, and frame times per
screen (p50/p95/p99/max, frames over twice the median, over 50 ms, plus presentation
p50/p95/p99/max and Hz). The native Wayland probe runs in `app.slice` with
`setpriv --pdeathsig TERM`. It places a transparent 2×2 shared-memory layer on each
output. The layer accepts no input or keyboard focus. Each output requests its own
frame callbacks and presentation feedback. Use `--no-frames` to skip these layers.
turbostat only with `--turbostat` (it asks for sudo first). Nothing is changed.

Same workload for every case: a browser on a heavy page, a terminal, and one build
under `kuwai batch` (`--` WORKLOAD, recorded until it ends; its time is the
throughput). Alternate the order; compare tails, not averages.

```sh
# after the reboot: swappiness 100 vs 60
kuwai perf ab swap100 swap60 --rounds 2 --seconds 300 \
  --set-a 'sudo sysctl -q vm.swappiness=100' --set-b 'sudo sysctl -q vm.swappiness=60'
# session protection: install session-noswap between rounds by hand (no --set: it asks)
kuwai perf ab session-swaps session-noswap --rounds 2 -- kuwai batch -- make -j16
# a build at weight 100 vs 20: the case is in the workload, so two runs per round, ABBA
kuwai perf run w100 -- kuwai batch --weight 100 -- make -j16; kuwai perf run w20 -- kuwai batch -- make -j16
kuwai perf run w20 -- kuwai batch -- make -j16; kuwai perf run w100 -- kuwai batch --weight 100 -- make -j16
kuwai perf compare ~/power-runs/2026-12-0*-swap*.txt
```

**Pacing acceptance** (from 2026-12-19). Each report has a `[pacing]` section: per
screen, the share of refreshes the probe missed (a gap of n refreshes misses n−1), the
longest gap, and how much of the run its frames covered. A screen passes at most 1 %
missed and no gap over 50 ms (`--max-missed-pct`, `--max-gap-ms`); a gap over a second
fails it (a stall, or the screen was off: repeat the run if it was), and under 90 %
coverage it is unmeasured, never passed. The gaps are frame callbacks unless most frames
came back with a presentation time, and the section says which. `--gate` makes `run`
and `ab` exit 1 on a failure and 3 on an unmeasured screen; `kuwai perf pacing FILE…`
judges recorded reports again with other limits. Callback gaps estimate when the app
could draw. They cannot establish which frames reached the screen. The native probe
requests `wp_presentation.feedback` directly on every commit and records `presented`,
`discarded`, `untimed`, `aged`, and presentation flags (`vsync`, `hw_clock`). On the mixed-refresh test
desktop, Hyprland discarded almost all feedback for a 1×1 surface. A transparent
2×2 surface produced timestamps on both panels. These describe the probe only.
The probe does no client GPU rendering and cannot establish a video editor's
delivery rate. The report flags missing hardware timing or protocol support.
For an acceptance run, add `--require-presented` to `run --gate`, `ab --gate`
or `pacing`. A verdict then needs presentation outcomes (`presented` + `discarded`) for
at least 95% of timing records, at least 30 presentation intervals, and coverage of at
least 95% of the run.

**Hybrid GPU comparisons.** `gpu_card:` rows record each card's runtime-PM state and
`gpu.<card>_<vendor>.awake_pct` how long it was awake during the run (from
`runtime_active_time`, read without waking it). `compare` shows each case's median and,
for two cases, `B-A` with `*` only when every run of one case is beyond every run of the
other; runs whose workload failed are left out and named. It also names what differed
between the cases or within one (kernel, power source, platform profile, EPP, scheduler,
render GPU, screen modes, which card drives a screen), since any of them can move a
GPU result more than the change being tested. Two rounds at least; with one run per
case it says so.

Keep 60 unless 100 has fewer `over_50ms` frames and less `hyprland.memory.full_pct`
with the build no slower. Keep `session-noswap` unless `session.events.high` climbs
(the caps are throttling) or the build gets OOM-killed.

**Memory under a build** (a week):
- `cat /proc/pressure/memory`;
- `cat /proc/swaps`;
- `oomctl`;
- `journalctl -u systemd-oomd --since -7d`;
- the shell's and Hyprland's `memory.events` `low` counters
  (`/sys/fs/cgroup/user.slice/user-1000.slice/user@1000.service/session.slice/memory.events`).

### One-login automatic comparison

`kuwai gpu sync report` shows the last decision or the pending baseline. The
user service runs only with a pending plan, and a restart of the shell in
the original login leaves that plan untouched. After the trial login it
waits a minute, then records three 20-second sets of native presentation
timestamps with both screens connected. Keep the same display setup on AC.

Saving stock sync requires a repeatable improvement on a cross-GPU screen.
All three stock missed-interval samples must beat all three normal samples,
and the median must improve by at least one percentage point and 10%
relative. A regression above half a point on any screen, losing the 1% goal,
a materially worse 99th percentile or a stock gap over 50 ms vetoes the
change. Each sample requires at least 95% timestamp and duration coverage.

The comparison checks the panel modes, driver, compositor, kernel, power
profile and probe version. After a kernel or driver change the service
keeps the stock readings and waits for a matching baseline on the following
ordinary login. It never forces a logout. A different output setup, missing
timestamps, a user override, or inconclusive results keep the existing
preference. Plans expire after 14 days. Stored results describe the probe,
not performance in a particular editor.

`kuwai gpu sync cancel` cancels a pending trial before it runs.
`kuwai gpu sync reset` clears the trial and restores the default workaround
for future logins. Both leave live windows alone. The diagnostic is opt-in.

To repeat the comparison on the default workaround, enable
`kuwai-gpu-comparison.service` with the user service manager, queue
`kuwai gpu sync stock` and run `kuwai-sync-trial prepare` from the Stable
bin directory before signing out. Preparing takes about a minute. The user
service is conditional on a private pending plan. No polling process runs
between logins.
