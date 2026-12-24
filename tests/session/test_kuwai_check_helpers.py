"""The shell's long-running children kuwai-check should not call strays."""
import json
import re
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


def run_shots(tmp_path, missing):
    source = (ROOT / "bin/kuwai-check").read_text()
    setup = source[:source.index("read -r pid root")]
    shots = source[source.index("if [ $SHOTS = 1 ]; then"):]
    helpers = """
root=$HOME
KUWAI_ROOT=$HOME
git() { echo fixture; }
qs() {
    [[ "$1 $2 $3 $4 $5" == "ipc -p $root/shell call test" ]] || exit 2
    echo "$6" >> "$HOME/calls"
    if [[ $6 == "$MISSING" ]]; then echo "No such function" >&2; return 1; fi
}
sleep() { :; }
hyprctl() { echo '[{"name":"fake","x":0,"y":0,"width":1920,"height":1080,"scale":1}]'; }
"""
    picture = tmp_path / "bin/kuwai-uncover"
    picture.parent.mkdir()
    picture.write_text('#!/bin/sh\n[ "$1" = grim ] && echo captured > "$4"\n')
    picture.chmod(0o755)
    return subprocess.run(["bash", "-c", setup + helpers + shots, "kuwai-check", "--shots"],
                          env={"HOME": str(tmp_path), "PATH": "/usr/bin:/bin", "MISSING": missing},
                          capture_output=True, text=True)


def test_shots_stops_before_capture_on_compile_only_stable(tmp_path):
    result = run_shots(tmp_path, "clear")
    assert result.returncode == 1
    assert "stable" in result.stderr and "test compile" in result.stderr
    assert "dev tree" in result.stderr and "bin/kuwai-rehearse" in result.stderr
    assert "✓ shots" not in result.stdout
    assert not list(tmp_path.rglob("*.png"))


def test_shots_rejects_a_later_failed_mutator_and_clears_the_fixture(tmp_path):
    result = run_shots(tmp_path, "agents")
    assert result.returncode == 1
    assert "test agents" in result.stderr
    assert "✓ shots" not in result.stdout
    assert (tmp_path / "calls").read_text().splitlines()[-2:] == ["agents", "clear"]
    assert not list(tmp_path.rglob("agents-*.png"))


def test_shots_with_full_test_hook_captures_each_state(tmp_path):
    result = run_shots(tmp_path, "")
    assert result.returncode == 0, result.stderr
    assert "✓ shots: 7" in result.stdout
    assert len(list(tmp_path.rglob("*.png"))) == 7


def test_only_a_mapped_in_process_player_counts_as_video():
    source = (ROOT / "bin/kuwai-check").read_text()
    function = re.search(r"^shell_scene\(\) \{.*?^\}", source, re.M | re.S).group()

    def scene(*layers):
        data = {"monitor": {"levels": {"1": layers}}}
        return subprocess.run(["bash", "-c", function + "\nshell_scene 42"],
                              input=json.dumps(data), text=True, capture_output=True, check=True).stdout.strip()

    video = {"namespace": "kuwai.wallpaper-video", "pid": 42, "w": 2560, "h": 1440}
    still = dict(video, namespace="kuwai.wallpaper")
    assert scene(still, dict(video, pid=43), dict(video, w=1)) == ""
    assert scene(still, dict(video, namespace="kuwai.wallpaper-shader")) == "shader wallpaper"
    assert scene(still, video) == "video wallpaper"
    assert scene(video, dict(video, namespace="kuwai.screensaver")) == "screensaver"


def pattern():
    m = re.search(r"^expected='(.*)'$", (ROOT / "bin/kuwai-check").read_text(), re.M)
    assert m, "kuwai-check's expected-helper pattern"
    return m.group(1)


def matches(cmd):
    return subprocess.run(["grep", "-qE", pattern()], input=cmd, text=True).returncode == 0


def test_job_hold_only_expects_a_process_identity_watcher():
    prefix = "/usr/bin/python3 -I /home/u/.local/share/kuwai/lib/kuwai_job_hold.py "
    assert matches(prefix + "watch 899 452031 ")
    assert not matches(prefix + "watch 899 bad ")
    assert not matches(prefix + "watch 899 452031 extra ")
    assert not matches(prefix + "run -- sleep 3")


def test_the_lock_osd_brightness_watcher_is_expected():
    assert matches("/usr/bin/python3 /home/u/.local/share/kuwai/lib/brightness/brightness-client.py watch --part osd ")


def test_the_power_profile_watcher_is_expected():
    assert matches("python3 /home/u/.local/share/kuwai/bin/kuwai-power-watch /sys/firmware/acpi/platform_profile ")
    assert matches("/usr/bin/python3 /home/u/Projects/rice/bin/kuwai-power-watch /sys/firmware/acpi/platform_profile ")
    assert not matches("python3 /home/u/.local/share/kuwai/bin/kuwai-power-watch ")


