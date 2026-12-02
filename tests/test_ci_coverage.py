"""What CI lints and type-checks covers every place the code lives, so a new folder or a module that
declares itself checked cannot sit outside the gate."""
import json
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SKIPPED = {"refs", "node_modules", ".git", ".worktrees", "tests", "site", "packages", "sandbox"}


def test_qmllint_reaches_every_folder_that_has_qml():
    workflow = (ROOT / ".github/workflows/shell-check.yml").read_text()
    line = next(l for l in workflow.splitlines() if "find " in l and "*.qml" in l)
    linted = set(re.search(r"find (.*?) -name", line).group(1).split())
    holders = {p.relative_to(ROOT).parts[0] for p in ROOT.glob("*/**/*.qml") if p.relative_to(ROOT).parts[0] not in SKIPPED}
    assert holders <= linted, f"qmllint skips {sorted(holders - linted)}"
    assert {"shell", "shell-auth", "shell-saver", "greeter"} <= linted


def test_every_module_that_says_ts_check_is_in_the_type_check():
    text = re.sub(r"^\s*//.*$", "", (ROOT / "tsconfig.check.json").read_text(), flags=re.M)
    files = set(json.loads(text)["files"])
    declared = {str(p.relative_to(ROOT)) for p in (ROOT / "shell").rglob("*.mjs")
                if not p.name.endswith(".test.mjs") and p.read_text()[:200].lstrip().startswith("// @ts-check")}
    assert declared <= files, f"declared checked but not in tsconfig.check.json: {sorted(declared - files)}"


def test_static_shards_partition_every_test_directory():
    workflow = (ROOT / ".github/workflows/shell-check.yml").read_text()
    assert "actions/checkout@v4" not in workflow, "upgrade deprecated Node 20 actions/checkout@v4"
    args_lines = re.findall(r"^\s*pytest_args:\s*(.+)$", workflow, flags=re.M)
    assert len(args_lines) >= 2, "expected sharded static pytest_args entries"
    explicit = []
    ignored = []
    saw_catchall = False
    for line in args_lines:
        tokens = line.split()
        if tokens and tokens[0] == "tests":
            saw_catchall = True
            ignored.extend(tok.removeprefix("--ignore=") for tok in tokens[1:] if tok.startswith("--ignore="))
        else:
            explicit.extend(tokens)
    assert saw_catchall, "one static shard must run `tests --ignore=...` as a catch-all"
    assert len(explicit) == len(set(explicit)), f"duplicate shard targets: {explicit}"
    assert set(explicit) == set(ignored), f"shard partition mismatch: explicit={sorted(explicit)} ignored={sorted(ignored)}"
    for d in explicit:
        assert (ROOT / d).is_dir(), f"shard target missing: {d}"
