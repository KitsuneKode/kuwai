# Packages: one layer, one builder per job

kuwai should be the one place you find, install, remove and update software: the launcher (`+ name`), the Software Update panel and `kuwai pkg` in a terminal. This page says what each tool does today, where they get in each other's way, what kuwai owns and what it hands to others, and what the `t3/packages` branch changed.

Facts are from this machine on 2026-11-30 (kuwai `main` `75b5b723`).

## Paru and kuwai: different jobs on the same two programs

Underneath, both run the same two programs: `makepkg`, as you, turns a recipe (PKGBUILD) into a package file, and `pacman`, as root, installs it. What sits on top of them differs.

- **paru** is a general AUR helper. It searches, resolves chains of AUR dependencies, clones recipes into `~/.cache/paru/clone`, shows a diff in a pager, builds and calls `sudo pacman`. It needs a terminal for its questions and its password.
- **kuwai-update** is a reviewed updater with no terminal. It clones recipes into `~/.local/share/kuwai-data/aur/<base>`, shows the review card, and builds the exact commit you approved in a throwaway worktree under `~/.cache/kuwai/builds/`. It installs through `kuwai-update-root` with one password, and the prompt names the whole transaction.

How the owner uses them, from `pacman -Qm`, `/etc/paru.conf` and `/var/log/pacman.log`:

| | |
|---|---|
| paru | 2.2.1 from `chaotic-aur`. Stock `/etc/paru.conf` (`PgpFetch`, `Devel`, `Provides`, `CleanAfter`), no `~/.config/paru`. Its clone folder is empty. **pacman.log has no install from paru's cache.** |
| who built what | 1,510 installs from `~/.cache/yay` (yay is gone now), 97 from `~/.cache/rice/aur` (kuwai's old name), 45 from `~/.cache/kuwai/builds`, and every one since 26 Nov from `/var/tmp/kuwai-update-root-*` (the helper's checked copies). |
| foreign packages | 38. Eleven have a kuwai install receipt (`aur-installed.json`). |

So paru is installed but isn't the owner's builder: kuwai is. paru is used only for:

1. `paru -Qua` in `kuwai-update check`, to learn which AUR packages are behind;
2. the "update in a terminal" fallback in Software Update (`paru -Syu`);
3. until this branch, `kuwai-pkgs install --aur`. That path is gone: the launcher sends an AUR install to the review card.

kuwai keeps its own builder because of what its review promises. "What you read is what is built" needs a pinned commit, and paru fetches and merges its clone just before it builds. "One password, and the prompt names the transaction" needs the root half to be kuwai-update-root, and paru calls sudo itself. Both promises would need a wrapper around paru as big as the builder it replaces.

**Answer:** they aren't the same tool, and kuwai shouldn't have two builders. kuwai builds what you reviewed. paru stays for the two things kuwai doesn't do, AUR-only dependency chains and importing a recipe's PGP keys, and kuwai already sends those to a terminal ("needs AUR packages first: update it in the terminal with an AUR helper"). Reusing paru's clone and cache doesn't pay off here: both are empty, and they've never built anything on this machine.

## What each tool does today

| Tool | Does | Root | Cache it owns |
|---|---|---|---|
| `pacman` | Arch repositories (`core`, `extra`, `multilib`, `chaotic-aur`, `cidercollective`, `rex`), installs package files | itself | `/var/cache/pacman/pkg` (881 MB), pruned weekly by `paccache.timer` |
| `paru` | AUR search, dependency chains, its own review in a pager, `-Qua` | `sudo` | `~/.cache/paru` (empty clone folder) |
| `kuwai-update` | Check (repo + AUR + Flatpak + Arch news), review, approve or trust, hold, build as you, run the job (`systemd-run`, sleep held off), storage report and cleanup | through `kuwai-update-root` | recipes `~/.local/share/kuwai-data/aur`, builds `~/.cache/kuwai/builds` (1.5 GB), artifacts `~/.cache/kuwai/artifacts` (976 MB) |
| `kuwai-update-root` | Root's half: `pacman -Syu` against a plan token, `--asdeps` build dependencies, `-U` of digest-checked copies, `paccache`, `.pacnew`; with this branch also add, remove and repository | is root (pkexec, root-owned copy under `/usr/local/lib/kuwai`) | none |
| `kuwai-pkgs` | Launcher search (pacman `-Ss` + AUR RPC), the installed list; with this branch `kuwai pkg` | through kuwai-update | none |
| `flatpak` | Apps and runtimes; updated by kuwai-update per installation | system installation only | its own repo |
| Software Update panel, launcher `+` | The UI over kuwai-update | | |

