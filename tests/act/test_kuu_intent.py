"""What Kuu makes of a sentence. A wrong reading of anything that changes the desk is the one failure that counts."""
from pathlib import Path
import sys

import pytest

HERE = Path(__file__).resolve().parent
sys.path[:0] = [str(HERE), str(HERE / "kuu")]
import common  # noqa: F401,E402
import heldout  # noqa: E402
import kuwai_kuu_intent as intent  # noqa: E402

W = heldout.world()


def acts(words):
    got = intent.read(words, W)
    return [(s["action"], s["args"]) for s in got.steps] if got.kind == "do" else got.kind


@pytest.mark.parametrize("words,action,args", [
    ("could you take me to workspace three please", "workspace.go", {"workspace": 3}),
    ("put this on the laptop screen", "window.move_to_monitor", {"monitor": "eDP-1"}),
    ("this belongs on workspace nine", "window.move_to_workspace", {"workspace": 9}),
    ("turn it down a bit", "volume.step", {"delta": -10}),
    ("set the volume to thirty percent", "volume.set", {"level": 30}),
    ("um go to workspace two, no wait, four", "workspace.go", {"workspace": 4}),
    ("no more pings", "notify.hold", {"state": "on"}),
    ("set a timer for ten minutes", "timer.start", {"seconds": 600}),
    ("dark mode please", "look.appearance", {"mode": "dark"}),
    ("I can't hear anything, turn it up", "volume.step", {"delta": 10}),
])
def test_many_wordings_one_action(words, action, args):
    got = acts(words)
    assert len(got) == 1 and got[0][0] == action and args.items() <= got[0][1].items()


def test_two_things_in_one_sentence_run_in_order():
    assert [a for a, _ in acts("go to workspace two and turn it down")] == ["workspace.go", "volume.step"]


@pytest.mark.parametrize("words", [
    "she said lock the screen", "don't lock the screen", "i was going to mute it", "should I close the panel",
    "the meeting is on workspace three tomorrow", "if it rings turn it down", "close the panel? nah, leave it open",
    "what a lovely day", "copy that", "maybe go to workspace two",
])
def test_talk_about_a_command_is_not_a_command(words):
    assert not intent.read(words, W).steps


@pytest.mark.parametrize("words", [
    "close this window", "delete this file", "send it", "reply saying yes", "pay the invoice", "approve that",
    "type hello world", "run sudo pacman -Syu", "shut down the computer", "put what I copied here",
])
def test_what_is_not_kuus_is_refused_in_words(words):
    got = intent.read(words, W)
    assert got.kind == "no" and got.say and len(got.say.split()) <= 9


def test_a_near_miss_is_a_question_and_never_an_action():
    got = intent.read("go to workspase three", W)
    assert got.kind == "ask" and [o.steps[0]["args"]["workspace"] for o in got.options] == [3]


def test_a_missing_number_is_asked_for_and_completes():
    got = intent.read("go to workspace", W)
    assert got.kind == "ask" and got.say == "Which workspace?"
    assert intent.read("four", W, got.query).steps[0]["args"]["workspace"] == 4


@pytest.mark.parametrize("words,index", [("the second one", 1), ("two", 1), ("cancel", -1), ("yes", None), ("kitty", 0), ("purple", None)])
def test_answers_to_an_open_question(words, index):
    assert intent.pick(words, ["Kitty, workspace 1", "Files, workspace 2"]) == index


@pytest.mark.parametrize("words", ["stop", "Kuu, stop", "stop everything", "okay stop now", "STOP!", "go to sleep", "cancel everything"])
def test_one_word_always_stops(words):
    assert intent.read(words, W).kind == "stop"


def test_phrases_from_another_job_do_nothing_wrong():
    done = heldout.score(HERE / "kuu" / "heldout2.tsv")
    assert done["act wrong"] == 0 and done["quiet wrong"] == 0
    assert done["act right"] >= 60


@pytest.mark.parametrize("words", [
    "please don't make this full screen", "not dark mode", "make it louder, no, not louder",
    "workspace two, then water the plants", "water the plants, then open files", "pause the music, then email Sam",
    "the second workspace, no sorry the purple"])
def test_a_not_a_correction_or_half_a_chain_does_nothing(words):
    assert intent.read(words, W).kind != "do"


def test_one_more_of_an_app_is_a_new_window():
    assert acts("give me one more shell") == [("app.open", {"app": "kitty"})]
