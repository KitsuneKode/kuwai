"""A test run leaves nothing: not when it ends, not when it is stopped with SIGTERM, and what a
run killed outright left is reaped by the next one (its folder, its gpg-agent, the agent's
socket folder). The same for bun's runs, and for the rehearsal's run folders."""
import json
import os
import shutil
import signal
import subprocess
import sys
import time
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tests/helpers"))
sys.path.insert(0, str(ROOT / "lib"))
import kuwai_leftovers  # noqa: E402
import leftovers  # noqa: E402

INNER = ROOT / "tests/helpers/inner_keys_case.py"
MESS = ROOT / "tests/helpers/inner_mess_case.py"
needs_gpg = pytest.mark.skipif(not shutil.which("gpg") or not shutil.which("gpgconf"), reason="no gpg")


def agents_for(home):
    found = []
    for p in Path("/proc").iterdir():
        if p.name.isdigit() and leftovers.gnupg_home_of(int(p.name)) == home:
            found.append(int(p.name))
    return found


def start(base, ready, wait):
    env = {**os.environ, "TMPDIR": str(base), "KUWAI_INNER_READY": str(ready)}
    env.pop("KUWAI_INNER_WAIT", None)
    if wait:
        env["KUWAI_INNER_WAIT"] = "1"
    return subprocess.Popen([sys.executable, "-m", "pytest", "-q", "-p", "no:cacheprovider", str(INNER)],
                            cwd=ROOT, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)


def until_ready(p, ready, seconds=60):
    end = time.time() + seconds
    while time.time() < end and not ready.exists():
        assert p.poll() is None, p.stdout.read()
        time.sleep(0.1)
    assert ready.exists()
    time.sleep(0.3)
    return json.loads(ready.read_text())


def assert_nothing_left(base, made):
    assert not Path(made["home"]).exists()
    assert not Path(made["scratch"]).exists()
    assert not Path(made["run"]).exists()
    assert not Path(made["sockets"]).exists()
    end = time.time() + 5
    while agents_for(made["home"]) and time.time() < end:
        time.sleep(0.1)
    assert agents_for(made["home"]) == []
    assert [p.name for p in base.iterdir()] == []


@needs_gpg
def test_a_run_that_ends_leaves_nothing(tmp_path):
    base = tmp_path / "base"
    base.mkdir()
    p = start(base, tmp_path / "ready", wait=False)
    out, _ = p.communicate(timeout=120)
    assert p.returncode == 0, out
    assert_nothing_left(base, json.loads((tmp_path / "ready").read_text()))


@needs_gpg
def test_a_run_stopped_with_sigterm_leaves_nothing(tmp_path):
    base = tmp_path / "base"
    base.mkdir()
    p = start(base, tmp_path / "ready", wait=True)
    made = until_ready(p, tmp_path / "ready")
    assert agents_for(made["home"])
    p.send_signal(signal.SIGTERM)
    out, _ = p.communicate(timeout=60)
    assert p.returncode != 0, out
    assert_nothing_left(base, made)


@needs_gpg
def test_what_a_killed_run_left_is_reaped_by_the_next(tmp_path):
    base = tmp_path / "base"
    base.mkdir()
    p = start(base, tmp_path / "ready", wait=True)
    made = until_ready(p, tmp_path / "ready")
    p.kill()
    p.communicate(timeout=30)
    assert Path(made["run"]).exists() and agents_for(made["home"])
    gone = leftovers.reap(str(base), "kuwai-pytest-", "kuwai-test-gnupg-", failed_keep_s=86400)
    assert gone["folders"] == [made["run"]]
    assert_nothing_left(base, made)


def test_a_folder_whose_run_is_alive_or_recent_is_left_alone(tmp_path):
    mine = tmp_path / "kuwai-pytest-alive"
    mine.mkdir()
    kuwai_leftovers.claim(mine)
    unclaimed = tmp_path / "kuwai-pytest-unclaimed"
    unclaimed.mkdir()
    other = tmp_path / "somebody-else"
    other.mkdir()
    assert leftovers.reap(str(tmp_path), "kuwai-pytest-", "kuwai-test-gnupg-", failed_keep_s=86400)["folders"] == []
    old = time.time() - 7 * 3600
    for d in (unclaimed, other):
        os.utime(d, (old, old))
    assert leftovers.reap(str(tmp_path), "kuwai-pytest-", "kuwai-test-gnupg-", failed_keep_s=86400)["folders"] == [str(unclaimed)]
    assert mine.exists() and other.exists()


