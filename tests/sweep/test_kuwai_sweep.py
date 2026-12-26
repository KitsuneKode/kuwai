"""bin/kuwai-sweep: what a sweep scan becomes for the island, offline.

Plans are shaped like `sweep scan --json`; no scan is run and nothing is deleted.
"""
import importlib.machinery
import importlib.util
import json
import time
import stat
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[2]
NOW = 1_800_000_000.0
DAY = 86_400_000
GB = 10**9


@pytest.fixture(scope="module")
def rs():
    loader = importlib.machinery.SourceFileLoader("kuwai_sweep", str(ROOT / "bin" / "kuwai-sweep"))
    spec = importlib.util.spec_from_loader("kuwai_sweep", loader)
    mod = importlib.util.module_from_spec(spec)
    loader.exec_module(mod)
    return mod


def cand(kind, size, tier="safe", root="/p/app", idle_days=None):
    c = {"kind": kind, "name": kind, "estimatedBytes": size, "riskTier": tier, "projectRoot": root}
    if idle_days is not None:
        c["projectActiveMs"] = NOW * 1000 - idle_days * DAY
    return c


def test_reclaimable_counts_only_safe_and_caution(rs):
    plan = {"candidates": [
        cand("node_modules", 5 * GB, "caution"), cand(".next", 1 * GB, "safe"),
        cand("target", 9 * GB, "dangerous"), cand(".git", 2 * GB, "blocked"),
    ]}
    s = rs.summarize(plan, NOW * 1000)
    assert (s["reclaimable"], s["safe"], s["caution"], s["protected"]) == (6 * GB, 1 * GB, 5 * GB, 2)


def test_kinds_are_ranked_by_size_and_capped(rs):
    plan = {"candidates": [cand(k, n * GB) for k, n in
                           [("a", 1), ("b", 5), ("c", 3), ("d", 2), ("e", 4)]] + [cand("b", GB)]}
    s = rs.summarize(plan, NOW * 1000)
    assert [(k["kind"], k["bytes"], k["count"]) for k in s["kinds"]] == [
        ("b", 6 * GB, 2), ("e", 4 * GB, 1), ("c", 3 * GB, 1), ("d", 2 * GB, 1)]


def test_idle_means_known_and_old_never_unknown(rs):
    plan = {"candidates": [
        cand("node_modules", 4 * GB, root="/p/old", idle_days=212),
        cand("target", 2 * GB, root="/p/old", idle_days=212),
        cand("node_modules", 3 * GB, root="/p/fresh", idle_days=3),
        cand("node_modules", 9 * GB, root="/p/unknown"),
        cand("node_modules", 7 * GB, tier="dangerous", root="/p/guarded", idle_days=400),
    ]}
    s = rs.summarize(plan, NOW * 1000)
    assert {k: v for k, v in s["idle"].items() if k != "kinds"} == {"days": 30, "projects": 1, "bytes": 6 * GB}
    assert s["projects"] == [{"name": "old", "path": "/p/old", "bytes": 6 * GB, "idleDays": 212}]


def test_idle_kinds_split_only_the_idle_projects_and_add_up_to_the_headline(rs):
    plan = {"candidates": [
        cand("node_modules", 4 * GB, root="/p/old", idle_days=212),
        cand("target", 2 * GB, root="/p/old", idle_days=212),
        cand("node_modules", 1 * GB, root="/p/older", idle_days=400),
        cand("node_modules", 30 * GB, root="/p/fresh", idle_days=3),
        cand(".next", 9 * GB, root="/p/unknown"),
        cand("target", 7 * GB, tier="dangerous", root="/p/old", idle_days=212),
    ]}
    s = rs.summarize(plan, NOW * 1000)
    assert s["idle"]["kinds"] == [{"kind": "node_modules", "bytes": 5 * GB, "count": 2},
                                  {"kind": "target", "bytes": 2 * GB, "count": 1}]
    assert sum(k["bytes"] for k in s["idle"]["kinds"]) == s["idle"]["bytes"] == 7 * GB
    assert s["kinds"][0] == {"kind": "node_modules", "bytes": 35 * GB, "count": 3}


def test_empty_plan_is_all_zeros(rs):
    s = rs.summarize({"candidates": []}, NOW * 1000)
    assert s["reclaimable"] == 0 and s["kinds"] == [] and s["idle"]["projects"] == 0


