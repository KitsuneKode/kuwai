"""Connect a coding agent to the island through that agent's own official hooks.

An agent's settings are changed only when the owner asks (`kuwai agents connect NAME`). What was there stays,
the first copy is kept beside it, and a file that can't be read is left alone. `kuwai agents disconnect NAME`
takes out only what kuwai added. `--answer` also lets the island answer that agent's questions, `--no-answer` ends that.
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
FULL = "Finished, needs you, failed"
ANSWERS = "--ask answer"
ANSWER_TIMEOUT_S = 60
HOOKS = {a["id"]: a["hook"] for a in AGENTS if "hook" in a}
NO_HOOKS = {a["id"]: a["hookGap"] for a in AGENTS if "hookGap" in a}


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


def command(agent, event, hook, answer=False):
    return shlex.join([hook, "--agent", agent, "--event", event, *(ANSWERS.split() if answer and event == "PermissionRequest" else [])])


def answering(path):
    text = read(path)
    return MARK in text and (ANSWERS in text or "const ANSWER = true" in text)


def entry(agent, event, hook, answer):
    """One hook as the agent's settings name it, with room for the island's own wait where it answers."""
    said = command(agent, event, hook, answer)
    return {"command": said, **({"timeout": ANSWER_TIMEOUT_S} if ANSWERS in said else {})}


def merged(agent, path, hook, answer=None):
    """The whole text of the settings file with kuwai's hooks in it; with no hook given, without them."""
    if answer is None:
        answer = bool(hook) and answering(path)
    spec, shape = HOOKS[agent], HOOKS[agent]["shape"]
    if spec.get("own"):
        if path.exists() and MARK not in read(path):
            raise Refused(f"{path} isn't kuwai's, so it was left as it is.")
        if not hook:
            return None
    if shape == "source":
        return (PLUGINS / spec["source"]).read_text(encoding="utf-8").replace('"@HOOK@"', json.dumps(hook)).replace('"@ANSWER@"', json.dumps(answer))
    if shape == "kiro":
        return dump({"version": "v1", "hooks": [{"name": "kuwai " + ev, "trigger": ev, "action": {"type": "command", "command": one.pop("command")}, **one}
                                                for ev in spec["events"] for one in [entry(agent, ev, hook, answer)]]})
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
        one = entry(agent, ev, hook, answer)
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


def change(agent, home, hook, dry_run=False, answer=None):
    """Every file is worked out before the first one is written, so a refusal changes nothing."""
    plan = [(p, merged(agent, p, hook, answer)) for p in places(agent, home) if hook or p.exists()]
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


def answered(agent, home):
    """Whether the island may answer this agent: every one of its settings files says so."""
    if not HOOKS.get(agent, {}).get("answers"):
        return False
    try:
        return all(answering(p) for p in places(agent, home))
    except Refused:
        return False


def note_answers(home):
    """Tells the running shell which agents it may answer, so it listens for them and for no others."""
    path = Path(os.environ.get("XDG_STATE_HOME") or home / ".local/state") / "kuwai/agent-answers.json"
    text = dump({"agents": [a["id"] for a in AGENTS if answered(a["id"], home)]})
    if text != (read(path) if path.exists() else dump({"agents": []})):
        write(path, text)


def no_answer(a):
    return HOOKS.get(a["id"], {}).get("noAnswer") or NO_HOOKS.get(a["id"], "")


def about_answers(a):
    """What letting the island answer changes for this agent."""
    name, first = a["name"], a["id"] != "opencode"
    then = " " + HOOKS[a["id"]]["then"] if HOOKS[a["id"]].get("then") else ""
    return (f"When {name} needs a yes or no, the island asks you {'first, for up to 45 seconds. After that' if first else 'too, for up to 45 seconds. The whole time'}, "
            f"{name} asks in its own window{' as before' if first else ''}.{then}")


def status(home):
    rows = []
    for a in AGENTS:
        spec = HOOKS.get(a["id"])
        rows.append({"id": a["id"], "name": a["product"], "installed": bool(command_path(a["commands"], home)), "hooks": bool(spec),
                     "connected": connected(a["id"], home), "canAnswer": bool(spec and spec.get("answers")), "answers": answered(a["id"], home),
                     "noAnswer": no_answer(a), "about": about_answers(a) if spec and spec.get("answers") else "", "says": spec["says"] if spec else "",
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
        if r["connected"] and r["canAnswer"]:
            out.append(" " * (wide + 17) + ("The island can answer it." if r["answers"] else f"To answer it from the island: kuwai agents connect {r['id']} --answer"))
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
        if verb == "connect":
            v.add_argument("--answer", action=argparse.BooleanOptionalAction, help="let the island answer when this agent asks for a yes or no")
    sub.add_parser("run", help="start an agent that has no hooks, so the island knows when it ends: kuwai agents run NAME [ARGS]")
    args = p.parse_args(argv)
    home = Path(os.environ.get("HOME") or Path.home())
    if args.verb in (None, "list"):
        rows = status(home)
        print(json.dumps(rows) if getattr(args, "json", False) else show(rows))
        return 0
    if args.verb == "run":
        p.error("name an agent, as in: kuwai agents run aider")
    failed, answer = 0, getattr(args, "answer", None)
    for name in args.name:
        a = agent_for(name)
        if not a or a["id"] not in HOOKS:
            print(NO_HOOKS.get(a["id"]) if a else f"kuwai doesn't know an agent called {name}.", file=sys.stderr)
            failed = 1
            continue
        if answer and not HOOKS[a["id"]].get("answers"):
            print(f"The island can't answer {a['product']}. {no_answer(a)} Nothing was changed.", file=sys.stderr)
            failed = 1
            continue
        try:
            plan = change(a["id"], home, hook_command() if args.verb == "connect" else "", args.dry_run, answer)
            if not args.dry_run:
                note_answers(home)
        except (Refused, OSError) as err:
            print(err if isinstance(err, Refused) else f"{a['product']}'s settings couldn't be changed: {err.strerror}.", file=sys.stderr)
            failed = 1
            continue
        word = ("Would change" if args.dry_run else "Connected" if args.verb == "connect" else "Disconnected") + f" {a['product']}"
        print(word + (": " + ", ".join(str(path) for path, _ in plan) if plan else ": nothing to change"))
        spec = HOOKS[a["id"]]
        if args.verb == "connect" and not args.dry_run:
            if answer:
                print(about_answers(a))
            print("Sessions already open pick it up the next time they start.")
            for more in (None if answer else spec.get("then"), spec.get("gap")):
                if more:
                    print(more)
    return failed


if __name__ == "__main__":
    raise SystemExit(main())
