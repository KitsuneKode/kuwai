# shellcheck shell=bash
HW_HERE="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"
# shellcheck source=install/helpers/logging.sh
. "$HW_HERE/../helpers/logging.sh"
# shellcheck source=install/helpers/queue.sh
. "$HW_HERE/../helpers/queue.sh"
# shellcheck source=install/helpers/receipt.sh
. "$HW_HERE/../helpers/receipt.sh"
KUWAI_HW=${KUWAI_HW:-$HW_HERE/../../bin/kuwai-hw}

hw() { "$KUWAI_HW" "$@" 2>/dev/null || true; }
hw_yes() { "$KUWAI_HW" "$@" >/dev/null 2>&1; }
in_vm() { [ "$(hw vm)" != no ] && [ -n "$(hw vm)" ]; }
