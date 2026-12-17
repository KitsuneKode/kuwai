# shellcheck shell=bash
SUITE_HERE="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"
# shellcheck source=install/helpers/logging.sh
. "$SUITE_HERE/../helpers/logging.sh"
# shellcheck source=install/helpers/queue.sh
. "$SUITE_HERE/../helpers/queue.sh"
# shellcheck source=install/helpers/user.sh
. "$SUITE_HERE/../helpers/user.sh"
KUWAI_HW=${KUWAI_HW:-$SUITE_HERE/../../bin/kuwai-hw}

field() {
    python3 -I -c 'import json, sys; print(json.load(open(sys.argv[1]))[sys.argv[2]][sys.argv[3]])' \
        "$SUITE_HERE/manifest.json" "$1" "$2"
}

suite_binary() {
    case $1 in
        shiori)
            (( EUID != 0 )) || return 1
            python3 -I "$SUITE_HERE/../../bin/kuwai-suite" has-shiori ;;
        kirx) command -v kittymux >/dev/null 2>&1 || command -v kirx >/dev/null 2>&1 ;;
        *) command -v "$1" >/dev/null 2>&1 ;;
    esac
}

suite_packages() {
    local app=$1 pkg upstream bin
    pkg=$(field "$app" package); upstream=$(field "$app" upstream); bin=$(field "$app" bin)
    if suite_binary "$bin"; then return 0; fi
    if pkg_from_upstream "$pkg" "$upstream" >/dev/null; then
        printf '%s\n' "$pkg"
    else
        printf '  • %s: no package %s from %s in your repositories, so it is not installed (its own releases: %s)\n' \
            "$(field "$app" name)" "$pkg" "$upstream" "$upstream" >&2
    fi
}

suite_present() {
    local app=$1 bin name
    bin=$(field "$app" bin); name=$(field "$app" name)
    if suite_binary "$bin"; then
        ok "$name: installed ($(field "$app" what))"
        summary_add installed "$name"
        return 0
    fi
    if [ "$KUWAI_DRY" = 1 ] && pkg_from_upstream "$(field "$app" package)" "$(field "$app" upstream)" >/dev/null; then
        ok "$name: comes with the package transaction"
        return 1
    fi
    warn "$name isn't installed: no package from $(field "$app" upstream) in your repositories yet. Install it from there, then: kuwai-installer --resume"
    summary_add skipped "$name: not packaged yet ($(field "$app" upstream))"
    return 1
}

suite_main() {
    local app=$1 cmd=${2:-}
    case $cmd in
        packages) suite_packages "$app" ;;
        status) suite_present "$app" >/dev/null ;;
        install) suite_present "$app" || return 0; suite_configure ;;
        *) echo "usage: $app.sh packages|install|status" >&2; return 2 ;;
    esac
}

suite_configure() { :; }
