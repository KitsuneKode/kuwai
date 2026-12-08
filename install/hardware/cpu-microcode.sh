#!/usr/bin/env bash
set -euo pipefail
# shellcheck source=install/hardware/lib.sh
. "$(dirname "$(readlink -f "$0")")/lib.sh"

if in_vm; then
    ok "microcode: a virtual machine gets it from its host"
    exit 0
fi
case $(hw cpu) in
    intel) queue_pkg intel-ucode; ok "microcode: intel-ucode" ;;
    amd) queue_pkg amd-ucode; ok "microcode: amd-ucode" ;;
    *) warn "microcode: neither Intel nor AMD, none queued" ;;
esac
