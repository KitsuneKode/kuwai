"""Rescan and auto-recovery in the brightness controller.

A rescan forgets the backoff, closes every libddcutil handle before the bus
is probed again, and answers with fresh status. A brightness command for an
external screen the controller cannot reach probes again once, and a held
key joins that probe instead of hammering the I2C bus.
"""
import asyncio
import importlib.util
import json
import os
import threading
from pathlib import Path

import pytest

REPO = Path(__file__).resolve().parents[1]


def load(name, path):
    spec = importlib.util.spec_from_file_location(name, REPO / path)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


bd = load("brightness_daemon_rescan", "lib/brightness/brightness.py")
bc = load("brightness_client_rescan", "lib/brightness/brightness-client.py")

DETECT = "Display 1\n   I2C bus:  /dev/i2c-15\n   DRM connector: card1-DP-3\n"


class FakeDDC:
    def __init__(self):
        self.events = []
        self.writes = []

    async def release_all(self):
        self.events.append("release_all")

    async def redetect(self, timeout=20):
        self.events.append("redetect")
        return True

    async def release(self, bus):
        self.events.append(("release", bus))

    def release_nowait(self, bus):
        self.events.append(("release_nowait", bus))

    async def set(self, bus, raw):
        self.writes.append((bus, raw))
        return True


class Bus:
    def __init__(self, detect=DETECT, vcp="VCP 10 C 40 100\n", gate=None):
        self.detect = detect
        self.vcp = vcp
        self.gate = gate
        self.calls = []

    async def run(self, *args, timeout=5):
        self.calls.append(args)
        if args[:2] == ("ddcutil", "detect"):
            if self.gate is not None:
                await self.gate.wait()
            if isinstance(self.detect, Exception):
                raise self.detect
            return self.detect
        if "getvcp" in args:
            return self.vcp
        if args[:3] == ("hyprctl", "-j", "monitors"):
            return json.dumps([{"name": "DP-3", "focused": True}])
        return ""

    def count(self, *prefix):
        return sum(1 for c in self.calls if c[:len(prefix)] == prefix)


def controller(monkeypatch, tmp_path, bus, outputs=("DP-3",)):
    monkeypatch.setattr(bd, "DDC", FakeDDC)
    c = bd.Controller(tmp_path)
    c.run = bus.run
    c.monitors = [{"name": n} for n in outputs]
    c.outputs = {n: bd.Output(n) for n in outputs}
    c.focus = outputs[0] if outputs else ""
    c.queue_notify = lambda *a, **kw: None
    c._schedule_ddc_retry = lambda *a, **kw: None
    return c


async def settle(c):
    for task in list(c.workers.values()):
        await task


def test_rescan_clears_backoff_and_errors_and_returns_fresh_status(monkeypatch, tmp_path):
    async def scenario():
        bus = Bus()
        c = controller(monkeypatch, tmp_path, bus)
        o = c.outputs["DP-3"]
        o.error = "DDC discovery failed: timed out"
        c.ddc_retry_attempt = 4
        stale = asyncio.create_task(asyncio.sleep(60))
        c.ddc_retry_task = stale
        result = await c.command({"action": "rescan"})
        await asyncio.sleep(0)
        assert stale.cancelled()
        assert c.ddc_retry_attempt == 0
        assert result["ok"] is True and result["rescanned"] is True
        assert result["outputs"]["DP-3"] == {"value": 40, "pending": None, "bus": 15, "error": ""}
        assert c.ddc.events[0] == "redetect"
        assert "release_all" not in c.ddc.events
        assert bus.count("ddcutil", "detect") == 1
        assert bus.count("hyprctl", "-j", "monitors") == 1

    asyncio.run(scenario())


def test_rescan_reports_a_failed_probe_in_status(monkeypatch, tmp_path):
    async def scenario():
        bus = Bus(detect=RuntimeError("bus busy"))
        c = controller(monkeypatch, tmp_path, bus)
        result = await c.command({"action": "rescan"})
        assert result["outputs"]["DP-3"]["error"] == "DDC discovery failed: bus busy"
        assert result["outputs"]["DP-3"]["bus"] is None

    asyncio.run(scenario())


def test_rescan_is_single_flight(monkeypatch, tmp_path):
    async def scenario():
        gate = asyncio.Event()
        bus = Bus(gate=gate)
        c = controller(monkeypatch, tmp_path, bus)
        first = asyncio.create_task(c.command({"action": "rescan"}))
        second = asyncio.create_task(c.command({"action": "rescan"}))
        for _ in range(20):
            await asyncio.sleep(0)
        gate.set()
        a, b = await asyncio.gather(first, second)
        assert a == b
        assert bus.count("ddcutil", "detect") == 1
        assert c.ddc.events.count("redetect") == 1

    asyncio.run(scenario())


