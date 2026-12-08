# shellcheck shell=bash

KUWAI_PACMAN=${KUWAI_PACMAN:-pacman}
QUEUE_CONFLICTS=(
    "power-profiles-daemon:tlp tuned tuned-ppd auto-cpufreq laptop-mode-tools"
    "pipewire-pulse:pulseaudio"
    "pipewire-jack:jack2"
    "wireless-regdb:crda"
    "nvidia-open-dkms:nvidia nvidia-dkms nvidia-open nvidia-lts nvidia-open-lts nvidia-580xx-dkms nvidia-470xx-dkms"
    "iwd:connman"
)

pkg_valid() { [[ $1 =~ ^[a-z0-9@_+][a-z0-9@._+-]{0,127}$ ]]; }
unit_valid() { [[ $1 =~ ^[A-Za-z0-9@._-]{1,200}\.(service|timer|socket|path)$ ]]; }

queue_pkg() {
    local p
    : "${KUWAI_PKG_QUEUE_FILE:?KUWAI_PKG_QUEUE_FILE is not set}"
    for p in "$@"; do
        pkg_valid "$p" || { printf 'not a package name: %s\n' "$p" >&2; return 2; }
        printf '%s\n' "$p" >>"$KUWAI_PKG_QUEUE_FILE"
    done
}

queue_unit() {
    local u
    : "${KUWAI_SERVICE_QUEUE_FILE:?KUWAI_SERVICE_QUEUE_FILE is not set}"
    for u in "$@"; do
        unit_valid "$u" || { printf 'not a unit name: %s\n' "$u" >&2; return 2; }
        printf '%s\n' "$u" >>"$KUWAI_SERVICE_QUEUE_FILE"
    done
}

queue_read() {
    [ -f "$1" ] || return 0
    awk 'NF && !seen[$1]++ { print $1 }' "$1"
}

pkg_file_names() {
    [ -f "$1" ] || return 0
    awk 'NF && $1 !~ /^#/ && $0 !~ /^@/ {
        line = $0
        if (index(line, ":")) line = substr(line, index(line, ":") + 1)
        sub(/\(.*$/, "", line)
        gsub(/[[:space:]]/, "", line)
        if (line != "") print line
    }' "$1"
}

profile_packages() {
    local name=$1 dir=$2 depth=${3:-0} inc
    [[ $name =~ ^[a-z][a-z0-9-]{0,31}$ ]] || { printf 'not a profile name: %s\n' "$name" >&2; return 2; }
    [ -f "$dir/$name.txt" ] || { printf 'no profile called %s\n' "$name" >&2; return 2; }
    [ "$depth" -lt 4 ] || { printf 'profiles include each other too deeply: %s\n' "$name" >&2; return 2; }
    while IFS= read -r inc; do
        profile_packages "$inc" "$dir" $((depth + 1)) || return
    done < <(sed -n 's/^@\([a-z][a-z0-9-]*\)[[:space:]]*$/\1/p' "$dir/$name.txt")
    pkg_file_names "$dir/$name.txt"
}

pkg_installed() {
    if [ -z "${KUWAI_TARGET:-}" ]; then
        "$KUWAI_PACMAN" -Qq 2>/dev/null || true
    elif [ -d "$KUWAI_TARGET/var/lib/pacman/local" ]; then
        "$KUWAI_PACMAN" --root "$KUWAI_TARGET" -Qq 2>/dev/null || true
    fi
}

static_conflicts() {
    local entry
    for entry in "${QUEUE_CONFLICTS[@]}"; do
        [ "${entry%%:*}" = "$1" ] && { printf '%s\n' "${entry#*:}" | tr ' ' '\n'; return 0; }
    done
    return 0
}

repo_conflicts() {
    [ "${KUWAI_QUEUE_REPO_CONFLICTS:-1}" = 1 ] || return 0
    [ $# -gt 0 ] || return 0
    "$KUWAI_PACMAN" -Si -- "$@" 2>/dev/null | awk -F' : ' '
        /^Name[[:space:]]*:/ { name = $2; gsub(/[[:space:]]/, "", name) }
        /^Conflicts With[[:space:]]*:/ {
            n = split($2, parts, /[[:space:]]+/)
            for (i = 1; i <= n; i++) {
                c = parts[i]; sub(/[<>=].*$/, "", c)
                if (c != "" && c != "None") print name, c
            }
        }' || true
}

queue_filter() {
    local installed_list=$1 p c
    shift
    declare -A q_have=() q_kept=() q_against=()
    while IFS= read -r p; do [ -n "$p" ] && q_have[$p]=1; done <<<"$installed_list"
    while read -r p c; do
        [ -n "$c" ] && q_against[$p]="${q_against[$p]:-} $c"
    done < <(repo_conflicts "$@")
    for p in "$@"; do
        local blocked=""
        for c in $(static_conflicts "$p") ${q_against[$p]:-}; do
            if [ -n "${q_have[$c]:-}" ] || [ -n "${q_kept[$c]:-}" ]; then blocked=$c; break; fi
        done
        if [ -z "$blocked" ]; then
            for c in "${!q_kept[@]}"; do
                case " $(static_conflicts "$c" | tr '\n' ' ') ${q_against[$c]:-} " in *" $p "*) blocked=$c; break ;; esac
            done
        fi
        if [ -n "$blocked" ]; then
            printf 'dropped %s: it conflicts with %s\n' "$p" "$blocked" >&2
            continue
        fi
        q_kept[$p]=1
        printf '%s\n' "$p"
    done
}

pkg_from_upstream() {
    local name=$1 upstream=$2 url
    pkg_valid "$name" || return 1
    url=$("$KUWAI_PACMAN" -Si -- "$name" 2>/dev/null | awk -F' : ' '/^URL[[:space:]]*:/ { gsub(/[[:space:]]/, "", $2); print $2; exit }') || return 1
    [ -n "$url" ] || return 1
    url=${url%/}; upstream=${upstream%/}
    [ "${url,,}" = "${upstream,,}" ] || return 1
    printf '%s\n' "$name"
}
