"""What is running, as rows a person knows: lib/tasks from made-up cgroups, processes and sockets."""
import json
import os
import signal
import subprocess
import sys
import time

import pytest
from taskworld import PAGE, ROOT, TICK, World

from tasks import containers, names, ports
from tasks.rows import CHILDREN, Sampler, by_app

ACTIVITY = ROOT / "bin/kuwai-activity"
KEYS = {"key", "kind", "section", "unit", "units", "id", "launcher", "label", "what", "project", "copy", "inside", "from", "about", "holds",
        "ports", "cpu", "mem", "swap", "procs", "agents", "age", "restarts", "uid", "windows", "current", "guard", "why", "protected",
        "pid", "start", "main", "children", "members"}


@pytest.fixture
def world(tmp_path):
    return World(tmp_path)


def test_unit_names_give_the_launcher_and_the_application():
    for name, want in {
        "app-com.t3tools.T3Code-7010.scope": ("", "com.t3tools.T3Code"),
        "app-gnome-org.gnome.Nautilus-1234.scope": ("gnome", "org.gnome.Nautilus"),
        "app-Hyprland-zen\\x2dbrowser-2345.scope": ("Hyprland", "zen-browser"),
        "app-org.mozilla.firefox@autostart.service": ("", "org.mozilla.firefox"),
        "run-p123-i124.service": ("", ""),
    }.items():
        assert names.unit_app(name) == want, name


def test_names_people_use():
    assert names.label_of("com.t3tools.T3Code", "t3code") == "T3 Code"
    assert names.label_of("", "zen-bin") == "Zen"
    assert names.label_of("org.gnome.TextEditor", "gnome-text-editor") == "Text Editor"
    assert names.label_of("kuwai-shell", "qs") == "kuwai"
    assert names.service_label("at-spi-dbus-bus.service") == "At spi dbus bus"
    assert names.service_label("kuwai-feeds.service") == "kuwai feeds"
    assert names.service_label("ollama.service") == "Ollama"


def test_cpu_is_the_units_use_over_the_real_time_and_unknown_at_first(world):
    world.process(10, "kitty")
    world.unit("app-kitty-1.scope", [10], usec=1_000_000)
    s = world.sampler()

    def cpu(now):
        return s.sample(now=now)["units"][0]["cpu"]
    assert cpu(0.0) is None, "nothing to compare with yet is not zero"
    world.unit("app-kitty-1.scope", [10], usec=1_500_000)
    assert cpu(1.0) == 50.0
    world.unit("app-kitty-1.scope", [10], usec=5_900_000)
    assert cpu(3.0) == 220.0
    world.unit("app-kitty-1.scope", [10], usec=1)
    assert cpu(4.0) == 0.0, "a counter that goes backwards reads nothing, not less than nothing"


def test_a_programs_cpu_is_its_processes_clock_and_a_reused_number_starts_over(world):
    world.process(2530, "Hyprland", start=50)
    world.process(3000, "zen-bin", ppid=2530, start=900, ticks=100)
    world.session([2530, 3000])
    s = world.sampler()
    s.sample(now=0.0)
    world.process(3000, "zen-bin", ppid=2530, start=900, ticks=100 + TICK)
    assert {r["key"]: r["cpu"] for r in s.sample(now=1.0)["units"]}["tree:3000:900"] == 100.0
    world.process(3000, "zen-bin", ppid=2530, start=950, ticks=9 * TICK)
    assert {r["key"]: r["cpu"] for r in s.sample(now=2.0)["units"]}["tree:3000:950"] is None


def test_memory_is_what_cannot_be_dropped_and_swap_is_counted_apart(world):
    world.process(10, "zen-bin", pss=3000, anon=1800, shmem=200, swap=5000)
    world.process(11, "Web Content", ppid=10, start=101, pss=700)
    world.process(12, "hidden", ppid=10, start=102, rss=250)
    world.unit("app-zen-1.scope", [10, 11, 12])
    row = world.rows()["app-zen-1.scope"]
    assert row["mem"] == (2000 + 700) * 1024 + 250 * PAGE and row["swap"] == 5000 * 1024


