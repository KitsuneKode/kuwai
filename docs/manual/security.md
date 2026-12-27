# Security and privacy

kuwai runs as your normal user session (Hyprland, Quickshell, systemd user units). No telemetry is sent. Privileged operations are isolated into narrow root-owned helpers, and background data collection is opt-in.

## What runs as root and why

| Component | Installed by | Boundary |
| --- | --- | --- |
| `/usr/local/lib/kuwai/releases/vX.Y.Z`, `…/signers` | `kuwai-setup` (`sudo`, once per release) | Root's own copy of a signed release, checked by root with `gpgv` against the fingerprints it keeps and the digest of every file. Every piece below is installed from it, and it is checked again each time |
| `/usr/local/bin/kuwai-session` and `/usr/share/wayland-sessions/kuwai.desktop` | `sudo …/current/system/session` (run once by `install.sh`; `--undo` removes) | Registers the **kuwai** Wayland session entry |
| `/usr/local/share/kuwai/shell-auth/` | `kuwai auth pin` (run once by `install.sh`; `unpin` removes) | Root-owned copy of the standalone polkit password prompt (`kuwai-auth.service`). Uses vendored components (no symlinks to `shell/`), software rendering, no core dumps, and a fixed five-dot mask until you choose Show password. The island only trusts prompts from `/usr/bin/qs` running the pinned/stable path in the `kuwai-auth.service` cgroup |
| `/usr/local/lib/kuwai/kuwai-update-root` | `kuwai update install-helper` | Started on demand via `pkexec` with the whole transaction in `argv`. When available, Show details displays it: `upgrade=N:SHA256` (how many Arch packages and the digest of exactly which versions), `hold=`, `deps=`, `install=` (AUR packages by name), `clean-cache=`, `pacnew`, `undo=N:SHA256` (how many packages the last update changed, and the digest of the versions they go back to) and `fetch=`. Each runs once; anything else is refused, and a repo upgrade that resolves differently after the sync installs nothing. Runs `pacman` and `paccache` only; copies built AUR packages without following symlinks into a root-only directory and checks their `sha256` before `pacman -U`; refuses automatic `.pacnew` replacement on `passwd`, `shadow`, `group`, `gshadow`, `fstab`, and `crypttab`; validates sudoers with `visudo -c`; an undo takes no names or files from you: root reads the list from pacman's log and database, takes only regular files from pacman's own cache or the Arch archive, and requires a trusted signature on each |
| `/var/lib/kuwai-greeter/` (optional) | `sudo …/current/greeter/install` (`--code` updates; `--undo` restores what its root-owned receipt lists) | Installs root's checked `shell/` and `greeter/` files owned by root (links refused). Your user can write only `/var/lib/kuwai-greeter/home/` (wallpaper, colours, face, and plain monitor/keyboard data validated line-by-line by `greeter/hyprland.lua`) |
| `/usr/local/libexec/kuwai-wake-root` (optional) | `sudo …/current/system/install` (`--undo` removes) | Reads one bounded Unix timestamp (next 8 days max) from `/var/lib/kuwai-wake/at` and writes `/sys/class/rtc/rtc0/wakealarm` |

## When an app asks for administrator access

Read the action before entering your login password. **Show details** opens below the field. Tab to the details to select the text or scroll with the arrow keys, Page Up, Page Down, Home and End. Each quoted argument stands on its own. Quotes, backslashes, line breaks and non-ASCII characters use JSON escapes. An app’s message, when shown, is marked unverified and may be shortened. If you can’t tell why the request appeared, press Escape or choose Cancel.

The up arrow hides the request in the notch and clears the field. Select the lock in the notch to bring it back. A second request waits its turn. Screen sharing hides the prompt from captures through Hyprland’s private layer rule. Show password is unavailable while sharing or when the sharing state is unknown.

The pinned prompt and its listener run as your user. The listener uses the system polkit library through Python GObject. It keeps the polkit cookie inside the listener. Only the prompt’s private input pipe carries the answer to that listener. The status socket gets a fixed action label and window state. The password never goes to the island, a command argument, a file or a log.

