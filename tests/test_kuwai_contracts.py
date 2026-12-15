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

    env = {"HOME": str(tmp_path), "XDG_CACHE_HOME": str(tmp_path / "cache"), "XDG_RUNTIME_DIR": str(tmp_path / "run"), "XDG_STATE_HOME": str(tmp_path / "state"), "PATH": "/usr/bin:/bin"}
    caps = json.loads(subprocess.check_output([str(CTL), "caps", "--json"], env=env, text=True))
    assert caps["v"] == 1 and {"session.v1", "palette.v1", "agent-cost.v1"} <= set(caps["contracts"]) and caps["verbs"] is True and caps["palette"] is True

    pal_default = json.loads(subprocess.check_output([str(CTL), "palette", "--json"], env=env, text=True))
    assert pal_default["v"] == 1 and pal_default["mode"] == "dark" and pal_default["radii"]["r3"] == 16

    rt = tmp_path / "run" / "kuwai"
    rt.mkdir(parents=True)
    (rt / "palette.v1.json").write_text(json.dumps({
        "v": 1, "theme": "Nord", "mode": "light", "colors": {"accent": "#88c0d0", "bg": "#eceff4"},
        "radii": {"r1": 8, "r2": 12, "r3": 16, "r4": 22},
        "spacing": {"s1": 4, "s2": 8, "s3": 12, "s4": 16, "s5": 24},
        "fonts": {"sans": "Geist", "mono": "Geist Mono"},
    }))
    pal_live = json.loads(subprocess.check_output([str(CTL), "palette", "--json"], env=env, text=True))
    assert pal_live["v"] == 1 and pal_live["theme"] == "Nord" and pal_live["mode"] == "light"

    verbs = json.loads(subprocess.check_output([str(CTL), "verbs", "--json"], env=env, text=True))
    assert verbs["v"] == 1
    ids = {v["id"] for v in verbs["verbs"]}
    assert {"open-launcher", "open-settings", "show-displays", "lock-screen"} <= ids
    assert "actions.v1" in caps["contracts"] and caps["act"] is True
    golden = json.loads((ROOT / "contracts" / "fixtures" / "verbs.json").read_text())
    assert verbs == golden

    shots = json.loads(subprocess.check_output([str(CTL), "shots", "--json", "10"], env=env, text=True))
    assert shots["shots"] == [] and shots["withheld"] == "privacy"
    assert "hello" not in json.dumps(shots)

    rt = tmp_path / "rt"
    (rt / "kuwai").mkdir(parents=True)
    (rt / "kuwai" / "session.json").write_text(json.dumps({"v": 1, "locked": False, "keyboard_panel": False, "theme": "", "palette_path": ""}))
    (tmp_path / "state" / "kuwai").mkdir(parents=True)
    (tmp_path / "state" / "kuwai" / "state").write_text("sharing=0\n")
    clear = dict(env, XDG_RUNTIME_DIR=str(rt))
    shots = json.loads(subprocess.check_output([str(CTL), "shots", "--json", "10"], env=clear, text=True))
    assert shots == {"v": 1, "shots": [{"path": "/tmp/a.png", "mtime": 100,
                                         "text": {"untrusted": True, "source": "ocr", "text": "hello ocr", "truncated": False}}]}
    (tmp_path / "state" / "kuwai" / "state").write_text("sharing=1\n")
    assert json.loads(subprocess.check_output([str(CTL), "shots", "--json"], env=clear, text=True))["withheld"] == "privacy"
    (tmp_path / "state" / "kuwai" / "state").write_text("sharing=0\n")
    (rt / "kuwai" / "session.json").write_text(json.dumps({"v": 1, "locked": True, "keyboard_panel": False, "theme": "", "palette_path": ""}))
    assert json.loads(subprocess.check_output([str(CTL), "shots", "--json"], env=clear, text=True))["withheld"] == "privacy"

    bad = subprocess.run([str(CTL), "do", "not-a-real-verb"], env=env, capture_output=True, text=True)
    assert bad.returncode == 2
