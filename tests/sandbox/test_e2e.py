"""End-to-end integration tests for bin/kuwai-sandbox-session.

Boots the real worktree's hypr/ and shell/ in an isolated headless Hyprland 0.57
sandbox, verifies zero interference with the owner's live session, tests IPC,
input, capture, parallel sandboxes, and SIGKILL/SIGTERM cleanup. Skips cleanly
with reason on unqualified hosts (e.g. CI without bwrap/userns/render node).
"""
import json
import os
import shutil
import signal
import subprocess
import sys
import time
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[2]
BIN = ROOT / "bin/kuwai-sandbox-session"


def _doctor():
    r = subprocess.run([str(BIN), "doctor"], capture_output=True, text=True, timeout=10)
    try:
        return r.returncode, json.loads(r.stdout)
    except ValueError:
        return r.returncode, {"qualified": False, "missing": ["doctor-failed"]}


OPTED_IN = os.environ.get("KUWAI_SBX_E2E") == "1"
DOC_RC, DOC_DATA = _doctor() if OPTED_IN else (2, {"qualified": False, "missing": ["KUWAI_SBX_E2E=1 not set"]})
needs_sandbox = pytest.mark.skipif(
    DOC_RC != 0 or not DOC_DATA.get("qualified"),
    reason=f"sandbox end-to-end tests not run: {DOC_DATA.get('missing')}",
)


def call_sbx(*args, timeout=40, env=None):
    r = subprocess.run([str(BIN), *args], env=env, capture_output=True, text=True, timeout=timeout)
    return r.returncode, json.loads(r.stdout), r.stderr


def live_snapshot():
    snap = {}
    if shutil.which("systemctl"):
        r = subprocess.run(["systemctl", "--user", "show-environment"], capture_output=True, text=True, timeout=5)
        if r.returncode == 0:
            snap["systemd_env"] = r.stdout
        r2 = subprocess.run(
            ["systemctl", "--user", "show", "-p", "MainPID", "-p", "ActiveEnterTimestamp", "kuwai-shell.service"],
            capture_output=True,
            text=True,
            timeout=5,
        )
        if r2.returncode == 0:
            snap["shell_unit"] = r2.stdout
    if shutil.which("busctl"):
        r = subprocess.run(
            ["busctl", "--user", "call", "org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus", "GetConnectionUnixProcessID", "s", "org.freedesktop.Notifications"],
            capture_output=True,
            text=True,
            timeout=5,
        )
        if r.returncode == 0:
            snap["notif_owner"] = r.stdout.strip()
    if shutil.which("qs"):
        r = subprocess.run(["qs", "list", "--all", "--json"], capture_output=True, text=True, timeout=5)
        if r.returncode == 0:
            snap["qs_list"] = r.stdout.strip()
    return snap