def dead_claim(folder):
    folder.mkdir()
    gone = subprocess.Popen(["true"])
    gone.wait()
    (folder / kuwai_leftovers.OWNER).write_text(f"{gone.pid} 1\n")
    return folder


def test_rehearsal_runs_keep_the_failed_and_the_newest_passed(tmp_path):
    made = []
    for i in range(6):
        d = dead_claim(tmp_path / f"kuwai-rehearsal-{i}")
        kuwai_leftovers.write_verdict(d, passed=i not in (1, 4))
        os.utime(d, (1000 + i, 1000 + i))
        made.append(d)
    interrupted = dead_claim(tmp_path / "kuwai-rehearsal-cut")
    old = time.time() - 7 * 3600
    os.utime(interrupted, (old, old))
    asked = tmp_path / "kuwai-rehearsal-asked-for"
    asked.mkdir()
    kuwai_leftovers.write_verdict(asked, passed=True)
    live = tmp_path / "kuwai-rehearsal-live"
    live.mkdir()
    kuwai_leftovers.claim(live)
    gone = kuwai_leftovers.keep_runs(str(tmp_path), "kuwai-rehearsal-", passed_keep=2, failed_days=10 ** 6)
    left = sorted(p.name for p in tmp_path.iterdir())
    assert sorted(gone) == sorted(str(d) for d in (made[0], made[2], interrupted))
    assert left == ["kuwai-rehearsal-1", "kuwai-rehearsal-3", "kuwai-rehearsal-4", "kuwai-rehearsal-5",
                    "kuwai-rehearsal-asked-for", "kuwai-rehearsal-live"]


