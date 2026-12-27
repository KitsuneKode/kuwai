# Install kuwai

You need Arch Linux and Hyprland 0.57 or newer. kuwai adds its own session beside the one you have, and leaves `~/.config/hypr` alone.

## Install it

```sh
git clone https://github.com/KitsuneKode/kuwai.git ~/Projects/kuwai && ~/Projects/kuwai/bin/kuwai-setup --deps
```

Run it as your normal user, with Git, Python and GnuPG installed. It checks the release, shows what it will change, and stops until you say yes; Enter alone cancels. To only look, use `--preview --deps`. To check the newest release and install nothing, use `--verify-only`. With `--yes`, or without a terminal, it doesn't ask.

It also says if your computer has a [known hardware problem](hardware.md), and what helps.

It asks for your password to add missing packages, the login session and the password prompt. It also asks whether to keep a clipboard history and whether to show GitHub and Gmail notifications. Both are off unless you say yes.

## Start it

Log out. On the login screen, choose **kuwai** as the session, then log in. Without a login screen, run `kuwai-session` from a text console.

Then read [Your first ten minutes](first-ten-minutes.md).

## If it doesn't start

Your old session is still there: choose it at login. [Something broke](something-broke.md) has the next steps, and [Remove kuwai](uninstall.md) puts everything back.

## What it needs

- **Core packages** in [packages/core.txt](../../packages/core.txt) and fonts in [packages/fonts.txt](../../packages/fonts.txt). `--deps` adds the missing ones.
- **Optional packages** in [packages/optional.txt](../../packages/optional.txt), for these:

| Package | Adds |
| --- | --- |
| `satty`, `tesseract` | Marking up screenshots, and reading text from them |
| `mpv`, `mpvpaper` | Live wallpapers |
| `ddcutil` | Brightness of external monitors |
| `python-aiohttp`, `python-pyopenssl`, `python-h11`, `qrencode` | [Sending files to a phone](sharing.md) |
| `bubblewrap` | [The assistant](assistant.md) through ChatGPT or OpenCode |
| `kdeconnect` | An Android phone's battery, ringing and replies |
| `networkmanager`, `bluez-utils` | Wi-Fi and Bluetooth panels |
| `udisks2` | Opening and ejecting USB drives |
| `github-cli`, `libsecret` | GitHub and Gmail notifications |
| `flatpak`, `fwupd` | Apps from Flathub, and firmware updates |
| `songrec` | Naming the song that is playing |
| `mangohud` | Frame rate and limits in games |
| `easyeffects` | Equaliser presets for each output |
| `rbw` | Bitwarden in the launcher |
| `ripgrep` | Cleanup |
| `waybar` | The fallback bar |

The fallback lock and idle programs (`hyprlock`, `hypridle`) are core, because sleep waits for a lock screen and they take over when the shell is down.

## How a release is checked

The clone only provides `kuwai-setup` and the release keys; what gets installed is the release `kuwai-setup` checked:

1. It picks the newest `vX.Y.Z` tag at `--source` (GitHub by default), or `--tag vX.Y.Z`.
2. It fetches only that tag into a new folder of its own under `~/.cache/kuwai/releases`.
3. It checks the tag before anything in it runs: `git verify-tag` against a keyring built from `release-signers/*.asc` alone, in a temporary `GNUPGHOME`; the tag's own name; and `kuwai-tree-sha256`, the digest of every file in the tree, which the signature covers. After checking out it compares the files on disk with that digest again.
4. Root's copy (`sudo`, once): `/usr/local/lib/kuwai/releases/vX.Y.Z`, owned by root. Root checks its copy again with `gpgv` against the fingerprints it keeps and the digest of every file, with its own `kuwai-verify` once it has a release. `kuwai-setup` names the release keys to root only at the first install; after that root takes its keys from each release a key it already trusts signed (how a key changes: [release-signers/README](../../release-signers/README)). If root refuses the release, nothing is installed. Without a terminal for `sudo`, `kuwai-setup` prints this command for later.
5. It runs that release's `install.sh` as you. Options it doesn't know go there.

It prints the fingerprint of the key that signed the release; the release key is `7C78 CB85 5D50 4BDF 3E9B 74AF F150 E88B 5072 0270`. An unsigned tag, a tag signed by any other key, a tag without the digest or with another tree's, or a tag renamed from another release is refused, and nothing from it runs. While `release-signers/` holds no key, every release is refused.

`kuwai-setup --system` only brings root's copy to a release (after `kuwai update-self`, which says when root's copy is behind).

### Keeping installed system files up to date

`kuwai system status` compares the installed login screen, pinned password prompt, wake units and update helper with the desktop release after a signed update. Otherwise it uses the installed release or, on a development system, the stable checkout. Add `--json` to read `in_sync` and `drifted`. A successful check exits zero even when files differ.