def test_cache_round_trips_privately_and_ignores_junk(rs, tmp_path):
    p = tmp_path / "state" / "sweep-status.json"
    assert rs.read_cache(p) is None
    rs.write_cache(p, {"alive": True, "checkedAt": 5})
    assert rs.read_cache(p)["checkedAt"] == 5
    assert stat.S_IMODE(p.stat().st_mode) == 0o600
    assert not [f for f in p.parent.iterdir() if f.name.startswith(".sweep-status.")]
    p.write_text("not json")
    assert rs.read_cache(p) is None


@pytest.fixture
def proj(tmp_path):
    d = tmp_path / "Projects"
    d.mkdir()
    return str(d)


def test_answer_serves_the_cache_and_asks_for_a_refresh_only_when_stale(rs, tmp_path, proj, monkeypatch):
    monkeypatch.setattr(rs, "find_sweep", lambda: "/usr/bin/sweep")
    p = tmp_path / "c.json"
    rs.write_cache(p, {"alive": True, "checkedAt": int(NOW) - 60, "root": proj, "reclaimable": 7})
    out, again = rs.answer(p, proj, NOW)
    assert (out["stale"], out["refreshing"], again, out["reclaimable"]) == (False, False, False, 7)
    out, again = rs.answer(p, proj, NOW + 3600, ttl=1800)
    assert (out["stale"], out["refreshing"], again, out["reclaimable"]) == (True, True, True, 7)


def test_a_new_root_or_no_cache_is_pending_not_stale_data(rs, tmp_path, proj, monkeypatch):
    monkeypatch.setattr(rs, "find_sweep", lambda: "/usr/bin/sweep")
    p = tmp_path / "c.json"
    assert rs.answer(p, proj, NOW) == ({"alive": True, "pending": True, "root": proj, "refreshing": True}, True)
    rs.write_cache(p, {"alive": True, "checkedAt": int(NOW), "root": "/elsewhere"})
    assert rs.answer(p, proj, NOW)[0]["pending"] is True


def test_without_sweep_the_capsule_has_nothing_to_show(rs, tmp_path, monkeypatch):
    monkeypatch.setattr(rs, "find_sweep", lambda: None)
    assert rs.answer(tmp_path / "c.json", "/p", NOW) == ({"alive": False}, False)


def test_find_sweep_looks_in_bun_bin_when_path_lacks_it(rs, tmp_path, monkeypatch):
    monkeypatch.setattr(rs.shutil, "which", lambda n: None)
    monkeypatch.setattr(rs.Path, "home", lambda: tmp_path)
    assert rs.find_sweep() is None
    exe = tmp_path / ".bun" / "bin" / "sweep"
    exe.parent.mkdir(parents=True)
    exe.write_text("#!/bin/sh\n")
    assert rs.find_sweep() is None
    exe.chmod(0o755)
    assert rs.find_sweep() == str(exe)


def test_refresh_scans_once_under_the_lock_and_caches(rs, tmp_path, proj, monkeypatch):
    calls = []
    monkeypatch.setattr(rs, "find_sweep", lambda: "/usr/bin/sweep")
    monkeypatch.setattr(rs, "status", lambda root: None)
    monkeypatch.setattr(rs, "scan", lambda root: calls.append(root) or {"candidates": [cand("target", GB)]})
    p = tmp_path / "state" / "sweep-status.json"
    data = rs.refresh(proj, p, now=NOW)
    assert calls == [proj] and data["reclaimable"] == GB and rs.read_cache(p)["root"] == proj
    assert "error" not in data
    monkeypatch.setattr(rs, "scan", lambda root: None)
    assert rs.refresh(proj, p, now=NOW + 1) is None
    c = rs.read_cache(p)
    assert (c["checkedAt"], c["reclaimable"], c["failedAt"]) == (int(NOW), GB, int(NOW) + 1)
    assert c["error"].startswith("scan failed")
    out, again = rs.answer(p, proj, NOW + 1000, ttl=600)
    assert (out["reclaimable"], out["error"][:11], out["stale"], again) == (GB, "scan failed", True, False)
    out, again = rs.answer(p, proj, NOW + 1 + rs.FAIL_RETRY_S + 1, ttl=1800)
    assert again is True
    monkeypatch.setattr(rs, "scan", lambda root: {"candidates": [cand("target", 2 * GB)]})
    data = rs.refresh(proj, p, now=NOW + 7200)
    assert "error" not in rs.read_cache(p) and data["reclaimable"] == 2 * GB


