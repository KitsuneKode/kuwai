"""Connect a coding agent to the island through that agent's own official hooks.

An agent's settings are changed only when the owner asks (`kuwai agents connect NAME`). What was there stays,
the first copy is kept beside it, and a file that can't be read is left alone. `kuwai agents disconnect NAME`
takes out only what kuwai added.
"""
import argparse
import json
import os
import re
import shlex
import shutil
import sys
import tempfile
import tomllib
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from kuwai_agent_registry import AGENTS, agent_for, command_path

MARK = "kuwai-agent-hook"
PLUGINS = Path(__file__).resolve().parent / "agent-hooks"
TURN = ["UserPromptSubmit", "PostToolUse", "Stop", "SessionEnd"]
FULL = "Finished, needs you, failed"

HOOKS = {
    "claude": {"file": "settings.json", "homes": [".claude", ".claude_*"], "shape": "groups", "says": FULL,
               "events": [*TURN, "PermissionRequest", "Notification", "StopFailure", "Interrupt"]},
    "codex": {"file": "hooks.json", "homes": [".codex", ".codex_*"], "shape": "groups", "says": "Finished, needs you",
              "events": [*TURN, "PermissionRequest", "Interrupt"],
              "then": "Codex runs a new hook only after you trust it: open Codex and enter /hooks.",
              "gap": "Codex has no event for a turn that fails."},
    "grok": {"file": "hooks/kuwai.json", "homes": [".grok", ".grok_*"], "shape": "groups", "own": True, "says": FULL,
             "events": [*TURN, "Notification", "StopFailure", "StopCancelled"]},
    "cursor": {"file": "hooks.json", "homes": [".cursor"], "shape": "flat", "says": "Finished, failed",
               "events": ["sessionStart", "beforeSubmitPrompt", "preToolUse", "postToolUse", "stop", "sessionEnd"],
               "gap": "Cursor has no event for a question or an approval."},
    "opencode": {"file": "plugins/kuwai.js", "homes": [".config/opencode"], "shape": "source", "source": "opencode.js", "own": True,
                 "says": FULL},
    "antigravity": {"file": "hooks.json", "homes": [".gemini/config"], "shape": "named", "says": "Finished, failed",
                    "events": ["PreInvocation", "PostToolUse", "Stop"], "grouped": ["PostToolUse"],
                    "gap": "Antigravity has no event for a question or an approval."},
    "pi": {"file": "extensions/kuwai.ts", "homes": [".pi/agent"], "shape": "source", "source": "pi.ts", "own": True,
           "says": "Finished, failed", "gap": "Pi doesn't ask before it acts, so there is nothing to report."},
    "kiro": {"file": "hooks/kuwai.json", "homes": [".kiro"], "shape": "kiro", "own": True, "says": "Finished, needs you",
             "events": [*TURN, "PermissionRequest"], "gap": "Kiro has no event for a turn that fails. Its command line needs version 3.4 or newer."},
    "devin": {"file": "config.json", "homes": [".config/devin"], "shape": "groups", "says": "Finished, needs you",
              "events": ["SessionStart", *TURN[:1], "PreToolUse", *TURN[1:], "PermissionRequest", "Notification"],
              "gap": "Devin has no event for a turn that fails."},
    "droid": {"file": "settings.json", "beside": "hooks.json", "homes": [".factory"], "shape": "groups", "says": "Finished, needs you",
              "events": [*TURN, "Notification"], "gap": "Factory Droid has no event for a turn that fails."},
    "gemini": {"file": "settings.json", "homes": [".gemini"], "shape": "groups", "says": "Finished, needs you",
               "events": ["BeforeAgent", "AfterTool", "AfterAgent", "Notification", "SessionEnd"],
               "gap": "Gemini has no event for a turn that fails."},
    "copilot": {"file": "hooks/kuwai.json", "homes": [".copilot"], "shape": "copilot", "own": True, "says": FULL,
                "events": ["userPromptSubmitted", "postToolUse", "agentStop", "errorOccurred", "notification", "sessionEnd"]},
    "amp": {"file": "plugins/kuwai.ts", "homes": [".config/amp"], "shape": "source", "source": "amp.ts", "own": True,
            "says": "Finished, failed", "gap": "Amp's plugins aren't told about a question or an approval."},
    "kimi": {"file": "config.toml", "homes": [".kimi"], "shape": "toml", "says": FULL,
             "events": [*TURN, "Notification", "StopFailure"]},
    "qwen": {"file": "settings.json", "homes": [".qwen"], "shape": "groups", "says": FULL,
             "events": [*TURN, "PermissionRequest", "Notification", "StopFailure"]},
    "auggie": {"file": "settings.json", "homes": [".augment"], "shape": "groups", "says": "Finished, failed",
               "events": ["PromptSubmit", "PostToolUse", "Stop", "SessionEnd"],
               "gap": "Auggie's notices don't say when it is waiting for you."},
}

