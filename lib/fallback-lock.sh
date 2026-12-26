#!/usr/bin/env bash

fallback_lock_dir() {
    local rt=${XDG_RUNTIME_DIR:-/run/user/$(id -u)}
    { [ -d "$rt" ] && [ -O "$rt" ]; } || rt="${XDG_STATE_HOME:-$HOME/.local/state}/kuwai/run"
    mkdir -p -m 700 "$rt/kuwai" 2>/dev/null
    printf '%s/kuwai' "$rt"
}

fallback_lock_is_mine() {
    local pid=$1 proc=${KUWAI_PROC:-/proc} uid key
    case $pid in ''|*[!0-9]*) return 1 ;; esac
    [ -d "$proc/$pid" ] || return 1
    uid=$(stat -c %u "$proc/$pid" 2>/dev/null) || return 1
    [ "$uid" = "$(id -u)" ] || return 1
    [ "$(cat "$proc/$pid/comm" 2>/dev/null)" = hyprlock ] || return 1
    for key in HYPRLAND_INSTANCE_SIGNATURE WAYLAND_DISPLAY XDG_SESSION_ID XDG_RUNTIME_DIR; do
        if [ -n "${!key:-}" ]; then
            grep -Fzxq -- "$key=${!key}" "$proc/$pid/environ" 2>/dev/null
            return $?
        fi
    done
    return 1
}

fallback_lock_pid() {
    local d pid
    d=$(fallback_lock_dir)
    pid=$(cat "$d/hyprlock.pid" 2>/dev/null)
    fallback_lock_is_mine "$pid" || return 1
    printf '%s' "$pid"
}

fallback_lock_running() {
    fallback_lock_pid >/dev/null && return 0
    local p
    for p in $(pidof hyprlock 2>/dev/null); do
        fallback_lock_is_mine "$p" && return 0
    done
    return 1
}

fallback_lock_confirmed() {
    fallback_lock_pid >/dev/null || return 1
    grep -qs 'onLockLocked' "$(fallback_lock_dir)/hyprlock.log"
}

first_lock_lost() {
    local d
    d=$(fallback_lock_dir)
    [ -e "$d/first-lock-${HYPRLAND_INSTANCE_SIGNATURE:-session}" ] && [ -p "$d/locked-start" ] || return 1
    printf 'lost\n' 1<>"$d/locked-start"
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
        fallback_lock_running && exit 0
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
