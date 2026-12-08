#!/usr/bin/env bash
set -euo pipefail
# shellcheck source=install/hardware/lib.sh
. "$(dirname "$(readlink -f "$0")")/lib.sh"

if ! hw_yes ddc; then
    ok "external monitor brightness: no external monitor connected now (ddcutil comes with a later run)"
    exit 0
fi
queue_pkg ddcutil
put_text etc/modules-load.d/kuwai-i2c-dev.conf 0644 "i2c-dev"
ok "external monitor brightness: ddcutil, with i2c-dev loaded at boot"
