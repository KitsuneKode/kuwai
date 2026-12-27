#!/usr/bin/env bash
if [[ $0 == */kuwai-ctl && ${1:-} == update-self && $(</etc/hostname) == kuwai-vm ]]; then
    set -T
    trap 'case "$PROOF_STEP:$BASH_COMMAND" in
        fetch:"net_git fetch --quiet --no-tags"*|fetch:fetch_release*|pin:pin_release|receipt:hold_config|checkout:finish_update|rollback-point:*kuwai-migrations*|migrated:*"diff --quiet"*|activated:"rm -f -- "*pending*)
            trap - DEBUG
            echo PROOF-HIT
            kill -STOP "$BASHPID" ;;
    esac' DEBUG
fi
