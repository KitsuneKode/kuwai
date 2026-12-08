"""kuwai-activity: apps by systemd unit, from fake cgroup and proc trees; kuwai-procs --end-unit."""
import importlib.machinery
import importlib.util
import json
import os
import signal
import subprocess
import sys
import time
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parent.parent
ACTIVITY = ROOT / "bin/kuwai-activity"
PROCS = ROOT / "bin/kuwai-procs"


def load(path, name):
    loader = importlib.machinery.SourceFileLoader(name, str(path))
    spec = importlib.util.spec_from_loader(name, loader)
    m = importlib.util.module_from_spec(spec)
    loader.exec_module(m)
    return m


@pytest.fixture(scope="module")
def activity():
    return load(ACTIVITY, "activity_fixture")


@pytest.fixture(scope="module")
def procs():
    return load(PROCS, "procs_fixture")


class World:
    def __init__(self, base):
        self.cg = base / "cg"
        self.proc = base / "proc"
        (self.cg / "app.slice").mkdir(parents=True)
        self.proc.mkdir()

    def unit(self, name, usec, pids, slice="app.slice"):
        d = self.cg / slice / name
        d.mkdir(parents=True, exist_ok=True)
        (d / "cpu.stat").write_text("usage_usec %d\nuser_usec 0\nsystem_usec 0\n" % usec)
        (d / "cgroup.procs").write_text("".join("%d\n" % p for p in pids))
        return d

    def process(self, pid, comm, ppid=1, start=100, pss_kb=None, rss_pages=0, cmd=None, ticks=0, anon_kb=None, shmem_kb=0, swap_kb=0):
        d = self.proc / str(pid)
        d.mkdir(exist_ok=True)
        (d / "comm").write_text(comm + "\n")
        (d / "cmdline").write_bytes((cmd or comm).replace(" ", "\0").encode() + b"\0")
        fields = ["S", str(ppid)] + ["0"] * 17 + [str(start), "0", str(rss_pages)]
        fields[11] = str(ticks)
        (d / "stat").write_text("%d (%s) %s\n" % (pid, comm, " ".join(fields)))
        if pss_kb is not None:
            rollup = "Rss: 1 kB\nPss:   %d kB\n" % pss_kb
            if anon_kb is not None:
                rollup += "Pss_Anon: %d kB\nPss_File: %d kB\nPss_Shmem: %d kB\nSwapPss: %d kB\n" % (
                    anon_kb, pss_kb - anon_kb - shmem_kb, shmem_kb, swap_kb)
            (d / "smaps_rollup").write_text(rollup)

    def session(self, pids, name="session-4.scope"):
        d = self.cg.parent / name
        d.mkdir(exist_ok=True)
        (d / "cgroup.procs").write_text("".join("%d\n" % p for p in pids))
        return d

    def sampler(self, activity, mem_every=5.0):
        return activity.Sampler(str(self.cg), str(self.proc), 8, mem_every)


@pytest.fixture
def world(tmp_path):
    return World(tmp_path)


def by_unit(frame):
    return {u["unit"]: u for u in frame["units"]}


def test_unit_names_give_the_launcher_and_the_application(procs):
    cases = {
        "app-com.t3tools.T3Code-7010.scope": ("", "com.t3tools.T3Code"),
        "app-cursor-868066.scope": ("", "cursor"),
        "app-gnome-org.gnome.Nautilus-1234.scope": ("gnome", "org.gnome.Nautilus"),
        "app-Hyprland-zen\\x2dbrowser-2345.scope": ("Hyprland", "zen-browser"),
        "app-org.mozilla.firefox@autostart.service": ("", "org.mozilla.firefox"),
        "app-flatpak-org.foo.Bar-99.scope": ("flatpak", "org.foo.Bar"),
        "run-p123-i124.service": ("", ""),
    }
    for name, want in cases.items():
        assert procs.unit_app(name) == want, name


