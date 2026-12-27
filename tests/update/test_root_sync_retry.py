import importlib.machinery
import importlib.util
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


def helper():
    loader = importlib.machinery.SourceFileLoader("kuwai_update_root_retry", str(ROOT / "bin/kuwai-update-root"))
    spec = importlib.util.spec_from_loader(loader.name, loader)
    mod = importlib.util.module_from_spec(spec)
    loader.exec_module(mod)
    return mod


def staged(ur, tmp_path, monkeypatch, codes):
    db = tmp_path / "db"
    (db / "sync").mkdir(parents=True)
    (db / "local").mkdir()
    (db / "sync" / "core.db").write_bytes(b"old")
    stage = tmp_path / "stage"
    stage.mkdir()
    calls, said, slept = [], [], []
    monkeypatch.setattr(ur, "DBPATH", str(db))
    monkeypatch.setattr(ur, "ROOT_UID", db.stat().st_uid)
    monkeypatch.setattr(ur, "staging_dir", lambda: str(stage))
    monkeypatch.setattr(ur, "pacman", lambda args, conf=None: calls.append(args) or codes[len(calls) - 1])
    monkeypatch.setattr(ur, "say", lambda **m: said.append(m))
    monkeypatch.setattr(ur.time, "sleep", slept.append)
    d, rc = ur.staged_sync()
    return d, rc, calls, said, slept, stage


def test_a_mirror_blip_is_retried_on_the_copy(tmp_path, monkeypatch):
    ur = helper()
    d, rc, calls, said, slept, stage = staged(ur, tmp_path, monkeypatch, [1, 1, 0])
    assert rc == 0 and d == str(stage)
    assert len(calls) == 3 and all("--dbpath" in c and str(stage) in c for c in calls)
    assert slept == list(ur.SYNC_RETRY_S)
    assert len(said) == 2 and "nothing has changed" in said[0]["log"]


def test_a_sync_that_keeps_failing_gives_up_after_three_tries(tmp_path, monkeypatch):
    ur = helper()
    _, rc, calls, _, slept, _ = staged(ur, tmp_path, monkeypatch, [1, 1, 1])
    assert rc == 1 and len(calls) == 3 and len(slept) == 2


def test_a_good_sync_runs_once(tmp_path, monkeypatch):
    ur = helper()
    _, rc, calls, said, slept, _ = staged(ur, tmp_path, monkeypatch, [0])
    assert rc == 0 and len(calls) == 1 and not said and not slept
