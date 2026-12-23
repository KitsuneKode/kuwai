"""Whether a terminal window may be read as pixels. Terminals have no accessibility tree, but their ttys tell.

A program that waits for a password turns echo off and keeps line editing on. Any tty of the window in that
state, or a program in front that reads secrets or hides another tty, and the window stays unread."""
import os
from pathlib import Path
import termios

APPS = {"kitty", "ghostty", "alacritty", "foot", "footclient", "wezterm-gui", "konsole", "gnome-terminal-server", "ptyxis", "ptyxis-agent", "kgx"}
SECRETIVE = {"sudo", "sudo-rs", "su", "doas", "ssh", "mosh", "mosh-client", "passwd", "gpg", "gpg2", "pinentry", "pass", "gopass", "op", "bw", "rbw",
             "cryptsetup", "login", "run0", "pkexec", "age", "ssh-keygen", "ssh-add", "tmux: client", "tmux", "screen", "zellij", "vault"}
MOST = 4000


def table():
    rows = {}
    for path in list(Path("/proc").iterdir())[:MOST]:
        if not path.name.isdigit():
            continue
        try:
            raw = (path / "stat").read_text()
        except OSError:
            continue
        name, _, rest = raw[raw.index("(") + 1:].rpartition(") ")
        f = rest.split()
        rows[int(path.name)] = (name, int(f[1]), int(f[2]), int(f[4]), int(f[5]))
    return rows


def descendants(pid, rows):
    kids = {}
    for p, row in rows.items():
        kids.setdefault(row[1], []).append(p)
    out, queue = [], [pid]
    while queue:
        for child in kids.get(queue.pop(), ()):
            out.append(child)
            queue.append(child)
    return out


def hidden_input(tty):
    major, minor = os.major(tty), os.minor(tty)
    if not 136 <= major <= 143:
        return True
    fd = os.open(f"/dev/pts/{(major - 136) * 256 + minor}", os.O_RDONLY | os.O_NOCTTY | os.O_NONBLOCK)
    try:
        flags = termios.tcgetattr(fd)[3]
    finally:
        os.close(fd)
    return bool(flags & termios.ICANON) and not flags & termios.ECHO


def readable(pid, rows=None):
    """True only when every tty under this terminal was looked at and none may hold a secret."""
    rows = rows if rows is not None else table()
    if pid not in rows or rows[pid][0] not in {a[:15] for a in APPS}:
        return False
    ttys = {}
    for p in descendants(pid, rows):
        name, _, group, tty, front = rows[p]
        if tty:
            ttys.setdefault(tty, set())
            if group == front:
                ttys[tty].add(name)
    try:
        return bool(ttys) and not any(names & SECRETIVE or hidden_input(tty) for tty, names in ttys.items())
    except (OSError, termios.error):
        return False