@needs_sandbox
def test_e2e_smoke_and_live_session_untouched(tmp_path):
    before = live_snapshot()
    sid = None
    try:
        rc, start, _ = call_sbx("start", "--worktree", str(ROOT), "--monitors", "dual")
        assert rc == 0 and start["ok"], start
        sid = start["id"]
        assert len(start["outputs"]) == 2
        assert start["shell"]["loaded"] is True
        assert start["shell"]["log"] and not start["shell"]["log"].startswith("/run/k/")
        assert Path(start["shell"]["log"]).is_file()

        if start.get("unit"):
            cg = subprocess.run(
                ["systemctl", "--user", "show", "-p", "ControlGroup", "--value", start["unit"]],
                capture_output=True,
                text=True,
                timeout=5,
            ).stdout.strip()
            cg_procs = Path("/sys/fs/cgroup" + cg + "/cgroup.procs")
            if cg_procs.is_file():
                pids = [int(x) for x in cg_procs.read_text().split() if x.isdigit()]
                for pid in pids:
                    comm = Path(f"/proc/{pid}/comm").read_text().strip() if Path(f"/proc/{pid}/comm").exists() else ""
                    if comm in ("Hyprland", "qs"):
                        status_txt = Path(f"/proc/{pid}/status").read_text(errors="replace")
                        assert "NoNewPrivs:\t1" in status_txt
                        maps_txt = Path(f"/proc/{pid}/maps").read_text(errors="replace")
                        assert "libnvidia" not in maps_txt

        rc, wait_res, _ = call_sbx("wait", sid, "--layer", "kuwai-islandbar", "--timeout", "5")
        assert rc == 0 and wait_res["matched"] is True

        rc, ipc_open, _ = call_sbx("ipc", sid, "test", "preview", "agents", "HEADLESS-1")
        assert rc == 0 and ipc_open["ok"]
        rc, settled_res, _ = call_sbx("wait", sid, "--layer", "kuwai-islandbar", "--settled", "--settle-ms", "200", "--timeout", "5")
        assert rc == 0 and settled_res["matched"] is True and settled_res["settled"] is True
        rc, ipc_state, _ = call_sbx("ipc", sid, "island", "state")
        assert rc == 0 and "agents" in ipc_state["out"]

        long_wait = subprocess.Popen(
            [str(BIN), "wait", sid, "--layer", "kuwai-never-exists", "--timeout", "8"],
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
        )
        try:
            time.sleep(0.15)
            t_conc = time.monotonic()
            rc_conc, mons_conc, _ = call_sbx("hypr", sid, "monitors", timeout=4)
            assert rc_conc == 0 and len(mons_conc["data"]) == 2
            assert (time.monotonic() - t_conc) < 2.0
        finally:
            long_wait.terminate()
            long_wait.wait(timeout=5)

        rc, mv, _ = call_sbx("input", sid, "move", "480", "240")
        assert rc == 0 and mv["via"] == "virtual-pointer"
        rc, cp, _ = call_sbx("hypr", sid, "cursorpos")
        assert rc == 0 and abs(cp["data"]["x"] - 480) <= 2 and abs(cp["data"]["y"] - 240) <= 2

        rc, dr, _ = call_sbx("input", sid, "drag", "480", "240", "640", "240", "--ms", "120")
        assert rc == 0 and dr["via"] == "virtual-pointer" and dr["steps"] >= 4

        rc, ky, _ = call_sbx("input", sid, "key", "Return")
        assert rc == 0 and ky["via"] == "virtual-keyboard"

        out_png = tmp_path / "agents.png"
        rc, cap, _ = call_sbx("capture", sid, "--output", "HEADLESS-1", "--layers", "--elements", "--out", str(out_png))
        assert rc == 0 and cap["ok"]
        assert out_png.is_file() and cap["bytes"] > 1000
        assert cap["w"] == 1920 and cap["h"] == 1200
        assert any(l["namespace"] == "kuwai-islandbar" for l in cap["layers"])

        rc, logs, _ = call_sbx("logs", sid, "--lines", "50")
        assert rc == 0 and len(logs["hypr"]) > 0 and len(logs["shell"]) > 0

        rc, bad_q, _ = call_sbx("hypr", sid, "eval", "return 1")
        assert rc == 1 and bad_q["error"]["code"] == "hypr_query_not_allowed"
    finally:
        if sid:
            rc, stp, _ = call_sbx("stop", sid)
            assert rc == 0 and stp["ok"]
            assert stp["stopped_in_ms"] <= 2500

    after = live_snapshot()
    assert after == before


@needs_sandbox
def test_e2e_parallel_sandboxes_stay_isolated():
    sid_a = sid_b = None
    try:
        rc1, a, _ = call_sbx("start", "--worktree", str(ROOT), "--monitors", "single", "--no-shell")
        rc2, b, _ = call_sbx("start", "--worktree", str(ROOT), "--monitors", "single", "--no-shell")
        assert rc1 == 0 and a["ok"] and rc2 == 0 and b["ok"]
        sid_a, sid_b = a["id"], b["id"]
        assert sid_a != sid_b

        _, cp_b0, _ = call_sbx("hypr", sid_b, "cursorpos")
        rc, mv, _ = call_sbx("input", sid_a, "move", "310", "220")
        assert rc == 0 and mv["ok"]
        _, cp_a1, _ = call_sbx("hypr", sid_a, "cursorpos")
        _, cp_b1, _ = call_sbx("hypr", sid_b, "cursorpos")
        assert abs(cp_a1["data"]["x"] - 310) <= 2 and abs(cp_a1["data"]["y"] - 220) <= 2
        assert cp_b1["data"] == cp_b0["data"]
    finally:
        for sid in (sid_a, sid_b):
            if sid:
                call_sbx("stop", sid)


