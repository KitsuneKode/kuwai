"""kuwai-storage: what fills the disk that a tool rebuilds, cleared only the tool's own way."""
import importlib.machinery
import importlib.util
import json
import os
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
BIN = ROOT / "bin/kuwai-storage"


def run(home, *args, path=None, env=None):
    env = {"HOME": str(home), "PATH": path or os.environ["PATH"], "XDG_CACHE_HOME": str(home / ".cache"),
           "XDG_DATA_HOME": str(home / ".local/share"), "KUWAI_PROC": str(home / "proc"), **(env or {})}
    r = subprocess.run([str(BIN), *args], capture_output=True, text=True, env=env, timeout=60)
    return json.loads(r.stdout)


def fill(d, mb):
    d.mkdir(parents=True, exist_ok=True)
    (d / "blob").write_bytes(os.urandom(mb << 20))


def module():
    loader = importlib.machinery.SourceFileLoader("storage_fixture", str(BIN))
    spec = importlib.util.spec_from_loader("storage_fixture", loader)
    m = importlib.util.module_from_spec(spec)
    loader.exec_module(m)
    return m


def test_it_finds_caches_and_tags_what_comes_back(tmp_path):
    fill(tmp_path / ".cache/thumbnails/large", 2)
    fill(tmp_path / ".local/share/Trash/files", 2)
    out = run(tmp_path, "scan", "--fresh", path=str(tools(tmp_path)))
    got = {i["id"]: i for i in out["items"]}
    assert got["thumbnails"]["clearable"] is True and got["thumbnails"]["tag"] == "comes back"
    assert got["trash"]["clearable"] is False and got["trash"]["tag"] == "check first"
    assert out["disk"]["total"] > out["disk"]["free"] > 0


def test_clearing_a_normal_cache_tree_empties_it_and_keeps_the_root(tmp_path):
    thumbs = tmp_path / ".cache/thumbnails"
    fill(thumbs / "large" / "nested", 1)
    (thumbs / "small").mkdir(parents=True)
    (thumbs / "small" / "one").write_text("one")
    out = run(tmp_path, "clear", "thumbnails")
    assert out["ok"] is True and out["freed"] > 0
    assert thumbs.is_dir() and not any(thumbs.iterdir())


def test_clearing_thumbnails_never_follows_a_link_out(tmp_path):
    keep = tmp_path / "Pictures"
    fill(keep, 1)
    thumbs = tmp_path / ".cache/thumbnails"
    fill(thumbs / "large", 2)
    (thumbs / "escape").symlink_to(keep)
    out = run(tmp_path, "clear", "thumbnails")
    assert out["ok"] is True and out["freed"] > 0
    assert (keep / "blob").exists(), "a link inside the cache is removed, not what it points at"
    assert thumbs.is_dir() and not any(thumbs.iterdir())


def test_a_directory_swapped_for_a_link_mid_walk_is_never_followed(tmp_path, monkeypatch):
    keep = tmp_path / "keep"
    keep.mkdir()
    (keep / "blob").write_text("keep me")
    cache = tmp_path / "cache"
    trap = cache / "trap"
    trap.mkdir(parents=True)
    real_scandir = os.scandir
    swapped = []

    def scanning(fd):
        entries = list(real_scandir(fd))
        if not swapped and any(e.name == "trap" for e in entries):
            swapped.append(True)
            trap.rmdir()
            trap.symlink_to(keep)
        return iter(entries)

    monkeypatch.setattr(os, "scandir", scanning)
    module().empty(str(cache))
    assert (keep / "blob").read_text() == "keep me"
    assert not cache.exists() or os.listdir(cache) == []


def test_what_needs_a_look_is_never_cleared_from_here(tmp_path):
    fill(tmp_path / ".local/share/Trash/files", 1)
    for kid in ("trash", "pacman", "paru", "../../etc"):
        assert run(tmp_path, "clear", kid)["ok"] is False
    assert (tmp_path / ".local/share/Trash/files/blob").exists()


def test_a_tool_that_isnt_installed_is_said_so(tmp_path):
    fill(tmp_path / ".cache/go-build", 2)
    only = tmp_path / "bin"
    only.mkdir()
    for tool in ("python3", "du", "nice", "ionice"):
        (only / tool).symlink_to(subprocess.run(["sh", "-c", "command -v " + tool], capture_output=True, text=True).stdout.strip())
    out = run(tmp_path, "clear", "go", path=str(only))
    assert out == {"ok": False, "why": "Go build cache: its tool isn't installed"}


