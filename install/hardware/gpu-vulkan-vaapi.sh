#!/usr/bin/env bash
set -euo pipefail
# shellcheck source=install/hardware/lib.sh
. "$(dirname "$(readlink -f "$0")")/lib.sh"

vendors=$(hw gpu)
if in_vm; then
    queue_pkg mesa
    ok "graphics: mesa (a virtual machine's display)"
    exit 0
fi
any=0
for v in $vendors; do
    case $v in
        intel) queue_pkg mesa vulkan-intel intel-media-driver; ok "graphics: Intel Vulkan and VA-API video decode"; any=1 ;;
        amd) queue_pkg mesa vulkan-radeon; ok "graphics: AMD Vulkan and VA-API video decode (mesa)"; any=1 ;;
        nvidia) any=1 ;;
    esac
done
[ $any = 1 ] || { queue_pkg mesa; warn "graphics: no GPU recognised, mesa only"; }
