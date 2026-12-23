"""bin/kuwai-hotwatch: the shell busy for two minutes is caught once, with which thread was busy.

On 27 Nov the shell sat at 99 % for three hours and stopped answering notifications for
155 s; nothing recorded what it was doing. The watcher samples /proc once a minute."""
import importlib.machinery
import importlib.util
import json
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
HZ = 100


def load():
    loader = importlib.machinery.SourceFileLoader("kuwai_hotwatch", str(ROOT / "bin/kuwai-hotwatch"))
    spec = importlib.util.spec_from_loader("kuwai_hotwatch", loader)
    mod = importlib.util.module_from_spec(spec)
    loader.exec_module(mod)
    return mod


hw = load()


def stat_line(pid, name, ticks, start=777):
    fields = ["S"] + ["0"] * 10 + [str(ticks), "0"] + ["0"] * 6 + [str(start)] + ["0"] * 20
    return f"{pid} ({name}) " + " ".join(fields) + "\n"


def fake_proc(root, pid, threads, start=777):
    p = root / str(pid)
    (p / "task").mkdir(parents=True, exist_ok=True)
    (p / "stat").write_text(stat_line(pid, "qs", sum(t for _, t in threads.values()), start))
    (p / "smaps_rollup").write_text("Rss:  400000 kB\nPss:  380000 kB\nPss_Anon: 200000 kB\nSwap: 0 kB\n")
    for tid, (name, ticks) in threads.items():
        t = p / "task" / str(tid)
        t.mkdir(exist_ok=True)
        (t / "stat").write_text(stat_line(tid, name, ticks, start))
        (t / "comm").write_text(name + "\n")
        (t / "wchan").write_text("futex_wait\n")


def run_steps(tmp_path, samples, pid=42, start=777):
    proc, state, out = tmp_path / "proc", tmp_path / "run/hotwatch.json", tmp_path / "hot"
    told, made = [], []
    for i, threads in enumerate(samples):
        fake_proc(proc, pid, threads, start)
        made.append(hw.step(pid, proc, state, out, 1000.0 + 60 * i, HZ, notify=lambda: told.append(1)))
    return made, told, out, state


def test_two_busy_minutes_are_caught_once_with_the_busy_thread_first(tmp_path):
    samples = [
        {42: ("qs", 0), 43: ("Thread (pooled)", 0)},
        {42: ("qs", 600), 43: ("Thread (pooled)", 3000)},
        {42: ("qs", 1200), 43: ("Thread (pooled)", 6000)},
        {42: ("qs", 1800), 43: ("Thread (pooled)", 9000)},
    ]
    made, told, out, _ = run_steps(tmp_path, samples)
    assert made[0] is None and made[1] is None, "one busy minute is not yet a busy shell"
    assert made[2] is not None and made[3] is None, "caught once a run, not every minute after"
    assert told == [1]
    threads = (made[2] / "threads.txt").read_text().splitlines()
    assert "Thread (pooled)" in threads[0] and "50.0%" in threads[0]
    summary = (made[2] / "summary.txt").read_text()
    assert "busy: 60% of one CPU" in summary and "Rss: 400000 kB" in summary


def test_a_quiet_shell_and_a_short_burst_are_left_alone(tmp_path):
    samples = [
        {42: ("qs", 0)},
        {42: ("qs", 6000)},
        {42: ("qs", 6100)},
        {42: ("qs", 12100)},
    ]
    made, told, out, _ = run_steps(tmp_path, samples)
    assert made == [None, None, None, None] and told == []
    assert not out.exists()


def test_a_restarted_shell_starts_counting_again(tmp_path):
    proc, state, out = tmp_path / "proc", tmp_path / "run/hotwatch.json", tmp_path / "hot"
    fake_proc(proc, 42, {42: ("qs", 0)}, start=1)
    hw.step(42, proc, state, out, 1000.0, HZ, notify=lambda: None)
    fake_proc(proc, 42, {42: ("qs", 6000)}, start=2)
    hw.step(42, proc, state, out, 1060.0, HZ, notify=lambda: None)
    assert json.loads(state.read_text())["streak"] == 0, "a new run with the same pid is not a continuation"