def test_a_missing_folder_says_so_instead_of_counting_forever(rs, tmp_path, monkeypatch):
    monkeypatch.setattr(rs, "find_sweep", lambda: "/usr/bin/sweep")
    gone = str(tmp_path / "nope")
    p = tmp_path / "state" / "sweep-status.json"
    out, again = rs.answer(p, gone, NOW)
    assert (out["error"], out["checkedAt"], again) == ("folder missing", 0, False)
    assert "pending" not in out
    assert rs.refresh(gone, p, now=NOW) is None
    c = rs.read_cache(p)
    assert (c["error"], c["checkedAt"], c["root"], c["failedAt"]) == ("folder missing", 0, gone, int(NOW))


def test_a_failing_sweep_is_recorded_not_retried_in_a_loop(rs, tmp_path, proj, monkeypatch):
    bindir = tmp_path / "bin"
    bindir.mkdir()
    shim = bindir / "sweep"
    shim.write_text("#!/bin/sh\necho 'boom' >&2\nexit 3\n")
    shim.chmod(0o755)
    monkeypatch.setenv("PATH", f"{bindir}:/usr/bin:/bin")
    monkeypatch.setattr(rs.Path, "home", lambda: tmp_path)
    assert rs.find_sweep() == str(shim)
    p = tmp_path / "state" / "sweep-status.json"
    assert rs.refresh(proj, p, now=NOW) is None
    c = rs.read_cache(p)
    assert (c["error"], c["checkedAt"], c["failedAt"]) == ("scan failed (exit 3)", 0, int(NOW))
    out, again = rs.answer(p, proj, NOW + 60)
    assert (out["error"], out.get("pending"), out["refreshing"], again) == ("scan failed (exit 3)", None, False, False)


def test_while_the_lock_is_held_it_says_refreshing_and_starts_no_second(rs, tmp_path, proj, monkeypatch):
    import fcntl
    monkeypatch.setattr(rs, "find_sweep", lambda: "/usr/bin/sweep")
    monkeypatch.setattr(rs, "scan", lambda root: pytest.fail("a refresh is already running"))
    monkeypatch.setattr(rs, "status", lambda root: pytest.fail("a refresh is already running"))
    p = tmp_path / "state" / "sweep-status.json"
    rs.write_cache(p, {"alive": True, "checkedAt": int(NOW) - 7200, "root": proj, "reclaimable": 7})
    with open(rs.lock_path(p), "a") as held:
        fcntl.flock(held, fcntl.LOCK_EX | fcntl.LOCK_NB)
        assert rs.is_refreshing(p) is True
        out, again = rs.answer(p, proj, NOW, ttl=1800)
        assert (out["refreshing"], out["stale"], out["reclaimable"], again) == (True, True, 7, False)
        assert rs.refresh(proj, p, now=NOW) is None
        assert rs.read_cache(p)["checkedAt"] == int(NOW) - 7200
        p.unlink()
        assert rs.answer(p, proj, NOW) == ({"alive": True, "pending": True, "root": proj, "refreshing": True}, False)
    assert rs.is_refreshing(p) is False


def test_the_background_beat_is_6h_and_the_panel_asks_for_30_min(rs, tmp_path, proj, monkeypatch, capsys):
    monkeypatch.setattr(rs, "find_sweep", lambda: "/usr/bin/sweep")
    monkeypatch.setattr(rs, "state_dir", lambda: tmp_path / "state")
    monkeypatch.setattr(rs.time, "time", lambda: NOW)
    spawned = []
    monkeypatch.setattr(rs.subprocess, "Popen", lambda cmd, **kw: spawned.append(cmd))
    rs.write_cache(tmp_path / "state" / "sweep-status.json", {"alive": True, "checkedAt": int(NOW) - 2 * 3600, "root": proj})
    assert rs.TTL_S == 6 * 3600
    assert rs.main(["--root", proj]) == 0 and spawned == []
    assert json.loads(capsys.readouterr().out)["stale"] is False
    assert rs.main(["--max-age", "1800", "--root", proj]) == 0
    assert len(spawned) == 1 and spawned[0][-3:] == ["--refresh", "--root", proj]
    assert json.loads(capsys.readouterr().out)["refreshing"] is True
    assert rs.main(["--max-age", "soon"]) == 2


def fake_systemd_service(rs, monkeypatch):
    import types
    calls = []
    monkeypatch.setattr(rs.transient, "systemd_run", lambda env=None: "/usr/bin/systemd-run")
    monkeypatch.setattr(rs.transient.subprocess, "run",
                        lambda argv, **kw: calls.append((argv, kw)) or types.SimpleNamespace(returncode=0))
    return calls


