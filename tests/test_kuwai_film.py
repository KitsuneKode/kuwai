from __future__ import annotations

import json
import os
import stat
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
FILM = ROOT / "bin" / "kuwai-film"
VALID_EASINGS = {"linear", "ease_in_out", "cubic_out", "expo_out", "spring"}


def _make_stub(dirpath: Path, name: str, body: str) -> None:
    p = dirpath / name
    p.write_text("#!/usr/bin/env bash\n" + body + "\n")
    p.chmod(p.stat().st_mode | stat.S_IXUSR)


def test_kuwai_film_usage_exits_2() -> None:
    res = subprocess.run([str(FILM), "--help"], capture_output=True, text=True)
    assert res.returncode == 2
    assert "Usage: kuwai-film" in res.stdout


def test_kuwai_film_generates_valid_nv12_stage_and_invokes_dolly(tmp_path: Path) -> None:
    stub_bin = tmp_path / "bin"
    stub_bin.mkdir()
    dolly_log = tmp_path / "dolly.log"
    _make_stub(
        stub_bin,
        "ffmpeg",
        'out="${@: -1}"; mkdir -p "$(dirname "$out")"; printf "fake" > "$out"',
    )
    _make_stub(
        stub_bin,
        "dolly",
        f'printf "%s\\n" "$*" >> "{dolly_log}"; '
        'out=""; prev=""; for a in "$@"; do [ "$prev" = "--out" ] && out="$a"; prev="$a"; done; '
        '[ -n "$out" ] && printf "fake" > "$out"',
    )
    shot1 = tmp_path / "shot1.png"
    shot2 = tmp_path / "shot2.png"
    shot1.write_bytes(b"png1")
    shot2.write_bytes(b"png2")
    out_dir = tmp_path / "proj"

    env = {"PATH": f"{stub_bin}:/usr/bin:/bin", "HOME": str(tmp_path)}
    res = subprocess.run(
        [str(FILM), "--out", str(out_dir), "--preset", "rex", "--taps", "96", str(shot1), str(shot2)],
        env=env,
        capture_output=True,
        text=True,
    )
    assert res.returncode == 0, res.stderr
    assert res.stdout.strip() == str(out_dir / "out" / "film.mp4")

    stage = json.loads((out_dir / "stage.json").read_text())
    w, h = stage["meta"]["resolution"]
    assert w % 4 == 0 and h % 2 == 0
    assert len(stage["states"]) == 2
    assert all(kf["easing"] in VALID_EASINGS for kf in stage["keyframes"])
    assert "--taps 96" in dolly_log.read_text()
