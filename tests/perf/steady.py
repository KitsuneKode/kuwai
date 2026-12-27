"""Exercise a frozen shell in a fresh offline sandbox. Print one JSON record per sample."""
import argparse
from contextlib import contextmanager
import json
import mmap
import os
from pathlib import Path
import shutil
import signal
import subprocess
import sys
import tarfile
import tempfile
import threading
import time

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
sys.path.insert(0, str(ROOT / "lib"))
import kuwai_sandbox_session as session
from kuwai_sandbox_scenarios import MEMORY_PANEL_GROWTH_MB, shell_pid, _send_notes


def freeze(dest, revision, *, heap=False):
    folders = ("shell", "hypr", "bin", "lib", "tests/ui/fixtures")
    if revision:
        commit = subprocess.check_output(["git", "rev-parse", "--verify", "--end-of-options", revision + "^{commit}"],
                                         cwd=ROOT, text=True).strip()
        with tempfile.TemporaryFile(dir=dest) as archive:
            subprocess.run(["git", "archive", commit, "--", *folders], cwd=ROOT, stdout=archive, check=True)
            archive.seek(0)
            with tarfile.open(fileobj=archive) as tar:
                tar.extractall(dest, filter="data")
    else:
        for folder in folders:
            shutil.copytree(ROOT / folder, dest / folder, symlinks=True)
    seed = json.loads((ROOT / "tests/ui/scenes.json").read_text())["seed"]
    history = seed.pop("state/kuwai/notifications.json")
    samples = history["history"]
    now = int(time.time() * 1000)
    history["history"] = [dict(samples[i % len(samples)], time=now - i * 30000) for i in range(180)]
    seed[".local/state/kuwai/notifications.json"] = history
    (dest / "tests/ui/scenes.json").write_text(json.dumps({"seed": seed}))
    probe = dest / "shell/probe"
    probe.mkdir()
    (probe / "qmldir").write_text("plugin measure\n")
    flags = subprocess.check_output(["pkg-config", "--cflags", "--libs", "Qt6Quick"], text=True).split()
    moc = Path(subprocess.check_output(["pkg-config", "--variable=libexecdir", "Qt6Core"], text=True).strip()) / "moc"
    subprocess.run([moc, *[v for v in flags if v.startswith("-I")], HERE / "probe.cpp", "-o", probe / "probe.moc"], check=True)
    if heap:
        version = subprocess.check_output(["pkg-config", "--modversion", "Qt6Qml"], text=True).strip()
        flags.append("-DKUWAI_HEAP")
        for directory in [Path(v[2:]) for v in flags if v.startswith("-I")]:
            private = directory / version
            if private.is_dir():
                flags.extend(["-I" + str(private), "-I" + str(private / directory.name)])
    subprocess.run(["g++", "-std=c++20", "-shared", "-fPIC", "-I", probe, HERE / "probe.cpp",
                    "-o", probe / "libmeasure.so", *flags], check=True)
    path = dest / "shell/shell.qml"
    body = path.read_text().replace("import QtQuick\n", f'import QtQuick\nimport "{probe.as_uri()}" as Perf\n')
    path.write_text(body[:body.rindex("}")] + (HERE / "measure.qml.in").read_text() + "}\n")


def cli(*args):
    r = subprocess.run([ROOT / "bin/kuwai-sandbox-session", *args], capture_output=True, text=True, timeout=120)
    data = json.loads(r.stdout.strip().splitlines()[-1])
    if not data["ok"]:
        error = data.get("error", {})
        why = error.get("code")
        if why == "shell_failed_to_load" and "within" in error.get("message", ""):
            why += " (startup timeout)"
        if why == "shell_failed_to_load" and "caused by" in error.get("message", ""):
            why += " " + error["message"].split("caused by")[-1][:160]
        raise RuntimeError(args[0], why)
    return data


def counts(proc):
    lines = (proc / "smaps_rollup").read_text().splitlines()[1:]
    memory = {k: int(v.split()[0]) for k, v in (s.split(":") for s in lines)}
    js_heap = 0
    with (proc / "smaps").open() as f:
        active = False
        for line in f:
            if "-" in line.split(" ", 1)[0]:
                active = "memfd:JSGCHeap:QtQml" in line
            elif active and line.startswith(("Anonymous:", "SwapPss:")):
                js_heap += int(line.split()[1])
    fds = list((proc / "fdinfo").iterdir())
    watches = instances = children = 0
    for f in fds:
        try:
            if "inotify" in os.readlink(proc / "fd" / f.name):
                instances += 1
                watches += f.read_text().count("inotify wd:")
        except FileNotFoundError:
            pass
    for f in proc.glob("task/*/children"):
        try:
            children += len(f.read_text().split())
        except FileNotFoundError:
            pass
    return dict(anon=memory["Pss_Anon"], swap=memory["SwapPss"], js_heap=js_heap, fds=len(fds), instances=instances,
                watches=watches, children=children)


def regressions(samples):
    failures = []
    if samples[0]["instances"] > 80:
        failures.append("more than 80 inotify descriptors at rest")
    if 5 not in samples:
        return failures
    end = samples["settled"]
    for field, limit in dict(instances=2, watches=8, fds=12, children=2, timers=4, running=3, objects=128).items():
        delta = end[field] - samples[5][field]
        if delta > limit:
            failures.append(f"{field} grew by {delta} (allowed {limit})")
    if 150 in samples and 200 in samples:
        def size(row):
            return (row["anon"] + row["swap"]) / 1024
        delta = size(samples[200]) - size(samples[150])
        if delta > MEMORY_PANEL_GROWTH_MB:
            failures.append(f"last 50 rounds grew by {delta:.1f} MiB")
    return failures


