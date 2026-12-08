#!/usr/bin/env bash
set -euo pipefail
# shellcheck source=install/phases/user-env.sh
. "$(dirname "$(readlink -f "$0")")/user-env.sh"

step "kuwai for you (install.sh)"
opts=()
case ${KUWAI_CLIPBOARD:-} in on) opts+=(--clipboard) ;; off) opts+=(--no-clipboard) ;; esac
case ${KUWAI_FEEDS:-} in on) opts+=(--feeds) ;; off) opts+=(--no-feeds) ;; esac
if [ "$KUWAI_DRY" = 1 ]; then
    if [ "$KUWAI_TRUST" = 1 ] || [ -n "$KUWAI_TARGET" ]; then say "  would run: $REPO/install.sh ${opts[*]}"
    else say "  would run: $REPO/bin/kuwai-setup --tag <root's release> ${opts[*]} (that release's install.sh, checked again)"; fi
elif [ "$KUWAI_TRUST" = 1 ] || [ -n "$KUWAI_TARGET" ]; then
    KUWAI_SYSROOT=$KUWAI_TARGET "$REPO/install.sh" "${opts[@]}" || die "install.sh stopped (above)"
else
    tag=$(basename "$(readlink "$LIB/current" 2>/dev/null)" 2>/dev/null || true)
    [[ $tag =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "root has no checked copy of a release to match (kuwai-installer without --resume fetches one)"
    "$REPO/bin/kuwai-setup" --tag "$tag" "${opts[@]}" || die "kuwai setup stopped (above)"
fi
summary_add installed "kuwai for $(id -un)"

step "Companion apps"
if [ -z "$KUWAI_SUITE" ]; then ok "none chosen"; exit 0; fi
for s in ${KUWAI_SUITE//,/ }; do
    [[ $s =~ ^[a-z][a-z0-9-]{0,31}$ ]] && [ -x "$INSTALL/suite/$s.sh" ] || { warn "no companion app called $s"; continue; }
    "$INSTALL/suite/$s.sh" install || warn "$s: its setup stopped (above)"
done
