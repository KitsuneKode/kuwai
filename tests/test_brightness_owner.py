"""The brightness controller is the session's copy of the code.

It detaches and outlives whatever started it: started once from a working
checkout, it served the installed desktop's brightness keys with that
checkout's code for 46 hours. The client now replaces a controller that is
another copy (or this copy before it changed), but only when the client is
the session's own copy; and it only ever signals a process that is the
controller.
"""
import importlib.util
import json
import os
import subprocess
import sys
import time
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location("brightness_client", REPO / "lib/brightness/brightness-client.py")
bc = importlib.util.module_from_spec(spec)
spec.loader.exec_module(bc)


def test_code_id_follows_the_file(tmp_path):
    f = tmp_path / "brightness.py"
    f.write_text("a = 1\n")
    one = bc.code_id(f)
    f.write_text("a = 2\n")
    two = bc.code_id(f)
    assert one["path"] == two["path"] == str(f.resolve()) and one["sha"] != two["sha"]
    assert bc.code_id(tmp_path / "missing.py")["sha"] == ""


def test_only_the_sessions_copy_may_replace(tmp_path):
    stable, dev = tmp_path / "stable", tmp_path / "dev"
    for d in (stable, dev):
        (d / "lib/brightness").mkdir(parents=True)
        (d / "lib/brightness/brightness.py").write_text("x\n")
    assert bc.session_copy(stable / "lib/brightness/brightness.py", str(stable)) is True
    assert bc.session_copy(dev / "lib/brightness/brightness.py", str(stable)) is False
    assert bc.session_copy(stable / "lib/brightness/brightness.py", "") is False      # no session root known: never replace


def test_stale_when_another_copy_changed_code_or_no_owner(tmp_path):
    mine = {"path": "/s/brightness.py", "sha": "abc"}
    assert bc.stale_daemon(tmp_path, mine) is True                                   # a controller from before it said
    (tmp_path / "owner").write_text(json.dumps(mine))
    assert bc.stale_daemon(tmp_path, mine) is False
    (tmp_path / "owner").write_text(json.dumps({"path": "/dev/brightness.py", "sha": "abc"}))
    assert bc.stale_daemon(tmp_path, mine) is True                                   # another checkout
    (tmp_path / "owner").write_text(json.dumps({"path": "/s/brightness.py", "sha": "old"}))
    assert bc.stale_daemon(tmp_path, mine) is True                                   # the same file before a promote
    (tmp_path / "owner").write_text("not json")
    assert bc.stale_daemon(tmp_path, mine) is True


def test_same_preview_code_avoids_ping_pong_when_sha_matches(tmp_path):
    stable_file = tmp_path / "kuwai/lib/brightness/brightness.py"
    preview_file = tmp_path / "kuwai-preview/build-abc/lib/brightness/brightness.py"
    deleted_preview = tmp_path / "kuwai-preview/build-old/lib/brightness/brightness.py"
    for f in (stable_file, preview_file):
        f.parent.mkdir(parents=True, exist_ok=True)
        f.write_text("x\n")
    stable = bc.code_id(stable_file)
    preview = bc.code_id(preview_file)
    preview_changed = {"path": str(preview_file), "sha": "other"}
    stale_preview = dict(preview, path=str(deleted_preview))

    (tmp_path / "owner").write_text(json.dumps(stable))
    assert bc.same_preview_code(tmp_path, preview) is True
    assert bc.same_preview_code(tmp_path, preview_changed) is False
    (tmp_path / "owner").write_text(json.dumps(preview))
    assert bc.same_preview_code(tmp_path, stable) is True
    assert bc.same_preview_code(tmp_path, {"path": "/dev/brightness.py", "sha": "other"}) is False
    preview_file.write_text("changed")
    assert bc.same_preview_code(tmp_path, stable) is False
    (tmp_path / "owner").write_text(json.dumps(stale_preview))
    assert bc.same_preview_code(tmp_path, stable) is False


