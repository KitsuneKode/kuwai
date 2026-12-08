#!/usr/bin/env bash
set -euo pipefail
# shellcheck source=install/hardware/lib.sh
. "$(dirname "$(readlink -f "$0")")/lib.sh"

if ! hw_yes wireless; then
    ok "Wi-Fi: none here"
    exit 0
fi
queue_pkg wireless-regdb
code=$(hw regdom)
if [[ $code =~ ^[A-Z]{2}$ ]] && [ "$code" != 00 ]; then
    put_text etc/modprobe.d/kuwai-regdom.conf 0644 "options cfg80211 ieee80211_regdom=$code"
    ok "Wi-Fi: regulatory domain $code (from the time zone), so every channel allowed there is used"
else
    warn "Wi-Fi: no country from the time zone; the world domain stays (set it with: iw reg set XX)"
fi
