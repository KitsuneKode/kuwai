"""What a pretend window shows: a note you're writing, a chat, or an agent that asks and waits for the island's answer."""
import json
import os
import secrets
import signal
import sys
import termios
import time
import tty
from pathlib import Path

FAINT, DIM, BOLD, OFF = "\033[37;2m", "\033[90m", "\033[1m", "\033[0m"
GREEN, AMBER, RED = "\033[32m", "\033[33m", "\033[31m"
ASKS = Path.home() / ".local/state/kittymux/asks"
COMMAND = "rm -rf dist && bun run build"


def show(text="", wait=0.0):
    print(text, flush=True)
    time.sleep(wait)


def hide_cursor():
    print("\033[?25l", end="", flush=True)


def ask(key, agent, command, tool="Bash"):
    """Puts a question to the island the way an agent's hook does, and waits for the answer given there."""
    ident, now = secrets.token_hex(8), int(time.time())
    ASKS.mkdir(parents=True, exist_ok=True)
    question, answer, part = (ASKS / f"{key}.{kind}" for kind in ("json", "answer", "tmp"))
    part.write_text(json.dumps({"version": 2, "id": ident, "key": key, "agent": agent, "tool": tool,
                                "what": f"Run: {command}", "cwd": str(Path.home()), "at": now, "until": now + 45}))
    part.rename(question)
    while not answer.exists():
        time.sleep(0.02)
    said = answer.read_text().split()[0]
    question.unlink()
    return said


def cue(name):
    while not (Path("/run/k") / name).exists():
        time.sleep(0.02)


def play(rows, who):
    """A session from a script: a line to print, a number of seconds to wait, a cue to wait for, or a question with both its endings."""
    for row in rows:
        if isinstance(row, str):
            show(row)
        elif isinstance(row, (int, float)):
            time.sleep(row)
        elif "cue" in row:
            cue(row["cue"])
        elif "key" in row:
            sys.stdin.read(1)
            play(row["key"], who)
        else:
            show(f"{AMBER}◆{OFF} Wants to run\n  {BOLD}{row['ask']}{OFF}")
            said = ask(who["key"], who["agent"], row["ask"])
            show(f"{GREEN}✓ Allowed{OFF}\n" if said == "allow" else f"{RED}⊘ Denied{OFF}\n", 0.35)
            play(row[said], who)


def session():
    hide_cursor()
    tty.setcbreak(0)
    who = json.loads(Path(sys.argv[2]).read_text())
    play(who["rows"], who)
    time.sleep(600)


def agent():
    hide_cursor()
    build = [x for row in ("$ " + COMMAND, "  bundling 214 modules", "  dist/index.js   184 kB") for x in (DIM + row + OFF, 0.45)]
    play([f"{BOLD}Refactor the sign-in flow{OFF}\n", f"{DIM}●{OFF} Read src/auth/session.ts",
          f"{DIM}●{OFF} Edit src/auth/session.ts  {GREEN}+18{OFF} {RED}-41{OFF}",
          f"{DIM}●{OFF} Edit src/auth/login.tsx   {GREEN}+6{OFF} {RED}-9{OFF}\n", {"cue": "ask"},
          {"ask": COMMAND, "allow": [*build, f"{GREEN}✓{OFF} Build passed"], "deny": []}], {"key": "a1", "agent": "claude"})
    Path("/run/k/answered").touch()
    time.sleep(600)


def tests():
    """A long job on the other computer. It counts whether or not anybody is looking."""
    hide_cursor()
    show(f"{BOLD}Move the tests to Bun{OFF}\n{DIM}Codex on studio{OFF}\n\n")
    for n in range(96, 313):
        done = round(n / 312 * 30)
        print(f"\r{GREEN}{'▄' * done}{OFF}{FAINT}{'▄' * (30 - done)}{OFF}  {BOLD}{n}{OFF} of 312", end="", flush=True)
        time.sleep(0.11)
    time.sleep(600)


def steady(words):
    """The same words again whenever the window gets its real size."""
    hide_cursor()
    signal.pthread_sigmask(signal.SIG_BLOCK, [signal.SIGWINCH])
    while True:
        print("\033[H" + words.rstrip("\n").replace("\n", "\033[K\n") + "\033[J", end="", flush=True)
        signal.sigtimedwait([signal.SIGWINCH], 0.4)


def chart():
    """A week of tests, in the theme's own colours."""
    rows = (("Sign in", 31, 22), ("Search", 34, 18), ("Billing", 35, 14), ("Phones", 36, 20), ("Islands", 32, 11))
    steady("\n".join(f"\033[37m{name:<9}{OFF}\033[{tone}m{'█' * long}{OFF}" for name, tone, long in rows))


def paper():
    text = Path(sys.argv[2]).read_text() if len(sys.argv) > 2 else ""
    print(text, end="", flush=True)
    was = termios.tcgetattr(0)
    tty.setcbreak(0)
    try:
        while True:
            print(os.read(0, 64).decode(errors="ignore").replace("\r", "\n"), end="", flush=True)
    finally:
        termios.tcsetattr(0, termios.TCSADRAIN, was)


def still():
    steady(Path(sys.argv[2]).read_text())


if __name__ == "__main__":
    {"agent": agent, "session": session, "paper": paper, "still": still, "tests": tests, "chart": chart}[sys.argv[1]]()
