# shellcheck shell=bash

adapter_video_flags() {
    local root cfg
    root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
    cfg="${XDG_CONFIG_HOME:-$HOME/.config}"
    [ -x "$root/bin/kuwai-video" ] || return 0
    "$root/bin/kuwai-video" apply --config-dir "$cfg" --targets chrome,chromium
}

adapter_install() {
    step "Omarchy overlay"
    local config="$CFG/hypr/hyprland.lua"
    local backup="$CFG/kuwai/omarchy-hyprland.lua.bak"
    local hook="$HOME/.config/omarchy/hooks/theme-set.d/40-kuwai"
    local compat="${STABLE}/bin/compat"
    local old="$CFG/systemd/user/kuwai-shell.service.d/50-omarchy-fallback.conf"
    local unit shim
    if [ "$DRY" != 1 ] && [ -f "$config" ] && [ ! -e "$backup" ] \
        && ! grep -q 'kuwai/hypr/hyprland\.lua' "$config" 2>/dev/null; then
        mkdir -p "$(dirname "$backup")"
        cp -p -- "$config" "$backup" || return 1
    fi
    place -s "$STABLE/hypr/templates/follow-system-theme" "$hook" || return 1
    for unit in omarchy-sleep-lock.service owed.service; do
        place -s /dev/null "$CFG/systemd/user/$unit" || return 1
    done
    if [ "$DRY" != 1 ]; then
        for shim in $ADAPTER_SHIMS; do
            adapter_place 755 "$compat/$shim" adapter_shim "$shim" || return 1
        done
        if [ -f "$old" ] && [ ! -L "$old" ] && cmp -s "$old" <(adapter_dropin); then rm -f -- "$old"; fi
    fi
    place "$REPO/hypr/templates/overlay.lua" "$config" || return 1
    [ "$DRY" = 1 ] || adapter_video_flags || true
    [ "$DRY" = 1 ] || ! userbus || systemctl --user daemon-reload
    ok "kuwai will start in your existing login session"
}

adapter_place() (
    local tmp
    tmp=$(mktemp) || return 1
    trap 'rm -f -- "$tmp"' EXIT
    "${@:3}" > "$tmp" && chmod "$1" "$tmp" && place "$tmp" "$2"
)

ADAPTER_SHIMS="omarchy-launch-shell omarchy-restart-shell omarchy-shell"

adapter_shim() {
    local to
    case $1 in
        omarchy-launch-shell) to=bin/kuwai-shell ;;
        omarchy-restart-shell) to=lib/omarchy-update-bin/omarchy-restart-shell ;;
        omarchy-shell) to=lib/omarchy-bin/omarchy-shell ;;
        *) return 1 ;;
    esac
    cat <<SHIM
#!/usr/bin/env bash
exec "\${XDG_DATA_HOME:-\$HOME/.local/share}/kuwai/$to" "\$@"
SHIM
}

adapter_dropin() {
    cat <<'UNIT'
[Unit]
OnFailure=omarchy-fallback-shell.service
UNIT
}

adapter_overlay_present() {
    [ -f "$CFG/kuwai/omarchy-hyprland.lua.bak" ] ||
        [ -f "$STABLE/bin/compat/omarchy-launch-shell" ] ||
        [ -f "$CFG/systemd/user/kuwai-shell.service.d/50-omarchy-fallback.conf" ] ||
        [ -L "$HOME/.config/omarchy/hooks/theme-set.d/40-kuwai" ] ||
        { [ -f "$CFG/hypr/hyprland.lua" ] && cmp -s "$CFG/hypr/hyprland.lua" "$REPO/hypr/templates/overlay.lua"; }
}

