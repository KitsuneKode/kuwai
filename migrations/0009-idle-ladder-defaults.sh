#!/usr/bin/env bash
# what: idle times still at the old defaults follow the new ladder (screensaver, dim, screens off, then the lock); times you chose are kept
# touches: $XDG_CONFIG_HOME/kuwai/settings.json

f="$XDG_CONFIG_HOME/kuwai/settings.json"
[ -f "$f" ] || exit 0
old='{"idleOffAc":330,"idleOffBattery":210,"idleDimBattery":120,"screensaverMins":3}'
jq -e --argjson old "$old" 'to_entries | any(.key as $k | .value as $v | ($old | has($k)) and $v == $old[$k])' "$f" >/dev/null 2>&1 || exit 0
jq --argjson old "$old" 'with_entries(select(.key as $k | ($old | has($k) | not) or .value != $old[$k]))' "$f" >"$f.new"
mv -- "$f.new" "$f"
echo "settings.json: idle times at the old defaults now follow the new ladder"
