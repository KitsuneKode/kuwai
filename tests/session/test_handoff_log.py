"""The login's handoff phases outlive a full journal: kept, bounded, in the user's state folder."""
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


def log(tmp_path, *args):
    env = {"PATH": "/usr/bin:/bin", "HOME": str(tmp_path), "XDG_STATE_HOME": str(tmp_path / "state")}
    return subprocess.run([ROOT / "bin/kuwai-handoff-log", *args], env=env, capture_output=True, text=True, timeout=5)


def test_each_phase_is_kept_with_the_boot_and_the_id(tmp_path):
    assert log(tmp_path, "h-42", "hyprland-start-hook").returncode == 0
    assert log(tmp_path, "h-42", "shell-loaded").returncode == 0
    lines = (tmp_path / "state/kuwai/handoff.log").read_text().splitlines()
    assert [l.split()[2:] for l in lines] == [["h-42", "hyprland-start-hook"], ["h-42", "shell-loaded"]]
    assert all(l.split()[1].startswith("boot=") for l in lines)


def test_the_log_keeps_the_last_300_and_only_plain_words(tmp_path):
    for n in range(305):
        log(tmp_path, f"id{n}", "phase")
    log(tmp_path, "x; rm -rf ~\n$(id)", "shell-loaded")
    lines = (tmp_path / "state/kuwai/handoff.log").read_text().splitlines()
    assert len(lines) == 300
    assert lines[-1].split()[2:] == ["xrm-rfid", "shell-loaded"]
    assert not list((tmp_path / "state/kuwai").glob(".handoff.??????"))


def test_the_session_records_its_phases():
    assert '"/kuwai-handoff-log"' in (ROOT / "hypr/kuwai/startup.lua").read_text()
    shell = (ROOT / "bin/kuwai-shell").read_text()
    assert "kuwai-handoff-log\" \"${KUWAI_HANDOFF_ID:-unknown}\" shell-loaded" in shell
