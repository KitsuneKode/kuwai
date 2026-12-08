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
KUWAI_TRUST=${KUWAI_TRUST:-0}
trust=()
[ "$KUWAI_TRUST" = 0 ] || trust=(--trust-clone)
as_root_live() { [ -z "$KUWAI_TARGET" ] && [ "$KUWAI_DRY" = 0 ]; }

services() {
    step "Services the hardware asked for"
    local u was n=0
    while IFS= read -r u; do
        [ -n "$u" ] || continue
        unit_valid "$u" || { warn "skipped $u: not a unit name"; continue; }
        n=$((n + 1))
        if as_root_live; then
            was=$(systemctl is-enabled "$u" 2>/dev/null || true)
            if systemctl enable "$u" >/dev/null 2>&1; then
                record_unit "$u" "${was:-unknown}"
                ok "$u enabled"
            else
                warn "couldn't enable $u"
            fi
        else
            live systemctl enable "$u"
        fi
    done < <(queue_read "${KUWAI_SERVICE_QUEUE_FILE:-/dev/null}")
    [ $n -gt 0 ] || ok "none"
}

plymouth() {
    step "Boot splash"
    if [ "${KUWAI_NO_PLYMOUTH:-0}" = 1 ]; then ok "skipped (--no-plymouth)"; summary_add skipped "boot splash (--no-plymouth)"; return 0; fi
    local args=(--no-initramfs "${trust[@]}")
    [ -z "$KUWAI_TARGET" ] || args+=(--root "$KUWAI_TARGET")
    [ "$KUWAI_DRY" = 0 ] || args+=(--dry-run)
    "$REPO/system/plymouth/install" "${args[@]}" 2>&1 | sed 's/^/  /'
    record_ran plymouth
    summary_add installed "boot splash"
}

greeter() {
    step "Login screen"
    if [ "${KUWAI_NO_GREETER:-0}" = 1 ]; then ok "skipped (--no-greeter)"; summary_add skipped "login screen (--no-greeter)"; return 0; fi
    if ! as_root_live; then live "$REPO/greeter/install" --yes "${trust[@]}"; return 0; fi
    "$REPO/greeter/install" --yes "${trust[@]}" 2>&1 | sed 's/^/  /'
    record_ran greeter
    summary_add installed "login screen (greetd)"
}

wake() {
    step "Alarms that wake the machine"
    if ! as_root_live; then live "$REPO/system/install" "${trust[@]}"; return 0; fi
    "$REPO/system/install" "${trust[@]}" 2>&1 | sed 's/^/  /'
    record_ran wake
    summary_add installed "wake alarms"
}

session() {
    step "kuwai on the login screen"
    if [ "$KUWAI_DRY" = 1 ]; then act "$REPO/system/session" "${trust[@]}"; return 0; fi
    if [ -n "$KUWAI_TARGET" ] && [ "$(id -u)" = 0 ]; then live "$REPO/system/session" "${trust[@]}"; return 0; fi
    KUWAI_SYSROOT=$KUWAI_TARGET "$REPO/system/session" "${trust[@]}" 2>&1 | sed 's/^/  /'
    record_ran session
    summary_add installed "kuwai session entry"
}

initramfs() {
    step "Boot image (once, for everything above)"
    if command -v limine-update >/dev/null 2>&1 && [ -z "$KUWAI_TARGET" ]; then
        live limine-update
    else
        live mkinitcpio -P
    fi
}

services
plymouth
greeter
wake
session
initramfs