def test_other_brightness_watchers_are_still_strays():
    assert not matches("/usr/bin/python3 /home/u/.local/share/kuwai/lib/brightness/brightness-client.py watch --part waybar ")
    assert not matches("/usr/bin/python3 /home/u/.local/share/kuwai/lib/brightness/brightness-client.py watch --part osd2 ")
    assert not matches("/usr/bin/python3 /home/u/.local/share/kuwai/lib/brightness/brightness-client.py watch --part osd extra ")
    assert not matches("/usr/bin/python3 /home/u/.local/share/kuwai/lib/brightness/brightness-client.py watch ")


def test_a_young_one_shot_brightness_call_is_not_a_stray_but_a_young_watcher_is():
    import re
    src = (Path(__file__).resolve().parents[2] / "bin/kuwai-check").read_text()
    line = next(l for l in src.splitlines() if '"$up" -lt 30' in l)
    pattern = re.search(r"grep -qE '([^']+)'", line).group(1)
    assert not re.search(pattern, "/usr/bin/python3 /x/lib/brightness/brightness-client.py status")
    assert re.search(pattern, "/usr/bin/python3 /x/lib/brightness/brightness-client.py watch --part waybar")
    assert re.search(pattern, "/x/bin/kuwai-render --open")


def unit_pss(procs, proc):
    source = (ROOT / "bin/kuwai-check").read_text()
    function = re.search(r"^unit_pss\(\) \{.*?^\}", source, re.M | re.S).group()
    return subprocess.run(["bash", "-c", function + '\nunit_pss "$1" "$2"', "bash", str(procs), str(proc)],
                          text=True, capture_output=True)


def test_the_whole_unit_is_every_live_process_in_its_cgroup(tmp_path):
    proc = tmp_path / "proc"
    for pid, pss, swap in ((10, 409600, 2048), (11, 20480, 0), (12, 1023, 1024)):
        (proc / str(pid)).mkdir(parents=True)
        (proc / str(pid) / "smaps_rollup").write_text(
            "Rss: 999999 kB\nPss: %d kB\nPss_Anon: 1 kB\nPss_File: 2 kB\nSwapPss: %d kB\n" % (pss, swap))
    procs = tmp_path / "cgroup.procs"
    procs.write_text("10\n11\n12\n13\n")
    done = unit_pss(procs, proc)
    assert done.returncode == 0, done.stderr
    assert done.stdout.split() == ["420", "3", "3"]


def test_a_unit_with_nothing_readable_reports_nothing(tmp_path):
    procs = tmp_path / "cgroup.procs"
    procs.write_text("13\n")
    assert unit_pss(procs, tmp_path / "proc").returncode == 1
    assert unit_pss(tmp_path / "missing", tmp_path / "proc").returncode == 1


def test_the_shell_budget_line_stays_beside_the_whole_unit_line():
    source = (ROOT / "bin/kuwai-check").read_text()
    budget = source.index('ok "memory: $mem_text"')
    whole = source.index("memory with helpers: %s MiB PSS across %s processes in kuwai-shell.service")
    assert budget < whole
    assert "BUDGET" not in source[whole:source.index("\n", whole)]


def test_the_budget_still_judges_all_anonymous_memory_and_stays_450():
    source = (ROOT / "bin/kuwai-check").read_text()
    assert "BUDGET=${KUWAI_MEM_BUDGET_MB:-450}" in source
    assert "anon=$(awk '/Pss_Anon/ {print int($2/1024)}' /proc/$pid/smaps_rollup 2>/dev/null)" in source
    assert 'if [ -n "$anon" ] && [ "$anon" -le "$BUDGET" ]; then ok "memory: $mem_text"; else bad "memory: $mem_text"; fi' in source


def helper(name, *args, env=None):
    source = (ROOT / "bin/kuwai-check").read_text()
    function = re.search(r"^" + name + r"\(\) \{.*?^\}", source, re.M | re.S).group()
    return subprocess.run(["bash", "-c", function + '\n' + name + ' "$@"', "bash", *map(str, args)],
                          text=True, capture_output=True, env={"PATH": "/usr/bin:/bin", **(env or {})})


SMAPS = """\
55e000000000-55e000100000 rw-p 00000000 00:00 0                          [heap]
Anonymous:         20480 kB
Private_Dirty:     20480 kB
7f0000000000-7f0004000000 rw-p 00000000 00:00 0
Anonymous:        307200 kB
Private_Dirty:    307200 kB
7f1000000000-7f1002000000 rw-s 00000000 00:01 42                         /memfd:JSGCHeap:QtQml (deleted)
Anonymous:         36864 kB
Private_Dirty:     36864 kB
7f1100000000-7f1100100000 rw-s 00000000 00:01 43                         /memfd:JITCode:QtQml (deleted)
Anonymous:          2048 kB
Private_Dirty:      2048 kB
7f1200000000-7f1200100000 rw-p 00000000 08:01 99                         /usr/lib/libnvidia-glcore.so.620.85.02
Anonymous:          3072 kB
Private_Dirty:      3072 kB
"""