def test_cpu_is_the_unit_usage_over_the_time_between_two_readings(activity, world):
    world.process(10, "kitty")
    world.process(11, "zsh", ppid=10, start=101)
    world.unit("app-kitty-1.scope", 1_000_000, [10, 11])
    s = world.sampler(activity)
    first = by_unit(s.sample(now=0.0))
    assert first["app-kitty-1.scope"]["cpu"] == 0.0
    world.unit("app-kitty-1.scope", 1_500_000, [10, 11])
    frame = s.sample(now=1.0)
    assert by_unit(frame)["app-kitty-1.scope"]["cpu"] == 50.0
    assert frame["cpus"] == 8
    world.unit("app-kitty-1.scope", 3_700_000, [10, 11])
    assert by_unit(s.sample(now=2.0))["app-kitty-1.scope"]["cpu"] == 220.0


def test_the_share_follows_the_real_time_between_readings(activity, world):
    world.process(10, "kitty")
    world.unit("app-kitty-1.scope", 0, [10])
    s = world.sampler(activity)
    s.sample(now=0.0)
    world.unit("app-kitty-1.scope", 500_000, [10])
    assert by_unit(s.sample(now=2.0))["app-kitty-1.scope"]["cpu"] == 25.0


def test_a_counter_that_goes_backwards_reads_zero_not_negative(activity, world):
    world.process(10, "kitty")
    world.unit("app-kitty-1.scope", 9_000_000, [10])
    s = world.sampler(activity)
    s.sample(now=0.0)
    world.unit("app-kitty-1.scope", 1_000, [10])
    assert by_unit(s.sample(now=1.0))["app-kitty-1.scope"]["cpu"] == 0.0


def test_a_scope_that_vanishes_between_readings_is_left_out_and_forgotten(activity, world):
    world.process(10, "kitty")
    world.process(20, "mpv")
    world.unit("app-kitty-1.scope", 0, [10])
    gone = world.unit("app-mpv-2.scope", 0, [20])
    s = world.sampler(activity)
    s.sample(now=0.0)
    (gone / "cpu.stat").unlink()
    frame = s.sample(now=1.0)
    assert list(by_unit(frame)) == ["app-kitty-1.scope"]
    assert "app-mpv-2.scope" not in s.last and "app-mpv-2.scope" not in s.facts
    (gone / "cpu.stat").write_text("usage_usec 5\n")
    again = by_unit(s.sample(now=2.0))["app-mpv-2.scope"]
    assert again["cpu"] == 0.0, "a unit that comes back starts from nothing, not from before it left"


def test_a_scope_with_no_processes_is_not_listed(activity, world):
    world.unit("app-empty-3.scope", 0, [])
    assert world.sampler(activity).sample(now=0.0)["units"] == []


def test_a_process_that_exits_mid_sample_does_not_break_the_unit(activity, world):
    world.process(10, "kitty")
    world.unit("app-kitty-1.scope", 0, [10, 99])
    row = by_unit(world.sampler(activity).sample(now=0.0))["app-kitty-1.scope"]
    assert row["main"] == "kitty" and row["procs"] == 2


def test_memory_is_the_sum_of_proportional_sizes(activity, world):
    world.process(10, "firefox", pss_kb=1000)
    world.process(11, "Web Content", ppid=10, start=101, pss_kb=2000)
    world.process(12, "Web Content", ppid=10, start=102, pss_kb=500)
    world.unit("app-firefox-1.scope", 0, [10, 11, 12])
    row = by_unit(world.sampler(activity).sample(now=0.0))["app-firefox-1.scope"]
    assert row["mem"] == 3500 * 1024
    assert row["procs"] == 3


def test_a_process_that_hides_its_map_counts_its_resident_pages(activity, world):
    world.process(10, "cursor", pss_kb=None, rss_pages=250)
    world.unit("app-cursor-1.scope", 0, [10])
    row = by_unit(world.sampler(activity).sample(now=0.0))["app-cursor-1.scope"]
    assert row["mem"] == 250 * os.sysconf("SC_PAGE_SIZE")