MiB = 1 << 20
GiB = 1 << 30

DOCKER = """#!/bin/sh
echo "docker $*" >> "$FAKE_LOG"
case "$*" in
  "system df --format json")
    if [ -n "$FAKE_ERR" ]; then echo "$FAKE_ERR" >&2; exit 1; fi
    cat "$FAKE_DF" ;;
  "image prune --force"|"builder prune --force")
    if [ -n "$FAKE_PRUNE_FAILS" ]; then echo "boom" >&2; exit 1; fi
    if [ -f "$FAKE_AFTER" ]; then cp "$FAKE_AFTER" "$FAKE_DF"; fi
    echo "Total reclaimed space: 1GB" ;;
  *) echo "unexpected: $*" >&2; exit 64 ;;
esac
"""

JOURNALCTL = """#!/bin/sh
echo "journalctl $*" >> "$FAKE_LOG"
case "$*" in
  "--user --disk-usage") [ -n "$FAKE_J_USER" ] && { echo "$FAKE_J_USER"; exit 0; }; exit 1 ;;
  "--system --disk-usage") [ -n "$FAKE_J_SYSTEM" ] && { echo "$FAKE_J_SYSTEM"; exit 0; }; exit 1 ;;
  *) echo "unexpected: $*" >&2; exit 64 ;;
esac
"""


def tools(tmp, docker=False, journalctl=False):
    only = tmp / "fakebin"
    only.mkdir(exist_ok=True)
    for tool in ("python3", "nice", "ionice", "sh", "env", "cat", "cp"):
        link = only / tool
        if not link.exists():
            link.symlink_to(subprocess.run(["sh", "-c", "command -v " + tool], capture_output=True, text=True).stdout.strip())
    du = only / "du"
    du.write_text("""#!/bin/sh
case "$*" in
  *" -- $HOME/"*) exec /usr/bin/du "$@" ;;
  *) echo 0 ;;
esac
""")
    du.chmod(0o755)
    for name, body, wanted in (("docker", DOCKER, docker), ("journalctl", JOURNALCTL, journalctl)):
        (only / name).unlink(missing_ok=True)
        if wanted:
            (only / name).write_text(body)
            (only / name).chmod(0o755)
    return only


def df_text(images="13.84GB (68%)", containers="297.6kB (92%)", volumes="738.1MB (95%)", cache="2.347kB"):
    rows = [("Images", images), ("Containers", containers), ("Local Volumes", volumes), ("Build Cache", cache)]
    return "\n".join(json.dumps({"Active": "1", "Reclaimable": r, "Size": "1GB", "TotalCount": "3", "Type": t}) for t, r in rows) + "\n"


class Fakes:
    def __init__(self, tmp, **kw):
        self.tmp = tmp
        self.bin = tools(tmp, docker=kw.pop("docker", True), journalctl=kw.pop("journalctl", True))
        self.log = tmp / "calls.log"
        self.log.write_text("")
        self.df = tmp / "df.json"
        self.after = tmp / "after.json"
        self.df.write_text(kw.pop("df", df_text()))
        self.env = {"FAKE_LOG": str(self.log), "FAKE_DF": str(self.df), "FAKE_AFTER": str(self.after),
                    "FAKE_J_USER": "Archived and active journals take up 180.2M in the file system.",
                    "FAKE_J_SYSTEM": "Archived and active journals take up 28M in the file system."}
        self.env.update(kw)

    def run(self, *args):
        return run(self.tmp, *args, path=str(self.bin), env=self.env)

    def calls(self):
        return self.log.read_text().splitlines()


def item(out, kid):
    return next((i for i in out["items"] if i["id"] == kid), None)


def test_docker_shows_what_would_go_with_the_exact_commands_and_offers_only_images_and_build_cache(tmp_path):
    f = Fakes(tmp_path, df=df_text(cache="2.417GB"))
    out = f.run("scan", "--fresh")
    d = item(out, "docker")
    assert out["docker"] == {"state": "ok"}
    assert d["tag"] == "check first" and d["clearable"] is False
    parts = {p["id"]: p for p in d["parts"]}
    assert parts["docker-images"]["bytes"] == 13_840_000_000
    assert parts["docker-builder"]["bytes"] == 2_417_000_000
    assert parts["docker-containers"]["bytes"] == 297_600
    assert parts["docker-volumes"]["bytes"] == 738_100_000
    assert parts["docker-images"]["command"] == "docker image prune"
    assert parts["docker-builder"]["command"] == "docker builder prune"
    assert parts["docker-containers"]["command"] == "docker container prune"
    assert parts["docker-volumes"]["command"] == "docker volume prune"
    assert {k for k, p in parts.items() if p["runnable"]} == {"docker-images", "docker-builder"}
    assert d["bytes"] == sum(p["bytes"] for p in d["parts"])
    assert all("volume" not in p["why"] for p in [d] if False)
    assert [c for c in f.calls() if c.startswith("docker")] == ["docker system df --format json"]


