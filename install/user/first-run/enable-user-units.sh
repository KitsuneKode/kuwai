#!/usr/bin/env bash
set -euo pipefail
LIST=${XDG_STATE_HOME:-$HOME/.local/state}/kuwai/first-run-units

systemctl --user daemon-reload
[ -f "$LIST" ] || exit 0
rc=0
while IFS= read -r u; do
    [[ $u =~ ^[A-Za-z0-9@._-]{1,200}\.(service|timer|socket|path)$ ]] || continue
    systemctl --user enable --now "$u" || { echo "couldn't start $u" >&2; rc=1; }
done <"$LIST"
exit $rc
