"""One offline desktop at a time, with fixed histories and pressure checks."""
import argparse
from contextlib import contextmanager
import json
import os
from pathlib import Path
import signal
import tempfile
import time

import steady


def pressure():
    lines = Path("/proc/pressure/io").read_text().splitlines()
    return {key: {k: float(v) for k, v in (f.split("=") for f in fields)}
            for key, *fields in (line.split() for line in lines)}


def stalled_pct(before, after, duration):
    return (after["some"]["total"] - before["some"]["total"]) / (duration * 10000)


def quiet(strict):
    while True:
        sample = pressure()
        if sample["some"]["avg10"] > 5 or sample["full"]["avg10"] > 3:
            time.sleep(5)
            continue
        if not strict:
            return sample
        start = time.monotonic()
        time.sleep(1)
        end = pressure()
        recent = stalled_pct(sample, end, time.monotonic() - start)
        if recent <= .5 and end["some"]["avg10"] <= 5 and end["full"]["avg10"] <= 3:
            return end, recent


def emit(**row):
    print(json.dumps(row), flush=True)


@contextmanager
def desktop(dest):
    for attempt in range(3):
        quiet(False)
        try:
            sid = steady.cli("start", "--worktree", dest, "--seed", "default")["id"]
            break
        except RuntimeError as exc:
            if attempt == 2 or exc.args != ("start", "shell_failed_to_load (startup timeout)"):
                raise
            emit(retrying="shell startup", attempt=attempt + 1)
            time.sleep(5)
    previous = signal.signal(signal.SIGTERM, signal.default_int_handler)
    try:
        steady.cli("selftest", sid)
        session = steady.session
        _, _, _, sock = session.load_live_sandbox(session.sandbox_base_dir(os.environ), sid)
        proc = Path("/proc") / str(steady.shell_pid(sid))

        def ipc(target, fn, *args):
            req = dict(op="ipc", target=target, fn=fn, args=list(map(str, args)), timeout=10)
            r = session.ctl_request(sock, req, timeout=12)
            if not r["ok"]:
                raise RuntimeError(target, fn, r.get("code"))
            return r.get("out", "")

        time.sleep(3)
        ipc("test", "quiet", "on")
        ipc("test", "agents", 18, 2)
        yield ipc, proc
    finally:
        signal.signal(signal.SIGTERM, previous)
        steady.cli("stop", sid)


def collected(ipc, proc):
    for delay in (1.6, 1):
        ipc("test", "collect")
        time.sleep(delay)
    return dict(**steady.counts(proc), **json.loads(ipc("measure", "count")))


def latency(dest, rev, pair):
    with desktop(dest) as (ipc, proc):
        sample = collected(ipc, proc)
        for panel in ("launcher", "controls", "settings", "agents"):
            ipc("measure", "open", panel)
            time.sleep(.55)
            if json.loads(ipc("measure", "stop"))["panel"] != panel:
                raise RuntimeError("missing warmup panel", panel)
            ipc("island", "close")
            time.sleep(.4)
        before, recent = quiet(True)
        start = time.monotonic()
        ipc("measure", "open", "notifications")
        time.sleep(.55)
        row = json.loads(ipc("measure", "stop"))
        duration = time.monotonic() - start
        after = pressure()
        stalled = stalled_pct(before, after, duration)
        if row["panel"] != "notifications" or row["frames"] < 2:
            raise RuntimeError("missing notification frames")
        valid = stalled <= 1
        emit(rev=rev, pair=pair, history=sample["notifications"], valid=valid,
             io10=before["some"]["avg10"], prior_pct=round(recent, 3), stalled_pct=round(stalled, 3), **row)
        return valid


def pairs(args):
    with tempfile.TemporaryDirectory(dir=args.out) as d:
        builds = []
        for idx, rev in enumerate(args.compare):
            quiet(False)
            dest = Path(d) / str(idx)
            dest.mkdir()
            steady.freeze(dest, rev)
            builds.append((dest, rev))
        for n in range(1, args.pairs + 1):
            for dest, rev in builds:
                while not latency(dest, rev, n):
                    time.sleep(5)


ACTIONS = ("launcher", "settings", "agents", "notifications", "controls",
           "dictation-display", "alarm", "palette", "wallpaper")


def fixed(dest):
    path = dest / "tests/ui/scenes.json"
    doc = json.loads(path.read_text())
    history = doc["seed"][".local/state/kuwai/notifications.json"]
    now = int(time.time() * 1000)
    history["history"] = [dict(nid=1000 + i, app=f"Sample {i % 10}", title=f"Item {i}",
                               body="Offline fixture", groupKey=f"batch-{i % 40}",
                               severity="normal", time=now - i * 30000) for i in range(200)]
    path.write_text(json.dumps(doc))
    shell = dest / "shell"
    service = shell / "services/Island.qml"
    service.write_text(service.read_text().replace("    property string panel:", '    property string measuringPanel: ""\n    property string panel:', 1))
    body = shell / "modules/island/IslandBody.qml"
    body.write_text(body.read_text().replace("            id: panelLoader\n",
                    '            id: panelLoader\n            onItemChanged: Island.measuringPanel = item ? win.shownPanel : ""\n', 1))
    root = shell / "shell.qml"
    s = root.read_text().replace("import QtQuick\n", "import QtQuick\nimport qs.components as BenchComponents\n", 1)
    root.write_text(s[:s.rindex("}")] + (steady.HERE / "action.qml.in").read_text() + "}\n")


def record(ipc, proc, action, n):
    sample = collected(ipc, proc)
    if sample["notifications"] != 200:
        raise RuntimeError("history changed")
    emit(action=action, n=n, announcement_keys=int(ipc("growth", "retained")), **sample)


def series(dest, action, checkpoints):
    with desktop(dest) as (ipc, proc):
        if action == "wallpaper":
            for _ in range(40):
                if ipc("growth", "prepare").strip() == "ready":
                    break
                time.sleep(.25)
            else:
                raise RuntimeError("no wallpaper backend")
        done = 0
        for n in [0, *checkpoints]:
            if n:
                quiet(False)
                ipc("growth", "start", action, n - done)
                deadline = time.monotonic() + (n - done) * 6 + 20
                while True:
                    state = json.loads(ipc("growth", "state"))
                    if state["failures"] or time.monotonic() >= deadline:
                        raise RuntimeError(action, "incomplete action", state)
                    if not state["left"]:
                        if state["done"] != n or state["open"]:
                            raise RuntimeError(action, "wrong completion count")
                        break
                    time.sleep(.25)
                done = n
            record(ipc, proc, action, n)
        time.sleep(5)
        record(ipc, proc, action, "rest")


def growth(args):
    with tempfile.TemporaryDirectory(dir=args.out) as d:
        dest = Path(d)
        quiet(False)
        steady.freeze(dest, args.revision, heap=True)
        fixed(dest)
        for action in args.actions:
            series(dest, action, args.checkpoints)


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--out", type=Path, required=True)
    g = p.add_mutually_exclusive_group(required=True)
    g.add_argument("--compare", nargs=2)
    g.add_argument("--actions", nargs="+", choices=ACTIONS)
    p.add_argument("--revision")
    p.add_argument("--checkpoints", nargs="+", type=int, default=[10, 25, 50, 75, 100])
    p.add_argument("--pairs", type=int, default=5)
    args = p.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)
    if args.pairs < 1 or sorted(set(args.checkpoints)) != args.checkpoints or args.checkpoints[0] < 1:
        p.error("use positive pairs and increasing positive checkpoints")
    if args.compare:
        pairs(args)
    else:
        growth(args)


if __name__ == "__main__":
    main()
