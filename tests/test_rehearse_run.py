"""How bin/kuwai-rehearse shares the machine and lives through a bad scene: the rehearsal slots
(lib/rehearse/slot.py), --changed (lib/rehearse/changed.py), what a stage's log says
(lib/rehearse/runlog.py) and the pass that retries a scene once (rehearse_pass), all without
staging anything."""
import importlib.machinery
import importlib.util
import json
import os
import subprocess
import sys
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "lib"))
from rehearse import changed, gate, runlog, slot  # noqa: E402
import kuwai_leftovers as leftovers  # noqa: E402


def rehearse_module():
    loader = importlib.machinery.SourceFileLoader("kuwai_rehearse_run", str(ROOT / "bin/kuwai-rehearse"))
    spec = importlib.util.spec_from_loader("kuwai_rehearse_run", loader)
    mod = importlib.util.module_from_spec(spec)
    loader.exec_module(mod)
    return mod


def test_the_slots_live_in_the_runtime_folder_or_the_cache():
    assert slot.folder({"XDG_RUNTIME_DIR": "/run/user/7"}) == Path("/run/user/7/kuwai/rehearse-slots")
    assert slot.folder({"HOME": "/home/x"}) == Path("/home/x/.cache/kw/rehearse-slots")


def test_one_full_and_one_targeted_run_unless_the_owner_raises_it(tmp_path):
    env = {"HOME": str(tmp_path), "XDG_CONFIG_HOME": str(tmp_path / "config")}
    assert slot.limit("full", env) == 1 and slot.limit("targeted", env) == 1
    (tmp_path / "config/kuwai").mkdir(parents=True)
    (tmp_path / "config/kuwai/rehearse-slots").write_text("full = 2\n")
    assert slot.limit("full", env) == 2 and slot.limit("targeted", env) == 1
    assert slot.limit("targeted", {**env, "KUWAI_REHEARSE_TARGETED_SLOTS": "3"}) == 3
    assert slot.limit("full", {**env, "KUWAI_REHEARSE_FULL_SLOTS": "nonsense"}) == 1


def test_a_second_full_run_finds_the_slot_taken_and_who_holds_it(tmp_path):
    held = slot.try_take("full", "/runs/a", where=tmp_path, env={})
    info = json.loads(held.read_text())
    assert info["pid"] == os.getpid() and info["ticks"] == leftovers.start_ticks(os.getpid()) and info["out"] == "/runs/a"
    with pytest.raises(slot.Busy) as busy:
        slot.try_take("full", "/runs/b", where=tmp_path, env={})
    assert slot.describe(busy.value) == "1 running: /runs/a"
    other = slot.try_take("targeted", "/runs/c", where=tmp_path, env={})
    slot.give_back(held)
    assert not held.exists()
    slot.try_take("full", "/runs/b", where=tmp_path, env={})
    slot.give_back(other)


def test_two_runs_never_write_to_one_folder_whatever_their_pool(tmp_path):
    slot.try_take("targeted", "/runs/same", where=tmp_path, env={})
    with pytest.raises(slot.Busy) as busy:
        slot.try_take("full", "/runs/same", where=tmp_path, env={})
    assert "/runs/same" in slot.describe(busy.value)


def test_a_dead_holder_gives_its_slot_back(tmp_path):
    gone = subprocess.Popen(["true"])
    gone.wait()
    (tmp_path / f"full-{gone.pid}.json").write_text(json.dumps({"pool": "full", "pid": gone.pid, "ticks": 1, "out": "/runs/dead"}))
    (tmp_path / "full-1.json").write_text(json.dumps({"pool": "full", "pid": os.getpid(), "ticks": -5, "out": "/runs/reused"}))
    held = slot.try_take("full", "/runs/new", where=tmp_path, env={})
    assert sorted(p.name for p in tmp_path.glob("*.json")) == [held.name]


