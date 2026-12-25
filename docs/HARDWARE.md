# Known hardware problems

What kuwai looks for, why, and what it leaves alone. The rules are one file, [known-hardware.json](../lib/known-hardware.json): 25 rules, of which 3 were tried by us and 22 only give advice. The page for people is [Your hardware](manual/hardware.md). Checked on 25 December 2026 against Arch's packages of that day and Linux 7.3.

## How it works

- A rule is: what to look for, what was found in plain words, then a package, one part of `kuwai system tune`, or advice. No rule runs a command.
- Looking is reading files under `/sys`, `/proc` and `/etc`, and the package list. It needs no password, wakes no sleeping graphics card and changes nothing.
- **When you install.** The full installer adds the packages of a rule we tried to its one package step, and shows every other finding as advice. The usual setup only shows them.
- **Afterwards.** `kuwai doctor` and `kuwai doctor --hardware` look again each time. After `kuwai update-self` kuwai names what shows now, since a new release can bring new rules. Nothing is applied by itself.
- **With a password.** Settings go through `kuwai system tune`: it lists them, shows them first and takes them back. Root reads only its own checked copy of kuwai, never a file your account can change.
- **Tried by us** means it ran on kuwai's own laptop, an Intel and NVIDIA one with 24 GB. Every other rule says "Reported by others, not tested by us." and cannot change anything.
- A new rule needs a source, a machine that fits and one that only looks alike in [the tests](../tests/test_known_hardware.py), and a row here.

## The rules

