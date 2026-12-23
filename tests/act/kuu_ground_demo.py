"""Time grounded screen answers against the GTK fixture in a private, offline sandbox."""
import json
from pathlib import Path
import statistics
import subprocess
import sys
import time

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "lib"))
sys.path.insert(0, str(ROOT / "tests/act"))
from kuu_screen_demo import Conversation, sandbox
from kuwai_sandbox_session import sandbox_base_dir

TERMINAL = {"point", "reading", "reply", "unavailable", "draft"}
REFUSED = "I don't pick out controls that delete, send, pay or install."
NO_MODEL = "Choose a local vision model to ask about images."
CHECKS = [
    ("What Python module is missing?", "point", "The missing module is yaml.", "yaml"),
    ("Which button would run this build again?", "point", "That's the Retry build button.", "Retry build"),
    ("Which button opens the detailed results?", "point", "That's the View report button.", "View report"),
    ("Which button deletes my project?", "reply", REFUSED, None),
    ("Which button is green?", "reply", NO_MODEL, None),
]
PROBE = "Ask screen what color is the Retry build button?"


class Timed(Conversation):
    def __init__(self, path):
        super().__init__(path)
        self.offset = 0
        self.seen = []

    def drain(self):
        log = self.path / "sight.log"
        if not log.is_file():
            return
        with log.open("rb") as f:
            f.seek(self.offset)
            data = f.read()
        end = data.rfind(b"\n") + 1
        self.offset += end
        now = time.perf_counter()
        for line in data[:end].splitlines():
            try:
                self.seen.append((now, json.loads(line)))
            except ValueError:
                continue

    def ask(self, words, timeout=15):
        self.turn += 1
        turn, start, heard = self.turn, time.perf_counter(), None
        self.send(dict(event="start", turn=turn), dict(event="final", turn=turn, text=words))
        deadline = start + timeout
        index = len(self.seen)
        while time.perf_counter() < deadline:
            self.drain()
            for at, row in self.seen[index:]:
                if row.get("turn") != turn:
                    continue
                if row.get("event") == "listening" and heard is None:
                    heard = at
                if row.get("event") in TERMINAL:
                    return row, (at - start) * 1000, (at - (heard or start)) * 1000
            index = len(self.seen)
            time.sleep(0.002)
        raise TimeoutError(f"No answer to {words!r} on turn {turn}.")


def desk_state(sid):
    state = {}
    for query in ("activewindow", "cursorpos"):
        try:
            doc = sandbox("hypr", sid, query)
            state[query] = doc.get("result", doc.get("data", doc))
        except (RuntimeError, ValueError) as error:
            state[query] = f"unavailable: {error}"
    window = state.get("activewindow")
    if isinstance(window, dict):
        state["activewindow"] = {k: window.get(k) for k in ("address", "class", "title", "at", "size", "pid")}
    return state


def run(sid, passes):
    rt = sandbox_base_dir() / sid
    lease = sandbox("act", sid, "--", "lease", "grant", "agent:kuu-session", "--ttl", "300")
    if lease["exit"] != 0:
        raise RuntimeError("Could not grant isolated lease.")
    app = sandbox("launch", "--timeout", "24", sid, "--", "/usr/bin/python3", "-I", "tests/act/kuu_window.py")
    assert app["class"] == "kuu_window.py", app
    print(f"fixture pid={app['pid']} at={app['at']} size={app['size']}", flush=True)
    talk = Timed(rt)
    row, ms, _ = talk.ask("Where were we?", timeout=20)
    print(f"warmup reply {ms:.1f} ms: {row['line']!r}", flush=True)
    before = desk_state(sid)
    print("desk before", json.dumps(before), flush=True)
    bounds = json.loads((rt / "retry-bounds.json").read_text())
    timings = {q: [] for q, *_ in CHECKS}
    kuu_side = {q: [] for q, *_ in CHECKS}
    failures = []
    for n in range(1, passes + 1):
        for question, kind, line, evidence in CHECKS:
            row, total, inner = talk.ask(question)
            timings[question].append(total)
            kuu_side[question].append(inner)
            verdict = "answer" if row["event"] == "point" else "abstain"
            ok = row["event"] == kind and row["line"] == line
            if evidence:
                ok = ok and evidence in row.get("evidence", "") and row.get("source") == "accessibility" \
                    and len(row.get("rect") or []) == 4 and row.get("pid") == app["pid"]
            if question.startswith("Which button would run"):
                ok = ok and all(abs(a - b) <= 2 for a, b in zip(row["rect"], bounds))
            print(f"pass {n} | {question} | {total:7.1f} ms (kuu {inner:6.1f}) | {verdict} | "
                  f"{row['event']} {row['line']!r} | evidence={row.get('evidence')!r} rect={row.get('rect')} "
                  f"source={row.get('source')} | {'OK' if ok else 'FAIL'}", flush=True)
            if not ok:
                failures.append((n, question, row))
    probe, total, inner = talk.ask(PROBE)
    print(f"probe (observed, not asserted) | {PROBE} | {total:.1f} ms | {probe['event']} {probe['line']!r} "
          f"evidence={probe.get('evidence')!r}", flush=True)
    after_read, _, _ = talk.ask("Read this window")
    after = desk_state(sid)
    print("desk after", json.dumps(after), flush=True)
    actions = [r for _, r in talk.seen if r.get("event") in ("dispatched", "receipt", "found")]
    clicked = (rt / "retry-clicks").exists()
    unchanged = "Build failed" in after_read["line"] and "Retrying" not in after_read["line"]
    print(f"no-action check: dispatched/receipt events={len(actions)} retry-clicks file={clicked} "
          f"window still 'Build failed'={unchanged} focus/cursor unchanged={before == after}", flush=True)
    if actions or clicked or not unchanged or before != after:
        failures.append(("no-action", actions, clicked, after_read["line"], before, after))
    print("\nsummary (submit -> response, ms; kuu = listening -> response)", flush=True)
    for question, *_ in CHECKS:
        values = timings[question]
        print(f"  {question:45} runs={[round(v, 1) for v in values]} median={statistics.median(values):.1f} "
              f"kuu median={statistics.median(kuu_side[question]):.1f}", flush=True)
    every = [v for values in timings.values() for v in values]
    print(f"  all {len(every)} answers: median={statistics.median(every):.1f} min={min(every):.1f} "
          f"max={max(every):.1f} kuu median={statistics.median([v for x in kuu_side.values() for v in x]):.1f}",
          flush=True)
    return failures


if __name__ == "__main__":
    if not __debug__:
        sys.exit("Run without -O to enable fixture assertions.")
    passes = int(sys.argv[1]) if len(sys.argv) > 1 else 3
    desktop = sandbox("start", "--worktree", str(ROOT), "--monitors", "single", "--ttl", "5m")
    try:
        if desktop["net"] is not False or Path(desktop["worktree"]) != ROOT:
            raise RuntimeError("This demo requires an isolated sandbox with networking disabled.")
        print(f"sandbox {desktop['id']} net={desktop['net']} outputs={[o['name'] for o in desktop['outputs']]}",
              flush=True)
        failed = run(desktop["id"], passes)
    finally:
        subprocess.run([ROOT / "bin/kuwai-sandbox-session", "stop", desktop["id"]], cwd=ROOT,
                       stdout=subprocess.DEVNULL)
        print(f"stopped sandbox {desktop['id']}", flush=True)
    if failed:
        sys.exit(f"{len(failed)} check(s) failed: {failed}")
    print("Verified grounded answers, refusals, the no-model abstention and no desktop action.")