def test_the_refresh_unit_is_a_transient_user_service_with_a_literal_argv(rs, monkeypatch):
    calls = fake_systemd_service(rs, monkeypatch)
    root = "/p/a $HOME"
    cmd = rs.refresh_argv(root)
    assert rs.launch_detached("kuwai-sweep-refresh-test", "kuwai: sweep scan", cmd) == "unit"
    argv, kw = calls[0]
    assert argv[:4] == ["/usr/bin/systemd-run", "--user", "--collect", "--quiet"]
    assert "--expand-environment=no" in argv and "--property=Type=exec" in argv
    assert "--unit=kuwai-sweep-refresh-test" in argv and "--slice=app.slice" in argv
    assert "--property=StandardOutput=null" in argv and "--property=StandardError=null" in argv
    tail = argv[argv.index("--") + 1:]
    assert tail == cmd and tail[-2:] == ["--root", root]
    assert "sh" not in tail and "-c" not in tail


def test_the_review_unit_keeps_shell_values_as_arguments_not_interpolation(rs, monkeypatch):
    calls = fake_systemd_service(rs, monkeypatch)
    target = "/p/a $HOME"
    cmd = rs.open_cmd("foot", "/x/sweep", target)
    assert rs.launch_detached("kuwai-sweep-review-test", "kuwai: sweep review", cmd, cwd=target) == "unit"
    argv = calls[0][0]
    assert f"--working-directory={target}" in argv
    tail = argv[argv.index("--") + 1:]
    assert tail == cmd
    at = tail.index("sh")
    assert tail[at:at + 5] == ["sh", "-c", rs.REVIEW_SH, "sh", "/x/sweep"]
    assert tail[at + 5] == target


def test_the_sweep_fallback_is_detached_and_says_why(rs, monkeypatch, capsys):
    calls = []
    monkeypatch.setenv("KUWAI_SHELL_UNIT", "1")
    monkeypatch.setattr(rs.transient, "systemd_run", lambda env=None: None)
    monkeypatch.setattr(rs.transient, "detached", lambda cmd, cwd=None: calls.append((cmd, cwd)) or object())
    mode = rs.launch_detached("kuwai-sweep-refresh-test", "kuwai: sweep scan", ["/bin/true"], cwd="/tmp")
    assert mode == "detached" and calls == [(["/bin/true"], "/tmp")]
    err = capsys.readouterr().err
    assert "systemd-run is unavailable" in err and "detached process" in err and "shell restart" in err


def test_the_review_opens_in_your_terminal(rs):
    run = ["sh", "-c", rs.REVIEW_SH, "sh", "/x/sweep", "/p/app"]
    assert rs.open_cmd("", "/x/sweep", "/p/app") == [
        "kitty", "--single-instance", "--instance-group=local", "--title", "sweep", "--directory", "/p/app", *run]
    assert rs.open_cmd("/usr/bin/kitty", "/x/sweep", "/p/app")[0] == "kitty"
    assert rs.open_cmd("ghostty", "/x/sweep", "/p/app") == [
        "ghostty", "--working-directory=/p/app", "--title=sweep", "-e", *run]
    assert rs.open_cmd("kitty", "/x/sweep", "/p/app", full=True)[-3:] == ["/p/app", "--view", "full"]
    assert rs.open_cmd("foot", "/x/sweep", "/p/app") == ["foot", "--working-directory=/p/app", "--title=sweep", *run]
    assert rs.open_cmd("alacritty --class x", "/x/sweep", "/p/app") == ["alacritty", "--class", "x", "-e", *run]


@pytest.mark.parametrize("code,kept", [(0, False), (3, True)])
def test_the_window_stays_only_when_sweep_failed(rs, tmp_path, code, kept):
    import subprocess
    fake = tmp_path / "sweep"
    fake.write_text(f"#!/bin/sh\n[ \"$1\" = ui ] && [ \"$2\" = /p/app ] || exit 99\nexit {code}\n")
    fake.chmod(0o755)
    r = subprocess.run(["sh", "-c", rs.REVIEW_SH, "sh", str(fake), "/p/app"], input="\n",
                       capture_output=True, text=True, timeout=10)
    assert r.returncode == code
    assert ("Press Enter to close" in r.stdout) is kept