def test_rescan_joins_a_probe_already_running(monkeypatch, tmp_path):
    async def scenario():
        gate = asyncio.Event()
        bus = Bus(gate=gate)
        c = controller(monkeypatch, tmp_path, bus)
        c.initializing = asyncio.create_task(c.initialize_ddc())
        rescan = asyncio.create_task(c.command({"action": "rescan"}))
        for _ in range(20):
            await asyncio.sleep(0)
        gate.set()
        result = await rescan
        assert result["outputs"]["DP-3"]["bus"] == 15
        assert bus.count("ddcutil", "detect") == 1

    asyncio.run(scenario())


def test_initialize_with_redetect_closes_handles_instead_of_release_all(monkeypatch, tmp_path):
    async def scenario():
        bus = Bus()
        c = controller(monkeypatch, tmp_path, bus)
        await c.initialize_ddc(redetect=True)
        assert c.ddc.events == ["redetect"]
        await c.initialize_ddc()
        assert c.ddc.events == ["redetect", "release_all"]

    asyncio.run(scenario())


def test_discovery_drops_the_wish_of_a_write_it_interrupted(monkeypatch, tmp_path):
    async def scenario():
        bus = Bus()
        c = controller(monkeypatch, tmp_path, bus)
        o = c.outputs["DP-3"]
        o.desired = 70
        c.workers["DP-3"] = asyncio.create_task(asyncio.sleep(60))
        await c.initialize_ddc()
        assert o.desired is None
        assert (o.bus, o.value, o.error) == (15, 40, "")

    asyncio.run(scenario())


def test_set_on_an_unreachable_screen_reprobes_then_applies(monkeypatch, tmp_path):
    async def scenario():
        bus = Bus()
        c = controller(monkeypatch, tmp_path, bus)
        o = c.outputs["DP-3"]
        o.error = "No DDC/CI bus for this connector"
        result = await c.command({"action": "set", "value": 60, "output": "DP-3"})
        assert result == {"ok": True, "output": "DP-3", "value": 60, "pending": True}
        await settle(c)
        assert bus.count("ddcutil", "detect") == 1
        assert o.value == 60 and o.error == "" and o.desired is None
        assert c.ddc.writes and c.ddc.writes[-1] == (15, 60)

    asyncio.run(scenario())


def test_step_on_an_unreachable_screen_reprobes_then_applies(monkeypatch, tmp_path):
    async def scenario():
        bus = Bus()
        c = controller(monkeypatch, tmp_path, bus)
        result = await c.command({"action": "up"})
        assert result["value"] == 45
        await settle(c)
        assert bus.count("ddcutil", "detect") == 1

    asyncio.run(scenario())


def test_held_key_joins_one_probe(monkeypatch, tmp_path):
    async def scenario():
        gate = asyncio.Event()
        bus = Bus(gate=gate)
        c = controller(monkeypatch, tmp_path, bus)
        presses = [asyncio.create_task(c.command({"action": "up"})) for _ in range(8)]
        for _ in range(20):
            await asyncio.sleep(0)
        gate.set()
        results = await asyncio.gather(*presses, return_exceptions=True)
        assert all(isinstance(r, dict) and r["ok"] for r in results), results
        assert bus.count("ddcutil", "detect") == 1

    asyncio.run(scenario())


def test_failed_recovery_is_rate_limited(monkeypatch, tmp_path):
    async def scenario():
        bus = Bus(detect=RuntimeError("no monitor answered"))
        c = controller(monkeypatch, tmp_path, bus)
        for _ in range(6):
            with pytest.raises(ValueError, match="DDC discovery failed"):
                await c.command({"action": "down"})
        assert bus.count("ddcutil", "detect") == 1
        c.last_ddc_attempt -= bd.REPROBE_COOLDOWN + 1
        c.last_recovery -= bd.REPROBE_COOLDOWN + 1
        with pytest.raises(ValueError):
            await c.command({"action": "down"})
        assert bus.count("ddcutil", "detect") == 2

    asyncio.run(scenario())


def test_a_recent_background_probe_counts_toward_the_cooldown(monkeypatch, tmp_path):
    async def scenario():
        bus = Bus()
        c = controller(monkeypatch, tmp_path, bus)
        c.outputs["DP-3"].error = "No DDC/CI bus for this connector"
        c.last_ddc_attempt = asyncio.get_running_loop().time()
        with pytest.raises(ValueError, match="No DDC/CI bus"):
            await c.command({"action": "set", "value": 30})
        assert bus.count("ddcutil", "detect") == 0

    asyncio.run(scenario())


