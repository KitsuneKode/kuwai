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
| `zram` | Compressed swap in RAM, ahead of disk swap when used alone | next boot |
| `zswap` | Compresses pages before writing to disk swap. Its later configuration disables zram when both parts are installed. Check for disk swap first. | next boot |
| `mglru` | Protects the most recent second of memory use on supported kernels. Under severe pressure it can trigger the [out-of-memory killer](https://docs.kernel.org/admin-guide/mm/multigen_lru.html) earlier. | at once |
| `agent-limits` | Optional limits on memory and swap for builds and agents. Busy jobs can slow down or be stopped. | opt-in |
| `battery-limit` | The battery stops charging at 80%, set again at every start and after sleep, for [laptops that forget it](hardware.md#stop-charging-at-80). | opt-in, at once |
| `wifi-latency` | Disables Wi-Fi power saving on NetworkManager links. Can cost battery life. | next connection |
| `journal` | Limits the system journal to 200 MiB. Older logs expire earlier. | at once |
| `oomd` | When memory thrashing stalls the desktop, systemd-oomd ends the app causing it; apps kuwai opens are the only candidates, never Hyprland or the shell | at once |
| `logind` | The lock screen gets 15 s, not 5, to lock before the laptop sleeps | at once |
| `resolved` | Disables LLMNR and multicast DNS. Requests opportunistic DNS over TLS, which can fall back to plain DNS. | at once |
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


## Before changing memory or network settings

Use `kuwai doctor --space` to check for a temporary file quota. More swap
cannot raise that limit. Check `swapon --show` and `cat /proc/pressure/memory`
together. A high swap total alone says little about whether work is stalling.
See the kernel guides to [memory stalls](https://docs.kernel.org/accounting/psi.html)
and [compressed swap](https://docs.kernel.org/admin-guide/mm/zswap.html).

Use `kuwai system tune --list` to see the complete list on this machine.
Try one change at a time. For example, if background builds keep stalling
the desktop, preview the optional limits before deciding whether to install them.

```sh
kuwai system tune --only agent-limits --dry-run
kuwai system tune --only agent-limits
kuwai system tune --only agent-limits --undo
```

Installation and removal need administrator approval. Check after a fresh
login or restart. Removing the settings cannot recover a stopped job.

For dropped connections, start with **System → Network → Check**. The
`sysctl` part already requests BBR and fair queuing. The active interface
can use a different queue. Switching the congestion algorithm cannot fix
a DNS failure or an exhausted temporary file quota.
