"""What a pretend window shows: a note you're writing, a chat, or an agent that asks and waits for the island's answer."""
import json
import os
import secrets
import sys
import time
from pathlib import Path

DIM, BOLD, OFF = "\033[38;5;245m", "\033[1m", "\033[0m"
GREEN, AMBER, RED = "\033[38;5;114m", "\033[38;5;215m", "\033[38;5;210m"
ASKS = Path.home() / ".local/state/kittymux/asks"
COMMAND = "rm -rf dist && bun run build"


def show(text="", wait=0.0):
    print(text, flush=True)
    time.sleep(wait)


def hide_cursor():
    print("\033[?25l", end="", flush=True)


def agent():
    hide_cursor()
    show(f"{BOLD}Refactor the sign-in flow{OFF}\n")
    show(f"{DIM}●{OFF} Read src/auth/session.ts")
    show(f"{DIM}●{OFF} Edit src/auth/session.ts  {GREEN}+18{OFF} {RED}-41{OFF}")
    show(f"{DIM}●{OFF} Edit src/auth/login.tsx   {GREEN}+6{OFF} {RED}-9{OFF}\n")
    cue = Path("/run/k/ask")
    while not cue.exists():
        time.sleep(0.02)
    show(f"{AMBER}◆{OFF} Wants to run {BOLD}{COMMAND}{OFF}")
    ident, now = secrets.token_hex(8), int(time.time())
    ASKS.mkdir(parents=True, exist_ok=True)
    ask, answer = ASKS / "a1.json", ASKS / "a1.answer"
    part = ASKS / "a1.tmp"
    part.write_text(json.dumps({"version": 2, "id": ident, "key": "a1", "agent": "claude", "tool": "Bash",
                                "what": f"Run: {COMMAND}", "cwd": str(Path.home()), "at": now, "until": now + 45}))
    part.rename(ask)
    while not answer.exists():
        time.sleep(0.02)
    said = answer.read_text().split()[0]
    ask.unlink()
    show(f"{GREEN}✓ Allowed{OFF}\n" if said == "allow" else f"{RED}⊘ Denied{OFF}\n", 0.35)
    if said == "allow":
        for row in ("$ rm -rf dist && bun run build", "  bundling 214 modules", "  dist/index.js   184 kB"):
            show(DIM + row + OFF, 0.45)
        show(f"{GREEN}✓{OFF} Build passed")
    Path("/run/k/answered").touch()
    time.sleep(600)


def paper():
    text = Path(sys.argv[2]).read_text() if len(sys.argv) > 2 else ""
    print(text, end="", flush=True)
    import termios
    import tty
    was = termios.tcgetattr(0)
    tty.setcbreak(0)
    try:
        while True:
            print(os.read(0, 64).decode(errors="ignore").replace("\r", "\n"), end="", flush=True)
    finally:
        termios.tcsetattr(0, termios.TCSADRAIN, was)


def still():
    hide_cursor()
    print(Path(sys.argv[2]).read_text(), end="", flush=True)
    time.sleep(600)


if __name__ == "__main__":
    {"agent": agent, "paper": paper, "still": still}[sys.argv[1]]()
