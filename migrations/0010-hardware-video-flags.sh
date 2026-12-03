#!/usr/bin/env bash
# what: enable hardware video decode and encode in Chromium and Electron flag files
# touches: $XDG_CONFIG_HOME/chrome-flags.conf
# touches: $XDG_CONFIG_HOME/chromium-flags.conf
# touches: $XDG_CONFIG_HOME/brave-flags.conf
# touches: $XDG_CONFIG_HOME/brave-origin-flags.conf
# touches: $XDG_CONFIG_HOME/microsoft-edge-stable-flags.conf
# touches: $XDG_CONFIG_HOME/code-flags.conf
# touches: $XDG_CONFIG_HOME/electron-flags.conf
# touches: $XDG_CONFIG_HOME/vesktop-flags.conf
# touches: $XDG_CONFIG_HOME/chatgpt-flags.conf
# touches: $XDG_CONFIG_HOME/youtube-music-flags.conf
# touches: $XDG_STATE_HOME/kuwai/backups/video-flags

exec python3 "$KUWAI_ROOT/bin/kuwai-video" apply