def test_open_needs_sweep_and_a_folder(rs, tmp_path, monkeypatch):
    spawned = []
    monkeypatch.setattr(rs.subprocess, "Popen", lambda cmd, **kw: spawned.append((cmd, kw["cwd"])))
    monkeypatch.setattr(rs, "find_sweep", lambda: None)
    assert rs.open_review(str(tmp_path)) == 1 and spawned == []
    monkeypatch.setattr(rs, "find_sweep", lambda: "/x/sweep")
    assert rs.open_review(str(tmp_path / "gone")) == 1 and spawned == []
    monkeypatch.setenv("KUWAI_TERMINAL", "foot")
    assert rs.main(["--open", str(tmp_path)]) == 0
    assert spawned[0][0][0] == "foot" and spawned[0][1] == str(tmp_path)


STATUS = {
    "reclaimableBytes": 7 * GB, "safeBytes": 2 * GB, "cautionBytes": 5 * GB, "protectedCount": 3,
    "idle": {"days": 30, "projects": 1, "bytes": 4 * GB},
    "kinds": [{"kind": f"k{i}", "bytes": GB, "count": 1} for i in range(6)],
    "projects": [{"name": "old", "path": "/p/old", "bytes": 4 * GB, "idleDays": 212}],
}


def test_sweeps_own_status_is_used_when_it_has_one(rs, tmp_path, monkeypatch):
    monkeypatch.setattr(rs, "find_sweep", lambda: "/usr/bin/sweep")
    monkeypatch.setattr(rs, "_run", lambda args: json.dumps(STATUS).encode() if args[0] == "status" else None)
    monkeypatch.setattr(rs, "scan", lambda root: pytest.fail("status answered; no scan needed"))
    p = tmp_path / "state" / "sweep-status.json"
    data = rs.refresh(str(tmp_path), p, now=NOW)
    assert (data["reclaimable"], data["safe"], data["caution"], data["protected"]) == (7 * GB, 2 * GB, 5 * GB, 3)
    assert data["idle"] == {"days": 30, "projects": 1, "bytes": 4 * GB}
    assert len(data["kinds"]) == 4
    assert data["projects"] == [{"name": "old", "path": "/p/old", "bytes": 4 * GB, "idleDays": 212}]
    no_path = {**STATUS, "projects": [{"name": "old", "bytes": 4 * GB, "idleDays": 212}]}
    assert rs.from_status(no_path)["projects"] == [{"name": "old", "bytes": 4 * GB, "idleDays": 212}]


def test_status_idle_kinds_are_kept_when_sweep_gives_them(rs):
    st = {**STATUS, "idle": {**STATUS["idle"], "kinds": [{"kind": f"k{i}", "bytes": GB, "count": 2} for i in range(6)]}}
    out = rs.from_status(st)
    assert len(out["idle"]["kinds"]) == 4 and out["idle"]["kinds"][0] == {"kind": "k0", "bytes": GB, "count": 2}
    assert "kinds" not in rs.from_status(STATUS)["idle"]


def test_an_older_sweep_without_status_falls_back_to_the_scan(rs, tmp_path, monkeypatch):
    monkeypatch.setattr(rs, "find_sweep", lambda: "/usr/bin/sweep")
    monkeypatch.setattr(rs, "_run", lambda args: None if args[0] == "status" else
                        json.dumps({"candidates": [cand("target", GB)]}).encode())
    p = tmp_path / "state" / "sweep-status.json"
    data = rs.refresh(str(tmp_path), p, now=NOW)
    assert data["reclaimable"] == GB and rs.read_cache(p)["root"] == str(tmp_path)


def test_a_status_that_is_not_a_summary_is_not_trusted(rs, tmp_path, monkeypatch):
    for junk in (b"not json", b"[]", b'{"reclaimableBytes":"lots"}', b'{"reclaimableBytes":1}'):
        monkeypatch.setattr(rs, "_run", lambda args, junk=junk: junk)
        assert rs.status(str(tmp_path)) is None


def test_waiting_for_the_review_blocks_until_the_window_closes(rs, tmp_path, monkeypatch):
    ran = []
    monkeypatch.setattr(rs.subprocess, "run", lambda cmd, **kw: ran.append((cmd, kw["cwd"])))
    monkeypatch.setattr(rs.subprocess, "Popen", lambda *a, **kw: pytest.fail("a waiting review is not left detached"))
    monkeypatch.setattr(rs, "find_sweep", lambda: "/x/sweep")
    monkeypatch.delenv("KUWAI_TERMINAL", raising=False)
    assert rs.main(["--open", str(tmp_path), "--wait"]) == 0
    assert "--wait-for-single-instance-window-close" in ran[0][0] and ran[0][1] == str(tmp_path)
    assert "--wait-for-single-instance-window-close" not in rs.open_cmd("", "/x/sweep", "/p/app")
    monkeypatch.setenv("KUWAI_TERMINAL", "foot")
    ran.clear()
    assert rs.main(["--open", str(tmp_path), "--wait"]) == 0
    assert ran[0][0][0] == "foot"


