# System tuning

`system/tune/install` puts a few boot, sleep, memory and power settings in place for
the whole machine. They come from what [Omarchy](https://github.com/basecamp/omarchy)
does (MIT), kept to what was measured to help a hybrid Intel + NVIDIA laptop; the
reasoning, the evidence and what was left out are in
[docs/OMARCHY-PORT.md](../OMARCHY-PORT.md). Like the other root steps it runs only
from root's checked copy of a signed release, and nothing it installs reads a file
your account can change.

| Part | What it does | When |
| --- | --- | --- |
| `sysctl` | Writeback in 64/256 MiB bursts instead of a share of RAM, flusher every 15 s, vmstat every 10 s, no NMI watchdog | at once |
| `thp` | Transparent huge pages only where a program asks | at once |
| `zram` | Compressed swap in RAM sized at RAM, before any disk swap | next boot |
| `oomd` | When memory thrashing stalls the desktop, systemd-oomd ends the app causing it; apps kuwai opens are the only candidates, never Hyprland or the shell | at once |
| `logind` | The lock screen gets 15 s, not 5, to lock before the laptop sleeps | at once |
| `resolved` | No LLMNR or multicast DNS on the networks you join | at once |
| `initramfs` | Leaves nouveau and its firmware out of the boot image when NVIDIA's own driver is early-loaded | next boot |
| `wait-online` | Boot no longer waits for the network | next boot |
| `sleep-stats` | Each sleep adds a row (mode, length, battery used, watts) to `/var/lib/kuwai/sleep-history.tsv` | next sleep |

```sh
/usr/local/lib/kuwai/current/system/tune/install --list        # which parts apply here, which are installed
/usr/local/lib/kuwai/current/system/tune/install --dry-run     # what it would do
sudo /usr/local/lib/kuwai/current/system/tune/install          # all that apply (--only a,b / --skip a,b)
sudo /usr/local/lib/kuwai/current/system/tune/install --undo   # takes back what is still kuwai's
kuwai sleep stats                                              # per-mode sleep drain summary
column -t -s $'\t' /var/lib/kuwai/sleep-history.tsv | tail     # raw sleep history rows
```

`--undo` removes only files that are still as kuwai installed them and names any you
changed. A part whose software isn't installed (zram-generator, systemd-oomd,
NetworkManager) is skipped and said so.

At a critical battery kuwai saves your session and suspends. With hibernation set up,
`require("kuwai.core").battery.critical_action = "hibernate"` in `~/.config/hypr/user.lua`
hibernates instead, and still suspends if the system refuses to hibernate.