Polkit may supply only the action and process IDs. The prompt checks process start times around its reads and uses the requesting process and its parent for display. A process command line shows a snapshot. It cannot guarantee what code will do. Software Update is named only for recognized arguments and protected system paths. Without Python GObject or if the listener cannot register, the built-in Quickshell agent uses the same card with less information. Missing command or user information is labeled. Pin a new version of the prompt with `kuwai auth pin` after reviewing it.

## What is collected and where it stays

- **Clipboard history (`kuwai-clipboard.service`):** off by default until enabled during install or with `kuwai collect clipboard on`. Stored locally by `cliphist` and `~/.local/share/kuwai`.
- **GitHub and Gmail feeds (`kuwai-feeds.service`):** off by default (`kuwai collect feeds on`). GitHub uses your `gh` login; Gmail uses an app password kept in the system keyring (`secret-tool`). State lives in `~/.local/state/kuwai/feeds.json`.
- **Local assistant:** off by default (`Settings → Assistant`). Secret-shaped text is redacted from clipboard/selection reads and sandbox logs; file reads and searches share one exclusion policy.
- **Permissions on disk:** `~/.config/kuwai`, `~/.local/state/kuwai`, and `~/.cache/kuwai` are kept mode `0700`. T3 Code tokens (`t3-token`, `t3-operate-token`) are ignored if group/world-readable and can be stored in the system keyring instead.

## API keys in shell startup files

`kuwai secrets scan` finds keys sitting in plain text and reports file names,
line numbers and variable names. `kuwai secrets move APP_TOKEN` stores a key,
reads it back and only then rewrites the assignment to fetch it at startup.
For a key inside a command or a fish configuration, follow the instructions
it prints. Delete commented-out keys yourself.

`kuwai secrets list` shows names. Only `kuwai secrets get APP_TOKEN` prints
the value. To give a key to one command and its children, use
`kuwai secrets run APP_TOKEN -- my-command` and remove any export from your
startup file. An exported key is available to every child of that shell.

### Use Bitwarden