@contextmanager
def disk_load(path):
    if not path:
        yield
        return
    stop = threading.Event()
    started = threading.Event()

    def read_disk():
        with open(path, "rb", buffering=0, opener=lambda p, flags: os.open(p, flags | os.O_DIRECT)) as f:
            with mmap.mmap(-1, 65536) as block:
                while not stop.wait(.0005):
                    if f.readinto(block):
                        started.set()
                    else:
                        f.seek(0)

    busy = threading.Thread(target=read_disk)
    busy.start()
    try:
        if not started.wait(5):
            raise RuntimeError("direct reads unavailable")
        yield
        if not busy.is_alive():
            raise RuntimeError("disk load stopped early")
    finally:
        stop.set()
        busy.join()


def measure(ipc, proc, busy):
    def cpu():
        return int((proc / "schedstat").read_text().split()[0]) / 1e6

    for panel in ["launcher", "controls", "settings", "agents", "notifications"] * 2 + ["lock"]:
        start = cpu()
        ipc("measure", "open", panel)
        time.sleep(.55)
        row = json.loads(ipc("measure", "stop"))
        print(json.dumps(dict(row, cpu=round(cpu() - start, 2), busy=busy)), flush=True)
        if row["panel"] != panel or row["frames"] < 2:
            raise RuntimeError("missing panel frames", panel)
        if panel != "lock":
            ipc("island", "close")
            time.sleep(.4)


def run(sid, args, disk):
    cli("selftest", sid)
    _, runtime, _, sock = session.load_live_sandbox(session.sandbox_base_dir(os.environ), sid)
    proc = Path("/proc") / str(shell_pid(sid))
    samples = {}

    def ipc(target, fn, *params):
        req = dict(op="ipc", target=target, fn=fn, args=list(map(str, params)), timeout=8)
        r = session.ctl_request(sock, req, timeout=10)
        if not r["ok"]:
            raise RuntimeError(target, fn, r.get("code"))
        return r.get("out", "")

    def stats(n):
        ipc("test", "collect")
        time.sleep(2)
        ipc("test", "collect")
        time.sleep(1)
        samples[n] = dict(n=n, **counts(proc), **json.loads(ipc("measure", "count")))
        print(json.dumps(samples[n]), flush=True)
        if args.profile:
            heap, = runtime.glob("steady.*.heap")
            shutil.move(heap, args.out / f"heap-{sid}-{n}.heap")

    time.sleep(3)
    ipc("test", "quiet", "on")
    ipc("test", "agents", 18, 2)
    stats(0)
    if args.worker:
        ipc("measure", "startWorker")
        for _ in range(60):
            if json.loads(ipc("measure", "workerResult"))["saw"]:
                print(json.dumps({"worker": True}), flush=True)
                return
            time.sleep(.05)
        raise RuntimeError("activity worker did not publish a frame")
    if args.cycles:
        previous = 0
        for n in sorted({k for k in (5, 25, 50, 100, 150, 200, args.cycles) if k <= args.cycles}):
            ipc("measure", "cycle", n - previous)
            _send_notes(sid, n - previous, 96, "sample" + str(n))
            deadline = time.monotonic() + 10 * (n - previous) + 30
            while int(ipc("measure", "left")):
                if time.monotonic() > deadline:
                    raise RuntimeError("cycle timeout")
                time.sleep(1)
            stats(n)
            previous = n
        time.sleep(15)
        stats("settled")
    with disk_load(disk):
        measure(ipc, proc, args.busy)
    if args.gate and (errors := regressions(samples)):
        raise RuntimeError(", ".join(errors))


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--out", type=Path, required=True)
    p.add_argument("--cycles", type=int, default=0)
    p.add_argument("--revision", help="freeze this local commit instead of the working tree")
    p.add_argument("--gate", action="store_true")
    p.add_argument("--profile", action="store_true")
    p.add_argument("--worker", action="store_true")
    p.add_argument("--busy", action="store_true")
    args = p.parse_args()
    if args.cycles < 0 or args.worker and (args.busy or args.cycles or args.gate):
        p.error("choose the standalone worker check or the panel run with a nonnegative cycle count")
    args.out.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=args.out) as d:
        dest = Path(d)
        freeze(dest, args.revision)
        disk = None
        if args.busy:
            disk = dest / "load"
            subprocess.run(["dd", "if=/dev/zero", "of=" + str(disk), "bs=1M", "count=64", "conv=fsync", "status=none"], check=True)
        env = []
        if args.profile:
            env = ["--shell-env", "MALLOC_CONF=" + session.SHELL_MALLOC_CONF + ",prof:true,lg_prof_sample:19,prof_prefix:/run/k/steady"]
        sid = cli("start", "--worktree", dest, "--seed", "default", *env)["id"]
        previous = signal.signal(signal.SIGTERM, signal.default_int_handler)
        try:
            run(sid, args, disk)
        finally:
            signal.signal(signal.SIGTERM, previous)
            cli("stop", sid)


if __name__ == "__main__":
    main()
