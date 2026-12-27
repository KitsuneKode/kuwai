"""Isolated tests for bin/kuwai-display-report."""
import json
import os
import stat
import subprocess
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]
SCRIPT = REPO / "bin" / "kuwai-display-report"

DUAL_FIXTURE = [
    {
        "id": 0,
        "name": "eDP-1",
        "description": "California Institute of Technology 0x1509 UNIQUE-EDP-DESC-999",
        "make": "California Institute of Technology",
        "model": "0x1509",
        "serial": "EDP-SERIAL-99999",
        "width": 2560,
        "height": 1440,
        "physicalWidth": 340,
        "physicalHeight": 190,
        "refreshRate": 165.00301,
        "x": 0,
        "y": 360,
        "scale": 1.3333334,
        "transform": 0,
        "vrr": False,
        "disabled": False,
        "mirrorOf": "none",
        "currentFormat": "XRGB8888",
        "colorManagementPreset": "srgb",
        "availableModes": [
            "2560x1440@165.00Hz",
            "2560x1440@60.00Hz",
            "1920x1080@60.00Hz",
        ],
    },
    {
        "id": 1,
        "name": "DP-3",
        "description": "Acer Technologies XV272U X1 FIXTURE-ACER-1234",
        "make": "Acer Technologies",
        "model": "XV272U X1",
        "serial": "FIXTURE-ACER-1234",
        "width": 2560,
        "height": 1440,
        "physicalWidth": 600,
        "physicalHeight": 340,
        "refreshRate": 200.0,
        "x": 1920,
        "y": 0,
        "scale": 1.0,
        "transform": 0,
        "vrr": False,
        "disabled": False,
        "mirrorOf": "none",
        "currentFormat": "XBGR2101010",
        "colorManagementPreset": "srgb",
        "availableModes": [
            "2560x1440@200.00Hz",
            "2560x1440@180.00Hz",
            "2560x1440@165.00Hz",
            "2560x1440@144.00Hz",
            "2560x1440@120.00Hz",
            "2560x1440@59.95Hz",
            "1920x1080@120.00Hz",
        ],
    },
]


def _run(tmp_path, *args, env_extra=None, stdin_text=None):
    env = {
        "PATH": "/usr/bin:/bin",
        "HOME": str(tmp_path),
    }
    if env_extra:
        env.update(env_extra)
    return subprocess.run(
        [str(SCRIPT), *args],
        input=stdin_text,
        capture_output=True,
        text=True,
        env=env,
        timeout=10,
    )


def test_executable_bit_is_set():
    mode = os.stat(SCRIPT).st_mode
    assert bool(mode & stat.S_IXUSR)