def test_no_shell_running_clears_the_state(tmp_path):
    state = tmp_path / "run/hotwatch.json"
    assert hw.step(0, tmp_path / "proc", state, tmp_path / "hot", 1000.0, HZ, notify=lambda: None) is None
    assert json.loads(state.read_text()) == {}


def test_only_the_newest_five_captures_are_kept(tmp_path):
    out = tmp_path / "hot"
    for i in range(7):
        (out / f"2026112{i}-000000").mkdir(parents=True)
    proc = tmp_path / "proc"
    fake_proc(proc, 42, {42: ("qs", 0)})
    prev = hw.sample(42, proc, 1000.0)
    fake_proc(proc, 42, {42: ("qs", 9000)})
    cur = hw.sample(42, proc, 1060.0)
    hw.capture(out, 42, 150.0, prev, cur, HZ, proc)
    assert len([p for p in out.iterdir() if p.is_dir()]) == 5


def test_last_says_so_when_nothing_was_caught(tmp_path):
    r = subprocess.run([str(ROOT / "bin/kuwai-hotwatch"), "--last"], capture_output=True, text=True,
                       env={"HOME": str(tmp_path), "XDG_STATE_HOME": str(tmp_path / "state"), "PATH": "/usr/bin:/bin"})
    assert r.returncode == 1 and "hasn't been caught busy" in r.stdout


def test_the_units_and_the_installer_agree():
    timer = (ROOT / "systemd/kuwai-hotwatch.timer").read_text()
    service = (ROOT / "systemd/kuwai-hotwatch.service").read_text()
    assert "OnUnitActiveSec=1min" in timer and "WantedBy=timers.target" in timer
    assert "bin/kuwai-hotwatch" in service and "Type=oneshot" in service
    units = (ROOT / "install.sh").read_text()
    assert "kuwai-hotwatch.service kuwai-hotwatch.timer" in units


def _fake_voxtype(proc_root, rt, pid, pss_kb, state_word, start=555):
    p = proc_root / str(pid)
    p.mkdir(parents=True, exist_ok=True)
    (p / "comm").write_text("voxtype\n")
    (p / "stat").write_text(stat_line(pid, "voxtype", 10, start))
    (p / "smaps_rollup").write_text(f"Rss: {pss_kb} kB\nPss: {pss_kb} kB\nSwapPss: 0 kB\n")
    vdir = rt / "voxtype"
    vdir.mkdir(parents=True, exist_ok=True)
    (vdir / "state").write_text(state_word + "\n")


def _decision(action, reason, mib=1200.0, idle=219.0, dwell=1860, cooldown=0.0, executed=False):
    return {"executed": executed, "decision": {
        "action": action, "reason": reason, "total_mib": mib, "idle_age_secs": idle,
        "required_dwell_secs": dwell, "cooldown_remaining_secs": cooldown}}


def _paths(tmp_path):
    return tmp_path / "proc", tmp_path / "rt", tmp_path / "rt/kuwai/hotwatch.json"


def test_hotwatch_never_restarts_voxtype_itself():
    src = (ROOT / "bin/kuwai-hotwatch").read_text()
    assert "try-restart" not in src and "kuwai-dictation" not in src and "systemctl\", \"--user\", \"restart" not in src
    assert '"idle-memory", "reclaim"' in src


def test_shuush_is_asked_only_when_voxtype_is_idle_and_over_budget(tmp_path):
    proc, rt, state = _paths(tmp_path)
    asked = []
    ask = lambda: asked.append(1) or _decision("defer", "recently_active")
    _fake_voxtype(proc, rt, 900, 900 * 1024, "recording")
    assert not hw.reclaim_idle_voxtype(proc, rt, state, 2000.0, ask=ask)
    _fake_voxtype(proc, rt, 900, 500 * 1024, "idle")
    assert not hw.reclaim_idle_voxtype(proc, rt, state, 2000.0, ask=ask)
    assert asked == [] and not state.exists()
    _fake_voxtype(proc, rt, 900, 1200 * 1024, "idle")
    assert not hw.reclaim_idle_voxtype(proc, rt, state, 2000.0, ask=ask)
    assert asked == [1]
    rec = json.loads(state.read_text())["voxReclaim"]
    assert rec["asked"] is True and rec["action"] == "defer" and rec["reason"] == "recently_active"
    assert rec["executed"] is False and rec["mib"] == 1200.0 and rec["dwellSecs"] == 1860
    assert rec["run"] == "900:555" and rec["next"] == 2000.0 + 1860 - 219


