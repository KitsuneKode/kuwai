#!/usr/bin/env bash
set -euo pipefail
[[ $EUID == 0 && -e /etc/arch-release && ( -f /.dockerenv || -f /run/.containerenv ) ]] || exit 2
[[ $1 =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || exit 2
trap 'echo "FAIL  The release check failed. Only the test container changed. Review the last step above." >&2' ERR
if ! command -v qs >/dev/null; then
    mapfile -t packages < <(awk -F: 'NF && !/^#/ {print $2}' /in/packages/{core,fonts}.txt)
    time pacman -Syu --needed --noconfirm git python gnupg "${packages[@]}"
fi
useradd -m kwrelease
runuser -u kwrelease -- env -i PATH=/usr/bin HOME=/home/kwrelease LANG=C.UTF-8 USER=kwrelease KUWAI_SYSROOT=/home/kwrelease/root bash -es -- "$1" <<'USER'
set -euo pipefail
cd
cp -r /in/repo repo
mkdir -p .config/{hypr,fastfetch,mpv,waybar,systemd/user}
echo personal >.config/mpv/mpv.conf
chmod 600 .config/mpv/mpv.conf
ln -s ../hypr/hyprland.lua .config/waybar/config
ln -s /dev/null .config/systemd/user/kuwai-feeds.service
echo 'other session' >.config/hypr/hyprland.lua
echo 'original' >.config/fastfetch/config.jsonc
snapshot() {
    python - <<'PY'
import hashlib, os
from pathlib import Path
for d, dirs, files in os.walk('.'):
    if d == '.':
        dirs[:] = sorted(set(dirs) - {'repo', 'root', '.cache'})
    dirs.sort()
    for name in sorted(files + dirs):
        p = Path(d, name)
        if p.is_symlink():
            print(p, '->', p.readlink())
        elif p.is_file():
            print(p, oct(p.stat().st_mode), hashlib.sha256(p.read_bytes()).hexdigest())
PY
}
work=$(mktemp -d)
setup=(/in/bin/kuwai-setup --source "$HOME/repo" --tag "$1")
snapshot >"$work/before"
"${setup[@]}" --preview
snapshot >"$work/preview"
diff -u "$work"/{before,preview}
test ! -e "$KUWAI_SYSROOT"
echo "PASS  verified preview left user files and system copy alone"
time "${setup[@]}"
stable=$HOME/.local/share/kuwai
test "$(git -C "$stable" rev-parse HEAD)" = "$(git -C repo rev-parse "$1^{commit}")"
test -L .config/fastfetch/config.jsonc
session=$KUWAI_SYSROOT/usr/local/lib/kuwai/current/system/session
"$session" --check
test "$(cat .config/hypr/hyprland.lua)" = 'other session'
time "$stable/bin/kuwai-loadtest" HEAD
time "$stable/bin/kuwai-loadtest" HEAD greeter.qml
echo "PASS  signed install and offscreen shell and greeter loads"
snapshot >"$work/installed"
time "${setup[@]}"
snapshot >"$work/again"
diff -u "$work"/{installed,again}
echo "PASS  identical file hashes, modes and links after second setup"
if [[ -x /in/candidate/install.sh ]]; then
    echo "Checking uninstall with the candidate"
    /in/candidate/install.sh --uninstall
else
    echo "Checking uninstall with the signed release"
    "$stable/install.sh" --uninstall
fi
"$session" --undo
test ! -e "$KUWAI_SYSROOT/usr/share/wayland-sessions/kuwai.desktop"
test ! -e "$KUWAI_SYSROOT/usr/local/bin/kuwai-session"
snapshot >"$work/after"
diff -u "$work"/{before,after} >"$work/all.diff" || test $? = 1
echo "Full diff including retained files: $(grep -c '^+\.' "$work/all.diff") additions, $(grep -c '^-\.' "$work/all.diff") removals"
test "$(cat .config/kuwai/collect.conf)" = "$(printf 'clipboard=off\nfeeds=off')"
grep -vE '^\.local/(share|state)/kuwai/|^\.config/kuwai/collect\.conf ' "$work/after" >"$work/restored"
diff -u "$work"/{before,restored}
echo "PASS  restored desktop file list, modes, links and contents (checkout, settings, state and cache retained)"
USER
