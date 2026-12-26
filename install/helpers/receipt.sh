# shellcheck shell=bash

KUWAI_TARGET=${KUWAI_TARGET:-}
KUWAI_DRY=${KUWAI_DRY:-0}
KUWAI_KEEP=${KUWAI_KEEP:-$KUWAI_TARGET/var/lib/kuwai/installer}
RECEIPT_DIR=$KUWAI_KEEP/original
RECEIPT=$RECEIPT_DIR/receipt
RECEIPT_OWN=()
[ "$(id -u)" = 0 ] && RECEIPT_OWN=(-o root -g root)

act() {
    if [ "$KUWAI_DRY" = 1 ]; then printf '  would: %s\n' "$*"; else "$@"; fi
}

live() {
    if [ -n "$KUWAI_TARGET" ]; then printf '  not run under --root: %s\n' "$*"; return 0; fi
    act "$@"
}

receipt_ready() {
    [ "$KUWAI_DRY" = 1 ] && return 0
    local p
    for p in "$KUWAI_KEEP" "$RECEIPT_DIR" "$RECEIPT"; do
        [ ! -L "$p" ] || { printf 'refused: %s is a link, so the receipt of what was there before cannot be trusted\n' "$p" >&2; return 1; }
    done
    install -d -m 0755 "${RECEIPT_OWN[@]}" "$KUWAI_KEEP" "$RECEIPT_DIR"
    install -d -m 0700 "${RECEIPT_OWN[@]}" "$RECEIPT_DIR/files"
    [ -e "$RECEIPT" ] || install -m 0644 "${RECEIPT_OWN[@]}" /dev/null "$RECEIPT"
}

receipt_has() {
    [ -f "$RECEIPT" ] && awk -F'\t' -v k="$1" -v v="$2" '$1 == k && $2 == v { f = 1 } END { exit !f }' "$RECEIPT"
}

receipt_field() {
    [ -f "$RECEIPT" ] || return 0
    awk -F'\t' -v k="$1" -v v="$2" -v n="$3" '$1 == k && $2 == v { out = $n } END { if (out != "") print out }' "$RECEIPT"
}

receipt_add() {
    [ "$KUWAI_DRY" = 1 ] && return 0
    receipt_has "$1" "$2" && return 0
    local IFS=$'\t'
    printf '%s\n' "$*" >>"$RECEIPT"
    sync -- "$RECEIPT" "$RECEIPT_DIR"
}

receipt_set() {
    [ "$KUWAI_DRY" = 1 ] && return 0
    [ "$(receipt_field "$1" "$2" 3)" != "$3" ] || return 0
    local tmp
    tmp=$(mktemp "$RECEIPT_DIR/.receipt.XXXXXX")
    awk -F'\t' -v k="$1" -v v="$2" '!($1 == k && $2 == v)' "$RECEIPT" >"$tmp"
    local IFS=$'\t'
    printf '%s\n' "$*" >>"$tmp"
    chmod 0644 "$tmp"
    sync -- "$tmp"
    mv -fT -- "$tmp" "$RECEIPT"
}

record_ran() { receipt_add ran "$1"; }
record_pkg() { receipt_add pkg "$1"; }
record_unit() { receipt_add unit "$1" "${2:-unknown}"; }

sum_of() { [ -f "$1" ] && [ ! -L "$1" ] && sha256sum <"$1" | cut -c1-64; }

put_text() {
    local rel=$1 mode=$2 text=$3 dest tmp saved sum
    case $rel in /*|*..*|'') printf 'refused: %s is not a path under /\n' "$rel" >&2; return 1 ;; esac
    dest=$KUWAI_TARGET/$rel
    if [ "$KUWAI_DRY" = 1 ]; then printf '  would: write /%s\n' "$rel"; return 0; fi
    [ ! -L "$dest" ] || { printf '  left /%s: it is a link\n' "$rel"; return 0; }
    if ! receipt_has orig "/$rel"; then
        if [ -f "$dest" ]; then
            saved=$(printf '%s' "$rel" | sha256sum | cut -c1-16)
            install -m 0600 "${RECEIPT_OWN[@]}" "$dest" "$RECEIPT_DIR/files/$saved"
            receipt_add orig "/$rel" "$saved"
        elif [ -e "$dest" ]; then
            printf '  left /%s: it is not a plain file\n' "$rel"; return 0
        else
            receipt_add orig "/$rel" absent
        fi
    fi
    mkdir -p -- "$(dirname "$dest")"
    tmp=$(mktemp "$(dirname "$dest")/.kuwai-installer.XXXXXX")
    printf '%s\n' "$text" >"$tmp"
    chmod "$mode" "$tmp"
    [ ${#RECEIPT_OWN[@]} = 0 ] || chown root:root "$tmp"
    sync -- "$tmp"
    mv -fT -- "$tmp" "$dest"
    sum=$(sum_of "$dest")
    receipt_set wrote "/$rel" "$sum"
    printf '  wrote /%s\n' "$rel"
}

restore_files() {
    [ -f "$RECEIPT" ] || return 0
    local kind path how now wrote rc=0
    while IFS=$'\t' read -r kind path how; do
        [ "$kind" = orig ] || continue
        case $path in /*) ;; *) continue ;; esac
        case $path in *..*) continue ;; esac
        wrote=$(receipt_field wrote "$path" 3)
        now=$(sum_of "$KUWAI_TARGET$path" || true)
        if [ -L "$KUWAI_TARGET$path" ] || { [ -n "$now" ] && [ -n "$wrote" ] && [ "$now" != "$wrote" ]; }; then
            printf '  left %s: it changed after the installer wrote it\n' "$path"; rc=1; continue
        fi
        if [ "$how" = absent ]; then
            act rm -f -- "$KUWAI_TARGET$path"
            printf '  removed %s\n' "$path"
        elif [[ $how =~ ^[0-9a-f]{16}$ ]] && [ -f "$RECEIPT_DIR/files/$how" ] && [ ! -L "$RECEIPT_DIR/files/$how" ]; then
            act install -D -m 0644 "${RECEIPT_OWN[@]}" "$RECEIPT_DIR/files/$how" "$KUWAI_TARGET$path"
            printf '  restored %s\n' "$path"
        else
            printf '  left %s: its saved copy is missing\n' "$path"; rc=1
        fi
    done <"$RECEIPT"
    return $rc
}