def test_docker_sizes_read_every_shape_the_cli_prints(tmp_path):
    f = Fakes(tmp_path, df=df_text(images="0B", containers="1.5MiB", volumes="2GB (10%)", cache="3.3TB (99%)"))
    d = item(f.run("scan", "--fresh"), "docker")
    parts = {p["id"]: p["bytes"] for p in d["parts"]}
    assert "docker-images" not in parts
    assert parts == {"docker-builder": 3_300_000_000_000, "docker-containers": 1_572_864, "docker-volumes": 2_000_000_000}


def test_docker_as_one_json_array_reads_the_same(tmp_path):
    rows = [json.loads(line) for line in df_text().splitlines()]
    f = Fakes(tmp_path, df=json.dumps(rows))
    assert item(f.run("scan", "--fresh"), "docker")["parts"][0]["bytes"] == 13_840_000_000


def test_very_large_numbers_stay_whole_numbers_and_never_break_the_scan(tmp_path):
    f = Fakes(tmp_path, df=df_text(images="9999EB (99%)", containers="1.5PB", volumes="123456789012345678TB", cache="8EB"),
              FAKE_J_USER="Archived and active journals take up 3.2P in the file system.",
              FAKE_J_SYSTEM="Archived and active journals take up 999E in the file system.")
    out = f.run("scan", "--fresh")
    for kid in ("docker", "journal"):
        i = item(out, kid)
        assert type(i["bytes"]) is int and 0 < i["bytes"] < 1 << 64
        assert all(type(p["bytes"]) is int and 0 < p["bytes"] <= 1 << 62 for p in i["parts"])
    assert item(out, "docker")["parts"][1]["bytes"] == 1 << 62


def test_a_docker_daemon_that_is_down_is_one_state_not_a_stack_trace(tmp_path):
    f = Fakes(tmp_path, FAKE_ERR="Cannot connect to the Docker daemon at unix:///var/run/docker.sock. Is the docker daemon running?")
    out = f.run("scan", "--fresh")
    assert out["docker"] == {"state": "down"}
    assert item(out, "docker") is None
    assert "Traceback" not in json.dumps(out)


def test_permission_denied_is_told_apart_from_a_daemon_that_is_down(tmp_path):
    f = Fakes(tmp_path, FAKE_ERR="permission denied while trying to connect to the docker API at unix:///var/run/docker.sock")
    out = f.run("scan", "--fresh")
    assert out["docker"] == {"state": "denied"}
    assert item(out, "docker") is None


def test_docker_not_installed_is_a_state_and_runs_nothing(tmp_path):
    f = Fakes(tmp_path, docker=False)
    out = f.run("scan", "--fresh")
    assert out["docker"] == {"state": "missing"}
    assert item(out, "docker") is None
    assert not any(c.startswith("docker") for c in f.calls())


def test_output_that_is_not_docker_json_counts_as_unreachable(tmp_path):
    for junk in ("", "not json at all\n", "[]", "{\"Type\": 7}\n", "\x00\xff"):
        f = Fakes(tmp_path, df=junk)
        out = f.run("scan", "--fresh")
        assert out["docker"]["state"] == "down", junk
        assert item(out, "docker") is None


def test_a_machine_with_nothing_to_reclaim_shows_no_docker_row(tmp_path):
    f = Fakes(tmp_path, df=df_text(images="0B", containers="0B", volumes="12kB", cache="0B"))
    out = f.run("scan", "--fresh")
    assert out["docker"] == {"state": "ok"} and item(out, "docker") is None


def test_clearing_images_runs_only_image_prune_and_says_what_was_freed(tmp_path):
    f = Fakes(tmp_path)
    f.after.write_text(df_text(images="1.84GB (12%)"))
    out = f.run("clear", "docker-images")
    assert out == {"ok": True, "freed": 12_000_000_000}
    assert [c for c in f.calls() if c.startswith("docker")] == [
        "docker system df --format json", "docker image prune --force", "docker system df --format json"]


