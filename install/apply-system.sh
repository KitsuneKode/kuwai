#!/usr/bin/env bash
set -euo pipefail
HERE="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
REPO=$(dirname "$HERE")

usage() {
    cat >&2 <<'KUWAI_USAGE'
usage: sudo /usr/local/lib/kuwai/current/install/apply-system.sh [options]
  everything kuwai's installer does as root, in one pass, from root's checked copy:
  hardware drivers and settings, one package transaction, system settings (tune),
  the boot splash, the login screen, wake alarms, the session entry and one boot image.
  Each step is kept in /var/lib/kuwai/installer (what was there before, for --undo).

  --profile minimal|desktop|laptop   the package profile (desktop)
  --suite a,b                        companion apps (install/suite/manifest.json)
  --no-greeter --no-plymouth --no-tune   leave that part out
  --yes          pacman without questions
  --resume       skip the steps an earlier pass finished
  --undo         put back what the installer changed, and undo the parts it ran
  --dry-run      say what it would do; change nothing
  --trust-clone  run from this clone instead of root's checked copy, trusting it as it is
  --root DIR     work inside DIR instead of / (no pacman, systemctl or boot image there)
KUWAI_USAGE
    exit 2
}

ROOT=""; DRY=0; YES=0; RESUME=0; TRUST=0; MODE=install; PROFILE=desktop; SUITE=""
NO_GREETER=0; NO_PLYMOUTH=0; NO_TUNE=0
while [ $# -gt 0 ]; do
    case $1 in
        --root) shift; [ $# -gt 0 ] || usage; ROOT=${1%/} ;;
        --profile) shift; [ $# -gt 0 ] || usage; PROFILE=$1 ;;
        --suite) shift; [ $# -gt 0 ] || usage; SUITE=$1 ;;
        --dry-run) DRY=1 ;;
        --yes|-y) YES=1 ;;
        --resume) RESUME=1 ;;
        --undo) MODE=undo ;;
        --trust-clone) TRUST=1 ;;
        --no-greeter) NO_GREETER=1 ;;
        --no-plymouth) NO_PLYMOUTH=1 ;;
        --no-tune) NO_TUNE=1 ;;
        -h|--help) usage ;;
        *) echo "unknown option: $1" >&2; usage ;;
    esac
    shift
done

[[ $PROFILE =~ ^[a-z][a-z0-9-]{0,31}$ ]] && [ -f "$REPO/packages/profiles/$PROFILE.txt" ] \
    || { echo "no profile called $PROFILE (minimal, desktop, laptop)" >&2; exit 2; }