def test_memory_parts_split_the_qml_heap_from_native_and_driver_memory(tmp_path):
    proc = tmp_path / "proc"
    proc.mkdir()
    (proc / "smaps").write_text(SMAPS)
    (proc / "maps").write_text("7f1200000000-7f1200100000 r-xp 00000000 08:01 99 /usr/lib/libnvidia-glcore.so.620.85.02\n"
                                "7f1300000000-7f1300100000 r-xp 00000000 08:01 98 /usr/lib/libgallium-26.3.2.so\n")
    done = helper("mem_parts", proc)
    assert done.returncode == 0, done.stderr
    assert done.stdout.split() == ["38", "320", "3", "361", "NVIDIA"]


def test_memory_parts_name_mesa_or_nothing_when_no_nvidia_driver_is_mapped(tmp_path):
    proc = tmp_path / "proc"
    proc.mkdir()
    (proc / "smaps").write_text(SMAPS)
    (proc / "maps").write_text("7f1300000000-7f1300100000 r-xp 00000000 08:01 98 /usr/lib/libgallium-26.3.2.so\n")
    assert helper("mem_parts", proc).stdout.split()[-1] == "Mesa"
    (proc / "maps").write_text("")
    assert helper("mem_parts", proc).stdout.split()[-1] == "unknown"


def test_a_lock_since_start_is_read_from_this_shells_own_memory_samples(tmp_path):
    logs = tmp_path / "kuwai/memlog"
    logs.mkdir(parents=True)
    env = {"XDG_STATE_HOME": str(tmp_path)}
    (logs / "a.jsonl").write_text(json.dumps({"pid": 42, "counters": {"locked": 0}}, separators=(",", ":")) + "\n")
    (logs / "hypr-b.jsonl").write_text(json.dumps({"pid": 42, "counters": {"locked": 1}}, separators=(",", ":")) + "\n")
    (logs / "c.jsonl").write_text(json.dumps({"pid": 7, "counters": {"locked": 1}}, separators=(",", ":")) + "\n")
    assert helper("locked_since_start", 42, env=env).returncode == 1
    with (logs / "a.jsonl").open("a") as f:
        f.write(json.dumps({"pid": 42, "counters": {"locked": 1}}, separators=(",", ":")) + "\n")
    assert helper("locked_since_start", 42, env=env).returncode == 0
    assert helper("locked_since_start", 420, env=env).returncode == 1


def test_the_memory_line_names_every_part_and_the_lock():
    line = helper("mem_line", 393, 450, "", 38, 325, 15, 416, "NVIDIA", "after a lock").stdout
    assert line == ("393 MiB (budget 450, after a lock; QML/JS heap 38 MiB, native heap and NVIDIA GL driver 325 MiB,"
                    " libraries 15 MiB, private dirty 416 MiB)")
    plain = helper("mem_line", 200, 1200, ", includes 750 MiB for in-process video", 30, 150, 10, 190, "Mesa", "").stdout
    assert plain.startswith("200 MiB (budget 1200, includes 750 MiB for in-process video; QML/JS heap 30 MiB")


def test_only_a_configuration_that_failed_to_load_counts_as_a_failed_reload(tmp_path):
    source = (ROOT / "bin/kuwai-check").read_text()
    part = source[source.index("if [ -r \"$log\" ]; then"):source.index("if systemctl --user cat")]

    def load(text):
        log = tmp_path / "log.qslog"
        log.write_text(text)
        return subprocess.run(["bash", "-c", 'ok() { echo "ok $1"; }; bad() { echo "bad $1"; }; log=$1; pid=1; ' + part, "sh", str(log)],
                              env={"PATH": "/usr/bin:/bin"}, capture_output=True, text=True).stdout
    loaded = "INFO: Configuration Loaded\n"
    picture = 'WARN quickshell.colorquantizer: Failed to load image from "file:///tmp/gone"\n'
    broken = "ERROR: Failed to load configuration\nERROR:   caused by @shell.qml[3:1]: Expected token\n"
    assert load(loaded + picture) == "ok load: configuration loaded\n"
    assert load(loaded + broken + picture).startswith("bad load: the last reload failed (")
    assert "Expected token" in load(loaded + broken + picture)
    assert load(loaded + broken + loaded) == "ok load: configuration loaded\n"
    twice = 'WTried to register singleton twice for the same file QUrl("qs:@/qs/services/Agents.qml")\n'
    said = load(twice + loaded)
    assert "! load: started twice: Agents" in said and "bad" not in said
