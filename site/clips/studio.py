"""The other computer: SSH's own server on the sandbox's loopback, with a line that can be cut. `studio.py FOLDER`."""
import signal
import socket
import subprocess
import sys
from pathlib import Path

HOME = Path(sys.argv[1])
calls, cut = [], HOME / "cut"


def hang_up(*_):
    cut.touch()
    for call in calls:
        call.send_signal(signal.SIGKILL)
    subprocess.run(["pkill", "-KILL", "-x", "sshd-session"], check=False)


signal.signal(signal.SIGUSR1, hang_up)
signal.signal(signal.SIGUSR2, lambda *_: cut.unlink(missing_ok=True))
signal.signal(signal.SIGCHLD, signal.SIG_IGN)
door = socket.create_server(("127.0.0.1", 2222))
(HOME / "pid").write_text(str(__import__("os").getpid()))
while True:
    caller, _ = door.accept()
    with caller:
        if not cut.exists():
            calls.append(subprocess.Popen(["/usr/bin/sshd", "-i", "-f", HOME / "sshd", "-E", HOME / "log"], stdin=caller, stdout=caller))
