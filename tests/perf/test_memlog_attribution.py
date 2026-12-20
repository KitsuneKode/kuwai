"""Bounded CPU-tick and anonymous memory attribution tests for bin/kuwai-memlog and MemLog.qml."""
import importlib.machinery
import importlib.util
import json
import os
from pathlib import Path
import subprocess

ROOT = Path(__file__).resolve().parents[2]


def load_memlog():
    loader = importlib.machinery.SourceFileLoader("memlog_attr_fixture", str(ROOT / "bin/kuwai-memlog"))
    spec = importlib.util.spec_from_loader("memlog_attr_fixture", loader)
    mod = importlib.util.module_from_spec(spec)
    loader.exec_module(mod)
    return mod


def test_collect_records_cpu_ticks_threads_dirty_pss_and_sanitized_anon_breakdown(tmp_path):
    mod = load_memlog()
    proc = tmp_path / "42"
    proc.mkdir()
    fields = ["S"] + ["0"] * 10 + ["1200", "350"] + ["0"] * 4 + ["9", "0", "98765", "0"]
    (proc / "stat").write_text("42 (qs) " + " ".join(fields) + "\n")
    (proc / "smaps_rollup").write_text(
        "Rss: 500 kB\nPss: 420 kB\nPss_Dirty: 380 kB\nPss_Anon: 360 kB\nSwap: 40 kB\nSwapPss: 30 kB\n"
    )
    (proc / "smaps").write_text(
        "1000-2000 rw-p 00000000 00:00 0 \n"
        "Anonymous:           200 kB\n"
        "2000-3000 rw-p 00000000 00:00 0 [heap]\n"
        "Anonymous:            50 kB\n"
        "3000-4000 rw-s 00000000 00:01 1 /memfd:JSGCHeap:QtQml (deleted)\n"
        "Anonymous:            80 kB\n"
        "4000-5000 rwxp 00000000 00:01 2 /memfd:JITCode:QtQml (deleted)\n"
        "Anonymous:            20 kB\n"
        "5000-6000 rw-p 00000000 08:01 3 /home/secret/private-file.so\n"
        "Anonymous:            10 kB\n"
    )

    sample = mod.collect(42, proc_root=tmp_path)
    assert sample["status"] == "ok"
    assert sample["startTicks"] == 98765
    assert sample["cpuUserTicks"] == 1200
    assert sample["cpuSysTicks"] == 350
    assert sample["cpuTicks"] == 1550
    assert sample["threads"] == 9
    assert sample["clkTck"] > 0
    assert sample["pssDirtyKb"] == 380
    assert sample["anonMapKb"] == {"anon": 250, "jsGcHeap": 80, "jitCode": 20, "other": 10}
    assert "private-file" not in json.dumps(sample)


def test_non_utf8_mapped_filename_does_not_drop_the_sample(tmp_path):
    path = tmp_path / "smaps"
    path.write_bytes(b"abcd-ffff rw-p 00000000 08:01 3 /tmp/image-\xff\nAnonymous: 42 kB\n")
    assert load_memlog().anon_breakdown(path)["other"] == 42


def test_cli_records_extended_saver_and_caffeine_activity_flags(tmp_path):
    result = subprocess.run(
        [
            str(ROOT / "bin/kuwai-memlog"),
            "--config", "synthetic",
            "--run", "synthetic",
            "--render-loop", "basic",
            "--outputs", "2",
            "--saver-visible", "yes",
            "--displays-off", "no",
            "--wallpaper-state", "off",
            "--lock-resting", "yes",
            "--caffeine", "yes",
            "--saver-style", "night",
            "0", "1", "0", "0", "1", "2", "0",
        ],
        env=dict(os.environ, XDG_STATE_HOME=str(tmp_path), KUWAI_REVISION="fixture-attr"),
        capture_output=True,
        text=True,
    )
    assert result.returncode == 0, result.stderr
    sample = json.loads(
        next(p for p in (tmp_path / "kuwai/memlog").glob("*.jsonl") if not p.name.startswith("hypr-")).read_text()
    )
    assert sample["activity"] == {
        "saverVisible": True,
        "displaysOff": False,
        "wallpaper": "off",
        "lockResting": True,
        "caffeine": True,
        "saverStyle": "night",
    }
    assert isinstance(sample["cpuTicks"], int) and sample["cpuTicks"] >= 0
    assert isinstance(sample["threads"], int) and sample["threads"] >= 1


