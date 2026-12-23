#!/usr/bin/env bash
set -u
REPO=$(cd "$(dirname "$(readlink -f "$0")")/../.." && pwd)
if [ "${1:-}" != --inside ]; then
    exec timeout -k 3 90 unshare --user --map-root-user --map-auto --mount --pid --net --ipc --uts --fork --kill-child --mount-proc \
        env -i PATH=/usr/bin LANG=C.UTF-8 bash "$0" --inside
fi

FAILS=0
check() { if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: got '$2', wanted '$3'"; FAILS=1; fi; }

mount -t tmpfs none /tmp && mkdir -p /tmp/etc/pam.d /tmp/etc/greetd /tmp/bin /tmp/state
cp -L /etc/ld.so.cache /etc/nsswitch.conf /tmp/etc/
printf 'root:x:0:0::/root:/bin/bash\ngreeter:x:900:900::/tmp/g:/bin/bash\nme:x:1000:1000::/tmp/me:/bin/bash\n' >/tmp/etc/passwd
printf 'root:x:0:\ngreeter:x:900:\nme:x:1000:\n' >/tmp/etc/group
for s in greetd other; do printf 'auth required pam_permit.so\naccount required pam_permit.so\nsession required pam_permit.so\n' >/tmp/etc/pam.d/$s; done
cat >/tmp/etc/greetd/config.toml <<'CONF'
[general]
source_profile = false

[terminal]
vt = 1

[default_session]
command = "/var/lib/kuwai-greeter/compositor-start"
user = "greeter"
CONF
mount --bind /tmp/etc /etc
mount -t tmpfs none /run && mount -t tmpfs none /var/lib
chmod 777 /tmp/state
mkdir -p /run/user/1000 /tmp/me/.config/kuwai/hypr /tmp/g /var/lib/kuwai-greeter
touch /tmp/me/.config/kuwai/hypr/hyprland.lua
chown -R 1000:1000 /run/user/1000 /tmp/me && chown 900:900 /tmp/g && chmod 700 /run/user/1000
cp "$REPO/greeter/session-start" /var/lib/kuwai-greeter/
printf '#!/bin/sh\necho "greeter as $(id -un)" >>/tmp/state/trace\nsleep 60\n' >/var/lib/kuwai-greeter/compositor-start
cat >/tmp/bin/start-hyprland <<'FAKE'
#!/bin/bash
echo "locked session as $(id -un)" >>/tmp/state/trace
while [ $# -gt 0 ]; do [ "$1" != --locked-cmd ] || locker=$2; shift; done
sh -c "$locker"
if [ -e /tmp/state/holds ]; then
    printf 'secure\nunlocked\n' 1<>"$KUWAI_LOCKED_START"
    exec sleep 2
fi
printf 'lost\n' 1<>"$KUWAI_LOCKED_START"
exec sleep 60
FAKE
chmod 755 /tmp/bin/start-hyprland /var/lib/kuwai-greeter/*
mount --bind /tmp/bin/start-hyprland /usr/bin/start-hyprland

mkdir -p /tmp/root/etc && cp -R /etc/greetd /tmp/root/etc/ && cp /etc/passwd /tmp/root/etc/ && mkdir -p /tmp/root/var/lib && cp -R /var/lib/kuwai-greeter /tmp/root/var/lib/
chown -R 1000:1000 /tmp/root
cp -R "$REPO/system" /tmp/system && chmod -R a+rX /tmp/system
setpriv --reuid 1000 --regid 1000 --clear-groups env KUWAI_SYSROOT=/tmp/root SUDO_USER=me /tmp/system/locked-start on --trust-clone >/dev/null || { echo "FAIL locked-start on"; exit 1; }
sed 's/^vt = 1$/vt = "none"/' /tmp/root/etc/greetd/config.toml >/etc/greetd/config.toml

boot() { greetd >>/tmp/state/greetd.log 2>&1 & G=$!; }
halt() { kill "$G" 2>/dev/null; wait "$G" 2>/dev/null; }
trace() { paste -sd, /tmp/state/trace 2>/dev/null; }
greeted() { for _ in {1..120}; do ! grep -q '^greeter' /tmp/state/trace 2>/dev/null || return 0; sleep 0.1; done; }
clean() { : >/tmp/state/trace; chmod 666 /tmp/state/trace; }
fresh() { clean; rm -f /run/greetd.run /tmp/me/.local/state/kuwai/locked-start.failed; }

fresh; touch /tmp/state/holds
boot; greeted
check "a boot opens the locked session, and the greeter when it ends" "$(trace)" "locked session as me,greeter as greeter"
halt; clean
boot; greeted
check "greetd started again in the same boot shows the greeter only" "$(trace)" "greeter as greeter"
halt

fresh; rm -f /tmp/state/holds
boot; greeted
check "a lock that can't be kept up ends at the greeter" "$(trace)" "locked session as me,greeter as greeter"
halt; clean; rm -f /run/greetd.run
boot; greeted
check "the next boot goes straight to the greeter" "$(trace)" "greeter as greeter"
halt

fresh
printf 'auth required pam_permit.so\naccount required pam_deny.so\nsession required pam_permit.so\n' >/etc/pam.d/greetd
cp /etc/pam.d/other /etc/pam.d/greetd-greeter
boot; for _ in {1..50}; do kill -0 "$G" 2>/dev/null || break; sleep 0.1; done
wait "$G"; check "an account greetd can't open makes greetd stop" "$?" 1
check "and it leaves no mark that it tried" "$(ls /run/greetd.run 2>/dev/null)" ""
eval "$(sed -n 's/^ExecStopPost=-//p' /tmp/root/etc/systemd/system/greetd.service.d/kuwai-locked-start.conf)"
boot; greeted
check "with the drop-in's touch, systemd's restart shows the greeter" "$(trace)" "greeter as greeter"
halt
[ $FAILS = 0 ] || tail -20 /tmp/state/greetd.log
exit $FAILS