def test_slow_recovery_answers_instead_of_hanging(monkeypatch, tmp_path):
    async def scenario():
        monkeypatch.setattr(bd, "DISCOVERY_WAIT", 0.05)
        gate = asyncio.Event()
        bus = Bus(gate=gate)
        c = controller(monkeypatch, tmp_path, bus)
        c.outputs["DP-3"].value = 50
        c.outputs["DP-3"].error = "Brightness write failed: timed out; last known value shown"
        res = await c.command({"action": "up"})
        assert res["ok"] is True and res["queued"] is True and res["value"] == 55
        assert c.discovering()
        gate.set()
        await c.initializing
        await settle(c)
        assert c.outputs["DP-3"].error == ""
        assert c.outputs["DP-3"].value == 55
        assert c.ddc.writes and c.ddc.writes[-1] == (15, 55)

    asyncio.run(scenario())


def test_internal_screen_never_triggers_a_reprobe(monkeypatch, tmp_path):
    async def scenario():
        bus = Bus()
        c = controller(monkeypatch, tmp_path, bus, outputs=("eDP-1",))
        c.outputs["eDP-1"].error = "Backlight mapping unavailable or ambiguous"
        with pytest.raises(ValueError, match="Backlight"):
            await c.command({"action": "up"})
        assert bus.calls == []

    asyncio.run(scenario())


def test_a_screen_hyprland_had_not_reported_is_looked_up_again(monkeypatch, tmp_path):
    async def scenario():
        bus = Bus()
        c = controller(monkeypatch, tmp_path, bus, outputs=())

        async def sync():
            c.monitors = [{"name": "DP-3"}]
            c.outputs = {"DP-3": bd.Output("DP-3")}
            c.focus = "DP-3"
        c.sync_topology = sync
        result = await c.command({"action": "set", "value": 20, "output": "DP-3"})
        assert result["output"] == "DP-3"
        await settle(c)
        assert bus.count("ddcutil", "detect") == 1

    asyncio.run(scenario())


def test_a_screen_that_stays_gone_is_still_an_error(monkeypatch, tmp_path):
    async def scenario():
        bus = Bus()
        c = controller(monkeypatch, tmp_path, bus)
        syncs = []

        async def sync():
            syncs.append(1)
        c.sync_topology = sync
        with pytest.raises(ValueError, match="disconnected"):
            await c.command({"action": "set", "value": 20, "output": "HDMI-A-1"})
        with pytest.raises(ValueError, match="disconnected"):
            await c.command({"action": "set", "value": 20, "output": "HDMI-A-1"})
        assert syncs == [1]
        assert bus.count("ddcutil", "detect") == 0

    asyncio.run(scenario())


class FakeLib:
    def __init__(self, with_redetect=True, hang=None):
        self.closed = []
        self.threads = set()
        self.order = []
        self.hang = hang
        if with_redetect:
            self.ddca_redetect_displays = self._redetect

    def ddca_close_display(self, h):
        self.threads.add(threading.get_ident())
        self.closed.append(h)
        self.order.append(("close", h))

    def _redetect(self):
        self.threads.add(threading.get_ident())
        self.order.append("redetect")
        if self.hang is not None:
            self.hang.wait(5)
        return 0


def bare_ddc(lib):
    import concurrent.futures
    d = bd.DDC.__new__(bd.DDC)
    d.lib = lib
    d.handles = {}
    d.pool = concurrent.futures.ThreadPoolExecutor(max_workers=1, thread_name_prefix="ddc")
    return d


def test_redetect_closes_every_handle_first_on_the_owning_thread():
    lib = FakeLib()
    d = bare_ddc(lib)
    d.handles = {14: "h14", 15: "h15", 16: "h16"}
    owner = d.pool.submit(threading.get_ident).result()

    async def scenario():
        assert await d.redetect() is True

    asyncio.run(scenario())
    assert sorted(lib.closed) == ["h14", "h15", "h16"]
    assert d.handles == {}
    assert lib.order[-1] == "redetect" and lib.order.count("redetect") == 1
    assert lib.threads == {owner}
    d.pool.shutdown()


def test_redetect_without_the_symbol_still_releases():
    lib = FakeLib(with_redetect=False)
    d = bare_ddc(lib)
    d.handles = {15: "h15"}

    async def scenario():
        assert await d.redetect() is True

    asyncio.run(scenario())
    assert lib.closed == ["h15"] and d.handles == {}
    d.pool.shutdown()


