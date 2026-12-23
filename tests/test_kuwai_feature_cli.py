"""`kuwai feature` knows every switch hypr/kuwai/features.lua has, and what each is by default."""
import re
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def feature(tmp_path, *args):
    env = {"HOME": str(tmp_path), "PATH": "/usr/bin:/bin", "XDG_STATE_HOME": str(tmp_path / "state"), "LANG": "C.UTF-8",
           "XDG_RUNTIME_DIR": str(tmp_path)}
    return subprocess.run([str(ROOT / "bin/kuwai"), "feature", *args], env=env, capture_output=True, text=True, timeout=30)


def test_every_feature_is_listed_with_its_own_default(tmp_path):
    source = (ROOT / "hypr/kuwai/features.lua").read_text()
    table = source[source.index("defaults = {"):source.index("describe = {")]
    real = dict(re.findall(r"(\w+) = (true|false)", table)) | dict(re.findall(r"F\.defaults\.(\w+) = (true|false)", source))
    listed = dict(line.split(None, 1) for line in feature(tmp_path).stdout.splitlines())
    assert {k: v.strip() for k, v in listed.items()} == {k: ("on" if v == "true" else "off") + " (default)" for k, v in real.items()}
    assert "auto_display" in listed and "input_method" in listed


def test_a_feature_can_be_switched_and_an_unknown_one_is_refused(tmp_path):
    assert feature(tmp_path, "auto_display", "off").returncode == 0
    assert re.search(r"^  auto_display +off *$", feature(tmp_path).stdout, re.M)
    wrong = feature(tmp_path, "auto_displa", "on")
    assert wrong.returncode == 2 and "auto_display" in wrong.stderr
