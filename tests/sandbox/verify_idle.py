"""Exercise the actual Caffeine shortcut in a disposable dual-output session."""
import json
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "lib"))
from kuwai_sandbox_session import sandbox_base_dir


def run(*args):
    result = subprocess.run([ROOT / "bin/kuwai-sandbox-session", *args], capture_output=True,
                            text=True, timeout=45)
    if result.returncode:
        raise RuntimeError(result.stderr or result.stdout)
    data = json.loads(result.stdout)
    if not data.get("ok"):
        raise RuntimeError(data)
    return data


def verify(sid):
    def expect(caffeine, displays=False):
        end = time.monotonic() + 5
        while True:
            state = json.loads(run("ipc", sid, "test", "idle")["out"])
            steps = state["steps"]
            if (state["enabled"] and state["caffeine"] == caffeine
                    and steps["lock"] == 900 and steps["dim"] == (0 if displays else 180)
                    and steps["lockedOff"] == (0 if displays else 637)
                    and steps["sleep"] == (0 if caffeine else 1800)):
                print(json.dumps(state))
                return
            if time.monotonic() >= end:
                raise RuntimeError(state)
            time.sleep(0.1)

    run("wait", sid, "--layer", "kuwai-islandbar", "--timeout", "5")
    run("selftest", sid)
    home = sandbox_base_dir() / f"{sid}.d/home"
    settings = home / ".config/kuwai/settings.json"
    if not settings.resolve().is_relative_to(home.resolve()) or home.is_symlink():
        raise RuntimeError("Invalid sandbox home")
    config = json.loads(settings.read_text())
    config.update(idleLockAc=900, idleDimAc=180, idleOffAc=637, idleSleepAc=1800,
                  idleOffBattery=120, idleLockBattery=300, caffeineFor="hour")
    settings.write_text(json.dumps(config))
    expect(False)
    run("input", sid, "key", "SUPER+SHIFT+C")
    expect(True)
    settings.write_text(json.dumps(dict(config, caffeineEffect="displays")))
    expect(True, displays=True)
    run("input", sid, "key", "SUPER+SHIFT+C")
    expect(False)
    run("ipc", sid, "island", "settings", "power")
    run("wait", sid, "--layer", "kuwai-islandbar", "--settled")
    if not run("ipc", sid, "island", "state")["out"].startswith("settings "):
        raise RuntimeError("Settings did not open")
    errors = run("logs", sid, "--errors")
    if errors.get("errors") or errors.get("configerrors"):
        raise RuntimeError(errors)
    return Path(run("capture", sid, "--output", "HEADLESS-2")["png"])


if __name__ == "__main__":
    if not run("doctor")["qualified"]:
        sys.exit("Sandbox unqualified")
    session = run("start", "--worktree", ROOT, "--monitors", "dual")
    try:
        proof = verify(session["id"])
    finally:
        run("stop", session["id"])
    if not proof.stat().st_size:
        sys.exit("Missing capture")
    print(proof)