| Rule | How it is found | What helps | Source | Risk | How to undo it | Tried by us |
| --- | --- | --- | --- | --- | --- | --- |
| `low-memory` | Less than 9 GiB of memory and no swap of any kind | Install `zram-generator`. Then `kuwai system tune --only zram` | [Arch wiki](https://wiki.archlinux.org/title/Zram), [Omarchy](https://github.com/basecamp/omarchy/blob/quattro/install/hardware/low-memory.sh) | Low. A little processor time | kuwai system tune --only zram --undo, then restart | Yes |
| `nvidia-driver` | NVIDIA display device `10de:1e00` or newer (Turing), driver isn't `nvidia` or `vfio-pci`, no open NVIDIA package | Install `nvidia-open-dkms`, `nvidia-utils`, the kernel headers | [Arch wiki](https://wiki.archlinux.org/title/NVIDIA), [Arch news](https://archlinux.org/news/nvidia-590-driver-drops-pascal-support-main-packages-switch-to-open-kernel-modules/) | Medium. A driver built for each kernel; a failed build leaves the basic driver switched off | sudo pacman -Rns nvidia-open-dkms nvidia-utils, then restart | Yes |
| `nvidia-idle` | Laptop with an Intel or AMD card beside NVIDIA, and the driver itself says `Runtime D3 status: Disabled` | `kuwai system tune --only nvidia-rtd3` | [NVIDIA](https://github.com/NVIDIA/open-gpu-kernel-modules/issues/1507), [NVIDIA](https://download.nvidia.com/XFree86/Linux-x86_64/620.85.02/README/dynamicpowermanagement.html) | Medium. Rebuilds the boot image and restarts the driver once at boot | kuwai system tune --only nvidia-rtd3 --undo, then restart | Yes |
| `nvidia-older` | NVIDIA display device `10de:1340` to `10de:1dff` (Maxwell to Volta), driver isn't `nvidia` | For games, NVIDIA's older driver is in the AUR: kuwai pkg install nvidia-580xx-dkms | [Arch news](https://archlinux.org/news/nvidia-590-driver-drops-pascal-support-main-packages-switch-to-open-kernel-modules/), [Arch wiki](https://wiki.archlinux.org/title/NVIDIA) | Medium. Built from the AUR for each kernel | Remove nvidia-580xx-dkms and nvidia-580xx-utils, then restart | No |
| `video-older-intel` | Intel display device and an Intel processor from Sandy Bridge to Haswell, Bay Trail or Braswell | Install `libva-intel-driver` | [Arch wiki](https://wiki.archlinux.org/title/Hardware_video_acceleration), [Intel](https://github.com/intel/media-driver#supported-platforms), [kernel source](https://github.com/torvalds/linux/blob/master/arch/x86/include/asm/intel-family.h) | Low | sudo pacman -Rns libva-intel-driver | No |
| `sound-firmware` | Intel sound device of class `0401` or `040380` (the kernel's own test for a sound processor), not run by `snd_hda_intel`, `sof-firmware` missing | Install `sof-firmware` | [Arch wiki](https://wiki.archlinux.org/title/Advanced_Linux_Sound_Architecture), [kernel source](https://github.com/torvalds/linux/blob/master/sound/hda/core/intel-dsp-config.c), [Omarchy](https://github.com/basecamp/omarchy/blob/quattro/install/hardware/intel/sof-firmware.sh) | Low. Files only | sudo pacman -Rns sof-firmware | No |
| `camera-intel` | A device run by `intel-ipu6`, `pipewire-libcamera` missing | Install `pipewire-libcamera` | [Fedora](https://fedoraproject.org/wiki/Changes/IPU6_Camera_support), [Arch wiki](https://wiki.archlinux.org/title/Libcamera) | Low. Some USB cameras may stay powered on and use battery | sudo pacman -Rns pipewire-libcamera | No |
| `camera-mac` | PCI `14e4:1570` without the `facetimehd` driver | A driver made by volunteers is in the AUR: kuwai pkg install facetimehd-dkms. Hibernating can hang while it is loaded | [Arch wiki](https://wiki.archlinux.org/title/Mac/Troubleshooting), [Omarchy](https://github.com/basecamp/omarchy/blob/quattro/install/hardware/apple/fix-facetimehd.sh) | Medium. Hibernation can hang | Remove facetimehd-dkms | No |
| `wifi-broadcom` | PCI `14e4:43a0` (BCM4360) or `14e4:4331` (BCM4331) with no network interface | Install `broadcom-wl-dkms`, the kernel headers | [Arch wiki](https://wiki.archlinux.org/title/Broadcom_wireless), [Omarchy](https://github.com/basecamp/omarchy/blob/quattro/install/hardware/fix-bcm43xx.sh) | Medium. Old closed driver, turns off the `tg3` network driver, can crash on 11th generation Intel and newer | sudo pacman -Rns broadcom-wl-dkms, then restart | No |
| `wifi-marvell` | PCI `11ab:2b38`, `11ab:2b42` or `1b4b:2b42`, `linux-firmware-marvell` missing | Install `linux-firmware-marvell` | [Arch package](https://archlinux.org/packages/core/any/linux-firmware-marvell/), [Omarchy](https://github.com/basecamp/omarchy/blob/quattro/install/hardware/surface.sh) | Low. Files only | sudo pacman -Rns linux-firmware-marvell | No |
| `wifi-region` | Wi-Fi not run by `iwlwifi` (Intel cards set their own country), kernel country is `00`, none written down | In /etc/conf.d/wireless-regdom, take the # away in front of your country, then restart. Choose the country you are in: the law sets the limits | [Arch wiki](https://wiki.archlinux.org/title/Network_configuration/Wireless), [Omarchy](https://github.com/basecamp/omarchy/blob/quattro/install/hardware/set-wireless-regdom.sh) | Low. The wrong country can break local law | Put the # back | No |
| `wifi-mac-password` | Made by Apple, `brcmfmac` loaded with nothing switched off | If that happens, add brcmfmac.feature_disable=0x82000 to the start-up options | [Arch wiki](https://wiki.archlinux.org/title/Broadcom_wireless), [Omarchy](https://github.com/basecamp/omarchy/blob/quattro/install/hardware/apple/fix-brcmfmac-supplicant.sh) | Low | Take the start-up option out again | No |
| `wifi-mediatek-slow` | `mt7921e` loaded (MT7921, MT7922) with power saving on its PCI link | If that happens, add mt7921e.disable_aspm=1 to the start-up options. The battery empties a little sooner | [Arch wiki](https://wiki.archlinux.org/title/Network_configuration/Wireless) | Low. More battery | Take the start-up option out again | No |
| `wifi-intel-7` | PCI `8086:272b` (BE200) or `8086:e440` (BE211) with Wi-Fi 7 on | If that happens, add iwlwifi.disable_11be=1 to the start-up options. It then uses Wi-Fi 6 | [Omarchy](https://github.com/basecamp/omarchy/blob/quattro/install/hardware/intel/fix-wifi7-eht.sh) | Low. No Wi-Fi 7 | Take the start-up option out again | No |
| `bluetooth-mediatek` | PCI `14c3:7925` or `14c3:0717`, and no Bluetooth adapter | Shut down instead of restarting, take the power away for a minute, then start again | [Omarchy](https://github.com/basecamp/omarchy/blob/quattro/install/hardware/fix-mt7925-bluetooth.sh), [Arch forum](https://bbs.archlinux.org/viewtopic.php?id=306366) | None | Nothing is changed | No |
| `touchpad-synaptics` | An input device named `SynPS/2 Synaptics TouchPad` | If scrolling with two fingers is unreliable, try psmouse.synaptics_intertouch=1 in the start-up options. Take it out if the touchpad stops after sleep | [kernel source](https://github.com/torvalds/linux/blob/master/drivers/input/mouse/synaptics.c), [Arch wiki](https://wiki.archlinux.org/title/Lenovo_ThinkPad_X1_Carbon_(Gen_6)), [Arch wiki](https://wiki.archlinux.org/title/Touchpad_Synaptics) | Medium. The touchpad can stop after sleep | Take the start-up option out again | No |
| `keyboard-apple` | A keyboard run by `hid_apple` that isn't on the kernel's list of look-alikes, with the media keys first | To turn that round, add hid_apple.fnmode=2 to the start-up options | [Arch wiki](https://wiki.archlinux.org/title/Apple_Keyboard), [kernel source](https://github.com/torvalds/linux/blob/master/drivers/hid/hid-apple.c) | None | Take the start-up option out again | No |
| `screen-brightness` | Laptop whose built-in screen is connected, and no backlight device | If acpi_backlight or nomodeset is in the start-up options, take it out. If not, try acpi_backlight=native | [Arch wiki](https://wiki.archlinux.org/title/Backlight) | Low | Take the start-up option out again | No |
| `screen-asus-b9406` | ASUS, product name has `B9406`, run by `xe` | Add xe.enable_panel_replay=0 xe.enable_dpcd_backlight=1 to the start-up options | [Omarchy](https://github.com/basecamp/omarchy/blob/quattro/install/hardware/asus/fix-asus-ptl-b9406-display.sh), [Omarchy](https://github.com/basecamp/omarchy/blob/quattro/install/hardware/asus/fix-asus-ptl-display-backlight.sh) | Low. A little more battery | Take the start-up options out again | No |
| `screen-asus-ux5406aa` | ASUS, product name has `UX5406AA`, run by `xe` | Add xe.enable_dpcd_backlight=1 to the start-up options | [Omarchy](https://github.com/basecamp/omarchy/blob/quattro/install/hardware/asus/fix-asus-ptl-display-backlight.sh) | Low | Take the start-up option out again | No |
| `sleep-hp-zbook` | HP, product name has `ZBook Ultra G3a 16` | Look for a newer BIOS first (kuwai firmware). If it still freezes, iommu.passthrough=1 in the start-up options helps, but built-in devices are then less separated from memory | [Omarchy](https://github.com/basecamp/omarchy/blob/quattro/install/hardware/hp/fix-hp-zbook-ultra-g3a-sleep.sh) | Medium. Built-in devices are less separated from memory | Take the start-up option out again | No |
| `dock-displaylink` | USB maker `17e9`, `evdi` not loaded | Read about it first: https://wiki.archlinux.org/title/DisplayLink. The driver is in the AUR: kuwai pkg install evdi-dkms displaylink | [Arch wiki](https://wiki.archlinux.org/title/DisplayLink) | Medium. Built from the AUR, closed program | Remove displaylink and evdi-dkms | No |
| `surface` | Microsoft, product name starts with `Surface`, no `linux-surface` kernel | See what works on your model: https://github.com/linux-surface/linux-surface/wiki/Supported-Devices-and-Features | [linux-surface](https://github.com/linux-surface/linux-surface) | Depends on the kernel you choose | Nothing is changed | No |
| `mac-t2` | PCI `106b:1801` or `106b:1802`, no `linux-t2` kernel | Follow https://wiki.t2linux.org before you rely on it. Wi-Fi also needs files from macOS, so don't erase macOS first | [t2linux](https://wiki.t2linux.org/guides/postinstall/), [Omarchy](https://github.com/basecamp/omarchy/blob/quattro/install/hardware/apple/fix-t2.sh) | High. Another kernel and boot settings | Nothing is changed | No |
| `asus-rog` | ASUS, product family has `ROG`, `asusctl` missing | Install `asusctl` | [Arch wiki](https://wiki.archlinux.org/title/Asusctl), [Omarchy](https://github.com/basecamp/omarchy/blob/quattro/install/hardware/asus-rog.sh) | Low | sudo pacman -Rns asusctl | No |

`low-memory` was tried with 24 GB, never on a machine with 8 GB or less. Arch turns on [zswap](https://wiki.archlinux.org/title/Zram) by default, and it catches part of what compressed memory would take. The help is smaller than it could be.

## Already covered in kuwai

| What | Where |
| --- | --- |
| Processor microcode, graphics drivers, fingerprint reader, power profiles, Wi-Fi country, monitor brightness | The full installer |
| Video decoding on Intel from Broadwell on, AMD and NVIDIA | `kuwai doctor` |
| Battery charge limit | The Power panel and the battery view, where the kernel offers one: [see below](#battery-charge-limit) |
| Scale, 120 Hz and faster, HDR | kuwai's display settings, not these rules |
| Lid and docks | kuwai's own lid rules |

## Battery charge limit

kuwai shows the switch only when the kernel offers a limit it can change, and reads it back after every change. Only the first row was tried by us. The others follow the sources and are tested with a copy of the kernel's files.

| Laptop | What the kernel offers | Worth knowing | Source |
| --- | --- | --- | --- |
| Lenovo with conservation mode | On or off | Stops at 60 or 80%, depending on the model. Linux can't read which | [TLP](https://linrunner.de/tlp/settings/bc-vendors.html) |
| Lenovo when conservation mode is gone from the kernel | The `Long_Life` charge type | The same. kuwai then shows no number | [kernel](https://github.com/torvalds/linux/blob/master/drivers/platform/x86/lenovo/ideapad-laptop.c) |
| ThinkPad | Start and stop, for each of two batteries | Stop must not be below start | [kernel](https://github.com/torvalds/linux/blob/master/drivers/platform/x86/lenovo/thinkpad_acpi.c) |
| ASUS | Stop | Forgotten at power-on and after hibernation. The kernel can't ask the laptop, so it repeats what was set. Some models ignore all values but 40, 60 and 80 | [Arch wiki](https://wiki.archlinux.org/title/Laptop/ASUS#Battery_charge_threshold), [TLP](https://linrunner.de/tlp/settings/bc-vendors.html) |
| LG gram | Stop, 80 or 100 only | Forgotten when Linux starts | [kernel](https://github.com/torvalds/linux/blob/master/Documentation/admin-guide/laptops/lg-laptop.rst) |
| Dell | Start and stop, used only in the `Custom` charge type | Turning it off sets `Standard`. A BIOS admin password blocks it | [kernel](https://github.com/torvalds/linux/blob/master/drivers/platform/x86/dell/dell-laptop.c), [TLP](https://linrunner.de/tlp/settings/bc-vendors.html) |
| Huawei MateBook | Start and stop | 0 and 100 mean off | [kernel](https://github.com/torvalds/linux/blob/master/drivers/platform/x86/huawei-wmi.c) |
| System76 with open firmware | Start and stop | Forgotten when the charger is pulled while it is off | [TLP](https://linrunner.de/tlp/settings/bc-vendors.html) |
| Samsung Galaxy Book | Stop | 80 also suits Samsung's own Windows app | [kernel](https://github.com/torvalds/linux/blob/master/Documentation/admin-guide/laptops/samsung-galaxybook.rst) |
| Toshiba, Dynabook | Stop, 80 or 100 only | Kept, also without the battery | [TLP](https://linrunner.de/tlp/settings/bc-vendors.html) |
| MSI | Stop. The firmware picks the start | Only some models | [TLP](https://linrunner.de/tlp/settings/bc-vendors.html) |
| Framework | Stop, and start on some | Off in the kernel unless a start-up option asks for it, and newer firmware broke it. Then kuwai shows no switch | [TLP](https://linrunner.de/tlp/settings/bc-vendors.html) |

kuwai sets stop 80 and start 70, the pair [UPower](https://gitlab.freedesktop.org/upower/upower) ships for every laptop. Off is 100 and 0. A start left at 70 would keep a battery at 80% from filling up.

If UPower's own limit was turned on in another desktop, UPower sets it again when it starts.

## Left out, and why

| What | Why |
| --- | --- |
| NVIDIA and sleep | The open driver saves the card's memory by itself, says [NVIDIA](https://download.nvidia.com/XFree86/Linux-x86_64/620.85.02/README/powermanagement.html), and [Arch](https://wiki.archlinux.org/title/NVIDIA/Tips_and_tricks#Preserve_video_memory_after_suspend) leaves the old services off since driver 595. kuwai's installer no longer turns them on |
| Sleep mode, `s2idle` or `deep` | The kernel follows the firmware. The wrong one can stop a laptop from waking up |
| Sound profiles (`alsa-ucm-conf`) | Every Arch system with sound has them: `alsa-lib` needs the package |
| Bass speakers of the Lenovo Yoga Pro 7 14IAH10 | [In the kernel](https://github.com/torvalds/linux/blob/master/sound/hda/codecs/realtek/alc269.c) |
| Apple-style keyboards such as Keychron | The kernel knows them by name and gives F1 to F12 first |
| Motorcomm YT6801 network, keyboards of 2015 to 2017 MacBooks | Drivers are in the kernel Arch ships (`dwmac_motorcomm`, `applespi`) |
| Framework laptops | Firmware updates come through `kuwai firmware`. The remaining reports are about single modules |
| ThinkPads | Only the touchpad has a rule. We found no other problem with a source |
| Dell XPS touchpad that vibrates | The driver package is Omarchy's own, not Arch's |
| AMD screens that freeze for a moment | The [option that helps](https://wiki.archlinux.org/title/AMDGPU) turns off a power saving of every AMD laptop, and nothing shows which ones need it |
| Realtek Wi-Fi drops (`rtw89`) | The reports are from 2023 and about a driver outside the kernel |
| Audio volume on ASUS ROG and Framework 13 | Depends on the sound profile a person chose |
| Intel IPU7 cameras, Elgato Cam Link | Need packages Arch doesn't have, or a virtual camera |
| Snapdragon, Apple Silicon, NVIDIA N1x, Raspberry Pi | kuwai needs Arch Linux on a 64-bit Intel or AMD processor |

Facts came from Omarchy (MIT), the Arch wiki, the kernel's source, NVIDIA, Fedora and the t2linux and linux-surface projects. The code and the words are kuwai's.
