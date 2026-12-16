import json
from pathlib import Path
import subprocess
import sys

import pytest

LIB = Path(__file__).resolve().parents[2] / "lib"


def helper(name, *args, body="", ok=True):
    result = subprocess.run([sys.executable, LIB / f"kuwai_{name}.py", *args], input=body, text=True,
                            capture_output=True, env={"PATH": "/nonexistent"}, timeout=5)
    assert (result.returncode == 0) == ok, result.stderr
    return result.stdout.strip()


def test_private_shelf_prunes_missing_and_keeps_folders(tmp_path):
    state = tmp_path / "state" / "kuwai" / "shelf.json"
    paths = [tmp_path / f"file #{i}" for i in range(23)]
    for path in paths:
        path.touch()
    saved = [*map(str, paths), str(tmp_path), str(paths[-1]), "../unsafe", None, 1]
    helper("shelf", "save", state, body=json.dumps(saved))
    assert state.stat().st_mode & 0o777 == 0o600
    assert state.parent.stat().st_mode & 0o777 == 0o700
    assert len(json.loads(state.read_text())) == 20
    previous = state.stat().st_ino
    paths[-1].unlink()
    assert json.loads(helper("shelf", "load", state)) == [*map(str, paths[4:-1]), str(tmp_path)]
    assert str(paths[-1]) not in json.loads(state.read_text())
    assert state.stat().st_ino != previous
    state.write_text("{")
    assert helper("shelf", "load", state) == "[]"


@pytest.mark.parametrize("available,fail,status", [("", False, 3), ("a\nb", False, 4),
                                                    ("peer", True, 6), ("peer", False, 0)])
def test_share_requires_one_reachable_device(tmp_path, monkeypatch, available, fail, status):
    monkeypatch.syspath_prepend(str(LIB))
    import kuwai_shelf
    source = tmp_path / "Spaced ; 'quotes'"
    source.touch()
    calls = []

    def fake(argv, **kwargs):
        calls.append(argv)
        assert kwargs["timeout"] and kwargs["check"]
        if fail and "--share" in argv:
            raise subprocess.CalledProcessError(1, argv)
        return subprocess.CompletedProcess(argv, 0, available)

    monkeypatch.setattr(kuwai_shelf.subprocess, "run", fake)
    assert kuwai_shelf.share(str(source)) == status
    assert calls[0] == ["kdeconnect-cli", "-a", "--id-only"]
    assert calls[1:] == ([["kdeconnect-cli", "-d", "peer", "--share", str(source)]] if available == "peer" else [])


def test_notes_folder_search_and_nondestructive_restore(tmp_path):
    root = tmp_path / "Notes"
    folder = root / "Work & study"
    note = folder / "one.md"
    helper("notes", "mkdir", root, folder)
    assert json.loads(helper("notes", "list", root, root))["folders"] == [folder.name]
    helper("notes", "create", root, note, body="Study")
    helper("notes", "create", root, note, body="overwrite", ok=False)
    helper("notes", "write", root, note, body="# Study\nA Straße appears")
    result = json.loads(helper("notes", "list", root, folder, body="STRASSE"))
    assert result["rows"][0][1:] == ["one.md", True]
    assert not json.loads(helper("notes", "list", root, folder, body="missing"))["rows"][0][2]
    token = helper("notes", "delete", root, note)
    assert not note.exists()
    note.write_text("new")
    helper("notes", "restore", root, note, token, ok=False)
    assert note.read_text() == "new"
    note.unlink()
    helper("notes", "restore", root, note, token)
    assert helper("notes", "read", root, note) == "# Study\nA Straße appears"
    helper("notes", "append", root, root / "inbox.md", body="hello")
    helper("notes", "delete", root, root / "inbox.md", ok=False)


def test_notes_never_follow_symlinks_or_traversal(tmp_path):
    root = tmp_path / "Notes"
    root.mkdir()
    outside = tmp_path / "outside.md"
    outside.write_text("kept")
    (root / "escape").symlink_to(tmp_path)
    (root / "link.md").symlink_to(outside)
    assert json.loads(helper("notes", "list", root, root, body="kept")) == {"rows": [], "folders": []}
    for target in [root / ".." / outside.name, root / "escape" / outside.name, root / "link.md", outside]:
        for action in ("read", "write", "append", "delete", "ensure", "editor"):
            helper("notes", action, root, target, body="bad", ok=False)
    for part in ["escape/new", "../new", ".secret", "bad\\name", "a..b"]:
        helper("notes", "mkdir", root, root / part, ok=False)
    helper("notes", "list", root, root / "escape", ok=False)
    assert outside.read_text() == "kept"
    assert not (tmp_path / "new").exists()


def test_notes_trash_directory_cannot_redirect_delete(tmp_path):
    root = tmp_path / "Notes"
    note = root / "plan.md"
    helper("notes", "create", root, note, body="Plans")
    (root / ".kuwai-trash").symlink_to(tmp_path)
    helper("notes", "delete", root, note, ok=False)
    assert note.read_text() == "# Plans\n\n"