def test_hung_redetect_retires_the_library_instead_of_queueing_writes():
    hang = threading.Event()
    lib = FakeLib(hang=hang)
    d = bare_ddc(lib)
    d.handles = {15: "h15"}

    async def scenario():
        assert await d.redetect(timeout=0.05) is False
        assert d.lib is None
        assert await d.set(15, 40) is False

    try:
        asyncio.run(scenario())
    finally:
        hang.set()
        d.pool.shutdown()
    assert lib.closed == ["h15"]


def test_redetect_without_a_library_is_a_no_op():
    d = bare_ddc(None)

    async def scenario():
        assert await d.redetect() is False

    asyncio.run(scenario())
    d.pool.shutdown()


def test_client_offers_rescan_and_waits_long_enough(monkeypatch, tmp_path, capsys):
    seen = {}

    def fake_request(runtime, message, timeout=25):
        seen["message"], seen["timeout"] = message, timeout
        return {"ok": True, "rescanned": True, "outputs": {"DP-3": {"value": 40, "pending": None, "bus": 15, "error": ""}}}

    monkeypatch.setattr(bc, "request", fake_request)
    monkeypatch.setattr(bc, "runtime_dir", lambda: tmp_path)
    monkeypatch.setattr("sys.argv", ["kuwai-brightness", "rescan"])
    assert bc.main() == 0
    assert seen["message"] == {"action": "rescan"}
    assert seen["timeout"] == bc.RESCAN_TIMEOUT > 25
    assert json.loads(capsys.readouterr().out)["rescanned"] is True


def test_client_status_keeps_its_ordinary_timeout(monkeypatch, tmp_path, capsys):
    seen = {}

    def fake_request(runtime, message, timeout=25):
        seen["timeout"] = timeout
        return {"ok": True, "outputs": {}}

    monkeypatch.setattr(bc, "request", fake_request)
    monkeypatch.setattr(bc, "runtime_dir", lambda: tmp_path)
    monkeypatch.setattr("sys.argv", ["kuwai-brightness", "status"])
    assert bc.main() == 0
    assert seen["timeout"] == 25


def test_the_daemon_cli_accepts_rescan():
    text = (REPO / "lib/brightness/brightness.py").read_text()
    assert "'status', 'rescan']" in text


def test_discovery_queues_user_input_and_applies_when_ready(monkeypatch, tmp_path):
    async def scenario():
        monkeypatch.setattr(bd, "DISCOVERY_WAIT", 0.05)
        gate = asyncio.Event()
        bus = Bus(gate=gate)
        c = controller(monkeypatch, tmp_path, bus)
        c.initializing = asyncio.create_task(c.initialize_ddc())
        res = await c.command({"action": "up"})
        assert res["ok"] is True and res["queued"] is True and res["output"] == "DP-3"
        res2 = await c.command({"action": "set", "value": 75})
        assert res2["ok"] is True and res2["queued"] is True and res2["value"] == 75
        gate.set()
        await c.initializing
        await settle(c)
        assert c.outputs["DP-3"].value == 75
        assert c.ddc.writes and c.ddc.writes[-1] == (15, 75)

    asyncio.run(scenario())


def test_discovery_step_queue_applies_relative_delta_from_discovered_value(monkeypatch, tmp_path):
    async def scenario():
        monkeypatch.setattr(bd, "DISCOVERY_WAIT", 0.05)
        gate = asyncio.Event()
        bus = Bus(gate=gate, vcp="VCP 10 C 40 100\n")
        c = controller(monkeypatch, tmp_path, bus)
        c.initializing = asyncio.create_task(c.initialize_ddc())
        r1 = await c.command({"action": "up"})
        r2 = await c.command({"action": "up"})
        assert r1["queued"] is True and r2["queued"] is True
        gate.set()
        await c.initializing
        await settle(c)
        assert c.outputs["DP-3"].value == 50
        assert c.ddc.writes and c.ddc.writes[-1] == (15, 50)

    asyncio.run(scenario())


def test_missing_output_during_discovery_fails_fast_without_waiting_recovery(monkeypatch, tmp_path):
    async def scenario():
        monkeypatch.setattr(bd, "DISCOVERY_WAIT", 10.0)
        gate = asyncio.Event()
        bus = Bus(gate=gate)
        c = controller(monkeypatch, tmp_path, bus)
        c.initializing = asyncio.create_task(c.initialize_ddc())
        with pytest.raises(ValueError, match="disconnected"):
            await asyncio.wait_for(c.command({"action": "set", "value": 50, "output": "HDMI-A-1"}), timeout=0.5)
        gate.set()
        await c.initializing

    asyncio.run(scenario())