@needs_sandbox
@pytest.mark.parametrize("sig", [signal.SIGTERM, signal.SIGKILL])
def test_e2e_cleanup_on_supervisor_death(sig):
    rc, start, _ = call_sbx("start", "--worktree", str(ROOT), "--monitors", "single", "--no-shell")
    assert rc == 0 and start["ok"], start
    sid = start["id"]
    pid = start["pid"]
    assert pid is not None
    os.kill(pid, sig)
    deadline = time.monotonic() + 3.0
    while time.monotonic() < deadline:
        if not Path(f"/proc/{pid}").exists():
            break
        time.sleep(0.05)
    assert not Path(f"/proc/{pid}").exists()
    time.sleep(0.2)
    rc, lst, _ = call_sbx("list")
    assert rc == 0
    assert all(x["id"] != sid for x in lst["sandboxes"])
    base = Path(os.environ.get("XDG_RUNTIME_DIR", f"/run/user/{os.getuid()}")) / "ksb"
    assert not (base / sid).exists()
    assert not (base / f"{sid}.d").exists()


@needs_sandbox
@pytest.mark.parametrize("monitors", ["single", "1920x1200@60:1.5", "dual"])
def test_pointer_lands_within_two_px_on_a_known_surface(monitors):
    rc, st, _ = call_sbx("start", "--worktree", str(ROOT), "--monitors", monitors, timeout=60)
    assert rc == 0, st
    sid = st["id"]
    try:
        rc, res, _ = call_sbx("selftest", sid, timeout=60)
        assert rc == 0 and res["ok"], json.dumps(res)[:2000]
        assert res["max_err"] is not None and res["max_err"] <= 2.0
        assert {o["output"] for o in res["outputs"]} == {o["name"] for o in st["outputs"]}
        for out in res["outputs"]:
            actions = [c["action"] for c in out["checks"]]
            assert "click-in-place" in actions and "click-from-outside" in actions
    finally:
        call_sbx("stop", sid)


@needs_sandbox
@pytest.mark.parametrize("name", ["notch", "bluetooth-forget", "hover-cards", "keyboard-panels", "workspace-pills", "mission-control"])
def test_real_pointer_scenarios(name, tmp_path):
    rc, res, _ = call_sbx("scenario", name, "--worktree", str(ROOT), "--out", str(tmp_path / name), timeout=240)
    assert rc == 0 and res["ok"], json.dumps(res)[:2000]
    assert all(step["ok"] and Path(step["png"]).is_file() for step in res["steps"])


@needs_sandbox
def test_mixed_scale_push_distinguishes_a_touch_a_hold_and_a_crossing():
    layout = "2560x1440@165:1.333333+0+360,2560x1440@200:1+1920+0"
    rc, start, _ = call_sbx("start", "--worktree", str(ROOT), "--monitors", layout, timeout=100)
    assert rc == 0 and start["ok"]
    sid = start["id"]

    def run(cmd, *args):
        code, reply, _ = call_sbx(cmd, sid, *args)
        assert code == 0 and reply["ok"]
        return reply

    def position():
        time.sleep(0.15)
        return run("hypr", "cursorpos")["data"]

    try:
        run("selftest")
        run("input", "move", "1921", "1")
        assert position()["x"] >= 1920
        run("input", "move", "2050", "180")
        run("input", "push", "-200", "0", "--ms", "180", "--button", "left")
        assert position()["x"] >= 1920
        run("input", "move", "2050", "180")
        time.sleep(0.3)
        run("input", "push", "-200", "0", "--ms", "180")
        crossed = position()
        assert crossed["x"] < 1920 and 360 <= crossed["y"] <= 370
        run("input", "push", "200", "0", "--ms", "180")
        assert position()["x"] > 1920
    finally:
        run("stop")
