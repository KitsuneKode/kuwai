"""Putting a saved machine back: what `kuwai import FILE` shows, and what it changes after a yes.

The file may come from anybody. Every value in it is checked against the settings schema, the
shortcuts' own rules, the screens' limits and the package lists this computer already has. Nothing
in it is run, no repository is added, and what can't be checked is left out and said.
"""
import importlib.machinery
import importlib.util
import json
import math
import os
from pathlib import Path
import re
import shutil
import stat
import subprocess
import sys
import time
import unicodedata

ROOT = Path(__file__).resolve().parents[1]
UPDATE = str(ROOT / "bin/kuwai-update")
GROUPS = ("apps", "screens", "settings", "keys")
TITLES = {"apps": "Apps", "screens": "Screens", "settings": "Settings", "keys": "Shortcuts"}
NAME = re.compile(r"[A-Za-z0-9@_+][A-Za-z0-9@._+-]{0,127}")
APP_ID = re.compile(r"[A-Za-z_][A-Za-z0-9_-]*(\.[A-Za-z0-9_-]+){2,}")
SCREEN = re.compile(r"[a-z0-9-]{1,160}")
CONNECTOR = re.compile(r"[A-Za-z0-9_-]{1,40}")
PLACES = ("extend", "left", "right", "above", "below", "mirror")
HARDWARE = re.compile(r"(linux|linux-(lts|zen|hardened|rt|rt-lts|cachyos.*)|linux.*-headers|.*nvidia.*|.*-ucode|.*-dkms|vulkan-(intel|radeon|nouveau|asahi)"
                      r"|lib32-vulkan-(intel|radeon|nouveau)|xf86-video-.*|intel-(media|compute).*|libva-(intel|nvidia).*|grub|limine|refind|systemd-ukify"
                      r"|mkinitcpio.*|dracut|booster|asusctl|supergfxctl|tlp.*|throttled|b43-.*|broadcom-.*|sof-firmware)")
CONSENT = frozenset({"assistantOptIn", "seenAssistantPrompt"})
MANY = 5000


class Refused(ValueError):
    """A file that isn't put back, with the sentence that says why."""


def program(name):
    loader = importlib.machinery.SourceFileLoader("kuwai_machine_" + name.replace("-", "_"), str(ROOT / "bin" / name))
    mod = importlib.util.module_from_spec(importlib.util.spec_from_loader(loader.name, loader))
    before, sys.dont_write_bytecode = sys.dont_write_bytecode, True
    try:
        loader.exec_module(mod)
    finally:
        sys.dont_write_bytecode = before
    return mod


def plain(text, most=80):
    """Somebody else's words, safe to print: no control, escape or direction characters."""
    text = "".join(c if unicodedata.category(c)[0] not in "CZ" or c == " " else " " for c in str(text))
    text = " ".join(text.split())
    return text if len(text) <= most else text[:most - 1] + "…"


def several(items, most=8):
    return ", ".join(items[:most]) + (f" and {len(items) - most} more" if len(items) > most else "")


def lines_of(cmd, timeout=20):
    if not shutil.which(cmd[0]):
        return []
    try:
        r = subprocess.run(cmd, stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=timeout)
    except (OSError, subprocess.TimeoutExpired):
        return []
    return [line.strip() for line in r.stdout.splitlines() if line.strip()] if r.returncode == 0 else []


def compositor(code):
    if not os.environ.get("HYPRLAND_INSTANCE_SIGNATURE"):
        return ""
    return "\n".join(lines_of(["hyprctl", "repl", code], timeout=5))


def version(text):
    m = re.fullmatch(r"(\d{1,4})\.(\d{1,4})\.(\d{1,4})", text) if isinstance(text, str) else None
    return tuple(map(int, m.groups())) if m else None


def words(value):
    """The strings of a list from the file; anything else in it counts for nothing."""
    return sorted({v for v in value if isinstance(v, str)})[:MANY] if isinstance(value, list) else []


def part(doc, key, kind=dict):
    value = doc.get(key)
    return value if isinstance(value, kind) else kind()