NO_HOOKS = {
    "fx": "fx documents no hook for what it is doing.",
    "muse": "Muse Code documents no hook.",
    "goose": "Goose documents no hook for what it is doing.",
    "vibe": "Vibe documents no hook for what it is doing.",
    "junie": "Junie documents no hook for what it is doing.",
    "kilo": "Kilo documents no hook for what it is doing.",
    "aider": "Aider can only run a command when it waits for you, and that command isn't told which session.",
    "crush": "Crush documents no hook for what it is doing.",
}


class Refused(Exception):
    pass


def hook_command(env=None):
    env = os.environ if env is None else env
    data = Path(env.get("XDG_DATA_HOME") or Path(env.get("HOME", "/")) / ".local/share")
    stable = data / "kuwai/bin/kuwai-agent-hook"
    return str(stable if stable.is_file() else Path(__file__).resolve().parents[1] / "bin/kuwai-agent-hook")


def places(agent, home):
    """Each settings file kuwai would write for this agent: one per home of it, the usual one when it has none yet."""
    spec = HOOKS[agent]
    found = sorted({p for g in spec["homes"] for p in Path(home).glob(g) if p.is_dir()}) or [Path(home) / spec["homes"][0]]
    return [d / spec["beside"] if spec.get("beside") and (d / spec["beside"]).exists() else d / spec["file"] for d in found]


def read(path):
    try:
        return path.read_text(encoding="utf-8")
    except FileNotFoundError:
        return ""
    except (OSError, UnicodeDecodeError) as err:
        raise Refused(f"{path} can't be read, so it was left as it is.") from err


def read_json(path):
    text = read(path)
    if not text.strip():
        return {}
    try:
        value = json.loads(text)
    except ValueError as err:
        raise Refused(f"{path} isn't plain JSON, so it was left as it is.") from err
    if not isinstance(value, dict):
        raise Refused(f"{path} isn't in the form kuwai expects, so it was left as it is.")
    return value


def write(path, text):
    path = path.resolve()
    path.parent.mkdir(parents=True, exist_ok=True)
    mode = 0o600
    if path.exists():
        mode = path.stat().st_mode & 0o777
        backup = path.with_name(path.name + ".kuwai-bak")
        if not backup.exists() and MARK not in read(path):
            shutil.copy2(path, backup)
    fd, tmp = tempfile.mkstemp(prefix=".tmp-", dir=path.parent)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as out:
            out.write(text)
        os.chmod(tmp, mode)
        os.replace(tmp, path)
    except BaseException:
        Path(tmp).unlink(missing_ok=True)
        raise


def ours(entry):
    return MARK in json.dumps(entry)


def without(entries):
    """The hook lists of one event with only kuwai's own commands taken out, other people's in the same group kept."""
    kept = []
    for e in entries if isinstance(entries, list) else []:
        if isinstance(e, dict) and isinstance(e.get("hooks"), list) and ours(e):
            rest = [h for h in e["hooks"] if not ours(h)]
            if rest:
                kept.append({**e, "hooks": rest})
        elif not ours(e):
            kept.append(e)
    return kept


def command(agent, event, hook):
    return shlex.join([hook, "--agent", agent, "--event", event])


def merged(agent, path, hook):
    """The whole text of the settings file with kuwai's hooks in it; with no hook given, without them."""
    spec, shape = HOOKS[agent], HOOKS[agent]["shape"]
    if spec.get("own"):
        if path.exists() and MARK not in read(path):
            raise Refused(f"{path} isn't kuwai's, so it was left as it is.")
        if not hook:
            return None
    if shape == "source":
        return (PLUGINS / spec["source"]).read_text(encoding="utf-8").replace('"@HOOK@"', json.dumps(hook))
    if shape == "kiro":
        return dump({"version": "v1", "hooks": [{"name": "kuwai " + ev, "trigger": ev, "action": {"type": "command", "command": command(agent, ev, hook)}}
                                                for ev in spec["events"]]})
    if shape == "copilot":
        return dump({"version": 1, "hooks": {ev: [{"type": "command", "bash": command(agent, ev, hook)}] for ev in spec["events"]}})
    if shape == "toml":
        return merged_toml(agent, path, hook)
    doc = read_json(path)
    if shape == "named":
        doc.pop("kuwai", None)
        if hook:
            one = {ev: {"type": "command", "command": command(agent, ev, hook)} for ev in spec["events"]}
            doc["kuwai"] = {ev: [{"matcher": "", "hooks": [h]}] if ev in spec["grouped"] else [h] for ev, h in one.items()}
        return dump(doc)
    top = doc if path.name == spec.get("beside") else doc.get("hooks", {})
    if not isinstance(top, dict):
        raise Refused(f"{path} isn't in the form kuwai expects, so it was left as it is.")
    for ev in [k for k, v in top.items() if ours(v)]:
        top[ev] = without(top[ev])
        if not top[ev]:
            del top[ev]
    for ev in spec["events"] if hook else []:
        if not isinstance(top.get(ev, []), list):
            raise Refused(f"{path} isn't in the form kuwai expects, so it was left as it is.")
        one = {"command": command(agent, ev, hook)}
        top.setdefault(ev, []).append(one if shape == "flat" else {"hooks": [{"type": "command", **one}]})
    if top is not doc:
        if top or "hooks" in doc:
            doc["hooks"] = top
        if shape == "flat":
            doc.setdefault("version", 1)
    return dump(doc)


