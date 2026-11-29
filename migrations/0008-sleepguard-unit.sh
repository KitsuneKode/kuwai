#!/usr/bin/env bash
# what: the lock-before-sleep guard runs as kuwai-sleepguard.service, so stopping or restarting the shell never leaves sleep unguarded
# touches: $XDG_CONFIG_HOME/systemd/user/kuwai-sleepguard.service

d="$XDG_CONFIG_HOME/systemd/user"
[ -e "$d/kuwai-auth.service" ] || [ -e "$d/kuwai-shell.service" ] || exit 0
u=kuwai-sleepguard.service
src="$KUWAI_ROOT/systemd/$u"
[ -f "$src" ] || exit 0
[ "$(readlink -f "$d/$u" 2>/dev/null)" = "$(readlink -f "$src")" ] && exit 0
[ -e "$d/$u" ] && [ ! -L "$d/$u" ] && exit 0
ln -sfn -- "$src" "$d/$u"
systemctl --user daemon-reload 2>/dev/null || true
systemctl --user start "$u" 2>/dev/null || true
echo "$u on: sleep waits for the lock screen even while the shell is stopped or restarting"