def test_real_dual_fixture_json_and_text(tmp_path):
    fixture = tmp_path / "monitors.json"
    fixture.write_text(json.dumps(DUAL_FIXTURE), encoding="utf-8")

    res_json = _run(tmp_path, "--input", str(fixture), "--json")
    assert res_json.returncode == 0, res_json.stderr
    payload = json.loads(res_json.stdout)
    assert len(payload["monitors"]) == 2
    assert "unmeasured" in payload["note"].lower()
    assert "profile verify" in payload["note"] and "--gate" in payload["note"]

    edp, dp3 = payload["monitors"]

    assert edp["name"] == "eDP-1"
    assert edp["panel"] == "built-in"
    assert edp["model"] == "0x1509"
    assert edp["physicalMm"] == {"width": 340, "height": 190}
    assert edp["diagonalInches"] == 15.3
    assert edp["ppi"] == 191.5
    assert edp["fractionalScale"] is True
    assert edp["scaleLabel"] == "4/3 (1.33x)"
    assert edp["logical"] == {"width": 1920, "height": 1080}
    assert edp["effectivePpi"] == 143.7
    assert edp["refreshHz"] == 165.003
    assert edp["frameBudgetMs"] == 6.06
    assert edp["highestNativeHz"] == 165.0
    assert edp["nativeRatesHz"] == [165.0, 60.0]
    assert edp["format"] == "XRGB8888"
    assert edp["bitDepth"] == 8
    assert edp["colorMode"] == "srgb"
    assert edp["playback"]["desktop"]["hz"] == 165.003
    assert edp["playback"]["desktop"]["basis"] == "configured"
    assert edp["playback"]["video30_60"]["hz"] == 60.0
    assert edp["playback"]["video30_60"]["cadence"] == "exact"
    assert edp["playback"]["film24"]["hz"] == 165.0
    assert edp["playback"]["film24"]["cadence"] == "uneven"
    assert "3:2" in edp["playback"]["film24"]["note"]
    assert edp["playback"]["mixed"]["cadence"] == "uneven"
    assert any("fractional" in c for c in edp["compromises"])
    assert any("8-bit" in c for c in edp["compromises"])
    assert any("120 Hz" in c for c in edp["compromises"])

    assert dp3["name"] == "DP-3"
    assert dp3["panel"] == "external"
    assert dp3["make"] == "Acer Technologies"
    assert dp3["model"] == "XV272U X1"
    assert dp3["physicalMm"] == {"width": 600, "height": 340}
    assert dp3["diagonalInches"] == 27.2
    assert dp3["ppi"] == 108.2
    assert dp3["fractionalScale"] is False
    assert dp3["scaleLabel"] == "1x"
    assert dp3["logical"] == {"width": 2560, "height": 1440}
    assert dp3["effectivePpi"] == 108.2
    assert dp3["refreshHz"] == 200.0
    assert dp3["frameBudgetMs"] == 5.0
    assert dp3["highestNativeHz"] == 200.0
    assert dp3["nativeRatesHz"] == [200.0, 180.0, 165.0, 144.0, 120.0, 59.95]
    assert dp3["format"] == "XBGR2101010"
    assert dp3["bitDepth"] == 10
    assert dp3["colorMode"] == "srgb"
    assert dp3["playback"]["desktop"]["hz"] == 200.0
    assert dp3["playback"]["desktop"]["basis"] == "configured"
    assert dp3["playback"]["mixed"]["hz"] == 120.0
    assert dp3["playback"]["mixed"]["cadence"] == "exact_integer"
    assert dp3["playback"]["film24"]["hz"] == 120.0
    assert dp3["playback"]["film24"]["alternatesHz"] == [144.0]
    assert dp3["playback"]["film24"]["exact23976Hz"] is None
    assert "23.976" in dp3["playback"]["film24"]["note"]
    assert dp3["playback"]["video30_60"]["hz"] == 120.0
    assert dp3["playback"]["video30_60"]["alternatesHz"] == [180.0]
    assert dp3["playback"]["video30_60"]["ntscHz"] == 59.95
    assert "59.95 Hz" in dp3["playback"]["video30_60"]["note"]
    assert any("59.95 Hz" in c for c in dp3["compromises"])
    assert any("23.976" in c for c in dp3["compromises"])
    assert any("200 Hz" in c and "120 Hz" in c for c in dp3["compromises"])

    res_text = _run(tmp_path, "--input", str(fixture))
    assert res_text.returncode == 0, res_text.stderr
    for output in (res_json.stdout, res_text.stdout):
        assert "FIXTURE-ACER-1234" not in output
        assert "EDP-SERIAL-99999" not in output
        assert "UNIQUE-EDP-DESC-999" not in output
        assert "calibrat" not in output.lower()
    assert "eDP-1" in res_text.stdout and "DP-3" in res_text.stdout
    assert "340x190 mm" in res_text.stdout and "600x340 mm" in res_text.stdout
    assert "191.5 PPI" in res_text.stdout and "108.2 PPI" in res_text.stdout
    assert "6.06 ms/frame" in res_text.stdout and "5.00 ms/frame" in res_text.stdout


