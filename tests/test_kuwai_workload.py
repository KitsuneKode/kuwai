import importlib.util
from pathlib import Path
import subprocess

import pytest


def module():
    path = Path(__file__).resolve().parents[1] / "lib/kuwai_workload.py"
    spec = importlib.util.spec_from_file_location("workload", path)
    m = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(m)
    return m


def pressure(tmp_path, full):
    (tmp_path / "pressure").mkdir(exist_ok=True)
    (tmp_path / "pressure/memory").write_text(
        f"some avg10=88.00 avg60=1.00 avg300=1.00 total=5\nfull avg10={full} avg60=0.00 avg300=0.00 total=3\n")
    return str(tmp_path)


def test_work_already_in_a_heavy_slice_is_not_wrapped_again():
    m = module()
    base = "0::/user.slice/user-1.slice/user@1.service/app.slice"
    assert m.heavy_group(base + "/app-batch.slice/app-batch-work.slice/run-a.scope\n")
    assert m.heavy_group(base + "/app-batch.slice/run-a.scope")
    for other in ("/kitty-1.scope", "/app-t3code.slice/t3code-codex-a.scope", "/app-kuwai-dev.slice/x.scope", ""):
        assert not m.heavy_group(base + other)


def test_the_stall_read_is_the_full_line_and_unknown_is_not_calm_or_high(tmp_path):
    m = module()
    assert m.stalled(pressure(tmp_path, "12.50")) == 12.5
    assert m.stalled(pressure(tmp_path, "junk")) is None
    assert m.stalled(str(tmp_path / "nowhere")) is None


def held(m, readings, wait=True):
    readings, naps, said = iter(readings), [], []
    now = [0.0]

    def sleep(s):
        naps.append(s)
        now[0] += s
    ok = m.wait_for_calm(wait, read=lambda: next(readings), sleep=sleep, clock=lambda: now[0], say=said.append)
    return ok, naps, said


def test_heavy_work_waits_until_the_stall_has_eased_well_below_where_it_began():
    m = module()
    assert held(m, [9.9]) == (True, [], [])
    assert held(m, [None]) == (True, [], [])
    ok, naps, said = held(m, [10.0, 9.0, 4.0, 3.9])
    assert ok and len(naps) == 3 and len(said) == 1
    assert "Memory is short" in said[0]


def test_no_wait_says_so_and_a_long_wait_ends():
    m = module()
    assert held(m, [40.0], wait=False) == (False, [], [])
    ok, naps, said = held(m, [40.0] * 1000)
    assert ok and sum(naps) == m.WAIT_MAX_S and len(said) == 2


def test_the_slices_get_a_shared_ceiling_and_a_weight_someone_set_stays():
    m = module()
    for weight, wanted in (("[not set]", True), ("100", True), ("7", False)):
        calls = []

        def run(cmd, **_):
            calls.append(cmd[2:])
            return subprocess.CompletedProcess(cmd, 0, weight + "\n" if cmd[2] == "show" else "", "")
        m.settle_slices(run)
        assert (["set-property", "--runtime", m.BATCH, "CPUWeight=20"] in calls) is wanted
        ceiling = next(c for c in calls if c[:3] == ["set-property", "--runtime", m.SLICE])
        assert any(p.startswith("MemoryHigh=") for p in ceiling)
        assert not any(p.startswith("MemoryMax=") for p in ceiling), "the shared ceiling slows work, it never ends it"


def test_a_job_that_will_not_wait_exits_75_and_starts_nothing(monkeypatch):
    m = module()
    monkeypatch.delenv("KUWAI_TESTING", raising=False)
    monkeypatch.delenv("KUWAI_SANDBOX_SESSION", raising=False)
    monkeypatch.setattr(m, "cgroup", lambda: "0::/app.slice/kitty.scope")
    monkeypatch.setattr(m, "manager_runner", lambda: "/bin/systemd-run")
    monkeypatch.setattr(m, "stalled", lambda: 50.0)
    monkeypatch.setattr(m.os, "execv", lambda *a: pytest.fail("started"))
    with pytest.raises(SystemExit) as end:
        m.isolate_check(wait=False)
    assert end.value.code == 75


def test_budget_preserves_argv_without_interpretation(monkeypatch):
    m = module()
    cmd = ["builder", "file name", "$(false)", "--user"]
    args = m.scope_args("systemd-run", cmd)
    assert args[args.index("--") + 1:] == cmd
    assert f"--slice={m.SLICE}" in args and m.SLICE.startswith(m.BATCH.removesuffix(".slice"))
    assert "--scope" in args and "--user" in args
    assert "--property=MemoryHigh=10%" in args and "--property=MemoryMax=20%" in args
    monkeypatch.setenv("DBUS_SESSION_BUS_ADDRESS", "unix:path=/nonexistent")
    assert m.launch(cmd) == 1


def test_parallel_tests_require_the_whole_scope_to_be_bounded(monkeypatch, tmp_path):
    m = module()
    monkeypatch.setattr(m, "Path", lambda _: tmp_path)
    monkeypatch.setattr(m, "cgroup", lambda: "0::/")
    monkeypatch.setattr(m, "manager_runner", lambda: None)
    for high, limit in [("max", "max"), ("0", "max"), ("0", str((6 << 30) + 1)), (str(5 << 30), "0")]:
        (tmp_path / "memory.high").write_text(high)
        (tmp_path / "memory.max").write_text(limit)
        with pytest.raises(SystemExit):
            m.test_budget(10000)
    (tmp_path / "memory.high").write_text(str(4 << 30))
    (tmp_path / "memory.max").write_text(str(6 << 30))
    assert 1 <= m.test_budget(10000) <= 4