Run `kuwai system sync --stable --dry-run` to preview changes. Remove `--dry-run` to update only the installed pieces that differ, with one authorization prompt. This trusts the clean stable checkout. For an installed signed release, use `kuwai system sync` without a flag. With `--tag REF`, an installed release takes precedence over a local Git ref. A local ref trusts that commit. For a missing release tag such as `v1.2.3`, sync fetches and verifies the signed release before requesting authorization. A dry run can download the release but leaves installed files alone. Signed sync builds the system files from the release that root checks. When upgrading from 0.4.0 or 0.5.0, the installed verifier checks and installs the release first. Its successor then updates the system files under the same authorization.

Developing kuwai: `./install.sh` in a clone installs that clone for you (`--dry-run` previews it). The root scripts refuse to run from a clone unless given `--trust-clone`, which says that it trusts every file in it.

Useful `install.sh` flags (also accepted by `kuwai-setup`):

- `--deps`: install missing core packages and fonts via `sudo pacman -S --needed` (add `--yes` for `--noconfirm`).
- `--print-missing`: list missing core packages and fonts one per line and exit.
- `--no-services`: skip linking and enabling systemd user units.
- `--clipboard` / `--no-clipboard`: pre-answer whether to enable `kuwai-clipboard.service`.
- `--feeds` / `--no-feeds`: pre-answer whether to enable `kuwai-feeds.service`.
- `--separate-session`: migrate an older install that used `~/.config/hypr/hyprland.lua` into `~/.config/kuwai/hypr/`.
- `--doctor`: check dependencies and run `kuwai doctor`.

What `install.sh` puts in place:

1. Clones the `stable` branch into `~/.local/share/kuwai` (independent of your working clone).
2. Records the original state of every file and user unit it replaces under `~/.local/state/kuwai/original/`.
3. Runs pending migrations and links or seeds kuwai's default configs from `home/` (such as Kitty, mpv, Fastfetch, GTK/Qt, and browser flags) without overwriting your edits.
4. Writes `~/.config/kuwai/hypr/hyprland.lua` and creates empty `monitors.lua` and `user.lua` beside it if missing (never overwritten). `~/.config/hypr` is untouched.
5. Symlinks `~/.local/bin/kuwai` to `~/.local/share/kuwai/bin/kuwai`.
6. Links user systemd units (`kuwai-shell.service`, `kuwai-shell-broken.service`, `kuwai-sleepguard.service`, `kuwai-auth.service`, `kuwai-screentime.service`, `kuwai-wallpaper.service`, `kuwai-backup.service`, `kuwai-backup.timer`, `kuwai-hotwatch.service`, `kuwai-hotwatch.timer`, `kuwai-notify-wait.service`, plus opt-in `kuwai-clipboard.service` and `kuwai-feeds.service`).
7. Installs the **kuwai** login session entry (`sudo /usr/local/lib/kuwai/current/system/session`) and pins the polkit password prompt (`kuwai auth pin`) from root's checked copy when run interactively; without that copy it says how to get it.
8. Downloads the first wallpaper from `themes/kuwai-night/wallpapers.tsv` (verified by checksum) when no wallpaper or HyDE setup is present.

### If setup stops

| What happened | What is safe | Next step |
| --- | --- | --- |
| Download interrupted or cache full | No release code has run | Reconnect or free space, then repeat setup |
| Signature or digest rejected | The rejected release was never installed | Check the source and signer before proceeding |
| Package transaction or version check failed | User desktop files are untouched. The verified system copy and some packages may already exist | Resolve the package error or update Arch, then repeat setup |
| Configuration write failed | Existing receipts and backups are kept. Earlier steps may have completed | Fix the space or permission problem and repeat setup |
| Wallpaper unavailable | The desktop still works | Choose a wallpaper later in Themes |
| Login entry missing | Your running desktop is still available | Finish the printed login entry step before signing out |

For a quick first login and a local-only hardware preview, see the
[15-minute tester checklist](../HARDWARE-TESTING.md).

## AUR package

`packaging/aur/kuwai/PKGBUILD` builds from the signed release tag (`?signed`, checked by makepkg against `validpgpkeys`) and installs that tag's `kuwai-setup`, `kuwai-verify` and `release-signers/` under `/usr/lib/kuwai`, with `/usr/bin/kuwai-setup`. Installing the package installs the Arch dependencies through `pacman`; running `kuwai-setup` as your normal user does everything above.

## Other distributions

- **Omarchy** (Arch-based): kuwai installs cleanly as an overlay and can import `colors.toml` themes without touching Omarchy scripts. See [docs/OMARCHY.md](../OMARCHY.md).
- **NixOS** (experimental): use the repo's `flake.nix` (`packages.<system>.default`, `checks.<system>.default`, and `homeManagerModules.default`) to run kuwai through Home Manager with `kuwai-shell.service` and `kuwai-sleepguard.service`. See [docs/DISTRO.md](../DISTRO.md).
- **Fedora / Debian / other Linux** (diagnostics only): `install.sh` and `kuwai update-self` currently require Arch Linux (`pacman`); `kuwai doctor` and `kuwai suite status --json` run read-only and print distro-specific package hints where available. See [docs/DISTRO.md](../DISTRO.md).