CLEANED = {"protocolVersion": "1", "deletedCount": 3, "failedCount": 0, "totalBytesFreed": 4 * GB, "interrupted": False,
           "trashMoves": [{"path": "/p/old/node_modules", "destination": "/p/old/.sweep-trash-x/node_modules"}]}


def test_clean_moves_aside_with_a_literal_argv_and_never_deletes(rs):
    name = "/p/old; rm -rf ~"
    assert rs.plan_argv("/x/sweep", name) == ["/x/sweep", "plan", name, "--idle", "30d", "--select", "safe", "--json"]
    assert rs.apply_argv("/x/sweep", name) == ["/x/sweep", "apply", "--plan", name, "--trash", "--yes", "--json"]


def test_clean_summary_reads_sweeps_pretty_json_into_one_line(rs):
    assert rs.clean_summary(json.dumps(CLEANED, indent=2).encode(), 0) == {
        "ok": True, "moved": 3, "failed": 0, "bytes": 4 * GB, "interrupted": False, "why": ""}
    part = dict(CLEANED, failedCount=1)
    assert rs.clean_summary(json.dumps(part), 1)["why"] == "failed"
    assert rs.clean_summary(json.dumps(dict(CLEANED, interrupted=True)), 0)["why"] == "interrupted"
    assert rs.clean_summary(b"error: over the size cap", 1) == {
        "ok": False, "moved": 0, "failed": 0, "bytes": 0, "interrupted": False, "why": "refused"}
    assert rs.clean_summary(json.dumps(dict(CLEANED, deletedCount="9", totalBytesFreed=True)), 0)["moved"] == 0


def test_clean_only_runs_inside_the_root(rs, tmp_path, monkeypatch, capsys):
    ran = []
    monkeypatch.setattr(rs, "find_sweep", lambda: "/x/sweep")
    monkeypatch.setattr(rs.shutil, "which", lambda name: None)

    class Done:
        returncode = 0
        stdout = json.dumps(CLEANED).encode()

    monkeypatch.setattr(rs.subprocess, "run", lambda cmd, **kw: ran.append((cmd, kw["cwd"])) or Done())
    root = tmp_path / "Projects"
    (root / "old").mkdir(parents=True)
    (tmp_path / "elsewhere").mkdir()
    (root / "link").symlink_to(tmp_path / "elsewhere")
    for bad in (str(root), str(tmp_path / "elsewhere"), str(root / "link"), str(root / "gone"), str(root / ".." / "elsewhere")):
        assert rs.clean(bad, str(root)) == 1
        assert json.loads(capsys.readouterr().out)["why"] == "outside"
    assert ran == []
    monkeypatch.setenv("KUWAI_SWEEP_ROOT", str(root))
    monkeypatch.setattr(rs, "busy_paths", lambda paths: set())
    assert rs.main(["--root", str(root), "--clean", str(root / "old")]) == 1
    assert json.loads(capsys.readouterr().out)["why"] == "stale"
    assert ran == []
    assert rs.main(["--root", str(root), "--clean", str(root / "old"), "--seen-at", str(int(time.time()*1000))]) == 1
    assert json.loads(capsys.readouterr().out)["why"] == "unverified"
    assert ran == [(rs.plan_argv("/x/sweep", str(root / "old")), str(root / "old"))]


def test_clean_without_sweep_says_so(rs, tmp_path, monkeypatch, capsys):
    monkeypatch.setattr(rs, "find_sweep", lambda: None)
    (tmp_path / "a").mkdir()
    assert rs.clean(str(tmp_path / "a"), str(tmp_path)) == 1
    assert json.loads(capsys.readouterr().out)["why"] == "missing"