def test_failed_discovery_with_queued_wish_notifies_osd_error(monkeypatch, tmp_path):
    async def scenario():
        monkeypatch.setattr(bd, "DISCOVERY_WAIT", 0.05)
        gate = asyncio.Event()
        bus = Bus(detect=RuntimeError("i2c failure"), gate=gate)
        c = controller(monkeypatch, tmp_path, bus)
        notices = []
        c.queue_notify = lambda name, error=None, limit=False: notices.append((name, error))
        c.initializing = asyncio.create_task(c.initialize_ddc())
        res = await c.command({"action": "set", "value": 60})
        assert res["queued"] is True
        gate.set()
        await c.initializing
        assert notices and notices[-1][0] == "DP-3" and "i2c failure" in (notices[-1][1] or "")

    asyncio.run(scenario())


def test_missing_output_queues_after_topology_refresh(monkeypatch, tmp_path):
    async def scenario():
        monkeypatch.setattr(bd, "DISCOVERY_WAIT", 0.02)
        gate = asyncio.Event()
        c = controller(monkeypatch, tmp_path, Bus(gate=gate), outputs=())

        async def sync():
            c.monitors = [{"name": "DP-3"}]
            c.outputs["DP-3"] = bd.Output("DP-3")

        c.sync_topology = sync
        result = await asyncio.wait_for(c.command({"action": "set", "output": "DP-3", "value": 64}), 0.5)
        assert result["queued"]
        gate.set()
        await c.initializing
        await settle(c)
        assert c.ddc.writes[-1] == (15, 64)

    asyncio.run(scenario())


def test_unknown_level_replays_opposing_presses_in_order(monkeypatch, tmp_path):
    async def scenario():
        monkeypatch.setattr(bd, "DISCOVERY_WAIT", 0.02)
        gate = asyncio.Event()
        c = controller(monkeypatch, tmp_path, Bus(gate=gate, vcp="VCP 10 C 100 100\n"))
        c.start_discovery()
        for action in ("up", "down"):
            assert (await c.command({"action": action}))["queued"]
        gate.set()
        await c.initializing
        await settle(c)
        assert c.ddc.writes[-1] == (15, 95)

    asyncio.run(scenario())


def test_brightness_error_event_has_no_stale_level(monkeypatch, tmp_path):
    c = controller(monkeypatch, tmp_path, Bus())
    c.outputs["DP-3"].value = 61
    queue = asyncio.Queue()
    c.osd_queues.add(queue)
    bd.Controller.queue_notify(c, "DP-3", error="disconnected")
    event = queue.get_nowait()
    assert event["error"] == "disconnected" and event["value"] is None


@pytest.mark.parametrize("before", [None, "unix:path=/run/somewhere"])
def test_the_library_starts_without_the_bus_its_polling_thread_needs(monkeypatch, before):
    if before is None:
        monkeypatch.delenv("DBUS_SYSTEM_BUS_ADDRESS", raising=False)
    else:
        monkeypatch.setenv("DBUS_SYSTEM_BUS_ADDRESS", before)
    seen = []

    class Lib:
        def ddca_init2(self, *_):
            seen.append(os.environ.get("DBUS_SYSTEM_BUS_ADDRESS"))
            return 0

        def ddca_set_sleep_multiplier(self, _):
            seen.append(os.environ.get("DBUS_SYSTEM_BUS_ADDRESS"))

    d = bare_ddc(Lib())
    d._init()
    assert seen == ["unix:path=/dev/null", before]
    assert d.lib is not None


def test_a_library_that_does_not_start_gives_the_bus_back_too(monkeypatch):
    monkeypatch.delenv("DBUS_SYSTEM_BUS_ADDRESS", raising=False)

    class Lib:
        def ddca_init2(self, *_):
            return -1

    d = bare_ddc(Lib())
    d._init()
    assert d.lib is None and "DBUS_SYSTEM_BUS_ADDRESS" not in os.environ


def test_backlight_follows_drm_connector_and_never_guesses_between_devices(tmp_path):
    panel = tmp_path / 'card5-eDP-7' / 'amdgpu_bl1'
    other = tmp_path / 'card2-DSI-1' / 'panel0'
    generic = tmp_path / 'firmware'
    assert bd.panel_backlight('eDP-7', [generic, panel, other], 2) == panel
    assert bd.panel_backlight('DSI-1', [generic, panel, other], 2) == other
    assert bd.panel_backlight('eDP-1', [other], 1) is None
    assert bd.panel_backlight('eDP-1', [generic], 1) == generic
    assert bd.panel_backlight('eDP-1', [generic, panel], 1) is None
    assert bd.panel_backlight('eDP-1', [], 1) is None
