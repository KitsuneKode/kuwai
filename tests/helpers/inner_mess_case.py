"""Run by tests/test_leftovers.py only (named, so pytest never collects it on its own)."""
import os


def test_a_fixture_leaves_an_unreadable_folder(tmp_path):
    locked = tmp_path / "proc" / "404" / "fd"
    locked.mkdir(parents=True)
    (locked / "3").write_text("socket")
    locked.chmod(0)
    assert not os.environ.get("KUWAI_INNER_FAIL"), "this run is meant to fail"