def test_default_reads_hyprctl_monitors_json_without_mutations(tmp_path):
    tools = tmp_path / "bin"
    tools.mkdir()
    log = tmp_path / "hyprctl.log"
    data = tmp_path / "monitors.json"
    data.write_text(json.dumps(DUAL_FIXTURE), encoding="utf-8")
    fake = tools / "hyprctl"
    fake.write_text(
        f"#!{sys.executable}\n"
        "import json, pathlib, sys\n"
        f"pathlib.Path({str(log)!r}).open('a').write(json.dumps(sys.argv[1:]) + '\\n')\n"
        "if sys.argv[1:] == ['monitors', '-j']:\n"
        f"    print(pathlib.Path({str(data)!r}).read_text())\n"
        "else:\n"
        "    sys.exit(2)\n",
        encoding="utf-8",
    )
    fake.chmod(0o755)

    res = _run(tmp_path, "--json", env_extra={"PATH": f"{tools}:/usr/bin:/bin"})
    assert res.returncode == 0, res.stderr
    calls = [json.loads(line) for line in log.read_text(encoding="utf-8").splitlines()]
    assert calls == [["monitors", "-j"]]
    payload = json.loads(res.stdout)
    assert [m["name"] for m in payload["monitors"]] == ["eDP-1", "DP-3"]


def test_other_users_monitors_prioritize_120_and_handle_ntsc_and_fallbacks(tmp_path):
    monitors = [
        {
            "name": "DP-1",
            "make": "LG Electronics",
            "model": "32GS95UE",
            "width": 3840,
            "height": 2160,
            "physicalWidth": 700,
            "physicalHeight": 390,
            "refreshRate": 240.0,
            "scale": 1.5,
            "transform": 0,
            "vrr": True,
            "currentFormat": "XBGR2101010",
            "colorManagementPreset": "srgb",
            "availableModes": [
                "3840x2160@240.00Hz",
                "3840x2160@144.00Hz",
                "3840x2160@120.00Hz",
                "3840x2160@119.88Hz",
                "3840x2160@60.00Hz",
                "3840x2160@59.94Hz",
            ],
        },
        {
            "name": "DP-2",
            "make": "Example",
            "model": "Fast240No120",
            "width": 2560,
            "height": 1440,
            "physicalWidth": 600,
            "physicalHeight": 340,
            "refreshRate": 240.0,
            "scale": 1.0,
            "transform": 0,
            "currentFormat": "XBGR2101010",
            "colorManagementPreset": "srgb",
            "availableModes": ["2560x1440@240.00Hz", "2560x1440@60.00Hz"],
        },
        {
            "name": "HDMI-A-1",
            "make": "Example",
            "model": "Panel144",
            "width": 2560,
            "height": 1440,
            "physicalWidth": 600,
            "physicalHeight": 340,
            "refreshRate": 144.0,
            "scale": 1.0,
            "transform": 1,
            "currentFormat": "XRGB8888",
            "colorManagementPreset": "hdr",
            "availableModes": ["2560x1440@144.00Hz", "2560x1440@60.00Hz"],
        },
        {
            "name": "DP-4",
            "make": "Example",
            "model": "Only5995",
            "width": 1920,
            "height": 1080,
            "physicalWidth": 530,
            "physicalHeight": 300,
            "refreshRate": 59.95,
            "scale": 1.0,
            "transform": 0,
            "currentFormat": "XRGB8888",
            "colorManagementPreset": "srgb",
            "availableModes": ["2560x1440@144.00Hz", "1920x1080@59.95Hz"],
        },
    ]
    res = _run(tmp_path, "--input", "-", "--json", stdin_text=json.dumps(monitors))
    assert res.returncode == 0, res.stderr
    oled, no120, p144, low = json.loads(res.stdout)["monitors"]

    assert oled["playback"]["desktop"]["hz"] == 240.0
    assert oled["playback"]["mixed"]["hz"] == 120.0
    assert oled["playback"]["film24"]["hz"] == 120.0
    assert oled["playback"]["film24"]["exact23976Hz"] == 119.88
    assert oled["playback"]["video30_60"]["hz"] == 120.0
    assert oled["playback"]["video30_60"]["ntscHz"] == 119.88
    assert oled["logical"] == {"width": 2560, "height": 1440}

    assert no120["playback"]["mixed"]["hz"] == 240.0
    assert no120["playback"]["mixed"]["cadence"] == "exact_integer"
    assert "120 Hz unavailable" in no120["playback"]["mixed"]["note"]

    assert p144["logical"] == {"width": 1440, "height": 2560}
    assert p144["playback"]["film24"]["hz"] == 144.0
    assert p144["playback"]["film24"]["cadence"] == "exact"
    assert p144["playback"]["video30_60"]["hz"] == 60.0
    assert p144["playback"]["mixed"]["hz"] == 144.0
    assert p144["playback"]["mixed"]["cadence"] == "partial"
    assert any("HDR" in c and "8-bit" in c for c in p144["compromises"])

    assert any("below highest advertised mode 2560x1440" in c for c in low["compromises"])
    assert low["highestNativeHz"] == 144.0