def settings_now(S, contract):
    """Every setting as it is, defaults written out, and the choices the session keeps."""
    doc = S.decode(S.read_bytes(settings_path()))
    known = {e["key"]: e for e in contract["settings"]}
    return {k: doc[k] if k in doc and S.valid(e, doc[k]) else e["default"] for k, e in known.items()}


def settings_path():
    return Path(os.environ.get("XDG_CONFIG_HOME") or Path.home() / ".config") / "kuwai/settings.json"


def screens_now():
    """The connected screens; None when no session is there to ask."""
    try:
        rows = json.loads(compositor("return kuwai.screens_saved()"))
    except ValueError:
        return None
    return checked_screens(rows, own=True)


def waiting(state):
    """Screens an earlier import kept for when they are connected."""
    out = {}
    for key, value in state.items():
        m = re.fullmatch(r"later\.([a-z0-9-]{1,160})\.(scale|rate|place)", key)
        if m:
            out.setdefault(m[1], {"id": m[1], "label": m[1]})[m[2]] = value
    rows = []
    for row in out.values():
        try:
            rows.append({**row, "scale": float(row.get("scale", 1)), "rate": float(row.get("rate", 60)), "place": row.get("place", "extend")})
        except ValueError:
            continue
    return rows


def number(value, low, high):
    return isinstance(value, (int, float)) and not isinstance(value, bool) and math.isfinite(value) and low <= value <= high


def checked_screens(rows, own=False):
    out, seen = [], set()
    for r in rows[:32] if isinstance(rows, list) else []:
        if not (isinstance(r, dict) and isinstance(r.get("id"), str) and SCREEN.fullmatch(r["id"]) and r["id"] not in seen
                and number(r.get("scale"), 0.5, 3) and number(r.get("rate"), 10, 1000) and r.get("place") in PLACES):
            continue
        if own and not (isinstance(r.get("name"), str) and CONNECTOR.fullmatch(r["name"])):
            continue
        seen.add(r["id"])
        out.append({"id": r["id"], "label": plain(r.get("label") or r["id"]), "scale": round(float(r["scale"]), 6), "rate": round(float(r["rate"]), 2),
                    "place": r["place"], **({"name": r["name"]} if own else {})})
    return out


def present():
    """The parts of an exported machine that `import` can put back."""
    S, K = program("kuwai-settings"), program("kuwai-keys")
    state = S.read_state()
    now = screens_now()
    seen = {s["id"] for s in now or []}
    out = {"session": S.portable(state),
           "keys": {aid: o for aid, o in sorted(K.read().items())},
           "launchKeys": {t: o for t, o in sorted(K.read_own().items())}}
    kept = [s for s in checked_screens(waiting(state)) if s["id"] not in seen]
    if now is not None or kept:
        out["screens"] = [{k: v for k, v in s.items() if k != "name"} for s in now or []] + kept
    try:
        out["settings"] = settings_now(S, S.schema())
    except (OSError, ValueError):
        out["settings"] = {}
    return out


def read_saved(path, mine):
    """The file as a dictionary, or Refused. A link to something odd, a pipe or a huge file is no machine."""
    S = program("kuwai-settings")
    try:
        fd = os.open(path, os.O_RDONLY | os.O_NONBLOCK | os.O_CLOEXEC)
    except OSError:
        raise Refused("That file can't be opened.") from None
    with os.fdopen(fd, "rb") as f:
        if not stat.S_ISREG(os.fstat(fd).st_mode):
            raise Refused("That isn't a file.")
        raw = f.read(S.MAX_BYTES + 1)
    try:
        doc = S.decode(raw)
    except (ValueError, RecursionError):
        raise Refused("That isn't a machine saved by kuwai.") from None
    if doc.get("kind") == S.KIND:
        raise Refused("That file holds only settings. Bring it in from Settings, under Your settings.")
    schema = doc.get("schema")
    if type(schema) is not int or schema < 1 or not isinstance(doc.get("packages"), dict):
        raise Refused("That isn't a machine saved by kuwai.")
    theirs, ours = version(doc.get("kuwaiVersion")), version(mine)
    if schema > 1 or (theirs and ours and theirs > ours):
        raise Refused("A newer kuwai saved this machine" + (f" ({doc['kuwaiVersion']}, this is {mine})" if theirs else "")
                      + ". Update kuwai here first. Nothing was changed.")
    if not theirs:
        raise Refused("That isn't a machine saved by kuwai.")
    return doc