def test_a_run_waits_for_a_slot_and_says_for_whom(tmp_path):
    first = slot.try_take("full", "/runs/a", where=tmp_path, env={})
    said, naps = [], []

    def nap(_):
        naps.append(1)
        if len(naps) == 3:
            first.unlink()

    got = slot.take("full", "/runs/b", where=tmp_path, env={}, say=said.append, sleep=nap)
    assert said == ["waiting for a rehearsal slot (1 running: /runs/a)"]
    assert len(naps) == 3 and json.loads(got.read_text())["out"] == "/runs/b"


def test_no_wait_says_who_holds_the_slot_instead(tmp_path, capsys, monkeypatch):
    slot.try_take("full", "/runs/a", where=tmp_path, env={})
    monkeypatch.setattr(slot, "folder", lambda env=None: tmp_path)
    mod = rehearse_module()
    ran = []
    assert mod.with_slot("full", "/runs/b", True, lambda: ran.append(1)) == slot.NO_SLOT
    assert not ran
    assert "no rehearsal slot free (1 running: /runs/a)" in capsys.readouterr().err
    assert mod.with_slot("targeted", "/runs/b", True, lambda: 7) == 7
    assert not list(tmp_path.glob("targeted-*.json"))


def test_a_rehearsal_runs_at_nice_10_in_the_idle_io_class(monkeypatch):
    niced, ran = [], []

    def nice(n):
        niced.append(n)
        return 0
    monkeypatch.setattr(slot.shutil, "which", lambda name: "/usr/bin/" + name)
    slot.lower_priority(run=lambda cmd, **kw: ran.append(cmd), nice=nice, pid=42)
    assert niced == [0, 10]
    assert ran == [["ionice", "-c", "3", "-p", "42"]]
    niced.clear()
    slot.lower_priority(run=lambda cmd, **kw: None, nice=lambda n: niced.append(n) or 15, pid=42)
    assert niced == [0]


def scenes():
    return json.loads((ROOT / changed.SCENES).read_text())["scenes"]


def test_a_change_to_one_panel_picks_its_scenes_and_not_the_others():
    p = changed.plan(ROOT, scenes(), "base", ["shell/modules/island/UsagePanel.qml"])
    assert not p.everything
    assert any(i.startswith("usage/") for i in p.ids)
    assert not any(i.startswith(("calendar/", "lock/", "voxring/")) for i in p.ids)
    assert len(p.ids) < len(scenes()) / 4


def test_the_island_scenes_that_open_a_panel_follow_that_panel():
    ids = changed.plan(ROOT, scenes(), "base", ["shell/modules/island/SettingsPanel.qml"]).ids
    opened = [s["id"] for s in scenes() if s["panel"] == "IslandBar" and ["Island", "panel", "settings"] in s.get("set", [])]
    assert set(opened) <= set(ids)


def test_a_settings_page_of_its_own_file_follows_the_settings_scenes():
    ids = changed.plan(ROOT, scenes(), "base", ["shell/modules/island/SettingsPowerPage.qml"]).ids
    opened = [s["id"] for s in scenes() if s["panel"] == "IslandBar" and ["Island", "panel", "settings"] in s.get("set", [])]
    assert opened and set(opened) <= set(ids)


@pytest.mark.parametrize("path", ["shell/config/Theme.qml", "shell/components/ui/Card.qml", "tests/ui/rehearse.qml",
                                  "lib/rehearse/gate.py", "bin/kuwai-rehearse", "bin/kuwai-ui-test"])
def test_a_shared_file_rehearses_everything_and_says_why(path):
    p = changed.plan(ROOT, scenes(), "base", [path, "shell/modules/island/UsagePanel.qml"])
    assert p.everything and path in p.why and len(p.ids) == len(scenes())


def test_a_change_outside_the_shell_rehearses_nothing():
    assert changed.plan(ROOT, scenes(), "base", ["docs/design/REHEARSAL.md", "hypr/kuwai/binds.lua", changed.KNOWN,
                                                     "tests/ui/pillstates.qml", "tests/ui/lock-keys.qml"]).ids == []


