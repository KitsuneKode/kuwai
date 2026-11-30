# Packages: one layer, one builder per job

kuwai should be the one place you find, install, remove and update software: the launcher (`+ name`), the Software Update panel and `kuwai pkg` in a terminal. This page says what each tool does, what kuwai owns and what it hands to others, and what the `t3/packages` and `t3/updater-paru-steady` branches changed.

Facts about this machine are from 2026-11-30 (kuwai `main` `75b5b723`).

## Paru builds, kuwai reviews

Underneath, everything runs the same two programs: `makepkg`, as you, turns a recipe (PKGBUILD) into a package file, and `pacman`, as root, installs it. Since the `t3/updater-paru-steady` branch, **paru is the one AUR builder** (the owner's decision, 2026-11-30), and kuwai keeps what paru doesn't give: the review card, the pinned commit, one password that names the whole transaction, receipts, and the job the panel, the launcher and a terminal all share.

How a reviewed AUR package is built:

1. kuwai's recipe clone lives in **paru's own clone folder** (`AURDEST`, else `CloneDir` in paru.conf, else `~/.cache/paru/clone/<base>`), so a terminal `paru` sees the same history. Clones kuwai made before (`~/.local/share/kuwai-data/aur`) move there the first time they're used.
2. The review card shows the commit at the AUR's head, the diff against the installed receipt, and the AUR packages it needs. You approve that commit, trust the package, or hold it.
3. The run checks out exactly the approved commit in a throwaway worktree (`~/.cache/kuwai/builds/`) and checks it: HEAD is that commit and no tracked file differs.
4. `paru -B <worktree>` builds it, with:
   - `--aururl`/`--aurrpcurl https://127.0.0.1:9`, so paru can't fetch any recipe, the reviewed one or an unreviewed dependency;
   - `--sudo /usr/bin/false`, so paru has no root step at all. A build that would need one (a missing dependency) fails instead of installing anything;
   - no `-i`: paru builds and never installs;
   - `--skipreview` (the review happened on the card), `--pgpfetch` (paru imports the recipe's reviewed `validpgpkeys`), `--rebuild`, `--noremovemake`, `--nosudoloop`;
   - `PARU_CONF` pointing at an empty config of kuwai's, so a chroot, a local repository or another sudo in yours can't change what runs. `MAKEPKG_CONF` is kuwai's build-local config (your makepkg.conf plus `!debug`).
5. After the build, the worktree is checked again. If paru, git or the recipe moved it off the reviewed commit, nothing from it is installed.
6. The package files are hashed and installed through `kuwai-update-root` (below), which copies each file, checks its digest and installs only packages the prompt named. The receipt records the commit, and paru's `AUR_SEEN` mark is set to it, so a terminal `paru` diffs from what you reviewed.

**AUR dependency chains.** A recipe that needs a package neither the system nor Arch's repositories have (read from its `.SRCINFO` on the card, from `makepkg --printsrcinfo` in the run) names the AUR package that provides it. That package gets the same review, build and checks, and is installed `--asdeps` before the build that needs it. The prompt names the whole chain (`install=` all of them, `aurdeps=` the dependencies), and the root helper installs each named package once, a dependency only as a dependency. One unreviewed link stops everything after it: "needs X from the AUR: review X first". In a terminal, `kuwai pkg install` reads each link's build files before the package's own.

**Root.** paru is never run as root and never calls sudo. Root's part stays `kuwai-update-root`, root-owned, started once with pkexec, and the password prompt names the transaction. The trade-off: kuwai doesn't use paru's `--batchinstall`/sudo path. Installs between builds of a chain go through the helper, which already holds the prompt. Routing paru's sudo calls through the helper was the other option, but it would mean translating whatever pacman command lines paru builds, which is fragile and a wider root surface. Keeping paru unprivileged and doing the ordering in kuwai is less code and keeps the property exact.

**What went.** kuwai's own `makepkg -f` builder invocation, and the "needs AUR packages first / a PGP key: use a terminal" dead end. The receipts, finished-build reuse (`.kuwai-built.json`), "installed already: nothing to build", and releasing installed builds all stay.

paru is still used for `paru -Qua` in `check`. The "update in a terminal" button and launcher action now run `kuwai pkg upgrade` (and `omarchy update` first on Omarchy), never `paru -Syu`, so there is one review path.

## What each tool does today

| Tool | Does | Root | Cache it owns |
|---|---|---|---|
| `pacman` | Arch repositories (`core`, `extra`, `multilib`, `chaotic-aur`, `cidercollective`, `rex`), installs package files | itself | `/var/cache/pacman/pkg` (881 MB), pruned weekly by `paccache.timer` |
| `paru` | kuwai's builder (`paru -B` on a reviewed worktree, no network for recipes, no root), `-Qua` for the check | never (its sudo is `/usr/bin/false` in kuwai's builds) | `~/.cache/paru/clone`: kuwai's reviewed clones too |
| `kuwai-update` | Check (repo + AUR + Flatpak + Arch news, steady channel), review, approve or trust, hold, AUR dependency chains, run the job (`systemd-run`, sleep held off), restart notice, log warnings, orphans, storage report and cleanup | through `kuwai-update-root` | builds `~/.cache/kuwai/builds`, artifacts `~/.cache/kuwai/artifacts` |
| `kuwai-update-root` | Root's half: keyring then `pacman -Su` against a plan token (from the Archive on the steady channel, security fixes from the mirrors), `--asdeps` build dependencies, `-U` of digest-checked copies (dependencies `--asdeps`), `paccache`, `.pacnew`, add, remove and repository | is root (pkexec, root-owned copy under `/usr/local/lib/kuwai`) | Archive configs and staged databases under `/var/lib/kuwai` |
| `kuwai-pkgs` | `kuwai pkg`: one search over Arch, the AUR and Flatpak (streamed to the launcher), install, remove, upgrade, orphans, the installed list, repositories | through kuwai-update | none |
| `flatpak` | Apps and runtimes; updated by kuwai-update per installation | system installation only | its own repo |
| Software Update panel, launcher `+` | The UI over kuwai-update | | |

## Where they overlapped, and what's left

- **Two AUR builders.** Gone: paru builds, kuwai reviews. A package paru installed in a terminal still has no kuwai receipt, so its next kuwai review is the whole recipe (safe, and said on the card). The other way round now works: kuwai sets paru's `AUR_SEEN` to the commit it installed.
- **Two clone folders.** Gone: one, paru's.
- **Two review flows.** The panel's terminal button used to run `paru -Syu`, which skipped the plan token, the reviews and the receipts. It now runs `kuwai pkg upgrade`. A `pacman -Syu` typed by hand gets a warning from kuwai's pacman hook (below), never a block.
- **Detection and building.** `paru -Qua` decides what is behind and kuwai's clone decides what gets built; both read the AUR. Without paru, AUR updates are listed read-only.
- **Omarchy.** Handled: see "Omarchy" below. Omarchy's own `yay -Sua --noconfirm` pass still builds unreviewed. kuwai can't stop that without editing Omarchy, so it says so here instead.
- **Caches.** pacman's cache is pruned by `paccache.timer` and, when Settings asks, by the update. paru's clone folder holds recipes only: kuwai's builds happen in their own worktrees.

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
                              │ as you: space check, AUR review (and each AUR dependency's), paru -B of the
                              │ reviewed worktree, only what isn't built or installed
                              └─▶ pkexec kuwai-update-root upgrade=… steady=… security=… install=… aurdeps=…
                                     add=… remove=… repo=…: root-owned, the prompt names all of it,
                                     runs only pacman / pacman-key
```

**kuwai owns**

- **The review.** A pinned commit, the diff against the installed receipt, the lines worth a look, routine version bumps, approve, trust and hold.
- **The interface.** The launcher, the review card, the run view, and `kuwai pkg` (one job, so a terminal and the panel see the same thing).
- **Safety.** The prompt names the transaction (plan token), and the sync goes to a staged copy of the databases (below). The root half is root-owned and refuses anything the prompt didn't name. A removal never takes what the system needs to start. The job lives outside the shell. Snapshots belong here too, but the root filesystem here is ext4 with no snapper, so there is nothing to call. Where btrfs and snapper exist, one snapshot before the root step is the next safety step (Omarchy does this).
- **Notifications.** The notch's "Updated / Partly updated / Update stopped", and the badge. After a run that changed the kernel, systemd, glibc, the graphics drivers, Hyprland or Quickshell, the notch says "restart when ready" (quietly: no prompt) and the result card names what changed.
- **After the update.** Warnings from the run's log (`.pacnew` files, failed hooks, an initramfs error) as one line; packages nothing needs any more (`pacman -Qtdq`), listed with a Remove button and removed only when you press it (in a terminal: `kuwai pkg orphans`).
- **Receipts.** What was installed, from which commit.

**kuwai delegates**

- **Dependency resolution** to pacman: build dependencies with `-S --asdeps`, and the runtime dependencies of a built package by `pacman -U` itself.
- **Building and PGP key import** to paru (`paru -B`), on the worktree kuwai checked, never for something built or installed already.
- **The system upgrade on Omarchy** to `omarchy update`.
- **Cache retention** of pacman's cache to `paccache` (keep 2 versions, drop uninstalled).
- **Apps** to Flatpak (sandboxed and signed: updated without review), and firmware to fwupd (below).

## One interface

```
kuwai pkg search QUERY [--stream]        Arch, the AUR and Flatpak at once; each row: source, installed,
                                         size (Arch) or votes (AUR); --stream: one JSON line per source
kuwai pkg info NAME                      where it comes from, version, what kuwai holds of it
kuwai pkg install NAME [--aur]           Arch: one password, the prompt says add=NAME
                                         AUR: its build files (and each AUR dependency's) in the terminal
                                         or on the card, then paru builds and the helper installs
kuwai pkg install APP --flatpak [--from REMOTE]
kuwai pkg remove NAME [--flatpak]        pacman -Rs, or flatpak uninstall, through the same job
kuwai pkg upgrade                        everything, as Software Update's button (Omarchy: its part first)
kuwai pkg orphans                        what nothing needs any more; removed if you say yes
kuwai pkg installed                      what you installed yourself
kuwai pkg repo list                      pacman repositories and Flatpak remotes
kuwai pkg repo add NAME SERVER FINGERPRINT
                                         a signed pacman repository, last in pacman.conf, its key received
                                         by fingerprint and locally signed; old pacman.conf saved first
kuwai pkg repo add --flatpak NAME URL    a Flatpak remote for you (.flatpakrepo over https)
kuwai-update channel [latest | steady [DAYS]]
```

In a terminal, `kuwai pkg` follows the job to its end (`kuwai-update follow`). Anything else gets JSON. The launcher's `+` mode runs the same streamed search: Arch rows arrive first, the AUR's and Flatpak's as they answer, in three sections. Arch packages and Flatpak apps install and remove through the same job (↵ arms, ↵ again starts it, and the island shows the run). AUR packages go to the review card.

New in the root half: `add=` (`pacman -S --needed`, against the databases as they are, so never a partial upgrade), `remove=` (`pacman -Rs`, never `base`, `pacman`, `glibc`, `systemd`, `polkit`, `sudo`, `filesystem` or the running kernel's package), and `repo= server= key=` (https only; `$repo`/`$arch` are the only variables; a 40-digit fingerprint; `SigLevel = Required`; appended last, so the repository never outranks Arch's).

Adding a repository trusts its key for every repository. That is how pacman's keyring works (chaotic-aur's own instructions do the same), and the password prompt names the key.

## Update safety (from Omarchy's update, written kuwai's way)

Omarchy's update scripts (`refs/omarchy/bin/omarchy-update*`, MIT) were read for what they check. None of their code is used.

- **Space first.** Less than 3 GB free on `/`, the cache or the clone folder, and the job stops before it fetches or changes anything.
- **archlinux-keyring first.** When the plan has a newer keyring, root installs it before `pacman -Su`, from the same synced databases and inside the same named plan. Without the helper, the per-step fallback runs `pacman -Sy archlinux-keyring` before `-Su`.
- **Orphans, restart notice, log warnings.** See "After the update" above.
- **A full upgrade by hand gets a warning.** `kuwai update install-helper` also places `/etc/pacman.d/hooks/kuwai-update-guard.hook` and `/usr/local/lib/kuwai/kuwai-pacman-guard`, root-owned, from root's checked release (or this checkout with `--trust-clone`). On any `-Su` it prints that kuwai didn't start it, unless `KUWAI_UPDATE=1` (set by kuwai-update-root) or `OMARCHY_UPDATE_PACMAN=1`. It has no `AbortOnFail` and always exits 0: a missing or broken guard prints pacman's own hook error and the upgrade goes on, so kuwai can never lock you out of pacman.

## Steady channel (opt-in)

Off by default. Software Update has a "Steady updates" switch; in a terminal, `kuwai-update channel steady [DAYS]` and `kuwai-update channel latest`.

- When it's on, Arch's own repositories (`core`, `extra`, `multilib`) come from the Arch Linux Archive as it was DAYS ago (7): `https://archive.archlinux.org/repos/YYYY/MM/DD/$repo/os/$arch`. Other repositories (chaotic-aur…) are left as they are.
- The pin is chosen when an update runs and saved after it succeeds. It only moves forward: a longer delay never takes you back.
- Packages with an Arch security advisory (security.archlinux.org's `all.json`, status Fixed) that you have installed, whose fixed version is newer than both yours and the pinned date's, are taken from the mirrors in the same run. The password prompt names them (`security=`), and the plan token covers their mirror versions. If a fix needs newer libraries than the pinned date has, the upgrade still lands and the fix waits for a later run ("Partly updated", with the reason).
- **Nothing in `/etc` changes.** Root writes its own pacman.conf for the run under `/var/lib/kuwai` (root's, 0700) from `/etc/pacman.conf`, which it only reads, and passes it with `--config`. The check side writes its prediction to `~/.cache/kuwai/pacman-steady.conf`. Switching back to latest leaves `/etc/pacman.conf` and the mirrorlist byte for byte as they were, because neither was ever written. No backup is needed because nothing is replaced. Installs from the launcher on the steady channel use the same Archive date, since the mirrors may no longer have those versions.
- The steady channel needs the root helper: the per-step fallback would hand root a pacman.conf you can write, so it refuses and says why.

## Omarchy

kuwai finds Omarchy by `omarchy-update` on PATH or its pacman guard (`00-omarchy-update-guard.hook` in `/usr/share/libalpm/hooks` or `/etc/pacman.d/hooks`). There:

- the system upgrade is `omarchy update`'s. kuwai runs no `pacman -Su` (Omarchy's guard would stop it anyway). The list says "Omarchy updates Arch packages" with a Terminal button, and a run's result says the same;
- kuwai keeps the AUR review, the paru builds, the receipts and the UI;
- the steady channel is off: Omarchy has its own channels.

## Other layers with the same problem

- **Firmware (fwupd 2.1.10 is installed).** Nothing in kuwai shows firmware updates, and no `fwupd-refresh.timer` runs here. Omarchy runs `fwupdmgr refresh && sudo fwupdmgr update` inside its update. For kuwai: `check` reads `fwupdmgr get-updates --json` (no root), the panel gets a firmware row, and applying it goes through fwupd's own polkit actions. It is a separate step and never part of the pacman transaction.
- **Flatpak.** kuwai updates both installations, and `kuwai pkg search` and the launcher's `+` now search Flatpak too. An install goes to the installation the remote is configured in, yours first; a removal to wherever the app is.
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

- The root half and the pacman hook changed. Until this is promoted and `kuwai update install-helper` installs the new helper and the hook, the installed helper differs from the checkout, so updates fall back to one password per step (`pkexec pacman …`). In that mode add and remove work, but adding a repository, installing AUR builds and the steady channel are refused, because they go only through the helper.
- The panel joins a job started from a terminal only when it is already running at shell start. A `kuwai pkg install` started while the panel is open shows up after the next check.

## Next (not built)

- **Rollback for AUR packages through pacman's cache:** the helper copies an installed package into `/var/cache/pacman/pkg`, so `paccache -rk2` keeps two versions and `pacman -U` (or `downgrade`) rolls back. That gives one cache and one rule for repo and AUR packages alike.
- **Prefer the repository build** when an enabled repository ships the package (the four above): offer "switch to the chaotic-aur build" on the review card.
- **Snapshots** before the root step where btrfs and snapper exist.
- **Firmware and mise** rows, as above.
