"""A terminal on another computer that outlives its connection, and the quiet listener beside it.

`session` runs in the terminal: it signs in, opens the computer's own tmux session and comes back to it
after a dropped connection. `watch` runs behind it while the window is open or something is still
running there, and only reads what tmux reports."""
import fcntl
import os
import select
import signal
import subprocess
import sys
import termios
import time

import kuwai_computers as computers

WAITS = (1, 2, 4, 8, 15, 30)
GIVE_UP_S = 1800
LONGEST_S = 12 * 3600
RESTORE = "\x1b[?1049l\x1b[?1000l\x1b[?1002l\x1b[?1003l\x1b[?1006l\x1b[?2004l\x1b[?25h\x1b[0m\r\n"
HAS_TMUX = ("command -v tmux",)
ENTER = (f"tmux new-session -A -s {computers.SESSION}",)
LISTEN = (f"tmux -C attach-session -f no-output,ignore-size,read-only -t ={computers.SESSION}",)
STILL = (f"tmux has-session -t ={computers.SESSION}",)


def say(text):
    print(text, flush=True)


def leave(signum, frame):
    raise SystemExit(128 + signum)


def quiet(name, remote):
    return subprocess.run(computers.through(name, *computers.OURS, *computers.QUIET, remote=remote), stdin=subprocess.DEVNULL,
                          stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=30).returncode


def listener(name):
    me = os.path.join(os.path.dirname(os.path.dirname(os.path.realpath(__file__))), "bin", "kuwai-computers")
    subprocess.Popen([sys.executable, me, "watch", name], stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                     stderr=subprocess.DEVNULL, start_new_session=True)


def come_back(name):
    """Wait for the computer to answer again. "" once connected, else why it can't be without the person."""
    tries = 0
    while True:
        why = computers.connect(name)
        if why in ("", "identity"):
            return why
        if why == "signin":
            return computers.connect(name, ask=True)
        time.sleep(WAITS[min(tries, len(WAITS) - 1)])
        tries += 1


def session(name):
    computers.find(name)
    for sig in (signal.SIGHUP, signal.SIGTERM):
        signal.signal(sig, leave)
    tty = termios.tcgetattr(0) if os.isatty(0) else None
    computers.change(name, window=computers.me(), pids=computers.family(), link="connecting")
    watched = False
    try:
        if computers.connect(name, ask=True):
            say(f"Couldn't connect to {name}.")
            return 1
        while True:
            lasts = quiet(name, HAS_TMUX) == 0
            computers.change(name, link="on", lasts=lasts)
            if lasts:
                if quiet(name, STILL) != 0:
                    quiet(name, (f"tmux new-session -d -s {computers.SESSION}",))
                listener(name)
                watched = True
            else:
                say(f"{name} has no tmux, so what you start here ends if the connection drops.")
            code = subprocess.run(computers.through(name, *computers.OURS, "-t", remote=ENTER if lasts else ())).returncode
            if code != 255 or computers.connected(name):
                return code
            computers.change(name, link="lost")
            if tty:
                termios.tcsetattr(0, termios.TCSADRAIN, tty)
            sys.stdout.write(RESTORE)
            say(f"The connection to {name} dropped. " + ("What was running there keeps running." if lasts else "What was running there has ended."))
            say("Reconnecting. Press Ctrl+C to stop.")
            why = come_back(name)
            if why:
                say(f"{name} now has a different host key. Check it before you connect again." if why == "identity" else f"Couldn't sign in to {name}.")
                return 1
    except KeyboardInterrupt:
        return 130
    except subprocess.TimeoutExpired:
        say(f"{name} stopped answering.")
        return 1
    finally:
        row = computers.change(name, window=None, pids=None, link=None)["computers"].get(name) or {}
        if computers.alive(row.get("watch")):
            os.kill(row["watch"][0], signal.SIGUSR1)
        elif not watched:
            computers.disconnect(name)


class Listener:
    def __init__(self, name):
        self.name = name
        self.panes = computers.Panes()
        self.shown = {}
        self.wake, self.woken = os.pipe()
        os.set_blocking(self.woken, False)
        os.set_blocking(self.wake, False)
        signal.set_wakeup_fd(self.woken)
        signal.signal(signal.SIGUSR1, lambda *_: None)
        self.until = time.time() + LONGEST_S

    def wanted(self):
        row = computers.live()["computers"].get(self.name) or {}
        if computers.alive(row.get("window")):
            self.until = time.time() + LONGEST_S
            return True
        return bool(self.panes.busy()) and time.time() < self.until

    def show(self, now, event=None):
        row = self.panes.row(now)
        if event or row != self.shown:
            self.shown = row
            computers.change(self.name, event=event, **row)

    def listen(self):
        """Read the session until it ends or the link drops. The exit code of ssh, or None when nobody needs this any more."""
        far = subprocess.Popen(computers.through(self.name, *computers.OURS, *computers.QUIET, remote=LISTEN),
                               stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
        rest = b""
        try:
            far.stdin.write((computers.ASK + computers.PANES).encode())
            far.stdin.flush()
            while True:
                now = time.time()
                ready, _, _ = select.select([far.stdout, self.wake], [], [], self.panes.next_look(now))
                now = time.time()
                if self.wake in ready:
                    os.read(self.wake, 512)
                if far.stdout in ready:
                    data = os.read(far.stdout.fileno(), 65536)
                    if not data:
                        return far.wait()
                    *lines, rest = (rest + data).split(b"\n")
                    rest = rest[-65536:]
                    for raw in lines:
                        event, ask = self.panes.feed(raw.decode("utf-8", "replace").rstrip("\r"), now)
                        if event and (event["kind"] == "needs" or event["seconds"] >= computers.SHOWN_AFTER_S):
                            self.show(now, event)
                        if ask:
                            far.stdin.write(computers.PANES.encode())
                            far.stdin.flush()
                self.show(now)
                if not self.wanted():
                    return None
        except OSError as err:
            if not computers.unreachable(err):
                raise
            return 255
        finally:
            for pipe in (far.stdin, far.stdout):
                try:
                    pipe.close()
                except OSError:
                    pass
            if far.poll() is None:
                far.terminate()
                far.wait()

    def back(self):
        """After a dropped link: the window reconnects if there is one; otherwise try with keys alone for a while."""
        since, tries = time.time(), 0
        while time.time() - since < GIVE_UP_S:
            row = computers.live()["computers"].get(self.name) or {}
            window = computers.alive(row.get("window"))
            if computers.connected(self.name) or (not window and computers.connect(self.name) == ""):
                return True
            ready, _, _ = select.select([self.wake], [], [], WAITS[min(tries, len(WAITS) - 1)])
            if ready:
                os.read(self.wake, 512)
            tries += 1
            if not self.wanted():
                return False
        return False

    def run(self):
        while True:
            code = self.listen()
            if code is None:
                return
            if computers.connected(self.name):
                if quiet(self.name, STILL) != 0 or code not in (0, 255):
                    return
                time.sleep(1)
                continue
            computers.change(self.name, link="lost")
            if not self.back():
                if self.panes.busy():
                    computers.change(self.name, event={"kind": "lost", "command": self.panes.busy()[0].label})
                return
            computers.change(self.name, link="on")


def watch(name):
    computers.find(name)
    with open(computers.links_dir() / f"{name}.watch", "a") as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except OSError:
            return 0
        computers.change(name, watch=computers.me())
        try:
            Listener(name).run()
        finally:
            row = computers.change(name, watch=None, command=None, since=None, more=None)["computers"].get(name) or {}
            if not computers.alive(row.get("window")):
                computers.disconnect(name)
    return 0
