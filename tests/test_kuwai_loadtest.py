"""Tests for per-file QML compile gate in bin/kuwai-loadtest."""
from pathlib import Path
import shutil
import subprocess
import pytest

ROOT = Path(__file__).resolve().parents[1]
LOADTEST = ROOT / "bin/kuwai-loadtest"


@pytest.mark.skipif(
    shutil.which("qs") is None or shutil.which("dbus-run-session") is None,
    reason="needs qs and dbus-run-session",
)
def test_loadtest_passes_clean_head_and_greeter():
    r_shell = subprocess.run([str(LOADTEST), "HEAD"], capture_output=True, text=True, timeout=30)
    assert r_shell.returncode == 0, r_shell.stderr
    r_greeter = subprocess.run([str(LOADTEST), "HEAD", "greeter.qml"], capture_output=True, text=True, timeout=30)
    assert r_greeter.returncode == 0, r_greeter.stderr


@pytest.mark.skipif(
    shutil.which("qs") is None or shutil.which("dbus-run-session") is None,
    reason="needs qs and dbus-run-session",
)
def test_loadtest_catches_duplicate_on_completed_with_file_and_line(tmp_path):
    tree = tmp_path / "shell"
    shutil.copytree(ROOT / "shell", tree)
    broken = tree / "modules/wallpaper/LiveWallpaper.qml"
    orig = broken.read_text(encoding="utf-8")
    assert "Component.onCompleted:" in orig
    broken.write_text(
        orig.replace("Component.onCompleted:", "Component.onCompleted: {}\n    Component.onCompleted:", 1),
        encoding="utf-8",
    )

    r = subprocess.run([str(LOADTEST), "--tree", str(tree)], capture_output=True, text=True, timeout=30)
    assert r.returncode == 1
    assert "LiveWallpaper.qml:" in r.stderr
    assert "Property value set multiple times" in r.stderr


@pytest.mark.skipif(
    shutil.which("qs") is None or shutil.which("dbus-run-session") is None,
    reason="needs qs and dbus-run-session",
)
def test_loadtest_catches_broken_component_in_git_rev(tmp_path):
    repo = tmp_path / "repo"
    (repo / "shell/components").mkdir(parents=True)
    (repo / "shell/shell.qml").write_text("import QtQuick\nimport Quickshell\nShellRoot {}\n", encoding="utf-8")
    (repo / "shell/components/BrokenCard.qml").write_text(
        "import QtQuick\nItem {\n    Component.onCompleted: {}\n    Component.onCompleted: {}\n}\n",
        encoding="utf-8",
    )
    git_env = {"PATH": "/usr/bin:/bin", "GIT_CONFIG_GLOBAL": "/dev/null", "GIT_CONFIG_NOSYSTEM": "1"}
    subprocess.run(["git", "-C", str(repo), "init", "-q", "-b", "main"], env=git_env, check=True)
    subprocess.run(["git", "-C", str(repo), "config", "user.email", "t@example.invalid"], env=git_env, check=True)
    subprocess.run(["git", "-C", str(repo), "config", "user.name", "t"], env=git_env, check=True)
    subprocess.run(["git", "-C", str(repo), "add", "-A"], env=git_env, check=True)
    subprocess.run(["git", "-C", str(repo), "commit", "-qm", "broken"], env=git_env, check=True)

    r = subprocess.run([str(LOADTEST), "--repo", str(repo), "HEAD"], capture_output=True, text=True, timeout=30)
    assert r.returncode == 1
    assert "BrokenCard.qml:4:" in r.stderr
    assert "Property value set multiple times" in r.stderr