def test_memory_is_read_on_the_slow_beat_and_only_where_it_moved(world, monkeypatch):
    from tasks import rows
    read = []
    monkeypatch.setattr(rows, "held", lambda root, pid, rss: (read.append(pid), (rss, 0))[1])
    world.process(10, "kitty", rss=100)
    world.process(11, "zsh", ppid=10, start=101, rss=100)
    world.unit("app-kitty-1.scope", [10, 11])
    s = world.sampler(mem_every=5.0)
    s.sample(now=0.0)
    world.process(10, "kitty", rss=900)
    s.sample(now=2.0)
    assert sorted(read) == [10, 11], "nothing is read again between beats"
    s.sample(now=5.1)
    assert sorted(read) == [10, 10, 11], "and on the beat only the one that grew"


def test_the_session_is_one_row_and_what_it_started_are_apps(world):
    world.process(2530, "Hyprland", start=50, pss=300)
    world.process(2832, "Xwayland", ppid=2530, start=60, pss=10)
    world.process(3000, "zen-bin", ppid=2530, start=900, pss=700)
    world.process(3001, "Web Content", ppid=3000, start=901, pss=50)
    world.session([2530, 2832, 3000, 3001])
    rows = world.rows()
    assert set(rows) == {"session:session-4.scope", "tree:3000:900"}
    hypr, zen = rows["session:session-4.scope"], rows["tree:3000:900"]
    assert (hypr["label"], hypr["section"], hypr["guard"], hypr["why"], hypr["procs"]) == ("Hyprland", "system", "no", "session", 2)
    assert (zen["label"], zen["section"], zen["procs"], zen["members"]) == ("Zen", "app", 2, ["3000:900", "3001:901"])


def test_what_an_app_opened_counts_with_it_and_its_agents_are_counted(world):
    world.process(100, "t3code", start=10, pss=600)
    world.process(200, "claude", ppid=100, start=20, pss=300)
    world.process(201, "python3", ppid=200, start=21, pss=100)
    world.process(300, "claude", ppid=100, start=30, pss=250)
    world.unit("app-com.t3tools.T3Code-100.scope", [100])
    world.unit("t3code-claude-1a2b.scope", [200, 201], slice="app.slice/app-t3code.slice")
    world.unit("t3code-claude-3c4d.scope", [300], slice="app.slice/app-t3code.slice")
    rows = world.rows()
    assert list(rows) == ["app-com.t3tools.T3Code-100.scope"]
    t3 = rows["app-com.t3tools.T3Code-100.scope"]
    assert (t3["label"], t3["agents"], t3["procs"], t3["mem"], len(t3["units"])) == ("T3 Code", 2, 4, 1250 * 1024, 3)
    assert (t3["guard"], t3["why"]) == ("ask", "agents")


def test_background_services_are_listed_and_those_the_session_needs_are_not_stoppable(world):
    for pid, name, unit, where in ((10, "ollama", "ollama.service", "app.slice"), (11, "pipewire", "pipewire.service", "session.slice"),
                                   (12, "qs", "kuwai-shell.service", "app.slice"), (13, "xdg-desktop-por", "xdg-desktop-portal.service", "app.slice"),
                                   (14, "ssh-agent", "agent.service", "app.slice")):
        world.process(pid, name)
        world.unit(unit, [pid], slice=where)
    rows = world.rows(describe=lambda wanted, mine: {"ollama.service": {"about": "Local models", "restarts": True}})
    assert {k: (r["section"], r["guard"], r["why"]) for k, r in rows.items()} == {
        "ollama.service": ("service", "ask", "service"), "pipewire.service": ("system", "no", "session"),
        "kuwai-shell.service": ("system", "no", "session"), "xdg-desktop-portal.service": ("system", "no", "session"),
        "agent.service": ("system", "no", "session")}
    assert rows["ollama.service"]["about"] == "Local models" and rows["ollama.service"]["restarts"] is True


def test_windows_the_one_in_use_and_terminals_are_asked_about(world):
    for pid, name in ((10, "mpv"), (11, "zen-bin"), (12, "kitty"), (13, "obs")):
        world.process(pid, name)
        world.unit("app-%s-%d.scope" % (name, pid), [pid])

    def told(views):
        return {r["main"]: (r["guard"], r["why"]) for r in world.rows(ask_windows=lambda: views).values()}
    assert told({10: {"count": 1, "current": False}, 11: {"count": 3, "current": True}}) == {
        "mpv": ("ask", "windows"), "zen-bin": ("ask", "current"), "kitty": ("ask", "terminal"), "obs": ("", "")}
    assert told(None)["obs"] == ("ask", "app"), "not knowing about windows is not the same as having none"


