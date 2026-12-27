"""Which scenes a change can move: kuwai-rehearse --changed.

A scene depends on its panel's file and on every file that file names, all the way down (a QML type
by its name, a .mjs or an asset by its file name), and on the services its `set` lines name. A
changed file under shell/ selects the scenes that depend on it; a change to a scene in
tests/ui/scenes.json selects that scene. Some files reach every frame or the stage itself (Theme and
the rest of config/, the shared components/ui/, the strings, the fonts, the rehearsal's own tools):
then the answer is every scene, and the reason says why.
"""
import json
import os
import re
import subprocess
from dataclasses import dataclass, field
from pathlib import Path

SCENES = "tests/ui/scenes.json"
KNOWN = "tests/ui/rehearsal-known.txt"
UNSURE = (
    ("shell/config/", "Theme and the shell's config reach every frame"),
    ("shell/components/ui/", "the shared components/ui reach most panels"),
    ("shell/i18n/", "the strings reach every panel"),
    ("shell/assets/fonts/", "the fonts reach every frame"),
    ("tests/ui/", "the rehearsal's stage changed"),
    ("lib/rehearse/", "the rehearsal's judge changed"),
    ("bin/kuwai-rehearse", "the rehearsal changed"),
    ("bin/kuwai-ui-test", "the rehearsal's sandbox changed"),
    ("lib/kuwai_leftovers.py", "the rehearsal's run folders changed"),
)
STAGE = ("rehearse.qml", "stagepace.mjs", "scenes.json")
FIXTURES = {
    "tests/ui/fixtures/phone-peer.py": ("PhoneTransfer", "PhoneShare"),
    "tests/ui/fixtures/meeting/": ("Meeting", "MeetingPanel"),
    "tests/ui/fixtures/voxhost/": ("VoxtypeHost",),
    "tests/ui/fixtures/BucketBench.qml": ("BucketBench",),
}
SCHEMA = "shell/config/settings-schema.json"
SETTINGS = "shell/config/Settings.qml"
SETTING = re.compile(r'readonly property \w+ (\w+): value\("(\w+)"\)')
SOURCES = (".qml", ".mjs", ".js")


@dataclass
class Plan:
    base: str
    files: list
    ids: list = field(default_factory=list)
    everything: bool = False
    why: str = ""


def git(root, *args):
    return subprocess.run(["git", "-C", str(root), *args], capture_output=True, text=True, check=True).stdout


def default_base(root):
    for ref in ("main", "origin/main"):
        try:
            return git(root, "merge-base", "HEAD", ref).strip()
        except subprocess.CalledProcessError:
            continue
    raise SystemExit("--changed: no main branch to compare with; name a base (--changed <base>)")


def changed_files(root, base):
    """Files that differ from base: committed, staged, unstaged, and new ones git doesn't ignore."""
    tracked = git(root, "diff", "--name-only", base, "--").splitlines()
    new = git(root, "ls-files", "--others", "--exclude-standard").splitlines()
    return sorted({f for f in tracked + new if f})


def panel_file(scene):
    panel = scene["panel"]
    return os.path.normpath(f"shell/modules/{panel[3:]}.qml") if panel.startswith("../") else f"shell/modules/island/{panel}.qml"


def code(text):
    """The text without its // and /* */ comments (a comment that names a file is not a dependency)."""
    out, i, n, quote = [], 0, len(text), None
    while i < n:
        c = text[i]
        if quote:
            out.append(c)
            if c == "\\" and i + 1 < n:
                out.append(text[i + 1])
                i += 1
            elif c == quote or (c == "\n" and quote != "`"):
                quote = None
        elif c in "\"'`":
            quote = c
            out.append(c)
        elif text.startswith("//", i):
            end = text.find("\n", i)
            i = n if end < 0 else end
            continue
        elif text.startswith("/*", i):
            end = text.find("*/", i + 2)
            i = n if end < 0 else end + 2
            continue
        else:
            out.append(c)
        i += 1
    return "".join(out)


