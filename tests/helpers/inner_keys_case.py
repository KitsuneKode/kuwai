"""Run by tests/test_leftovers.py only (named, so pytest never collects it on its own)."""
import json
import os
import subprocess
import tempfile
import time
from pathlib import Path


def test_keys_then_maybe_wait(release_keys):
    sockets = subprocess.run(["gpgconf", "--homedir", release_keys.home, "--list-dirs", "socketdir"],
                             capture_output=True, text=True).stdout.strip()
    scratch = tempfile.mkdtemp(prefix="kuwai-inner-")
    Path(os.environ["KUWAI_INNER_READY"]).write_text(json.dumps(
        {"home": release_keys.home, "sockets": sockets, "scratch": scratch, "run": os.environ["TMPDIR"]}))
    if os.environ.get("KUWAI_INNER_WAIT"):
        time.sleep(60)