def test_a_server_is_a_row_of_its_own_with_its_project_and_who_started_it(world):
    web = world.project("shop", "web")
    world.process(100, "t3code", start=10)
    world.process(200, "claude", ppid=100, start=20)
    world.process(210, "zsh", ppid=200, start=30, cmd=["zsh", "-c", "npm run dev"], cwd=web)
    world.process(211, "npm", ppid=210, start=31, cmd="npm run dev", cwd=web)
    world.process(212, "node", ppid=211, start=32, cmd="node /shop/node_modules/next/dist/bin/next dev", cwd=web)
    world.process(213, "next-server (v1", ppid=212, start=33, cmd="next-server (v16.0.1)", cwd=web, pss=900)
    world.unit("app-com.t3tools.T3Code-100.scope", [100, 200, 210, 211, 212, 213])
    world.listen(3000, [213], host="00000000")
    world.listen(3773, [100])
    rows = world.rows()
    assert set(rows) == {"app-com.t3tools.T3Code-100.scope", "job:210:30"}
    job, app = rows["job:210:30"], rows["app-com.t3tools.T3Code-100.scope"]
    assert (job["label"], job["project"], job["inside"], job["from"], job["section"]) == ("Next.js", "shop", "web", "Claude", "server")
    assert job["ports"] == [{"port": 3000, "host": "0.0.0.0", "reach": "all"}]
    assert job["members"] == ["210:30", "211:31", "212:32", "213:33"], "the runner that would start it again goes with it"
    assert job["guard"] == "" and job["age"] == 999
    assert app["holds"] == 1 and app["procs"] == 2 and [p["port"] for p in app["ports"]] == [3773]


def test_freeing_a_port_never_means_stopping_the_app_it_was_started_in(world):
    world.process(100, "t3code", start=10)
    world.process(101, "node", ppid=100, start=11, cmd=["node", "/opt/t3/backend.mjs"])
    world.process(102, "helperd", ppid=100, start=12)
    world.process(200, "claude", ppid=100, start=20)
    world.process(201, "zsh", ppid=200, start=21, cmd=["zsh", "-c", "python3 -c serve"])
    world.process(202, "python3", ppid=201, start=22, cmd=["python3", "-c", "serve"])
    world.process(300, "gotool", ppid=1, start=30)
    world.unit("app-com.t3tools.T3Code-100.scope", [100, 101, 102, 200, 201, 202, 300])
    for port, pid in ((3773, 100), (3774, 101), (3775, 102), (8391, 202), (8392, 300), (45001, 200)):
        world.listen(port, [pid])
    rows = {k: sorted(p["port"] for p in r["ports"]) for k, r in world.rows().items()}
    assert rows == {"app-com.t3tools.T3Code-100.scope": [3773, 3774, 3775, 45001], "job:201:21": [8391], "job:300:30": [8392]}


def test_a_server_never_takes_the_shell_it_was_typed_in_or_a_supervisor(world):
    api = world.project("api")
    world.process(10, "kitty", start=10)
    world.process(20, "zsh", ppid=10, start=20, cmd="-zsh", cwd=api)
    world.process(30, "python3", ppid=20, start=30, cmd="python3 -m http.server 8080", cwd=api)
    world.process(40, "PM2 v5: God", ppid=20, start=40, cmd="PM2 v5: God Daemon")
    world.process(41, "node", ppid=40, start=41, cmd="node /api/server.js", cwd=api)
    world.unit("app-kitty-1.scope", [10, 20, 30, 40, 41])
    world.listen(8080, [30])
    world.listen(4000, [41])
    rows = world.rows()
    assert set(rows) == {"app-kitty-1.scope", "job:30:30", "job:41:41"}
    assert (rows["job:30:30"]["label"], rows["job:30:30"]["from"]) == ("Python file server", "Kitty")


