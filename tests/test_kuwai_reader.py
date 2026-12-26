"""bin/kuwai-reader: the switch for the screen reader, with every program it calls faked."""
import subprocess
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]
FAKES = {
    "systemctl": 'echo "systemctl $*" >> "$LOG"\ncase "$*" in *is-active*) [ -e "$RUN/up" ];; *"enable --now"*) [ -e "$RUN/broken" ] && exit 1; touch "$RUN/up";; *"disable --now"*) rm -f "$RUN/up";; esac',
    "pgrep": '[ -e "$RUN/byhand" ]',
    "pkill": 'echo "pkill $*" >> "$LOG"\nrm -f "$RUN/byhand"',
    "notify-send": 'echo "note $*" >> "$LOG"',
}


@pytest.fixture
def desk(tmp_path):
    bins = tmp_path / "bin"
    bins.mkdir()
    for name, body in FAKES.items():
        (bins / name).write_text(f"#!/bin/bash\n{body}\n")
        (bins / name).chmod(0o755)
    for name in ("bash", "env", "cat", "touch", "rm"):
        (bins / name).symlink_to(f"/usr/bin/{name}")

    class Desk:
        log = tmp_path / "log"

        def orca(self):
            (bins / "orca").write_text("#!/bin/bash\n")
            (bins / "orca").chmod(0o755)

        def mark(self, name):
            (tmp_path / name).touch()

        def __call__(self, *args):
            got = subprocess.run(["/usr/bin/bash", str(ROOT / "bin/kuwai-reader"), *args], capture_output=True, text=True,
                                 env={"PATH": str(bins), "LOG": str(self.log), "RUN": str(tmp_path)})
            return got.returncode, got.stdout.strip(), got.stderr

        def did(self):
            return self.log.read_text() if self.log.exists() else ""
    return Desk()


def test_it_starts_now_and_at_every_login_and_stops_the_same_way(desk):
    desk.orca()
    assert desk("state") == (0, "off", "")
    assert desk("toggle")[0] == 0
    assert "enable --now orca.service" in desk.did()
    assert desk()[1] == "on"
    assert desk("toggle")[0] == 0
    assert "disable --now orca.service" in desk.did()
    assert desk("state")[1] == "off"


def test_one_started_by_hand_counts_and_stops_too(desk):
    desk.orca()
    desk.mark("byhand")
    assert desk("state")[1] == "on"
    desk("off")
    assert "pkill" in desk.did()
    assert desk("state")[1] == "off"


def test_without_orca_it_says_what_to_install(desk):
    assert desk("state")[1] == "missing"
    code, _, said = desk("on")
    assert code == 3 and "Install orca and espeak-ng" in said
    assert "note" not in desk.did()
    assert desk("toggle", "--notify")[0] == 3
    assert "note -a kuwai" in desk.did() and "enable" not in desk.did()


def test_a_failed_start_is_not_silent(desk):
    desk.orca()
    desk.mark("broken")
    code, _, said = desk("on", "--notify")
    assert code == 1 and "didn't start" in said and "note" in desk.did()


def test_an_unknown_word_changes_nothing(desk):
    desk.orca()
    assert desk("louder")[0] == 2
    assert desk.did() == ""
