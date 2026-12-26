# From the power button to the desktop

Written 2026-12-23 for the owner's laptop (Lenovo LOQ 15IRX9, Intel + NVIDIA, Arch, GRUB, ext4 root without
encryption, greetd, Hyprland 0.57.2, one human account). "Measured" means on that machine; "estimated" says so.

## The recommendation

Keep the greeter, but don't start with it. Once per boot greetd starts the owner's own Hyprland **already locked**, and
kuwai's lock screen is the login. The greeter stays for what comes after: a log out, a crash, or a locked start that
didn't work.

It is opt-in, off by default, and one command takes it back. Call it experimental until it has started this machine
once: everything below was proven without a real screen.

## What was measured

| Stage | Time | Source |
|---|---|---|
| Firmware | 6.75 s | `systemd-analyze` |
| Boot loader (3 s of it GRUB's menu) | 4.63 s | `systemd-analyze`, `GRUB_TIMEOUT=3` |
| Kernel, initramfs, userspace | 0.85 + 2.42 + 2.42 s | `systemd-analyze` |
| greetd starts | 5.48 s after the kernel | journal |
| Password sent → the session's Hyprland starts | about 2.4 s | journal, one login |
| Password sent → desktop arrived | about 7.3 s | journal and `handoff.log`, one login |
| Session start → shell loaded | 2 to 6 s, usually 4 | `handoff.log`, nine logins, whole seconds |

How long the greeter takes to show its face wasn't measured: that boot's journal was gone.

### What causes each gap

1. **Power to GRUB: the firmware.** Nothing in kuwai can shorten it.
2. **GRUB to the first compositor: black.** `quiet`, `fbcon=nodefer` and a hidden cursor keep text away, and nothing
   draws a picture. About 5.5 s.
3. **The password to the desktop: the gap the owner sees.** The greeter is a whole Hyprland. It plays its leaving
   animation (1.1 s) and exits, which gives the screens back to the kernel's console. Then the owner's Hyprland takes
   them again and loads the shell. That is two compositors and, by reading the code, two extra changes of who drives
   the screens. The number of modesets on this machine was not measured.

## The options

| | Black gap after the password | Security | Risk | Verdict |
|---|---|---|---|---|
| **Locked start** (greetd logs in once, Hyprland starts locked) | None: the desktop is already behind the lock | The same password check; see below | Falls back to the greeter | **Chosen, opt-in** |
| Greeter with a better handoff | Shorter, never gone: two compositors can't share the screens | As today | None | Stays as the default and the fallback |
| Plymouth until the compositor | Not touched: it ends before the login | As today | Changes the initramfs | Not advised here, see [Plymouth](#plymouth) |
| Automatic login without a lock | None | Anyone who turns it on is the owner | None | Rejected |

What it costs: the lock screen is drawn by the full shell, so the password field may appear **later** than the
greeter's does today. In the headless lab, Hyprland starting to the lock being up took 2.4 to 5 s on a busy machine.
Until then the screen is black. The wait moves from after the password, where it is felt, to before it.

### Why it works

- `--locked-cmd` locks Hyprland before it adds any screen, then runs the command
  ([Compositor.cpp](https://github.com/hyprwm/Hyprland/blob/v0.57.2/src/Compositor.cpp), around line 449). There is no
  unlocked frame.
- If the lock's owner dies, Hyprland stays locked
  ([SessionLockManager.cpp](https://github.com/hyprwm/Hyprland/blob/v0.57.2/src/managers/SessionLockManager.cpp)), as
  [the protocol](https://wayland.app/protocols/ext-session-lock-v1) asks.
- After a crash, `start-hyprland` starts Hyprland again with `--locked` if it was locked
  ([main.cpp](https://github.com/hyprwm/Hyprland/blob/v0.57.2/start/src/main.cpp)).
- greetd runs `[initial_session]` only while `/run/greetd.run` doesn't exist, so once per boot, and starts the greeter
  when that session ends ([greetd](https://man.sr.ht/~kennylevinsen/greetd/); read in the 0.10.3 source, `server.rs`).

## How it goes

```
greetd ─ first time this boot ─► session-start --locked ─► Hyprland, locked, black
                                        │                        │
                                        │ watches                └► the shell ─► lock screen ─► password ─► desktop
                                        │
                                        └ no lock in 30 s, or it can't be kept up, or Hyprland dies
                                                   └► ends the session, notes why ─► the greeter
```

`greeter/session-start --locked` runs from root's copy and watches the start. `bin/kuwai-locked-start` runs in the
session and tells it when the lock is confirmed and when it has been opened. Before starting it writes a note,
`~/.local/state/kuwai/locked-start.failed`, and removes it only when the lock is up. A hang or a power cut therefore
counts as a failure, and **one failure is enough**: every later boot shows the greeter until the owner says retry.

## Security

| Question | Answer | Proven by |
|---|---|---|
| The lock screen crashes | Hyprland stays locked and systemd restarts the shell, which locks again | lab `locker-crash` |
| It never starts, or is too slow | Locked and black, then the greeter after 30 s | lab `no-locker` |
| The shell can't load | The greeter, once the shell has failed five times: 19 s after the kernel's start in the virtual machine. Never the spare lock screen, whose session the watcher would end again | lab `broken-shell`, VM `locked-start-broken`, `locked-start-typed` |
| The power goes while it is still black | The next boot shows the greeter | VM `locked-start-cut` |
| Hyprland crashes, at any point | The greeter, never an open session: [below](#if-hyprland-crashes) | lab, seven crash scenarios |
| greetd can't open the account | Without help greetd would retry until systemd gives up. A drop-in makes the retry show the greeter | `greetd_handoff.sh` |
| Login keyring | Automatic login leaves it locked. The lock's own PAM file (`/etc/pam.d/kuwai-lock`: `login` plus `pam_gnome_keyring`) opens it with the same password | lab `unlock` |
| That file is removed while locked | The lock goes back to `login`; the password still works | lab `undone` |
| Wrong passwords | The same `login` stack, so the same `faillock` count | reading |
| Fingerprint | fprintd isn't installed. If it is later, a finger opens the lock but not the keyring, as everywhere | reading |
| Another text console (Ctrl+Alt+F3) | Works from the lock and asks for its own login | reading (`handleVT` comes before the lock check) |
| A second person | Each boot opens the first person's lock, so turning it on is refused when there is another account, unless `--shared` | unit test |
| Root and user files | Root runs nothing the user can change: greetd starts `/var/lib/kuwai-greeter/session-start` **as the user**. Turning it on checks that this file is root's alone | unit test |

### If Hyprland crashes

The lab ends Hyprland with SIGSEGV on purpose, at every stage, and asks each Hyprland it can find "are you locked?"
about 200 times a second. No answer after a crash was ever "open".

| Crash | What follows |
|---|---|
| In its first 0.12 s, before it is ready | `start-hyprland` doesn't restart it; the greeter, within a second |
| Locked, before or after the lock screen is up | It starts again locked; the greeter, 1 to 4 s later. Counts as a failed start |
| 0.1 to 0.6 s after the password, and at the moment it opens | The same |
| While working | The same, and the next boot still uses the locked start |
| 0 to 0.1 s into logging out | The greeter |
| `start-hyprland` itself is killed, locked or open | Hyprland dies with it; the greeter |
| With none of kuwai's watching, locked or open | Hyprland alone comes back **locked**: over 570 answers each time, none open |

The last row matters most, because kuwai's watcher usually ends the returning Hyprland before it can answer.

On 2026-12-23 between 18:30 and 18:32 the system recorded four Hyprland dumps from this lab. All four were these
deliberate signals: `si_code: SI_USER` (sent by a process, not a fault), the main thread idle in `epoll_wait`, and four
matching runs: three at the lock screen and one while working. The dialog, update screen and portal dumps beside them are
clients whose compositor had gone. The lab now writes no dumps, skips Hyprland's news screen, and fails if Hyprland is
ever ended by a signal the lab didn't send. None has been.

**What runs before the password.** Today nothing of the session does, although this account has lingering on, so its
own systemd services already run before login. With the locked start the shell runs, with the wallpaper and the
password agent. The clipboard history, activity feeds, clipboard keeper and tray applets wait for the first unlock. Until
then the lock screen shows no notification content and no event title, whatever the settings say ("1 notification",
not what it says).

**What is honestly weaker.** After a cold boot there is now a session behind the lock, where before there was only the
greeter. A flaw in the lock would reach that session. This is the same position as a laptop that woke from sleep. The
keyring stays shut until the password.

**What doesn't change.** The disk isn't encrypted. Someone who takes it out, or starts another system, reads
everything with either login screen. Only encryption fixes that.

### The owner's own autostarts

`~/.config/hypr/user.lua` starts things of its own, and they would run behind the lock. To make one wait, call:

```lua
require("kuwai.core").after_unlock("the command")
```

Outside a locked start it runs at once. ZapZap is the one worth moving: it connects to WhatsApp before anyone has typed
a password.

## What each autostart costs

One-shot commands: CPU time in an empty home, middle of three runs. Services: memory now, on the running desktop.

| Started | Cost | In a locked start |
|---|---|---|
| The shell | about 1.7 s to load; 745 MB for the unit | first: it is the lock |
| Look, session environment, brightness | 101, 13 and 86 ms | first |
| Wallpaper restore | 10 ms with nothing to restore; more with a real wallpaper | once the lock is up |
| Fonts check | 68 ms | once the lock is up |
| Greeter sync | 10 ms with no greeter to sync | once the lock is up |
| Password agent (`kuwai-auth`) | 45 MB | first |
| Sleep guard, screen time | 3 and 22 MB | with the shell |
| Clipboard history | 6 MB | first unlock |
| Activity feeds | 23 MB; 28 min of CPU in 11 days | first unlock |
| Clipboard keeper | 4 MB | first unlock |
| ZapZap (the owner's) | 226 MB | the owner's choice, above |
| EasyEffects (the owner's) | 25 MB | the owner's choice, above |

None of these holds the lock screen up except the shell itself.

## Turn it on

1. Land and promote this branch as usual.
2. `kuwai system sync --stable` updates root's copy of the login screen.
3. `kuwai greeter locked on --stable` asks for the password once. It refuses, and changes nothing, if anything isn't
   as it expects.
4. Check that Ctrl+Alt+F3 gives a text login that takes your password. That is the way out if a screen stays black.
5. Restart. Afterwards `kuwai greeter locked` shows when the compositor, the lock and the first unlock came.

It adds `/etc/pam.d/kuwai-lock` and `/etc/systemd/system/greetd.service.d/kuwai-locked-start.conf`, and an
`[initial_session]` to `/etc/greetd/config.toml`. The running session isn't touched.

## Take it back

- `kuwai greeter locked off --stable` removes all three. The greeter is back from the next boot.
- After a failure: `kuwai greeter locked` says why, and `kuwai greeter locked retry` tries again at the next boot.
- **If the screen stays black:** wait 30 s for the greeter. If it doesn't come, press Ctrl+Alt+F3, log in, and run
  `~/.local/bin/kuwai greeter locked off --stable`, then restart. The full path, because a text login may not know
  the short name.
- **If no console works either:** in GRUB press `e`, add `systemd.unit=multi-user.target` to the end of the `linux` line
  and press Ctrl+X. Log in on the text console and do the same.
- By hand, as root: delete `[initial_session]` and the two lines under it in `/etc/greetd/config.toml`.

## Firmware, boot loader and initramfs

Advice only; nothing here was changed. Most of the wait is here, not in kuwai.

| Setting | Saves | |
|---|---|---|
| `/etc/default/grub`: `GRUB_TIMEOUT_STYLE=hidden`, `GRUB_TIMEOUT=1`, then `sudo grub-mkconfig -o /boot/grub/grub.cfg`. Esc in that second still opens the menu, and Windows with it | about 2 s | the 3 s wait is measured, the saving estimated |
| Firmware setup: turn on Fast Boot if it is offered, and turn off network (PXE) boot. USB, DVD and network are entries 3 to 5 of the boot order today | 1 to 3 s | estimated |
| Take `nvidia nvidia_modeset nvidia_uvm nvidia_drm` out of `MODULES` in `/etc/mkinitcpio.conf`. The image is 102.6 MB (measured), much of it NVIDIA firmware, and GRUB reads all of it | 0.5 to 1 s of loader time | estimated; **not advised**: the external screen would come up later, in a modeset of its own |
| Leave the kernel options alone: `quiet`, `fbcon=nodefer`, `vt.global_cursor_default=0` and `nvidia_drm.fbdev=1` already keep text and the cursor away | | |

## Plymouth

**Not advised on this machine.** kuwai's theme and its opt-in installer exist ([manual](manual/boot.md)) and work with
the locked start, so nothing new was built. It would put a ring on the 5.5 black seconds, and it has a price:

- The root isn't encrypted, so there is no passphrase to ask for, which is the main reason to have it.
- It can't carry its picture into the lock screen. Hyprland draws black until the lock is up, so the result is ring,
  black, lock: one more change, not one fewer.
- It has to choose a screen while two graphics drivers are taking over from the firmware's framebuffer. A flash there
  is likely, but that is an expectation, not a measurement.

If a picture matters more than those points, `system/plymouth/install --dry-run` shows what it would do.

## What was proven, and what wasn't

- `tests/greeter/test_locked_start.py`: the watcher, the switch and its refusals, the helper. Everything faked.
- `tests/hypr/test_locked_start.lua`: a normal start runs what it always did, in the same order.
- `tests/lab/locked_start.py`: the real `session-start`, `start-hyprland`, Hyprland, shell, PAM and gnome-keyring,
  headless in the sandbox's jail, in thirteen scenarios. The password check behind PAM is a stand-in.
- `tests/lab/greetd_handoff.sh`: the real greetd in a private namespace, with the config `system/locked-start` writes,
  without a screen.

- `tests/vm/lab.py` ([below](#in-a-virtual-machine)): a whole Arch with the real systemd, greetd, PAM password check and
  keyring. On, a boot, a wrong password, the right one, a second boot, off, a boot: the lock screen came 10 to 16 s after
  the kernel's start, and `off` left no file different.

**Not proven: anything about real screens.** The two-GPU modeset, how many flashes remain, and the time to the lock
screen on a cold boot can't be tested without the owner restarting this machine.

## In a virtual machine

`tests/vm/lab.py` builds a plain Arch from its signed ISO, installs kuwai in it and puts it through what a computer goes
through: `list` names the scenarios and what each said last, `run all` runs them, `run NAME` one of them, `shell
installed` starts a machine to look at yourself. A stopped run goes on where it was.

- It needs `/dev/kvm`, `qemu-system-x86`, `edk2-ovmf`, `mtools`, about 15 GB and an hour. No root. `KUWAI_VM_LAB` says
  where the disks go.
- One machine at a time, 4 cores, 3 GB, the lowest priority. It waits until 5 GB are free, and it is driven through
  QEMU's own socket and SSH, so your session never gets a key or the focus.
- It installs the last **commit** of the checkout, not what is unsaved. Releases inside it are signed by a key made in
  the machine; the real checks run against that key.
- Evidence of each scenario (serial log, journal, screenshots, file lists) stays in `evidence/NAME`. `clean` deletes the
  disks and keeps it.
- Run it before a release, and after a change to the installer, the updater, the login screen or the locked start.