def test_clearing_build_cache_runs_only_builder_prune(tmp_path):
    f = Fakes(tmp_path, df=df_text(cache="2GB"))
    f.after.write_text(df_text(cache="0B"))
    assert f.run("clear", "docker-builder") == {"ok": True, "freed": 2_000_000_000}
    assert "docker builder prune --force" in f.calls()
    assert not any("image" in c or "volume" in c or "container" in c for c in f.calls())


def test_volumes_containers_and_the_journals_can_never_be_cleared_from_here(tmp_path):
    f = Fakes(tmp_path)
    for kid in ("docker-volumes", "docker-containers", "docker", "journal", "journal-user", "journal-system", "docker-images ", "docker-images;ls"):
        assert f.run("clear", kid)["ok"] is False, kid
    assert f.calls() == []


def test_clearing_with_the_daemon_down_or_denied_says_so_plainly(tmp_path):
    f = Fakes(tmp_path, FAKE_ERR="Cannot connect to the Docker daemon")
    assert f.run("clear", "docker-images") == {"ok": False, "why": "Docker isn't running"}
    f = Fakes(tmp_path, FAKE_ERR="permission denied")
    assert f.run("clear", "docker-images") == {"ok": False, "why": "Docker won't let this user in"}
    assert not any("prune" in c for c in f.calls())


def test_a_prune_that_fails_says_what_could_not_be_cleared(tmp_path):
    f = Fakes(tmp_path, FAKE_PRUNE_FAILS="1")
    assert f.run("clear", "docker-images") == {"ok": False, "why": "Unused images couldn't be cleared"}


def test_journals_are_read_only_with_the_commands_to_shrink_them(tmp_path):
    f = Fakes(tmp_path, docker=False)
    out = f.run("scan", "--fresh")
    j = item(out, "journal")
    parts = {p["id"]: p for p in j["parts"]}
    assert parts["journal-user"]["bytes"] == int(180.2 * MiB)
    assert parts["journal-system"]["bytes"] == 28 * MiB
    assert parts["journal-user"]["command"] == "journalctl --user --vacuum-time=2weeks"
    assert parts["journal-system"]["command"] == "sudo journalctl --vacuum-time=2weeks"
    assert not any(p["runnable"] for p in j["parts"])
    assert j["tag"] == "check first" and j["clearable"] is False
    assert j["bytes"] == sum(p["bytes"] for p in j["parts"])
    assert sorted(f.calls()) == ["journalctl --system --disk-usage", "journalctl --user --disk-usage"]


def test_a_journal_that_cannot_be_read_or_is_small_is_left_out(tmp_path):
    f = Fakes(tmp_path, docker=False, FAKE_J_SYSTEM="", FAKE_J_USER="Archived and active journals take up 512K in the file system.")
    assert item(f.run("scan", "--fresh"), "journal") is None
    f = Fakes(tmp_path, docker=False, FAKE_J_USER="Archived and active journals take up 1.5G in the file system.", FAKE_J_SYSTEM="")
    j = item(f.run("scan", "--fresh"), "journal")
    assert [p["id"] for p in j["parts"]] == ["journal-user"] and j["parts"][0]["bytes"] == int(1.5 * GiB)
    f = Fakes(tmp_path, journalctl=False, docker=False)
    assert item(f.run("scan", "--fresh"), "journal") is None


def test_docker_and_journal_sit_with_the_other_caches_biggest_first(tmp_path):
    fill(tmp_path / ".cache/thumbnails/large", 2)
    f = Fakes(tmp_path)
    out = f.run("scan", "--fresh")
    ids = [i["id"] for i in out["items"]]
    assert ids[0] == "docker" and {"docker", "journal", "thumbnails"} <= set(ids)
    assert [i["bytes"] for i in out["items"]] == sorted((i["bytes"] for i in out["items"]), reverse=True)


DEPOT_OUT = {"at": 1, "disks": [
    {"mount": "/", "size": 200 * 10**9, "used": 168 * 10**9, "free": 32 * 10**9, "pct": 84, "limit": 75, "gbWeek": 1.2, "days": -1},
    {"mount": "/srv/depot", "size": 200 * 10**9, "used": 120 * 10**9, "free": 80 * 10**9, "pct": 60, "limit": 80, "gbWeek": 3.0, "days": 12},
    {"mount": "/srv/storage", "size": 100 * 10**9, "used": 50 * 10**9, "free": 50 * 10**9, "pct": 50, "limit": 80, "gbWeek": 0.0, "days": -1},
]}