[ "$SUITE" != none ] || SUITE=""
for s in ${SUITE//,/ }; do
    [[ $s =~ ^[a-z][a-z0-9-]{0,31}$ ]] && [ -f "$HERE/suite/$s.sh" ] || { echo "no companion app called $s" >&2; exit 2; }
done
if [ -n "$ROOT" ]; then
    [ -d "$ROOT" ] || { echo "--root $ROOT isn't a folder" >&2; exit 2; }
    ROOT=$(cd "$ROOT" && pwd)
    [ "$ROOT" != / ] || ROOT=""
fi

if [ "$(id -u)" = 0 ]; then
    unset KUWAI_PACMAN KUWAI_HW KUWAI_HW_SYSFS KUWAI_HW_PROC KUWAI_HW_ETC KUWAI_HW_MODULES KUWAI_HW_ZONEINFO KUWAI_HW_ROOT \
        KUWAI_HW_LSPCI_FILE KUWAI_INSTALL_LOG KUWAI_LOG_TEED KUWAI_SUMMARY_FILE KUWAI_QUEUE_REPO_CONFLICTS KUWAI_SYSROOT
fi
if [ -z "$ROOT" ] && [ $DRY = 0 ] && [ "$(id -u)" != 0 ]; then
    echo "run with sudo (or add --dry-run to see what it would do)" >&2
    exit 1
fi
if [ $DRY = 0 ] || [ "$(id -u)" = 0 ]; then
    [ -z "$ROOT" ] || export KUWAI_SYSROOT=$ROOT
    # shellcheck source=system/release.sh
    . "$REPO/system/release.sh"
    from_release "$REPO" "$TRUST" "install/apply-system.sh"
fi

export KUWAI_TARGET=$ROOT KUWAI_DRY=$DRY KUWAI_YES=$YES KUWAI_TRUST=$TRUST KUWAI_PROFILE=$PROFILE KUWAI_SUITE=$SUITE
export KUWAI_NO_GREETER=$NO_GREETER KUWAI_NO_PLYMOUTH=$NO_PLYMOUTH KUWAI_KEEP=$ROOT/var/lib/kuwai/installer
export KUWAI_HW=$REPO/bin/kuwai-hw
if [ -n "$ROOT" ]; then
    export KUWAI_HW_ROOT=${KUWAI_HW_ROOT:-$ROOT} KUWAI_HW_SYSFS=${KUWAI_HW_SYSFS:-$ROOT/sys} KUWAI_HW_PROC=${KUWAI_HW_PROC:-$ROOT/proc}
    export KUWAI_HW_ETC=${KUWAI_HW_ETC:-$ROOT/etc} KUWAI_HW_MODULES=${KUWAI_HW_MODULES:-$ROOT/usr/lib/modules}
    export KUWAI_HW_ZONEINFO=${KUWAI_HW_ZONEINFO:-$ROOT/usr/share/zoneinfo}
fi
# shellcheck source=install/helpers/logging.sh
. "$HERE/helpers/logging.sh"
# shellcheck source=install/helpers/queue.sh
. "$HERE/helpers/queue.sh"
# shellcheck source=install/helpers/receipt.sh
. "$HERE/helpers/receipt.sh"
export KUWAI_LOG_PHASE=system

SCRATCH=""
cleanup() { [ -z "$SCRATCH" ] || rm -rf -- "$SCRATCH"; }
trap cleanup EXIT

if [ $DRY = 1 ]; then
    SCRATCH=$(mktemp -d)
    QUEUE=$SCRATCH
else
    receipt_ready || exit 1
    exec 9<"$KUWAI_KEEP"
    flock -n 9 || { echo "another installer pass holds $KUWAI_KEEP; nothing was changed" >&2; exit 1; }
    if [ -z "$ROOT" ] && { [ "$RESUME" = 1 ] || [ "$MODE" = undo ]; }; then
        recover_package_lock "$(< /proc/sys/kernel/random/boot_id)" "$(awk '$1 == "btime" {print $2}' /proc/stat)"
    fi
    QUEUE=$KUWAI_KEEP/queue
    [ ! -L "$QUEUE" ] || { echo "refused: $QUEUE is a link" >&2; exit 1; }
    install -d -m 0700 "$QUEUE"
    [ -n "${KUWAI_INSTALL_LOG:-}" ] || log_init "$ROOT/var/log/kuwai-installer.log"
    export KUWAI_SUMMARY_FILE=$KUWAI_KEEP/summary
fi
export KUWAI_PKG_QUEUE_FILE=$QUEUE/packages KUWAI_SERVICE_QUEUE_FILE=$QUEUE/services
PROGRESS=$KUWAI_KEEP/progress

rm_cut_stage() {
    local d
    for d in "$ROOT"/var/lib/.kuwai-stage.????????; do
        [ -d "$d" ] && [ ! -L "$d" ] || continue
        act rm -rf -- "$d"
    done
}

undo() {
    step "Putting back what kuwai's installer changed${ROOT:+ in $ROOT}"
    if [ ! -f "$RECEIPT" ]; then ok "nothing to put back: no receipt in $RECEIPT_DIR"; return 0; fi
    local trust=() rootargs=() dry=() rc=0 rebuild=0 c kind name was
    [ $TRUST = 0 ] || trust=(--trust-clone)
    [ -z "$ROOT" ] || rootargs=(--root "$ROOT")
    [ $DRY = 0 ] || dry=(--dry-run)
    for c in $(awk -F'\t' '$1 == "ran" { print $2 }' "$RECEIPT" | tac); do
        case $c in
            greeter) [ -d "$ROOT/var/lib/kuwai-greeter" ] || continue; live "$REPO/greeter/install" --undo "${trust[@]}" || rc=1 ;;
            wake) live "$REPO/system/install" --undo "${trust[@]}" || rc=1 ;;
            session)
                if [ $DRY = 1 ]; then act "$REPO/system/session" --undo "${trust[@]}"
                else KUWAI_SYSROOT=$ROOT "$REPO/system/session" --undo "${trust[@]}" || rc=1; fi ;;
            plymouth) rebuild=1; "$REPO/system/plymouth/install" --undo --no-initramfs "${trust[@]}" "${rootargs[@]}" "${dry[@]}" || rc=1 ;;
            tune) rebuild=1; "$REPO/system/tune/install" --undo --no-initramfs "${trust[@]}" "${rootargs[@]}" "${dry[@]}" || rc=1 ;;
        esac
    done
    while IFS=$'\t' read -r kind name was; do
        [ "$kind" = unit ] && unit_valid "$name" || continue
        case $was in enabled|enabled-runtime|static|alias|indirect) continue ;; esac
        live systemctl disable "$name" || rc=1
    done <"$RECEIPT"
    restore_files || rc=1
    if [ "$rebuild" = 1 ]; then initramfs || rc=1; fi
    rm_cut_stage
    local pkgs
    pkgs=$(awk -F'\t' 'NR == FNR { here[$1] = 1; next } $1 == "pkg" && $2 in here { printf "%s ", $2 }' <(pkg_installed) "$RECEIPT")
    [ -z "$pkgs" ] || say "  packages the installer added stay installed; to remove them: sudo pacman -Rns $pkgs"
    if [ $rc = 0 ] && [ $DRY = 0 ]; then
        rm -rf -- "$RECEIPT_DIR" "$PROGRESS" "$QUEUE" "$KUWAI_KEEP/summary"
        rmdir --ignore-fail-on-non-empty -- "$KUWAI_KEEP" "${KUWAI_KEEP%/*}" 2>/dev/null || true
        ok "done: the receipt is gone with what it recorded"
    elif [ $rc != 0 ]; then
        warn "some of it was left (above); the receipt stays in $RECEIPT_DIR"
    fi
    return $rc
}

