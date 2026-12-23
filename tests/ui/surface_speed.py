#!/usr/bin/env python3
"""What it costs to open each surface, in a private X server, with a real amount of data.

  tests/ui/surface_speed.py [--shell DIR] [--rounds N] [--plain] [--json FILE] [PREFIX...]
  tests/ui/surface_speed.py --list

Same sandbox as launcher_speed.py. The desktop draws on one thread
(QSG_RENDER_LOOP=basic), and so does this. For each surface:
  cold    the first open after a restart, with its files not compiled yet: longest block, ms
  first   until the first frame, ms          full   until 95 % of the words in view are there, ms
  block   the longest the main thread was held, ms
  items   objects while open                 mb     memory while open, over before it was opened
  kept    memory still held after it closed, and `js` the part of it that is JavaScript's
Software rendering: compare two trees on one machine, not with the desktop's own times.
"""
import argparse
import copy
import json
import re
import statistics
import sys
import tempfile
from importlib.machinery import SourceFileLoader
from importlib.util import module_from_spec, spec_from_loader
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
sys.path.insert(0, str(HERE))
import launcher_speed  # noqa: E402

GROUPS = ["Launch", "Apps", "Shell", "Capture", "Windows", "Workspaces", "Columns", "Screens", "Media", "Dictation", "Hardware", "Pickers", "Theming", "Utilities"]
MODS = ["SUPER", "SUPER + SHIFT", "SUPER + CTRL", "SUPER + ALT", "SUPER + CTRL + ALT"]


