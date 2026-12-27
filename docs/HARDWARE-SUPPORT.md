# Hardware and installation evidence

Known problems of single machines and parts are in [Known hardware problems](HARDWARE.md). This page is about what was tried.

Updated 27 December 2026. The latest public release is 0.5.0. Dates below identify the code and machines behind each result. **Fixture** means the real decision code ran against simulated devices. **Rehearsal** means a private X11 display drew the panels with software rendering. Neither establishes real driver behavior. See the [15-minute checklist](HARDWARE-TESTING.md) to contribute a result.

| Machine or scenario | What passed | Evidence | Still needs a person |
| --- | --- | --- | --- |
| Intel-only laptop, 1366×768, no Bluetooth | Intel selected, laptop battery and Wi-Fi detected, no Bluetooth reported | mobile-intel fixture | Brightness keys and real radio |
| AMD laptop, 2560×1600 at 1.6× | AMD selected, 1600×1000 logical size, two touchpads counted | mobile-amd fixture | Fractional scaling, suspend and resume |
| AMD desktop, 1920×1080 | No laptop battery, internal backlight, trackpad, Wi-Fi or Bluetooth reported | desktop-amd fixture | External DDC and wired-only networking |
| AMD and NVIDIA | AMD on battery, NVIDIA for a connected dock on card 10 with DP-12, 3440×1440 | hybrid-amd and hybrid-dock fixtures | Physical dock, hotplug and GPU power use |
| Two AMD cards, 3840×2160 at 2× | Card with the panel first, 1920×1080 logical size | dual-amd fixture | Real 4K scaling and multi-GPU rendering |
| NVIDIA-only portrait | Rotation gives 1080×1920, no suggestion to switch to Intel | portrait-nvidia and lid fixtures | Rotated pointer mapping and refresh rate |
| Virtual GPU | Default rendering path at 1024×768 | vm fixture | Accelerated virtual graphics |
| Monitor removal and lid | A short reconnect cancels recovery. Losing the last real monitor while closed restores the panel and requests a lock. Virtual outputs cannot cancel it | [Lua lid scenarios](../tests/hypr/test_clamshell.lua) | Real suspend, wake, lock timing and docks |
| Charging and unplugging | Login and the automatic display policy read the same power sources. USB-C takes precedence over an offline barrel jack. Missing readings leave the mode unchanged | [Power transition tests](../tests/hypr/test_battery_display_policy.lua) | Real charger handoff and charge thresholds |
| Panel brightness | Maps panel connectors to backlights, rejects ambiguous mappings | [controller fixtures](../tests/test_brightness_rescan.py) | Multi-panel hardware, permission errors and DDC |
| Intel and NVIDIA laptop | Physical connector wiring and hybrid behavior on a Lenovo 83DV | [Earlier measurements](POWER-GPU.md) | Repeat on the next release and other laptops |

The [eight machine descriptions](../tests/hardware-profiles.json) drive [hardware tests](../tests/test_kuwai_hardware.py). They check the preview, logical geometry and Lua renderer choice. The desktop uses runtime services for actual controls. A missing service can also hide a control. The presence of a radio says nothing about pairing or connectivity.

## Panel checks