def index(root):
    """Each shell source file and the files it names: a QML type by its name, anything else by its file name."""
    root = Path(root)
    files = [p for p in (root / "shell").rglob("*") if p.is_file()]
    types, others = {}, {}
    auth = [p for p in (root / "shell-auth/components").glob("*.qml") if p.is_file()]
    for p in files:
        rel = str(p.relative_to(root))
        if p.suffix == ".qml":
            types.setdefault(p.stem, []).append(rel)
        else:
            others.setdefault(p.name, []).append(rel)
    names = {}
    for p in files:
        if p.suffix not in SOURCES:
            continue
        try:
            text = code(p.read_text(errors="replace"))
        except OSError:
            continue
        words = set(re.findall(r"\w+", text))
        named = {f for w in words & types.keys() for f in types[w]}
        named |= {f for n in set(re.findall(r"[\w.-]+\.\w+", text)) & others.keys() for f in others[n]}
        rel = str(p.relative_to(root))
        named.discard(rel)
        names[rel] = named
    for p in auth:
        names[str(p.relative_to(root))] = set()
    return names


def reach(names, start, cache):
    """Every file start depends on. Another panel is a leaf the island loads by name, and the shell's
    entry points (shell/shell.qml, greeter.qml, film.qml) are where a run starts, never a dependency."""
    if start in cache:
        return cache[start]
    seen, todo = {start}, [start]
    while todo:
        for f in names.get(todo.pop(), ()):
            if f not in seen and f.count("/") > 1 and not (f.endswith("Panel.qml") and f != start):
                seen.add(f)
                todo.append(f)
    cache[start] = seen
    return seen


def scene_files(scene, names, cache):
    stems = cache.setdefault("#stems", {})
    if not stems:
        for f in names:
            if f.endswith(".qml"):
                stems.setdefault(Path(f).stem, []).append(f)
    start = panel_file(scene)
    if start.startswith("shell-auth/"):
        return {f for f in names if f.startswith("shell-auth/components/")} | {start}
    files = set(reach(names, start, cache))
    for one in scene.get("set", []) + scene.get("late", []):
        if not isinstance(one, list) or not one:
            continue
        if one[0] == "Island" and len(one) > 2 and one[1] == "panel" and isinstance(one[2], str) and one[2]:
            files |= reach(names, f"shell/modules/island/{one[2][:1].upper()}{one[2][1:]}Panel.qml", cache)
        for f in stems.get(one[0], ()):
            files |= reach(names, f, cache)
    return files


def staged(doc):
    """Every scene of a scenes file: its own, and a light copy (`light/usage-typical`) of each one its `light` list names."""
    if not isinstance(doc, dict):
        return doc
    scenes = list(doc["scenes"])
    known = {s["id"]: s for s in scenes}
    for one in doc.get("light", []):
        entry = one if isinstance(one, dict) else {"id": one}
        twin = known[entry["id"]]
        scenes.append({**twin, "id": "light/" + twin["id"].replace("/", "-"),
                       "set": [["@setting", "appearance", "light"]] + twin.get("set", []) + entry.get("set", [])})
    return scenes


def scene_moves(root, base, scenes):
    """Ids of scenes that are new or differ from base, or None when the shared seed changed."""
    try:
        old = json.loads(git(root, "show", f"{base}:{SCENES}"))
    except (subprocess.CalledProcessError, ValueError):
        return [s["id"] for s in scenes]
    now = json.loads((Path(root) / SCENES).read_text())
    if isinstance(old, dict) and isinstance(now, dict) and (old.get("seed") != now.get("seed") or old.get("running") != now.get("running")):
        return None
    before = {s["id"]: s for s in staged(old)}
    return [s["id"] for s in scenes if before.get(s["id"]) != s]


