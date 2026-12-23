"""lib/kuwai_computers.py on its own: reading the SSH config, what counts as finished, and the live file."""
import json
import os
import subprocess
import sys
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "lib"))
import kuwai_computers as computers  # noqa: E402
import kuwai_computers_send as sending  # noqa: E402

CONFIG = """
Include more/*.conf
Host *
  User everyone
Host box "my box" -oProxyCommand=evil
  HostName=box.example
  Port 2200
  IdentityFile ~/.ssh/secret_key
Host *.lab !skip.lab
  User lab
Host a.lab skip.lab
  HostName %h.example
Host far
  ProxyJump me@gate:22,inner
Host odd
  ProxyCommand nc %h %p
Host github.com work-git
  HostName github.com
Host forge
  HostName codeberg.org
Match exec "touch /tmp/never"
  HostName wrong.example
  Host-like nothing
Host last
  Port notaport
"""


@pytest.fixture
def home(tmp_path, monkeypatch):
    monkeypatch.setenv("HOME", str(tmp_path))
    monkeypatch.setenv("XDG_STATE_HOME", str(tmp_path / "state"))
    monkeypatch.setenv("XDG_RUNTIME_DIR", str(tmp_path / "run"))
    (tmp_path / "run").mkdir(mode=0o700)
    (tmp_path / ".ssh/more").mkdir(parents=True)
    (tmp_path / ".ssh/config").write_text(CONFIG)
    (tmp_path / ".ssh/more/one.conf").write_text("Host nas\n  HostName 10.0.0.2\n  User first\nInclude ~/.ssh/config\n")
    return tmp_path


def test_the_config_is_read_as_ssh_reads_it(home):
    got = {c["name"]: c for c in computers.computers()}
    assert list(got) == ["nas", "box", "a.lab", "skip.lab", "far", "odd", "last"]
    assert got["nas"] == {"name": "nas", "host": "10.0.0.2", "user": "first", "via": "", "port": 22}
    assert got["box"]["host"] == "box.example" and got["box"]["port"] == 2200 and got["box"]["user"] == "everyone"
    assert got["a.lab"]["host"] == "a.lab.example"
    assert got["far"]["via"] == "inner" and got["odd"]["via"] == "a proxy"
    assert got["last"] == {"name": "last", "host": "last", "user": "everyone", "via": "", "port": 22}
    assert "secret_key" not in json.dumps(computers.listing())


def test_no_config_is_no_computers(home):
    (home / ".ssh/config").unlink()
    assert computers.computers() == []


def test_only_names_from_the_config_are_ever_connected_to(home):
    for bad in ("nowhere", "-oProxyCommand=evil", "box; id"):
        with pytest.raises(LookupError):
            computers.find(bad)
    with pytest.raises(ValueError):
        computers.through("-oProxyCommand=evil")
    argv = computers.through("box", remote=("true",))
    assert argv[-3:] == ["--", "box", "true"]


def test_hiding_leaves_the_ssh_config_alone(home):
    before = (home / ".ssh/config").read_bytes()
    computers.set_hidden("box", True)
    assert [r["name"] for r in computers.listing() if r["hidden"]] == ["box"]
    computers.set_hidden("box", False)
    assert not computers.hidden() and (home / ".ssh/config").read_bytes() == before
    assert computers.prefs_path().stat().st_mode & 0o777 == 0o600


def test_a_computer_behind_another_is_not_knocked_on(home):
    assert computers.answers(next(c for c in computers.computers() if c["name"] == "far")) is None


def feed(panes, at, *fields, pane="%0"):
    return panes.feed(f"%subscription-changed kuwai $0 @0 0 {pane} : {'|'.join(fields)}", at)[0]


def test_finished_without_shell_marks():
    p = computers.Panes()
    assert feed(p, 0, "0", "", "", "", "", "bash") is None
    assert feed(p, 1, "0", "", "", "", "", "make") is None
    assert p.row(2)["command"] is None and p.next_look(2) == 4
    assert p.row(6) == {"command": "make", "since": 1000, "more": None}
    assert feed(p, 9, "0", "", "", "", "", "cc") is None
    assert feed(p, 61, "0", "", "", "", "", "bash") == {"kind": "done", "command": "make", "status": None, "seconds": 60}
    assert p.row(61)["command"] is None


def test_finished_with_shell_marks_has_the_exit_code_and_the_far_clock():
    p = computers.Panes()
    feed(p, 0, "0", "0", "100", "101", "", "zsh")
    assert feed(p, 1, "1", "0", "500", "101", "", "zsh") is None
    feed(p, 2, "1", "0", "500", "101", "", "cargo")
    assert feed(p, 9, "0", "101", "500", "590", "", "zsh") == {"kind": "done", "command": "cargo", "status": 101, "seconds": 90}


