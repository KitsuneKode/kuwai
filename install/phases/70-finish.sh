#!/usr/bin/env bash
set -euo pipefail
# shellcheck source=install/phases/user-env.sh
. "$(dirname "$(readlink -f "$0")")/user-env.sh"

step "Finished"
if [ "$KUWAI_DRY" = 1 ]; then
    say "Dry run: nothing was changed. Without --dry-run the same steps run for real."
    exit 0
fi
"$REPO/bin/kuwai-done" mark full-install
if [ -n "$KUWAI_TARGET" ]; then ok "installed inside $KUWAI_TARGET; nothing to reboot"; exit 0; fi
if tui_confirm "Reboot now? The login screen and the boot settings start with it." no; then
    log_line reboot "the owner chose to reboot"
    systemctl reboot
else
    say "Reboot when you're ready: the login screen and the boot settings start with the next boot."
fi