def test_a_working_copy_is_told_by_its_project_and_branch(world):
    tree = world.worktree("shop", "t3-02f386c0-be5991b0468ba7a6", "t3/checkout-page")
    loose = world.worktree("shop", "review")
    places = names.Places(str(world.home))
    assert places.of(str(tree)) == {"project": "shop", "copy": "checkout-page", "inside": ""}
    assert places.of(str(loose)) == {"project": "shop", "copy": "review", "inside": ""}
    assert places.of(str(world.home)) == {"project": "", "copy": "", "inside": ""}, "a server run in the home folder is not a project of your name"
    assert places.of("/usr/share/x")["project"] == ""


def test_one_port_on_two_addresses_is_one_port_and_says_the_widest():
    assert ports.merge([{"port": 80, "host": "::1"}, {"port": 80, "host": "0.0.0.0"}, {"port": 40000, "host": "127.0.0.1"},
                        {"port": 22, "host": "192.168.1.5"}]) == [
        {"port": 22, "host": "192.168.1.5", "reach": "one"}, {"port": 80, "host": "0.0.0.0", "reach": "all"},
        {"port": 40000, "host": "127.0.0.1", "reach": "here"}]
    assert ports.reach("::") == "all" and ports.reach("::ffff:127.0.0.1") == "here"


def test_who_holds_a_port_is_looked_up_only_when_the_sockets_change(world, monkeypatch):
    world.process(10, "node")
    world.unit("app-x-1.scope", [10])
    world.listen(3000, [10])
    looked = []
    real = ports.owners
    monkeypatch.setattr(ports, "owners", lambda *a: (looked.append(1), real(*a))[1])
    s = world.sampler()
    for t in (0.0, 2.0, 4.0):
        s.sample(now=t)
    assert len(looked) == 1
    world.listen(3001, [10])
    s.sample(now=6.0)
    assert len(looked) == 2


def test_a_port_someone_else_holds_is_still_shown_and_says_so(world):
    world.listen(631, uid=0)
    world.listen(9999, uid=os.getuid())
    rows = world.rows()
    assert (rows["port:631:0"]["label"], rows["port:631:0"]["guard"], rows["port:631:0"]["why"]) == ("Printing", "no", "root")
    assert rows["port:9999:%d" % os.getuid()]["why"] == "hidden"


def test_a_container_has_its_name_its_image_and_its_published_ports(world):
    cid = "ab" * 32
    world.process(50, "postgres", start=60)
    world.process(51, "conmon", start=59)
    world.unit("libpod-%s.scope" % cid, [50], slice="user.slice")
    world.unit("libpod-conmon-%s.scope" % cid, [51], slice="user.slice")
    world.listen(5433, [51], host="00000000")
    asked = []

    def ask(engine):
        asked.append(engine)
        return containers.parse(json.dumps([{"Id": cid, "Names": ["shop-db"], "Image": "docker.io/library/postgres:17",
                                             "Ports": [{"host_ip": "", "host_port": 5433, "protocol": "tcp", "range": 1}],
                                             "Labels": {"com.docker.compose.project": "shop"}}]))
    s = world.sampler(ask_containers=ask)
    s.sample(now=0.0)
    rows = {r["key"]: r for r in s.sample(now=2.0)["units"]}
    row = rows["libpod-%s.scope" % cid]
    assert (row["label"], row["id"], row["project"], row["section"], row["engine"], row["cid"]) == ("shop-db", "postgres:17", "shop", "container", "podman", cid)
    assert row["ports"] == [{"port": 5433, "host": "0.0.0.0", "reach": "all"}] and row["guard"] == ""
    assert asked == ["podman"], "the engine is asked once for one set of containers"
    assert len(rows) == 1, "the container's own helper is not a row"
    world.unit("libpod-%s.scope" % cid, [], slice="user.slice")
    s.sample(now=4.0)
    assert asked == ["podman"], "and never when none is running"


def test_dockers_own_list_reads_the_same():
    got = containers.parse('{"ID":"abc","Names":"web","Image":"nginx","Ports":"0.0.0.0:8080->80/tcp, [::]:8080->80/tcp","Labels":"a=b"}\n')
    assert got["abc"]["name"] == "web" and {p["port"] for p in got["abc"]["ports"]} == {8080}


