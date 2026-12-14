import json
import sqlite3
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
CTL = ROOT / "bin" / "kuwai-ctl"


def test_kuwai_caps_verbs_and_shots_json(tmp_path):
    cache = tmp_path / "cache" / "kuwai"
    cache.mkdir(parents=True)
    db = cache / "shots-index.db"
    con = sqlite3.connect(db)
    con.execute("CREATE TABLE shots (path TEXT, mtime INTEGER, text TEXT)")
    con.execute("INSERT INTO shots VALUES (?, ?, ?)", ("/tmp/a.png", 100, "hello ocr"))
    con.commit()
    con.close()

    env = {"HOME": str(tmp_path), "XDG_CACHE_HOME": str(tmp_path / "cache"), "PATH": "/usr/bin:/bin"}
    caps = json.loads(subprocess.check_output([str(CTL), "caps", "--json"], env=env, text=True))
    assert caps["v"] == 1 and "session.v1" in caps["contracts"] and caps["verbs"] is True

    verbs = json.loads(subprocess.check_output([str(CTL), "verbs", "--json"], env=env, text=True))
    assert verbs["v"] == 1
    ids = {v["id"] for v in verbs["verbs"]}
    assert {"open-launcher", "open-settings", "show-displays", "lock-screen"} <= ids

    shots = json.loads(subprocess.check_output([str(CTL), "shots", "--json", "10"], env=env, text=True))
    assert shots == {"v": 1, "shots": [{"path": "/tmp/a.png", "mtime": 100, "text": "hello ocr"}]}

    bad = subprocess.run([str(CTL), "do", "not-a-real-verb"], env=env, capture_output=True, text=True)
    assert bad.returncode == 2
