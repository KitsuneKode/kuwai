"""kuwai perf and the GPU route: each report says which card drew each screen and which multi-GPU sync path the login had."""
import importlib.util
import json
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location("perf_fixture", HERE / "test_kuwai_perf.py")
fixture = importlib.util.module_from_spec(spec)
spec.loader.exec_module(fixture)

PROBE_OUT = {"monitors": {
    "DP-3": {"refresh_ms": 5.0, "scale": 1.0, "seconds": 0.5, "intervals_ms": [5.0] * 100, "presented_ms": [5.0] * 6,
             "timings": {"presented": 7, "untimed": 0, "aged": 93}, "compositor_refresh_ms": 5.0},
    "eDP-1": {"refresh_ms": 6.06, "scale": 1.3333, "seconds": 0.5, "intervals_ms": [17.8] * 28, "presented_ms": [18.0] * 2,
              "timings": {"presented": 3, "untimed": 5, "aged": 20}, "compositor_refresh_ms": 6.06},
}, "error": ""}


def hybrid(tmp_path, sync="workaround", source="default", instance="sig-live", state=""):
    env = fixture.machine(tmp_path)
    drm = Path(env["KUWAI_PERF_SYS"]) / "class/drm"
    for card, vendor, conn in (("card0", "0x10de", "DP-3"), ("card1", "0x8086", "eDP-1")):
        (drm / card / "device").mkdir(parents=True)
        (drm / card / "device/vendor").write_text(vendor + "\n")
        (drm / f"{card}-{conn}").mkdir()
        (drm / f"{card}-{conn}/status").write_text("connected\n")
    (drm / "card0-HDMI-A-1").mkdir()
    (drm / "card0-HDMI-A-1/status").write_text("disconnected\n")
    run = tmp_path / "run"
    run.mkdir()
    (run / "kuwai-gpu").write_text(f"instance=sig-live\nprimary=nvidia\nprofile=docked\nsync={sync}\nsync_source={source}\n")
    states = tmp_path / "state/kuwai"
    states.mkdir(parents=True)
    (states / "state").write_text(state)
    probe = Path(env["KUWAI_PERF_PROBE"])
    probe.write_text("import json, signal, sys, time\n"
                     f"OUT = {json.dumps(PROBE_OUT)!r}\n"
                     "signal.signal(signal.SIGTERM, lambda *a: (print(OUT), sys.stdout.flush(), sys.exit(0)))\n"
                     "time.sleep(60)\n")
    env.update({"XDG_RUNTIME_DIR": str(run), "HYPRLAND_INSTANCE_SIGNATURE": instance, "XDG_STATE_HOME": str(tmp_path / "state")})
    return env


def run_case(env, case):
    out = fixture.perf(env, "run", case, "--seconds", "0.5", "--interval", "0.25")
    assert out.returncode == 0, out.stderr
    return Path(out.stdout.strip())


def test_a_report_names_the_route_and_the_sync_path_of_its_login(tmp_path):
    env = hybrid(tmp_path)
    text, s = fixture.summary(run_case(env, "scroll"))
    assert "gpu_primary: nvidia" in text and "gpu_sync: workaround (default)" in text
    assert "output: DP-3 card0 nvidia\n" in text and "output: eDP-1 card1 intel cross-gpu" in text
    assert "HDMI-A-1" not in text, "only connected screens"
    assert s["frames.eDP_1.cross_gpu"] == "1" and s["frames.DP_3.cross_gpu"] == "0"
    assert s["frames.DP_3.callback_hz"] == "200.0"
    assert s["frames.eDP_1.timings_untimed"] == "5" and s["frames.eDP_1.presented_share"] == "0.1071"


def test_the_limits_section_says_what_the_probe_could_not_see(tmp_path):
    text, _ = fixture.summary(run_case(hybrid(tmp_path), "scroll"))
    limits = text.split("[limits]\n", 1)[1].split("\n\n", 1)[0]
    assert "DP-3: 7 of 100 frames came back with a presentation time (93 aged)" in limits
    assert "eDP-1: 3 of 28 frames came back with a presentation time (5 untimed, 20 aged)" in limits
    assert "displayed frame rate is not measured" in limits
    assert "eDP-1: drawn on nvidia and copied to intel" in limits and "(workaround)" in limits


