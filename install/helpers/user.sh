# shellcheck shell=bash

USER_HELPERS="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"
KUWAI_DRY=${KUWAI_DRY:-0}
USER_STATE=${XDG_STATE_HOME:-$HOME/.local/state}/kuwai
export USER_CFG=${XDG_CONFIG_HOME:-$HOME/.config}

user_orig() { python3 "$USER_HELPERS/../../bin/kuwai_install.py" --state "$USER_STATE" "$@"; }
userbus() { systemctl --user show-environment >/dev/null 2>&1; }

user_place_text() {
    local dst=$1 text=$2 tmp
    if [ "$KUWAI_DRY" = 1 ]; then printf '  would: write %s\n' "$dst"; return 0; fi
    if [ -f "$dst" ] && [ "$(cat -- "$dst")" = "$text" ]; then return 0; fi
    user_orig remember "$dst" || { printf "  couldn't back up %s first, so it wasn't replaced\n" "$dst" >&2; return 1; }
    mkdir -p -- "$(dirname "$dst")"
    tmp=$(mktemp "$(dirname "$dst")/.$(basename "$dst").XXXXXX")
    printf '%s\n' "$text" >"$tmp"
    chmod 0644 "$tmp"
    mv -fT -- "$tmp" "$dst"
    user_orig installed "$dst"
}

user_place_link() {
    local src=$1 dst=$2 tmp
    if [ "$KUWAI_DRY" = 1 ]; then printf '  would: link %s → %s\n' "$dst" "$src"; return 0; fi
    [ "$(readlink -f "$dst" 2>/dev/null)" != "$(readlink -f "$src")" ] || return 0
    user_orig remember "$dst" || { printf "  couldn't back up %s first, so it wasn't replaced\n" "$dst" >&2; return 1; }
    mkdir -p -- "$(dirname "$dst")"
    tmp=$(mktemp -u "$(dirname "$dst")/.$(basename "$dst").XXXXXX")
    ln -s -- "$src" "$tmp"
    mv -fT -- "$tmp" "$dst"
    user_orig installed "$dst"
}

first_run_unit() {
    local list=$USER_STATE/first-run-units
    [[ $1 =~ ^[A-Za-z0-9@._-]{1,200}\.(service|timer|socket|path)$ ]] || return 1
    if [ "$KUWAI_DRY" = 1 ]; then printf '  would: start %s at the first login\n' "$1"; return 0; fi
    mkdir -p -- "$USER_STATE"
    grep -qxF -- "$1" "$list" 2>/dev/null || printf '%s\n' "$1" >>"$list"
}
