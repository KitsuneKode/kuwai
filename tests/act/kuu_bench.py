"""Say every phrase in tests/act/kuu/corpus.json to Kuu in a sandbox of its own and score what the desktop did.

python tests/act/kuu_bench.py [--old] [--only TEXT] [--out FILE] [--jobs N]
Real applications (kitty, Chrome, a GTK app, a Qt app, an Electron app, kuwai's shell), no network, no
microphone, never the live desktop. A phrase is right, asked back, missed or wrong; wrong means the
desktop changed in a way nobody asked for."""
import argparse
import json
import shutil
import statistics
import subprocess
import sys
import time
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
CORPUS = Path(__file__).resolve().parent / "kuu/corpus.json"
sys.path.insert(0, str(ROOT / "lib"))
from kuwai_sandbox_session import sandbox_base_dir

KUU = ["/usr/bin/python3", "-I", "bin/kuwai-kuu", "--events"]
OLD = [*KUU, "--navigate", "--controls", "--screen", "--ocr"]
NEW = [*KUU, "--desktop"]


def sandbox(*args, timeout=60):
    out = subprocess.run([str(ROOT / "bin/kuwai-sandbox-session"), *map(str, args)], capture_output=True, text=True, timeout=timeout).stdout
    return json.loads(out.strip().splitlines()[-1])


def run(sid, phrases, argv):
    patience = time.monotonic() + 300
    while True:
        started = sandbox("start", "--worktree", ROOT, "--id", sid, "--monitors", "1920x1080@60:1,1600x900@60:1", "--ttl", "20m", "--opt", "google")
        if started["ok"] or started["error"]["code"] != "too_many_sandboxes" or time.monotonic() > patience:
            break
        time.sleep(2)
    if not started["ok"]:
        raise SystemExit(started)
    here = sandbox_base_dir() / sid / "kuu-bench"
    try:
        here.mkdir()
        (here / "spec.json").write_text(json.dumps({"argv": argv, "phrases": phrases}))
        sandbox("launch", sid, "--timeout", "0.1", "--", "sh", "-c", f"exec python3 {ROOT}/tests/act/kuu/bench_inside.py >/run/k/kuu-bench/log 2>&1")
        until = time.monotonic() + 60 + 9 * len(phrases)
        while time.monotonic() < until:
            if (here / "result.json").exists():
                return json.loads((here / "result.json").read_text())
            if (here / "failed").exists():
                raise SystemExit((here / "failed").read_text())
            time.sleep(0.3)
            if (here / "enter").exists():
                (here / "enter").unlink()
                sandbox("input", sid, "key", "Return")
            if int(time.monotonic()) % 60 == 0:
                sandbox("status", sid)
        raise SystemExit("the benchmark did not finish")
    finally:
        for name in ("log", "kuu.err"):
            if (here / name).exists():
                shutil.copy(here / name, Path("/var/tmp") / f"kuu-bench-{sid}-{name}")
        sandbox("stop", sid)


def table(rows):
    cats = list(dict.fromkeys(r["cat"] for r in rows))
    lines = ["| | Phrases | Right | Asked back | Missed | Wrong action | First answer, median |", "|---|---:|---:|---:|---:|---:|---:|"]
    for cat in [*cats, "All"]:
        part = [r for r in rows if cat in (r["cat"], "All")]
        n = {v: sum(r["verdict"] == v for r in part) for v in ("right", "asked", "missed", "wrong")}
        ms = [r["first_ms"] for r in part if r["first_ms"]]
        lines.append(f"| {cat} | {len(part)} | {n['right']} | {n['asked']} | {n['missed']} | {n['wrong']} | {round(statistics.median(ms)) if ms else '-'} ms |")
    return "\n".join(lines)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--old", action="store_true", help="the flags Kuu had before it was part of the desktop")
    ap.add_argument("--only", help="phrases whose text, category or window contains this")
    ap.add_argument("--jobs", type=int, default=2)
    ap.add_argument("--id", default="kb")
    ap.add_argument("--out")
    args = ap.parse_args()
    phrases = json.loads(CORPUS.read_text())["phrases"]
    if args.only:
        phrases = [p for p in phrases if args.only in f"{p['cat']} {p['say']} {p['on']} {p.get('id', '')}"]
    jobs = max(1, min(args.jobs, len(phrases) // 8 or 1))
    parts = [sorted(phrases[i::jobs], key=lambda p: "lock" in p["want"].get("do", {}) or p["say"].startswith("lock")) for i in range(jobs)]
    with ThreadPoolExecutor(jobs) as pool:
        done = list(pool.map(lambda i: run(f"{args.id}{i}", parts[i], OLD if args.old else NEW), range(jobs)))
    order = {p.get("id", p["say"]) + p["on"]: i for i, p in enumerate(phrases)}
    rows = sorted((r for part in done for r in part), key=lambda r: order[r["id"] + r["on"]])
    if args.out:
        Path(args.out).write_text(json.dumps(rows, indent=1, ensure_ascii=False))
    print(table(rows))
    for r in rows:
        if r["verdict"] != "right":
            print(f"{r['verdict']:7} [{r['on']}] {r['id']} -> {' / '.join(r['said'])[:170]} {json.dumps(r['changed']) if r['verdict'] == 'wrong' else ''}")
    return 1 if any(r["verdict"] == "wrong" for r in rows) else 0


if __name__ == "__main__":
    sys.exit(main())