def test_shuushs_own_dwell_sets_when_it_is_asked_again(tmp_path):
    proc, rt, state = _paths(tmp_path)
    asked = []
    _fake_voxtype(proc, rt, 900, 1200 * 1024, "idle")
    hw.reclaim_idle_voxtype(proc, rt, state, 2000.0, ask=lambda: asked.append(1) or _decision("defer", "recently_active"))
    for minute in range(1, 27):
        hw.reclaim_idle_voxtype(proc, rt, state, 2000.0 + 60 * minute, ask=lambda: asked.append(1) or {})
    assert asked == [1], "not asked again before shuush's 1,860 s dwell"
    done = hw.reclaim_idle_voxtype(proc, rt, state, 2000.0 + 1641, ask=lambda: asked.append(2) or _decision(
        "reclaimed", "guarded_idle_recycle", idle=1860.0, executed=True))
    assert done and asked == [1, 2]
    rec = json.loads(state.read_text())["voxReclaim"]
    assert rec["action"] == "reclaimed" and rec["executed"] is True and "next" not in rec


def test_a_new_voxtype_run_is_asked_about_at_once(tmp_path):
    proc, rt, state = _paths(tmp_path)
    asked = []
    _fake_voxtype(proc, rt, 900, 1200 * 1024, "idle")
    hw.reclaim_idle_voxtype(proc, rt, state, 2000.0, ask=lambda: asked.append(1) or _decision("defer", "recently_active"))
    _fake_voxtype(proc, rt, 900, 1200 * 1024, "idle", start=556)
    hw.reclaim_idle_voxtype(proc, rt, state, 2060.0, ask=lambda: asked.append(2) or _decision("defer", "cooldown_active", cooldown=300.0))
    assert asked == [1, 2]
    rec = json.loads(state.read_text())["voxReclaim"]
    assert rec["run"] == "900:556" and rec["next"] == 2060.0 + 300.0


def test_a_blocked_or_failed_answer_waits_before_asking_again(tmp_path):
    proc, rt, state = _paths(tmp_path)
    _fake_voxtype(proc, rt, 900, 1200 * 1024, "idle")
    assert not hw.reclaim_idle_voxtype(proc, rt, state, 2000.0, ask=lambda: _decision("blocked", "idle_unload_not_configured"))
    assert json.loads(state.read_text())["voxReclaim"]["next"] == 2000.0 + hw.VOXTYPE_BLOCKED_RETRY_S
    state.unlink()
    assert not hw.reclaim_idle_voxtype(proc, rt, state, 2000.0, ask=lambda: _decision("failed", "restart_failed"))
    rec = json.loads(state.read_text())["voxReclaim"]
    assert rec["executed"] is False and rec["next"] == 2000.0 + hw.VOXTYPE_RETRY_S


def test_without_shuush_voxtype_is_left_alone_and_the_reason_kept(tmp_path, monkeypatch):
    proc, rt, state = _paths(tmp_path)
    monkeypatch.setenv("PATH", str(tmp_path / "empty"))
    monkeypatch.setenv("XDG_DATA_HOME", str(tmp_path / "data"))
    _fake_voxtype(proc, rt, 900, 1200 * 1024, "idle")
    assert not hw.reclaim_idle_voxtype(proc, rt, state, 2000.0)
    rec = json.loads(state.read_text())["voxReclaim"]
    assert rec == {"at": 2000.0, "run": "900:555", "asked": False, "action": "none",
                   "reason": "shuush_missing", "next": 2000.0 + hw.VOXTYPE_RETRY_S}


