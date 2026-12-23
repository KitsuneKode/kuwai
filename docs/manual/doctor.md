# Doctor and troubleshooting

Run **`kuwai doctor`** (or `./install.sh --doctor`) whenever notifications stop appearing, after a Hyprland upgrade, or before running `kuwai promote`.

## What `kuwai doctor` checks

| Section | Checks |
| --- | --- |
| **Hyprland & kuwai** | Validates `~/.config/kuwai/hypr/hyprland.lua` with `Hyprland --verify-config`, checks live session, units, binds, `shell-auth/` audit, and `pam_faillock` |
| **Notifications** | Checks who owns `org.freedesktop.Notifications` (`qs` vs `dunst` vs empty), `notify-send` status, sends a test notification, and checks saved Focus/DND state |
| **Shell** | Runs `kuwai check` (load log, orphaned helpers, idle inhibitor guard, memory, CPU, compile check) and queries `limits` state |
| **Services** | Checks `kuwai-feeds.service` and `kuwai-clipboard.service` status, plus ZapZap notification ownership if installed |
| **Hardware** | Graphics card faults since startup, SSD health, slowing down for heat, the age of the firmware list, disk encryption, Secure Boot and the security chip. Read as you, without root; what can't be read says "unknown". `kuwai doctor --hardware` runs only these |
| **Space** | Checks the system disk and separate temporary storage. Use `kuwai doctor --space` for a local breakdown. |
| **Network** | Wi-Fi, router, DNS, internet, then GitHub over https and over ssh: the first one that isn't right is where the fault is. `kuwai doctor --network` runs only these (about three seconds) |
| **Channel** | Reports whether the session runs `stable` or `dev` |

Warnings can appear with exit code `0`. A failed check returns `1`.

## A hardware preview for testers

Run `kuwai doctor --hardware --report` to review a small, local-only list of device categories and screen sizes. Add `--json` for the data alone. This command sends nothing. See the [tester checklist](../HARDWARE-TESTING.md) and [support table](../HARDWARE-SUPPORT.md).

## Common fixes

- **Shell not running or stuck:** run `kuwai restart` (never `killall qs` or bare `qs`). Check status and logs with `kuwai status` and `kuwai logs`.
- **Multiple surfaces misbehaving (password prompt, clipboard, island, idle):** run `kuwai rescue`.
- **Notifications not showing:**
  1. Run `kuwai doctor` to confirm `org.freedesktop.Notifications` is owned by `qs`.
  2. Clear Focus/DND and any stuck screen-share mute: `kuwai notifs dnd-off`.
  3. After a shell outage, restart chat apps (such as ZapZap) that disable their notification backend when the D-Bus owner disappears.
  4. Send yourself one: `notify-send "Hello"`.
- **QML load error after editing in dev:** Quickshell keeps the previous shell running on a broken save; check the log with `qs log -p shell | grep -nE "Failed to load|Configuration Loaded" | tail -2`.
- **The firmware list is old or was never downloaded:** run `kuwai firmware`. It downloads the list and shows what is waiting; it installs nothing.
- **Bad update on stable:** run `kuwai rollback` to revert `~/.local/share/kuwai` to `stable-prev` and undo its migrations.

Related: [notifications.md](notifications.md) · [install.md](install.md) · [security.md](security.md).

## Trouble reaching GitHub

Open **System → Network → Check**. This contacts GitHub only when you ask.
It times IPv4 address lookups and the router, checks the website and API with
TLS, and reads SSH greetings on ports 22 and 443 without signing in. It retries
a failed connection once. An unanswered ping alone does not prove an outage.

If only SSH on port 443 answers, **Review SSH** opens a terminal with the exact
change. You can also run `kuwai doctor --github-ssh`. Type `yes` to put the
[GitHub preset](https://docs.github.com/en/authentication/troubleshooting-ssh/using-ssh-over-the-https-port)
first in `~/.ssh/config`. It overrides later host and port choices for github.com.
Check the host key against GitHub's published fingerprints on first use.
This cannot repair API timeouts. Use `kuwai doctor --github-ssh --undo` to
preview removal and confirm it. An edited preset is left alone. The file is
saved privately, with mode 0600. Removing the only entry leaves an empty file.

## When a save fails despite free space

Run `kuwai doctor --space`. The system disk warning starts at 92%. On a
separate temporary filesystem, kuwai checks the space and number of files
against both the filesystem and your personal hard limits. When quota data
is unavailable it uses filesystem totals. The island checks about once a
minute while awake, warns once at 90% and rearms at 85%. Only Doctor scans
folder sizes. It reports categories, can return a partial scan and never
counts those sizes as guaranteed savings.

**Review** or `kuwai doctor --space --clean` lists private kuwai test and
rehearsal folders over a day old whose recorded process has gone. Each needs
a separate `yes`. Removal is permanent. Unclaimed folders, other users' files,
live runs and unknown process namespaces stay in place. If no folder qualifies,
close the app responsible or let its own cleanup finish. Never empty all of
`/tmp`. For the system disk, **Cleanup → Caches** lists the sizes, explains
what can be rebuilt and asks before clearing an item.
