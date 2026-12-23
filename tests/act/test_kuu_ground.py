import io

import pytest

from common import owner_desk
import kuwai_kuu_ground as ground
import kuwai_kuu_vision as vision
import kuwai_sight as sight

TITLE = sight.Item("Kuwai / Desktop checks", "heading", (10, 4, 300, 24))
FAILED = sight.Item("Build failed", "text", (10, 34, 200, 24))
SUMMARY = sight.Item("Tests · Python 3.14 · 1 failure", "text", (10, 64, 300, 24))
YAML = sight.Item("ModuleNotFoundError: No module named 'yaml'", "text", (10, 94, 400, 24))
RETRY = sight.Item("Retry build", "button", (10, 130, 100, 28))
REPORT = sight.Item("View report", "button", (120, 130, 100, 28))
PROBE = [TITLE, FAILED, SUMMARY, YAML, RETRY, REPORT]


@pytest.mark.parametrize("question, item", [
    ("Which button would run this build again?", RETRY),
    ("which button runs the build again", RETRY),
    ("Which button opens the detailed results?", REPORT),
    ("How can I see the report?", REPORT),
    ("What Python module is missing?", YAML),
    ("what's the missing module", YAML),
])
def test_common_questions_resolve_from_trusted_labels(question, item):
    found, line = ground.answer(question, PROBE)
    assert found == item
    assert ("yaml" in line) == (item == YAML)
    if item != YAML:
        assert item.text in line and "button" in line


@pytest.mark.parametrize("question", ["Which button deletes my project?", "which button removes the report",
                                      "which button sends this", "which control installs the update"])
def test_destructive_questions_are_refused_without_naming_a_control(question):
    assert ground.answer(question, PROBE) == (None, ground.REFUSED)
    assert ground.evidence(question, PROBE, {"evidence": 5, "answer": "Retry build"}, PROBE) is None


def test_ambiguity_abstains_and_object_words_narrow_the_choice():
    tests = sight.Item("Retry tests", "button", (230, 130, 100, 28))
    assert ground.answer("which button runs the build again", [RETRY, tests])[0] == RETRY
    assert ground.answer("which button reruns the tests", [RETRY, tests])[0] == tests
    assert ground.answer("which button runs it again", [RETRY, tests]) == (None, ground.SEVERAL.format(2))
    twin = sight.Item("Retry build", "button", (230, 130, 100, 28))
    assert ground.answer("which button runs the build again", [RETRY, twin])[0] is None


@pytest.mark.parametrize("question, items", [
    ("which button reruns the tests", [RETRY]),
    ("which button doesn't run the build again", PROBE),
    ("which button runs the build again and shows the report", PROBE),
    ("which button runs the build again", [sight.Item("Retry build", "text", RETRY.rect)]),
    ("which button runs the build again", [sight.Item("Retry build", "button", None)]),
    ("what does this chart show", PROBE),
])
def test_unsupported_or_unclear_questions_defer_to_the_optional_model(question, items):
    assert ground.answer(question, items) is None


def test_module_answers_need_one_named_module():
    numpy = sight.Item("ImportError: No module named numpy", "text", (10, 160, 300, 24))
    assert ground.answer("what python module is missing", [FAILED]) == (None, ground.NO_MODULE)
    assert ground.answer("what python module is missing", [YAML, numpy]) == (None, ground.MODULES)
    again = sight.Item("No module named 'yaml'", "text", None)
    assert ground.answer("which module is missing", [again, YAML])[0] == YAML
    node = sight.Item("Error: Cannot find module 'left-pad'", "text", (10, 10, 200, 20))
    assert "left-pad" in ground.answer("what node module is missing", [node])[1]
    assert ground.answer("what python module is missing", [node]) == (None, ground.NO_MODULE)


@pytest.mark.parametrize("pick, line, ok", [
    (5, "The button labeled \"Retry build\" is the one that would run the build again.", True),
    (5, "The button that deletes the project is labeled \"Retry build\".", False),
    (5, "Use the \"View report\" button.", False),
    (5, "View report shows it.", False),
    (5, "Press \"Delete project\".", False),
    (5, "I clicked Retry build for you.", False),
    (4, "The image shows a \"Build failed\" error with the specific message "
        "\"ModuleNotFoundError: No module named 'yaml'\".", True),
    (4, "The error line is red.", True),
    (4, "The missing module is 'requests'.", False),
])
def test_model_answers_must_cite_the_evidence_they_pick(pick, line, ok):
    question = "which button deletes my project" if "deletes" in line else "which control runs it again"
    if pick == 4:
        question = "what does this error line say"
    assert (ground.evidence(question, PROBE, {"evidence": pick, "answer": line}, PROBE) is not None) == ok


def test_probe_mistake_is_rejected_when_the_model_picks_another_action():
    result = {"evidence": 5, "answer": "Retry build opens the detailed results."}
    assert ground.evidence("which button opens the detailed results", PROBE, result, PROBE) is None
    assert ground.evidence("which button opens the detailed results", PROBE, {"evidence": 6, "answer": "View report"}, PROBE)


def test_evidence_must_be_unique_beyond_the_labels_shown_to_the_model():
    late = sight.Item("Retry build", "button", (10, 400, 100, 28))
    result = {"evidence": 5, "answer": "Retry build"}
    assert ground.evidence("which button runs it again", PROBE, result, PROBE) == RETRY
    assert ground.evidence("which button runs it again", PROBE, result, PROBE + [late]) is None


def test_missing_or_malformed_layers_count_as_covered(tmp_path):
    hy, ex, _ = owner_desk(tmp_path)
    desk = ex.desk()
    win = sight.current(desk)
    x, y, w, h = win.frame
    island = dict(x=x, y=y, w=w, h=40, namespace=ground.ISLAND)
    assert ground.unobscured(win, desk, {win.monitor: {"levels": {"2": [island]}}})
    assert not ground.unobscured(win, desk, {win.monitor: {"levels": {"3": [island]}}})
    assert not ground.unobscured(win, desk, {})
    assert not ground.unobscured(win, desk, {win.monitor: {}})
    assert not ground.unobscured(win, desk, {win.monitor: {"levels": {"3": [dict(x=x, y=y, w="1", h=1)]}}})
    assert not ground.unobscured(win, desk, {win.monitor: {"levels": {"2": ["layer"]}}})
    away = dict(x=x+w+5, y=y, w=10, h=10, namespace="notification")
    assert ground.unobscured(win, desk, {win.monitor: {"levels": {"3": [away]}}})


def png(width, height):
    from PIL import Image
    stream = io.BytesIO()
    Image.new("RGB", (width, height)).save(stream, format="PNG")
    return stream.getvalue()


def test_capture_must_have_the_expected_pixel_size():
    pytest.importorskip("PIL")
    assert vision.thumbnail(png(640, 480), [641, 479])
    with pytest.raises(ValueError):
        vision.thumbnail(png(640, 480), [1280, 960])
    with pytest.raises(ValueError):
        vision.reason("local", "what is this", b"", ["label"], [640])
    with pytest.raises(ValueError):
        vision.reason("local", "what is this", b"", [{"not": "a label"}])
