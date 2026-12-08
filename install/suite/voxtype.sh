#!/usr/bin/env bash
set -euo pipefail
# shellcheck source=install/suite/lib.sh
. "$(dirname "$(readlink -f "$0")")/lib.sh"

backend() {
    local vm vendors
    vm=$("$KUWAI_HW" vm 2>/dev/null || true)
    vendors=$("$KUWAI_HW" gpu 2>/dev/null | paste -sd' ' - || true)
    if [ "$vm" != no ] && [ -n "$vm" ]; then echo cpu-int8; return; fi
    case " $vendors " in
        *" nvidia "*|*" amd "*|*" intel "*) echo gpu ;;
        *) echo cpu-int8 ;;
    esac
}

suite_configure() {
    local b
    b=$(backend)
    if [ "$b" = gpu ]; then
        act voxtype setup gpu --enable && ok "voxtype: GPU acceleration on (it picks Vulkan or CUDA itself)"
    else
        act voxtype setup gpu --disable || true
        ok "voxtype: CPU; a small int8 model keeps it quick there (voxtype setup model)"
        summary_add note "voxtype runs on the CPU: pick a small int8 model with voxtype setup model"
    fi
    act voxtype setup systemd >/dev/null || warn "voxtype: its user service wasn't set up (voxtype setup systemd)"
    act voxtype setup quickshell >/dev/null || warn "voxtype: its HUD files weren't copied (voxtype setup quickshell)"
    user_place_text "$USER_CFG/systemd/user/voxtype.service.d/kuwai-osd.conf" \
        "$(printf '[Service]\nEnvironment=VOXTYPE_OSD_HOST=%%t/kuwai/voxtype-host.pid')"
    ok "voxtype: its HUD is drawn by the island (VOXTYPE_OSD_HOST)"
    first_run_unit voxtype.service
}

act() {
    if [ "$KUWAI_DRY" = 1 ]; then printf '  would: %s\n' "$*"; else "$@"; fi
}

suite_main voxtype "$@"
