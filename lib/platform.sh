# shellcheck shell=sh

kuwai_platform() {
    case "${KUWAI_PLATFORM:-}" in
        arch|omarchy) printf '%s\n' "$KUWAI_PLATFORM"; return 0 ;;
    esac
    if [ -n "${OMARCHY_PATH:-}" ] && [ -f "${KUWAI_PLATFORM_MARKER:-/usr/share/omarchy/default/hypr/bootstrap.lua}" ]; then
        printf 'omarchy\n'
    else
        printf 'arch\n'
    fi
}

platform_is() { [ "$(kuwai_platform)" = "$1" ]; }
