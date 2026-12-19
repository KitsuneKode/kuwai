import datetime as dt
import json
import os
from pathlib import Path
import select
import shutil
import subprocess

import pytest


HELPER = Path(__file__).resolve().parents[1] / "bin/kuwai-spend"


@pytest.mark.parametrize("runtime", ["bun", "node"])
def test_spend_watch_retains_partial_lines_and_discovers_new_logs(tmp_path, runtime):
    if not shutil.which(runtime):
        pytest.skip(f"{runtime} unavailable")
    logs = tmp_path / ".claude/projects/demo"
    logs.mkdir(parents=True)
    path = logs / "chat.jsonl"
    now = dt.datetime.now(dt.timezone.utc).isoformat()

    def entry(key, n):
        return json.dumps({"timestamp": now, "type": "assistant", "message": {
            "id": key, "model": "claude-haiku-5-5", "usage": {"input_tokens": n}
        }}) + "\n"

    path.write_text(entry("first", 10))
    p = subprocess.Popen([runtime, HELPER, "--watch"], stdout=subprocess.PIPE,
                         env={"PATH": os.environ["PATH"], "HOME": str(tmp_path), "TZ": "UTC"})

    def check(total):
        assert select.select([p.stdout], [], [], 8)[0], "no update from watcher"
        line = p.stdout.readline()
        assert line and json.loads(line)["providers"]["claude"]["today"]["tokens"] == total

    try:
        check(10)
        partial = entry("last", 4)
        with path.open("a") as f:
            f.write(entry("next", 5) * 2 + partial[:20])
        check(15)
        with path.open("a") as f:
            f.write(partial[20:])
        check(19)
        (logs / "new.jsonl").write_text(entry("new", 2))
        check(21)
    finally:
        p.terminate()
        p.wait(timeout=3)