def test_memory_is_read_on_the_slow_beat_and_carried_between(activity, world):
    world.process(10, "kitty", pss_kb=1000)
    world.unit("app-kitty-1.scope", 0, [10])
    s = world.sampler(activity, mem_every=5.0)
    assert by_unit(s.sample(now=0.0))["app-kitty-1.scope"]["mem"] == 1000 * 1024
    world.process(10, "kitty", pss_kb=9000)
    assert by_unit(s.sample(now=1.0))["app-kitty-1.scope"]["mem"] == 1000 * 1024
    assert by_unit(s.sample(now=4.9))["app-kitty-1.scope"]["mem"] == 1000 * 1024
    assert by_unit(s.sample(now=5.1))["app-kitty-1.scope"]["mem"] == 9000 * 1024


def test_the_main_process_is_the_one_whose_parent_is_not_in_the_unit(activity, world):
    world.process(30, "helper", ppid=20, start=300)
    world.process(20, "zen-bin", ppid=1, start=200)
    world.process(31, "helper", ppid=20, start=301)
    world.unit("app-zen-1.scope", 0, [30, 20, 31])
    row = by_unit(world.sampler(activity).sample(now=0.0))["app-zen-1.scope"]
    assert row["pid"] == 20 and row["main"] == "zen-bin" and row["start"] == 200
    assert row["id"] == "zen" and row["label"] == "Zen"


def test_a_long_command_name_is_read_in_full_from_the_command_line(activity, world):
    world.process(10, "quickshell-long", cmd="/usr/bin/quickshell-long-name -p x")
    world.unit("app-q-1.scope", 0, [10])
    assert by_unit(world.sampler(activity).sample(now=0.0))["app-q-1.scope"]["main"] == "quickshell-long-name"


def test_nested_cgroups_count_with_their_unit(activity, world):
    world.process(10, "podman")
    world.process(11, "conmon", ppid=10, start=101)
    d = world.unit("app-podman-1.scope", 0, [10])
    (d / "sub").mkdir()
    (d / "sub" / "cgroup.procs").write_text("11\n")
    assert by_unit(world.sampler(activity).sample(now=0.0))["app-podman-1.scope"]["procs"] == 2


def test_units_the_session_lives_on_are_marked_protected(activity, world):
    world.process(1, "pipewire")
    world.unit("app-pipewire-1.scope", 0, [1])
    world.process(2, "kitty")
    world.process(3, "ssh-agent", ppid=2, start=101)
    world.unit("app-kitty-2.scope", 0, [2, 3])
    world.process(4, "qs")
    world.unit("app-kuwai\\x2dshell-4.scope", 0, [4])
    world.process(5, "xdg-desktop-por")
    world.unit("app-org.freedesktop.impl.portal.desktop.gtk-5.scope", 0, [5])
    world.process(6, "mpv")
    world.unit("app-mpv-6.scope", 0, [6])
    rows = by_unit(world.sampler(activity).sample(now=0.0))
    assert {k: v["protected"] for k, v in rows.items()} == {
        "app-pipewire-1.scope": True,
        "app-kitty-2.scope": True,
        "app-kuwai\\x2dshell-4.scope": True,
        "app-org.freedesktop.impl.portal.desktop.gtk-5.scope": True,
        "app-mpv-6.scope": False,
    }


def test_the_unit_this_helper_runs_in_is_protected(activity, world, monkeypatch):
    world.process(10, "mpv")
    world.unit("app-mpv-1.scope", 0, [10])
    s = world.sampler(activity)
    s.own = "app-mpv-1.scope"
    assert by_unit(s.sample(now=0.0))["app-mpv-1.scope"]["protected"] is True


