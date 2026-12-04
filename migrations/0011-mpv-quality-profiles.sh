#!/usr/bin/env bash
# what: make mpv hardware decode route-aware and add power-situation quality profiles
# touches: $XDG_CONFIG_HOME/mpv/mpv.conf
# touches: $XDG_CONFIG_HOME/mpv/kuwai-profiles.conf
# touches: $XDG_CONFIG_HOME/mpv/scripts/kuwai-profile.lua
# touches: $XDG_STATE_HOME/kuwai/backups/video-mpv

exec python3 "$KUWAI_ROOT/bin/kuwai-video" mpv
