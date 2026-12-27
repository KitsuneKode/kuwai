import hashlib
import io
import runpy
import tarfile
from pathlib import Path

import pytest

HELPER = Path(__file__).resolve().parents[2] / "install/helpers/package-recovery.py"


@pytest.mark.parametrize("changed", [True, False])
def test_replay_only_recognizes_missing_paths_identical_to_the_package(tmp_path, changed):
    recover = runpy.run_path(str(HELPER))["matches"]
    cache = tmp_path / "cache"
    cache.mkdir()
    pkg = cache / "example.pkg.tar"
    names = ["usr/bin/new", "usr/lib/existing", "usr/lib/edited", "usr/lib/a*", "etc/file", "usr/lib/owned", "usr/share/writable/new"]
    with tarfile.open(pkg, "w:zst" if hasattr(tarfile.TarFile, "zstopen") else "w") as archive:
        for name in names:
            item = tarfile.TarInfo(name)
            item.size = 4
            archive.addfile(item, io.BytesIO(b"code"))
            path = tmp_path / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(b"edit" if name.endswith("edited") else b"code")
        for name in ("alias", "redirected"):
            item = tarfile.TarInfo("usr/lib/" + name)
            item.type = tarfile.SYMTYPE
            item.linkname = "target"
            archive.addfile(item)
            (tmp_path / item.name).symlink_to("other" if name == "redirected" else "target")
    (tmp_path / "usr/share/writable").chmod(0o777)
    digest = hashlib.sha256(pkg.read_bytes()).hexdigest()
    if changed:
        with pkg.open("ab") as f:
            f.write(b"changed")
    seen = {"/usr/lib/existing", "/usr/lib/owned"}
    found = list(recover(tmp_path, seen, [cache], [f"{digest} {pkg.name}"]))
    assert found == ([] if changed else ["usr/bin/new", "usr/lib/alias"])


def test_quarantine_is_limited_to_torn_new_package_records(tmp_path):
    api = runpy.run_path(str(HELPER))
    local = tmp_path / "var/lib/pacman/local"
    scratch = tmp_path / "private"
    scratch.mkdir()
    for name in ("cut", "whole", "before", "edited"):
        path = local / name
        path.mkdir(parents=True)
        (path / "desc").write_text("valid" if name == "whole" else "")
        (path / "files").touch()
    prior = {"/var/lib/pacman/local", "/var/lib/pacman/local/before"}
    now = (local / "edited").stat().st_ctime
    api["quarantine"](tmp_path, prior, scratch, now - 1)
    assert (local / "edited").exists()
    (local / "edited/unknown").touch()
    api["quarantine"](tmp_path, prior, scratch, now + 10)
    assert sorted(p.name for p in local.iterdir()) == ["before", "edited", "whole"]
    assert list(scratch.glob("*/cut/desc"))
    assert not (local.parent / "db.lck").exists()


def test_zero_length_recovery_requires_a_preboot_file_and_an_absent_original(tmp_path):
    api = runpy.run_path(str(HELPER))
    path = tmp_path / "usr/bin/tool"
    path.parent.mkdir(parents=True)
    path.touch()
    cache = tmp_path / "cache"
    cache.mkdir()
    pkg = cache / "example.pkg.tar"
    with tarfile.open(pkg, "w") as archive:
        item = tarfile.TarInfo("usr/bin/tool")
        item.size = 4
        archive.addfile(item, io.BytesIO(b"code"))
    plan = [hashlib.sha256(pkg.read_bytes()).hexdigest() + " " + pkg.name]
    now = path.stat().st_ctime
    assert not list(api["matches"](tmp_path, set(), [cache], plan, now - 1))
    assert not list(api["matches"](tmp_path, {"/usr/bin/tool"}, [cache], plan, now + 1))
    assert list(api["matches"](tmp_path, set(), [cache], plan, now + 1)) == ["usr/bin/tool"]
