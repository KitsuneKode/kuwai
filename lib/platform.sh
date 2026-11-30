# shellcheck shell=sh

kuwai_platform() (
    prefix="" marker="${KUWAI_PLATFORM_MARKER:-}"
    if [ "${1:-}" = --system ]; then
        prefix=${2%/}
        marker=""
    else
        case "${KUWAI_PLATFORM:-}" in
            arch|omarchy) printf '%s\n' "$KUWAI_PLATFORM"; return 0 ;;
        esac
    fi
    if { [ "${1:-}" = --system ] || [ -n "${OMARCHY_PATH:-}" ]; } && [ -f "${marker:-$prefix/usr/share/omarchy/default/hypr/bootstrap.lua}" ]; then
        printf 'omarchy\n'
    else
        printf 'arch\n'
    fi
)

platform_is() { [ "$(kuwai_platform)" = "$1" ]; }
