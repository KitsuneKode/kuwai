#!/usr/bin/env bash
set -euo pipefail
HERE="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
INSTALL=$(dirname "$HERE")
REPO=$(dirname "$INSTALL")
# shellcheck source=install/hardware/lib.sh
. "$INSTALL/hardware/lib.sh"
KUWAI_TRUST=${KUWAI_TRUST:-0}

queue_hardware() {
    step "Hardware"
    hw summary | sed 's/^/  /'
    "$INSTALL/hardware/all.sh"
}

tune() {
    step "System settings (system/tune)"
    local skip=() installed p args=(--no-initramfs) list
    installed=$(pkg_installed)
    for p in tlp tuned tuned-ppd; do
        if grep -qx -- "$p" <<<"$installed"; then
            skip+=(power)
            warn "power: $p is installed, so power profiles stay with it"
            summary_add skipped "power profiles: $p manages power here"
            break
        fi
    done
    if in_vm; then
        skip+=(power thermald sleep-stats nvidia-rtd3)
    elif ! hw_yes laptop; then
        skip+=(sleep-stats)
    fi
    [ "$(hw cpu)" = intel ] || skip+=(thermald)
    list=$(printf '%s\n' "${skip[@]}" | awk 'NF && !seen[$0]++' | paste -sd, -)
    [ -z "$KUWAI_TARGET" ] || args+=(--root "$KUWAI_TARGET")
    [ "$KUWAI_DRY" = 0 ] || args+=(--dry-run)
    [ "$KUWAI_TRUST" = 0 ] || args+=(--trust-clone)
    [ -z "$list" ] || { args+=(--skip "$list"); ok "left out on this machine: $list"; }
    "$REPO/system/tune/install" "${args[@]}" 2>&1 | sed 's/^/  /'
    record_ran tune
    summary_add installed "system settings (tune)${list:+, without $list}"
}

case ${1:-queue} in
    queue) queue_hardware ;;
    tune) tune ;;
    *) echo "usage: 10-hardware.sh queue|tune" >&2; exit 2 ;;
esac