def test_a_bell_from_a_running_command_needs_you_and_an_editor_never_does():
    p = computers.Panes()
    feed(p, 0, "0", "", "", "", "3", "claude")
    assert feed(p, 5, "0", "", "", "", "4", "claude") == {"kind": "needs", "command": "claude"}
    assert feed(p, 6, "0", "", "", "", "5", "bash")["kind"] == "done"
    assert feed(p, 7, "0", "", "", "", "6", "bash") is None
    assert feed(p, 8, "0", "", "", "", "6", "vim") is None
    assert feed(p, 9, "0", "", "", "", "7", "vim") is None
    assert feed(p, 99, "0", "", "", "", "7", "bash") is None


def test_a_closed_pane_stops_counting_without_being_called_finished():
    p = computers.Panes()
    feed(p, 0, "0", "", "", "", "", "make", pane="%1")
    feed(p, 0, "0", "", "", "", "", "sleep", pane="%2")
    assert p.feed("%window-close @1", 5) == (None, True)
    for line in ("%begin 1 2 1", "kuwai-pane %2", "%end 1 2 1"):
        assert p.feed(line, 6) == (None, False)
    assert [b.label for b in p.busy()] == ["sleep"]


def test_another_computer_cannot_fill_memory_with_made_up_terminals():
    p = computers.Panes()
    for n in range(computers.PANES_MAX + 40):
        p.feed(f"%subscription-changed kuwai $0 @0 0 %{n} : 1||||0|make", 1.0)
    assert len(p.all) == computers.PANES_MAX


def test_what_the_far_side_says_is_cleaned():
    p = computers.Panes()
    feed(p, 0, "0", "", "", "", "", "ma\x1b[31mke\u202e" + "x" * 200)
    label = p.busy()[0].label
    assert len(label) == 40 and "\x1b" not in label and "\u202e" not in label
    assert p.feed("%subscription-changed kuwai nonsense", 1) == (None, False)
    assert feed(p, 1, "too", "few") is None


def test_the_live_file_drops_rows_nothing_stands_behind(home):
    computers.change("box", window=computers.me(), pids=[1], link="on")
    assert computers.live()["computers"]["box"]["link"] == "on"
    assert computers.live_path().stat().st_mode & 0o777 == 0o600
    gone = subprocess.Popen(["true"])
    gone.wait()
    computers.change("box", window=[gone.pid, "1"], event={"kind": "done", "command": "make", "status": 0, "seconds": 9})
    assert computers.live()["computers"] == {} and computers.live()["events"][0]["name"] == "box"
    for _ in range(computers.EVENTS_KEPT + 5):
        computers.change(event={"kind": "needs", "command": "x"})
    assert len(computers.live()["events"]) == computers.EVENTS_KEPT


def test_a_zombie_is_not_alive():
    child = os.fork()
    if child == 0:
        os._exit(0)
    while Path(f"/proc/{child}/stat").read_text().rpartition(")")[2].split()[0] != "Z":
        pass
    assert computers.started_at(child) == ""
    os.waitpid(child, 0)


def test_reasons():
    for said, word in (("Permission denied (publickey).", "signin"), ("Host key verification failed.", "identity"),
                       ("ssh: connect to host x port 22: Connection refused", "reach"), ("tar: a: Cannot write: No space left on device", "space"),
                       ("tar: not found", "failed")):
        assert computers.reason(said) == word


def test_what_can_be_sent(tmp_path):
    a, b = tmp_path / "a", tmp_path / "b"
    for d in (a, b):
        d.mkdir()
        (d / "same.txt").write_text(d.name)
    (tmp_path / "link").symlink_to(a / "same.txt")
    os.mkfifo(tmp_path / "pipe")
    entries, total = sending.gather([str(a / "same.txt"), str(b / "same.txt")])
    assert [n for _, n, _ in entries] == ["same.txt", "same (2).txt"] and total == 2
    for bad in ([str(tmp_path / "link")], [str(tmp_path / "pipe")], [str(tmp_path / "none")], [], [str(a)] * 21):
        with pytest.raises(sending.Refused):
            sending.gather(bad)


def test_the_far_script_is_plain_sh():
    assert subprocess.run(["sh", "-n", "-c", sending.RECEIVE]).returncode == 0
    assert "'" not in sending.RECEIVE