def test_a_comment_that_names_a_file_is_not_a_dependency():
    assert changed.code('Item { // IslandRest\n  text: "a // b" /* LockView */ }') == 'Item { \n  text: "a // b"  }'


def git(repo, *args):
    subprocess.run(["git", "-C", str(repo), *args], check=True, capture_output=True,
                   env={"PATH": os.environ["PATH"], "HOME": str(repo), "GIT_CONFIG_NOSYSTEM": "1",
                        "GIT_AUTHOR_NAME": "t", "GIT_AUTHOR_EMAIL": "t@example.invalid",
                        "GIT_COMMITTER_NAME": "t", "GIT_COMMITTER_EMAIL": "t@example.invalid"})


def test_changed_files_and_scene_edits_come_from_git(tmp_path):
    repo = tmp_path / "repo"
    (repo / "tests/ui").mkdir(parents=True)
    (repo / "shell/modules/island").mkdir(parents=True)
    doc = {"seed": {}, "scenes": [{"id": "a/one", "name": "a", "panel": "APanel"}, {"id": "b/one", "name": "b", "panel": "BPanel"}]}
    (repo / changed.SCENES).write_text(json.dumps(doc))
    (repo / "shell/modules/island/APanel.qml").write_text("Item {}\n")
    (repo / "shell/modules/island/BPanel.qml").write_text("Item {}\n")
    git(repo, "init", "-q", "-b", "main")
    git(repo, "add", ".")
    git(repo, "commit", "-qm", "base")
    base = subprocess.run(["git", "-C", str(repo), "rev-parse", "HEAD"], capture_output=True, text=True).stdout.strip()
    doc["scenes"][1]["props"] = {"x": 1}
    (repo / changed.SCENES).write_text(json.dumps(doc))
    (repo / "shell/modules/island/APanel.qml").write_text("Item { width: 2 }\n")
    (repo / "shell/modules/island/New.qml").write_text("Item {}\n")
    files = changed.changed_files(repo, base)
    assert files == ["shell/modules/island/APanel.qml", "shell/modules/island/New.qml", changed.SCENES]
    assert changed.plan(repo, doc["scenes"], base, files).ids == ["a/one", "b/one"]
    doc["seed"] = {"x": 1}
    (repo / changed.SCENES).write_text(json.dumps(doc))
    p = changed.plan(repo, doc["scenes"], base, [changed.SCENES])
    assert p.everything and "seed" in p.why


def test_a_fixture_picks_what_stands_on_it_and_an_unknown_one_picks_everything():
    p = changed.plan(ROOT, scenes(), "base", ["tests/ui/fixtures/phone-peer.py"])
    assert not p.everything and 0 < len(p.ids) < len(scenes()) / 2
    assert any("phone" in i for i in p.ids)
    assert changed.plan(ROOT, scenes(), "base", ["tests/ui/fixtures/wall-busy.jpg"]).everything


def test_one_new_preference_picks_its_readers_and_a_wider_edit_picks_everything(tmp_path):
    repo = tmp_path / "repo"
    (repo / "tests/ui").mkdir(parents=True)
    (repo / "shell/modules/island").mkdir(parents=True)
    (repo / "shell/config").mkdir(parents=True)
    schema = {"version": 1, "settings": [{"key": "old", "default": True}], "additionalRows": []}
    head, tail = 'Singleton {\n    readonly property bool old: value("old")\n', "}\n"
    (repo / changed.SCENES).write_text(json.dumps({"seed": {}, "scenes": []}))
    (repo / changed.SCHEMA).write_text(json.dumps(schema))
    (repo / changed.SETTINGS).write_text(head + tail)
    (repo / "shell/modules/island/APanel.qml").write_text("Item { visible: Settings.calm }\n")
    (repo / "shell/modules/island/BPanel.qml").write_text("Item { visible: Settings.old }\n")
    git(repo, "init", "-q", "-b", "main")
    git(repo, "add", ".")
    git(repo, "commit", "-qm", "base")
    three = [{"id": "a/one", "panel": "APanel"}, {"id": "b/one", "panel": "BPanel"},
             {"id": "c/one", "panel": "CPanel", "set": [["@setting", "calm", False]]}]
    schema["settings"].append({"key": "calm", "default": True})
    (repo / changed.SCHEMA).write_text(json.dumps(schema))
    (repo / changed.SETTINGS).write_text(head + '    readonly property bool calm: value("calm")\n' + tail)
    files = [changed.SCHEMA, changed.SETTINGS]
    p = changed.plan(repo, three, "HEAD", files)
    assert not p.everything and p.ids == ["a/one", "c/one"]
    (repo / changed.SETTINGS).write_text(head + "    function value(k) { return 1; }\n" + tail)
    assert changed.plan(repo, three, "HEAD", files).everything
    (repo / changed.SETTINGS).write_text(head + tail)
    (repo / changed.SCHEMA).write_text(json.dumps({**schema, "version": 2}))
    assert changed.plan(repo, three, "HEAD", files).everything


