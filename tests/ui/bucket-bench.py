import json
import os
import subprocess
import sys
import tempfile
from pathlib import Path

root = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(root / "lib"))
import kuwai_buckets as buckets

out = Path(sys.argv[1]).resolve()
with tempfile.TemporaryDirectory() as home:
    os.environ["XDG_DATA_HOME"] = home
    store = buckets.Store()
    with store.edit() as s:
        rows = buckets.add(s, "inbox", [dict(url=f"https://example.org/project/{i}") for i in range(5000)], "Test")
        for i, row in enumerate(rows):
            row.update(title=f"Type study {i}", note="Try the curves", description="One saved design", readable="Text. " * 110)
    scene = dict(id="bench/buckets", panel="BucketBench", name="buckets", settle=3500, set=[["Notifs", "shareKnown", True]])
    seed = {"data/kuwai/buckets/buckets.json": store.read()}
    listing = Path(home) / "listing.json"
    listing.write_text(json.dumps(dict(seed=seed, scenes=[scene])))
    subprocess.run([root / "bin/kuwai-rehearse", "bench/buckets", "--jobs", "2", "--scale", "1", "--gate",
                    "--out", out, "--scenes", listing], check=True)
    log = (out / "x1/runtime.log").read_text()
    for marker in ("BUCKET_OPEN", "BUCKET_MOVED 2 links → Templates"):
        print(next(line for line in log.splitlines() if marker in line))