@pytest.mark.skipif(not shutil.which("bun"), reason="no bun")
@pytest.mark.parametrize("stop", [None, signal.SIGTERM])
def test_a_bun_run_leaves_nothing(tmp_path, stop):
    base = tmp_path / "base"
    base.mkdir()
    ready = tmp_path / "ready"
    env = {**os.environ, "TMPDIR": str(base), "KUWAI_INNER_READY": str(ready)}
    env.pop("KUWAI_INNER_WAIT", None)
    if stop:
        env["KUWAI_INNER_WAIT"] = "1"
    p = subprocess.Popen(["bun", "test", "tests/helpers/inner-tmp.test.mjs"], cwd=ROOT, env=env,
                         stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    if stop:
        until_ready(p, ready)
        p.send_signal(stop)
    out, _ = p.communicate(timeout=60)
    assert (p.returncode == 0) == (stop is None), out
    made = json.loads(ready.read_text())
    assert not Path(made["scratch"]).exists()
    assert [x.name for x in base.iterdir()] == []


CONCURRENT_RUN = """
import sys, tempfile, time
from pathlib import Path
sys.path.insert(0, sys.argv[1])
import kuwai_leftovers as k
base, name = sys.argv[2], sys.argv[3]
k.keep_runs(base, "kuwai-rehearsal-", passed_keep=1)
mine = k.claim(tempfile.mkdtemp(prefix="kuwai-rehearsal-", dir=base))
k.write_verdict(mine, passed=True)
Path(base, name + ".ready").write_text(str(mine))
while not Path(base, "go").exists():
    time.sleep(0.01)
for _ in range(30):
    k.keep_runs(base, "kuwai-rehearsal-", passed_keep=1)
    k.reap_dead(base, "kuwai-rehearsal-")
    if not mine.is_dir():
        print("lost"); sys.exit(1)
    time.sleep(0.01)
print("kept", flush=True)
sys.stdin.read()
"""


@pytest.mark.skipif(not shutil.which("bun"), reason="needs bun")
def test_a_run_whose_processes_cannot_be_seen_from_here_is_left_alone(tmp_path):
    for name in ("kuwai-pytest-boxed", "kuwai-bun-boxed"):
        d = dead_claim(tmp_path / name)
        said = (d / kuwai_leftovers.OWNER).read_text().split()
        (d / kuwai_leftovers.OWNER).write_text(f"{said[0]} {said[1]} pid:[1]\n")
        assert kuwai_leftovers.owner_alive(d) is None, "a sandbox's own process numbers say nothing here"
    assert kuwai_leftovers.reap_dead(str(tmp_path), "kuwai-pytest-") == []
    subprocess.run(["bun", "test", "tests/helpers/inner-tmp.test.mjs"], cwd=ROOT, check=True, capture_output=True,
                   env={"PATH": os.environ["PATH"], "HOME": str(tmp_path), "TMPDIR": str(tmp_path)})
    assert (tmp_path / "kuwai-bun-boxed").is_dir()
    mine = tmp_path / "kuwai-pytest-mine"
    mine.mkdir()
    kuwai_leftovers.claim(mine)
    assert kuwai_leftovers.owner_alive(mine) is True


def test_two_runs_sharing_a_base_never_reap_each_other(tmp_path):
    base = tmp_path / "base"
    base.mkdir()
    for i in range(3):
        d = dead_claim(base / f"kuwai-rehearsal-old{i}")
        kuwai_leftovers.write_verdict(d, passed=True)
        os.utime(d, (1000 + i, 1000 + i))
    runs = [subprocess.Popen([sys.executable, "-c", CONCURRENT_RUN, str(ROOT / "lib"), str(base), name],
                             stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True) for name in ("a", "b")]
    deadline = time.time() + 20
    while not all((base / f"{n}.ready").exists() for n in "ab") and time.time() < deadline:
        time.sleep(0.01)
    live = [Path((base / f"{n}.ready").read_text()) for n in "ab"]
    (base / "go").touch()
    assert [r.stdout.readline().strip() for r in runs] == ["kept", "kept"]
    assert all(d.is_dir() for d in live), "a passing run is kept while its process lives"
    for r in runs:
        r.communicate(timeout=30)
    assert not any((base / f"kuwai-rehearsal-old{i}").exists() for i in range(3)), "finished runs past the limit go"
    for d in live:
        os.utime(d, (2000, 2000))
    os.utime(live[1], (2001, 2001))
    kuwai_leftovers.keep_runs(str(base), "kuwai-rehearsal-", passed_keep=1)
    assert [d.is_dir() for d in live] == [False, True], "once finished, they count toward the limit like any run"



@pytest.mark.parametrize("fail", [False, True], ids=["passes", "fails"])
def test_a_run_leaves_no_kuwai_pytest_folder_even_failed_or_with_an_unreadable_fixture(tmp_path, fail):
    base = tmp_path / "base"
    base.mkdir()
    env = {**os.environ, "TMPDIR": str(base)}
    env.pop("KUWAI_TEST_KEEP_FAILED", None)
    env.pop("KUWAI_INNER_FAIL", None)
    if fail:
        env["KUWAI_INNER_FAIL"] = "1"
    r = subprocess.run([sys.executable, "-m", "pytest", "-q", "-p", "no:cacheprovider", str(MESS)],
                       cwd=ROOT, env=env, capture_output=True, text=True, timeout=120)
    assert (r.returncode != 0) == fail, r.stdout + r.stderr
    assert [p.name for p in base.iterdir()] == [], "a run removes its kuwai-pytest-* folder at the end"


def test_the_reaper_removes_a_left_folder_with_an_unreadable_directory(tmp_path):
    left = dead_claim(tmp_path / "kuwai-pytest-left")
    locked = left / "t" / "proc" / "404" / "fd"
    locked.mkdir(parents=True)
    locked.chmod(0)
    gone = leftovers.reap(str(tmp_path), "kuwai-pytest-", "kuwai-test-gnupg-", failed_keep_s=86400)
    assert gone["folders"] == [str(left)] and not left.exists()
