"""The shell's long-running children kuwai-check should not call strays."""
import json
import re
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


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
