# shellcheck shell=sh

qml_cache() {
    [ "${KUWAI_QML_CACHE:-1}" = 1 ] || return 0
    qc_src=$(readlink -f -- "$1") && [ -d "$qc_src" ] || return 0
    qc_qs=$(command -v qs) || return 0
    qc_id=$(
        {
            printf '%s\n%s\n' "$qc_src" "${4:-}"
            readlink -f "$qc_qs"
            stat -Lc '%s %Y' "$qc_qs" /usr/lib/libQt6Qml.so.6 /usr/lib64/libQt6Qml.so.6
            [ -n "${4:-}" ] || { cd "$qc_src" && find . -type f \( -name '*.qml' -o -name '*.js' -o -name '*.mjs' -o -name qmldir \) -print0 |
                LC_ALL=C sort -z | xargs -0 sha256sum; }
        } 2>/dev/null | sha256sum | cut -c1-16
    )
    qc_link=$2/$qc_id
    (umask 077 && mkdir -p -- "$qc_link") 2>/dev/null
    qml_cache_ours "$qc_link" || return 0
    [ "$(readlink -- "$qc_link/qs")" = "$qc_src" ] || ln -sfn -- "$qc_src" "$qc_link/qs" 2>/dev/null || return 0
    exec 8<"$qc_link"

    (umask 077 && mkdir -p -- "$3") 2>/dev/null
    if qml_cache_ours "$3" && (umask 077 && mkdir -p -- "$3/$qc_id") 2>/dev/null && qml_cache_ours "$3/$qc_id"; then
        touch -c -- "$3/$qc_id"
        exec 9<"$3/$qc_id"
        qml_cache_prune "$3"
    else
        exec 9</dev/null
    fi
}

qml_cache_ours() {
    [ -d "$1" ] && [ ! -L "$1" ] && [ -r "$1" ] && [ -w "$1" ] && [ -x "$1" ] || return 1
    case $(stat -c %u:%a -- "$1") in "$(id -u)":*00) ;; *) return 1 ;; esac
}

qml_cache_prune() {
    # shellcheck disable=SC2012
    ls -1dt -- "$1"/*/ 2>/dev/null | tail -n +4 | while IFS= read -r qc_old; do
        qc_old=${qc_old%/}
        case ${qc_old##*/} in *[!0-9a-f]*) ;; ????????????????) rm -rf -- "$qc_old" ;; esac
    done
}

if [ "${0##*/}" = qml-cache.sh ]; then
    qml_cache "$1" "$2" "$3"
    shift 3
    exec "$@"
fi