def plan_apps(doc, left):
    have = set(lines_of(["pacman", "-Qq"]))
    known = set(lines_of(["pacman", "-Slq"]))
    packages = part(doc, "packages")
    wanted = [n for n in words(packages.get("repo")) if n not in have]
    repo = [n for n in wanted if NAME.fullmatch(n) and n in known]
    machine = [n for n in repo if HARDWARE.fullmatch(n)]
    repo = [n for n in repo if n not in machine]
    odd = len([n for n in wanted if n not in known or not NAME.fullmatch(n)])
    if odd:
        left.append(f"{counted(odd, 'package')} that this computer's package lists don't have")
    if machine:
        left.append("Drivers, kernels and startup tools of the other computer: " + several(machine))
    aur = [n for n in words(packages.get("foreign")) if NAME.fullmatch(n) and n not in have]
    if aur:
        left.append("From the AUR, to install after you read how each is built (kuwai pkg install NAME): " + several(aur))
    ids = [a for a in words(doc.get("flatpaks")) if APP_ID.fullmatch(a)]
    ids = [a for a in ids if a not in set(lines_of(["flatpak", "list", "--app", "--columns=application"]))] if ids else []
    offered = set(lines_of(["flatpak", "remote-ls", "--cached", "--app", "--columns=application", "flathub"])) if ids else set()
    flatpaks = [a for a in ids if a in offered]
    if len(flatpaks) < len(ids):
        left.append("Flatpak apps that Flathub doesn't list here: " + several([a for a in ids if a not in offered]))
    show = [f"Install {counted(len(repo), 'Arch package')}: " + several(repo, 60)] if repo else []
    show += [f"Install {counted(len(flatpaks), 'Flatpak app')}: " + several(flatpaks, 60)] if flatpaks else []
    return {"repo": repo, "flatpaks": flatpaks, "count": len(repo) + len(flatpaks), "show": show}


def counted(n, what):
    return f"{n} {what}" + ("" if n == 1 else "s")


def plan_screens(doc, S):
    saved, now = checked_screens(doc.get("screens")), screens_now() or []
    here = {s["id"]: s for s in now}
    state = S.read_state()
    kept = {s["id"]: s for s in checked_screens(waiting(state))}
    change, later, show = [], [], []
    for s in saved:
        cur = here.get(s["id"])
        if not cur:
            if any(kept.get(s["id"], {}).get(k) != s[k] for k in ("scale", "rate", "place")):
                later.append(s)
                show.append(f"{s['label']} isn't connected: kept for when it is")
            continue
        what = []
        if abs(cur["scale"] - s["scale"]) > 0.005:
            what.append(f"scale {cur['scale']:g} → {s['scale']:g}")
        if abs(cur["rate"] - s["rate"]) > 0.5:
            what.append(f"{cur['rate']:g} → {s['rate']:g} Hz")
        if cur["place"] != s["place"] and len(now) > 1:
            what.append(f"place: {s['place']}")
        if what:
            change.append({**s, "name": cur["name"], "was": cur, "several": len(now) > 1})
            show.append(f"{s['label']}: " + ", ".join(what))
    gone = [s for s in kept.values() if s["id"] not in {x["id"] for x in saved}] if isinstance(doc.get("screens"), list) else []
    show += [f"{s['label']}: what was kept for it is dropped" for s in gone]
    return {"change": change, "later": later, "gone": gone, "count": len(show), "show": show}


def said(value):
    if isinstance(value, bool):
        return "on" if value else "off"
    if isinstance(value, list):
        return several([plain(v, 60) for v in value], 6) or "none"
    return plain(value) or "none"


def careful(key, old, new):
    """Whether this makes the computer less locked or less private than it is now."""
    if key in ("idleLockAc", "idleLockBattery", "idleAwakeLockMins"):
        return new == 0 or (old != 0 and new > old)
    return {"updatesAutoRoutine": True, "assistantTerminal": True, "notifPrivacy": "never", "idleOwner": "hypridle", "idleJobHold": "awake",
            "caffeineMode": "login", "feature.screenshare_privacy": "off", "updatesCheckHours": 0}.get(key, ()) == new


