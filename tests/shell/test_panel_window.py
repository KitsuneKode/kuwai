from pathlib import Path
import subprocess

import pytest

ROOT = Path(__file__).resolve().parents[2]


@pytest.mark.parametrize("args,want", [
    (["settings", "--window", "lock"], "window settings lock"),
    (["settings", "lock"], "settings lock"),
    (["agents", "--window"], "window agents"),
])
def test_panel_command(tmp_path, args, want):
    mock = tmp_path / "qs"
    mock.write_text('#!/bin/sh\nif [ "$4" = call ]; then shift 4; echo "$@"; fi\n')
    mock.chmod(0o755)
    env = {"HOME": str(tmp_path), "PATH": f"{tmp_path}:/usr/bin", "TMPDIR": str(tmp_path)}
    run = subprocess.run([ROOT / "bin/kuwai", *args], env=env, text=True, capture_output=True)
    assert run.returncode == 0, run.stderr
    assert run.stdout.strip() == "island " + want