def test_stop_only_signals_the_controller(tmp_path):
    # A bystander of yours whose pid ends up in the file is never signalled.
    bystander = subprocess.Popen([sys.executable, "-c", "import time; time.sleep(30)"])
    try:
        (tmp_path / "pid").write_text(str(bystander.pid))
        assert bc.stop_daemon(tmp_path) is False
        time.sleep(0.1)
        assert bystander.poll() is None
    finally:
        bystander.kill()
    # The controller's own command line is.
    script = tmp_path / "brightness.py"
    script.write_text("import time\ntime.sleep(30)\n")
    daemon = subprocess.Popen([sys.executable, str(script), "--serve"])
    try:
        cmdline = Path(f"/proc/{daemon.pid}/cmdline")
        deadline = time.monotonic() + 5
        while b"--serve" not in cmdline.read_bytes() and time.monotonic() < deadline:
            time.sleep(0.01)
        (tmp_path / "pid").write_text(str(daemon.pid))
        assert bc.stop_daemon(tmp_path) is True
        assert daemon.wait(timeout=5) is not None
    finally:
        daemon.kill()
    for junk in ("", "abc", "1", "0", "-5"):
        (tmp_path / "pid").write_text(junk)
        assert bc.stop_daemon(tmp_path) is False
    (tmp_path / "pid").unlink()
    assert bc.stop_daemon(tmp_path) is False


def test_the_controller_says_which_code_it_is():
    text = (REPO / "lib/brightness/brightness.py").read_text()
    assert "(runtime / 'owner').write_text" in text and "(runtime / 'owner').unlink" in text


def _load_brightness():
    b_spec = importlib.util.spec_from_file_location("brightness_daemon", REPO / "lib/brightness/brightness.py")
    mod = importlib.util.module_from_spec(b_spec)
    b_spec.loader.exec_module(mod)
    return mod


def test_apply_releases_original_bus_when_cancelled_or_topology_clears_bus(tmp_path):
    import asyncio
    mod = _load_brightness()

    async def scenario():
        c = mod.Controller.__new__(mod.Controller)
        c.outputs = {}
        c.workers = {}
        c.subscribers = {}
        c.osd_queues = set()
        c.last_payloads = {}
        c.monitors = []
        c.focus = "DP-3"
        c.show_all = False
        c.online = True
        c.notice = None
        c.notice_task = None
        c.publish = lambda: None
        c.queue_notify = lambda *a, **kw: None

        released = []
        released_nowait = []
        entered = asyncio.Event()
        gate = asyncio.Event()

        class FakeDDC:
            async def set(self, bus, raw):
                entered.set()
                await gate.wait()
                return True
            async def release(self, bus):
                released.append(bus)
            def release_nowait(self, bus):
                released_nowait.append(bus)

        c.ddc = FakeDDC()
        out = mod.Output("DP-3", bus=15, value=20, maximum=100, desired=80)
        c.outputs["DP-3"] = out

        task = asyncio.create_task(c.apply(out))
        await entered.wait()
        out.bus = None
        task.cancel()
        try:
            await task
        except asyncio.CancelledError:
            pass
        assert 15 in released or 15 in released_nowait, (released, released_nowait)
        assert None not in released and None not in released_nowait

    asyncio.run(scenario())


def test_initialize_ddc_releases_all_handles_before_ddcutil_detect(tmp_path):
    import asyncio
    mod = _load_brightness()

    async def scenario():
        c = mod.Controller.__new__(mod.Controller)
        c.topology_lock = asyncio.Lock()
        c.outputs = {"DP-3": mod.Output("DP-3")}
        c.workers = {}
        c.ddc_retry_attempt = 0
        c.ddc_retry_task = None
        c.last_ddc_attempt = 0.0
        c.publish = lambda: None
        c._cancel_ddc_retry = lambda: None
        c._schedule_ddc_retry = lambda *a, **kw: None

        events = []

        class FakeDDC:
            async def release_all(self):
                events.append("release_all")

        async def fake_run(*args, **kwargs):
            events.append(args[:2])
            if args[:2] == ("ddcutil", "detect"):
                return "Display 1\n   I2C bus: /dev/i2c-15\n   DRM connector: card0-DP-3\n"
            return "VCP 10 C 60 100\n"

        c.ddc = FakeDDC()
        c.run = fake_run
        await c.initialize_ddc()
        assert events[0] == "release_all"
        assert events[1] == ("ddcutil", "detect")
        assert c.outputs["DP-3"].bus == 15
        assert c.outputs["DP-3"].value == 60
        assert c.outputs["DP-3"].error == ""

    asyncio.run(scenario())