def elsewhere(value):
    """A path from the other computer that leads nowhere here."""
    return isinstance(value, str) and ("/" in value or value.startswith("~")) and not os.path.exists(os.path.expanduser(value))


def plan_settings(doc, S, left):
    contract = S.schema()
    entries = {e["key"]: e for e in contract["settings"]}
    now = settings_now(S, contract)
    change, show, first, bad, gone = {}, [], [], 0, []
    for key, value in sorted(part(doc, "settings").items()):
        if key in CONSENT or key.startswith("_"):
            continue
        if key not in entries or not S.valid(entries[key], value):
            bad += 1
        elif value != now[key]:
            if elsewhere(value):
                gone.append(entries[key]["label"])
                continue
            change[key] = value
            (first if careful(key, now[key], value) else show).append(f"{entries[key]['label']}: {said(now[key])} → {said(value)}")
    session, state = {}, S.portable(S.read_state())
    if isinstance(doc.get("session"), dict):
        wanted = {k: v for k, v in doc["session"].items() if S.movable(k, v)}
        bad += len(doc["session"]) - len(wanted)
        for key in sorted(set(wanted) | set(state)):
            old, new = state.get(key, ""), wanted.get(key, "")
            if old != new:
                session[key] = new
                (first if careful(key, old, new) else show).append(f"{session_label(key)}: {old or 'as it came'} → {new or 'as it came'} (from the next sign-in)")
    if bad:
        left.append(f"{counted(bad, 'setting')} this kuwai doesn't know or can't accept")
    if gone:
        left.append("Settings that point to a folder or file this computer doesn't have: " + several(gone))
    if first:
        show = ["Look at these first. They lock later, or show or allow more:"] + ["  " + s for s in first] + show
    return {"change": change, "session": session, "count": len(change) + len(session), "show": show}


def session_label(key):
    kind, _, name = key.partition(".")
    return {"feature": "", "ptr": "Pointer: "}.get(kind, "") + (name or kind).replace("_", " ").replace("-", " ").replace("kb ", "keyboard ")


def plan_keys(doc, K, left):
    have, own = K.read(), K.read_own()
    out = {"keys": None, "own": None, "count": 0, "show": []}
    bad = 0
    titles = {K.normalize(str(e.get("aid"))): plain(e.get("text") or "") for e in K.palette() if e.get("aid")}
    if isinstance(doc.get("keys"), dict):
        over = {}
        for aid, o in sorted(doc["keys"].items()):
            row = good_row(aid, o)
            trial = dict(over)
            if not row or K.moved(row, trial):
                bad += 1
                continue
            over = trial
        for aid in [a for a, o in over.items() if o["keys"] and K.in_use(K.chord(o["keys"]), {k: {**v, "keys": ""} for k, v in over.items()})]:
            del over[aid]
            bad += 1
        out["keys"] = over
        for aid in sorted(set(over) | set(have)):
            old, new = have.get(aid, {}).get("keys", aid), over.get(aid, {}).get("keys", aid)
            if old != new:
                name = titles.get(aid) or plain((over.get(aid) or have.get(aid))["text"])
                out["show"].append(f"{name} ({aid}): {old or 'none'} → {new or 'none'}")
    if isinstance(doc.get("launchKeys"), dict):
        fixed, locks = K.protected_chords()
        over, mine, taken = out["keys"] if out["keys"] is not None else have, {}, set()
        for target, o in sorted(doc["launchKeys"].items()):
            row = good_row(target, o)
            dest = K.chord(row[1]) if row else None
            if not dest or not K.TARGET.match(target) or not K.clean(row[2]) or dest in fixed | locks | taken or K.in_use(dest, over):
                bad += 1
                continue
            taken.add(dest)
            mine[target] = {"keys": row[1].strip(), "text": K.clean(row[2])}
        out["own"] = mine
        for target in sorted(set(mine) | set(own)):
            old, new = own.get(target, {}).get("keys", ""), mine.get(target, {}).get("keys", "")
            if old != new:
                out["show"].append(f"Open {plain(target.partition(':')[2])}: {old or 'none'} → {new or 'none'}")
    if bad:
        left.append(f"{counted(bad, 'shortcut')} that can't be used here")
    out["count"] = len(out["show"])
    return out


