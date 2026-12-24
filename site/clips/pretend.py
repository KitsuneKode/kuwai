"""Made-up news for the test desktop: an update that can be undone, and an app that holds the memory. kuwai draws it, nothing is installed."""
import hashlib
import json
import os
import subprocess
import sys
import time
from pathlib import Path

BIN, HOG = Path(sys.argv[1]), "Atlas Maps"
FEED = Path(os.environ["XDG_RUNTIME_DIR"]) / "kuwai/update.jsonl"
PACKAGES = [("linux", "6.18.2.arch1-1", "6.18.1.arch1-2"), ("mesa", "1:25.3.1-1", "1:25.2.7-1"), ("pipewire", "1:1.4.9-2", "1:1.4.9-1")]
TOKEN = f"{len(PACKAGES)}:{hashlib.sha256(b'film').hexdigest()}"


def say(what):
    print(json.dumps(what), flush=True)


def news(**event):
    with FEED.open("a") as feed:
        feed.write(json.dumps(event) + "\n")


def job():
    news(e="plan", repo=False, aur=[], flatpak=[], add=[], remove=[], undo=len(PACKAGES))
    news(e="phase", id="check", label="Checking space and power")
    time.sleep(0.25)
    news(e="phase", id="undo", label=f"Putting {len(PACKAGES)} packages back")
    for n, (name, _, old) in enumerate(PACKAGES, 1):
        news(e="log", line=f"downgrading {name} to {old}")
        time.sleep(0.32)
        news(e="progress", phase="undo", k=n, n=len(PACKAGES))
    news(e="phase", id="after", label="Finishing")
    time.sleep(0.2)
    news(e="done", ok=True, repo=None, deps=None, built=[], skipped=[], installed=[], phases=[], undone=len(PACKAGES), prompts=1)


def update(words):
    if words[0] == "check":
        now = int(time.time())
        say({"checkedAt": now * 1000, "repo": [], "aur": [], "repoError": False, "lastUpgrade": now - 40000, "news": [], "freeBytes": 48_000_000_000,
             "power": {"ac": True, "battery": 100}, "kernel": False, "flatpak": [], "undo": {"possible": True, "at": now - 40000, "count": len(PACKAGES)}})
    elif words[0] == "undo":
        say({"possible": True, "token": TOKEN, "at": int(time.time()) - 40000, "count": len(PACKAGES), "missing": [],
             "packages": [{"name": name, "from": new, "to": old} for name, new, old in PACKAGES],
             "notes": [{"id": "restart", "tone": "plain", "title": "Needs a restart", "detail": "It takes back the kernel."}]})
    elif words[0] == "start":
        FEED.parent.mkdir(parents=True, exist_ok=True)
        FEED.write_text("")
        subprocess.Popen([sys.executable, __file__, str(BIN), "job"], start_new_session=True, stdout=subprocess.DEVNULL)
        say({"started": True})
    else:
        say({"running": False} if words[0] == "status" else {"trusted": [], "held": {}, "approved": {}})


def slow():
    """kuwai's own judgement of a made-up computer, in its own words."""
    sys.path.insert(0, str(BIN.parent / "lib"))
    import kuwai_slow
    hog = {"key": "atlas", "id": "atlas", "label": HOG, "main": "atlas", "mem": 11.4e9, "agents": 0, "protected": False, "cpu": 12.0}
    frame = {"busy": 0.3, "swapIn": 900, "throttled": 0, "builds": 0, "buildTime": 0, "units": [hog]}
    found = kuwai_slow.judge({"frames": [frame] * 3, "cpus": 16, "memory": {"total": 16e9, "free": 0.5e9}, "psi": {k: {} for k in ("cpu", "memory", "io")},
                              "scorching": False, "power": {"mode": "balanced", "battery": False}, "disks": [], "screen": None})
    time.sleep(0.9)
    now = int(time.time())
    say({**found, "moments": [{"at": now - 5400, "say": f"Memory ran short · {HOG} held the most"}, {"at": now - 95000, "say": "The processor was too hot"}]})


if __name__ == "__main__":
    what, words = sys.argv[2], sys.argv[3:]
    {"job": job, "slow": slow, "update": lambda: update(words)}[what]()
