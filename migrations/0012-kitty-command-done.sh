#!/usr/bin/env bash
# what: kitty tells the notch when a long command ends in a pane you're not looking at (a ✓ or ✗; Settings → Finished commands)
# touches: $XDG_CONFIG_HOME/kitty/kitty.conf
# touches: $XDG_CONFIG_HOME/kitty/kuwai-commands.conf
# touches: $XDG_CONFIG_HOME/kitty/kuwai_commands.py
# touches: $XDG_STATE_HOME/kuwai/original

ROOT=${KUWAI_ROOT:-$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)}
SRC=$ROOT/home/.config/kitty
DIR=$XDG_CONFIG_HOME/kitty
CONF=$DIR/kitty.conf
LINE='globinclude kuwai-commands.conf'
STATE=$XDG_STATE_HOME/kuwai
FILES=(kuwai-commands.conf kuwai_commands.py)

[ -f "$SRC/kuwai-commands.conf" ] && [ -f "$SRC/kuwai_commands.py" ] || exit 0
command -v kitty >/dev/null 2>&1 || [ -d "$DIR" ] || exit 0
[ -L "$CONF" ] && exit 0

remember() { python3 "$ROOT/bin/kuwai_install.py" --state "$STATE" "$1" "$2" >/dev/null 2>&1 || true; }

changed=0
mkdir -p -- "$DIR"
for f in "${FILES[@]}"; do
    dst=$DIR/$f
    if [ -L "$dst" ] && [ "$(readlink -- "$dst")" = "$SRC/$f" ]; then continue; fi
    if [ -e "$dst" ] && [ ! -L "$dst" ]; then continue; fi
    remember remember "$dst"
    rm -f -- "$dst.kuwai-new"
    ln -s -- "$SRC/$f" "$dst.kuwai-new"
    mv -fT -- "$dst.kuwai-new" "$dst"
    remember installed "$dst"
    changed=1
done

if ! grep -qsE '^[[:space:]]*(glob)?include[[:space:]]+(\./)?kuwai(-commands)?\.conf[[:space:]]*$' "$CONF"; then
    remember remember "$CONF"
    tmp=$CONF.kuwai-new
    rm -f -- "$tmp"
    if [ -f "$CONF" ]; then
        cp -p -- "$CONF" "$tmp"
        [ -z "$(tail -c 1 -- "$tmp")" ] || printf '\n' >>"$tmp"
    else
        : >"$tmp"
    fi
    printf '%s\n' "$LINE" >>"$tmp"
    mv -f -- "$tmp" "$CONF"
    remember installed "$CONF"
    changed=1
fi

[ "$changed" = 1 ] && echo "kitty: a long command ending in a pane you're not looking at shows in the notch (from the next time kitty reads its config: Ctrl+Shift+F5, or a new kitty)"
exit 0