LOG = "\n".join([
    "\x1b[33m  WARN\x1b[0m before: TypeError: Property 'x' of object Foo_QMLTYPE_12(0x7f00) is not a function",
    " DEBUG qml: REHEARSE_BEGIN a/one",
    ' DEBUG qml: REHEARSE_PART a/one 0 {"id": "a/one", ',
    ' DEBUG qml: REHEARSE_PART a/one 1 "texts": []}',
    " DEBUG qml: REHEARSE_END a/one",
    " WARN scene: @modules/island/IslandRest.qml[679:-1]: TypeError: Property 'settle' of object Spring_QMLTYPE_299(0x7ffb67a4f9c0) is not a function",
    " WARN scene: @modules/island/IslandRest.qml[679:-1]: TypeError: Property 'settle' of object Spring_QMLTYPE_299(0x7ffb67a4ea00) is not a function",
    " DEBUG qml: REHEARSE_BEGIN voxring/off",
    " DEBUG qml: REHEARSE_FAULT voxring/off scene voxring/off: expected no window, got 1",
    " DEBUG qml: REHEARSE_BEGIN b/one",
    " DEBUG qml: REHEARSE_FAULT b/one scene b/one: BPanel opened no window",
    " DEBUG qml: REHEARSE_BEGIN c/one",
])


def test_the_log_is_read_scene_by_scene():
    log = runlog.parse(LOG)
    assert log.frames == {"a/one": {"id": "a/one", "texts": []}}
    assert log.begun == ["a/one", "voxring/off", "b/one", "c/one"]
    assert log.faults["b/one"] == "scene b/one: BPanel opened no window"
    assert log.errors == {"a/one": ["TypeError: Property 'settle' of object Spring(0x) is not a function (2 times)"]}
    assert log.loose == ["TypeError: Property 'x' of object Foo(0x) is not a function"]


def test_only_an_undrawn_frame_a_window_left_open_or_a_scene_never_reached_is_retried():
    log = runlog.parse(LOG)
    assert runlog.retry_reason("a/one", log, (400, 300)) is None
    assert "never drawn" in runlog.retry_reason("a/one", log, (1, 1))
    assert "expected no window" in runlog.retry_reason("voxring/off", log)
    assert runlog.retry_reason("b/one", log) is None
    assert "stopped" in runlog.retry_reason("c/one", log)
    assert "stopped" in runlog.retry_reason("d/never", log)


class FakeStage:
    """Stages by script: each call answers with the next log, and pictures are sized by name."""

    def __init__(self, logs, sizes):
        self.logs, self.sizes, self.calls = list(logs), sizes, []

    def __call__(self, doc, scale, out, motion="reduced"):
        self.calls.append((out.name, [s["id"] for s in doc["scenes"]]))
        return {"status": "PASS"}, runlog.parse(self.logs.pop(0))

    def picture(self, out, sid):
        from PIL import Image
        size = self.sizes.get((out.name, sid), (440, 300))
        return Image.new("RGB", size, (0, 0, 0))


