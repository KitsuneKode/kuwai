#!/usr/bin/env bash
set -euo pipefail
# shellcheck source=install/phases/user-env.sh
. "$(dirname "$(readlink -f "$0")")/user-env.sh"
KEEP=$KUWAI_TARGET/var/lib/kuwai/installer

failed=0
problem() { failed=1; fail "$@"; }

step "Checks"
if [ "$KUWAI_DRY" = 1 ]; then
    ok "dry run: nothing was installed, so there is nothing to check"
else
    if ! missing=$("$REPO/install.sh" --print-missing); then
        problem "Could not check the required packages."
    elif [ -z "$missing" ]; then ok "every package kuwai needs is installed"
    else while IFS= read -r p; do problem "missing: $p"; done <<<"$missing"; fi
    if KUWAI_SYSROOT=$KUWAI_TARGET "$REPO/system/session" --check >/dev/null 2>&1; then ok "kuwai is on the login screen"
    else problem "kuwai isn't on the login screen yet"; fi
    if [ "$KUWAI_TRUST" = 0 ] && [ -z "$KUWAI_TARGET" ]; then
        if [ -L "$LIB/current" ] && [ -d "$LIB/current" ]; then ok "root's copy: $(basename "$(readlink "$LIB/current")")"
        else problem "root has no checked copy of a release"; fi
    fi
    if [ -f "$KEEP/original/receipt" ]; then ok "what the installer replaced is kept in $KEEP/original"
    else problem "no receipt in $KEEP/original"; fi
    if [ -z "$KUWAI_TARGET" ] && [ ! -x "$STABLE/bin/kuwai" ]; then
        problem "The desktop is missing from this account."
    elif [ -n "${WAYLAND_DISPLAY:-}${HYPRLAND_INSTANCE_SIGNATURE:-}" ] && [ -x "$STABLE/bin/kuwai" ]; then
        "$STABLE/bin/kuwai" doctor || problem "kuwai doctor found something (above)"
    else
        ok "the desktop's own checks run in a kuwai session: kuwai doctor"
    fi
fi

section() {
    local kind=$1 title=$2 lines
    lines=$(cat "${KUWAI_SUMMARY_FILE:-/dev/null}" "$KEEP/summary" 2>/dev/null || true)
    lines=$(printf '%s\n' "$lines" | awk -F'\t' -v k="$kind" '$1 == k && !seen[$2]++ { print "  " $2 }')
    [ -n "$lines" ] || return 0
    printf '\n%s\n%s\n' "$title" "$lines"
}
step "Summary"
section installed "Installed"
section skipped "Left out"
section note "Worth knowing"
if [ -f "$KEEP/original/receipt" ]; then
    pkgs=$(awk -F'\t' '$1 == "pkg"' "$KEEP/original/receipt" | wc -l)
    [ "$pkgs" = 0 ] || printf '\n  %s packages were new; kuwai-installer --undo lists them\n' "$pkgs"
fi
printf '\nTo restore the previous setup, run kuwai-installer --undo.\nPackages, the checkout, your settings, notes and logs stay. Root keeps its release and any pinned password prompt.\n'
printf '  (root'"'"'s part alone: sudo %s/current/install/apply-system.sh --undo; yours alone: install.sh --uninstall)\n' "$LIB"
[ -z "${KUWAI_INSTALL_LOG:-}" ] || printf 'The full log: %s\n' "$KUWAI_INSTALL_LOG"
exit "$failed"