def good_row(name, o):
    ok = isinstance(o, dict) and isinstance(o.get("keys"), str) and isinstance(o.get("text"), str) and len(o["keys"]) <= 80
    return [name, o["keys"], o["text"]] if ok else None


def plan(doc):
    S, K = program("kuwai-settings"), program("kuwai-keys")
    left = []
    out = {"apps": plan_apps(doc, left), "screens": plan_screens(doc, S), "settings": plan_settings(doc, S, left), "keys": plan_keys(doc, K, left)}
    return out, left


def in_words(doc, made, left):
    at = doc.get("exportedAt")
    when = time.strftime(" on %-d %B %Y", time.localtime(at)) if number(at, 1, 4102444800) else ""
    out = [f"This machine was saved{when}."]
    for g in GROUPS:
        if made[g]["count"]:
            out += ["", TITLES[g]] + ["  " + line for line in made[g]["show"]]
    if left:
        out += ["", "Left out"] + ["  " + line for line in left]
    if not any(made[g]["count"] for g in GROUPS):
        out += ["", "Nothing to put back: this computer already matches."]
    return "\n".join(out)


def chosen(text, offered):
    """The groups somebody typed; None when a word isn't one of them."""
    got = [w for w in re.split(r"[\s,]+", text.strip().lower()) if w]
    got = ["keys" if w in ("shortcuts", "shortcut") else w for w in got]
    if got in (["all"], ["everything"]):
        return list(offered)
    if not got or got in (["none"], ["no"], ["n"]):
        return []
    return [g for g in offered if g in got] if set(got) <= set(GROUPS) else None


def keep_present(source, manifest):
    """The machine as it is now, written beside the file, never over anything."""
    source = Path(os.path.abspath(source))
    name = re.sub(r"-before-\d{8}-\d{6}$", "", source.stem) + time.strftime("-before-%Y%m%d-%H%M%S.json")
    own = Path(os.environ.get("XDG_STATE_HOME") or Path.home() / ".local/state") / "kuwai/profiles"
    for folder in (source.parent, own):
        try:
            if folder == own:
                folder.mkdir(mode=0o700, parents=True, exist_ok=True)
            fd = os.open(folder / name, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW | os.O_CLOEXEC, 0o600)
        except OSError:
            continue
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            json.dump(manifest, f, indent=2)
            f.write("\n")
            f.flush()
            os.fsync(fd)
        return folder / name
    raise Refused("This computer as it is now couldn't be written down first, so nothing was changed.")


def put_settings(made, S):
    contract, path = S.schema(), settings_path()
    defaults = {e["key"]: e["default"] for e in contract["settings"]}
    with S.locked(path):
        before = S.read_bytes(path)
        doc = S.decode(before)
        bad = S.validate_document(doc, contract)
        doc = {k: v for k, v in doc.items() if k not in bad}
        for key, value in made["change"].items():
            if value == defaults[key]:
                doc.pop(key, None)
            else:
                doc[key] = value
        doc["_schemaVersion"] = contract["version"]
        content = (json.dumps(doc, ensure_ascii=False, indent=2) + "\n").encode()
        S.atomic_write(path, content, before)
        S.remember(path, content)
    S.put_state(made["session"])


def put_keys(made, K):
    import fcntl
    K.path().parent.mkdir(parents=True, exist_ok=True)
    with open(K.path().with_name(".keys.lock"), "a", encoding="utf-8") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        if made["keys"] is not None:
            K.write(made["keys"])
        if made["own"] is not None:
            K.write_rows(K.own_path(), [(o["keys"], t, o["text"]) for t, o in made["own"].items()])
    K.apply()


