#!/usr/bin/env bash
set -euo pipefail
HERE="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
# shellcheck source=install/helpers/logging.sh
. "$HERE/../helpers/logging.sh"

for leaf in cpu-microcode gpu-nvidia gpu-vulkan-vaapi laptop-power display-ddc wireless-regdom bluetooth known; do
    run_logged "hardware: $leaf" "$HERE/$leaf.sh" || die "hardware: $leaf stopped (above)"
done