## Where they overlap or conflict

- **Two AUR builders.** A package installed through paru (or the old yay) has no kuwai receipt, so its next kuwai review is the whole recipe. That's safe but a nuisance. Neither tool sees what the other has reviewed.
- **Two (three) caches.** paru's clone folder, kuwai's builds and artifacts, and pacman's own cache, each with its own retention. pacman's is pruned twice: by `paccache.timer`, and by `kuwai-update --prune-cache` when Settings asks.
- **Two review flows.** paru's pager diff and kuwai's card. The terminal route (`paru -Syu` from Software Update's fallback) skips kuwai's plan token, reviews and receipts entirely.
- **Detection and building disagree on where the recipe comes from.** `paru -Qua` decides what is behind, and kuwai's clone decides what gets built. They agree only because both read the AUR. Without paru, kuwai falls back to the AUR RPC and lists AUR updates read-only.
- **Omarchy, if kuwai runs on top of it.** Omarchy's pacman guard is an ALPM pre-transaction hook (`00-omarchy-update-guard.hook`). It aborts any `-Su` that wasn't started with `OMARCHY_UPDATE_PACMAN=1`, and that includes kuwai-update-root's. Omarchy's own `omarchy update` builds AUR packages with `yay -Sua --noconfirm`, unreviewed: a third builder. On Omarchy, kuwai should hand the Arch upgrade to `omarchy update` (or, as Omarchy's own helpers do, run root's `pacman -Su` with that variable, which skips Omarchy's migrations). It should also stop Omarchy's yay pass from touching packages kuwai holds receipts for. Not built: see "Next".

## Needless builds, and what this branch does about them

1. **A copy of what is installed, kept as "rollback".** `~/.cache/kuwai/artifacts` held devin-desktop-next 3.15.1014, localsend-bin 1.19.0-2, opencode-beta 2.4.2-1, cursor-bin 3.32.10-1, cli-proxy-api-bin 8.1.8-1, grok-bot-bin 1.3.0-1 and t3code-nightly-bin 20261127: 976 MB, each one exactly the version pacman has installed. `ARTIFACT_KEEP = 1` kept the newest batch, which is always the version just installed, and dropped the older one when the next install landed. So it never held a rollback. **Now:** an installed build is released along with its sources. At the end of every run, kept batches whose packages are all installed at exactly that version go. A batch of an older version stays, because that one is a rollback, under the same 1 GiB cap.
2. **A finished build, built again.** antigravity 2.36.0, opencode-beta 2.4.3, t3code-nightly 20261130 and voxtype-bin 1.3.2 were built and never installed (cancelled at the password prompt, or the install failed). The next run rebuilt each one from scratch. **Now:** a successful build writes `.kuwai-built.json` (commit, outputs, sha256 of each package file). The next run installs that build instead of building again, but only if the worktree is still clean at the same reviewed commit and every file still hashes to what was recorded. A reused build needs no build dependencies either. Today's four builds predate the marker, so they are built once more, and from then on they're reused.
3. **A version that's installed already.** A package installed elsewhere at the recipe's version (by paru or pacman `-U`) was built and then thrown away by `pacman -U --needed`. **Now:** the version the recipe builds (`epoch:pkgver-pkgrel` from `.SRCINFO` at the approved commit) is compared with `pacman -Q`. The same version isn't built, and the run says "is installed already: nothing to build". Development packages (`-git`, `-svn`…, or any PKGBUILD with a `pkgver()`) are always built, because only a build can tell their version.
4. **`-bin` packages.** A `-bin` "build" compiles nothing: it downloads upstream's binary, copies it into place and compresses the result (the 280 MB t3code and devin packages take most of their time in zstd). It can't be skipped without a prebuilt repository. `chaotic-aur` is already enabled and trusted here, and it ships signed builds of four packages the owner builds by hand: `localsend` (owner builds `localsend-bin`), `pear-desktop` (`pear-desktop-bin`), `nohang` (`nohang-git`), `pokego-git` (`pokego-bin`). Switching to those means no build at all, and they update with Arch under the plan token. The trade-off is trusting chaotic-aur's builders rather than reading the recipe. Not done here (it's an install and a removal); see "Next".

## The design: what kuwai owns, what it delegates

```
launcher "+ name" ──┐
kuwai pkg …        ─┼─▶ kuwai-update start   (one job: systemd user unit, sleep held off,
Software Update    ──┘        │               events in $XDG_RUNTIME_DIR/kuwai/update.jsonl)
                              │ as you: AUR review, clone, makepkg, only what isn't built or installed
                              └─▶ pkexec kuwai-update-root upgrade=… add=… remove=… install=… repo=…
                                     root-owned, the prompt names all of it, runs only pacman / pacman-key
```

**kuwai owns**

- **The review.** A pinned commit, the diff against the installed receipt, the lines worth a look, routine version bumps, approve, trust and hold.
- **The interface.** The launcher, the review card, the run view, and `kuwai pkg` (one job, so a terminal and the panel see the same thing).
- **Safety.** The prompt names the transaction (plan token), and the sync goes to a staged copy of the databases (below). The root half is root-owned and refuses anything the prompt didn't name. A removal never takes what the system needs to start. The job lives outside the shell. Snapshots belong here too, but the root filesystem here is ext4 with no snapper, so there is nothing to call. Where btrfs and snapper exist, one snapshot before the root step is the next safety step (Omarchy does this).
- **Notifications.** The notch's "Updated / Partly updated / Update stopped", and the badge.
- **Receipts.** What was installed, from which commit.

**kuwai delegates**

- **Dependency resolution** to pacman: build dependencies with `-S --asdeps`, and the runtime dependencies of a built package by `pacman -U` itself.
- **AUR-only dependency chains and PGP key import** to paru, in a terminal. This happens rarely, and kuwai says so when it does.
- **Building** to makepkg. kuwai's builder runs only because the review pins a commit, and with this branch it never runs for something built or installed already.
- **Cache retention** of pacman's cache to `paccache` (keep 2 versions, drop uninstalled).
- **Apps** to Flatpak (sandboxed and signed: updated without review), and firmware to fwupd (below).

## One interface

```
kuwai pkg search QUERY                   Arch's repositories, then the AUR
kuwai pkg info NAME                      where it comes from, version, what kuwai holds of it
kuwai pkg install NAME [--aur]           Arch: one password, the prompt says add=NAME
                                         AUR: its build files in the terminal (or the card), then built and installed
kuwai pkg remove NAME                    pacman -Rs, through the same job
kuwai pkg installed                      what you installed yourself
kuwai pkg repo list                      pacman repositories and Flatpak remotes
kuwai pkg repo add NAME SERVER FINGERPRINT
                                         a signed pacman repository, last in pacman.conf, its key received
                                         by fingerprint and locally signed; old pacman.conf saved first
kuwai pkg repo add --flatpak NAME URL    a Flatpak remote for you (.flatpakrepo over https)
```

In a terminal, `kuwai pkg` follows the job to its end (`kuwai-update follow`). Anything else gets JSON. The launcher's `+` mode installs and removes Arch packages through the same job (↵ arms, ↵ again starts it, and the island shows the run), and sends AUR packages to the review card, as before. The terminal and `sudo` route in `kuwai-pkgs` is gone.

New in the root half: `add=` (`pacman -S --needed`, against the databases as they are, so never a partial upgrade), `remove=` (`pacman -Rs`, never `base`, `pacman`, `glibc`, `systemd`, `polkit`, `sudo`, `filesystem` or the running kernel's package), and `repo= server= key=` (https only; `$repo`/`$arch` are the only variables; a 40-digit fingerprint; `SigLevel = Required`; appended last, so the repository never outranks Arch's).

Adding a repository trusts its key for every repository. That is how pacman's keyring works (chaotic-aur's own instructions do the same), and the password prompt names the key.

