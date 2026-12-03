"""bin/kuwai-power-watch: the firmware profile once, then each change, and a quiet exit."""
import os
import select
import signal
import subprocess
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
BIN = ROOT / "bin" / "kuwai-power-watch"


def env():
    return {"PATH": os.environ["PATH"], "LANG": "C.UTF-8"}


def line(proc, within=6.0):
    ready, _, _ = select.select([proc.stdout], [], [], within)
    assert ready, "no line from kuwai-power-watch"
    return proc.stdout.readline().strip()


def test_prints_the_profile_then_each_change_and_stops_on_sigterm(tmp_path):
    profile = tmp_path / "platform_profile"
    profile.write_text("balanced\n")
    proc = subprocess.Popen([str(BIN), str(profile)], env=env(), stdout=subprocess.PIPE, text=True)
    try:
        assert line(proc) == "balanced"
        profile.write_text("max-power\n")
        assert line(proc) == "max-power"
        profile.write_text("custom\n")
        assert line(proc) == "custom"
        proc.send_signal(signal.SIGTERM)
        assert proc.wait(timeout=5) == 0
    finally:
        proc.kill()


def test_the_path_can_come_from_the_environment(tmp_path):
    profile = tmp_path / "pp"
    profile.write_text("low-power\n")
    proc = subprocess.Popen([str(BIN)], env={**env(), "KUWAI_PLATFORM_PROFILE": str(profile)}, stdout=subprocess.PIPE, text=True)
    try:
        assert line(proc) == "low-power"
    finally:
        proc.kill()
        proc.wait()


def test_a_missing_file_exits_without_output(tmp_path):
    done = subprocess.run([str(BIN), str(tmp_path / "absent")], env=env(), capture_output=True, text=True, timeout=5)
    assert done.returncode == 1
    assert done.stdout == "" and done.stderr == ""


def test_a_reader_that_goes_away_ends_it_quietly(tmp_path):
    profile = tmp_path / "platform_profile"
    profile.write_text("performance\n")
    proc = subprocess.Popen([str(BIN), str(profile)], env=env(), stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
    assert line(proc) == "performance"
    proc.stdout.close()
    profile.write_text("balanced\n")
    assert proc.wait(timeout=8) == 0
    assert proc.stderr.read() == ""


def test_it_sleeps_between_changes(tmp_path):
    profile = tmp_path / "platform_profile"
    profile.write_text("balanced\n")
    proc = subprocess.Popen([str(BIN), str(profile)], env=env(), stdout=subprocess.PIPE, text=True)
    try:
        assert line(proc) == "balanced"
        time.sleep(1.5)
        fields = Path(f"/proc/{proc.pid}/stat").read_text().rsplit(")", 1)[1].split()
        ticks = int(fields[11]) + int(fields[12])
        assert ticks < os.sysconf("SC_CLK_TCK") // 2
    finally:
        proc.kill()
        proc.wait()