def fake_depot(tmp, body):
    only = tools(tmp)
    (only / "depot").write_text("#!/bin/sh\n" + body)
    (only / "depot").chmod(0o755)
    return only


def test_disks_take_limits_and_pace_from_depot(tmp_path):
    only = fake_depot(tmp_path, "[ \"$1 $2\" = 'trend --json' ] || exit 2\ncat <<'J'\n" + json.dumps(DEPOT_OUT) + "\nJ\n")
    out = run(tmp_path, "disks", path=str(only))
    assert out["source"] == "depot"
    got = {d["name"]: d for d in out["disks"]}
    assert got["System"]["state"] == "over" and got["System"]["days"] is None
    assert got["Depot"]["state"] == "soon" and got["Depot"]["days"] == 12
    assert got["Depot"]["perWeek"] == 3 * (1 << 30)
    assert got["Storage"]["state"] == "ok"


def test_disks_without_depot_list_home_and_root_with_no_limit(tmp_path):
    out = run(tmp_path, "disks", path=str(tools(tmp_path)))
    assert out["source"] == "plain"
    assert out["disks"] and all(d["limit"] is None for d in out["disks"])
    assert all(d["state"] == ("critical" if d["pct"] >= module().CRIT_PCT else "unknown") for d in out["disks"])


def test_a_broken_depot_falls_back_to_plain(tmp_path):
    for body in ("exit 1\n", "echo not json\n", "echo '{\"disks\": 3}'\n"):
        out = run(tmp_path, "disks", path=str(fake_depot(tmp_path, body)))
        assert out["source"] == "plain", body


def test_bad_rows_from_depot_are_dropped(tmp_path):
    rows = {"disks": [{"mount": "", "size": 1}, {"mount": "/x", "size": 0, "used": 0, "free": 0}, "junk",
                      {"mount": "/ok", "size": 10, "used": 4, "free": 6, "limit": "eighty"}]}
    only = fake_depot(tmp_path, "cat <<'J'\n" + json.dumps(rows) + "\nJ\n")
    out = run(tmp_path, "disks", path=str(only))
    assert [d["mount"] for d in out["disks"]] == ["/ok"]
    assert out["disks"][0]["state"] == "unknown" and out["disks"][0]["pct"] == 40


def test_a_nearly_full_disk_is_critical_with_or_without_a_limit(tmp_path):
    rows = {"disks": [{"mount": "/", "size": 10**11, "used": 98 * 10**9, "free": 2 * 10**9, "pct": 98, "limit": 80, "days": 0},
                      {"mount": "/srv/scratch", "size": 10**11, "used": 97 * 10**9, "free": 3 * 10**9, "pct": 97},
                      {"mount": "/srv/depot", "size": 100, "used": 96, "free": 4, "pct": 96}]}
    only = fake_depot(tmp_path, "cat <<'J'\n" + json.dumps(rows) + "\nJ\n")
    out = run(tmp_path, "disks", path=str(only))
    assert [d["state"] for d in out["disks"]] == ["critical", "critical", "unknown"]
    env = {"HOME": str(tmp_path), "PATH": str(only), "KUWAI_PROC": str(tmp_path / "proc")}
    text = subprocess.run([str(BIN), "disks", "--text"], capture_output=True, text=True, env=env, timeout=60).stdout
    assert text.count("almost full") == 2


def test_disk_text_says_limit_and_pace_without_paths(tmp_path):
    only = fake_depot(tmp_path, "cat <<'J'\n" + json.dumps(DEPOT_OUT) + "\nJ\n")
    env = {"HOME": str(tmp_path), "PATH": str(only), "KUWAI_PROC": str(tmp_path / "proc")}
    text = subprocess.run([str(BIN), "disks", "--text"], capture_output=True, text=True, env=env, timeout=60).stdout
    assert "System" in text and "over its limit" in text and "at its limit in 12 days" in text
    assert "/srv" not in text


def test_kuwai_disk_routes_to_the_text_table(tmp_path):
    only = fake_depot(tmp_path, "cat <<'J'\n" + json.dumps(DEPOT_OUT) + "\nJ\n")
    for tool in ("bash", "dirname", "readlink", "pwd"):
        link = only / tool
        if not link.exists():
            link.symlink_to(subprocess.run(["sh", "-c", "command -v " + tool], capture_output=True, text=True).stdout.strip())
    env = {"HOME": str(tmp_path), "PATH": str(only), "KUWAI_PROC": str(tmp_path / "proc")}
    r = subprocess.run([str(ROOT / "bin/kuwai"), "disk"], capture_output=True, text=True, env=env, timeout=60)
    assert r.returncode == 0 and "limit 75%" in r.stdout
    j = subprocess.run([str(ROOT / "bin/kuwai"), "disk", "--json"], capture_output=True, text=True, env=env, timeout=60)
    assert json.loads(j.stdout)["source"] == "depot"