def test_slices_are_searched_but_the_sessions_are_not(activity, world):
    world.process(10, "mpv")
    world.process(11, "dunst")
    world.unit("app-mpv-1.scope", 0, [10], slice="app-graphical.slice")
    world.unit("app-dunst-1.scope", 0, [11], slice="session.slice")
    world.unit("app-nested-2.scope", 0, [10], slice="app.slice/app-t3code.slice/app-t3code-agents.slice")
    names = sorted(by_unit(world.sampler(activity).sample(now=0.0)))
    assert names == ["app-mpv-1.scope", "app-nested-2.scope"]


def test_an_app_the_shell_opened_is_named_by_its_main_process(activity, world):
    world.process(10, "mpv", cmd="/usr/bin/mpv --x")
    world.unit("run-p10-i11.service", 0, [10])
    row = by_unit(world.sampler(activity).sample(now=0.0))["run-p10-i11.service"]
    assert row["id"] == "mpv" and row["label"] == "Mpv" and row["launcher"] == ""


def test_plain_services_are_not_apps(activity, world):
    world.process(10, "voxtype")
    world.unit("voxtype.service", 0, [10])
    assert world.sampler(activity).sample(now=0.0)["units"] == []


def test_the_stream_is_json_lines_and_ends_with_its_frames(world):
    world.process(10, "kitty", pss_kb=100)
    world.unit("app-kitty-1.scope", 100, [10])
    out = subprocess.run([sys.executable, str(ACTIVITY), "--cgroup-root", str(world.cg), "--proc-root", str(world.proc),
                          "--first", "0.05", "--interval", "0.05", "--frames", "3", "--cpus", "4"],
                         capture_output=True, text=True, timeout=10)
    lines = out.stdout.splitlines()
    assert out.returncode == 0 and len(lines) == 3
    frame = json.loads(lines[0])
    assert frame["cpus"] == 4 and frame["units"][0]["unit"] == "app-kitty-1.scope"
    assert set(frame["units"][0]) == {"key", "kind", "unit", "id", "launcher", "label", "main", "pid", "start", "protected",
                                      "mem", "swap", "procs", "agents", "cpu", "children"}
    assert frame["units"][0]["children"] == [{"pid": 10, "start": 100, "comm": "kitty", "cpu": 0.0, "mem": 100 * 1024,
                                              "protected": False}]


def test_the_stream_stops_when_the_reader_goes_away(world):
    world.process(10, "kitty")
    world.unit("app-kitty-1.scope", 100, [10])
    p = subprocess.Popen([sys.executable, str(ACTIVITY), "--cgroup-root", str(world.cg), "--proc-root", str(world.proc),
                          "--first", "0.05", "--interval", "0.05"], stdout=subprocess.PIPE, text=True)
    p.stdout.readline()
    p.stdout.close()
    assert p.wait(timeout=5) == 0


def test_it_ends_on_the_terminate_signal_while_waiting(world):
    p = subprocess.Popen([sys.executable, str(ACTIVITY), "--cgroup-root", str(world.cg), "--proc-root", str(world.proc),
                          "--interval", "30", "--first", "30"], stdout=subprocess.PIPE)
    time.sleep(0.3)
    p.send_signal(signal.SIGTERM)
    assert p.wait(timeout=5) == -signal.SIGTERM


def end_unit(world, unit, *flags):
    r = subprocess.run([str(PROCS), "--end-unit", unit, "--cgroup-root", str(world.cg), *flags],
                       capture_output=True, text=True, timeout=15)
    return json.loads(r.stdout)


def reap(procs_):
    for p in procs_:
        try:
            p.kill()
        except OSError:
            pass
        p.wait()


def test_stop_ends_every_process_of_the_unit_and_nothing_else(world):
    inside = [subprocess.Popen(["sleep", "30"]) for _ in range(3)]
    outside = subprocess.Popen(["sleep", "30"])
    try:
        world.unit("app-sleeper-1.scope", 0, [p.pid for p in inside])
        waiter = [subprocess.Popen(["true"])]
        out = end_unit_with_reaping(world, "app-sleeper-1.scope", inside)
        assert out == {"ok": True, "gone": True}
        assert outside.poll() is None
        reap(waiter)
    finally:
        reap(inside + [outside])


