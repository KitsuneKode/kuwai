#!/usr/bin/env bash
set -euo pipefail
# shellcheck source=install/phases/user-env.sh
. "$(dirname "$(readlink -f "$0")")/user-env.sh"
COLLECT=$USER_CFG/kuwai/collect.conf
KUWAI_CMD=$(from_stable bin/kuwai)

step "Your choices"
for what in clipboard feeds; do
    case $what in clipboard) want=${KUWAI_CLIPBOARD:-} ;; feeds) want=${KUWAI_FEEDS:-} ;; esac
    [ -n "$want" ] || continue
    now=$(sed -n "s/^$what=//p" "$COLLECT" 2>/dev/null | tail -1 || true)
    if [ "$now" = "$want" ]; then ok "$what: $want"
    else act "$KUWAI_CMD" collect "$what" "$want" && ok "$what: $want"; fi
done

step "Login screen"
if [ "${KUWAI_NO_GREETER:-0}" = 1 ]; then ok "not installed (your choice)"
elif [ -d "$KUWAI_TARGET/var/lib/kuwai-greeter" ] || [ "$KUWAI_DRY" = 1 ]; then
    act "$(from_stable greeter/sync)" && ok "your name, picture and wallpaper are on the login screen"
else warn "the login screen isn't installed, so there is nothing to sync"; fi

case ",$KUWAI_SUITE," in
    *,luciole,*)
        step "Luciole"
        if ! command -v luciole >/dev/null 2>&1 && [ "$KUWAI_DRY" = 0 ]; then warn "Luciole isn't installed"
        elif ! command -v gsettings >/dev/null 2>&1; then warn "no gsettings, so Luciole keeps its own colours"
        else
            mode=$("$(from_stable bin/kuwai-look)" status 2>/dev/null | python3 -I -c 'import json, sys
try:
    m = json.load(sys.stdin).get("state", {}).get("mode", "")
except ValueError:
    m = ""
print("light" if m == "light" else "dark")' 2>/dev/null || echo dark)
            act gsettings set org.gnome.desktop.interface color-scheme "prefer-$mode" && ok "Luciole follows kuwai's palette ($mode)"
        fi ;;
esac

step "First login"
unit=kuwai-first-run.service
src=$(from_stable "systemd/$unit")
dst=$USER_CFG/systemd/user/$unit
[ "$KUWAI_DRY" = 1 ] || user_orig unit "$unit"
user_place_link "$src" "$dst"
if [ "$KUWAI_DRY" = 0 ] && userbus; then
    systemctl --user daemon-reload
    systemctl --user enable "$unit" >/dev/null 2>&1 || warn "couldn't enable $unit"
else
    user_place_link "$dst" "$USER_CFG/systemd/user/graphical-session.target.wants/$unit"
fi
ok "kuwai finishes setting up at your first login (once: kuwai-done list shows it)"