adapter_uninstall() {
    local cfg="${CFG:-${XDG_CONFIG_HOME:-$HOME/.config}}"
    local stable="${STABLE:-${XDG_DATA_HOME:-$HOME/.local/share}/kuwai}"
    local config="$cfg/hypr/hyprland.lua"
    local backup="$cfg/kuwai/omarchy-hyprland.lua.bak"
    local hook="$HOME/.config/omarchy/hooks/theme-set.d/40-kuwai"
    local dropin="$cfg/systemd/user/kuwai-shell.service.d/50-omarchy-fallback.conf"
    local unit root shim
    root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
    if [ "${1:-}" != --managed ] && [ -f "$config" ] && [ ! -L "$config" ] && cmp -s "$config" "$root/hypr/templates/overlay.lua"; then
        if [ -f "$backup" ] && [ ! -L "$backup" ]; then
            mv -f -- "$backup" "$config" || return 1
        else
            rm -f -- "$config" || return 1
        fi
        for unit in omarchy-sleep-lock.service owed.service; do
            if [ "$(readlink "$cfg/systemd/user/$unit")" = /dev/null ]; then
                rm -f -- "$cfg/systemd/user/$unit" || return 1
            fi
        done
        if [ "$(readlink "$hook")" = "$stable/hypr/templates/follow-system-theme" ]; then
            rm -f -- "$hook" || return 1
        fi
    elif [ -f "$backup" ] && [ ! -L "$backup" ] && [ -f "$config" ] && cmp -s "$backup" "$config"; then
        rm -f -- "$backup" || return 1
    fi
    for shim in $ADAPTER_SHIMS; do
        unit="$stable/bin/compat/$shim"
        if [ -f "$unit" ] && [ ! -L "$unit" ] && cmp -s "$unit" <(adapter_shim "$shim"); then
            rm -f -- "$unit" || return 1
        fi
    done
    if [ -f "$dropin" ] && [ ! -L "$dropin" ] && cmp -s "$dropin" <(adapter_dropin); then
        rm -f -- "$dropin" || return 1
    fi
    if [ "${DRY:-0}" != 1 ] && command -v systemctl >/dev/null 2>&1; then
        systemctl --user daemon-reload >/dev/null 2>&1 || true
    fi
    if [ "${1:-}" != --managed ] && [ "${DRY:-0}" != 1 ] && [ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ] && command -v hyprctl >/dev/null 2>&1; then
        hyprctl reload >/dev/null 2>&1 || true
    fi
}

adapter_follow_theme() {
    local root
    root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
    "$root/bin/kuwai-look" follow-omarchy
}

adapter_terminal() {
    if command -v xdg-terminal-exec >/dev/null 2>&1; then
        printf '%s\n' xdg-terminal-exec --app-id=org.kuwai.update --title=Update --
    elif [ -n "${KUWAI_TERMINAL:-}" ]; then
        printf '%s\n' "$KUWAI_TERMINAL" -e
    else
        return 1
    fi
}

adapter_update() {
    local status=${1:?status file} wait=${KUWAI_OMARCHY_UPDATE_WAIT:-14400} term=() n=0 rc job adapters
    command -v omarchy >/dev/null 2>&1 || return 127
    mapfile -t term < <(adapter_terminal) || true
    [ "${#term[@]}" -gt 0 ] || return 126
    adapters="$(cd "$(dirname "${BASH_SOURCE[0]}")/omarchy-update-bin" && pwd)" || return 126
    rm -f -- "$status"
    systemd-run --user --wait --collect --quiet --slice=app.slice --description="kuwai: Arch packages through omarchy update" -- \
        "${term[@]}" bash -c '
            KUWAI_UPDATE_STATUS="$1" PATH="$2:$PATH" omarchy update
            rc=$?
            if [ ! -e "$1" ]; then printf "%s\n" "$rc" >"$1"; fi
            printf "\nPress Enter to close. "
            read -r _
            exit "$rc"
        ' bash "$status" "$adapters" &
    job=$!
    while [ ! -s "$status" ]; do
        if ! kill -0 "$job" 2>/dev/null; then
            wait "$job" || true
            [ -s "$status" ] || return 126
            break
        fi
        n=$((n + 1))
        [ "$n" -le "$wait" ] || return 124
        sleep 1
    done
    rc=$(head -c 8 -- "$status")
    case $rc in ''|*[!0-9]*) return 1 ;; esac
    return "$rc"
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
    case ${1:-} in
        update) shift; adapter_update "$@"; exit $? ;;
        follow-theme) adapter_follow_theme; exit $? ;;
        video-flags) adapter_video_flags; exit $? ;;
        overlay-off) shift; adapter_uninstall "$@"; exit $? ;;
        *) printf 'usage: omarchy.sh update STATUS_FILE | follow-theme | video-flags | overlay-off\n' >&2; exit 2 ;;
    esac
fi