def test_the_step_keeps_the_reclaim_record(tmp_path):
    proc, rt, state = _paths(tmp_path)
    _fake_voxtype(proc, rt, 900, 1200 * 1024, "idle")
    hw.reclaim_idle_voxtype(proc, rt, state, 2000.0, ask=lambda: _decision("defer", "recently_active"))
    fake_proc(proc, 42, {42: ("qs", 0)})
    hw.step(42, proc, state, tmp_path / "hot", 2060.0, HZ, notify=lambda: None)
    assert json.loads(state.read_text())["voxReclaim"]["reason"] == "recently_active"


def _fake_shuush(bindir, body):
    bindir.mkdir(parents=True, exist_ok=True)
    exe = bindir / "shuush"
    exe.write_text("#!/bin/sh\n" + 'printf "%s\\n" "$@" > "$(dirname "$0")/argv"\n' + body + "\n")
    exe.chmod(0o755)
    return exe


def _ask_with(tmp_path, monkeypatch, body, where="path"):
    data = tmp_path / "data"
    bindir = tmp_path / "bin" if where == "path" else data / "shuush" / "bin"
    _fake_shuush(bindir, body)
    monkeypatch.setenv("PATH", (str(bindir) + ":" if where == "path" else "") + "/usr/bin:/bin")
    monkeypatch.setenv("XDG_DATA_HOME", str(data))
    return hw.ask_shuush(), (bindir / "argv").read_text().split()


def test_shuush_is_asked_with_the_budget_and_its_answer_read(tmp_path, monkeypatch):
    answer = json.dumps(_decision("defer", "recently_active"))
    doc, argv = _ask_with(tmp_path, monkeypatch, f"echo '{answer}'")
    assert argv == ["idle-memory", "reclaim", "--budget-mib", "800", "--json"]
    assert doc["decision"]["reason"] == "recently_active"


def test_shuush_is_found_where_it_installs_itself(tmp_path, monkeypatch):
    answer = json.dumps(_decision("noop", "within_budget"))
    doc, _ = _ask_with(tmp_path, monkeypatch, f"echo '{answer}'", where="data")
    assert doc["decision"]["action"] == "noop"


def test_a_failed_restart_answer_is_still_read(tmp_path, monkeypatch):
    answer = json.dumps(_decision("failed", "restart_failed"))
    doc, _ = _ask_with(tmp_path, monkeypatch, f"echo '{answer}'; exit 1")
    assert doc["decision"]["action"] == "failed"


def test_an_old_or_broken_shuush_is_an_answer_of_its_own(tmp_path, monkeypatch):
    doc, _ = _ask_with(tmp_path, monkeypatch, "echo 'Unknown command: idle-memory' >&2; exit 2")
    assert doc == {"error": "unsupported"}
    doc, _ = _ask_with(tmp_path, monkeypatch, "echo 'bad budget' >&2; exit 2")
    assert doc == {"error": "failed"}
    doc, _ = _ask_with(tmp_path, monkeypatch, "echo 'not json'")
    assert doc == {"error": "unreadable"}
    doc, _ = _ask_with(tmp_path, monkeypatch, "echo '[1]'")
    assert doc == {"error": "unreadable"}
    rec = hw.reclaim_record({"error": "unsupported"}, 10.0, "1:2")
    assert rec["asked"] is False and rec["reason"] == "shuush_unsupported"


def test_the_same_shell_is_known_without_asking_systemd(tmp_path):
    proc, state = tmp_path / "proc", tmp_path / "hotwatch.json"
    (proc / "77").mkdir(parents=True)
    fields = ["S"] + ["0"] * 18 + ["4242"] + ["0"] * 5
    (proc / "77/stat").write_text("77 (qs) " + " ".join(fields))
    assert hw.same_shell(state, proc) == 0
    state.write_text(json.dumps({"last": {"pid": 77, "start": "4242"}}))
    assert hw.same_shell(state, proc) == 77
    state.write_text(json.dumps({"last": {"pid": 77, "start": "1"}}))
    assert hw.same_shell(state, proc) == 0, "another process has its number now"
