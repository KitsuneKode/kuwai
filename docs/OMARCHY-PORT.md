# Omarchy → kuwai: boot, GPU, sleep, power, memory, security

What [Omarchy](https://github.com/basecamp/omarchy) (MIT, basecamp) does for boot,
NVIDIA and hybrid graphics, sleep, hibernation, battery, CPU/GPU performance,
memory and security, which of it helps **this** laptop, and what kuwai now does with
it. Omarchy read at `quattro` [`189b42eb`](https://github.com/basecamp/omarchy/tree/189b42eb485051948344881d3a8b99737aee165b)
(2026-11-30). Probes were read-only, taken on 2026-11-30 after 9 days 23 h of uptime.
Nothing here has been applied to the machine.

**Superseded in part by `docs/POWER-GPU.md` (2026-11-30, the owner's answers):**
power-profiles-daemon replaces auto-cpufreq (`power`), thermald goes in (`thermald`),
teo and the NVMe APST cap are adopted (`cpuidle`, `nvme`), zswap replaces zram once
disk swap holds RAM (`zswap`), `session.slice` is protected (`session`), and NVIDIA
gets its Linux 7.3 power-down fix (`nvidia-rtd3`). The verdicts below are as written
before those answers.

`O/` below links into that Omarchy commit: `O/etc/x` is
`https://github.com/basecamp/omarchy/blob/189b42eb485051948344881d3a8b99737aee165b/etc/x`.

## The machine, as probed

| What | Reading | Probe |
| --- | --- | --- |
| Model | Lenovo 83DV, LOQ 15IRX9, BIOS NECN53WW | `/sys/class/dmi/id/*` |
| CPU | i5-13450HX, family 6 model 183 (Raptor Lake-S/HX), 16 threads, `intel_pstate` active, HWP dynamic boost on | `/proc/cpuinfo`, `/sys/devices/system/cpu/intel_pstate/*` |
| GPUs | card1 = Intel UHD (00:02.0, i915, `boot_vga=1`); card0 = RTX 4050 Mobile (01:00.0, nvidia-open 620.73.04) | `/sys/class/drm/card*/device` |
| Wiring | eDP-1 on Intel; **DP-3 (external XV272U, 2560×1440@200) on NVIDIA**; NVIDIA also has an **eDP-2** connector (a MUX: the firmware can route the panel to NVIDIA) and HDMI-A-5 | `/sys/class/drm/card*-*/status`, `hyprctl monitors -j` |
| Who renders | Hyprland, Xwayland, qs, kitty and T3 all hold NVIDIA memory (Hyprland 244 MiB), so the session renders on NVIDIA (`auto`: a screen hangs off NVIDIA); the eDP panel gets a cross-GPU copy on i915 | `nvidia-smi`, `/proc/<pid>/fdinfo` |
| dGPU power | `runtime_status=active`, `runtime_suspended_time=0` over the whole uptime; P8, 3.4 W idle; `nvidia-powerd` and `supergfxd` (Hybrid) running | `/sys/bus/pci/devices/0000:01:00.0/power/*`, `nvidia-smi -q` |
| NVIDIA audio | 01:00.1 `runtime_status=active`; `snd_hda_intel power_save=0 power_save_controller=N` (`/etc/modprobe.d/audio-powersave.conf`) | `/sys/module/snd_hda_intel/parameters/*` |
| NVIDIA params | modeset=1, fbdev=1, `EnableGpuFirmware=1`, `PreserveVideoMemoryAllocations=1`, `TemporaryFilePath=/var/tmp`, `DynamicPowerManagement=3`, `UseKernelSuspendNotifiers=1`; nvidia-suspend/resume/hibernate units disabled | `/proc/driver/nvidia/params`, `systemctl list-unit-files 'nvidia*'` |
| Kernel cmdline | `zswap.enabled=0 rootfstype=ext4 fbcon=nodefer vt.global_cursor_default=0 systemd.show_status=false nvidia_drm.fbdev=1 loglevel=3 quiet nvidia_drm.modeset=1 nvidia.NVreg_EnableGpuFirmware=1 nvidia.NVreg_PreserveVideoMemoryAllocations=1 mem_sleep_default=deep` | `/proc/cmdline` |
| Boot | GRUB (`GRUB_TIMEOUT=20`, menu, os-prober: dual boot with Windows), ext4 root, no LUKS, Secure Boot off; systemd initramfs `HOOKS=(base systemd autodetect microcode modconf kms keyboard keymap sd-vconsole block filesystems fsck)`, `MODULES=(i915 nvidia nvidia_modeset nvidia_uvm nvidia_drm)` | `/etc/default/grub`, `/etc/mkinitcpio.conf`, efivars |
| Boot image | **220 MB** (`initramfs-linux-zen.img`): 132 MiB early CPIO + 78 MiB zstd; holds nouveau.ko and 108 MB of nouveau firmware (every NVIDIA chip), plus 104 MB of nvidia-open GSP firmware | `lsinitcpio -a`, `lsinitcpio` |
| Boot time | 7.2 s firmware + 16.9 s loader (menu wait included) + 0.9 s kernel + **7.3 s initrd** + 8.9 s userspace; the userspace critical chain waits **5.6 s on NetworkManager-wait-online** (pulled by auto-cpufreq's `After=network-online.target`) | `systemd-analyze`, `critical-chain` |
| Sleep | `mem_sleep = s2idle [deep]` (deep by cmdline); no suspend this boot; journal holds only 1.5 days (an `IPv6: MLD: clamping QRV` line every 6 s fills the 200 MB cap) | `/sys/power/mem_sleep`, `journalctl` |
| Hibernate | kernel supports it (`/sys/power/disk: [platform]`, `image_size` 9.8 GB); not configured (`resume=0:0`, no swap ≥ RAM): RAM 23 GiB, swap partition 14.2 GiB with 5.6 GiB in use, `/` has 29 GB free | `/sys/power/*`, `/proc/swaps`, `df` |
| Swap | zram0 11.6 GiB (zstd, `ram / 2`, pri 100), **9.6 GiB used**; nvme1n1p7 14.2 GiB (pri −1), 5.6 GiB used; zswap off | `/proc/swaps`, `/etc/systemd/zram-generator.conf` |
| VM | `swappiness=100 page-cluster=0 watermark_boost_factor=0 watermark_scale_factor=125` (`/etc/sysctl.d/99-zram-perf.conf`); dirty 10 % / 20 %; writeback 5 s; `stat_interval=1`; THP `[always]`, khugepaged defrag 1; `nmi_watchdog=1`; `split_lock_mitigate=0`; NVMe kyber, APST tolerance 100 ms | `sysctl`, `/sys/kernel/mm/transparent_hugepage/*` |
| Power | auto-cpufreq 3.2 (charger: powersave/balance_performance/turbo always; battery: powersave/balance_power/turbo auto); power-profiles-daemon masked; no thermald, no intel-lpmd; `platform_profile=max-power` (on AC, choices low-power balanced performance max-power custom); conservation mode on (`charge_types [Long_Life]`); battery 56.8 of 60 Wh, 153 cycles | `/etc/auto-cpufreq.conf`, `/sys/firmware/acpi/platform_profile`, `BAT1/*` |
| Memory protection | systemd-oomd disabled; apps kuwai opens go to `app.slice` (4.4 GB now), the shell in `session.slice`, Hyprland in `session-4.scope` | `systemctl`, `/proc/<pid>/cgroup` |
| logind | `InhibitDelayMaxSec` 5 s; lid: suspend, docked: ignore, external power: (unset → suspend); power key: poweroff | `busctl get-property … login1` |
| Network | ufw on (deny in; allows 22, 80, 443, 1714–1764, udp 1919); sshd disabled; resolved with **LLMNR and mDNS on (listening on 0.0.0.0:5355 and :5353)**, DNS 1.1.1.1/8.8.8.8, **FallbackDNS 1.0.0.1 and 8.2.2.2**, no DoT; Wi-Fi power save on (Intel CNVi) | `ss -tulpn`, `/etc/ufw/*`, `resolvectl status` |
| Accounts | user in `wheel docker libvirt kvm input`; faillock at Arch defaults (deny 3, 600 s); LSMs `capability,landlock,lockdown,yama,bpf` | `id`, `/etc/security/faillock.conf`, `/sys/kernel/security/lsm` |

## The NVIDIA leak, and rendering on the iGPU

**Measured:** Hyprland (pid 2530, up 9 d 23 h) holds 1.22 GB of anonymous memory,
1.25 GB of it in swap and 60 MB resident: about 5 MB an hour, 120 MB a day, and it
pushes the rest of the desktop into swap. The stability job attributed it to the
NVIDIA driver's explicit-sync path (a few bytes of host memory per composited frame).
Hyprland 0.57 has no `render:explicit_sync` switch to test that from config.

**Where the screens are wired decides it.** The external monitor is on the NVIDIA
card (card0-DP-3); Intel has no output for it. So:

- **Undocked**, `gpu.lua`'s `auto` already renders on Intel (no NVIDIA output, and
  not "on AC in the first 120 s"). The leak can't happen there, and NVIDIA is free to
  sleep, except that it doesn't: see the audio finding below.
- **Docked**, `auto` renders on NVIDIA and copies the laptop panel's frames to i915.
  `kuwai gpu intel` (or `KUWAI_GPU=intel`) flips that: Hyprland renders on the Intel
  UHD and aquamarine copies each DP-3 frame to NVIDIA for scan-out. NVIDIA stays awake
  either way (it drives DP-3), so docked there is no battery to win, only the leak
  and the cost of the copy. Whether the copy itself goes through NVIDIA's explicit-sync
  path, and whether a 32-EU UHD keeps 2560×1440@200 plus 2560×1440@165 with three blur
  passes, can only be measured (plan below, "GPU A/B").

Verdict: **no change to `gpu.lua` until the A/B is run.** If Intel-primary docked
holds 200 Hz and the leak rate drops to near zero, make `auto` prefer Intel when the
only NVIDIA output is an external monitor below a refresh/size the iGPU can carry,
and keep `nvidia` one command away for games. If the leak follows the copy, the
fix belongs upstream (Hyprland/aquamarine or NVIDIA), and the workaround is what kuwai
already allows: log out and in once a week.

## Every Omarchy optimisation, and what kuwai does with it

Verdicts: **ported** (in this branch), **have** (this machine or kuwai already does
it), **owner** (worth doing, needs the owner's say or a measurement first), **not for
us** (with why).

### Boot

| What Omarchy does | Where | Applies here? (evidence) | kuwai today | Verdict |
| --- | --- | --- | --- | --- |
| Drop the `kms` hook when nvidia_drm is early-loaded and NVIDIA owns every display, so autodetect doesn't pull nouveau and ~100 MB of firmware into the image | [O/etc/mkinitcpio.conf.d/omarchy_hooks.conf](https://github.com/basecamp/omarchy/blob/189b42eb485051948344881d3a8b99737aee165b/etc/mkinitcpio.conf.d/omarchy_hooks.conf) | Yes, more than Omarchy thinks: hybrid here, but i915 is already in `MODULES`, and the 220 MB image holds nouveau.ko + 108 MB of nouveau firmware | nothing | **ported**, generalised: also drops `kms` on a hybrid when the other GPU's driver is in `MODULES` (`system/tune` part `initramfs`). Roughly halves the image GRUB reads from the ESP; measure initrd time |
| Early KMS for NVIDIA: `nvidia_drm modeset=1`, nvidia modules in the initramfs | [O/install/hardware/nvidia.sh](https://github.com/basecamp/omarchy/blob/189b42eb485051948344881d3a8b99737aee165b/install/hardware/nvidia.sh) | Yes | have (cmdline + `MODULES`, plus fbdev=1, GSP firmware) | **have** |
| zstd initramfs | [O/etc/mkinitcpio.conf.d/omarchy_compression.conf](https://github.com/basecamp/omarchy/blob/189b42eb485051948344881d3a8b99737aee165b/etc/mkinitcpio.conf.d/omarchy_compression.conf) | Arch already defaults to zstd | zstd | **have** |
| Quiet boot: `quiet splash loglevel=0 systemd.show_status=false rd.udev.log_level=0 vt.global_cursor_default=0` | [O/etc/limine-entry-tool.d/omarchy-defaults.conf](https://github.com/basecamp/omarchy/blob/189b42eb485051948344881d3a8b99737aee165b/etc/limine-entry-tool.d/omarchy-defaults.conf) | Mostly set already (`quiet loglevel=3 systemd.show_status=false vt.global_cursor_default=0`) | owner's GRUB line | **have**; `splash` + `rd.udev.log_level=3` only with Plymouth (`docs/manual/boot.md`) |
| `initramfs_async=0` (kernel ≥ 7.1 races /init, Plymouth loses the LUKS prompt) and `systemd.tty.term.console=dumb` (1 boot in 10 hangs at "Switch Root" under Plymouth) | same file, and [O/migrations/1784917531.sh](https://github.com/basecamp/omarchy/blob/189b42eb485051948344881d3a8b99737aee165b/migrations/1784917531.sh) | Only with Plymouth in the initramfs; it isn't installed here | `system/plymouth/install` exists, not installed | **owner**: add both to the cmdline when installing kuwai's splash (noted for `docs/manual/boot.md`) |
| Vconsole layout in the initramfs only when it types Latin | [O/etc/mkinitcpio.conf.d/omarchy_vconsole.conf](https://github.com/basecamp/omarchy/blob/189b42eb485051948344881d3a8b99737aee165b/etc/mkinitcpio.conf.d/omarchy_vconsole.conf) | No LUKS, US layout | — | **not for us** |
| Limine + UKIs + snapper boot entries | [O/bin/omarchy-refresh-limine](https://github.com/basecamp/omarchy/blob/189b42eb485051948344881d3a8b99737aee165b/bin/omarchy-refresh-limine) | GRUB, ext4, dual boot with Windows | GRUB | **not for us** (no btrfs to snapshot; moving the bootloader on a dual-boot machine is the owner's project) |
| Mask NetworkManager-wait-online so graphical.target doesn't wait for DHCP | [O/install/config/enable-services.sh](https://github.com/basecamp/omarchy/blob/189b42eb485051948344881d3a8b99737aee165b/install/config/enable-services.sh) | Yes: 5.6 s on the boot critical chain; nothing needs the network at boot (no network mounts; docker's containers bind localhost) | enabled | **ported** (`wait-online`) |
| More mount events per second at boot | [O/etc/systemd/system.conf.d/20-mount-events.conf](https://github.com/basecamp/omarchy/blob/189b42eb485051948344881d3a8b99737aee165b/etc/systemd/system.conf.d/20-mount-events.conf) | Six mounts here; local-fs is reached at 1.3 s | — | **not for us** |
| `DefaultTimeoutStopSec=5s` (faster shutdown) | [O/etc/systemd/system.conf.d/10-faster-shutdown.conf](https://github.com/basecamp/omarchy/blob/189b42eb485051948344881d3a8b99737aee165b/etc/systemd/system.conf.d/10-faster-shutdown.conf) | docker and libvirt run here; 5 s kills a VM or container mid-write | — | **not for us** |
| Wait for the real DRM driver before greetd | [O/etc/systemd/system/greetd.service.d/10-omarchy-wait-drm.conf](https://github.com/basecamp/omarchy/blob/189b42eb485051948344881d3a8b99737aee165b/etc/systemd/system/greetd.service.d/10-omarchy-wait-drm.conf) | Only if GPU drivers leave the initramfs; both are early-loaded | — | **not for us** now; **needed** if nvidia ever leaves `MODULES` (see "Boot image" below) |

### NVIDIA and hybrid graphics

| What Omarchy does | Where | Applies here? | kuwai today | Verdict |
| --- | --- | --- | --- | --- |
| Set NVIDIA VA-API/GLX env only when NVIDIA drives the display (`boot_vga`), never by `lspci` (it wakes the dGPU) | [O/default/hypr/nvidia.lua](https://github.com/basecamp/omarchy/blob/189b42eb485051948344881d3a8b99737aee165b/default/hypr/nvidia.lua), [O/bin/omarchy-hw-nvidia-display](https://github.com/basecamp/omarchy/blob/189b42eb485051948344881d3a8b99737aee165b/bin/omarchy-hw-nvidia-display) | Yes | `hypr/kuwai/gpu.lua` does the same, per render GPU rather than per boot GPU (ADR-002) | **have** (kuwai's is finer: it follows the GPU Hyprland actually renders on) |
| `NVD_BACKEND=direct` on GSP drivers | same | Yes | `gpu.lua` | **have** |
| Hybrid toggle through supergfxd (Integrated / Hybrid), with a sleep hook that re-detaches the dGPU after resume and a delayed supergfxd start | [O/bin/omarchy-toggle-hybrid-gpu](https://github.com/basecamp/omarchy/blob/189b42eb485051948344881d3a8b99737aee165b/bin/omarchy-toggle-hybrid-gpu), [O/default/systemd/system-sleep/force-igpu](https://github.com/basecamp/omarchy/blob/189b42eb485051948344881d3a8b99737aee165b/default/systemd/system-sleep/force-igpu) | supergfxd is installed and runs in Hybrid with vfio off; Integrated would make the external port dead (it's on NVIDIA) | `kuwai gpu` picks the renderer, not the power state | **owner**: only worth it if NVIDIA can't reach D3cold undocked (measure first, see the audio finding) |
| `PreserveVideoMemoryAllocations`, nvidia-suspend/resume/hibernate units | (Omarchy relies on the nvidia-utils defaults) | Set by cmdline and by supergfxd's modprobe file; driver 620 uses kernel suspend notifiers (`UseKernelSuspendNotifiers=1`), so the units are disabled | — | **have**; resume reliability is a measurement (plan) |
| `nvidia-powerd` (Dynamic Boost) | not in Omarchy | Enabled and running | — | **owner**: does nothing on battery and is a suspect for keeping the dGPU awake; test with it stopped (plan) |
| Intel VA-API (`intel-media-driver`, VPL), Vulkan per vendor | [O/install/hardware/intel/video-acceleration.sh](https://github.com/basecamp/omarchy/blob/189b42eb485051948344881d3a8b99737aee165b/install/hardware/intel/video-acceleration.sh), [O/install/hardware/vulkan.sh](https://github.com/basecamp/omarchy/blob/189b42eb485051948344881d3a8b99737aee165b/install/hardware/vulkan.sh) | Installed | — | **have** |

### Sleep and hibernation

| What Omarchy does | Where | Applies here? | kuwai today | Verdict |
| --- | --- | --- | --- | --- |
| `InhibitDelayMaxSec=15` so the lock screen has time to secure before sleep | [O/etc/systemd/logind.conf.d/20-inhibit-delay.conf](https://github.com/basecamp/omarchy/blob/189b42eb485051948344881d3a8b99737aee165b/etc/systemd/logind.conf.d/20-inhibit-delay.conf) | Yes: kuwai-sleepguard holds the same kind of delay inhibitor, and the window here is 5 s; closing the lid also rearranges two monitors on two GPUs | sleepguard reads the window and notifies when it ran out | **ported** (`logind`) |
| Record battery used and S0ix residency across every sleep | [O/default/systemd/system-sleep/omarchy-sleep-stats](https://github.com/basecamp/omarchy/blob/189b42eb485051948344881d3a8b99737aee165b/default/systemd/system-sleep/omarchy-sleep-stats) | Yes: deep vs s2idle can't be judged without it, and the journal forgets after 1.5 days | — | **ported**, rewritten (`sleep-stats`: `/var/lib/kuwai/sleep-history.tsv`, 200 rows, refuses links) |
| Hibernation setup: btrfs swapfile of RAM size, `resume` hook, `resume=`/`resume_offset`, ACPI RTC alarm on s2idle | [O/bin/omarchy-hibernation-setup](https://github.com/basecamp/omarchy/blob/189b42eb485051948344881d3a8b99737aee165b/bin/omarchy-hibernation-setup) | Kernel can; machine can't yet: no swap ≥ RAM (14.2 GiB partition, 23 GiB RAM), 29 GB free on `/`. systemd initramfs + UEFI means no `resume` hook is needed (systemd stores `HibernateLocation` in an EFI variable) | battery guard can only suspend safely | **owner** (see "Hibernation" below); the battery guard's `hibernate` now falls back to suspend (**ported**) |
| Lock as the lid closes, not when logind decides to sleep | [O/bin/omarchy-system-lid-close](https://github.com/basecamp/omarchy/blob/189b42eb485051948344881d3a8b99737aee165b/bin/omarchy-system-lid-close) | Yes | `hypr/kuwai/resilience.lua` binds the lid switch to lock (and to disabling the panel when docked) | **have** |
| `HandleLidSwitchExternalPower=ignore` (a docked display that blinks must not suspend the laptop) | [O/etc/systemd/logind.conf.d/30-lid-external-power.conf](https://github.com/basecamp/omarchy/blob/189b42eb485051948344881d3a8b99737aee165b/etc/systemd/logind.conf.d/30-lid-external-power.conf) | Possibly: DP-3 is on NVIDIA and re-enumerates through it; no evidence of a spurious suspend (journal too short) | docked → ignore (logind default) | **owner**: on AC with the lid shut and no monitor, the laptop would then stay awake (in a bag on a charger) |
| `HandlePowerKey=ignore` (the shell offers a menu) | [O/etc/systemd/logind.conf.d/10-ignore-power-button.conf](https://github.com/basecamp/omarchy/blob/189b42eb485051948344881d3a8b99737aee165b/etc/systemd/logind.conf.d/10-ignore-power-button.conf) | Power key powers off now | kuwai has a Power menu | **owner** (taste) |
| Lazy-unmount gvfs FUSE before sleep | [O/default/systemd/system-sleep/unmount-fuse](https://github.com/basecamp/omarchy/blob/189b42eb485051948344881d3a8b99737aee165b/default/systemd/system-sleep/unmount-fuse) | No gvfs FUSE mounts (only `fuse.portal`) | — | **not for us** |
| Keyboard backlight off before hibernate (ASUS), fprintd restart after resume, Qualcomm/Apple/Yoga hooks | [O/default/systemd/system-sleep/](https://github.com/basecamp/omarchy/tree/189b42eb485051948344881d3a8b99737aee165b/default/systemd/system-sleep) | No such hardware (no fprintd) | — | **not for us** |
| `rtc_cmos.use_acpi_alarm=1` on s2idle machines | in hibernation-setup | Deep sleep here; kuwai-wake's RTC alarms already wake it | kuwai-wake | **not for us** |
| Recover the greeter after a sleep (UnitAllocationFailed) | [O/etc/systemd/system/systemd-suspend.service.d/10-omarchy-login-recover.conf](https://github.com/basecamp/omarchy/blob/189b42eb485051948344881d3a8b99737aee165b/etc/systemd/system/systemd-suspend.service.d/10-omarchy-login-recover.conf) | Not seen here | — | **not for us** until seen |

### Power, CPU and GPU performance

| What Omarchy does | Where | Applies here? | kuwai today | Verdict |
| --- | --- | --- | --- | --- |
| power-profiles-daemon, performance on AC / balanced on battery, `battery_aware=false` | [O/bin/omarchy-powerprofiles-set](https://github.com/basecamp/omarchy/blob/189b42eb485051948344881d3a8b99737aee165b/bin/omarchy-powerprofiles-set), [O/etc/tmpfiles.d/omarchy-power-profiles.conf](https://github.com/basecamp/omarchy/blob/189b42eb485051948344881d3a8b99737aee165b/etc/tmpfiles.d/omarchy-power-profiles.conf) | ppd is masked; auto-cpufreq owns governor/EPP/turbo | auto-cpufreq | **not for us** (two governors fight) |
| CPU frequency floor by uclamp (Snapdragon/schedutil) | [O/bin/omarchy-powerprofiles-floor](https://github.com/basecamp/omarchy/blob/189b42eb485051948344881d3a8b99737aee165b/bin/omarchy-powerprofiles-floor) | intel_pstate HWP ignores schedutil's uclamp path | — | **not for us** |
| `hwp_dynamic_boost=1` | [O/etc/tmpfiles.d/omarchy-intel-hwp-boost.conf](https://github.com/basecamp/omarchy/blob/189b42eb485051948344881d3a8b99737aee165b/etc/tmpfiles.d/omarchy-intel-hwp-boost.conf) | Already 1 | — | **have** |
| intel-lpmd on Alder Lake and newer laptops (model 183 is on its list) | [O/install/hardware/intel/lpmd.sh](https://github.com/basecamp/omarchy/blob/189b42eb485051948344881d3a8b99737aee165b/install/hardware/intel/lpmd.sh) | Model 183 with a battery; not installed | — | **owner**: try on battery, measure idle watts (plan); an HX part's E-cores make it plausible, not proven |
| thermald on Intel laptops (not ThinkPads with DYTC) | [O/install/hardware/intel/thermald.sh](https://github.com/basecamp/omarchy/blob/189b42eb485051948344881d3a8b99737aee165b/install/hardware/intel/thermald.sh), [O/etc/systemd/system/thermald.service.d/10-omarchy.conf](https://github.com/basecamp/omarchy/blob/189b42eb485051948344881d3a8b99737aee165b/etc/systemd/system/thermald.service.d/10-omarchy.conf) | Lenovo's firmware runs thermals through its own platform profiles (`legion` WMI: low-power … max-power) | — | **not for us** by default: two thermal controllers; only if the owner sees throttling or heat |
| NMI watchdog off | [O/etc/sysctl.d/99-omarchy-nmi-watchdog.conf](https://github.com/basecamp/omarchy/blob/189b42eb485051948344881d3a8b99737aee165b/etc/sysctl.d/99-omarchy-nmi-watchdog.conf) | `nmi_watchdog=1` | — | **ported** (`sysctl`) |
| `vm.stat_interval=10` | [O/etc/sysctl.d/99-omarchy-desktop.conf](https://github.com/basecamp/omarchy/blob/189b42eb485051948344881d3a8b99737aee165b/etc/sysctl.d/99-omarchy-desktop.conf) | `1` | — | **ported** (`sysctl`) |
| `split_lock_mitigate=0` | same | Already 0 (zen) | — | **have** |
| NVMe APST latency cap 15 ms (snappier, a little more power while awake) | [O/etc/udev/rules.d/60-omarchy-nvme-tuning.rules](https://github.com/basecamp/omarchy/blob/189b42eb485051948344881d3a8b99737aee165b/etc/udev/rules.d/60-omarchy-nvme-tuning.rules) | 100 ms now; this owner wants battery first | — | **not for us** |
| Kyber I/O scheduler | [O/etc/udev/rules.d/60-omarchy-io-scheduler.rules](https://github.com/basecamp/omarchy/blob/189b42eb485051948344881d3a8b99737aee165b/etc/udev/rules.d/60-omarchy-io-scheduler.rules) | Already kyber | — | **have** |
| USB autosuspend off; Wi-Fi power save off | [O/etc/modprobe.d/omarchy-usb-autosuspend.conf](https://github.com/basecamp/omarchy/blob/189b42eb485051948344881d3a8b99737aee165b/etc/modprobe.d/omarchy-usb-autosuspend.conf), [O/etc/NetworkManager/conf.d/omarchy-wifi-powersave.conf](https://github.com/basecamp/omarchy/blob/189b42eb485051948344881d3a8b99737aee165b/etc/NetworkManager/conf.d/omarchy-wifi-powersave.conf) | Both cost battery; the Intel CNVi here isn't the BE200 Omarchy works around | — | **not for us** |
| plocate's updatedb only on AC | [O/etc/systemd/system/plocate-updatedb.service.d/ac-only.conf](https://github.com/basecamp/omarchy/blob/189b42eb485051948344881d3a8b99737aee165b/etc/systemd/system/plocate-updatedb.service.d/ac-only.conf) | plocate not installed | — | **not for us** |
| BBR + fq, MTU probing, `tcp_slow_start_after_idle=0`, bigger socket buffers, ARP per interface | [O/etc/sysctl.d/99-omarchy-sysctl.conf](https://github.com/basecamp/omarchy/blob/189b42eb485051948344881d3a8b99737aee165b/etc/sysctl.d/99-omarchy-sysctl.conf), [O/etc/sysctl.d/90-omarchy-arp.conf](https://github.com/basecamp/omarchy/blob/189b42eb485051948344881d3a8b99737aee165b/etc/sysctl.d/90-omarchy-arp.conf) | Networking, not battery/heat/memory; no complaint to fix | — | **not for us** now (harmless; revisit for slow uploads) |

### Memory

| What Omarchy does | Where | Applies here? | kuwai today | Verdict |
| --- | --- | --- | --- | --- |
| zram sized at RAM, zstd, priority above disk swap | [O/default/systemd/zram-generator.conf.d/90-omarchy.conf](https://github.com/basecamp/omarchy/blob/189b42eb485051948344881d3a8b99737aee165b/default/systemd/zram-generator.conf.d/90-omarchy.conf) | Yes: zram at `ram / 2` is 83 % full and 5.6 GiB already spilled to the disk partition | `ram / 2` | **ported** (`zram`, next boot) |
| zswap off in front of zram | [O/etc/tmpfiles.d/omarchy-zswap.conf](https://github.com/basecamp/omarchy/blob/189b42eb485051948344881d3a8b99737aee165b/etc/tmpfiles.d/omarchy-zswap.conf) | Off by cmdline | — | **have** |
| `page-cluster=0`, `watermark_boost_factor=0`, `watermark_scale_factor=125` | [O/etc/sysctl.d/99-omarchy-sysctl.conf](https://github.com/basecamp/omarchy/blob/189b42eb485051948344881d3a8b99737aee165b/etc/sysctl.d/99-omarchy-sysctl.conf) | Set by `/etc/sysctl.d/99-zram-perf.conf` | — | **have** |
| `swappiness` (Omarchy went 150 → 1 this month) | same | Here the leaked Hyprland pages are dead weight that swap holds (1.25 GB of them); swappiness 1 would keep them in RAM and evict file cache instead | 100 | **superseded** 2026-12-01: 100 while zram is up, 60 on zswap/disk (`zswap`: `95-kuwai-zswap.conf` and `kuwai-swappiness.service`; docs/POWER-GPU.md §5) |
| Dirty pages capped at 64/256 MiB, flusher every 15 s | same | 10 %/20 % of 23 GiB = 2.3/4.6 GiB of writeback can pile up | — | **ported** (`sysctl`) |
| THP `madvise`, khugepaged defrag off | [O/etc/tmpfiles.d/omarchy-thp.conf](https://github.com/basecamp/omarchy/blob/189b42eb485051948344881d3a8b99737aee165b/etc/tmpfiles.d/omarchy-thp.conf) | linux-zen boots `always`; memory is short | — | **ported** (`thp`) |
| systemd-oomd on PSI, 60 % for 10 s, only `app.slice` killable | [O/etc/systemd/oomd.conf.d/10-omarchy.conf](https://github.com/basecamp/omarchy/blob/189b42eb485051948344881d3a8b99737aee165b/etc/systemd/oomd.conf.d/10-omarchy.conf), [O/default/systemd/user/app.slice.d/10-oomd.conf](https://github.com/basecamp/omarchy/blob/189b42eb485051948344881d3a8b99737aee165b/default/systemd/user/app.slice.d/10-oomd.conf), [O/migrations/1785424256.sh](https://github.com/basecamp/omarchy/blob/189b42eb485051948344881d3a8b99737aee165b/migrations/1785424256.sh) | Yes: 15 GiB in swap, oomd off; kuwai already starts every app in `app.slice` (`Apps.qml`), Hyprland is in the session scope, the shell in `session.slice` | — | **ported** (`oomd`). Owner's say: under thrash oomd ends a whole app scope, e.g. a terminal with a build in it |
| `session.slice` `MemorySwapMax=0`, `MemoryLow=768M`, `CPUWeight=500` | [O/etc/systemd/user/session.slice.d/10-omarchy.conf](https://github.com/basecamp/omarchy/blob/189b42eb485051948344881d3a8b99737aee165b/etc/systemd/user/session.slice.d/10-omarchy.conf) | kuwai's shell is in session.slice, Hyprland isn't; no swap for session.slice would pin anything that leaks there | — | **superseded** 2026-12-01: opt-in `session-noswap`, with `MemoryHigh`/`MemoryMax` caps so a leak is ended, not pinned; `session.slice` and the shell only, not Hyprland's scope (docs/POWER-GPU.md §5) |
| Cap `app-graphical.slice` on ≥ 56 GiB hosts; low-memory zram/sysctl on ≤ 8 GiB | [O/default/systemd/system/omarchy-high-memory.service](https://github.com/basecamp/omarchy/blob/189b42eb485051948344881d3a8b99737aee165b/default/systemd/system/omarchy-high-memory.service), [O/install/hardware/low-memory.sh](https://github.com/basecamp/omarchy/blob/189b42eb485051948344881d3a8b99737aee165b/install/hardware/low-memory.sh) | 23 GiB | — | **not for us** |
| Journal capped at 100 MB, runtime 32 MB | [O/etc/systemd/journald.conf.d/10-omarchy.conf](https://github.com/basecamp/omarchy/blob/189b42eb485051948344881d3a8b99737aee165b/etc/systemd/journald.conf.d/10-omarchy.conf) | Capped at 200 MB already; the problem is the opposite: a kernel line every 6 s leaves 1.5 days of history | — | **not for us**; fix the noise (finding below) |
| inotify watches 524288 | [O/etc/sysctl.d/90-omarchy-file-watchers.conf](https://github.com/basecamp/omarchy/blob/189b42eb485051948344881d3a8b99737aee165b/etc/sysctl.d/90-omarchy-file-watchers.conf) | Already 524288 | — | **have** |

### Security

| What Omarchy does | Where | Applies here? | kuwai today | Verdict |
| --- | --- | --- | --- | --- |
| ufw: deny incoming, allow outgoing, LocalSend ports, docker DNS, **ufw-docker** (published container ports otherwise bypass ufw) | [O/install/config/firewall.sh](https://github.com/basecamp/omarchy/blob/189b42eb485051948344881d3a8b99737aee165b/install/config/firewall.sh) | ufw is on; it still allows 22, 80 and 443 in with nothing listening; docker runs (one container, bound to 127.0.0.1) without ufw-docker | — | **owner** (outward-facing): drop the stale allows; ufw-docker before ever publishing a port on 0.0.0.0 |
| No LLMNR, no multicast DNS in resolved | [O/etc/systemd/resolved.conf.d/10-disable-multicast.conf](https://github.com/basecamp/omarchy/blob/189b42eb485051948344881d3a8b99737aee165b/etc/systemd/resolved.conf.d/10-disable-multicast.conf) | Both on, 5355 and 5353 listening on all interfaces; avahi off, nothing uses `.local` | — | **ported** (`resolved`) |
| DNS provider switch (Cloudflare/Google/DHCP/custom) | [O/bin/omarchy-dns](https://github.com/basecamp/omarchy/blob/189b42eb485051948344881d3a8b99737aee165b/bin/omarchy-dns) | DNS is set by hand; FallbackDNS has `8.2.2.2`, which is not a Google or Cloudflare resolver | — | **owner** (outward-facing): see security list |
| faillock `deny=10`, `unlock_time=120` | [O/etc/security/faillock.conf](https://github.com/basecamp/omarchy/blob/189b42eb485051948344881d3a8b99737aee165b/etc/security/faillock.conf), [O/install/config/increase-lockout-limit.sh](https://github.com/basecamp/omarchy/blob/189b42eb485051948344881d3a8b99737aee165b/install/config/increase-lockout-limit.sh) | Arch defaults (3, 600 s); a polkit cancel counts as a failure (PLAN-kuwai) | proposed in PLAN-kuwai | **owner**: comfort, not hardening (it allows more guesses) |
| sudo: `passwd_tries=10`, `timestamp_timeout=10`, no lecture; boot-time removal of temporary NOPASSWD grants | [O/etc/sudoers.d/](https://github.com/basecamp/omarchy/tree/189b42eb485051948344881d3a8b99737aee165b/etc/sudoers.d), [O/etc/tmpfiles.d/omarchy-nopasswd-sudo.conf](https://github.com/basecamp/omarchy/blob/189b42eb485051948344881d3a8b99737aee165b/etc/tmpfiles.d/omarchy-nopasswd-sudo.conf) | Convenience; kuwai grants no NOPASSWD | — | **not for us** |
| Lock screen PAM, FIDO2 | [O/bin/omarchy-apply-lock](https://github.com/basecamp/omarchy/blob/189b42eb485051948344881d3a8b99737aee165b/bin/omarchy-apply-lock) | No FIDO key or fingerprint reader seen | kuwai lock uses PAM `hyprlock` (system-auth, faillock) | **have** |
| sshd hardening helper | [O/bin/omarchy-setup-security-sshd](https://github.com/basecamp/omarchy/blob/189b42eb485051948344881d3a8b99737aee165b/bin/omarchy-setup-security-sshd) | sshd disabled | — | **not for us** |
| LUKS (installer default), TPM PCR policy | [O/install/provisioning/luks-rekey.sh](https://github.com/basecamp/omarchy/blob/189b42eb485051948344881d3a8b99737aee165b/install/provisioning/luks-rekey.sh) | **No disk encryption**, Secure Boot off | — | **owner**: the largest risk on the list (below) |
| Root helpers resolve only trusted `PATH`, staged root writes (`install_root_file`, `safe_stage_path`) | [O/bin/omarchy-dns](https://github.com/basecamp/omarchy/blob/189b42eb485051948344881d3a8b99737aee165b/bin/omarchy-dns), [O/bin/omarchy-hibernation-setup](https://github.com/basecamp/omarchy/blob/189b42eb485051948344881d3a8b99737aee165b/bin/omarchy-hibernation-setup) | Pattern | `system/release.sh` installs only from root's verified release copy; `kuwai-sleep-stats` pins `PATH` | **have** |

## What this branch adds

`system/tune/install` (root, from root's checked release copy like `system/install`
and `system/plymouth/install`; `--dry-run`, `--list`, `--only`, `--skip`, `--undo`,
`--root DIR`). Every file it installs is root-owned, lives in `system/tune/` beside
it, and is recorded with its checksum in `/var/lib/kuwai/tune/installed`, so `--undo`
removes only what is still kuwai's and names what was changed since. Parts that need
software the machine lacks are skipped and said so. Nothing it installs reads a file
the user can write.

| Part | Installs | Takes effect | Needs |
| --- | --- | --- | --- |
| `sysctl` | `/etc/sysctl.d/90-kuwai-power.conf` | at once (`systemd-sysctl`) | root |
| `thp` | `/etc/tmpfiles.d/kuwai-thp.conf` | at once (`systemd-tmpfiles --boot`) | root |
| `zram` | `/etc/systemd/zram-generator.conf.d/90-kuwai.conf` | next boot | root, reboot |
| `oomd` | `/etc/systemd/oomd.conf.d/10-kuwai.conf`, `/etc/systemd/user/app.slice.d/10-kuwai-oomd.conf`; enables systemd-oomd | at once; the user manager after `systemctl --user daemon-reload` | root, owner's say |
| `logind` | `/etc/systemd/logind.conf.d/20-kuwai-inhibit-delay.conf` | at once (`systemctl reload systemd-logind`, which doesn't end the session) | root |
| `resolved` | `/etc/systemd/resolved.conf.d/10-kuwai-no-llmnr.conf` | at once | root |
| `initramfs` | `/etc/mkinitcpio.conf.d/90-kuwai-kms.conf`; runs `mkinitcpio -P` | next boot | root, reboot |
| `wait-online` | masks `NetworkManager-wait-online.service` | next boot | root |
| `sleep-stats` | `/usr/lib/systemd/system-sleep/kuwai-sleep-stats` | next sleep | root |

`hypr/kuwai/resilience.lua`: `critical_action = "hibernate"` now runs
`systemctl hibernate || systemctl suspend`, so choosing hibernate can never leave a
laptop at 3 % awake because hibernation was refused, and the warnings say which will
happen. The default stays `suspend`. To choose it, in `~/.config/hypr/user.lua`:
`require("kuwai.core").battery.critical_action = "hibernate"`.

Tests: `tests/system/test_tune_install.py` (fake root: files, modes, manifest, list,
skip, only/skip, dry run, undo with an edited file, links refused; the kms drop-in
against fake PCI trees, including this laptop's; the sleep hook against fake sysfs:
deep on battery, s2idle residency, charger, short nap, hibernate, history cap, a
linked state folder, no battery; every drop-in parses), `tests/hypr/test_battery_critical.lua`.

No migration: kuwai's migrations run as the user inside its own folders and never as
root (`migrations/README.md`), and these files are root's.

### Apply (the coordinator, with the owner)

```sh
/usr/local/lib/kuwai/current/system/tune/install --list
/usr/local/lib/kuwai/current/system/tune/install --dry-run
sudo /usr/local/lib/kuwai/current/system/tune/install            # all parts
sudo /usr/local/lib/kuwai/current/system/tune/install --skip oomd # without oomd
systemctl --user daemon-reload                                   # oomd's app.slice rule, now
lsinitcpio -a /boot/initramfs-linux-zen.img | head                # after: smaller, no nouveau
```

Then reboot once (zram, the boot image, wait-online). `--undo` (with `--only` to pick)
takes any of it back.

## Findings beyond Omarchy

1. **The NVIDIA HDMI audio function keeps the dGPU awake.** `snd_hda_intel
   power_save=0 power_save_controller=N` applies to both HDA controllers, so
   01:00.1 (NVIDIA HDMI audio) never runtime-suspends, and a GPU whose audio function
   is awake can't enter D3cold. Docked it doesn't matter (DP-3 needs NVIDIA), but
   undocked this alone can hold the RTX 4050 at P8 (3.4 W measured docked) for the
   whole battery. The setting was most likely added to stop pops on the analogue
   jack (BOYA mic) or the USB DAC. Fix, once the undocked measurement confirms it:
   drop `/etc/modprobe.d/audio-powersave.conf` and keep the PCH codec awake from
   WirePlumber instead (`session.suspend-timeout-seconds = 0` on the PCH ALSA node
   only), which leaves the NVIDIA function free to sleep. Root + the owner's ears.
2. **`platform_profile` is `max-power` on AC**, and auto-cpufreq's config sets no
   profile for battery. If the firmware doesn't drop it on unplug, the laptop runs
   its highest power limits on battery. auto-cpufreq 3.x takes `platform_profile =`
   per section (`low-power` or `balanced` on battery). Measure on battery first (plan).
3. **`nvidia-powerd` runs on a laptop that is undocked half the time.** Dynamic
   Boost only matters on AC under load. Test whether NVIDIA reaches D3cold with it
   stopped.
4. **The boot image is 220 MB** (above). The `initramfs` part removes nouveau's half.
   The other half is nvidia-open's GSP firmware (104 MB), there because `nvidia` is
   early-loaded. The panel is on Intel, so nvidia could load from `/` instead, but then
   the greeter can start before NVIDIA exists (Omarchy's `wait-drm` drop-in is the
   guard) and the external monitor stays black until it does. Not ported; measure the
   ported half first.
5. **The journal keeps 1.5 days.** `IPv6: MLD: clamping QRV from 1 to 2!` every 6 s
   (the router's MLD queries) fills the 200 MB cap, so a bad resume from last week
   leaves no trace. Fix at the router (QRV ≥ 2), or raise `SystemMaxUse`; the sleep
   history above no longer depends on the journal.
6. **auto-cpufreq waits for the network** (`After=network-online.target`), which is
   what put wait-online on the boot's critical path. Masking wait-online removes the
   wait; the ordering is upstream's.
7. **GRUB waits 20 s with a menu** (`GRUB_TIMEOUT=20`, most of the 16.9 s "loader").
   With Windows beside it the menu is the owner's; 3–5 s keeps the choice.

## Hibernation on this machine

Not ready, and not something to script blind:

- **Space.** Hibernation writes RAM into swap. RAM is 23 GiB; the only disk swap is
  the 14.2 GiB partition, which already holds 5.6 GiB, and `/` has 29 GB free, so a
  RAM-sized swapfile there would leave 6 GB. The kernel aims for an image of
  `image_size` (9.8 GB) and can shrink further only by swapping, so with today's
  usage a hibernate is likely to be refused or fail. `systemctl hibernate` on this
  machine now says why (logind checks the swap).
- **Where it could go.** Grow the swap partition (shrink a Windows NTFS volume or
  `/home/.../Projects` (54 GB free)), or a ≥ 24 GiB swapfile on the Projects ext4.
  Keep zram first (priority 100) and the disk swap last.
- **Resume.** The initramfs is systemd-based and the machine boots UEFI, so no
  `resume` hook is needed: systemd records the hibernation location in an EFI
  variable when it hibernates and resumes from it. `resume=UUID=…` (and
  `resume_offset=` for a swapfile) on the GRUB line is the belt-and-braces version.
- **NVIDIA.** `PreserveVideoMemoryAllocations=1` with `TemporaryFilePath=/var/tmp`
  saves VRAM to `/var/tmp` (on `/`): it needs free space for the VRAM in use (3.5 GB
  now). Test a hibernate with something on the GPU.
- **Then.** `critical_action = "hibernate"` in user.lua, and, if the overnight drain
  of deep sleep is too high, `HibernateDelaySec=` with `suspend-then-hibernate`.

Exact steps, once space is decided (owner, root):

```sh
uuid=$(blkid -s UUID -o value /dev/nvme1n1p7)                 # the UUID fstab names
sudo swapoff /dev/nvme1n1p7                                    # then grow the partition
sudo mkswap -U "$uuid" /dev/nvme1n1p7                          # same UUID, new size
sudo swapon /dev/nvme1n1p7
busctl call org.freedesktop.login1 /org/freedesktop/login1 org.freedesktop.login1.Manager CanHibernate   # "yes"
systemctl hibernate                                            # with work open; check it comes back
```

## Security, ranked by risk on this machine

1. **No disk encryption, Secure Boot off.** A lost or stolen laptop gives its disk
   to whoever holds it: home, SSH keys, browser sessions, agent tokens. Omarchy
   installs onto LUKS by default. Fixing it is a reinstall or an in-place
   `cryptsetup reencrypt` of `/` and the home partitions with a tested backup,
   then Secure Boot with signed kernels (sbctl). Owner's project; nothing to apply.
2. **`docker` group membership is root.** Anything running as the user can start a
   privileged container and own the machine without a password. Use rootless Docker
   or drop the group and `sudo docker` when needed. (`libvirt` is similar, less so.)
3. **Stale firewall openings.** ufw allows 22, 80 and 443 in with nothing listening;
   the day a dev server binds 0.0.0.0 (or sshd is started), it is on every network
   the laptop joins. Docker-published ports bypass ufw entirely (Omarchy installs
   ufw-docker). Outward-facing, owner:
   `sudo ufw delete allow 22; sudo ufw delete limit 22/tcp; sudo ufw delete allow 80/tcp; sudo ufw delete allow 443/tcp`
   (check `sudo ufw status numbered` first; keep 1714:1764 for KDE Connect only if used).
4. **LLMNR and mDNS answering on every network.** Ported (`resolved`).
5. **`FallbackDNS=1.0.0.1 8.2.2.2`.** `8.2.2.2` is no public resolver kuwai knows of
   (Google's second is `8.8.4.4`, Level 3's `4.2.2.2`); if both main servers fail,
   lookups go to whoever operates it. Owner: `FallbackDNS=1.0.0.1 8.8.4.4` in
   `/etc/systemd/resolved.conf`, and consider `DNSOverTLS=opportunistic` (Omarchy
   doesn't; it's cheap with Cloudflare/Google).
6. **Kernel hardening Omarchy also leaves alone** (low risk, cheap): `kernel.kptr_restrict=1`,
   `dev.tty.ldisc_autoload=0`, `net.ipv4.conf.all.send_redirects=0`. Not ported:
   Omarchy doesn't set them, and none is a measured problem here.
7. **faillock at 3 tries / 10 min.** Stricter than Omarchy's 10 / 2 min; a cancelled
   polkit prompt counts. Comfort, not hardening: owner's call.

## Measurement plan: what only real use proves

Every command is read-only unless it says "owner". Write results to a dated note.

**Baseline before applying anything** (repeat after):

```sh
systemd-analyze; systemd-analyze critical-chain --no-pager | head -20
lsinitcpio -a /boot/initramfs-linux-zen.img | sed -n 1,8p; ls -la /boot/initramfs-linux-zen.img
cat /proc/swaps; sysctl vm.swappiness vm.dirty_bytes vm.stat_interval kernel.nmi_watchdog
cat /sys/kernel/mm/transparent_hugepage/enabled
```

**Boot time** (three cold boots each, before and after `system/tune/install`; pick
the GRUB entry at once so the menu wait doesn't count):

```sh
systemd-analyze | head -1                                    # firmware/loader/kernel/initrd/userspace
systemd-analyze blame --no-pager | head -15
journalctl -b -o short-monotonic | grep -m1 -E "Reached target.*Graphical"
```

Expect initrd and loader to drop with the smaller image, userspace by ~5 s.

**Suspend and resume time** (each sleep; the `sleep-stats` part also logs drain):

```sh
journalctl -b -k -o short-monotonic | grep -E "PM: suspend entry|PM: suspend exit|ACPI: PM: Waking|Restarting tasks"
journalctl -b -o short-monotonic -u systemd-suspend.service
cat /sys/power/suspend_stats/{success,fail,last_failed_dev,last_failed_step} 2>/dev/null
journalctl -b | grep -iE "NVRM|nvidia" | grep -iE "suspend|resume|fail|Xid"     # NVIDIA resume errors
```

Resume time = "PM: suspend exit" to the lock screen drawn (`kuwai lock --wait`
returns); try each case: undocked, docked to DP-3, with a GPU app open.

**Deep vs s2idle, overnight on battery** (owner switches the mode; one night each,
same apps open, lid closed, ≥ 6 h):

```sh
cat /sys/power/mem_sleep                                      # [deep] now
echo s2idle | sudo tee /sys/power/mem_sleep                   # owner, until reboot
column -t -s $'\t' /var/lib/kuwai/sleep-history.tsv | tail     # mode, seconds, battery_wh, pct_per_hour, watts, s0ix_pct
sudo cat /sys/kernel/debug/pmc_core/substate_residencies 2>/dev/null | head   # s2idle: did the package reach S0ix?
```

Keep deep unless s2idle shows S0ix residency above ~90 % and a lower `watts`. An HX
part on a desktop chipset often never reaches S0ix, which is why `deep` is set.

**Idle watts on battery, iGPU vs dGPU** (undocked, screen on at fixed brightness,
nothing running, 10 min settle, then 5 min of samples):

```sh
for i in $(seq 30); do cat /sys/class/power_supply/BAT1/power_now; sleep 10; done | awk '{s+=$1} END {printf "%.2f W\n", s/NR/1e6}'
cat /sys/bus/pci/devices/0000:01:00.{0,1}/power/runtime_status   # want: suspended suspended
cat /sys/bus/pci/devices/0000:01:00.0/power/runtime_suspended_time
cat /sys/firmware/acpi/platform_profile                          # on battery: is it still max-power?
```

Cases: (a) as is; (b) owner: `sudo systemctl stop nvidia-powerd`; (c) owner:
`echo 1 | sudo tee /sys/module/snd_hda_intel/parameters/power_save` (until reboot,
listen for pops); (d) owner: `supergfxctl -m Integrated` (logout; external port
dead); (e) owner: intel-lpmd installed and started. The first case where
`runtime_status` reads `suspended` for both functions tells which blocker it was.

**GPU A/B for the leak** (docked, a working day each; owner runs `kuwai gpu intel`,
logs out and in, and back with `kuwai gpu auto`):

```sh
pid=$(pgrep -x Hyprland); while :; do echo "$(date +%s) $(awk '/RssAnon|VmSwap/{s+=$2} END{print s}' /proc/$pid/status)"; sleep 600; done >> ~/hypr-mem-$(kuwai gpu 2>/dev/null | head -1 | tr ' ' _).log
nvidia-smi --query-gpu=pstate,power.draw,utilization.gpu --format=csv -l 60
hyprctl monitors -j | python3 -c 'import json,sys; [print(m["name"], m["refreshRate"]) for m in json.load(sys.stdin)]'
```

Compare kB/h (slope of the log), whether DP-3 holds 200 Hz while scrolling and
dragging (no stutter, `hyprctl -j monitors` unchanged), and NVIDIA's power draw.
Baseline from this session: 1,219,944 kB after 861,209 s of uptime (~5 MB/h).

**Memory after the ports** (a week):

```sh
cat /proc/swaps; free -h
cat /proc/pressure/memory                                       # some/full avg10 under a build
oomctl                                                          # oomd watching app.slice
journalctl -u systemd-oomd --since -7d                          # what it ended, if anything
```

## Attribution

Omarchy is Copyright (c) David Heinemeier Hansson, MIT licence. The
drop-ins in `system/tune/etc/` are adapted from the Omarchy files named in their first
lines; `kuwai-sleep-stats` and `90-kuwai-kms.conf` are rewritten from Omarchy's
`omarchy-sleep-stats` and `omarchy_hooks.conf`. `NOTICE.md` lists them.