`kuwai secrets backend` shows the current store. The default is your login
keyring (`secret-tool`, service `kuwai-env`). To use Bitwarden on Arch, install
[rbw](https://archlinux.org/packages/extra/x86_64/rbw/) with `sudo pacman -S rbw`.
Follow the [rbw setup instructions](https://docs.rs/crate/rbw/1.15.0/source/README.md)
for your account, including `rbw register` on the official service. Run
`rbw login` and `rbw unlock` yourself.

- **Already have keys in the keyring?** Run `kuwai secrets migrate --to bitwarden`
  while online. It syncs the vault, copies your keys, verifies each one, then
  switches stores. Use `kuwai secrets migrate --to keyring` to go back.
- **Starting fresh?** `kuwai secrets backend bitwarden` or
  `kuwai secrets backend keyring` switches without copying. The choice lives
  in `$XDG_STATE_HOME/kuwai/secrets-backend` (normally under `~/.local/state`).
- **Ready to remove the originals?** Repeat the same migration with
  `--prune`, for example `kuwai secrets migrate --to bitwarden --prune`.
  kuwai checks both copies again before removal. If pruning stops, the new
  store stays selected and some originals may remain.

Reserve the `kuwai-env` folder for these single-line keys. Each login has
the variable name as its title and the key as its password. The value reaches
`rbw add` on standard input. A duplicate name or different value stops migration
before switching. Verified copies may remain in the destination. Resolve the
conflict and repeat the command. Pruning leaves logins with extra data such as
notes or password history intact.

Selecting Bitwarden converts kuwai's generated keyring lookups to
`$(timeout 2 kuwai secrets get APP_TOKEN 2>/dev/null </dev/null)`. Keep
`kuwai` on your PATH before those lines run. The lookup follows the selected
store, including after switching back. Custom lookups are left alone.
If Bitwarden is locked, `get` and `run` fail without trying the keyring, and
the startup assignment yields an empty value. Run `rbw unlock` and open a
new shell to load the key.

## Bitwarden copies

Only [`pw ` in the launcher](island.md#bitwarden-in-the-launcher) requests
Bitwarden logins. kuwai filters names, usernames and folders in memory,
excluding the `kuwai-env` API key folder. It drops the list when you leave
the search or close the launcher. Locking, starting the screensaver, turning
off the screens or starting a screen share clears the search and ends any
vault copy. Results stay hidden until kuwai knows sharing is off.

The clipboard owner reads the selected field through a pipe. The launcher
never receives passwords or codes. Each copy, including a username, carries the password
manager hint that keeps it out of kuwai’s clipboard history. The clipboard
owner exits after 30 seconds or as soon as you copy something else. As with
any clipboard, apps with clipboard access can read a copy while it is active.

After updating, log out and back in so `wl-clip-persist` starts with the
password manager exclusion. Other clipboard managers can keep their own
copies if they ignore the hint. Closing the launcher leaves `rbw` in charge
of its own lock timer and encrypted database.

## Sharing your screen

Chat apps, password managers, notifications and the island are black in every picture another program takes of your screen. This is always on. It doesn't wait for kuwai to notice a share, so the first picture and the first change after a pause are covered as well. You still see everything on your own screen.

**What is covered**

- Windows of Telegram, Signal, Discord, Vesktop, ZapZap, Slack, Element, Fractal, Beeper, Bitwarden, KeePassXC, 1Password and Proton Pass, and password prompts from GnuPG and the keyring. They stay black while they close.
- Notifications, the island and everything that opens from it (the launcher, Control Center, the Notification Centre), the assistant, sticky notes, Mission Control and the approval question for an agent.
- One shared window: only that window is sent. If it is one of the apps above, it is black.

While somebody watches, kuwai also mutes ordinary notifications, and it says so once. Through the screen-share dialog that starts as you choose what to share and ends with the share. A recorder that doesn't use the dialog mutes them after about 3 seconds. The recorders kuwai knows by name count until they close; any other counts until it has taken no picture for a minute.

**Your own screenshots still show everything**

The screenshot keys, the colour picker and the screenshot buttons in games lift the cover for the moment they need, at most 4 seconds, or a minute for a page longer than the screen. If somebody is watching, the cover stays on and your screenshot has the black boxes too. To take a picture with a command of your own, put `kuwai uncover` in front:

```sh
kuwai uncover grim ~/desk.png
```

**What is not covered**

- Chat or a password manager in a browser tab, and chat apps that aren't in the list above, such as Teams or a web app you made yourself.
- Sound, and any file, link or text you share yourself.
- Your real screen: a photo of it, a projector or TV you plug in, and recorders that read the picture straight from the graphics card, such as `gpu-screen-recorder` recording a whole screen.
- Menus and tooltips that open outside their own window. Hyprland 0.57.2 puts the black box for a private app's menu in the wrong place on any screen that isn't at the top left of your layout, so a menu there can be seen. A tooltip that reaches past the edge of a kuwai panel is not covered on any screen. Messages and notifications are never in one.
- A line one pixel wide at the edge of a black box, or a few pixels at its rounded corners, can show the colour underneath. No text or picture gets through.
- If another program starts to record without the share dialog in the same moment as your own screenshot, or while Mission Control is open, it can get pictures without the cover until kuwai tells the two apart. Mission Control lifts it for windows only.
- After a minute without a new picture, a recorder kuwai doesn't know by name no longer counts as watching. The cover stays on, but a screenshot of yours lifts it for everyone.

`I'm not sharing` in the Notification Centre ends the mute if a share looks stuck. The covers stay.

`tests/hypr/test_privacy.lua` checks the rules, and `kuwai-sandbox-session scenario share-cover` checks real pictures, as a recorder, through the share dialog and as a call in Chrome ([AGENT-OS.md](../AGENT-OS.md)). They were checked on one laptop with Hyprland 0.57.2, not on every graphics card or with every meeting app.

## Logging in

- **Your account (Settings → Account):** nothing in kuwai changes your account as root. The name and the picture go to AccountsService (`SetRealName`, `SetIconFile`), which asks polkit; the picture is also `~/.face`, which the login screen copies at your next login and kuwai's lock screen shows. Fingerprints go to fprintd, which asks polkit. The password goes to the system's own `passwd` through PAM: the two passwords reach the helper on stdin and `passwd` through a pseudo-terminal, never a file, an argument or a log, and the reply the shell sees is only what PAM said, with both passwords cut out of it. When your login keyring isn't changed by PAM itself, the helper changes it with the old and the new password over the session bus, or says it kept the old one. `tests/test_kuwai_account.py` runs it against a stand-in `passwd` and stand-in services on a private bus.
- **Automatic login:** kuwai's login screen never logs anyone in by itself. The opt-in locked start (`kuwai greeter locked on`, [BOOT.md](../BOOT.md)) does open your session at boot, but behind your lock screen: Hyprland starts locked, only your password opens it, notifications and event titles stay hidden until then, and a start whose lock doesn't come up ends at the login screen. Otherwise Settings → Account only reads whether something else does (greetd's `initial_session`, a getty `--autologin`, AccountsService, SDDM or LightDM). Turning it on is left to an administrator on purpose: anyone who turns on the computer becomes you, and your login keyring stays locked until you type the password anyway.
- **Groups:** Settings → Account names the groups that give every app you run more than your own files: `docker`, `lxd`, `incus`, `libvirt`, `disk` and `shadow` are as good as root without a password; `wheel` and `sudo` are root with it; `input` reads every key you press. Leaving one is `sudo gpasswd -d $USER GROUP`, then log out and back in.

## Hardening enforced by tests

- **Untrusted text (`tests/security/test_text_format.py`):** external strings (titles, notification text, tool output) render as `Text.PlainText` or sanitised markup with no remote `<img>` fetches.
- **Links (`tests/security/test_links.py`):** opened links pass through `Links.safeLink` (web and mail schemes only).
- **Commands:** values are passed as `argv`, never interpolated into shell strings; process termination from the launcher checks process identity so reused PIDs cannot be hit.
- **Releases (`tests/release/`, `tests/recovery/test_release_refs.py`):** `kuwai-setup` and `kuwai update-self` take only a `v*` tag signed by a key in `release-signers/` (a keyring of those keys alone, in a temporary `GNUPGHOME`) whose every file matches the signed `kuwai-tree-sha256`, and run nothing from it before that; `update-self` also refuses any tag whose target commit moves after first sight. Unsigned tags, plain tags, other keys, a missing or wrong digest, a renamed tag, and an empty `release-signers/` are each refused.
- **Root's copy (`tests/release/test_root_copy.py`):** root copies the checked release, then checks its own copy (`gpgv` against the fingerprints it keeps, every file's digest); a file changed after the check, a swapped tag, an untrusted key, an older release, a name with a control character, or a link out of the tree installs nothing. Root's keys change only through releases: one signed by a trusted key that adds a key, then one signed by the new key that drops the old; a tag signed by the dropped key is refused. The root scripts refuse a clone without `--trust-clone`.
- **Update prompt (`tests/root/test_update_root.py`):** the helper runs only the transaction named on its command line; a package set that changes between the prompt and the run is refused before anything is installed.
- **Login screen undo (`tests/greeter/test_receipt.py`):** restores only what the root-owned receipt lists, from kept copies that still match it.
- **Root helper and installer (`tests/root/`, `tests/install/`):** hostile paths, `..` traversal, and symlinks are refused before touching files; uninstall restores pre-install state.

## Known limitations and accepted boundaries

- **Same-user trust boundary:** `VoxtypeHost` loads voxtype QML from `$XDG_DATA_HOME/voxtype/quickshell` when voxtype is installed, and `kuwai-auth.service` is a user unit. Both run under the same user account as the main shell; pinning `shell-auth/` via `kuwai auth pin` protects the prompt code itself.
- **The first install trusts `kuwai-setup` itself:** it comes from your clone (or the AUR package, which makepkg checked against the release key), and that first run names the release keys and supplies the verifier root runs. Check the fingerprint it prints against the published one. Root's re-check covers a checked folder changed after `kuwai-setup` checked it; from the second release on, root checks with its own verifier and its own keys.
- **Not yet formally qualified across all hardware:** live lock-screen failure recovery on every GPU/compositor crash mode, screen-share covers with every graphics card and meeting app, and an independent audit of the optional Ollama assistant's tool execution.
- **Full-disk encryption:** kuwai does not replace OS-level disk encryption.

Report vulnerabilities privately as described in [SECURITY.md](../../SECURITY.md).