## Other layers with the same problem

- **Firmware (fwupd 2.1.10 is installed).** Nothing in kuwai shows firmware updates, and no `fwupd-refresh.timer` runs here. Omarchy runs `fwupdmgr refresh && sudo fwupdmgr update` inside its update. For kuwai: `check` reads `fwupdmgr get-updates --json` (no root), the panel gets a firmware row, and applying it goes through fwupd's own polkit actions. It is a separate step and never part of the pacman transaction.
- **Flatpak.** kuwai updates both installations. `flathub` is configured for you and system-wide, so an app can sit in both, and the launcher's `+` doesn't search Flatpak. A search that joins `flatpak search` results, and one installation by default (yours), would remove that duplication. `kuwai pkg repo add --flatpak` adds remotes only for you.
- **mise and language toolchains.** mise comes from pacman (the binary), and `mise up` updates its tools under `~/.local/share/mise`. rustup, fnm, bun, pnpm and `cargo install` each update themselves. Nothing tells you any of them are behind. Omarchy runs `mise up` in its update. For kuwai: a "Developer tools" row from `mise outdated --json`, updated as you (no root, no review: these are upstream release binaries pinned by mise's lockfile).
- **Kernels.** `linux-zen` and `linux-zen-headers` are held together here (kuwai hold), and DKMS modules (`lenovolegionlinux-dkms-git`) depend on both. A kernel, its headers and its DKMS modules must move as one: hold and release them as a family, and after the update keep the existing "restart: the running kernel's modules are gone" notice.
- **Caches.** pacman's cache (881 MB, pruned twice), kuwai's builds and artifacts, and paru's clone folder. One retention rule for each, written down once, in `kuwai-update storage`.

## Safety items from the 2026-11-29 audit

| # | What | Here |
|---|---|---|
| G3 | `kuwai-update-root` ran a live `pacman -Sy` before it checked the plan token, so a refused plan left the databases synced: a partial upgrade waiting to happen. | **Fixed.** The sync goes to a copy (`/var/lib/kuwai/sync-*`, root's own), the plan is resolved there, and only a match puts the copies in place, file by file, under pacman's own `db.lck`. The plan is then checked once more against the live databases before `-Su`. A refusal leaves them as they were. |
| G6 | The updater waited for its root helper with no deadline. | **Fixed for the handshake.** An unanswered password prompt ends the wait after 10 minutes ("Nobody answered the password prompt…", nothing changed). A helper that vanishes mid-step is reported as "stopped before it said how it went", not as a failure: the run reconciles built packages against pacman's own records and keeps a build that didn't land, so the next run installs it without building. The long pacman steps keep the helper's own 4-hour bound. |
| G4 | Migration rollback can delete its own backup after a failed restore (`bin/kuwai-migrations`). | Not in the package layer: left for its own change. |
| G5 | The installer creates the new state folder before the legacy-state guard runs (`install.sh`, `kuwai-migrations`). | Not in the package layer: left for its own change. |
| G7 | Sweep's partial-result flags are dropped (`bin/kuwai-sweep`). | Not in the package layer, and it needs sweep's status schema: left for its own change. |

## Before it is live

- The root half changed. Until this is promoted and `kuwai update install-helper` installs the new helper, the installed one differs from the checkout, so updates fall back to one password per step (`pkexec pacman …`). In that mode add and remove work, but adding a repository is refused, because it goes only through the helper.
- The panel joins a job started from a terminal only when it is already running at shell start. A `kuwai pkg install` started while the panel is open shows up after the next check.

## Next (not built)

- **Rollback for AUR packages through pacman's cache:** the helper copies an installed package into `/var/cache/pacman/pkg`, so `paccache -rk2` keeps two versions and `pacman -U` (or `downgrade`) rolls back. That gives one cache and one rule for repo and AUR packages alike.
- **Prefer the repository build** when an enabled repository ships the package (the four above): offer "switch to the chaotic-aur build" on the review card.
- **Omarchy:** detect its guard, and route the Arch upgrade through `omarchy update`.
- **AUR dependency chains** in kuwai's builder (build order, `--asdeps` installs of AUR dependencies, each reviewed), so paru is never needed.
- **Firmware, mise and Flatpak search** rows, as above.
