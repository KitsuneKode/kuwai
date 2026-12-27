"""Exercise pacman's real database directory in a disposable Arch guest."""
import errno
import os
from pathlib import Path
import runpy
import shutil
import signal
import sys

if Path("/etc/hostname").read_text().strip() != "kuwai-vm" or os.getuid():
    sys.exit("requires the root shell of the lab guest")
phase = sys.argv[1]
api = runpy.run_path("/usr/local/lib/kuwai/current/bin/kuwai-update-root")
adopt = api["adopt"]
db = Path(api["DBPATH"])
live = db / "sync"
work = Path("/var/lib/kuwai/proof")
stage = work / "sync"
names = ("proof1.db", "proof2.db")


def stop(where):
    if where == phase:
        print("CUT " + phase, flush=True)
        os.kill(os.getpid(), signal.SIGSTOP)


if phase == "recover":
    api["drop_own_lock"]()
    assert not (db / "db.lck").exists() and not (db / ".kuwai-publishing").exists()
    versions = [(live / name).read_bytes() == (stage / name).read_bytes() for name in names]
    assert versions[0] == versions[1], "mixed databases"
    print("recovered", "new" if versions[0] else "old")
    adopt(str(work))
    assert all((live / name).read_bytes() == (stage / name).read_bytes() for name in names)
    for name in names:
        (live / name).unlink()
    shutil.rmtree(work)
    sys.exit(0)

stage.mkdir(parents=True)
for name in names:
    shutil.copyfile(live / "core.db", live / name)
    shutil.copyfile(live / "extra.db", stage / name)
os.sync()
exchange = api["exchange"]
replace = os.replace
synced = api["synced"]


def swap(a, b):
    stop("prepared")
    if phase.startswith("fallback"):
        raise OSError(errno.EOPNOTSUPP, "exercise recovery")
    exchange(a, b)
    stop("exchanged")


def rename(a, b):
    replace(a, b)
    if Path(b).parent == live:
        stop("fallback-" + Path(b).name)


def flush(path):
    synced(path)
    if Path(path) == db and (db / ".kuwai-publishing").exists():
        stop("fallback-marker")
    if Path(path) == db and not (db / ".kuwai-publishing").exists():
        stop("durable")


adopt.__globals__.update(exchange=swap, synced=flush)
os.replace = rename
adopt(str(work))
sys.exit("cut point missed")
