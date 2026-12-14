import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
WIP = ROOT / "bin" / "kuwai-wip"


def test_kuwai_wip_passes_within_limit_and_fails_above_limit(tmp_path):
    repo = tmp_path / "repo"
    repo.mkdir()
    env = {"HOME": str(tmp_path), "PATH": "/usr/bin:/bin", "GIT_CONFIG_NOSYSTEM": "1"}
    git = lambda *a: subprocess.run(["git", "-C", str(repo), *a], env=env, check=True, capture_output=True, text=True)
    git("init", "-b", "main")
    git("config", "user.email", "t@example.com")
    git("config", "user.name", "t")
    git("config", "commit.gpgsign", "false")
    (repo / "f").write_text("x\n")
    git("add", "f")
    git("commit", "-m", "init")
    for i in range(2):
        git("worktree", "add", "-b", f"job-{i}", str(tmp_path / f"wt-{i}"), "main")
    ok = subprocess.run([str(WIP), "--check", "--repo", str(repo), "--max", "2"], env=env, capture_output=True, text=True)
    assert ok.returncode == 0
    bad = subprocess.run([str(WIP), "--check", "--repo", str(repo), "--max", "1"], env=env, capture_output=True, text=True)
    assert bad.returncode == 1
    assert "exceed limit 1" in bad.stderr