def test_5995_only_monitor_reports_both_ntsc_and_60_offsets(tmp_path):
    monitors = [
        {
            "name": "HDMI-A-2",
            "make": "Office",
            "model": "Basic60",
            "width": 1920,
            "height": 1080,
            "physicalWidth": 527,
            "physicalHeight": 296,
            "refreshRate": 59.95,
            "scale": 1.0,
            "transform": 0,
            "currentFormat": "XRGB8888",
            "colorManagementPreset": "srgb",
            "availableModes": ["1920x1080@59.95Hz"],
        }
    ]
    res = _run(tmp_path, "--input", "-", "--json", stdin_text=json.dumps(monitors))
    assert res.returncode == 0, res.stderr
    mon = json.loads(res.stdout)["monitors"][0]
    assert mon["playback"]["video30_60"]["hz"] == 59.95
    assert mon["playback"]["video30_60"]["cadence"] == "drift"
    assert mon["playback"]["video30_60"]["ntscHz"] == 59.95
    assert "+0.01 Hz" in mon["playback"]["video30_60"]["note"]
    assert "-0.05 Hz" in mon["playback"]["video30_60"]["note"]
    assert mon["playback"]["film24"]["cadence"] == "pulldown_3_2"


def test_incomplete_and_hostile_metadata_handled_without_crashing(tmp_path):
    monitors = [
        {
            "name": "DP-9",
            "description": "Secret\nDescription SERIAL12345",
            "serial": "SERIAL12345",
            "width": 1920,
            "height": 1080,
            "physicalWidth": 0,
            "physicalHeight": 0,
            "refreshRate": 75.0,
            "scale": True,
        },
        {
            "width": 1e12,
            "height": "1080",
            "disabled": True,
            "mirrorOf": "DP-3",
            "availableModes": ["bad-mode", {"width": 1920, "height": 1080, "refresh_rate": 60}],
        },
        "not-a-dict",
    ]
    res_json = _run(tmp_path, "--input", "-", "--json", stdin_text=json.dumps(monitors))
    assert res_json.returncode == 0, res_json.stderr
    payload = json.loads(res_json.stdout)
    assert len(payload["monitors"]) == 2
    first, second = payload["monitors"]

    assert first["name"] == "DP-9"
    assert first["physicalMm"] is None
    assert first["ppi"] is None
    assert first["scale"] is None
    assert first["logical"] is None
    assert first["highestNativeHz"] is None
    assert first["format"] is None
    assert first["colorMode"] is None
    assert set(first["missingMetadata"]) >= {
        "physical dimensions",
        "scale",
        "available modes",
        "output format",
        "color mode",
    }
    assert first["playback"]["desktop"]["hz"] == 75.0
    assert "SERIAL12345" not in res_json.stdout
    assert "Secret" not in res_json.stdout

    assert second["name"] == "monitor-2"
    assert second["status"] == "disabled"
    assert second["resolution"] is None
    assert second["highestNativeHz"] == 60.0

    res_text = _run(tmp_path, "--input", "-", stdin_text=json.dumps(monitors))
    assert res_text.returncode == 0, res_text.stderr
    assert "size unknown" in res_text.stdout
    assert "SERIAL12345" not in res_text.stdout
    assert "calibrat" not in res_text.stdout.lower()