def put_screens(made, S, ask):
    fields = ("scale", "rate", "place")
    S.put_state({**{f"later.{s['id']}.{k}": "" for s in made["gone"] for k in fields},
                 **{f"later.{s['id']}.{k}": f"{s[k]:g}" if k != "place" else s[k] for s in made["later"] for k in fields}})
    tried, trouble = [], []
    for s in made["change"]:
        asked = [("scale", f"{s['scale']:g}")] if abs(s["was"]["scale"] - s["scale"]) > 0.005 else []
        asked += [("rate", f"{s['rate']:g}")] if abs(s["was"]["rate"] - s["rate"]) > 0.5 else []
        asked += [("place", s["place"])] if s["several"] and s["was"]["place"] != s["place"] else []
        for field, value in asked:
            answer = compositor(f"return kuwai.screen('{s['name']}', '{field}', '{value}')")
            if " · scale " in answer:
                tried.append(s)
            else:
                trouble.append(f"{s['label']} can't do {value}{' Hz' if field == 'rate' else ''} here")
    tried = list({s["name"]: s for s in tried}.values())
    if tried:
        keep = ask("Do the screens look right? They go back by themselves in 15 seconds. Keep them? [y/N] ").strip().lower() in ("y", "yes")
        for s in tried:
            answer = compositor(f"return kuwai.screen('{s['name']}', '{'confirm' if keep else 'revert'}', '')")
            if keep and not answer.strip('"').endswith("confirmed"):
                trouble.append(f"{s['label']} went back to how it was")
        if not keep:
            trouble.append("The screens are as they were")
    return trouble


def put_apps(made):
    args = (["--add", *made["repo"]] if made["repo"] else []) + (["--flatpak-add", *("flathub:" + a for a in made["flatpaks"])] if made["flatpaks"] else [])
    r = subprocess.run([UPDATE, "start", *args], stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=60)
    try:
        started = json.loads(r.stdout.strip().splitlines()[-1])
    except (ValueError, IndexError):
        started = {}
    if not started.get("started"):
        return [plain(started.get("error") or "The apps couldn't be installed. Open Software Update to see why.", 300)]
    return [] if subprocess.run([UPDATE, "follow"]).returncode == 0 else ["Not every app was installed. Software Update says which."]


def answer(question):
    """What somebody typed; closing the terminal or Ctrl+C is a no."""
    try:
        return input(question)
    except (EOFError, KeyboardInterrupt):
        print()
        return ""


def command(argv, collect, mine, ask=answer):
    """`kuwai import FILE [--dry-run]`."""
    kept = None
    dry = "--dry-run" in argv
    files = [a for a in argv if a != "--dry-run"]
    if len(files) != 1 or files[0].startswith("-"):
        print("usage: kuwai import FILE [--dry-run]", file=sys.stderr)
        return 2
    try:
        doc = read_saved(files[0], mine)
        made, left = plan(doc)
        print(in_words(doc, made, left))
        offered = [g for g in GROUPS if made[g]["count"]]
        if dry or not offered:
            return 0
        if not sys.stdin.isatty():
            print("\nNothing was changed. Run this in a terminal to choose what to put back.")
            return 0
        picked = None
        while picked is None:
            picked = chosen(ask(f"\nWhat do you want to put back? {', '.join(offered)}, all, or Enter for nothing: "), offered)
            if picked is None:
                print("Type one or more of: " + ", ".join(offered) + ".")
        if not picked:
            print("Nothing was changed.")
            return 0
        kept = keep_present(files[0], collect())
        S, trouble = program("kuwai-settings"), []
        if "settings" in picked:
            put_settings(made["settings"], S)
        if "keys" in picked:
            put_keys(made["keys"], program("kuwai-keys"))
        if "screens" in picked:
            trouble += put_screens(made["screens"], S, ask)
        if "apps" in picked:
            trouble += put_apps(made["apps"])
        for line in trouble:
            print(line + ("" if line.endswith((".", "!", "?")) else "."))
        print(f"\nDone. To go back: kuwai import {plain(kept, 400)}" + ("\nThe apps stay installed." if "apps" in picked else ""))
        return 1 if trouble else 0
    except Refused as no:
        print(no, file=sys.stderr)
        return 1
    except (OSError, ValueError) as ex:
        why = ex.strerror if isinstance(ex, OSError) and ex.strerror else str(ex)
        print(f"It stopped: {plain(why, 200)}. " + (f"Some of it may be in place. To go back: kuwai import {plain(kept, 400)}" if kept else "Nothing was changed."), file=sys.stderr)
        return 1