def test_a_session_file_from_another_login_is_not_trusted(tmp_path):
    env = hybrid(tmp_path, instance="sig-other")
    text, _ = fixture.summary(run_case(env, "scroll"))
    assert "gpu_sync: unknown" in text and "gpu_session: not recorded for this login" in text
    assert "Skip GPU comparisons" in text


def test_compare_shows_each_cases_sync_and_flags_a_case_that_mixes_logins(tmp_path):
    a = run_case(hybrid(tmp_path / "a", sync="stock", source="trial"), "scroll")
    b = run_case(hybrid(tmp_path / "b"), "scroll")
    c = run_case(hybrid(tmp_path / "c", sync="stock", source="trial"), "scroll-stock")
    env = hybrid(tmp_path / "d")
    out = fixture.perf(env, "compare", str(a), str(b), str(c))
    assert out.returncode == 0, out.stderr
    row = next(l for l in out.stdout.splitlines() if l.startswith("gpu_sync"))
    assert "stock/workaround" in row and row.rstrip().endswith("stock")
    assert "note: scroll mixes runs from stock and workaround logins" in out.stdout
    assert "under a tenth of frames came back with a presentation time" in out.stdout
    assert "frames.eDP_1.callback_hz" in out.stdout


def test_old_reports_without_a_route_compare_quietly(tmp_path):
    env = fixture.machine(tmp_path)
    a = fixture.perf(env, "run", "x", "--seconds", "0.3", "--interval", "0.1", "--no-frames")
    b = fixture.perf(env, "run", "y", "--seconds", "0.3", "--interval", "0.1", "--no-frames")
    out = fixture.perf(env, "compare", a.stdout.strip(), b.stdout.strip())
    notes = [l for l in out.stdout.splitlines() if l.startswith("note:")]
    assert out.returncode == 0 and not [n for n in notes if "sync" in n or "differ in" in n or "mixes" in n], notes


def test_perf_gpu_reports_this_login_and_an_armed_trial_without_writing(tmp_path):
    env = hybrid(tmp_path, state="gpu_sync_next=stock\n")
    before = (tmp_path / "state/kuwai/state").read_bytes(), (tmp_path / "run/kuwai-gpu").read_bytes()
    out = fixture.perf(env, "gpu")
    assert out.returncode == 0, out.stderr
    assert "gpu_sync: workaround (default)" in out.stdout and "output: eDP-1 card1 intel cross-gpu" in out.stdout
    assert "next login: stock sync, once; then workaround again" in out.stdout
    assert before == ((tmp_path / "state/kuwai/state").read_bytes(), (tmp_path / "run/kuwai-gpu").read_bytes())
    saved = hybrid(tmp_path / "s", state="gpu_mgpu_fix=off\n")
    assert "next login: stock sync\n" in fixture.perf(saved, "gpu").stdout


def test_perf_gpu_says_when_nothing_crosses_gpus(tmp_path):
    env = hybrid(tmp_path, sync="none", source="single-gpu")
    (Path(env["KUWAI_PERF_SYS"]) / "class/drm/card1-eDP-1/status").write_text("disconnected\n")
    out = fixture.perf(env, "gpu")
    assert "nothing crosses GPUs in this login" in out.stdout


def test_routing_leaves_suspended_graphics_cards_alone(tmp_path):
    env = hybrid(tmp_path)
    power = Path(env["KUWAI_PERF_SYS"]) / "class/drm/card0/device/power"
    power.mkdir()
    (power / "runtime_status").write_text("suspended\n")
    report = fixture.perf(env, "gpu")
    assert report.returncode == 0
    assert "output: DP-3" not in report.stdout and "output: eDP-1" in report.stdout
