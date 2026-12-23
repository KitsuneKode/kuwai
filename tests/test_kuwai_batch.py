"""kuwai batch: builds and agents in a low-weight scope of their own, options parsed, exit status kept."""
import os
import socket
import subprocess
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]
BIN = ROOT / "bin/kuwai-batch"


@pytest.fixture
def tools(tmp_path):
    bin_dir = tmp_path / "bin"
    bin_dir.mkdir()
    log = tmp_path / "calls"
    (bin_dir / "systemd-run").write_text(
        f"#!/bin/sh\nfor a in \"$@\"; do printf '%s\\n' \"$a\"; done > {log}.run\n"
        "while [ \"$1\" != -- ]; do shift; done; shift; exec \"$@\"\n")
    (bin_dir / "nice").write_text(f"#!/bin/sh\necho \"nice $*\" >> {log}\nshift 2; exec \"$@\"\n")
    (bin_dir / "ionice").write_text(f"#!/bin/sh\necho \"ionice $*\" >> {log}\nshift 5; exec \"$@\"\n")
    for b in ("systemd-run", "nice", "ionice"):
        (bin_dir / b).chmod(0o755)
    rt = tmp_path / "rt"
    rt.mkdir()
    sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    prev = os.getcwd()
    os.chdir(rt)
    sock.bind("bus")
    os.chdir(prev)
    env = {"PATH": f"{bin_dir}:/usr/bin:/bin", "HOME": str(tmp_path), "XDG_RUNTIME_DIR": str(rt),
           "DBUS_SESSION_BUS_ADDRESS": f"unix:path={rt}/bus"}
    yield env, log
    sock.close()


def run(env, *args):
    return subprocess.run([str(BIN), *args], env=env, capture_output=True, text=True, timeout=30)


def test_the_command_runs_in_the_batch_slice_at_weight_20_and_keeps_its_exit_status(tools):
    env, log = tools
    out = run(env, "--", "sh", "-c", "exit 7", "x; rm -rf /")
    assert out.returncode == 7
    args = Path(f"{log}.run").read_text().splitlines()
    assert "--slice=app-batch.slice" in args and "--property=CPUWeight=20" in args and "--property=IOWeight=20" in args
    assert args[args.index("--") + 1:] == ["sh", "-c", "exit 7", "x; rm -rf /"], "every argument reaches the command as it was, -- not among them"


def test_weight_can_be_chosen_and_nonsense_is_refused(tools):
    env, log = tools
    assert run(env, "--weight", "5", "true").returncode == 0
    assert "--property=CPUWeight=5" in Path(f"{log}.run").read_text().splitlines()
    for bad in (["--weight", "0", "true"], ["--weight", "x", "true"], ["--weight", "20000", "true"], [], ["--bogus", "true"]):
        out = run(env, *bad)
        assert out.returncode == 2 and "usage: kuwai batch" in out.stderr, bad


def test_without_a_session_bus_it_still_runs_the_command_niced(tools):
    env, log = tools
    env = dict(env, DBUS_SESSION_BUS_ADDRESS="unix:path=/nonexistent", XDG_RUNTIME_DIR="/nonexistent")
    out = run(env, "sh", "-c", "exit 3")
    assert out.returncode == 3
    assert "nice -n 10 ionice -c 2 -n 7 -- sh -c exit 3" in log.read_text()
    assert "nice 10" in out.stderr
    assert not Path(f"{log}.run").exists()


def test_kuwai_dispatches_batch_and_perf():
    text = (ROOT / "bin/kuwai").read_text()
    assert 'batch) shift; exec "$HERE/kuwai-batch" "$@" ;;' in text
    assert 'perf) shift; exec "$HERE/kuwai-perf" "$@" ;;' in text


def test_ecores_pins_to_cpu_atom_when_present(tools, tmp_path):
    env, log = tools
    bin_dir = Path(env["PATH"].split(":")[0])
    (bin_dir / "taskset").write_text(f"#!/bin/sh\necho \"taskset $*\" >> {log}.ts\nshift 2; exec \"$@\"\n")
    (bin_dir / "taskset").chmod(0o755)
    sysfs = tmp_path / "sys"
    (sysfs / "devices/cpu_atom").mkdir(parents=True)
    (sysfs / "devices/cpu_atom/cpus").write_text("12-15\n")
    out = run(dict(env, KUWAI_SYS=str(sysfs)), "--ecores", "--", "true")
    assert out.returncode == 0
    assert Path(f"{log}.ts").read_text().strip() == "taskset -c 12-15 true"
