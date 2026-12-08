#!/usr/bin/env bash
set -euo pipefail
command -v notify-send >/dev/null 2>&1 || exit 0
notify-send -a kuwai "Welcome to kuwai" \
    "Everything is set up. kuwai doctor checks the desktop; the installer's --undo takes it all back."
