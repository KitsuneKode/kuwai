"""Which app a package brings, and the picture a Flatpak app has before it is installed."""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "lib"))
import kuwai_pkg_app as A


def listing(names):
    rows = {"obs-studio": ["/usr/bin/obs", "/usr/share/applications/com.obsproject.Studio.desktop"],
            "libreoffice-fresh": [f"/usr/share/applications/libreoffice-{n}.desktop" for n in ("base", "calc", "startcenter")],
            "kitty": ["/usr/share/applications/kitty-open.desktop", "/usr/share/applications/kitty.desktop"],
            "ripgrep": ["/usr/bin/rg"]}
    return "\n".join(f"{n} {p}" for n in names for p in rows.get(n, []))


def test_each_package_gets_its_own_main_app():
    found = A.package_apps(["obs-studio", "libreoffice-fresh", "kitty", "ripgrep"], listing, lambda p: "open" not in p)
    assert found == {"obs-studio": "com.obsproject.Studio", "libreoffice-fresh": "libreoffice-startcenter", "kitty": "kitty"}
    assert A.package_apps([], listing) == {}


def test_a_hidden_entry_is_no_app(tmp_path):
    f = tmp_path / "x.desktop"
    f.write_text("[Desktop Entry]\nType=Application\nExec=x\nNoDisplay=true\n[Desktop Action a]\nExec=y\n")
    assert not A._shown(str(f))
    f.write_text("[Desktop Entry]\nType=Application\nExec=x\n[Desktop Action a]\nNoDisplay=true\n")
    assert A._shown(str(f))
    assert not A._shown(str(tmp_path / "none.desktop"))


def test_a_picture_comes_only_from_the_catalogue_on_disk(tmp_path):
    icon = tmp_path / "appstream/flathub/x86_64/active/icons/128x128/com.obsproject.Studio.png"
    icon.parent.mkdir(parents=True)
    icon.write_bytes(b"x")
    roots = (str(tmp_path),)
    assert A.flatpak_picture("com.obsproject.Studio", "flathub", roots) == str(icon)
    assert A.flatpak_picture("com.obsproject.Other", "flathub", roots) == ""
    assert A.flatpak_picture("com.obsproject.Studio", "../flathub", roots) == ""
    assert A.flatpak_picture("../../etc/passwd", "flathub", roots) == ""
    assert A.flatpak_app("com.obsproject.Studio", roots) == ""