On 24 December, Welcome, Controls and both the AMD desktop and hybrid Power settings passed [isolated screen checks](design/REHEARSAL.md#screens-for-hardware-testing) at 1366×768, 3440×1440, 1080×1920, 3840×2160 at 2× and 2560×1600 at 1.6×. The gate verified all 20 physical frame sizes and the panel crops in logical coordinates.

At 1920×1080 the same four scenes, light Welcome and an external brightness error passed at 100%, 120% and 200% text. The brightness warning originally ended in an ellipsis at 200% and now wraps. These 18 checks cover rendering and geometry. They do not test keyboard input or actual monitor events.

## Install and recovery

The [0.5.0 release notes](../CHANGELOG.md#050--2026-12-26) describe fixes for a missing package, Bluetooth, installer questions and a failed locked start. The [Arch virtual machine](BOOT.md#what-was-proven-and-what-wasnt) exercised real systemd, greetd, PAM and the keyring. Its lock appeared 10–16 seconds after the kernel started. It also tested a power cut during a locked start. These results say nothing about physical monitor wake or the latest installer changes.

The development branch adds interrupted installation, update and undo scenarios to the [VM lab](BOOT.md#in-a-virtual-machine). A scenario in the lab is a way to run a test. It does not establish that a new signed release passed it.

### Earlier measurements

| Scenario | Evidence and boundary |
| --- | --- |
| Signed Arch install | The earlier fresh container installed v0.2.1 in 19.5 s with packages present. An offline KVM guest with a local release source took 18.6 s to install and reached shell load at 31.4 s. The system copy used a test root. These times exclude package downloads. |
| Preview and reinstall | Offline Arch sandbox, local signed v0.2.1, candidate wrapper. Preview left desktop files and test root untouched. Reinstall matched file hashes, modes and links. Shell and greeter loaded offscreen. |
| Existing desktop and uninstall | Adding a pre-existing mpv config exposed a v0.2.1 failure. Its uninstaller left an include and two files. The candidate uninstaller restored the same fixture, including its file modes, an unrelated Hyprland entry, a relative link and a masked unit. Checkout, receipts, preferences and cache are deliberately retained. |
| Interrupted setup | A private 8 MiB cache filled during a real Git transfer. No system copy was made. Package failure, a failed config copy and an unreadable or old Hyprland version use [installer fixtures](../tests/install/test_lifecycle.py). |
| Upgrade | A container upgraded v0.2.0 to v0.2.1 with a rollback ref. [Disposable repositories](../tests/recovery/test_release_refs.py) cover loss of connection after release discovery and automatic recovery from a failed migration or shell startup. The shell restart is simulated. |
| Overlay | [Earlier VM trial](OMARCHY.md#what-stage-1-showed-2026-11-30) used 4.6.0rc1, and 4.6.2 config files passed `Hyprland --verify-config` in a closed sandbox. The 4.5.0 image shipped an older compositor. Stock live login and recovery on 4.6.2 still need a VM trial. |

In these historical comparisons, “candidate” means the checkout under test on that date. The signed v0.2.1 timings apply only to v0.2.1. A new signed release still needs a fresh install, real system authorization, login, a failed upgrade, and uninstall on an independent machine.

### Reproduce the uninstall comparison

In a trusted checkout with the signed tag available locally and a rootless container engine that provides the Docker CLI, run the two checks separately. They use the same fixture in separate disposable Arch containers. The first command should fail on the mpv file diff for v0.2.1. The second changes only which uninstaller runs, using the current checkout’s committed HEAD.

```sh
bin/kuwai-cleanroom --release v0.2.1
bin/kuwai-cleanroom --release v0.2.1 --candidate-uninstall
```

On 23 December both runs verified the tag, left the desktop untouched during preview, loaded the shell and greeter offscreen, and reproduced the same user files on reinstall. The v0.2.1 uninstaller changed the content of `mpv.conf` and left `kuwai-profiles.conf` and `scripts/kuwai-profile.lua`. The candidate restored the original desktop with zero differences in contents, modes and link targets. The separate login entry undo removed both files in the simulated system root.

The candidate run counted 2,137 additions and no removals before excluding the stable checkout, recovery and settings state, and the two opt-out choices in `collect.conf`. The comparison omits the temporary source repository, test system root, user cache and empty directories. Installed packages stay in the disposable container until it exits. The test does not establish whole-machine rollback.

The 24 December offline replay used a local v0.2.1 tag, a temporary home and a simulated system root in bubblewrap. The signed install took 11.32 s and reinstall took 3.36 s with dependencies present. The uninstaller from `9a97eb52` restored all seeded paths. The 2,128 additions and zero removals before filtering came from retained checkout, state and preference files.

## Timing the installer

The first two-run comparison was inconclusive. The original install took 10.85 s and the changed one 12.06 s, then changing the order produced first installs of 25 and 57 s under load. A repeat used separate fresh homes, no network or session bus, identical base trees, the same installed dependencies and a wallpaper already present. Only the installer, home linker and receipt helper varied. The "Before" column is the installer before the batching changes (parent of `eeb1934e`); "Candidate" is the updated installer (`fadb8934`). Each trial immediately repeated the install in the same home.

| Local checkout, four trials per version | Before | Candidate |
| --- | --- | --- |
| First install, elapsed seconds | 15.69, 19.61, 18.99, 12.61 | 6.54, 8.56, 4.45, 5.72 |
| Median elapsed, first install | 17.34 s | 6.13 s |
| Median user + system CPU, first install | 14.01 s | 5.40 s |
| Median elapsed, reinstall | 2.91 s | 1.30 s |

The order was candidate, baseline, baseline, candidate, baseline, candidate, candidate, baseline. The slowdown did not reproduce. The new code batches service records and links and avoids starting Python separately for every home file. These are local checkout timings on one busy machine. The signed path also fetches and verifies a tag, and may need packages and authorization.

On 24 December the same sequence with the installer from `9a97eb52` confirmed the direction after the linked-preference changes. The four baseline installs took 12.454, 14.102, 8.504 and 16.366 s. The candidate took 3.351, 3.286, 4.889 and 5.993 s. Median elapsed time fell from 13.28 to 4.12 s, median CPU time from 10.83 to 3.67 s, and median reinstall time from 1.70 to 0.87 s. Compare within a run because machine load varied.