def binds(n=280):
    out = []
    for i in range(n):
        keys = f"{MODS[i // 26 % 5]} + {chr(65 + i % 26)}" if i < 130 else f"{MODS[i % 5]} + F{i // 5 % 24 + 1}"
        out.append({"id": f"b{i}", "kind": "bind", "group": GROUPS[i * len(GROUPS) // n], "text": f"Action number {i}", "keys": keys,
                    "aid": keys.replace(" ", "") + f"#{i}", "def": keys, "custom": i % 40 == 0, "fixed": False})
    return out


def many(scene, n, change):
    scene = copy.deepcopy(scene)
    for one in scene["set"]:
        if one[1] == "call" and isinstance(one[3][0], list) and one[3][0]:
            rows = one[3][0]
            one[3][0] = [change(copy.deepcopy(rows[i % len(rows)]), i) for i in range(n)]
    return scene


def cases():
    loader = SourceFileLoader("kuwai_rehearse", str(ROOT / "bin/kuwai-rehearse"))
    rehearse = module_from_spec(spec_from_loader("kuwai_rehearse", loader))
    loader.exec_module(rehearse)
    scenes = {s["id"]: s for s in json.loads((HERE / "scenes.json").read_text())["scenes"]}
    index = (ROOT / "shell/services/SettingsIndex.qml").read_text()
    pages = re.findall(r'^        \{ id: "(\w+)", keys:', index, re.M)
    keyed = [["KeyBinds", "pinned", True], ["KeyBinds", "loaded", True], ["KeyBinds", "entries", binds()]]
    out = [{"id": "settings/" + p, "name": "settings", "page": p, "set": keyed} for p in pages if p != "clock"]
    out.insert(0, {"id": "settings", "name": "settings", "panel": "SettingsPanel", "set": keyed})
    out.append({"id": "keys", "name": "keys", "panel": "KeysPanel", "set": keyed})
    out.append({"id": "launcher", "name": "launcher", "panel": "LauncherPanel", "set": keyed})

    def notif(row, i):
        return {**row, "nid": 1000 + i, "time": f"@now-{180000 * (i + 1)}ms", "groupKey": f"{row['groupKey']} {i // 12}"}

    def port(row, i):
        return {**row, "port": 3000 + i, "pid": 4300 + i}
    taken = {"notifications": many(scenes["notifications/many"], 66, notif), "agents": scenes["agents/typical"],
             "ports": many(scenes["system/ports"], 40, port), "activity": scenes["system/activity-busy"],
             "screentime": scenes["system/screentime-day"], "system": scenes["system/typical"], "calendar": scenes["calendar/month-events"],
             "usage": scenes["usage/typical"], "spend": scenes["usage/spend-t3db"], "updates": scenes["updates/tour"],
             "controls": next(s for i, s in scenes.items() if i.startswith("controls/")), "theme": next(s for i, s in scenes.items() if i.startswith("theme/")),
             "power": next(s for i, s in scenes.items() if i.startswith("power/")), "cleanup": next(s for i, s in scenes.items() if i.startswith("cleanup/")),
             "media": scenes["media/playing"]}
    out += [{"id": k, "name": s["name"], "panel": s["panel"], "props": s.get("props", {}), "set": s.get("set", [])} for k, s in taken.items()]
    return rehearse.at_now(out)


def run(shell, picked, rounds, plain=False):
    text = (HERE / "surface-speed.qml").read_text().replace("CASES_HERE", json.dumps(picked), 1).replace("ROUNDS_HERE", str(rounds), 1)
    names = sorted(q.stem for d in ("services", "config") for q in (shell / d).glob("*.qml") if "pragma Singleton" in q.read_text())
    text = text.replace("SERVICES_HERE", " ".join(f'case "{n}": return {n};' for n in names), 1)
    with tempfile.TemporaryDirectory(prefix="kw-speed-") as work:
        log = launcher_speed.once(shell, None, Path(work), "surface-speed.qml", text, "1160x680", 60 + int(len(picked) * (rounds * 4.6 + 8)),
                                  {"QSG_RENDER_LOOP": "basic", "MALLOC_CONF": "narenas:2,tcache_max:4096,background_thread:true,dirty_decay_ms:1000,muzzy_decay_ms:0,thp:never",
                                   **({"QT_QUICK_BACKEND": "software"} if plain else {})})
    found = [json.loads(m) for m in re.findall(r"SPEED_CASE (\{.*\})", log)]
    if len(found) != len(picked):
        print("\n".join(line for line in log.splitlines() if re.search(r"SPEED_FAIL|Error|rror:|crash|not a type|unavailable", line))[:3000] or log[-3000:], file=sys.stderr)
    return found


def summary(r):
    warm = r["runs"][1:] or r["runs"]

    def mid(k):
        return round(statistics.median(x[k] for x in warm if k in x))
    return {"id": r["id"], "cold": r["runs"][0]["block"], "first": mid("first"), "full": mid("full"), "block": mid("block"), "items": mid("items") - (r["idle"] if r["id"].startswith("settings/") else 0),
            "mb": round(r["open"]["pss"] - r["before"]["pss"], 1), "kept": round(r["shut"]["pss"] - r["before"]["pss"], 1),
            "js": round(r["shut"]["js"] - r["before"]["js"], 1), "total": round(r["shut"]["pss"])}


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("only", nargs="*", metavar="PREFIX")
    parser.add_argument("--shell", type=Path, default=ROOT / "shell")
    parser.add_argument("--rounds", type=int, default=5)
    parser.add_argument("--json", type=Path)
    parser.add_argument("--plain", action="store_true", help="draw without shaders: memory then holds none of the software GL's own")
    parser.add_argument("--list", action="store_true")
    args = parser.parse_args()
    picked = [c for c in cases() if not args.only or any(c["id"] == p or c["id"].startswith(p + "/") for p in args.only)]
    if args.list:
        print("\n".join(c["id"] for c in picked))
        return 0
    rows = [summary(r) for r in run(args.shell.resolve(), picked, args.rounds, args.plain)]
    keys = ["cold", "first", "full", "block", "items", "mb", "kept", "js", "total"]
    print(f"{'surface':<24}" + "".join(f"{k:>8}" for k in keys))
    for r in rows:
        print(f"{r['id']:<24}" + "".join(f"{r[k]:>8}" for k in keys))
    if args.json:
        args.json.write_text(json.dumps(rows, indent=1))
    return 0 if len(rows) == len(picked) else 1


if __name__ == "__main__":
    raise SystemExit(main())