def test_local_sweep_recovery_refuses_replacements_and_keeps_conflicts(rs, tmp_path, monkeypatch):
    import kuwai_recovery as recovery
    monkeypatch.setenv("KUWAI_SWEEP_ROOT", str(tmp_path))
    monkeypatch.setattr(recovery, "busy_paths", lambda paths: set())
    project = tmp_path / "sample"
    held = project / ".sweep-trash-1" / "node_modules"
    held.mkdir(parents=True)
    original = project / "node_modules"
    state = tmp_path / "state"
    recovery.record_moves(state, project, {"trashMoves": [
        {"path": str(original), "destination": str(held)},
        {"path": str(tmp_path / "outside"), "destination": str(held)},
    ]}, rs.write_cache)
    [(file, receipt)] = recovery.receipts(state)
    assert len(receipt["moves"]) == 1
    key = "sweep-" + file.stem
    original.mkdir()
    assert recovery.restore_moves(state, key, rs.write_cache)["notRestored"] == [str(original)]
    original.rmdir()
    assert recovery.restore_moves(state, key, rs.write_cache)["restored"] == [str(original)]
    assert original.exists() and not held.exists() and not list(recovery.receipts(state))


def test_worktrees_refs_and_busy_projects_do_not_run(rs, tmp_path, monkeypatch):
    monkeypatch.setattr(rs, "busy_paths", lambda paths: set())
    project = tmp_path / "fixture"
    project.mkdir()
    assert rs.protected_project(str(project / "refs" / "study"), str(tmp_path.parent))
    assert rs.protected_project(str(project / ".worktrees" / "feat"), str(tmp_path.parent))
    (project / ".git").write_text("gitdir: elsewhere")
    assert rs.protected_project(str(project), str(tmp_path.parent))
    monkeypatch.setattr(rs, "busy_paths", lambda paths: set(paths))
    assert rs.protected_project(str(tmp_path), str(tmp_path.parent))


def test_projects_with_downloads_vms_or_models_are_protected(rs, tmp_path, monkeypatch):
    monkeypatch.setattr(rs, "busy_paths", lambda paths: set())
    for name, fname in [("dl", "bundle.tar.gz.part"), ("vm", "lab.qcow2"), ("model", "weights.safetensors")]:
        proj = tmp_path / name
        proj.mkdir()
        assert not rs.protected_project(str(proj), str(tmp_path.parent))
        (proj / fname).write_bytes(b"x")
        assert rs.protected_project(str(proj), str(tmp_path.parent))


def identity(p):
    st = p.lstat()
    return {"platform": "unix", "device": str(st.st_dev), "inode": str(st.st_ino)}


def plan_for(project, now):
    candidate = project / "node_modules"
    candidate.mkdir(parents=True)
    return {
        "protocolVersion": "1", "targetDir": str(project), "targetIdentity": identity(project),
        "selectionPolicy": {"mode": "safe", "includeDangerous": False},
        "candidates": [{"id": "a", "riskTier": "safe", "isSymlink": False, "entryType": "directory",
                        "path": str(candidate), "identity": identity(candidate), "projectRoot": str(project),
                        "projectActiveMs": now - 31 * DAY}],
        "selectedCandidateIds": ["a"],
        "summary": {"selectedCount": 1, "candidateCount": 1, "riskCounts": {"safe": 1, "dangerous": 0, "blocked": 0}},
    }


@pytest.mark.parametrize("field,value,why", [
    ("riskTier", "caution", "unverified"), ("riskTier", "blocked", "unverified"),
    ("identity", None, "unverified"), ("isSymlink", True, "unverified"),
    ("path", "/tmp", "unverified"), ("projectRoot", "/", "unverified"),
    ("entryType", "file", "unverified"), ("projectActiveMs", NOW * 1000, "active"),
    ("projectActiveMs", None, "active"), ("projectActiveMs", True, "active"),
])
def test_reject_untrusted_selection(rs, tmp_path, field, value, why):
    plan = plan_for(tmp_path, NOW * 1000)
    plan["candidates"][0][field] = value
    assert rs.validate_plan(plan, str(tmp_path), NOW * 1000) == why


def test_plan_rechecks_selection_and_file_identity(rs, tmp_path):
    now = NOW * 1000
    p = plan_for(tmp_path, now)
    check = lambda data: rs.validate_plan(data, str(tmp_path), now)
    assert check(p) == ""
    assert check(dict(p, targetDir="/")) == "unverified"
    assert check(dict(p, targetIdentity={})) == "unverified"
    assert check(dict(p, protocolVersion="2")) == "unverified"
    assert check(dict(p, selectionPolicy={"mode": "safe", "includeDangerous": True})) == "unverified"
    assert check(dict(p, selectedCandidateIds=["b"])) == "unverified"
    assert check(dict(p, selectedCandidateIds=["a", "a"])) == "unverified"
    assert check(dict(p, summary=dict(p["summary"], skippedDirs=1))) == "partial"
    assert check(dict(p, partial=True)) == "partial"
    assert check(dict(p, selectedCandidateIds=[], summary=dict(p["summary"], selectedCount=0))) == "nothing"
    d = tmp_path / "node_modules"
    d.rename(tmp_path / "previous")
    d.mkdir()
    assert check(p) == "unverified"


