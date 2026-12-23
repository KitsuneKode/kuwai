"""Scores the understanding alone on phrases written by another job, for another program, before Kuu's rules.

python tests/act/kuu/heldout.py [FILE.tsv] [--show]
Each line is what was said and the plain command it means. The plain command goes through the same
rules; an action Kuu has no way to do (a screenshot, a scroll) is right only when nothing is done."""
import sys
from collections import Counter
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parents[2] / "lib"))
import kuwai_kuu_intent as intent

NAMES = "Zen Browser|zen;kitty|kitty;Obsidian|obsidian;T3 Code|t3code;Firefox|firefox;Spotify|spotify;Discord|discord;Telegram|org.telegram.desktop;Files|org.gnome.Nautilus;Calculator|org.gnome.Calculator;Steam|steam;Cursor|cursor"
OPEN = {"zen": 1, "kitty": 2, "obsidian": 3, "t3code": 4}
UNABLE = ("close", "screenshot", "minimise", "wider", "narrower", "scroll", "swap", "focus ", "pin ", "paste", "copy", "undo", "mute the mic", "empty workspace", "next window", "previous window", "brightness")


def world():
    apps = [{"id": i, "name": n, "startup_class": ""} for n, i in (x.split("|") for x in NAMES.split(";"))]
    mons = [dict(name="eDP-1", ordinal=1, x=0, internal=True, focused=False, workspace_n=2, base=0),
            dict(name="DP-3", ordinal=2, x=2560, internal=False, focused=True, workspace_n=2, base=10)]
    wins = [dict(address=f"0x{n}", initial_class=c, app_id=c, mapped=True, hidden=False, monitor="DP-3", workspace=10 + n, floating=True,
                 title={"text": c}, at=[0, 0], size=[9, 9], pid=n, **{"class": c}) for c, n in OPEN.items()]
    return intent.World(dict(monitors=mons, clients=wins, focus=dict(window="0x2", monitor="DP-3")), apps, dict(level=40, muted=False))


def steps(reading):
    return [(s["action"], sorted(s["args"].items(), key=str)) for s in reading.steps]


def wanted(gold, w):
    if gold in ("NONE", "AGENT") or any(p.startswith(UNABLE) and p != "close the panel" for p in gold.split(" && ")):
        return None
    out = []
    for part in gold.split(" && "):
        got = intent.read({"monitor 1": "laptop screen", "monitor 2": "external screen", "open wifi": "wifi settings", "open bluetooth": "bluetooth settings"}.get(part, part), w)
        if got.kind == "ask" and got.options:
            return None
        out += got.steps
    return [(s["action"], sorted(s["args"].items(), key=str)) for s in out] or None


def score(path, show=False):
    w, tally = world(), Counter()
    for line in Path(path).read_text().splitlines():
        if "\t" not in line:
            continue
        said, gold = line.split("\t")[:2]
        got = intent.read(said, w)
        acted = steps(got) if got.kind == "do" else None
        talk = gold in ("NONE", "AGENT")
        if gold.startswith("ASK|"):
            verdict = "wrong" if acted and len(gold.split("|")) > 5 else "asked" if got.kind == "ask" else "right" if acted else "missed"
        else:
            want = wanted(gold, w)
            back = got.kind == "back" and gold == "last workspace"
            verdict = "right" if acted == want and not (want and got.kind != "do") or back else "wrong" if acted else "asked" if got.kind == "ask" else "missed"
            if want is None and not acted:
                verdict = "right"
                talk = True
        tally[("quiet " if talk else "act ") + verdict] += 1
        if show and verdict in ("wrong", "missed") or (show and talk and verdict != "right"):
            print(f"{verdict:6} {said!r} want={gold!r} got={got.kind} {got.say} {acted or ''}")
    return tally


if __name__ == "__main__":
    args = [a for a in sys.argv[1:] if a != "--show"]
    for name in args or [HERE / "heldout.tsv", HERE / "heldout2.tsv"]:
        print(Path(name).name, dict(sorted(score(name, "--show" in sys.argv).items())))
