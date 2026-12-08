# ADR-015: Tray Recovery, Seat-Keymap Paste, Clipboard Secrets and Budgets, One-Shot BootNext

## Status
Accepted

## Date
2026-12-08

## Context
Four reliability and safety gaps, found in daily use:

1. Tray icons from Electron, Chromium and older GTK apps vanished after
   `kuwai restart` (the shell is the StatusNotifierWatcher) and only came back
   when the app restarted.
2. Paste used `wtype`, which uploads a keymap of its own on every run. The
   focused app switches to it; XWayland apps and non-US layouts (Dvorak,
   Colemak, Russian, Japanese, a custom `kb_file`) could read the wrong key or
   keep the wrong keymap afterwards.
3. Clipboard history stored whatever was copied, password-manager secrets
   included (written to a temporary file before cliphist saw them), and one
   budget (cliphist's item count) let a few screenshots push all text out.
4. Restarting into Windows (or another installed system) meant the firmware
   menu at boot.

## Decision

1. **Tray recovery is a one-shot helper, not a daemon** (`bin/kuwai-tray-recover`,
   `lib/kuwai_tray.py`). The shell's Tray service starts one pass when it
   loads; `kuwai-sleepguard` starts one after a wake. A pass waits (bounded)
   for the watcher, leaves two seconds to apps that re-register themselves,
   then registers what is still missing in the form the app itself uses
   (a well-known `org.kde.StatusNotifierItem-*` name, or `<unique name><path>`
   for Ayatana items), compared by (owner, path) so nothing shows twice.
   Introspection runs concurrently with a 250 ms timeout and a 4 s deadline;
   runs are debounced through a lock and a stamp in the runtime folder.
2. **Paste presses the seat's own key** (`bin/kuwai-paste`, `lib/kuwai_paste.py`).
   It compiles the keymap Hyprland gives the main keyboard (RMLVO from
   `hyprctl devices`, or `input:kb_file`) with libxkbcommon, uploads that same
   keymap through `zwp_virtual_keyboard_v1`, and presses the key that makes
   `v` (active layout first, then any layout with that group for the one
   press), with the keymap's own Control/Shift and the seat's Caps/Num Lock.
   Terminals get Ctrl+Shift+V. Without the protocol: `hl.dsp.send_shortcut`,
   then `wtype`; with nothing, exit 5 and the text stays on the clipboard.
   Emoji from the launcher are pasted the same way.
3. **The store never keeps a secret, and budgets are split by kind**
   (`lib/kuwai_clipstore.py`). `CLIPBOARD_STATE=sensitive|clear` or an offered
   `x-kde-passwordManagerHint` / password-manager type: the bytes are drained
   and nothing touches disk. Otherwise a copy is read in memory up to the
   largest item allowed (the rest drained): text 1 MiB an item and 16 MiB in
   all, images 32 MiB and 256 MiB. A ledger of id, kind and size (never
   content) lets each store evict the oldest of the kind over its total.
4. **BootNext without a root helper of ours** (`bin/kuwai-boot`,
   `lib/kuwai_boot.py`, Power → Restart into …). Discovery is read-only
   (`bootctl list --json=short`, else `efibootmgr -v`, active entries on a
   disk). systemd-boot restarts with `systemctl reboot --boot-loader-entry=ID`
   (logind and polkit). The firmware path asks polkit to run the root-owned,
   not group/other-writable `efibootmgr --bootnext ID` before the goodbye (so
   the prompt is visible), and restarts only when BootNext reads back as ID.
   IDs are checked by form and against a fresh listing, and always passed as
   one argument. Rows show only with UEFI and at least two systems.

## Consequences
- Nothing new runs as root; nothing new stays resident.
- `wtype` becomes an optional fallback; `efibootmgr` an optional package;
  `python-gobject` also serves tray recovery.
- Entries in history from before the ledger count as zero bytes until they age out.
- A BootNext set and then refused by logind stays set until the next start.