def test_exact_plan_passed_privately_and_recorded(rs, tmp_path, monkeypatch, capsys):
    root = tmp_path / "worktrees" / "projects"
    project = root / "sample app; literal"
    now = int(time.time()*1000)
    plan = plan_for(project, now)
    plan["summary"]["riskCounts"].update(dangerous=1, blocked=2)
    data = json.dumps(plan, indent=2).encode()
    files = []
    calls = []
    def fake(cmd, cwd, timeout):
        assert cwd == str(project)
        calls.append(cmd[1])
        if cmd[1] == "plan":
            assert cmd == rs.plan_argv("sweep", str(project))
            return rs.subprocess.CompletedProcess(cmd, 0, data)
        path = Path(cmd[3])
        files.append(path)
        assert cmd == rs.apply_argv("sweep", path)
        assert path.read_bytes() == data
        assert stat.S_IMODE(path.stat().st_mode) == 0o600
        assert stat.S_IMODE(path.parent.stat().st_mode) == 0o700
        src = project / "node_modules"
        dest = project / ".sweep-trash-fixture" / src.name
        dest.parent.mkdir()
        src.rename(dest)
        result = {"deletedCount": 1, "failedCount": 0, "totalBytesFreed": 24, "interrupted": False,
                  "trashMoves": [{"path":str(src), "destination":str(dest)}]}
        return rs.subprocess.CompletedProcess(cmd, 0, json.dumps(result).encode())
    monkeypatch.setenv("KUWAI_SWEEP_ROOT", str(root))
    monkeypatch.setenv("XDG_STATE_HOME", str(tmp_path / "state"))
    monkeypatch.setattr(rs, "find_sweep", lambda: "sweep")
    monkeypatch.setattr(rs, "run_sweep", fake)
    monkeypatch.setattr(rs, "busy_paths", lambda paths:set())
    for timestamp in ("", "future", str(now+86400000), str(now-3600000)):
        assert rs.main(["--clean", str(project), "--seen-at", timestamp]) == 1
        assert json.loads(capsys.readouterr().out)["why"] == "stale"
    assert not calls
    assert rs.main(["--clean", str(project), "--seen-at", str(now)]) == 0
    result = json.loads(capsys.readouterr().out)
    assert result["moved"] == 1 and result["protected"] == 3 and result["project"] == str(project)
    assert calls == ["plan","apply"] and not files[0].exists()
    receipt, = (tmp_path / "state/kuwai/sweep-recovery").glob("*.json")
    assert json.loads(receipt.read_text())["project"] == str(project)


def test_recheck_before_apply_and_refuse_missing_receipt(rs, tmp_path, monkeypatch, capsys):
    root = tmp_path / "projects"
    project = root / "old"
    now = int(time.time()*1000)
    plan = plan_for(project, now)
    monkeypatch.setenv("KUWAI_SWEEP_ROOT", str(root))
    monkeypatch.setattr(rs, "find_sweep", lambda: "sweep")
    def fake(cmd, cwd, timeout):
        data = plan if cmd[1] == "plan" else CLEANED
        return rs.subprocess.CompletedProcess(cmd, 0, json.dumps(data).encode())
    monkeypatch.setattr(rs, "run_sweep", fake)
    for answers, reason in [([False,True],"busy"),([False,False],"receipt")]:
        monkeypatch.setattr(rs,"busy_paths",lambda ps: set(ps) if answers.pop(0) else set())
        assert rs.clean(str(project),str(root),now) == 1
        assert json.loads(capsys.readouterr().out)["why"] == reason


def test_protect_home_running_checkout_and_worktree_owner(rs, tmp_path, monkeypatch):
    monkeypatch.setattr(rs, "busy_paths", lambda ps:set())
    monkeypatch.setenv("HOME", str(tmp_path))
    project = tmp_path / "projects" / "sample"
    (project / ".git/worktrees/child").mkdir(parents=True)
    assert rs.protected_project(str(project), str(tmp_path / "projects"))
    assert rs.protected_project(str(tmp_path), str(tmp_path.parent))
    app = tmp_path / "app"
    app.mkdir()
    monkeypatch.setenv("KUWAI_ROOT", str(app))
    assert rs.protected_project(str(app), str(tmp_path))