def end_unit_with_reaping(world, unit, children, *flags):
    import threading
    result = {}

    def run():
        result["out"] = end_unit(world, unit, *flags)

    t = threading.Thread(target=run)
    t.start()
    deadline = time.monotonic() + 10
    while t.is_alive() and time.monotonic() < deadline:
        for c in children:
            c.poll()
        time.sleep(0.05)
    t.join(timeout=1)
    return result["out"]


def test_stop_reports_an_app_that_ignores_it_and_force_ends_it(world):
    p = subprocess.Popen(["sh", "-c", 'trap "" TERM; i=0; while [ $i -lt 120 ]; do sleep 1; i=$((i+1)); done'])
    try:
        time.sleep(0.2)
        world.unit("app-stubborn-1.scope", 0, [p.pid])
        out = end_unit_with_reaping(world, "app-stubborn-1.scope", [p])
        assert out == {"ok": True, "gone": False, "why": "it's still running; force quit ends it"}
        assert p.poll() is None
        out = end_unit_with_reaping(world, "app-stubborn-1.scope", [p], "--force")
        assert out == {"ok": True, "gone": True}
    finally:
        reap([p])


def test_a_unit_with_a_session_process_is_refused(world, tmp_path):
    fake = tmp_path / "pipewire"
    fake.write_bytes(Path("/usr/bin/sleep").read_bytes())
    fake.chmod(0o755)
    p = subprocess.Popen([str(fake), "30"])
    try:
        world.unit("app-audio-1.scope", 0, [p.pid])
        out = end_unit(world, "app-audio-1.scope", "--force")
        assert out["ok"] is False and "session" in out["why"]
        assert p.poll() is None
    finally:
        reap([p])


def test_the_shells_own_and_portal_units_are_refused_by_name(world):
    p = subprocess.Popen(["sleep", "30"])
    try:
        for unit in ("app-kuwai\\x2dshell-1.scope", "app-org.freedesktop.portal.Desktop-2.scope"):
            world.unit(unit, 0, [p.pid])
            out = end_unit(world, unit)
            assert out["ok"] is False and "session" in out["why"], unit
        assert p.poll() is None
    finally:
        reap([p])


def test_a_unit_holding_the_launcher_is_refused(world):
    holder = subprocess.Popen([sys.executable, "-c", (
        "import subprocess, sys, json\n"
        "r = subprocess.run([sys.argv[1], '--end-unit', 'app-me-1.scope', '--cgroup-root', sys.argv[2]], capture_output=True, text=True)\n"
        "print(r.stdout)\n"), str(PROCS), str(world.cg)], stdout=subprocess.PIPE, text=True)
    try:
        world.unit("app-me-1.scope", 0, [holder.pid])
        out = json.loads(holder.communicate(timeout=10)[0])
        assert out["ok"] is False and "launcher" in out["why"]
    finally:
        reap([holder])


def test_what_is_not_an_app_unit_is_never_touched(world):
    p = subprocess.Popen(["sleep", "30"])
    try:
        world.unit("voxtype.service", 0, [p.pid])
        for name in ("voxtype.service", "../../init.scope", "app-x/../y.scope", ""):
            assert end_unit(world, name)["ok"] is False
        assert p.poll() is None
    finally:
        reap([p])


def test_a_unit_that_is_already_gone_is_not_an_error(world):
    assert end_unit(world, "app-nothing-9.scope") == {"ok": True, "why": "already gone"}


def by_key(frame):
    return {u["key"]: u for u in frame["units"]}


