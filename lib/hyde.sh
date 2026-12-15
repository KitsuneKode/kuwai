# shellcheck shell=bash

hyde_here() { [ -f "$HOME/.local/lib/hyde/globalcontrol.sh" ]; }

hyde_font_owner() {
    case "${KUWAI_HYDE:-}" in
        "" ) ;;
        0|false|False|no|NO ) return 1 ;;
        * ) printf 'hyde\n'; return 0 ;;
    esac
    if hyde_here; then printf 'hyde\n'; return 0; fi
    return 1
}

waybar_start() {
    pgrep -x waybar >/dev/null && return 0
    if command -v hyde-shell >/dev/null; then setsid -f hyde-shell waybar >/dev/null 2>&1 </dev/null
    elif command -v waybar >/dev/null; then setsid -f waybar >/dev/null 2>&1 </dev/null
    else return 1
    fi
}

hyde_theme_name() {
    local t="" cfg="${XDG_CONFIG_HOME:-$HOME/.config}/hyde/themes/theme.conf" st="${XDG_STATE_HOME:-$HOME/.local/state}/hyde/staterc"
    if [ -r "$cfg" ]; then
        t=$(sed -n 's/^HYDE_THEME="\?\([^"]*\)"\?$/\1/p' "$cfg" 2>/dev/null | head -1)
    fi
    if [ -z "$t" ] && [ -r "$st" ]; then
        t=$(sed -n 's/^HYDE_THEME="\?\([^"]*\)"\?$/\1/p' "$st" 2>/dev/null | head -1)
    fi
    [ -n "$t" ] && printf '%s' "$t"
}

hyde_theme_live_dir() {
    local t="${1:-$(hyde_theme_name)}"
    [ -n "$t" ] && printf '%s' "${XDG_CONFIG_HOME:-$HOME/.config}/hyde/themes/$t/wallpapers/live"
}

hyde_wall_set() {
    printf '%s' "${XDG_CACHE_HOME:-$HOME/.cache}/hyde/wall.set"
}
