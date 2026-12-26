#!/usr/bin/env bash
set -euo pipefail
# shellcheck source=install/phases/user-env.sh
. "$(dirname "$(readlink -f "$0")")/user-env.sh"
ETC=${KUWAI_HW_ETC:-/etc}
SYSFS=${KUWAI_HW_SYSFS:-/sys}
SEL=${KUWAI_SELECTION:?KUWAI_SELECTION is not set}

stop() { if [ "$KUWAI_DRY" = 1 ]; then warn "$* (a real run stops here)"; else die "$*"; fi; }
given() { case " ${KUWAI_GIVEN:-} " in *" $1 "*) return 0 ;; *) return 1 ;; esac; }

check() {
    step "Before anything changes"
    local id like avail v installed p needed=()
    id=$(sed -n 's/^ID=//p' "$ETC/os-release" 2>/dev/null | tr -d '"')
    like=$(sed -n 's/^ID_LIKE=//p' "$ETC/os-release" 2>/dev/null | tr -d '"')
    case " $id $like " in
        *" arch "*) ok "Arch Linux${id:+ ($id)}" ;;
        *) stop "this isn't Arch Linux (${id:-unknown}); kuwai's installer uses pacman and Arch's packages" ;;
    esac
    command -v "$KUWAI_PACMAN" >/dev/null 2>&1 && ok "pacman" || stop "pacman isn't here"
    if [ -d "$SYSFS/firmware/efi" ]; then ok "UEFI boot"
    else warn "BIOS boot: fine for kuwai; the boot splash and boot image work the same"; fi
    avail=$(df -Pk / 2>/dev/null | awk 'NR == 2 { print int($4 / 1048576) }')
    if [ -n "$avail" ] && [ "$avail" -lt 2 ]; then stop "only ${avail} GiB free on /; the packages need a few"
    elif [ -n "$avail" ] && [ "$avail" -lt 8 ]; then warn "${avail} GiB free on /: enough, with little to spare"
    else ok "${avail:-?} GiB free on /"; fi
    if command -v Hyprland >/dev/null 2>&1; then
        v=$(Hyprland --version 2>/dev/null | grep -oE '[0-9]+\.[0-9]+(\.[0-9]+)?' | head -1 || true)
        if [ -n "$v" ] && [ "$(printf '%s\n0.57\n' "$v" | sort -V | head -1)" != 0.57 ]; then
            warn "Hyprland $v is older than 0.57; the package transaction updates it (-Syu)"
        else ok "Hyprland ${v:-installed}"; fi
    else
        ok "Hyprland comes with the packages"
    fi

    step "Things that may disagree with kuwai"
    installed=$(pkg_installed)
    has() { grep -qx -- "$1" <<<"$installed"; }
    local found=0
    for p in tlp tuned; do
        has "$p" || continue
        found=1
        warn "$p is installed: it manages power, so power-profiles-daemon isn't added and system/tune leaves power alone"
        summary_add note "$p manages power here (power-profiles-daemon left out)"
    done
    if has ufw && has firewalld; then
        found=1
        warn "ufw and firewalld are both installed: run one of them; kuwai changes neither"
    fi
    if has iwd; then
        found=1
        warn "iwd is installed: NetworkManager uses wpa_supplicant unless you made iwd its backend; kuwai changes neither"
    fi
    [ $found = 1 ] || ok "nothing found"

    command -v python3 >/dev/null 2>&1 || needed+=(python)
    command -v git >/dev/null 2>&1 || needed+=(git)
    command -v gpg >/dev/null 2>&1 || needed+=(gnupg)
    if [ "$KUWAI_YES" = 0 ] && [ -t 0 ] && ! command -v gum >/dev/null 2>&1; then needed+=(gum); fi
    [ ${#needed[@]} -gt 0 ] || return 0
    step "What the installer itself needs"
    local flags=(-S --needed)
    [ "$KUWAI_YES" = 0 ] || flags+=(--noconfirm)
    if [ "$KUWAI_DRY" = 1 ] || [ -n "$KUWAI_TARGET" ]; then
        say "  would: sudo pacman ${flags[*]} ${needed[*]}"
    else
        sudo "$KUWAI_PACMAN" "${flags[@]}" "${needed[@]}" || die "couldn't install ${needed[*]}"
    fi
}

choose() {
    local profile suite greeter=on plymouth=on tune=on clipboard feeds apps default_profile=desktop tmp
    [ "${KUWAI_NO_GREETER:-0}" = 0 ] || greeter=off
    [ "${KUWAI_NO_PLYMOUTH:-0}" = 0 ] || plymouth=off
    [ "${KUWAI_NO_TUNE:-0}" = 0 ] || tune=off
    clipboard=${KUWAI_CLIPBOARD:-off}; feeds=${KUWAI_FEEDS:-off}
    "$KUWAI_HW" laptop >/dev/null 2>&1 && default_profile=laptop
    profile=$KUWAI_PROFILE; given profile || profile=$default_profile
    suite=$KUWAI_SUITE; given suite || suite=luciole
    apps=$(python3 -I -c 'import json, sys; print(" ".join(json.load(open(sys.argv[1]))))' "$INSTALL/suite/manifest.json" 2>/dev/null || echo "luciole voxtype reaper shiori")
    if [ "$(tui_mode)" != plain-default ]; then
        step "Choose"
        "$KUWAI_HW" summary 2>/dev/null | sed 's/^/  /' || true
        given profile || profile=$(tui_choose "Package profile" "$profile" minimal desktop laptop)
        # shellcheck disable=SC2086
        given suite || suite=$(tui_multi "Companion apps" "$suite" $apps)
        given greeter || { tui_confirm "kuwai's login screen (greetd; the old one is kept for --undo)?" yes && greeter=on || greeter=off; }
        given plymouth || { tui_confirm "The boot splash?" yes && plymouth=on || plymouth=off; }
        given tune || { tui_confirm "Boot, sleep, memory and power settings (system/tune)?" yes && tune=on || tune=off; }
        given clipboard || { tui_confirm "Keep clipboard history (in your home folder until you clear it)?" no && clipboard=on || clipboard=off; }
        given feeds || { tui_confirm "GitHub and Gmail notifications?" no && feeds=on || feeds=off; }
    fi
    [[ $profile =~ ^(minimal|desktop|laptop)$ ]] || profile=$default_profile
    [[ $suite =~ ^[a-z,-]*$ ]] || suite=""
    log_line choose "profile=$profile suite=$suite greeter=$greeter plymouth=$plymouth tune=$tune clipboard=$clipboard feeds=$feeds"
    mkdir -p -- "$(dirname "$SEL")"
    tmp=$(mktemp "$SEL.XXXXXX")
    printf 'profile=%s\nsuite=%s\ngreeter=%s\nplymouth=%s\ntune=%s\nclipboard=%s\nfeeds=%s\n' \
        "$profile" "$suite" "$greeter" "$plymouth" "$tune" "$clipboard" "$feeds" >"$tmp"
    mv -fT -- "$tmp" "$SEL"
    ok "profile $profile; apps: ${suite:-none}; login screen $greeter, boot splash $plymouth, system settings $tune"
}

stage() {
    step "Root's checked copy of kuwai"
    if [ "$KUWAI_TRUST" = 1 ]; then ok "--trust-clone: root runs this clone ($REPO) as it is, trusting every file in it"; return 0; fi
    if [ -n "$KUWAI_TARGET" ]; then ok "inside $KUWAI_TARGET: no release is fetched"; return 0; fi
    if [ "$KUWAI_DRY" = 1 ]; then say "  would: $REPO/bin/kuwai-setup --system (fetch the newest signed release, check it, give root its own copy)"; return 0; fi
    "$REPO/bin/kuwai-setup" --system || die "root's copy wasn't put in place (above), so nothing runs as root"
    [ -L "$LIB/current" ] || die "root has no copy of kuwai yet: run the command above, then kuwai-installer --resume"
    [ -x "$LIB/current/install/apply-system.sh" ] \
        || die "root's copy ($(readlink "$LIB/current" 2>/dev/null)) is older than this installer; a newer release brings it (developing kuwai: --trust-clone)"
    ok "root's copy: $(basename "$(readlink "$LIB/current")")"
}

case ${1:-} in
    check) check ;;
    select) choose ;;
    stage) stage ;;
    *) echo "usage: 00-preflight.sh check|select|stage" >&2; exit 2 ;;
esac
