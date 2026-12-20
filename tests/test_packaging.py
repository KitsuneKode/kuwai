"""The AUR package depends on exactly what install.sh checks for, and sets up per user."""
import json
import re
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PKG = ROOT / "packaging/aur/kuwai"


def listed(name):
    return {l.split(":", 1)[1].split("(")[0].strip() for l in (ROOT / "packages" / name).read_text().splitlines()
            if l.strip() and not l.startswith("#")}


def array(text, name):
    m = re.search(rf"^{name}=\((.*?)^\)", text, re.S | re.M)
    return {re.sub(r":.*", "", x.strip().strip("'\"")) for x in m.group(1).splitlines() if x.strip()}


def bash_array(name):
    script = f'source {PKG}/PKGBUILD; printf "%s\\0" "${{{name}[@]}}"'
    raw = subprocess.run(["bash", "-c", script], capture_output=True, text=True, check=True).stdout
    return [item for item in raw.split("\0") if item]


def srcinfo_values(text, key):
    return [m.group(1).strip() for m in re.finditer(rf"^\t{re.escape(key)}\s*=\s*(.+)$", text, re.M)]


def test_depends_follow_the_package_lists():
    pkgbuild = (PKG / "PKGBUILD").read_text()
    core = listed("core.txt")
    opt = listed("optional.txt")
    assert not (core & opt), f"duplicated between core.txt and optional.txt: {sorted(core & opt)}"
    assert core | listed("fonts.txt") <= array(pkgbuild, "depends")
    assert opt == array(pkgbuild, "optdepends")
    assert not (array(pkgbuild, "depends") & array(pkgbuild, "optdepends"))


def test_srcinfo_is_current():
    srcinfo = (PKG / ".SRCINFO").read_text()
    out = subprocess.run(["bash", "-c", f"source {PKG}/PKGBUILD; printf '%s\\n%s\\n' \"$pkgver\" \"$pkgrel\""],
                         capture_output=True, text=True, check=True).stdout.splitlines()
    pkgver, pkgrel = out[0].strip(), out[1].strip()
    version = (ROOT / "VERSION").read_text().strip()
    assert srcinfo_values(srcinfo, "pkgver") == [pkgver]
    assert srcinfo_values(srcinfo, "pkgrel") == [pkgrel]
    assert version >= pkgver
    assert json.loads((ROOT / "site/package.json").read_text())["version"] == version
    for key in ("depends", "optdepends", "makedepends", "validpgpkeys", "source"):
        assert srcinfo_values(srcinfo, key) == bash_array(key), f".SRCINFO drift on {key}"


def test_the_package_is_the_signed_release_and_sets_up_from_it():
    pkgbuild = (PKG / "PKGBUILD").read_text()
    assert '#tag=v$pkgver?signed"' in pkgbuild, "makepkg checks the release tag's signature"
    assert re.search(r"^validpgpkeys=\('[0-9A-F]{40}'\)$", pkgbuild, re.M)
    for f in ("bin/kuwai-setup", "bin/kuwai-verify", "release-signers/*"):
        assert f in pkgbuild, f"{f} comes from the signed tag"
    assert not (PKG / "kuwai-setup").exists(), "no wrapper that runs an unchecked clone"
    setup = (ROOT / "bin/kuwai-setup").read_text()
    assert '[ "$(id -u)" != 0 ] ||' in setup and 'SIGNERS=$HERE/release-signers' in setup


def test_contract_runtime_and_independent_nix_sleep_guard():
    assert "python-jsonschema" in listed("core.txt")
    assert "python-jsonschema" in array((PKG / "PKGBUILD").read_text(), "depends")
    assert "python-jsonschema" in srcinfo_values((PKG / ".SRCINFO").read_text(), "depends")
    package = (ROOT / "nix/package.nix").read_text()
    assert "systemd" in re.search(r"cp -R (.*)", package).group(1).split()
    assert "kuwai-sleepguard" in package
    module = (ROOT / "nix/hm-module.nix").read_text()
    guard = module.split("systemd.user.services.kuwai-sleepguard =")[1].split("systemd.user.services.")[0]
    assert 'Restart = "always"' in guard and "StartLimitIntervalSec = 0" in guard
    assert 'Install.WantedBy = [ "graphical-session.target" ]' in guard
    assert "kuwai-shell.service" not in guard
    assert 'Wants = [ "kuwai-sleepguard.service" ]' in module
