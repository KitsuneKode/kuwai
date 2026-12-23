import json
from pathlib import Path
import stat
import subprocess
import sys

import pytest

ROOT = Path(__file__).resolve().parents[1]


@pytest.fixture
def run(tmp_path):
    def go(*args, home="a"):
        h = tmp_path / home
        h.mkdir(exist_ok=True)
        r = subprocess.run([sys.executable, str(ROOT / "bin/kuwai-settings"), *map(str, args)], capture_output=True, text=True, timeout=20,
                           env={"PATH": "/usr/bin", "HOME": str(h), "KUWAI_NO_GREETER_SYNC": "1"})
        return r.returncode, (json.loads(r.stdout) if r.returncode == 0 else r.stderr)
    return go


def state(tmp_path, home, text):
    p = tmp_path / home / ".local/state/kuwai/state"
    p.parent.mkdir(parents=True, exist_ok=True)
    p.write_text(text)
    return p


def test_one_file_carries_everything_to_another_computer(run, tmp_path):
    run("set", "hoverDelay", "0")
    run("set", "lockFaceLook", '["quiet:size=xl"]')
    state(tmp_path, "a", "feature.desktops=on\nptr.natural=on\nkb_layout=us,de\nplace.secret-app=1 2 3\nssh_agent=gcr\n")
    out = tmp_path / "mine.json"
    code, said = run("export", out)
    assert code == 0 and said["settings"] == 2 and said["session"] == 3
    assert "secret-app" not in out.read_text() and stat.S_IMODE(out.stat().st_mode) == 0o600
    there = state(tmp_path, "b", "place.other=5\nkb_layout=us\n")
    assert run("import", out, "--dry-run", home="b")[1] == {"changes": 2, "later": 3, "skipped": 0}
    assert not (tmp_path / "b/.config/kuwai/settings.json").exists()
    assert run("import", out, home="b")[1]["changes"] == 2
    assert run("get", "hoverDelay", home="b")[1] == 0
    assert there.read_text() == "feature.desktops=on\nkb_layout=us,de\nplace.other=5\nptr.natural=on\n"
    assert run("import", out, home="b")[1] == {"changes": 0, "later": 0, "skipped": 0}


def test_what_was_there_is_kept_and_can_be_brought_back(run, tmp_path):
    run("export", tmp_path / "plain.json", home="b")
    run("set", "hoverDelay", "400")
    before = run("import", tmp_path / "plain.json")[1]["before"]
    assert run("get", "hoverDelay")[1] != 400
    run("import", before)
    assert run("get", "hoverDelay")[1] == 400


@pytest.mark.parametrize("text", ["", "{", "[]", '{"hoverDelay":0}', '{"kind":"kuwai-settings","version":99,"settings":{}}', '{"kind":"kuwai-settings","version":1,"settings":[]}'])
def test_another_file_changes_nothing(run, tmp_path, text):
    run("set", "hoverDelay", "0")
    kept = (tmp_path / "a/.config/kuwai/settings.json").read_bytes()
    (tmp_path / "x.json").write_text(text)
    code, said = run("import", tmp_path / "x.json")
    assert code == 1 and said
    assert (tmp_path / "a/.config/kuwai/settings.json").read_bytes() == kept


def test_bad_values_are_left_out_and_counted(run, tmp_path):
    (tmp_path / "x.json").write_text(json.dumps({"kind": "kuwai-settings", "version": 1, "settings": {"hoverDelay": 0, "clock24": "yes", "nonsense": 1},
                                                 "session": {"feature.desktops": "on", "ptr.natural": "$(reboot)", "mode\nx": "y"}}))
    assert run("import", tmp_path / "x.json")[1]["skipped"] == 4
    assert run("get", "clock24")[1] is True


def test_an_export_without_a_name_is_found_again_on_the_same_or_another_computer(run, tmp_path):
    run("set", "hoverDelay", "0")
    (tmp_path / "a/.config").mkdir(exist_ok=True)
    (tmp_path / "a/.config/user-dirs.dirs").write_text('XDG_DOCUMENTS_DIR="$HOME/Papers"\n')
    path = Path(run("export")[1]["path"])
    assert path.parent == tmp_path / "a/Papers"
    (path.parent / "kuwai-settings-broken.json").write_text("{")
    assert [f["path"] for f in run("files")[1]] == [str(path)]