def staged(*ids, fault=None, error=None):
    lines = []
    for sid in ids:
        lines.append(f"REHEARSE_BEGIN {sid}")
        if fault and sid in fault:
            lines.append(f"REHEARSE_FAULT {sid} {fault[sid]}")
            continue
        facts = {"id": sid, "panel": "P", "kind": "typical", "scale": 1, "w": 440, "h": 300, "wants": [440, 300],
                 "texts": [], "targets": [], "scrolls": [], "waiting": 0, "wordless": True}
        lines.append(f"REHEARSE_PART {sid} 0 {json.dumps(facts)}")
        lines.append(f"REHEARSE_END {sid}")
        if error and sid in error:
            lines.append(f"WARN scene: TypeError: {error[sid]}")
    return "\n".join(lines)


def run_pass(tmp_path, monkeypatch, logs, sizes=None, ids=("a/one", "voxring/off", "b/one", "c/one")):
    mod = rehearse_module()
    fake = FakeStage(logs, sizes or {})
    monkeypatch.setattr(mod, "picture", fake.picture)
    faults, shots, flaky = mod.rehearse_pass([{"id": i} for i in ids], 1, "x1", "reduced", tmp_path, {}, [], staging=fake)
    return ([f for f in faults if f.level == "fail"], shots, flaky), fake


def test_a_scene_that_comes_right_on_its_retry_is_flaky_not_a_fault(tmp_path, monkeypatch):
    (faults, shots, flaky), fake = run_pass(tmp_path, monkeypatch, [
        staged("a/one", "voxring/off", "b/one", "c/one", fault={"voxring/off": "scene voxring/off: expected no window, got 1"}),
        staged("voxring/off"),
    ])
    assert fake.calls == [("x1", ["a/one", "voxring/off", "b/one", "c/one"]), ("retry", ["voxring/off"])]
    assert faults == []
    assert flaky == [("voxring/off @x1", "scene voxring/off: expected no window, got 1")]
    assert [s[0] for s in shots] == ["a/one @x1", "voxring/off @x1", "b/one @x1", "c/one @x1"]


def test_one_bad_scene_costs_only_itself(tmp_path, monkeypatch):
    (faults, shots, flaky), fake = run_pass(tmp_path, monkeypatch, [
        staged("a/one", "voxring/off", "b/one", "c/one", fault={"b/one": "scene b/one: BPanel opened no window"}),
    ])
    assert len(fake.calls) == 1 and flaky == []
    assert [(f.scene, f.rule) for f in faults] == [("b/one @x1", "not-staged")]
    assert "opened no window" in faults[0].what
    assert len(shots) == 3


def test_a_frame_never_drawn_twice_is_a_fault(tmp_path, monkeypatch):
    (faults, shots, flaky), fake = run_pass(tmp_path, monkeypatch, [staged("a/one"), staged("a/one")],
                                            sizes={("x1", "a/one"): (1, 1), ("retry", "a/one"): (1, 1)}, ids=("a/one",))
    assert fake.calls[1] == ("retry", ["a/one"])
    assert flaky == [] and [f.rule for f in faults] == ["not-drawn"]


def test_scenes_after_a_stage_that_stopped_are_staged_again(tmp_path, monkeypatch):
    (faults, shots, flaky), fake = run_pass(tmp_path, monkeypatch, [
        staged("a/one") + "\nREHEARSE_BEGIN voxring/off",
        staged("voxring/off", "b/one", "c/one"),
    ])
    assert fake.calls[1] == ("retry", ["voxring/off", "b/one", "c/one"])
    assert faults == [] and len(flaky) == 3


