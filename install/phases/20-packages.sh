#!/usr/bin/env bash
set -euo pipefail
HERE="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
INSTALL=$(dirname "$HERE")
REPO=$(dirname "$INSTALL")
# shellcheck source=install/helpers/logging.sh
. "$INSTALL/helpers/logging.sh"
# shellcheck source=install/helpers/queue.sh
. "$INSTALL/helpers/queue.sh"
# shellcheck source=install/helpers/receipt.sh
. "$INSTALL/helpers/receipt.sh"
KUWAI_PROFILE=${KUWAI_PROFILE:-desktop}
KUWAI_SUITE=${KUWAI_SUITE:-}
KUWAI_YES=${KUWAI_YES:-0}

step "Packages (one transaction)"
wanted() {
    queue_read "${KUWAI_PKG_QUEUE_FILE:-/dev/null}"
    pkg_file_names "$REPO/packages/core.txt"
    pkg_file_names "$REPO/packages/fonts.txt"
    profile_packages "$KUWAI_PROFILE" "$REPO/packages/profiles"
    local s
    for s in ${KUWAI_SUITE//,/ }; do "$INSTALL/suite/$s.sh" packages; done
    [ "${KUWAI_NO_GREETER:-0}" = 1 ] || printf '%s\n' greetd rsync
    [ "${KUWAI_NO_PLYMOUTH:-0}" = 1 ] || printf '%s\n' plymouth
}

list=$(wanted) || die "the package list couldn't be read (above)"
all=()
while IFS= read -r p; do
    [ -n "$p" ] || continue
    if pkg_valid "$p"; then all+=("$p"); else warn "skipped $p: not a package name"; fi
done < <(printf '%s\n' "$list" | awk 'NF && !seen[$0]++')

installed=$(pkg_installed)
dropped=$(mktemp)
trap 'rm -f -- "$dropped"' EXIT
kept=()
while IFS= read -r p; do [ -n "$p" ] && kept+=("$p"); done < <(queue_filter "$installed" "${all[@]}" 2>"$dropped")
while IFS= read -r line; do
    [ -n "$line" ] || continue
    warn "$line"
    summary_add skipped "package $line"
done <"$dropped"

replay=0
live_run() { [ -z "$KUWAI_TARGET" ] && [ "$KUWAI_DRY" = 0 ]; }
if live_run; then
    if [ "$EUID" = 0 ]; then
        [ ! -e /var/lib/pacman/db.lck ] && [ ! -L /var/lib/pacman/db.lck ] || die "Another package operation holds the lock. Wait for it to finish, then resume."
        before=$KUWAI_KEEP/queue/before
        private_path "$before" || exit 1
        if [[ $(receipt_field pacman started 3) =~ ^[0-9a-f-]{36}$ && -f $before ]]; then
            replay=1
        else
            find /usr /var/lib/pacman/local -xdev -print0 >"$before"
            sync -- "$before" "$KUWAI_KEEP/queue"
        fi
        receipt_set pacman started "$(< /proc/sys/kernel/random/boot_id)"
    fi
    "$KUWAI_PACMAN" -Sy || die "couldn't fetch Arch's package lists, so no package was installed. Check the network, then: kuwai-installer --resume"
    offered=$("$KUWAI_PACMAN" -Ssq 2>/dev/null || true)
    if [ -n "$offered" ]; then
        needed=$(pkg_file_names "$REPO/packages/core.txt"; pkg_file_names "$REPO/packages/fonts.txt")
        there=(); lost=()
        for p in "${kept[@]}"; do
            if grep -qx -- "$p" <<<"$offered"; then there+=("$p")
            elif grep -qx -- "$p" <<<"$installed"; then :
            elif grep -qx -- "$p" <<<"$needed"; then lost+=("$p")
            else
                warn "$p isn't in your repositories, so it's left out"
                summary_add skipped "package $p: not in your repositories"
            fi
        done
        [ ${#lost[@]} = 0 ] || die "your repositories don't have ${lost[*]}, which kuwai needs; nothing was installed"
        kept=("${there[@]}")
    fi
fi

new=()
for p in "${kept[@]}"; do grep -qx -- "$p" <<<"$installed" || new+=("$p"); done
ok "${#kept[@]} packages wanted, ${#new[@]} not installed yet"
[ ${#new[@]} = 0 ] || say "  new: ${new[*]}"
flags=(-Syu --needed)
[ "$KUWAI_YES" = 0 ] || flags+=(--noconfirm)
if ! live_run; then
    live "$KUWAI_PACMAN" "${flags[@]}" "${kept[@]}"
    exit 0
fi
if [ "$replay" = 1 ]; then
    matches=$(/usr/bin/python3 -I "$INSTALL/helpers/package-recovery.py" "${kept[@]}") || die "Could not check the interrupted installation."
    while IFS= read -r file; do
        [ -z "$file" ] || flags+=(--overwrite "$file")
    done <<<"$matches"
fi
for p in "${new[@]}"; do record_pkg "$p"; done
if [ "$EUID" = 0 ]; then
    "$KUWAI_PACMAN" -Suw --needed --noconfirm "${kept[@]}" || die "Package download failed. Check your connection and resume."
    sync -f -- /var/cache/pacman/pkg
fi
"$KUWAI_PACMAN" "${flags[@]}" "${kept[@]}" || die "pacman didn't finish the transaction, so nothing after it ran (kuwai-installer --resume tries again)"
if [ "$EUID" = 0 ]; then receipt_set pacman started -; rm -f -- "$before"; fi
summary_add installed "${#new[@]} packages (profile $KUWAI_PROFILE)"