## Optional root integrations

All of them run only from root's checked copy and check it again first; the four `install` scripts below are reversible with `--undo`:

```sh
sudo /usr/local/lib/kuwai/current/greeter/install           # greetd login screen (--code updates its root copy; --undo restores the previous login)
sudo /usr/local/lib/kuwai/current/system/tune/install       # boot, memory, power, and network tuning (--list to inspect, --undo removes it)
sudo /usr/local/lib/kuwai/current/system/install            # kuwai-wake RTC alarm wake helper (--undo removes it)
sudo /usr/local/lib/kuwai/current/system/plymouth/install   # boot splash theme (see boot.md; --dry-run first, --undo removes it)
kuwai update install-helper                                 # /usr/local/lib/kuwai/kuwai-update-root for Software Update (--trust-clone: from a clone before root has a release)
```

`greeter/install` writes a receipt the first time (`/var/lib/kuwai-greeter/original/receipt`, root's, `0600`): the files it replaced, the digest of each kept copy, and the login manager that was on. `--undo` restores only what that receipt lists, from copies that still match it. An install from before receipts has none: `--undo` then records what is kept, but only when every folder down to the kept copies, and each copy, is root's alone; otherwise it restores nothing.

## Channels, releases, and updates

Your live desktop runs from `~/.local/share/kuwai` (the **stable** channel).

| Command | What it does |
| --- | --- |
| `kuwai version` | Prints `VERSION`, the commit `stable` runs, and the active channel |
| `kuwai update-self` | Fetches the newest `v*` release tag from `origin`, checks it as `kuwai-setup` does (signed by a key in the running release's `release-signers/`, or yours in `~/.config/kuwai/release-signers/`; every file the signed one) and against local `release-pins`, checks Lua syntax, runs offscreen load tests for `shell.qml` and `greeter.qml`, fast-forwards `stable`, runs migrations, and restarts the shell (rolling back automatically if startup fails) |
| `kuwai update-self --ref REF` | Follows an explicit git ref (unsigned, for testing; `KUWAI_UPDATE_REF` is ignored) |
| `kuwai rollback` | Reverts `stable` to `stable-prev`, undoing migrations introduced after that commit. Rolling forward again runs that release's migrations first; if one fails, stable stays where it was and nothing restarts |
| `kuwai channel [stable\|dev]` | Show or switch whether `kuwai-shell.service` runs `~/.local/share/kuwai` or your dev checkout |
| `kuwai promote` | Validates dev `HEAD` (`kuwai check`, backup, `qmllint`, `pdeathsig` check, Lua parse, load tests, migration check) and fast-forwards `stable` |
| `kuwai migrations` | Lists, runs, or undoes (`--undo N`) state/config migrations |
| `kuwai backup` | Snapshots user config/state files; supports diff and restore |
| `kuwai export [FILE]` | Writes this machine down in one file: apps, screens, settings and shortcuts, no passwords ([put it back](update-or-go-back.md#put-a-saved-machine-back)) |
| `kuwai import FILE` | Shows how this machine differs from a saved one, and puts back the groups you pick |
| `kuwai release vX.Y.Z` | Maintainer command: `git tag -s` on `main` with your OpenPGP key from `release-signers/` (`KUWAI_RELEASE_KEY=FINGERPRINT` to choose), the tree's `kuwai-tree-sha256` in the message; checks the tag the way an install will and deletes it if that fails ([release-signers/README](../../release-signers/README)) |

## Trying a local preview

From a trusted development checkout, run `bin/kuwai preview stage`. This
copies the current desktop code (including unsaved-to-Git changes) into a
new build under `$XDG_DATA_HOME/kuwai-preview`. It does not restart anything.
Use the same checkout's command for the rest, even if the installed Stable
command is too old to know about Preview:

```sh
bin/kuwai preview status
bin/kuwai preview on
bin/kuwai preview off
```

Start from an unlocked Stable session. `on` saves the original Hyprland
entry in the Kuwai state directory, adds a session-specific selector,
reloads Hyprland and restarts the shell. If the config, shell or IPC check
fails it attempts to restore Stable. `off` removes the selector and restarts
Stable. A new login ignores the previous session's selector.

This is not a sandbox. Both versions use your real settings and history;
returning to Stable does not undo those changes. Exit Preview before
updating, switching channels or promoting. For an isolated test instead,
run `bin/kuwai sandbox start --worktree "$PWD" --monitors dual`.

## Uninstalling

See [Remove kuwai](uninstall.md).
