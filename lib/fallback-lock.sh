#!/usr/bin/env bash

fallback_lock_dir() {
    local rt=${XDG_RUNTIME_DIR:-/run/user/$(id -u)}
    { [ -d "$rt" ] && [ -O "$rt" ]; } || rt="${XDG_STATE_HOME:-$HOME/.local/state}/kuwai/run"
    mkdir -p -m 700 "$rt/kuwai" 2>/dev/null
    printf '%s/kuwai' "$rt"
}

fallback_lock_pid() {
    local d pid
    d=$(fallback_lock_dir)
    pid=$(cat "$d/hyprlock.pid" 2>/dev/null)
    case $pid in ''|*[!0-9]*) return 1 ;; esac
    [ "$(cat "/proc/$pid/comm" 2>/dev/null)" = hyprlock ] || return 1
    printf '%s' "$pid"
}

fallback_lock_confirmed() {
    fallback_lock_pid >/dev/null || return 1
    grep -qs 'onLockLocked' "$(fallback_lock_dir)/hyprlock.log"
}

fallback_lock_start() {
    command -v hyprlock >/dev/null || return 1
    local d conf=()
    d=$(fallback_lock_dir)
    [ -f "${XDG_CONFIG_HOME:-$HOME/.config}/hypr/hyprlock.conf" ] ||
        conf=(-c "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/hyprlock.conf")
    (
        flock -w 2 9 || exit 1
        fallback_lock_pid >/dev/null && exit 0
        pidof hyprlock >/dev/null && exit 0
        : >"$d/hyprlock.log"
        setsid -f sh -c 'echo $$ >"$1"; log=$2; shift 2; exec hyprlock "$@" >>"$log" 2>&1' sh "$d/hyprlock.pid" "$d/hyprlock.log" "${conf[@]}" </dev/null >/dev/null 2>&1
    ) 9>"$d/hyprlock.start"
}
