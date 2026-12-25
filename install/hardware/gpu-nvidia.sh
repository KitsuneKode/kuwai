#!/usr/bin/env bash
set -euo pipefail
# shellcheck source=install/hardware/lib.sh
. "$(dirname "$(readlink -f "$0")")/lib.sh"

case $(hw nvidia-gsp) in
    none) ok "NVIDIA: none here"; exit 0 ;;
    no)
        warn "NVIDIA: this GPU is older than Turing, so the open kernel modules don't drive it; its legacy driver isn't in Arch's repositories and nothing is installed for it (nouveau stays)"
        summary_add skipped "NVIDIA driver: the GPU is older than Turing (legacy driver from the AUR, by hand)"
        exit 0 ;;
esac
queue_pkg nvidia-open-dkms nvidia-utils egl-wayland libva-nvidia-driver
headers=0
while IFS= read -r k; do
    [ -n "$k" ] || continue
    queue_pkg "$k-headers"
    headers=1
done < <(hw kernels)
[ $headers = 1 ] || warn "NVIDIA: no installed kernel found, so no kernel headers queued (DKMS needs them)"
ok "NVIDIA: open kernel modules (GSP), with headers for each kernel (they handle sleep themselves)"
summary_add installed "NVIDIA open kernel modules (nvidia-open-dkms)"
