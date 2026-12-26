#!/bin/bash
set -uo pipefail
export LC_ALL=C
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
volatile='^/(var/lib/(pacman|lastlog|plymouth|logrotate|systemd/(timers|random-seed|coredump|linger|catalog|timesync|rfkill|backlight|pstore|network)|dbus|NetworkManager|upower|colord|power-profiles-daemon|AccountsService|udisks2|bluetooth|private|machines|portables|geoclue|fwupd|flatpak)'
volatile+='|root/(\.cache|\.ssh)|home/[^/]+/(\.cache|\.ssh|kuwai|\.bash_history|\.lab)|etc/(\.updated|ld\.so\.cache|\.pwd\.lock|resolv\.conf|machine-id|pacman\.d/gnupg)'
volatile+='|usr/share/(mime|icons/[^/]+/icon-theme\.cache|applications/mimeinfo\.cache|glib-2\.0/schemas/gschemas\.compiled|info/dir|vim|fonts/.*/(fonts\.(dir|scale)|\.uuid))'
volatile+='|usr/lib/(udev/hwdb\.bin|locale/locale-archive|gio/modules/giomodule\.cache|gdk-pixbuf-2\.0/.*/loaders\.cache|gconv/gconv-modules\.cache|modules/[^/]+/modules\.)|boot/loader/random-seed)'
pacman -Qlq | sed 's,/$,,' | sort -u >"$work/owned"
{
    pacman -Q | sed 's/^/package /'
    systemctl list-unit-files --no-legend --no-pager | awk '$2 ~ /^(enabled|masked|linked)/ { print "unit", $1, $2 }'
    cut -d: -f1 /etc/passwd | sed 's/^/account /'
    cut -d: -f1 /etc/group | sed 's/^/group /'
    find /etc /boot /usr /opt /srv /root /home /var/lib /var/spool -printf '%p\t%y\t0o%m %u:%g\t%l\n' 2>/dev/null \
        | grep -Ev "$volatile" >"$work/all"
    awk -F'\t' 'NR == FNR { own[$1] = 1; next } $2 == "f" && !(($1 in own) && $1 ~ /^\/usr\//) { printf "%s%c", $1, 0 }' "$work/owned" "$work/all" \
        | xargs -0 -r sha256sum -- >"$work/sums" 2>/dev/null
    awk -F'\t' -v owned="$work/owned" -v sums="$work/sums" '
        BEGIN {
            while ((getline line <owned) > 0) own[line] = 1
            while ((getline line <sums) > 0) sum[substr(line, 67)] = substr(line, 1, 20)
        }
        ($1 in own) && ($2 == "d" || $1 ~ /^\/usr\//) { next }
        { mine = ($1 in own) ? " (package)" : "" }
        $2 == "d" { print "file " $1 "/ " $3; next }
        $2 == "l" { print "file " $1 " " $3 " -> " $4 mine; next }
        { print "file " $1 " " $3 " " sum[$1] mine }' "$work/all"
} | sort -u