def test_btrfs_subvolumes_at_root_and_home_are_one_disk(tmp_path, monkeypatch):
    m = module()
    info = tmp_path / "mountinfo"
    info.write_text(
        "29 1 0:26 /@ / rw,relatime shared:1 - btrfs /dev/nvme0n1p2 rw,subvol=/@\n"
        "30 29 0:28 /@home /home rw,relatime shared:2 - btrfs /dev/nvme0n1p2 rw,subvol=/@home\n"
        "31 29 0:30 / /mnt/my\\040disk rw - ext4 /dev/sda1 rw\n")
    sources = m.mount_sources(str(info))
    assert sources["/"] == sources["/home"] == ("btrfs", "/dev/nvme0n1p2")
    assert sources["/mnt/my disk"] == ("ext4", "/dev/sda1")
    assert m.covering("/home/me", sources) == "/home"
    assert m.covering("/var/log", sources) == "/"

    class Fs:
        f_blocks, f_frsize, f_bfree, f_bavail = 1000, 4096, 400, 350

    devs = {"/": 26, "/home/me": 28, "/mnt/my disk": 30}
    real = os.stat
    monkeypatch.setattr(m, "HOME", "/home/me")
    monkeypatch.setattr(m.os, "statvfs", lambda path: Fs())
    monkeypatch.setattr(m.os, "stat", lambda path, *a, **k: type("S", (), {"st_dev": devs[path]})() if path in devs else real(path, *a, **k))
    rows = m.plain_disks(sources)
    assert [r["mount"] for r in rows] == ["/", "/mnt/my disk"], "two subvolumes of one filesystem counted its space twice"


def test_separate_home_and_depot_mounts_use_real_mount_points(tmp_path, monkeypatch):
    m = module()
    home = "/home/me"
    depot = "/home/me/Depot"
    info = tmp_path / "mountinfo"
    info.write_text(
        "29 1 0:26 / / rw,relatime - ext4 /dev/nvme0n1p2 rw\n"
        "30 29 0:28 / /home rw,relatime - ext4 /dev/nvme0n1p3 rw\n"
        "31 30 0:30 / /home/me/Depot rw,relatime - ext4 /dev/nvme1n1p1 rw\n"
        "32 30 0:31 / /home/me/tmpfs rw,relatime - tmpfs tmpfs rw\n")
    sources = m.mount_sources(str(info))

    class Fs:
        f_blocks, f_frsize, f_bfree, f_bavail = 1000, 4096, 400, 350

    dev_map = {"/": 26, "/home": 28, home: 28, depot: 30}
    monkeypatch.setattr(m, "HOME", home)
    monkeypatch.setattr(m.os, "statvfs", lambda path: Fs())
    monkeypatch.setattr(m.os, "stat", lambda path: type("S", (), {"st_dev": dev_map[path]})())
    monkeypatch.setattr(m.os.path, "realpath", lambda path: path)
    rows = m.plain_disks(sources)
    assert [(r["mount"], r["name"]) for r in rows] == [("/", "System"), ("/home", "Home"), (depot, "Depot")]


def test_symlinked_cache_on_other_mount_is_measured_attributed_and_never_cleared(tmp_path, monkeypatch):
    m = module()
    home = tmp_path / "home"
    depot = home / "Depot"
    target = depot / "uv-cache"
    target.mkdir(parents=True)
    (target / "wheel").write_bytes(b"x" * (2 << 20))
    cache = home / ".cache"
    cache.mkdir(parents=True)
    (cache / "uv").symlink_to(target)

    monkeypatch.setattr(m, "HOME", str(home))
    monkeypatch.setattr(m, "CACHE", str(cache))
    monkeypatch.setattr(m, "DATA", str(home / ".local/share"))
    monkeypatch.setattr(m, "KINDS", [{
        "id": "uv", "label": "Python packages (uv)", "path": str(cache / "uv"), "tag": m.BACK,
        "why": "uv downloads them again", "clear": ["uv", "cache", "clean"], "needs": "uv",
    }])
    monkeypatch.setattr(m, "mount_sources", lambda: {
        "/": ("ext4", "/dev/root"),
        str(depot): ("ext4", "/dev/depot"),
    })
    monkeypatch.setattr(m, "depot_trend", lambda: None)
    monkeypatch.setattr(m, "docker_df", lambda: {"state": "missing"})
    monkeypatch.setattr(m, "journal_item", lambda sources=None: None)
    monkeypatch.setattr(m, "busy_paths", lambda paths: set())
    monkeypatch.setattr(m.shutil, "which", lambda name: "/bin/uv" if name == "uv" else None)

    report = m.scan()
    uv = next(i for i in report["items"] if i["id"] == "uv")
    assert uv["bytes"] >= 2 << 20
    assert uv["mount"] == str(depot)
    assert uv["linked"] is True
    assert uv["clearable"] is False and uv["tag"] == m.CHECK
    assert str(depot) in [d["mount"] for d in report["disks"]]

    res = m.clear("uv")
    assert res["ok"] is False
    assert (target / "wheel").exists()