def test_a_script_error_is_charged_to_the_scene_on_the_stage(tmp_path, monkeypatch):
    (faults, shots, flaky), _ = run_pass(tmp_path, monkeypatch, [
        staged("a/one", "voxring/off", "b/one", "c/one", error={"b/one": "Property 'settle' of object Spring_QMLTYPE_9(0x1) is not a function"}),
    ])
    assert [(f.scene, f.rule) for f in faults] == [("b/one @x1", "runtime")]
    assert faults[0].key == "b/one @x1 | runtime | a script error while it was on the stage: TypeError: Property 'settle' of object Spring(0x) is not a function"


def test_a_read_through_a_missing_item_is_one_look_not_a_fail(tmp_path, monkeypatch):
    (faults, shots, flaky), _ = run_pass(tmp_path, monkeypatch, [
        staged("a/one", "voxring/off", "b/one", "c/one", error={"b/one": "Cannot read property 'verticalCenter' of null"}),
    ])
    assert faults == []
    mod = rehearse_module()
    monkeypatch.setattr(mod, "picture", FakeStage([], {}).picture)
    every, _, _ = mod.rehearse_pass([{"id": i} for i in ("a/one", "voxring/off", "b/one", "c/one")], 1, "x1", "reduced", tmp_path / "again", {}, [],
                                    staging=FakeStage([staged("a/one", "voxring/off", "b/one", "c/one", error={"b/one": "Cannot read property 'verticalCenter' of null"})], {}))
    assert [(f.scene, f.rule, f.level) for f in every if f.level != "fail"][-1] == ("all @x1", "null-read", "look")


def test_a_stage_that_failed_only_on_reads_through_missing_items_is_not_a_fault(tmp_path, monkeypatch):
    class Failing(FakeStage):
        def __call__(self, *a, **k):
            verdict, log = super().__call__(*a, **k)
            return {"status": "FAIL", "reason": "native fixture assertion failed"}, log
    mod = rehearse_module()
    monkeypatch.setattr(mod, "picture", FakeStage([], {}).picture)
    every, _, _ = mod.rehearse_pass([{"id": i} for i in ("a/one", "b/one")], 1, "x1", "reduced", tmp_path, {}, [],
                                    staging=Failing([staged("a/one", "b/one", error={"b/one": "Cannot read property 'x' of null"})], {}))
    assert [f for f in every if f.level == "fail"] == []


def test_the_stage_never_quits_for_one_scene():
    qml = (ROOT / "tests/ui/rehearse.qml").read_text()
    quits = [line.strip() for line in qml.splitlines() if "fail(" in line and "sceneFault" not in line and "function fail" not in line]
    assert quits == ['if (at < 0 || at >= scenes.length) { fail(reason); return; }', 'if (Settings.pending || Settings.error) { stage.fail("settings did not acknowledge"); return; }']
    assert "REHEARSE_FAULT" in qml and "REHEARSE_BEGIN" in qml and "id: watchdog" in qml


def test_borrowed_window_items_return_to_their_owner_before_teardown():
    qml = (ROOT / "tests/ui/rehearse.qml").read_text()
    body = qml[qml.index("function restore()"):]
    assert body.index("c.parent = borrowedFrom") < body.index("hosted.destroy()")


def test_a_fault_is_not_a_gate_fault_twice(tmp_path, monkeypatch):
    (faults, _, _), _ = run_pass(tmp_path, monkeypatch, [
        "TypeError: early\n" + staged("a/one", "voxring/off", "b/one", "c/one", fault={"c/one": "expected no window, got 1"}),
        "TypeError: early\n" + staged("c/one"),
    ])
    assert [f.key for f in faults] == ["all @x1 | runtime | a script error before the first scene: TypeError: early (x0/runtime.log)"]
    assert isinstance(faults[0], gate.Fault)


def test_a_sandbox_that_never_starts_is_unstaged_not_a_pass(tmp_path, monkeypatch):
    mod = rehearse_module()

    def nothing(doc, scale, out, motion="reduced"):
        return {"status": "UNQUALIFIED", "reason": "missing bwrap"}, runlog.parse("")
    with pytest.raises(mod.Unstaged, match="missing bwrap"):
        mod.rehearse_pass([{"id": "a/one"}], 1, "x1", "reduced", tmp_path, {}, [], staging=nothing)