def test_memory_is_what_cannot_be_dropped_and_swap_is_counted_apart(activity, world):
    world.process(10, "zen-bin", pss_kb=3000, anon_kb=1800, shmem_kb=200, swap_kb=5000)
    world.unit("app-zen-1.scope", 0, [10])
    row = by_unit(world.sampler(activity).sample(now=0.0))["app-zen-1.scope"]
    assert row["mem"] == 2000 * 1024, "mapped files are the kernel's cache, not used memory"
    assert row["swap"] == 5000 * 1024


def test_what_the_compositor_started_is_an_app_and_the_compositor_is_the_session(activity, world):
    world.process(2530, "Hyprland", start=50, pss_kb=300)
    world.process(2832, "Xwayland", ppid=2530, start=60, pss_kb=10)
    world.process(3000, "zen-bin", ppid=2530, start=900, pss_kb=700)
    world.process(3001, "Web Content", ppid=3000, start=901, pss_kb=50)
    world.process(4000, "zapzap", ppid=1, start=950, pss_kb=70)
    world.process(4001, "QtWebEngineProcess", ppid=4000, start=951, pss_kb=130)
    world.process(4002, "QtWebEngineProcess", ppid=4001, start=952, pss_kb=8)
    world.session([2530, 2832, 3000, 3001, 4000, 4001, 4002])
    rows = by_key(world.sampler(activity).sample(now=0.0))
    assert set(rows) == {"session:session-4.scope", "tree:3000:900", "tree:4000:950"}
    hypr = rows["session:session-4.scope"]
    assert (hypr["label"], hypr["kind"], hypr["protected"], hypr["procs"], hypr["mem"]) == ("Hyprland", "session", True, 2, 310 * 1024)
    zen = rows["tree:3000:900"]
    assert (zen["label"], zen["kind"], zen["unit"], zen["pid"], zen["start"], zen["procs"], zen["protected"]) == ("Zen", "tree", "", 3000, 900, 2, False)
    assert rows["tree:4000:950"]["label"] == "ZapZap" and rows["tree:4000:950"]["procs"] == 3, "a web view belongs to the app that opened it"


