#!/usr/bin/env bash
set -euo pipefail
command -v gsettings >/dev/null 2>&1 || exit 0
SCHEMA=org.gnome.desktop.interface

if [ "$(gsettings get "$SCHEMA" color-scheme 2>/dev/null)" = "'default'" ]; then
    gsettings set "$SCHEMA" color-scheme prefer-dark
fi
if [ -d /usr/share/themes/adw-gtk3-dark ] && [ "$(gsettings get "$SCHEMA" gtk-theme 2>/dev/null)" = "'Adwaita'" ]; then
    gsettings set "$SCHEMA" gtk-theme adw-gtk3-dark
fi
