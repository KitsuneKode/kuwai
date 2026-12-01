"""kuwai batch: builds and agents in a low-weight scope of their own, exit status kept."""
import os
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
BIN = ROOT / "bin/kuwai-batch"


def fake_tools(tmp_path, *, manager=True):
    bin_dir = tmp_path / "bin"
    bin_dir.mkdir()
    log = tmp_path / "calls"
    (bin_dir / "systemctl").write_text(f"#!/bin/sh\necho \"systemctl $*\" >> {log}\nexit {0 if manager else 1}\n")
    (bin_dir / "systemd-run").write_text(
        f"#!/bin/sh\nfor a in \"$@\"; do printf '%s\\n' \"$a\"; done > {log}.run\n"
        "while [ \"$1\" != -- ]; do shift; done; shift; exec \"$@\"\n")
    (bin_dir / "nice").write_text(f"#!/bin/sh\necho \"nice $*\" >> {log}\nshift 3; exec \"$@\"\n")
    for b in ("systemctl", "systemd-run", "nice"):
        (bin_dir / b).chmod(0o755)
    env = {"PATH": f"{bin_dir}:/usr/bin:/bin", "HOME": str(tmp_path)}
    return env, log


def test_the_command_runs_in_an_app_scope_at_weight_20_and_keeps_its_exit_status(tmp_path):
    env, log = fake_tools(tmp_path)
    out = subprocess.run([str(BIN), "--", "sh", "-c", "exit 7", "x; rm -rf /"], env=env, capture_output=True, text=True, timeout=30)
    assert out.returncode == 7
    args = Path(f"{log}.run").read_text().splitlines()
    assert args[:5] == ["--user", "--scope", "--quiet", "--collect", "--slice=app.slice"]
    assert "CPUWeight=20" in args and args[args.index("CPUWeight=20") - 1] == "-p"
    assert args[args.index("--") + 1:] == ["sh", "-c", "exit 7", "x; rm -rf /"], "every argument reaches the command as it was"


def test_weight_can_be_chosen_and_nonsense_is_refused(tmp_path):
    env, log = fake_tools(tmp_path)
    assert subprocess.run([str(BIN), "--weight", "5", "true"], env=env, timeout=30).returncode == 0
    assert "CPUWeight=5" in Path(f"{log}.run").read_text().splitlines()
    for bad in (["--weight", "0", "true"], ["--weight", "x", "true"], ["--weight", "20000", "true"], [], ["--bogus", "true"]):
        out = subprocess.run([str(BIN), *bad], env=env, capture_output=True, text=True, timeout=30)
        assert out.returncode == 2 and "usage: kuwai batch" in out.stderr, bad


def test_without_a_user_manager_it_still_runs_the_command_niced(tmp_path):
    env, log = fake_tools(tmp_path, manager=False)
    out = subprocess.run([str(BIN), "sh", "-c", "exit 3"], env=env, capture_output=True, text=True, timeout=30)
    assert out.returncode == 3
    assert "nice -n 10 -- sh -c exit 3" in log.read_text()
    assert "nice 10" in out.stderr
    assert not Path(f"{log}.run").exists()


def test_kuwai_dispatches_batch_and_perf():
    text = (ROOT / "bin/kuwai").read_text()
    assert 'batch) shift; exec "$HERE/kuwai-batch" "$@" ;;' in text
    assert 'perf) shift; exec "$HERE/kuwai-perf" "$@" ;;' in text