def test_a_programs_cpu_is_its_processes_clock_between_readings(activity, world):
    world.process(2530, "Hyprland", start=50)
    world.process(3000, "zen-bin", ppid=2530, start=900, ticks=100)
    world.process(3001, "Web Content", ppid=3000, start=901, ticks=0)
    world.session([2530, 3000, 3001])
    s = world.sampler(activity)
    assert by_key(s.sample(now=0.0))["tree:3000:900"]["cpu"] == 0.0
    tick = activity.P.TICK
    world.process(3000, "zen-bin", ppid=2530, start=900, ticks=100 + tick // 2)
    world.process(3001, "Web Content", ppid=3000, start=901, ticks=tick)
    assert by_key(s.sample(now=1.0))["tree:3000:900"]["cpu"] == 150.0
    world.process(3001, "Web Content", ppid=3000, start=999, ticks=0)
    assert by_key(s.sample(now=2.0))["tree:3000:900"]["cpu"] == 0.0, "a reused number starts from nothing"


def test_a_scope_an_app_made_for_its_children_counts_with_the_app(activity, world):
    world.process(10, "kitty", start=100, pss_kb=200)
    world.process(20, "zsh", ppid=10, start=110, pss_kb=5)
    world.process(21, "nvim", ppid=20, start=120, pss_kb=40)
    world.unit("run-p10-i11.scope", 1_000_000, [10])
    world.unit("kitty-10-0.scope", 2_000_000, [20, 21])
    s = world.sampler(activity)
    s.sample(now=0.0)
    world.unit("run-p10-i11.scope", 1_100_000, [10])
    world.unit("kitty-10-0.scope", 2_400_000, [20, 21])
    rows = by_key(s.sample(now=1.0))
    assert list(rows) == ["run-p10-i11.scope"]
    kitty = rows["run-p10-i11.scope"]
    assert (kitty["label"], kitty["procs"], kitty["mem"], kitty["cpu"], kitty["agents"]) == ("Kitty", 3, 245 * 1024, 50.0, 0)


def test_an_editors_agents_count_with_the_editor_and_are_counted(activity, world):
    world.process(100, "t3code", start=10, pss_kb=600)
    world.process(200, "claude", ppid=100, start=20, pss_kb=300)
    world.process(201, "python3", ppid=200, start=21, pss_kb=100)
    world.process(202, "python3", ppid=1, start=22, pss_kb=10)
    world.process(300, "claude", ppid=100, start=30, pss_kb=250)
    world.unit("app-com.t3tools.T3Code-100.scope", 0, [100])
    world.unit("t3code-claude-1a2b.scope", 0, [200, 201, 202], slice="app.slice/app-t3code.slice/app-t3code-agents.slice")
    world.unit("t3code-claude-3c4d.scope", 0, [300], slice="app.slice/app-t3code.slice/app-t3code-agents.slice")
    rows = by_key(world.sampler(activity).sample(now=0.0))
    assert list(rows) == ["app-com.t3tools.T3Code-100.scope"]
    t3 = rows["app-com.t3tools.T3Code-100.scope"]
    assert (t3["label"], t3["agents"], t3["procs"], t3["mem"]) == ("T3 Code", 2, 5, 1260 * 1024)


def test_an_agent_whose_parent_is_gone_is_its_own_app(activity, world):
    world.process(400, "codex", ppid=1, start=10, pss_kb=40)
    world.unit("kitty-999-11.scope", 0, [400])
    row = by_key(world.sampler(activity).sample(now=0.0))["kitty-999-11.scope"]
    assert (row["label"], row["kind"], row["unit"]) == ("Codex", "unit", "kitty-999-11.scope")


def test_the_managers_own_scope_is_never_an_app(activity, world):
    world.process(10, "systemd")
    world.unit("init.scope", 0, [10], slice="")
    assert world.sampler(activity).sample(now=0.0)["units"] == []


def test_memory_by_app_counts_services_and_merges_one_name(activity, world):
    world.process(10, "qs", pss_kb=400, anon_kb=300, swap_kb=100)
    world.process(11, "python3", ppid=10, start=101, pss_kb=20, anon_kb=20)
    world.process(12, "python3", start=102, pss_kb=30, anon_kb=30)
    world.process(13, "ollama", start=103, pss_kb=800, anon_kb=780)
    world.process(14, "kitty", start=104, pss_kb=60, anon_kb=60)
    world.process(15, "zsh", start=105, pss_kb=6, anon_kb=6)
    world.unit("kuwai-shell.service", 0, [10, 11], slice="session.slice")
    world.unit("kuwai-screentime.service", 0, [12], slice="background.slice")
    world.unit("ollama.service", 0, [13])
    world.unit("app-kitty-1.scope", 0, [14])
    world.unit("kitty-3509781-129.scope", 0, [15])
    frame = activity.Sampler(str(world.cg), str(world.proc), 8, 5.0, services=True).sample(now=0.0)
    apps = activity.by_app(frame)
    assert apps == [
        {"app": "Ollama", "mb": round(780 / 1024), "swapMb": 0, "count": 1},
        {"app": "kuwai", "mb": round(350 / 1024), "swapMb": 0, "count": 3},
        {"app": "Kitty", "mb": round(66 / 1024), "swapMb": 0, "count": 2},
    ]
    assert world.sampler(activity).sample(now=0.0)["units"][0]["unit"] == "app-kitty-1.scope", "the Activity tab still lists apps, not services"


def test_names_people_use(activity):
    assert activity.label_of("com.t3tools.T3Code", "t3code") == "T3 Code"
    assert activity.label_of("chatgpt", "ChatGPT") == "ChatGPT"
    assert activity.label_of("", "zen-bin") == "Zen"
    assert activity.label_of("org.gnome.TextEditor", "gnome-text-editor") == "Text Editor"
    assert activity.label_of("", "start-hyprland") == "Hyprland"
    assert activity.label_of("kuwai-shell", "qs") == "kuwai"
    assert activity.label_of("mpv", "mpv") == "Mpv"


def test_stop_ends_a_scope_an_app_made_but_never_the_managers_own(world):
    inside = [subprocess.Popen(["sleep", "30"])]
    try:
        world.unit("kitty-1-0.scope", 0, [p.pid for p in inside])
        assert end_unit_with_reaping(world, "kitty-1-0.scope", inside) == {"ok": True, "gone": True}
    finally:
        reap(inside)
    p = subprocess.Popen(["sleep", "30"])
    try:
        world.unit("init.scope", 0, [p.pid])
        assert end_unit(world, "init.scope")["ok"] is False
        assert p.poll() is None
    finally:
        reap([p])


def test_by_app_prints_the_overview_list(world):
    world.process(10, "ollama", pss_kb=2048, anon_kb=2048, swap_kb=1024)
    world.unit("ollama.service", 0, [10])
    out = subprocess.run([sys.executable, str(ACTIVITY), "--by-app", "--cgroup-root", str(world.cg), "--proc-root", str(world.proc)],
                         capture_output=True, text=True, timeout=10)
    assert out.returncode == 0
    assert json.loads(out.stdout) == [{"app": "Ollama", "mb": 2, "swapMb": 1, "count": 1}]


def test_each_app_lists_its_busiest_processes_then_its_largest(activity, world):
    tick = activity.P.TICK
    for i in range(9):
        world.process(100 + i, "worker%d" % i, ppid=99 if i else 1, start=200 + i, pss_kb=10 * (i + 1))
    world.unit("app-builder-1.scope", 0, list(range(100, 109)))
    s = world.sampler(activity, mem_every=1.0)
    first = by_unit(s.sample(now=0.0))["app-builder-1.scope"]["children"]
    assert len(first) == activity.CHILDREN
    assert [c["pid"] for c in first] == [108, 107, 106, 105, 104, 103], "no clock yet: the largest first"
    assert all(set(c) == {"pid", "start", "comm", "cpu", "mem", "protected"} for c in first)
    world.process(101, "worker1", ppid=99, start=201, pss_kb=20, ticks=tick)
    world.process(102, "worker2", ppid=99, start=202, pss_kb=30, ticks=tick // 2)
    kids = by_unit(s.sample(now=1.0))["app-builder-1.scope"]["children"]
    assert [(c["pid"], c["cpu"]) for c in kids[:2]] == [(101, 100.0), (102, 50.0)], "the busiest first"
    assert kids[0] == {"pid": 101, "start": 201, "comm": "worker1", "cpu": 100.0, "mem": 20 * 1024, "protected": False}


def test_children_are_carried_between_slow_beats_and_marked_when_the_session_needs_them(activity, world):
    world.process(2530, "Hyprland", start=50, pss_kb=300)
    world.process(3000, "zen-bin", ppid=2530, start=900, pss_kb=700)
    world.session([2530, 3000])
    s = world.sampler(activity, mem_every=5.0)
    rows = by_key(s.sample(now=0.0))
    assert rows["session:session-4.scope"]["children"][0]["protected"] is True
    assert [c["pid"] for c in rows["tree:3000:900"]["children"]] == [3000]
    world.process(3001, "Web Content", ppid=3000, start=901, pss_kb=50)
    world.session([2530, 3000, 3001])
    rows = by_key(s.sample(now=1.0))
    assert [c["pid"] for c in rows["tree:3000:900"]["children"]] == [3000], "between beats the list is carried"


def test_memory_by_app_reads_no_children(activity, world):
    world.process(10, "kitty", pss_kb=100)
    world.unit("app-kitty-1.scope", 0, [10])
    frame = activity.Sampler(str(world.cg), str(world.proc), 8, 5.0, services=True).sample(now=0.0)
    assert by_unit(frame)["app-kitty-1.scope"]["children"] == []
