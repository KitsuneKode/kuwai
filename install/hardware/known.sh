#!/usr/bin/env bash
set -euo pipefail
# shellcheck source=install/hardware/lib.sh
. "$(dirname "$(readlink -f "$0")")/lib.sh"

planned=$(queue_read "$KUWAI_PKG_QUEUE_FILE"; profile_packages "${KUWAI_PROFILE:-desktop}" "$HW_HERE/../../packages/profiles")
rows=$("$KUWAI_HW" known) || { warn "known problems: the list couldn't be read, so nothing was looked up"; exit 0; }
any=0
while IFS=$'\t' read -r kind id packages found todo; do
    [ -n "$found" ] || continue
    [ "$id" != wifi-region ] || [ -z "$(hw regdom)" ] || continue
    extra=()
    for p in ${packages/#-/}; do grep -qxF -- "$p" <<<"$planned" || extra+=("$p"); done
    [ "$packages" = - ] || [ ${#extra[@]} -gt 0 ] || continue
    any=1
    if [ "$kind" = install ]; then
        queue_pkg "${extra[@]}"
        ok "$found Installing: ${extra[*]}"
        summary_add installed "for this computer: ${extra[*]}"
        continue
    fi
    warn "$found"
    say "    $todo"
    summary_add note "$found $todo"
done <<<"$rows"
[ $any = 1 ] || ok "known problems: none that need anything more on this computer"