if [ $MODE = undo ]; then
    undo
    exit $?
fi

if [ $RESUME = 0 ] && [ $DRY = 0 ]; then
    rm -f -- "$PROGRESS" "$KUWAI_PKG_QUEUE_FILE" "$KUWAI_SERVICE_QUEUE_FILE"
fi
touch "$KUWAI_PKG_QUEUE_FILE" "$KUWAI_SERVICE_QUEUE_FILE"

done_step() { [ -f "$PROGRESS" ] && grep -qxF -- "$1" "$PROGRESS"; }
run_step() {
    local name=$1
    shift
    if [ $RESUME = 1 ] && done_step "$name"; then ok "$name: done in an earlier pass"; return 0; fi
    KUWAI_LOG_PHASE=$name run_logged "$name" "$@" || die "$name stopped (above); kuwai-installer --resume continues from here"
    if [ $DRY = 0 ]; then
        printf '%s\n' "$name" >>"$PROGRESS"
        sync -- "$PROGRESS" "$KUWAI_KEEP"
    fi
}

how=""
[ $DRY = 0 ] || how=", dry run"
say "kuwai installer, as root${ROOT:+, inside $ROOT}$how: profile $PROFILE${SUITE:+, with $SUITE}"
run_step hardware "$HERE/phases/10-hardware.sh" queue
run_step packages "$HERE/phases/20-packages.sh"
if [ $NO_TUNE = 1 ]; then
    ok "system settings: skipped (--no-tune)"
    summary_add skipped "system settings (--no-tune)"
else
    run_step tune "$HERE/phases/10-hardware.sh" tune
fi
run_step boot-login "$HERE/phases/40-boot-login.sh"
say "root's part is done.${ROOT:+ (inside $ROOT)} Undo: sudo ${KUWAI_LIB:-/usr/local/lib/kuwai}/current/install/apply-system.sh --undo"
