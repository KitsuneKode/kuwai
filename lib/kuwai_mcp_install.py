"""kuwai mcp install: add kuwai's MCP server to an agent, through that agent's own command.

It prints the exact command first and runs it only after a yes. An entry that is already there is shown
and left alone unless --replace is given. No config file is edited here; for an agent without such a
command the entry is printed for the person to paste.
"""
import argparse
import json
import os
import re
import shlex
import shutil
import subprocess
import sys
from pathlib import Path

NAME = "kuwai"
TOOL_ROOT = Path(__file__).resolve().parents[1]
AGENTS = {
    "claude": {"title": "Claude Code", "add": ["claude", "mcp", "add", "-s", "user", NAME, "--"],
               "get": ["claude", "mcp", "get", NAME], "remove": ["claude", "mcp", "remove", "-s", "user", NAME]},
    "codex": {"title": "Codex", "add": ["codex", "mcp", "add", NAME, "--"],
              "get": ["codex", "mcp", "get", NAME], "remove": ["codex", "mcp", "remove", NAME]},
    "opencode": {"title": "OpenCode", "add": ["opencode", "mcp", "add", "--global", NAME, "--"], "get": None, "remove": None},
}


def server_command(agent, env):
    data = Path(env.get("XDG_DATA_HOME") or Path(env.get("HOME", "/")) / ".local/share")
    stable = data / "kuwai/bin/kuwai"
    return [str(stable if stable.is_file() else TOOL_ROOT / "bin/kuwai"), "mcp", "--agent", agent]


def _run(argv, env):
    try:
        return subprocess.run(argv, env=env, stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=60)
    except (OSError, subprocess.TimeoutExpired) as exc:
        return subprocess.CompletedProcess(argv, 1, "", str(exc))


def snippet(agent, env):
    cmd = server_command(agent, env)
    return json.dumps({"mcpServers": {NAME: {"command": cmd[0], "args": cmd[1:]}}}, indent=2)


def already(spec, env):
    """What the agent says about an entry of ours. OpenCode has no command for one, so its settings are read."""
    if spec["get"]:
        have = _run(spec["get"], env)
        return have.stdout.strip() if have.returncode == 0 else None
    folder = Path(env.get("XDG_CONFIG_HOME") or Path(env.get("HOME", "/")) / ".config") / "opencode"
    for name in ("opencode.jsonc", "opencode.json"):
        try:
            if re.search(rf'"{NAME}"\s*:\s*{{', (folder / name).read_text()):
                return str(folder / name)
        except (OSError, UnicodeDecodeError):
            continue
    return None


def install(agent, env, yes=False, replace=False, dry_run=False, ask=None, say=print):
    spec = AGENTS.get(agent)
    if spec is None:
        say(f"Add this to {agent}'s MCP servers. Nothing was changed.\n\n{snippet(agent, env)}")
        return 0
    if not shutil.which(spec["add"][0], path=env.get("PATH")):
        say(f"{spec['title']} isn't installed. Nothing was changed.")
        return 1
    have = already(spec, env)
    steps = [[*spec["add"], *server_command(agent, env)]]
    if have is not None:
        say(f"{spec['title']} already has an entry called {NAME}:\n\n{have}\n")
        if not replace:
            say("It was left as it is. To replace it: " + shlex.join(["kuwai", "mcp", "install", agent, "--replace"]))
            return 0
        if spec["remove"]:
            steps.insert(0, spec["remove"])
    say(f"This {'replaces' if have is not None else 'adds'} one entry in {spec['title']}'s own settings, by running:\n")
    for step in steps:
        say("  " + shlex.join(step))
    say("\nIt lets that agent use a private desktop of its own, and ask to act on yours. Nothing else changes.\n")
    if dry_run:
        return 0
    if not yes and (ask is None or ask("Add it? [y/N] ").strip().lower() not in ("y", "yes")):
        say("Nothing was changed.")
        return 1
    for step in steps:
        done = _run(step, env)
        if done.returncode != 0:
            say(f"{spec['title']} refused the change:\n{(done.stderr or done.stdout).strip()}")
            return 1
    say(f"Done. Restart {spec['title']} to use it. To undo: {shlex.join(spec['remove']) if spec['remove'] else 'take ' + NAME + ' out of the MCP servers in its settings'}")
    return 0


def main(argv):
    p = argparse.ArgumentParser(prog="kuwai mcp install", description="Let an agent use kuwai: a private desktop of its own, and requests to act on yours.")
    p.add_argument("agent", help="claude, codex, opencode, or another agent's name to print an entry to paste")
    p.add_argument("--yes", action="store_true", help="don't ask")
    p.add_argument("--replace", action="store_true", help="replace an entry that is already there")
    p.add_argument("--dry-run", action="store_true", help="only show what would run")
    args = p.parse_args(argv)
    return install(args.agent.lower(), dict(os.environ), yes=args.yes, replace=args.replace, dry_run=args.dry_run,
                   ask=input if sys.stdin.isatty() else None)
