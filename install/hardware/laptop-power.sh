#!/usr/bin/env bash
set -euo pipefail
# shellcheck source=install/hardware/lib.sh
. "$(dirname "$(readlink -f "$0")")/lib.sh"

if hw_yes fingerprint; then
    queue_pkg fprintd
    ok "fingerprint reader: fprintd (enrol with fprintd-enroll)"
fi
if ! hw_yes laptop || in_vm; then
    ok "power: not a laptop, nothing more queued"
    exit 0
fi
queue_pkg power-profiles-daemon upower
[ "$(hw cpu)" = intel ] && queue_pkg thermald
ok "power: power-profiles-daemon and upower$([ "$(hw cpu)" = intel ] && echo ', thermald')"
