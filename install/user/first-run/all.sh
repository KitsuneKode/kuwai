#!/usr/bin/env bash
set -uo pipefail
HERE="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
DONE="$(cd "$HERE/../../.." && pwd)/bin/kuwai-done"

rc=0
for s in enable-user-units gtk-dconf welcome; do
    "$DONE" ensure "first-run-$s" -- "$HERE/$s.sh" \
        || { echo "kuwai first login: $s didn't finish; it tries again at the next login" >&2; rc=1; }
done
[ $rc != 0 ] || "$DONE" mark first-run-user
exit $rc