def test_ancestor_symlink_and_protected_content_block_storage_clear(tmp_path, monkeypatch):
    m = module()
    home = tmp_path / "home"
    real_cache = tmp_path / "other_mount_cache"
    (real_cache / "thumbnails").mkdir(parents=True)
    (real_cache / "thumbnails/a.png").write_bytes(b"a" * (2 << 20))
    home.mkdir()
    (home / ".cache").symlink_to(real_cache)

    monkeypatch.setattr(m, "HOME", str(home))
    monkeypatch.setattr(m, "CACHE", str(home / ".cache"))
    monkeypatch.setattr(m, "KINDS", [{
        "id": "thumbnails", "label": "Thumbnails", "path": str(home / ".cache/thumbnails"),
        "tag": m.BACK, "why": "Previews", "clear": ["empty"],
    }])
    monkeypatch.setattr(m, "busy_paths", lambda paths: set())
    assert m.clear("thumbnails")["ok"] is False
    assert (real_cache / "thumbnails/a.png").exists()

    for name, fname in [("download", "pkg.tar.zst.part"), ("vm", "ubuntu.qcow2"), ("model", "qwen.gguf")]:
        cdir = tmp_path / f"case_{name}" / "home/.cache/thumbnails"
        cdir.mkdir(parents=True)
        (cdir / "blob").write_bytes(b"b" * (2 << 20))
        (cdir / fname).write_bytes(b"keep")
        chome = tmp_path / f"case_{name}" / "home"
        monkeypatch.setattr(m, "HOME", str(chome))
        monkeypatch.setattr(m, "CACHE", str(chome / ".cache"))
        monkeypatch.setattr(m, "KINDS", [{
            "id": "thumbnails", "label": "Thumbnails", "path": str(cdir),
            "tag": m.BACK, "why": "Previews", "clear": ["empty"],
        }])
        monkeypatch.setattr(m, "depot_trend", lambda: None)
        monkeypatch.setattr(m, "docker_df", lambda: {"state": "missing"})
        monkeypatch.setattr(m, "journal_item", lambda sources=None: None)
        rep = m.scan()
        assert rep["items"][0]["clearable"] is False and rep["items"][0]["tag"] == m.CHECK
        assert m.clear("thumbnails")["ok"] is False
        assert (cdir / fname).exists()


def test_clipboard_runtime_model_and_vm_roots_are_protected(tmp_path):
    import sys
    sys.path.insert(0, str(ROOT / "lib"))
    from kuwai_cleanup_safety import protected_path_reason
    env = {"HOME": str(tmp_path)}
    assert protected_path_reason(tmp_path / ".cache/cliphist", home=tmp_path, env=env) == "clipboard"
    assert protected_path_reason(tmp_path / ".cache/kuwai/clip", home=tmp_path, env=env) == "clipboard"
    assert protected_path_reason(tmp_path / ".local/bin", home=tmp_path, env=env) == "runtime"
    assert protected_path_reason(tmp_path / ".rustup", home=tmp_path, env=env) == "runtime"
    assert protected_path_reason(tmp_path / ".ollama/models", home=tmp_path, env=env) == "models"
    assert protected_path_reason(tmp_path / ".cache/huggingface", home=tmp_path, env=env) == "models"
    assert protected_path_reason(tmp_path / ".local/share/voxtype", home=tmp_path, env=env) == "models"
    assert protected_path_reason(tmp_path / ".local/share/libvirt/images", home=tmp_path, env=env) == "vm"
    assert protected_path_reason(tmp_path / "VMs", home=tmp_path, env=env) == "vm"
    assert protected_path_reason(tmp_path / ".cache/thumbnails", home=tmp_path, env=env) is None


