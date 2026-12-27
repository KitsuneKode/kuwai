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

initramfs() {
    step "Boot image (once, for everything above)"
    if command -v limine-update >/dev/null 2>&1 && [ -z "$KUWAI_TARGET" ]; then
        live limine-update || return 1
    else
        live mkinitcpio -P || return 1
    fi
    live sync -f -- /boot
}

private_path() {
    local p=$1 owner mode
    while [ -n "$p" ] && [ "$p" != "$KUWAI_TARGET" ]; do
        [ ! -L "$p" ] || { printf 'refused: %s is a link\n' "$p" >&2; return 1; }
        if [ -e "$p" ]; then
            read -r owner mode < <(stat -c '%u %a' -- "$p") || return 1
            if [ "$owner" != "$EUID" ] || (( (8#$mode & 022) != 0 )); then
                printf 'refused: others can change %s\n' "$p" >&2
                return 1
            fi
        fi
        p=${p%/*}
    done
}

receipt_ready() {
    [ "$KUWAI_DRY" = 1 ] && return 0
    private_path "$RECEIPT" && private_path "$RECEIPT_DIR/files" || return 1
    [ ! -e "$RECEIPT" ] || [ -f "$RECEIPT" ] || return 1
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
    sync -- "$RECEIPT_DIR"
}

finish_packages() {
    sync -f -- /usr /etc /var/lib/pacman || return 1
    receipt_set pacman started - || return 1
    rm -f -- "$KUWAI_KEEP/queue/before"
}

recover_package_lock() {
    local lock=$KUWAI_TARGET/var/lib/pacman/db.lck started
    started=$(receipt_field pacman started 3)
    [[ $started =~ ^[0-9a-f-]{36}$ && $started != "$1" && $2 =~ ^[1-9][0-9]*$ ]] || return 0
    [ -f "$lock" ] && [ ! -L "$lock" ] || return 0
    private_path "$lock" || return 1
    find "$lock" -maxdepth 0 -type f -uid "$EUID" -perm 000 -links 1 -empty ! -newerct "@$(($2 - 1))" -delete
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
    private_path "${dest%/*}" || return 1
    if ! receipt_has orig "/$rel"; then
        if [ -f "$dest" ]; then
            saved=$(printf '%s' "$rel" | sha256sum | cut -c1-16)
            install -m 0600 "${RECEIPT_OWN[@]}" "$dest" "$RECEIPT_DIR/files/$saved"
            sync -- "$RECEIPT_DIR/files/$saved" "$RECEIPT_DIR/files"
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
    sum=$(sum_of "$tmp")
    receipt_set pending "/$rel" "$sum"
    mv -fT -- "$tmp" "$dest"
    sync -- "${dest%/*}"
    receipt_set wrote "/$rel" "$sum"
    printf '  wrote /%s\n' "$rel"
}

restore_files() {
    [ -f "$RECEIPT" ] || return 0
    local kind path how now wrote pending dest tmp rc=0
    while IFS=$'\t' read -r kind path how; do
        [ "$kind" = orig ] || continue
        case $path in /*) ;; *) continue ;; esac
        case $path in *..*) continue ;; esac
        dest=$KUWAI_TARGET$path
        private_path "${dest%/*}" || { rc=1; continue; }
        pending=$(receipt_field pending "$path" 3)
        wrote=$(receipt_field wrote "$path" 3)
        now=$(sum_of "$KUWAI_TARGET$path" || true)
        if [[ $how =~ ^[0-9a-f]{16}$ ]] && [ -n "$now" ] && [ "$now" = "$(sum_of "$RECEIPT_DIR/files/$how" || true)" ]; then
            continue
        fi
        if [ -L "$dest" ] || { [ -e "$dest" ] && { [ -z "$now" ] || { [ "$now" != "$wrote" ] && [ "$now" != "$pending" ]; }; }; }; then
            printf '  left %s: it changed after the installer wrote it\n' "$path"; rc=1; continue
        fi
        if [ "$how" = absent ]; then
            act rm -f -- "$dest" || { rc=1; continue; }
            printf '  removed %s\n' "$path"
        elif [[ $how =~ ^[0-9a-f]{16}$ ]] && [ -f "$RECEIPT_DIR/files/$how" ] && [ ! -L "$RECEIPT_DIR/files/$how" ]; then
            if [ "$KUWAI_DRY" = 0 ]; then
                mkdir -p -- "${dest%/*}" && tmp=$(mktemp "${dest%/*}/.kuwai-restore.XXXXXX") &&
                    install -m 0644 "${RECEIPT_OWN[@]}" "$RECEIPT_DIR/files/$how" "$tmp" &&
                    sync -- "$tmp" && mv -fT -- "$tmp" "$dest" || { rc=1; continue; }
            fi
            printf '  restored %s\n' "$path"
        else
            printf '  left %s: its saved copy is missing\n' "$path"; rc=1
        fi
        if [ "$KUWAI_DRY" = 0 ] && [ -d "${dest%/*}" ]; then sync -- "${dest%/*}" || rc=1; fi
    done <"$RECEIPT"
    return $rc
}