def test_each_row_lists_its_busiest_processes_then_its_largest(world):
    for i in range(CHILDREN + 3):
        world.process(100 + i, "worker%d" % i, ppid=99 if i else 1, start=200 + i, pss=10 * (i + 1))
    world.unit("app-builder-1.scope", range(100, 103 + CHILDREN))
    s = world.sampler()
    first = s.sample(now=0.0)["units"][0]["children"]
    assert [c["pid"] for c in first] == [102 + CHILDREN - i for i in range(CHILDREN)]
    world.process(101, "worker1", ppid=99, start=201, pss=20, ticks=TICK)
    kids = s.sample(now=1.0)["units"][0]["children"]
    assert kids[0] == {"pid": 101, "start": 201, "comm": "worker1", "cpu": 100.0, "mem": 20 * 1024, "protected": False}


def test_a_scope_with_nothing_in_it_and_the_managers_own_are_not_rows(world):
    world.process(10, "systemd")
    world.unit("init.scope", [10], slice="")
    world.unit("app-empty-3.scope", [])
    assert world.rows() == {}


def test_memory_by_app_is_the_overviews_list_and_asks_nobody(world):
    world.process(10, "qs", pss=409600, anon=307200, swap=102400)
    world.process(12, "python3", start=102, pss=30720, anon=30720)
    world.process(13, "ollama", start=103, pss=819200, anon=798720)
    world.unit("kuwai-shell.service", [10], slice="session.slice")
    world.unit("kuwai-screentime.service", [12], slice="background.slice")
    world.unit("ollama.service", [13])

    def never(*_):
        raise AssertionError("the overview asks neither the compositor nor systemd")
    s = Sampler(str(world.cg), str(world.proc), 8, 5.0, detail=False, describe=never, ask_windows=never, ask_containers=never)
    assert by_app(s.sample(now=0.0)) == [{"app": "Ollama", "mb": 780, "swapMb": 0, "count": 1},
                                         {"app": "kuwai", "mb": 330, "swapMb": 100, "count": 2}]


def stream(world, *flags):
    return [sys.executable, str(ACTIVITY), "--cgroup-root", str(world.cg), "--proc-root", str(world.proc), "--cpus", "4", *flags]


def test_the_stream_is_json_lines_the_first_at_once(world):
    world.process(10, "kitty", pss=100)
    world.unit("app-kitty-1.scope", [10])
    began = time.monotonic()
    out = subprocess.run(stream(world, "--first", "0.05", "--interval", "0.05", "--frames", "3"), capture_output=True, text=True, timeout=10)
    lines = [json.loads(x) for x in out.stdout.splitlines()]
    assert out.returncode == 0 and len(lines) == 3 and time.monotonic() - began < 5
    assert lines[0]["cpus"] == 4 and set(lines[0]["units"][0]) == KEYS
    assert lines[0]["units"][0]["cpu"] is None and lines[1]["units"][0]["cpu"] == 0.0


def test_the_stream_stops_when_the_reader_goes_away_or_it_is_told_to(world):
    p = subprocess.Popen(stream(world, "--first", "0.05", "--interval", "0.05"), stdout=subprocess.PIPE, text=True)
    p.stdout.readline()
    p.stdout.close()
    assert p.wait(timeout=5) == 0
    p = subprocess.Popen(stream(world, "--interval", "30", "--first", "30"), stdout=subprocess.PIPE)
    p.stdout.readline()
    p.send_signal(signal.SIGTERM)
    assert p.wait(timeout=5) == -signal.SIGTERM
    p.stdout.close()


def test_busy_socket_table_does_not_buffer_established_connections(tmp_path):
    import tracemalloc
    table = tmp_path / "net/tcp"
    table.parent.mkdir()
    entry = "0: 0100007F:1F90 00000000:0000 01 0 0 0 1000 0 42\n"
    table.write_text("header\n" + entry * 20000 + entry.replace(" 01 ", " 0A "))
    tracemalloc.start()
    try:
        assert ports.listeners(tmp_path) == {"42": {"port": 8080, "host": "127.0.0.1", "uid": 1000}}
        assert tracemalloc.get_traced_memory()[1] < 256 * 1024
    finally:
        tracemalloc.stop()