def test_sheet_streams_full_then_partial_row(tmp_path):
    from PIL import Image
    mod = rehearse_module()
    shots = []
    for i, color in enumerate(("red", "blue", "green")):
        img = Image.new("RGB", (600, 300), color)
        img.save(tmp_path / f"frame_{i}.png")
        shots.append((str(i), tmp_path, f"frame/{i}", img.size, []))
    mod.sheet(shots, tmp_path / "sheet.png", columns=2)
    with Image.open(tmp_path / "sheet.png") as sheet:
        assert sheet.size == (1168, 676)
        assert sheet.getpixel((200, 100)) == (255, 0, 0)
        assert sheet.getpixel((800, 100)) == (0, 0, 255)
        assert sheet.getpixel((200, 400)) == (0, 128, 0)
        assert sheet.getpixel((800, 400)) == (128, 128, 128)


def test_screen_batch_shares_one_targeted_slot_and_keeps_early_failure(tmp_path, monkeypatch):
    from types import SimpleNamespace
    mod = rehearse_module()
    monkeypatch.delenv("KUWAI_REHEARSE_SCREEN", raising=False)
    slots, runs = [], []

    def hold(pool, out, no_wait, run):
        slots.append(pool)
        return run()

    def stage(args, scenes, seed, running, out, targeted):
        assert targeted and out.name == os.environ["KUWAI_REHEARSE_SCREEN"]
        runs.append(out.name)
        return int(len(runs) == 1)

    monkeypatch.setattr(mod, "with_slot", hold)
    monkeypatch.setattr(mod, "scenes_run", stage)
    args = SimpleNamespace(scenes=ROOT / "tests/ui/scenes.json", changed=None, out=tmp_path, only=["welcome/first-run"],
                           screen=["1366x768@1", "3840x2160@2", "1366x768@1"], no_wait=False)
    assert mod.scenes_main(args) == 1
    assert slots == ["targeted"] and runs == ["1366x768@1", "3840x2160@2"]
    assert "KUWAI_REHEARSE_SCREEN" not in os.environ


