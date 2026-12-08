# shellcheck shell=bash

KUWAI_INSTALL_LOG=${KUWAI_INSTALL_LOG:-}
KUWAI_LOG_PHASE=${KUWAI_LOG_PHASE:-installer}

log_init() {
    KUWAI_INSTALL_LOG=$1
    mkdir -p -- "$(dirname "$KUWAI_INSTALL_LOG")"
    [ ! -L "$KUWAI_INSTALL_LOG" ] || { printf 'refused: %s is a link\n' "$KUWAI_INSTALL_LOG" >&2; exit 1; }
    touch -- "$KUWAI_INSTALL_LOG"
    chmod 600 -- "$KUWAI_INSTALL_LOG"
    export KUWAI_INSTALL_LOG
}

log_line() {
    local level=$1; shift
    [ -n "$KUWAI_INSTALL_LOG" ] && [ -z "${KUWAI_LOG_TEED:-}" ] || return 0
    printf '%s [%s] %s %s\n' "$(date -Is)" "$KUWAI_LOG_PHASE" "$level" "$*" >>"$KUWAI_INSTALL_LOG"
}

step() { log_line step "$*"; printf '\n\033[1m%s\033[0m\n' "$*"; }
ok()   { log_line ok "$*"; printf '  ✓ %s\n' "$*"; }
warn() { log_line warn "$*"; printf '  • %s\n' "$*"; }
fail() { log_line fail "$*"; printf '  ✗ %s\n' "$*" >&2; }
say()  { log_line info "$*"; printf '%s\n' "$*"; }
die()  { fail "$*"; exit 1; }

run_logged() {
    local label=$1 rc=0
    shift
    log_line run "$label: $*"
    if [ -n "$KUWAI_INSTALL_LOG" ] && [ -z "${KUWAI_LOG_TEED:-}" ]; then
        KUWAI_LOG_TEED=1 "$@" 2>&1 | tee -a -- "$KUWAI_INSTALL_LOG" || rc=$?
    else
        "$@" || rc=$?
    fi
    if [ "$rc" = 0 ]; then log_line "done" "$label"; else log_line fail "$label (exit $rc)"; fi
    return "$rc"
}

summary_add() {
    local kind=$1; shift
    log_line "$kind" "$*"
    [ -n "${KUWAI_SUMMARY_FILE:-}" ] || return 0
    printf '%s\t%s\n' "$kind" "$*" >>"$KUWAI_SUMMARY_FILE"
}