def merged_toml(agent, path, hook):
    text = re.sub(r"\n*# kuwai: begin\n.*?# kuwai: end\n", "\n", read(path), flags=re.S).lstrip("\n") if path.exists() else ""
    if hook:
        blocks = "\n".join(f"[[hooks]]\nevent = {json.dumps(ev)}\ncommand = {json.dumps(command(agent, ev, hook))}\n" for ev in HOOKS[agent]["events"])
        text = (text.rstrip("\n") + "\n\n" if text.strip() else "") + "# kuwai: begin\n" + blocks + "# kuwai: end\n"
    try:
        tomllib.loads(text)
    except tomllib.TOMLDecodeError as err:
        raise Refused(f"{path} can't take kuwai's part, so it was left as it is.") from err
    return text


def dump(value):
    return json.dumps(value, indent=2, ensure_ascii=False) + "\n"


def change(agent, home, hook, dry_run=False):
    """Every file is worked out before the first one is written, so a refusal changes nothing."""
    plan = [(p, merged(agent, p, hook)) for p in places(agent, home) if hook or p.exists()]
    for path, text in [] if dry_run else plan:
        if text is None:
            path.unlink(missing_ok=True)
        elif text != read(path):
            write(path, text)
    return plan


def connected(agent, home):
    got = []
    for path in places(agent, home) if agent in HOOKS else []:
        try:
            got.append(MARK in read(path))
        except Refused:
            got.append(False)
    return bool(got) and all(got)


def status(home):
    rows = []
    for a in AGENTS:
        spec = HOOKS.get(a["id"])
        rows.append({"id": a["id"], "name": a["product"], "installed": bool(command_path(a["commands"], home)), "hooks": bool(spec),
                     "connected": connected(a["id"], home), "says": spec["says"] if spec else "",
                     "gap": spec.get("gap", "") if spec else NO_HOOKS.get(a["id"], "")})
    return rows


def show(rows):
    here = [r for r in rows if r["installed"]]
    if not here:
        return "No coding agent kuwai knows is installed."
    wide = max(len(r["name"]) for r in here)
    out = []
    for r in here:
        state = "connected" if r["connected"] else "not connected" if r["hooks"] else "no hooks"
        out.append("  ".join([r["name"].ljust(wide), state.ljust(13), r["says"] or r["gap"]]).rstrip())
        if r["says"] and r["gap"]:
            out.append(" " * (wide + 17) + r["gap"])
    free = [r["id"] for r in here if r["hooks"] and not r["connected"]]
    if free:
        out += ["", "To connect one: kuwai agents connect " + free[0]]
    out += ["", "Agents in kitty and in T3 Code are followed without this. It is for agents in any other terminal or app."]
    return "\n".join(out)


def main(argv=None):
    p = argparse.ArgumentParser(prog="kuwai agents", description="Which coding agents tell the island what they are doing.")
    sub = p.add_subparsers(dest="verb")
    ls = sub.add_parser("list", help="the agents installed here and what each one reports")
    ls.add_argument("--json", action="store_true")
    for verb, text in (("connect", "add kuwai to the agent's own hooks"), ("disconnect", "take kuwai out again")):
        v = sub.add_parser(verb, help=text)
        v.add_argument("name", nargs="+")
        v.add_argument("--dry-run", action="store_true", help="show the files and change nothing")
    sub.add_parser("run", help="start an agent that has no hooks, so the island knows when it ends: kuwai agents run NAME [ARGS]")
    args = p.parse_args(argv)
    home = Path(os.environ.get("HOME") or Path.home())
    if args.verb in (None, "list"):
        rows = status(home)
        print(json.dumps(rows) if getattr(args, "json", False) else show(rows))
        return 0
    if args.verb == "run":
        p.error("name an agent, as in: kuwai agents run aider")
    failed = 0
    for name in args.name:
        a = agent_for(name)
        if not a or a["id"] not in HOOKS:
            print(NO_HOOKS.get(a["id"]) if a else f"kuwai doesn't know an agent called {name}.", file=sys.stderr)
            failed = 1
            continue
        try:
            plan = change(a["id"], home, hook_command() if args.verb == "connect" else "", args.dry_run)
        except (Refused, OSError) as err:
            print(err if isinstance(err, Refused) else f"{a['product']}'s settings couldn't be changed: {err.strerror}.", file=sys.stderr)
            failed = 1
            continue
        word = ("Would change" if args.dry_run else "Connected" if args.verb == "connect" else "Disconnected") + f" {a['product']}"
        print(word + (": " + ", ".join(str(path) for path, _ in plan) if plan else ": nothing to change"))
        spec = HOOKS[a["id"]]
        if args.verb == "connect" and not args.dry_run:
            print("Sessions already open pick it up the next time they start.")
            for more in (spec.get("then"), spec.get("gap")):
                if more:
                    print(more)
    return failed


if __name__ == "__main__":
    raise SystemExit(main())
