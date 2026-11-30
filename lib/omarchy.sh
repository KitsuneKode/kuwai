# shellcheck shell=bash

adapter_terminal() {
    if command -v xdg-terminal-exec >/dev/null 2>&1; then
        printf '%s\n' xdg-terminal-exec --app-id=org.kuwai.update --title=Update -e
    elif [ -n "${KUWAI_TERMINAL:-}" ]; then
        printf '%s\n' "$KUWAI_TERMINAL" -e
    else
        return 1
    fi
}

adapter_update() {
    local status=${1:?status file} wait=${KUWAI_OMARCHY_UPDATE_WAIT:-14400} term=() n=0 rc
    command -v omarchy >/dev/null 2>&1 || return 127
    mapfile -t term < <(adapter_terminal) || true
    [ "${#term[@]}" -gt 0 ] || return 126
    rm -f -- "$status"
    systemd-run --user --collect --quiet --slice=app.slice --description="kuwai: Arch packages through omarchy update" -- \
        "${term[@]}" bash -c 'omarchy update; rc=$?; printf "%s\n" "$rc" >"$1"; printf "\nPress Enter to close. "; read -r _; exit "$rc"' bash "$status" || return 126
    while [ ! -s "$status" ]; do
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
        *) printf 'usage: omarchy.sh update STATUS_FILE\n' >&2; exit 2 ;;
    esac
fi