@pytest.mark.parametrize("screen,physical", [("3840x2160@2", (920, 956)), ("2560x1600@1.6", (736, 765))])
def test_scaled_screens_use_logical_coordinates_without_changing_captures(tmp_path, monkeypatch, screen, physical):
    from PIL import Image
    mod = rehearse_module()
    monkeypatch.setenv("KUWAI_REHEARSE_SCREEN", screen)
    path = tmp_path / "welcome_first-run.png"
    with Image.new("RGBA", physical, "black") as img:
        img.paste("white", (0, 0, physical[0] // 2, physical[1]))
        img.save(path)
    picture = mod.picture(tmp_path, "welcome/first-run")
    assert picture.size == (460, 478)
    assert picture.getpixel((220, 200)) == (255, 255, 255)
    assert picture.getpixel((240, 200)) == (0, 0, 0)
    with Image.open(path) as capture:
        assert capture.size == physical


def test_screen_gate_requires_the_requested_physical_and_logical_sizes(tmp_path, monkeypatch):
    from PIL import Image
    monkeypatch.setenv("KUWAI_REHEARSE_SCREEN", "2560x1600@1.6")
    output = tmp_path / "x1/a_one.screen.png"
    output.parent.mkdir()
    def check(size=(440, 300)):
        (faults, _, _), _ = run_pass(tmp_path, monkeypatch, [staged("a/one")],
                                      sizes={("x1", "a/one"): size}, ids=("a/one",))
        return [f.rule for f in faults]

    assert "screen-size" in check()
    Image.new("RGB", (1600, 1000)).save(output)
    assert "screen-size" in check()
    Image.new("RGB", (2560, 1600)).save(output)
    assert "screen-size" in check((704, 480))
    assert check() == []


def test_a_pass_is_cut_into_neighbouring_runs_and_nothing_is_lost():
    mod = rehearse_module()
    for n in (0, 1, 60, 90, 200, 713):
        parts = mod.in_parts(list(range(n)))
        assert [x for p in parts for x in p] == list(range(n))
        assert max(map(len, parts)) <= mod.PART * 1.5


def test_stages_run_side_by_side_and_answer_in_order():
    mod = rehearse_module()
    import threading
    both = threading.Barrier(2, timeout=5)

    def work(n):
        both.wait()
        return n
    assert mod.side_by_side([lambda: work(1), lambda: work(2)], 2) == [1, 2]


def test_one_that_cannot_stage_stops_the_others(monkeypatch):
    mod = rehearse_module()
    stopped = []
    monkeypatch.setattr(mod.leftovers, "stop_running", lambda: stopped.append(True))

    def broken():
        raise mod.Unstaged("no sandbox")
    with pytest.raises(mod.Unstaged):
        mod.side_by_side([broken, lambda: 1], 1)
    assert stopped


def test_an_interrupted_run_stops_the_stage_still_up():
    mod = rehearse_module()
    import threading
    import time
    ended = []
    t = threading.Thread(target=lambda: ended.append(mod.leftovers.run(["sleep", "30"]).returncode))
    t.start()
    deadline = time.monotonic() + 5
    while not mod.leftovers.LIVE and time.monotonic() < deadline:
        time.sleep(0.01)
    mod.leftovers.stop_running()
    t.join(5)
    assert ended == [-15] and not mod.leftovers.LIVE


def _second_look(monkeypatch, tmp_path, load, second):
    mod = rehearse_module()
    monkeypatch.setattr(mod, "patience", lambda: load)
    asked = []

    def again(scenes_now, scale, tag, motion, out, seed, running, where=None):
        asked.append([s["id"] for s in scenes_now])
        return [mod.gate.Fault(f"{i} @{tag}", "on-top", "fail", "still", None) for i in second], [], []

    monkeypatch.setattr(mod, "rehearse_pass", again)
    first = [mod.gate.Fault(n, "on-top", "fail", "drawn over", None) for n in ("a/one @x1", "b/one @x1", "all @x1")]
    done = mod.looked_again([(first, [], [])], [(1, "x1", "reduced", [{"id": "a/one"}, {"id": "b/one"}, {"id": "c/one"}])], tmp_path, {}, [])
    return asked, sorted(f.scene for found, _, _ in done for f in found), [x for _, _, shaky in done for x in shaky]


def test_a_busy_computer_gives_a_wrong_scene_a_second_look_and_names_it(monkeypatch, tmp_path):
    asked, wrong, flaky = _second_look(monkeypatch, tmp_path, 3, ["b/one"])
    assert asked == [["a/one", "b/one"]]
    assert wrong == ["all @x1", "b/one @x1"], "what is wrong twice stays wrong, and so does a fault of the whole pass"
    assert flaky == [("a/one @x1", "drawn over")]


def test_a_calm_computer_keeps_every_wrong_scene_wrong(monkeypatch, tmp_path):
    asked, wrong, flaky = _second_look(monkeypatch, tmp_path, 1, [])
    assert (asked, wrong, flaky) == ([], ["a/one @x1", "all @x1", "b/one @x1"], [])


@pytest.mark.parametrize("status,lines", [(0, 0), (1, 3)])
def test_clock_ground_in_the_pool_still_fails_when_missing_or_unsuccessful(monkeypatch, tmp_path, status, lines):
    mod = rehearse_module()
    folder = tmp_path / "clock-ground"
    folder.mkdir()
    (folder / "runtime.log").write_text("CLOCK_GROUND {}\n" * lines)
    monkeypatch.setattr(mod.leftovers, "run", lambda *args, **kwargs: subprocess.CompletedProcess([], status))
    (faults, shots, flaky), = mod.side_by_side([lambda: mod.clock_ground_run(tmp_path)], 2)
    assert len(faults) == 1 and faults[0].level == "fail"
    assert not shots and not flaky