def test_cli_rejects_unbounded_saver_style(tmp_path):
    result = subprocess.run(
        [
            str(ROOT / "bin/kuwai-memlog"),
            "--config", "synthetic",
            "--run", "synthetic",
            "--saver-style", "/home/user/secret-title",
            "0", "0", "0", "0", "0", "0", "0",
        ],
        env=dict(os.environ, XDG_STATE_HOME=str(tmp_path)),
        capture_output=True,
        text=True,
    )
    assert result.returncode != 0


def test_cli_records_saver_dark_flag(tmp_path):
    result = subprocess.run(
        [
            str(ROOT / "bin/kuwai-memlog"),
            "--config", "synthetic",
            "--run", "synthetic",
            "--saver-visible", "yes",
            "--saver-dark", "yes",
            "0", "0", "0", "0", "0", "1", "0",
        ],
        env=dict(os.environ, XDG_STATE_HOME=str(tmp_path), KUWAI_REVISION="fixture-dark"),
        capture_output=True,
        text=True,
    )
    assert result.returncode == 0, result.stderr
    sample = json.loads(
        next(p for p in (tmp_path / "kuwai/memlog").glob("*.jsonl") if not p.name.startswith("hypr-")).read_text()
    )
    assert sample["activity"]["saverVisible"] is True
    assert sample["activity"]["saverDark"] is True


def test_memlog_qml_passes_bounded_idle_saver_context():
    src = (ROOT / "shell/services/MemLog.qml").read_text()
    assert '"--lock-resting", Idle.lockResting ? "yes" : "no"' in src
    assert '"--caffeine", Caffeine.on ? "yes" : "no"' in src
    assert '"--saver-style", saverStyle' in src
    assert '"--saver-dark", Saver.longDark ? "yes" : "no"' in src
    assert 'styles.indexOf(Settings.screensaverStyle) >= 0 ? Settings.screensaverStyle : "unknown"' in src


def run_memlog(tmp_path, *extra):
    return subprocess.run(
        [str(ROOT / "bin/kuwai-memlog"), "--config", "synthetic", "--run", "synthetic", *extra,
         "0", "0", "0", "0", "1", "0", "0"],
        env={"PATH": "/usr/bin:/bin", "HOME": str(tmp_path), "XDG_STATE_HOME": str(tmp_path)},
        capture_output=True,
        text=True,
    )


def test_cli_records_why_the_sample_was_taken(tmp_path):
    assert run_memlog(tmp_path / "a", "--trigger", "unlock").returncode == 0
    assert run_memlog(tmp_path / "b").returncode == 0
    for sub, want in (("a", "unlock"), ("b", "periodic")):
        log = next(p for p in (tmp_path / sub / "kuwai/memlog").glob("*.jsonl") if not p.name.startswith("hypr-"))
        assert json.loads(log.read_text())["trigger"] == want
    assert run_memlog(tmp_path / "c", "--trigger", "/home/user/secret").returncode != 0


def test_memlog_qml_samples_a_minute_after_each_lock_and_unlock():
    src = (ROOT / "shell/services/MemLog.qml").read_text()
    assert 'readonly property var triggers: ["periodic", "start", "lock", "unlock"]' in src
    assert 'onLockedChanged: { afterLock.trigger = locked ? "lock" : "unlock"; afterLock.restart(); }' in src
    assert 'Timer { id: afterLock; property string trigger: "lock"; interval: 60000; onTriggered: root.sample(trigger) }' in src
    assert 'const why = triggers.indexOf(trigger) >= 0 ? trigger : "periodic";' in src
    assert '"--trigger", why,' in src
    assert 'onTriggered: root.sample("periodic")' in src and 'onTriggered: root.sample("start")' in src
    assert "gc()" not in src
