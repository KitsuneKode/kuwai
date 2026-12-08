# shellcheck shell=bash
PHASE_HERE="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"
INSTALL=$(dirname "$PHASE_HERE")
REPO=$(dirname "$INSTALL")
# shellcheck source=install/helpers/logging.sh
. "$INSTALL/helpers/logging.sh"
# shellcheck source=install/helpers/queue.sh
. "$INSTALL/helpers/queue.sh"
# shellcheck source=install/helpers/tui.sh
. "$INSTALL/helpers/tui.sh"
# shellcheck source=install/helpers/user.sh
. "$INSTALL/helpers/user.sh"
KUWAI_TARGET=${KUWAI_TARGET:-}
KUWAI_TRUST=${KUWAI_TRUST:-0}
KUWAI_YES=${KUWAI_YES:-0}
KUWAI_PROFILE=${KUWAI_PROFILE:-desktop}
KUWAI_SUITE=${KUWAI_SUITE:-}
KUWAI_HW=${KUWAI_HW:-$REPO/bin/kuwai-hw}
export LIB=${KUWAI_TARGET:-${KUWAI_SYSROOT:-}}/usr/local/lib/kuwai
STABLE=${XDG_DATA_HOME:-$HOME/.local/share}/kuwai
act() {
    if [ "$KUWAI_DRY" = 1 ]; then printf '  would: %s\n' "$*"; else "$@"; fi
}
from_stable() { if [ -e "$STABLE/$1" ]; then printf '%s\n' "$STABLE/$1"; else printf '%s\n' "$REPO/$1"; fi; }