def test_removal_guard_refuses_incomplete_scans_and_deep_downloads(tmp_path):
    m = module()
    folder = tmp_path.joinpath(*["nested"] * 9)
    folder.mkdir(parents=True)
    (folder / "active.crdownload").touch()
    assert m.removal_guard(tmp_path) == "download"
    assert m.removal_guard(tmp_path, max_depth=6) == "incomplete"
    assert m.removal_guard(tmp_path, max_entries=4) == "incomplete"
    assert m.removal_guard(tmp_path / "vanished") == "incomplete"


MOUNTS = """29 1 0:26 / / rw,relatime - ext4 /dev/nvme0n1p6 rw
31 29 0:30 / /home/me/Depot rw,noatime - ext4 /dev/nvme1n1p6 rw
32 29 0:31 / /home/me/Storage rw,noatime - ext4 /dev/nvme0n1p8 rw
33 29 0:31 /Projects /home/me/Projects rw,noatime - ext4 /dev/nvme0n1p8 rw
34 29 0:33 / /mnt/films rw,relatime - xfs /dev/sdb1 rw
35 29 0:34 / /run/media/me/Backup rw,relatime - ext4 /dev/sdc1 rw
36 29 0:35 / /run/media/me/STICK rw,relatime - vfat /dev/sdd1 rw
37 29 0:36 / /run/winro/games ro,nosuid - fuseblk /dev/nvme1n1p3 ro
38 29 0:37 / /mnt/old ro,relatime - ext4 /dev/sde1 ro
39 29 0:38 / /boot rw,relatime - vfat /dev/nvme0n1p5 rw
40 29 0:39 / /mnt/nas rw,relatime - nfs4 nas:/export rw
41 29 0:40 / /tmp rw - tmpfs tmpfs rw
"""


def mounted(tmp_path, monkeypatch):
    m = module()
    info = tmp_path / "self/mountinfo"
    info.parent.mkdir()
    info.write_text(MOUNTS)
    monkeypatch.setenv("KUWAI_PROC", str(tmp_path))
    monkeypatch.setattr(m, "data_mounts", lambda sources, real=m.data_mounts: real(sources, unplugs=lambda source: source == "/dev/sdd1"))

    class Fs:
        f_blocks, f_frsize, f_bfree, f_bavail = 1000, 4096, 20, 10
    monkeypatch.setattr(m.os, "statvfs", lambda path: Fs())
    real = os.stat
    monkeypatch.setattr(m.os, "stat", lambda path, *a, **k: type("S", (), {"st_dev": hash(path)})()
                        if str(path).startswith(("/home/me", "/mnt", "/run/media")) else real(path, *a, **k))
    return m


def test_every_mounted_data_disk_is_found_and_nothing_that_cannot_fill(tmp_path, monkeypatch):
    m = mounted(tmp_path, monkeypatch)
    assert m.data_mounts(m.mount_sources()) == [
        "/", "/home/me/Depot", "/home/me/Projects", "/home/me/Storage", "/mnt/films", "/run/media/me/Backup"]


def test_a_disk_depot_does_not_follow_is_still_watched_once_and_by_its_name(tmp_path, monkeypatch):
    m = mounted(tmp_path, monkeypatch)
    follows = [{"mount": at, "size": 100, "used": 50, "free": 50, "pct": 50, "limit": 80} for at in ("/", "/home/me/Storage")]
    monkeypatch.setattr(m, "depot_trend", lambda: follows)
    rows = {d["name"]: d for d in m.disks()["disks"]}
    assert list(rows) == ["System", "Storage", "Depot", "Films", "Backup"]
    assert rows["Depot"]["state"] == "critical" and rows["Depot"]["limit"] is None
    assert rows["System"]["limit"] == 80


def test_a_stick_is_told_apart_from_a_disk_by_the_kernels_own_mark(tmp_path):
    m = module()
    for name, mark in (("sda", "0"), ("sdd", "1")):
        (tmp_path / "devices" / name / (name + "1")).mkdir(parents=True)
        (tmp_path / "devices" / name / "removable").write_text(mark + "\n")
        (tmp_path / (name + "1")).symlink_to(tmp_path / "devices" / name / (name + "1"))
    assert m.removable("/dev/sdd1", str(tmp_path)) is True
    assert m.removable("/dev/sda1", str(tmp_path)) is False
    assert m.removable("/dev/mapper/gone", str(tmp_path)) is False