def test_empty_list_and_error_paths(tmp_path):
    empty_res = _run(tmp_path, "--input", "-", stdin_text="[]")
    assert empty_res.returncode == 0
    assert "No monitors reported." in empty_res.stdout

    empty_json = _run(tmp_path, "--input", "-", "--json", stdin_text="[]")
    assert empty_json.returncode == 0
    assert json.loads(empty_json.stdout)["monitors"] == []

    bad_json = _run(tmp_path, "--input", "-", stdin_text="{bad")
    assert bad_json.returncode == 1
    assert "invalid monitor JSON" in bad_json.stderr

    not_list = _run(tmp_path, "--input", "-", stdin_text="{}")
    assert not_list.returncode == 1
    assert "must be a list" in not_list.stderr

    missing_file = _run(tmp_path, "--input", str(tmp_path / "missing.json"))
    assert missing_file.returncode == 1
    assert "could not read monitor input" in missing_file.stderr

    empty_bin = tmp_path / "empty-bin"
    empty_bin.mkdir()
    no_hypr = subprocess.run(
        [sys.executable, str(SCRIPT)],
        capture_output=True,
        text=True,
        env={"PATH": str(empty_bin), "HOME": str(tmp_path)},
        timeout=10,
    )
    assert no_hypr.returncode == 1
    assert "hyprctl not found" in no_hypr.stderr

    fail_bin = tmp_path / "fail-bin"
    fail_bin.mkdir()
    bad_hypr = fail_bin / "hyprctl"
    bad_hypr.write_text("#!/bin/sh\nexit 1\n", encoding="utf-8")
    bad_hypr.chmod(0o755)
    failed_hypr = _run(tmp_path, env_extra={"PATH": f"{fail_bin}:/usr/bin:/bin"})
    assert failed_hypr.returncode == 1
    assert "hyprctl monitors -j failed" in failed_hypr.stderr


def test_movie_choice_tracks_docking_and_only_considers_current_resolution(tmp_path):
    def rates(panels):
        result = _run(tmp_path, "--input", "-", "--json", stdin_text=json.dumps(panels))
        assert result.returncode == 0, result.stderr
        return [m["playback"]["presetHz"] for m in json.loads(result.stdout)["monitors"]]

    laptop, acer = DUAL_FIXTURE
    assert rates([laptop, acer]) == [165.003, 120]
    assert rates([laptop]) == [60]
    assert rates([laptop, dict(acer, disabled=True)]) == [60, None]
    assert rates([dict(acer, width=1920, height=1080, refreshRate=60,
                       availableModes=["2560x1440@120Hz", "1920x1080@60Hz"])]) == [60]


def test_game_signal_reports_facts_without_a_window_address(tmp_path):
    snapshot = [{"name": "DP-3", "hardwareDetails": {"hdr": True, "vrrCapable": True},
                 "sdrMaxLuminance": 140, "colorManagementPreset": "srgb", "activelyTearing": False,
                 "directScanoutTo": "abcd11aa", "vrr": False}]
    result = _run(tmp_path, "--input", "-", "--json", stdin_text=json.dumps(snapshot))
    screen, = json.loads(result.stdout)["monitors"]
    assert screen["hdrAdvertised"] and "wire" not in screen
    assert screen["sdrMaxNits"] == 140 and screen["vrrCapable"] and not screen["vrr"]
    assert screen["directScanout"] and not screen["tearing"] and "abcd11aa" not in result.stdout


def test_blocked_edges_count_only_uncovered_spans(tmp_path):
    def edges(rows):
        result = _run(tmp_path, "--input", "-", "--json", stdin_text=json.dumps(rows))
        assert result.returncode == 0, result.stderr
        return json.loads(result.stdout)["blockedEdges"]

    assert edges(DUAL_FIXTURE) == [{"screen": "DP-3", "side": "left", "offset": 0, "length": 360}]
    third = dict(DUAL_FIXTURE[0], name="HDMI-A-1", width=1920, height=360, x=0, y=0, scale=1)
    assert edges([*DUAL_FIXTURE, third]) == []
    assert edges([*DUAL_FIXTURE, dict(third, mirrorOf="DP-3")]) == edges(DUAL_FIXTURE)
    assert edges([dict(third, x=-360, y=-1920, transform=1), dict(third, x=-360, y=0)]) == [
        {"screen": "HDMI-A-1", "side": "top", "offset": 360, "length": 1560}
    ]