def own_run(path):
    """A file of tests/ui that is staged by a run of its own (keyboard, scroll, the pill), never under a scene."""
    folder, _, name = path.rpartition("/")
    return folder == "tests/ui" and name not in STAGE and name.endswith((".qml", ".py", ".test.mjs", ".txt"))


def fixture_types(path):
    """The QML types a fixture stands behind, or None when it may reach any frame."""
    return next((types for prefix, types in FIXTURES.items() if path == prefix or (prefix.endswith("/") and path.startswith(prefix))), None)


def settings_moved(root, base, files):
    """The preferences whose entry differs from base, or None when more than single entries changed."""
    keys = set()
    try:
        if SCHEMA in files:
            old, now = json.loads(git(root, "show", f"{base}:{SCHEMA}")), json.loads((Path(root) / SCHEMA).read_text())
            lists = [k for k in now if isinstance(now[k], list) and now[k] and isinstance(now[k][0], dict) and "key" in now[k][0]]
            if len(lists) != 1 or {k: v for k, v in old.items() if k != lists[0]} != {k: v for k, v in now.items() if k != lists[0]}:
                return None
            before, after = ({one["key"]: one for one in doc[lists[0]]} for doc in (old, now))
            keys |= {k for k in before.keys() | after.keys() if before.get(k) != after.get(k)}
        if SETTINGS in files:
            for line in git(root, "diff", "-U0", base, "--", SETTINGS).splitlines():
                if line[:1] not in "+-" or line.startswith(("+++", "---")):
                    continue
                m = SETTING.fullmatch(line[1:].strip())
                if not m or m[1] != m[2]:
                    return None
                keys.add(m[1])
    except (subprocess.CalledProcessError, ValueError, KeyError, OSError):
        return None
    return keys


def readers(root, keys):
    """Shell files that name one of these preferences."""
    wanted = re.compile(r"\bSettings\.(?:" + "|".join(map(re.escape, keys)) + r")\b|[\"'](?:" + "|".join(map(re.escape, keys)) + r")[\"']")
    root = Path(root)
    return {str(p.relative_to(root)) for p in (root / "shell").rglob("*")
            if p.suffix in SOURCES and str(p.relative_to(root)) != SETTINGS and wanted.search(code(p.read_text(errors="replace")))}


def plan(root, scenes, base, files):
    root = Path(root)
    out = Plan(base=base, files=list(files))
    prefs = {f for f in files if f in (SCHEMA, SETTINGS)}
    moved_keys = settings_moved(root, base, prefs) if prefs else set()
    behind = set()
    for f in files:
        if f in (SCENES, KNOWN, "lib/rehearse/changed.py") or own_run(f) or (f in prefs and moved_keys is not None):
            continue
        types = fixture_types(f)
        if types:
            behind |= {str(p.relative_to(root)) for p in (root / "shell").rglob("*.qml") if p.stem in types}
            continue
        for prefix, why in UNSURE:
            if f == prefix or f.startswith(prefix):
                out.everything, out.why = True, f"{f}: {why}"
                out.ids = [s["id"] for s in scenes]
                return out
    picked = set()
    if SCENES in files:
        moved = scene_moves(root, base, scenes)
        if moved is None:
            out.everything, out.why = True, f"{SCENES}: the seed every scene shares changed"
            out.ids = [s["id"] for s in scenes]
            return out
        picked |= set(moved)
    shell = {f for f in files if f.startswith(("shell/", "shell-auth/components/"))} - prefs | behind
    if moved_keys:
        shell |= readers(root, moved_keys)
        picked |= {s["id"] for s in scenes if any(json.dumps(k) in json.dumps(s.get("set", []) + s.get("late", [])) for k in moved_keys)}
    if shell:
        names, cache = index(root), {}
        for s in scenes:
            if shell & scene_files(s, names, cache):
                picked.add(s["id"])
    out.ids = [s["id"] for s in scenes if s["id"] in picked]
    return out
