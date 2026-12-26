#!/usr/bin/env bash
set -euo pipefail
# shellcheck source=install/hardware/lib.sh
. "$(dirname "$(readlink -f "$0")")/lib.sh"

if ! compgen -G "${KUWAI_HW_SYSFS:-/sys}/class/bluetooth/hci*" >/dev/null; then
    ok "Bluetooth: none here"
elif grep -qx bluez <<<"$(pkg_installed)"; then
    ok "Bluetooth: bluez was here already, so its service stays as you have it"
else
    queue_pkg bluez bluez-utils
    queue_unit bluetooth.service
    ok "Bluetooth: its service starts with the computer"
fi
