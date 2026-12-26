"""through.py FROM TO COMMAND…: runs a command in this terminal and shows its test folder under the name of the real one."""
import fcntl
import os
import pty
import select
import signal
import sys
import termios
import tty

old, new = (word.encode() for word in sys.argv[1:3])
pid, line = pty.fork()
if not pid:
    os.execvp(sys.argv[3], sys.argv[3:])


def fit(*_):
    fcntl.ioctl(line, termios.TIOCSWINSZ, fcntl.ioctl(1, termios.TIOCGWINSZ, bytes(8)))


signal.signal(signal.SIGWINCH, fit)
fit()
tty.setraw(0)
held = b""
while True:
    ready, _, _ = select.select([0, line], [], [], 0.05)
    if 0 in ready:
        os.write(line, os.read(0, 4096))
    if line in ready:
        try:
            held += os.read(line, 65536)
        except OSError:
            break
    held = held.replace(old, new)
    keep = next((n for n in range(len(old) - 1, 0, -1) if ready and held.endswith(old[:n])), 0)
    os.write(1, held[:len(held) - keep])
    held = held[len(held) - keep:]
