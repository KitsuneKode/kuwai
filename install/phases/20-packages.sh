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

new=()
for p in "${kept[@]}"; do grep -qx -- "$p" <<<"$installed" || new+=("$p"); done
ok "${#kept[@]} packages wanted, ${#new[@]} not installed yet"
[ ${#new[@]} = 0 ] || say "  new: ${new[*]}"
flags=(-Syu --needed)
[ "$KUWAI_YES" = 0 ] || flags+=(--noconfirm)
if [ -n "$KUWAI_TARGET" ] || [ "$KUWAI_DRY" = 1 ]; then
    live "$KUWAI_PACMAN" "${flags[@]}" "${kept[@]}"
    exit 0
fi
"$KUWAI_PACMAN" "${flags[@]}" "${kept[@]}" || die "pacman didn't finish the transaction, so nothing after it ran (kuwai-installer --resume tries again)"
for p in "${new[@]}"; do record_pkg "$p"; done
summary_add installed "${#new[@]} packages (profile $KUWAI_PROFILE)"
