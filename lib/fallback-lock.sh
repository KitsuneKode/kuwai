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
    local d flag conf=()
    d=$(fallback_lock_dir)
    flag="$d/locked-${HYPRLAND_INSTANCE_SIGNATURE:-session}"
    [ -f "${XDG_CONFIG_HOME:-$HOME/.config}/hypr/hyprlock.conf" ] ||
        conf=(-c "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/hyprlock.conf")
    (
        flock -w 2 9 || exit 1
        fallback_lock_pid >/dev/null && exit 0
        pidof hyprlock >/dev/null && exit 0
        : >"$d/hyprlock.log"
        local own=()
        command -v systemd-run >/dev/null && systemd-run --user --scope --quiet --collect -- true 2>/dev/null &&
            own=(systemd-run --user --scope --quiet --collect --description="kuwai fallback lock" --)
        "${own[@]}" setsid -f sh -c '
            pidf=$1 log=$2 flag=$3; shift 3
            stamp=$(stat -c "%d:%i:%y" -- "$flag" 2>/dev/null)
            hyprlock "$@" >>"$log" 2>&1 &
            pid=$!
            printf "%s\n" "$pid" >"$pidf"
            if wait "$pid" && [ -n "$stamp" ] &&
                [ "$(stat -c "%d:%i:%y" -- "$flag" 2>/dev/null)" = "$stamp" ]; then
                rm -f -- "$flag"
            fi
            rm -f -- "$pidf"
        ' sh "$d/hyprlock.pid" "$d/hyprlock.log" "$flag" "${conf[@]}" </dev/null >/dev/null 2>&1
    ) 9>"$d/hyprlock.start"
}
