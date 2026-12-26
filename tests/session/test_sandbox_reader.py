import importlib.util
import json
import socket
import sys
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "lib"))
import kuwai_sandbox_reader as reader  # noqa: E402
import kuwai_sandbox_reader_journeys as journeys  # noqa: E402

spec = importlib.util.spec_from_file_location("reader_fetch", ROOT / "tests/reader/fetch.py")
fetch = importlib.util.module_from_spec(spec)
spec.loader.exec_module(fetch)


class Clock:
    now = 100.0

    def __call__(self):
        return self.now


def lines(folder, kind="say"):
    return [x[kind] for x in reader.heard(folder) if kind in x]


def test_the_voice_writes_what_is_spoken(tmp_path):
    reader.Voice(tmp_path, Clock()).serve()
    with socket.socket(socket.AF_UNIX) as s:
        s.settimeout(5)
        s.connect(str(tmp_path / reader.SOCKET))
        f = s.makefile("rwb")

        def ask(*sent):
            f.write("".join(x + "\r\n" for x in sent).encode())
            f.flush()
            got = [f.readline().decode().strip()]
            while got[-1][3:4] == "-":
                got.append(f.readline().decode().strip())
            return got[-1]

        assert ask("SET SELF RATE 10") == "200 OK SET"
        assert ask("SPEAK") == "230 OK RECEIVING DATA"
        assert ask("<speak>Wi-Fi &amp; more</speak>", "..hidden", ".") == "225 OK MESSAGE QUEUED"
        assert ask("CHAR a") == "225 OK MESSAGE QUEUED"
        assert ask("LIST OUTPUT_MODULES").startswith("250 ")
        assert ask("QUIT").startswith("231")
    assert lines(tmp_path) == ["Wi-Fi & more .hidden"]
    assert lines(tmp_path, "char") == ["a"]


def test_a_cut_is_written_only_while_something_is_still_being_said(tmp_path):
    clock = Clock()
    voice = reader.Voice(tmp_path, clock)
    voice.say("a sentence of some length")
    voice.answer("CANCEL SELF")
    voice.say("ok")
    clock.now += 10
    voice.answer("STOP SELF")
    assert len(lines(tmp_path, "cut")) == 1


def test_what_was_heard_can_be_asked_since_a_moment(tmp_path):
    (tmp_path / reader.SAID).write_text(json.dumps({"at": 1, "say": "old"}) + "\n" + json.dumps({"at": 5, "say": "new"}) + "\n")
    assert [x["say"] for x in reader.heard(tmp_path, 3)] == ["new"]
    assert reader.heard(tmp_path / "nowhere") == []


def test_orca_is_usable_only_when_it_is_all_there(tmp_path, monkeypatch):
    monkeypatch.delenv("KUWAI_READER_DIR", raising=False)
    assert reader.usable("") is None
    for part in ("usr/bin/orca", "usr/share/glib-2.0/schemas/gschemas.compiled"):
        assert reader.usable(tmp_path) is None
        (tmp_path / "root" / part).parent.mkdir(parents=True, exist_ok=True)
        (tmp_path / "root" / part).write_text("")
    assert reader.usable(tmp_path) == tmp_path / "root"
    monkeypatch.setenv("KUWAI_READER_DIR", str(tmp_path))
    assert reader.usable("") == tmp_path / "root"


def test_without_orca_the_scenario_is_skipped_and_says_how_to_get_it(monkeypatch):
    import kuwai_sandbox_scenarios as scn
    monkeypatch.delenv("KUWAI_READER_DIR", raising=False)
    got = scn.run("reader")
    assert got["ok"] and "tests/reader/fetch.py" in got["skipped"]


def test_only_a_whole_sentence_said_twice_counts_as_a_repeat():
    assert journeys.repeated(["Off", "Off", "Search notifications text"]) == []
    assert journeys.repeated(["Search notifications text", "Off", "Search notifications text"]) == ["Search notifications text"]


def package(tmp_path, monkeypatch, served, told):
    monkeypatch.setattr(fetch.urllib.request, "urlopen", lambda req, timeout: open(served[req.full_url], "rb"))
    return {"repo": "extra", "file": "orca-1.pkg.tar.zst", "sha256": told, "size": 1}


def test_a_package_that_does_not_match_its_checksum_is_never_kept(tmp_path, monkeypatch):
    good, bad = tmp_path / "good", tmp_path / "bad"
    good.write_bytes(b"the package")
    bad.write_bytes(b"something else")
    urls = {"https://one/extra/orca-1.pkg.tar.zst": bad, "https://two/extra/orca-1.pkg.tar.zst": good}
    kept = tmp_path / "packages"
    kept.mkdir()
    pkg = package(tmp_path, monkeypatch, urls, fetch.sha256(good))
    with pytest.raises(SystemExit):
        fetch.fetch(pkg, kept, ["https://one/$repo"])
    assert list(kept.iterdir()) == []
    assert fetch.fetch(pkg, kept, ["https://one/$repo", "https://two/$repo"]).read_bytes() == b"the package"


@pytest.mark.parametrize("change", [{"file": "../orca"}, {"sha256": "abc"}])
def test_a_strange_package_entry_stops_the_fetch(tmp_path, change):
    with pytest.raises(SystemExit):
        fetch.fetch({"repo": "extra", "file": "orca", "sha256": "0" * 64, "size": 1, **change}, tmp_path, [])


def test_mirrors_that_are_commented_out_are_not_asked():
    assert fetch.mirrors("#Server = https://no/$repo\nServer = https://yes/$repo/os/$arch\nServer = file:///local\n") == ["https://yes/$repo/os/$arch"]
