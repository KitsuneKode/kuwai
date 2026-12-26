"""Films and saved pictures of a private desktop (lib/kuwai_desk_film.py), and handing one to the person."""
import json
import os
import subprocess
import time

import pytest

import kuwai_desk_film as film
import kuwai_desktop as desktop
from test_inspection import scene  # noqa: F401
from test_mcp import call

FRAME = b"P6\n64 48\n255\n" + bytes(64 * 48 * 3)


@pytest.mark.skipif(not os.access(film.FFMPEG, os.X_OK), reason="needs ffmpeg")
def test_a_film_runs_true_and_ends_when_the_person_takes_over(tmp_path):
    taken = []
    f = film.Film({"PATH": "/usr/bin"}, str(tmp_path), lambda: time.sleep(.3) or FRAME, lambda _req: bool(taken))
    assert f.answer({})["filming"] and f.answer({})["code"] == "filming"
    time.sleep(1.5)
    taken.append(1)
    time.sleep(.6)
    got = f.answer({"stop": True})
    assert "took over" in got["ended"] and 1 <= got["seconds"] <= 2.1 and desktop.FILM_NAME.fullmatch(got["film"])
    said = subprocess.run(["/usr/bin/ffprobe", "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", tmp_path / got["film"]], capture_output=True, text=True).stdout
    assert abs(float(said) - got["seconds"]) < .3
    assert f.answer({"stop": True})["code"] == "not_filming"


def test_kept_files_are_private_few_and_only_ours_are_removed(tmp_path, monkeypatch):
    env = {"HOME": str(tmp_path)}
    monkeypatch.setattr(desktop, "KEPT_FILES", 3)
    folder = tmp_path / ".cache/kuwai/agent-desktops"
    folder.mkdir(parents=True)
    (folder / "mine.png").write_text("x")
    paths = [desktop.keep(env, "k7q2", "png", b"x") for _ in range(5)]
    left = sorted(p.name for p in folder.iterdir())
    assert len(left) == 4 and "mine.png" in left and paths[-1].name in left and paths[-1].stat().st_mode & 0o777 == 0o600


@pytest.fixture
def handing(scene, tmp_path):  # noqa: F811
    broker, scene.shown, scene.server.patience = scene.hy.ipc, [], .3

    def ipc(target, method, arg):
        if target == "agentdesktops":
            scene.shown.append((method, arg))
            return True, ""
        return broker(target, method, arg)
    scene.hy.ipc = ipc
    scene.take = lambda: (desktop._write_json(tmp_path / "hold.json", desktop.identity()), desktop._write_json(tmp_path / "generation", {"id": "taken"}))
    scene.give = lambda: (tmp_path / "hold.json").unlink()
    scene.hand = lambda **kw: call(scene.server, "desktop_hand", kw)[0]
    return scene


def test_the_desktop_is_handed_over_and_taken_back(handing):
    got = handing.hand(task="Sign in to GitHub")
    assert handing.shown == [("view", "a1")] and not got["given_back"] and not got["person_has_it"]
    assert "\"Sign in to GitHub\"" in handing.prompts[0]["target"]["summary"]
    handing.take()
    assert handing.hand()["person_has_it"] and len(handing.prompts) == 1
    handing.give()
    assert handing.hand()["given_back"] and handing.hand()["error"]


def test_a_no_opens_nothing(handing):
    handing.mode = "deny"
    assert handing.hand(task="Sign in")["error"]["code"] == "denied" and not handing.shown


@pytest.mark.parametrize("task", ["", "two\nlines", "x" * 121, 5, "right\u202eleft"])
def test_what_the_person_reads_is_one_plain_line(handing, task):
    assert "error" in handing.hand(task=task) and not handing.prompts and not handing.shown


def test_the_card_is_the_same_for_every_client(handing):
    handing.hand(task="Sign in")
    assert json.loads(json.dumps(handing.prompts[0]))["action"] == "desktop.change"
